import CoreGraphics
import Foundation

/// 用部件拼的新姿势：站姿（被背、背人、坐、飘）和原版没有动画的通用意图。
/// 部件坐标见 ClawdParts 的说明：身体 16×12，手 4×4 在身体第 4～7 行两侧，腿 2×4 四条，眼睛 2×2 在 (2,2)、(12,2)。
extension ClawdParts {
    // MARK: 通用意图

    /// 问号（眼睛色）
    /// 捂耳朵的手：从身体侧面伸出 → 往上折 → 小手钩过头顶两角
    private static let earArms = [R(-3, 4, 3, 2), R(-4, -1, 2, 7), R(-3, -2, 4, 2),
                                  R(16, 4, 3, 2), R(18, -1, 2, 7), R(15, -2, 4, 2)]
    private static let question = ["EEE", "..E", ".EE", "...", ".E."]

    /// 背面：没有眼睛，两侧和手脚用阴影色，看起来是圆圆的后背
    private static func back(_ edit: (inout Fig) -> Void = { _ in }) -> Fig {
        fig {
            $0.eyes = .none
            $0.h = 11
            $0.arms = [R(-4, 5, 4, 4, .shade), R(16, 5, 4, 4, .shade)]
            $0.legs = Fig.legs([4, 4, 4, 4], ink: .shade)
            $0.over = [R(0, 0, 2, 11, .shade), R(14, 0, 2, 11, .shade)]
            edit(&$0)
        }
    }

    /// 偷看：身体前侧转过来 n 列（身体色），露出一只眼睛
    private static func peek(_ n: Int, eyeW: Int) -> Fig {
        back {
            $0.over = [R(0, 0, 2, 11, .shade), R(16 - n, 0, n, 11, .body), R(16 - n + 1, 3, eyeW, 2, .eye)]
            $0.arms = [R(-4, 5, 4, 4, .shade), R(16, 5, 4, 4, n >= 4 ? .body : .shade)]
        }
    }

