import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let world = WorldModel()
    var pets: [Pet] = []
    private var statusItem: NSStatusItem!
    private var menuBarIcon: MenuBarIcon?
    private var timer: Timer?
    private var unseenSkip = 0
    private var keepAsleepCheck = 30.0
    private var lastTick = CACurrentMediaTime()
    private var worldRefreshCountdown = 0.0
    /// 安静模式（菜单栏里开关，重启后还记得）
    /// 菜单里的照顾在等宠物落地（每只宠物只留最后一次，见 `care`）
    var pendingCare: [ObjectIdentifier: UUID] = [:]
    var quietMode = UserDefaults.standard.bool(forKey: "quietMode") {
        didSet { UserDefaults.standard.set(quietMode, forKey: "quietMode") }
    }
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
        Updater.shared.start()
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
        menuBarIcon?.tick(dt: dt, now: now, pets: pets.filter { !$0.atHome }, world: world,
                          quiet: quietMode || SystemEvents.shared.inMeeting, unseen: Pacing.unseen)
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
        // 锁屏、屏幕睡眠时不出声：见 SoundEngine.suppressed，正在响的由 SystemEvents 停掉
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

    /// 启动时恢复上次在桌面上的宠物；第一次运行时领养初始阵容（`PetSpecies.starter`）各一只
    private func restoreRoster() {
        store.load()
        Homes.shared.attach(root: store.root, readOnly: store.isReadOnly)
        reportLoadProblems()
        // 只读（数据来自更新版本）时一只都没读回来，不是第一次运行：不领养新的，也不弹欢迎窗
        let firstRun = store.pets.isEmpty && !store.isReadOnly
        if firstRun {
            for species in SpeciesRegistry.all where species.starter { store.adopt(speciesID: species.id, name: species.displayName) }
            store.save()
        } else {
            renameLegacyClaude()
        }
        for m in store.pets where m.isActive { bringOut(m, restoring: true) }
        Welcome.showIfNeeded(firstRun: firstRun)
    }

    /// 1.0.0 之前 Clawd 这个物种的默认名字是 "Claude"：没改过名的（"Claude"、"Claude 2"……）改成 Clawd，物种 id 不变。
    /// 只做一次：以后要是有了改名功能，用户自己起名叫 Claude 不会被改掉
    private func renameLegacyClaude() {
        let doneKey = "migration.clawdName"
        guard !store.isReadOnly, !UserDefaults.standard.bool(forKey: doneKey) else { return }
        UserDefaults.standard.set(true, forKey: doneKey)
        var changed = false
        for m in store.pets where m.identity.speciesID == SpeciesRegistry.clawd.id {
            let n = m.identity.name
            guard n == "Claude" || (n.hasPrefix("Claude ") && Int(n.dropFirst(7)) != nil) else { continue }
            m.rename("Clawd" + n.dropFirst(6))
            changed = true
        }
        if changed {
            RunLog.write("🏷️ 把旧的默认名字 Claude 改成了 Clawd")
            store.save()
        }
    }

    /// 读数据时出的问题：写进运行日志；数据来自更新版本、只读时告诉用户一声（这次的成长不会存下来）
    private func reportLoadProblems() {
        for w in store.loadWarnings { RunLog.write("⚠️ 读宠物数据：\(w)") }
        guard store.isReadOnly else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = L("宠物的数据来自更新的 Maclings", "Your pets' data is from a newer Maclings", "ペットのデータは新しい Maclings のものです")
            a.informativeText = L("为了不弄坏它，这次只读不写：今天的成长不会保存。请安装最新版本。",
                                  "To keep it safe, this version will only read it, so today's progress won't be saved. Please install the latest version.",
                                  "データを壊さないよう読み込みだけにしています。今日の成長は保存されません。最新版をインストールしてください。")
            a.runModal()
        }
    }

    /// 已经记过日志的不认识的物种 id（一次启动只记一次）
    private var unknownSpecies: Set<String> = []

    /// 让一只已领养的宠物出现在桌面上
    /// restoring：启动时恢复的（回到上次住的桌面）
    func bringOut(_ memory: PetMemory, restoring: Bool = false) {
        let speciesID = memory.identity.speciesID
        guard let species = SpeciesRegistry.species(id: speciesID) else {
            if unknownSpecies.insert(speciesID).inserted {
                RunLog.write("⚠️ 不认识的物种 \(speciesID)：\(memory.identity.name) 没法出现在桌面上（档案没有动）")
            }
            return
        }
        guard !pets.contains(where: { $0.id == memory.id }) else { return }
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
    func adopt(_ species: PetSpecies) {
        let sameKind = store.pets.filter { $0.identity.speciesID == species.id }.count
        let name = sameKind == 0 ? species.displayName : "\(species.displayName) \(sameKind + 1)"
        bringOut(store.adopt(speciesID: species.id, name: name))
        store.save()
    }

    /// 从鼠标所在屏幕的顶部掉下来
    func drop(_ pet: Pet) {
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
        menuBarIcon = MenuBarIcon(button: statusItem.button)   // 方案 H：跟着宠物的状态换，限频见 MenuBarIcon
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) { buildStatusMenu(menu) }   // 内容见 AppDelegate+Menu.swift

}
