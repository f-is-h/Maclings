import CoreGraphics

// 道具、减速方式、岩点、对话气泡的状态。

/// 手里拿着的东西
enum HeldItem: Equatable {
    case food(Int)   // 种类编号，道具层决定画成什么
    case water
    /// 扇子（热的时候扇风）
    case fan
    /// 天线（断网时举着找信号）；found 是刚找到信号
    case antenna(found: Bool)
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
    /// 戴上 / 收起的过程（0 没戴 … 1 戴好）。由 Pet 按上面那几个开关慢慢推：先从手里掏出来，再挪到戴的位置；
    /// 收起来倒着走一遍。nil 表示没人管（快照），直接按开关画
    var nightcapOn: CGFloat?
    var sunglassesOn: CGFloat?
    var scarfOn: CGFloat?
    var umbrellaOn: CGFloat?
    /// 手里的东西刚掏出来：0 … 1（从小变大地冒出来）
    var heldIn: CGFloat?
    /// 刚放下 / 收起来的东西：还在手里缩小着收回去（1 → 0）
    var heldAway: HeldItem?
    var heldAwayT: CGFloat = 0
    /// 戴的东西现在画到几成
    func level(_ on: Bool, _ p: CGFloat?) -> CGFloat { p ?? (on ? 1 : 0) }
    /// 手脚的颜色（剪刀手的手指用），由 Pet 按物种填；快照里没填就是白色
    var handColor: CGColor?
    /// 天气换装：下雨举伞、晴天热戴墨镜、冷了围围巾
    var umbrellaUp = false
    var sunglasses = false
    var scarf = false
    /// 身边飘的雪花（0 没有 … 1 大雪）
    var snowfall: CGFloat = 0
    /// 堆雪人：0 没有 … 1 堆好了；snowmanDX 是雪人相对脚底的水平位置
    var snowman: CGFloat = 0
    var snowmanDX: CGFloat = 0
    /// 雪人的脑袋不在身子上、还拿在手里 / 举在头上时，脑袋底部在哪（本地坐标，由行为按挂载点算好）；nil 就放在身子上
    var snowmanHeadAt: CGPoint?
    /// 滚雪球时大球转了多少（弧度），画球上的几粒雪渣跟着转
    var snowmanSpin: CGFloat = 0
    /// 涂鸦（0.5.0）：画到哪了 0 没有 … 1 画完；doodleFade 1 清楚 … 0 擦掉了；
    /// doodleDX 是涂鸦中心相对脚底的水平位置，doodleKind 画什么（`Doodle`），doodleColor 蜡笔颜色
    var doodle: CGFloat = 0
    var doodleFade: CGFloat = 1
    var doodleDX: CGFloat = 0
    var doodleKind = 0
    var doodleColor: UInt32 = 0xe5484d
    /// 《创造亚当》的红斗篷（1.0.0）：鼓起来的一大团，像贝壳一样从背后把身子包住，里面挤着几个小天使。
    /// 按挂载点的身体框和朝向画在身体后面，开口朝 facing。cloakOn 是展开的过程（0 收着 … 1 鼓满），由 Pet 按开关慢慢推；nil 直接按开关画
    var cloak = false
    var cloakOn: CGFloat?
    /// 《创造亚当》v3：半躺时身后那道土坡（按挂载点 seat 画）不画。App 图标自己画整片山坡时用
    var seatHidden = false
    /// 指尖之间放电（1.0.0）：0 没有 … 1 最亮。从这一只的 hand 一直劈到 zapTo（本地坐标，行为层按另一只的指尖算好）。
    /// 只由两只里的一只来画，由会话每帧维持，没人维持就在 Pet.settleTransientProps 里很快消掉
    var zap: CGFloat = 0
    var zapTo: CGPoint?
    /// 打架时的烟尘团强度 0…1，以及中心相对脚底的水平偏移（点）。只由打架双方中的一只来画
    var fightCloud: CGFloat = 0
    var fightCloudDX: CGFloat = 0
    /// 烟尘里伸出来的手脚颜色（打架双方各自的颜色，空就用白色）
    var fightLimbs: [CGColor] = []
    /// 降落伞：0 收着，1 完全打开。伞挂在头顶上方，绳子连到两只手
    var parachute: CGFloat = 0
    /// 从高处落下时用什么减速（parachute 字段是它打开的程度）
    var fallGear: FallGear = .parachute
    /// 累了（体力快用完）：0 不累 … 1 快撑不住（冒汗、喘气）
    var tired: CGFloat = 0
    /// 头顶那团喘气白雾现在有多明显（0 … 1）。由宠物每帧慢慢推近目标值，绘制器只乘上它：
    /// 该不该喘的条件哪怕来回跳一两帧，画面上也只是淡一点，不会一帧亮一帧灭
    var pant: CGFloat = 0
    /// 白雾跟着的头顶位置和朝向（本地坐标），由宠物每帧平滑地追过去。
    /// 白雾飘在空中，不该跟着脑袋的小动作抖（Clawd 喘气的原版帧里脑袋每零点几秒挪一格，白雾跟着左右跳就像在闪）；
    /// 转身时也是从一边滑到另一边。快照里不给就直接用当前的头顶和朝向
    var pantAt: CGPoint?
    var pantFacing: CGFloat?
    /// 喘气、汗珠往下滑的进度（圈数），由宠物每帧按当前快慢累加。
    /// 不能在绘制器里写成 time × 随"累"变的速率：累一变（恢复体力时每帧都在变），相位就跳 time × Δ速率，
    /// 跑了一刻钟以后每帧能跳半圈，白雾一帧大一帧小，就是"极快地闪"。快照里不给就按 time 算（快照里累是固定的）
    var pantClock: Double?
    var sweatClock: Double?
}

/// 从高处落下时的减速方式。通用的两种道具（降落伞、雨伞）每个物种都能用；
/// skirt（草裙鼓成伞）、flap（扑腾手臂）是物种自己的，绘制器在 fallGears 里声明会哪些
enum FallGear: String, CaseIterable {
    case parachute, umbrella, skirt, flap
    /// 打开后最快往下掉多快（点/秒）
    var terminal: CGFloat {
        switch self {
        case .parachute: return 70
        case .umbrella: return 120
        case .skirt: return 95
        case .flap: return 140
        }
    }
}

/// 墙上的一个岩点
struct ClimbHold {
    /// 本地坐标 y（中心）
    var y: CGFloat
    /// 颜色编号（按岩点在屏幕上的位置算，爬的时候不会变）
    var tint: Int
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
