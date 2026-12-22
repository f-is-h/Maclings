// 弹电吉他的火花和音符
import CoreGraphics
import Foundation

extension Scene {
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
}
