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

// MARK: - 对话

final class ChatSession: PairSession {
    private enum Phase {
        case approach
        case speaking(Pet)
        case pause(next: Pet, utterance: Utterance?, wait: Double)
        case done
    }

    private var phase: Phase = .approach
    private var context: ChatContext
    private var turn = 0
    private var seed: Utterance?
    private var pendingOutcome: Consequence = .none
    private(set) var quarrel = false
    // 正在说的那句
    private var current: Utterance?
    private var text = ""
    private var script: Script = .binary
    private var speakTime = 0.0
    private var speakDuration = 1.0

    /// seed：开场白已经定好（比如被抢了吃的，第一句一定是抱怨）
    init(_ speaker: Pet, _ listener: Pet, context: ChatContext, seed: Utterance? = nil) {
        self.context = context
        self.seed = seed
        super.init(speaker, listener)
    }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let a, let b else { end(); return }
        if age > 45 { finish(ctx, .endChat); return }
        Social.face(a, b)
        Social.face(b, a)

        switch phase {
        case .approach:
            let gap = abs(b.pos.x - a.pos.x)
            if gap > 80 && age < 6 {
                a.walk(to: b.pos.x - (b.pos.x > a.pos.x ? 70 : -70), speed: 1.1)
            } else {
                a.stopWalking()
                Social.updateRelationship(ctx, a, b) { $0.chats += 1 }
                let first = seed ?? Dialogue.opener(Social.mind(ctx, of: a, toward: b), context: context)
                say(first, by: a, to: b, ctx)
            }

        case .speaking(let speaker):
            let listener = speaker === a ? b : a
            speakTime += dt
            if var sp = speaker.speech {
                sp.age += dt
                let reveal = min(1, speakTime / max(0.3, speakDuration * 0.85))
                sp.shown = Int(Double(text.count) * reveal)
                speaker.speech = sp
            }
            // 说完后留一点时间给对方"读"
            if speakTime > speakDuration + 0.9 {
                speaker.speech = nil
                if finalLine {
                    // 带后果的最后一句说完了：执行后果
                    finish(ctx, pendingOutcome)
                } else {
                    hear(by: listener, from: speaker, ctx)
                }
            }

        case .pause(let next, let u, let wait):
            if age > wait {
                if let u {
                    say(u, by: next, to: next === a ? b : a, ctx)
                } else {
                    finish(ctx, pendingOutcome)
                }
            }

        case .done:
            break
        }
    }

    /// 说一句：编码成字节 → 写成文字 → 冒气泡、念出来、记进翻译器
    private func say(_ said: Utterance, by speaker: Pet, to listener: Pet, _ ctx: BrainContext) {
        // 同一个意思每次说法不同
        var rng = SystemRandomNumberGenerator()
        let u = said.varied(using: &rng)
        let bytes = Language.encode(u)
        script = speaker.species.script
        text = Language.write(bytes, in: script)
        current = u
        speakTime = 0
        let voiced = SoundEngine.shared.speak(bytes, voice: speaker.species.voice, mood: u.mood, pan: speaker.screenPan)
        speakDuration = max(voiced, Double(text.count) * 0.04 + 0.6)
        speaker.speech = SpeechState(text: text, shown: 0, age: 0, mood: u.mood)
        speaker.playGesture(.intent(.talk))
        if quarrel || u.mood <= -2 { speaker.props.anger = 1 }
        ChatLog.shared.append(.init(date: Date(), speaker: speaker.name, listener: listener.name, text: text,
                                    script: script,
                                    translation: Language.translate(u, speaker: speaker.name, listener: listener.name)))
        speaker.remember(.chatted(with: listener.id, act: "\(u.act)"))
        turn += 1
        phase = .speaking(speaker)
    }

    /// 听：只拿到对方写出来的文字，自己解码，再决定怎么回
    private func hear(by listener: Pet, from speaker: Pet, _ ctx: BrainContext) {
        guard let bytes = Language.read(text, in: script), let heard = Language.decode(bytes) else {
            // 没听懂（理论上不会发生）
            listener.playGesture(.intent(.confused))
            phase = .pause(next: listener, utterance: nil, wait: age + 1)
            pendingOutcome = .endChat
            return
        }
        let im = Dialogue.impact(of: heard)
        listener.moodBoost += im.mood
        Social.updateRelationship(ctx, listener, speaker) { r in
            r.affinity += im.affinity
            r.grudge += im.grudge
        }
        // 听到的反应
        if heard.mood <= -2 { listener.props.anger = max(listener.props.anger, 0.6) }
        if heard.act == .compliment || heard.act == .forgive { listener.spawnHearts(1) }
        if heard.act == .laugh || heard.act == .cheer { listener.playGesture(.intent(.laugh)) }

        let reply = Dialogue.reply(to: heard, as: Social.mind(ctx, of: listener, toward: speaker), turn: turn)
        if reply.consequence == .quarrel && !quarrel {
            quarrel = true
            Social.updateRelationship(ctx, listener, speaker) { $0.quarrels += 1 }
            listener.remember(.quarreled(with: speaker.id))
            speaker.remember(.quarreled(with: listener.id))
        }
        switch reply.consequence {
        case .none, .quarrel:
            if let u = reply.utterance, turn < 8 {
                phase = .pause(next: listener, utterance: u, wait: age + 0.35)
            } else {
                pendingOutcome = .endChat
                phase = .pause(next: listener, utterance: nil, wait: age + 0.3)
            }
        default:
            // 有后果的回答：先把这句说完，再执行后果
            pendingOutcome = reply.consequence
            phase = .pause(next: listener, utterance: reply.utterance, wait: age + 0.35)
            if reply.utterance != nil { finalLine = true }
        }
    }

    /// 最后一句说完就执行后果
    private var finalLine = false

    override func end() {
        a?.speech = nil
        b?.speech = nil
        super.end()
    }

    private func finish(_ ctx: BrainContext, _ outcome: Consequence) {
        guard let a, let b else { end(); return }
        phase = .done
        end()
        Social.apply(outcome, between: a, b, ctx)
    }

}

