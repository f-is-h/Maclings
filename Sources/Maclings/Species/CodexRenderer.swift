import CoreGraphics
import Foundation

/// Codex：蓝色云朵大脑袋 + 深色屏幕脸（青色 >_）+ 小身体（胸口白色 >-）。
/// 照着 ChatGPT 桌面版里的精灵图用矢量画：每一帧原画对应一组“骨架参数”（Rig），
/// 帧序和每帧时长照搬原版（单位毫秒）。原版没有的动作按同样的风格自己设计帧表。
/// 坐标按参考图的 192×208 画布来写（y 向下），由 P() 换算到以脚底为原点的点坐标。
struct CodexRenderer: PetRenderer {
    /// 参考画布 1 像素 = k 点
    private static let k: CGFloat = 0.38
    static let metrics = PetMetrics(bodyWidth: 143 * k, height: 169 * k, eyeHeight: 99 * k,
                                    climbStride: 16, climbGrip: 66, footReach: 22 * k,
                                    // 一步：脚相对胯前后各 12 参考像素，着地时从前退到后正好 24 像素
                                    gaitStep: 2 * gaitReach * k,
                                    // 门边探头（peekSideRig）完全探出来时，屋里那颗脑袋的下沿、上沿
                                    // （按 MACLINGS_SNAPSHOT_SET=peek 的样张量的，约数）
                                    peekHeadBottom: 17, peekHeadTop: 63)
    /// 走路时脚相对胯最远伸出多少（参考像素，按走路速度；跑起来跟着步长变大）
    private static let gaitReach: CGFloat = 12

    var style: RenderStyle { .smooth }
    /// 真实应用里的 Codex 是像素画：身体和身上的道具画到低分辨率再放大（PixelArt）
    var pixelated: Bool { true }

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
    /// 侧身时远处那条腿（在身后，暗一点）
    private static let farLimb = rgb(0x2f49b0)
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
    /// tears / tears2（T T，眼泪在两个位置）、wide（o o）、yawn（闭眼 + O）、bang（!）、pant（累得 >< 张嘴喘气）
    enum Face {
        case prompt, promptLeft, blink, happy, squint, cross, wavy, bars, quotes, flat
        case talk, laugh, chew, angry, question, tears, tears2, wide, yawn, bang, pant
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
        /// 0.3.0：相对肩膀的任意偏移（x 朝外为正，y 朝上为正），爬墙、举手拉伞绳用
        case rel(CGFloat, CGFloat)
        /// 0.3.0：参考画布里的绝对位置（不随 up 移动）。抓天花板、扒窗口边这种手要钉在地形上的场合，
        /// 由 pick 按最终坐标反算出来
        case abs(CGFloat, CGFloat)
        /// 0.3.0：手臂画圈乱挥（站不稳），参数是相位（弧度）
        case windmill(CGFloat)
        /// 弹电吉他：参考画布里的绝对位置，手臂画在身前（按琴颈、扫弦的手都盖在琴上）
        case front(CGFloat, CGFloat)

        var inFront: Bool {
            switch self {
            case .onHead, .chin, .typing, .wave, .belly, .ears, .mouth, .punch, .cover, .front: return true
            default: return false
            }
        }
    }

    /// 腿：站着（原版的方块腿）、坐着（脚掌朝前摊开）、悬空耷拉（参数是晃动相位）、
    /// 0.3.0 的 feet：从屁股连到两个指定的脚（参考画布绝对坐标，画面左、右），front 决定画在身体前面还是后面
    /// stride：走路的两只脚，dx 是脚底相对胯往前多远、dy 是脚底离地多高（参考像素，朝右为前）
    /// chain（1.0.0《创造亚当》v4）：两条腿各是一串点（参考画布坐标，从胯开始），一段一段连起来，不受平时腿长的限制；
    /// far 画在身体后面，near 画在身体前面
    enum Legs { case stand, sit, dangle(CGFloat), feet(CGPoint, CGPoint, front: Bool), stride(CGVector, CGVector)
        case chain(far: [CGPoint], near: [CGPoint]) }

    struct Rig {
        /// 整体抬高（参考像素，向上为正）
        var lift: CGFloat = 0
        /// .feet 腿的侧身程度（0 正面：两个胯分开；1 侧面：同一个胯、膝盖往背离墙的一侧弯，远处那条腿在身后）
        var legSide: CGFloat = 0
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
        // 以下是 0.3.0 新加的
        /// 地形站姿的整体变换（爬墙转 90°、倒挂摆动、趴着探身），作用在最外层（镜像和 pose.tilt 之后），单位点
        var pre: CGAffineTransform = .identity
        /// 手臂画在身后，但手掌另外画在脑袋前面（倒挂时抓天花板的手要盖住头顶）
        var gripFront = false
        /// 骨架右手整条手臂画在脑袋前面（抱着窗口边爬：手臂环过边沿）
        var armRFront = false
        // 以下是 1.0.0 新加的（《创造亚当》）
        /// 骨架右手的手腕软软地垂着：手掌（拳头）的圆心不在手臂末端，而是往这个方向耷拉下去（参考像素，骨架坐标，y 向下）
        var wristR: CGVector?
        /// 骨架右手攥成拳头、伸出一根食指：从拳头圆心往这个方向伸（参考像素，骨架坐标）。
        /// 有它时挂载点 hand 是食指尖的外沿
        var fingerR: CGVector?
        /// 骨架右手的肩膀挪到别处（参考画布坐标）。《创造亚当》v4 的亚当：手臂从脑袋后面几乎水平地伸出去
        var shoulderR: CGPoint?
        /// 半躺时身子靠着的坡面（点，脚底原点，最终坐标），原样交给挂载点 seat
        var seat: [CGPoint]?
        /// 躯干往下（往胯那边）拉长多少（参考像素）。《创造亚当》v6 的上帝：横过来飞时身子拉成原画那种长条
        var torsoStretch: CGFloat = 0
        /// 抱在身前的电吉他（弹吉他，见 guitarRig）
        var guitar: GuitarHold?
    }

    /// 电吉他抱在哪：琴身中心（参考画布坐标，已经算上身体的起伏）和琴颈的方向（弧度，参考画布 y 向下，负的是往右上）
    struct GuitarHold {
        var center: CGPoint
        var angle: CGFloat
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

    // MARK: - 选帧

