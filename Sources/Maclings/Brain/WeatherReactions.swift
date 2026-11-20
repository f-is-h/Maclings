import CoreGraphics
import Foundation

// 对真实天气的反应。换装（伞、墨镜、围巾）由 Pet.applyWeather 每帧决定，这里只放需要整段动作的：
// 下雪时在旁边堆个雪人；热天偶尔推推墨镜（用通用意图，不会的物种跳过）。

/// 堆雪人：站定，雪人从下往上堆起来，堆好后欢呼一下、看一会儿，然后慢慢化掉
final class SnowmanAction: PetAction {
    let key = "snowman"
    private var t = 0.0
    private let build = Double.random(in: 5...7)
    private let admire = Double.random(in: 4...6)
    private var cheered = false

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.props.snowmanDX = pet.facing.target * pet.metrics.bodyWidth * 0.85
        pet.props.snowman = 0
        pet.systemCooldown(key, 300...600)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard pet.isGrounded, Weather.shared.snowing || t > build else { return false }
        t += dt
        if t < build {
            pet.props.snowman = CGFloat(t / build)
            // 一边堆一边小动作（拍一拍）
            if pet.gestureDone, Int(t * 2) % 3 == 0 { pet.playGesture(.intent(.think)) }
        } else {
            pet.props.snowman = 1
            if !cheered { cheered = true; pet.stopGesture(); pet.playGesture(.intent(.cheer)) }
        }
        return t < build + admire
    }

    func stop(_ pet: Pet) {
        pet.props.snowman = 0
        pet.resetActionState()
    }
}

extension Behaviors {
    static func weatherCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard pet.isGrounded, pet.props.held == nil else { return [] }
        var out: [Candidate] = []
        if Weather.shared.snowing && pet.systemReady("snowman") && pet.age > 20 {
            out.append(Candidate(key: "snowman", score: 0.45 * pet.personality.weight("snowman")) { SnowmanAction() })
        }
        return out
    }
}
