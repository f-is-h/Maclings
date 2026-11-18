import CoreGraphics

/// Codex（占位形象）：深色圆角小终端，屏幕上是眼睛和闪烁的光标
/// TODO: 拿到官方宠物参考图后按实际形象重画
struct CodexRenderer: PetRenderer {
    private static let unit: CGFloat = 58.0 / 12.0
    static let metrics = PetMetrics(bodyWidth: 12 * unit, height: 12.2 * unit, eyeHeight: 8 * unit)

    private static let shellColor = CGColor(srgbRed: 0.17, green: 0.18, blue: 0.20, alpha: 1)
    private static let outlineColor = CGColor(srgbRed: 0.33, green: 0.35, blue: 0.40, alpha: 1)
    private static let screenColor = CGColor(srgbRed: 0.08, green: 0.09, blue: 0.10, alpha: 1)
    private static let eyeColor = CGColor(srgbRed: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    private static let cursorColor = CGColor(srgbRed: 0.06, green: 0.64, blue: 0.50, alpha: 1)

    func draw(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics) {
        let u = m.bodyWidth / 12
        let legH = 1.8 * u
        let bodyH = 10.4 * u
        let face: CGFloat = pose.facing >= 0 ? 1 : -1

        RenderKit.applyBodyTransform(ctx, pose)

        // 两只小脚
        ctx.setFillColor(Self.shellColor)
        for (i, side) in [CGFloat(-1), 1].enumerated() {
            let phase = pose.walkPhase + (i == 0 ? 0 : .pi)
            let lift = max(0, sin(phase)) * 1.2 * u * pose.walkAmount
            let swing = CGFloat(sin(pose.time * 9 + Double(i) * 2)) * pose.dangle * 0.6 * u
            let h: CGFloat = legH * (1.4 + 0.4 * pose.dangle)
            let x: CGFloat = side * 2.8 * u - 1.5 * u + swing
            let y: CGFloat = lift - 0.4 * u * pose.dangle
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: 3 * u, height: h))
        }

        // 小手
        let armY = legH + 3.6 * u + pose.armRaise * 2.8 * u
        for side: CGFloat in [-1, 1] {
            let wiggle = CGFloat(sin(pose.time * 15)) * pose.armWiggle * 0.9 * u * side
            ctx.fillEllipse(in: CGRect(x: side * 6.1 * u - 1.1 * u, y: armY + wiggle, width: 2.2 * u, height: 2.2 * u))
        }

        // 外壳
        let shell = CGRect(x: -6 * u, y: legH, width: 12 * u, height: bodyH)
        ctx.setFillColor(Self.shellColor)
        RenderKit.fillRoundedRect(ctx, shell, 3.2 * u)
        ctx.setStrokeColor(Self.outlineColor)
        ctx.setLineWidth(0.4 * u)
        ctx.addPath(CGPath(roundedRect: shell.insetBy(dx: 0.2 * u, dy: 0.2 * u),
                           cornerWidth: 3 * u, cornerHeight: 3 * u, transform: nil))
        ctx.strokePath()

        // 屏幕
        ctx.setFillColor(Self.screenColor)
        RenderKit.fillRoundedRect(ctx, shell.insetBy(dx: 1.4 * u, dy: 1.5 * u), 2 * u)

        // 眼睛
        let lookX = pose.look.dx * face * 1.0 * u
        let lookY = pose.look.dy * 0.7 * u
        for side: CGFloat in [-1, 1] {
            RenderKit.drawEye(ctx, center: CGPoint(x: side * 2.1 * u + lookX, y: legH + 6.4 * u + lookY),
                              width: 1.3 * u, height: 2.2 * u,
                              expression: pose.expression, open: pose.eyeOpen,
                              color: Self.eyeColor, corner: 0.5 * u)
        }

        // 嘴巴位置的命令行光标：清醒时一闪一闪，睡着时不亮
        let awake = pose.expression != .sleeping
        let blinkOn = sin(pose.time * .pi * 2.2) > 0 || pose.walkAmount > 0.5
        if awake && blinkOn {
            ctx.setFillColor(Self.cursorColor)
            let w: CGFloat = pose.expression == .happy ? 3.4 * u : 2.2 * u
            RenderKit.fillRoundedRect(ctx, CGRect(x: -w / 2 + lookX * 0.6, y: legH + 3.3 * u + lookY * 0.5,
                                                  width: w, height: 0.6 * u), 0.2 * u)
        }
    }
}
