// Codex 腿的画法

import CoreGraphics
import Foundation

extension CodexRenderer {
    /// 原版的方块腿：蹲下时变短
    // MARK: 腿（统一画法）
    //
    // 每条腿都是"胯 → 脚"：胯在身体底下固定的两个位置（藏在身子后面），脚由姿势给。
    // 腿是一个顺着胯→脚方向的圆角长条（宽 18、圆角 8，竖直时和原版站姿逐像素一致）；
    // 胯到脚比自然长度短时膝盖弯成两段，比最长还远时脚被拉回最长处，所以任何姿势里腿都不会忽长忽短。

    /// 腿的宽度和圆角（参考像素）
    private static let legWidth: CGFloat = 18, legCorner: CGFloat = 8
    /// 自然长度：胯的顶边到脚底（原版站姿 176 → 199）
    static let legLength: CGFloat = 23
    /// 最长能伸多长（够墙、蹬地时）
    private static let legReach: CGFloat = 30
    /// 两条腿的中线和胯的顶边
    static let hipX: [CGFloat] = [83, 109]
    static let hipY: CGFloat = 176

    /// 参考画布坐标 → 画布坐标（和 P 一样）
    var refToCanvas: CGAffineTransform {
        CGAffineTransform(a: Self.k, b: 0, c: 0, d: -Self.k, tx: -96 * Self.k, ty: 199 * Self.k)
    }

    /// 一段腿：从 a（顶边中点）到 b（底边中点）的圆角长条
    private func legSegment(_ a: CGPoint, _ b: CGPoint) -> CGPath {
        let dx = b.x - a.x, dy = b.y - a.y
        if dx == 0 && dy > 0 {
            // 竖直的腿直接按原版的矩形画，保证站姿逐像素一致
            let w = Self.legWidth
            let r = rect(a.x - w / 2, a.y, a.x + w / 2, a.y + max(10, dy))
            return CGPath(roundedRect: r, cornerWidth: R(Self.legCorner), cornerHeight: R(Self.legCorner), transform: nil)
        }
        let len = max(10, hypot(dx, dy))
        // 局部坐标：y 轴顺着 a → b
        let ang = atan2(dy, dx) - .pi / 2
        var t = CGAffineTransform(rotationAngle: ang).concatenating(CGAffineTransform(translationX: a.x, y: a.y)).concatenating(refToCanvas)
        let w = Self.legWidth
        return CGPath(roundedRect: CGRect(x: -w / 2, y: 0, width: w, height: len),
                      cornerWidth: Self.legCorner, cornerHeight: Self.legCorner, transform: &t)
    }

    /// 画一条腿。knee：膝盖往哪边弯（参考画布方向，y 向下）；straight：不弯（站姿的腿按原版伸缩）
    private func drawLeg(_ ctx: CGContext, hip: CGPoint, foot: CGPoint, knee: CGVector, o: CGFloat,
                         color: CGColor? = nil, straight: Bool = false) {
        var f = foot
        var dx = f.x - hip.x, dy = f.y - hip.y
        var d = max(0.001, hypot(dx, dy))
        if !straight && d > Self.legReach {
            f = CGPoint(x: hip.x + dx / d * Self.legReach, y: hip.y + dy / d * Self.legReach)
            dx = f.x - hip.x; dy = f.y - hip.y; d = Self.legReach
        }
        var segs = [legSegment(hip, f)]
        if !straight && d < Self.legLength - 0.5 {
            // 两段各占一半长度，膝盖从中点往 knee 那一侧顶出去
            let half = Self.legLength / 2
            let bulge = sqrt(max(0, half * half - d * d / 4))
            var nx = -dy / d, ny = dx / d
            if nx * knee.dx + ny * knee.dy < 0 { nx = -nx; ny = -ny }
            let k = CGPoint(x: (hip.x + f.x) / 2 + nx * bulge, y: (hip.y + f.y) / 2 + ny * bulge)
            segs = [legSegment(hip, k), legSegment(k, f)]
        }
        // 先把所有段的描边画完，再填色，关节处不会有一道缝
        ctx.saveGState()
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(o) * 2)
        ctx.setLineJoin(.round)
        for p in segs { ctx.addPath(p); ctx.strokePath() }
        ctx.setFillColor(color ?? Self.bodyBottom)
        for p in segs {
            ctx.saveGState(); ctx.addPath(p); ctx.clip(); ctx.fill(p.boundingBoxOfPath); ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    /// 一串点连成的腿（.chain）：先画完所有段的描边再填色，关节处没有缝
    func drawLegChain(_ ctx: CGContext, _ pts: [CGPoint], o: CGFloat, color: CGColor? = nil) {
        guard pts.count >= 2 else { return }
        let segs = zip(pts, pts.dropFirst()).map { legSegment($0, $1) }
        ctx.saveGState()
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(o) * 2)
        ctx.setLineJoin(.round)
        for p in segs { ctx.addPath(p); ctx.strokePath() }
        ctx.setFillColor(color ?? Self.bodyBottom)
        for p in segs {
            ctx.saveGState(); ctx.addPath(p); ctx.clip(); ctx.fill(p.boundingBoxOfPath); ctx.restoreGState()
        }
        // 关节处补一个圆，弯折的地方不露出方角
        for q in pts.dropFirst().dropLast() {
            ctx.fillEllipse(in: circle(q.x, q.y, Self.legWidth / 2))
        }
        ctx.restoreGState()
    }

