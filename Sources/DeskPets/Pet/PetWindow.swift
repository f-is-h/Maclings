import AppKit

/// 宠物所在的透明小窗口：无边框、不抢焦点、在所有桌面空间显示
final class PetPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 不让系统把窗口推到菜单栏下面：宠物站在高处窗口上时，透明的头顶空间会伸进菜单栏区域
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 绘制宠物并把鼠标事件转给 Pet
final class PetView: NSView {
    weak var pet: Pet?

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let pet, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: pet.anchor.x, y: pet.anchor.y)
        EffectsRenderer.drawShadow(in: ctx, pose: pet.pose, metrics: pet.metrics)
        ctx.saveGState()
        pet.species.renderer.draw(in: ctx, pose: pet.pose, metrics: pet.metrics)
        ctx.restoreGState()
        EffectsRenderer.draw(in: ctx, particles: pet.particles, pose: pet.pose, metrics: pet.metrics)
        ctx.restoreGState()
    }

    override func mouseDown(with event: NSEvent) { pet?.mouseDown() }
    override func mouseDragged(with event: NSEvent) { pet?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { pet?.mouseUp() }

    override func rightMouseDown(with event: NSEvent) {
        guard let pet else { return }
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: "摸摸头") { [weak pet] in pet?.react(.petted, 1.6) })
        menu.addItem(ClosureMenuItem(title: "去睡觉吧") { [weak pet] in
            guard let pet, let ctx = pet.lastContext, pet.isGrounded else { return }
            pet.needs.energy = min(pet.needs.energy, 0.3)
            pet.brain.force(SleepAction(), pet, ctx)
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "送 \(pet.species.displayName) 回家") { [weak pet] in
            guard let pet else { return }
            pet.onRemove?(pet)
        })
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

/// 用闭包响应点击的菜单项
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func fire() { handler() }
}
