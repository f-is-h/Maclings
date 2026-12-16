import AppKit
import ApplicationServices

/// 食物的名字（和道具层画的四种食物对应）
enum Props {
    static let foodNames = ["小鱼干", "饭团", "草莓", "曲奇"]
}

extension AppDelegate {
    // MARK: - 每只宠物的右键菜单：照顾、档案、日记（debug 编译里还有摸头、睡觉、做动作、表演）

    func petMenu(_ pet: Pet) -> NSMenu {
        let m = NSMenu()
        // 第一行是名字：同一个物种有好几只时靠它分辨
        let title = NSMenuItem(title: pet.name, action: nil, keyEquivalent: "")
        title.attributedTitle = NSAttributedString(string: pet.name, attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
        title.isEnabled = false
        m.addItem(title)
        if let mem = pet.memory {
            let c = mem.care
            let status = String(format: "饱 %d%% · 不渴 %d%% · 干净 %d%%", Int(c.fullness * 100), Int(c.hydration * 100), Int(c.cleanliness * 100))
            let info = NSMenuItem(title: status, action: nil, keyEquivalent: "")
            info.isEnabled = false
            m.addItem(info)
            m.addItem(.separator())
        }
        let food = NSMenuItem(title: "喂零食", action: nil, keyEquivalent: "")
        let foodMenu = NSMenu()
        for (k, name) in Props.foodNames.enumerated() {
            foodMenu.addItem(ClosureMenuItem(title: name) { [weak self, weak pet] in
                guard let pet else { return }
                self?.care(pet, EatAction(kind: k))
            })
        }
        food.submenu = foodMenu
        m.addItem(food)
        m.addItem(ClosureMenuItem(title: "喂水") { [weak self, weak pet] in
            guard let pet else { return }
            self?.care(pet, DrinkAction())
        })
        m.addItem(ClosureMenuItem(title: "洗澡") { [weak self, weak pet] in
            guard let pet else { return }
            self?.care(pet, BathAction())
        })
        m.addItem(.separator())
        m.addItem(ClosureMenuItem(title: "成长档案…") { [weak self, weak pet] in
            guard let pet else { return }
            self?.showProfile(pet)
        })
        m.addItem(ClosureMenuItem(title: "日记…") { [weak self, weak pet] in
            guard let pet else { return }
            self?.showDiary(pet)
        })
        #if DEBUG
        do {
            m.addItem(.separator())
            m.addItem(ClosureMenuItem(title: "摸摸头（调试）") { [weak pet] in pet?.react(.petted, 1.6); pet?.pettedAccum += 1.6 })
            m.addItem(ClosureMenuItem(title: "去睡觉吧（调试）") { [weak self, weak pet] in
                guard let self, let pet, pet.isGrounded else { return }
                pet.session?.end()
                pet.needs.energy = min(pet.needs.energy, 0.3)
                pet.brain.force(SleepAction(), pet, self.lastContext)
            })
            m.addItem(gestureMenu(pet))
            if pets.count >= 2 {
                // 调试：让这一只当主角表演
                let show = NSMenuItem(title: "表演（调试，\(pet.name) 主演）", action: nil, keyEquivalent: "")
                let sm = NSMenu()
                for (title, _) in showOffScenes() {
                    sm.addItem(ClosureMenuItem(title: title) { [weak self, weak pet] in self?.perform(scene: title, lead: pet) })
                }
                show.submenu = sm
                m.addItem(show)
            }
        }
        #endif
        m.addItem(.separator())
        m.addItem(ClosureMenuItem(title: "送 \(pet.name) 回家") { [weak pet] in
            guard let pet else { return }
            pet.onRemove?(pet)
        })
        return m
    }

    #if DEBUG
    /// 调试：让这一只做某个整段动作（这个物种会的全部列出来，通用动作在前、独有特写在后）
    private func gestureMenu(_ pet: Pet) -> NSMenuItem {
        let item = NSMenuItem(title: "做动作（调试）", action: nil, keyEquivalent: "")
        let sm = NSMenu()
        let all = pet.species.renderer.gestures.keys
        func isIntent(_ g: Gesture) -> Bool { if case .intent = g { return true } else { return false } }
        let intents = all.filter(isIntent).sorted { $0.displayName < $1.displayName }
        let specials = all.filter { !isIntent($0) }.sorted { $0.displayName < $1.displayName }
        for (i, group) in [intents, specials].enumerated() {
            if i == 1 && !group.isEmpty { sm.addItem(.separator()) }
            for g in group {
                sm.addItem(ClosureMenuItem(title: g.displayName) { [weak self, weak pet] in
                    guard let self, let pet else { return }
                    pet.session?.end()
                    if pet.isSleeping { pet.brain.cancel(pet) }
                    pet.brain.force(GestureAction(g), pet, self.lastContext)
                })
            }
        }
        item.submenu = sm
        return item
    }
    #endif

    /// 照顾：宠物站稳了才能吃喝洗澡；正在和同伴做事时先打断
    func care(_ pet: Pet, _ action: PetAction) {
        guard pet.isAlive else { return }
        if !pet.isGrounded || pet.isCarried {
            // 在空中、飘着：先叫下来
            pet.popBubble()
            return
        }
        pet.session?.end()
        pet.brain.force(action, pet, lastContext)
    }

    // MARK: - 窗口

    func showTranslator() {
        let w = window("translator", title: "翻译器", size: CGSize(width: 520, height: 600))
        w.show(InfoPages.translator(), scrollToEnd: true)
        ChatLog.shared.onAppend = { [weak w] _ in w?.update(InfoPages.translator(), scrollToEnd: true) }
    }

    func showProfile(_ pet: Pet) {
        window("profile-\(pet.id)", title: "\(pet.name) 的成长档案").show(InfoPages.profile(pet))
    }

    func showDiary(_ pet: Pet) {
        guard let mem = pet.memory else { return }
        // 今天还没过完：先给一篇预览
        let preview = DiaryWriter.compose(name: pet.name, day: diaryDay + "（今天，还没写完）", today: mem.stats,
                                          base: diaryBase[mem.id] ?? mem.stats, care: mem.care,
                                          milestones: mem.milestones(onDay: diaryDay))
        let text = NSMutableAttributedString(attributedString: InfoPages.diary(pet))
        var t = RichText()
        t.heading(preview.day)
        t.mono(preview.text)
        t.line(preview.translation)
        text.append(t.out)
        window("diary-\(pet.id)", title: "\(pet.name) 的日记").show(text)
    }

    @discardableResult
    func window(_ key: String, title: String, size: CGSize = CGSize(width: 460, height: 560)) -> InfoWindow {
        if let w = windows[key] { return w }
        let w = InfoWindow(title: title, size: size)
        w.onClose = { [weak self] in self?.windows[key] = nil }
        windows[key] = w
        return w
    }

    /// 给一只宠物写今天的日记（过零点时调用）
    func writeDiary(_ pet: Pet) {
        guard let mem = pet.memory else { return }
        let entry = DiaryWriter.compose(name: pet.name, day: diaryDay, today: mem.stats,
                                        base: diaryBase[mem.id] ?? mem.stats, care: mem.care,
                                        milestones: mem.milestones(onDay: diaryDay))
        if mem.diary.last?.day != entry.day { mem.addDiary(entry) }
        diaryBase[mem.id] = mem.stats
    }

    // MARK: - 声音

    func soundMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "声音", action: nil, keyEquivalent: "")
        let m = NSMenu()
        let e = SoundEngine.shared
        let on = ClosureMenuItem(title: "开启声音") { e.enabled.toggle() }
        on.state = e.enabled ? .on : .off
        m.addItem(on)
        m.addItem(.separator())
        for (name, v) in [("很小声", Float(0.015)), ("小声", 0.05), ("中等", 0.15), ("大声", 0.4)] {
            let it = ClosureMenuItem(title: name) { e.volume = v }
            it.state = abs(e.volume - v) < 0.01 ? .on : .off
            m.addItem(it)
        }
        item.submenu = m
        return item
    }

    // MARK: - 活泼等级

    func mischiefMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "活泼等级", action: nil, keyEquivalent: "")
        let m = NSMenu()
        for lv in Mischief.levels {
            let it = ClosureMenuItem(title: "\(lv.name)：\(lv.note)") {
                Mischief.level = lv.level
                // 你自己选了要它动窗口 / 图标：这时才申请权限（平时只查不问）
                if lv.level >= 2 && !AXIsProcessTrusted() { Permissions.requestAccessibility() }
                if lv.level >= 3 { DesktopIcons.shared.requestPermission() }
            }
            it.state = Mischief.level == lv.level ? .on : .off
            m.addItem(it)
        }
        item.submenu = m
        return item
    }

    // MARK: - 外观

    #if DEBUG
    /// Codex 的像素感：格子多大（关 / 细 / 中 / 粗）。只在 debug 编译里有，release 固定默认格子
    func pixelArtMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Codex 像素感", action: nil, keyEquivalent: "")
        let m = NSMenu()
        for (name, v) in PixelArt.presets {
            let it = ClosureMenuItem(title: name) { PixelArt.size = v }
            it.state = abs(PixelArt.size - v) < 0.01 ? .on : .off
            m.addItem(it)
        }
        item.submenu = m
        return item
    }
    #endif

    // MARK: - 小组件之家

    /// 让宠物把桌面上的一个小组件当家（门和装饰挂在小组件下沿）。默认开
    func homeMenuItem() -> NSMenuItem {
        let n = Homes.shared.totalDecor
        let title = n > 0 ? "小组件之家（已经挂了 \(n) 样）" : "小组件之家"
        let it = ClosureMenuItem(title: title) { [weak self] in
            Homes.enabled.toggle()
            // 关掉时在家里的先出来
            if !Homes.enabled { self?.pets.forEach { if $0.atHome || $0.ropeX != nil { $0.brain.cancel($0) } } }
        }
        it.state = Homes.enabled ? .on : .off
        it.toolTip = "每只宠物各把桌面上的一个小组件当家：门开在小组件下沿，顺着绳梯爬上去睡觉，每天往家外面挂一样装饰。小组件或下面的装饰被窗口挡住时不回家。"
        return it
    }

    // MARK: - 权限

    /// 前台调度缩略图的真实斜边要截图才量得出来，需要屏幕录制权限。默认关，用户打开时才申请
    func stageMenuItem() -> NSMenuItem {
        let c = StageCalibrator.shared
        var title = "让宠物看清前台调度的缩略图"
        if c.enabled && !c.hasPermission { title += "（等待屏幕录制权限）" }
        let it = ClosureMenuItem(title: title) {
            if c.enabled { c.enabled = false } else { c.enable() }
        }
        it.state = c.enabled ? .on : .off
        it.toolTip = "需要屏幕录制权限：只截前台调度缩略图那一小块，用来量出它斜着的顶边，让宠物站得更准。截图不保存、不上传。"
        return it
    }

    // MARK: - 表演：直接触发各种场景（看效果、调试用，只在 debug 编译里有）

    #if DEBUG

    func showOffMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "表演", action: nil, keyEquivalent: "")
        let m = NSMenu()
        for (title, _) in showOffScenes() {
            m.addItem(ClosureMenuItem(title: title) { [weak self] in self?.perform(scene: title) })
        }
        // 假装电脑状态（覆盖真实值，再点一次恢复）
        m.addItem(.separator())
        let mon = SystemMonitor.shared
        func toggle(_ title: String, _ on: Bool, _ flip: @escaping () -> Void) {
            let it = ClosureMenuItem(title: title, handler: flip)
            it.state = on ? .on : .off
            m.addItem(it)
        }
        toggle("假装电脑很热（CPU 95%）", mon.fakeCPU != nil) { mon.fakeCPU = mon.fakeCPU == nil ? 0.95 : nil }
        toggle("假装内存很紧", mon.fakeMemory != nil) { mon.fakeMemory = mon.fakeMemory == nil ? 2 : nil }
        toggle("假装断网", mon.fakeOffline != nil) { mon.fakeOffline = mon.fakeOffline == nil ? true : nil }
        let ev = SystemEvents.shared
        toggle("假装电量低", ev.fakeLowBattery != nil) { ev.fakeLowBattery = ev.fakeLowBattery == nil ? true : nil }
        toggle("假装在开会", ev.fakeMeeting != nil) { ev.fakeMeeting = ev.fakeMeeting == nil ? true : nil }
        toggle("假装是深夜", ev.fakeLateNight != nil) { ev.fakeLateNight = ev.fakeLateNight == nil ? true : nil }
        let iw = InputWatcher.shared
        toggle("假装在打字", iw.fakeTyping == true) { [weak self] in
            iw.fakeTyping = iw.fakeTyping == true ? nil : true
            if iw.fakeTyping == true, let self { WatchTypingAction.invite(self.pets, self.lastContext) }
        }
        // 假装天气
        let wx = Weather.shared
        for (title, key) in [("假装下雨", "rain"), ("假装下雪", "snow"), ("假装又晴又热", "hot"), ("假装很冷", "cold")] {
            let on = wx.fake != nil && wx.fake == Weather.fakeNow(key)
            toggle(title, on) { wx.fake = on ? nil : Weather.fakeNow(key) }
        }
        // 假装系统事件（点一下触发一次）
        m.addItem(.separator())
        for (title, e) in [("假装：你走开了（锁屏）", SystemEvents.Event.userAway), ("假装：你回来了（屏幕唤醒）", .userBack), ("假装：切到深色模式", .darkMode(true)),
                           ("假装：切到浅色模式", .darkMode(false)), ("假装：插上电源", .pluggedIn), ("假装：音量开到最大", .loud), ("假装：按了截图快捷键", .screenshot)] {
            m.addItem(ClosureMenuItem(title: title) { ev.fire(e) })
        }

        item.submenu = m
        return item
    }

    /// 表演一个场景。lead：主角（单只的场景就是它来演，两只的场景它是先动的那只），不给就是第一只
    func perform(scene title: String, lead: Pet? = nil) {
        guard pets.count >= 2, let run = showOffScenes().first(where: { $0.0 == title })?.1 else { return }
        let a = lead.flatMap { l in pets.first { $0 === l } } ?? pets[0]
        guard let b = pets.first(where: { $0 !== a }) else { return }
        for p in [a, b] {
            p.session?.end()
            // 先叫醒、从鼻涕泡上下来，再表演
            if p.support == .floating { p.popBubble() }
            if p.isSleeping { p.brain.cancel(p) }
        }
        lastLead = a
        if Brain.logging { print("==== 表演：\(title)（\(a.name) 主演）"); fflush(stdout) }
        run(a, b, lastContext)
    }

    /// 调试模式 MACLINGS_DEMO=1：每隔一段时间自动表演下一个场景
    func startDemoIfRequested() {
        guard DevEnv.has("MACLINGS_DEMO") else { return }
        var scenes = showOffScenes().map(\.0)
        if let only = DevEnv["MACLINGS_DEMO_SCENES"] {
            let want = only.split(separator: ",").map(String.init)
            scenes = scenes.filter { want.contains($0) }
        }
        var i = 0
        let interval = Double(DevEnv["MACLINGS_DEMO_INTERVAL"] ?? "") ?? 22
        // MACLINGS_DEMO_ONCE=1：只表演一次（盯一个场景的完整过程时用）
        let once = DevEnv["MACLINGS_DEMO_ONCE"] != nil
        Timer.scheduledTimer(withTimeInterval: interval, repeats: !once) { [weak self] _ in
            // MACLINGS_DEMO_LEAD=codex：指定主演（物种 id），不给就是第一只
            let lead = DevEnv["MACLINGS_DEMO_LEAD"].flatMap { id in self?.pets.first { $0.species.id == id } }
            self?.perform(scene: scenes[i % scenes.count], lead: lead)
            i += 1
        }
    }

    /// 需要两只在同一高度的场景：不在一起就先都放到地面上，落地后再表演
    func together(_ a: Pet, _ b: Pet, _ ctx: BrainContext, retry scene: String) -> Bool {
        if a.onGround && b.onGround && abs(a.pos.y - b.pos.y) < 30 { return true }
        if a.isGrounded && b.isGrounded && abs(a.pos.y - b.pos.y) < 30 && a.support != .mount && b.support != .mount { return true }
        let fy = ctx.world.visibleFrame(near: a.pos).minY + 40
        if !a.onGround { a.place(at: CGPoint(x: a.pos.x, y: fy)) }
        if !b.onGround { b.place(at: CGPoint(x: b.pos.x, y: fy)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.perform(scene: scene, lead: self?.lastLead) }
        return false
    }

    func showOffScenes() -> [(String, (Pet, Pet, BrainContext) -> Void)] {
        var list: [(String, (Pet, Pet, BrainContext) -> Void)] = []
        func add(_ title: String, _ run: @escaping (Pet, Pet, BrainContext) -> Void) { list.append((title, run)) }
        add("聊天") { a, b, ctx in ChatSession(a, b, context: .idle).begin(key: "chat", ctx) }
        add("邀请一起玩") { a, b, ctx in ChatSession(a, b, context: .invite(.play)).begin(key: "chat", ctx) }
        add("吵架") { a, b, ctx in
            ChatSession(a, b, context: .idle, seed: Utterance(act: .insult, topic: .fight, mood: -3, intensity: 3)).begin(key: "chat", ctx)
        }
        add("打架") { [weak self] a, b, ctx in
            guard self?.together(a, b, ctx, retry: "打架") == true else { return }
            FightSession(a, b).begin(key: "fight", ctx)
        }
        add("生闷气") { [weak self] a, b, ctx in
            guard self?.together(a, b, ctx, retry: "生闷气") == true else { return }
            SulkSession(a, b).begin(key: "sulk", ctx)
        }
        add("背人") { [weak self] a, b, ctx in
            guard self?.together(a, b, ctx, retry: "背人") == true else { return }
            PiggybackSession(rider: a, carrier: b).begin(key: "piggyback", ctx)
        }
        add("叠罗汉") { [weak self] a, b, ctx in
            guard self?.together(a, b, ctx, retry: "叠罗汉") == true else { return }
            StackSession(climber: a, base: b).begin(key: "stack", ctx)
        }
        add("模仿") { [weak self] a, b, ctx in
            guard self?.together(a, b, ctx, retry: "模仿") == true else { return }
            ImitateSession(imitator: b, model: a).begin(key: "imitate", ctx)
        }
        add("创造亚当") { [weak self] a, b, ctx in
            // 1.0.0 彩蛋：不看关系、冷却和距离；谁演上帝照样按性格权重定，上帝走到位（站不下就换到另一边）再演
            guard self?.together(a, b, ctx, retry: "创造亚当") == true else { return }
            guard let plan = CreationSession.plan(a, b, ctx.world, show: true) else {
                if Brain.logging { print("    创造亚当：这块平台站不下两只（\(a.support) / \(b.support)）"); fflush(stdout) }
                return
            }
            if Brain.logging {
                print("    创造亚当：\(plan.god.name) 演上帝，\(plan.adam.name) 演亚当，上帝在\(plan.dir > 0 ? "右" : "左")边"); fflush(stdout)
            }
            CreationSession(plan, initiator: a).begin(key: "creation", ctx)
        }
        add("弹电吉他") { a, _, ctx in
            // 主演弹一段（一圈 5 秒，按 GuitarRiff 的节拍）；不会弹的物种什么都不做
            guard a.species.renderer.gestures[GuitarRiff.gesture] != nil else { return }
            if !a.onGround { a.place(at: CGPoint(x: a.pos.x, y: ctx.world.visibleFrame(near: a.pos).minY + 5)) }
            a.session?.end()
            if a.isSleeping { a.brain.cancel(a) }
            a.brain.force(GestureAction(GuitarRiff.gesture), a, ctx)
        }
        add("站到对方头上") { a, b, _ in
            guard b.isGrounded else { return }
            a.place(at: CGPoint(x: b.pos.x, y: b.headTopWorld.y + 80))
        }
        add("一起睡觉") { a, b, ctx in
            a.needs.energy = 0.2
            b.needs.energy = 0.3
            a.brain.force(SleepAction(), a, ctx)
            b.brain.force(SleepTogetherAction(buddy: a), b, ctx)
        }
        add("吹鼻涕泡飘起来") { a, _, ctx in
            a.needs.energy = 0.2
            a.brain.force(SleepAction(), a, ctx)
            a.bubble.forceFloat = true
            a.bubble.cooldown = 1.5
        }
        add("抢零食") { [weak self] a, b, ctx in
            self?.care(a, EatAction(kind: 0))
            b.brain.force(StealFoodAction(victim: a), b, ctx)
        }
        add("喂水") { [weak self] a, _, _ in self?.care(a, DrinkAction()) }
        add("洗澡") { [weak self] a, _, _ in self?.care(a, BathAction()) }
        // 0.3.0
        add("爬墙") { a, _, ctx in
            if !a.onGround { a.place(at: CGPoint(x: a.pos.x, y: ctx.world.visibleFrame(near: a.pos).minY + 5)) }
            a.stamina = 1
            a.brain.force(ClimbAction(), a, ctx)
        }
        add("攀岩爬窗口") { [weak self] a, _, ctx in
            // 从地面开始爬：不在地面就先放下来
            guard a.onGround else {
                a.place(at: CGPoint(x: a.pos.x, y: ctx.world.visibleFrame(near: a.pos).minY + 40))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.perform(scene: "攀岩爬窗口", lead: self?.lastLead) }
                return
            }
            a.stamina = 1
            if let (win, side, x) = WindowClimbAction.target(for: a, ctx.world) {
                a.brain.force(WindowClimbAction(window: win, side: side, startX: x), a, ctx)
            } else if Brain.logging {
                let r = a.walkableRange(ctx.world)
                print("    附近没有能爬的窗口：\(a.name) \(a.support) x=\(Int(a.pos.x)) y=\(Int(a.pos.y)) 可走 \(Int(r.lowerBound))…\(Int(r.upperBound))")
                for w in ctx.world.windows {
                    let f = w.frame
                    print("      \(w.owner) x\(Int(f.minX))-\(Int(f.maxX)) y\(Int(f.minY))-\(Int(f.maxY)) 缩略图=\(ctx.world.stageThumbnails.contains(w.id))")
                }
                fflush(stdout)
            }
        }
        // 0.5.0 小组件之家
        for (title, purpose) in [("回小组件之家", GoHomeAction.Purpose.visit), ("回家睡觉", .sleep)] {
            add(title) { [weak self] a, _, ctx in
                guard let home = a.home, let x = home.hatchX, let door = home.doorY else {
                    if Brain.logging { print("    \(a.name) 没有小组件之家（关着、小组件不够分，或者还没认出来）"); fflush(stdout) }
                    return
                }
                // 先放到门下附近的地上
                let floor = ctx.world.visibleFrame(near: CGPoint(x: x, y: door - 1)).minY
                guard a.onGround, abs(a.pos.x - x) < 300 else {
                    a.place(at: CGPoint(x: x - 120, y: floor + 5))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.perform(scene: title, lead: a) }
                    return
                }
                if purpose == .sleep { a.needs.energy = min(a.needs.energy, 0.3) }
                // 家被窗口挡着就不表演（和真实情况一致）；MACLINGS_HOME_FORCE=1 时照样回家（自测用）
                let force = DevEnv["MACLINGS_HOME_FORCE"] == "1"
                guard force || home.visible(ctx.world) else {
                    if Brain.logging { print("    家被窗口挡着，不表演（挪开窗口再试）"); fflush(stdout) }
                    return
                }
                let act = GoHomeAction(purpose: purpose)
                act.ignoreCover = force
                a.brain.force(act, a, ctx)
            }
        }
        add("给家添一样装饰") { a, _, _ in
            if let h = a.home, let d = h.debugAddNext() {
                h.showOff(d)
                if Brain.logging { print("    \(a.name) 家里添了\(d.title)"); fflush(stdout) }
            }
        }
        add("降落伞") { a, _, ctx in
            let b = ctx.world.visibleFrame(near: a.pos)
            a.place(at: CGPoint(x: b.midX, y: b.maxY - 120))
            a.parachuting = true
        }
        add("坐在边上") { a, _, ctx in a.brain.force(SitEdgeAction(), a, ctx) }
        add("趴着往下看") { a, _, ctx in
            if case .window = a.support { a.brain.force(PeekOverAction(), a, ctx) }
        }
        add("站不稳") { a, _, ctx in a.brain.force(TeeterAction(dir: Bool.random() ? 1 : -1), a, ctx) }
        add("放到窗口边上") { a, _, ctx in
            // 丢到最前面那个能站的窗口的右边沿附近，配合 scripts/testwindow.swift shrink 测窗口缩小时站不稳
            guard let p = ctx.world.platforms.first else { return }
            a.place(at: CGPoint(x: p.maxX - a.metrics.bodyWidth * 0.3, y: p.y + 30))
        }
        add("把同伴推下窗口") { a, b, ctx in
            // 两只放到同一个窗口顶上：b 站在右边边上，a 在它左边一点
            guard let win = ctx.world.windows.first(where: { w in
                !ctx.world.stageThumbnails.contains(w.id) && w.frame.width > 400
                    && ctx.world.visibleFrame(near: w.frame.origin).maxX - w.frame.maxX > 150
            }) else { if Brain.logging { print("    没有右边留空的窗口") }; return }
            let f = win.frame
            b.place(at: CGPoint(x: f.maxX - b.metrics.bodyWidth * 0.6, y: f.maxY + 2))
            a.place(at: CGPoint(x: f.maxX - b.metrics.bodyWidth * 0.6 - 120, y: f.maxY + 2))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                guard a.session == nil, b.session == nil else { return }
                PushOffSession(a, b, edgeDir: 1).begin(key: "pushOff", ctx)
            }
        }
        add("从屏幕边探头串门") { a, _, ctx in
            // 模拟你切到了别的桌面、它过来串门（不真的切桌面，窗口也不改）
            a.brain.force(VisitSpaceAction(), a, ctx)
        }
        add("放到窗口侧边") { a, _, ctx in
            // 模拟用鼠标拎起来放到某个窗口的侧边旁边
            guard let win = ctx.world.windows.first(where: { !ctx.world.stageThumbnails.contains($0.id) && $0.frame.height > 300 }) else { return }
            let f = win.frame, half = a.metrics.bodyWidth / 2
            let left = f.minX - half > ctx.world.visibleFrame(near: f.origin).minX + 10
            a.place(at: CGPoint(x: left ? f.minX - half : f.maxX + half, y: f.midY))
            a.support = .air
            if !a.grabWindowSideIfNear() && Brain.logging { print("    没扒住"); fflush(stdout) }
        }
        add("捉迷藏") { [weak self] a, b, ctx in
            // 两只都得在地面上：不在就先放下来，落地后再开始
            guard a.onGround && b.onGround else {
                _ = self?.together(a, b, ctx, retry: "捉迷藏")
                return
            }
            guard let (win, x) = HideSeekSession.hidingSpot(for: a, ctx.world), b.onGround else {
                if Brain.logging {
                    print("    捉迷藏没开始：\(a.name) \(a.support) y=\(Int(a.pos.y))，\(b.name) \(b.support)；窗口：",
                          ctx.world.windows.map { "\($0.owner) y\(Int($0.frame.minY))-\(Int($0.frame.maxY))" })
                    fflush(stdout)
                }
                return
            }
            HideSeekSession(hider: a, seeker: b, window: win, spotX: x).begin(key: "hideSeek", ctx)
        }
        add("一起扑鼠标") { a, b, ctx in
            a.brain.force(ChaseCursorAction(), a, ctx)
            b.brain.force(ChaseCursorAction(), b, ctx)
        }
        add("晃鼠标的反应") { a, b, ctx in
            a.brain.force(CursorShakeReaction(), a, ctx)
            b.brain.force(CursorShakeReaction(), b, ctx)
        }
        // 0.5.0
        add("抓住光标挂着") { a, _, ctx in
            // 把光标放到它头顶上方一点再扑（光标在 500 点外它追不上）
            a.brain.force(ChaseCursorAction(grab: true), a, ctx)
        }
        add("踢图标") { [weak self] a, _, ctx in
            // 要 Finder 自动化权限（活泼等级选「大闹」时申请）；表演不看活泼等级
            guard DesktopIcons.shared.canMove else {
                RunLog.write("🎭 踢图标：还没有 Finder 自动化权限（活泼等级选「大闹」时会申请）")
                return
            }
            if let plan = KickIconAction.target(for: a, ctx.world) {
                kickShowRetried = false
                let act = KickIconAction(plan)
                act.ignoreMischief = true
                a.brain.force(act, a, ctx)
                return
            }
            // 放过一次还是没站到合适的图标上（落到别处了）：不再重放
            guard !kickShowRetried else {
                kickShowRetried = false
                RunLog.write("🎭 踢图标：没站到合适的图标上，算了")
                return
            }
            // 先放到一个图标上（优先旁边同一排有图标的），落稳了再踢
            let icons = DesktopIcons.shared.icons
            let paired = icons.first { m in icons.contains { $0.id != m.id && abs($0.frame.midY - m.frame.midY) < 12
                && (0..<90).contains(abs($0.frame.midX - m.frame.midX) - ($0.frame.width + m.frame.width) / 2) } }
            guard let me = paired ?? icons.first else {
                RunLog.write("🎭 踢图标：桌面上没有图标")
                return
            }
            kickShowRetried = true
            a.place(at: CGPoint(x: me.frame.midX, y: me.frame.maxY + 30))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.perform(scene: "踢图标", lead: a) }
        }
        add("推窗口") { [weak self] a, _, ctx in
            // 要辅助功能权限；表演不看活泼等级和冷却
            guard AXIsProcessTrusted() else {
                RunLog.write("🎭 推窗口：还没有辅助功能权限")
                return
            }
            if let (win, side, x) = NudgeWindowAction.target(for: a, ctx.world) {
                nudgeShowRetried = false
                a.brain.force(NudgeWindowAction(window: win, side: side, standX: x), a, ctx)
                return
            }
            guard !nudgeShowRetried else {
                nudgeShowRetried = false
                RunLog.write("🎭 推窗口：没找到够得着的窗口，算了")
                return
            }
            // 先放到地上一个窗口的侧边旁边（窗口要一直垂到宠物身子的高度，贴着屏幕底下的那种），落稳了再推
            let w = ctx.world
            let floorY = w.visibleFrame(near: a.pos).minY
            let half = a.metrics.bodyWidth * 0.5
            let wins = w.windows.filter { !w.stageThumbnails.contains($0.id) && $0.frame.width >= 300
                && $0.frame.minY < floorY + a.metrics.height * 0.5 }
            guard let win = wins.first else {
                RunLog.write("🎭 推窗口：没有垂到地面的窗口（把一个窗口拖到屏幕最下面再试）")
                return
            }
            nudgeShowRetried = true
            let screen = w.visibleFrame(near: a.pos)
            let x = win.frame.minX - half - 1 - half > screen.minX + 4 ? win.frame.minX - half - 30 : win.frame.maxX + half + 30
            a.place(at: CGPoint(x: x, y: floorY + 40))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.perform(scene: "推窗口", lead: a) }
        }
        add("涂鸦") { [weak self] a, b, ctx in
            guard let (side, x) = DoodleAction.target(for: a, ctx.world, reach: .infinity) else {
                _ = self?.together(a, b, ctx, retry: "涂鸦")
                return
            }
            a.brain.force(DoodleAction(side: side, targetX: x), a, ctx)
        }
        add("Dock 图标弹跳") { a, b, _ in
            // 假装有个 App 在宠物脚下的 Dock 位置启动
            DockReactions.appLaunched(iconX: a.pos.x + 30, pets: [a, b]) { [weak self] in self?.lastContext }
        }
        return list
    }
    #endif
}

