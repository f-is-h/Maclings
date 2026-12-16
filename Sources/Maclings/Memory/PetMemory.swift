import Foundation

// 一只宠物的长期记忆：身份、统计、照顾状态、性格成长、里程碑、日记。
// 现在是只在内存里的最简实现，由记忆模块填充（持久化、成长规则、里程碑）。

struct PetIdentity: Codable, Equatable {
    let id: UUID
    let speciesID: String
    var name: String
    let adoptedAt: Date
}

/// 照顾状态（会随真实时间慢慢下降，App 没开的时候也算，但有下限）
struct CareState: Codable, Equatable {
    /// 饱 1 … 饿 0
    var fullness: Double = 0.85
    /// 不渴 1 … 渴 0
    var hydration: Double = 0.85
    /// 干净 1 … 脏 0
    var cleanliness: Double = 0.9
}

/// 性格成长：在物种默认性格上的偏移，以及几个新长出来的特质。都变化得很慢、有上限。
struct Traits: Codable, Equatable {
    // 对 Personality 同名字段的偏移（加在物种默认值上）
    var curiosity: Double = 0
    var playfulness: Double = 0
    var sociability: Double = 0
    var adventurousness: Double = 0
    var sleepiness: Double = 0
    /// 黏人 0 … 1
    var affection: Double = 0.3
    /// 胆量 -1（警惕）… 1（胆大）
    var boldness: Double = 0
    /// 夜猫子 0 … 1
    var nightOwl: Double = 0
    /// 脾气 0（温和）… 1（火爆）
    var temper: Double = 0.3
    /// 对主人的信任 -1（见了鼠标就躲）… 1（黏着鼠标撒娇）。比性格变得快：几天的对待就能看出来
    var ownerTrust: Double = 0.2
    /// 对单个行为 / 整段动作的偏好：key 是行为 key 或 "gesture.<名字>"，
    /// 值 0 = 没偏好，0.3 = 这项的权重乘 1.3，-0.3 = 乘 0.7（上限 0.6，下限 -0.5）
    var preferences: [String: Double] = [:]
    /// 被甩之后往哪边长：0 = 还没被甩过，1 = 胆大，-1 = 警惕。第一次被甩时随机决定，之后不变。
    var boldnessDirection: Int = 0
}

struct Milestone: Codable, Equatable {
    /// 唯一键，比如 "firstPetted"
    let key: String
    let date: Date
    /// 给人看的一句话
    let note: String
}

struct DiaryEntry: Codable, Equatable {
    /// yyyy-MM-dd
    let day: String
    /// 用宠物自己的文字写的（读不懂）
    let text: String
    /// 翻译
    let translation: String
}

/// 统计指标：能记的都记
struct PetStats: Codable, Equatable {
    // 陪伴
    var companionSeconds: Double = 0
    var awakeWithOwnerSeconds: Double = 0
    var longestSessionSeconds: Double = 0
    var sessions: Int = 0
    // 被照顾
    var pettedCount: Int = 0
    var pettedSeconds: Double = 0
    var pokedCount: Int = 0
    var fedCount: Int = 0
    var wateredCount: Int = 0
    var bathedCount: Int = 0
    var lastCaredAt: Date?
    // 被欺负
    var pickedUpCount: Int = 0
    var thrownCount: Int = 0
    var maxThrowSpeed: Double = 0
    var dizzyCount: Int = 0
    // 自己的生活
    var behaviorCounts: [String: Int] = [:]
    var gestureCounts: [String: Int] = [:]
    /// 1.0.0：冷却档整段动作（少见 / 稀有 / 传说，见 GestureRarity）上次开始的时间、下次可以做的时间。
    /// key 是动作名。旧档案里没有这两个字段，解码时 mergeDefaults 补成空字典
    var gestureLastAt: [String: Date] = [:]
    var gestureNextAt: [String: Date] = [:]
    var sleptSeconds: Double = 0
    var walkedPoints: Double = 0
    var jumpCount: Int = 0
    var maxJumpHeight: Double = 0
    var appsVisited: [String: Int] = [:]
    var bubbleFloats: Int = 0
    var bubblePops: Int = 0
    var cursorShakesSeen: Int = 0
    // 和同伴
    var chats: Int = 0
    var quarrels: Int = 0
    var fights: Int = 0
    var fightsWon: Int = 0
    var reconciles: Int = 0
    var sleptTogether: Int = 0
    var carriedCount: Int = 0
    var carriedOtherCount: Int = 0
    var stoodOnHeadCount: Int = 0
    var beenStoodOnCount: Int = 0
    var imitateCount: Int = 0
    var hideAndSeekGames: Int = 0
    var collisions: Int = 0
    // 和真实世界
    var lateNightSeconds: Double = 0
    /// 给小组件之家添过几样装饰、最近一样是什么（HomeDecor 的 rawValue）
    var homeDecorations: Int = 0
    var lastHomeDecor: String = ""
    // 最近发生过什么（算心情用）
    var lastPettedAt: Date?
    var lastBulliedAt: Date?
}


