import CoreGraphics

// 表情、站姿，以及行为层和绘制层之间的接口 PetPose。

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
    // MARK: 0.3.0：屏幕就是地形。原点（pos）的约定见每一项
    /// 攀岩：贴在竖直的墙上往上爬（屏幕左右边缘、窗口侧边）。facing 指向墙那一侧。
    /// 身体是竖直的（头朝上），正面朝墙、侧面对着观众；墙在 x = facing × metrics.bodyWidth / 2（身体靠墙那一侧的边），
    /// 原点仍是脚底中心（脚蹬在墙上），身体占 y = 0…height。两只手轮流往上够着抓墙、腿往上蹬（像攀岩）。
    /// 往上爬 / 往下爬看 velocity.dy，爬动的节奏看 moveTime；不动时贴着墙、手脚扒住。
    case climb
    /// 翻上去：爬到窗口侧边的顶上，手扒住边缘、撑起身子、腿翻上去，最后站在窗口顶上。
    /// 原点是窗口那个顶角（墙线和顶边的交点）；facing 指向窗口那一侧（要翻上去的方向）。
    /// 进度看 stanceProgress（0 还贴在墙上、头刚到边，1 已经站在顶上、脚底中心在 x = facing × bodyWidth / 2、y = 0）。
    case mantle
    /// 倒挂在天花板下面（菜单栏下沿）。原点仍是身体最低点；天花板在 y = metrics.height。
    /// 身体倒过来，手脚抓着天花板；横着荡过去时看 velocity.dx 和 moveTime。
    case hang
    /// 坐在窗口顶边上，腿垂到边下面晃。原点是屁股坐的那一点（就在边上），腿画在 y < 0。
    /// 腿在窗口前面（不裁剪）。
    case sitEdge
    /// 趴在窗口顶边上往下看窗口里面：身体平趴在边上（肚子贴着 y = 0），下巴搁在边上、两只手扒着边，
    /// 头只稍微探出去一点往下看（不要整个翻下去倒挂）；后面的腿翘起来轮流晃。原点是身体中心正下方的边上那一点，
    /// 头朝 facing 那边。眼睛往下看（看窗口里面）。整个身体在窗口前面（不裁剪）。
    case peekOver
    /// 站在边缘快掉下去了，手乱挥保持平衡（窗口突然缩小时）。facing 指向悬空那一侧。
    case teeter
    // MARK: 1.0.0：多桌面串门时的"门边探头"
    /// 门边探头：屏幕边是一道门框，宠物躲在门框外面，横过身子从门框边探出头来往屋里看（串门时用，见 Brain/SpaceVisits.swift）。
    /// - 原点：门框线（屏幕左右边）上、宠物脚下那条线上的一点。门框线 x = 0，脚底 y = 0
    ///   （上面那只叠着探头时停在半空，它的 y = 0 就是它停的高度）。
    /// - facing 指向屋里（屏幕里面）。身体主要在 x 的 −facing 一侧（门框外），上半身往屋里歪，
    ///   露出脑袋（两只眼睛靠前、看 pose.look）和一只扒着门框的手（挂载点 hand，在门框线上）。
    /// - stanceProgress：0 只露一点（脑袋边缘和一只眼睛）… 1 脑袋和一只手完全探出来。行为层按"先探一点 → 停一下 →
    ///   再探出多一点"推它，绘制器只按它摆（Clawd 按几档整格挪，Codex 连续插值）。
    /// - 绘制器画整只，门框外的部分也画：串门时屏幕边自然把它切开，门框外那半由原来桌面的舞台窗口画出来。
    /// - 两只一上一下叠着探头时，上面那只停的高度见 `PetMetrics.peekStackHeight`。
    case peekSide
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
    /// 走路的步子进度（圈数，一圈左右各迈一步），按走过的距离推进，见 `PetMetrics.gaitStep`
    var gaitPhase: CGFloat = 0
    /// 像素感：这一帧身体被往左挪了多少点（对齐到像素格，见 `PixelArt`）。
    /// 钉在屏幕上的东西（走路着地的脚）要往右补回这么多，不然每帧会抖一格。只在绘制时设置，行为层不用管
    var pixelShiftX: CGFloat = 0
    /// 像素感：这一帧的格子大小（点），0 表示没开。绘制器按它把描边加粗到至少一格，不然细线会被糊掉
    var pixelCell: CGFloat = 0
    /// 落地后过了多久
    var sinceLanded: Double = 99
    /// 想蹲多低：1 正常，越小蹲得越低（蓄力跳之类）
    var crouch: CGFloat = 1
    /// 正盯着某个东西（鼠标、另一只宠物、行为指定的目标），而不是随便瞟
    var watching = false

    /// 过渡站姿（比如 mantle）的进度 0…1
    var stanceProgress: CGFloat = 0
    /// climb 时爬的是窗口侧边：抱着窗口边往上蹭（像爬树）；false 时是屏幕边缘，只能攀岩
    var climbHug = false
    /// 攀爬是一下一下的：先伸手够下一个岩点（身子不动），再把身子拉上去。
    /// climbPhase：这一下的进度 0…1（< 0.5 伸手，≥ 0.5 拉身子）；-1 表示没在动（停着或者累了在歇）
    var climbPhase: CGFloat = -1
    /// 第几下（奇偶决定这一下动的是近处的手还是远处的手）
    var climbStep = 0
    /// 1 往上爬，-1 往下爬（停着时保留上一下的方向）
    var climbDir: CGFloat = 1
    /// 累了，扒在墙上歇口气
    var climbResting = false
    /// 这一下在动的那只手、另一只手抓着的高度（本地坐标 y）。停着时 climbHandY 是上一下动过的那只手
    var climbHandY: CGFloat = 0
    var climbOtherHandY: CGFloat = 0
    /// 屏幕边缘上的岩点（本地坐标 y，岩点钉在墙线上，宠物往上爬时它们相对宠物往下走）
    var climbHolds: [ClimbHold] = []

    // MARK: 道具和说话
    var props = PropState()
    var speech: SpeechState?

    // MARK: 显示
    /// 身体藏起来（比如打架时钻进烟尘团），道具和特效照画
    var hidden = false
    /// 脚下有没有影子（站在同伴头上、被背着时没有）
    var castsShadow = true
    /// 《创造亚当》v5：伸出去那只手臂朝对方额外倾斜多少（弧度，正数 = 亚当的手往上抬、上帝的手往下指）。
    /// 只给 App 图标的对角线构图用；App 里的场景恒为 0，两只指尖照约定在同一高度
    var creationTilt: CGFloat = 0
    /// 脚下那条边的斜率（dy/dx，本地坐标）：台前调度缩略图的顶边是斜的，影子跟着斜
    var groundSlope: CGFloat = 0
    /// 遮挡：这些矩形（宠物本地坐标）里的部分不画，用来表现"躲在窗口后面"
    var occluders: [CGRect] = []
}
