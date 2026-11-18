import Foundation

// 对话决策：听到一句话以后怎么回、会引发什么后果。纯逻辑，不碰界面和物理。
//
// 大致规则：
// - 从 MindState 算出两个量：warmth（亲近，-1…1）和 irritation（火气，0…1）。
//   好感高、心情好、社交欲强 → warmth 高；积怨高、脾气大、心情差、累 → irritation 高。
// - 友好的话（打招呼、夸、邀请）：warmth 高就接话、答应；irritation 高就冷淡、拒绝甚至挑衅。
// - 敌意的话（insult / taunt / threaten / 指责式抱怨）：火气大就顶回去（.quarrel），
//   强度逐句 +1；被放狠话或被大声骂、并且火气够大时直接 .fight；脾气温和的会服软道歉或生闷气。
// - 道歉：按好感、积怨、脾气、心情算原谅概率，forgive → .reconcile，refuse → .sulk。
// - 收尾：turn 越大越容易 .endChat；turn ≥ maxTurns 必定结束（友好 → .endChat，敌对 → .sulk 或 .fight）。
// 随机性只影响细节，同样的状态下大方向稳定（自检里会统计各组状态的打架率、和好率）。

/// 说话 / 听话一方当下的心理状态
struct MindState {
    /// 对对方的好感 -1 … 1
    var affinity: Double
    /// 对对方的积怨 0 … 1
    var grudge: Double
    /// 自己的心情 -1 … 1（吃饱喝足、被摸了就高，饿了、脏了、刚被欺负就低）
    var mood: Double
    /// 精力 0 … 1
    var energy: Double
    /// 脾气 0（温和）… 1（火爆），来自性格成长
    var temper: Double
    /// 社交欲 0 … 2，来自性格
    var sociability: Double

    /// 加上一句话的影响（钳在合法范围内）
    func applying(_ i: Impact) -> MindState {
        var s = self
        s.affinity = min(1, max(-1, affinity + i.affinity))
        s.grudge = min(1, max(0, grudge + i.grudge))
        s.mood = min(1, max(-1, mood + i.mood))
        return s
    }
}

/// 开口的场合
enum ChatContext {
    case meet           // 刚碰面
    case idle           // 闲聊
    case afterFight     // 打完架
    case sulking        // 正在生闷气
    case beforeSleep
    case wakeUp
    case food           // 有吃的
    case invite(Topic)  // 想邀请对方做某事
    case seeSad         // 看到对方不开心（受伤、饿、被欺负）
    case wronged(Topic) // 觉得被对方欺负了（抢吃的、占地盘……）
}

/// 这句话说完后，行为层要做的事
enum Consequence: Equatable {
    case none           // 继续聊
    case endChat        // 聊完了
    case quarrel        // 开始吵架（继续聊，后面可能升级）
    case fight          // 动手
    case sulk           // 背过身生闷气
    case reconcile      // 和好
    case accept(Topic)  // 答应了邀请
    case decline(Topic) // 拒绝了邀请

    /// 这个后果之后对话是否结束（.none 和 .quarrel 之外都结束）
    var isTerminal: Bool {
        switch self {
        case .none, .quarrel: return false
        default: return true
        }
    }
}

struct Reply {
    var utterance: Utterance?
    var consequence: Consequence
}

/// 一句话对听者的影响（加到关系和心情上）
struct Impact {
    var affinity: Double = 0
    var grudge: Double = 0
    var mood: Double = 0
}

/// 模拟对话里的一句
struct DialogueLine {
    /// 0 = 第一个开口的，1 = 另一个
    var speaker: Int
    /// 说出口的文字（人类读不懂的那串）
    var text: String
    var script: Script
    /// 听的一方从文字里解出来的意思；nil 表示没说话（沉默收场）
    var meaning: Utterance?
    var consequence: Consequence
}

enum Dialogue {
    /// turn ≥ maxTurns 时 reply 必定给出结束类后果。开场白算第 0 句，所以一段对话最多 maxTurns + 1 句
    static let maxTurns = 5

    // MARK: - 开场白

    /// 主动开口说第一句
    static func opener(_ me: MindState, context: ChatContext) -> Utterance {
        var rng = SystemRandomNumberGenerator()
        return opener(me, context: context, using: &rng)
    }

