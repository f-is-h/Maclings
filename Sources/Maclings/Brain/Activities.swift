import CoreGraphics
import Foundation

// 单只宠物的生活行为：开启双宠会话、一起睡、吃喝洗澡、抢吃的、对晃鼠标的反应、饿了抱怨。

/// 发起一个双宠会话（开始时就把两只都切到会话里）
final class StartSessionAction: PetAction {
    let key: String
    private let make: () -> PairSession?

    init(key: String, _ make: @escaping () -> PairSession?) {
        self.key = key
        self.make = make
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        make()?.begin(key: key, ctx)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool { false }
}

// MARK: - 一起睡

/// 走到睡着的同伴旁边，挨着一起睡。同伴打呼时会迷迷糊糊地捂耳朵。
final class SleepTogetherAction: PetAction {
    let key = "sleepTogether"
    private weak var buddy: Pet?
    private var asleep = false
    private var earTimer = Double.random(in: 5...9)
    private var waking = 0.0

    init(buddy: Pet) { self.buddy = buddy }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        guard let b = buddy else { return }
        let side: CGFloat = pet.pos.x < b.pos.x ? -1 : 1
        pet.walk(to: b.pos.x + side * (b.metrics.bodyWidth + pet.metrics.bodyWidth) * 0.42, speed: 0.8)
        pet.expressionOverride = .sleepy
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard let b = buddy, b.isAlive else { return false }
        if !asleep {
            // 同伴还在打哈欠准备睡：等一下
            guard b.isSleeping || b.brain.current?.key == "sleep" else { return false }
            if !b.isSleeping { return true }
            if !pet.walkArrived { return true }
            asleep = true
            pet.facingOverride = b.pos.x >= pet.pos.x ? 1 : -1
            pet.stanceOverride = .sit
            pet.isSleeping = true
            pet.remember(.sleptTogether(with: b.id))
            Social.updateRelationship(ctx, pet, b) { r in
                r.sleptTogether += 1
                r.affinity += 0.03
            }
            return true
        }
        if waking > 0 || pet.needs.energy >= 0.98 {
            waking += dt
            pet.isSleeping = false
            pet.expressionOverride = .happy
            return waking < 1.0
        }
        // 同伴打呼噜：迷迷糊糊捂耳朵
        earTimer -= dt
        if earTimer <= 0 {
            earTimer = .random(in: 6...11)
            if b.isSleeping { pet.playGesture(.intent(.coverEars)) }
        }
        return true
    }
}

// MARK: - 吃、喝、洗澡（从菜单里给）

final class EatAction: PetAction {
    let key = "care"
    let boredomRelief = 0.05
    private let kind: Int
    private var t = 0.0
    private var chew = 0.0
    private var stolenAt: Double?
    private weak var thief: Pet?
    private let duration = 3.2

    init(kind: Int) { self.kind = kind }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.props.held = .food(kind)
        pet.playGesture(.intent(.eat))
        pet.expressionOverride = .happy
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if let s = stolenAt {
            // 被抢了：气鼓鼓地跟抢的那只理论
            if t - s > 0.9 {
                if let th = thief, th.isAlive, th.session == nil, pet.session == nil {
                    let u = Utterance(act: .complain, topic: .food, mood: -2, intensity: 2)
                    ChatSession(pet, th, context: .food, seed: u).begin(key: "chat", ctx)
                }
                return false
            }
            return true
        }
        if pet.props.held == nil {
            stolenAt = t
            thief = ctx.pets.first { $0 !== pet && $0.props.held == .food(kind) }
            pet.expressionOverride = nil
            pet.playGesture(.intent(.angry))
            pet.props.anger = 1
            pet.sound(.angry)
            return true
        }
        chew -= dt
        if chew <= 0 {
            chew = 0.55
            pet.sound(.eat, intensity: 0.5)
        }
        if pet.gestureDone { pet.playGesture(.intent(.eat)) }
        if t >= duration {
            pet.props.held = nil
            pet.remember(.fed(kind: kind))
            pet.spawnHearts(2)
            pet.react(.happy, 1.0)
            return false
        }
        return true
    }
}

final class DrinkAction: PetAction {
    let key = "care"
    private var t = 0.0
    private var gulp = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.props.held = .water
        pet.playGesture(.intent(.drink))
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        gulp -= dt
        if gulp <= 0 {
            gulp = 0.7
            pet.sound(.drink, intensity: 0.5)
        }
        if pet.gestureDone { pet.playGesture(.intent(.drink)) }
        if t > 2.4 {
            pet.props.held = nil
            pet.remember(.watered)
            pet.react(.happy, 0.8)
            return false
        }
        return true
    }
}

