import CoreGraphics
import Foundation

// 对系统事件的反应（数据来自 SystemEvents）：
// - 一次性事件由 App 调 `SystemEventReactions.handle` 分给每只宠物，立刻做；
// - 持续状态（电量低、深夜）是闲着时的候选，带冷却；
// - 开会时整体变安静：行为按安静模式挑、不出声、走路放轻（这些在 Pet / AppDelegate / SoundEngine 里接）。

/// 按顺序做几段整段动作。每一步给几个备选，取这个物种会的第一个；都不会就跳过这一步
final class GestureSequenceAction: PetAction {
    let key: String
    private var steps: [[Gesture]]
    private let onStart: ((Pet) -> Void)?
    private var t = 0.0

    init(key: String, _ steps: [[Gesture]], onStart: ((Pet) -> Void)? = nil) {
        self.key = key
        self.steps = steps
        self.onStart = onStart
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        onStart?(pet)
        next(pet)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if pet.gestureDone {
            if steps.isEmpty { return t < 0.6 }  // 什么都不会的物种也停一下，算是反应过了
            next(pet)
        }
        return t < 20
    }

    private func next(_ pet: Pet) {
        while !steps.isEmpty {
            let options = steps.removeFirst()
            if let g = options.first(where: { pet.species.renderer.gestures[$0] != nil }), pet.playGesture(g) { return }
        }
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
                ChatLog.shared.append(.init(date: Date(), speaker: pet.name, listener: "主人", text: text,
                                            script: pet.species.script,
                                            translation: Language.translate(u, speaker: pet.name, listener: "主人")))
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

    private static func react(_ e: SystemEvents.Event, _ pet: Pet, _ ctx: BrainContext) {
        // 戴 / 摘睡帽不需要停下手上的事：不管在干什么（爬墙、站在窗口边、和同伴玩、睡着）都照样戴上或摘下，
        // 戴和摘本身有过程（Pet.animateWear）。下面那些整段动作才要求闲着
        if case .darkMode(false) = e { pet.nightcapUntil = .distantPast }
        if case .darkMode(true) = e { pet.nightcapUntil = Date().addingTimeInterval(.random(in: 40...80)) }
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
        // 正在爬、挂着、站在同伴头上、站在边上晃、被拎着、和同伴做事：不打断（打断会松手掉下来），只做上面那些不用动的
        let busy = !pet.isGrounded || pet.isCarried || pet.session != nil || pet.isClimbing
            || pet.support == .mount || pet.stanceOverride != nil || pet.isTeetering
        if busy {
            if Brain.logging { print("    \(pet.name) 正忙，不做整段反应（\(e)）"); fflush(stdout) }
            return
        }
        let action: PetAction
        switch e {
        case .userAway:
            // 你走开了：就地睡下，一直睡到你回来
            pet.sleepHold = true
            if pet.isSleeping { return }
            pet.needs.energy = min(pet.needs.energy, 0.6)
            action = SleepAction()
        case .userBack:
            // 你回来了：醒过来揉揉眼（打哈欠）、伸个懒腰
            if pet.isSleeping { pet.brain.cancel(pet) }
            action = GestureSequenceAction(key: "userBack", [[.intent(.yawn)], [.intent(.stretch)]])
        case .darkMode(true):
            // 天黑了：东张西望一下，戴上睡帽打个哈欠（睡帽戴一阵子）
            if pet.isSleeping { return }
            action = GestureSequenceAction(key: "darkMode", [[.intent(.lookAround)], [.intent(.yawn)]])
        case .darkMode(false):
            // 天亮了：被晃得捂脸
            if pet.isSleeping { return }
            action = GestureSequenceAction(key: "lightMode", [[.intent(.facepalm)], [.intent(.stretch)]])
        case .pluggedIn:
            // 插上电源：立刻精神，跳一下
            pet.needs.energy = min(1, pet.needs.energy + 0.3)
            if pet.isSleeping { return }
            action = GestureSequenceAction(key: "pluggedIn", [[.intent(.cheer), .intent(.excited)]]) { p in
                p.sound(.happy, intensity: 0.7)
            }
        case .loud:
            // 太吵了：捂耳朵（睡着的也被吵醒）
            if pet.isSleeping { pet.brain.cancel(pet) }
            action = GestureSequenceAction(key: "loud", [[.intent(.coverEars)], [.intent(.coverEars)]])
        case .meeting(true):
            // 你开会了：停下来，蹑手蹑脚（会踮脚的踮脚，不会的捂住嘴一样地捂耳朵）
            if pet.isSleeping { return }
            action = GestureSequenceAction(key: "meeting", [[.special("tiptoe"), .intent(.coverEars)]])
        case .meeting(false):
            return
        case .screenshot:
            // 要拍照了：转过来比个剪刀手
            if pet.isSleeping { return }
            action = GestureSequenceAction(key: "screenshot", [[.intent(.peace), .intent(.cheer)]]) { p in
                p.facingOverride = nil
            }
        }
        pet.brain.force(action, pet, ctx)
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