    static func opener<R: RandomNumberGenerator>(_ me: MindState, context: ChatContext, using rng: inout R) -> Utterance {
        let w = warmth(me), irr = irritation(me), m = moodLevel(me)
        let loud = me.sociability > 1.3 && me.energy > 0.6 ? 2 : 1
        var u: Utterance
        switch context {
        case .meet:
            u = pick([
                (Utterance(act: .greet, mood: max(m, 1), intensity: loud), 0.4 + max(0, w)),
                (Utterance(act: .greet, mood: -2, intensity: 0), irr),
                (Utterance(act: .taunt, mood: -1, intensity: 2), irr * me.temper),
            ], &rng)
        case .idle:
            let gripe = gripeTopic(me, &rng)
            u = pick([
                (Utterance(act: .askMood, mood: m >= 0 ? 0 : -1), 0.4 + max(0, w) * 0.5),
                (Utterance(act: .invite, topic: playTopics.randomElement(using: &rng)!, mood: max(m, 1), intensity: loud), max(0, w) * me.sociability * 0.6),
                (Utterance(act: .boast, topic: boastTopics.randomElement(using: &rng)!, mood: max(m, 1), intensity: 2), 0.2 + me.temper * 0.3),
                (Utterance(act: .complain, topic: gripe, mood: min(m, -1), intensity: 1), m < 0 ? 0.6 : 0.1),
                (Utterance(act: .compliment, mood: 2), max(0, w - 0.2)),
                (Utterance(act: .taunt, mood: -1, intensity: 2), irr * me.temper),
            ], &rng)
        case .afterFight:
            let sorry = 0.3 + me.affinity * 0.6 - me.grudge * 0.6 + (1 - me.temper) * 0.4
            u = pick([
                (Utterance(act: .apologize, topic: .fight, mood: -1, intensity: 0), max(0.02, sorry)),
                (Utterance(act: .complain, topic: .fight, mood: -1, intensity: 1), 0.3),
                (Utterance(act: .taunt, topic: .fight, mood: -1, intensity: 2), me.temper * (0.3 + irr)),
                (Utterance(act: .threaten, topic: .fight, mood: -2, intensity: 2), me.temper * irr),
            ], &rng)
        case .sulking:
            u = pick([
                (Utterance(act: .complain, mood: -2, intensity: 0), 0.4),
                (Utterance(act: .refuse, mood: -2, intensity: 1), irr),
                (Utterance(act: .apologize, mood: -1, intensity: 0), max(0, me.affinity - me.grudge) * 0.8),
            ], &rng)
        case .beforeSleep:
            u = Utterance(act: .goodnight, topic: .sleep, mood: w > -0.2 ? max(m, 0) : -1, intensity: irr > 0.6 ? 0 : 1)
        case .wakeUp:
            u = me.energy < 0.3 || m <= -2
                ? Utterance(act: .complain, topic: .sleep, mood: -1, intensity: 0)
                : Utterance(act: .greet, topic: .sleep, mood: w > -0.3 ? max(m, 1) : -1, intensity: loud)
        case .food:
            u = pick([
                (Utterance(act: .invite, topic: .food, mood: 2, intensity: loud), 0.2 + max(0, w)),
                (Utterance(act: .boast, topic: .food, mood: 2, intensity: 2), 0.2 + me.temper * 0.3),
                (Utterance(act: .complain, topic: .food, mood: -2, intensity: 2), irr * 0.8),
                (Utterance(act: .cheer, topic: .food, mood: 2, intensity: 2), 0.3),
            ], &rng)
        case .invite(let t):
            u = Utterance(act: .invite, topic: t, mood: max(m, 1), intensity: me.sociability < 0.7 ? 0 : loud)
        case .seeSad:
            u = w > -0.2
                ? Utterance(act: .comfort, topic: pick([(Topic.none, 0.6), (.fight, 0.2), (.food, 0.2)], &rng), mood: 1, intensity: 0)
                : Utterance(act: .taunt, mood: -1, intensity: 1)
        case .wronged(let t):
            u = pick([
                (Utterance(act: .complain, topic: t, mood: -2, intensity: 2), 0.6),
                (Utterance(act: .insult, topic: t, mood: -3, intensity: 2), irr * me.temper),
                (Utterance(act: .complain, topic: t, mood: -2, intensity: 0), (1 - me.temper) * 0.4),
            ], &rng)
        }
        return u.varied(using: &rng)
    }