    static let intents: [Intent: Anim] = [
        // 说话：边说边比划
        .talk: even(8, loop: true, [
            fig { _ in },
            fig { $0.arms = [R(-4, 4, 4, 4), R(16, 2, 4, 4)] },
            fig { $0.arms = [R(-4, 4, 4, 4), R(16, 1, 4, 4)]; $0.eyes = .happy },
            fig { $0.arms = [R(-4, 2, 4, 4), R(16, 4, 4, 4)] },
        ]),
        // 笑：^ ^，一抖一抖
        .laugh: even(10, loop: true, [
            fig { $0.eyes = .happy; $0.arms = [R(-4, 5, 4, 4), R(16, 5, 4, 4)] },
            fig { $0.eyes = .happy; $0.h = 11 },
            fig { $0.eyes = .happy; $0.arms = [R(-4, 3, 4, 4), R(16, 3, 4, 4)] },
            fig { $0.eyes = .happy; $0.h = 11 },
        ]),
        // 生气：举着拳头左右跺脚
        .angry: even(10, loop: true, [
            fig { $0.eyes = .angry; $0.arms = [R(-4, 2, 4, 4), R(16, 2, 4, 4)]; $0.legs = Fig.legs([2, 2, 4, 4]) },
            fig { $0.eyes = .angry; $0.arms = [R(-4, 3, 4, 4), R(16, 3, 4, 4)]; $0.h = 11 },
            fig { $0.eyes = .angry; $0.arms = [R(-4, 2, 4, 4), R(16, 2, 4, 4)]; $0.legs = Fig.legs([4, 4, 2, 2]) },
            fig { $0.eyes = .angry; $0.arms = [R(-4, 3, 4, 4), R(16, 3, 4, 4)]; $0.h = 11 },
        ]),
        // 出拳：往后收 → 往前打出去 → 停一下 → 收回
        .punch: Anim(frames: [
            (0.15, fig { $0.x = -9; $0.legs = Fig.legs([4, 4, 4, 4], dx: 1); $0.eyes = .angry
                $0.arms = [R(-4, 4, 4, 4), R(16, 5, 2, 3)] }),
            (0.1, fig { $0.x = -7; $0.legs = Fig.legs([4, 4, 4, 4], dx: -1); $0.eyes = .angry
                $0.arms = [R(-4, 4, 4, 4), R(16, 4, 8, 3)] }),
            (0.3, fig { $0.x = -7; $0.legs = Fig.legs([4, 4, 4, 4], dx: -1); $0.eyes = .angry
                $0.arms = [R(-4, 4, 4, 4), R(16, 4, 6, 3), R(22, 3, 4, 5)] }),
            (0.15, fig { _ in }),
        ], loop: false),
        // 被打中：往后一缩、> <，然后皱着眉
        .hurt: Anim(frames: [
            (0.12, fig { $0.x = -9; $0.legs = Fig.legs([4, 4, 4, 4], dx: 1); $0.h = 11; $0.eyes = .squeeze
                $0.arms = [R(-4, 1, 4, 4), R(16, 1, 4, 4)] }),
            (0.25, fig { $0.x = -9; $0.legs = Fig.legs([4, 4, 4, 4], dx: 1); $0.eyes = .squeeze
                $0.arms = [R(-4, 3, 4, 4), R(16, 3, 4, 4)] }),
            (0.3, fig { $0.eyes = .flat }),
        ], loop: false),
        // 剪刀手：前手举到脑袋旁边，^ ^，身子一歪一歪（手指由道具层按手的位置画）
        .peace: even(3, loop: true, [
            fig { $0.eyes = .happy; $0.arms = [R(-4, 4, 4, 4), R(16, 3, 2, 3), R(17, -2, 3, 5), R(17, -5, 1, 3), R(19, -5, 1, 3)]; $0.hand = (18.5, -2) },
            fig { $0.eyes = .happy; $0.x = -7; $0.h = 11; $0.arms = [R(-4, 5, 4, 4), R(16, 3, 2, 3), R(17, -2, 3, 5), R(17, -5, 1, 3), R(19, -5, 1, 3)]; $0.hand = (18.5, -2) },
        ]),
        // 戴上：前手先在身边拿（低一点），再抬到脑袋旁，最后搭到头顶上。手里的东西由道具层按手的位置画
        .putOn: Anim(frames: [
            (0.3, fig { $0.arms = [R(-4, 4, 4, 4), R(16, 6, 4, 4)] }),
            (0.4, fig { $0.arms = [R(-4, 4, 4, 4), R(16, 1, 3, 4), R(17, -2, 2, 3)]; $0.hand = (18, -2) }),
            (0.4, fig { $0.eyes = .happy; $0.arms = [R(-4, 4, 4, 4), R(16, 0, 2, 3), R(13, -3, 5, 2)]; $0.hand = (13, -3) }),
        ], loop: false),
        // 摘下：倒过来，手先搭在头顶，抬起来，再放回身边
        .takeOff: Anim(frames: [
            (0.3, fig { $0.arms = [R(-4, 4, 4, 4), R(16, 0, 2, 3), R(13, -3, 5, 2)]; $0.hand = (13, -3) }),
            (0.3, fig { $0.arms = [R(-4, 4, 4, 4), R(16, 1, 3, 4), R(17, -2, 2, 3)]; $0.hand = (18, -2) }),
            (0.3, fig { $0.arms = [R(-4, 4, 4, 4), R(16, 6, 4, 4)] }),
        ], loop: false),
        // 捂耳朵：两只手贴在脑袋两边，> <
        .coverEars: even(5, loop: true, [
            // 胳膊肘往外撑、往上折，小手钩住头顶两角（像死死按住耳朵），脑袋左右晃
            fig { $0.eyes = .squeeze; $0.x = -9; $0.arms = earArms },
            fig { $0.eyes = .squeeze; $0.x = -7; $0.h = 11; $0.arms = earArms },
        ]),
        // 吃：手把吃的送到嘴边（闭眼享受），放到胸前嚼
        .eat: Anim(frames: [
            (0.3, fig { $0.eyes = .closed; $0.arms = [R(-4, 4, 4, 4), R(16, 5, 2, 3)]
                $0.over = armOver(9, 5, 7, 3, fromRight: true); $0.hand = (9.5, 6.5) }),
            (0.15, fig { $0.arms = [R(-4, 4, 4, 4), R(16, 6, 2, 3)]
                $0.over = armOver(12, 6, 4, 3, fromRight: true); $0.hand = (12.5, 7.5) }),
            (0.15, fig { $0.eyes = .happy; $0.h = 11; $0.arms = [R(-4, 4, 4, 4), R(16, 6, 2, 3)]
                $0.over = armOver(12, 6, 4, 3, fromRight: true); $0.hand = (12.5, 7.5) }),
            (0.15, fig { $0.eyes = .happy; $0.arms = [R(-4, 4, 4, 4), R(16, 6, 2, 3)]
                $0.over = armOver(12, 6, 4, 3, fromRight: true); $0.hand = (12.5, 7.5) }),
        ], loop: true),
        // 喝：手斜着举到嘴边，闭眼咕咚咕咚
        .drink: Anim(frames: [
            (0.45, fig { $0.eyes = .closed; $0.arms = [R(-4, 4, 4, 4), R(16, 6, 2, 3)]
                $0.over = armOver(13, 6, 3, 3, fromRight: true) + armOver(10, 4, 4, 2, fromRight: true)
                $0.hand = (10.5, 5) }),
            (0.25, fig { $0.eyes = .closed; $0.h = 11; $0.arms = [R(-4, 4, 4, 4), R(16, 6, 2, 3)]
                $0.over = armOver(13, 6, 3, 3, fromRight: true) + armOver(10, 4, 4, 2, fromRight: true)
                $0.hand = (10.5, 5) }),
        ], loop: true),
        // 洗澡：两只手在身上上下搓
        .bathe: even(8, loop: true, [
            fig { $0.eyes = .happy; $0.arms = [R(-2, 4, 2, 3), R(16, 7, 2, 3)]
                $0.over = armOver(0, 4, 4, 3, fromRight: false) + armOver(12, 7, 4, 3, fromRight: true)
                $0.hand = (12.5, 8.5) },
            fig { $0.eyes = .happy; $0.arms = [R(-2, 7, 2, 3), R(16, 4, 2, 3)]
                $0.over = armOver(0, 7, 4, 3, fromRight: false) + armOver(12, 4, 4, 3, fromRight: true)
                $0.hand = (12.5, 5.5); $0.legs = Fig.legs([4, 3, 4, 4]) },
        ]),
        // 甩水：左右猛甩，手上下乱挥
        .shakeDry: even(12, loop: true, [
            fig { $0.x = -9; $0.legs = Fig.legs([4, 4, 4, 4], dx: 1); $0.eyes = .squeeze
                $0.arms = [R(-4, 2, 4, 4), R(16, 6, 4, 3)] },
            fig { $0.x = -7; $0.legs = Fig.legs([4, 4, 4, 4], dx: -1); $0.eyes = .squeeze
                $0.arms = [R(-4, 6, 4, 3), R(16, 2, 4, 4)] },
        ]),
        // 打哈欠：手举到头顶、身体拉长、张嘴
        .yawn: Anim(frames: [
            (0.15, fig { $0.eyes = .flat }),
            (0.2, fig { $0.eyes = .closed; $0.arms = [R(-4, 2, 4, 4), R(16, 2, 4, 4)] }),
            (0.9, fig { $0.eyes = .closed; $0.h = 13; $0.arms = [R(1, -4, 4, 4), R(11, -4, 4, 4)]
                $0.over = [R(6, 6, 4, 3, .shade)] }),
            (0.25, fig { $0.eyes = .flat }),
            (0.15, fig { _ in }),
        ], loop: false),
        // 伸懒腰：踮脚、手伸直举高，然后放松
        .stretch: Anim(frames: [
            (0.2, fig { _ in }),
            (0.7, fig { $0.eyes = .closed; $0.ground = 5; $0.h = 13; $0.legs = Fig.legs([5, 5, 5, 5])
                $0.arms = [R(-3, -5, 3, 9), R(16, -5, 3, 9)] }),
            (0.5, fig { $0.eyes = .happy; $0.arms = [R(-3, -4, 3, 8), R(16, -4, 3, 8)] }),
            (0.25, fig { $0.eyes = .happy; $0.arms = [R(-4, 5, 4, 4), R(16, 5, 4, 4)] }),
            (0.15, fig { _ in }),
        ], loop: false),
        // 生闷气：背过身，偶尔耸一下肩
        .sulk: Anim(frames: [
            (1.2, back()),
            (0.4, back { $0.h = 12; $0.arms = [R(-4, 4, 4, 4, .shade), R(16, 4, 4, 4, .shade)]
                $0.over = [R(0, 0, 2, 12, .shade), R(14, 0, 2, 12, .shade)] }),
        ], loop: true),
        // 偷偷回头看：背面 → 侧过来一点、一只眼睛探出来 → 赶紧转回去
        .peekBack: Anim(frames: [
            (0.35, back()),
            (0.15, peek(3, eyeW: 1)),
            (0.9, peek(5, eyeW: 2)),
            (0.15, peek(3, eyeW: 1)),
            (0.35, back()),
        ], loop: false),
        // 不解：一只眼睛眯着，挠头，头上冒问号
        .confused: even(4, loop: true, [
            fig { $0.eyesR = .flat; $0.arms = [R(-4, 4, 4, 4), R(16, 0, 3, 4), R(14, -2, 4, 2)]
                $0.over = pattern(question, 18, -9) },
            fig { $0.eyesR = .flat; $0.arms = [R(-4, 4, 4, 4), R(16, 0, 3, 4), R(15, -2, 4, 2)]
                $0.over = pattern(question, 18, -10) },
        ]),
        // 害怕：缩着、手护在胸前、眼睛瞪大、发抖
        .scared: even(12, loop: true, [
            fig { $0.eyes = .tall; $0.ground = 3; $0.legs = Fig.legs([3, 3, 3, 3])
                $0.arms = [R(-3, 1, 3, 4), R(16, 1, 3, 4)] },
            // 腿发软：中间两条腿抖得离了地
            fig { $0.eyes = .tall; $0.ground = 3; $0.x = -7; $0.legs = legs([.down(3), .up(2), .up(2), .down(3)], ground: 3, dx: -1)
                $0.arms = [R(-3, 1, 3, 4), R(16, 1, 3, 4)] },
        ]),
    ]