extension Social {
    /// 执行对话的后果
    static func apply(_ outcome: Consequence, between a: Pet, _ b: Pet, _ ctx: BrainContext) {
        switch outcome {
        case .none, .endChat:
            a.props.anger = 0
            b.props.anger = 0
        case .quarrel:
            break
        case .fight:
            if recentlyFought(ctx, a, b) {
                // 刚打过一架：撂下狠话、气呼呼地走开，不再动手
                if Brain.logging { print("    刚打过架，不再动手：分开冷静"); fflush(stdout) }
                coolOff(a, b, ctx)
            } else {
                FightSession(a, b).begin(key: "fight", ctx)
            }
        case .sulk:
            SulkSession(a, b).begin(key: "sulk", ctx)
        case .reconcile:
            a.props.anger = 0
            b.props.anger = 0
            a.spawnHearts(2)
            b.spawnHearts(2)
            a.playGesture(.intent(.cheer))
            b.playGesture(.intent(.cheer))
            a.sound(.happy)
            updateRelationship(ctx, a, b) { r in
                r.grudge *= 0.4
                r.affinity += 0.06
                r.lastReconcile = Date()
            }
            a.remember(.reconciled(with: b.id))
            b.remember(.reconciled(with: a.id))
        case .accept(let topic):
            startActivity(topic, initiator: a, partner: b, ctx)
        case .decline:
            a.playGesture(.intent(.sad))
            a.sound(.sad, intensity: 0.4)
        }
    }

