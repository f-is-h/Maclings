// 每只宠物的右键菜单和照顾
import AppKit

extension AppDelegate {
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
}
