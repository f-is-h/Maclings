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
        PetView.clipOccluders(ctx, pet.pose, bounds: bounds.offsetBy(dx: -pet.anchor.x, dy: -pet.anchor.y))
        PetView.drawPet(in: ctx, species: pet.species, pose: pet.pose, particles: pet.particles)
        ctx.restoreGState()
    }

    /// 遮挡：把被窗口挡住的区域从画布里抠掉（身体、道具、特效、气泡都会被挡）
    static func clipOccluders(_ ctx: CGContext, _ pose: PetPose, bounds: CGRect) {
        guard !pose.occluders.isEmpty else { return }
        ctx.addRect(bounds)
        for r in pose.occluders { ctx.addRect(r) }
        ctx.clip(using: .evenOdd)
    }

    /// 画一只宠物（原点在脚底中心）：影子 → 身后道具 → 身体 → 身前道具 → 特效 → 对话气泡。快照模式也用它。
    static func drawPet(in ctx: CGContext, species: PetSpecies, pose: PetPose, particles: [Particle]) {
        let r = species.renderer
        let m = species.metrics
        let anchors = r.anchors(for: pose, metrics: m)
        EffectsRenderer.drawShadow(in: ctx, pose: pose, metrics: m, style: r.style)
        ctx.saveGState()
        PropsRenderer.drawBehind(in: ctx, props: pose.props, anchors: anchors, style: r.style, pose: pose, metrics: m)
        ctx.restoreGState()
        if !pose.hidden {
            ctx.saveGState()
            r.draw(in: ctx, pose: pose, metrics: m)
            ctx.restoreGState()
        }
        ctx.saveGState()
        PropsRenderer.drawFront(in: ctx, props: pose.props, anchors: anchors, style: r.style, pose: pose, metrics: m)
        ctx.restoreGState()
        EffectsRenderer.draw(in: ctx, particles: particles, pose: pose, metrics: m)
        if let s = pose.speech {
            ctx.saveGState()
            SpeechBubbleRenderer.draw(in: ctx, speech: s, anchors: anchors, metrics: m)
            ctx.restoreGState()
        }
    }

    override func mouseDown(with event: NSEvent) { pet?.mouseDown() }
    override func mouseDragged(with event: NSEvent) { pet?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { pet?.mouseUp() }

    override func rightMouseDown(with event: NSEvent) {
        guard let pet else { return }
        let menu = NSMenu()
        if DebugMode.enabled {
            menu.addItem(ClosureMenuItem(title: "摸摸头（调试）") { [weak pet] in pet?.react(.petted, 1.6); pet?.pettedAccum += 1.6 })
        }
        if let app = NSApp.delegate as? AppDelegate {
            for (k, name) in Props.foodNames.enumerated() {
                menu.addItem(ClosureMenuItem(title: "喂\(name)") { [weak pet, weak app] in
                    if let pet { app?.care(pet, EatAction(kind: k)) }
                })
            }
            menu.addItem(ClosureMenuItem(title: "喂水") { [weak pet, weak app] in
                if let pet { app?.care(pet, DrinkAction()) }
            })
            menu.addItem(ClosureMenuItem(title: "洗澡") { [weak pet, weak app] in
                if let pet { app?.care(pet, BathAction()) }
            })
            menu.addItem(ClosureMenuItem(title: "成长档案…") { [weak pet, weak app] in
                if let pet { app?.showProfile(pet) }
            })
        }
        if DebugMode.enabled {
            menu.addItem(ClosureMenuItem(title: "去睡觉吧（调试）") { [weak pet] in
                guard let pet, let ctx = pet.lastContext, pet.isGrounded else { return }
                pet.needs.energy = min(pet.needs.energy, 0.3)
                pet.brain.force(SleepAction(), pet, ctx)
            })
        }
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