final class PetMemory {
    private(set) var identity: PetIdentity
    /// 在桌面上（true）还是被送回家了（false）
    var isActive: Bool = true
    private(set) var stats = PetStats()
    var care = CareState()
    private(set) var traits = Traits()
    private(set) var milestones: [Milestone] = []
    private(set) var diary: [DiaryEntry] = []

    /// 时钟（测试时换成模拟时间）。MemoryStore 会统一设置。
    var clock: () -> Date = { Date() }
    /// 第一次被甩时决定往哪边长用的随机源（测试时换掉）
    var randomBool: () -> Bool = { Bool.random() }
    /// 有新里程碑时立即回调（也可以用 takeNewMilestones() 轮询）
    var onMilestone: ((Milestone) -> Void)?
    /// 事件日志，由 MemoryStore 挂上；没挂（纯内存使用）就不写日志
    var log: EventLog?

    private var newMilestones: [Milestone] = []
    private var milestoneKeys = Set<String>()

    // tick 的临时状态（不存盘）
    private var housekeepAccum = 0.0
    private var lateNightAccum = 0.0
    private var inSession = false
    private var sessionSeconds = 0.0
    private var idleGap = 0.0

    init(identity: PetIdentity) {
        self.identity = identity
    }

    /// 从磁盘快照恢复
    convenience init(profile: PetProfile) {
        self.init(identity: profile.identity)
        isActive = profile.isActive
        care = profile.care
        traits = profile.traits
        stats = profile.stats
        milestones = profile.milestones
        diary = profile.diary
        milestoneKeys = Set(profile.milestones.map(\.key))
    }

    var id: UUID { identity.id }

    func rename(_ name: String) { identity.name = name }

    /// 当前时间（毫秒取整，存盘后读回来完全一致）
    private func now() -> Date { MemoryCodec.rounded(clock()) }

    /// 导出快照（存盘用）
    func makeProfile(savedAt: Date) -> PetProfile {
        PetProfile(identity: identity, isActive: isActive, care: care, traits: traits, stats: stats,
                   milestones: milestones, diary: diary, savedAt: savedAt)
    }

    /// 把攒着的高频事件写进日志。force = true 时全部写出（退出前）。
    func flushLog(force: Bool = false) {
        log?.flush(now: now(), force: force)
    }

    // MARK: - 冷却档整段动作的时间表（GestureSchedule 读写）

    func gestureTiming(_ name: String) -> (last: Date?, next: Date?) {
        (stats.gestureLastAt[name], stats.gestureNextAt[name])
    }

    /// last 为 nil 时只改下次可做的时间
    func setGestureTiming(_ name: String, last: Date?, next: Date) {
        if let last { stats.gestureLastAt[name] = MemoryCodec.rounded(last) }
        stats.gestureNextAt[name] = MemoryCodec.rounded(next)
    }

    /// 最近一次做冷却档动作的时间
    func latestGestureAt() -> Date? { stats.gestureLastAt.values.max() }

    // MARK: - 常用只读属性

