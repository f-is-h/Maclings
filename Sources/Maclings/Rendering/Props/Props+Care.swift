// 鼻涕泡、脏、创可贴、洗澡泡泡、湿、生气符号
import CoreGraphics
import Foundation

extension Scene {
    // MARK: 鼻涕泡

    func snot(_ r0: CGFloat) {
        // 随呼吸微微胀缩；越大越往上飘，大到能把宠物带起来时整个泡泡在脑袋上方
        let r = r0 * (1 + 0.07 * sin(t * 2.4))
        let k = min(1, max(0, (r0 - 8) / 18))
        let c = CGPoint(x: a.mouth.x + dir * r * (0.6 - 0.35 * k), y: a.mouth.y + r * (-0.1 + 1.3 * k))
        // 连着鼻子的小“脖子”
        p.circle(CGPoint(x: a.mouth.x + dir * min(r, 3) * 0.5, y: a.mouth.y), max(1.2, min(r * 0.25, 2.6)),
                 fill: Pal.bubbleFill, stroke: Pal.bubbleRim)
        p.circle(c, r, fill: Pal.bubbleFill, stroke: Pal.bubbleRim, width: p.px ? p.s : max(0.9, r * 0.05))
        // 高光：左上一道弧 + 一个小点
        ctx.saveGState()
        ctx.setStrokeColor(Pal.white)
        ctx.setLineCap(.round)
        ctx.setLineWidth(p.px ? p.s : max(1, r * 0.12))
        ctx.addArc(center: c, radius: r * 0.68, startAngle: .pi * 0.62, endAngle: .pi * 0.92, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()
        p.circle(CGPoint(x: c.x - r * 0.25, y: c.y + r * 0.5), max(p.unit, r * 0.07), fill: Pal.white)
    }

    // MARK: 脏

    func dirtSpots(_ d: CGFloat) {
        let n = 2 + Int(d * 5)
        let b = a.body.insetBy(dx: a.body.width * 0.14, dy: a.body.height * 0.1)
        ctx.saveGState()
        ctx.setAlpha(0.55 + 0.35 * min(1, d))
        for i in 0..<n {
            let c = CGPoint(x: b.minX + b.width * hash(i, 1), y: b.minY + b.height * hash(i, 2))
            let r = (1.6 + 1.4 * hash(i, 3)) * (0.7 + 0.5 * d)
            p.circle(c, r, fill: Pal.dirt)
            p.circle(CGPoint(x: c.x + r * 0.9, y: c.y - r * 0.3), r * 0.6, fill: Pal.dirt)
            p.circle(CGPoint(x: c.x - r * 0.7, y: c.y + r * 0.5), r * 0.45, fill: Pal.dirtDark)
        }
        ctx.restoreGState()
        // 很脏时头上冒两道臭气
        if d > 0.6 {
            ctx.saveGState()
            ctx.setAlpha(min(1, (d - 0.6) * 3) * 0.7)
            for i in 0..<2 {
                let x0 = a.headTop.x + (CGFloat(i) - 0.5) * 12
                let rise = (t * 8 + CGFloat(i) * 6).truncatingRemainder(dividingBy: 12)
                let y0 = a.headTop.y + 3 + rise
                let path = CGMutablePath()
                path.move(to: CGPoint(x: x0, y: y0))
                path.addCurve(to: CGPoint(x: x0, y: y0 + 10), control1: CGPoint(x: x0 + 4, y: y0 + 3),
                              control2: CGPoint(x: x0 - 4, y: y0 + 7))
                p.stroke(path, Pal.stink, width: p.px ? p.s : 1.4)
            }
            ctx.restoreGState()
        }
    }

    /// 绕着身体飞的小苍蝇：转到身后的那一半画在身体后面
    func flies(_ d: CGFloat, front: Bool) {
        let n = d > 0.65 ? 3 : 2
        let c = CGPoint(x: a.body.midX, y: a.body.minY + a.body.height * 0.6)
        let rx = a.body.width * 0.55 + 8, ry = a.body.height * 0.22 + 4
        for i in 0..<n {
            let fi = CGFloat(i)
            let ang = t * (2.1 + fi * 0.45) + fi * 2.1
            guard (sin(ang) < 0) == front else { continue }
            let pos = CGPoint(x: c.x + cos(ang) * rx + sin(t * 9 + fi) * 1.5,
                              y: c.y + sin(ang) * ry + sin(t * 13 + fi * 3) * 2.5 + fi * 5)
            fly(pos, flap: sin(t * 60 + fi) > 0)
        }
    }

    private func fly(_ c: CGPoint, flap: Bool) {
        let wy: CGFloat = flap ? 1.6 : 1.0
        ctx.saveGState()
        ctx.setAlpha(0.85)
        p.ellipse(CGRect(x: c.x - 2.4, y: c.y + 0.4, width: 2.2, height: 1.8 * wy), fill: Pal.wing)
        p.ellipse(CGRect(x: c.x + 0.3, y: c.y + 0.4, width: 2.2, height: 1.8 * wy), fill: Pal.wing)
        ctx.restoreGState()
        p.ellipse(CGRect(x: c.x - 1.4, y: c.y - 1.1, width: 2.8, height: 2.2), fill: Pal.fly)
    }

    // MARK: 创可贴

    func bandages(_ inj: CGFloat) {
        let w = a.body.width, h = a.body.height
        // 头上一个交叉的
        let c1 = CGPoint(x: a.headTop.x + dir * w * 0.2, y: a.headTop.y - h * 0.14)
        bandage(c1, angle: p.px ? 0 : .pi / 4, cross: true)
        if inj > 0.5 {
            // 伤得重：身上再贴一条
            let c2 = CGPoint(x: a.body.midX - dir * w * 0.22, y: a.body.minY + h * 0.22)
            bandage(c2, angle: p.px ? 0 : dir * 0.35, cross: false)
        }
    }

    private func bandage(_ c: CGPoint, angle: CGFloat, cross: Bool) {
        let L: CGFloat = p.px ? 5 * p.s : 12, W: CGFloat = p.px ? 2 * p.s : 4.4
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: angle)
        let strips: [CGFloat] = cross ? [0, CGFloat.pi / 2] : [0]
        for r in strips {
            ctx.saveGState()
            ctx.rotate(by: r)
            let rect = CGRect(x: -L / 2, y: -W / 2, width: L, height: W)
            p.fillStroke(CGPath(roundedRect: rect, cornerWidth: p.px ? 0 : W / 2, cornerHeight: p.px ? 0 : W / 2, transform: nil),
                         fill: Pal.bandage, stroke: p.px ? Pal.bandageLine : Pal.outline)
            ctx.restoreGState()
        }
        // 中间的纱布垫和透气孔
        let pad = p.px ? p.s : 3.0
        p.fillStroke(CGPath(rect: CGRect(x: -pad / 2, y: -pad / 2, width: pad, height: pad), transform: nil), fill: Pal.bandagePad,
                     stroke: nil)
        if !p.px {
            for (x, y) in [(-4.0, 0.0), (4.0, 0.0)] where !cross {
                p.circle(CGPoint(x: x, y: y), 0.5, fill: Pal.bandagePad)
            }
        }
        ctx.restoreGState()
    }

