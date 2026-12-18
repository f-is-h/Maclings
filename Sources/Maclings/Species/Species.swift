import CoreGraphics

/// 外形尺寸（单位：点，原点在脚底中心）
struct PetMetrics {
    /// 身体宽度
    var bodyWidth: CGFloat
    /// 脚底到头顶的总高度
    var height: CGFloat
    /// 眼睛中心离脚底的高度，用来算视线方向
    var eyeHeight: CGFloat
    /// 攀岩：相邻两个岩点的距离（每一下爬多高），和扒着不动时高处那只手抓的高度（离脚底）
    var climbStride: CGFloat = 16
    var climbGrip: CGFloat = 60
    /// 站着时最外侧那只脚的外沿离中心多远（站在窗口顶上时不让脚踩到圆角外面）。0 表示按身宽的 0.3 估
    var footReach: CGFloat = 0
    /// 走路一步的步长（点）：身体每走这么远迈一步，步子按走过的距离推进（`PetPose.gaitPhase`），着地的脚钉在地上不滑。
    /// 0 表示不用（Clawd 的原版逐帧动画按时间放）
    var gaitStep: CGFloat = 0
    /// 走得比这个速度快时步子跟着变大，最多 1.25 倍（跑起来步频不会快得发虚）
    var gaitRunFrom: CGFloat = 80
    /// 门边探头（`Stance.peekSide`）完全探出来时，露在门框里面的那颗脑袋的下沿、上沿离原点多高（点）
    var peekHeadBottom: CGFloat = 0
    var peekHeadTop: CGFloat = 0

    /// 某个速度下实际的步长。Pet 推进步子和绘制器摆脚都用它，两边必须一致，否则脚会滑
    func gaitStepLength(at speed: CGFloat) -> CGFloat {
        gaitStep * min(1.25, max(1, speed / gaitRunFrom))
    }

    /// 两只一上一下叠着门边探头：上面那只（upper）停在下面那只（self）原点上方多高，
    /// 让上面那颗脑袋的下沿正好落在下面那颗脑袋顶上（行为层和快照共用）
    func peekStackHeight(upper: PetMetrics) -> CGFloat {
        let lowerTop = peekHeadTop > 0 ? peekHeadTop : height
        let upperBottom = upper.peekHeadBottom > 0 ? upper.peekHeadBottom : upper.height * 0.4
        return max(upper.height * 0.3, lowerTop - upperBottom + 2)
    }
}

/// 性格：同一套行为，乘上不同的权重就是不同的性格
struct Personality {
    var walkSpeed: CGFloat
    var curiosity: Double
    var playfulness: Double
    var sociability: Double
    var adventurousness: Double
    /// 越大越容易困
    var sleepiness: Double
    /// 对单个行为的额外偏好，key 为行为 key
    var weights: [String: Double] = [:]

    func weight(_ key: String) -> Double { weights[key] ?? 1 }
}

/// 外形绘制器：只负责“画”，不关心行为。
/// 以后自定义形象只需要实现这个协议（或者写一个读取描述文件的通用实现）。
protocol PetRenderer {
    /// 坐标系：原点在脚底中心，y 轴向上
    func draw(in ctx: CGContext, pose: PetPose, metrics: PetMetrics)
    /// 这个物种会做的整段动作，以及每次做多久（秒）。一次性的动作上下限相同。
    /// 主动动作可以不声明；被动状态（Stance 里的 dragged / air / carried / floating）不在这里，必须都能画。
    var gestures: [Gesture: ClosedRange<Double>] { get }
    /// 从高处落下时会用的减速方式
    var fallGears: [FallGear] { get }
    /// 这一帧的挂载点（道具、被背的同伴、鼻涕泡挂在这里）
    func anchors(for pose: PetPose, metrics: PetMetrics) -> PetAnchors
    /// 绘制风格，道具层按它决定像素风还是平滑风
    var style: RenderStyle { get }
    /// 手脚的主色：打架烟尘里伸出来的手脚按它上色
    var limbColor: CGColor { get }
    /// 矢量画的物种要不要加像素感（见 `PixelArt`）。本来就是逐像素画的（Clawd）不要
    var pixelated: Bool { get }
}

extension PetRenderer {
    var pixelated: Bool { false }
    var gestures: [Gesture: ClosedRange<Double>] { [:] }
    var fallGears: [FallGear] { [.parachute, .umbrella] }
    var style: RenderStyle { .smooth }
    var limbColor: CGColor { CGColor(gray: 0.98, alpha: 1) }

    /// 默认挂载点：只按尺寸估算。物种绘制器应该按实际画面给出更准的位置。
    func anchors(for pose: PetPose, metrics m: PetMetrics) -> PetAnchors {
        let dir: CGFloat = pose.facing >= 0 ? 1 : -1
        let w = m.bodyWidth, h = m.height
        return PetAnchors(
            headTop: CGPoint(x: 0, y: h),
            face: CGPoint(x: 0, y: m.eyeHeight),
            mouth: CGPoint(x: dir * w * 0.12, y: m.eyeHeight - h * 0.14),
            hand: CGPoint(x: dir * w * 0.55, y: h * 0.4),
            otherHand: CGPoint(x: -dir * w * 0.55, y: h * 0.4),
            back: CGPoint(x: 0, y: h),
            body: CGRect(x: -w / 2, y: h * 0.25, width: w, height: h * 0.75)
        )
    }
}

