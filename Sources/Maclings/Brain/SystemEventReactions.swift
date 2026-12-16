import CoreGraphics
import Foundation

// 对系统事件的反应（数据来自 SystemEvents）：
// - 一次性事件由 App 调 `SystemEventReactions.handle` 分给每只宠物，立刻做；
// - 持续状态（电量低、深夜）是闲着时的候选，带冷却；
// - 开会时整体变安静：行为按安静模式挑、不出声、走路放轻（这些在 Pet / AppDelegate / SoundEngine 里接）。

/// 按顺序做几段整段动作。每一步给几个备选，取这个物种会的第一个；都不会就跳过这一步。
/// 中间可以插"做件事"（比如戴上睡帽，戴的过程由 Pet.animateWear 播）和"等一会儿"（等戴完）
final class GestureSequenceAction: PetAction {
    enum Step {
        case gesture([Gesture])
        case run((Pet) -> Void)
        case wait(Double)
    }
    let key: String
    private var steps: [Step]
    private let onStart: ((Pet) -> Void)?
    private var t = 0.0
    private var waitUntil = 0.0

    init(key: String, steps: [Step], onStart: ((Pet) -> Void)? = nil) {
        self.key = key
        self.steps = steps
        self.onStart = onStart
    }

    convenience init(key: String, _ steps: [[Gesture]], onStart: ((Pet) -> Void)? = nil) {
        self.init(key: key, steps: steps.map { .gesture($0) }, onStart: onStart)
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        onStart?(pet)
        next(pet)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if pet.gestureDone && t >= waitUntil {
            if steps.isEmpty { return t < max(0.6, waitUntil) }  // 什么都不会的物种也停一下，算是反应过了
            next(pet)
        }
        return t < 25
    }

    private func next(_ pet: Pet) {
        while !steps.isEmpty {
            switch steps.removeFirst() {
            case .gesture(let options):
                if let g = options.first(where: { pet.species.renderer.gestures[$0] != nil }), pet.playGesture(g) { return }
            case .run(let f):
                f(pet)
            case .wait(let d):
                waitUntil = t + d
                return
            }
        }
    }
}

/// 一个等着做的反应：手上的事做完、闲下来时再做。valid 在真正要做时再检查一遍（状态可能已经变了），
/// 过期了也不做（比如截图那一下早就过去了）
struct PendingReaction {
    let key: String
    let expires: Date
    let valid: (Pet) -> Bool
    let make: (Pet) -> PetAction
}

extension Pet {
    /// 现在不适合打断去做反应：在爬、挂着、坐在边上、站在边上晃、站在同伴头上 / 被背着、被拎着、在空中、和同伴做事
    var busyForReaction: Bool {
        !Spaces.shared.isActive(self) || !isGrounded || isCarried || session != nil || isClimbing || support == .mount || stanceOverride != nil || isTeetering
    }

    /// 手上正在做一件有目的的事（走去爬墙、追鼠标、吃东西……）：反应排队等它做完。
    /// 只是闲逛、发呆、看鼠标、随手做个小动作的，可以直接停下来先反应
    var doingSomething: Bool {
        guard let k = brain.current?.key else { return false }
        return !["idle", "wander", "watchCursor", "gesture"].contains(k)
    }

    /// 排进队列。同一类（key 相同）只留最新的一个：比如先切深色又切回浅色，只剩"摘帽子"
    func enqueueReaction(_ r: PendingReaction) {
        pendingReactions.removeAll { $0.key == r.key }
        pendingReactions.append(r)
        if Brain.logging { print("    \(name) 先记下，做完手上的事再做：\(r.key)"); fflush(stdout) }
    }

    /// 取出下一个还有效的反应（过期的、状态已经变了的直接丢掉）
    func takePendingReaction() -> PendingReaction? {
        let now = Date()
        while !pendingReactions.isEmpty {
            let r = pendingReactions.removeFirst()
            if now < r.expires && r.valid(self) { return r }
            if Brain.logging { print("    \(name) 丢掉过时的反应：\(r.key)"); fflush(stdout) }
        }
        return nil
    }
}

/// 电量低：没精打采地蹲着，眼睛半眯，打个哈欠
final class LowBatteryAction: PetAction {
    let key = "lowBattery"
    private var t = 0.0
    private let duration = Double.random(in: 5...8)

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.expressionOverride = .sleepy
        pet.crouchTarget = 0.88
        pet.systemCooldown(key, 60...120)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if t > 1.5 && t - dt <= 1.5 { pet.playGesture(.intent(.yawn)) }
        return t < duration
    }
}

