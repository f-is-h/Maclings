// 睡帽、掏出来戴上、天气（墨镜、围巾、雨、雪、雪人）
import CoreGraphics
import Foundation

extension Scene {
    // MARK: 睡帽

    func nightcap() {
        let bw = max(20, a.body.width * 0.6)
        let base = CGPoint(x: a.headTop.x, y: a.headTop.y - 3)
        let sway = sin(t * 1.5) * 1.5
        let tip = CGPoint(x: base.x - dir * bw * 0.6 + sway, y: base.y + 8)
        // 软塌塌的锥形，尖儿耷拉到脑后
        let cone = CGMutablePath()
        cone.move(to: CGPoint(x: base.x - bw * 0.42, y: base.y + 2))
        cone.addCurve(to: tip, control1: CGPoint(x: base.x - bw * 0.3, y: base.y + 14),
                      control2: CGPoint(x: base.x - dir * bw * 0.1, y: base.y + 21))
        cone.addCurve(to: CGPoint(x: base.x + bw * 0.42, y: base.y + 2), control1: CGPoint(x: base.x + dir * bw * 0.05, y: base.y + 15),
                      control2: CGPoint(x: base.x + bw * 0.38, y: base.y + 12))
        cone.closeSubpath()
        p.fillStroke(cone, fill: Pal.cap)
        // 一道条纹
        if !p.px {
            ctx.saveGState()
            ctx.addPath(cone); ctx.clip()
            p.stroke({ let s = CGMutablePath(); s.move(to: CGPoint(x: base.x - bw * 0.5, y: base.y + 8))
                s.addQuadCurve(to: CGPoint(x: base.x + bw * 0.5, y: base.y + 9), control: CGPoint(x: base.x, y: base.y + 13)); return s }(),
                     Pal.capStripe, width: 2.4)
            ctx.restoreGState()
        }
        // 毛茸茸的帽檐
        let brim = CGRect(x: base.x - bw / 2, y: base.y - 2.5, width: bw, height: 5)
        p.fillStroke(CGPath(roundedRect: brim, cornerWidth: p.px ? 0 : 2.5, cornerHeight: p.px ? 0 : 2.5, transform: nil), fill: Pal.white)
        // 小球
        p.circle(tip, 3.2, fill: Pal.white, stroke: Pal.outline)
    }

    // MARK: 掏出来、戴上