    // MARK: 洗澡泡泡

    func foam(_ f: CGFloat, front: Bool) {
        let b = a.body
        let k = 0.6 + 0.4 * min(1, f)
        if !front {
            // 身后两大团，从身体两侧鼓出来
            for (i, u) in [CGFloat(-0.02), 1.02].enumerated() {
                clump(CGPoint(x: b.minX + b.width * u, y: b.minY + b.height * 0.4), size: 7 * k, seed: 40 + i)
            }
            return
        }
        // 头顶一大团 + 身上几团
        clump(CGPoint(x: a.headTop.x, y: a.headTop.y - 1), size: 7 * k, seed: 0)
        let spots: [(CGFloat, CGFloat)] = [(0.12, 0.72), (0.9, 0.62), (0.2, 0.2), (0.8, 0.12), (0.5, 0.02), (0.06, 0.45)]
        let n = min(spots.count, 2 + Int(f * 4))
        for i in 0..<n {
            let (u, v) = spots[i]
            clump(CGPoint(x: b.minX + b.width * u, y: b.minY + b.height * v), size: (4 + 2 * hash(i, 7)) * k, seed: i + 1)
        }
        // 往上飘的小泡泡
        for i in 0..<(2 + Int(f * 3)) {
            let fi = CGFloat(i)
            let range: CGFloat = 46
            let rise = (t * 16 + fi * 13).truncatingRemainder(dividingBy: range)
            let x = b.minX + b.width * hash(i, 9) + sin(t * 2 + fi) * 3
            let y = b.minY + b.height * 0.5 + rise
            let r = 1.4 + 1.4 * hash(i, 11)
            ctx.saveGState()
            ctx.setAlpha(1 - rise / range)
            p.circle(CGPoint(x: x, y: y), r, fill: Pal.bubbleFill, stroke: Pal.bubbleRim, width: p.px ? p.s : 0.7)
            p.dot(CGPoint(x: x - r * 0.35, y: y + r * 0.35), Pal.white)
            ctx.restoreGState()
        }
    }

