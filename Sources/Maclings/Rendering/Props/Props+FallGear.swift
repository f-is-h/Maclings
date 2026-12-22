// 雨伞、草裙兜风、降落伞
import CoreGraphics
import Foundation

extension Scene {
    // MARK: 雨伞

    /// 举在手上的雨伞：伞柄从手往上，伞面在头顶上方。0…0.3 是收着的一根，之后"啪"地撑开
    func umbrella(_ v: CGFloat) {
        let open = min(1, max(0, v))
        // 站着、走着举伞固定用朝前的那只手（不挑"高的那只"：走路时两只手轮流在上，伞会每一步在前后手之间跳）。
        // 走路时手要稳，由绘制器在 umbrellaUp 时给出不跟着摆的手。拿伞当降落伞往下飘时还是用举高的那只
        let h = pose.grounded || a.hand.y >= a.otherHand.y ? a.hand : a.otherHand
        let ceiling = m.height + 150 - 4
        let line = p.px ? p.s : 1.2
        // 伞柄竖直举在手的正上方，伞面高过头顶一截
        let top = CGPoint(x: h.x, y: min(max(a.headTop.y + 34, h.y + 30), ceiling - 4))
        let sway = sin(t * 2.1) * 0.08 - min(1, max(-1, pose.velocity.dx / 150)) * 0.1
        ctx.saveGState()
        ctx.translateBy(x: h.x, y: h.y); ctx.rotate(by: sway); ctx.translateBy(x: -h.x, y: -h.y)
        // 伞柄（底下一个小弯钩）
        let stick = CGMutablePath()
        stick.move(to: CGPoint(x: h.x + 3, y: h.y - 4))
        stick.addQuadCurve(to: CGPoint(x: h.x, y: h.y - 2), control: CGPoint(x: h.x + 2, y: h.y - 6))
        stick.move(to: CGPoint(x: h.x, y: h.y - 2)); stick.addLine(to: top)
        p.stroke(stick, Pal.outline, width: line * 1.4)
        let u = open < 0.3 ? 0 : min(1, (open - 0.3) / 0.7)
        let w = max(26, m.bodyWidth * 0.62) * (0.15 + 0.85 * u)
        let hh = w * 0.55 * (1.6 - 0.6 * u)
        let base = CGPoint(x: top.x, y: top.y - hh * 0.9)
        let dome = CGMutablePath()
        dome.move(to: CGPoint(x: base.x - w, y: base.y))
        dome.addCurve(to: CGPoint(x: base.x, y: base.y + hh), control1: CGPoint(x: base.x - w, y: base.y + hh * 0.7), control2: CGPoint(x: base.x - w * 0.5, y: base.y + hh))
        dome.addCurve(to: CGPoint(x: base.x + w, y: base.y), control1: CGPoint(x: base.x + w * 0.5, y: base.y + hh), control2: CGPoint(x: base.x + w, y: base.y + hh * 0.7))
        // 下沿是三段往上凹的小弧
        let n = 3
        for i in 0..<n {
            let x1 = base.x + w - 2 * w * CGFloat(i + 1) / CGFloat(n)
            let xm = base.x + w - 2 * w * (CGFloat(i) + 0.5) / CGFloat(n)
            dome.addQuadCurve(to: CGPoint(x: x1, y: base.y), control: CGPoint(x: xm, y: base.y + hh * 0.18))
        }
        dome.closeSubpath()
        p.fillStroke(dome, fill: Pal.umbrella)
        // 伞骨的分界线
        if u > 0.3 {
            let ribs = CGMutablePath()
            for i in 1..<n {
                let x = base.x + w - 2 * w * CGFloat(i) / CGFloat(n)
                ribs.move(to: CGPoint(x: x, y: base.y + hh * 0.18)); ribs.addLine(to: CGPoint(x: base.x, y: base.y + hh))
            }
            p.stroke(ribs, Pal.umbrellaRib, width: line)
        }
        // 伞尖
        p.circle(CGPoint(x: base.x, y: base.y + hh + 1.5), p.px ? p.s : 1.6, fill: Pal.outline, stroke: nil)
        ctx.restoreGState()
    }

