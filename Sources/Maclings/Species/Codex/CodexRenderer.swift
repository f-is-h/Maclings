import CoreGraphics
import Foundation

/// Codex：蓝色云朵大脑袋 + 深色屏幕脸（青色 >_）+ 小身体（胸口白色 >-）。
/// 照着 ChatGPT 桌面版里的精灵图用矢量画：每一帧原画对应一组“骨架参数”（Rig），
/// 帧序和每帧时长照搬原版（单位毫秒）。原版没有的动作按同样的风格自己设计帧表。
/// 坐标按参考图的 192×208 画布来写（y 向下），由 P() 换算到以脚底为原点的点坐标。
struct CodexRenderer: PetRenderer {
    /// 参考画布 1 像素 = k 点
    static let k: CGFloat = 0.38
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

    static func rgb(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
    static let outline = rgb(0x0c0e2b)
    private static let headTop = rgb(0x7aa3fa)
    private static let headMid = rgb(0x5f8cf6)
    private static let headBottom = rgb(0x3f66e4)
    static let bodyTop = rgb(0x5685fb)
    static let bodyBottom = rgb(0x3b5cde)
    /// 侧身时远处那条腿（在身后，暗一点）
    static let farLimb = rgb(0x2f49b0)
    static let screenRim = rgb(0x0e102a)
    static let screen = rgb(0x232d67)
    static let face = rgb(0x9fe6f0)
    static let chest = rgb(0xf2fafe)
    static let tear = rgb(0x6fc3ff)
    /// 后脑勺的散热缝
    static let vent = rgb(0x2f4fc4)

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let headGradient = CGGradient(colorsSpace: space, colors: [headTop, headMid, headBottom] as CFArray,
                                                 locations: [0, 0.45, 1])!
    static let bodyGradient = CGGradient(colorsSpace: space, colors: [bodyTop, bodyBottom] as CFArray,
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
}
