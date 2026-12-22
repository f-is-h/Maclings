import CoreGraphics

// 整段动作：通用意图 Intent 和物种特写。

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
