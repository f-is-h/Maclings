// Codex 几何：坐标换算、身体和脑袋的变换、屏幕和手的位置（绘制和挂载点共用）

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 几何（绘制和挂载点共用）

    /// 参考画布坐标 → 绘制坐标（脚底中心为原点，y 向上）
    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 96) * Self.k, y: (199 - y) * Self.k) }
    func R(_ r: CGFloat) -> CGFloat { r * Self.k }
    func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        let a = P(x0, y1), b = P(x1, y0)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
        let c = P(x, y)
        return CGRect(x: c.x - R(r), y: c.y - R(r), width: R(r) * 2, height: R(r) * 2)
    }

    /// 整体变换：pose 的倾斜和缩放 → 镜像 → 骨架自己的倾斜（都以脚底为轴）
    func bodyTransform(_ pose: PetPose, _ rig: Rig, mirror: Bool) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: pose.tilt)
            .scaledBy(x: pose.scaleX * (mirror ? -1 : 1), y: pose.scaleY)
            .rotated(by: rig.tilt)
            .concatenating(rig.pre)
    }

    /// 身体整体上移量（参考像素）
    func up(_ rig: Rig) -> CGFloat { rig.lift - rig.squat }

    /// 脑袋的变换：平移（含看东西时的偏移）+ 绕脖子歪头。脑袋本身按 up = 0 的位置画
    func headTransform(_ rig: Rig) -> CGAffineTransform {
        let hx = rig.headDX + rig.look.dx * 4
        let hy = up(rig) + rig.headDY + rig.look.dy * 3 - max(0, -rig.look.dy) * 6
        let pivot = P(96, 140)
        return CGAffineTransform(translationX: R(hx), y: R(hy))
            .translatedBy(x: pivot.x, y: pivot.y).rotated(by: rig.headTilt).translatedBy(x: -pivot.x, y: -pivot.y)
    }

    /// 屏幕的位置：中心、滑动偏移、压扁比例（脑袋坐标里）
    func screenGeometry(_ rig: Rig) -> (center: CGPoint, dx: CGFloat, dy: CGFloat, sx: CGFloat, sy: CGFloat) {
        if rig.peek {
            // 偷看：屏幕挤到脑袋右边缘，被脑袋轮廓裁掉一大半
            return (P(160, 100), 57, -2, 0.4, 0.92)
        }
        let lx = rig.look.dx, ly = rig.look.dy
        return (P(103 + rig.screenDX + lx * 24, 102.5 - ly * 26), rig.screenDX + lx * 24, -ly * 26,
                1 - 0.42 * abs(lx), 1 - 0.4 * abs(ly))
    }

    /// 屏幕上的一点（参考坐标，未滑动时）→ 绘制坐标（脑袋坐标里）
    func screenPoint(_ rig: Rig, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let g = screenGeometry(rig)
        let p = P(x + g.dx, y + g.dy)
        return CGPoint(x: g.center.x + (p.x - g.center.x) * g.sx, y: g.center.y + (p.y - g.center.y) * g.sy)
    }

    /// 手的位置（参考坐标）。side：-1 画面左，1 画面右
    func handPoint(_ arm: Arm, side: CGFloat, up: CGFloat) -> (shoulder: CGPoint, hand: CGPoint) {
        let shoulder = CGPoint(x: 96 + side * 27, y: 152 - up)
        func rel(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: shoulder.x + side * x, y: shoulder.y - y) }
        let hand: CGPoint
        switch arm {
        case .down: hand = rel(9, -24)
        case .swing(let s): hand = rel(9 + 7 * s, -23 + abs(s) * 2)
        case .out: hand = rel(26, -6)
        case .up: hand = rel(18, 26)
        case .wave(let s): hand = rel(44 + 4 * s, 30)
        case .onHead: hand = rel(16, 44)
        case .chin: hand = CGPoint(x: 96 + side * 4, y: 138 - up)
        case .typing: hand = CGPoint(x: side < 0 ? 104 : 120, y: 184 - up)
        case .hold: hand = rel(48, 96)
        case .belly: hand = CGPoint(x: 96 + side * 9, y: 170 - up)
        case .ears: hand = CGPoint(x: 96 + side * 60, y: 96 - up)
        case .mouth: hand = CGPoint(x: 96 + side * 30, y: 126 - up)
        case .punch(let e): hand = rel(16 + 30 * e, 8)
        case .scrub(let s): hand = CGPoint(x: 96 + side * (38 + 8 * s), y: 30 - up - 3 * s)
        case .cover: hand = CGPoint(x: 96 + side * 16, y: 118 - up)
        case .flail(let s): hand = rel(26, 8 + 16 * s)
        case .rel(let x, let y): hand = rel(x, y)
        case .abs(let x, let y): hand = CGPoint(x: x, y: y)
        case .windmill(let a): hand = rel(30 + 22 * cos(a), 16 + 22 * sin(a))
        case .front(let x, let y): hand = CGPoint(x: x, y: y)
        }
        return (shoulder, hand)
    }
}