// MARK: - 天气菜单（菜单栏里的全局项）

extension AppDelegate {
    func weatherMenu() -> NSMenuItem {
        let wx = Weather.shared
        let item = NSMenuItem(title: wx.summary, action: nil, keyEquivalent: "")
        let m = NSMenu()
        let on = ClosureMenuItem(title: "按天气换装") { wx.enabled.toggle() }
        on.state = wx.enabled ? .on : .off
        m.addItem(on)
        m.addItem(.separator())
        let cur = wx.city
        for c in Weather.presets {
            let it = ClosureMenuItem(title: c.name) { wx.city = c }
            it.state = c == cur ? .on : .off
            m.addItem(it)
        }
        if !Weather.presets.contains(cur) {
            let it = NSMenuItem(title: cur.name, action: nil, keyEquivalent: "")
            it.state = .on
            m.addItem(it)
        }
        m.addItem(ClosureMenuItem(title: "其他城市…") { Self.askCity() })
        m.addItem(.separator())
        let note = NSMenuItem(title: "天气数据来自 Open-Meteo，只发送城市的经纬度", action: nil, keyEquivalent: "")
        note.isEnabled = false
        m.addItem(note)
        item.submenu = m
        return item
    }

    /// 弹框输入城市名，用 Open-Meteo 地名搜索换成经纬度
    static func askCity() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "输入城市名"
        alert.informativeText = "中文、日文、英文都可以，例如：横滨、Kyoto、London"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        Weather.lookup(name) { city in
            if let city {
                Weather.shared.city = city
            } else {
                let a = NSAlert()
                a.messageText = "没有找到“\(name)”"
                a.runModal()
            }
        }
    }
}

#if DEBUG
/// 表演「踢图标」已经把宠物放到图标上重试过一次
private var kickShowRetried = false
private var nudgeShowRetried = false
#endif