    // MARK: - 回话

    /// 听到 heard 以后怎么回。turn 是 heard 是这段对话的第几句（开场白是第 0 句，所以第一次回话传 1）
    static func reply(to heard: Utterance, as me: MindState, turn: Int) -> Reply {
        var rng = SystemRandomNumberGenerator()
        return reply(to: heard, as: me, turn: turn, using: &rng)
    }

    static func reply<R: RandomNumberGenerator>(to heard: Utterance, as me: MindState, turn: Int, using rng: inout R) -> Reply {
        var r = decide(heard, me, turn, &rng)
        // 到了上限必须收尾
        if turn >= maxTurns && !r.consequence.isTerminal {
            r = closing(heard, me, &rng)
        }
        // 不说话就等于结束
        if r.utterance == nil && !r.consequence.isTerminal { r.consequence = .endChat }
        if var u = r.utterance {
            // 别像复读机：和刚听到的那句翻译出来一模一样时换个说法
            u = u.varied(using: &rng)
            var tries = 0
            while tries < 8 && Phrasebook.line(u) == Phrasebook.line(heard) {
                u = u.varied(using: &rng)
                tries += 1
            }
            r.utterance = u
        }
        return r
    }

    private static func decide<R: RandomNumberGenerator>(_ heard: Utterance, _ me: MindState, _ turn: Int, _ rng: inout R) -> Reply {
        let w = warmth(me), irr = irritation(me), m = moodLevel(me)
        let louder = min(3, heard.intensity + 1)
        // 友好闲聊随 turn 越来越可能自然结束
        let pEnd = turn >= 2 ? min(0.85, 0.2 + 0.18 * Double(turn - 2)) : 0

        func say(_ act: SpeechAct, _ topic: Topic = .none, mood: Int, _ intensity: Int = 1) -> Utterance {
            Utterance(act: act, topic: topic, mood: max(-3, min(3, mood)), intensity: max(0, min(3, intensity)))
        }
        func wrapUp() -> Reply {
            pick([
                (Reply(utterance: nil, consequence: .endChat), 0.4),
                (Reply(utterance: say(.laugh, mood: max(m, 1)), consequence: .endChat), 0.3),
                (Reply(utterance: say(.cheer, mood: 2), consequence: .endChat), 0.2 + max(0, w) * 0.3),
            ], &rng)
        }
        /// 被冒犯后的反应：顶回去、动手、服软或生闷气
        func retaliate(severity: Double, canFight: Bool) -> Reply {
            let h = irr + severity * 0.25 + 0.05 * Double(heard.intensity) + 0.05 * Double(turn)
            if canFight {
                let pFight = min(0.9, max(0, (h - 0.6) * 1.4 + (me.temper - 0.5) * 0.9 + (me.energy - 0.5) * 0.2))
                if Double.random(in: 0..<1, using: &rng) < pFight {
                    return Reply(utterance: say(.threaten, .fight, mood: -3, 3), consequence: .fight)
                }
            }
            let back = pick([(SpeechAct.insult, 1.0), (.threaten, 0.5 + me.temper), (.taunt, 0.6)], &rng)
            return pick([
                (Reply(utterance: say(back, heard.topic, mood: -2 - (h > 0.8 ? 1 : 0), louder), consequence: .quarrel),
                 max(0.02, h * (0.4 + me.temper) + me.temper * 0.3 - 0.2)),
                (Reply(utterance: say(.apologize, heard.topic, mood: 0, 0), consequence: .none),
                 (1 - me.temper) * max(0, w + 0.3) * 0.8),
                (Reply(utterance: say(.answerMood, mood: -2, 0), consequence: .sulk),
                 (1 - me.temper) * 0.5 + 0.1),
            ], &rng)
        }

        switch heard.act {
        case .greet:
            if irr > 0.6 {
                return pick([
                    (Reply(utterance: say(.greet, mood: -2, 0), consequence: .endChat), 0.5),
                    (Reply(utterance: say(.taunt, mood: -1, 2), consequence: .quarrel), me.temper * 0.6),
                    (Reply(utterance: nil, consequence: .endChat), 0.3),
                ], &rng)
            }
            if heard.mood <= -2 && w > 0.2 {
                return Reply(utterance: say(.askMood, mood: -1, 0), consequence: .none)
            }
            if Double.random(in: 0..<1, using: &rng) < pEnd { return wrapUp() }
            return pick([
                (Reply(utterance: say(.greet, mood: max(m, w > 0 ? 1 : 0), heard.intensity), consequence: .none), turn <= 1 ? 1.0 : 0.2),
                (Reply(utterance: say(.askMood, mood: 0), consequence: .none), 0.6),
                (Reply(utterance: say(.compliment, mood: 2), consequence: .none), max(0, w) * 0.8),
                (Reply(utterance: say(.invite, playTopics.randomElement(using: &rng)!, mood: max(m, 1)), consequence: .none),
                 max(0, w) * me.sociability * 0.4),
            ], &rng)

        case .askMood:
            if irr > 0.65 {
                return pick([
                    (Reply(utterance: say(.answerMood, mood: -2, 0), consequence: .endChat), 0.6),
                    (Reply(utterance: say(.decline, mood: -2), consequence: .endChat), 0.4),
                ], &rng)
            }
            return Reply(utterance: say(.answerMood, causeTopic(me, &rng), mood: m), consequence: .none)

        case .answerMood:
            if heard.mood <= -1 {
                if w > 0 {
                    return Reply(utterance: say(.comfort, heard.topic, mood: 1, 0), consequence: .none)
                }
                if irr > 0.6 && me.temper > 0.5 {
                    return Reply(utterance: say(.taunt, mood: -1, 2), consequence: .quarrel)
                }
                return pick([
                    (Reply(utterance: nil, consequence: .endChat), 0.5),
                    (Reply(utterance: say(.answerMood, causeTopic(me, &rng), mood: m), consequence: .none), 0.4),
                ], &rng)
            }
            if Double.random(in: 0..<1, using: &rng) < pEnd { return wrapUp() }
            return pick([
                (Reply(utterance: say(.cheer, mood: 2), consequence: .none), heard.mood >= 1 ? 0.5 : 0.1),
                (Reply(utterance: say(.invite, playTopics.randomElement(using: &rng)!, mood: max(m, 1)), consequence: .none),
                 max(0, w) * me.sociability * 0.6),
                (Reply(utterance: say(.boast, boastTopics.randomElement(using: &rng)!, mood: max(m, 1), 2), consequence: .none),
                 0.2 + me.temper * 0.3),
                (Reply(utterance: say(.answerMood, causeTopic(me, &rng), mood: m), consequence: .none), turn <= 2 ? 0.4 : 0),
                (Reply(utterance: nil, consequence: .endChat), 0.2),
            ], &rng)

        case .invite:
            let t = heard.topic
            // 有仇的一方被"邀请切磋"，当成下战书
            if t == .fight && irr > 0.55 {
                return Reply(utterance: say(.accept, .fight, mood: -2, 3), consequence: .fight)
            }
            let p = acceptChance(t, me)
            if Double.random(in: 0..<1, using: &rng) < p {
                return Reply(utterance: say(.accept, t, mood: w > -0.1 ? max(m, 1) : -1, heard.intensity), consequence: .accept(t))
            }
            return Reply(utterance: say(.decline, t, mood: irr > 0.6 ? -2 : min(m, 0)), consequence: .decline(t))

        case .accept:
            return Reply(utterance: say(.cheer, heard.topic, mood: 2, 2), consequence: .endChat)

        case .decline:
            if irr > 0.55 && Double.random(in: 0..<1, using: &rng) < me.temper {
                return Reply(utterance: say(pick([(SpeechAct.taunt, 1), (.insult, 0.6)], &rng), mood: -2, 2), consequence: .quarrel)
            }
            return pick([
                (Reply(utterance: say(.complain, mood: -1, 0), consequence: .endChat), 0.5),
                (Reply(utterance: nil, consequence: .endChat), 0.5),
            ], &rng)

        case .compliment:
            if me.grudge > 0.5 || irr > 0.7 {
                return Reply(utterance: say(.thank, mood: -1, 0), consequence: .endChat)
            }
            if Double.random(in: 0..<1, using: &rng) < pEnd { return wrapUp() }
            return pick([
                (Reply(utterance: say(.thank, mood: max(m, 1), 0), consequence: .none), 0.6),
                (Reply(utterance: say(.compliment, heard.topic, mood: 2), consequence: .none), max(0, w) * 0.6),
                (Reply(utterance: say(.boast, boastTopics.randomElement(using: &rng)!, mood: 2, 2), consequence: .none), 0.2 + me.temper * 0.3),
                (Reply(utterance: say(.laugh, mood: max(0, m + 1)), consequence: .none), 0.3),
            ], &rng)

        case .complain:
            if heard.mood <= -2 {
                // 被指责
                if w > 0.25 && me.temper < 0.6 {
                    return Reply(utterance: say(.apologize, heard.topic, mood: 0, 0), consequence: .none)
                }
                if irr > 0.45 {
                    return retaliate(severity: 0.5, canFight: false)
                }
                return pick([
                    (Reply(utterance: say(.complain, mood: -2, louder), consequence: .quarrel), 0.4 + me.temper * 0.4),
                    (Reply(utterance: say(.apologize, heard.topic, mood: -1, 1), consequence: .none), 0.3 + max(0, w)),
                    (Reply(utterance: say(.answerMood, mood: -1, 0), consequence: .sulk), 0.3),
                ], &rng)
            }
            if Double.random(in: 0..<1, using: &rng) < pEnd * 0.7 { return wrapUp() }
            let fix: [Topic: Topic] = [.food: .food, .water: .water, .bath: .bath, .sleep: .sleep, .none: .play, .weather: .play]
            return pick([
                (Reply(utterance: say(.comfort, heard.topic, mood: 1, 0), consequence: .none), max(0, w) + 0.1),
                (Reply(utterance: say(.complain, heard.topic, mood: -1), consequence: .none), turn <= 1 ? 0.4 : 0.1),
                (Reply(utterance: say(.invite, fix[heard.topic] ?? .play, mood: 1), consequence: .none), fix[heard.topic] != nil ? max(0, w) * 0.8 : 0),
                (Reply(utterance: say(.laugh, mood: 0), consequence: .none), irr * 0.6),
                (Reply(utterance: nil, consequence: .endChat), 0.15),
            ], &rng)

        case .insult:
            // 好朋友之间轻声骂一句，多半是开玩笑
            if w > 0.45 && heard.intensity <= 1 && me.temper < 0.7 {
                return pick([
                    (Reply(utterance: say(.laugh, mood: 1), consequence: .none), 0.6),
                    (Reply(utterance: say(.insult, heard.topic, mood: 1, 1), consequence: .none), 0.4),
                ], &rng)
            }
            return retaliate(severity: 1.0, canFight: heard.intensity >= 3 || heard.mood <= -3)

        case .taunt:
            if w > 0.3 && irr < 0.4 {
                if Double.random(in: 0..<1, using: &rng) < pEnd { return wrapUp() }
                return pick([
                    (Reply(utterance: say(.laugh, mood: 1), consequence: .none), 0.6),
                    (Reply(utterance: say(.taunt, heard.topic, mood: 1, heard.intensity), consequence: .none), 0.5),
                ], &rng)
            }
            return retaliate(severity: 0.6, canFight: heard.intensity >= 3)

        case .threaten:
            return retaliate(severity: 1.2, canFight: true)

        case .apologize:
            var p = 0.6 + 0.6 * me.affinity - 0.6 * me.grudge - 0.25 * me.temper + 0.2 * me.mood
            if heard.topic != .none { p += 0.1 }                        // 说清楚了错在哪，更有诚意
            if heard.intensity == 0 { p += 0.05 }
            if heard.mood <= -1 && heard.topic == .none { p -= 0.15 }  // 不情不愿的道歉
            p = min(0.95, max(0.05, p))
            if Double.random(in: 0..<1, using: &rng) < p {
                return Reply(utterance: say(.forgive, mood: me.affinity > 0.5 ? 2 : 1, 1), consequence: .reconcile)
            }
            if irr > 0.75 && me.temper > 0.7 && Double.random(in: 0..<1, using: &rng) < 0.3 {
                return Reply(utterance: say(.taunt, heard.topic, mood: -2, 2), consequence: .quarrel)
            }
            return Reply(utterance: say(.refuse, mood: -2, louder), consequence: .sulk)

        case .forgive:
            return pick([
                (Reply(utterance: say(.thank, mood: 2, 1), consequence: .endChat), 0.6),
                (Reply(utterance: say(.cheer, mood: 2, 2), consequence: .endChat), 0.4),
            ], &rng)

        case .refuse:
            if irr > 0.4 && me.temper > 0.6 && Double.random(in: 0..<1, using: &rng) < me.temper {
                return Reply(utterance: say(.insult, mood: -2, 2), consequence: .quarrel)
            }
            if turn < 4 && me.affinity > 0.2 && Double.random(in: 0..<1, using: &rng) < 0.6 {
                return Reply(utterance: say(.apologize, heard.topic, mood: 0, 0), consequence: .none)
            }
            return pick([
                (Reply(utterance: say(.answerMood, mood: -2, 0), consequence: .sulk), 0.5),
                (Reply(utterance: nil, consequence: .sulk), 0.5),
            ], &rng)

        case .laugh:
            if irr > 0.6 && Double.random(in: 0..<1, using: &rng) < me.temper {
                return Reply(utterance: say(.threaten, mood: -2, 2), consequence: .quarrel)
            }
            if Double.random(in: 0..<1, using: &rng) < max(pEnd, 0.3) { return wrapUp() }
            return pick([
                (Reply(utterance: say(.laugh, mood: 2), consequence: .none), 0.5),
                (Reply(utterance: say(.boast, boastTopics.randomElement(using: &rng)!, mood: 2, 2), consequence: .none), 0.3),
            ], &rng)

        case .cheer:
            if Double.random(in: 0..<1, using: &rng) < max(pEnd, 0.4) { return wrapUp() }
            return Reply(utterance: say(.cheer, heard.topic, mood: 2, 2), consequence: .none)

        case .comfort:
            if irr > 0.6 {
                return Reply(utterance: say(.decline, mood: -2, 0), consequence: .sulk)
            }
            return pick([
                (Reply(utterance: say(.thank, mood: max(m, 0), 0), consequence: .endChat), 0.5),
                (Reply(utterance: say(.thank, mood: max(m, 0), 0), consequence: .none), 0.3),
                (Reply(utterance: say(.answerMood, causeTopic(me, &rng), mood: m), consequence: .none), 0.2),
            ], &rng)

        case .boast:
            if Double.random(in: 0..<1, using: &rng) < pEnd { return wrapUp() }
            return pick([
                (Reply(utterance: say(.boast, heard.topic, mood: 1, 2), consequence: .none), me.temper * 0.6),
                (Reply(utterance: say(.compliment, heard.topic, mood: 2), consequence: .none), max(0, w) * 0.8),
                (Reply(utterance: say(.taunt, heard.topic, mood: -1, 2), consequence: .quarrel), irr * 0.6),
                (Reply(utterance: say(.laugh, mood: 1), consequence: .none), 0.3),
            ], &rng)

        case .goodnight:
            if irr > 0.7 { return Reply(utterance: nil, consequence: .endChat) }
            return Reply(utterance: say(.goodnight, .sleep, mood: w > -0.2 ? max(m, 0) : -1, 0), consequence: .endChat)

        case .sleepTalk:
            return pick([
                (Reply(utterance: say(.laugh, mood: 1, 0), consequence: .endChat), 0.6),
                (Reply(utterance: nil, consequence: .endChat), 0.4),
            ], &rng)

        case .thank:
            if Double.random(in: 0..<1, using: &rng) < max(pEnd, 0.5) { return wrapUp() }
            return Reply(utterance: say(.compliment, mood: 2), consequence: .none)
        }
    }