/// 深夜你还在用电脑：走到鼠标下面，抬头看着你催你去睡觉，说完打个哈欠
final class NagSleepAction: PetAction {
    let key = "nagSleep"
    private var t = 0.0
    private var phase = 0
    private var duration = 2.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let r = pet.walkableRange(ctx.world)
        pet.walk(to: clamp(ctx.world.cursor.x, r.lowerBound + 10, r.upperBound - 10), speed: 1.2)
        pet.systemCooldown(key, 900...1800)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        switch phase {
        case 0:
            if pet.walkArrived || t > 6 {
                pet.stopWalking()
                phase = 1
                t = 0
                pet.lookOverride = ctx.world.cursor
                pet.playGesture(.intent(.angry))
                var rng = SystemRandomNumberGenerator()
                let u = Utterance(act: .goodnight, topic: .owner, mood: 0, intensity: 2).varied(using: &rng)
                let bytes = Language.encode(u)
                let text = Language.write(bytes, in: pet.species.script)
                let voiced = SoundEngine.shared.speak(bytes, voice: pet.species.voice, mood: 0, pan: pet.screenPan)
                duration = max(voiced, Double(text.count) * 0.04 + 0.6) + 1.2
                pet.speech = SpeechState(text: text, shown: 0, age: 0, mood: 0)
                pet.quietDown(120...240)
                ChatLog.shared.append(.init(date: Date(), speaker: pet.name, listener: L("主人", "Human", "ご主人"), text: text,
                                            script: pet.species.script,
                                            translation: Language.translate(u, speaker: pet.name, listener: L("主人", "Human", "ご主人"))))
            }
            return true
        case 1:
            if var s = pet.speech {
                s.age += dt
                s.shown = Int(Double(s.text.count) * min(1, t / max(0.3, (duration - 1.2) * 0.85)))
                pet.speech = s
            }
            if t > duration {
                phase = 2
                t = 0
                pet.speech = nil
                pet.lookOverride = nil
                pet.playGesture(.intent(.yawn))
            }
            return true
        default:
            return !pet.gestureDone && t < 4
        }
    }

    func stop(_ pet: Pet) {
        pet.speech = nil
        pet.resetActionState()
    }
}