    /// 领养至今多少天（小数）
    var companionDays: Double { max(0, now().timeIntervalSince(identity.adoptedAt) / 86400) }
    var isHungry: Bool { care.fullness < 0.3 }
    var isThirsty: Bool { care.hydration < 0.3 }
    var isDirty: Bool { care.cleanliness < 0.3 }
    /// 有任何一项需要照顾
    var needsCare: Bool { isHungry || isThirsty || isDirty }
    /// 距离上次被照顾（喂食、喂水、洗澡、摸）过了多少小时；从来没被照顾过就从领养算
    var hoursSinceCared: Double {
        now().timeIntervalSince(stats.lastCaredAt ?? identity.adoptedAt) / 3600
    }

    // MARK: - 记录事件

    /// 记一件事：写日志、累加统计、推动成长、检查里程碑
    func record(_ event: PetEvent) {
        let t = now()
        log?.append(event, at: t)
        // 一次"摸"可能分成好几段上报：和上一段间隔超过 5 秒才算新的一次
        var newPett = false
        if case .petted = event {
            newPett = stats.lastPettedAt.map { t.timeIntervalSince($0) > Self.pettEpisodeGap } ?? true
        }
        applyStats(event, at: t, newPett: newPett)
        applyCare(event, at: t)
        applyGrowth(event, newPett: newPett)
        checkMilestones(event)
    }

    private func applyStats(_ e: PetEvent, at t: Date, newPett: Bool) {
        switch e {
        case .petted(let s):
            if newPett { stats.pettedCount += 1 }
            stats.pettedSeconds += s
            stats.lastPettedAt = t
        case .poked: stats.pokedCount += 1
        case .fed: stats.fedCount += 1
        case .watered: stats.wateredCount += 1
        case .bathed: stats.bathedCount += 1
        case .pickedUp: stats.pickedUpCount += 1; stats.lastBulliedAt = t
        case .thrown(let v):
            stats.thrownCount += 1
            stats.maxThrowSpeed = max(stats.maxThrowSpeed, v)
            stats.lastBulliedAt = t
        case .knockedDizzy: stats.dizzyCount += 1; stats.lastBulliedAt = t
        case .behavior(let k): stats.behaviorCounts[k, default: 0] += 1
        case .gesture(let g): stats.gestureCounts[g, default: 0] += 1
        case .slept(let s): stats.sleptSeconds += s
        case .walked(let p): stats.walkedPoints += p
        case .jumped(let h): stats.jumpCount += 1; stats.maxJumpHeight = max(stats.maxJumpHeight, h)
        case .visitedApp(let a): stats.appsVisited[a, default: 0] += 1
        case .floatedOnBubble: stats.bubbleFloats += 1
        case .bubblePopped: stats.bubblePops += 1
        case .sawCursorShake: stats.cursorShakesSeen += 1
        case .chatted: stats.chats += 1
        case .quarreled: stats.quarrels += 1
        case .fought(_, let won): stats.fights += 1; if won { stats.fightsWon += 1 }
        case .reconciled: stats.reconciles += 1
        case .sleptTogether: stats.sleptTogether += 1
        case .carried: stats.carriedCount += 1
        case .carriedOther: stats.carriedOtherCount += 1
        case .stoodOnHead: stats.stoodOnHeadCount += 1
        case .beenStoodOn: stats.beenStoodOnCount += 1
        case .imitated: stats.imitateCount += 1
        case .playedHideAndSeek: stats.hideAndSeekGames += 1
        case .collided: stats.collisions += 1
        case .lateNight(let s): stats.lateNightSeconds += s
        case .decoratedHome(let item): stats.homeDecorations += 1; stats.lastHomeDecor = item
        }
    }

    // MARK: - 照顾