    /// 到了对话上限时的收尾
    private static func closing<R: RandomNumberGenerator>(_ heard: Utterance, _ me: MindState, _ rng: inout R) -> Reply {
        let irr = irritation(me)
        let hostile: Set<SpeechAct> = [.insult, .threaten, .taunt, .refuse]
        if hostile.contains(heard.act) || (heard.act == .complain && heard.mood <= -2) || irr > 0.6 {
            if irr > 0.6 && me.temper > 0.6 {
                return Reply(utterance: Utterance(act: .threaten, topic: .fight, mood: -3, intensity: 3), consequence: .fight)
            }
            return Reply(utterance: Utterance(act: .refuse, mood: -2, intensity: 1), consequence: .sulk)
        }
        return pick([
            (Reply(utterance: nil, consequence: .endChat), 0.5),
            (Reply(utterance: Utterance(act: .laugh, mood: 1), consequence: .endChat), 0.5),
        ], &rng)
    }

    // MARK: - 影响

    /// 听到这句话对听者关系和心情的影响
    static func impact(of heard: Utterance) -> Impact {
        // 强度越大影响越大：0 → 0.7 倍，3 → 1.3 倍
        let k = 0.7 + 0.2 * Double(min(3, max(0, heard.intensity)))
        var i: Impact
        switch heard.act {
        case .greet: i = heard.mood >= 0 ? Impact(affinity: 0.01, mood: 0.02) : Impact(affinity: -0.005)
        case .askMood: i = Impact(affinity: 0.01, mood: 0.02)
        case .answerMood: i = Impact()
        case .invite: i = Impact(affinity: 0.01, mood: 0.01)
        case .accept: i = Impact(affinity: 0.02, mood: 0.05)
        case .decline: i = Impact(affinity: -0.01, mood: heard.mood <= -2 ? -0.05 : -0.03)
        case .compliment: i = Impact(affinity: 0.04, grudge: -0.01, mood: 0.06)
        case .complain: i = heard.mood <= -2 ? Impact(affinity: -0.01, grudge: 0.02, mood: -0.02) : Impact()
        case .insult: i = heard.mood >= 0 ? Impact(affinity: 0.005, mood: 0.01)   // 笑着骂，是开玩笑
                                           : Impact(affinity: -0.05, grudge: 0.06, mood: -0.08)
        case .apologize: i = Impact(affinity: 0.02, grudge: -0.08, mood: 0.02)
        case .forgive: i = Impact(affinity: 0.04, grudge: -0.05, mood: 0.08)
        case .refuse: i = Impact(affinity: -0.02, grudge: 0.02, mood: -0.05)
        case .threaten: i = Impact(affinity: -0.03, grudge: 0.04, mood: -0.04)
        case .taunt: i = heard.mood >= 0 ? Impact(mood: 0.01) : Impact(affinity: -0.02, grudge: 0.03, mood: -0.03)
        case .laugh: i = Impact(mood: 0.02)
        case .cheer: i = Impact(affinity: 0.01, mood: 0.03)
        case .comfort: i = Impact(affinity: 0.04, grudge: -0.02, mood: 0.1)
        case .boast: i = Impact(affinity: -0.005)
        case .goodnight: i = Impact(affinity: 0.01)
        case .sleepTalk: i = Impact()
        case .thank: i = Impact(affinity: 0.03, mood: 0.03)
        }
        return Impact(affinity: i.affinity * k, grudge: i.grudge * k, mood: i.mood * k)
    }

