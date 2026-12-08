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
        // 和离屏小画布（像素感、道具）同一个颜色空间：不然系统按广色域 / 16 位浮点存窗口内容，每贴一张图都要逐像素转一遍颜色（很费 CPU）
        colorSpace = .sRGB
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 不让系统把窗口推到菜单栏下面：宠物站在高处窗口上时，透明的头顶空间会伸进菜单栏区域
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 绘制宠物并把鼠标事件转给 Pet
final class PetView: NSView {
    weak var pet: Pet?

    /// 窗口内容按 8 位 sRGB 存（见 PetPanel 里的说明）
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.contentsFormat = .RGBA8Uint
    }

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let pet, !pet.atHome, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: pet.anchor.x, y: pet.anchor.y)
        PetView.clipOccluders(ctx, pet.pose, bounds: bounds.offsetBy(dx: -pet.anchor.x, dy: -pet.anchor.y))
        PetView.drawPet(in: ctx, species: pet.species, pose: pet.pose, particles: pet.particles,
                        screenOrigin: window?.frame.origin)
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
    /// screenOrigin：所在窗口左下角在屏幕上的位置，像素感按它把格子对齐到屏幕（快照传 nil）
    static func drawPet(in ctx: CGContext, species: PetSpecies, pose: PetPose, particles: [Particle],
                        screenOrigin: CGPoint? = nil) {
        let r = species.renderer
        let m = species.metrics
        let anchors = r.anchors(for: pose, metrics: m)
        EffectsRenderer.drawShadow(in: ctx, pose: pose, metrics: m, style: r.style)
        // 身体和身上的道具：矢量画的物种按设置加像素感（影子、特效、气泡不加）
        // 道具跟着身体的风格：像素感开着时道具也用像素画法、格子一样大（平滑画法会强制抗锯齿，伞绳之类的细线还会断）
        func body(_ ctx: CGContext, _ pose: PetPose) {
            let style: RenderStyle = pose.pixelCell > 0 ? .pixel(pose.pixelCell) : r.style
            ctx.saveGState()
            PropsRenderer.drawBehind(in: ctx, props: pose.props, anchors: anchors, style: style, pose: pose, metrics: m)
            ctx.restoreGState()
            if !pose.hidden {
                ctx.saveGState()
                r.draw(in: ctx, pose: pose, metrics: m)
                ctx.restoreGState()
            }
            ctx.saveGState()
            PropsRenderer.drawFront(in: ctx, props: pose.props, anchors: anchors, style: style, pose: pose, metrics: m)
            ctx.restoreGState()
        }
        let cell = r.pixelated ? PixelArt.size : 0
        if cell > 0 {
            PixelArt.draw(in: ctx, cell: cell, screenOrigin: screenOrigin) { c, shift, cp in
                var p = pose
                p.pixelShiftX = PixelArt.noCompensation ? 0 : shift
                p.pixelCell = cp
                body(c, p)
            }
        } else {
            body(ctx, pose)
        }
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
        guard let pet, let app = NSApp.delegate as? AppDelegate else { return }
        let menu = app.petMenu(pet)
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
