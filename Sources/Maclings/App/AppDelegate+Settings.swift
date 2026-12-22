// 设置类菜单：更多设置、关于和更新、开机启动和语言、系统权限、窗口、声音、活泼等级、小组件之家
import AppKit
import ApplicationServices
import ServiceManagement

extension AppDelegate {
    func moreSettingsMenu() -> NSMenuItem {
        let item = NSMenuItem(title: L("更多设置", "More settings", "その他の設定"), action: nil, keyEquivalent: "")
        let m = NSMenu()
        m.addItem(loginItem())
        m.addItem(languageMenu())
        m.addItem(.separator())
        m.addItem(homeMenuItem())
        let homeOnly = ClosureMenuItem(title: L("每个桌面住各自的宠物（切过去会来串门）", "Each desktop has its own pets (they visit when you switch)",
                                                "デスクトップごとに別のペット（切り替えると遊びに来ます）")) { Spaces.shared.enabled.toggle() }
        homeOnly.state = Spaces.shared.enabled ? .on : .off
        m.addItem(homeOnly)
        m.addItem(stageMenuItem())
        m.addItem(.separator())
        m.addItem(permissionsMenu())
        m.addItem(ClosureMenuItem(title: L("在 Finder 中显示宠物的数据", "Show pet data in Finder", "ペットのデータを Finder で表示")) { [weak self] in
            guard let self else { return }
            NSWorkspace.shared.activateFileViewerSelecting([self.store.root])
        })
        if Updater.shared.isAvailable {
            let auto = ClosureMenuItem(title: L("自动检查更新", "Check for updates automatically", "自動でアップデートを確認")) {
                Updater.shared.automaticallyChecks.toggle()
            }
            auto.state = Updater.shared.automaticallyChecks ? .on : .off
            m.addItem(auto)
        }
        item.submenu = m
        return item
    }