    /// 选骨架，再按手里拿的东西调整手臂：扇子举到脸旁边来回扇，天线举过头顶
    private func pick(_ pose: PetPose) -> (Rig, mirror: Bool) {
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

    // MARK: - 0.3.0 地形站姿（原点约定见 Stance 的注释）

    /// 小幅发抖（点），累了时用
    private func jitter(_ t: Double, _ amount: CGFloat, salt: Double = 0) -> CGFloat {
        CGFloat(sin(t * 47 + salt) + sin(t * 31 + salt * 1.7)) * 0.5 * amount
    }

    /// 最终坐标（点，脚底原点）→ 骨架里的绝对手位。用在要钉在地形上的手（抓天花板、扒窗口边）
    private func pin(_ p: CGPoint, _ pose: PetPose, _ rig: Rig, mirror: Bool) -> Arm {
        let q = refPoint(p, pose, rig, mirror: mirror)
        return .abs(q.x, q.y)
    }

    /// 最终坐标（点，脚底原点）→ 参考画布坐标。脚钉在墙上 / 边上时用（.feet 的参数）
    private func refPoint(_ p: CGPoint, _ pose: PetPose, _ rig: Rig, mirror: Bool) -> CGPoint {
        let q = p.applying(bodyTransform(pose, rig, mirror: mirror).inverted())
        return CGPoint(x: q.x / Self.k + 96, y: 199 - q.y / Self.k)
    }

    /// 按朝右写好的整体变换，朝左时左右翻过来（pre 在镜像之后作用，所以要两边各乘一次镜像）
    private func facingPre(_ t: CGAffineTransform, _ f: CGFloat) -> CGAffineTransform {
        let s = CGAffineTransform(scaleX: f, y: 1)
        return s.concatenating(t).concatenating(s)
    }

    private func smooth(_ x: CGFloat) -> CGFloat {
        let u = min(1, max(0, x))
        return u * u * (3 - 2 * u)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ u: CGFloat) -> CGFloat { a + (b - a) * u }
    private func lerp(_ a: CGPoint, _ b: CGPoint, _ u: CGFloat) -> CGPoint { CGPoint(x: lerp(a.x, b.x, u), y: lerp(a.y, b.y, u)) }

    /// 攀岩时身体（躯干、腿、肩膀）往墙那边挪多少（参考像素）：侧面看身子贴着墙，大脑袋留在原地
    private static let climbShift: CGFloat = 22

    /// 攀岩的手脚和身体（朝右写，点坐标，脚底原点，墙在 x = bodyWidth / 2）。
    /// hands.near 是靠观众这只（骨架右手 armR，也就是 anchors 的 hand），feet 是骨架左右两条腿
    private struct ClimbLimbs {
        var near: CGPoint
        var far: CGPoint
        var footL: CGPoint
        var footR: CGPoint
        var lift: CGFloat = 0
        var headDY: CGFloat = 0
        var look = CGVector(dx: 0.75, dy: 0.2)
        var face: Face = .prompt
    }

    /// 攀岩两只脚相对脚底原点的高度：q 是这一下身子拉上去了几成（0…1）
    private func climbFeet(q: CGFloat, down: Bool, fBot: CGFloat) -> (planted: CGFloat, free: CGFloat) {
        let d: CGFloat = down ? -1 : 1
        let stride = Self.metrics.climbStride
        // 往上爬：撑着的脚从差不多胯的高度（+8，腿几乎横着蹬墙）退到身子下面（-8）；往下爬倒过来。
        // 落脚点整体放高一点，腿才不会一直斜向下
        let base = fBot + (down ? -8 : 8)
        return (base - d * stride * q, base - d * stride + d * stride * q)
    }

    private func climbLimbs(_ pose: PetPose) -> ClimbLimbs {
        let m = Self.metrics
        let t = pose.time
        let tired = min(1, max(0, pose.props.tired))
        let handX = m.bodyWidth / 2 - 4.8   // 手掌半径 + 描边 ≈ 4.8 点
        let footX = m.bodyWidth / 2 - 4.5
        let stride: CGFloat = 16             // 一步够多高（点）
        let hTop: CGFloat = 71, fBot: CGFloat = 4.4
        let ph = pose.climbPhase
        let down = pose.climbDir < 0
        // 两只手抓在行为层给的岩点高度上：偶数下动近处的手，奇数下动远处的手（停着时 step 已经加过 1，倒过来算）
        let movingIsNear = ph >= 0 ? pose.climbStep % 2 == 0 : pose.climbStep % 2 != 0
        if ph >= 0 {
            var l = ClimbLimbs(near: .zero, far: .zero, footL: .zero, footR: .zero)
            // 伸手：手离开墙一点、画一道弧够到下一个岩点；拉身子：两手抓着岩点不动
            let out = ph < 0.5 ? 4 * sin(.pi * ph / 0.5) : 0
            let moving = CGPoint(x: handX - out, y: pose.climbHandY)
            let other = CGPoint(x: handX, y: pose.climbOtherHandY)
            l.near = movingIsNear ? moving : other
            l.far = movingIsNear ? other : moving
            // 脚（直腿，只绕胯转）：脚踩的点钉在墙上，身子动的时候只改腿的角度。
            // 每一下有一只"撑着"的脚：拉身子时它在屏幕上不动（相对身子退 stride）；
            // 另一只"换步"的脚同时往前迈一级，正好接上下一下当撑着的脚。伸手时身子不动，两只脚也都不动。
            // 腿够不着的目标只决定方向，所以脚可以给到身子下面挺远，腿长不变
            let q = ph < 0.5 ? 0 : smooth((ph - 0.5) / 0.5)
            let feet = climbFeet(q: q, down: down, fBot: fBot)
            l.footL = CGPoint(x: footX, y: movingIsNear ? feet.planted : feet.free)
            l.footR = CGPoint(x: footX - (ph < 0.5 ? 0 : 3 * sin(.pi * q)), y: movingIsNear ? feet.free : feet.planted)
            l.lift = 0
            // 脑袋比身子晚一点跟上（往上爬时稍微落后在下面，往下爬时落后在上面）
            l.headDY = (down ? 1 : -1) * 1.5 * sin(.pi * q)
            if down {
                l.look = CGVector(dx: 0.6, dy: -0.6)   // 往下爬：盯着脚下，小心翼翼
                l.face = sin(t * 1.7) > 0.93 ? .blink : .wide
            } else {
                l.look = CGVector(dx: 0.75, dy: ph < 0.5 ? 0.45 : 0.25)   // 伸手时抬头看着要抓的岩点
                l.face = tired > 0.4 ? .pant : (ph >= 0.5 ? .squint : .prompt)   // 拉身子时使劲眯眼
            }
            return l
        }
        // 扒着墙不动：两手一高一低扒住，脚一高一低蹬着，轻轻呼吸；隔一会儿回头看看观众
        // 两只手抓在岩点上（一高一低）
        let hi = CGPoint(x: handX, y: pose.climbHandY), lo = CGPoint(x: handX, y: pose.climbOtherHandY)
        let feet = climbFeet(q: 1, down: down, fBot: fBot)
        var l = ClimbLimbs(near: movingIsNear ? hi : lo, far: movingIsNear ? lo : hi,
                           footL: CGPoint(x: footX, y: movingIsNear ? feet.planted : feet.free),
                           footR: CGPoint(x: footX, y: movingIsNear ? feet.free : feet.planted))
        l.lift = CGFloat(sin(t * 2)) * 0.8
        l.face = Self.idle.rig(at: t).face
        let cyc = t.truncatingRemainder(dividingBy: 7)
        let back = smooth(CGFloat((cyc - 4.2) / 0.35)) * (1 - smooth(CGFloat((cyc - 5.8) / 0.35)))
        if back > 0 {
            l.look = CGVector(dx: 0.75 - 0.95 * back, dy: 0.2 - 0.25 * back)
            if back > 0.6 { l.face = .happy }
        }
        if tired > 0.35 {
            // 累了：挂在墙上大口喘气，身子一沉一沉
            let breath = CGFloat(sin(t * 6))
            l.lift = -2 + breath * 1.5 * tired
            l.headDY = -2
            l.face = breath > -0.3 ? .pant : .squint
            l.look = CGVector(dx: 0.6, dy: -0.1)
        }
        return l
    }

    /// 抱着窗口边往上爬（像爬树）：靠观众的手臂环过边沿、手搭在墙线另一边，另一只手在边后面只露一点；
    /// 短腿夹着边。往上爬是一拱一拱的：先把手往上挪，再收腿把身子蹭上去
    private func hugLimbs(_ pose: PetPose) -> ClimbLimbs {
        let m = Self.metrics
        let t = pose.time
        let tired = min(1, max(0, pose.props.tired))
        let wall = m.bodyWidth / 2
        let nearX = wall + 3.5, farX = wall - 3, footX = wall - 2.5
        // 一下爬多高和行为层一致，拉身子时手才不会在边上打滑
        let stride = m.climbStride
        let hLow: CGFloat = 26, fLow: CGFloat = 4.4
        if pose.climbPhase >= 0 {
            let down = pose.climbDir < 0
            // 进度由行为层给：前一半伸手、后一半蹭上去；往下爬倒着放
            let u = down ? 1 - pose.climbPhase : pose.climbPhase
            var l = ClimbLimbs(near: .zero, far: .zero, footL: .zero, footR: .zero)
            if u < 0.5 {
                // 伸：腿夹住，手往上挪，身子拉长
                let a = smooth(u / 0.5)
                let hy = hLow + stride * a
                l.near = CGPoint(x: nearX, y: hy); l.far = CGPoint(x: farX, y: hy + 14)
                l.footL = CGPoint(x: footX, y: fLow + stride * (1 - u / 0.5) * 0.6)
                l.footR = CGPoint(x: footX - 1.5, y: fLow + 4 + stride * (1 - u / 0.5) * 0.6)
                l.lift = 3 * sin(.pi * a)
                l.face = tired > 0.4 ? .pant : .happy
            } else {
                // 拱：手抱住，收腿把身子蹭上去（身子缩一下）
                let b = smooth((u - 0.5) / 0.5)
                let hy = hLow + stride * (1 - b)
                l.near = CGPoint(x: nearX, y: hy); l.far = CGPoint(x: farX, y: hy + 14)
                l.footL = CGPoint(x: footX - 3 * sin(.pi * b), y: fLow + stride * 0.6 * b)
                l.footR = CGPoint(x: footX - 1.5 - 3 * sin(.pi * b), y: fLow + 4 + stride * 0.6 * b)
                l.lift = -3 * sin(.pi * b)
                l.face = tired > 0.4 ? .pant : .squint
            }
            l.look = down ? CGVector(dx: 0.6, dy: -0.5) : CGVector(dx: 0.7, dy: 0.25)
            if down { l.face = .wide }
            return l
        }
        // 抱着边歇着，隔一会儿回头看看观众
        var l = ClimbLimbs(near: CGPoint(x: nearX, y: hLow + 6), far: CGPoint(x: farX, y: hLow + 19),
                           footL: CGPoint(x: footX, y: fLow + 3), footR: CGPoint(x: footX - 1.5, y: fLow + 8))
        l.lift = CGFloat(sin(t * 2)) * 0.8
        l.face = Self.idle.rig(at: t).face
        l.look = CGVector(dx: 0.7, dy: 0.15)
        let cyc = t.truncatingRemainder(dividingBy: 7)
        let back = smooth(CGFloat((cyc - 4.2) / 0.35)) * (1 - smooth(CGFloat((cyc - 5.8) / 0.35)))
        if back > 0 {
            l.look = CGVector(dx: 0.7 - 0.9 * back, dy: 0.15 - 0.2 * back)
            if back > 0.6 { l.face = .happy }
        }
        if tired > 0.35 {
            let breath = CGFloat(sin(t * 6))
            l.lift = -2 + breath * 1.5 * tired
            l.headDY = -2
            l.face = breath > -0.3 ? .pant : .squint
        }
        return l
    }

    /// 按"朝右"写好的整体变换（local）和手脚的最终坐标（朝右写）搭骨架：朝左时整体镜像，手脚钉在镜像后的位置。
    /// 手臂画在身后，只把手掌盖在脑袋前面（扒墙、扒边的手不能被大脑袋挡住）
    private func terrainRig(_ base: Rig, _ pose: PetPose, f: CGFloat, local: CGAffineTransform,
                            near: CGPoint, far: CGPoint, footL: CGPoint, footR: CGPoint, legsFront: Bool) -> (Rig, Bool) {
        var r = base
        let mirror = f < 0
        r.pre = facingPre(local, f)
        r.gripFront = true
        let w = { (p: CGPoint) in CGPoint(x: f * p.x, y: p.y) }
        // 骨架右手（side +1）镜像后正好是 anchors 认的那只 hand
        r.armR = pin(w(near), pose, r, mirror: mirror)
        r.armL = pin(w(far), pose, r, mirror: mirror)
        r.legs = .feet(refPoint(w(footL), pose, r, mirror: mirror), refPoint(w(footR), pose, r, mirror: mirror), front: legsFront)
        if legsFront && r.legSide == 0 { r.legSide = 1 }
        r.legL = (0, 0); r.legR = (0, 0)
        return (r, mirror)
    }

    /// 攀岩：身体竖直、头朝上，侧面对着观众，屏幕脸转到墙那一侧盯着墙。
    /// 躯干和腿往墙那边挪（侧面看身子贴墙），大脑袋的边缘正好贴着墙线 x = facing × bodyWidth / 2；原点是脚底中心。
    private func climbRig(_ pose: PetPose) -> (Rig, Bool) {
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let tired = min(1, max(0, pose.props.tired))
        let hug = false   // 窗口边也用攀岩姿势（旧的"抱着边爬"手长腿短）
        let l = hug ? hugLimbs(pose) : climbLimbs(pose)
        // 抱着窗口边时身子贴得更紧
        let shift = hug ? Self.climbShift + 6 : Self.climbShift
        var r = Rig(lift: l.lift, headDY: l.headDY, look: l.look, face: l.face)
        r.armRFront = hug
        if let e = expressionFace(pose.expression), pose.expression != .normal { r.face = e }
        // 脑袋不跟着身子挪：边缘留在墙线上（看墙时屏幕那一侧会多鼓出 look.dx × 4，一并扣掉）
        r.headDX = -shift - 5 - l.look.dx * 4
        // 累了：沿着墙（竖直方向）发抖，不把手脚抖离墙
        let shake = jitter(pose.time, 0.7 * tired)
        let local = CGAffineTransform(translationX: shift * Self.k, y: shake)
        return terrainRig(r, pose, f: f, local: local, near: l.near, far: l.far,
                          footL: CGPoint(x: l.footL.x, y: l.footL.y + shake), footR: CGPoint(x: l.footR.x, y: l.footR.y + shake),
                          legsFront: true)
    }

    /// 翻上窗口顶的一个关键姿势（朝右写，点坐标，原点是窗口顶角，窗口在 x > 0、y < 0）
    private struct MantleKey {
        var pos: CGPoint        // 骨架脚底原点放在哪
        var angle: CGFloat      // 整体绕脚底转多少（负 = 往窗口那边趴）
        var shift: CGFloat      // 躯干往墙那边挪多少（参考像素，同攀岩）
        var headOff: CGFloat    // 脑袋相对原位的水平偏移（参考像素，不含 shift）
        var headTilt: CGFloat
        var near: CGPoint, far: CGPoint, footL: CGPoint, footR: CGPoint
        var look: CGVector
        var face: Face
    }

    /// 翻上去：0 贴在墙上、一只手刚扒到边 → 0.35 两手撑在顶上把身子拉起来、头露出边 →
    /// 0.7 肚子压在边角上、一条腿翻上来 → 1 站在顶上（脚底中心 x = facing × bodyWidth / 2、y = 0）
    private func mantleRig(_ pose: PetPose) -> (Rig, Bool) {
        let m = Self.metrics
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let p = min(1, max(0, pose.stanceProgress))
        let half = m.bodyWidth / 2
        let k = Self.k
        let shift = Self.climbShift
        let handX = half - 4.8, footX = half - 4.5
        // 0：和攀岩时扒着不动一样（墙线从 x = bodyWidth / 2 平移到 0），高的那只手搭到顶边上
        let y0: CGFloat = 4.5 - 66
        let k0 = MantleKey(pos: CGPoint(x: -half, y: y0), angle: 0, shift: shift, headOff: -5 - 0.75 * 4, headTilt: 0,
                           near: CGPoint(x: 0.8, y: 4.5), far: CGPoint(x: handX - half, y: y0 + 52),
                           footL: CGPoint(x: footX - half, y: y0 + 4.4), footR: CGPoint(x: footX - half, y: y0 + 16.4),
                           look: CGVector(dx: 0.75, dy: 0.3), face: .prompt)
        // 0.35：两手撑在顶上，身子拉上来，屏幕露出边；脚在墙上蹬
        let y1: CGFloat = -33
        let k1 = MantleKey(pos: CGPoint(x: -half + 1, y: y1), angle: -0.1, shift: shift, headOff: -4, headTilt: 0.05,
                           near: CGPoint(x: 11, y: 4.5), far: CGPoint(x: 4, y: 4.5),
                           footL: CGPoint(x: -4.5, y: y1 + 3), footR: CGPoint(x: -4.5, y: y1 + 15),
                           look: CGVector(dx: 0.7, dy: 0.15), face: .squint)
        // 0.7：肚子压在边角上（躯干中心放在边角外上方），身子往窗口那边趴，一条腿翻上来踩在顶上，另一条还挂在墙上
        let a2: CGFloat = -1.05, s2: CGFloat = 8
        let torso = CGPoint(x: s2 * k, y: (199 - 164) * k).applying(CGAffineTransform(rotationAngle: a2))
        let k2 = MantleKey(pos: CGPoint(x: 3 - torso.x, y: 7 - torso.y), angle: a2, shift: s2, headOff: -1, headTilt: 0.55,
                           near: CGPoint(x: 24, y: 4.5), far: CGPoint(x: 15, y: 4.5),
                           footL: CGPoint(x: -4.5, y: -11), footR: CGPoint(x: 5, y: 4.4),
                           look: CGVector(dx: 0.6, dy: 0), face: .squint)
        // 1：站在顶上，和普通站姿一样（手垂着、脚并着）
        let k3 = MantleKey(pos: CGPoint(x: half, y: 0), angle: 0, shift: 0, headOff: 0, headTilt: 0,
                           near: CGPoint(x: half + 36 * k, y: 23 * k), far: CGPoint(x: half - 36 * k, y: 23 * k),
                           footL: CGPoint(x: half - 13 * k, y: 8.5 * k), footR: CGPoint(x: half + 13 * k, y: 8.5 * k),
                           look: .zero, face: .happy)
        if p >= 0.98 {
            // 已经站稳：直接用站姿的骨架（方块腿、手垂着），免得和后面的 stand 接不上
            let r = Rig(face: .happy)
            var out = r
            out.pre = facingPre(CGAffineTransform(translationX: half, y: 0), f)
            return (out, f < 0)
        }
        let keys = [k0, k1, k2, k3]
        let stops: [CGFloat] = [0, 0.35, 0.7, 0.98]
        var i = 0
        while i < 2 && p > stops[i + 1] { i += 1 }
        let raw = (p - stops[i]) / (stops[i + 1] - stops[i])
        let u = smooth(raw)
        let a = keys[i], b = keys[i + 1]
        // 用力的时候身子微微发抖
        let strain = jitter(pose.time, 0.45, salt: 1) * sin(.pi * raw) * (i < 2 ? 1 : 0.4)
        let pos = lerp(a.pos, b.pos, u)
        let angle = lerp(a.angle, b.angle, u)
        let sh = lerp(a.shift, b.shift, u)
        var r = Rig()
        r.look = CGVector(dx: lerp(a.look.dx, b.look.dx, u), dy: lerp(a.look.dy, b.look.dy, u))
        r.face = u < 0.5 ? a.face : b.face
        if i == 2 && raw > 0.6 { r.face = .happy }
        r.headDX = -sh + lerp(a.headOff, b.headOff, u)
        r.headTilt = lerp(a.headTilt, b.headTilt, u)
        let local = CGAffineTransform(translationX: sh * k, y: 0)
            .concatenating(CGAffineTransform(rotationAngle: angle))
            .concatenating(CGAffineTransform(translationX: pos.x, y: pos.y + strain))
        return terrainRig(r, pose, f: f, local: local,
                          near: lerp(a.near, b.near, u), far: lerp(a.far, b.far, u),
                          footL: lerp(a.footL, b.footL, u), footR: lerp(a.footR, b.footR, u), legsFront: true)
    }

    /// 倒挂（长臂猿式）：两只手抓着天花板，身子吊在下面，腿悬空晃。
    /// 天花板在 y = height，最低点 y = 0。手的位置按最终坐标钉在天花板上，身子绕天花板摆。
    private func hangRig(_ pose: PetPose) -> (Rig, Bool) {
        let m = Self.metrics
        let t = pose.time
        let tired = min(1, max(0, pose.props.tired))
        let moving = abs(pose.velocity.dx) > 5
        let d: CGFloat = moving ? (pose.velocity.dx > 0 ? 1 : -1) : (pose.facing >= 0 ? 1 : -1)
        let mirror = d < 0
        // 吊着时脑袋缩进肩膀，腿蜷短一点，才放得进 height 这么高
        var r = Rig(lift: 7, headDY: -17)
        r.face = expressionFace(pose.expression) ?? Self.idle.rig(at: t).face
        let ceilingY = m.height - 3.5  // 手心的高度（手是半径约 4.7 点的圆头）
        let hands: (front: CGPoint, back: CGPoint)
        let swing: CGFloat
        var legPh = CGFloat(t) * (1 - 0.5 * tired)
        if moving {
            // 两手交替往前抓：抓住的手相对身体往后退，另一只从后面荡到前面（中途离开天花板一点）
            let stride: CGFloat = 50
            let u = CGFloat(pose.moveTime) * max(pose.moveSpeed, abs(pose.velocity.dx)) / stride
            let q = u.truncatingRemainder(dividingBy: 2)
            let half = q.truncatingRemainder(dividingBy: 1)
            let hold = CGPoint(x: d * stride * (0.5 - half), y: ceilingY)
            let reach = CGPoint(x: d * stride * (half - 0.5), y: ceilingY - sin(.pi * half) * 9)
            hands = q < 1 ? (hold, reach) : (reach, hold)
            swing = -d * 0.13 * cos(2 * .pi * half)
            legPh = u * 2.2
            r.gripFront = true  // 两手交替经过头顶，手掌要盖在脑袋前面才看得见
            r.look = CGVector(dx: 0.5, dy: 0.1)
        } else {
            let w = m.bodyWidth * 0.5
            hands = (CGPoint(x: d * w, y: ceilingY), CGPoint(x: -d * w, y: ceilingY))
            r.gripFront = false
            swing = CGFloat(sin(t * 1.5)) * 0.05 * (1 - 0.4 * tired)
        }
        if tired > 0.4 {
            r.face = sin(t * 6) > -0.3 ? .pant : .squint
            r.headDY -= 1
        }
        // 发抖沿着天花板（横向）
        let shake = jitter(t, 0.8 * tired)
        r.pre = CGAffineTransform(translationX: shake, y: m.height).rotated(by: swing).translatedBy(x: 0, y: -m.height)
        // 腿：短短地垂着，前后交替晃
        let a = sin(legPh * 2.4) * 5, b = sin(legPh * 2.4 + 2.2) * 5
        r.legs = .feet(CGPoint(x: 80 + a, y: 187), CGPoint(x: 112 + b, y: 187), front: true)
        // 骨架右手（side +1）是前面那只：镜像后正好朝 d
        r.armR = pin(hands.front, pose, r, mirror: mirror)
        r.armL = pin(hands.back, pose, r, mirror: mirror)
        return (r, mirror)
    }

    /// 坐在窗口顶边上：屁股（身体底边）在原点，腿垂到边下面轮流晃，两手撑在边上
    private func sitEdgeRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let gesture = upperBody(pose)
        var (r, m) = gesture ?? (sitIdle(pose), false)
        r.lift = 0
        r.squat = max(r.squat, 0) + 13  // 身体底边正好落在原点
        if gesture == nil {
            r.armL = .abs(56, 197); r.armR = .abs(136, 197)
            if pose.look.length > 0.15 {
                let len = pose.look.length
                r.look = CGVector(dx: pose.look.dx / len, dy: pose.look.dy / len) * min(1, len * 1.4)
                if r.look.dx < -0.3, r.face == .prompt { r.face = .promptLeft }
            }
        }
        // 两条腿轮流往前踢（画面上就是脚一上一下、一前一后）
        let s1 = CGFloat(sin(t * 3.4)), s2 = CGFloat(sin(t * 3.4 + .pi))
        let foot = { (side: CGFloat, s: CGFloat) -> CGPoint in
            CGPoint(x: 96 + side * 16 - s * 3, y: 234 - max(0, s) * 11)
        }
        r.legs = .feet(foot(-1, s1), foot(1, s2), front: true)
        r.legL = (0, 0); r.legR = (0, 0)
        return (r, m)
    }

