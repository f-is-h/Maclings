// 整段动作的元数据：名字、稀有度档位、安静还是吵。
// 通用意图的写在这里；物种特写的由物种自己声明（`PetSpecies.specials`），好几个物种都会的在 `GestureCatalog.shared`。
// 查的时候一律走 `GestureCatalog`。

struct GestureInfo: Equatable {
    let zh: String
    let en: String
    let ja: String
    /// 稀有度档位。nil = 没定档：挑动作时按"普通"算（见 `effectiveTier`），不进冷却，运行日志也不记（说话、吃东西这类场景动作）
    var tier: GestureTier?
    /// 安静的动作：安静模式下闲着时只做这些
    var calm: Bool
    /// 吵的动作（有声音）：同一时间只允许一只做
    var noisy: Bool
    /// 困了更想做：闲置抽签的权重再乘 1 + (1 - 精力) × 这个数。0 = 不受影响
    var drowsyBoost: Double

    init(_ zh: String, _ en: String, _ ja: String, tier: GestureTier? = nil,
         calm: Bool = false, noisy: Bool = false, drowsyBoost: Double = 0) {
        self.zh = zh
        self.en = en
        self.ja = ja
        self.tier = tier
        self.calm = calm
        self.noisy = noisy
        self.drowsyBoost = drowsyBoost
    }

    /// 菜单 / 成长档案里显示的名字（跟随界面语言）
    var name: String { L(zh, en, ja) }

    /// 抽签、统计用的档位：没定档的按"普通"算
    var effectiveTier: GestureTier { tier ?? .normal }
}

extension Intent {
    /// 这个意图的名字和档位。故意不写 default：加了意图漏写这里就编译不过。
    /// 只有闲置时会随便做的（`idleFlourish`）定档
    var info: GestureInfo {
        switch self {
        case .wave: return GestureInfo("挥手", "Wave", "手をふる", tier: .normal)
        case .cheer: return GestureInfo("欢呼", "Cheer", "バンザイ", tier: .normal)
        case .excited: return GestureInfo("兴奋", "Excited", "わくわく", tier: .occasional)
        case .think: return GestureInfo("思考", "Think", "考える", tier: .common, calm: true)
        case .idea: return GestureInfo("想到了", "Idea", "ひらめいた", tier: .common, calm: true)
        case .lookAround: return GestureInfo("东张西望", "Look around", "きょろきょろ", tier: .common, calm: true)
        case .facepalm: return GestureInfo("捂脸", "Facepalm", "顔をおおう")
        case .sad: return GestureInfo("难过", "Sad", "しょんぼり")
        case .talk: return GestureInfo("说话", "Talk", "おしゃべり")
        case .laugh: return GestureInfo("大笑", "Laugh", "大笑い")
        case .angry: return GestureInfo("生气跺脚", "Stomp angrily", "怒ってじだんだ")
        case .punch: return GestureInfo("出拳", "Punch", "パンチ")
        case .hurt: return GestureInfo("被打中", "Get hit", "やられた")
        case .coverEars: return GestureInfo("捂耳朵", "Cover ears", "耳をふさぐ")
        case .eat: return GestureInfo("吃东西", "Eat", "もぐもぐ")
        case .drink: return GestureInfo("喝水", "Drink", "おみずを飲む")
        case .bathe: return GestureInfo("搓澡", "Scrub", "ごしごし洗う")
        case .shakeDry: return GestureInfo("甩干", "Shake dry", "ぶるぶる乾かす")
        case .yawn: return GestureInfo("打哈欠", "Yawn", "あくび", tier: .common, calm: true)
        case .stretch: return GestureInfo("伸懒腰", "Stretch", "のびのび", tier: .common, calm: true)
        case .sulk: return GestureInfo("生闷气", "Sulk", "ぷんすか")
        case .peekBack: return GestureInfo("偷偷回头看", "Peek back", "こっそり振り返る")
        case .confused: return GestureInfo("歪头不解", "Head tilt", "首をかしげる")
        case .scared: return GestureInfo("害怕发抖", "Tremble", "こわくてぷるぷる")
        case .peace: return GestureInfo("剪刀手", "Peace sign", "ピース")
        case .putOn: return GestureInfo("戴上", "Put on", "つける")
        case .takeOff: return GestureInfo("摘下", "Take off", "はずす")
        case .reclineReach: return GestureInfo("半躺伸手（亚当）", "Reclining reach (Adam)", "寝そべって手をのばす（アダム）")
        case .flyReach: return GestureInfo("飞来伸手（上帝）", "Flying reach (God)", "飛んで手をのばす（神さま）")
        }
    }
}
