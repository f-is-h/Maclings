import CoreGraphics
import Foundation

/// Claude（Clawd）：像素风，按网格一格一格画。
/// 网格坐标：x 以脚底中心为 0（-12...12），y 以脚底为 0 向上（0...16）。
/// 正面结构：身体 16×12、两只眼睛各 2×2、两侧手臂各 4×4、四条腿各 2×4。
struct ClaudeRenderer: PetRenderer {
    /// 每个像素格的边长（点）
    private static let pixel: CGFloat = 4
    static let metrics = PetMetrics(bodyWidth: 16 * pixel, height: 16 * pixel, eyeHeight: 13 * pixel)

    private static let bodyColor = CGColor(srgbRed: 0xd9 / 255.0, green: 0x77 / 255.0, blue: 0x57 / 255.0, alpha: 1)
    private static let shadeColor = CGColor(srgbRed: 0xbe / 255.0, green: 0x68 / 255.0, blue: 0x4d / 255.0, alpha: 1)
    private static let eyeColor = CGColor(srgbRed: 0x14 / 255.0, green: 0x14 / 255.0, blue: 0x13 / 255.0, alpha: 1)

    func draw(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics) {
        let p = m.bodyWidth / 16
        RenderKit.applyBodyTransform(ctx, pose, flip: false)

        let dir: Int = pose.facing >= 0 ? 1 : -1
        // 侧身程度量化成 0...3 格，像素风必须一格一格地变
        let tq = Int((clamp(pose.turn, 0, 1) * 3).rounded())

        /// 画一个像素矩形；x 按朝向镜像（以“面朝右”为准来写坐标）
        func cell(_ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1, _ color: CGColor, mirror: Bool = true) {
            let fx = (mirror && dir < 0) ? -(x + w) : x
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: CGFloat(fx) * p, y: CGFloat(y) * p, width: CGFloat(w) * p, height: CGFloat(h) * p))
        }

        // 腿：两组交替抬起；悬空时变长并左右晃
        let legXs = [-8, -4, 2, 6]
        for (i, lx) in legXs.enumerated() {
            let phase = pose.walkPhase + (i % 2 == 0 ? 0 : .pi)
            let lift = Int((max(0, sin(phase)) * 2 * pose.walkAmount).rounded())
            let swing = pose.dangle > 0.5 ? (Int((sin(pose.time * 10 + Double(i) * 1.7) * 1.4).rounded())) : 0
            let len = pose.dangle > 0.5 ? 5 : 4
            // 侧身时最靠后的那条腿在阴影里
            let color = (tq >= 2 && i == 0) ? Self.shadeColor : Self.bodyColor
            cell(lx + swing, 4 - len + lift, 2, len - lift, color)
        }

        // 手臂
        let raise = Int((clamp(pose.armRaise, 0, 1.2) * 4).rounded())
        let wiggle = Int((sin(pose.time * 16) * Double(pose.armWiggle) * 1.2).rounded())
        if tq == 0 {
            cell(-12, 8 + raise - wiggle, 4, 4, Self.bodyColor)
            cell(8, 8 + raise + wiggle, 4, 4, Self.bodyColor)
        } else {
            // 四分之三侧面：后面的手臂缩到阴影里、位置更高；前面的手臂内侧有一格阴影
            cell(-11, 10 + raise - wiggle, 3, 4, Self.shadeColor)
            cell(8, 8 + raise + wiggle, 3, 4, Self.bodyColor)
            cell(8, 8 + raise + wiggle, 1, 4, Self.shadeColor)
        }

        // 身体
        cell(-8, 4, 16, 12, Self.bodyColor)
        if tq > 0 { cell(-8, 4, tq, 12, Self.shadeColor) }

        // 眼睛：侧身时整张脸往前挪，后面那只眼睛挪得多
        let lookX = Int(clamp((pose.look.dx * 1.6).rounded(), -1, 1))
        let lookY = Int(clamp((pose.look.dy * 1.6).rounded(), -1, 1))
        let backShift = tq
        let frontShift = tq >= 2 ? 1 : 0
        // 视线在世界坐标里，画的时候要换回“面朝右”的坐标
        let lx = lookX * dir
        drawEye(cell, x: -6 + backShift + lx, y: 12 + lookY, pose)
        drawEye(cell, x: 4 + frontShift + lx, y: 12 + lookY, pose)
    }

    /// (x, y) 是 2×2 眼睛的左下角
    private func drawEye(_ cell: (Int, Int, Int, Int, CGColor, Bool) -> Void, x: Int, y: Int, _ pose: PetPose) {
        let c = Self.eyeColor
        func dot(_ dx: Int, _ dy: Int, _ w: Int = 1, _ h: Int = 1) { cell(x + dx, y + dy, w, h, c, true) }
        switch pose.expression {
        case .normal:
            if pose.eyeOpen < 0.35 { dot(0, 0, 2, 1) } else { dot(0, 0, 2, 2) }
        case .focused:
            dot(0, 1, 2, 1)
        case .sleepy:
            dot(0, 0, 2, 1)
        case .surprised:
            dot(0, -1, 2, 3)
        case .happy:          // ^
            dot(-1, 0); dot(0, 1, 2, 1); dot(2, 0)
        case .sleeping:       // ∪
            dot(-1, 1); dot(0, 0, 2, 1); dot(2, 1)
        case .dizzy:          // ×
            dot(-1, -1); dot(1, -1); dot(0, 0); dot(-1, 1); dot(1, 1)
        }
    }
}
