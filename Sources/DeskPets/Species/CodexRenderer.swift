import CoreGraphics
import Foundation

/// Codex：蓝色云朵大脑袋 + 深色屏幕脸（青色 >_）+ 小身体（胸口白色 >-）。
/// 坐标按参考图的 192×208 画布来写（y 向下），由 P() 换算到以脚底为原点的点坐标。
struct CodexRenderer: PetRenderer {
    /// 参考画布 1 像素 = k 点
    private static let k: CGFloat = 0.42
    static let metrics = PetMetrics(bodyWidth: 143 * k, height: 169 * k, eyeHeight: 99 * k)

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
        RenderKit.applyBodyTransform(ctx, pose)
        let o: CGFloat = 3  // 描边粗细（参考画布像素）

        // 腿
        for (i, x) in [CGFloat(74), 100].enumerated() {
            let phase = pose.walkPhase + (i == 0 ? 0 : .pi)
            let lift = max(0, sin(phase)) * 6 * pose.walkAmount
            let swing = CGFloat(sin(pose.time * 9 + Double(i) * 2)) * pose.dangle * 4
            let extra = pose.dangle * 5
            let r = rect(x + swing, 176 - lift, x + 18 + swing, 199 - lift + extra)
            fillWithOutline(ctx, CGPath(roundedRect: r, cornerWidth: R(8), cornerHeight: R(8), transform: nil), o) {
                ctx.setFillColor(Self.bodyBottom); ctx.fill(r)
            }
        }

        // 手臂：绕肩膀旋转
        for side: CGFloat in [-1, 1] {
            let shoulder = P(96 + side * 30, 150)
            let wiggle = CGFloat(sin(pose.time * 15)) * pose.armWiggle * 0.35
            let angle = side * (clamp(pose.armRaise, 0, 1.2) * 2.3 + 0.38 + wiggle)
            ctx.saveGState()
            ctx.translateBy(x: shoulder.x, y: shoulder.y)
            ctx.rotate(by: angle)
            let arm = CGRect(x: side > 0 ? -R(4) : -R(16), y: -R(32), width: R(20), height: R(34))
            fillWithOutline(ctx, CGPath(ellipseIn: arm, transform: nil), o) {
                ctx.setFillColor(Self.bodyTop); ctx.fill(arm)
            }
            ctx.restoreGState()
        }

        // 身体
        let body = rect(63, 142, 129, 186)
        let bodyPath = CGPath(roundedRect: body, cornerWidth: R(18), cornerHeight: R(18), transform: nil)
        fillWithOutline(ctx, bodyPath, o) {
            ctx.drawLinearGradient(Self.bodyGradient, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
        }
        // 胸口的 >-
        ctx.setStrokeColor(Self.chest)
        ctx.setLineWidth(R(4))
        ctx.setLineCap(.square)
        ctx.setLineJoin(.miter)
        ctx.move(to: P(84, 154)); ctx.addLine(to: P(91, 159)); ctx.addLine(to: P(84, 164))
        ctx.move(to: P(97, 160)); ctx.addLine(to: P(108, 160))
        ctx.strokePath()

        // 脑袋：先画外轮廓，再画渐变
        ctx.setFillColor(Self.outline)
        ctx.addPath(headPath(grow: o)); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(headPath(grow: 0)); ctx.clip()
        ctx.drawLinearGradient(Self.headGradient, start: P(96, 30), end: P(96, 145), options: [])
        ctx.restoreGState()

        // 屏幕
        let scr = rect(60, 74, 146, 131)
        ctx.setFillColor(Self.screenRim)
        ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: -R(2), dy: -R(2)), cornerWidth: R(14), cornerHeight: R(14), transform: nil))
        ctx.fillPath()
        ctx.setFillColor(Self.screen)
        ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: R(1), dy: R(1)), cornerWidth: R(11), cornerHeight: R(11), transform: nil))
        ctx.fillPath()

        drawFace(ctx, pose)
    }

    /// 屏幕上的脸，默认是 >_
    private func drawFace(_ ctx: CGContext, _ pose: PetPose) {
        // 视线：整张脸在屏幕里挪动；x 要抵消镜像
        let face: CGFloat = pose.facing >= 0 ? 1 : -1
        let dx = pose.look.dx * face * 6
        let dy = -pose.look.dy * 4
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { P(x + dx, y + dy) }
        let (lx, rx, cy): (CGFloat, CGFloat, CGFloat) = (80, 120, 102)  // 左右眼中心与高度

        ctx.setStrokeColor(Self.face)
        ctx.setFillColor(Self.face)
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

        switch pose.expression {
        case .normal:
            if pose.eyeOpen < 0.35 { flat(lx, cy) } else { chevron(lx, right: true) }
            flat(rx, cy + 10)
        case .focused:
            ctx.move(to: pt(lx, cy - 8)); ctx.addLine(to: pt(lx, cy + 6))
            ctx.move(to: pt(rx, cy - 8)); ctx.addLine(to: pt(rx, cy + 6))
        case .sleepy:
            flat(lx, cy + 4); flat(rx, cy + 4)
        case .surprised:
            chevron(lx, right: true); chevron(rx, right: false)
        case .happy:
            arc(lx, up: true); arc(rx, up: true)
        case .sleeping:
            arc(lx, up: false); arc(rx, up: false)
        case .dizzy:
            cross(lx); cross(rx)
        }
        ctx.strokePath()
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