    /// 循环意图每次做多久（秒）
    static let loopDurations: [Intent: ClosedRange<Double>] = [
        .talk: 1.5...3, .laugh: 1.2...2.5, .angry: 1.5...3, .coverEars: 1.5...4, .peace: 1.5...3, .eat: 2...4, .drink: 1.5...3,
        .bathe: 2...5, .shakeDry: 0.8...1.5, .sulk: 3...6, .confused: 1.5...3, .scared: 1...3,
    ]

    // MARK: 站姿

    /// 按表情和眨眼挑眼睛
    static func eyes(for pose: PetPose) -> Eyes {
        switch pose.expression {
        case .sleeping: return .closed
        case .happy: return .happy
        case .sleepy: return .flat
        case .dizzy: return .squeeze
        case .surprised: return pose.eyeOpen < 0.5 ? .flat : .tall
        case .normal, .focused: return pose.eyeOpen < 0.5 ? .flat : .open
        }
    }

    /// 视线偏移（精灵坐标：镜像时 x 反过来）
    static func look(for pose: PetPose, flip: Bool) -> (Int, Int) {
        let dx = Int((min(1, max(-1, pose.look.dx * 1.2))).rounded()) * (flip ? -1 : 1)
        let dy = Int((min(1, max(-1, -pose.look.dy * 1.2))).rounded())
        return (dx, dy)
    }