    // MARK: 草裙兜风

    /// 把草裙脱下来当伞：两只手撑开裙腰，腰带在头顶上拱成一道弧，草叶被风兜得往上翻、鼓成一团，叶尖乱抖。
    /// 0…0.25 是刚撑开（叶子还耷拉着），之后鼓起来
    func skirtCanopy(_ v: CGFloat) {
        let open = min(1, max(0, (v - 0.1) / 0.6))
        let (hl, hr) = a.hand.x <= a.otherHand.x ? (a.hand, a.otherHand) : (a.otherHand, a.hand)
        let ceiling = m.height + 150 - 6
        let top = min(a.headTop.y + 10 + 6 * open, ceiling - 40)
        let line = p.px ? p.s : 1.2
        // 腰带：从左手经过头顶到右手的一道弧
        func band(_ u: CGFloat) -> CGPoint {
            let x = hl.x + (hr.x - hl.x) * u
            let lift = sin(.pi * u)
            return CGPoint(x: x, y: hl.y + (hr.y - hl.y) * u + (top - (hl.y + hr.y) / 2) * lift)
        }
        let n = p.px ? 7 : 15
        let grass = [Pal.rgb(0x8cc152), Pal.rgb(0x6ea83a), Pal.rgb(0x9bd060)]
        // 草叶：从腰带往外、往上翻，越靠中间越竖
        var blades: [CGPath] = []
        for i in 0..<n {
            let u = CGFloat(i) / CGFloat(n - 1)
            let root = band(u)
            let out = (u - 0.5) * 2                        // -1 左 … 1 右
            let len = (20 + 12 * (1 - abs(out))) * (0.55 + 0.45 * open) + (p.px ? 2 : 0)
            let flutter = sin(t * 13 + CGFloat(i) * 1.7) * (2 + 2 * open)
            // 没鼓起来时往下耷拉，鼓起来往上翻
            let ang = (-.pi / 2 - out * 0.3) * (1 - open) + (.pi / 2 - out * 0.95) * open
            let tip = CGPoint(x: root.x + cos(ang) * len + flutter * 0.4, y: root.y + sin(ang) * len + flutter * 0.3)
            let ctrl = CGPoint(x: root.x + cos(ang) * len * 0.5 - out * 4, y: root.y + sin(ang) * len * 0.6 + 3 * open)
            let blade = CGMutablePath()
            blade.move(to: root); blade.addQuadCurve(to: tip, control: ctrl)
            blades.append(blade)
        }
        // 先描完所有叶子的边，再统一上色：叶子挤在一起时不会糊成一团黑
        for b in blades { p.stroke(b, Pal.outline, width: p.px ? 3 * p.s : 4.2, cap: .round) }
        for (i, b) in blades.enumerated() { p.stroke(b, grass[i % 3], width: p.px ? 1.6 * p.s : 2.4, cap: .round) }
        // 腰带本身和一朵小花
        let belt = CGMutablePath()
        for k in 0...12 {
            let pt = band(CGFloat(k) / 12)
            if k == 0 { belt.move(to: pt) } else { belt.addLine(to: pt) }
        }
        p.stroke(belt, Pal.outline, width: p.px ? 3 * p.s : 4.4, cap: .round)
        p.stroke(belt, Pal.rgb(0xc9a15a), width: p.px ? p.s : 2.4, cap: .round)
        let flower = band(0.5)
        for k in 0..<5 {
            let ang = CGFloat(k) / 5 * 2 * .pi + t * 0.5
            p.circle(CGPoint(x: flower.x + cos(ang) * 2.6, y: flower.y + sin(ang) * 2.6), 2, fill: Pal.rgb(0xe86a92), stroke: Pal.outline, width: line * 0.7)
        }
        p.circle(flower, 1.4, fill: Pal.rgb(0xf6d860), stroke: nil)
    }

