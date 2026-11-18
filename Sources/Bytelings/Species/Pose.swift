import CoreGraphics

/// 表情：由行为层决定，由绘制层表现
enum Expression {
    case normal
    case happy      // ^ ^
    case sleeping   // 闭眼
    case sleepy     // 半睁眼（困、刚被吵醒）
    case dizzy      // × ×
    case surprised  // 眼睛瞪大
    case focused    // 眯眼盯着（追鼠标时）
}

/// 站姿 / 支撑方式。被动的几种（dragged、air、carried、floating）是用户或同伴强加的，每个物种都必须能画。
enum Stance: Equatable {
    case stand      // 站着（地面、窗口顶、同伴头顶都算）
    case walk
    case air        // 跳起、下落、被甩飞
    case dragged    // 被鼠标拎着
    case carried    // 被同伴背着 / 坐在同伴头上被带着走（腿耷拉）
    case carrying   // 背着 / 举着同伴
    case sit        // 坐在地上（一起睡觉、生闷气）
    case floating   // 被鼻涕泡带着飘
}

/// 通用意图：行为层按"含义"调用的动作。每个物种自己决定怎么做，不会的可以不声明（行为层要准备退路）。
enum Intent: String, CaseIterable {
    // 原版 Clawd 有对应动画的
    case wave, cheer, excited, think, idea, lookAround, facepalm, sad
    // 新姿势
    case talk          // 说话时的小动作
    case laugh
    case angry         // 气鼓鼓、跺脚
    case punch         // 出拳 / 头槌
    case hurt          // 被打中
    case coverEars     // 捂耳朵
    case eat, drink
    case bathe         // 在泡泡里搓澡
    case shakeDry      // 洗完甩水
    case yawn, stretch
    case sulk          // 背过身生闷气
    case peekBack      // 生闷气时偷偷回头看
    case confused      // 不解（歪头、问号）
    case scared        // 害怕（发抖）

    /// 闲着没事时可以随便做一段的（其余的只在特定场景由行为层指定）
    var idleFlourish: Bool {
        switch self {
        case .wave, .cheer, .excited, .think, .idea, .lookAround, .stretch, .yawn: return true
        default: return false
        }
    }
}

/// 有名字的整段动作 = 通用意图，或者某个物种独有的特写（草裙舞、敲电脑……）。
/// 性格权重的 key 统一是 "gesture.<name>"，所以意图名和特写名不能重复。
enum Gesture: Hashable {
    case intent(Intent)
    case special(String)

    var name: String {
        switch self {
        case .intent(let i): return i.rawValue
        case .special(let s): return s
        }
    }
}

/// 绘制风格：道具层按它来决定怎么画
enum RenderStyle: Equatable {
    /// 像素风：每个像素格多少点
    case pixel(CGFloat)
    /// 平滑矢量
    case smooth
}

/// 挂载点：道具、被背的同伴、鼻涕泡都挂在这里。
/// 坐标和绘制器一样：原点在脚底中心、y 向上、单位点；已经考虑了朝向和姿态（x 正方向就是屏幕右边）。
struct PetAnchors {
    /// 头顶中心（同伴站上来、戴帽子的地方）
    var headTop: CGPoint
    /// 两眼中间
    var face: CGPoint
    /// 嘴 / 鼻子（鼻涕泡、吃东西）
    var mouth: CGPoint
    /// 拿东西的手（没有手的物种给嘴边）
    var hand: CGPoint
    /// 被背的同伴脚底放的位置
    var back: CGPoint
    /// 身体主体的矩形
    var body: CGRect
}

/// 手里拿着的东西
enum HeldItem: Equatable {
    case food(Int)   // 种类编号，道具层决定画成什么
    case water
}

/// 身上的道具和状态效果。由 Pet 每帧填好，道具层只读。
struct PropState {
    /// 鼻涕泡半径（点），0 表示没有
    var snotBubble: CGFloat = 0
    /// 0 干净 … 1 很脏（污渍、苍蝇）
    var dirt: CGFloat = 0
    /// 0 没伤 … 1 伤得重（创可贴）
    var injury: CGFloat = 0
    var held: HeldItem?
    /// 洗澡泡泡 0…1
    var bathFoam: CGFloat = 0
    /// 身上的水滴 0…1
    var wet: CGFloat = 0
    /// 头上的生气符号 0…1
    var anger: CGFloat = 0
    /// 睡觉戴睡帽
    var nightcap = false
    /// 打架时的烟尘团强度 0…1，以及中心相对脚底的水平偏移（点）。只由打架双方中的一只来画
    var fightCloud: CGFloat = 0
    var fightCloudDX: CGFloat = 0
}

/// 头上的对话气泡
struct SpeechState {
    /// 已编码的文字（二进制 / 摩斯码 / Base64），人类读不懂
    var text: String
    /// 已经冒出来的字符数（逐字出现）
    var shown: Int
    /// 气泡出现了多久
    var age: Double
    /// 说话时的情绪 -3…3（生气时气泡变成锯齿边）
    var mood: Int
}

/// 某一帧的姿态。行为层每帧算出它，绘制器只读它。
/// 这是“行为”和“外形”之间唯一的接口。
struct PetPose {
    /// 朝向：1 向右，-1 向左，中间值是转身过程
    var facing: CGFloat = 1
    /// 侧身程度：0 正面，1 四分之三侧面（走路时）。转身经过正面时会自动回到 0
    var turn: CGFloat = 0
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1
    /// 以脚底为轴的倾斜（弧度）
    var tilt: CGFloat = 0
    /// 整体上下浮动（走路颠簸）
    var lift: CGFloat = 0
    var walkPhase: CGFloat = 0
    /// 0 站着，1 正在走
    var walkAmount: CGFloat = 0
    /// 视线方向，长度 0...1
    var look: CGVector = .zero
    /// 眨眼：1 睁开，0 闭上
    var eyeOpen: CGFloat = 1
    var expression: Expression = .normal
    /// 0 手放下，1 举起
    var armRaise: CGFloat = 0
    /// 手乱挥的幅度
    var armWiggle: CGFloat = 0
    /// 0 脚着地，1 腿悬空晃荡
    var dangle: CGFloat = 0
    /// 头晕星星的强度
    var dizzy: CGFloat = 0
    var grounded: Bool = true
    var time: Double = 0

    // MARK: 给逐帧动画用的原始状态
    var stance: Stance = .stand
    /// 正在做的整段动作，以及已经做了多久、总共多久
    var gesture: Gesture?
    var gestureTime: Double = 0
    var gestureDuration: Double = 0
    /// 正被鼠标拎着（等价于 stance == .dragged，保留给旧代码）
    var dragged = false
    /// 速度（点/秒，y 向上）
    var velocity: CGVector = .zero
    /// 走路速度（点/秒）和这次连续走了多久
    var moveSpeed: CGFloat = 0
    var moveTime: Double = 0
    /// 落地后过了多久
    var sinceLanded: Double = 99
    /// 想蹲多低：1 正常，越小蹲得越低（蓄力跳之类）
    var crouch: CGFloat = 1
    /// 正盯着某个东西（鼠标、另一只宠物、行为指定的目标），而不是随便瞟
    var watching = false

    // MARK: 道具和说话
    var props = PropState()
    var speech: SpeechState?

    // MARK: 显示
    /// 身体藏起来（比如打架时钻进烟尘团），道具和特效照画
    var hidden = false
    /// 脚下有没有影子（站在同伴头上、被背着时没有）
    var castsShadow = true
}