    /// 坐在同伴背上被带着走：身体略矮直接坐在脚底原点上，腿耷拉到原点下面、轮流晃
    static func carried(_ pose: PetPose, flip: Bool) -> Fig {
        let swing: [[R]] = [
            [R(0, 0, 2, 3), R(4, 0, 2, 2), R(10, 0, 2, 2), R(14, 0, 2, 3)],
            [R(0, 0, 2, 3), R(4, 0, 2, 2), R(10, 0, 2, 2), R(15, 0, 2, 3)],
            [R(0, 0, 2, 3), R(4, 0, 2, 2), R(10, 0, 2, 2), R(14, 0, 2, 3)],
            [R(-1, 0, 2, 3), R(4, 0, 2, 2), R(10, 0, 2, 2), R(14, 0, 2, 3)],
        ]
        let i = Int(pose.time * 4) % swing.count
        return fig {
            $0.ground = 0
            $0.h = 11
            $0.arms = [R(-3, 6, 3, 4), R(16, 6, 3, 4)]
            $0.legs = swing[i]
            $0.eyes = eyes(for: pose)
            $0.look = look(for: pose, flip: flip)
        }
    }

    /// 背着 / 举着同伴：手沿着脑袋两边举高托住，腿着地，身体一会儿被压扁一格（吃力）
    static func carrying(_ pose: PetPose, flip: Bool) -> Fig {
        let strain = Int(pose.time * 2.5) % 2 == 0
        var legs = Fig.stdLegs
        if pose.moveSpeed > 5 {
            let step = Int(pose.moveTime * 7) % 2
            legs = Fig.legs(step == 0 ? [4, 3, 4, 3] : [3, 4, 3, 4])
        }
        let e = eyes(for: pose)
        return fig {
            $0.h = strain ? 11 : 12
            $0.arms = [R(-3, -2, 3, 9), R(16, -2, 3, 9)]
            $0.legs = legs
            $0.eyes = e == .open ? .squeeze : e
            $0.look = e == .open ? (0, 0) : look(for: pose, flip: flip)
        }
    }