    static let pettEpisodeGap = 5.0
    /// 每秒下降多少（醒着）：饱 8 小时见底、渴 6 小时、脏 1.5 天
    static let fullnessPerSecond = 1.0 / (8 * 3600)
    static let hydrationPerSecond = 1.0 / (6 * 3600)
    static let cleanlinessPerSecond = 1.0 / (36 * 3600)
    /// 睡着时下降的速度倍数
    static let sleepFactor = 0.5
    /// 离线（App 没开）时的下降倍数和下限：最多降到 0.35，不会几天没开就饿坏
    static let offlineFactor = 0.5
    static let offlineFloor = 0.35

    private func applyCare(_ e: PetEvent, at t: Date) {
        switch e {
        case .fed:
            care.fullness = min(1, care.fullness + 0.35)
            stats.lastCaredAt = t
        case .watered:
            care.hydration = min(1, care.hydration + 0.4)
            stats.lastCaredAt = t
        case .bathed:
            care.cleanliness = min(1, care.cleanliness + 0.6)
            stats.lastCaredAt = t
        case .petted:
            stats.lastCaredAt = t
        default: break
        }
    }

    private func decayCare(_ dt: Double, factor: Double) {
        care.fullness = max(0, care.fullness - dt * Self.fullnessPerSecond * factor)
        care.hydration = max(0, care.hydration - dt * Self.hydrationPerSecond * factor)
        care.cleanliness = max(0, care.cleanliness - dt * Self.cleanlinessPerSecond * factor)
    }

    /// 离线补算：按离线时长下降，但不会降到下限以下（本来就比下限低的不再降）。
    /// 被送回家的宠物（isActive == false）不算。
    func applyOffline(seconds: Double) {
        guard seconds > 0, isActive else { return }
        func drop(_ v: Double, _ rate: Double) -> Double {
            let target = v - seconds * rate * Self.offlineFactor
            return max(target, min(v, Self.offlineFloor))
        }
        care.fullness = drop(care.fullness, Self.fullnessPerSecond)
        care.hydration = drop(care.hydration, Self.hydrationPerSecond)
        care.cleanliness = drop(care.cleanliness, Self.cleanlinessPerSecond)
    }

    // MARK: - tick

    /// 每帧调用：累加陪伴时间、照顾状态随时间下降
    /// - awake: 宠物醒着；ownerActive: 主人最近在用电脑；lateNight: 现在是深夜
    /// 说明：
    /// - 深夜陪伴（lateNight && ownerActive）由这里自己累加并合并成 .lateNight 事件，调用方不用另外 record。
    /// - 睡觉时长（.slept）、走路（.walked）仍由调用方 record。
    /// - 一次 dt 超过 30 秒（电脑睡眠、卡住）按"离线"补算照顾状态，不计入陪伴时长。
    func tick(dt: Double, awake: Bool, ownerActive: Bool, lateNight: Bool) {
        guard dt > 0 else { return }
        if dt > 30 { applyOffline(seconds: dt); return }

        stats.companionSeconds += dt
        if awake && ownerActive { stats.awakeWithOwnerSeconds += dt }

        // 会话：主人连续在场的一段陪伴；主人离开超过 5 分钟就结束
        if ownerActive {
            idleGap = 0
            if !inSession { inSession = true; sessionSeconds = 0; stats.sessions += 1 }
        } else {
            idleGap += dt
            if idleGap > 300 { inSession = false }
        }
        if inSession {
            sessionSeconds += dt
            if sessionSeconds > stats.longestSessionSeconds { stats.longestSessionSeconds = sessionSeconds }
        }

        decayCare(dt, factor: awake ? 1 : Self.sleepFactor)
        if lateNight && ownerActive { lateNightAccum += dt }

        housekeepAccum += dt
        if housekeepAccum >= 5 {
            housekeep(housekeepAccum)
            housekeepAccum = 0
        }
    }

    /// 每 5 秒（tick 时间）做一次：写日志、深夜累计、性格回归、被冷落、陪伴天数里程碑
    private func housekeep(_ dt: Double) {
        let t = now()
        log?.flush(now: t)
        if lateNightAccum >= 1 {
            let s = lateNightAccum
            lateNightAccum = 0
            record(.lateNight(seconds: s))
        }
        regress(dt)
        // 长期没人照顾：越来越不黏人
        let cold = hoursSinceCared
        if cold > 72 { nudge(\.affection, -(dt / 3600) * 0.0001) }
        let days = t.timeIntervalSince(identity.adoptedAt) / 86400
        for m in MilestoneBook.dayMarks where days >= m.days { unlock(m.key) }
    }

