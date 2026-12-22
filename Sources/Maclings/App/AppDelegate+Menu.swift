// 菜单栏菜单，以及领养、休息中的宠物、放生
import AppKit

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
}
