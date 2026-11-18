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

/// 有名字的整段动作（挥手、草裙舞、敲电脑……）。
/// 行为层只说“做哪个动作”，每个物种自己决定怎么画、能做哪些。
enum Gesture: String, CaseIterable {
    case wave, hula, dance, breakdance, desktop, laptop, lookAround, sway, point, turnAround
    case meditate, happyHop, excited, facepalm, think, idea, disappointed, spark, confetti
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
    /// 正在做的整段动作，以及已经做了多久、总共多久
    var gesture: Gesture?
    var gestureTime: Double = 0
    var gestureDuration: Double = 0
    /// 正被鼠标拎着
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
}