    /// 一团泡沫：几个圆挤在一起，整团共用一圈描边，轻轻抖
    private func clump(_ c: CGPoint, size s: CGFloat, seed: Int) {
        var balls: [(CGPoint, CGFloat)] = []
        for j in 0..<4 {
            let ang = CGFloat(j) * 1.7 + hash(seed, j) * 2
            let d = j == 0 ? 0 : s * 0.75
            let wob = 1 + 0.08 * sin(t * 4 + CGFloat(seed + j))
            balls.append((CGPoint(x: c.x + cos(ang) * d, y: c.y + sin(ang) * d * 0.7), s * (j == 0 ? 0.9 : 0.6 + 0.2 * hash(seed, j + 5)) * wob))
        }
        let path = CGMutablePath()
        for (bc, r) in balls { path.addEllipse(in: CGRect(x: bc.x - r, y: bc.y - r, width: r * 2, height: r * 2)) }
        // 先描整团的外轮廓，再填白，内部的圆就不会有线
        p.stroke(path, Pal.foamLine, width: p.px ? p.s * 2 : 2)
        ctx.saveGState()
        ctx.addPath(path); ctx.setFillColor(Pal.white); ctx.fillPath()
        ctx.restoreGState()
        // 一点阴影和高光
        for (bc, r) in balls.prefix(2) {
            p.dot(CGPoint(x: bc.x - r * 0.35, y: bc.y + r * 0.35), Pal.foamShade)
        }
    }

    // MARK: 湿

    func drops(_ w: CGFloat) {
        let b = a.body
        // 粘在身上的几颗
        for i in 0..<(1 + Int(w * 3)) {
            drop(CGPoint(x: b.minX + b.width * (0.15 + 0.7 * hash(i, 21)), y: b.minY + b.height * (0.25 + 0.6 * hash(i, 22))),
                 size: 0.9)
        }
        // 往下掉的
        for i in 0..<(2 + Int(w * 4)) {
            let fi = CGFloat(i)
            let fall: CGFloat = 26
            let d = (t * 50 + fi * 17).truncatingRemainder(dividingBy: fall)
            let x = b.minX + b.width * (0.05 + 0.9 * hash(i, 23))
            let y0 = b.minY + b.height * (0.1 + 0.5 * hash(i, 24))
            ctx.saveGState()
            ctx.setAlpha(1 - d / fall)
            drop(CGPoint(x: x, y: y0 - d), size: 0.8 + 0.4 * hash(i, 25))
            ctx.restoreGState()
        }
    }

    func drop(_ c: CGPoint, size k: CGFloat) {
        let path = CGMutablePath()
        let w: CGFloat = 2.2 * k, h: CGFloat = 3.6 * k
        path.move(to: CGPoint(x: c.x, y: c.y + h))
        path.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y - h * 0.15), control: CGPoint(x: c.x + w * 0.4, y: c.y + h * 0.5))
        path.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y - h * 0.15), control: CGPoint(x: c.x, y: c.y - h * 1.3))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + h), control: CGPoint(x: c.x - w * 0.4, y: c.y + h * 0.5))
        p.fillStroke(path, fill: Pal.water, stroke: Pal.waterLine, width: p.px ? 0 : 0.6)
        if !p.px { p.circle(CGPoint(x: c.x - w * 0.35, y: c.y), 0.45 * k, fill: Pal.white) }
    }

    /// 脚下的一小滩水
    func puddle(_ w: CGFloat) {
        let pw = m.bodyWidth * (0.6 + 0.4 * w)
        ctx.saveGState()
        ctx.setAlpha(0.45)
        p.ellipse(CGRect(x: -pw / 2, y: -2, width: pw, height: 4), fill: Pal.water)
        ctx.restoreGState()
    }

    // MARK: 生气符号

    func anger(_ v: CGFloat) {
        let c = CGPoint(x: a.headTop.x + dir * a.body.width * 0.36, y: a.headTop.y - a.body.height * 0.06 + 3)
        let bump = max(0, sin(t * 10))
        let k = (0.75 + 0.35 * min(1, v)) * (1 + 0.22 * bump)
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y + bump * 1.5)
        ctx.scaleBy(x: k, y: k)
        // 💢：四个往中心鼓的弧角
        let path = CGMutablePath()
        for (sx, sy) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] as [(CGFloat, CGFloat)] {
            path.move(to: CGPoint(x: sx * 1.6, y: sy * 5.8))
            path.addQuadCurve(to: CGPoint(x: sx * 5.8, y: sy * 1.6), control: CGPoint(x: sx * 1.4, y: sy * 1.4))
        }
        if p.px {
            p.stroke(path, Pal.anger, width: p.s / k)
        } else {
            p.stroke(path, Pal.outline, width: 4.4)
            p.stroke(path, Pal.anger, width: 2.6)
        }
        ctx.restoreGState()
    }
}