    // MARK: - 模拟

    /// 模拟一段完整对话。a 先开口。每句话都真的写成文字、由听者读回解码，再决定怎么回；
    /// 每句话的影响会加到听者的状态上（a、b 在模拟结束后是更新过的状态）。
    static func simulate<R: RandomNumberGenerator>(
        _ a: inout MindState, _ b: inout MindState,
        scripts: (Script, Script), context: ChatContext, using rng: inout R
    ) -> [DialogueLine] {
        var lines: [DialogueLine] = []
        var speaker = 0
        var utterance: Utterance? = opener(a, context: context, using: &rng)
        var consequence = Consequence.none
        var turn = 0
        while let u = utterance {
            let script = speaker == 0 ? scripts.0 : scripts.1
            let text = Language.speak(u, in: script)
            // 听的一方只拿到文字
            guard let heard = Language.hear(text, in: script) else { break }
            lines.append(DialogueLine(speaker: speaker, text: text, script: script, meaning: heard, consequence: consequence))
            // 先把这句话的影响加到听者身上（结束句也算，比如原谅、拒绝）
            let effect = impact(of: heard)
            if speaker == 0 { b = b.applying(effect) } else { a = a.applying(effect) }
            if consequence.isTerminal { break }
            turn += 1
            let listener = speaker == 0 ? b : a
            let r = reply(to: heard, as: listener, turn: turn, using: &rng)
            speaker = 1 - speaker
            utterance = r.utterance
            consequence = r.consequence
            if r.utterance == nil {
                // 沉默收场：记一条没有文字的行
                lines.append(DialogueLine(speaker: speaker, text: "", script: speaker == 0 ? scripts.0 : scripts.1, meaning: nil, consequence: r.consequence))
            }
        }
        return lines
    }

