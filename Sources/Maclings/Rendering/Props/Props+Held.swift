// 手里的东西、剪刀手
import CoreGraphics
import Foundation

extension Scene {
    // MARK: 手里的东西

    func held(_ item: HeldItem) {
        let c = CGPoint(x: a.hand.x, y: a.hand.y + 2)
        // 像素风的格子粗，小东西画大一点才认得出来；画笔的格子同步缩小，描边仍是一格
        let z: CGFloat = p.px ? 1.7 : 1
        let s = Scene(p: PropPainter(ctx: ctx, px: p.px, s: p.s / z), a: a, pose: pose, m: m)
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.scaleBy(x: dir * z, y: z)  // 朝左时食物也跟着翻过来
        switch item {
        case .food(let k):
            switch ((k % 4) + 4) % 4 {
            case 0: s.fish()
            case 1: s.onigiri()
            case 2: s.strawberry()
            default: s.cookie()
            }
        case .water: s.cup()
        case .fan: s.fan()
        // 天线顶要高过头顶一截（不同物种手的高度差很多）
        case .antenna(let found): s.antenna(found: found, height: max(20, (a.headTop.y + 12 - c.y) / z))
        }
        ctx.restoreGState()
    }

    /// 折扇：扇骨从手里散开，扇面朝着脸，快速来回摆
    fileprivate func fan() {
        let swing = sin(t * 16) * 0.45
        ctx.saveGState()
        ctx.rotate(by: 0.5 + swing)
        let r: CGFloat = 11, r0: CGFloat = 3
        let a0: CGFloat = .pi * 0.15, a1: CGFloat = .pi * 0.85
        let face = CGMutablePath()
        face.addArc(center: .zero, radius: r, startAngle: a0, endAngle: a1, clockwise: false)
        face.addArc(center: .zero, radius: r0, startAngle: a1, endAngle: a0, clockwise: true)
        face.closeSubpath()
        p.fillStroke(face, fill: Pal.fanPaper)
        // 扇骨
        // 像素风格子粗，扇骨多了会把扇面盖满，只画两根
        let ribs = CGMutablePath()
        for i in (p.px ? [1, 3] : Array(0...4)) {
            let ang = a0 + (a1 - a0) * CGFloat(i) / 4
            ribs.move(to: CGPoint(x: cos(ang) * r0, y: sin(ang) * r0))
            ribs.addLine(to: CGPoint(x: cos(ang) * r * 0.95, y: sin(ang) * r * 0.95))
        }
        p.stroke(ribs, Pal.fanRib, width: p.px ? p.s : 0.8)
        p.circle(.zero, p.px ? p.s : 1.4, fill: Pal.fanRib)
        ctx.restoreGState()
    }

    /// 天线：一根杆子举过头顶，顶上一个小球；没信号时冒灰色的问号弧线，找到时绿色的信号波一圈圈往外扩
    fileprivate func antenna(found: Bool, height: CGFloat) {
        let top = CGPoint(x: 0, y: height)
        let pole = CGMutablePath(); pole.move(to: CGPoint(x: 0, y: -3)); pole.addLine(to: top)
        p.stroke(pole, Pal.outline, width: p.px ? p.s : 1.3)
        p.circle(top, p.px ? 1.5 * p.s : 2.2, fill: found ? Pal.signalOn : Pal.signalOff, stroke: Pal.outline)
        // 信号波：两侧各两道弧
        let ph = (t * (found ? 2.2 : 1.2)).truncatingRemainder(dividingBy: 1)
        for k in 0..<2 {
            let u = (ph + CGFloat(k) * 0.5).truncatingRemainder(dividingBy: 1)
            let rr = 4 + u * 7
            let alpha = found ? (1 - u) : (1 - u) * 0.6
            let color = (found ? Pal.signalOn : Pal.signalOff).copy(alpha: alpha) ?? Pal.signalOff
            for side: CGFloat in [-1, 1] {
                let arc = CGMutablePath()
                let mid: CGFloat = side > 0 ? 0 : .pi
                arc.addArc(center: top, radius: rr, startAngle: mid - 0.6, endAngle: mid + 0.6, clockwise: false)
                p.stroke(arc, color, width: p.px ? p.s : 1)
            }
        }
    }

