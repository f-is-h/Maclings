import CoreGraphics

/// Claude：橙色方块身体、两只竖条眼睛、两侧小钳子、四条小短腿
struct ClaudeRenderer: PetRenderer {
    /// 绘制网格单位：身体宽 14 格
    private static let unit: CGFloat = 5
    static let metrics = PetMetrics(bodyWidth: 14 * unit, height: 11.5 * unit, eyeHeight: 8 * unit)

    private static let bodyColor = CGColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)
    private static let eyeColor = CGColor(srgbRed: 0.09, green: 0.07, blue: 0.06, alpha: 1)

    func draw(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics) {
        let u = m.bodyWidth / 14
        let legH = 3 * u
        let bodyH = 8.5 * u
        let face: CGFloat = pose.facing >= 0 ? 1 : -1

        RenderKit.applyBodyTransform(ctx, pose)
        ctx.setFillColor(Self.bodyColor)

        // 腿：对角两条一组交替抬起；悬空时变长并乱晃
        let legW = 1.5 * u
        let legXs: [CGFloat] = [-5.3, -2.7, 2.7, 5.3]
        for (i, lx) in legXs.enumerated() {
            let phase = pose.walkPhase + (i % 2 == 0 ? 0 : .pi)
            let lift = max(0, sin(phase)) * 1.3 * u * pose.walkAmount
            let swing = CGFloat(sin(pose.time * 10 + Double(i) * 1.7)) * pose.dangle * 0.5 * u
            let len = legH * (1 + 0.3 * pose.dangle)
            let top = legH + 0.5 * u
            let bottom = legH - len + lift
            RenderKit.fillRoundedRect(ctx, CGRect(x: lx * u - legW / 2 + swing, y: bottom,
                                                  width: legW, height: top - bottom), 0.3 * u)
        }

        // 两侧的小钳子
        let armY = legH + 3.0 * u + pose.armRaise * 2.6 * u
        for side: CGFloat in [-1, 1] {
            let wiggle = CGFloat(sin(pose.time * 16)) * pose.armWiggle * 0.9 * u * side
            let x = side > 0 ? 6.6 * u : -6.6 * u - 2.4 * u
            RenderKit.fillRoundedRect(ctx, CGRect(x: x, y: armY + wiggle, width: 2.4 * u, height: 1.9 * u), 0.35 * u)
        }

        // 身体
        RenderKit.fillRoundedRect(ctx, CGRect(x: -7 * u, y: legH, width: 14 * u, height: bodyH), 0.9 * u)

        // 眼睛：视线 x 要抵消转身时的镜像
        let lookX = pose.look.dx * face * 1.3 * u
        let lookY = pose.look.dy * 0.9 * u
        let eyeY = legH + 5.0 * u + lookY
        for side: CGFloat in [-1, 1] {
            RenderKit.drawEye(ctx, center: CGPoint(x: side * 3.0 * u + lookX, y: eyeY),
                              width: 1.3 * u, height: 2.5 * u,
                              expression: pose.expression, open: pose.eyeOpen,
                              color: Self.eyeColor, corner: 0.3 * u)
        }
    }
}