    // MARK: - 内部

    /// 亲近程度 -1…1
    static func warmth(_ s: MindState) -> Double {
        min(1, max(-1, 0.55 * s.affinity + 0.3 * s.mood - 0.45 * s.grudge + 0.15 * (s.sociability - 1)))
    }

    /// 火气 0…1
    static func irritation(_ s: MindState) -> Double {
        min(1, max(0, 0.5 * s.grudge + 0.35 * s.temper - 0.3 * s.affinity - 0.25 * s.mood + 0.1 * (1 - s.energy)))
    }

    private static func moodLevel(_ s: MindState) -> Int {
        Int((s.mood * 3).rounded())
    }

    private static let playTopics: [Topic] = [.play, .hideAndSeek, .piggyback, .stack, .imitate, .bubble, .cursor, .window, .owner, .weather, .food]
    private static let boastTopics: [Topic] = [.none, .play, .food, .cursor, .window, .hideAndSeek, .fight, .owner, .bubble, .bath, .sleep]

    /// 心情好坏的原因（回答"你还好吗"时用）
    private static func causeTopic<R: RandomNumberGenerator>(_ s: MindState, _ rng: inout R) -> Topic {
        if s.energy < 0.25 { return .sleep }
        if s.mood < -0.3 { return [.food, .water, .bath, .none, .none].randomElement(using: &rng)! }
        if s.mood > 0.5 { return [.food, .owner, .sleep, .none, .none].randomElement(using: &rng)! }
        return .none
    }

