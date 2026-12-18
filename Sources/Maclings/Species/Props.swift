import CoreGraphics
import Foundation

// 道具和服装层：只按挂载点画，所有物种、所有动画通用，不判断物种。
// 平滑风（.smooth）：矢量、细深色描边，和 Codex 的画风一致。
// 像素风（.pixel(s)）：同一套形状先画到“1 格 = 1 像素”的小位图里（关抗锯齿），再按 s 倍最近邻放大，
// 格子以脚底原点对齐，所以和物种本身的像素在同一张格子上；颜色只用纯色，不用渐变。

enum PropsRenderer {
    /// 画在宠物身体后面的：降落伞（绳子被手握住、伞衣在头顶）、绕到身后的苍蝇、身后的泡沫团、脚下的水洼
    static func drawBehind(in ctx: CGContext, props: PropState, anchors: PetAnchors, style: RenderStyle,
                           pose: PetPose, metrics: PetMetrics) {
        guard props.dirt > 0.2 || props.bathFoam > 0.05 || props.wet > 0.5 || props.parachute > 0.01
                || !pose.climbHolds.isEmpty || props.level(props.umbrellaUp, props.umbrellaOn) > 0.01 || props.snowman > 0.01
                || props.doodle > 0.01 || props.level(props.cloak, props.cloakOn) > 0.01
                || (anchors.seat != nil && !props.seatHidden) else { return }
        PropPainter.paint(ctx, style: style, metrics: metrics) { p in
            let s = Scene(p: p, a: anchors, pose: pose, m: metrics)
            // 《创造亚当》v3：半躺的身子靠着的那道土坡
            if let seat = anchors.seat, !props.seatHidden { s.bank(seat) }
            // 《创造亚当》的红斗篷：在一切后面，像贝壳一样从背后包住身子
            let ck = props.level(props.cloak, props.cloakOn)
            if ck > 0.01 { s.cloak(ck) }
            if !pose.climbHolds.isEmpty && pose.stance == .climb { s.climbHolds() }
            if props.snowman > 0.01 { s.snowman(props.snowman, dx: props.snowmanDX, headAt: props.snowmanHeadAt, spin: props.snowmanSpin) }
            if props.doodle > 0.01 && props.doodleFade > 0.01 {
                s.doodle(props.doodle, fade: props.doodleFade, dx: props.doodleDX, kind: props.doodleKind, color: Pal.rgb(props.doodleColor))
            }
            let um = props.level(props.umbrellaUp, props.umbrellaOn)
            if um > 0.01 && props.parachute < 0.01 {
                // 从手里掏出收着的伞，"啪"地撑开；收伞倒过来
                s.pop(min(1, um / 0.3), at: anchors.hand) { s.umbrella(um) }
                if um > 0.95 { s.rainOnUmbrella() }
            }
            if props.parachute > 0.01 {
                switch props.fallGear {
                case .parachute: s.parachute(props.parachute)
                case .umbrella: s.umbrella(props.parachute)
                case .skirt: s.skirtCanopy(props.parachute)
                case .flap: break   // 物种自己画
                }
            }
            if props.wet > 0.5 && pose.grounded && pose.stance != .carried { s.puddle(props.wet) }  // 脚踩着地才有水洼
            if props.bathFoam > 0.05 { s.foam(props.bathFoam, front: false) }
            if props.dirt > 0.2 { s.flies(props.dirt, front: false) }
        }
    }

    /// 画在宠物身体前面的
    static func drawFront(in ctx: CGContext, props: PropState, anchors: PetAnchors, style: RenderStyle,
                          pose: PetPose, metrics: PetMetrics) {
        let any = props.snotBubble > 0.5 || props.dirt > 0.02 || props.injury > 0.02 || props.held != nil || props.heldAway != nil
            || props.bathFoam > 0.05 || props.wet > 0.05 || props.anger > 0.05 || props.level(props.nightcap, props.nightcapOn) > 0.01 || props.fightCloud > 0.02
            || props.tired > 0.05 || pose.gesture == .intent(.peace) || props.level(props.sunglasses, props.sunglassesOn) > 0.01 || props.level(props.scarf, props.scarfOn) > 0.01 || props.snowfall > 0.01
            || (props.zap > 0.01 && props.zapTo != nil) || pose.gesture == GuitarRiff.gesture
        guard any else { return }
        PropPainter.paint(ctx, style: style, metrics: metrics) { p in
            let s = Scene(p: p, a: anchors, pose: pose, m: metrics)
            // 由里到外：身上的 → 头上戴的 → 手里拿的 → 脸前的 → 盖住一切的烟尘
            if props.dirt > 0.02 { s.dirtSpots(props.dirt) }
            if props.wet > 0.05 { s.drops(props.wet) }
            if props.injury > 0.02 { s.bandages(props.injury) }
            if props.bathFoam > 0.05 { s.foam(props.bathFoam, front: true) }
            let sc = props.level(props.scarf, props.scarfOn), sg = props.level(props.sunglasses, props.sunglassesOn)
            let nc = props.level(props.nightcap, props.nightcapOn)
            if sc > 0.01 {
                let wear = anchors.neck.map { CGPoint(x: $0.midX, y: $0.midY) }
                    ?? CGPoint(x: anchors.face.x, y: anchors.face.y - anchors.body.height * 0.25)
                s.putOn(sc, at: wear) { s.scarf() }
            }
            if sg > 0.01 { s.putOn(sg, at: anchors.face) { s.sunglasses() } }
            if nc > 0.01 { s.putOn(nc, at: anchors.headTop) { s.nightcap() } }
            if let h = props.heldAway, props.held == nil { s.pop(props.heldAwayT, at: CGPoint(x: anchors.hand.x, y: anchors.hand.y + 2)) { s.held(h) } }
            if let h = props.held { s.pop(props.heldIn ?? 1, at: CGPoint(x: anchors.hand.x, y: anchors.hand.y + 2)) { s.held(h) } }
            if pose.gesture == .intent(.peace) { s.peaceFingers(props) }
            // 弹电吉他：弦上迸火花、头顶飘音符（节拍见 GuitarRiff）
            if pose.gesture == GuitarRiff.gesture { s.guitarFx() }
            if props.snotBubble > 0.5 { s.snot(props.snotBubble) }
            if props.anger > 0.05 { s.anger(props.anger) }
            if props.tired > 0.05 { s.tired(props.tired) }
            if props.dirt > 0.2 { s.flies(props.dirt, front: true) }
            if props.snowfall > 0.01 { s.snowflakes(props.snowfall) }
            if props.fightCloud > 0.02 { s.fightCloud(props.fightCloud, dx: props.fightCloudDX, limbs: props.fightLimbs) }
            // 指尖之间放电：盖在最上面
            if props.zap > 0.01, let to = props.zapTo { s.zap(props.zap, to: to) }
        }
    }
}

