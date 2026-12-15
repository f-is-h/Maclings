import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let world = WorldModel()
    var pets: [Pet] = []
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var unseenSkip = 0
    private var keepAsleepCheck = 30.0
    private var lastTick = CACurrentMediaTime()
    private var worldRefreshCountdown = 0.0
    var quietMode = false
    #if DEBUG
    /// 上一次表演的主角（场景需要等落地再重试时沿用）
    weak var lastLead: Pet?
    #endif
    /// 长期记忆：所有宠物的身份、统计、成长、关系
    let store = MemoryStore(root: MemoryStore.defaultRoot())
    private var saveCountdown = 30.0
    private let collisions = PetCollisions()
    /// 日记：今天开始时每只宠物的统计（今天的经历 = 现在 - 这个）
    var diaryDay = DiaryWriter.dayKey()
    var diaryBase: [UUID: PetStats] = [:]
    private var diaryCheck = 60.0
    /// 打开着的信息窗口（翻译器、成长档案、日记）
    var windows: [String: InfoWindow] = [:]
    var lastContext: BrainContext { BrainContext(world: world, pets: pets, quiet: quietMode || SystemEvents.shared.inMeeting, store: store) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        RunLog.start()
        world.refresh()
        SystemMonitor.shared.start()
        SystemEvents.shared.start()
        Weather.shared.start()
        InputWatcher.shared.start()
        Spaces.shared.start { [unowned self] in self.pets }
        InputWatcher.shared.onScreenshot = { SystemEvents.shared.fire(.screenshot) }
        InputWatcher.shared.onTypingStart = { [unowned self] in WatchTypingAction.invite(self.pets, self.lastContext) }
        DesktopIcons.shared.restoreLeftovers()
        DockWatcher.shared.start()
        DockWatcher.shared.onAppLaunch = { [weak self] x, _ in
            guard let self else { return }
            DockReactions.appLaunched(iconX: x, pets: self.pets) { [unowned self] in self.lastContext }
        }
        SystemEvents.shared.onEvent = { [weak self] e in
            guard let self else { return }
            SystemEventReactions.handle(e, pets: self.pets) { [unowned self] in self.lastContext }
        }
        setupStatusItem()
        restoreRoster()
        Spaces.shared.afterRestore()
        handleTermination()
        #if DEBUG
        startDemoIfRequested()
        #endif

        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.world.refresh()
        }
    }

    // MARK: - 主循环

    private func tick() {
        // 屏幕睡了 / 锁着：每 3 帧才跑一次（每秒 20 次，步长仍在 1/20 秒以内，物理和计时不受影响）
        Pacing.unseen = SystemEvents.shared.unseen
        unseenSkip = Pacing.unseen ? (unseenSkip + 1) % 3 : 0
        if unseenSkip != 0 { return }
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 1.0 / 20.0)
        lastTick = now
        guard dt > 0 else { return }

        // 都睡着 / 都在家里（屏幕上没有醒着的宠物）：少干活。读窗口列表每 0.5 秒一次、家的装饰少画几次（宠物自己睡着时也少画）
        Pacing.calm = !pets.isEmpty && pets.allSatisfy { ($0.isSleeping || $0.atHome) && $0.support != .dragged }
        worldRefreshCountdown -= dt
        if worldRefreshCountdown <= 0 {
            world.refresh()
            worldRefreshCountdown = Pacing.unseen ? 1 : Pacing.calm ? 0.5 : 0.1
        }
        world.beginFrame(dt: dt)

        // 多桌面：只更新住在当前桌面的宠物，别的桌面上的先暂停（它们看不见这个桌面的窗口，乱走会掉下去）
        let active = pets.filter { Spaces.shared.isActive($0) }
        let ctx = BrainContext(world: world, pets: active, quiet: quietMode || SystemEvents.shared.inMeeting, store: store)
        // 先更新下面的，再更新骑在上面的（叠得越高越后更新），上面那只才不会慢一帧
        for pet in active.sorted(by: { $0.mountDepth < $1.mountDepth }) { pet.update(dt: dt, ctx: ctx) }
        collisions.resolve(active, dt: dt)
        Homes.shared.tick(dt: dt, world: world, residents: pets.map { ($0.id, $0.name, $0.memory != nil, $0.species.home) })
        // 正在探身子的：画到两边空间的舞台窗口上
        Spaces.shared.syncStages()
        store.tick(dt: dt)

        // 过了零点：给每只写昨天的日记
        diaryCheck -= dt
        if diaryCheck <= 0 {
            diaryCheck = 60
            let today = DiaryWriter.dayKey()
            if today != diaryDay {
                for pet in pets { writeDiary(pet) }
                diaryDay = today
                store.save()
            }
        }

        RunLog.tick(dt: dt, pets: pets.count)

        // 你走开了还没回来：被吵醒的宠物过一会儿再睡下
        keepAsleepCheck -= dt
        if keepAsleepCheck <= 0 {
            keepAsleepCheck = 30
            SystemEventReactions.keepAsleep(pets: active, ctx: ctx)
        }

        // 定期存盘（事件日志是实时追加的，这里存快照）
        saveCountdown -= dt
        if saveCountdown <= 0 {
            saveCountdown = 30
            store.save()
        }
    }

    // MARK: - 存盘

    /// 正常退出、被 kill（SIGTERM）、系统睡眠前都存一次
    private func handleTermination() {
        // SIGTERM / SIGINT / SIGHUP：运行日志记下谁发的，再存盘退出
        RunLog.onSignal = { [weak self] why in
            DesktopIcons.shared.restore()
            self?.store.saveAndClose()
            RunLog.finish(why)
            print("\(why)：已存盘，退出")
            fflush(stdout)
            exit(0)
        }
        // 锁屏、屏幕睡眠时不出声
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in SoundEngine.shared.suppressed = true }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in SoundEngine.shared.suppressed = false }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in SoundEngine.shared.suppressed = true }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            // 唤醒后可能还在锁屏界面，解锁通知会再放开；这里只在没锁的情况下放开
            if CGSessionCopyCurrentDictionary().flatMap({ ($0 as NSDictionary)["CGSSessionScreenIsLocked"] as? Bool }) != true {
                SoundEngine.shared.suppressed = false
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.store.save()
        }
    }

    /// 退出原因：菜单里点"退出"时先记下；别的（注销、关机、活动监视器、osascript）看 Apple 事件是谁发的
    private var quitReason: String?

    @objc func quitFromMenu(_ sender: Any?) {
        quitReason = "菜单里点了「退出 Maclings」"
        NSApp.terminate(sender)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitReason == nil { quitReason = RunLog.quitRequester() }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        DesktopIcons.shared.restore()
        store.saveAndClose()
        RunLog.finish(quitReason ?? "系统要求退出")
    }

    // MARK: - 宠物管理

    /// 启动时恢复上次在桌面上的宠物；第一次运行时领养每个物种各一只
    private func restoreRoster() {
        store.load()
        Homes.shared.attach(root: store.root, readOnly: store.isReadOnly)
        if store.pets.isEmpty {
            for species in SpeciesRegistry.all { store.adopt(speciesID: species.id, name: species.displayName) }
            store.save()
        }
        for m in store.pets where m.isActive { bringOut(m, restoring: true) }
    }

    /// 让一只已领养的宠物出现在桌面上
    /// restoring：启动时恢复的（回到上次住的桌面）
    private func bringOut(_ memory: PetMemory, restoring: Bool = false) {
        guard let species = SpeciesRegistry.species(id: memory.identity.speciesID),
              !pets.contains(where: { $0.id == memory.id }) else { return }
        memory.isActive = true
        let pet = Pet(species: species, memory: memory)
        pet.onRemove = { [weak self] p in self?.remove(p) }
        diaryBase[memory.id] = memory.stats
        // 解锁里程碑：开心一下
        memory.onMilestone = { [weak pet] _ in
            pet?.spawnHearts(3)
            pet?.sound(.happy, intensity: 0.7)
        }
        pets.append(pet)
        drop(pet)
        Spaces.shared.adopt(pet, restoring: restoring)
    }

    /// 领养一只新的
    private func adopt(_ species: PetSpecies) {
        let sameKind = store.pets.filter { $0.identity.speciesID == species.id }.count
        let name = sameKind == 0 ? species.displayName : "\(species.displayName) \(sameKind + 1)"
        bringOut(store.adopt(speciesID: species.id, name: name))
        store.save()
    }

    /// 从鼠标所在屏幕的顶部掉下来
    private func drop(_ pet: Pet) {
        let vf = world.visibleFrame(near: NSEvent.mouseLocation)
        let margin = min(120, vf.width / 4)
        let x = CGFloat.random(in: (vf.minX + margin)...(vf.maxX - margin))
        pet.place(at: CGPoint(x: x, y: vf.maxY - pet.metrics.height - 10))
    }

    /// 送回家：从桌面上消失，但记忆还在，随时可以叫回来
    private func remove(_ pet: Pet) {
        pet.memory?.isActive = false
        pet.remove()
        pets.removeAll { $0 === pet }
        store.save()
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Maclings")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if pets.count > 1 {
            menu.addItem(ClosureMenuItem(title: "给大家分零食") { [weak self] in
                self?.pets.forEach { self?.care($0, EatAction(kind: .random(in: 0..<Props.foodNames.count))) }
            })
        }
        let hint = NSMenuItem(title: "右键点宠物可以喂它、看档案和日记", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(ClosureMenuItem(title: "翻译器…") { [weak self] in self?.showTranslator() })
        #if DEBUG
        if pets.count >= 2 { menu.addItem(showOffMenu()) }
        #endif
        menu.addItem(soundMenu())
        menu.addItem(mischiefMenu())
        #if DEBUG
        menu.addItem(pixelArtMenu())
        #endif
        menu.addItem(homeMenuItem())
        menu.addItem(stageMenuItem())
        menu.addItem(.separator())

        let add = NSMenuItem(title: "领养 / 叫回宠物", action: nil, keyEquivalent: "")
        let addMenu = NSMenu()
        let away = store.pets.filter { !$0.isActive }
        for m in away {
            addMenu.addItem(ClosureMenuItem(title: "叫 \(m.identity.name) 回来") { [weak self] in self?.bringOut(m) })
        }
        if !away.isEmpty { addMenu.addItem(.separator()) }
        for species in SpeciesRegistry.all {
            addMenu.addItem(ClosureMenuItem(title: "领养一只新的 \(species.displayName)") { [weak self] in self?.adopt(species) })
        }
        add.submenu = addMenu
        menu.addItem(add)

        menu.addItem(ClosureMenuItem(title: "召回所有宠物（到这个桌面）") { [weak self] in
            guard let self else { return }
            // 多桌面：顺便把家搬到你现在这个桌面，留在别的桌面上的也一起叫过来
            Spaces.shared.gatherHere()
            for pet in self.pets { self.drop(pet) }
        })

        menu.addItem(weatherMenu())

        let quiet = ClosureMenuItem(title: "安静模式") { [weak self] in self?.quietMode.toggle() }
        quiet.state = quietMode ? .on : .off
        menu.addItem(quiet)
        let homeOnly = ClosureMenuItem(title: "每个桌面住各自的宠物（切过去会来串门）") { Spaces.shared.enabled.toggle() }
        homeOnly.state = Spaces.shared.enabled ? .on : .off
        menu.addItem(homeOnly)

        menu.addItem(.separator())

        let perm = NSMenuItem(title: "系统权限", action: nil, keyEquivalent: "")
        let permMenu = NSMenu()
        permMenu.addItem(permissionItem("辅助功能", granted: Permissions.accessibility, request: Permissions.requestAccessibility))
        permMenu.addItem(permissionItem("输入监控", granted: Permissions.inputMonitoring, request: Permissions.requestInputMonitoring))
        permMenu.addItem(permissionItem("屏幕录制", granted: Permissions.screenRecording, request: Permissions.requestScreenRecording))
        permMenu.addItem(.separator())
        permMenu.addItem(ClosureMenuItem(title: "一次申请全部", handler: Permissions.requestAll))
        perm.submenu = permMenu
        menu.addItem(perm)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 Maclings", action: #selector(quitFromMenu(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func permissionItem(_ name: String, granted: Bool, request: @escaping () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: granted ? "\(name)：已授权" : "\(name)：未授权（点击申请）") {
            if !granted { request() }
        }
        item.state = granted ? .on : .off
        return item
    }
}
