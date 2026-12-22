// 打架烟尘和飞出来的东西
import CoreGraphics
import Foundation

extension Scene {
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

    func star(_ c: CGPoint, r: CGFloat, rot: CGFloat) {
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
}
