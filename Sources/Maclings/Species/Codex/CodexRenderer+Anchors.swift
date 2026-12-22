// Codex 挂载点：道具、气泡、同伴放在哪

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 挂载点

    func anchors(for pose: PetPose, metrics m: PetMetrics) -> PetAnchors {
        let (rig, mirror) = pick(pose)
        let body = bodyTransform(pose, rig, mirror: mirror)
        let head = headTransform(rig).concatenating(body)
        let u = up(rig)
        func onScreen(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            rig.back && !rig.peek ? P(96, 98).applying(head) : screenPoint(rig, x, y).applying(head)
        }

        // 朝前的那只手：屏幕上朝向那一侧。镜像时骨架里的左右会翻过来
        let dir: CGFloat = pose.facing >= 0 ? 1 : -1
        let side = dir * (mirror ? -1 : 1)
        let arm = side > 0 ? rig.armR : rig.armL
        let h = handPoint(arm, side: side, up: u).hand
        var handPt = P(h.x, h.y).applying(body)
        // 伸出食指的手（《创造亚当》）：hand 是食指尖的外沿，两只的手尖按它对齐
        if side > 0, let tip = pointerTip(rig, up: u, o: max(3, pose.pixelCell * 1.05 / Self.k)) {
            handPt = P(tip.x, tip.y).applying(body)
        }
        let otherArm = side > 0 ? rig.armL : rig.armR
        let h2 = handPoint(otherArm, side: -side, up: u).hand
        let otherPt = P(h2.x, h2.y).applying(body)

        let top = P(97, 31).applying(head)
        // 身体主体 = 云朵脑袋 + 小身体
        let headBox = rect(24, 30, 168, 141).applying(head)
        let torso = rect(63, 142 - u, 129, 186 - u + rig.torsoStretch).applying(body)
        // 门边探头：脑袋顺着脖子探进屋里、躯干留在门框外，身体框横得很宽。围巾围在下巴和躯干顶之间、靠下巴那边
        var neck: CGRect?
        if pose.stance == .peekSide {
            let chin = P(96, 138).applying(head), shoulders = P(96, 146 - u).applying(body)
            let c = CGPoint(x: chin.x + (shoulders.x - chin.x) * 0.3, y: chin.y + (shoulders.y - chin.y) * 0.3)
            let w = R(70)
            neck = CGRect(x: c.x - w / 2, y: c.y, width: w, height: 0)
        }
        return PetAnchors(
            headTop: top,
            face: onScreen(100, 102),
            mouth: onScreen(103, 119),
            hand: handPt,
            otherHand: otherPt,
            back: top,
            body: headBox.union(torso),
            seat: rig.seat,
            neck: neck
        )
    }
}
