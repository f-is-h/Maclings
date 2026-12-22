// Codex 走路：按走过的距离迈步

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 走路

    /// 原版的跑步行是 8 帧（7 × 120 ms + 220 ms）、腿只前后平移 7 像素，按时间放：Codex 每秒走几十点，
    /// 着地的脚只跟得上身体的八分之一，看起来在滑。现在步子按走过的距离推进（pose.gaitPhase），
    /// 着地的脚相对身体以走路速度往后退，在屏幕上不动；抬起的脚沿弧线往前迈。
    /// 身体跟着着地那条腿的角度起伏：腿长不变，腿斜着时胯就低一点（两脚叉开时最低）。
    func gait(_ pose: PetPose, height: CGFloat) -> (l: CGVector, r: CGVector, drop: CGFloat, swing: CGFloat) {
        // 脚相对胯前后各伸多远：着地半圈里从 +A 退到 −A，正好等于身体走的一步
        let A = Self.metrics.gaitStepLength(at: pose.moveSpeed) / Self.k / 2
        func foot(_ u: CGFloat) -> CGVector {
            let u = u - floor(u)
            if u < 0.5 { return CGVector(dx: A - 4 * A * u, dy: 0) }   // 着地：匀速往后退
            let s = (u - 0.5) * 2                                          // 抬起：慢起慢落地往前迈
            return CGVector(dx: -A + 2 * A * s * s * (3 - 2 * s), dy: height * sin(.pi * s))
        }
        var l = foot(pose.gaitPhase), r = foot(pose.gaitPhase + 0.5)
        let ul = pose.gaitPhase - floor(pose.gaitPhase)
        let planted = ul < 0.5 ? l.dx : r.dx
        let swing = A > 0 ? l.dx / A : 0
        // 像素感：身体被往左挪去对齐格子了，着地的脚往右补回来，在屏幕上的位置不变（朝左时画面是镜像的）
        if pose.pixelShiftX != 0 {
            let comp = pose.pixelShiftX / Self.k * (pose.facing < 0 ? -1 : 1)
            if ul < 0.5 { l.dx += comp } else { r.dx += comp }
        }
        let L = Self.legLength
        let drop = L - sqrt(max(0, L * L - planted * planted))
        return (l, r, drop, swing)
    }

    func walkRig(_ pose: PetPose) -> Rig {
        let g = gait(pose, height: 8)
        var r = Rig(screenDX: 9)   // 屏幕往前偏，和原版跑步行一样
        r.lift = -g.drop
        r.legs = .stride(g.l, g.r)
        // 手和同侧的腿反着摆
        r.armL = .swing(-g.swing)
        r.armR = .swing(g.swing)
        return r
    }
}
