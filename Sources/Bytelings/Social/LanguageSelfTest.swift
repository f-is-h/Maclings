import Foundation

/// 调试模式：BYTELINGS_LANG_TEST=1 跑语言系统的自检（编码往返、容错、翻译、示例对话），打印结果后退出。
/// 不启动 App，不读写长期记忆。
enum LanguageSelfTest {
    static func runIfRequested() -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard env["BYTELINGS_LANG_TEST"] != nil || env["DESKPETS_LANG_TEST"] != nil else { return false }
        run()
        return true
    }

    private static var failures = 0

    private static func check(_ ok: Bool, _ msg: @autoclosure () -> String) {
        if !ok {
            failures += 1
            if failures <= 20 { print("  ✗ \(msg())") }
        }
    }

    private static func allMeanings() -> [Utterance] {
        var out: [Utterance] = []
        for act in SpeechAct.allCases {
            for topic in Topic.allCases {
                for mood in -3...3 {
                    for intensity in 0...3 {
                        out.append(Utterance(act: act, topic: topic, mood: mood, intensity: intensity))
                    }
                }
            }
        }
        return out
    }

    static func run() {
        var rng = SeededRandom(seed: 20261118)
        let meanings = allMeanings()

        // 1. 往返
        print("== 1. 编码往返（所有意思 × 6 个变体 × 三种文字）==")
        var maxLen: [Script: Int] = [:]
        for script in Script.allCases {
            var pass = 0, total = 0
            for base in meanings {
                var variants: [UInt8] = [0, 255]
                for _ in 0..<4 { variants.append(UInt8.random(in: 0...255, using: &rng)) }
                for v in variants {
                    var u = base
                    u.variant = v
                    total += 1
                    let bytes = Language.encode(u)
                    let text = Language.write(bytes, in: script)
                    maxLen[script] = max(maxLen[script] ?? 0, text.count)
                    let back = Language.read(text, in: script).flatMap(Language.decode)
                    // 再加点多余空白，也要读得回来
                    let messy = "  " + text.replacingOccurrences(of: " ", with: "   ") + "\n"
                    let back2 = Language.hear(messy, in: script)
                    if back == u && back2 == u { pass += 1 } else { check(false, "\(script) 往返失败 \(u) → \(text)") }
                }
            }
            print("  \(script.rawValue): \(pass)/\(total) 通过，最长 \(maxLen[script]!) 字符")
            check(pass == total, "\(script) 往返没有 100% 通过")
        }

        // 2. 容错
        print("== 2. 损坏数据 ==")
        var flipTotal = 0, flipCaught = 0
        for base in meanings {
            let u = base.varied(using: &rng)
            let bytes = Language.encode(u)
            for bit in 0..<32 {
                var b = bytes
                b[bit / 8] ^= 1 << UInt8(bit % 8)
                flipTotal += 1
                if Language.decode(b) == nil { flipCaught += 1 }
            }
        }
        print("  任意翻转 1 位：\(flipCaught)/\(flipTotal) 被识别为损坏")
        check(flipCaught == flipTotal, "有单比特错误没被发现")

        var randomTotal = 0, randomAccepted = 0
        for _ in 0..<200_000 {
            let len = Int.random(in: 0...8, using: &rng)
            let b = (0..<len).map { _ in UInt8.random(in: 0...255, using: &rng) }
            randomTotal += 1
            if Language.decode(b) != nil { randomAccepted += 1 }
        }
        print("  随机字节：\(randomTotal) 组里 \(randomAccepted) 组碰巧能解（\(String(format: "%.3f", Double(randomAccepted) * 100 / Double(randomTotal)))%），其余返回 nil，没有崩溃")

        let junk = ["", " ", "/", "·−·−·−·−·−", "abc", "0101", "01010101 2", "====", "−−−−−− / ··", "··· −−− ···", "SGVsbG8=", "\u{1F600}"]
        var junkNil = 0
        for s in junk { for script in Script.allCases where Language.hear(s, in: script) == nil { junkNil += 1 } }
        print("  乱写的文字：\(junkNil)/\(junk.count * Script.allCases.count) 返回 nil，没有崩溃")

        // 3. 变体
        print("== 3. 同一句话的不同说法 ==")
        let sample = Utterance(act: .invite, topic: .hideAndSeek, mood: 1, intensity: 1)
        for script in Script.allCases {
            let texts = Set((0...255).map { v -> String in var u = sample; u.variant = UInt8(v); return Language.speak(u, in: script) })
            print("  \(script.rawValue): 256 个变体写出 \(texts.count) 种不同文字")
            check(texts.count == 256, "变体文字有重复")
        }

        // 4. 翻译
        print("== 4. 翻译 ==")
        var minDistinct = Int.max, worst = ""
        var leftover = 0, withListener = 0, totalLines = 0
        for base in meanings {
            var set = Set<String>()
            for v in 0..<256 {
                var u = base
                u.variant = UInt8(v)
                let s = Language.translate(u, speaker: "甲", listener: "乙乙")
                set.insert(s)
                totalLines += 1
                if s.contains("{") || s.contains("}") { leftover += 1 }
                if s.contains("乙乙") { withListener += 1 }
            }
            if set.count < minDistinct { minDistinct = set.count; worst = "\(base.act)/\(base.topic)/\(base.mood)/\(base.intensity)" }
        }
        print("  每个意思最少 \(minDistinct) 种译法（最少的是 \(worst)）；残留占位符 \(leftover) 条；带听者名字的占 \(withListener * 100 / totalLines)%")
        check(minDistinct >= 3, "有的意思译法少于 3 种")
        check(leftover == 0, "有残留占位符")

        // 5. 示例
        print("== 5. 示例 ==")
        let examples: [(Utterance, String, String, Script)] = [
            (Utterance(act: .invite, topic: .hideAndSeek, mood: 1, intensity: 0), "Claude", "Codex", .morse),
            (Utterance(act: .complain, topic: .food, mood: -2, intensity: 2), "Codex", "Claude", .binary),
            (Utterance(act: .greet, mood: 2, intensity: 3), "Claude", "Codex", .morse),
            (Utterance(act: .insult, topic: .fight, mood: -3, intensity: 3), "Codex", "Claude", .binary),
            (Utterance(act: .goodnight, topic: .sleep, mood: 1, intensity: 0), "Claude", "Codex", .base64),
            (Utterance(act: .sleepTalk, topic: .food, mood: 1, intensity: 0), "Codex", "Claude", .base64),
            (Utterance(act: .apologize, topic: .fight, mood: -1, intensity: 0), "Claude", "Codex", .morse),
            (Utterance(act: .boast, topic: .cursor, mood: 2, intensity: 2), "Codex", "Claude", .binary),
        ]
        for (u, sp, li, script) in examples {
            for _ in 0..<2 {
                let v = u.varied(using: &rng)
                let text = Language.speak(v, in: script)
                let heard = Language.hear(text, in: script)!
                print("  [\(script.rawValue)] \(text)\n      → \(Language.translate(heard, speaker: sp, listener: li))")
            }
        }

        // 6. 对话不变量
        print("== 6. 对话不变量 ==")
        var invariantCases = 0
        for _ in 0..<20_000 {
            let me = randomMind(&rng)
            let heard = meanings.randomElement(using: &rng)!.varied(using: &rng)
            let turn = Int.random(in: 1...8, using: &rng)
            let r = Dialogue.reply(to: heard, as: me, turn: turn, using: &rng)
            invariantCases += 1
            check(r.utterance != nil || r.consequence.isTerminal, "不说话却没有结束：\(heard.act) turn \(turn)")
            check(turn < Dialogue.maxTurns || r.consequence.isTerminal, "到上限没结束：\(heard.act) turn \(turn) → \(r.consequence)")
        }
        print("  \(invariantCases) 次随机回话：沉默必结束、到上限必结束")

        // 7. 模拟对话
        print("== 7. 模拟对话 ==")
        let pairs: [(String, MindState, MindState, [ChatContext])] = [
            ("好朋友，心情都不错",
             MindState(affinity: 0.8, grudge: 0.0, mood: 0.6, energy: 0.8, temper: 0.3, sociability: 1.4),
             MindState(affinity: 0.7, grudge: 0.05, mood: 0.4, energy: 0.7, temper: 0.4, sociability: 1.1),
             [.meet, .invite(.hideAndSeek), .idle, .beforeSleep]),
            ("有积怨，Codex 脾气火爆",
             MindState(affinity: -0.3, grudge: 0.6, mood: -0.2, energy: 0.7, temper: 0.5, sociability: 1.0),
             MindState(affinity: -0.4, grudge: 0.7, mood: -0.3, energy: 0.8, temper: 0.85, sociability: 0.8),
             [.meet, .wronged(.food), .wronged(.window), .invite(.play)]),
            ("关系还行，但 Codex 饿着肚子脾气差",
             MindState(affinity: 0.4, grudge: 0.1, mood: 0.3, energy: 0.7, temper: 0.3, sociability: 1.3),
             MindState(affinity: 0.3, grudge: 0.2, mood: -0.7, energy: 0.3, temper: 0.8, sociability: 0.9),
             [.idle, .food, .invite(.stack), .seeSad]),
            ("好朋友刚打完架",
             MindState(affinity: 0.7, grudge: 0.2, mood: -0.2, energy: 0.5, temper: 0.3, sociability: 1.2),
             MindState(affinity: 0.6, grudge: 0.25, mood: -0.3, energy: 0.5, temper: 0.5, sociability: 1.0),
             [.afterFight, .afterFight, .afterFight]),
            ("刚打完架，Claude 心软",
             MindState(affinity: 0.3, grudge: 0.4, mood: -0.4, energy: 0.4, temper: 0.2, sociability: 1.2),
             MindState(affinity: 0.2, grudge: 0.5, mood: -0.5, energy: 0.4, temper: 0.6, sociability: 1.0),
             [.afterFight, .afterFight, .sulking]),
        ]
        let names = ["Claude", "Codex"]
        let scripts: (Script, Script) = (.morse, .binary)
        for (title, a0, b0, contexts) in pairs {
            print("\n--- \(title) ---")
            for ctx in contexts {
                var a = a0, b = b0
                print("  《\(contextName(ctx))》")
                let lines = Dialogue.simulate(&a, &b, scripts: scripts, context: ctx, using: &rng)
                for line in lines {
                    let sp = names[line.speaker], li = names[1 - line.speaker]
                    if let m = line.meaning {
                        print("    \(line.text)\n      → \(Language.translate(m, speaker: sp, listener: li))  ⇒ \(describe(line.consequence))")
                    } else {
                        print("    （\(sp) 没理）  ⇒ \(describe(line.consequence))")
                    }
                }
            }
        }

        // 8. 统计
        print("\n== 8. 大方向统计（每组 400 段对话）==")
        var replayChecks = 0, reconciles = 0
        for (title, a0, b0, contexts) in pairs {
            var tally: [String: Int] = [:]
            var totalLen = 0, minLen = Int.max, maxLenD = 0
            let n = 400
            for i in 0..<n {
                var a = a0, b = b0
                let ctx = contexts[i % contexts.count]
                let lines = Dialogue.simulate(&a, &b, scripts: scripts, context: ctx, using: &rng)
                totalLen += lines.count
                minLen = min(minLen, lines.count)
                maxLenD = max(maxLenD, lines.count)
                if lines.contains(where: { $0.consequence == .quarrel }) { tally["吵架", default: 0] += 1 }
                let end = lines.last?.consequence ?? .none
                tally[endKey(end), default: 0] += 1
                // 每句话（包括结束句）的影响都要加到听者身上：逐句重放，结果必须和模拟一致
                var ra = a0, rb = b0
                for line in lines {
                    guard let m = line.meaning else { continue }
                    if line.speaker == 0 { rb = rb.applying(Dialogue.impact(of: m)) } else { ra = ra.applying(Dialogue.impact(of: m)) }
                }
                replayChecks += 1
                check(ra.grudge == a.grudge && ra.affinity == a.affinity && rb.grudge == b.grudge && rb.mood == b.mood,
                      "模拟后的状态和逐句重放不一致")
                if end == .reconcile { reconciles += 1 }
            }
            let keys = ["吵架", "打架", "和好", "生闷气", "答应", "拒绝", "聊完"]
            let summary = keys.map { "\($0) \(tally[$0, default: 0] * 100 / n)%" }.joined(separator: "，")
            print("  \(title)：\(summary)；平均 \(String(format: "%.1f", Double(totalLen) / Double(n))) 句（\(minLen)～\(maxLenD)）")
        }

        print("  \(replayChecks) 段对话（其中 \(reconciles) 段和好）：逐句重放影响与模拟结果一致；原谅一句的积怨变化 \(Dialogue.impact(of: Utterance(act: .forgive, mood: 1)).grudge)")
        print("\n语言自检完成：\(failures == 0 ? "全部通过" : "\(failures) 处失败")")
    }

    private static func randomMind(_ rng: inout SeededRandom) -> MindState {
        MindState(affinity: .random(in: -1...1, using: &rng), grudge: .random(in: 0...1, using: &rng),
                  mood: .random(in: -1...1, using: &rng), energy: .random(in: 0...1, using: &rng),
                  temper: .random(in: 0...1, using: &rng), sociability: .random(in: 0...2, using: &rng))
    }

    private static func contextName(_ c: ChatContext) -> String {
        switch c {
        case .meet: return "碰面"
        case .idle: return "闲聊"
        case .afterFight: return "打完架"
        case .sulking: return "生闷气中"
        case .beforeSleep: return "睡前"
        case .wakeUp: return "起床"
        case .food: return "有吃的"
        case .invite(let t): return "想邀请：\(t)"
        case .seeSad: return "看到对方不开心"
        case .wronged(let t): return "被欺负了：\(t)"
        }
    }

    private static func endKey(_ c: Consequence) -> String {
        switch c {
        case .fight: return "打架"
        case .reconcile: return "和好"
        case .sulk: return "生闷气"
        case .accept: return "答应"
        case .decline: return "拒绝"
        default: return "聊完"
        }
    }

    private static func describe(_ c: Consequence) -> String {
        switch c {
        case .none: return "继续"
        case .endChat: return "聊完了"
        case .quarrel: return "吵起来了"
        case .fight: return "打起来了！"
        case .sulk: return "背过身生闷气"
        case .reconcile: return "和好"
        case .accept(let t): return "答应（\(t)）"
        case .decline(let t): return "拒绝（\(t)）"
        }
    }
}
