import CoreGraphics
import Foundation

// 两只宠物一起做的事。每件事是一个会话（PairSession 子类），两边各执行一个 SessionAction 指向同一个会话。
// 会话只由发起方（a）推进，b 只看会话有没有结束；任何一方离开，会话结束，两边各自收场。

// MARK: - 通用

extension PairSession {
    /// 让两只都开始执行这个会话
    func begin(key: String, _ ctx: BrainContext) {
        guard let a, let b else { return }
        if key == "chat" { a.quietDown(60...150); b.quietDown(40...100) }
        a.brain.force(SessionAction(key: key, session: self), a, ctx)
        b.brain.force(SessionAction(key: key, session: self), b, ctx)
    }
}

/// 执行会话的行为
final class SessionAction: PetAction {
    let key: String
    let session: PairSession
    let boredomRelief = 0.15

    init(key: String, session: PairSession) {
        self.key = key
        self.session = session
    }

    func start(_ pet: Pet, _ ctx: BrainContext) { pet.stopWalking() }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard session.bothPresent else {
            session.endNote = "有一方离开（\(pet.name) 看到的）"
            session.end()
            return false
        }
        if pet === session.a {
            session.age += dt
            session.step(ctx, dt: dt)
        }
        return !session.ended
    }

    func stop(_ pet: Pet) {
        if !session.ended { session.endNote = "\(pet.name) 的行为被打断" }
        session.end()
        pet.resetActionState()
    }
}



// MARK: - 心理状态

enum Social {
    static func relationship(_ ctx: BrainContext, _ p: Pet, _ q: Pet) -> Relationship {
        ctx.store?.relationship(p.id, q.id) ?? Relationship()
    }

    static func updateRelationship(_ ctx: BrainContext, _ p: Pet, _ q: Pet, _ change: (inout Relationship) -> Void) {
        ctx.store?.updateRelationship(p.id, q.id) { r in
            let old = r
            change(&r)
            r = Relationship.damped(r, from: old)
        }
    }

    /// 打完架多久之内不会再动手（只会吵、会走开）
    static let fightCooldown: TimeInterval = 15 * 60
    /// 打完架多久之后才会主动去挑衅
    static let provokeCooldown: TimeInterval = 40 * 60

    /// 上次打架过去了多久（没打过：很久）
    static func sinceLastFight(_ ctx: BrainContext, _ p: Pet, _ q: Pet) -> TimeInterval {
        guard let t = relationship(ctx, p, q).lastFight else { return .infinity }
        return Date().timeIntervalSince(t)
    }

    /// 两只刚打过架、还在冷却期
    static func recentlyFought(_ ctx: BrainContext, _ p: Pet, _ q: Pet) -> Bool {
        sinceLastFight(ctx, p, q) < fightCooldown
    }

    static func mind(_ ctx: BrainContext, of p: Pet, toward q: Pet) -> MindState {
        let r = relationship(ctx, p, q)
        let careMood = p.memory?.mood ?? 0.3
        return MindState(affinity: r.affinity, grudge: r.grudge,
                         mood: clamp(careMood + p.moodBoost, -1, 1),
                         energy: p.needs.energy,
                         temper: p.memory?.traits.temper ?? 0.3,
                         sociability: p.personality.sociability)
    }

    /// 两只能不能开始一起做事（都在地上、都闲着、离得不远、在同一高度）
    static func canPair(_ p: Pet, _ q: Pet, maxDistance: CGFloat = 450) -> Bool {
        guard p !== q, p.isAlive, q.isAlive, p.session == nil, q.session == nil,
              p.canThink, q.canThink, !p.isSleeping, !q.isSleeping,
              p.support != .mount, q.support != .mount else { return false }
        // 对方正在做的事要能被打断
        let busy: Set<String> = ["chaseCursor", "jumpUp", "hopDown", "sleep", "sleepTogether", "care", "coolOff", "visitSpace", "stepBackIn"]
        if p.brain.current?.key == "coolOff" { return false }
        if let k = q.brain.current?.key, busy.contains(k) { return false }
        return abs(p.pos.x - q.pos.x) < maxDistance && abs(p.pos.y - q.pos.y) < 40
    }

    /// 面向对方
    static func face(_ p: Pet, _ q: Pet) {
        p.lookOverride = q.headPoint
        p.facingOverride = q.pos.x >= p.pos.x ? 1 : -1
    }
}

extension Social {
    /// 答应了邀请：开始一起做那件事
    static func startActivity(_ topic: Topic, initiator a: Pet, partner b: Pet, _ ctx: BrainContext) {
        var t = topic
        if t == .play || t == .none {
            t = [.piggyback, .stack, .imitate].randomElement()!
        }
        switch t {
        case .piggyback:
            PiggybackSession(rider: a, carrier: b).begin(key: "piggyback", ctx)
        case .stack:
            StackSession(climber: a, base: b).begin(key: "stack", ctx)
        case .imitate:
            ImitateSession(imitator: b, model: a).begin(key: "imitate", ctx)
        default:
            a.playGesture(.intent(.cheer))
            b.playGesture(.intent(.cheer))
            a.spawnHearts(1)
        }
    }
}