    /// 盘腿坐在地上（照原版冥想的坐姿），睁着眼，会眨眼、会看东西
    static func sit(_ pose: PetPose, flip: Bool) -> Fig {
        fig {
            $0.h = 10
            $0.arms = [R(-3, 4, 3, 4), R(16, 4, 3, 4)]
            $0.legs = pattern(["BBBSBBBSSSSBBBSBBB"], -1, 0) + pattern(["BBBSSBBSSSSSSBBSSBBB"], -2, 1)
                + pattern(["BBBBSBBBBSSBBBBSBBBB"], -2, 2) + pattern(["BBB..BBB..BBB..BBB"], -1, 3)
            $0.eyes = eyes(for: pose)
            $0.look = look(for: pose, flip: flip)
        }
    }

    /// 被鼻涕泡带着飘：腿悬空轮流晃，手微微张开，左右轻轻摇
    static func floating(_ pose: PetPose, flip: Bool) -> Fig {
        let i = Int(pose.time * 3) % 4
        let sway = [0, 1, 0, -1][i]
        let legs: [[R]] = [
            [R(0, 0, 2, 5), R(4, 0, 2, 4), R(10, 0, 2, 4), R(14, 0, 2, 5)],
            [R(-1, 0, 2, 5), R(4, 0, 2, 4), R(10, 0, 2, 5), R(14, 0, 2, 4)],
            [R(0, 0, 2, 5), R(4, 0, 2, 4), R(10, 0, 2, 4), R(14, 0, 2, 5)],
            [R(0, 0, 2, 4), R(4, 0, 2, 5), R(10, 0, 2, 4), R(15, 0, 2, 5)],
        ]
        return fig {
            $0.x = -8 + sway
            $0.ground = 5
            $0.arms = [R(-4, 4, 4, 3), R(-6, 2, 3, 3), R(16, 4, 4, 3), R(19, 2, 3, 3)]
            $0.legs = legs[i]
            $0.eyes = eyes(for: pose)
            $0.look = look(for: pose, flip: flip)
        }
    }
}