    /// 小鱼干：银灰色的小鱼，叉形尾巴
    func fish() {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 6, y: 0))
        body.addQuadCurve(to: CGPoint(x: -4, y: 0.4), control: CGPoint(x: 1, y: 5))
        body.addLine(to: CGPoint(x: -8, y: 3.5))
        body.addLine(to: CGPoint(x: -7, y: 0))
        body.addLine(to: CGPoint(x: -8, y: -3.5))
        body.addLine(to: CGPoint(x: -4, y: -0.4))
        body.addQuadCurve(to: CGPoint(x: 6, y: 0), control: CGPoint(x: 1, y: -5))
        p.fillStroke(body, fill: Pal.fish)
        // 背上深一点
        let back = CGMutablePath()
        back.move(to: CGPoint(x: 4, y: 1.2)); back.addQuadCurve(to: CGPoint(x: -3, y: 1), control: CGPoint(x: 1, y: 3.4))
        p.stroke(back, Pal.fishDark, width: p.px ? p.s : 1.2)
        p.circle(CGPoint(x: 3.4, y: 0.6), p.px ? 0.5 * p.s : 0.8, fill: Pal.outline)
    }

    /// 饭团：白色圆角三角 + 海苔
    func onigiri() {
        let tri = CGMutablePath()
        tri.move(to: CGPoint(x: 0, y: 6.5))
        tri.addQuadCurve(to: CGPoint(x: 6, y: -4), control: CGPoint(x: 6.5, y: 3))
        tri.addQuadCurve(to: CGPoint(x: -6, y: -4), control: CGPoint(x: 0, y: -6.5))
        tri.addQuadCurve(to: CGPoint(x: 0, y: 6.5), control: CGPoint(x: -6.5, y: 3))
        p.fillStroke(tri, fill: Pal.rice)
        p.fillStroke(CGPath(rect: CGRect(x: -2.6, y: -5.3, width: 5.2, height: 4.6), transform: nil), fill: Pal.nori, stroke: nil)
    }

    /// 草莓：红色的心形果子 + 绿叶 + 黄色籽
    fileprivate func strawberry() {
        let berry = CGMutablePath()
        berry.move(to: CGPoint(x: 0, y: -6.5))
        berry.addCurve(to: CGPoint(x: 0, y: 3.5), control1: CGPoint(x: 7.5, y: -2), control2: CGPoint(x: 6, y: 5.5))
        berry.addCurve(to: CGPoint(x: 0, y: -6.5), control1: CGPoint(x: -6, y: 5.5), control2: CGPoint(x: -7.5, y: -2))
        p.fillStroke(berry, fill: Pal.berry)
        let leaf = CGMutablePath()
        leaf.move(to: CGPoint(x: -4, y: 3.2)); leaf.addLine(to: CGPoint(x: -1.5, y: 4.2)); leaf.addLine(to: CGPoint(x: 0, y: 6.5))
        leaf.addLine(to: CGPoint(x: 1.5, y: 4.2)); leaf.addLine(to: CGPoint(x: 4, y: 3.2)); leaf.addLine(to: CGPoint(x: 0, y: 2.4))
        leaf.closeSubpath()
        p.fillStroke(leaf, fill: Pal.leaf)
        let seeds: [(CGFloat, CGFloat)] = [(-2.5, -0.5), (2.2, 0.2), (0, -3.2), (-0.4, 1.4), (2.6, -2.6), (-2.6, -2.8)]
        // 像素风格子粗，籽多了会糊成一片，只留两颗
        for (x, y) in p.px ? [(-2.2, -0.2), (1.8, -2.4)] : seeds {
            p.dot(CGPoint(x: x, y: y), Pal.seed)
        }
    }

    /// 曲奇：缺了一口的圆饼 + 巧克力豆
    func cookie() {
        ctx.saveGState()
        let clip = CGMutablePath()
        clip.addRect(CGRect(x: -10, y: -10, width: 20, height: 20))
        clip.addEllipse(in: CGRect(x: 2.5, y: 1.5, width: 6.5, height: 6.5))
        ctx.addPath(clip)
        ctx.clip(using: .evenOdd)
        p.fillStroke(CGPath(ellipseIn: CGRect(x: -5.8, y: -5.8, width: 11.6, height: 11.6), transform: nil), fill: Pal.cookie)
        let chips: [(CGFloat, CGFloat)] = [(-2.5, 1.5), (1.5, -2.5), (-1, -3.8), (-3.5, -1.5), (0.8, 0.6)]
        for (x, y) in p.px ? [(-2.5, 1.2), (1.2, -2.6)] : chips {
            p.circle(CGPoint(x: x, y: y), p.px ? 0.5 * p.s : 1.0, fill: Pal.choc)
        }
        ctx.restoreGState()
    }

    /// 一杯水：透明的杯子，水面轻轻晃
    fileprivate func cup() {
        let top: CGFloat = 6.5, bot: CGFloat = -6, wt: CGFloat = 5, wb: CGFloat = 3.8
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: -wt, y: top)); glass.addLine(to: CGPoint(x: wt, y: top))
        glass.addLine(to: CGPoint(x: wb, y: bot)); glass.addLine(to: CGPoint(x: -wb, y: bot)); glass.closeSubpath()
        // 像素风：描边只能在外面一圈（先描后填），所以杯子用不透明的浅蓝；平滑风用半透明玻璃，描边最后盖上去
        p.fillStroke(glass, fill: p.px ? Pal.glassSolid : Pal.glass, stroke: p.px ? Pal.outline : nil)
        // 水
        let level: CGFloat = 1.5 + sin(t * 3) * 0.6
        let wl = wb + (wt - wb) * (level - bot) / (top - bot)
        let water = CGMutablePath()
        water.move(to: CGPoint(x: -wl, y: level))
        water.addQuadCurve(to: CGPoint(x: wl, y: level), control: CGPoint(x: 0, y: level + sin(t * 5) * 1.2))
        water.addLine(to: CGPoint(x: wb, y: bot)); water.addLine(to: CGPoint(x: -wb, y: bot)); water.closeSubpath()
        p.fillStroke(water, fill: Pal.water, stroke: nil)
        if !p.px { p.fillStroke(glass, fill: nil) }
        // 杯壁高光
        let hl = CGMutablePath()
        hl.move(to: CGPoint(x: -wt + 1.8, y: top - 2)); hl.addLine(to: CGPoint(x: -wb + 1.4, y: bot + 2.5))
        p.stroke(hl, Pal.white, width: p.px ? p.s : 1.1)
    }

    // MARK: 剪刀手

    /// 从手里伸出两根张开的手指（V），颜色跟手脚一样
    func peaceFingers(_ props: PropState) {
        guard !p.px else { return }   // 像素风的物种自己按格子画手指
        let h = a.hand
        let len = max(8, m.bodyWidth * 0.2), w = max(3, m.bodyWidth * 0.07)
        for ang in [0.28, -0.12] as [CGFloat] {
            let path = CGMutablePath()
            let tip = CGPoint(x: h.x + dir * sin(ang) * len, y: h.y + cos(ang) * len)
            path.move(to: h); path.addLine(to: tip)
            if p.px {
                p.stroke(path, (props.handColor ?? Pal.limb), width: w)
            } else {
                p.stroke(path, Pal.outline, width: w + 2)
                p.stroke(path, (props.handColor ?? Pal.limb), width: w)
            }
        }
    }
}
