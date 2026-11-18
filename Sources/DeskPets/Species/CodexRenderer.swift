import CoreGraphics
import Foundation

/// Codex：蓝色云朵大脑袋 + 深色屏幕脸（青色 >_）+ 小身体（胸口白色 >-）。
/// 照着 ChatGPT 桌面版里的精灵图用矢量画：每一帧原画对应一组“骨架参数”（Rig），
/// 帧序和每帧时长照搬原版（单位毫秒）。
/// 坐标按参考图的 192×208 画布来写（y 向下），由 P() 换算到以脚底为原点的点坐标。
struct CodexRenderer: PetRenderer {
    /// 参考画布 1 像素 = k 点
    private static let k: CGFloat = 0.38
    static let metrics = PetMetrics(bodyWidth: 143 * k, height: 169 * k, eyeHeight: 99 * k)

    // MARK: - 颜色

    private static func rgb(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
    private static let outline = rgb(0x0c0e2b)
    private static let headTop = rgb(0x7aa3fa)
    private static let headMid = rgb(0x5f8cf6)
    private static let headBottom = rgb(0x3f66e4)
    private static let bodyTop = rgb(0x5685fb)
    private static let bodyBottom = rgb(0x3b5cde)
    private static let screenRim = rgb(0x0e102a)
    private static let screen = rgb(0x232d67)
    private static let face = rgb(0x9fe6f0)
    private static let chest = rgb(0xf2fafe)

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let headGradient = CGGradient(colorsSpace: space, colors: [headTop, headMid, headBottom] as CFArray,
                                                 locations: [0, 0.45, 1])!
    private static let bodyGradient = CGGradient(colorsSpace: space, colors: [bodyTop, bodyBottom] as CFArray,
                                                 locations: [0, 1])!

    // MARK: - 骨架参数

    enum Face { case prompt, promptLeft, blink, happy, squint, cross, wavy, bars, quotes, flat }

    /// 手的位置。普通姿势用“相对肩膀”的偏移（x 朝外为正，y 朝上为正）
    enum Arm {
        case down, swing(CGFloat), out, up, wave(CGFloat), onHead, chin, typing

        var inFront: Bool {
            switch self {
            case .onHead, .chin, .typing, .wave: return true
            default: return false
            }
        }
    }

    struct Rig {
        /// 整体抬高（参考像素，向上为正）
        var lift: CGFloat = 0
        /// 下蹲：身体和头往下压，腿变短
        var squat: CGFloat = 0
        var headDX: CGFloat = 0
        var headDY: CGFloat = 0
        /// 屏幕在脑袋表面滑动的方向（-1...1，y 向上），转头看东西用
        var look: CGVector = .zero
        /// 跑步时屏幕往前偏
        var screenDX: CGFloat = 0
        var face: Face = .prompt
        /// L 是画面左边那只手（角色的右手）
        var armL: Arm = .down
        var armR: Arm = .down
        var legL: (dx: CGFloat, lift: CGFloat) = (0, 0)
        var legR: (dx: CGFloat, lift: CGFloat) = (0, 0)
        var laptop = false
    }

    // MARK: - 原版的帧表

    /// 一行动画：每帧时长（毫秒）和对应的骨架
    struct Row {
        let durations: [Double]
        let rigs: [Rig]

        var length: Double { durations.reduce(0, +) / 1000 }

        func rig(at t: Double, loop: Bool = true) -> Rig {
            var ms = t * 1000
            let total = durations.reduce(0, +)
            if loop { ms = ms.truncatingRemainder(dividingBy: total) }
            for (i, d) in durations.enumerated() {
                if ms < d { return rigs[i] }
                ms -= d
            }
            return rigs[rigs.count - 1]
        }
    }

    private static func timing(_ n: Int, _ each: Double, _ last: Double) -> [Double] {
        Array(repeating: each, count: n - 1) + [last]
    }

    /// 第 0 行：发呆（原版待机时每帧时长放大 6 倍）
    static let idle = Row(durations: [280, 110, 110, 140, 140, 320].map { $0 * 6 }, rigs: [
        Rig(), Rig(face: .blink), Rig(), Rig(), Rig(), Rig(face: .blink),
    ])

    /// 第 1 行：往右跑（往左跑是整体镜像）
    static let run: Row = {
        var rigs: [Rig] = []
        for i in 0..<8 {
            let ph = CGFloat(i) / 8 * 2 * .pi
            var r = Rig(screenDX: 9)
            r.lift = abs(sin(ph)) * 3
            r.legL = (dx: sin(ph) * 7, lift: max(0, sin(ph)) * 9)
            r.legR = (dx: -sin(ph) * 7, lift: max(0, -sin(ph)) * 9)
            r.armL = .swing(-sin(ph))
            r.armR = .swing(sin(ph))
            rigs.append(r)
        }
        return Row(durations: timing(8, 120, 220), rigs: rigs)
    }()

    /// 第 3 行：挥手
    static let wave = Row(durations: timing(4, 140, 280), rigs: [
        Rig(), Rig(armL: .wave(-1)), Rig(armL: .wave(1)), Rig(),
    ])

    /// 第 4 行：起跳（蹲、起、最高点、落地、站好）
    static let jump = Row(durations: timing(5, 140, 280), rigs: [
        Rig(squat: 7, legL: (dx: -3, lift: 0), legR: (dx: 3, lift: 0)),
        Rig(lift: 14, armL: .out, armR: .out, legL: (dx: 0, lift: 6), legR: (dx: 0, lift: 6)),
        Rig(lift: 24, armL: .up, armR: .out, legL: (dx: 2, lift: 9), legR: (dx: -2, lift: 4)),
        Rig(squat: 3),
        Rig(),
    ])

    /// 第 5 行：搞砸了（抱头 >< / ×× / ≈≈）
    static let failed = Row(durations: timing(8, 140, 240), rigs: [
        Rig(),
        Rig(face: .squint, armL: .onHead, armR: .onHead),
        Rig(face: .cross, armL: .onHead),
        Rig(face: .wavy, armL: .onHead, armR: .onHead),
        Rig(),
        Rig(face: .squint, armL: .onHead, armR: .onHead),
        Rig(face: .cross, armL: .onHead),
        Rig(face: .wavy, armL: .onHead, armR: .onHead),
    ])

    /// 第 6 行：等待 / 思考（手托下巴）
    static let think = Row(durations: timing(6, 150, 260), rigs: [
        Rig(armL: .chin), Rig(face: .bars, armL: .chin), Rig(face: .quotes, armL: .chin),
        Rig(armL: .chin), Rig(armL: .chin), Rig(face: .bars, armL: .chin),
    ])

    /// 第 7 行：抱着笔记本干活
    static let laptop: Row = {
        let faces: [Face] = [.prompt, .happy, .blink, .bars, .prompt, .happy]
        return Row(durations: timing(6, 120, 220), rigs: faces.map {
            Rig(squat: 6, headDX: -10, face: $0, armL: .typing, armR: .typing, laptop: true)
        })
    }()

    /// 第 8 行：完成了，开心（^^ 蹦一下）
    static let review = Row(durations: timing(6, 150, 280), rigs: [
        Rig(), Rig(face: .happy),
        Rig(lift: 10, face: .happy, armL: .out, armR: .out, legL: (dx: 0, lift: 4), legR: (dx: 0, lift: 4)),
        Rig(), Rig(), Rig(face: .happy),
    ])

    /// 原版不是待机的动作会连播三遍
    private static func thrice(_ r: Row) -> ClosedRange<Double> { (r.length * 3)...(r.length * 3) }

    var gestures: [Gesture: ClosedRange<Double>] {
        [
            .wave: Self.thrice(Self.wave),
            .happyHop: Self.jump.length...Self.jump.length,
            .facepalm: Self.thrice(Self.failed),
            .think: 4...7,
            .laptop: 6...14,
            .excited: Self.thrice(Self.review),
        ]
    }

    // MARK: - 选帧

    private func pick(_ pose: PetPose) -> (Rig, mirror: Bool) {
        let left = pose.facing < 0
        if pose.dragged {
            var r = Self.jump.rigs[2]
            r.lift = 0
            r.face = pose.expression == .surprised ? .squint : .prompt
            return (r, false)
        }
        if !pose.grounded {
            var r = Self.jump.rigs[pose.velocity.dy > 0 ? 1 : 2]
            r.lift = 0  // 高度交给物理
            return (r, left)
        }
        if pose.sinceLanded < 0.14 { return (Self.jump.rigs[3], false) }
        if pose.expression == .dizzy { return (Self.failed.rig(at: pose.time), false) }

        if let g = pose.gesture {
            let t = pose.gestureTime
            switch g {
            case .wave: return (Self.wave.rig(at: t), false)
            case .happyHop: return (Self.jump.rig(at: t, loop: false), false)
            case .facepalm: return (Self.failed.rig(at: t), false)
            case .think: return (Self.think.rig(at: t), false)
            case .laptop: return (Self.laptop.rig(at: t), false)
            case .excited: return (Self.review.rig(at: t), false)
            default: break
            }
        }

        if pose.moveSpeed > 5 {
            // 走得越快，脚步越密
            return (Self.run.rig(at: pose.moveTime * Double(pose.moveSpeed) / 85), left)
        }

        switch pose.expression {
        case .happy: return (Self.review.rig(at: pose.time), false)
        case .surprised: return (Self.failed.rigs[1], false)
        case .sleeping: return (Rig(squat: 2, face: .blink), false)
        case .sleepy: return (Rig(face: .flat), false)
        default: break
        }
        if pose.crouch < 0.9 { return (Self.jump.rigs[0], false) }

        var r = Self.idle.rig(at: pose.time)
        if pose.watching && pose.look.length > 0.15 {
            // 盯着东西时，屏幕在脑袋上往那个方向滑，越靠边越扁
            let len = pose.look.length
            r.look = CGVector(dx: pose.look.dx / len, dy: pose.look.dy / len) * min(1, len * 1.4)
            if r.look.dx < -0.3, r.face == .prompt { r.face = .promptLeft }
        }
        if pose.expression == .focused { r.face = .bars }
        return (r, false)
    }

    // MARK: - 绘制

    /// 参考画布坐标 → 绘制坐标（脚底中心为原点，y 向上）
    private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 96) * Self.k, y: (199 - y) * Self.k) }
    private func R(_ r: CGFloat) -> CGFloat { r * Self.k }
    private func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        let a = P(x0, y1), b = P(x1, y0)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
        let c = P(x, y)
        return CGRect(x: c.x - R(r), y: c.y - R(r), width: R(r) * 2, height: R(r) * 2)
    }

    /// 云朵脑袋：一个圆角矩形 + 一圈圆形鼓包。grow 用来画外轮廓。
    private func headPath(grow g: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addRoundedRect(in: rect(46, 52, 146, 141).insetBy(dx: -R(g), dy: -R(g)),
                            cornerWidth: R(26 + g), cornerHeight: R(26 + g))
        let lobes: [(CGFloat, CGFloat, CGFloat)] = [
            (72, 60, 28), (97, 50, 22), (122, 60, 28),      // 顶上：两个大鼓包夹一个小的
            (48, 92, 24), (146, 92, 24),                     // 左右两侧
            (50, 120, 19), (144, 120, 19),                   // 下巴两侧
        ]
        for (x, y, r) in lobes { path.addEllipse(in: circle(x, y, r + g)) }
        return path
    }

    func draw(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics) {
        let (rig, mirror) = pick(pose)
        ctx.rotate(by: pose.tilt)
        // 落地压扁、蓄力、呼吸这些弹簧效果，矢量画可以直接缩放
        ctx.scaleBy(x: pose.scaleX, y: pose.scaleY)
        if mirror { ctx.scaleBy(x: -1, y: 1) }
        let o: CGFloat = 3  // 描边粗细（参考画布像素）
        let up = rig.lift - rig.squat  // 身体整体上移量

        // 腿：蹲下时变短
        for (i, x) in [CGFloat(74), 100].enumerated() {
            let leg = i == 0 ? rig.legL : rig.legR
            let swing = CGFloat(sin(pose.time * 9 + Double(i) * 2)) * (pose.dragged ? 4 : 0)
            let top = 176 - rig.lift + rig.squat * 0.6
            let bottom = 199 - rig.lift - leg.lift + (pose.dragged ? 5 : 0)
            let r = rect(x + leg.dx + swing, top, x + 18 + leg.dx + swing, max(bottom, top + 10))
            fillWithOutline(ctx, CGPath(roundedRect: r, cornerWidth: R(8), cornerHeight: R(8), transform: nil), o) {
                ctx.setFillColor(Self.bodyBottom); ctx.fill(r)
            }
        }

        // 身后的手
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: false)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: false)

        // 身体
        let body = rect(63, 142 - up, 129, 186 - up)
        let bodyPath = CGPath(roundedRect: body, cornerWidth: R(18), cornerHeight: R(18), transform: nil)
        fillWithOutline(ctx, bodyPath, o) {
            ctx.drawLinearGradient(Self.bodyGradient, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
        }
        // 胸口的 >-
        ctx.setStrokeColor(Self.chest)
        ctx.setLineWidth(R(4))
        ctx.setLineCap(.square)
        ctx.setLineJoin(.miter)
        ctx.move(to: P(84, 154 - up)); ctx.addLine(to: P(91, 159 - up)); ctx.addLine(to: P(84, 164 - up))
        ctx.move(to: P(97, 160 - up)); ctx.addLine(to: P(108, 160 - up))
        ctx.strokePath()

        // 脑袋（看东西时也跟着往那边挪一点）
        ctx.saveGState()
        let hx = rig.headDX + rig.look.dx * 4
        let hy = up + rig.headDY + rig.look.dy * 3 - max(0, -rig.look.dy) * 6
        ctx.translateBy(x: R(hx), y: R(hy))
        ctx.setFillColor(Self.outline)
        ctx.addPath(headPath(grow: o)); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(headPath(grow: 0)); ctx.clip()
        ctx.drawLinearGradient(Self.headGradient, start: P(96, 30), end: P(96, 145), options: [])
        ctx.restoreGState()

        // 屏幕：沿着视线方向在脑袋表面滑动，越靠边越扁
        let lx = rig.look.dx, ly = rig.look.dy
        let sx = 1 - 0.42 * abs(lx), sy = 1 - 0.4 * abs(ly)
        let center = P(103 + rig.screenDX + lx * 24, 102.5 - ly * 26)
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: sx, y: sy)
        ctx.translateBy(x: -center.x, y: -center.y)
        let dx = rig.screenDX + lx * 24, dy = -ly * 26
        let scr = rect(60 + dx, 74 + dy, 146 + dx, 131 + dy)
        ctx.setFillColor(Self.screenRim)
        ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: -R(2), dy: -R(2)), cornerWidth: R(14), cornerHeight: R(14), transform: nil))
        ctx.fillPath()
        ctx.setFillColor(Self.screen)
        ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: R(1), dy: R(1)), cornerWidth: R(11), cornerHeight: R(11), transform: nil))
        ctx.fillPath()
        drawFace(ctx, rig.face, dx: dx, dy: dy)
        ctx.restoreGState()

        if rig.laptop { drawLaptop(ctx) }

        // 身前的手（抱头、托下巴、打字）
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: true)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: true)
    }

    /// 手臂是一段从肩膀到手的胶囊。side：-1 画面左，1 画面右
    private func drawArm(_ ctx: CGContext, _ arm: Arm, side: CGFloat, up: CGFloat, o: CGFloat, front: Bool) {
        guard arm.inFront == front else { return }
        let shoulder = CGPoint(x: 96 + side * 27, y: 152 - up)
        var hand: CGPoint
        func rel(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: shoulder.x + side * x, y: shoulder.y - y) }
        switch arm {
        case .down: hand = rel(9, -24)
        case .swing(let s): hand = rel(9 + 7 * s, -23 + abs(s) * 2)
        case .out: hand = rel(26, -6)
        case .up: hand = rel(18, 26)
        case .wave(let s): hand = rel(44 + 4 * s, 30)
        case .onHead: hand = rel(16, 44)
        case .chin: hand = CGPoint(x: 96 + side * 4, y: 138 - up)
        case .typing: hand = CGPoint(x: side < 0 ? 104 : 120, y: 184 - up)
        }
        if case .typing = arm {
            // 打字：只露出搭在键盘边上的小手
            let c = circle(hand.x, hand.y, 9)
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: c)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
            return
        }
        let path = CGMutablePath()
        path.move(to: P(shoulder.x, shoulder.y))
        path.addLine(to: P(hand.x, hand.y))
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.addPath(path)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(19 + o * 2))
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setStrokeColor(Self.bodyTop)
        ctx.setLineWidth(R(19))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 抱在身前的笔记本：深色斜着的屏幕，上面一个青色的 >
    private func drawLaptop(_ ctx: CGContext) {
        let lid = CGMutablePath()
        lid.move(to: P(116, 134)); lid.addLine(to: P(180, 134))
        lid.addLine(to: P(171, 184)); lid.addLine(to: P(106, 184)); lid.closeSubpath()
        ctx.saveGState()
        ctx.setLineJoin(.round)
        ctx.addPath(lid)
        ctx.setFillColor(Self.screen)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(6))
        ctx.drawPath(using: .fillStroke)
        ctx.setStrokeColor(Self.face)
        ctx.setLineWidth(R(5))
        ctx.setLineCap(.square)
        ctx.move(to: P(138, 152)); ctx.addLine(to: P(146, 159)); ctx.addLine(to: P(138, 166))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 屏幕上的脸，默认是 >_
    private func drawFace(_ ctx: CGContext, _ f: Face, dx: CGFloat, dy: CGFloat) {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { P(x + dx, y + dy) }
        let (lx, rx, cy): (CGFloat, CGFloat, CGFloat) = (80, 120, 102)  // 左右眼中心与高度

        ctx.saveGState()
        ctx.setStrokeColor(Self.face)
        ctx.setLineWidth(R(6.5))
        ctx.setLineCap(.square)
        ctx.setLineJoin(.miter)

        func chevron(_ x: CGFloat, right: Bool) {
            let s: CGFloat = right ? 1 : -1
            ctx.move(to: pt(x - 6 * s, cy - 11)); ctx.addLine(to: pt(x + 6 * s, cy)); ctx.addLine(to: pt(x - 6 * s, cy + 11))
        }
        func flat(_ x: CGFloat, _ y: CGFloat) { ctx.move(to: pt(x - 10, y)); ctx.addLine(to: pt(x + 10, y)) }
        func arc(_ x: CGFloat, up: Bool) {
            let s: CGFloat = up ? -1 : 1
            ctx.move(to: pt(x - 8, cy + 2 * s)); ctx.addQuadCurve(to: pt(x + 8, cy + 2 * s), control: pt(x, cy - 8 * s))
        }
        func cross(_ x: CGFloat) {
            ctx.move(to: pt(x - 6, cy - 6)); ctx.addLine(to: pt(x + 6, cy + 6))
            ctx.move(to: pt(x - 6, cy + 6)); ctx.addLine(to: pt(x + 6, cy - 6))
        }
        func wavy(_ x: CGFloat) {
            for row: CGFloat in [-4, 4] {
                ctx.move(to: pt(x - 9, cy + row + 2))
                ctx.addQuadCurve(to: pt(x, cy + row), control: pt(x - 5, cy + row - 4))
                ctx.addQuadCurve(to: pt(x + 9, cy + row - 2), control: pt(x + 5, cy + row + 4))
            }
        }
        func quote(_ x: CGFloat) {
            ctx.move(to: pt(x, cy - 9)); ctx.addLine(to: pt(x, cy - 3))
            ctx.move(to: pt(x - 1, cy - 3)); ctx.addLine(to: pt(x - 5, cy + 1))
        }

        switch f {
        case .prompt: chevron(lx, right: true); flat(rx, cy + 10)
        case .promptLeft: chevron(lx, right: false); flat(rx, cy + 10)
        case .blink: arc(lx, up: false); arc(rx, up: false)
        case .happy: arc(lx, up: true); arc(rx, up: true)
        case .squint: chevron(lx, right: true); chevron(rx, right: false)
        case .cross: cross(lx); cross(rx)
        case .wavy: ctx.setLineWidth(R(4.5)); ctx.setLineCap(.round); wavy(lx); wavy(rx)
        case .bars:
            ctx.move(to: pt(lx, cy - 8)); ctx.addLine(to: pt(lx, cy + 6))
            ctx.move(to: pt(rx, cy - 8)); ctx.addLine(to: pt(rx, cy + 6))
        case .quotes: ctx.setLineWidth(R(5)); quote(lx); quote(rx)
        case .flat: flat(lx, cy + 4); flat(rx, cy + 4)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 先画加粗的深色外轮廓，再在原形状里填充
    private func fillWithOutline(_ ctx: CGContext, _ path: CGPath, _ o: CGFloat, fill: () -> Void) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(o) * 2)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.clip()
        fill()
        ctx.restoreGState()
    }
}