    /// 趴在窗口顶边上往下看：身子平趴在边上（骨架转 -90°，躯干贴着 y = 0），大脑袋再转回来立着，
    /// 下巴搁在边上、稍微探到边下面一点，屏幕往下滑着看窗口里面；两只手扒在下巴两边，后面的腿翘起来轮流晃。
    /// 原点在整个身子（脚尖到脑袋前沿）中间的正下方
    private func peekOverRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        var r = Rig()
        let idle = Self.idle.rig(at: t).face
        r.face = expressionFace(pose.expression) ?? (idle == .blink ? .blink : .wide)
        // 好奇地往下看，偶尔歪一下头
        r.look = CGVector(dx: 0.15 + 0.1 * CGFloat(sin(t * 0.9)), dy: -0.7)
        r.headTilt = .pi / 2 + 0.06 * CGFloat(sin(t * 1.3))
        // 躯干（骨架 x 半宽 12.5 点 + 描边）贴着边；骨架 +y 转过去朝 facing
        let pos = CGPoint(x: -37, y: 13.6)
        // 脑袋要挪到的位置（最终坐标里的位移，点）：往前伸、往下沉到下巴过边
        let neck = CGPoint(x: pos.x + 22.4, y: pos.y)
        let want = CGPoint(x: 13 - (neck.x + 0.4), y: -4 - (neck.y - 1.5))
        // 骨架转了 -90°：骨架 x = 最终的 -y，骨架 y = 最终的 x；再扣掉看东西时脑袋自带的位移
        r.headDX = -want.y / k - r.look.dx * 4
        r.headDY = want.x / k - (r.look.dy * 3 - max(0, -r.look.dy) * 6)
        let local = CGAffineTransform(rotationAngle: -.pi / 2).concatenating(CGAffineTransform(translationX: pos.x, y: pos.y))
        // 腿从屁股往后上方翘，两条轮流晃（骨架左腿在上面那条）
        let hipUp = CGPoint(x: pos.x + 7.2, y: pos.y + 4.6), hipDown = CGPoint(x: pos.x + 7.2, y: pos.y - 4.6)
        let kick = { (hip: CGPoint, ph: Double) -> CGPoint in
            let a = 1.0 + 0.55 * CGFloat(sin(t * 3.6 + ph))
            return CGPoint(x: hip.x - 10 * cos(a), y: hip.y + 10 * sin(a))
        }
        // 手扒在下巴两边的边上
        return terrainRig(r, pose, f: f, local: local,
                          near: CGPoint(x: 37, y: 3.8), far: CGPoint(x: -11, y: 3.8),
                          footL: kick(hipUp, 0), footR: kick(hipDown, 2.4), legsFront: false)
    }