    // MARK: - 心情

    /// 当下心情 -1 … 1：饱、渴、干净打底，最近被摸/照顾加分，最近被欺负和长期没人理扣分
    var mood: Double {
        let t = now()
        let careScore = 0.4 * (care.fullness - 0.5) * 2 + 0.35 * (care.hydration - 0.5) * 2 + 0.25 * (care.cleanliness - 0.5) * 2
        var m = 0.7 * careScore
        if let p = stats.lastPettedAt { m += 0.25 * max(0, 1 - t.timeIntervalSince(p) / 1800) }
        if let c = stats.lastCaredAt { m += 0.1 * max(0, 1 - t.timeIntervalSince(c) / 7200) }
        if let b = stats.lastBulliedAt { m -= 0.35 * max(0, 1 - t.timeIntervalSince(b) / 600) }
        let cold = hoursSinceCared
        if cold > 24 { m -= min(0.3, (cold - 24) / 48 * 0.3) }
        return min(1, max(-1, m))
    }

    // MARK: - 成长

    private struct TraitSpec {
        let neutral: Double
        let lo: Double
        let hi: Double
    }

    /// 每个特质的中性值和上下限。偏移类的（curiosity 等）中性 0、上限 ±0.4；
    /// 新长出来的特质也有上限，几乎不可能被推到头。
    private static let specs: [WritableKeyPath<Traits, Double>: TraitSpec] = [
        \.curiosity: TraitSpec(neutral: 0, lo: -0.4, hi: 0.4),
        \.playfulness: TraitSpec(neutral: 0, lo: -0.4, hi: 0.4),
        \.sociability: TraitSpec(neutral: 0, lo: -0.4, hi: 0.4),
        \.adventurousness: TraitSpec(neutral: 0, lo: -0.4, hi: 0.4),
        \.sleepiness: TraitSpec(neutral: 0, lo: -0.4, hi: 0.4),
        \.affection: TraitSpec(neutral: 0.3, lo: 0.0, hi: 0.85),
        \.boldness: TraitSpec(neutral: 0, lo: -0.8, hi: 0.8),
        \.nightOwl: TraitSpec(neutral: 0, lo: 0, hi: 0.8),
        \.temper: TraitSpec(neutral: 0.3, lo: 0.05, hi: 0.85),
        \.ownerTrust: TraitSpec(neutral: 0.2, lo: -0.8, hi: 0.9),
    ]
    static let preferenceRange: ClosedRange<Double> = -0.5 ... 0.6
    /// 性格偏移回归中性的时间常数：约 200 天回归掉 63%（每天约 0.5%）
    static let regressTau = 200.0 * 86400

    /// 推动一个特质：越接近上限推得越慢（饱和），到上限就推不动
    private func nudge(_ kp: WritableKeyPath<Traits, Double>, _ amount: Double) {
        guard let s = Self.specs[kp], amount != 0 else { return }
        var v = traits[keyPath: kp]
        let room = amount > 0
            ? (s.hi - v) / max(s.hi - s.neutral, 1e-9)
            : (v - s.lo) / max(s.neutral - s.lo, 1e-9)
        v += amount * min(max(room, 0), 1)
        traits[keyPath: kp] = min(s.hi, max(s.lo, v))
    }

    private func prefer(_ key: String, _ amount: Double) {
        let r = Self.preferenceRange
        var v = traits.preferences[key] ?? 0
        let room = (r.upperBound - v) / r.upperBound
        v += amount * min(max(room, 0), 1)
        traits.preferences[key] = min(r.upperBound, max(r.lowerBound, v))
    }

