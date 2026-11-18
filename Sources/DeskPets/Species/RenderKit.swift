import CoreGraphics

/// 各个物种共用的绘制小工具
enum RenderKit {
    static func fillRoundedRect(_ ctx: CGContext, _ r: CGRect, _ radius: CGFloat) {
        guard r.width > 0, r.height > 0 else { return }
        let rr = min(radius, r.width / 2, r.height / 2)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: rr, cornerHeight: rr, transform: nil))
        ctx.fillPath()
    }

    /// 画一只眼睛。不同表情的眼睛形状在这里统一处理，新物种可以直接复用。
    static func drawEye(_ ctx: CGContext, center c: CGPoint, width w: CGFloat, height h: CGFloat,
                        expression: Expression, open: CGFloat, color: CGColor, corner: CGFloat) {
        ctx.setFillColor(color)
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch expression {
        case .normal, .focused:
            let eh = max(h * open * (expression == .focused ? 0.62 : 1), w * 0.35)
            fillRoundedRect(ctx, CGRect(x: c.x - w / 2, y: c.y - eh / 2, width: w, height: eh), corner)
        case .surprised:
            let ww = w * 1.25
            let eh = max(h * 1.3 * open, w * 0.35)
            fillRoundedRect(ctx, CGRect(x: c.x - ww / 2, y: c.y - eh / 2, width: ww, height: eh), corner)
        case .sleepy:
            let eh = max(h * 0.36 * open, w * 0.3)
            fillRoundedRect(ctx, CGRect(x: c.x - w / 2, y: c.y - h * 0.32, width: w, height: eh), corner)
        case .happy:
            ctx.setLineWidth(w * 0.7)
            ctx.move(to: CGPoint(x: c.x - w * 0.95, y: c.y - h * 0.12))
            ctx.addLine(to: CGPoint(x: c.x, y: c.y + h * 0.3))
            ctx.addLine(to: CGPoint(x: c.x + w * 0.95, y: c.y - h * 0.12))
            ctx.strokePath()
        case .sleeping:
            ctx.setLineWidth(w * 0.6)
            ctx.move(to: CGPoint(x: c.x - w * 0.95, y: c.y - h * 0.1))
            ctx.addQuadCurve(to: CGPoint(x: c.x + w * 0.95, y: c.y - h * 0.1),
                             control: CGPoint(x: c.x, y: c.y - h * 0.45))
            ctx.strokePath()
        case .dizzy:
            ctx.setLineWidth(w * 0.55)
            let s = w * 0.8
            ctx.move(to: CGPoint(x: c.x - s, y: c.y - s))
            ctx.addLine(to: CGPoint(x: c.x + s, y: c.y + s))
            ctx.move(to: CGPoint(x: c.x - s, y: c.y + s))
            ctx.addLine(to: CGPoint(x: c.x + s, y: c.y - s))
            ctx.strokePath()
        }
    }

    /// 把 pose 里的整体变换（浮动、倾斜、挤压、转身）应用到画布
    /// flip 为 false 时不做镜像（由绘制器自己处理朝向，比如像素风的侧身）
    static func applyBodyTransform(_ ctx: CGContext, _ pose: PetPose, flip: Bool = true) {
        ctx.translateBy(x: 0, y: pose.lift)
        ctx.rotate(by: pose.tilt)
        if flip {
            let face: CGFloat = pose.facing >= 0 ? 1 : -1
            // 转身时先变窄再翻过去，看起来像真的转了个身
            ctx.scaleBy(x: pose.scaleX * max(abs(pose.facing), 0.15) * face, y: pose.scaleY)
        } else {
            ctx.scaleBy(x: pose.scaleX, y: pose.scaleY)
        }
    }
}
