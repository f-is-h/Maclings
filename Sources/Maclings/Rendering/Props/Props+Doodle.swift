// 涂鸦
import CoreGraphics
import Foundation

extension Scene {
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
}