    /// 门边探头（朝右写：门框线 x = 0，屋里在右边，原点是门框线上脚下那一点）。
    /// 脚站在门框外（`peekFootX`），整个身子绕脚底往屋里歪 `peekLean`，大脑袋再顺着脖子往屋里探 `peekHeadDX`，
    /// 只转回来一点（`headTilt`），躯干留在门框外；靠门框那只手（骨架右手 = 挂载点 hand）扒在门框线上、下巴底下，
    /// 手掌盖在脑袋前面。屏幕往屋里、往 pose.look 那边滑。stanceProgress 0 → 1 连续插值：歪得更多、脑袋探得更远、
    /// 手从门框后面伸出来扒住
    private static let peekFootX: CGFloat = -17
    private static let peekLean: (CGFloat, CGFloat) = (0.08, 0.28)
    private static let peekHeadDX: (CGFloat, CGFloat) = (-22, 30)

    private func peekSideRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        let p = smooth(min(1, max(0, pose.stanceProgress)))
        var r = Rig()
        r.face = expressionFace(pose.expression) ?? Self.idle.rig(at: t).face
        // 视线：按 pose.look（屏幕坐标）换到朝右写的骨架里，总是带一点往屋里看
        let lx = pose.look.dx * f, ly = pose.look.dy
        let len = max(0.001, sqrt(lx * lx + ly * ly))
        let s = min(1, len * 1.4)
        r.look = len > 0.15 ? CGVector(dx: max(0.35, lx / len * s), dy: ly / len * s) : CGVector(dx: 0.6, dy: 0)
        if r.look.dx < -0.3, r.face == .prompt { r.face = .promptLeft }
        r.headDX = lerp(Self.peekHeadDX.0, Self.peekHeadDX.1, p)
        r.headTilt = lerp(0.03, 0.1, p) + 0.02 * CGFloat(sin(t * 1.3))
        // 轻轻呼吸：身子歪的角度跟着一起一伏
        let lean = lerp(Self.peekLean.0, Self.peekLean.1, p) + 0.008 * CGFloat(sin(t * 2.2))
        let foot = Self.peekFootX
        let local = CGAffineTransform(rotationAngle: -lean).concatenating(CGAffineTransform(translationX: foot, y: 0))
        // 手：p < 0.3 还藏在门框后面，之后伸出来扒住门框（手心在门框线里面一点、下巴底下）
        let h = smooth((p - 0.3) / 0.7)
        let near = lerp(CGPoint(x: -7, y: 15), CGPoint(x: 2.5, y: 18), h)
        // 另一只手垂在门框外的身后
        let far = CGPoint(x: foot - 13, y: 9)
        return terrainRig(r, pose, f: f, local: local, near: near, far: far,
                          footL: CGPoint(x: foot - 13 * k, y: 8.5 * k), footR: CGPoint(x: foot + 13 * k, y: 8.5 * k),
                          legsFront: false)
    }

    /// 站在边缘快掉下去：身子往悬空那边（facing）歪，两手画圈乱挥，后脚翘起，脸紧张地往下看
    private func teeterRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let mirror = pose.facing < 0
        let ph = CGFloat(t * 9)
        var r = Rig(face: sin(t * 5) > 0 ? .wide : .wavy)
        r.tilt = -(0.2 + 0.07 * CGFloat(sin(t * 6)))
        r.headDX = 3
        r.look = CGVector(dx: 0.55, dy: -0.55)
        r.armR = .windmill(ph)
        r.armL = .windmill(ph + 2.2)
        r.legL = (dx: -5, lift: 6 + 3 * CGFloat(sin(t * 6)))
        return (r, mirror)
    }

    // MARK: - 1.0.0《创造亚当》（两个都朝右写，朝左整体镜像；指尖高度按 Intent 里的约定）

    /// 食指、垂下来的手掌的粗细（参考像素）
    private static let fingerWidth: CGFloat = 8, palmWidth: CGFloat = 15

    /// 从指尖外沿往回推：食指末端圆心 = 外沿 − 方向 ×（半个食指宽 + 描边）
    private func fingerInset(_ o: CGFloat) -> CGFloat { Self.fingerWidth / 2 + o }

    /// 按最终坐标（点、脚底原点、朝右）给出的指尖外沿、食指方向，倒推食指末端和拳头圆心的位置
    private func pointerChain(tip: CGPoint, dir d: CGVector, finger: CGFloat, o: CGFloat) -> (fingerEnd: CGPoint, fist: CGPoint) {
        let k = Self.k
        let end = CGPoint(x: tip.x - d.dx * fingerInset(o) * k, y: tip.y - d.dy * fingerInset(o) * k)
        return (end, CGPoint(x: end.x - d.dx * finger * k, y: end.y - d.dy * finger * k))
    }

    /// 飞来伸手（上帝，v5 起 Codex 默认演）：照原画，整个人横过来往前飞（矢量画，连大脑袋一起转）。
    /// - 身子绕脖子往前倒 flyAlpha（快横着了），脑袋只转回来一点，头顶朝着前方的亚当、俯身往前下方看；
    /// - 两条腿用 .chain 往后拖直、膝盖微弯，一上一下扑腾（原画里上帝的腿在斗篷里往后伸）；
    /// - 前手的肩膀挪到身子前下角（flyShoulder），手臂从脑袋下面笔直地往前伸，攥着拳头伸出食指，
    ///   指尖外沿在 (flyTipX, flyTipHeight)；pose.creationTilt 绕肩膀再往下转（只有图标用）；
    /// - 后手往后上方张开，搂着斗篷里的小天使。
    /// 原点是脚底在地面上的那一点，放在脖子正下方。0～0.3 秒蹲一下，0.3～0.9 秒蹿起来、横过来、手伸出去，之后保持（轻轻上下浮）
    private func flyReachRig(_ pose: PetPose) -> (Rig, Bool) {
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        let t = pose.gestureTime
        let crouch = smooth(CGFloat(t / 0.22)) * (1 - smooth(CGFloat((t - 0.28) / 0.14)))
        let u = smooth(CGFloat((t - 0.3) / 0.6))
        var r = Rig(squat: 6 * crouch)
        let alpha: CGFloat = Self.flyAlpha * u
        let bob = CGFloat(sin(pose.time * 2.1)) * 0.6 * u
        let neck0 = P(96, 140)
        let neck = CGPoint(x: lerp(neck0.x, Self.flyNeck.x, u), y: lerp(neck0.y, Self.flyNeck.y, u) + bob)
        let local = CGAffineTransform(translationX: -neck0.x, y: -neck0.y)
            .concatenating(CGAffineTransform(rotationAngle: -alpha))
            .concatenating(CGAffineTransform(translationX: neck.x, y: neck.y))
        r.pre = facingPre(local, f)
        r.headTilt = (Self.flyAlpha - Self.flyHeadLean) * u
        r.look = CGVector(dx: 0.55 * u, dy: -0.55 * u)
        // 飞到位以后两眼 | | 直直地盯着那根手指（对称的脸，朝左镜像也不会变成 _< 眨眼）
        r.face = pose.eyeOpen < 0.5 ? .blink : (u < 0.5 ? .happy : .bars)
        if let e = expressionFace(pose.expression), pose.expression != .normal { r.face = e }
        let mirror = f < 0
        let w = { (p: CGPoint) in CGPoint(x: f * p.x, y: p.y) }
        let ref = { (p: CGPoint) in self.refPoint(w(p), pose, r, mirror: mirror) }
        // 腿：往后拖直、膝盖微弯，一上一下扑腾
        let kick = CGFloat(sin(pose.time * 3.2)) * 1.4 * u
        // 躯干拉长（v6）：胯跟着往后挪，腿整体往后挪同样多
        r.torsoStretch = Self.flyStretch * u
        let st = r.torsoStretch
        let back = st * k
        let hipL = CGPoint(x: Self.hipX[0], y: Self.hipY + st), hipR = CGPoint(x: Self.hipX[1], y: Self.hipY + st)
        let hangL = CGPoint(x: Self.hipX[0], y: 199 + st), hangR = CGPoint(x: Self.hipX[1], y: 199 + st)
        func leg(_ hip: CGPoint, _ hang: CGPoint, _ knee: CGPoint, _ foot: CGPoint) -> [CGPoint] {
            [hip, lerp(CGPoint(x: hip.x, y: 188), ref(knee), u), lerp(hang, ref(foot), u)]
        }
        let n = Self.flyNeck
        r.legs = .chain(far: leg(hipL, hangL, CGPoint(x: n.x - 28 - back, y: n.y + 1 + kick), CGPoint(x: n.x - 47 - back, y: n.y - 3 + kick)),
                        near: leg(hipR, hangR, CGPoint(x: n.x - 26 - back, y: n.y - 8 - kick), CGPoint(x: n.x - 45 - back, y: n.y - 13 - kick)))
        // 前手：肩膀在身子前下角，手臂笔直；指尖 → 食指 → 拳头，按最终坐标定好再换回骨架坐标
        let o = max(3, pose.pixelCell * 1.05 / k)
        let sh = CGPoint(x: Self.flyShoulder.x, y: Self.flyShoulder.y + bob)
        let tilt = -pose.creationTilt
        func turn(_ p: CGPoint) -> CGPoint {
            let dx = p.x - sh.x, dy = p.y - sh.y
            return CGPoint(x: sh.x + dx * cos(tilt) - dy * sin(tilt), y: sh.y + dx * sin(tilt) + dy * cos(tilt))
        }
        let tip = turn(CGPoint(x: Self.flyTipX, y: Intent.flyTipHeight + bob))
        let d0 = Self.flyFingerDir
        let d = CGVector(dx: d0.dx * cos(tilt) - d0.dy * sin(tilt), dy: d0.dx * sin(tilt) + d0.dy * cos(tilt))
        let chain = pointerChain(tip: tip, dir: d, finger: 20, o: o)
        r.shoulderR = u > 0.3 ? ref(sh) : nil
        // 起飞前手垂在身边，飞到位时伸直；食指在后半段才伸出来
        let fist = lerp(CGPoint(x: 13.7 * (1 - u), y: 8.7), chain.fist, u)
        r.armR = pin(w(fist), pose, r, mirror: mirror)
        let g = smooth((u - 0.5) / 0.5)
        let a = ref(fist), b = ref(chain.fingerEnd)
        r.fingerR = CGVector(dx: (b.x - a.x) * g, dy: (b.y - a.y) * g)
        // 后手：往后上方张开，搂着斗篷里的小天使（斗篷按挂载点 otherHand 把一个小天使画在这只手底下）
        r.armL = pin(w(lerp(CGPoint(x: -13.7, y: 8.7), Self.flyBackHand, u)), pose, r, mirror: mirror)
        return (r, mirror)
    }

    /// 飞来伸手的几个参数（朝右写，点；原点是脖子正下方的地面）：身子往前倒多少、脑袋往前探多少（绝对角度）、脖子在哪、
    /// 肩膀（手臂的根）在哪、指尖的 x、食指方向、后手搂到哪里
    private static let flyAlpha: CGFloat = 1.4
    private static let flyHeadLean: CGFloat = 0.55
    private static let flyNeck = CGPoint(x: 0, y: 70)
    private static let flyShoulder = CGPoint(x: 6, y: 58)
    static let flyTipX: CGFloat = 50
    private static let flyFingerDir = CGVector(dx: 0.97, dy: -0.24)
    private static let flyBackHand = CGPoint(x: -38, y: 98)
    /// 躯干拉长多少（参考像素）：平时躯干 34、腿 23；拉长 44 以后躯干加腿差不多是平时的两倍，横过来是原画那种长条
    private static let flyStretch: CGFloat = 44

    /// 半躺伸手（亚当，v4 起 Codex 默认演）：照原画里亚当"斜躺的 V 字"摆，关节点按原画量出来
    /// （原画 1 像素 ≈ 0.42 点，原点在屁股正下方的地上（v5：v4 原点在脚尖，躺下时整个人往后滑 54 点））：
    /// - 屁股坐在身后的坡上（挂载点 seat，道具层画），上身往后靠 0.3 弧度，大脑袋再往后仰一点、看着前上方的上帝；
    /// - 后手（骨架左手）胳膊肘撑在左后方的坡上；
    /// - 前手（骨架右手）从脑袋右后方（肩膀，藏在脑袋后面）几乎水平地伸出去，手腕软软地垂着，食指尖外沿在
    ///   (creationTipX, reclineTipHeight)；
    /// - 远的那条腿（画在身子后面）膝盖曲起、顶在伸出去的手臂下面，脚收回来；近的那条腿顺着坡往右下伸直、膝盖微弯，脚尖在原点。
    /// 腿比平时长得多（原画的比例），用 .chain 一段一段画，不受平时腿长的限制。
    /// 0～0.7 秒往后坐、躺下去，0.6～1.1 秒手抬起来，之后保持（慢慢呼吸）
    private func reclineReachRig(_ pose: PetPose) -> (Rig, Bool) {
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        let t = pose.gestureTime
        let lie = smooth(CGFloat(t / 0.7))
        let reach = smooth(CGFloat((t - 0.6) / 0.5))
        let breath = CGFloat(sin(pose.time * 1.6)) * 0.4 * lie
        var r = Rig()
        // 身子：屁股中心挪到 hip，上身往后靠 beta；脖子的位置由屁股和上身长度倒推
        let beta = Self.adamLean * lie
        let neck0 = P(96, 140)
        let torso = (Self.hipY - 140) * k
        let hip = lerp(P(96, Self.hipY), Self.adamHip, lie)
        let neck = CGPoint(x: hip.x - torso * sin(beta), y: hip.y + torso * cos(beta) + breath)
        let local = CGAffineTransform(translationX: -neck0.x, y: -neck0.y)
            .concatenating(CGAffineTransform(rotationAngle: beta))
            .concatenating(CGAffineTransform(translationX: neck.x, y: neck.y))
        r.pre = facingPre(local, f)
        // 脑袋再往后仰一点，脸朝前上方（上帝）
        r.headTilt = (Self.adamHeadBack - Self.adamLean) * lie
        r.look = CGVector(dx: 0.7 * lie, dy: 0.35 * lie)
        r.face = pose.eyeOpen < 0.5 ? .blink : (lie < 0.5 ? .prompt : .flat)
        if let e = expressionFace(pose.expression), pose.expression != .normal { r.face = e }
        let mirror = f < 0
        let w = { (p: CGPoint) in CGPoint(x: f * p.x, y: p.y) }
        let ref = { (p: CGPoint) in self.refPoint(w(p), pose, r, mirror: mirror) }
        // 腿：从两个胯出发，一段一段连到膝盖、脚（参考坐标）。起身前按站着的样子（胯 → 脚底）
        let hipL = CGPoint(x: Self.hipX[0], y: Self.hipY), hipR = CGPoint(x: Self.hipX[1], y: Self.hipY)
        let standL = CGPoint(x: Self.hipX[0], y: 199), standR = CGPoint(x: Self.hipX[1], y: 199)
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { lerp(a, b, lie) }
        let farKnee = mix(CGPoint(x: Self.hipX[0], y: 188), ref(Self.adamKnee))
        let farFoot = mix(standL, ref(Self.adamFarFoot))
        let nearKnee = mix(CGPoint(x: Self.hipX[1], y: 188), ref(Self.adamNearKnee))
        let nearFoot = mix(standR, ref(CGPoint(x: Self.adamFoot, y: 0)))
        r.legs = .chain(far: [hipL, farKnee, farFoot], near: [hipR, nearKnee, nearFoot])
        // 后手：胳膊肘撑在左后方的坡上
        r.armL = pin(w(lerp(CGPoint(x: -13.7, y: 8.7), Self.adamElbow, lie)), pose, r, mirror: mirror)
        // 前手：肩膀挪到脑袋右后方（藏在脑袋后面），手臂几乎水平；指尖 → 食指 → 耷拉下去的拳头 → 手腕，按最终坐标倒推
        let o = max(3, pose.pixelCell * 1.05 / k)
        let chain = pointerChain(tip: CGPoint(x: Self.creationTipX, y: Intent.reclineTipHeight + breath * 0.3),
                                 dir: CGVector(dx: 0.95, dy: -0.3), finger: 17, o: o)
        let wrist = CGPoint(x: chain.fist.x - 3, y: chain.fist.y + 1.6)
        let rest = CGPoint(x: 13.7, y: 8.7)
        let wr = lerp(rest, wrist, reach)
        r.shoulderR = lie > 0.3 ? ref(Self.adamShoulder) : nil
        r.armR = pin(w(wr), pose, r, mirror: mirror)
        let a = ref(wr)
        let b = ref(lerp(rest, chain.fist, reach))
        let c = ref(lerp(rest, chain.fingerEnd, reach))
        r.wristR = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        let g = smooth((reach - 0.5) / 0.5)
        r.fingerR = CGVector(dx: (c.x - b.x) * g, dy: (c.y - b.y) * g)
        // 身后的坡（道具层画）：胳膊肘、屁股、伸直那条腿的底下
        r.seat = Self.adamSeat.map { w($0) }
        return (r, mirror)
    }

    /// 亚当的关节点（点，朝右写，原点在屁股正下方的地上，伸直那条腿的脚尖在 x = adamFoot）：按原画量出来，原画 1 像素 ≈ 0.42 点。
    /// 原画里（500 × 227 那张）：头 (60, 75)、肩 (95, 95)、指尖 (185, 100)、膝 (125, 125)、肘 (20, 163)、脚 (210, 216)
    static let creationTipX: CGFloat = 44
    private static let adamLean: CGFloat = 0.3
    private static let adamHeadBack: CGFloat = 0.12
    private static let adamHip = CGPoint(x: 0, y: 24)
    private static let adamShoulder = CGPoint(x: 12, y: 50)
    private static let adamKnee = CGPoint(x: 23, y: 41)
    private static let adamFarFoot = CGPoint(x: 30, y: 14)
    private static let adamNearKnee = CGPoint(x: 29, y: 11)
    private static let adamElbow = CGPoint(x: -26, y: 21)
    /// 身后那道坡的顶面（从后往前）
    private static let adamSeat = [CGPoint(x: -46, y: 18), CGPoint(x: -26, y: 17.5), CGPoint(x: -10, y: 16.5),
                                   CGPoint(x: 14, y: 14), CGPoint(x: 30, y: 7.5), CGPoint(x: 57, y: 0)]
    private static let adamFoot: CGFloat = 54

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
            .concatenating(rig.pre)
    }

    // MARK: - 走路

    /// 原版的跑步行是 8 帧（7 × 120 ms + 220 ms）、腿只前后平移 7 像素，按时间放：Codex 每秒走几十点，
    /// 着地的脚只跟得上身体的八分之一，看起来在滑。现在步子按走过的距离推进（pose.gaitPhase），
    /// 着地的脚相对身体以走路速度往后退，在屏幕上不动；抬起的脚沿弧线往前迈。
    /// 身体跟着着地那条腿的角度起伏：腿长不变，腿斜着时胯就低一点（两脚叉开时最低）。
    private func gait(_ pose: PetPose, height: CGFloat) -> (l: CGVector, r: CGVector, drop: CGFloat, swing: CGFloat) {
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

    private func walkRig(_ pose: PetPose) -> Rig {
        let g = gait(pose, height: 8)
        var r = Rig(screenDX: 9)   // 屏幕往前偏，和原版跑步行一样
        r.lift = -g.drop
        r.legs = .stride(g.l, g.r)
        // 手和同侧的腿反着摆
        r.armL = .swing(-g.swing)
        r.armR = .swing(g.swing)
        return r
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
        // 描边粗细（参考画布像素）。像素感开着时至少一格宽，细于一格的描边在低分辨率里会被糊成浅色
        let o: CGFloat = max(3, pose.pixelCell * 1.05 / Self.k)
        let up = self.up(rig)

        // 腿
        switch rig.legs {
        case .stand: drawStandingLegs(ctx, rig, pose: pose, o: o)
        case .stride(let a, let b): drawStrideLegs(ctx, a, b, up: up, o: o)
        case .sit, .dangle: break  // 坐着、耷拉的腿画在身体前面
        case .chain(let far, _): drawLegChain(ctx, far, o: o, color: Self.farLimb)
        case .feet(let a, let b, let front):
            if !front { drawFeetLegs(ctx, a, b, up: up, o: o) }
            else if rig.legSide > 0.5 { drawFeetLeg(ctx, -1, a, side: rig.legSide, up: up, o: o, far: true) }
        }

        // 身后的手
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: false)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: false, force: rig.armRFront, shoulder: rig.shoulderR)
        if !(rig.armR.inFront || rig.armRFront) { drawPointer(ctx, rig, up: up, o: o) }

        // 身体
        // 侧身时躯干收窄（侧面看更薄），往墙那边（+x）靠
        let narrow: CGFloat = 0   // 用户觉得躯干保持正面就好，只把腿画成侧面
        let bodyX0 = 63 + narrow * 1.2, bodyX1 = 129 - narrow * 0.8
        let body = rect(bodyX0, 142 - up, bodyX1, 186 - up + rig.torsoStretch)
        let bodyPath = CGPath(roundedRect: body, cornerWidth: R(18), cornerHeight: R(18), transform: nil)
        fillWithOutline(ctx, bodyPath, o) {
            ctx.drawLinearGradient(Self.bodyGradient, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
        }
        if false {
            // 侧面：看不到胸口的字，只有一道侧缝
            let cx = (bodyX0 + bodyX1) / 2 + 8
            ctx.setStrokeColor(Self.vent)
            ctx.setLineWidth(R(3))
            ctx.setLineCap(.round)
            ctx.move(to: P(cx, 152 - up)); ctx.addLine(to: P(cx, 174 - up))
            ctx.strokePath()
        } else if rig.back {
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
        case .stand, .stride: break
        case .chain(_, let near): drawLegChain(ctx, near, o: o)
        case .sit: drawSittingLegs(ctx, up: up, o: o)
        case .dangle(let ph): drawDanglingLegs(ctx, up: up, phase: ph, o: o)
        case .feet(let a, let b, let front):
            if front {
                if rig.legSide > 0.5 { drawFeetLeg(ctx, 1, b, side: rig.legSide, up: up, o: o, far: false) }
                else { drawFeetLegs(ctx, a, b, up: up, o: o, side: rig.legSide) }
            }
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
        if let g = rig.guitar { drawGuitar(ctx, g, o: o) }

        // 身前的手（抱头、托下巴、打字、捂耳朵……）
        drawArm(ctx, rig.armL, side: -1, up: up, o: o, front: true)
        drawArm(ctx, rig.armR, side: 1, up: up, o: o, front: true, force: rig.armRFront, shoulder: rig.shoulderR)
        if rig.armR.inFront || rig.armRFront { drawPointer(ctx, rig, up: up, o: o) }
        if rig.gripFront {
            for (arm, side) in [(rig.armL, CGFloat(-1)), (rig.armR, 1)] {
                let h = handPoint(arm, side: side, up: up).hand
                ctx.saveGState()
                ctx.setFillColor(Self.bodyTop)
                ctx.setStrokeColor(Self.outline)
                ctx.setLineWidth(R(o * 2))
                ctx.addEllipse(in: circle(h.x, h.y, 9.5))
                ctx.drawPath(using: .fillStroke)
                ctx.restoreGState()
            }
        }
    }

    /// 原版的方块腿：蹲下时变短
    // MARK: 腿（统一画法）
    //
    // 每条腿都是"胯 → 脚"：胯在身体底下固定的两个位置（藏在身子后面），脚由姿势给。
    // 腿是一个顺着胯→脚方向的圆角长条（宽 18、圆角 8，竖直时和原版站姿逐像素一致）；
    // 胯到脚比自然长度短时膝盖弯成两段，比最长还远时脚被拉回最长处，所以任何姿势里腿都不会忽长忽短。

    /// 腿的宽度和圆角（参考像素）
    private static let legWidth: CGFloat = 18, legCorner: CGFloat = 8
    /// 自然长度：胯的顶边到脚底（原版站姿 176 → 199）
    static let legLength: CGFloat = 23
    /// 最长能伸多长（够墙、蹬地时）
    private static let legReach: CGFloat = 30
    /// 两条腿的中线和胯的顶边
    private static let hipX: [CGFloat] = [83, 109]
    private static let hipY: CGFloat = 176

    /// 参考画布坐标 → 画布坐标（和 P 一样）
    private var refToCanvas: CGAffineTransform {
        CGAffineTransform(a: Self.k, b: 0, c: 0, d: -Self.k, tx: -96 * Self.k, ty: 199 * Self.k)
    }

    /// 一段腿：从 a（顶边中点）到 b（底边中点）的圆角长条
    private func legSegment(_ a: CGPoint, _ b: CGPoint) -> CGPath {
        let dx = b.x - a.x, dy = b.y - a.y
        if dx == 0 && dy > 0 {
            // 竖直的腿直接按原版的矩形画，保证站姿逐像素一致
            let w = Self.legWidth
            let r = rect(a.x - w / 2, a.y, a.x + w / 2, a.y + max(10, dy))
            return CGPath(roundedRect: r, cornerWidth: R(Self.legCorner), cornerHeight: R(Self.legCorner), transform: nil)
        }
        let len = max(10, hypot(dx, dy))
        // 局部坐标：y 轴顺着 a → b
        let ang = atan2(dy, dx) - .pi / 2
        var t = CGAffineTransform(rotationAngle: ang).concatenating(CGAffineTransform(translationX: a.x, y: a.y)).concatenating(refToCanvas)
        let w = Self.legWidth
        return CGPath(roundedRect: CGRect(x: -w / 2, y: 0, width: w, height: len),
                      cornerWidth: Self.legCorner, cornerHeight: Self.legCorner, transform: &t)
    }

    /// 画一条腿。knee：膝盖往哪边弯（参考画布方向，y 向下）；straight：不弯（站姿的腿按原版伸缩）
    private func drawLeg(_ ctx: CGContext, hip: CGPoint, foot: CGPoint, knee: CGVector, o: CGFloat,
                         color: CGColor? = nil, straight: Bool = false) {
        var f = foot
        var dx = f.x - hip.x, dy = f.y - hip.y
        var d = max(0.001, hypot(dx, dy))
        if !straight && d > Self.legReach {
            f = CGPoint(x: hip.x + dx / d * Self.legReach, y: hip.y + dy / d * Self.legReach)
            dx = f.x - hip.x; dy = f.y - hip.y; d = Self.legReach
        }
        var segs = [legSegment(hip, f)]
        if !straight && d < Self.legLength - 0.5 {
            // 两段各占一半长度，膝盖从中点往 knee 那一侧顶出去
            let half = Self.legLength / 2
            let bulge = sqrt(max(0, half * half - d * d / 4))
            var nx = -dy / d, ny = dx / d
            if nx * knee.dx + ny * knee.dy < 0 { nx = -nx; ny = -ny }
            let k = CGPoint(x: (hip.x + f.x) / 2 + nx * bulge, y: (hip.y + f.y) / 2 + ny * bulge)
            segs = [legSegment(hip, k), legSegment(k, f)]
        }
        // 先把所有段的描边画完，再填色，关节处不会有一道缝
        ctx.saveGState()
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(o) * 2)
        ctx.setLineJoin(.round)
        for p in segs { ctx.addPath(p); ctx.strokePath() }
        ctx.setFillColor(color ?? Self.bodyBottom)
        for p in segs {
            ctx.saveGState(); ctx.addPath(p); ctx.clip(); ctx.fill(p.boundingBoxOfPath); ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    /// 一串点连成的腿（.chain）：先画完所有段的描边再填色，关节处没有缝
    private func drawLegChain(_ ctx: CGContext, _ pts: [CGPoint], o: CGFloat, color: CGColor? = nil) {
        guard pts.count >= 2 else { return }
        let segs = zip(pts, pts.dropFirst()).map { legSegment($0, $1) }
        ctx.saveGState()
        ctx.setStrokeColor(Self.outline)
        ctx.setLineWidth(R(o) * 2)
        ctx.setLineJoin(.round)
        for p in segs { ctx.addPath(p); ctx.strokePath() }
        ctx.setFillColor(color ?? Self.bodyBottom)
        for p in segs {
            ctx.saveGState(); ctx.addPath(p); ctx.clip(); ctx.fill(p.boundingBoxOfPath); ctx.restoreGState()
        }
        // 关节处补一个圆，弯折的地方不露出方角
        for q in pts.dropFirst().dropLast() {
            ctx.fillEllipse(in: circle(q.x, q.y, Self.legWidth / 2))
        }
        ctx.restoreGState()
    }

    /// 站着、走路、跳：两条腿竖直向下，按原版的 legL / legR 平移和收短
    private func drawStandingLegs(_ ctx: CGContext, _ rig: Rig, pose: PetPose, o: CGFloat) {
        for i in 0..<2 {
            let leg = i == 0 ? rig.legL : rig.legR
            let dragged = pose.dragged || pose.stance == .dragged
            let swing = CGFloat(sin(pose.time * 9 + Double(i) * 2)) * (dragged ? 4 : 0)
            let top = Self.hipY - rig.lift + rig.squat * 0.6
            let bottom = Self.hipY + Self.legLength - rig.lift - leg.lift + (dragged ? 5 : 0)
            let x = Self.hipX[i] + leg.dx + swing
            drawLeg(ctx, hip: CGPoint(x: x, y: top), foot: CGPoint(x: x, y: max(bottom, top + 10)),
                    knee: CGVector(dx: 0, dy: -1), o: o, straight: true)
        }
    }

    /// 走路：胯固定在身体下面，腿从胯斜着伸到脚底；脚抬起来时膝盖往前弯
    private func drawStrideLegs(_ ctx: CGContext, _ a: CGVector, _ b: CGVector, up: CGFloat, o: CGFloat) {
        for (i, f) in [a, b].enumerated() {
            let hip = CGPoint(x: Self.hipX[i], y: Self.hipY - up)
            let foot = CGPoint(x: Self.hipX[i] + f.dx, y: Self.hipY + Self.legLength - f.dy)
            drawLeg(ctx, hip: hip, foot: foot, knee: CGVector(dx: 1, dy: 0), o: o)
        }
    }

    /// 坐着：两条腿朝前摊开，露出脚掌
    private func drawSittingLegs(_ ctx: CGContext, up: CGFloat, o: CGFloat) {
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            let hip = CGPoint(x: Self.hipX[i], y: Self.hipY - up)
            let foot = CGPoint(x: 96 + s * 30, y: 199)
            drawLeg(ctx, hip: hip, foot: foot, knee: CGVector(dx: s, dy: -1), o: o)
            // 脚掌朝着镜头，是一个扁扁的椭圆
            let sole = circle(foot.x + s * 2, foot.y - 6, 9).insetBy(dx: 0, dy: R(1.5))
            ctx.saveGState()
            ctx.setFillColor(Self.bodyTop)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(o * 2))
            ctx.addEllipse(in: sole)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }
    }

    /// 悬空耷拉：腿伸直往下垂，绕胯前后晃（长度和站着时一样）
    private func drawDanglingLegs(_ ctx: CGContext, up: CGFloat, phase: CGFloat, o: CGFloat) {
        for i in 0..<2 {
            let a = sin(phase * 3.2 + CGFloat(i) * 2.1) * 0.22
            let hip = CGPoint(x: Self.hipX[i], y: Self.hipY - up)
            let foot = CGPoint(x: hip.x + sin(a) * Self.legLength, y: hip.y + cos(a) * Self.legLength)
            drawLeg(ctx, hip: hip, foot: foot, knee: CGVector(dx: 0, dy: -1), o: o)
        }
    }

    /// 从胯连到指定的脚（参考画布绝对坐标，给的是脚掌中心）
    private func drawFeetLegs(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, up: CGFloat, o: CGFloat, side: CGFloat = 0) {
        for (s, foot) in [(CGFloat(-1), a), (1, b)] {
            drawFeetLeg(ctx, s, foot, side: side, up: up, o: o, far: false)
        }
    }

    /// 一条钉在指定位置的腿。side > 0（侧身攀岩）时是一根直腿，从胯指向落脚点、长度按距离算（有上限），不弯膝盖；
    /// 正面时膝盖往外撇。远处那条腿颜色暗一点
    private func drawFeetLeg(_ ctx: CGContext, _ s: CGFloat, _ foot: CGPoint, side: CGFloat, up: CGFloat, o: CGFloat, far: Bool) {
        let i = s < 0 ? 0 : 1
        // 侧身（攀岩）时胯长在躯干靠墙的那一半，和墙之间留一段距离，腿才能横着蹬墙
        let hip = CGPoint(x: Self.hipX[i] * (1 - side) + (96 + (s < 0 ? 18 : 26)) * side, y: Self.hipY - up)
        // 给的是脚掌中心，腿的底边再往外延半个脚掌
        let dx = foot.x - hip.x, dy = foot.y - hip.y
        let d = max(0.001, hypot(dx, dy))
        let end = CGPoint(x: foot.x + dx / d * Self.legWidth / 2, y: foot.y + dy / d * Self.legWidth / 2)
        if side > 0.5 {
            // 侧身攀岩：腿一直是直的（不弯膝盖），一直伸到脚踩的那一点（墙上），
            // 胯离墙有一段距离，腿才能横着蹬墙；靠里的胯更远，所以长度按到落脚点的距离算（有上限）
            let de = max(0.001, hypot(end.x - hip.x, end.y - hip.y))
            let L = min(max(de, Self.legLength), 46)
            let straightEnd = CGPoint(x: hip.x + (end.x - hip.x) / de * L, y: hip.y + (end.y - hip.y) / de * L)
            drawLeg(ctx, hip: hip, foot: straightEnd, knee: .zero, o: o, color: far ? Self.farLimb : nil, straight: true)
            return
        }
        let knee = CGVector(dx: s, dy: 0)
        drawLeg(ctx, hip: hip, foot: end, knee: knee, o: o, color: far ? Self.farLimb : nil)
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
    private func drawArm(_ ctx: CGContext, _ arm: Arm, side: CGFloat, up: CGFloat, o: CGFloat, front: Bool, force: Bool = false,
                         shoulder moved: CGPoint? = nil) {
        guard (arm.inFront || force) == front else { return }
        var (shoulder, hand) = handPoint(arm, side: side, up: up)
        if let m = moved { shoulder = m }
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
        if case .ears = arm {
            // 捂耳朵：胳膊顺着一道往外鼓的弧线绕上去，手按在脑袋侧面（一整条，不分两节）
            let ctrl = CGPoint(x: 96 + side * 92, y: 132 - up)
            let path = CGMutablePath()
            path.move(to: P(shoulder.x, shoulder.y))
            path.addQuadCurve(to: P(hand.x, hand.y), control: P(ctrl.x, ctrl.y))
            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.addPath(path)
            ctx.setStrokeColor(Self.outline)
            ctx.setLineWidth(R(19 + o * 2))
            ctx.strokePath()
            ctx.addPath(path)
            ctx.setStrokeColor(Self.bodyTop)
            ctx.setLineWidth(R(19))
            ctx.strokePath()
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

    /// 拳头的半径（参考像素）：比手臂（宽 19）粗一圈，伸出来的食指才看得出是从手里伸出来的
    private static let fistRadius: CGFloat = 11.5

    /// 骨架右手的手腕、拳头圆心、食指末端（参考坐标）。没有 wristR / fingerR 时返回 nil
    private func pointerGeometry(_ rig: Rig, up: CGFloat) -> (wrist: CGPoint, fist: CGPoint, fingerEnd: CGPoint?)? {
        guard rig.wristR != nil || rig.fingerR != nil else { return nil }
        let h = handPoint(rig.armR, side: 1, up: up).hand
        let w = rig.wristR ?? .zero
        let fist = CGPoint(x: h.x + w.dx, y: h.y + w.dy)
        guard let fv = rig.fingerR, hypot(fv.dx, fv.dy) > 0.5 else { return (h, fist, nil) }
        return (h, fist, CGPoint(x: fist.x + fv.dx, y: fist.y + fv.dy))
    }

    /// 食指尖的外沿（参考坐标）：食指末端再往外推半个食指宽加描边。没有食指返回 nil
    private func pointerTip(_ rig: Rig, up: CGFloat, o: CGFloat) -> CGPoint? {
        guard let g = pointerGeometry(rig, up: up), let end = g.fingerEnd else { return nil }
        let len = max(0.001, hypot(end.x - g.fist.x, end.y - g.fist.y))
        let ext = fingerInset(o)
        return CGPoint(x: end.x + (end.x - g.fist.x) / len * ext, y: end.y + (end.y - g.fist.y) / len * ext)
    }

    /// 手腕（耷拉下去的那一小段）、拳头和食指：先把描边都画完再填色，关节处不会有一道深色的缝
    private func drawPointer(_ ctx: CGContext, _ rig: Rig, up: CGFloat, o: CGFloat) {
        guard let g = pointerGeometry(rig, up: up) else { return }
        let fist = circle(g.fist.x, g.fist.y, Self.fistRadius)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setStrokeColor(Self.outline)
        ctx.setFillColor(Self.outline)
        // 描边：手腕那一段、拳头、食指
        ctx.setLineWidth(R(Self.palmWidth + o * 2))
        ctx.move(to: P(g.wrist.x, g.wrist.y)); ctx.addLine(to: P(g.fist.x, g.fist.y)); ctx.strokePath()
        ctx.fillEllipse(in: fist.insetBy(dx: -R(o), dy: -R(o)))
        if let e = g.fingerEnd {
            ctx.setLineWidth(R(Self.fingerWidth + o * 2))
            ctx.move(to: P(g.fist.x, g.fist.y)); ctx.addLine(to: P(e.x, e.y)); ctx.strokePath()
        }
        // 填色
        ctx.setStrokeColor(Self.bodyTop)
        ctx.setFillColor(Self.bodyTop)
        ctx.setLineWidth(R(Self.palmWidth))
        ctx.move(to: P(g.wrist.x, g.wrist.y)); ctx.addLine(to: P(g.fist.x, g.fist.y)); ctx.strokePath()
        ctx.fillEllipse(in: fist)
        if let e = g.fingerEnd {
            ctx.setLineWidth(R(Self.fingerWidth))
            ctx.move(to: P(g.fist.x, g.fist.y)); ctx.addLine(to: P(e.x, e.y)); ctx.strokePath()
        }
        ctx.restoreGState()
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

    // MARK: - 弹电吉他

    /// 电吉他的颜色：淡紫琴身（上亮下暗）、深色琴颈和拾音器、浅色的品位点
    private static let guitarLight = rgb(0xb4a9f4)
    private static let guitarDark = rgb(0x7d6ee0)
    private static let guitarNeck = rgb(0x2a2540)
    private static let guitarShine = rgb(0xece8ff)
    private static let guitarGradient = CGGradient(colorsSpace: space, colors: [guitarLight, guitarDark] as CFArray, locations: [0, 1])!
    /// 吉他整体放大多少（琴自己的坐标 × 它 = 参考像素）：Codex 的小身子上要抱一把看得出来的琴
    private static let guitarScale: CGFloat = 1.5

    /// 弹电吉他（.special("guitar")）：微侧身（屏幕往左偏一点），电吉他斜抱在身前、琴头朝右上；
    /// 画面右边那只手按琴颈，左边那只手伸过来在琴身上扫弦。按 GuitarRiff 的格子选姿势（和 Clawd 同一套拍子）：
    /// groove 睁眼 >_、solo 闭眼（一横）脑袋跟着晃、rock 琴头扬起来 ^^ 点头；扫下去那一格身子往下一顿。
    /// 朝左时整体镜像
    private func guitarRig(_ pose: PetPose) -> (Rig, Bool) {
        let m = GuitarRiff.moment(at: pose.gestureTime)
        var r = Rig()
        r.squat = m.dip ? 3 : 0
        r.screenDX = -7
        switch m.section {
        case .groove:
            r.face = pose.eyeOpen < 0.5 ? .blink : (m.accent && m.dip ? .happy : .prompt)
        case .solo:
            r.face = .flat
            // 陶醉：脑袋一拍往左歪、一拍往右歪
            r.headTilt = (m.beatInSection % 2 == 0 ? 1 : -1) * 0.07
            r.headDX = (m.beatInSection % 2 == 0 ? -1 : 1) * 2
        case .rock:
            r.face = .happy
            // 跟着重音点头
            r.headDY = m.dip ? -3 : 0
            r.headTilt = m.dip ? -0.05 : 0
        }
        let up = self.up(r)
        let angle: CGFloat = m.neckUp ? -0.85 : -0.5
        let c = CGPoint(x: 98, y: 171 - up)
        r.guitar = GuitarHold(center: c, angle: angle)
        let k = Self.guitarScale
        let d = CGVector(dx: cos(angle) * k, dy: sin(angle) * k)
        let n = CGVector(dx: -d.dy, dy: d.dx)   // 垂直琴颈、朝琴身下方
        // 按琴颈的手：手臂在琴后面（从肩膀伸过去），只有手盖在琴颈上（gripFront 画在最前面）
        let f: CGFloat = m.neckUp ? 40 : 46
        r.armR = .abs(c.x + d.dx * f, c.y + d.dy * f)
        r.gripFront = true
        // 扫弦的手：在拾音器旁边沿着垂直琴颈的方向上下扫，整条手臂从身前伸过来
        let sv: CGFloat = m.strum == .high ? -9 : (m.strum == .mid ? 0 : 9)
        r.armL = .front(c.x + d.dx * 2 + n.dx * sv, c.y + d.dy * 2 + n.dy * sv)
        return (r, pose.facing < 0)
    }

    /// 电吉他：琴身是几个椭圆拼的双切角（一大一小两个琴腰、两只琴角），琴颈、琴头、弦钮、拾音器、琴桥、品位点。
    /// 先在琴自己的坐标里写（u 顺着琴颈往琴头、v 垂直琴颈），再转到参考画布
    private func drawGuitar(_ ctx: CGContext, _ g: GuitarHold, o: CGFloat) {
        let ca = cos(g.angle) * Self.guitarScale, sa = sin(g.angle) * Self.guitarScale
        var t = CGAffineTransform(a: ca, b: sa, c: -sa, d: ca, tx: g.center.x, ty: g.center.y).concatenating(refToCanvas)
        func ell(_ u: CGFloat, _ v: CGFloat, _ ru: CGFloat, _ rv: CGFloat, grow: CGFloat = 0) -> CGRect {
            CGRect(x: u - ru - grow, y: v - rv - grow, width: (ru + grow) * 2, height: (rv + grow) * 2)
        }
        let body = CGMutablePath()
        for (u, v, ru, rv) in [(-6, 0, 17, 16), (9, 0, 11, 12), (15, -9, 8, 4.5), (12, 9, 6, 4)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            body.addEllipse(in: ell(u, v, ru, rv), transform: t)
        }
        let neck = CGPath(rect: CGRect(x: 14, y: -4, width: 58, height: 8), transform: &t)
        let head = CGPath(roundedRect: CGRect(x: 68, y: -7, width: 18, height: 13), cornerWidth: 4, cornerHeight: 4, transform: &t)
        ctx.saveGState()
        ctx.setLineJoin(.round)
        // 弦钮（琴头上沿两颗）
        ctx.setFillColor(Self.outline)
        for u: CGFloat in [73, 81] { ctx.addPath(CGPath(ellipseIn: ell(u, -8.5, 2.5 + o / 2, 2.5 + o / 2), transform: &t)) }
        ctx.fillPath()
        // 琴颈和琴头：描边 + 填色
        for (path, color) in [(neck, Self.guitarNeck), (head, Self.guitarLight)] {
            ctx.addPath(path); ctx.setStrokeColor(Self.outline); ctx.setLineWidth(R(o) * 2); ctx.strokePath()
            ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath()
        }
        // 琴身：上亮下暗（顺着 v）
        fillWithOutline(ctx, body, o) {
            let a = CGPoint(x: -14, y: -16).applying(t), b = CGPoint(x: -14, y: 16).applying(t)
            ctx.drawLinearGradient(Self.guitarGradient, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // 琴颈伸进琴身的那一截（指板）、两个拾音器、琴桥
        ctx.setFillColor(Self.guitarNeck)
        ctx.addPath(CGPath(rect: CGRect(x: 8, y: -4, width: 8, height: 8), transform: &t)); ctx.fillPath()
        for (u0, w) in [(-1, 5), (-10, 4)] as [(CGFloat, CGFloat)] {
            ctx.addPath(CGPath(roundedRect: CGRect(x: u0, y: -8, width: w, height: 16), cornerWidth: 1.5, cornerHeight: 1.5, transform: &t))
        }
        ctx.fillPath()
        ctx.addPath(CGPath(rect: CGRect(x: -19, y: -6, width: 3, height: 12), transform: &t)); ctx.fillPath()
        // 弦（一道浅色细线）和品位点
        ctx.setStrokeColor(Self.guitarShine)
        ctx.setLineWidth(R(max(2.2, o * 0.8)))
        ctx.addPath({ let p = CGMutablePath(); p.move(to: CGPoint(x: -17, y: 0), transform: t); p.addLine(to: CGPoint(x: 69, y: 0), transform: t); return p }())
        ctx.strokePath()
        ctx.setFillColor(Self.guitarShine)
        for u: CGFloat in [32, 48, 60] { ctx.addPath(CGPath(ellipseIn: ell(u, 0, 2.2, 2.2), transform: &t)) }
        ctx.fillPath()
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
        case .pant:
            // 累得眯成 > <，嘴张成一个小 o 喘气
            chevron(lx, right: true); chevron(rx, right: false)
            ctx.strokePath()
            ctx.setLineWidth(R(4.5))
            let c = pt(mx, cy + 16)
            ctx.addEllipse(in: CGRect(x: c.x - R(5), y: c.y - R(5.5), width: R(10), height: R(11)))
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