    // MARK: - 关于、更新

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSMutableAttributedString()
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        func add(_ s: String, link: URL? = nil, secondary: Bool = false, color: NSColor? = nil) {
            var a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: center,
                                                    .foregroundColor: color ?? (secondary ? NSColor.secondaryLabelColor : NSColor.labelColor)]
            if let link { a[.link] = link }
            credits.append(NSAttributedString(string: s, attributes: a))
        }
        add(L("两只住进你 Mac 里的小宠物。没什么用，这就是重点。\n\n", "Two tiny pets that moved into your Mac.\nThey don't do anything useful. That's sort of the point.\n\n",
              "Mac に住みついた小さなペットたち。\n役には立ちません。そこがいいところ。\n\n"))
        add(L("网站", "Website", "ウェブサイト"), link: Links.website)
        add("  ·  ")
        add("GitHub", link: Links.github)
        add("  ·  ")
        add(L("反馈问题", "Report an issue", "不具合を報告"), link: Links.issues)
        add("  ·  ")
        // 链接文字会被系统染成链接色，红心单独放在链接外面
        add(L("赞助", "Sponsor", "応援する"), link: Links.sponsor("about"))
        add(" ♥", color: .systemRed)
        add("\n\n")
        add(L("宠物的成长记录存在：\n", "Your pets' memories live in:\n", "ペットの思い出の保存場所：\n"), secondary: true)
        add((store.root.path as NSString).abbreviatingWithTildeInPath + "\n\n", secondary: true)
        add(L("粉丝作品。Clawd 属于 Anthropic，Codex 属于 OpenAI，本项目和两家公司都没有关系。",
              "A fan project. Clawd belongs to Anthropic and Codex belongs to OpenAI. Not affiliated with either company.",
              "ファン作品です。Clawd は Anthropic、Codex は OpenAI のキャラクターで、本プロジェクトは両社と関係ありません。"), secondary: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc func checkForUpdates(_ sender: Any?) { Updater.shared.check(sender) }

    // MARK: - 开机启动、语言

    /// 登录时启动（SMAppService.mainApp，系统设置的"登录项"里能看到）
    private func loginItem() -> NSMenuItem {
        let svc = SMAppService.mainApp
        let it = ClosureMenuItem(title: L("登录时启动", "Open at login", "ログイン時に開く")) {
            do {
                switch svc.status {
                case .enabled: try svc.unregister()
                case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
                default: try svc.register()
                }
            } catch {
                NSApp.activate(ignoringOtherApps: true)
                let a = NSAlert()
                a.messageText = L("没能设置登录时启动", "Couldn't set Maclings to open at login", "ログイン時に開く設定ができませんでした")
                a.informativeText = L("可以在“系统设置 → 通用 → 登录项”里手动添加 Maclings。",
                                      "You can add Maclings yourself in System Settings → General → Login Items.",
                                      "「システム設定 → 一般 → ログイン項目」で Maclings を追加できます。") + "\n\n" + error.localizedDescription
                a.runModal()
            }
        }
        switch svc.status {
        case .enabled: it.state = .on
        case .requiresApproval:
            it.state = .mixed
            it.title += L("（等你在系统设置里同意）", " (approve in System Settings)", "（システム設定で許可してください）")
        default: it.state = .off
        }
        return it
    }

    private func languageMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Language / 语言 / 言語", action: nil, keyEquivalent: "")
        let m = NSMenu()
        let auto = ClosureMenuItem(title: L("跟随系统", "Same as system", "システムに合わせる") + "（\(Lang.system.nativeName)）") {
            Lang.override = nil
        }
        auto.state = Lang.override == nil ? .on : .off
        m.addItem(auto)
        m.addItem(.separator())
        for l in Lang.allCases {
            let it = ClosureMenuItem(title: l.nativeName) { Lang.override = l }
            it.state = Lang.override == l ? .on : .off
            m.addItem(it)
        }
        item.submenu = m
        return item
    }

    // MARK: - 系统权限

    private func permissionsMenu() -> NSMenuItem {
        let perm = NSMenuItem(title: L("系统权限", "Permissions", "システムの権限"), action: nil, keyEquivalent: "")
        let m = NSMenu()
        let note = NSMenuItem(title: L("都是可选的：不给也能玩，给了会多一些花样", "All optional. They play fine without these; each one unlocks a few extra tricks.",
                                       "どれも任意です。なくても遊べて、許可すると少し芸が増えます"), action: nil, keyEquivalent: "")
        note.isEnabled = false
        m.addItem(note)
        m.addItem(.separator())
        m.addItem(permissionItem(L("辅助功能", "Accessibility", "アクセシビリティ"),
                                 L("推一下窗口、打字时凑到光标旁边", "nudge windows, sit by your text cursor", "ウインドウを押す、文字カーソルのそばに座る"),
                                 granted: Permissions.accessibility, request: Permissions.requestAccessibility))
        m.addItem(permissionItem(L("输入监控", "Input Monitoring", "入力監視"),
                                 L("你打字时过来看（只记节奏，不记按了什么）", "come watch you type (rhythm only, never which keys)", "タイプ中に見に来る（リズムだけ、キーは記録しません）"),
                                 granted: Permissions.inputMonitoring, request: Permissions.requestInputMonitoring))
        m.addItem(permissionItem(L("屏幕录制", "Screen Recording", "画面収録"),
                                 L("看清台前调度的缩略图（截图不保存）", "see Stage Manager thumbnails clearly (nothing is saved)", "ステージマネージャのサムネイルを見分ける（保存しません）"),
                                 granted: Permissions.screenRecording, request: Permissions.requestScreenRecording))
        m.addItem(permissionItem(L("自动化（Finder）", "Automation (Finder)", "オートメーション（Finder）"),
                                 L("活泼等级「大闹」时推桌面图标，推完推回去", "push desktop icons at the Wild level, then put them back", "「大あばれ」レベルでデスクトップのアイコンを押して戻す"),
                                 granted: DesktopIcons.shared.canMove, request: { DesktopIcons.shared.requestPermission() }))
        m.addItem(.separator())
        m.addItem(ClosureMenuItem(title: L("一次申请全部", "Request all at once", "まとめて許可を求める")) {
            Permissions.requestAll()
            DesktopIcons.shared.requestPermission()
        })
        perm.submenu = m
        return perm
    }

    private func permissionItem(_ name: String, _ use: String, granted: Bool, request: @escaping () -> Void) -> NSMenuItem {
        let state = granted ? L("已授权", "allowed", "許可済み") : L("点击申请", "click to request", "クリックで申請")
        let item = ClosureMenuItem(title: "\(name)：\(state)") { if !granted { request() } }
        item.toolTip = use
        item.state = granted ? .on : .off
        // 用途写在第二行，不用把鼠标停上去才知道
        let text = NSMutableAttributedString(string: "\(name) — \(state)\n", attributes: [.font: NSFont.menuFont(ofSize: 0)])
        text.append(NSAttributedString(string: use, attributes: [.font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
        item.attributedTitle = text
        return item
    }

    // MARK: - 窗口

    func showTranslator() {
        let w = window("translator", title: L("翻译器", "Translator", "翻訳機"), size: CGSize(width: 520, height: 600))
        w.show(InfoPages.translator(), scrollToEnd: true)
        ChatLog.shared.onAppend = { [weak w] _ in w?.update(InfoPages.translator(), scrollToEnd: true) }
    }

    func showProfile(_ pet: Pet) {
        window("profile-\(pet.id)", title: L("\(pet.name) 的成长档案", "\(pet.name)'s profile", "\(pet.name) の成長の記録")).show(InfoPages.profile(pet))
    }

    func showDiary(_ pet: Pet) {
        guard let mem = pet.memory else { return }
        // 今天还没过完：先给一篇预览
        let preview = DiaryWriter.compose(name: pet.name, day: diaryDay + L("（今天，还没写完）", " (today, still writing)", "（今日・書きかけ）"), today: mem.stats,
                                          base: diaryBase[mem.id] ?? mem.stats, care: mem.care,
                                          milestones: mem.milestones(onDay: diaryDay))
        let text = NSMutableAttributedString(attributedString: InfoPages.diary(pet))
        var t = RichText()
        t.heading(preview.day)
        t.mono(preview.text)
        t.line(preview.translation)
        text.append(t.out)
        window("diary-\(pet.id)", title: L("\(pet.name) 的日记", "\(pet.name)'s diary", "\(pet.name) の日記")).show(text)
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
        let item = NSMenuItem(title: L("声音", "Sound", "サウンド"), action: nil, keyEquivalent: "")
        let m = NSMenu()
        let e = SoundEngine.shared
        let on = ClosureMenuItem(title: L("开启声音", "Sound on", "音を出す")) { e.enabled.toggle() }
        on.state = e.enabled ? .on : .off
        m.addItem(on)
        m.addItem(.separator())
        for (name, v) in [(L("很小声", "Very quiet", "とても小さく"), Float(0.015)), (L("小声", "Quiet", "小さく"), 0.05),
                          (L("中等", "Medium", "ふつう"), 0.15), (L("大声", "Loud", "大きく"), 0.4)] {
            let it = ClosureMenuItem(title: name) { e.volume = v }
            it.state = abs(e.volume - v) < 0.01 ? .on : .off
            m.addItem(it)
        }
        item.submenu = m
        return item
    }

    // MARK: - 活泼等级

    func mischiefMenu() -> NSMenuItem {
        let item = NSMenuItem(title: L("活泼等级", "Mischief level", "やんちゃ度"), action: nil, keyEquivalent: "")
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

    // MARK: - 小组件之家

    /// 让宠物把桌面上的一个小组件当家（门和装饰挂在小组件下沿）。默认开
    func homeMenuItem() -> NSMenuItem {
        let n = Homes.shared.totalDecor
        let base = L("小组件之家", "Widget homes", "ウィジェットのおうち")
        let title = n > 0 ? base + L("（已经挂了 \(n) 样）", " (\(n) decorations so far)", "（飾り \(n) 個）") : base
        let it = ClosureMenuItem(title: title) { [weak self] in
            Homes.enabled.toggle()
            // 关掉时在家里的先出来
            if !Homes.enabled { self?.pets.forEach { if $0.atHome || $0.ropeX != nil { $0.brain.cancel($0) } } }
        }
        it.state = Homes.enabled ? .on : .off
        it.toolTip = L("每只宠物各把桌面上的一个小组件当家：门开在小组件下沿，顺着绳梯爬上去睡觉，每天往家外面挂一样装饰。小组件或下面的装饰被窗口挡住时不回家。",
                       "Each pet moves into one of your desktop widgets: a door under the widget, a rope ladder up to bed, and a new decoration every day. They skip going home when a window covers it.",
                       "ペットがそれぞれデスクトップのウィジェットをおうちにします。ウィジェットの下にドア、なわばしごで登って寝て、毎日ひとつ飾りが増えます。ウインドウで隠れているときは帰りません。")
        return it
    }

    // MARK: - 权限

    /// 台前调度缩略图的真实斜边要截图才量得出来，需要屏幕录制权限。默认关，用户打开时才申请
    func stageMenuItem() -> NSMenuItem {
        let c = StageCalibrator.shared
        var title = L("让宠物看清台前调度的缩略图", "Let pets see Stage Manager thumbnails", "ステージマネージャのサムネイルを見分ける")
        if c.enabled && !c.hasPermission { title += L("（等待屏幕录制权限）", " (waiting for Screen Recording)", "（画面収録の許可待ち）") }
        let it = ClosureMenuItem(title: title) {
            if c.enabled { c.enabled = false } else { c.enable() }
        }
        it.state = c.enabled ? .on : .off
        it.toolTip = L("需要屏幕录制权限：只截台前调度缩略图那一小块，用来量出它斜着的顶边，让宠物站得更准。截图不保存、不上传。",
                       "Needs Screen Recording: it only captures the small Stage Manager strip to measure the slanted thumbnail tops so pets stand on them properly. Nothing is saved or uploaded.",
                       "画面収録が必要です：ステージマネージャの小さな領域だけを撮って、斜めのサムネイルの上辺を測り、ペットがきちんと立てるようにします。保存もアップロードもしません。")
        return it
    }
}