    /// 东西从手里冒出来：以手为中心从小变大，冒出来时抖两下
    func pop(_ v: CGFloat, at c: CGPoint, _ draw: () -> Void) {
        guard v < 0.999 else { draw(); return }
        let k = max(0.01, smoothV(v))
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: sin(t * 28) * 0.18 * (1 - k))
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -c.x, y: -c.y)
        draw()
        ctx.restoreGState()
    }

    /// 戴上的过程：前 30% 从手里掏出来（冒出来、抖一抖），中间一直拿在手里跟着手走（手由"戴上"动作举到头上），
    /// 最后 20% 从手挪到戴的位置。收起来时 v 倒着走：先从头上回到手里，再跟着手放下、缩回去
    func putOn(_ v: CGFloat, at wear: CGPoint, _ draw: () -> Void) {
        guard v < 0.999 else { draw(); return }
        let popK = smoothV(min(1, v / 0.3)), move = smoothV(max(0, (v - 0.8) / 0.2))
        let h = a.hand
        let p = CGPoint(x: h.x + (wear.x - h.x) * move, y: h.y + (wear.y - h.y) * move)
        let k = max(0.01, popK * (0.7 + 0.3 * move))
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: sin(t * 24) * 0.15 * (1 - popK))
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -wear.x, y: -wear.y)
        draw()
        ctx.restoreGState()
    }

    func smoothV(_ x: CGFloat) -> CGFloat { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }

    // MARK: 天气

    /// 墨镜：两片圆角黑镜片 + 横梁，按脸的位置和身宽缩放
    func sunglasses() {
        let bw = a.body.width
        let lw = max(5, bw * 0.24), lh = max(3.5, bw * 0.15)
        let gap = max(2, bw * 0.12)
        let c = CGPoint(x: a.face.x, y: a.face.y)
        let r: CGFloat = p.px ? 0 : lh * 0.45
        for sx in [-1.0, 1.0] as [CGFloat] {
            let rect = CGRect(x: c.x + sx * (gap / 2 + lw / 2) - lw / 2, y: c.y - lh / 2, width: lw, height: lh)
            p.fillStroke(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil), fill: Pal.shades)
            // 一道反光
            if !p.px {
                let g = CGMutablePath()
                g.move(to: CGPoint(x: rect.minX + lw * 0.22, y: rect.maxY - lh * 0.3))
                g.addLine(to: CGPoint(x: rect.minX + lw * 0.45, y: rect.maxY - lh * 0.3))
                p.stroke(g, Pal.white, width: 1.1)
            } else {
                p.circle(CGPoint(x: rect.minX + lw * 0.3, y: rect.maxY - lh * 0.3), p.s * 0.5, fill: Pal.white)
            }
        }
        let bridge = CGMutablePath()
        bridge.move(to: CGPoint(x: c.x - gap / 2, y: c.y + lh * 0.15))
        bridge.addLine(to: CGPoint(x: c.x + gap / 2, y: c.y + lh * 0.15))
        p.stroke(bridge, Pal.outline, width: p.px ? p.s : 1.4)
    }

    /// 围巾：脸下面一圈，靠身后一侧垂下一条随风摆的尾巴
    func scarf() {
        let b = a.body
        let h = max(4, b.height * 0.13)
        // 围在眼睛下面：不同物种脸的高低差很多，至少离眼睛留出一截。绘制器给了脖子（neck）就围在那里
        let y = a.neck?.midY ?? min(a.face.y - max(4, b.height * 0.2), a.face.y - h / 2 - b.width * 0.16)
        let w = a.neck?.width ?? b.width + 3
        let cx = a.neck?.midX ?? a.face.x
        let band = CGRect(x: cx - w / 2, y: y - h / 2, width: w, height: h)
        let r: CGFloat = p.px ? 0 : h * 0.45
        // 尾巴：从背后一侧往下垂，末端流苏
        let back = -dir
        let sway = sin(t * 2.2) * 1.5 - min(1, max(-1, pose.velocity.dx / 120)) * 4
        let x0 = cx + back * w * 0.3
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: x0 - h * 0.5, y: y))
        tail.addLine(to: CGPoint(x: x0 + back * 2 + sway - h * 0.45, y: y - h * 2.6))
        tail.addLine(to: CGPoint(x: x0 + back * 2 + sway + h * 0.45, y: y - h * 2.6))
        tail.addLine(to: CGPoint(x: x0 + h * 0.5, y: y))
        tail.closeSubpath()
        p.fillStroke(tail, fill: Pal.scarf)
        p.fillStroke(CGPath(roundedRect: band, cornerWidth: r, cornerHeight: r, transform: nil), fill: Pal.scarf)
        // 条纹
        let stripes = CGMutablePath()
        for k in [0.3, 0.7] as [CGFloat] {
            stripes.move(to: CGPoint(x: band.minX + band.width * k, y: band.minY + 1))
            stripes.addLine(to: CGPoint(x: band.minX + band.width * k, y: band.maxY - 1))
        }
        stripes.move(to: CGPoint(x: x0 + back * 1.5 + sway * 0.7 - h * 0.45, y: y - h * 1.7))
        stripes.addLine(to: CGPoint(x: x0 + back * 1.5 + sway * 0.7 + h * 0.45, y: y - h * 1.7))
        p.stroke(stripes, Pal.scarfStripe, width: p.px ? p.s : 1.6)
    }

    /// 伞面上溅起的雨点：几道斜线落到伞顶，碰到就散开
    func rainOnUmbrella() {
        let h = a.hand.y >= a.otherHand.y ? a.hand : a.otherHand
        let top = a.headTop.y + 34
        let w = max(26, m.bodyWidth * 0.62)
        let lines = CGMutablePath()
        for i in 0..<5 {
            let phase = (t * 1.6 + CGFloat(i) * 0.37).truncatingRemainder(dividingBy: 1)
            let x = h.x - w + 2 * w * hash(i, 7) + 3
            let y = top + 30 - phase * 34
            lines.move(to: CGPoint(x: x, y: y)); lines.addLine(to: CGPoint(x: x - 2, y: y - 6))
        }
        p.stroke(lines, Pal.rain, width: p.px ? p.s : 1.2)
    }

    /// 身边慢慢飘落的雪花
    func snowflakes(_ v: CGFloat) {
        let n = Int(6 * v)
        let H = m.height + 60
        for i in 0..<n {
            let fall = (t * (0.12 + 0.05 * hash(i, 4)) + hash(i, 5)).truncatingRemainder(dividingBy: 1)
            let x = (hash(i, 6) - 0.5) * m.bodyWidth * 2.2 + sin(t * 1.3 + CGFloat(i)) * 4
            let y = H * (1 - fall)
            if p.px {
                p.circle(CGPoint(x: x, y: y), p.s * 0.5, fill: Pal.snowLine)
            } else {
                p.circle(CGPoint(x: x, y: y), 1.6, fill: Pal.white, stroke: Pal.snowLine)
            }
        }
    }

    /// 雪人：先滚出下面的大球，再放上脑袋，最后安上眼睛和胡萝卜鼻子。
    /// headAt 不为空时脑袋还在手里 / 头顶上（脑袋底部的位置），这时还没有脸
    func snowman(_ v: CGFloat, dx: CGFloat, headAt: CGPoint?, spin: CGFloat) {
        let (r1, r2) = SnowmanShape.radii(v, m)
        let face = v > 0.85 && headAt == nil
        let c1 = CGPoint(x: dx, y: r1)
        if r1 > 0.5 {
            p.circle(c1, r1, fill: Pal.white, stroke: Pal.snowLine)
            // 滚着的时候球上的几粒雪渣跟着转，看得出在滚
            if !face && r1 > 4 {
                let e = p.px ? p.s * 0.5 : max(0.8, r1 * 0.08)
                for k in 0..<3 {
                    let ang = -spin + CGFloat(k) * 2.1
                    p.circle(CGPoint(x: c1.x + cos(ang) * r1 * 0.55, y: c1.y + sin(ang) * r1 * 0.55), e, fill: Pal.snowLine)
                }
            }
        }
        guard r2 > 0.5 else { return }
        let c2 = headAt.map { CGPoint(x: $0.x, y: $0.y + r2) } ?? CGPoint(x: dx, y: r1 * 2 + r2 * 0.85)
        p.circle(c2, r2, fill: Pal.white, stroke: Pal.snowLine)
        guard face else { return }
        let e = p.px ? p.s * 0.5 : max(1.1, r2 * 0.1)
        p.circle(CGPoint(x: c2.x - r2 * 0.35, y: c2.y + r2 * 0.2), e, fill: Pal.outline)
        p.circle(CGPoint(x: c2.x + r2 * 0.35, y: c2.y + r2 * 0.2), e, fill: Pal.outline)
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: c2.x, y: c2.y + r2 * 0.08))
        nose.addLine(to: CGPoint(x: c2.x + r2 * 0.7, y: c2.y - r2 * 0.05))
        nose.addLine(to: CGPoint(x: c2.x, y: c2.y - r2 * 0.22))
        nose.closeSubpath()
        p.fillStroke(nose, fill: Pal.carrot)
        // 两颗纽扣
        p.circle(CGPoint(x: c1.x, y: c1.y + r1 * 0.3), e, fill: Pal.outline)
        p.circle(CGPoint(x: c1.x, y: c1.y - r1 * 0.15), e, fill: Pal.outline)
    }
}