    // MARK: 降落伞

    /// 伞衣在头顶上方，几根绳子从伞衣下沿连到两只手。0…0.15 是背在头上的小包，之后"嘭"地鼓开成半圆。
    /// 只用挂载点：头顶定高度，两只手定绳子的终点；整顶伞绕两手中点轻轻摆。
    func parachute(_ v: CGFloat) {
        let open = min(1, max(0, v))
        let (hl, hr) = a.hand.x <= a.otherHand.x ? (a.hand, a.otherHand) : (a.otherHand, a.hand)
        let grip = CGPoint(x: (hl.x + hr.x) / 2, y: (hl.y + hr.y) / 2)
        // 画布顶在脚底上方 height + 150，伞顶留 4 点余量
        let ceiling = m.height + 150 - 4
        // 伞衣全开的半宽和拱高
        let fullW = max(34, m.bodyWidth * 0.78), fullH = fullW * 0.74
        let line = p.px ? p.s : 0.8
        let rope = Pal.rope

        if open < 0.15 {
            // 小包：一个红色的小方包贴在头顶上，两根短绳连到手
            let g = open / 0.15
            let c = CGPoint(x: a.headTop.x, y: min(a.headTop.y + 6 + 4 * g, ceiling - 6))
            for h in [hl, hr] {
                let path = CGMutablePath(); path.move(to: c); path.addLine(to: h)
                p.stroke(path, rope, width: line)
            }
            let sz: CGFloat = 8 + 3 * g
            p.fillStroke(CGPath(roundedRect: CGRect(x: c.x - sz / 2, y: c.y - sz * 0.4, width: sz, height: sz * 0.8),
                                cornerWidth: p.px ? 0 : 2, cornerHeight: p.px ? 0 : 2, transform: nil), fill: Pal.chuteRed)
            p.fillStroke(CGPath(rect: CGRect(x: c.x - sz / 2, y: c.y - 0.6, width: sz, height: p.px ? p.s : 1.4), transform: nil),
                         fill: Pal.white, stroke: nil)
            return
        }
        // 张开：0.15 之后从花苞形（窄、高）鼓成半圆，快开满时多鼓一下
        let u = (open - 0.15) / 0.85
        let k = min(1.08, u + sin(u * .pi) * 0.15 + (u > 0.85 ? sin((u - 0.85) / 0.15 * .pi) * 0.06 : 0))
        let w = fullW * (0.28 + 0.72 * k)
        let h = fullH * (1.35 - 0.35 * min(1, k))
        let baseY = min(a.headTop.y + 46, ceiling - h)
        let base = CGPoint(x: grip.x, y: baseY)
        // 轻轻摆：随时间晃，横着飘时被风往后吹
        let vx = min(1, max(-1, pose.velocity.dx / 150))
        let swing = sin(t * 1.6) * 0.06 * k - vx * 0.12
        let rot = CGAffineTransform(translationX: grip.x, y: grip.y).rotated(by: swing).translatedBy(x: -grip.x, y: -grip.y)

        // 伞衣下沿的挂绳点（伞衣自己的坐标：原点在下沿中点）
        // 像素风格子粗，绳子多了会糊成一团，少分几片
        let n = p.px ? 4 : 6
        let edge: [CGPoint] = (0...n).map { i in
            let x = -w + 2 * w * CGFloat(i) / CGFloat(n)
            // 下沿两头略往下收，像兜着风
            return CGPoint(x: x, y: -abs(x / w) * h * 0.12)
        }
        func world(_ q: CGPoint) -> CGPoint { CGPoint(x: base.x + q.x, y: base.y + q.y).applying(rot) }

        // 绳子：左半边连到左手，右半边连到右手
        for (i, e) in edge.enumerated() {
            // 中间那根分叉到两只手
            let ends = i < n / 2 ? [hl] : i > n / 2 ? [hr] : [hl, hr]
            let path = CGMutablePath()
            for h in ends { path.move(to: world(e)); path.addLine(to: h) }
            p.stroke(path, rope, width: line)
        }

        // 伞衣
        ctx.saveGState()
        ctx.concatenate(rot)
        ctx.translateBy(x: base.x, y: base.y)
        let dome = CGMutablePath()
        dome.move(to: edge[0])
        dome.addCurve(to: CGPoint(x: 0, y: h), control1: CGPoint(x: -w, y: h * 0.62), control2: CGPoint(x: -w * 0.56, y: h))
        dome.addCurve(to: edge[n], control1: CGPoint(x: w * 0.56, y: h), control2: CGPoint(x: w, y: h * 0.62))
        // 下沿是一串往上凹的小弧（每片伞衣兜着风）
        let bulge = w / CGFloat(n) * 0.45
        for i in stride(from: n, to: 0, by: -1) {
            let a0 = edge[i], a1 = edge[i - 1]
            dome.addQuadCurve(to: a1, control: CGPoint(x: (a0.x + a1.x) / 2, y: (a0.y + a1.y) / 2 + bulge))
        }
        dome.closeSubpath()
        // 先描外轮廓，再一片片填红白条纹（条纹从伞顶上方一点放射下来）
        p.fillStroke(dome, fill: Pal.white)
        ctx.saveGState()
        ctx.addPath(dome); ctx.clip()
        let apex = CGPoint(x: 0, y: h * 1.9)
        for i in 0..<n where i % 2 == 0 {
            let wedge = CGMutablePath()
            wedge.move(to: apex)
            wedge.addLine(to: CGPoint(x: edge[i].x * 1.25, y: edge[i].y - h))
            wedge.addLine(to: CGPoint(x: edge[i + 1].x * 1.25, y: edge[i + 1].y - h))
            wedge.closeSubpath()
            ctx.addPath(wedge); ctx.setFillColor(Pal.chuteRed); ctx.fillPath()
        }
        if !p.px {
            // 一点立体感：伞衣下半部稍暗，左上一道高光
            ctx.setFillColor(Pal.rgb(0x000000, 0.08))
            ctx.fillEllipse(in: CGRect(x: -w * 1.3, y: -h * 0.9, width: w * 2.6, height: h * 1.2))
            ctx.setStrokeColor(Pal.rgb(0xffffff, 0.55))
            ctx.setLineWidth(1.6)
            ctx.setLineCap(.round)
            ctx.addArc(center: CGPoint(x: 0, y: 0), radius: h * 0.78, startAngle: .pi * 0.62, endAngle: .pi * 0.8, clockwise: false)
            ctx.strokePath()
        }
        ctx.restoreGState()
        // 伞顶的小圆盖
        p.circle(CGPoint(x: 0, y: h - (p.px ? p.s : 0.6)), max(1.6, w * 0.07), fill: Pal.chuteRed, stroke: Pal.outline)
        ctx.restoreGState()

        // 刚弹开的那一下："嘭"的几道放射线
        if u < 0.45 {
            ctx.saveGState()
            ctx.setAlpha(1 - u / 0.45)
            let c = world(CGPoint(x: 0, y: h * 0.5))
            for j in 0..<7 {
                let ang = CGFloat(j) / 7 * .pi + .pi * 0.03
                let r0 = w + 3 + u * 10, r1 = r0 + 5
                let path = CGMutablePath()
                path.move(to: CGPoint(x: c.x + cos(ang) * r0, y: c.y + sin(ang) * r0 * 0.8))
                path.addLine(to: CGPoint(x: c.x + cos(ang) * r1, y: c.y + sin(ang) * r1 * 0.8))
                p.stroke(path, Pal.outline, width: p.px ? p.s : 1.2)
            }
            ctx.restoreGState()
        }
    }
}