    /// 站着、走路、跳：两条腿竖直向下，按原版的 legL / legR 平移和收短
    func drawStandingLegs(_ ctx: CGContext, _ rig: Rig, pose: PetPose, o: CGFloat) {
        for i in 0..<2 {
            let leg = i == 0 ? rig.legL : rig.legR
            let dragged = pose.dragged || pose.stance == .dragged
            let swing = CGFloat(sin(pose.time * 9 + Double(i) * 2)) * (dragged ? 4 : 0)
            let top = Self.hipY - rig.lift + rig.squat * 0.6
            let bottom = Self.hipY + Self.legLength - rig.lift - leg.lift + (dragged ? 5 : 0)
            let x = Self.hipX[i] + leg.dx + swing
            drawLeg(ctx, hip: CGPoint(x: x, y: top), foot: CGPoint(x: x, y: max(bottom, top + 10)),
                    knee: CGVector(dx: 0, dy: -1), o: o, straight: true)
        }
    }

    /// 走路：胯固定在身体下面，腿从胯斜着伸到脚底；脚抬起来时膝盖往前弯
    func drawStrideLegs(_ ctx: CGContext, _ a: CGVector, _ b: CGVector, up: CGFloat, o: CGFloat) {
        for (i, f) in [a, b].enumerated() {
            let hip = CGPoint(x: Self.hipX[i], y: Self.hipY - up)
            let foot = CGPoint(x: Self.hipX[i] + f.dx, y: Self.hipY + Self.legLength - f.dy)
            drawLeg(ctx, hip: hip, foot: foot, knee: CGVector(dx: 1, dy: 0), o: o)
        }
    }

    /// 坐着：两条腿朝前摊开，露出脚掌
    func drawSittingLegs(_ ctx: CGContext, up: CGFloat, o: CGFloat) {
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            let hip = CGPoint(x: Self.hipX[i], y: Self.hipY - up)
            let foot = CGPoint(x: 96 + s * 30, y: 199)
            drawLeg(ctx, hip: hip, foot: foot, knee: CGVector(dx: s, dy: -1), o: o)
            // 脚掌朝着镜头，是一个扁扁的椭圆
            let sole = circle(foot.x + s * 2, foot.y - 6, 9).insetBy(dx: 0, dy: R(1.5))
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: sole)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }
    }

    /// 悬空耷拉：腿伸直往下垂，绕胯前后晃（长度和站着时一样）
    func drawDanglingLegs(_ ctx: CGContext, up: CGFloat, phase: CGFloat, o: CGFloat) {
        for i in 0..<2 {
            let a = sin(phase * 3.2 + CGFloat(i) * 2.1) * 0.22
            let hip = CGPoint(x: Self.hipX[i], y: Self.hipY - up)
            let foot = CGPoint(x: hip.x + sin(a) * Self.legLength, y: hip.y + cos(a) * Self.legLength)
            drawLeg(ctx, hip: hip, foot: foot, knee: CGVector(dx: 0, dy: -1), o: o)
        }
    }

    /// 从胯连到指定的脚（参考画布绝对坐标，给的是脚掌中心）
    func drawFeetLegs(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, up: CGFloat, o: CGFloat, side: CGFloat = 0) {
        for (s, foot) in [(CGFloat(-1), a), (1, b)] {
            drawFeetLeg(ctx, s, foot, side: side, up: up, o: o, far: false)
        }
    }

    /// 一条钉在指定位置的腿。side > 0（侧身攀岩）时是一根直腿，从胯指向落脚点、长度按距离算（有上限），不弯膝盖；
    /// 正面时膝盖往外撇。远处那条腿颜色暗一点
    func drawFeetLeg(_ ctx: CGContext, _ s: CGFloat, _ foot: CGPoint, side: CGFloat, up: CGFloat, o: CGFloat, far: Bool) {
        let i = s < 0 ? 0 : 1
        // 侧身（攀岩）时胯长在躯干靠墙的那一半，和墙之间留一段距离，腿才能横着蹬墙
        let hip = CGPoint(x: Self.hipX[i] * (1 - side) + (96 + (s < 0 ? 18 : 26)) * side, y: Self.hipY - up)
        // 给的是脚掌中心，腿的底边再往外延半个脚掌
        let dx = foot.x - hip.x, dy = foot.y - hip.y
        let d = max(0.001, hypot(dx, dy))
        let end = CGPoint(x: foot.x + dx / d * Self.legWidth / 2, y: foot.y + dy / d * Self.legWidth / 2)
        if side > 0.5 {
            // 侧身攀岩：腿一直是直的（不弯膝盖），一直伸到脚踩的那一点（墙上），
            // 胯离墙有一段距离，腿才能横着蹬墙；靠里的胯更远，所以长度按到落脚点的距离算（有上限）
            let de = max(0.001, hypot(end.x - hip.x, end.y - hip.y))
            let L = min(max(de, Self.legLength), 46)
            let straightEnd = CGPoint(x: hip.x + (end.x - hip.x) / de * L, y: hip.y + (end.y - hip.y) / de * L)
            drawLeg(ctx, hip: hip, foot: straightEnd, knee: .zero, o: o, color: far ? Self.farLimb : nil, straight: true)
            return
        }
        let knee = CGVector(dx: s, dy: 0)
        drawLeg(ctx, hip: hip, foot: end, knee: knee, o: o, color: far ? Self.farLimb : nil)
    }
}