    private func regress(_ dt: Double) {
        let f = exp(-dt / Self.regressTau)
        for (kp, s) in Self.specs {
            let v = traits[keyPath: kp]
            traits[keyPath: kp] = s.neutral + (v - s.neutral) * f
        }
        if !traits.preferences.isEmpty {
            for (k, v) in traits.preferences {
                let nv = v * f
                traits.preferences[k] = abs(nv) < 0.0005 ? nil : nv
            }
        }
    }

    /// 每种经历推多少。数字都很小：每次被摸只有万分之几，几周的正常相处才看得出来。
    private func applyGrowth(_ e: PetEvent, newPett: Bool) {
        switch e {
        case .petted(let s):
            let secs = min(max(s, 0), 10)
            nudge(\.affection, 0.00008 * secs)
            nudge(\.sociability, 0.00004 * secs)
            nudge(\.ownerTrust, 0.0004 * secs)
            if newPett {
                nudge(\.ownerTrust, 0.004)
                nudge(\.affection, 0.0003)
                nudge(\.sociability, 0.0002)
                nudge(\.temper, -0.0001)
            }
        case .poked:
            nudge(\.ownerTrust, 0.0005)
            nudge(\.temper, 0.0002)
            nudge(\.affection, -0.0001)
        case .fed:
            nudge(\.ownerTrust, 0.01)
            nudge(\.affection, 0.0004)
        case .watered:
            nudge(\.ownerTrust, 0.006)
            nudge(\.affection, 0.0002)
        case .bathed:
            nudge(\.ownerTrust, 0.004)
            nudge(\.affection, 0.0003)
            nudge(\.temper, -0.0001)
        case .pickedUp:
            nudge(\.ownerTrust, -0.001)
            nudge(\.temper, 0.00005)
        case .thrown(let speed):
            if traits.boldnessDirection == 0 { traits.boldnessDirection = randomBool() ? 1 : -1 }
            let d = Double(traits.boldnessDirection)
            let k = min(max(speed / 1000, 0.5), 2)
            nudge(\.ownerTrust, -0.006 * k)
            nudge(\.boldness, d * 0.002 * k)
            nudge(\.adventurousness, d * 0.0006 * k)
        case .knockedDizzy:
            nudge(\.ownerTrust, -0.004)
            if traits.boldnessDirection != 0 { nudge(\.boldness, Double(traits.boldnessDirection) * 0.001) }
        case .behavior(let key):
            prefer(key, 0.0002 * moodScale)
        case .gesture(let name):
            prefer("gesture.\(name)", 0.0008 * moodScale)
        case .jumped:
            nudge(\.playfulness, 0.00005)
        case .visitedApp:
            nudge(\.curiosity, 0.0001)
        case .floatedOnBubble:
            nudge(\.adventurousness, 0.0004)
            nudge(\.curiosity, 0.0002)
        case .bubblePopped:
            nudge(\.playfulness, 0.0002)
        case .sawCursorShake:
            nudge(\.curiosity, 0.00005)
        case .chatted:
            nudge(\.sociability, 0.0003)
        case .quarreled:
            nudge(\.temper, 0.0004)
            nudge(\.sociability, -0.0002)
        case .fought(_, let won):
            nudge(\.temper, 0.001)
            nudge(\.boldness, won ? 0.0005 : -0.0005)
        case .reconciled:
            nudge(\.temper, -0.0008)
            nudge(\.sociability, 0.0006)
        case .sleptTogether:
            nudge(\.sociability, 0.0005)
            nudge(\.affection, 0.0002)
        case .carried:
            nudge(\.sociability, 0.0003)
        case .carriedOther:
            nudge(\.sociability, 0.0002)
        case .stoodOnHead:
            nudge(\.playfulness, 0.0004)
        case .beenStoodOn:
            nudge(\.sociability, 0.0001)
        case .imitated:
            nudge(\.sociability, 0.0003)
            nudge(\.playfulness, 0.0002)
        case .playedHideAndSeek:
            nudge(\.playfulness, 0.0004)
        case .collided:
            nudge(\.temper, 0.00005)
        case .lateNight(let s):
            nudge(\.nightOwl, 0.000003 * min(s, 600))
        case .decoratedHome:
            nudge(\.curiosity, 0.0003)
            nudge(\.affection, 0.0002)
        case .slept, .walked:
            break
        }
    }