final class BathAction: PetAction {
    let key = "care"
    private var t = 0.0
    private var splash = 0.0
    private var shaking = false

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.playGesture(.intent(.bathe))
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if t < 4.5 {
            pet.props.bathFoam = CGFloat(min(1, t / 0.8))
            pet.expressionOverride = .happy
            splash -= dt
            if splash <= 0 {
                splash = .random(in: 0.5...0.9)
                pet.sound(.splash, intensity: 0.4)
            }
            if pet.gestureDone { pet.playGesture(.intent(.bathe)) }
            return true
        }
        if !shaking {
            // 洗完：甩甩水
            shaking = true
            pet.props.bathFoam = 0
            pet.props.wet = 1
            pet.playGesture(.intent(.shakeDry))
            pet.sound(.splash, intensity: 0.8)
            pet.remember(.bathed)
            for _ in 0..<8 { pet.spawnSweat() }
        }
        pet.props.wet = max(0, pet.props.wet - CGFloat(dt) * 0.5)
        if t > 6.5 {
            pet.props.wet = 0
            pet.react(.happy, 0.8)
            return false
        }
        return true
    }
}

/// 看到同伴在吃东西，冲过去抢
final class StealFoodAction: PetAction {
    let key = "stealFood"
    let boredomRelief = 0.2
    private weak var victim: Pet?
    private var got = false
    private var t = 0.0
    private var chew = 0.0

    init(victim: Pet) { self.victim = victim }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.expressionOverride = .focused
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if !got {
            guard let v = victim, v.isAlive, case .food = v.props.held, t < 6 else { return false }
            pet.lookOverride = v.headPoint
            let gap = abs(v.pos.x - pet.pos.x)
            if gap > 42 {
                pet.walk(to: v.pos.x, speed: 2.1)
                return true
            }
            // 抢到手，跑开
            pet.props.held = v.props.held
            v.props.held = nil
            got = true
            pet.sound(.laugh, intensity: 0.6)
            let dir: CGFloat = pet.pos.x >= v.pos.x ? 1 : -1
            let r = pet.walkableRange(ctx.world)
            pet.walk(to: clamp(pet.pos.x + dir * 140, r.lowerBound, r.upperBound), speed: 2.2)
            pet.expressionOverride = .happy
            t = 0
            return true
        }
        if !pet.walkArrived && t < 3 { return true }
        // 躲开了，大口吃
        if pet.gesture == nil || pet.gestureDone { pet.playGesture(.intent(.eat)) }
        chew -= dt
        if chew <= 0 {
            chew = 0.5
            pet.sound(.eat, intensity: 0.6)
        }
        if t > 4.5 {
            if case .food(let k) = pet.props.held { pet.remember(.fed(kind: k)) }
            pet.props.held = nil
            return false
        }
        return true
    }
}

// MARK: - 对晃鼠标的反应

/// 主人快速晃鼠标（系统会把光标放大）：胆小的害怕，胆大的兴奋，其余的一脸不解
final class CursorShakeReaction: PetAction {
    let key = "cursorShake"
    private var t = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.lookOverride = ctx.world.cursor
        let bold = pet.memory?.traits.boldness ?? 0
        let roll = Double.random(in: -0.6...0.6) + bold
        if roll < -0.25 {
            pet.playGesture(.intent(.scared))
            pet.spawnSweat()
            pet.sound(.scared)
        } else if roll > 0.35 {
            pet.playGesture(.intent(.excited))
            pet.sound(.happy, intensity: 0.7)
        } else {
            pet.playGesture(.intent(.confused))
            pet.sound(.confused)
        }
        pet.remember(.sawCursorShake)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        pet.lookOverride = ctx.world.cursor
        return t < max(1.2, pet.gestureDuration)
    }
}

// MARK: - 饿了 / 渴了 / 脏了，跟主人抱怨

final class ComplainAction: PetAction {
    let key = "complain"
    private let topic: Topic
    private var t = 0.0
    private var duration = 2.0

    init(topic: Topic) { self.topic = topic }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.quietDown(180...360)
        // 抬头看着主人（鼠标）说
        pet.lookOverride = ctx.world.cursor
        var rng = SystemRandomNumberGenerator()
        let u = Utterance(act: .complain, topic: topic, mood: -1, intensity: 1).varied(using: &rng)
        let bytes = Language.encode(u)
        let text = Language.write(bytes, in: pet.species.script)
        let voiced = SoundEngine.shared.speak(bytes, voice: pet.species.voice, mood: -1, pan: pet.screenPan)
        duration = max(voiced, Double(text.count) * 0.04 + 0.6) + 1.2
        pet.speech = SpeechState(text: text, shown: 0, age: 0, mood: -1)
        pet.playGesture(.intent(.sad))
        ChatLog.shared.append(.init(date: Date(), speaker: pet.name, listener: L("主人", "Human", "ご主人"), text: text,
                                    script: pet.species.script,
                                    translation: Language.translate(u, speaker: pet.name, listener: L("主人", "Human", "ご主人"))))
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if var s = pet.speech {
            s.age += dt
            s.shown = Int(Double(s.text.count) * min(1, t / max(0.3, (duration - 1.2) * 0.85)))
            pet.speech = s
        }
        return t < duration
    }
}
