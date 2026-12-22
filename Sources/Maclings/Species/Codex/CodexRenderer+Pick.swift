// Codex 选帧：按姿势、动作、表情选骨架

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 选帧

    /// 选骨架，再按手里拿的东西调整手臂：扇子举到脸旁边来回扇，天线举过头顶
    func pick(_ pose: PetPose) -> (Rig, mirror: Bool) {
        var (r, mirror) = pickBase(pose)
        guard pose.stance == .stand, pose.grounded, pose.gesture == nil, !pose.dragged else { return (r, mirror) }
        switch pose.props.held {
        case .fan?: r.armR = .rel(30, 30 + 4 * CGFloat(sin(pose.time * 16)))
        case .antenna?: r.armR = .rel(16, 40)
        default: break
        }
        // 举着伞：朝前的手抬到胸口握住伞柄，走路时这只手不跟着摆（不然伞一步一晃）。和 anchors 里选"朝前的手"同一个规则
        if pose.props.umbrellaUp {
            let side = (pose.facing >= 0 ? 1 : -1) * (mirror ? -1 : 1) as CGFloat
            if side > 0 { r.armR = .rel(12, 12) } else { r.armL = .rel(12, 12) }
        }
        return (r, mirror)
    }

    private func pickBase(_ pose: PetPose) -> (Rig, mirror: Bool) {
        let left = pose.facing < 0
        let t = pose.time
        if pose.dragged || pose.stance == .dragged {
            var r = Self.jump.rigs[2]
            r.lift = 0
            r.face = pose.expression == .surprised ? .squint : .prompt
            return (r, false)
        }

        // 被动站姿和坐姿：先挑上半身（正在做的动作或表情），再把腿和重心换掉
        switch pose.stance {
        case .carried:
            var (r, m) = upperBody(pose) ?? (Rig(face: expressionFace(pose.expression) ?? .prompt), false)
            r.lift = 0
            r.squat = 13  // 屁股坐在原点（同伴的背上），腿从前面耷拉下去
            r.legs = .dangle(CGFloat(t))
            r.legL = (0, 0); r.legR = (0, 0)
            r.tilt += CGFloat(sin(t * 2.2)) * 0.05
            r.headDX += CGFloat(sin(t * 2.2 + 0.6)) * 1.5
            return (r, m)
        case .floating:
            var (r, m) = upperBody(pose) ?? (Rig(face: expressionFace(pose.expression) ?? .wide,
                                                 armL: .flail(0.9), armR: .flail(0.9)), false)
            r.lift = 0; r.squat = 0
            r.legs = .dangle(CGFloat(t) * 0.7)
            r.tilt += CGFloat(sin(t * 1.6)) * 0.08
            return (r, m)
        case .sit:
            var (r, m) = upperBody(pose) ?? (sitIdle(pose), false)
            r.lift = 0
            r.squat = max(r.squat, 0) + 13
            r.legs = .sit
            r.legL = (0, 0); r.legR = (0, 0)
            return (r, m)
        case .carrying:
            // 双手托着头顶的同伴，腿微蹲，吃力地抖
            var r = Rig(squat: 4, face: pose.expression == .happy ? .happy : .squint, armL: .hold, armR: .hold,
                        legL: (dx: -3, lift: 0), legR: (dx: 3, lift: 0))
            r.headDX = CGFloat(sin(t * 7)) * 0.6
            if pose.moveSpeed > 5 {
                // 背着走：蹲着迈步，脚抬得低（步子和走路一样按距离推进，脚不滑）
                let g = gait(pose, height: 5)
                r.legs = .stride(g.l, g.r)
                r.lift = -g.drop
                return (r, left)
            }
            return (r, false)
        // 0.3.0 地形站姿：这些站姿下 grounded 可能是 false，必须在空中帧之前判断
        case .climb: return climbRig(pose)
        case .mantle: return mantleRig(pose)
        case .hang: return hangRig(pose)
        case .sitEdge: return sitEdgeRig(pose)
        case .peekOver: return peekOverRig(pose)
        case .teeter: return teeterRig(pose)
        case .peekSide: return peekSideRig(pose)
        default: break
        }

        if !pose.grounded {
            if pose.props.parachute > 0.2 && pose.props.fallGear == .flap {
                // 扑腾两只手臂当翅膀：上下拍，身子一顿一顿
                let s = CGFloat(sin(t * 14))
                var r = Rig(face: expressionFace(pose.expression) ?? .squint,
                            armL: .rel(40, 10 + 22 * s), armR: .rel(40, 10 + 22 * s))
                r.legs = .dangle(CGFloat(t) * 2)
                r.lift = 2 * s
                return (r, false)
            }
            if pose.props.parachute > 0.2 && pose.props.fallGear == .umbrella {
                // 一只手举着雨伞，另一只手张开保持平衡
                var r = Rig(face: expressionFace(pose.expression) ?? .happy, armL: .out, armR: .rel(42, 40))
                r.legs = .dangle(CGFloat(t) * 0.9)
                r.tilt = CGFloat(sin(t * 2.1)) * 0.06
                return (r, false)
            }
            if pose.props.parachute > 0.2 {
                // 挂在降落伞下面：两手举起抓着伞绳，腿悬空晃
                var r = Rig(face: expressionFace(pose.expression) ?? (pose.props.parachute > 0.8 ? .happy : .wide),
                            armL: .rel(54, 56), armR: .rel(54, 56))
                r.legs = .dangle(CGFloat(t) * 0.8)
                r.tilt = CGFloat(sin(t * 1.7)) * 0.04
                return (r, false)
            }
            var r = Self.jump.rigs[pose.velocity.dy > 0 ? 1 : 2]
            r.lift = 0  // 高度交给物理
            return (r, left)
        }
        if pose.sinceLanded < 0.14 { return (Self.jump.rigs[3], false) }
        if pose.expression == .dizzy { return (Self.failed.rig(at: pose.time), false) }

        // 《创造亚当》的两个姿势：不是帧表，按进度插值摆好再保持（见下面的 flyReachRig / reclineReachRig）
        if case .intent(.flyReach)? = pose.gesture { return flyReachRig(pose) }
        if case .intent(.reclineReach)? = pose.gesture { return reclineReachRig(pose) }

        if pose.gesture == GuitarRiff.gesture { return guitarRig(pose) }

        if let g = pose.gesture, let info = Self.row(for: g) {
            return (info.0.rig(at: pose.gestureTime, loop: info.loop), info.mirrors && left)
        }

        if pose.moveSpeed > 5 { return (walkRig(pose), left) }

        switch pose.expression {
        case .happy: return (Self.review.rig(at: pose.time), false)
        case .surprised: return (Self.failed.rigs[1], false)
        case .sleeping: return (Rig(squat: 2, face: .blink), false)
        case .sleepy: return (Rig(face: .flat), false)
        default: break
        }
        if pose.crouch < 0.9 { return (Self.jump.rigs[0], false) }

        var r = Self.idle.rig(at: pose.time)
        if pose.watching && pose.look.length > 0.15 {
            // 盯着东西时，屏幕在脑袋上往那个方向滑，越靠边越扁
            let len = pose.look.length
            r.look = CGVector(dx: pose.look.dx / len, dy: pose.look.dy / len) * min(1, len * 1.4)
            if r.look.dx < -0.3, r.face == .prompt { r.face = .promptLeft }
        }
        if pose.expression == .focused { r.face = .bars }
        let tired = min(1, max(0, pose.props.tired))
        if tired > 0.35 && pose.expression == .normal {
            // 累了：微微弯腰、脑袋耷拉，大口喘气（一呼一吸跟着身体起伏）
            let breath = CGFloat(sin(pose.time * 7))
            r.squat = 2 + breath * tired
            r.headDY = -2 - tired * 2
            r.face = breath > -0.2 ? .pant : .squint
            r.headTilt = 0.04 * tired
        }
        return (r, false)
    }

    /// 坐着、被背着时的上半身：正在做的整段动作
    func upperBody(_ pose: PetPose) -> (Rig, Bool)? {
        guard let g = pose.gesture, let info = Self.row(for: g) else { return nil }
        var r = info.0.rig(at: pose.gestureTime, loop: info.loop)
        if r.laptop {
            // 笔记本按站姿的高度画，坐着 / 被背着时不抱电脑
            r.laptop = false; r.armL = .down; r.armR = .down; r.headDX = 0
        }
        return (r, info.mirrors && pose.facing < 0)
    }

    /// 坐着发呆 / 打瞌睡
    func sitIdle(_ pose: PetPose) -> Rig {
        if pose.expression == .sleeping {
            // 打瞌睡：闭眼、脑袋往下一点一点
            let nod = CGFloat(sin(pose.time * 1.3))
            return Rig(headDY: -3 + nod, face: .blink, headTilt: 0.05)
        }
        if let f = expressionFace(pose.expression) { return Rig(face: f) }
        return Self.idle.rig(at: pose.time)
    }

    func expressionFace(_ e: Expression) -> Face? {
        switch e {
        case .happy: return .happy
        case .sleeping: return .blink
        case .sleepy: return .flat
        case .dizzy: return .cross
        case .surprised: return .wide
        case .focused: return .bars
        case .normal: return nil
        }
    }
}
