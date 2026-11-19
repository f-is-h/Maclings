import CoreGraphics

/// Clawd 的腿部件和用腿做文章的新动作。
///
/// 四条腿从左到右（朝右时最右边那条在最前面）。腿都挂在身体底边下面，长度按格子数：
/// 站着是 4 格；身体离地高度 `Fig.ground` 要和"着地的腿"一样长，腿短了就是抬起来，长了就是踮脚（ground 跟着加）。
/// 新姿势只用这里的 `Leg` 描述每条腿在干什么，不要再直接写腿的矩形。
extension ClawdParts {
    enum Leg {
        /// 着地，len 格长（默认 4）
        case down(Int = 4)
        /// 抬起来：缩成 len 格（离地 ground - len 格）
        case up(Int = 2)
        /// 往前踢：短短一截 + 脚尖往前伸 reach 格
        case kickFront(Int = 2)
        /// 往后蹬：短短一截 + 脚尖往后伸
        case kickBack(Int = 2)

        func rects(x: Int, ground: Int, ink: Ink) -> [R] {
            switch self {
            case .down(let l): return [R(x, 0, 2, l, ink)]
            case .up(let l): return [R(x, 0, 2, max(1, min(l, ground - 1)), ink)]
            case .kickFront(let r): return [R(x, 0, 2, 2, ink), R(x + 2, 1, r, 1, ink)]
            case .kickBack(let r): return [R(x, 0, 2, 2, ink), R(x - r, 1, r, 1, ink)]
            }
        }
    }

    /// 四条腿各自的动作 → 矩形
    static func legs(_ m: [Leg], ground: Int = 4, dx: Int = 0, ink: Ink = .body) -> [R] {
        zip(Fig.stdLegs, m).flatMap { $1.rects(x: $0.x + dx, ground: ground, ink: ink) }
    }

    /// 用腿做文章的 Clawd 特写（原版没有的，全部用部件拼）
    static let legSpecials: [String: Anim] = {
        let L = { (m: [Leg]) in legs(m) }
        // 不耐烦地点脚：前脚一下一下点地，眼睛半眯，手叉着
        let tapArms = [R(-3, 6, 3, 3), R(16, 6, 3, 3)]
        let tap = Anim(frames: [
            (0.22, fig { $0.eyes = .flat; $0.arms = tapArms; $0.legs = L([.down(), .down(), .down(), .up(2)]) }),
            (0.22, fig { $0.eyes = .flat; $0.arms = tapArms }),
            (0.22, fig { $0.eyes = .flat; $0.arms = tapArms; $0.legs = L([.down(), .down(), .down(), .up(2)]) }),
            (0.22, fig { $0.eyes = .flat; $0.arms = tapArms }),
            (0.5, fig { $0.eyes = .flat; $0.look = (1, 0); $0.arms = tapArms }),
        ], loop: true)
        // 踢一脚：往后蓄力 → 往前踢出去 → 停一下 → 放下来
        let kick = Anim(frames: [
            (0.2, fig { $0.x = -9; $0.legs = legs([.down(), .down(), .down(), .kickBack(2)], dx: 1)
                $0.arms = [R(-4, 3, 4, 4), R(16, 5, 4, 4)] }),
            (0.12, fig { $0.x = -7; $0.eyes = .squeeze; $0.legs = legs([.down(), .down(), .down(), .kickFront(4)], dx: -1)
                $0.arms = [R(-4, 5, 4, 4), R(16, 3, 4, 4)] }),
            (0.35, fig { $0.x = -7; $0.eyes = .happy; $0.legs = legs([.down(), .down(), .down(), .kickFront(4)], dx: -1)
                $0.arms = [R(-4, 5, 4, 4), R(16, 3, 4, 4)] }),
            (0.15, fig { $0.legs = L([.down(), .down(), .down(), .up(3)]) }),
            (0.2, fig { $0.eyes = .happy }),
        ], loop: false)
        // 原地踏步：对角两条腿一组轮流抬起，身子一颠一颠
        let march = even(7, loop: true, [
            fig { $0.eyes = .happy; $0.legs = L([.up(2), .down(), .up(2), .down()]); $0.arms = [R(-4, 3, 4, 4), R(16, 5, 4, 4)] },
            fig { $0.eyes = .happy; $0.h = 11 },
            fig { $0.eyes = .happy; $0.legs = L([.down(), .up(2), .down(), .up(2)]); $0.arms = [R(-4, 5, 4, 4), R(16, 3, 4, 4)] },
            fig { $0.eyes = .happy; $0.h = 11 },
        ])
        // 踮脚张望：四条腿伸长一格，左右看；中间落回去歇一下
        let tip = { (look: Int) in fig { $0.ground = 5; $0.legs = L([.down(5), .down(5), .down(5), .down(5)]); $0.look = (look, -1)
            $0.arms = [R(-4, 2, 4, 4), R(16, 2, 4, 4)] } }
        let tiptoe = Anim(frames: [
            (0.15, fig { _ in }),
            (0.6, tip(-1)), (0.6, tip(1)), (0.3, tip(0)),
            (0.2, fig { $0.eyes = .flat }),
        ], loop: false)
        // 四脚乱蹬：后腿交替往后刨，像在蓄力起跑
        let paw = even(10, loop: true, [
            fig { $0.eyes = .angry; $0.legs = L([.kickBack(2), .down(), .down(), .down()]); $0.arms = [R(-4, 5, 4, 4), R(16, 5, 4, 4)] },
            fig { $0.eyes = .angry },
            fig { $0.eyes = .angry; $0.legs = L([.down(), .kickBack(2), .down(), .down()]); $0.arms = [R(-4, 5, 4, 4), R(16, 5, 4, 4)] },
            fig { $0.eyes = .angry },
        ])
        return ["tapFoot": tap, "kick": kick, "march": march, "tiptoe": tiptoe, "paw": paw]
    }()

    static let legSpecialDurations: [String: ClosedRange<Double>] = ["tapFoot": 2.5...5, "march": 2...4, "paw": 1.5...2.5]
}