/// 一个物种 = 外形 + 尺寸 + 性格 + 声线
struct PetSpecies {
    let id: String
    let displayName: String
    let metrics: PetMetrics
    let personality: Personality
    let renderer: PetRenderer
    let voice: Voice
    /// 说话用的文字：二进制 / 摩斯码 / Base64
    let script: Script
    /// 小组件之家的样子（门的颜色、门牌上的头像、门边的标志物）：画家的代码只读它，不判断物种
    var home = HomeStyle()
}

enum SpeciesRegistry {
    static let claude = PetSpecies(
        id: "claude",
        displayName: "Clawd",
        metrics: ClaudeRenderer.metrics,
        personality: Personality(
            walkSpeed: 50,
            curiosity: 1.25,
            playfulness: 0.85,
            sociability: 1.25,
            adventurousness: 0.8,
            sleepiness: 1.1,
            weights: ["watchCursor": 1.2,
                      // 整段动作的偏好：爱敲电脑、爱想事情，不太爱跳霹雳舞
                      "gesture.laptop": 1.6, "gesture.desktop": 1.3, "gesture.think": 1.4, "gesture.idea": 1.2,
                      "gesture.meditate": 1.1, "gesture.lookAround": 1.2, "gesture.breakdance": 0.4,
                      "gesture.spark": 0.6, "gesture.confetti": 0.5, "gesture.turnAround": 0.6,
                      // 用腿做文章的小动作：偶尔来一下
                      "gesture.tapFoot": 0.6, "gesture.kick": 0.5, "gesture.march": 0.5, "gesture.tiptoe": 0.6, "gesture.paw": 0.3,
                      // 《创造亚当》里更爱懒懒地斜躺着伸手（演亚当；v4 曾和 Codex 对调，v5 换回来：蓝色的 Codex 配红斗篷演上帝）
                      "gesture.reclineReach": 1.5,
                      // 弹电吉他：传说档（有声音，几天一次，见 GestureRarity）；安静模式不弹（Behaviors.pickGesture 的 calm）
                      "gesture.guitar": 0.45]
        ),
        renderer: ClaudeRenderer(),
        // 圆润、软糯、偏低一点
        voice: Voice(pitch: 440, brightness: 0.25, wobble: 0.45, tempo: 0.9),
        script: .morse,
        // 暖色木门、奶油色门牌上一个橙色方块头像，门边吊一盆开橙花的小盆栽
        home: HomeStyle(door: 0xc9825a, doorDark: 0x7a3f22, plate: 0xf0d9b5, face: .block(0xd97757), charm: .flowerPot)
    )

    static let codex = PetSpecies(
        id: "codex",
        displayName: "Codex",
        metrics: CodexRenderer.metrics,
        personality: Personality(
            walkSpeed: 60,
            curiosity: 0.9,
            playfulness: 1.4,
            sociability: 0.9,
            adventurousness: 1.4,
            sleepiness: 0.75,
            weights: ["chaseCursor": 1.2,
                      // 整段动作的总倾向：爱玩（playfulness 1.4）会让 "gesture" 候选分比 Clawd 高很多（三次方加权后差好几倍），
                      // 闲置动作又只有 10 个，结果老在做动作。这里单独压回去，和 Clawd 差不多；追鼠标、邀请玩这些仍然按爱玩算
                      "gesture": 0.65,
                      // 爱抱着电脑干活、爱蹦，偶尔才抱头
                      "gesture.laptop": 1.4, "gesture.cheer": 1.3, "gesture.facepalm": 0.35,
                      // 《创造亚当》里更爱裹着红斗篷飞过去伸手（演上帝：蓝色和深红斗篷相配，矢量画能整个横过来飞）
                      "gesture.flyReach": 1.5,
                      // 弹电吉他：传说档，爱玩的 Codex 比 Clawd 稍微常弹一点（权重除期望间隔，见 GestureRarity）
                      "gesture.guitar": 0.6]
        ),
        renderer: CodexRenderer(),
        // 明亮、8bit 味、语速快
        voice: Voice(pitch: 620, brightness: 0.75, wobble: 0.2, tempo: 1.25),
        script: .binary,
        // 蓝灰色的门、淡蓝门牌上一朵蓝色云朵头像，门边挂一个会闪蓝灯的小天线
        home: HomeStyle(door: 0x7184ad, doorDark: 0x2e3a5c, plate: 0xc6d6f2, face: .cloud(0x5b7be8), charm: .antenna)
    )

    static let all: [PetSpecies] = [claude, codex]

    static func species(id: String) -> PetSpecies? { all.first { $0.id == id } }
}
