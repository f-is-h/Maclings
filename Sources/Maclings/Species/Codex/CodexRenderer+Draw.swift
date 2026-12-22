// Codex 绘制：入口、脑袋、手臂、手指、笔记本

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 绘制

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
        // 落地压扁、蓄力、呼吸这些弹簧效果，矢量画可以直接缩放
        ctx.concatenate(bodyTransform(pose, rig, mirror: mirror))
        // 描边粗细（参考画布像素）。像素感开着时至少一格宽，细于一格的描边在低分辨率里会被糊成浅色
        let o: CGFloat = max(3, pose.pixelCell * 1.05 / Self.k)
        let up = self.up(rig)

        // 腿
        switch rig.legs {
        case .stand: drawStandingLegs(ctx, rig, pose: pose, o: o)
        case .stride(let a, let b): drawStrideLegs(ctx, a, b, up: up, o: o)
        case .sit, .dangle: break  // 坐着、耷拉的腿画在身体前面
        case .chain(let far, _): drawLegChain(ctx, far, o: o, color: Self.farLimb)
        case .feet(let a, let b, let front):
            if !front { drawFeetLegs(ctx, a, b, up: up, o: o) }
            else if rig.legSide > 0.5 { drawFeetLeg(ctx, -1, a, side: rig.legSide, up: up, o: o, far: true) }
        }

        // 身后的手
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: false)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: false, force: rig.armRFront, shoulder: rig.shoulderR)
        if !(rig.armR.inFront || rig.armRFront) { drawPointer(ctx, rig, up: up, o: o) }

        // 身体
        // 侧身时躯干收窄（侧面看更薄），往墙那边（+x）靠
        let narrow: CGFloat = 0   // 用户觉得躯干保持正面就好，只把腿画成侧面
        let bodyX0 = 63 + narrow * 1.2, bodyX1 = 129 - narrow * 0.8
        let body = rect(bodyX0, 142 - up, bodyX1, 186 - up + rig.torsoStretch)
        let bodyPath = CGPath(roundedRect: body, cornerWidth: R(18), cornerHeight: R(18), transform: nil)
        fillWithOutline(ctx, bodyPath, o) {
            ctx.drawLinearGradient(Self.bodyGradient, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
        }
        if false {
            // 侧面：看不到胸口的字，只有一道侧缝
            let cx = (bodyX0 + bodyX1) / 2 + 8
            ctx.setStrokeColor(Self.vent)
            ctx.setLineWidth(R(3))
            ctx.setLineCap(.round)
            ctx.move(to: P(cx, 152 - up)); ctx.addLine(to: P(cx, 174 - up))
            ctx.strokePath()
        } else if rig.back {
            // 背面：没有胸口的字，只有一块小小的面板
            ctx.setStrokeColor(Self.vent)
            ctx.setLineWidth(R(3))
            ctx.stroke(rect(84, 152 - up, 108, 170 - up).insetBy(dx: R(1), dy: R(1)))
        } else {
            // 胸口的 >-
            ctx.setStrokeColor(Self.chest)
            ctx.setLineWidth(R(4))
            ctx.setLineCap(.square)
            ctx.setLineJoin(.miter)
            ctx.move(to: P(84, 154 - up)); ctx.addLine(to: P(91, 159 - up)); ctx.addLine(to: P(84, 164 - up))
            ctx.move(to: P(97, 160 - up)); ctx.addLine(to: P(108, 160 - up))
            ctx.strokePath()
        }

        switch rig.legs {
        case .stand, .stride: break
        case .chain(_, let near): drawLegChain(ctx, near, o: o)
        case .sit: drawSittingLegs(ctx, up: up, o: o)
        case .dangle(let ph): drawDanglingLegs(ctx, up: up, phase: ph, o: o)
        case .feet(let a, let b, let front):
            if front {
                if rig.legSide > 0.5 { drawFeetLeg(ctx, 1, b, side: rig.legSide, up: up, o: o, far: false) }
                else { drawFeetLegs(ctx, a, b, up: up, o: o, side: rig.legSide) }
            }
        }

        // 脑袋（看东西时也跟着往那边挪一点）
        ctx.saveGState()
        ctx.concatenate(headTransform(rig))
        ctx.setFillColor(Self.outline)
        ctx.addPath(headPath(grow: o)); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(headPath(grow: 0)); ctx.clip()
        ctx.drawLinearGradient(Self.headGradient, start: P(96, 30), end: P(96, 145), options: [])
        if rig.back {
            drawBackOfHead(ctx)
        }
        if !rig.back || rig.peek {
            // 屏幕：沿着视线方向在脑袋表面滑动，越靠边越扁；偷看时只从侧边露出一条
            let g = screenGeometry(rig)
            ctx.translateBy(x: g.center.x, y: g.center.y)
            ctx.scaleBy(x: g.sx, y: g.sy)
            ctx.translateBy(x: -g.center.x, y: -g.center.y)
            let scr = rect(60 + g.dx, 74 + g.dy, 146 + g.dx, 131 + g.dy)
            ctx.setFillColor(Self.screenRim)
            ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: -R(2), dy: -R(2)), cornerWidth: R(14), cornerHeight: R(14), transform: nil))
            ctx.fillPath()
            ctx.setFillColor(Self.screen)
            ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: R(1), dy: R(1)), cornerWidth: R(11), cornerHeight: R(11), transform: nil))
            ctx.fillPath()
            drawFace(ctx, rig.face, dx: g.dx, dy: g.dy)
        }
        ctx.restoreGState()
        ctx.restoreGState()

        if rig.laptop { drawLaptop(ctx) }
        if let g = rig.guitar { drawGuitar(ctx, g, o: o) }

        // 身前的手（抱头、托下巴、打字、捂耳朵……）
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: true)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: true, force: rig.armRFront, shoulder: rig.shoulderR)
        if rig.armR.inFront || rig.armRFront { drawPointer(ctx, rig, up: up, o: o) }
        if rig.gripFront {
            for (arm, side) in [(rig.armL, CGFloat(-1)), (rig.armR, 1)] {
                let h = handPoint(arm, side: side, up: up).hand
                ctx.saveGState()
                ctx.setFillColor(Self.bodyTop)
                ctx.setStrokeColor(Self.outline)
                ctx.setLineWidth(R(o * 2))
                ctx.addEllipse(in: circle(h.x, h.y, 9.5))
                ctx.drawPath(using: .fillStroke)
                ctx.restoreGState()
            }
        }
    }

    /// 后脑勺：几道散热缝
    private func drawBackOfHead(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(Self.vent)
        ctx.setLineWidth(R(4))
        ctx.setLineCap(.round)
        for y: CGFloat in [96, 106, 116] {
            ctx.move(to: P(78, y)); ctx.addLine(to: P(114, y))
        }
        ctx.strokePath()
        // 一个小小的高光，让后脑勺看起来是圆的
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.18))
        ctx.fillEllipse(in: rect(56, 52, 92, 70))
        ctx.restoreGState()
    }

    /// 带深色描边的胶囊（手臂、腿）
    private func capsule(_ ctx: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, color: CGColor, o: CGFloat) {
        let path = CGMutablePath()
        path.move(to: P(a.x, a.y))
        path.addLine(to: P(b.x, b.y))
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.addPath(path)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(width + o * 2))
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(R(width))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 手臂是一段从肩膀到手的胶囊。side：-1 画面左，1 画面右
    private func drawArm(_ ctx: CGContext, _ arm: Arm, side: CGFloat, up: CGFloat, o: CGFloat, front: Bool, force: Bool = false,
                         shoulder moved: CGPoint? = nil) {
        guard (arm.inFront || force) == front else { return }
        var (shoulder, hand) = handPoint(arm, side: side, up: up)
        if let m = moved { shoulder = m }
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
        if case .ears = arm {
            // 捂耳朵：胳膊顺着一道往外鼓的弧线绕上去，手按在脑袋侧面（一整条，不分两节）
            let ctrl = CGPoint(x: 96 + side * 92, y: 132 - up)
            let path = CGMutablePath()
            path.move(to: P(shoulder.x, shoulder.y))
            path.addQuadCurve(to: P(hand.x, hand.y), control: P(ctrl.x, ctrl.y))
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
            return
        }
        capsule(ctx, from: shoulder, to: hand, width: 19, color: Self.bodyTop, o: o)
        if case .punch(let e) = arm, e > 0.5 {
            // 出拳：拳头大一圈，后面拖两道速度线
            let c = circle(hand.x + side * 3, hand.y, 12)
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: c)
            ctx.drawPath(using: .fillStroke)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(2.5))
            ctx.setLineCap(.round)
            for dy: CGFloat in [-9, 0, 9] {
                ctx.move(to: P(hand.x - side * 22, hand.y + dy)); ctx.addLine(to: P(hand.x - side * 34, hand.y + dy))
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// 拳头的半径（参考像素）：比手臂（宽 19）粗一圈，伸出来的食指才看得出是从手里伸出来的
    private static let fistRadius: CGFloat = 11.5

    /// 骨架右手的手腕、拳头圆心、食指末端（参考坐标）。没有 wristR / fingerR 时返回 nil
    private func pointerGeometry(_ rig: Rig, up: CGFloat) -> (wrist: CGPoint, fist: CGPoint, fingerEnd: CGPoint?)? {
        guard rig.wristR != nil || rig.fingerR != nil else { return nil }
        let h = handPoint(rig.armR, side: 1, up: up).hand
        let w = rig.wristR ?? .zero
        let fist = CGPoint(x: h.x + w.dx, y: h.y + w.dy)
        guard let fv = rig.fingerR, hypot(fv.dx, fv.dy) > 0.5 else { return (h, fist, nil) }
        return (h, fist, CGPoint(x: fist.x + fv.dx, y: fist.y + fv.dy))
    }

    /// 食指尖的外沿（参考坐标）：食指末端再往外推半个食指宽加描边。没有食指返回 nil
    func pointerTip(_ rig: Rig, up: CGFloat, o: CGFloat) -> CGPoint? {
        guard let g = pointerGeometry(rig, up: up), let end = g.fingerEnd else { return nil }
        let len = max(0.001, hypot(end.x - g.fist.x, end.y - g.fist.y))
        let ext = fingerInset(o)
        return CGPoint(x: end.x + (end.x - g.fist.x) / len * ext, y: end.y + (end.y - g.fist.y) / len * ext)
    }

    /// 手腕（耷拉下去的那一小段）、拳头和食指：先把描边都画完再填色，关节处不会有一道深色的缝
    private func drawPointer(_ ctx: CGContext, _ rig: Rig, up: CGFloat, o: CGFloat) {
        guard let g = pointerGeometry(rig, up: up) else { return }
        let fist = circle(g.fist.x, g.fist.y, Self.fistRadius)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setStrokeColor(Self.outline)
        ctx.setFillColor(Self.outline)
        // 描边：手腕那一段、拳头、食指
        ctx.setLineWidth(R(Self.palmWidth + o * 2))
        ctx.move(to: P(g.wrist.x, g.wrist.y)); ctx.addLine(to: P(g.fist.x, g.fist.y)); ctx.strokePath()
        ctx.fillEllipse(in: fist.insetBy(dx: -R(o), dy: -R(o)))
        if let e = g.fingerEnd {
            ctx.setLineWidth(R(Self.fingerWidth + o * 2))
            ctx.move(to: P(g.fist.x, g.fist.y)); ctx.addLine(to: P(e.x, e.y)); ctx.strokePath()
        }
        // 填色
        ctx.setStrokeColor(Self.bodyTop)
        ctx.setFillColor(Self.bodyTop)
        ctx.setLineWidth(R(Self.palmWidth))
        ctx.move(to: P(g.wrist.x, g.wrist.y)); ctx.addLine(to: P(g.fist.x, g.fist.y)); ctx.strokePath()
        ctx.fillEllipse(in: fist)
        if let e = g.fingerEnd {
            ctx.setLineWidth(R(Self.fingerWidth))
            ctx.move(to: P(g.fist.x, g.fist.y)); ctx.addLine(to: P(e.x, e.y)); ctx.strokePath()
        }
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

    /// 先画加粗的深色外轮廓，再在原形状里填充
    func fillWithOutline(_ ctx: CGContext, _ path: CGPath, _ o: CGFloat, fill: () -> Void) {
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