enum SystemEventReactions {
    /// 一次性事件：每只宠物错开一点时间各自反应。正在和同伴做事、被拎着、在空中的不打断
    static func handle(_ e: SystemEvents.Event, pets: [Pet], ctx: @escaping () -> BrainContext) {
        for (i, pet) in pets.enumerated() {
            let delay = Double(i) * .random(in: 0.25...0.7) + .random(in: 0...0.3)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak pet] in
                guard let pet, pet.isAlive else { return }
                react(e, pet, ctx())
            }
        }
    }

    /// 你走开了还没回来，可宠物醒着（鼻涕泡破了吓醒、被同伴碰醒……醒了就不再"等你回来"）：
    /// 过一会儿迷迷糊糊地再睡下。AppDelegate 每 30 秒叫一次
    static func keepAsleep(pets: [Pet], ctx: BrainContext) {
        guard SystemEvents.shared.away else { return }
        for pet in pets where pet.isAlive && !pet.isSleeping && !pet.sleepHold && !pet.atHome
            && pet.session == nil && pet.support != .dragged {
            react(.userAway, pet, ctx)
        }
    }

    private static func react(_ e: SystemEvents.Event, _ pet: Pet, _ ctx: BrainContext) {
        if case .userBack = e, pet.sleepHold || pet.isSleeping {
            // 你回来时它们还睡着：先让你看一会儿睡相，再慢慢醒过来，打个大哈欠、伸懒腰
            pet.sleepHold = false
            DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 1.8...3)) { [weak pet] in
                guard let pet, pet.isAlive, pet.isSleeping, pet.session == nil else { return }
                pet.brain.cancel(pet)
                pet.brain.force(GestureSequenceAction(key: "userBack", [[.intent(.yawn)], [.intent(.stretch)], [.intent(.lookAround)]]),
                                pet, ctx)
            }
            return
        }
        let ev = SystemEvents.shared
        let wearingCap = { (p: Pet) in p.nightcapUntil != nil && p.props.nightcap }
        // 每种事件：做什么、排队时最多等多久、真正要做时还算不算数
        var key = ""
        var wait: Double = 10
        var valid: (Pet) -> Bool = { _ in true }
        var make: (Pet) -> PetAction
        switch e {
        case .userAway:
            // 你走开了：就地睡下，一直睡到你回来
            pet.sleepHold = true
            if pet.isSleeping { return }
            pet.needs.energy = min(pet.needs.energy, 0.6)
            key = "sleep"; wait = 3600; valid = { $0.sleepHold && !$0.isSleeping }
            make = { _ in SleepAction() }
        case .userBack:
            // 你回来了：醒过来揉揉眼（打哈欠）、伸个懒腰
            if pet.isSleeping { pet.brain.cancel(pet) }
            key = "userBack"; wait = 20
            make = { _ in GestureSequenceAction(key: "userBack", [[.intent(.yawn)], [.intent(.stretch)]]) }
        case .darkMode(true):
            // 天黑了：东张西望一下，掏出睡帽戴上，再打个哈欠（睡帽戴一阵子）。
            // 睡着的直接戴上（睡帽本来就是睡觉戴的）
            if pet.isSleeping { pet.nightcapUntil = Date().addingTimeInterval(.random(in: 40...80)); return }
            key = "appearance"; wait = 120
            valid = { ev.lastDark == true && !wearingCap($0) }
            make = { _ in GestureSequenceAction(key: "darkMode", steps: [
                .gesture([.intent(.lookAround)]),
                .run { $0.nightcapUntil = Date().addingTimeInterval(.random(in: 40...80)) },
                .wait(1.1),
                .gesture([.intent(.yawn)]),
            ]) }
        case .darkMode(false):
            // 天亮了：被晃得捂脸，戴着睡帽的摘下来，伸个懒腰
            key = "appearance"; wait = 120
            valid = { ev.lastDark == false && ($0.nightcapUntil == nil || wearingCap($0)) }
            make = { p in
                let off: [GestureSequenceAction.Step] = wearingCap(p) ? [.run { $0.nightcapUntil = .distantPast }, .wait(1.0)] : []
                return GestureSequenceAction(key: "lightMode", steps: [.gesture([.intent(.facepalm)])] + off + [.gesture([.intent(.stretch)])])
            }
        case .pluggedIn:
            // 插上电源：立刻精神
            pet.needs.energy = min(1, pet.needs.energy + 0.3)
            if pet.isSleeping { return }
            key = "pluggedIn"; wait = 15
            make = { _ in GestureSequenceAction(key: "pluggedIn", [[.intent(.cheer), .intent(.excited)]]) { p in p.sound(.happy, intensity: 0.7) } }
        case .loud:
            // 太吵了：捂耳朵（睡着的也被吵醒）
            if pet.isSleeping { pet.brain.cancel(pet) }
            key = "loud"; wait = 6
            make = { _ in GestureSequenceAction(key: "loud", [[.intent(.coverEars)], [.intent(.coverEars)]]) }
        case .meeting(true):
            // 你开会了：停下来，蹑手蹑脚（会踮脚的踮脚，不会的捂耳朵）
            if pet.isSleeping { return }
            key = "meeting"; wait = 30; valid = { _ in ev.inMeeting }
            make = { _ in GestureSequenceAction(key: "meeting", [[.special("tiptoe"), .intent(.coverEars)]]) }
        case .meeting(false):
            return
        case .screenshot:
            // 要拍照了：转过来比个剪刀手（晚了就没意义了，只等 3 秒）
            if pet.isSleeping { return }
            key = "screenshot"; wait = 3
            make = { _ in GestureSequenceAction(key: "screenshot", [[.intent(.peace), .intent(.cheer)]]) { p in p.facingOverride = nil } }
        }
        let r = PendingReaction(key: key, expires: Date().addingTimeInterval(wait), valid: valid, make: make)
        // 正在爬、挂着、坐在边上、站在同伴头上、和同伴做事、睡着：不打断（打断会松手掉下来），排进队列，闲下来再做
        if pet.busyForReaction || pet.isSleeping || pet.doingSomething {
            pet.enqueueReaction(r)
            return
        }
        pet.pendingReactions.removeAll { $0.key == key }
        if r.valid(pet) { pet.brain.force(make(pet), pet, ctx) }
    }
}

extension Behaviors {
    /// 系统状态的候选行为（电量低、深夜催睡觉）
    static func systemEventCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard pet.isGrounded else { return [] }
        let s = SystemEvents.shared
        var out: [Candidate] = []
        if s.lowBattery && pet.systemReady("lowBattery") {
            out.append(Candidate(key: "lowBattery", score: 0.5 * pet.personality.weight("lowBattery")) { LowBatteryAction() })
        }
        // 深夜你还在用电脑（最近 20 秒内动过）：过来催你睡觉。刚启动时也先等一会儿
        if s.lateNight && !s.inMeeting && s.userIdle < 20 && pet.systemReady("nagSleep") && pet.age > 60 {
            out.append(Candidate(key: "nagSleep", score: 0.6 * pet.personality.weight("nagSleep")) { NagSleepAction() })
        }
        return out
    }
}
