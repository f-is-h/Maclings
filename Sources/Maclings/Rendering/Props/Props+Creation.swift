// 《创造亚当》的土坡、红斗篷、指尖放电
import CoreGraphics
import Foundation

extension Scene {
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
}
