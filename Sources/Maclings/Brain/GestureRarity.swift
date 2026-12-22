import Foundation

/// 闲置整段动作的稀有度分档（1.0.0）。和物种无关：按动作名字定档，哪个物种会做都一样。
///
/// - 常见 / 普通 / 偶尔：没有冷却，只靠档位基础权重 × 性格权重 `gesture.<名字>` 决定在闲置动作里占多少。
/// - 少见 / 稀有 / 传说：做完一次进入冷却。下次可做的时间 = 开始时刻 + 最短间隔 + 指数分布的额外等待
///   （均值 = 档位的额外均值 ÷ 性格权重，所以 Codex 比 Clawd 爱弹吉他，吉他就来得勤一点）。
///   到点之后就"解锁"，以 `baseWeight` 参加抽签，做完再重新抽下一次的时间。
///   时间按墙上时间算，存进宠物档案（`PetStats.gestureNextAt` / `gestureLastAt`），App 重启、关机都接着算。
/// - 有声音 / 特别吵的特写往稀有端放（吉他是传说档），并登记在 `noisy` 里：同一时间只允许一只做。
///
/// 定档原则和每档期望频率见 docs/DEVELOPMENT.md 5.2。
enum GestureTier: Int, CaseIterable, Comparable {
    case common, normal, occasional, uncommon, rare, legendary

    static func < (a: GestureTier, b: GestureTier) -> Bool { a.rawValue < b.rawValue }

    var label: String { ["常见", "普通", "偶尔", "少见", "稀有", "传说"][rawValue] }

    /// 抽签时的基础权重（再乘性格权重）。冷却档是解锁之后的权重
    var baseWeight: Double {
        switch self {
        case .common: return 1
        case .normal: return 0.5
        case .occasional: return 0.2
        case .uncommon, .rare, .legendary: return 0.6
        }
    }

    /// 冷却档的间隔：最短间隔 + 额外等待的均值（性格权重为 1 时；秒）。没有冷却的档是 nil
    var spacing: (min: TimeInterval, extraMean: TimeInterval)? {
        switch self {
        case .common, .normal, .occasional: return nil
        case .uncommon: return (40 * 60, 110 * 60)         // 约 2.5 小时一次（权重 1）；整档合计单只每小时 1 次以内
        case .rare: return (90 * 60, 2 * 3600)             // 约 3.5 小时一次（权重 1）
        case .legendary: return (24 * 3600, 24 * 3600)     // 约 2 天一次（权重 1）
        }
    }

    var hasCooldown: Bool { spacing != nil }
}

enum GestureRarity {
    /// 动作名 → 档位。只登记闲置时会随便做的（意图里 `idleFlourish` 的和物种特写）；
    /// 没登记的特写按"普通"算。运行日志只记登记过的（说话、吃东西这类场景动作不记）
    static let table: [String: GestureTier] = [
        // 常见：安静的小动作
        "lookAround": .common, "think": .common, "stretch": .common, "laptop": .common,
        "yawn": .common, "idea": .common,
        // 普通
        "wave": .normal, "cheer": .normal, "desktop": .normal, "sway": .normal, "meditate": .normal,
        "tapFoot": .normal, "tiptoe": .normal, "turnAround": .normal, "point": .normal,
        // 偶尔：动静大一点的
        "excited": .occasional, "dance": .occasional, "march": .occasional, "paw": .occasional, "kick": .occasional,
        // 少见：大特写
        "hula": .uncommon, "spark": .uncommon, "confetti": .uncommon,
        // 稀有
        "breakdance": .rare,
        // 传说：有声音的
        "guitar": .legendary,
    ]

    /// 安静的动作：安静模式下闲着时只做这些
    static let calm: Set<String> = ["lookAround", "think", "meditate", "laptop", "desktop", "sway", "idea", "stretch", "yawn"]

    /// 吵的动作（有声音）：同一时间只允许一只做
    static let noisy: Set<String> = ["guitar"]

    /// 同一只两次冷却档动作之间至少隔这么久（电脑关了一夜，几个稀有动作同时到期时不扎堆）
    static let cooldownGap: TimeInterval = 20 * 60

    static func tier(of name: String) -> GestureTier { table[name] ?? .normal }

    /// 性格权重折算成间隔时用的范围（权重 0 的动作本来就不抽）
    static func clampWeight(_ w: Double) -> Double { min(3, max(0.2, w)) }

