import CoreGraphics

// Codex 这个物种的全部数据：性格、偏好、声线、文字、家的样子。画法在 CodexRenderer。
extension SpeciesRegistry {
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
        home: HomeStyle(door: 0x7184ad, doorDark: 0x2e3a5c, plate: 0xc6d6f2, face: .init(rows: [
            ".....bbbbbbbbbb.....",
            "...bbbbbbbbbbbbbb...",
            "..bbbbbbbbbbbbbbbb..",
            ".bbbbbbbbbbbbbbbbbb.",
            "bbbbssssssssssssbbbb",
            "bbbbssssssssssssbbbb",
            "bbbbsseesssseessbbbb",
            "bbbbsseesssseessbbbb",
            "bbbbssssssssssssbbbb",
            "bbbbssssssssssssbbbb",
            "bbbbbbbbbbbbbbbbbbbb",
            "bbbbbbbbbbbbbbbbbbbb",
            ".bbbbbbbbbbbbbbbbbb.",
            "..bbbbbbbbbbbbbbbb..",
            "...bbbbbbbbbbbbbb...",
            ".....bbbbbbbbbb.....",
        ], palette: ["b": 0x5b7be8, "s": 0x1d2556, "e": 0x9ff0ff], cell: 0.5), charm: .antenna),
        menuBarIcon: "x",
        starter: true,
        owner: "OpenAI"
    )
}
