import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let world = WorldModel()
    private var pets: [Pet] = []
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var worldRefreshCountdown = 0.0
    private var quietMode = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        world.refresh()
        setupStatusItem()
        for species in SpeciesRegistry.all { spawn(species) }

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
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 1.0 / 20.0)
        lastTick = now
        guard dt > 0 else { return }

        worldRefreshCountdown -= dt
        if worldRefreshCountdown <= 0 {
            world.refresh()
            worldRefreshCountdown = 0.1
        }
        world.beginFrame(dt: dt)

        let ctx = BrainContext(world: world, pets: pets, quiet: quietMode)
        for pet in pets { pet.update(dt: dt, ctx: ctx) }
    }

    // MARK: - 宠物管理

    private func spawn(_ species: PetSpecies) {
        let pet = Pet(species: species)
        pet.onRemove = { [weak self] p in self?.remove(p) }
        pets.append(pet)
        drop(pet)
    }

    /// 从鼠标所在屏幕的顶部掉下来
    private func drop(_ pet: Pet) {
        let vf = world.visibleFrame(near: NSEvent.mouseLocation)
        let margin = min(120, vf.width / 4)
        let x = CGFloat.random(in: (vf.minX + margin)...(vf.maxX - margin))
        pet.place(at: CGPoint(x: x, y: vf.maxY - pet.metrics.height - 10))
    }

    private func remove(_ pet: Pet) {
        pet.remove()
        pets.removeAll { $0 === pet }
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "DeskPets")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let add = NSMenuItem(title: "添加宠物", action: nil, keyEquivalent: "")
        let addMenu = NSMenu()
        for species in SpeciesRegistry.all {
            addMenu.addItem(ClosureMenuItem(title: species.displayName) { [weak self] in self?.spawn(species) })
        }
        add.submenu = addMenu
        menu.addItem(add)

        menu.addItem(ClosureMenuItem(title: "召回所有宠物") { [weak self] in
            guard let self else { return }
            for pet in self.pets { self.drop(pet) }
        })

        let quiet = ClosureMenuItem(title: "安静模式") { [weak self] in self?.quietMode.toggle() }
        quiet.state = quietMode ? .on : .off
        menu.addItem(quiet)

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
        let quit = NSMenuItem(title: "退出 DeskPets", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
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