    /// 分开冷静：脾气大的那只走开，另一只冲它跺跺脚，各自待着
    static func coolOff(_ a: Pet, _ b: Pet, _ ctx: BrainContext) {
        let ta = a.memory?.traits.temper ?? 0.3, tb = b.memory?.traits.temper ?? 0.3
        let (leaver, stayer) = ta + .random(in: -0.2...0.2) >= tb ? (a, b) : (b, a)
        leaver.brain.force(CoolOffAction(from: stayer, leaving: true), leaver, ctx)
        stayer.brain.force(CoolOffAction(from: leaver, leaving: false), stayer, ctx)
    }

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

// MARK: - 打架

final class FightSession: PairSession {
    /// 走近 → 先你一拳我一拳真打几个回合 → 越打越乱滚成一团烟尘（往外飞东西）→ 分出胜负
    private enum Phase { case approach, skirmish, brawl(until: Double), after(until: Double) }
    private var phase: Phase = .approach
    private var hitTimer = 0.0
    /// 真打阶段：还剩几个回合、这一回合谁出拳、回合开始 / 出拳的时间、拳头打中没有
    private var rounds = 0
    private var attackerIsA = true
    private var roundStart = 0.0
    private var punchAt: Double?
    private var landed = false

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let a, let b else { end(); return }
        switch phase {
        case .approach:
            a.props.anger = 1
            b.props.anger = 1
            Social.face(a, b)
            Social.face(b, a)
            let gap = abs(b.pos.x - a.pos.x)
            // 不在同一高度（一只在窗口上、一只在地上，或者被拖走了）就打不起来：瞪一眼算了，不隔空打
            if !reachable(a, b) && (age > 1.5 || abs(a.pos.y - b.pos.y) > 40) {
                callOff("够不着对方"); return
            }
            if gap > 34 && age < 4 {
                let mid = (a.pos.x + b.pos.x) / 2
                a.walk(to: mid - (b.pos.x > a.pos.x ? 16 : -16), speed: 1.8)
                b.walk(to: mid + (b.pos.x > a.pos.x ? 16 : -16), speed: 1.8)
            } else {
                // 走了 4 秒还没凑到一起（中间隔着窗口边、走不过去）
                guard gap < 60 else { callOff("走不到一起"); return }
                a.stopWalking()
                b.stopWalking()
                rounds = .random(in: 2...3)
                attackerIsA = Bool.random()
                startRound(a, b)
                phase = .skirmish
            }

        case .skirmish:
            Social.face(a, b)
            Social.face(b, a)
            let atk = attackerIsA ? a : b, def = attackerIsA ? b : a
            guard let punchAt else {
                // 被打退了就先凑过去再出拳（最多追 1.5 秒）
                let gap = abs(b.pos.x - a.pos.x)
                if (gap > 40 && age - roundStart < 1.5) || !atk.isGrounded || !def.isGrounded {
                    if atk.isGrounded && gap > 40 { atk.walk(to: def.pos.x + (atk.pos.x < def.pos.x ? -30 : 30), speed: 2.4) }
                    if age - roundStart > 3 { closeIn(ctx, a, b) }
                    return
                }
                atk.stopWalking()
                _ = atk.playGesture(.intent(.punch))
                self.punchAt = age
                return
            }
            let t = age - punchAt
            if !landed && t > 0.22 {
                landed = true
                atk.stopWalking()
                // 打中：被打的往后弹一下、哎哟一声
                _ = def.playGesture(.intent(.hurt))
                let away: CGFloat = def.pos.x >= atk.pos.x ? 1 : -1
                def.hop(vy: 130, vx: away * 120)
                atk.sound(.punch, intensity: .random(in: 0.6...0.9))
                def.sound(.hurt, intensity: .random(in: 0.5...0.8))
            }
            if t > 1.0 && atk.isGrounded && def.isGrounded {
                rounds -= 1
                if rounds > 0 {
                    // 一般是挨打的还手，偶尔同一只连打
                    if Double.random(in: 0...1) < 0.75 { attackerIsA.toggle() }
                    startRound(a, b)
                } else {
                    closeIn(ctx, a, b)
                }
            }
            // 保险：卡住了也要往下走
            else if t > 3 { closeIn(ctx, a, b) }

        case .brawl(let until):
            hitTimer -= dt
            if hitTimer <= 0 {
                hitTimer = .random(in: 0.16...0.34)
                let p = Bool.random() ? a : b
                p.sound(Bool.random() ? .punch : .hurt, intensity: .random(in: 0.4...0.9))
            }
            if age > until { resolve(ctx, a, b) }

        case .after(let until):
            if age > until {
                end()
                // 打完架背对背生闷气
                SulkSession(a, b).begin(key: "sulk", ctx)
            }
        }
    }

