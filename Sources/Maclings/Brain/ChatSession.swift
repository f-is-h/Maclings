import CoreGraphics
import Foundation

// 对话：两只你一句我一句，说完执行后果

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
}
