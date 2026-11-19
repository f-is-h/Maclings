import CoreGraphics
import Foundation

// 对电脑状态的反应（数据来自 SystemMonitor）：CPU 忙 → 热得扇风冒汗；内存紧 → 挤成一团；断网 → 举着天线找信号。
// 都是闲着时的候选，带冷却，不会一直做。

/// 热：原地掏出扇子扇风，隔一会儿冒一滴汗
final class HotAction: PetAction {
    let key = "hot"
    private var t = 0.0
    private var nextSweat = 0.4
    private let duration = Double.random(in: 5...8)

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.props.held = .fan
        pet.spawnSweat()
        pet.systemCooldown(key, 40...90)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if t > nextSweat { pet.spawnSweat(); nextSweat = t + .random(in: 1.2...2.2) }
        return t < duration
    }

    func stop(_ pet: Pet) {
        if case .fan? = pet.props.held { pet.props.held = nil }
        pet.resetActionState()
    }
}

/// 内存紧：跑到同伴身边挤在一起（没有同伴就缩到屏幕角落），缩着发抖
final class CrampedAction: PetAction {
    let key = "cramped"
    private var t = 0.0
    private var arrived = false
    private let target: CGFloat

    init(target: CGFloat) { self.target = target }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.walk(to: target, speed: 1.4)
        pet.systemCooldown(key, 60...120)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if !arrived {
            if pet.walkArrived || t > 6 {
                arrived = true
                t = 0
                pet.stopWalking()
                pet.playGesture(.intent(.scared))
                pet.spawnSweat()
            }
            return true
        }
        if pet.gestureDone && t < 4 { pet.playGesture(.intent(.scared)) }
        return t < 4.5
    }
}

/// 断网：举着天线慢慢走来走去找信号，左右张望；网回来了就开心地跳一下
final class SearchSignalAction: PetAction {
    let key = "offline"
    private var t = 0.0
    private var nextMove = 0.0
    private var found = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.props.held = .antenna(found: false)
        pet.systemCooldown(key, 50...100)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if found > 0 {
            found += dt
            return found < 1.6
        }
        if SystemMonitor.shared.status.online {
            // 找到信号了
            found = 0.001
            pet.stopWalking()
            pet.props.held = .antenna(found: true)
            pet.hop(vy: 260, vx: 0)
            pet.sound(.happy, intensity: 0.6)
            return true
        }
        if t > nextMove {
            let r = pet.walkableRange(ctx.world)
            let x = min(r.upperBound, max(r.lowerBound, pet.pos.x + .random(in: -160...160)))
            pet.walk(to: x, speed: 0.5)
            nextMove = t + .random(in: 2.5...4.5)
        }
        return t < 12
    }

    func stop(_ pet: Pet) {
        if case .antenna? = pet.props.held { pet.props.held = nil }
        pet.resetActionState()
    }
}

extension Pet {
    /// 对电脑状态的反应各自的冷却（用 talkReadyAt 同样的思路：到点之前不再选）
    func systemCooldown(_ key: String, _ range: ClosedRange<Double>) {
        systemReadyAt[key] = Date().addingTimeInterval(.random(in: range))
    }

    func systemReady(_ key: String) -> Bool { Date() >= (systemReadyAt[key] ?? .distantPast) }
}

extension Behaviors {
    /// 电脑状态的候选行为
    static func systemCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard pet.isGrounded, pet.props.held == nil else { return [] }
        let s = SystemMonitor.shared.status
        let p = pet.personality
        var out: [Candidate] = []
        if s.hot && pet.systemReady("hot") {
            // 越忙越热；Clawd 话多爱动，热得更明显（由性格权重控制，不判断物种）
            let heat = min(1, (s.cpu - 0.8) / 0.2)
            out.append(Candidate(key: "hot", score: (0.35 + 0.5 * heat) * p.weight("hot")) { HotAction() })
        }
        if s.memory > 0 && pet.systemReady("cramped") {
            let r = pet.walkableRange(ctx.world)
            var x = pet.pos.x < (r.lowerBound + r.upperBound) / 2 ? r.lowerBound + 20 : r.upperBound - 20
            if let other = ctx.pets.first(where: { $0 !== pet && $0.isGrounded && abs($0.pos.y - pet.pos.y) < 30 }) {
                let side: CGFloat = pet.pos.x < other.pos.x ? -1 : 1
                x = other.pos.x + side * pet.metrics.bodyWidth * 0.75
            }
            out.append(Candidate(key: "cramped", score: (s.memory == 2 ? 0.7 : 0.3) * p.weight("cramped")) { CrampedAction(target: x) })
        }
        if !s.online && pet.systemReady("offline") {
            out.append(Candidate(key: "offline", score: 0.5 * p.weight("offline")) { SearchSignalAction() })
        }
        return out
    }
}