    /// 两只在同一块平台上、高度差不多（走得过去）
    private func reachable(_ a: Pet, _ b: Pet) -> Bool {
        a.isGrounded && b.isGrounded && abs(a.pos.y - b.pos.y) < 30 && a.support == b.support
    }

    /// 滚成一团之前再确认一次挨着：被弹开到别的平台上、被拖走了，就不打了（不然烟尘团画在一只身上，另一只瞬移进去）
    private func closeIn(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
        if reachable(a, b) && abs(a.pos.x - b.pos.x) < 70 { enterCloud(ctx, a, b) } else { callOff("被分开了") }
    }

    /// 打不起来：收起怒气，各自收场（不记打架）
    private func callOff(_ why: String) {
        if Brain.logging { print("    打架：没打起来，\(why)"); fflush(stdout) }
        for p in [a, b] {
            p?.props.anger = 0
            p?.stopWalking()
        }
        endNote = "没打起来：\(why)"
        end()
    }

    private func startRound(_ a: Pet, _ b: Pet) {
        roundStart = age
        punchAt = nil
        landed = false
    }

    /// 打急了，两只滚成一团烟尘
    private func enterCloud(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
                if Brain.logging { print("    打架：滚成一团（真打了 \(String(format: "%.1f", age))s）"); fflush(stdout) }
                a.stopWalking()
                b.stopWalking()
                a.stopGesture()
                b.stopGesture()
                // 钻进烟尘团（怒气符号也收起来：身体藏起来时特效照画，会留在原地）
                a.hidden = true
                b.hidden = true
                a.props.anger = 0
                b.props.anger = 0
                // 烟尘团盖住两只，由画风平滑的那只来画（像素风的画出来边缘太碎）
                let drawer = b.species.renderer.style == .smooth && a.species.renderer.style != .smooth ? b : a
                let other = drawer === a ? b : a
                drawer.props.fightCloud = 1
                drawer.props.fightCloudDX = (other.pos.x - drawer.pos.x) / 2
                drawer.props.fightLimbs = [drawer.species.renderer.limbColor, other.species.renderer.limbColor]
                phase = .brawl(until: age + .random(in: 2.8...4.2))
                Social.updateRelationship(ctx, a, b) { r in
                    r.fights += 1
                    r.lastFight = Date()
                }
    }

    private func resolve(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
        cleanup()
        func power(_ p: Pet) -> Double {
            .random(in: 0...1) + (p.memory?.traits.boldness ?? 0) * 0.3 + (p.memory?.traits.temper ?? 0.3) * 0.2
        }
        let (winner, loser) = power(a) >= power(b) ? (a, b) : (b, a)
        let dir: CGFloat = loser.pos.x >= winner.pos.x ? 1 : -1
        loser.props.injury = 1
        winner.props.injury = max(winner.props.injury, 0.35)
        loser.hop(vy: 260, vx: dir * 160)
        winner.hop(vy: 200, vx: -dir * 80)
        // 直接设反应，不走 react()：react 会打断当前行为，把打架会话提前结束
        loser.reaction = Reaction(kind: .dizzy, remaining: 1.6)
        loser.sound(.hurt, intensity: 0.8)
        winner.sound(.angry, intensity: 0.6)
        Social.updateRelationship(ctx, a, b) { r in
            r.wins[winner.id.uuidString, default: 0] += 1
            r.grudge += 0.25
            r.affinity -= 0.05
        }
        winner.remember(.fought(with: loser.id, won: true))
        loser.remember(.fought(with: winner.id, won: false))
        phase = .after(until: age + 1.6)
    }

    private func cleanup() {
        for p in [a, b] {
            p?.hidden = false
            p?.props.fightCloud = 0
        }
    }

    override func end() {
        cleanup()
        super.end()
    }
}

// MARK: - 生闷气（背对背，偶尔偷看）

