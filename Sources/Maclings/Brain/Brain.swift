import Foundation

/// 思考时能看到的东西
struct BrainContext {
    let world: WorldModel
    let pets: [Pet]
    let quiet: Bool
    /// 长期记忆（关系要从这里读写）
    var store: MemoryStore? = nil
}

/// 一个候选行为及其打分
struct Candidate {
    let key: String
    var score: Double
    let make: () -> PetAction
}

/// 一个正在执行的行为
protocol PetAction: AnyObject {
    var key: String { get }
    /// 每秒消除多少无聊
    var boredomRelief: Double { get }
    func start(_ pet: Pet, _ ctx: BrainContext)
    /// 返回 false 表示做完了
    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool
    func stop(_ pet: Pet)
}

extension PetAction {
    var boredomRelief: Double { 0 }
    func stop(_ pet: Pet) { pet.resetActionState() }
}

/// 效用 AI：定期给所有候选行为打分，按分数加权随机挑一个。
/// 不是大模型，就是普通的打分函数。
final class Brain {
    private(set) var current: PetAction?
    private var currentScore = 0.0
    private var cooldown = 0.5

    /// 被外界打断（被拎起、吓到、摔晕）
    func cancel(_ pet: Pet, file: String = #fileID, line: Int = #line) {
        guard let c = current else { return }
        if Brain.logging {
            print(String(format: "%8.1f", pet.age), pet.species.id, "✋ 打断 \(c.key)（\(file):\(line)）")
            fflush(stdout)
        }
        current = nil
        c.stop(pet)
        cooldown = 0.4
    }

    /// 强制执行某个行为（右键菜单用）
    func force(_ action: PetAction, _ pet: Pet, _ ctx: BrainContext) {
        start(Candidate(key: action.key, score: 2, make: { action }), pet, ctx)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) {
        if let a = current, !a.update(pet, ctx, dt: dt), current === a {
            current = nil
            a.stop(pet)
            cooldown = .random(in: 0.3...1.0)
        }

        cooldown -= dt
        guard cooldown <= 0, pet.canThink else { return }
        cooldown = 0.8

        // 先做排着队的反应（比如爬完墙再戴睡帽）
        if current == nil, !pet.busyForReaction, !pet.isSleeping, let r = pet.takePendingReaction() {
            start(Candidate(key: r.key, score: 2, make: { r.make(pet) }), pet, ctx)
            return
        }

        var cands = Behaviors.propose(pet, ctx)
        for i in cands.indices {
            // 性格权重 + 一点随机扰动，避免每次都做同样的事
            cands[i].score *= pet.personality.weight(cands[i].key) * .random(in: 0.85...1.15)
        }
        cands.removeAll { $0.score <= 0.01 }
        guard !cands.isEmpty else { return }

        if let cur = current {
            // 正在做事时，只有出现明显更想做的事才切换
            guard let best = cands.max(by: { $0.score < $1.score }),
                  best.key != cur.key,
                  best.score > currentScore * 1.35 + 0.25 else { return }
            start(best, pet, ctx)
        } else {
            // 分数做三次方再加权随机：高分大概率被选中，低分偶尔也有机会
            let weights = cands.map { pow($0.score, 3) }
            let total = weights.reduce(0, +)
            var r = Double.random(in: 0..<total)
            var chosen = cands[0]
            for (c, w) in zip(cands, weights) {
                if r < w { chosen = c; break }
                r -= w
            }
            start(chosen, pet, ctx)
        }
    }

    private func start(_ c: Candidate, _ pet: Pet, _ ctx: BrainContext) {
        if let old = current {
            current = nil
            old.stop(pet)
        }
        let a = c.make()
        current = a
        currentScore = c.score
        a.start(pet, ctx)
        // 档案计数：只累加，不写日志、不推偏好（见 PetMemory.noteBehavior）
        pet.memory?.noteBehavior(a.key)
        if Brain.logging {
            let g = pet.gesture.map { " \($0.name) \(String(format: "%.1fs", pet.gestureDuration))" } ?? ""
            print(String(format: "%8.1f", pet.age), pet.species.id, a.key + g)
            fflush(stdout)
        }
    }

    /// MACLINGS_LOG=1 时把每次选中的行为打印出来，调试用（只在 debug 编译里认；运行日志 RunLog 不受影响）
    #if DEBUG
    static let logging = DevEnv.has("MACLINGS_LOG")
    #else
    static let logging = false
    #endif
}
