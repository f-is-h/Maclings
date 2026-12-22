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
    /// 门边探头：屏幕边是一道门框，宠物躲在门框外面，横过身子从门框边探出头来往屋里看（串门时用，见 Spaces.swift）。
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
    case peace         // 比剪刀手（截图时）
    case putOn         // 从身边拿起东西举到头上戴好（帽子、墨镜、围巾）
    case takeOff       // 从头上摘下来放回身边
    // 1.0.0：致敬米开朗基罗《创造亚当》的两个角色（双宠场景 CreationSession 用，见 Brain/Creation.swift）。
    // 两只站在同一块平台上，行为层只能左右挪，所以伸出去那只手的指尖高度是跨物种的约定，
    // 新物种照这个数做，两只才能指尖对指尖（Clawd 按 3 点一格取整，正好落在格子中间）：
    // - reclineReach：指尖 hand 在脚底原点上方 reclineTipHeight（49.5 点，v4），朝 facing 那边伸出去。
    //   v3 起亚当是顺着一道坡斜躺的（脚在前面的地上、屁股和胳膊肘在坡上），坡按挂载点 seat 由道具层画；没有 seat 的物种就坐在平地上
    // - flyReach：指尖在 flyTipHeight（49.5 点，v4），和半躺的一样高（原画里两根手指在同一高度、两臂几乎水平地对着伸）
    // 两个都是"摆好就一直保持"：开头一小段动画摆姿势，之后循环保持动作（呼吸、眨眼），放完了也照样保持，由行为层 stopGesture 收。
    /// 亚当：往后半躺、一只胳膊肘撑着地、一条腿曲起膝盖，朝 facing 那边懒懒地伸出一只手，手腕软软地垂着
    case reclineReach
    /// 上帝：离地飞起来（原点仍是脚底在地面上的那一点），身子几乎横着朝 facing 那边飞，使劲伸直一只手、食指笔直地指出去
    case flyReach

    /// 闲着没事时可以随便做一段的（其余的只在特定场景由行为层指定）
    var idleFlourish: Bool {
        switch self {
        case .wave, .cheer, .excited, .think, .idea, .lookAround, .stretch, .yawn: return true
        default: return false
        }
    }

    /// 《创造亚当》的两个指尖高度约定（点，脚底原点往上），见上面 reclineReach / flyReach 的说明
    static let reclineTipHeight: CGFloat = 49.5
    static let flyTipHeight: CGFloat = 49.5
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

    /// 菜单 / 成长档案里显示的名字（跟随界面语言）
    var displayName: String {
        let n = name
        // 通用意图
        switch n {
        case "wave": return L("挥手", "Wave", "手をふる")
        case "cheer": return L("欢呼", "Cheer", "バンザイ")
        case "excited": return L("兴奋", "Excited", "わくわく")
        case "think": return L("思考", "Think", "考える")
        case "idea": return L("想到了", "Idea", "ひらめいた")
        case "lookAround": return L("东张西望", "Look around", "きょろきょろ")
        case "facepalm": return L("捂脸", "Facepalm", "顔をおおう")
        case "sad": return L("难过", "Sad", "しょんぼり")
        case "talk": return L("说话", "Talk", "おしゃべり")
        case "laugh": return L("大笑", "Laugh", "大笑い")
        case "angry": return L("生气跺脚", "Stomp angrily", "怒ってじだんだ")
        case "punch": return L("出拳", "Punch", "パンチ")
        case "hurt": return L("被打中", "Get hit", "やられた")
        case "coverEars": return L("捂耳朵", "Cover ears", "耳をふさぐ")
        case "peace": return L("剪刀手", "Peace sign", "ピース")
        case "putOn": return L("戴上", "Put on", "つける")
        case "takeOff": return L("摘下", "Take off", "はずす")
        case "eat": return L("吃东西", "Eat", "もぐもぐ")
        case "drink": return L("喝水", "Drink", "おみずを飲む")
        case "bathe": return L("搓澡", "Scrub", "ごしごし洗う")
        case "shakeDry": return L("甩干", "Shake dry", "ぶるぶる乾かす")
        case "yawn": return L("打哈欠", "Yawn", "あくび")
        case "stretch": return L("伸懒腰", "Stretch", "のびのび")
        case "sulk": return L("生闷气", "Sulk", "ぷんすか")
        case "peekBack": return L("偷偷回头看", "Peek back", "こっそり振り返る")
        case "confused": return L("歪头不解", "Head tilt", "首をかしげる")
        case "scared": return L("害怕发抖", "Tremble", "こわくてぷるぷる")
        case "reclineReach": return L("半躺伸手（亚当）", "Reclining reach (Adam)", "寝そべって手をのばす（アダム）")
        case "flyReach": return L("飞来伸手（上帝）", "Flying reach (God)", "飛んで手をのばす（神さま）")
        // 物种特写
        case "breakdance": return L("霹雳舞", "Breakdance", "ブレイクダンス")
        case "confetti": return L("撒彩带", "Confetti", "紙ふぶき")
        case "dance": return L("跳舞", "Dance", "ダンス")
        case "desktop": return L("敲台式电脑", "Type on desktop", "デスクトップPCをカタカタ")
        case "hula": return L("草裙舞", "Hula", "フラダンス")
        case "laptop": return L("敲笔记本", "Type on laptop", "ノートPCをカタカタ")
        case "meditate": return L("打坐", "Meditate", "めいそう")
        case "point": return L("指一指", "Point", "ゆびさし")
        case "spark": return L("冒火花", "Sparks", "ぱちぱち火花")
        case "sway": return L("摇摆", "Sway", "ゆらゆら")
        case "turnAround": return L("转身", "Turn around", "くるっと回る")
        case "tapFoot": return L("不耐烦地点脚", "Impatient foot tap", "いらいら足ぶみ")
        case "kick": return L("踢一脚", "Kick", "ひとけり")
        case "march": return L("踏步", "March", "足ぶみ")
        case "tiptoe": return L("踮脚张望", "Tiptoe peek", "つま先立ちでのぞく")
        case "paw": return L("刨地", "Paw the ground", "地面をほりほり")
        case "guitar": return L("弹电吉他", "Play electric guitar", "エレキギターをひく")
        default: return n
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
    /// 另一只手（倒挂、拉降落伞绳、捂耳朵这类要用两只手的场合）
    var otherHand: CGPoint
    /// 被背的同伴脚底放的位置
    var back: CGPoint
    /// 身体主体的矩形
    var body: CGRect
    /// 1.0.0《创造亚当》v3：半躺时身子靠着的坡面，从后往前一串点（脚底原点、y 向上）。道具层按它在身后画一道土坡；nil = 没有坡
    var seat: [CGPoint]? = nil
    /// 围巾围在哪：中心是脖子，宽是围巾那一圈的宽度（高度不用）。nil = 按 face 和 body 估（脸下面、身体那么宽）。
    /// 身子歪着、脑袋和身体错开的姿势（门边探头的 Codex）按身体框估会横出去一大截，由绘制器给
    var neck: CGRect? = nil
}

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