final class SulkSession: PairSession {
    private var duration = Double.random(in: 14...26)
    private var peekTimer: [ObjectIdentifier: Double] = [:]
    private var peekingUntil: [ObjectIdentifier: Double] = [:]
    private var started = false

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let a, let b else { end(); return }
        if !started {
            started = true
            for p in [a, b] {
                peekTimer[ObjectIdentifier(p)] = .random(in: 2.5...6)
                p.sound(.sulk, intensity: 0.5)
            }
        }
        for (p, q) in [(a, b), (b, a)] {
            let id = ObjectIdentifier(p)
            // 背对着对方
            p.facingOverride = q.pos.x >= p.pos.x ? -1 : 1
            p.lookOverride = nil
            let peeking = (peekingUntil[id] ?? 0) > age
            if !peeking && (p.gesture == nil || p.gestureDone) {
                p.playGesture(.intent(.sulk))
            }
            peekTimer[id, default: 4] -= dt
            if peekTimer[id]! <= 0 && !peeking {
                peekTimer[id] = .random(in: 3...7)
                peekingUntil[id] = age + 1.1
                p.playGesture(.intent(.peekBack))
                // 两只同时偷看：被抓到了，赶紧转回去
                let qid = ObjectIdentifier(q)
                if (peekingUntil[qid] ?? 0) > age {
                    p.sound(.sulk, intensity: 0.7)
                    q.sound(.sulk, intensity: 0.7)
                    peekingUntil[id] = age + 0.3
                    peekingUntil[qid] = age + 0.3
                    p.playGesture(.intent(.sulk))
                    q.playGesture(.intent(.sulk))
                }
            }
        }
        if age > duration {
            end()
            // 脾气小、好感高的那只先开口；两只都还气着，就各走各的（不然一开口又吵起来）
            func softness(_ p: Pet, _ q: Pet) -> Double {
                let m = Social.mind(ctx, of: p, toward: q)
                return m.affinity - m.grudge * 0.5 - m.temper + .random(in: -0.3...0.3)
            }
            let (sa, sb) = (softness(a, b), softness(b, a))
            let (first, second) = sa >= sb ? (a, b) : (b, a)
            let talk = min(0.9, max(0.15, 0.6 + max(sa, sb)))
            if Double.random(in: 0...1) < talk {
                ChatSession(first, second, context: .afterFight).begin(key: "chat", ctx)
            } else {
                if Brain.logging { print("    生完闷气还是不想说话：各走各的"); fflush(stdout) }
                Social.coolOff(first, second, ctx)
            }
        }
    }
}

// MARK: - 分开冷静

/// 吵完、打完还是气不过：走开的那只气呼呼地走远，背对着对方坐下生闷气；留下的那只冲它跺跺脚，转过身去。
/// 这段时间不和对方搭话（canPair 里算"忙"），气慢慢消掉。
final class CoolOffAction: PetAction {
    let key = "coolOff"
    private weak var other: Pet?
    private let leaving: Bool
    private var t = 0.0
    private var arrived = false
    /// 走开的目标（跺完脚才出发）、出发的时刻
    private var leaveTo: CGFloat?
    private var walkFrom = 0.0
    private let duration = Double.random(in: 10...18)

    init(from other: Pet, leaving: Bool) {
        self.other = other
        self.leaving = leaving
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        if let o = other { Social.face(pet, o) }
        if leaving {
            // 往远离对方的方向走；那边没地方了就往另一边绕开
            let r = pet.walkableRange(ctx.world)
            let away: CGFloat = (other?.pos.x ?? pet.pos.x) <= pet.pos.x ? 1 : -1
            let d = CGFloat.random(in: 220...380)
            var tx = clamp(pet.pos.x + away * d, r.lowerBound + 10, r.upperBound - 10)
            if abs(tx - pet.pos.x) < 120 { tx = clamp(pet.pos.x - away * d, r.lowerBound + 10, r.upperBound - 10) }
            leaveTo = tx
            pet.playGesture(.intent(.angry))
            pet.sound(.angry, intensity: 0.5)
        } else {
            pet.playGesture(.intent(.angry))
        }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if leaving && !arrived {
            // 跺完脚再走开（边跺脚边走会定着滑过去）
            if let tx = leaveTo {
                guard pet.gestureDone || t > 3.2 else { return true }
                leaveTo = nil
                walkFrom = t
                pet.lookOverride = nil
                pet.facingOverride = nil
                pet.walk(to: tx, speed: 1.3)
                return true
            }
            if pet.walkArrived || t - walkFrom > 7 { arrived = true; pet.stopWalking() } else { return true }
        }
        if !leaving && !arrived && pet.gestureDone { arrived = true }
        guard arrived else { return true }
        pet.stanceOverride = .sit
        // 背对着对方生闷气
        if let o = other { pet.facingOverride = o.pos.x >= pet.pos.x ? -1 : 1 }
        pet.lookOverride = nil
        if pet.gestureDone && t < duration - 1 { pet.playGesture(.intent(.sulk)) }
        return t < duration
    }
}

