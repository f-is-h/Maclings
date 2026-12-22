// 岩点、累了
import CoreGraphics
import Foundation

extension Scene {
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
}
