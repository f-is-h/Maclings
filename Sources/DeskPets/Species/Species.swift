import CoreGraphics

/// 外形尺寸（单位：点，原点在脚底中心）
struct PetMetrics {
    /// 身体宽度
    var bodyWidth: CGFloat
    /// 脚底到头顶的总高度
    var height: CGFloat
    /// 眼睛中心离脚底的高度，用来算视线方向
    var eyeHeight: CGFloat
}

/// 性格：同一套行为，乘上不同的权重就是不同的性格
struct Personality {
    var walkSpeed: CGFloat
    var curiosity: Double
    var playfulness: Double
    var sociability: Double
    var adventurousness: Double
    /// 越大越容易困
    var sleepiness: Double
    /// 对单个行为的额外偏好，key 为行为 key
    var weights: [String: Double] = [:]

    func weight(_ key: String) -> Double { weights[key] ?? 1 }
}

/// 外形绘制器：只负责“画”，不关心行为。
/// 以后自定义形象只需要实现这个协议（或者写一个读取描述文件的通用实现）。
protocol PetRenderer {
    /// 坐标系：原点在脚底中心，y 轴向上
    func draw(in ctx: CGContext, pose: PetPose, metrics: PetMetrics)
    /// 这个物种会做的整段动作，以及每次做多久（秒）。一次性的动作上下限相同。
    var gestures: [Gesture: ClosedRange<Double>] { get }
}

extension PetRenderer {
    var gestures: [Gesture: ClosedRange<Double>] { [:] }
}

/// 一个物种 = 外形 + 尺寸 + 性格
struct PetSpecies {
    let id: String
    let displayName: String
    let metrics: PetMetrics
    let personality: Personality
    let renderer: PetRenderer
}

enum SpeciesRegistry {
    static let claude = PetSpecies(
        id: "claude",
        displayName: "Claude",
        metrics: ClaudeRenderer.metrics,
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
                      "gesture.spark": 0.6, "gesture.confetti": 0.5, "gesture.turnAround": 0.6]
        ),
        renderer: ClaudeRenderer()
    )

    static let codex = PetSpecies(
        id: "codex",
        displayName: "Codex",
        metrics: CodexRenderer.metrics,
        personality: Personality(
            walkSpeed: 85,
            curiosity: 0.9,
            playfulness: 1.4,
            sociability: 0.9,
            adventurousness: 1.4,
            sleepiness: 0.75,
            weights: ["chaseCursor": 1.2,
                      // 爱抱着电脑干活、爱蹦，偶尔才抱头
                      "gesture.laptop": 1.4, "gesture.happyHop": 1.3, "gesture.facepalm": 0.35]
        ),
        renderer: CodexRenderer()
    )

    static let all: [PetSpecies] = [claude, codex]
}