// MARK: - 背人

final class PiggybackSession: PairSession {
    private enum Phase { case approach, hop, ride(legs: Int), off }
    private var phase: Phase = .approach
    var rider: Pet? { a }
    var carrier: Pet? { b }

    init(rider: Pet, carrier: Pet) { super.init(rider, carrier) }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let r = a, let c = b else { end(); return }
        if age > 40 { r.dismount(fall: false); end(); return }
        switch phase {
        case .approach:
            Social.face(c, r)
            let gap = abs(c.pos.x - r.pos.x)
            if gap > 26 && age < 6 {
                r.walk(to: c.pos.x - (c.pos.x > r.pos.x ? 22 : -22), speed: 1.2)
            } else {
                r.stopWalking()
                r.jump(to: c.mountPoint(sitting: true))
                phase = .hop
            }
        case .hop:
            c.stopWalking()
            if r.support == .mount, r.mount === c {
                // 落在头上了：改成坐着
                r.mountSitting = true
                phase = .ride(legs: .random(in: 3...4))
                r.expressionOverride = .happy
                r.sound(.happy, intensity: 0.6)
                c.lookOverride = nil
                c.facingOverride = nil
            } else if r.support == .air, r.vel.dy <= 0,
                      r.pos.distance(to: c.mountPoint(sitting: true)) < 16 {
                r.mountOn(c, sitting: true)
            } else if r.isGrounded && age > 3 {
                // 没跳上去
                if Brain.logging {
                    let mp = c.mountPoint(sitting: true)
                    print(String(format: "    背人没跳上去：落在 %@ (%.0f, %.0f)，背上的点 (%.0f, %.0f)", "\(r.support)", r.pos.x, r.pos.y, mp.x, mp.y))
                    fflush(stdout)
                }
                r.playGesture(.intent(.sad))
                end()
            }
        case .ride(let legs):
            if !r.isCarried { end(); return }
            if c.walkArrived {
                if legs <= 0 {
                    phase = .off
                    r.hop(vy: 320, vx: (Bool.random() ? 1 : -1) * 140)
                } else {
                    let range = c.walkableRange(ctx.world)
                    let d = CGFloat.random(in: 120...240) * (Bool.random() ? 1 : -1)
                    var tx = clamp(c.pos.x + d, range.lowerBound, range.upperBound)
                    if abs(tx - c.pos.x) < 60 { tx = clamp(c.pos.x - d, range.lowerBound, range.upperBound) }
                    c.walk(to: tx, speed: 0.75)
                    phase = .ride(legs: legs - 1)
                }
            }
        case .off:
            if r.isGrounded {
                r.spawnHearts(1)
                c.spawnHearts(1)
                Social.updateRelationship(ctx, r, c) { $0.affinity += 0.04 }
                end()
            }
        }
    }
}

// MARK: - 叠罗汉

final class StackSession: PairSession {
    private enum Phase { case approach, climb, onTop(since: Double), leap, done }
    private var phase: Phase = .approach

