import AppKit

/// 食物的名字（和道具层画的四种食物对应）
enum Props {
    static let foodNames = ["小鱼干", "饭团", "草莓", "曲奇"]
}

extension AppDelegate {
    // MARK: - 每只宠物的菜单：照顾、档案、日记

    func petMenu(_ pet: Pet) -> NSMenuItem {
        let item = NSMenuItem(title: pet.name, action: nil, keyEquivalent: "")
        let m = NSMenu()
        if let mem = pet.memory {
            let c = mem.care
            let status = String(format: "饱 %d%% · 不渴 %d%% · 干净 %d%%", Int(c.fullness * 100), Int(c.hydration * 100), Int(c.cleanliness * 100))
            let info = NSMenuItem(title: status, action: nil, keyEquivalent: "")
            info.isEnabled = false
            m.addItem(info)
            m.addItem(.separator())
        }
        if DebugMode.enabled {
            m.addItem(ClosureMenuItem(title: "摸摸头（调试）") { [weak pet] in pet?.react(.petted, 1.6); pet?.pettedAccum += 1.6 })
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
        m.addItem(.separator())
        m.addItem(ClosureMenuItem(title: "送 \(pet.name) 回家") { [weak pet] in
            guard let pet else { return }
            pet.onRemove?(pet)
        })
        item.submenu = m
        return item
    }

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
                                          base: diaryBase[mem.id] ?? mem.stats, care: mem.care)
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
                                        base: diaryBase[mem.id] ?? mem.stats, care: mem.care)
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

    // MARK: - 表演：直接触发各种场景（看效果、调试用）

    func showOffMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "表演", action: nil, keyEquivalent: "")
        let m = NSMenu()
        for (title, _) in showOffScenes() {
            m.addItem(ClosureMenuItem(title: title) { [weak self] in self?.perform(scene: title) })
        }
        item.submenu = m
        return item
    }

    func perform(scene title: String) {
        guard pets.count >= 2, let run = showOffScenes().first(where: { $0.0 == title })?.1 else { return }
        let a = pets[0], b = pets[1]
        for p in [a, b] {
            p.session?.end()
            // 先叫醒、从鼻涕泡上下来，再表演
            if p.support == .floating { p.popBubble() }
            if p.isSleeping { p.brain.cancel(p) }
        }
        if Brain.logging { print("==== 表演：\(title)"); fflush(stdout) }
        run(a, b, lastContext)
    }

    /// 调试模式 BYTELINGS_DEMO=1：每隔一段时间自动表演下一个场景
    func startDemoIfRequested() {
        guard DebugMode.enabled, ProcessInfo.processInfo.environment["BYTELINGS_DEMO"] != nil else { return }
        var scenes = showOffScenes().map(\.0)
        if let only = ProcessInfo.processInfo.environment["BYTELINGS_DEMO_SCENES"] {
            let want = only.split(separator: ",").map(String.init)
            scenes = scenes.filter { want.contains($0) }
        }
        var i = 0
        Timer.scheduledTimer(withTimeInterval: 22, repeats: true) { [weak self] _ in
            self?.perform(scene: scenes[i % scenes.count])
            i += 1
        }
    }

    func showOffScenes() -> [(String, (Pet, Pet, BrainContext) -> Void)] {
        var list: [(String, (Pet, Pet, BrainContext) -> Void)] = []
        func add(_ title: String, _ run: @escaping (Pet, Pet, BrainContext) -> Void) { list.append((title, run)) }
        add("聊天") { a, b, ctx in ChatSession(a, b, context: .idle).begin(key: "chat", ctx) }
        add("邀请一起玩") { a, b, ctx in ChatSession(a, b, context: .invite(.play)).begin(key: "chat", ctx) }
        add("吵架") { a, b, ctx in
            ChatSession(a, b, context: .idle, seed: Utterance(act: .insult, topic: .fight, mood: -3, intensity: 3)).begin(key: "chat", ctx)
        }
        add("打架") { a, b, ctx in FightSession(a, b).begin(key: "fight", ctx) }
        add("生闷气") { a, b, ctx in SulkSession(a, b).begin(key: "sulk", ctx) }
        add("背人") { a, b, ctx in PiggybackSession(rider: a, carrier: b).begin(key: "piggyback", ctx) }
        add("叠罗汉") { a, b, ctx in StackSession(climber: a, base: b).begin(key: "stack", ctx) }
        add("模仿") { a, b, ctx in ImitateSession(imitator: b, model: a).begin(key: "imitate", ctx) }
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
        add("晃鼠标的反应") { a, b, ctx in
            a.brain.force(CursorShakeReaction(), a, ctx)
            b.brain.force(CursorShakeReaction(), b, ctx)
        }
        return list
    }
}
