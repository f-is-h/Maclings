import AppKit
import ApplicationServices
import ServiceManagement

/// 食物的名字（和道具层画的四种食物对应）
enum Props {
    static var foodNames: [String] {
        [L("小鱼干", "Dried fish", "煮干し"), L("饭团", "Rice ball", "おにぎり"),
         L("草莓", "Strawberry", "いちご"), L("曲奇", "Cookie", "クッキー")]
    }
}

/// 公开的链接（关于、赞助、主页）
enum Links {
    static let website = URL(string: "https://maclings.fi5h.xyz")!
    static let github = URL(string: "https://github.com/f-is-h/Maclings")!
    static let releases = URL(string: "https://github.com/f-is-h/Maclings/releases")!
    static let issues = URL(string: "https://github.com/f-is-h/Maclings/issues")!
    static func sponsor(_ placement: String) -> URL {
        URL(string: "https://github.com/sponsors/f-is-h?frequency=one-time&metadata_project=maclings&metadata_source=app&metadata_placement=\(placement)")!
    }
}

extension AppDelegate {
    // MARK: - 菜单栏菜单（menuNeedsUpdate 每次打开时调用）

    func buildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let here = pets.filter { Spaces.shared.isActive($0) }

        // 每只宠物一个子菜单（和右键菜单一样）：它躲在窗口后面、飘在天上时也能照顾到
        for pet in pets {
            let it = NSMenuItem(title: pet.name, action: nil, keyEquivalent: "")
            it.submenu = petMenu(pet, header: false)
            if !Spaces.shared.isActive(pet) { it.title += L("（在别的桌面）", " (on another desktop)", "（別のデスクトップ）") }
            menu.addItem(it)
        }
        if here.count > 1 {
            let all = NSMenuItem(title: L("照顾大家", "Care for everyone", "みんなのお世話"), action: nil, keyEquivalent: "")
            let m = NSMenu()
            m.addItem(ClosureMenuItem(title: L("分零食", "Hand out snacks", "おやつを配る")) { [weak self] in
                guard let self else { return }
                for p in self.pets where Spaces.shared.isActive(p) { self.care(p, EatAction(kind: .random(in: 0..<Props.foodNames.count))) }
            })
            m.addItem(ClosureMenuItem(title: L("一起喂水", "Water for everyone", "みんなにお水")) { [weak self] in
                guard let self else { return }
                for p in self.pets where Spaces.shared.isActive(p) { self.care(p, DrinkAction()) }
            })
            m.addItem(ClosureMenuItem(title: L("一起洗澡", "Bath time for everyone", "みんなでお風呂")) { [weak self] in
                guard let self else { return }
                for p in self.pets where Spaces.shared.isActive(p) { self.care(p, BathAction()) }
            })
            all.submenu = m
            menu.addItem(all)
        }
        if pets.isEmpty {
            let empty = NSMenuItem(title: L("桌面上没有宠物，从下面“休息中的宠物”叫它们出来吧", "No pets on the desktop. Bring them out from “Resting pets” below.",
                                            "デスクトップにペットがいません。下の「休憩中のペット」から呼び出せます"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        menu.addItem(ClosureMenuItem(title: L("翻译器…", "Translator…", "翻訳機…")) { [weak self] in self?.showTranslator() })
        menu.addItem(.separator())

        if !pets.isEmpty {
            let gather = ClosureMenuItem(title: L("把大家叫到这里", "Bring everyone over here", "みんなをここに呼ぶ")) { [weak self] in
                guard let self else { return }
                // 多桌面：顺便把家搬到你现在这个桌面，留在别的桌面上的也一起叫过来
                Spaces.shared.gatherHere()
                for pet in self.pets { self.drop(pet) }
            }
            gather.toolTip = L("找不到它们的时候用：躲在窗口后面、跑到别的桌面或别的屏幕上的，都会从这块屏幕上方掉下来。",
                               "For when you can't find them: pets hiding behind windows or off on another desktop or display drop in from the top of this screen.",
                               "見つからないときに。ウィンドウの裏や別のデスクトップ・別の画面にいる子も、この画面の上から降ってきます。")
            menu.addItem(gather)
        }
        if let resting = restingMenu() { menu.addItem(resting) }
        menu.addItem(adoptMenu())
        menu.addItem(.separator())

        let quiet = ClosureMenuItem(title: L("安静模式", "Quiet mode", "おとなしくモード")) { [weak self] in self?.quietMode.toggle() }
        quiet.state = quietMode ? .on : .off
        quiet.toolTip = L("不出声、不爬上爬下、不捣乱，多睡觉。开会时会自动安静。",
                          "No sounds, no climbing, no mischief, more naps. Turns on by itself during meetings.",
                          "音を出さず、よじ登らず、いたずらもせず、よく寝ます。会議中は自動でおとなしくなります。")
        menu.addItem(quiet)
        menu.addItem(mischiefMenu())
        menu.addItem(soundMenu())
        menu.addItem(weatherMenu())
        menu.addItem(moreSettingsMenu())
        #if DEBUG
        if pets.count >= 2 { menu.addItem(showOffMenu()) }
        menu.addItem(pixelArtMenu())
        #endif
        menu.addItem(.separator())

        if Updater.shared.isAvailable {
            let up = NSMenuItem(title: L("检查更新…", "Check for Updates…", "アップデートを確認…"), action: #selector(checkForUpdates(_:)), keyEquivalent: "")
            up.target = self
            menu.addItem(up)
        }
        let about = NSMenuItem(title: L("关于 Maclings", "About Maclings", "Maclings について"), action: #selector(showAbout(_:)), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let sponsorText = L("赞助 Maclings", "Sponsor Maclings", "Maclings を応援する")
        let sponsor = ClosureMenuItem(title: sponsorText + " ♥") { NSWorkspace.shared.open(Links.sponsor("menu")) }
        // 红心：attributedTitle 负责显示，title 留给无障碍和键入选择
        let st = NSMutableAttributedString(string: sponsorText + " ", attributes: [.font: NSFont.menuFont(ofSize: 0)])
        st.append(NSAttributedString(string: "♥", attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.systemRed]))
        sponsor.attributedTitle = st
        menu.addItem(sponsor)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("退出 Maclings", "Quit Maclings", "Maclings を終了"), action: #selector(quitFromMenu(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// 原来"领养 / 叫回"放在一个子菜单里，不好懂：拆成两项。
    /// "休息中的宠物"只在有宠物被收起来（"让 X 先去休息"）时出现，叫出来的是原来那只；"领养新宠物"是多一只从零长大的
    private func restingMenu() -> NSMenuItem? {
        let away = store.pets.filter { !$0.isActive }
        guard !away.isEmpty else { return nil }
        let item = NSMenuItem(title: L("休息中的宠物", "Resting pets", "休憩中のペット"), action: nil, keyEquivalent: "")
        let sm = NSMenu()
        for m in away {
            let name = m.identity.name
            let one = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            let om = NSMenu()
            om.addItem(ClosureMenuItem(title: L("叫 \(name) 出来玩", "Bring \(name) back out", "\(name) を呼び出す")) { [weak self] in self?.bringOut(m) })
            om.addItem(.separator())
            let free = ClosureMenuItem(title: L("放生 \(name)…", "Release \(name)…", "\(name) を野に放す…")) { [weak self] in self?.confirmRelease(m) }
            free.toolTip = L("和它说再见。它的记忆和成长记录会一起删掉。", "Say goodbye. Its memories and growth records are deleted.", "お別れします。思い出と成長の記録も消えます。")
            om.addItem(free)
            one.submenu = om
            sm.addItem(one)
        }
        item.submenu = sm
        return item
    }

    /// 放生前确认一次：数据直接删除，放生后找不回来
    private func confirmRelease(_ m: PetMemory) {
        let name = m.identity.name
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L("要放生 \(name) 吗？", "Release \(name)?", "\(name) を野に放しますか？")
        a.informativeText = L("\(name) 会离开，它的记忆和成长记录会一起删掉，放生后就找不回来了。",
                              "\(name) will leave, and its memories and growth records will be deleted. This can't be undone.",
                              "\(name) はいなくなり、思い出と成長の記録も消えます。あとから取り戻すことはできません。")
        a.alertStyle = .warning
        a.addButton(withTitle: L("放生", "Release", "野に放す"))
        a.addButton(withTitle: L("再想想", "Not now", "やめておく"))
        a.buttons.first?.hasDestructiveAction = true
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let why: String
        switch store.release(id: m.id) {
        case .released:
            // 手动复制出两只同 id 时，另一只还在：家和桌面记录留给它
            if store.memory(id: m.id) == nil {
                Homes.shared.forget(m.id)
                Spaces.shared.forget(m.id)
            }
            RunLog.write("🕊️ 放生了 \(name)（数据已删除）")
            return
        case .notFound:
            why = L("\(name) 已经不在了。", "\(name) is already gone.", "\(name) はもういません。")
        case .active:
            why = L("\(name) 现在在桌面上。先让它去休息，再放生。", "\(name) is out on the desktop. Let it take a break first, then release it.",
                    "\(name) は今デスクトップにいます。先にひと休みさせてから野に放してください。")
        case .readOnly:
            why = L("宠物的数据来自更新的 Maclings，这次只读，不能改动。请安装最新版本。",
                    "Your pets' data is from a newer Maclings, so it's read-only this time. Please install the latest version.",
                    "ペットのデータは新しい Maclings のもので、今回は読み取り専用です。最新版をインストールしてください。")
        case .failed:
            why = L("它的数据没能删除，所以什么都没改。", "Its data couldn't be deleted, so nothing was changed.", "データを削除できなかったため、何も変更していません。")
        }
        RunLog.write("⚠️ 没能放生 \(name)")
        let e = NSAlert()
        e.messageText = L("没能放生 \(name)", "Couldn't release \(name)", "\(name) を野に放せませんでした")
        e.informativeText = why
        e.runModal()
    }

    private func adoptMenu() -> NSMenuItem {
        let add = NSMenuItem(title: L("领养新宠物", "Adopt a new pet", "新しいペットを迎える"), action: nil, keyEquivalent: "")
        let addMenu = NSMenu()
        for species in SpeciesRegistry.all {
            let n = species.displayName
            let it = ClosureMenuItem(title: L("再领养一只 \(n)", "Another \(n)", "\(n) をもう1匹")) { [weak self] in self?.adopt(species) }
            it.toolTip = L("多一只全新的 \(n)，从零开始长大。原来的宠物都还在。",
                           "A brand-new \(n) that grows up from scratch. Your other pets stay.",
                           "まっさらな \(n) がもう1匹。ゼロから育ちます。今いるペットはそのままです。")
            addMenu.addItem(it)
        }
        add.submenu = addMenu
        return add
    }

    private func moreSettingsMenu() -> NSMenuItem {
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
                                 L("看清前台调度的缩略图（截图不保存）", "see Stage Manager thumbnails clearly (nothing is saved)", "ステージマネージャのサムネイルを見分ける（保存しません）"),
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

    // MARK: - 每只宠物的右键菜单：照顾、档案、日记（debug 编译里还有摸头、睡觉、做动作、表演）

    /// header：第一行加粗显示名字（右键菜单用；菜单栏里当子菜单时父项已经是名字了）
    func petMenu(_ pet: Pet, header: Bool = true) -> NSMenu {
        let m = NSMenu()
        if header {
            // 第一行是名字：同一个物种有好几只时靠它分辨
            let title = NSMenuItem(title: pet.name, action: nil, keyEquivalent: "")
            title.attributedTitle = NSAttributedString(string: pet.name, attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
            title.isEnabled = false
            m.addItem(title)
        }
        if let mem = pet.memory {
            let c = mem.care
            let f = Int(c.fullness * 100), h = Int(c.hydration * 100), cl = Int(c.cleanliness * 100)
            let status = L("饱 \(f)% · 不渴 \(h)% · 干净 \(cl)%", "Full \(f)% · Watered \(h)% · Clean \(cl)%", "おなか \(f)% · のど \(h)% · きれい \(cl)%")
            let info = NSMenuItem(title: status, action: nil, keyEquivalent: "")
            info.isEnabled = false
            m.addItem(info)
            m.addItem(.separator())
        }
        let food = NSMenuItem(title: L("喂零食", "Give a snack", "おやつをあげる"), action: nil, keyEquivalent: "")
        let foodMenu = NSMenu()
        for (k, name) in Props.foodNames.enumerated() {
            foodMenu.addItem(ClosureMenuItem(title: name) { [weak self, weak pet] in
                guard let pet else { return }
                self?.care(pet, EatAction(kind: k))
            })
        }
        food.submenu = foodMenu
        m.addItem(food)
        m.addItem(ClosureMenuItem(title: L("喂水", "Give water", "お水をあげる")) { [weak self, weak pet] in
            guard let pet else { return }
            self?.care(pet, DrinkAction())
        })
        m.addItem(ClosureMenuItem(title: L("洗澡", "Give a bath", "お風呂に入れる")) { [weak self, weak pet] in
            guard let pet else { return }
            self?.care(pet, BathAction())
        })
        m.addItem(.separator())
        m.addItem(ClosureMenuItem(title: L("成长档案…", "Profile…", "成長の記録…")) { [weak self, weak pet] in
            guard let pet else { return }
            self?.showProfile(pet)
        })
        m.addItem(ClosureMenuItem(title: L("日记…", "Diary…", "日記…")) { [weak self, weak pet] in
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
        // 不叫"回家"：小组件之家里的"回家睡觉"才是回家。这里是从桌面上收起来，记忆都在，随时能叫回来
        let rest = ClosureMenuItem(title: L("让 \(pet.name) 先去休息（收起来）", "Let \(pet.name) take a break (hide)", "\(pet.name) をひと休みさせる（しまう）")) { [weak pet] in
            guard let pet else { return }
            pet.onRemove?(pet)
        }
        rest.toolTip = L("从桌面上收起来，记忆都还在。想它了，从菜单栏“休息中的宠物”叫它出来。",
                         "Takes it off the desktop. Its memories stay; bring it back any time from “Resting pets” in the menu bar.",
                         "デスクトップからしまいます。思い出は残ります。メニューバーの「休憩中のペット」からいつでも呼び出せます。")
        m.addItem(rest)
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

    /// 照顾：宠物站稳了才能吃喝洗澡；正在和同伴做事时先打断。
    /// 在空中、坐在鼻涕泡上飘着、被拎着：先叫下来（戳破泡泡），等落了地再做，最多等 8 秒
    func care(_ pet: Pet, _ action: PetAction) {
        guard pet.isAlive else { return }
        // 每只宠物同时只等一件照顾：在空中连点几次，落地后只做最后点的那一件
        let token = UUID()
        pendingCare[ObjectIdentifier(pet)] = token
        careStep(pet, action, token, tries: 0)
    }

    private func careStep(_ pet: Pet, _ action: PetAction, _ token: UUID, tries: Int) {
        let id = ObjectIdentifier(pet)
        guard pendingCare[id] == token else { return }
        guard pet.isAlive else { pendingCare[id] = nil; return }
        if !pet.isGrounded || pet.isCarried {
            if tries == 0 { pet.popBubble() }
            guard tries < 16 else { pendingCare[id] = nil; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak pet] in
                guard let self else { return }
                guard let pet, self.pets.contains(where: { $0 === pet }) else { self.pendingCare[id] = nil; return }
                self.careStep(pet, action, token, tries: tries + 1)
            }
            return
        }
        pendingCare[id] = nil
        pet.session?.end()
        pet.brain.force(action, pet, lastContext)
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

    /// 前台调度缩略图的真实斜边要截图才量得出来，需要屏幕录制权限。默认关，用户打开时才申请
    func stageMenuItem() -> NSMenuItem {
        let c = StageCalibrator.shared
        var title = L("让宠物看清前台调度的缩略图", "Let pets see Stage Manager thumbnails", "ステージマネージャのサムネイルを見分ける")
        if c.enabled && !c.hasPermission { title += L("（等待屏幕录制权限）", " (waiting for Screen Recording)", "（画面収録の許可待ち）") }
        let it = ClosureMenuItem(title: title) {
            if c.enabled { c.enabled = false } else { c.enable() }
        }
        it.state = c.enabled ? .on : .off
        it.toolTip = L("需要屏幕录制权限：只截前台调度缩略图那一小块，用来量出它斜着的顶边，让宠物站得更准。截图不保存、不上传。",
                       "Needs Screen Recording: it only captures the small Stage Manager strip to measure the slanted thumbnail tops so pets stand on them properly. Nothing is saved or uploaded.",
                       "画面収録が必要です：ステージマネージャの小さな領域だけを撮って、斜めのサムネイルの上辺を測り、ペットがきちんと立てるようにします。保存もアップロードもしません。")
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
        let on = ClosureMenuItem(title: L("按天气换装", "Dress for the weather", "天気に合わせて着替える")) { wx.enabled.toggle() }
        on.state = wx.enabled ? .on : .off
        m.addItem(on)
        m.addItem(.separator())
        let cur = wx.city
        for c in Weather.presets {
            let it = ClosureMenuItem(title: Weather.displayName(c)) { wx.city = c }
            it.state = c == cur ? .on : .off
            m.addItem(it)
        }
        if !Weather.presets.contains(cur) {
            let it = NSMenuItem(title: cur.name, action: nil, keyEquivalent: "")
            it.state = .on
            m.addItem(it)
        }
        m.addItem(ClosureMenuItem(title: L("其他城市…", "Other city…", "ほかの都市…")) { Self.askCity() })
        m.addItem(.separator())
        let note = NSMenuItem(title: L("天气数据来自 Open-Meteo，只发送城市的经纬度", "Weather from Open-Meteo. Only the city's coordinates are sent.",
                                       "天気は Open-Meteo から。送るのは都市の緯度経度だけです"), action: nil, keyEquivalent: "")
        note.isEnabled = false
        m.addItem(note)
        item.submenu = m
        return item
    }

    /// 弹框输入城市名，用 Open-Meteo 地名搜索换成经纬度
    static func askCity() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("输入城市名", "Enter a city", "都市名を入力")
        alert.informativeText = L("中文、日文、英文都可以，例如：横滨、Kyoto、London", "Any language works, e.g. Yokohama, 京都, London",
                                  "日本語・英語・中国語どれでも OK。例：横浜、Kyoto、London")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: L("确定", "OK", "OK"))
        alert.addButton(withTitle: L("取消", "Cancel", "キャンセル"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        Weather.lookup(name) { result in
            switch result {
            case .found(let city):
                Weather.shared.city = city
            case .notFound, .failed:
                let a = NSAlert()
                if case .failed = result {
                    a.messageText = L("没能连上天气服务", "Couldn't reach the weather service", "天気サービスにつながりませんでした")
                    a.informativeText = L("检查一下网络，过一会儿再试。", "Check your connection and try again in a bit.", "ネットワークを確認して、少ししてからもう一度どうぞ。")
                } else {
                    a.messageText = L("没有找到“\(name)”", "Couldn't find “\(name)”", "「\(name)」が見つかりませんでした")
                }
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