    /// 心情好的时候做的事更容易变成偏好
    private var moodScale: Double { 0.4 + 0.6 * (mood + 1) / 2 }

    /// 物种默认性格 + 成长偏移 = 现在的性格
    func personality(from base: Personality) -> Personality {
        var p = base
        let t = traits
        func fit(_ v: Double) -> Double { min(2.2, max(0.2, v)) }
        /// 总偏移不超过 ±0.5
        func off(_ v: Double) -> Double { min(0.5, max(-0.5, v)) }
        p.curiosity = fit(base.curiosity + off(t.curiosity))
        p.playfulness = fit(base.playfulness + off(t.playfulness))
        // 黏人的更爱社交；胆大的更爱冒险；夜猫子没那么容易困
        p.sociability = fit(base.sociability + off(t.sociability + (t.affection - 0.3) * 0.4))
        p.adventurousness = fit(base.adventurousness + off(t.adventurousness + t.boldness * 0.3))
        p.sleepiness = fit(base.sleepiness + off(t.sleepiness - t.nightOwl * 0.3))
        for (k, pref) in t.preferences {
            p.weights[k] = (p.weights[k] ?? 1) * (1 + pref)
        }
        return p
    }

    // MARK: - 里程碑

    /// 取走新触发的里程碑（给界面展示用，取完就清空）
    func takeNewMilestones() -> [Milestone] {
        defer { newMilestones.removeAll() }
        return newMilestones
    }

    /// 触发一个里程碑；已经有了就什么都不做。返回是不是新触发的。
    @discardableResult
    func unlock(_ key: String) -> Bool {
        guard !milestoneKeys.contains(key) else { return false }
        let m = Milestone(key: key, date: now(), note: MilestoneBook.note(for: key, name: identity.name))
        milestoneKeys.insert(key)
        milestones.append(m)
        newMilestones.append(m)
        onMilestone?(m)
        return true
    }

    func hasMilestone(_ key: String) -> Bool { milestoneKeys.contains(key) }

    private func checkMilestones(_ e: PetEvent) {
        switch e {
        case .petted:
            unlock("firstPetted")
            if stats.pettedCount >= 100 { unlock("petted100") }
            if stats.pettedCount >= 1000 { unlock("petted1000") }
        case .poked: unlock("firstPoked")
        case .fed: unlock("firstFed")
        case .watered: unlock("firstWatered")
        case .bathed: unlock("firstBathed")
        case .pickedUp: unlock("firstPickedUp")
        case .thrown: unlock("firstThrown")
        case .knockedDizzy: unlock("firstDizzy")
        case .visitedApp: unlock("firstApp")
        case .floatedOnBubble: unlock("firstBubbleRide")
        case .bubblePopped: unlock("firstBubblePop")
        case .sawCursorShake: unlock("firstCursorShake")
        case .chatted: unlock("firstChat")
        case .quarreled: unlock("firstQuarrel")
        case .fought(_, let won):
            unlock("firstFight")
            if won { unlock("firstWin") }
        case .reconciled: unlock("firstReconcile")
        case .sleptTogether: unlock("firstSleepTogether")
        case .carried: unlock("firstCarried")
        case .carriedOther: unlock("firstCarriedOther")
        case .stoodOnHead: unlock("firstStoodOnHead")
        case .beenStoodOn: unlock("firstBeenStoodOn")
        case .imitated: unlock("firstImitated")
        case .playedHideAndSeek: unlock("firstHideAndSeek")
        case .lateNight:
            if stats.lateNightSeconds >= 60 { unlock("firstLateNight") }
        case .decoratedHome:
            unlock("firstHomeDecor")
        case .behavior, .gesture, .slept, .walked, .jumped, .collided:
            break
        }
    }

    func addDiary(_ entry: DiaryEntry) { diary.append(entry) }
}
