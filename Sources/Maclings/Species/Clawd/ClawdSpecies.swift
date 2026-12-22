import CoreGraphics

// Clawd 这个物种的全部数据：性格、偏好、声线、文字、家的样子。画法在 ClawdRenderer。
// 物种 id 是 "claude"（1.0.0 之前这只叫 Claude）：它存在用户的宠物档案和网站素材的路径里，不能改。
extension SpeciesRegistry {
    static let clawd = PetSpecies(
        id: "claude",
        displayName: "Clawd",
        metrics: ClawdRenderer.metrics,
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
        renderer: ClawdRenderer(),
        // 圆润、软糯、偏低一点
        voice: Voice(pitch: 440, brightness: 0.25, wobble: 0.45, tempo: 0.9),
        script: .morse,
        // 暖色木门、奶油色门牌上一个橙色方块头像，门边吊一盆开橙花的小盆栽
        home: HomeStyle(door: 0xc9825a, doorDark: 0x7a3f22, plate: 0xf0d9b5, face: .init(rows: [
            "..oooooooo..",
            "..ookookoo..",
            "ooookookoooo",
            "oooooooooooo",
            "..oooooooo..",
            "..oooooooo..",
        ], palette: ["o": 0xd97757, "k": 0x0c0e2b]), charm: .flowerPot),
        menuBarIcon: "k",
        starter: true,
        owner: "Anthropic",
        specials: clawdSpecials
    )

    /// 只有 Clawd 会的特写（会不会做、多久由 ClawdRenderer.gestures 声明）
    private static let clawdSpecials: [String: GestureInfo] = [
        "breakdance": GestureInfo("霹雳舞", "Breakdance", "ブレイクダンス", tier: .rare),
        "confetti": GestureInfo("撒彩带", "Confetti", "紙ふぶき", tier: .uncommon),
        "dance": GestureInfo("跳舞", "Dance", "ダンス", tier: .occasional),
        "desktop": GestureInfo("敲台式电脑", "Type on desktop", "デスクトップPCをカタカタ", tier: .normal, calm: true),
        "hula": GestureInfo("草裙舞", "Hula", "フラダンス", tier: .uncommon),
        "meditate": GestureInfo("打坐", "Meditate", "めいそう", tier: .normal, calm: true, drowsyBoost: 2),
        "point": GestureInfo("指一指", "Point", "ゆびさし", tier: .normal),
        "spark": GestureInfo("冒火花", "Sparks", "ぱちぱち火花", tier: .uncommon),
        "sway": GestureInfo("摇摆", "Sway", "ゆらゆら", tier: .normal, calm: true),
        "turnAround": GestureInfo("转身", "Turn around", "くるっと回る", tier: .normal),
        "tapFoot": GestureInfo("不耐烦地点脚", "Impatient foot tap", "いらいら足ぶみ", tier: .normal),
        "kick": GestureInfo("踢一脚", "Kick", "ひとけり", tier: .occasional),
        "march": GestureInfo("踏步", "March", "足ぶみ", tier: .occasional),
        "tiptoe": GestureInfo("踮脚张望", "Tiptoe peek", "つま先立ちでのぞく", tier: .normal),
        "paw": GestureInfo("刨地", "Paw the ground", "地面をほりほり", tier: .occasional),
    ]
}