// MARK: - 一帧道具场景

/// 把挂载点、姿态和画笔放在一起，各个道具的画法都在这里
private struct Scene {
    let p: PropPainter
    let a: PetAnchors
    let pose: PetPose
    let m: PetMetrics

    var t: CGFloat { CGFloat(pose.time) }
    var dir: CGFloat { pose.facing >= 0 ? 1 : -1 }
    var ctx: CGContext { p.ctx }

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
    fileprivate func fish() {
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
    fileprivate func onigiri() {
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
    fileprivate func cookie() {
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

    private func drop(_ c: CGPoint, size k: CGFloat) {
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

    private func smoothV(_ x: CGFloat) -> CGFloat { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }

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

    // MARK: 涂鸦

    /// 涂鸦：按笔画顺序一笔一笔画出来（v 是画到哪了），擦的时候整体变淡。画在身边离地面一点的"屏幕上"
    func doodle(_ v: CGFloat, fade: CGFloat, dx: CGFloat, kind: Int, color: CGColor) {
        let strokes = Doodle.strokes(kind)
        let size = Doodle.halfSize(m, cell: p.px ? p.s : 0)
        let c = CGPoint(x: dx, y: size + 6)
        func pt(_ q: CGPoint) -> CGPoint { CGPoint(x: c.x + q.x * size, y: c.y + q.y * size) }
        // 按总长度分配进度
        let lengths = strokes.map { s in zip(s, s.dropFirst()).reduce(CGFloat(0)) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
        var left = lengths.reduce(0, +) * min(1, v)
        let path = CGMutablePath()
        for (s, len) in zip(strokes, lengths) where left > 0 && s.count > 1 {
            path.move(to: pt(s[0]))
            if left >= len {
                for q in s.dropFirst() { path.addLine(to: pt(q)) }
            } else {
                var rest = left
                for (a, b) in zip(s, s.dropFirst()) {
                    let d = hypot(b.x - a.x, b.y - a.y)
                    if rest >= d { path.addLine(to: pt(b)); rest -= d; continue }
                    let t = d > 0 ? rest / d : 0
                    path.addLine(to: pt(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)))
                    break
                }
            }
            left -= len
        }
        p.stroke(path, color.copy(alpha: fade) ?? color, width: p.px ? p.s : 2.2)
    }

    // MARK: 打架烟尘

    func fightCloud(_ v: CGFloat, dx: CGFloat, limbs: [CGColor]) {
        let k = 0.75 + 0.25 * min(1, v)
        let W: CGFloat = 130 * k, H: CGFloat = 80 * k
        // 中心在两只中间、身高附近；夹在画布里（画布半宽 max(150, 身宽×2)，伸出的手脚约 0.6 倍宽）
        let half = max(300, m.bodyWidth * 4) / 2
        let cx = min(max(dx, -half + W * 0.6), half - W * 0.6)
        let c = CGPoint(x: cx, y: max(H / 2 + 2, m.height * 0.6))
        ctx.saveGState()
        ctx.setAlpha(min(1, v * 1.4))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)

        // 从云里伸出来的手脚：每 0.15 秒换一批
        let beat = floor(t / 0.15)
        for j in 0..<5 {
            let fj = CGFloat(j)
            let ang = fj * 1.31 + beat * 0.77 + hash(Int(beat) + j, 31)
            let base = CGPoint(x: c.x + cos(ang) * W * 0.3, y: c.y + sin(ang) * H * 0.25)
            let end = CGPoint(x: c.x + cos(ang) * W * 0.56, y: c.y + sin(ang) * H * 0.62)
            let limb = CGMutablePath(); limb.move(to: base); limb.addLine(to: end)
            p.stroke(limb, Pal.outline, width: p.px ? 3 * p.s : 6.4, cap: .round)
            // 双方的手脚交替伸出来，各是各的颜色
            let color = limbs.isEmpty ? Pal.limb : limbs[(j + Int(beat)) % limbs.count]
            p.stroke(limb, color, width: p.px ? 1 * p.s : 4, cap: .round)
            if j % 2 == 0 {
                p.circle(end, 3.6, fill: color, stroke: Pal.outline)  // 拳头
            } else {
                p.ellipse(CGRect(x: end.x - 4, y: end.y - 2.4, width: 8, height: 4.8), fill: color, stroke: Pal.outline)  // 脚
            }
        }

        // 滚动的云团：一圈鼓包 + 中间一大块，整团一圈描边
        var puffs: [(CGPoint, CGFloat)] = [(c, 0)]
        for i in 0..<11 {
            let fi = CGFloat(i)
            let ang = fi / 11 * 2 * .pi + t * 1.8
            let r = H * 0.24 * (0.85 + 0.22 * sin(t * 7 + fi * 1.7))
            puffs.append((CGPoint(x: c.x + cos(ang) * W * 0.34, y: c.y + sin(ang) * H * 0.3), r))
        }
        let cloud = CGMutablePath()
        cloud.addEllipse(in: CGRect(x: c.x - W * 0.38, y: c.y - H * 0.34, width: W * 0.76, height: H * 0.68))
        for (pc, r) in puffs.dropFirst() { cloud.addEllipse(in: CGRect(x: pc.x - r, y: pc.y - r, width: r * 2, height: r * 2)) }
        p.stroke(cloud, Pal.outline, width: p.px ? 2 * p.s : 2.6)
        ctx.saveGState()
        ctx.addPath(cloud); ctx.setFillColor(Pal.cloud); ctx.fillPath()
        ctx.restoreGState()
        // 云里翻滚的阴影团和速度线
        for i in 0..<4 {
            let fi = CGFloat(i)
            let ang = fi * 1.6 - t * 3
            let pc = CGPoint(x: c.x + cos(ang) * W * 0.18, y: c.y + sin(ang) * H * 0.14)
            p.circle(pc, H * 0.12, fill: Pal.cloudShade)
        }
        for i in 0..<3 {
            let fi = CGFloat(i)
            let ang = fi * 2.1 + t * 5
            let arc = CGMutablePath()
            arc.addArc(center: c, radius: H * (0.18 + 0.06 * fi), startAngle: ang, endAngle: ang + 1.1, clockwise: false)
            p.stroke(arc, Pal.cloudLine, width: p.px ? p.s : 1.3, cap: .round)
        }

        flyingJunk(from: c, cloudW: W, half: half)

        // 星星和 !
        for i in 0..<3 {
            let fi = CGFloat(i)
            let ang = fi * 2.1 + t * 2.4
            let sc = CGPoint(x: c.x + cos(ang) * W * 0.42, y: c.y + H * 0.42 + sin(ang * 1.3) * H * 0.12)
            star(sc, r: 4.2 + sin(t * 9 + fi) * 0.8, rot: t * 4 + fi)
        }
        if sin(t * 5) > -0.3 {
            bang(CGPoint(x: c.x + W * 0.22, y: c.y + H * 0.5), tilt: -0.2)
        }
        if sin(t * 5 + 2.5) > -0.3 {
            bang(CGPoint(x: c.x - W * 0.3, y: c.y + H * 0.46), tilt: 0.25)
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// 从烟尘团里被打飞出来的小东西：每隔一会儿抛出一个，划一道抛物线落下去，边转边淡出
    private func flyingJunk(from c: CGPoint, cloudW W: CGFloat, half: CGFloat) {
        let period: CGFloat = 0.26, life: CGFloat = 1.05, g: CGFloat = 430
        let now = Int(floor(t / period))
        for n in (now - 4)...now {
            let age = t - CGFloat(n) * period
            guard age >= 0, age < life else { continue }
            let side: CGFloat = hash(n, 71) < 0.5 ? -1 : 1
            let vx = side * (55 + 70 * hash(n, 72))
            let vy = 150 + 70 * hash(n, 73)
            let x0 = c.x + side * W * 0.25
            let x = min(max(x0 + vx * age, -half + 10), half - 10)
            let y = c.y + 10 + vy * age - g / 2 * age * age
            let fade = min(1, (life - age) / 0.25)
            ctx.saveGState()
            ctx.setAlpha(fade)
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: p.px ? 0 : side * age * 9)
            ctx.scaleBy(x: 1.3, y: 1.3)
            switch Int(hash(n, 74) * 7) {
            case 0: fish()
            case 1: onigiri()
            case 2: cookie()
            case 3: sock()
            case 4: nut()
            case 5: bone()
            default: star(.zero, r: 5, rot: 0)
            }
            ctx.restoreGState()
        }
    }

    /// 一只袜子（白底红条）
    private func sock() {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -2.5, y: 6)); path.addLine(to: CGPoint(x: 2.5, y: 6))
        path.addLine(to: CGPoint(x: 2.5, y: -1)); path.addLine(to: CGPoint(x: 5.5, y: -2))
        path.addQuadCurve(to: CGPoint(x: 5, y: -5.5), control: CGPoint(x: 7, y: -4.5))
        path.addLine(to: CGPoint(x: -1.5, y: -5.5))
        path.addQuadCurve(to: CGPoint(x: -2.5, y: -3.5), control: CGPoint(x: -2.8, y: -5.5))
        path.closeSubpath()
        p.fillStroke(path, fill: Pal.white)
        p.fillStroke(CGPath(rect: CGRect(x: -2.5, y: 3, width: 5, height: 1.6), transform: nil), fill: Pal.anger, stroke: nil)
    }

    /// 六角螺母
    private func nut() {
        let path = CGMutablePath()
        for i in 0..<6 {
            let ang = CGFloat(i) * .pi / 3
            let pt = CGPoint(x: cos(ang) * 4.5, y: sin(ang) * 4.5)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        p.fillStroke(path, fill: Pal.rgb(0xb8bcc8))
        p.circle(.zero, 1.6, fill: Pal.cloud, stroke: Pal.outline)
    }

    /// 卡通骨头
    private func bone() {
        let path = CGMutablePath()
        path.addRect(CGRect(x: -4.5, y: -1.3, width: 9, height: 2.6))
        for (x, y) in [(-5.0, 1.4), (-5.0, -1.4), (5.0, 1.4), (5.0, -1.4)] {
            path.addEllipse(in: CGRect(x: x - 1.8, y: y - 1.8, width: 3.6, height: 3.6))
        }
        p.stroke(path, Pal.outline, width: p.px ? 2 * p.s : 2.2)
        ctx.saveGState()
        ctx.addPath(path); ctx.setFillColor(Pal.white); ctx.fillPath()
        ctx.restoreGState()
    }

    private func star(_ c: CGPoint, r: CGFloat, rot: CGFloat) {
        let path = CGMutablePath()
        for i in 0..<10 {
            let rr = i % 2 == 0 ? r : r * 0.45
            let ang = rot + CGFloat(i) * .pi / 5 + .pi / 2
            let pt = CGPoint(x: c.x + cos(ang) * rr, y: c.y + sin(ang) * rr)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        p.fillStroke(path, fill: Pal.star)
    }

    private func bang(_ c: CGPoint, tilt: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: p.px ? 0 : tilt)
        let bar = CGMutablePath()
        bar.move(to: CGPoint(x: -1.6, y: 7)); bar.addLine(to: CGPoint(x: 1.6, y: 7))
        bar.addLine(to: CGPoint(x: 0.8, y: -1.5)); bar.addLine(to: CGPoint(x: -0.8, y: -1.5)); bar.closeSubpath()
        p.fillStroke(bar, fill: Pal.anger)
        p.circle(CGPoint(x: 0, y: -4), 1.5, fill: Pal.anger, stroke: Pal.outline)
        ctx.restoreGState()
    }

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

    // MARK: 岩点

    /// 屏幕边缘上的岩点：一个个小凸块钉在墙线上，伸进屏幕这一侧，手抓在上面。
    /// 离身子远的慢慢变淡，像只看得清眼前这一段
    func climbHolds() {
        let colors = [Pal.holdOrange, Pal.holdTeal, Pal.holdPurple, Pal.holdYellow, Pal.holdPink]
        let wall = dir * m.bodyWidth / 2
        let mid = m.height * 0.55
        for h in pose.climbHolds {
            let d = abs(h.y - mid)
            let fade = min(1, max(0, 1 - (d - m.height * 0.75) / (m.climbStride * 2.2)))
            guard fade > 0.02 else { continue }
            ctx.saveGState()
            ctx.setAlpha(fade)
            let w: CGFloat = p.px ? p.s * 3 : 7, hgt: CGFloat = p.px ? p.s * 2 : 5.5
            // 贴着墙线往屏幕里凸出来；像素风对齐到格子
            var r = CGRect(x: dir > 0 ? wall - w + (p.px ? 0 : 1) : wall - (p.px ? 0 : 1), y: h.y - hgt / 2, width: w, height: hgt)
            if p.px { r.origin.y = (r.origin.y / p.s).rounded() * p.s }
            let path = p.px ? CGPath(rect: r, transform: nil) : CGPath(roundedRect: r, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            // 像素风不描边（一格黑边会和上下的岩点连成一条虚线），平滑风描细边
            p.fillStroke(path, fill: colors[h.tint % colors.count], stroke: p.px ? nil : Pal.outline, width: p.px ? 0 : 0.9)
            ctx.restoreGState()
        }
    }

    // MARK: 累了

    /// 额头冒汗（大颗的挂在额角，小的往下滑）、头顶一小团一呼一吸的白雾。越累越明显
    func tired(_ v: CGFloat) {
        let k = min(1, max(0, v))
        // 脑袋的"上"方向：脸 → 头顶（倒挂、爬墙时跟着转）
        var up = CGVector(dx: a.headTop.x - a.face.x, dy: a.headTop.y - a.face.y)
        let len = max(1, (up.dx * up.dx + up.dy * up.dy).squareRoot())
        up = CGVector(dx: up.dx / len, dy: up.dy / len)
        // 脸朝向那一侧；爬墙时脸贴着墙，汗珠和白雾换到背对墙的一侧，免得冒在墙里
        let away: CGFloat = pose.stance == .climb || pose.stance == .mantle ? -1 : 1
        let side = CGVector(dx: up.dy * dir * away, dy: -up.dx * dir * away)
        let headR = max(len * 0.8, min(a.body.width, a.body.height) * 0.5)
        let brow = CGPoint(x: a.face.x + up.dx * len * 0.55, y: a.face.y + up.dy * len * 0.55)
        // 额角挂着一颗大汗珠
        let temple = CGPoint(x: brow.x + side.dx * headR, y: brow.y + side.dy * headR)
        drop(temple, size: 1.1 + 0.5 * k)
        // 往下滑的小汗珠
        let n = 1 + Int(k * 2.2)
        for i in 0..<n {
            let fi = CGFloat(i)
            let range: CGFloat = 12
            let d = (CGFloat(pose.props.sweatClock ?? Double(t * 9 * (0.8 + 0.4 * k))) + fi * 5.3).truncatingRemainder(dividingBy: range)
            let s: CGFloat = i % 2 == 0 ? -1 : 1
            let x0 = brow.x + side.dx * headR * 0.9 * s + up.dx * 2 * fi
            let y0 = brow.y + side.dy * headR * 0.9 * s + up.dy * 2 * fi
            ctx.saveGState()
            ctx.setAlpha(min(1, (1 - d / range) * 1.4) * (0.5 + 0.5 * k))
            drop(CGPoint(x: x0, y: y0 - d), size: 0.7 + 0.25 * k)
            ctx.restoreGState()
        }
        // 头顶的白雾：一口一口地喘，呼出来的一团慢慢变大、往上飘、变淡。
        // 什么时候喘由宠物决定（props.pant，慢慢淡入淡出），这里只乘上它
        let pant = min(1, max(0, pose.props.pant))
        guard pant > 0.01 else { return }
        let ph = CGFloat(pose.props.pantClock ?? Double(t * (0.6 + 0.4 * k))).truncatingRemainder(dividingBy: 1)
        // 白雾飘在空中，不跟着脑袋的小动作走：位置和朝向用宠物平滑过的 pantAt / pantFacing（见 PropState）
        let top = pose.props.pantAt ?? a.headTop
        // "上"：站着、走着就是正上方；爬墙、倒挂这类身子转了的（Clawd 倒挂头朝下，Codex 倒挂身子是正的）按身体中心 → 头顶算
        //（汗珠用的"脸 → 头顶"会随视线、原版帧一格一格地动，白雾跟着歪来歪去也像在抖）
        var pup = CGVector(dx: 0, dy: 1)
        switch pose.stance {
        case .climb, .mantle, .dragged, .hang:
            let v = CGVector(dx: top.x - a.body.midX, dy: top.y - a.body.midY)
            let l = max(1, (v.dx * v.dx + v.dy * v.dy).squareRoot())
            pup = CGVector(dx: v.dx / l, dy: v.dy / l)
        default: break
        }
        let fac = min(1, max(-1, pose.props.pantFacing ?? pose.facing))
        let pside = CGVector(dx: pup.dy * fac * away, dy: -pup.dx * fac * away)
        let pr = m.bodyWidth * 0.5   // 脑袋半径用固定值，不跟着每帧的挂载点变
        var c = CGPoint(x: top.x + pup.dx * (4 + ph * 7) + pside.dx * pr * 0.35,
                        y: top.y + pup.dy * (4 + ph * 7) + pside.dy * pr * 0.35 + ph * 3)
        if pose.stance == .hang {
            // 倒挂时头顶就是天花板（菜单栏），白雾挪到脑袋侧面，往外飘
            let hc = CGPoint(x: (top.x + a.body.midX) / 2, y: (top.y + a.body.midY) / 2)
            c = CGPoint(x: hc.x + fac * (pr + 5 + ph * 7), y: hc.y - 2 + ph * 2)
        }
        let r = (2.2 + 3.2 * ph) * (0.7 + 0.5 * k)
        ctx.saveGState()
        // 淡入淡出：一口气的开头和结尾都看不见，不会突然冒出来又突然消失
        ctx.setAlpha(sin(.pi * ph) * (0.25 + 0.35 * k) * pant)
        let puff = CGMutablePath()
        for (dx, dy, rr) in [(-0.7, 0.0, 0.75), (0.0, 0.35, 1.0), (0.75, 0.05, 0.7)] as [(CGFloat, CGFloat, CGFloat)] {
            puff.addEllipse(in: CGRect(x: c.x + dx * r - r * rr, y: c.y + dy * r - r * rr, width: r * rr * 2, height: r * rr * 2))
        }
        p.stroke(puff, Pal.breathLine, width: p.px ? p.s * 2 : 1.6)
        ctx.addPath(puff); ctx.setFillColor(Pal.white); ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: 土坡（1.0.0《创造亚当》v3）

    /// 亚当身后那道土坡：顶面就是挂载点 seat（胳膊肘下面最高，经过屁股底下，顺着腿落到脚尖的地上），
    /// 后面圆圆地落回地面。褐色的土、坡面一道草绿的边。开头摆姿势时从地里慢慢拱起来
    func bank(_ seat: [CGPoint]) {
        guard let first = seat.first, let last = seat.last else { return }
        let grow = min(1, max(0, CGFloat(pose.gestureTime) / 0.3))
        let k = grow * grow * (3 - 2 * grow)
        let back = first.x - (last.x - first.x) * 0.35
        let top = seat.map { CGPoint(x: $0.x, y: $0.y * k) }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: back, y: 0))
        path.addQuadCurve(to: top[0], control: CGPoint(x: (back + top[0].x) / 2, y: top[0].y))
        for q in top.dropFirst() { path.addLine(to: q) }
        path.addLine(to: CGPoint(x: last.x, y: 0))
        path.closeSubpath()
        p.fillStroke(path, fill: Pal.bank)
        // 坡面一道草绿
        let grass = CGMutablePath()
        grass.move(to: top[0])
        for q in top.dropFirst() { grass.addLine(to: q) }
        p.stroke(grass, Pal.bankTop, width: p.px ? p.s : 1.6, cap: .butt)
    }

    // MARK: 红斗篷（1.0.0《创造亚当》）

    /// 鼓起来的一大团红斗篷，像贝壳（也像原画里那个"大脑"）一样在身子的后上方兜着：只按身体框和朝向摆。
    /// 横着长、往背后和上面偏，底边平一些、前端往下压一点（原画里上帝朝亚当俯下身来），身子从它的前下方探出去；
    /// 外沿是一圈被风兜起来的鼓包，慢慢起伏；里面露出深红的衬里，挤着几个小天使（圆脸、腮红、小翅膀）和一闪一闪的小星星。
    /// v：0 收着 … 1 鼓满。展开时从背后那一点由小变大地鼓出来（快满时多鼓一下），收起倒着走
    func cloak(_ v: CGFloat) {
        let b = a.body
        let k = smoothV(v)
        let swell = k + (v > 0.6 && v < 1 ? sin((v - 0.6) / 0.4 * .pi) * 0.06 : 0)
        // 按身体框的比例再加一圈固定的余量：身子小而方的（Clawd）也能从背后、上面露出一大圈斗篷。
        // 中心只比身子稍微靠后、靠上，整团把身子和拖在后面的腿都兜在里面（原画里上帝整个人躺在斗篷里，只有伸出去的手臂露在外面）
        // v6：一大个横着的椭圆"贝壳"，中心在身子后面 0.2 个身宽、往下 0.1 个身高，半径 0.66 个身宽 / 0.78 个身高再加 6 点，
        // 把横着飞的身子和拖着的腿兜在里面，伸出去的手臂从前沿伸出来（Codex 横过来以后身体框很大，比例比 v4 小）
        let rx = b.width * 0.66 + 6, ry = b.height * 0.78 + 6
        let c = CGPoint(x: b.midX - dir * b.width * 0.2, y: b.midY - b.height * 0.1)
        // 从背后那一点鼓出来
        let root = CGPoint(x: c.x - dir * rx * 0.75, y: c.y)
        ctx.saveGState()
        ctx.translateBy(x: root.x, y: root.y)
        ctx.scaleBy(x: max(0.01, swell), y: max(0.01, swell))
        ctx.translateBy(x: -root.x, y: -root.y)
        // 整团往前下方压一点
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: -dir * 0.08)
        // 外沿：一圈鼓包（背上和顶上鼓得多，底边平一些），被风吹得慢慢起伏
        let shell = CGMutablePath()
        let n = 72
        for i in 0...n {
            let th = CGFloat(i) / CGFloat(n) * 2 * .pi
            // th 按朝右算：0 是前方，π 是背后
            let back = 0.5 - 0.5 * cos(th)
            let top = max(0, sin(th))
            // 圆圆的大鼓包（像原画里斗篷鼓起来的一道道褶，也像大脑的沟回）
            let bump = 0.5 + 0.5 * sin(th * 6 + t * 1.6)
            let lobes = bump * bump * (0.04 + 0.1 * max(back, top))
            let flutter = (1 - k) * 0.08 * sin(th * 5 + t * 9)
            let r = 1 + lobes + flutter
            let flat: CGFloat = sin(th) < 0 ? 0.86 : 1
            let pt = CGPoint(x: dir * rx * r * cos(th), y: ry * r * sin(th) * flat)
            if i == 0 { shell.move(to: pt) } else { shell.addLine(to: pt) }
        }
        shell.closeSubpath()
        // 底下拖出来的一条青绿飘带（原画里斗篷下面那条）
        let sash = CGMutablePath()
        sash.move(to: CGPoint(x: -dir * rx * 0.1, y: -ry * 0.7))
        sash.addCurve(to: CGPoint(x: -dir * rx * 1.08, y: -ry * 1.02 + sin(t * 1.7) * 1.5),
                      control1: CGPoint(x: -dir * rx * 0.5, y: -ry * 1.05), control2: CGPoint(x: -dir * rx * 0.75, y: -ry * 0.7))
        p.stroke(sash, Pal.outline, width: ry * 0.1 + (p.px ? p.s * 2 : 1.6))
        p.stroke(sash, Pal.sash, width: ry * 0.1)
        p.fillStroke(shell, fill: Pal.cloak)
        // 衬里：里面一大块背光的深红（外面只留一圈亮红的边），身子不管什么颜色都压得住；再画几道布褶
        ctx.saveGState()
        ctx.addPath(shell); ctx.clip()
        var inner = CGAffineTransform(translationX: dir * rx * 0.06, y: -ry * 0.08).scaledBy(x: 0.8, y: 0.76)
        if let lining = shell.copy(using: &inner) { p.fillStroke(lining, fill: Pal.cloakDark, stroke: nil) }
        for j in 0..<3 {
            let fj = CGFloat(j)
            let fold = CGMutablePath()
            let y0 = ry * (0.55 - 0.32 * fj)
            fold.move(to: CGPoint(x: -dir * rx * 0.95, y: y0))
            fold.addQuadCurve(to: CGPoint(x: dir * rx * 0.2, y: y0 * 0.6 - ry * 0.1),
                              control: CGPoint(x: -dir * rx * 0.4, y: y0 + ry * 0.12 + sin(t * 1.3 + fj) * 1.2))
            p.stroke(fold, Pal.cloakFold, width: p.px ? p.s : 1.4)
        }
        ctx.restoreGState()
        // 里面的小天使和星星（都在背后那一半，前面让给身子）
        if k > 0.5 {
            ctx.saveGState()
            ctx.setAlpha(min(1, (k - 0.5) * 2.5))
            let cr = p.px ? max(3.2, p.s * 1.6) : 3.4
            for (u, w, flip) in [(-0.62, 0.36, false), (-0.78, -0.18, true), (-0.3, -0.52, false)] as [(CGFloat, CGFloat, Bool)] {
                let bob = sin(t * 2.2 + u * 7) * 0.8
                cherub(CGPoint(x: dir * rx * u, y: ry * w + bob), r: cr, flip: flip != (dir < 0))
            }
            for (j, (u, w)) in [(-0.45, 0.62), (-0.9, 0.2), (-0.15, 0.1)].enumerated() {
                let tw = 0.5 + 0.5 * sin(t * 3.1 + CGFloat(j) * 2)
                let sc = CGPoint(x: dir * rx * CGFloat(u), y: ry * CGFloat(w))
                // 格子粗的像素风：一格亮黄，一闪一闪
                if p.px && p.s >= 2 {
                    if tw > 0.3 { p.dot(sc, Pal.star) }
                } else {
                    star(sc, r: (p.px ? max(2, p.s * 1.4) : 2) * (0.7 + 0.5 * tw), rot: t * 0.8)
                }
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()
        // 后手搂着的那个（原画里上帝的左臂搂着斗篷里的人）：大一点，画在另一只手的下面，手臂由物种画在它上面
        if k > 0.5 {
            ctx.saveGState()
            ctx.setAlpha(min(1, (k - 0.5) * 2.5))
            let cr = (p.px ? max(3.2, p.s * 1.6) : 3.4) * 1.35
            let h = a.otherHand
            cherub(CGPoint(x: h.x + dir * cr * 0.2, y: h.y - cr * 0.9 + sin(t * 2.2) * 0.5), r: cr, flip: dir < 0)
            ctx.restoreGState()
        }
    }

    /// 一个小天使：圆圆的脸、两只眼睛、腮红，背上一对小翅膀。格子粗的像素风（Clawd 3 点一格）画不下这么多细节，
    /// 只画一小块脸色加一格白翅膀
    private func cherub(_ c: CGPoint, r: CGFloat, flip: Bool) {
        let s: CGFloat = flip ? -1 : 1
        if p.px && p.s >= 2 {
            let q = p.s
            let x0 = (c.x / q).rounded(.down) * q, y0 = (c.y / q).rounded(.down) * q
            p.fillStroke(CGPath(rect: CGRect(x: x0, y: y0, width: q * 2, height: q * 2), transform: nil), fill: Pal.cherub, stroke: nil)
            p.dot(CGPoint(x: x0 - s * q + (s < 0 ? q * 2 : 0) + q * 0.5, y: y0 + q * 1.5 + (sin(t * 9 + c.x) > 0 ? 0 : -q)), Pal.white)
            return
        }
        let flap = sin(t * 9 + c.x) * 0.25
        for (dx, dy) in [(-1.25, 0.45), (-1.55, -0.15)] as [(CGFloat, CGFloat)] {
            p.ellipse(CGRect(x: c.x + s * r * dx - r * 0.55, y: c.y + r * (dy + flap) - r * 0.38, width: r * 1.1, height: r * 0.76),
                      fill: Pal.white, stroke: Pal.cloakFold, width: p.px ? p.s : 0.6)
        }
        p.circle(c, r, fill: Pal.cherub, stroke: Pal.cloakFold, width: p.px ? p.s : 0.6)
        p.dot(CGPoint(x: c.x - r * 0.35, y: c.y + r * 0.1), Pal.outline)
        p.dot(CGPoint(x: c.x + r * 0.35, y: c.y + r * 0.1), Pal.outline)
        if !p.px || r > p.s * 2.5 {
            p.dot(CGPoint(x: c.x - r * 0.6, y: c.y - r * 0.35), Pal.cherubBlush)
            p.dot(CGPoint(x: c.x + r * 0.6, y: c.y - r * 0.35), Pal.cherubBlush)
        }
    }

    // MARK: 指尖放电（1.0.0《创造亚当》）

    /// 从这一只的手尖一直劈到 to（另一只的手尖，本地坐标）：一道锯齿形的小闪电（亮黄、白芯），中间一团光，
    /// 几根火花往外蹦。每 0.05 秒换一个形状，看起来在"滋啦滋啦"地跳。v 是亮度（0 … 1）
    func zap(_ v: CGFloat, to b: CGPoint) {
        let a0 = a.hand
        let k = min(1, max(0, v))
        let beat = Int(floor(t / 0.05))
        let dx = b.x - a0.x, dy = b.y - a0.y
        let len = max(0.5, hypot(dx, dy))
        let nx = -dy / len, ny = dx / len
        let mid = CGPoint(x: (a0.x + b.x) / 2, y: (a0.y + b.y) / 2)
        // 一小团光晕（别太大，不然把两个指尖都糊掉了）
        ctx.saveGState()
        ctx.setAlpha(0.4 * k)
        p.circle(mid, 2.5 + 2 * k + hash(beat, 5), fill: Pal.zapGlow)
        ctx.restoreGState()
        // 闪电：几个折点在法线方向来回跳，两头钉在两个指尖上；橙色的边、亮黄的芯，什么背景上都看得见
        let n = 4
        let bolt = CGMutablePath()
        bolt.move(to: a0)
        for i in 1..<n {
            let s = CGFloat(i) / CGFloat(n)
            let off = (hash(beat, 10 + i) - 0.5) * 2 * (1.8 + 1.4 * k)
            bolt.addLine(to: CGPoint(x: a0.x + dx * s + nx * off, y: a0.y + dy * s + ny * off))
        }
        bolt.addLine(to: b)
        ctx.saveGState()
        ctx.setAlpha(min(1, 0.4 + k))
        p.stroke(bolt, Pal.zapEdge, width: p.px ? p.s * 2 : 2.6)
        p.stroke(bolt, Pal.zapBolt, width: p.px ? p.s : 1.3)
        if !p.px { p.stroke(bolt, Pal.white, width: 0.5) }
        // 火花：从中间往外蹦几根短线
        for j in 0..<5 {
            let ang = hash(beat, 20 + j) * 2 * .pi
            let r0 = 2.5 + 1.5 * k, r1 = r0 + 1.5 + 3.5 * hash(beat, 30 + j) * k
            let s = CGMutablePath()
            s.move(to: CGPoint(x: mid.x + cos(ang) * r0, y: mid.y + sin(ang) * r0))
            s.addLine(to: CGPoint(x: mid.x + cos(ang) * r1, y: mid.y + sin(ang) * r1))
            p.stroke(s, Pal.zapEdge, width: p.px ? p.s : 1.2)
        }
        p.dot(mid, Pal.white)
        ctx.restoreGState()
    }

    // MARK: 弹电吉他的火花和音符

    /// 火花：从扫弦的手（otherHand）往前下方迸出几道黄色小折线；音符：从头顶往上飘，黄色的 ♪ ♫，偶尔一个灰色的飘在身边。
    /// 全按 GuitarRiff 的拍点算（只看 gestureTime），快照、网站导出、App 里一样；groove 只冒音符，solo 只迸火花，rock 都有。
    /// 像素风按格子画（Clawd 一格 3 点；像素感的 Codex 一格 1 点时用 2 点的块，不然太碎），平滑风按 2 点的块
    func guitarFx() {
        let now = pose.gestureTime
        let m = GuitarRiff.moment(at: now)
        let u: CGFloat = p.px ? p.s * max(1, (2 / p.s).rounded(.up)) : 2
        let yellow = Pal.sparkYellow, edge = Pal.sparkEdge
        // 一个图案：X 的格子画成 u × u 的块，左上角对齐到格子；底下垫一层往下错开一格的深色（浅色背景上也看得见）
        func blocks(_ rows: [String], at c: CGPoint, flip: Bool, fill: CGColor, shadow: CGColor?) {
            let w = rows.map(\.count).max() ?? 0
            let ox = ((c.x - CGFloat(w) * u / 2) / u).rounded() * u
            let oy = ((c.y + CGFloat(rows.count) * u / 2) / u).rounded() * u
            for pass in 0..<(shadow == nil ? 1 : 2) {
                ctx.setFillColor(pass == 0 && shadow != nil ? shadow! : fill)
                let d: CGFloat = pass == 0 && shadow != nil ? u : 0
                for (j, row) in rows.enumerated() {
                    for (i, ch) in row.enumerated() where ch == "X" {
                        let col = flip ? w - 1 - i : i
                        ctx.fill(CGRect(x: ox + CGFloat(col) * u, y: oy - CGFloat(j + 1) * u - d, width: u, height: u))
                    }
                }
            }
        }
        ctx.saveGState()
        if p.px { ctx.setShouldAntialias(false) }

        // 火花：最近几下扫弦各迸一把，飞出去 0.35 秒就没了
        if m.section != .groove {
            let zig = [["X.", "XX", ".X"], ["XX.", ".XX"], [".X", "XX", "X."], ["X..", ".XX"]]
            for back in 0..<GuitarRiff.beatFrames {
                let i = m.index - back
                guard i >= 0 || now >= GuitarRiff.loop else { break }
                let h = GuitarRiff.moment(index: i)
                guard h.hit, h.section != .groove else { continue }
                let age = now - (floor(now / GuitarRiff.frame) - Double(back)) * GuitarRiff.frame
                guard age < 0.36 else { continue }
                let n = h.section == .rock ? 4 : 3
                // 从扫弦的手到身子朝前那一边有多远：火花从身子外面开始飞（压在琴和身子上就看不清了）
                let reach = max(0, dir > 0 ? a.body.maxX - a.otherHand.x : a.otherHand.x - a.body.minX)
                let k = CGFloat(age / 0.36)
                for j in 0..<n {
                    // 朝 facing 那边张开的扇形，每一下的角度略不同，越飞越远
                    let ang = -0.7 + 1.2 * CGFloat(j) / CGFloat(max(1, n - 1)) + (hash(i, 40 + j) - 0.5) * 0.4
                    let r = reach + 3 + (4 + 10 * hash(i, 50 + j)) * (0.25 + 0.75 * k) * (h.accent ? 1.3 : 1)
                    // 不钻到地底下
                    let c = CGPoint(x: a.otherHand.x + dir * cos(ang) * r, y: max(2 * u, a.otherHand.y + sin(ang) * r))
                    blocks(zig[(i + j) % zig.count], at: c, flip: dir < 0, fill: yellow, shadow: edge)
                }
            }
        }

        // 音符：最近三拍各冒一个，1.25 秒里往上飘、左右轻轻摆
        let notes = [["..XX", "..X.", "XXX.", "XX.."], [".XXXX", ".X..X", "XX.XX", "XX.XX"]]
        let beatNow = Int(floor(now / GuitarRiff.beat + 1e-6))
        for back in 0..<3 {
            let b = beatNow - back
            guard b >= 0 else { break }
            let h = GuitarRiff.moment(index: b * GuitarRiff.beatFrames)
            guard h.section != .solo else { continue }
            let age = now - Double(b) * GuitarRiff.beat
            guard age < 1.25 else { continue }
            let k = CGFloat(age / 1.25)
            // 头顶上方、偏朝前；一拍左、一拍右，越飘越高
            let side: CGFloat = [-12, 6, -2, 14][b % 4]
            let x = a.headTop.x + dir * side + 3 * sin(CGFloat(age) * 7 + CGFloat(b))
            let y = a.headTop.y + 12 + 40 * k
            blocks(notes[b % 2], at: CGPoint(x: x, y: y), flip: false, fill: yellow, shadow: edge)
        }
        // 灰色的音符：groove 段里在身子前面低处慢慢飘
        if m.section == .groove {
            let age = now.truncatingRemainder(dividingBy: GuitarRiff.beat * 2)
            let x = a.body.midX + dir * (a.body.width * 0.5 + 12) + 2 * sin(CGFloat(now) * 3)
            let y = a.body.minY + a.body.height * 0.12 + 6 * CGFloat(age / (GuitarRiff.beat * 2))
            blocks(notes[1], at: CGPoint(x: x, y: y), flip: false, fill: Pal.noteGrey, shadow: nil)
        }
        ctx.restoreGState()
    }

    // MARK: 工具

    /// 按下标算的伪随机数 0…1（每帧稳定，不闪）
    private func hash(_ i: Int, _ salt: Int) -> CGFloat {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - floor(x))
    }
}

// MARK: - 画笔：同一套形状，平滑风直接画，像素风先画到小位图再放大

struct PropPainter {
    let ctx: CGContext
    /// 是否像素风
    let px: Bool
    /// 像素格大小（点）；平滑风为 1
    let s: CGFloat

    /// 最小可见尺寸：像素风一格，平滑风一点
    var unit: CGFloat { px ? s : 1 }
    /// 描边粗细
    var line: CGFloat { px ? s : 1.1 }

    static func paint(_ ctx: CGContext, style: RenderStyle, metrics m: PetMetrics, _ body: (PropPainter) -> Void) {
        switch style {
        case .smooth:
            ctx.saveGState()
            ctx.setShouldAntialias(true)
            body(PropPainter(ctx: ctx, px: false, s: 1))
            ctx.restoreGState()
        case .pixel(let s0):
            let s = max(1, s0)
            // 覆盖整张宠物画布（宽 max(300, 身宽×4)，脚底下 60 点到头顶上 150 点），坐标对齐到整格
            let half = max(300, m.bodyWidth * 4) / 2
            let x0 = floor(-half / s), x1 = ceil(half / s)
            let y0 = floor(-60 / s), y1 = ceil((m.height + 150) / s)
            let cols = Int(x1 - x0), rows = Int(y1 - y0)
            guard cols > 0, rows > 0,
                  let bm = CGContext(data: nil, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            bm.setShouldAntialias(false)
            bm.setAllowsAntialiasing(false)
            bm.interpolationQuality = .none
            bm.scaleBy(x: 1 / s, y: 1 / s)
            bm.translateBy(x: -x0 * s, y: -y0 * s)
            body(PropPainter(ctx: bm, px: true, s: s))
            guard let img = bm.makeImage() else { return }
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.setShouldAntialias(false)
            ctx.draw(img, in: CGRect(x: x0 * s, y: y0 * s, width: CGFloat(cols) * s, height: CGFloat(rows) * s))
            ctx.restoreGState()
        }
    }

    func fillStroke(_ path: CGPath, fill: CGColor?, stroke: CGColor? = Pal.outline, width: CGFloat? = nil) {
        ctx.saveGState()
        ctx.setLineJoin(.round)
        if let stroke, (width ?? line) > 0 {
            // 描边画在外面：先粗描一遍，再把填充盖上去，这样小东西不会被线吃掉
            ctx.addPath(path)
            ctx.setStrokeColor(stroke)
            ctx.setLineWidth((width ?? line) * 2)
            ctx.strokePath()
        }
        if let fill {
            ctx.addPath(path)
            ctx.setFillColor(fill)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    func stroke(_ path: CGPath, _ color: CGColor, width: CGFloat, cap: CGLineCap = .round) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(px ? .square : cap)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func circle(_ c: CGPoint, _ r: CGFloat, fill: CGColor?, stroke: CGColor? = nil, width: CGFloat? = nil) {
        let rr = px ? max(r, s * 0.5) : r
        ellipse(CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2), fill: fill, stroke: stroke, width: width)
    }

    func ellipse(_ r: CGRect, fill: CGColor?, stroke: CGColor? = nil, width: CGFloat? = nil) {
        if px, r.width <= s * 1.5, r.height <= s * 1.5 {
            // 太小的圆在像素风里就是一格
            dot(CGPoint(x: r.midX, y: r.midY), fill ?? stroke ?? Pal.outline)
            return
        }
        fillStroke(CGPath(ellipseIn: r, transform: nil), fill: fill, stroke: stroke, width: width)
    }

    /// 一个最小的点（像素风正好一格）
    func dot(_ c: CGPoint, _ color: CGColor) {
        ctx.saveGState()
        ctx.setFillColor(color)
        if px {
            ctx.fill(CGRect(x: (c.x / s).rounded(.down) * s, y: (c.y / s).rounded(.down) * s, width: s, height: s))
        } else {
            ctx.fillEllipse(in: CGRect(x: c.x - 0.7, y: c.y - 0.7, width: 1.4, height: 1.4))
        }
        ctx.restoreGState()
    }
}

// MARK: - 调色板（少而纯）

enum Pal {
    static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: a)
    }
    static let outline = rgb(0x0c0e2b)
    static let white = rgb(0xffffff)
    static let bubbleFill = rgb(0xc8ecff, 0.42)
    static let bubbleRim = rgb(0x7cc4f2, 0.9)
    static let dirt = rgb(0x7a5534)
    static let dirtDark = rgb(0x553a22)
    static let stink = rgb(0x8fa86a)
    static let fly = rgb(0x1b1b24)
    static let wing = rgb(0xe8f4ff)
    static let bandage = rgb(0xf4c792)
    static let bandagePad = rgb(0xd99a5e)
    static let bandageLine = rgb(0x9a6436)
    static let fish = rgb(0xc3cdd8)
    static let fanPaper = rgb(0xf6e7c8)
    static let fanRib = rgb(0x9b6b3d)
    static let signalOn = rgb(0x4cc96f)
    static let signalOff = rgb(0x9aa3ad)
    static let fishDark = rgb(0x7f8ea3)
    static let rice = rgb(0xfdfdf8)
    static let nori = rgb(0x1f3a2c)
    static let berry = rgb(0xe8344c)
    static let leaf = rgb(0x3fae4a)
    static let seed = rgb(0xffe27a)
    static let cookie = rgb(0xd9a25a)
    static let choc = rgb(0x5a3523)
    static let glass = rgb(0xe6f6ff, 0.55)
    static let glassSolid = rgb(0xdff2ff)
    static let water = rgb(0x5aaef0)
    static let waterLine = rgb(0x2d6fb0)
    static let foamLine = rgb(0x9db6d8)
    static let foamShade = rgb(0xd6e6f7)
    static let anger = rgb(0xe5383b)
    static let cap = rgb(0x4b5fd6)
    static let capStripe = rgb(0x7487ee)
    static let shades = rgb(0x1a1c2c)
    static let scarf = rgb(0xd8413a)
    static let scarfStripe = rgb(0xfbe9d0)
    static let rain = rgb(0x7fb6e6)
    static let snowLine = rgb(0xa9bfd6)
    static let carrot = rgb(0xf08a2c)
    static let cloud = rgb(0xf2f2f4)
    static let cloudShade = rgb(0xdcdce4)
    static let cloudLine = rgb(0xa7a7b8)
    static let limb = rgb(0xfafafa)
    static let star = rgb(0xffd23f)
    static let chuteRed = rgb(0xef4638)
    static let umbrella = rgb(0x4fb3e8)
    static let umbrellaRib = rgb(0x2f86b8)
    static let rope = rgb(0x6b5646)
    static let breathLine = rgb(0x9fb0c6)
    /// 攀岩馆里常见的几种岩点颜色
    static let holdOrange = rgb(0xf29a4a)
    static let holdTeal = rgb(0x3fb8a8)
    static let holdPurple = rgb(0x9b7fd6)
    static let holdYellow = rgb(0xf2cf4a)
    static let holdPink = rgb(0xee7fa6)
    /// 《创造亚当》：红斗篷、衬里、布褶、小天使的脸和腮红，指尖的电光
    static let cloak = rgb(0x9c2f27)
    static let sash = rgb(0x5fa89a)
    static let bank = rgb(0x9a8358)
    static let bankTop = rgb(0x7f9a4e)
    static let cloakDark = rgb(0x5e1813)
    static let cloakFold = rgb(0x3e0f0c)
    static let cherub = rgb(0xf9d3b4)
    static let cherubBlush = rgb(0xf08c8c)
    static let zapBolt = rgb(0xfff07a)
    static let zapEdge = rgb(0xf59e0b)
    static let zapGlow = rgb(0xffe680)
    /// 弹电吉他：火花和音符的黄色、垫在后面的橙边，灰色的音符
    static let sparkYellow = rgb(0xffd23f)
    static let sparkEdge = rgb(0xd98a12)
    static let noteGrey = rgb(0x8f8a9e)
}

/// 雪人的尺寸：行为层（滚球时球贴着手、脑袋放到哪）和道具层共用
enum SnowmanShape {
    /// 进度 v 时身子和脑袋的半径：0…0.45 滚身子，0.45…0.8 团脑袋
    static func radii(_ v: CGFloat, _ m: PetMetrics) -> (body: CGFloat, head: CGFloat) {
        let k = max(14, m.bodyWidth * 0.32)
        let b1 = min(1, v / 0.45), b2 = min(1, max(0, (v - 0.45) / 0.35))
        return (k * 0.62 * b1, k * 0.42 * b2)
    }
}
