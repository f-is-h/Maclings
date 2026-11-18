import CoreGraphics
import Foundation

/// Codex：蓝色云朵大脑袋 + 深色屏幕脸（青色 >_）+ 小身体（胸口白色 >-）。
/// 照着 ChatGPT 桌面版里的精灵图用矢量画：每一帧原画对应一组“骨架参数”（Rig），
/// 帧序和每帧时长照搬原版（单位毫秒）。原版没有的动作按同样的风格自己设计帧表。
/// 坐标按参考图的 192×208 画布来写（y 向下），由 P() 换算到以脚底为原点的点坐标。
struct CodexRenderer: PetRenderer {
    /// 参考画布 1 像素 = k 点
    private static let k: CGFloat = 0.38
    static let metrics = PetMetrics(bodyWidth: 143 * k, height: 169 * k, eyeHeight: 99 * k)

    var style: RenderStyle { .smooth }

    // MARK: - 颜色

    private static func rgb(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
    private static let outline = rgb(0x0c0e2b)
    private static let headTop = rgb(0x7aa3fa)
    private static let headMid = rgb(0x5f8cf6)
    private static let headBottom = rgb(0x3f66e4)
    private static let bodyTop = rgb(0x5685fb)
    private static let bodyBottom = rgb(0x3b5cde)
    private static let screenRim = rgb(0x0e102a)
    private static let screen = rgb(0x232d67)
    private static let face = rgb(0x9fe6f0)
    private static let chest = rgb(0xf2fafe)
    private static let tear = rgb(0x6fc3ff)
    /// 后脑勺的散热缝
    private static let vent = rgb(0x2f4fc4)

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let headGradient = CGGradient(colorsSpace: space, colors: [headTop, headMid, headBottom] as CFArray,
                                                 locations: [0, 0.45, 1])!
    private static let bodyGradient = CGGradient(colorsSpace: space, colors: [bodyTop, bodyBottom] as CFArray,
                                                 locations: [0, 1])!

    // MARK: - 骨架参数

    /// 屏幕上的脸。原版：prompt（>_）、blink、happy（^^）、squint（><）、cross（××）、wavy（≈≈）、bars、quotes、flat。
    /// 其余是新动作用的：talk（> 加光标块）、laugh（^^ + D）、chew（^^ + w）、angry（\ /）、question（? ?）、
    /// tears / tears2（T T，眼泪在两个位置）、wide（o o）、yawn（闭眼 + O）、bang（!）
    enum Face {
        case prompt, promptLeft, blink, happy, squint, cross, wavy, bars, quotes, flat
        case talk, laugh, chew, angry, question, tears, tears2, wide, yawn, bang
    }

    /// 手的位置。普通姿势用“相对肩膀”的偏移（x 朝外为正，y 朝上为正）
    enum Arm {
        case down, swing(CGFloat), out, up, wave(CGFloat), onHead, chin, typing
        /// 举高托着头顶的东西（背同伴、伸懒腰）
        case hold
        /// 捂肚子（笑）
        case belly
        /// 捂住脑袋两侧（捂耳朵）
        case ears
        /// 送到嘴边（吃、喝）
        case mouth
        /// 出拳：0 收回 … 1 打到最远
        case punch(CGFloat)
        /// 在头顶搓（洗澡），参数是来回的相位 -1…1。手臂藏在脑袋后面，只露出头顶上的两只手
        case scrub(CGFloat)
        /// 挡在脸前（害怕）
        case cover
        /// 乱挥（被打中、被甩），参数 -1…1
        case flail(CGFloat)

        var inFront: Bool {
            switch self {
            case .onHead, .chin, .typing, .wave, .belly, .ears, .mouth, .punch, .cover: return true
            default: return false
            }
        }
    }

    /// 腿：站着（原版的方块腿）、坐着（脚掌朝前摊开）、悬空耷拉（参数是晃动相位）
    enum Legs { case stand, sit, dangle(CGFloat) }

    struct Rig {
        /// 整体抬高（参考像素，向上为正）
        var lift: CGFloat = 0
        /// 下蹲：身体和头往下压，腿变短
        var squat: CGFloat = 0
        var headDX: CGFloat = 0
        var headDY: CGFloat = 0
        /// 屏幕在脑袋表面滑动的方向（-1...1，y 向上），转头看东西用
        var look: CGVector = .zero
        /// 跑步时屏幕往前偏
        var screenDX: CGFloat = 0
        var face: Face = .prompt
        /// L 是画面左边那只手（角色的右手）
        var armL: Arm = .down
        var armR: Arm = .down
        var legL: (dx: CGFloat, lift: CGFloat) = (0, 0)
        var legR: (dx: CGFloat, lift: CGFloat) = (0, 0)
        var laptop = false
        // 以下是 0.2.0 新加的
        /// 脑袋绕脖子转（弧度，逆时针为正），歪头用
        var headTilt: CGFloat = 0
        /// 整个身体绕脚底转（弧度），在镜像之前作用，所以朝左时会跟着翻
        var tilt: CGFloat = 0
        var legs: Legs = .stand
        /// 背过身：画后脑勺，看不到屏幕
        var back = false
        /// 背过身时屏幕从脑袋右侧露出一点（偷看）
        var peek = false
    }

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

    /// 第 1 行：往右跑（往左跑是整体镜像）
    static let run: Row = {
        var rigs: [Rig] = []
        for i in 0..<8 {
            let ph = CGFloat(i) / 8 * 2 * .pi
            var r = Rig(screenDX: 9)
            r.lift = abs(sin(ph)) * 3
            r.legL = (dx: sin(ph) * 7, lift: max(0, sin(ph)) * 9)
            r.legR = (dx: -sin(ph) * 7, lift: max(0, -sin(ph)) * 9)
            r.armL = .swing(-sin(ph))
            r.armR = .swing(sin(ph))
            rigs.append(r)
        }
        return Row(durations: timing(8, 120, 220), rigs: rigs)
    }()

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
        ]
    }

    /// 意图 → (帧表, 是否循环, 朝左时是否镜像)
    private static func row(for g: Gesture) -> (Row, loop: Bool, mirrors: Bool)? {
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

    // MARK: - 选帧

    private func pick(_ pose: PetPose) -> (Rig, mirror: Bool) {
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
                // 背着走：小碎步
                let ph = CGFloat(pose.moveTime * Double(pose.moveSpeed) / 85) * 2 * .pi / 0.98
                r.legL = (dx: sin(ph) * 4, lift: max(0, sin(ph)) * 5)
                r.legR = (dx: -sin(ph) * 4, lift: max(0, -sin(ph)) * 5)
                r.lift = abs(sin(ph)) * 1.5
                return (r, left)
            }
            return (r, false)
        default: break
        }

        if !pose.grounded {
            var r = Self.jump.rigs[pose.velocity.dy > 0 ? 1 : 2]
            r.lift = 0  // 高度交给物理
            return (r, left)
        }
        if pose.sinceLanded < 0.14 { return (Self.jump.rigs[3], false) }
        if pose.expression == .dizzy { return (Self.failed.rig(at: pose.time), false) }

        if let g = pose.gesture, let info = Self.row(for: g) {
            return (info.0.rig(at: pose.gestureTime, loop: info.loop), info.mirrors && left)
        }

        if pose.moveSpeed > 5 {
            // 走得越快，脚步越密
            return (Self.run.rig(at: pose.moveTime * Double(pose.moveSpeed) / 85), left)
        }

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
        return (r, false)
    }

    /// 坐着、被背着时的上半身：正在做的整段动作
    private func upperBody(_ pose: PetPose) -> (Rig, Bool)? {
        guard let g = pose.gesture, let info = Self.row(for: g) else { return nil }
        var r = info.0.rig(at: pose.gestureTime, loop: info.loop)
        if r.laptop {
            // 笔记本按站姿的高度画，坐着 / 被背着时不抱电脑
            r.laptop = false; r.armL = .down; r.armR = .down; r.headDX = 0
        }
        return (r, info.mirrors && pose.facing < 0)
    }

    /// 坐着发呆 / 打瞌睡
    private func sitIdle(_ pose: PetPose) -> Rig {
        if pose.expression == .sleeping {
            // 打瞌睡：闭眼、脑袋往下一点一点
            let nod = CGFloat(sin(pose.time * 1.3))
            return Rig(headDY: -3 + nod, face: .blink, headTilt: 0.05)
        }
        if let f = expressionFace(pose.expression) { return Rig(face: f) }
        return Self.idle.rig(at: pose.time)
    }

    private func expressionFace(_ e: Expression) -> Face? {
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

    // MARK: - 几何（绘制和挂载点共用）

    /// 参考画布坐标 → 绘制坐标（脚底中心为原点，y 向上）
    private func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 96) * Self.k, y: (199 - y) * Self.k) }
    private func R(_ r: CGFloat) -> CGFloat { r * Self.k }
    private func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        let a = P(x0, y1), b = P(x1, y0)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
        let c = P(x, y)
        return CGRect(x: c.x - R(r), y: c.y - R(r), width: R(r) * 2, height: R(r) * 2)
    }

    /// 整体变换：pose 的倾斜和缩放 → 镜像 → 骨架自己的倾斜（都以脚底为轴）
    private func bodyTransform(_ pose: PetPose, _ rig: Rig, mirror: Bool) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: pose.tilt)
            .scaledBy(x: pose.scaleX * (mirror ? -1 : 1), y: pose.scaleY)
            .rotated(by: rig.tilt)
    }

    /// 身体整体上移量（参考像素）
    private func up(_ rig: Rig) -> CGFloat { rig.lift - rig.squat }

    /// 脑袋的变换：平移（含看东西时的偏移）+ 绕脖子歪头。脑袋本身按 up = 0 的位置画
    private func headTransform(_ rig: Rig) -> CGAffineTransform {
        let hx = rig.headDX + rig.look.dx * 4
        let hy = up(rig) + rig.headDY + rig.look.dy * 3 - max(0, -rig.look.dy) * 6
        let pivot = P(96, 140)
        return CGAffineTransform(translationX: R(hx), y: R(hy))
            .translatedBy(x: pivot.x, y: pivot.y).rotated(by: rig.headTilt).translatedBy(x: -pivot.x, y: -pivot.y)
    }

    /// 屏幕的位置：中心、滑动偏移、压扁比例（脑袋坐标里）
    private func screenGeometry(_ rig: Rig) -> (center: CGPoint, dx: CGFloat, dy: CGFloat, sx: CGFloat, sy: CGFloat) {
        if rig.peek {
            // 偷看：屏幕挤到脑袋右边缘，被脑袋轮廓裁掉一大半
            return (P(160, 100), 57, -2, 0.4, 0.92)
        }
        let lx = rig.look.dx, ly = rig.look.dy
        return (P(103 + rig.screenDX + lx * 24, 102.5 - ly * 26), rig.screenDX + lx * 24, -ly * 26,
                1 - 0.42 * abs(lx), 1 - 0.4 * abs(ly))
    }

    /// 屏幕上的一点（参考坐标，未滑动时）→ 绘制坐标（脑袋坐标里）
    private func screenPoint(_ rig: Rig, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let g = screenGeometry(rig)
        let p = P(x + g.dx, y + g.dy)
        return CGPoint(x: g.center.x + (p.x - g.center.x) * g.sx, y: g.center.y + (p.y - g.center.y) * g.sy)
    }

    /// 手的位置（参考坐标）。side：-1 画面左，1 画面右
    private func handPoint(_ arm: Arm, side: CGFloat, up: CGFloat) -> (shoulder: CGPoint, hand: CGPoint) {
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
        case .ears: hand = CGPoint(x: 96 + side * 70, y: 100 - up)
        case .mouth: hand = CGPoint(x: 96 + side * 30, y: 126 - up)
        case .punch(let e): hand = rel(16 + 30 * e, 8)
        case .scrub(let s): hand = CGPoint(x: 96 + side * (38 + 8 * s), y: 30 - up - 3 * s)
        case .cover: hand = CGPoint(x: 96 + side * 16, y: 118 - up)
        case .flail(let s): hand = rel(26, 8 + 16 * s)
        }
        return (shoulder, hand)
    }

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
        let handPt = P(h.x, h.y).applying(body)

        let top = P(97, 31).applying(head)
        // 身体主体 = 云朵脑袋 + 小身体
        let headBox = rect(24, 30, 168, 141).applying(head)
        let torso = rect(63, 142 - u, 129, 186 - u).applying(body)
        return PetAnchors(
            headTop: top,
            face: onScreen(100, 102),
            mouth: onScreen(103, 119),
            hand: handPt,
            back: top,
            body: headBox.union(torso)
        )
    }

    // MARK: - 绘制

    /// 云朵脑袋：一个圆角矩形 + 一圈圆形鼓包。grow 用来画外轮廓。
    private func headPath(grow g: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addRoundedRect(in: rect(46, 52, 146, 141).insetBy(dx: -R(g), dy: -R(g)),
                            cornerWidth: R(26 + g), cornerHeight: R(26 + g))
        let lobes: [(CGFloat, CGFloat, CGFloat)] = [
            (72, 60, 28), (97, 50, 22), (122, 60, 28),      // 顶上：两个大鼓包夹一个小的
            (48, 92, 24), (146, 92, 24),                     // 左右两侧
            (50, 120, 19), (144, 120, 19),                   // 下巴两侧
        ]
        for (x, y, r) in lobes { path.addEllipse(in: circle(x, y, r + g)) }
        return path
    }

    func draw(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics) {
        let (rig, mirror) = pick(pose)
        // 落地压扁、蓄力、呼吸这些弹簧效果，矢量画可以直接缩放
        ctx.concatenate(bodyTransform(pose, rig, mirror: mirror))
        let o: CGFloat = 3  // 描边粗细（参考画布像素）
        let up = self.up(rig)

        // 腿
        switch rig.legs {
        case .stand: drawStandingLegs(ctx, rig, pose: pose, o: o)
        case .sit, .dangle: break  // 坐着、耷拉的腿画在身体前面
        }

        // 身后的手
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: false)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: false)

        // 身体
        let body = rect(63, 142 - up, 129, 186 - up)
        let bodyPath = CGPath(roundedRect: body, cornerWidth: R(18), cornerHeight: R(18), transform: nil)
        fillWithOutline(ctx, bodyPath, o) {
            ctx.drawLinearGradient(Self.bodyGradient, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
        }
        if rig.back {
            // 背面：没有胸口的字，只有一块小小的面板
            ctx.setStrokeColor(Self.vent)
            ctx.setLineWidth(R(3))
            ctx.stroke(rect(84, 152 - up, 108, 170 - up).insetBy(dx: R(1), dy: R(1)))
        } else {
            // 胸口的 >-
            ctx.setStrokeColor(Self.chest)
            ctx.setLineWidth(R(4))
            ctx.setLineCap(.square)
            ctx.setLineJoin(.miter)
            ctx.move(to: P(84, 154 - up)); ctx.addLine(to: P(91, 159 - up)); ctx.addLine(to: P(84, 164 - up))
            ctx.move(to: P(97, 160 - up)); ctx.addLine(to: P(108, 160 - up))
            ctx.strokePath()
        }

        switch rig.legs {
        case .stand: break
        case .sit: drawSittingLegs(ctx, up: up, o: o)
        case .dangle(let ph): drawDanglingLegs(ctx, up: up, phase: ph, o: o)
        }

        // 脑袋（看东西时也跟着往那边挪一点）
        ctx.saveGState()
        ctx.concatenate(headTransform(rig))
        ctx.setFillColor(Self.outline)
        ctx.addPath(headPath(grow: o)); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(headPath(grow: 0)); ctx.clip()
        ctx.drawLinearGradient(Self.headGradient, start: P(96, 30), end: P(96, 145), options: [])
        if rig.back {
            drawBackOfHead(ctx)
        }
        if !rig.back || rig.peek {
            // 屏幕：沿着视线方向在脑袋表面滑动，越靠边越扁；偷看时只从侧边露出一条
            let g = screenGeometry(rig)
            ctx.translateBy(x: g.center.x, y: g.center.y)
            ctx.scaleBy(x: g.sx, y: g.sy)
            ctx.translateBy(x: -g.center.x, y: -g.center.y)
            let scr = rect(60 + g.dx, 74 + g.dy, 146 + g.dx, 131 + g.dy)
            ctx.setFillColor(Self.screenRim)
            ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: -R(2), dy: -R(2)), cornerWidth: R(14), cornerHeight: R(14), transform: nil))
            ctx.fillPath()
            ctx.setFillColor(Self.screen)
            ctx.addPath(CGPath(roundedRect: scr.insetBy(dx: R(1), dy: R(1)), cornerWidth: R(11), cornerHeight: R(11), transform: nil))
            ctx.fillPath()
            drawFace(ctx, rig.face, dx: g.dx, dy: g.dy)
        }
        ctx.restoreGState()
        ctx.restoreGState()

        if rig.laptop { drawLaptop(ctx) }

        // 身前的手（抱头、托下巴、打字、捂耳朵……）
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: true)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: true)
    }

    /// 原版的方块腿：蹲下时变短
    private func drawStandingLegs(_ ctx: CGContext, _ rig: Rig, pose: PetPose, o: CGFloat) {
        for (i, x) in [CGFloat(74), 100].enumerated() {
            let leg = i == 0 ? rig.legL : rig.legR
            let dragged = pose.dragged || pose.stance == .dragged
            let swing = CGFloat(sin(pose.time * 9 + Double(i) * 2)) * (dragged ? 4 : 0)
            let top = 176 - rig.lift + rig.squat * 0.6
            let bottom = 199 - rig.lift - leg.lift + (dragged ? 5 : 0)
            let r = rect(x + leg.dx + swing, top, x + 18 + leg.dx + swing, max(bottom, top + 10))
            fillWithOutline(ctx, CGPath(roundedRect: r, cornerWidth: R(8), cornerHeight: R(8), transform: nil), o) {
                ctx.setFillColor(Self.bodyBottom); ctx.fill(r)
            }
        }
    }

    /// 坐着：两条腿朝前摊开，露出脚掌
    private func drawSittingLegs(_ ctx: CGContext, up: CGFloat, o: CGFloat) {
        for s: CGFloat in [-1, 1] {
            let hip = CGPoint(x: 96 + s * 13, y: 182 - up)
            let foot = CGPoint(x: 96 + s * 30, y: 194)
            capsule(ctx, from: hip, to: foot, width: 17, color: Self.bodyBottom, o: o)
            // 脚掌朝着镜头，是一个扁扁的椭圆
            let sole = circle(foot.x + s * 2, foot.y - 1, 9).insetBy(dx: 0, dy: R(1.5))
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: sole)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }
    }

    /// 悬空耷拉：从屁股往下垂，前后晃
    private func drawDanglingLegs(_ ctx: CGContext, up: CGFloat, phase: CGFloat, o: CGFloat) {
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            let sw = sin(phase * 3.2 + CGFloat(i) * 2.1) * 5
            let hip = CGPoint(x: 96 + s * 12, y: 180 - up)
            let foot = CGPoint(x: 96 + s * 15 + sw, y: 206 - up)
            capsule(ctx, from: hip, to: foot, width: 17, color: Self.bodyBottom, o: o)
        }
    }

    /// 后脑勺：几道散热缝
    private func drawBackOfHead(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(Self.vent)
        ctx.setLineWidth(R(4))
        ctx.setLineCap(.round)
        for y: CGFloat in [96, 106, 116] {
            ctx.move(to: P(78, y)); ctx.addLine(to: P(114, y))
        }
        ctx.strokePath()
        // 一个小小的高光，让后脑勺看起来是圆的
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.18))
        ctx.fillEllipse(in: rect(56, 52, 92, 70))
        ctx.restoreGState()
    }

    /// 带深色描边的胶囊（手臂、腿）
    private func capsule(_ ctx: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, color: CGColor, o: CGFloat) {
        let path = CGMutablePath()
        path.move(to: P(a.x, a.y))
        path.addLine(to: P(b.x, b.y))
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.addPath(path)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(width + o * 2))
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(R(width))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 手臂是一段从肩膀到手的胶囊。side：-1 画面左，1 画面右
    private func drawArm(_ ctx: CGContext, _ arm: Arm, side: CGFloat, up: CGFloat, o: CGFloat, front: Bool) {
        guard arm.inFront == front else { return }
        let (shoulder, hand) = handPoint(arm, side: side, up: up)
        if case .typing = arm {
            // 打字：只露出搭在键盘边上的小手
            let c = circle(hand.x, hand.y, 9)
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: c)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
            return
        }
        capsule(ctx, from: shoulder, to: hand, width: 19, color: Self.bodyTop, o: o)
        if case .punch(let e) = arm, e > 0.5 {
            // 出拳：拳头大一圈，后面拖两道速度线
            let c = circle(hand.x + side * 3, hand.y, 12)
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: c)
            ctx.drawPath(using: .fillStroke)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(2.5))
            ctx.setLineCap(.round)
            for dy: CGFloat in [-9, 0, 9] {
                ctx.move(to: P(hand.x - side * 22, hand.y + dy)); ctx.addLine(to: P(hand.x - side * 34, hand.y + dy))
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// 抱在身前的笔记本：深色斜着的屏幕，上面一个青色的 >
    private func drawLaptop(_ ctx: CGContext) {
        let lid = CGMutablePath()
        lid.move(to: P(116, 134)); lid.addLine(to: P(180, 134))
        lid.addLine(to: P(171, 184)); lid.addLine(to: P(106, 184)); lid.closeSubpath()
        ctx.saveGState()
        ctx.setLineJoin(.round)
        ctx.addPath(lid)
        ctx.setFillColor(Self.screen)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(6))
        ctx.drawPath(using: .fillStroke)
        ctx.setStrokeColor(Self.face)
        ctx.setLineWidth(R(5))
        ctx.setLineCap(.square)
        ctx.move(to: P(138, 152)); ctx.addLine(to: P(146, 159)); ctx.addLine(to: P(138, 166))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 屏幕上的脸，默认是 >_
    private func drawFace(_ ctx: CGContext, _ f: Face, dx: CGFloat, dy: CGFloat) {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { P(x + dx, y + dy) }
        let (lx, rx, cy): (CGFloat, CGFloat, CGFloat) = (80, 120, 102)  // 左右眼中心与高度
        let mx: CGFloat = 100  // 嘴的水平位置

        ctx.saveGState()
        ctx.setStrokeColor(Self.face)
        ctx.setFillColor(Self.face)
        ctx.setLineWidth(R(6.5))
        ctx.setLineCap(.square)
        ctx.setLineJoin(.miter)

        func chevron(_ x: CGFloat, right: Bool) {
            let s: CGFloat = right ? 1 : -1
            ctx.move(to: pt(x - 6 * s, cy - 11)); ctx.addLine(to: pt(x + 6 * s, cy)); ctx.addLine(to: pt(x - 6 * s, cy + 11))
        }
        func flat(_ x: CGFloat, _ y: CGFloat) { ctx.move(to: pt(x - 10, y)); ctx.addLine(to: pt(x + 10, y)) }
        func arc(_ x: CGFloat, up: Bool, at y: CGFloat = cy) {
            let s: CGFloat = up ? -1 : 1
            ctx.move(to: pt(x - 8, y + 2 * s)); ctx.addQuadCurve(to: pt(x + 8, y + 2 * s), control: pt(x, y - 8 * s))
        }
        func cross(_ x: CGFloat) {
            ctx.move(to: pt(x - 6, cy - 6)); ctx.addLine(to: pt(x + 6, cy + 6))
            ctx.move(to: pt(x - 6, cy + 6)); ctx.addLine(to: pt(x + 6, cy - 6))
        }
        func wavy(_ x: CGFloat) {
            for row: CGFloat in [-4, 4] {
                ctx.move(to: pt(x - 9, cy + row + 2))
                ctx.addQuadCurve(to: pt(x, cy + row), control: pt(x - 5, cy + row - 4))
                ctx.addQuadCurve(to: pt(x + 9, cy + row - 2), control: pt(x + 5, cy + row + 4))
            }
        }
        func quote(_ x: CGFloat) {
            ctx.move(to: pt(x, cy - 9)); ctx.addLine(to: pt(x, cy - 3))
            ctx.move(to: pt(x - 1, cy - 3)); ctx.addLine(to: pt(x - 5, cy + 1))
        }
        func question(_ x: CGFloat) {
            ctx.move(to: pt(x - 6, cy - 6))
            ctx.addQuadCurve(to: pt(x + 5, cy - 7), control: pt(x - 2, cy - 17))
            ctx.addQuadCurve(to: pt(x, cy + 3), control: pt(x + 8, cy - 1))
            ctx.addLine(to: pt(x, cy + 5))
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            let c = pt(x, y)
            ctx.fillEllipse(in: CGRect(x: c.x - R(r), y: c.y - R(r), width: R(r * 2), height: R(r * 2)))
        }
        func tee(_ x: CGFloat) {
            ctx.move(to: pt(x - 9, cy - 7)); ctx.addLine(to: pt(x + 9, cy - 7))
            ctx.move(to: pt(x, cy - 7)); ctx.addLine(to: pt(x, cy + 8))
        }
        func tearDrop(_ x: CGFloat, _ y: CGFloat) {
            // 水滴：上尖下圆
            let path = CGMutablePath()
            path.move(to: pt(x, y - 6))
            path.addQuadCurve(to: pt(x + 4, y + 2), control: pt(x + 4, y - 1))
            path.addQuadCurve(to: pt(x - 4, y + 2), control: pt(x, y + 7))
            path.addQuadCurve(to: pt(x, y - 6), control: pt(x - 4, y - 1))
            ctx.saveGState()
            ctx.setFillColor(Self.tear)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        switch f {
        case .prompt: chevron(lx, right: true); flat(rx, cy + 10)
        case .promptLeft: chevron(lx, right: false); flat(rx, cy + 10)
        case .blink: arc(lx, up: false); arc(rx, up: false)
        case .happy: arc(lx, up: true); arc(rx, up: true)
        case .squint: chevron(lx, right: true); chevron(rx, right: false)
        case .cross: cross(lx); cross(rx)
        case .wavy: ctx.setLineWidth(R(4.5)); ctx.setLineCap(.round); wavy(lx); wavy(rx)
        case .bars:
            ctx.move(to: pt(lx, cy - 8)); ctx.addLine(to: pt(lx, cy + 6))
            ctx.move(to: pt(rx, cy - 8)); ctx.addLine(to: pt(rx, cy + 6))
        case .quotes: ctx.setLineWidth(R(5)); quote(lx); quote(rx)
        case .flat: flat(lx, cy + 4); flat(rx, cy + 4)
        case .talk:
            // > 加一个实心光标块，像在打字输出
            chevron(lx, right: true)
            ctx.strokePath()
            ctx.fill(CGRect(x: pt(rx - 9, 0).x, y: pt(0, cy + 13).y, width: R(18), height: R(10)))
        case .laugh:
            ctx.setLineCap(.round)
            arc(lx, up: true, at: cy - 3); arc(rx, up: true, at: cy - 3)
            ctx.strokePath()
            ctx.move(to: pt(mx - 9, cy + 9)); ctx.addLine(to: pt(mx + 9, cy + 9))
            ctx.addQuadCurve(to: pt(mx - 9, cy + 9), control: pt(mx, cy + 26))
            ctx.fillPath()
        case .chew:
            ctx.setLineCap(.round)
            arc(lx, up: true, at: cy - 3); arc(rx, up: true, at: cy - 3)
            ctx.strokePath()
            ctx.setLineWidth(R(4.5))
            ctx.setLineJoin(.round)
            ctx.move(to: pt(mx - 8, cy + 11)); ctx.addLine(to: pt(mx - 4, cy + 16)); ctx.addLine(to: pt(mx, cy + 11))
            ctx.addLine(to: pt(mx + 4, cy + 16)); ctx.addLine(to: pt(mx + 8, cy + 11))
        case .angry:
            // 斜着往中间压的两道眼睛 + 一个撇下来的嘴
            ctx.move(to: pt(lx - 9, cy - 7)); ctx.addLine(to: pt(lx + 8, cy + 1))
            ctx.move(to: pt(rx + 9, cy - 7)); ctx.addLine(to: pt(rx - 8, cy + 1))
            ctx.strokePath()
            ctx.setLineWidth(R(4.5))
            ctx.setLineCap(.round)
            ctx.move(to: pt(mx - 8, cy + 17)); ctx.addQuadCurve(to: pt(mx + 8, cy + 17), control: pt(mx, cy + 9))
        case .question:
            ctx.setLineWidth(R(5))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            question(lx); question(rx)
            ctx.strokePath()
            dot(lx, cy + 12, 3); dot(rx, cy + 12, 3)
        case .tears, .tears2:
            tee(lx); tee(rx)
            ctx.strokePath()
            let y: CGFloat = f == .tears ? cy + 15 : cy + 21
            tearDrop(lx - 9, y); tearDrop(rx + 9, y + (f == .tears ? 4 : -4))
        case .wide:
            ctx.setLineWidth(R(5))
            for x in [lx, rx] {
                let c = pt(x, cy - 1)
                ctx.addEllipse(in: CGRect(x: c.x - R(7), y: c.y - R(7), width: R(14), height: R(14)))
            }
            ctx.strokePath()
            dot(lx, cy - 1, 2.5); dot(rx, cy - 1, 2.5)
        case .yawn:
            ctx.setLineCap(.round)
            arc(lx, up: false, at: cy - 4); arc(rx, up: false, at: cy - 4)
            ctx.strokePath()
            ctx.setLineWidth(R(5))
            let c = pt(mx, cy + 15)
            ctx.addEllipse(in: CGRect(x: c.x - R(6), y: c.y - R(7), width: R(12), height: R(14)))
        case .bang:
            ctx.setLineCap(.round)
            ctx.setLineWidth(R(8))
            ctx.move(to: pt(mx + 3, cy - 18)); ctx.addLine(to: pt(mx + 3, cy + 4))
            ctx.strokePath()
            dot(mx + 3, cy + 15, 4.5)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 先画加粗的深色外轮廓，再在原形状里填充
    private func fillWithOutline(_ ctx: CGContext, _ path: CGPath, _ o: CGFloat, fill: () -> Void) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(o) * 2)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.clip()
        fill()
        ctx.restoreGState()
    }
}

private func * (r: ClosedRange<Double>, k: Double) -> ClosedRange<Double> { (r.lowerBound * k)...(r.upperBound * k) }
