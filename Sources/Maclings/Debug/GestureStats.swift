#if DEBUG
import Foundation

/// 调试：整段动作频率统计（只在 debug 编译里有）。
/// `MACLINGS_GESTURE_STATS=1 .build/debug/Maclings`（或 `=天数`，默认模拟 200 天，先空跑 20 天到稳态）
/// 打印两物种各动作平均每 24 小时做几次，含稀有度冷却。挑动作用的是真的 `Behaviors.pickGesture`、
/// `GestureSchedule` 和 `gestureScore`，只有"每次闲置决策时还有哪些别的候选"是按典型场景简化的（见输出里的假设）。
/// 不造宠物和窗口，不读写长期记忆、不写运行日志。
enum GestureStats {
    static func runIfRequested() -> Bool {
        guard let v = DevEnv["MACLINGS_GESTURE_STATS"] else { return false }
        let n = Int(v) ?? 0
        run(days: n >= 10 ? n : 200)
        return true
    }

    /// 一只模拟宠物
    private final class SimPet {
        let species: PetSpecies
        let personality: Personality
        let schedule = GestureSchedule()
        let known: [Gesture: ClosedRange<Double>]
        var nextAt = 0.0
        var noisyUntil = -1.0
        var decisions = 0
        var gestureDecisions = 0
        /// 动作名 → 每天的次数
        var perDay: [String: [Int]] = [:]
        init(_ s: PetSpecies, personality: Personality) {
            species = s
            self.personality = personality
            known = s.renderer.gestures
        }
    }

    private static func run(days: Int) {
        let warmup = 20
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let pets = [SimPet(SpeciesRegistry.claude, personality: SpeciesRegistry.claude.personality),
                    SimPet(SpeciesRegistry.codex, personality: SpeciesRegistry.codex.personality)]
        let total = Double(warmup + days) * 86400
        var t = 0.0
        while true {
            guard let p = pets.min(by: { $0.nextAt < $1.nextAt }), p.nextAt < total else { break }
            t = p.nextAt
            let now = start.addingTimeInterval(t)
            let day = Int(t / 86400) - warmup
            let noisyBusy = pets.contains { $0 !== p && $0.noisyUntil > t }
            let (key, dur, g) = decide(p.personality, p.known, schedule: p.schedule, noisyBusy: noisyBusy, now: now)
            if day >= 0 { p.decisions += 1 }
            if key == "gesture", let g {
                // 和 Pet.noteGestureStarted 一样：冷却档开始时记时间、抽下一次
                let tier = GestureRarity.tier(of: g.name)
                if tier.hasCooldown {
                    p.schedule.noteStarted(g.name, tier, weight: p.personality.weight("gesture." + g.name), now: now)
                }
                if GestureRarity.noisy.contains(g.name) { p.noisyUntil = t + dur }
                if day >= 0 {
                    p.gestureDecisions += 1
                    var a = p.perDay[g.name] ?? Array(repeating: 0, count: days)
                    a[day] += 1
                    p.perDay[g.name] = a
                }
            }
            // 做完之后的冷却（0.3~1 秒）+ 等下一次思考（0.8 秒一次）
            p.nextAt = t + dur + .random(in: 0.3...1.0) + .random(in: 0...0.8)
        }
        report(pets, days: days)
        // 对比：Codex 不压 "gesture" 权重（1.0.0 之前）时做整段动作的比例
        var old = SpeciesRegistry.codex.personality
        old.weights["gesture"] = 1
        let oldShare = share(old, SpeciesRegistry.codex.renderer.gestures)
        let newShare = share(SpeciesRegistry.codex.personality, SpeciesRegistry.codex.renderer.gestures)
        let clawdShare = share(SpeciesRegistry.claude.personality, SpeciesRegistry.claude.renderer.gestures)
        print(String(format: "\n闲置决策里选整段动作的比例：Clawd %.0f%%，Codex %.0f%%（不压 \"gesture\" 权重时 %.0f%%）",
                     clawdShare * 100, newShare * 100, oldShare * 100))
    }

