// Codex 帧表：原版的动作和新动作，以及动作时长、意图 → 帧表的对应

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 原版的帧表

    /// 一行动画：每帧时长（毫秒）和对应的骨架
    struct Row {
        let durations: [Double]
        let rigs: [Rig]

        var length: Double { durations.reduce(0, +) / 1000 }

        func rig(at t: Double, loop: Bool = true) -> Rig {
            var ms = t * 1000
            let total = durations.reduce(0, +)
            if loop { ms = ms.truncatingRemainder(dividingBy: total) }
            for (i, d) in durations.enumerated() {
                if ms < d { return rigs[i] }
                ms -= d
            }
            return rigs[rigs.count - 1]
        }
    }

    private static func timing(_ n: Int, _ each: Double, _ last: Double) -> [Double] {
        Array(repeating: each, count: n - 1) + [last]
    }

    /// 第 0 行：发呆（原版待机时每帧时长放大 6 倍）
    static let idle = Row(durations: [280, 110, 110, 140, 140, 320].map { $0 * 6 }, rigs: [
        Rig(), Rig(face: .blink), Rig(), Rig(), Rig(), Rig(face: .blink),
    ])

    /// 第 3 行：挥手
    static let wave = Row(durations: timing(4, 140, 280), rigs: [
        Rig(), Rig(armL: .wave(-1)), Rig(armL: .wave(1)), Rig(),
    ])

    /// 第 4 行：起跳（蹲、起、最高点、落地、站好）
    static let jump = Row(durations: timing(5, 140, 280), rigs: [
        Rig(squat: 7, legL: (dx: -3, lift: 0), legR: (dx: 3, lift: 0)),
        Rig(lift: 14, armL: .out, armR: .out, legL: (dx: 0, lift: 6), legR: (dx: 0, lift: 6)),
        Rig(lift: 24, armL: .up, armR: .out, legL: (dx: 2, lift: 9), legR: (dx: -2, lift: 4)),
        Rig(squat: 3),
        Rig(),
    ])

    /// 第 5 行：搞砸了（抱头 >< / ×× / ≈≈）
    static let failed = Row(durations: timing(8, 140, 240), rigs: [
        Rig(),
        Rig(face: .squint, armL: .onHead, armR: .onHead),
        Rig(face: .cross, armL: .onHead),
        Rig(face: .wavy, armL: .onHead, armR: .onHead),
        Rig(),
        Rig(face: .squint, armL: .onHead, armR: .onHead),
        Rig(face: .cross, armL: .onHead),
        Rig(face: .wavy, armL: .onHead, armR: .onHead),
    ])

    /// 第 6 行：等待 / 思考（手托下巴）
    static let think = Row(durations: timing(6, 150, 260), rigs: [
        Rig(armL: .chin), Rig(face: .bars, armL: .chin), Rig(face: .quotes, armL: .chin),
        Rig(armL: .chin), Rig(armL: .chin), Rig(face: .bars, armL: .chin),
    ])

    /// 第 7 行：抱着笔记本干活
    static let laptop: Row = {
        let faces: [Face] = [.prompt, .happy, .blink, .bars, .prompt, .happy]
        return Row(durations: timing(6, 120, 220), rigs: faces.map {
            Rig(squat: 6, headDX: -10, face: $0, armL: .typing, armR: .typing, laptop: true)
        })
    }()

    /// 第 8 行：完成了，开心（^^ 蹦一下）
    static let review = Row(durations: timing(6, 150, 280), rigs: [
        Rig(), Rig(face: .happy),
        Rig(lift: 10, face: .happy, armL: .out, armR: .out, legL: (dx: 0, lift: 4), legR: (dx: 0, lift: 4)),
        Rig(), Rig(), Rig(face: .happy),
    ])

    // MARK: - 新动作的帧表（原版没有，按原版的节奏自己设计；手上的动作都用画面右边那只手，朝左时整体镜像）

    /// 说话：> 和光标块交替，脑袋一点一点，偶尔抬手比划
    static let talk = Row(durations: timing(4, 120, 160), rigs: [
        Rig(face: .talk), Rig(headDY: 1, face: .prompt),
        Rig(face: .talk, armR: .out), Rig(headDY: 1, face: .prompt),
    ])

    /// 大笑：捂着肚子一颠一颠
    static let laugh = Row(durations: timing(6, 110, 200), rigs: [
        Rig(headDX: -2, face: .laugh, armL: .belly, armR: .belly),
        Rig(lift: 3, headDX: 2, face: .laugh, armL: .belly, armR: .belly),
        Rig(headDX: -2, face: .happy, armL: .belly, armR: .belly),
        Rig(lift: 3, headDX: 2, face: .laugh, armL: .belly, armR: .belly),
        Rig(headDX: -1, face: .laugh, armL: .belly, armR: .belly),
        Rig(face: .happy, armL: .belly, armR: .belly),
    ])

    /// 生气：举着两个拳头左右跺脚
    static let angry = Row(durations: timing(6, 120, 200), rigs: [
        Rig(squat: 2, headDX: -2, face: .angry, armL: .up, armR: .up, legL: (dx: 0, lift: 7)),
        Rig(squat: 3, face: .angry, armL: .out, armR: .out),
        Rig(squat: 2, headDX: 2, face: .angry, armL: .up, armR: .up, legR: (dx: 0, lift: 7)),
        Rig(squat: 3, face: .angry, armL: .out, armR: .out),
        Rig(squat: 2, headDX: -2, face: .angry, armL: .up, armR: .up, legL: (dx: 0, lift: 7)),
        Rig(squat: 3, face: .angry, armL: .out, armR: .out),
    ])

    /// 出拳：蓄力 → 打出去（身体前倾）→ 停一下 → 收回
    static let punch = Row(durations: timing(5, 90, 240), rigs: [
        Rig(squat: 4, headDX: -4, face: .angry, armL: .out, armR: .belly, legL: (dx: -3, lift: 0)),
        Rig(headDX: 6, face: .squint, armL: .swing(-1), armR: .punch(1), legL: (dx: -5, lift: 0), tilt: -0.08),
        Rig(headDX: 5, face: .angry, armL: .swing(-1), armR: .punch(1), legL: (dx: -5, lift: 0), tilt: -0.06),
        Rig(headDX: 2, face: .angry, armR: .punch(0.3)),
        Rig(face: .angry),
    ])

    /// 被打中：往后仰（朝向的反方向），×× → >< → 眼泪
    static let hurt = Row(durations: timing(4, 120, 300), rigs: [
        Rig(headDX: -9, face: .cross, armL: .flail(1), armR: .flail(-1), legR: (dx: 0, lift: 5), tilt: 0.14),
        Rig(headDX: -5, face: .squint, armL: .flail(-1), armR: .flail(1), tilt: 0.07),
        Rig(squat: 2, headDX: -2, face: .tears, armL: .onHead),
        Rig(squat: 1, face: .tears2, armL: .onHead),
    ])

    /// 剪刀手：一只手举到脸旁边，^^ 歪头（手指由道具层画）
    static let peace = Row(durations: timing(2, 400, 400), rigs: [
        Rig(face: .happy, armR: .rel(50, 40), tilt: -0.04),
        Rig(headDX: 1, face: .happy, armR: .rel(52, 43), tilt: -0.06),
    ])

    /// 戴上：一只手先在身边拿，举起来，按到头顶上
    static let putOn = Row(durations: [300, 400, 400], rigs: [
        Rig(armR: .out),
        Rig(armR: .up),
        Rig(face: .happy, armR: .onHead),
    ])
    /// 摘下：手先按在头顶，举起来，放回身边
    static let takeOff = Row(durations: [300, 300, 300], rigs: [
        Rig(armR: .onHead),
        Rig(armR: .up),
        Rig(armR: .out),
    ])

    /// 捂耳朵：两只手按住脑袋两侧，眯着眼微微摇头
    static let coverEars = Row(durations: timing(4, 200, 300), rigs: [
        Rig(squat: 2, headDX: -1, face: .squint, armL: .ears, armR: .ears),
        Rig(squat: 2, headDX: 1, face: .squint, armL: .ears, armR: .ears),
        Rig(squat: 2, headDX: -1, face: .flat, armL: .ears, armR: .ears),
        Rig(squat: 2, headDX: 1, face: .squint, armL: .ears, armR: .ears),
    ])

    /// 吃东西：手送到嘴边，^^ 嚼嚼
    static let eat = Row(durations: timing(4, 180, 220), rigs: [
        Rig(face: .chew, armR: .mouth), Rig(headDY: -1, face: .happy, armR: .mouth),
        Rig(face: .chew, armR: .mouth), Rig(headDY: -1, face: .happy, armR: .mouth),
    ])

    /// 喝水：仰着头闭眼喝
    static let drink = Row(durations: timing(4, 220, 300), rigs: [
        Rig(face: .blink, armR: .mouth, headTilt: 0.06),
        Rig(headDY: 1, face: .blink, armR: .mouth, headTilt: 0.12),
        Rig(headDY: 1, face: .blink, armR: .mouth, headTilt: 0.14),
        Rig(face: .happy, armR: .mouth, headTilt: 0.06),
    ])

    /// 搓澡：两只手在头顶来回搓，身子扭来扭去
    static let bathe = Row(durations: timing(6, 130, 200), rigs: [
        Rig(headDX: -2, face: .happy, armL: .scrub(-1), armR: .scrub(1)),
        Rig(lift: 2, face: .happy, armL: .scrub(0), armR: .scrub(0)),
        Rig(headDX: 2, face: .blink, armL: .scrub(1), armR: .scrub(-1)),
        Rig(lift: 2, face: .happy, armL: .scrub(0), armR: .scrub(0)),
        Rig(headDX: -2, face: .happy, armL: .scrub(-1), armR: .scrub(1)),
        Rig(face: .happy, armL: .scrub(0), armR: .scrub(0)),
    ])

    /// 甩干：脑袋和身子飞快地左右甩
    static let shakeDry = Row(durations: timing(6, 70, 120), rigs: [
        Rig(headDX: -8, face: .squint, armL: .flail(1), armR: .flail(-1), headTilt: 0.12, tilt: 0.05),
        Rig(headDX: 8, face: .squint, armL: .flail(-1), armR: .flail(1), headTilt: -0.12, tilt: -0.05),
        Rig(headDX: -8, face: .squint, armL: .flail(1), armR: .flail(-1), headTilt: 0.12, tilt: 0.05),
        Rig(headDX: 8, face: .squint, armL: .flail(-1), armR: .flail(1), headTilt: -0.12, tilt: -0.05),
        Rig(headDX: -4, face: .squint, armL: .out, armR: .out, headTilt: 0.06),
        Rig(face: .happy),
    ])

    /// 打哈欠：手往上伸，闭眼张大嘴，最后眨巴眼
    static let yawn = Row(durations: timing(5, 200, 500), rigs: [
        Rig(face: .flat),
        Rig(lift: 2, headDY: 2, face: .yawn, armL: .up, armR: .up, headTilt: 0.05),
        Rig(lift: 3, headDY: 3, face: .yawn, armL: .up, armR: .up, headTilt: 0.06),
        Rig(headDY: 1, face: .blink, armL: .out, armR: .out),
        Rig(face: .flat),
    ])

    /// 伸懒腰：蹲一下 → 双手举过头顶踮脚 → 放下
    static let stretch = Row(durations: timing(5, 200, 400), rigs: [
        Rig(squat: 3, face: .flat),
        Rig(lift: 4, face: .squint, armL: .hold, armR: .hold, legL: (dx: 0, lift: 0), legR: (dx: 0, lift: 0)),
        Rig(lift: 5, face: .happy, armL: .hold, armR: .hold),
        Rig(squat: 1, face: .happy, armL: .out, armR: .out),
        Rig(),
    ])

    /// 生闷气：背过身，肩膀一耸一耸
    static let sulk = Row(durations: timing(3, 400, 600), rigs: [
        Rig(squat: 1, back: true), Rig(squat: 2, headDY: -1, back: true), Rig(squat: 1, back: true),
    ])

    /// 偷偷回头看：背着身 → 屏幕从脑袋侧边探出来 → 停一会儿 → 缩回去
    static let peekBack = Row(durations: timing(4, 300, 500), rigs: [
        Rig(squat: 1, back: true),
        Rig(squat: 1, face: .prompt, back: true, peek: true),
        Rig(squat: 1, face: .bars, back: true, peek: true),
        Rig(squat: 1, back: true),
    ])

    /// 不解：歪头 ? ?，挠脑袋
    static let confused = Row(durations: timing(4, 200, 400), rigs: [
        Rig(headDX: 2, face: .question, armL: .onHead, headTilt: 0.16),
        Rig(headDX: 3, face: .question, armL: .onHead, headTilt: 0.2),
        Rig(headDX: 2, face: .question, armL: .onHead, headTilt: 0.16),
        Rig(headDX: 3, face: .question, armL: .onHead, headTilt: 0.2),
    ])

    /// 害怕：缩着身子，手挡在脸前发抖
    static let scared = Row(durations: timing(4, 60, 60), rigs: [
        Rig(squat: 5, headDX: -1.5, face: .wide, armL: .cover, armR: .cover, legL: (dx: 2, lift: 0), legR: (dx: -2, lift: 0)),
        Rig(squat: 5, headDX: 1.5, face: .wide, armL: .cover, armR: .cover, legL: (dx: 2, lift: 0), legR: (dx: -2, lift: 0)),
        Rig(squat: 4, headDX: -1, face: .wavy, armL: .cover, armR: .cover, legL: (dx: 2, lift: 0), legR: (dx: -2, lift: 0)),
        Rig(squat: 5, headDX: 1.5, face: .wide, armL: .cover, armR: .cover, legL: (dx: 2, lift: 0), legR: (dx: -2, lift: 0)),
    ])

    /// 灵光一闪：托腮想 → 蹦起来举手，屏幕上一个 ! → 开心 → 回到待机
    static let idea = Row(durations: timing(6, 180, 300), rigs: [
        Rig(armL: .chin), Rig(face: .bars, armL: .chin),
        Rig(lift: 8, face: .bang, armR: .wave(1), legL: (dx: 0, lift: 3), legR: (dx: 0, lift: 3)),
        Rig(face: .bang, armR: .wave(1)),
        Rig(face: .happy),
        Rig(),
    ])

    /// 左看看右看看：屏幕在脑袋上滑向两边
    static let lookAround = Row(durations: timing(5, 400, 500), rigs: [
        Rig(look: CGVector(dx: -1, dy: 0), face: .promptLeft),
        Rig(look: CGVector(dx: -0.7, dy: 0.4), face: .promptLeft),
        Rig(look: CGVector(dx: 1, dy: 0)),
        Rig(look: CGVector(dx: 0.7, dy: 0.3), face: .bars),
        Rig(),
    ])

    /// 难过：耷拉着脑袋 T T，眼泪往下掉
    static let sad = Row(durations: timing(4, 300, 500), rigs: [
        Rig(squat: 2, headDY: -5, face: .tears, headTilt: 0.04),
        Rig(squat: 2, headDY: -5, face: .tears2, headTilt: 0.04),
        Rig(squat: 3, headDY: -6, face: .tears, headTilt: 0.05),
        Rig(squat: 2, headDY: -5, face: .tears2, headTilt: 0.04),
    ])

    /// 原版不是待机的动作会连播三遍
    private static func thrice(_ r: Row) -> ClosedRange<Double> { (r.length * 3)...(r.length * 3) }
    private static func once(_ r: Row) -> ClosedRange<Double> { r.length...r.length }

    var fallGears: [FallGear] { [.parachute, .umbrella, .flap] }

    var limbColor: CGColor { Self.bodyTop }

    var gestures: [Gesture: ClosedRange<Double>] {
        [
            .intent(.wave): Self.thrice(Self.wave),
            .intent(.cheer): Self.once(Self.jump),
            .intent(.facepalm): Self.thrice(Self.failed),
            .intent(.think): 4...7,
            .special("laptop"): 6...14,
            .intent(.excited): Self.thrice(Self.review),
            // 新动作
            .intent(.talk): 1.5...3,
            .intent(.laugh): Self.thrice(Self.laugh),
            .intent(.angry): 1.5...3,
            .intent(.punch): Self.once(Self.punch),
            .intent(.hurt): Self.once(Self.hurt),
            .intent(.coverEars): 2...4,
            .intent(.peace): 1.5...3,
            .intent(.putOn): Self.once(Self.putOn),
            .intent(.takeOff): Self.once(Self.takeOff),
            .intent(.eat): 2...4,
            .intent(.drink): 2...3.5,
            .intent(.bathe): 3...5,
            .intent(.shakeDry): Self.once(Self.shakeDry) * 2,
            .intent(.yawn): Self.once(Self.yawn),
            .intent(.stretch): Self.once(Self.stretch),
            .intent(.sulk): 3...6,
            .intent(.peekBack): Self.once(Self.peekBack),
            .intent(.confused): 2...3,
            .intent(.scared): 1.5...3,
            .intent(.idea): Self.once(Self.idea),
            .intent(.lookAround): Self.once(Self.lookAround),
            .intent(.sad): 3...5,
            // 《创造亚当》：摆好就一直保持（双宠场景里保持多久由会话决定）
            .intent(.reclineReach): 5...5,
            .intent(.flyReach): 5...5,
            // 弹电吉他：节拍和段落见 GuitarRiff
            GuitarRiff.gesture: GuitarRiff.durations,
        ]
    }

    /// 意图 → (帧表, 是否循环, 朝左时是否镜像)
    static func row(for g: Gesture) -> (Row, loop: Bool, mirrors: Bool)? {
        switch g {
        // 原版：照旧不镜像
        case .intent(.wave): return (wave, true, false)
        case .intent(.cheer): return (jump, false, false)
        case .intent(.facepalm): return (failed, true, false)
        case .intent(.think): return (think, true, false)
        case .special("laptop"): return (laptop, true, false)
        case .intent(.excited): return (review, true, false)
        // 新动作
        case .intent(.talk): return (talk, true, true)
        case .intent(.laugh): return (laugh, true, false)
        case .intent(.angry): return (angry, true, false)
        case .intent(.punch): return (punch, false, true)
        case .intent(.hurt): return (hurt, false, true)
        case .intent(.coverEars): return (coverEars, true, false)
        case .intent(.peace): return (peace, true, true)
        case .intent(.putOn): return (putOn, false, true)
        case .intent(.takeOff): return (takeOff, false, true)
        case .intent(.eat): return (eat, true, true)
        case .intent(.drink): return (drink, true, true)
        case .intent(.bathe): return (bathe, true, false)
        case .intent(.shakeDry): return (shakeDry, true, false)
        case .intent(.yawn): return (yawn, false, false)
        case .intent(.stretch): return (stretch, false, false)
        case .intent(.sulk): return (sulk, true, false)
        case .intent(.peekBack): return (peekBack, false, true)
        case .intent(.confused): return (confused, true, true)
        case .intent(.scared): return (scared, true, false)
        case .intent(.idea): return (idea, false, true)
        case .intent(.lookAround): return (lookAround, false, false)
        case .intent(.sad): return (sad, true, false)
        default: return nil
        }
    }
}

private func * (r: ClosedRange<Double>, k: Double) -> ClosedRange<Double> { (r.lowerBound * k)...(r.upperBound * k) }