    init(climber: Pet, base: Pet) { super.init(climber, base) }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let up = a, let base = b else { end(); return }
        if age > 25 { end(); return }
        switch phase {
        case .approach:
            base.stopWalking()
            Social.face(base, up)
            let gap = abs(base.pos.x - up.pos.x)
            if gap > 40 && age < 6 {
                up.walk(to: base.pos.x - (base.pos.x > up.pos.x ? 34 : -34), speed: 1.2)
            } else {
                up.stopWalking()
                up.jump(to: base.headTopWorld)
                phase = .climb
            }
        case .climb:
            if up.support == .mount && up.mount === base {
                phase = .onTop(since: age)
                base.crouchTarget = 0.88
                base.lookOverride = CGPoint(x: base.pos.x, y: base.pos.y + 400)
                up.sound(.happy, intensity: 0.5)
            } else if up.isGrounded && age > 3 {
                up.playGesture(.intent(.sad))
                end()
            }
        case .onTop(let since):
            if up.support != .mount { end(); return }
            if age - since > 1.2 {
                // 站高了，看看能不能跳到更高的窗口
                if let t = Behaviors.jumpTarget(up, ctx.world) {
                    up.jump(to: t)
                    phase = .leap
                    base.playGesture(.intent(.cheer))
                } else {
                    if up.gesture == nil || up.gestureDone { up.playGesture(.intent(.wave)) }
                    if age - since > 4.5 {
                        up.hop(vy: 300, vx: (Bool.random() ? 1 : -1) * 220)
                        phase = .leap
                    }
                }
            }
        case .leap:
            base.crouchTarget = 1
            // 又落回头上了：再跳一次
            if up.support == .mount && up.mount === base {
                up.hop(vy: 300, vx: (Bool.random() ? 1 : -1) * 220)
            }
            if up.isGrounded && up.support != .mount {
                Social.updateRelationship(ctx, up, base) { $0.affinity += 0.03 }
                phase = .done
                end()
            }
        case .done:
            break
        }
    }

    override func end() {
        b?.crouchTarget = 1
        super.end()
    }
}

// MARK: - 模仿

final class ImitateSession: PairSession {
    private var round = 0
    private var rounds = Int.random(in: 2...3)
    private enum Phase { case show, copy(Gesture?), react(until: Double) }
    private var phase: Phase = .show
    private var shown: Gesture?

    init(imitator: Pet, model: Pet) { super.init(model, imitator) }

    /// a 是被模仿的，b 是学的
    override func step(_ ctx: BrainContext, dt: Double) {
        guard let model = a, let copier = b else { end(); return }
        Social.face(model, copier)
        Social.face(copier, model)
        switch phase {
        case .show:
            if model.gesture == nil || model.gestureDone {
                // 冷却档（少见 / 稀有 / 传说）不拿来模仿，其余按档位基础权重挑（GestureRarity）
                let options = model.species.renderer.gestures.keys.filter {
                    if case .intent(let i) = $0 { return i.idleFlourish || i == .laugh || i == .angry || i == .stretch }
                    return true
                }.filter { !GestureRarity.tier(of: $0.name).hasCooldown }.sorted { $0.name < $1.name }
                shown = GestureRarity.weightedPick(options)
                if let g = shown { model.playGesture(g) } else { model.hop(vy: 300, vx: 0) }
                phase = .copy(shown)
            }
        case .copy(let g):
            if model.gesture == nil || model.gestureDone {
                // 会就照做，不会就乱学一个
                var attempt = g
                if let g, copier.species.renderer.gestures[g] == nil || Double.random(in: 0...1) < 0.25 {
                    // 乱学一个（不挑《创造亚当》那两个：要两只配合、还要摆很久；也不挑冷却档的，吉他、霹雳舞不会漏进来）
                    let wild = copier.species.renderer.gestures.keys.filter {
                        $0 != g && !CreationSession.gestures.contains($0) && !GestureRarity.tier(of: $0.name).hasCooldown
                    }.sorted { $0.name < $1.name }
                    attempt = GestureRarity.weightedPick(wild)
                }
                if let x = attempt { copier.playGesture(x) } else { copier.hop(vy: 300, vx: 0) }
                copier.remember(.imitated(model.id))
                phase = .react(until: age + max(1.5, copier.gestureDuration))
                shownMatched = attempt == g
            }
        case .react(let until):
            if age > until {
                if shownMatched {
                    model.playGesture(.intent(.cheer))
                    model.spawnHearts(1)
                } else {
                    // 学得不像：笑出声
                    model.playGesture(.intent(.laugh))
                    model.sound(.laugh)
                    copier.playGesture(.intent(.facepalm))
                }
                round += 1
                if round >= rounds {
                    Social.updateRelationship(ctx, model, copier) { $0.affinity += 0.03 }
                    end()
                } else {
                    phase = .show
                }
            }
        }
    }

    private var shownMatched = false
}