    private static func gripeTopic<R: RandomNumberGenerator>(_ s: MindState, _ rng: inout R) -> Topic {
        if s.energy < 0.25 { return .sleep }
        return [.food, .water, .bath, .cursor, .owner, .window, .weather, .none].randomElement(using: &rng)!
    }

    /// 答应邀请的概率
    private static func acceptChance(_ t: Topic, _ s: MindState) -> Double {
        var bias = 0.0
        switch t {
        case .bath: bias = -0.35
        case .sleep: bias = (0.5 - s.energy) * 0.8
        case .play, .hideAndSeek, .stack, .piggyback, .cursor, .imitate, .bubble, .weather: bias = (s.energy - 0.5) * 0.5
        case .food: bias = 0.15 + max(0, -s.mood) * 0.4   // 心情差多半是饿的，有吃的就好说话
        case .fight: bias = s.temper * 0.3 - 0.15
        case .none, .water, .owner, .window: bias = 0
        }
        return min(0.97, max(0.03, 0.5 + 0.6 * warmth(s) - 0.5 * irritation(s) + bias))
    }

    /// 按权重随机挑一个（权重 ≤ 0 的不选；全部 ≤ 0 时选第一个）
    static func pick<T, R: RandomNumberGenerator>(_ options: [(T, Double)], _ rng: inout R) -> T {
        let total = options.reduce(0) { $0 + max(0, $1.1) }
        guard total > 0 else { return options[0].0 }
        var x = Double.random(in: 0..<total, using: &rng)
        for (v, wgt) in options where wgt > 0 {
            if x < wgt { return v }
            x -= wgt
        }
        return options.last { $0.1 > 0 }!.0
    }
}

/// 可复现的随机数（自检、模拟用）
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