    /// 平均多久一次（秒），只对冷却档有意义：最短间隔 + 额外均值 ÷ 性格权重
    static func expectedInterval(_ tier: GestureTier, weight: Double) -> TimeInterval? {
        guard let s = tier.spacing else { return nil }
        return s.min + s.extraMean / clampWeight(weight)
    }

    /// 别的宠物正在做吵的动作
    static func noisyInUse(by pets: [Pet], except pet: Pet) -> Bool {
        pets.contains { $0 !== pet && !$0.gestureDone && $0.gesture.map { noisy.contains($0.name) } == true }
    }

    /// 按档位基础权重挑一个（模仿游戏用：不看冷却，调用方先排除冷却档）
    static func weightedPick(_ options: [Gesture]) -> Gesture? {
        let ws = options.map { tier(of: $0.name).baseWeight }
        let total = ws.reduce(0, +)
        guard total > 0 else { return options.randomElement() }
        var r = Double.random(in: 0..<total)
        for (g, w) in zip(options, ws) {
            r -= w
            if r < 0 { return g }
        }
        return options.last
    }
}

/// 一只宠物的冷却档动作时间表：下次什么时候可以做。
/// 有长期记忆时读写 `PetMemory`（存盘），没有（快照、统计模拟）时只在内存里。
final class GestureSchedule {
    private let memory: () -> PetMemory?
    private let rand: () -> Double
    /// 内存里的缓存 / 没有长期记忆时的唯一来源
    private var next: [String: Date] = [:]
    private var lastAny: Date?
    private var lastAnyLoaded = false

    init(memory: @escaping () -> PetMemory? = { nil }, rand: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.memory = memory
        self.rand = rand
    }

    /// 指数分布的额外等待
    private func extraWait(_ tier: GestureTier, weight: Double) -> TimeInterval {
        guard let s = tier.spacing else { return 0 }
        let mean = s.extraMean / GestureRarity.clampWeight(weight)
        return -mean * log(1 - min(rand(), 0.999_999))
    }

    /// 下次可做的时刻。第一次遇到（新宠物、旧档案里没有这个字段）不等于"马上可做"：
    /// 在 0 到一个平均间隔之间随机放一个，免得升级后第一次启动两只同时弹吉他
    private func nextAt(_ name: String, _ tier: GestureTier, weight: Double, now: Date) -> Date {
        if let d = next[name] { return d }
        var d: Date
        if let m = memory(), let saved = m.gestureTiming(name).next {
            // 系统时钟曾被调到未来时，存下来的时刻可能远在以后：夹到"最短间隔 + 4 个平均额外等待"以内，免得卡上几个月
            if let sp = tier.spacing {
                let cap = now.addingTimeInterval(sp.min + 4 * sp.extraMean / GestureRarity.clampWeight(weight))
                d = min(saved, cap)
                if d != saved { m.setGestureTiming(name, last: nil, next: d) }
            } else {
                d = saved
            }
        } else if let m = memory(), let last = m.gestureTiming(name).last, let s = tier.spacing {
            d = last.addingTimeInterval(s.min + extraWait(tier, weight: weight))
            m.setGestureTiming(name, last: nil, next: d)
        } else {
            let mean = GestureRarity.expectedInterval(tier, weight: weight) ?? 0
            d = now.addingTimeInterval(rand() * mean)
            memory()?.setGestureTiming(name, last: nil, next: d)
        }
        next[name] = d
        return d
    }

    /// 最近一次做冷却档动作的时刻（重启后从档案里的 lastAt 取最大的）
    private func lastAnyCooldown() -> Date? {
        if !lastAnyLoaded {
            lastAnyLoaded = true
            lastAny = memory()?.latestGestureAt()
        }
        return lastAny
    }

    /// 现在能不能做（冷却过了、和上一个冷却档动作隔得够久）
    func isReady(_ name: String, _ tier: GestureTier, weight: Double, now: Date) -> Bool {
        guard tier.hasCooldown else { return true }
        // 晚于现在的时刻（时钟往回调过）不算
        if let l = lastAnyCooldown(), l <= now, now.timeIntervalSince(l) < GestureRarity.cooldownGap { return false }
        return now >= nextAt(name, tier, weight: weight, now: now)
    }

    /// 开始做了：记下时间，抽下一次
    func noteStarted(_ name: String, _ tier: GestureTier, weight: Double, now: Date) {
        guard let s = tier.spacing else { return }
        let d = now.addingTimeInterval(s.min + extraWait(tier, weight: weight))
        next[name] = d
        lastAny = now
        lastAnyLoaded = true
        memory()?.setGestureTiming(name, last: now, next: d)
    }
}
