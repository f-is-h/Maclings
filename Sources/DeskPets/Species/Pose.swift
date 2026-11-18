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
}