    /// 一次闲置决策：按 Brain 的办法（分数 × 性格权重 × 0.85~1.15 扰动，三次方加权）在典型候选里挑。
    /// 假设：无聊度每次在 0~0.6 均匀取；一半时间旁边有更高的窗口（jumpUp）；同伴一直在旁边（chat、invite）；
    /// 鼠标不在附近（没有 watchCursor / chaseCursor）；不困、不饿、不是安静模式。
    private static func decide(_ p: Personality, _ known: [Gesture: ClosedRange<Double>], schedule: GestureSchedule,
                               noisyBusy: Bool, now: Date) -> (String, Double, Gesture?) {
        let b = Double.random(in: 0...0.6)
        var cands: [(String, Double, Double)] = [
            ("idle", 0.3, .random(in: 2...5)),
            ("wander", 0.15 + b * 0.6, .random(in: 3...6)),
            ("chat", (0.08 + b * 0.3) * p.sociability, .random(in: 8...20)),
            ("invite", (0.06 + b * 0.35) * p.playfulness, .random(in: 10...25)),
        ]
        if Bool.random() { cands.append(("jumpUp", (0.15 + b * 0.45) * p.adventurousness, .random(in: 2...3))) }
        let g = Behaviors.pickGesture(personality: p, energy: 0.8, schedule: schedule, known,
                                      quiet: false, noisyBusy: noisyBusy, now: now)
        if let g, let r = known[g] {
            cands.append(("gesture", Behaviors.gestureScore(boredom: b, playfulness: p.playfulness), .random(in: r)))
        }
        let ws = cands.map { pow($0.1 * p.weight($0.0) * .random(in: 0.85...1.15), 3) }
        var r = Double.random(in: 0..<ws.reduce(0, +))
        for (c, w) in zip(cands, ws) {
            if r < w { return (c.0, c.2, c.0 == "gesture" ? g : nil) }
            r -= w
        }
        return (cands[0].0, cands[0].2, nil)
    }

    /// 只看比例（不管冷却，冷却档当作没解锁）：决策里选 gesture 的比例
    private static func share(_ p: Personality, _ known: [Gesture: ClosedRange<Double>]) -> Double {
        let schedule = GestureSchedule()
        let now = Date()
        var hit = 0
        let n = 200_000
        for _ in 0..<n where decide(p, known, schedule: schedule, noisyBusy: false, now: now).0 == "gesture" { hit += 1 }
        return Double(hit) / Double(n)
    }

    private static func report(_ pets: [SimPet], days: Int) {
        print("== 整段动作频率统计：模拟 \(days) 天（先空跑 20 天到稳态），每只都整天醒着闲着（实际会睡觉，常见–偶尔档按比例少一些；冷却档按墙上时间，基本不受影响）")
        print("   假设：无聊度 0~0.6 均匀；同伴一直在旁边；一半时间有可跳的窗口；鼠标不在附近；不是安静模式")
        for p in pets {
            let hours = Double(days) * 24
            print("\n## \(p.species.displayName)：闲置决策 \(p.decisions) 次，整段动作占 \(String(format: "%.0f%%", Double(p.gestureDecisions) / Double(max(1, p.decisions)) * 100))，平均每小时 \(String(format: "%.1f", Double(p.gestureDecisions) / hours)) 次")
            let idle = Behaviors.idleGestures(p.known)
            var tierSum: [GestureTier: Double] = [:]
            var rows: [(GestureTier, String, Double, Double)] = []
            for g in idle {
                let a = p.perDay[g.name] ?? Array(repeating: 0, count: days)
                let mean = Double(a.reduce(0, +)) / Double(days)
                let zero = Double(a.filter { $0 == 0 }.count) / Double(days)
                let tier = GestureRarity.tier(of: g.name)
                rows.append((tier, g.name, mean, zero))
                tierSum[tier, default: 0] += mean
            }
            rows.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.2 > $1.2 }
            print("| 档位 | 动作 | 性格权重 | 每 24 小时 | 平均间隔 | 某天一次都没有 |")
            print("|---|---|---|---|---|---|")
            for (tier, name, mean, zero) in rows {
                let gap = mean > 0 ? interval(86400 / mean) : "-"
                let w = p.personality.weight("gesture." + name)
                print("| \(tier.label) | \(name) | \(String(format: "%.2f", w)) | \(String(format: mean >= 10 ? "%.0f" : "%.2f", mean)) | \(gap) | \(String(format: "%.0f%%", zero * 100)) |")
            }
            let sums = GestureTier.allCases.compactMap { t in tierSum[t].map { "\(t.label) \(String(format: $0 >= 10 ? "%.0f" : "%.2f", $0))" } }
            print("档位合计（每 24 小时）：" + sums.joined(separator: "，"))
        }
    }

    private static func interval(_ s: Double) -> String {
        if s >= 86400 { return String(format: "%.1f 天", s / 86400) }
        if s >= 3600 { return String(format: "%.1f 小时", s / 3600) }
        return String(format: "%.0f 分钟", s / 60)
    }
}
#endif
