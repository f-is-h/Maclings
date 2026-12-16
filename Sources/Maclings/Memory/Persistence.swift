import Foundation

// 磁盘格式：编码器、文件结构、版本迁移。
//
// <root>/store.json                 全局信息（schema 版本、创建时间、上次保存时间）
// <root>/relationships.json         宠物之间的关系
// <root>/pets/<uuid>/profile.json   一只宠物的快照（身份、照顾、性格、统计、里程碑、日记）
// <root>/pets/<uuid>/profile.json.bak  每天最多一份的上一版快照（主文件损坏时回退用）
// <root>/pets/<uuid>/events.jsonl   事件日志（追加；超大时滚动成 events-<日期>.jsonl.old）
//
// 所有日期用 ISO8601（毫秒精度、UTC），所有 JSON 键排序，同样的内容永远写出同样的字节。

enum MemoryCodec {
    /// 当前 schema 版本。改文件格式时加 1，并在 MemoryMigration 里补一步迁移。
    static let currentSchema = 1

    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plainFormatter = ISO8601DateFormatter()

    static func string(from date: Date) -> String { formatter.string(from: date) }

    static func date(from string: String) -> Date? {
        formatter.date(from: string) ?? plainFormatter.date(from: string)
    }

    /// 毫秒取整：写进文件再读回来，日期不会差一个浮点误差
    static func rounded(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate * 1000).rounded() / 1000)
    }

    static func makeEncoder(pretty: Bool) -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(MemoryCodec.string(from: date))
        }
        return e
    }

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            guard let date = MemoryCodec.date(from: s) else {
                throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "日期格式不对：\(s)"))
            }
            return date
        }
        return d
    }

    /// 日志文件名、损坏备份后缀用的时间戳：yyyyMMdd-HHmmss（本地时间）
    static func fileStamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }
}

// MARK: - 文件结构

struct StoreFile: Codable, Equatable {
    var schema: Int = MemoryCodec.currentSchema
    var createdAt: Date
    var savedAt: Date
}

struct RelationshipsFile: Codable, Equatable {
    var schema: Int = MemoryCodec.currentSchema
    /// key 是两只宠物 ID 字符串排序后用 "|" 连接
    var items: [String: Relationship] = [:]
    /// 积怨上次结算到哪个时刻
    var settledAt: Date
}

struct PetProfile: Codable, Equatable {
    var schema: Int = MemoryCodec.currentSchema
    var identity: PetIdentity
    var isActive: Bool = true
    var care: CareState = CareState()
    var traits: Traits = Traits()
    var stats: PetStats = PetStats()
    var milestones: [Milestone] = []
    var diary: [DiaryEntry] = []
    var savedAt: Date
}

// MARK: - 迁移

enum MemoryMigration {
    /// 读出 JSON 字典后、解码前调用。按 schema 一步一步升级到当前版本。
    /// 以后改格式时：在这里加 `case N:` 把版本 N 的字典改成 N+1 的样子。
    static func migrate(_ obj: inout [String: Any]) {
        var v = (obj["schema"] as? Int) ?? 1
        while v < MemoryCodec.currentSchema {
            switch v {
            // case 1: ... 升级到 2
            default: break
            }
            v += 1
            obj["schema"] = v
        }
    }

    /// 补默认值：旧文件里缺的字段（后来新加的）用默认值，避免解码失败。
    /// 只在结构体这一层合并（嵌套的字典、数组整体以文件里的为准）。
    static func mergeDefaults<T: Encodable>(_ obj: inout [String: Any], key: String, defaults: T) {
        guard let d = jsonObject(defaults) else { return }
        var cur = (obj[key] as? [String: Any]) ?? [:]
        for (k, v) in d where cur[k] == nil { cur[k] = v }
        obj[key] = cur
    }

    private static func jsonObject<T: Encodable>(_ value: T) -> [String: Any]? {
        guard let data = try? MemoryCodec.makeEncoder(pretty: false).encode(value) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// 把磁盘上的 profile 数据解码成 PetProfile（含迁移和补默认值）。
    /// now：旧档案升级时记"从什么时候开始记"用的时间（读档时传 MemoryStore 的时钟）
    static func decodeProfile(_ data: Data, now: Date = Date()) throws -> PetProfile {
        guard var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.coderReadCorrupt)
        }
        let schema = (obj["schema"] as? Int) ?? 1
        if schema > MemoryCodec.currentSchema { throw MemoryError.newerSchema(schema) }
        migrate(&obj)
        // 1.0.0 之前写的档案：stats 里没有 trackedSince。判断要在补默认值之前做
        let legacyCounters = ((obj["stats"] as? [String: Any])?["trackedSince"]) == nil
        mergeDefaults(&obj, key: "care", defaults: CareState())
        mergeDefaults(&obj, key: "traits", defaults: Traits())
        mergeDefaults(&obj, key: "stats", defaults: PetStats())
        if obj["isActive"] == nil { obj["isActive"] = true }
        if obj["milestones"] == nil { obj["milestones"] = [Any]() }
        if obj["diary"] == nil { obj["diary"] = [Any]() }
        if obj["savedAt"] == nil { obj["savedAt"] = MemoryCodec.string(from: Date()) }
        let fixed = try JSONSerialization.data(withJSONObject: obj)
        var profile = try MemoryCodec.makeDecoder().decode(PetProfile.self, from: fixed)
        if legacyCounters { upgradeCounters(&profile, now: MemoryCodec.rounded(now)) }
        return profile
    }

    /// 1.0.0 补齐计数时新加（或之前一直没记上）的计数
    static let countersAdded1_0 = ["gestureCounts", "behaviorCounts", "jumpCount", "sleepCount",
                                   "thrownIntoEdgeCount", "fallGearCounts", "activeDays"]

    /// 旧档案第一次被 1.0.0 读到：不升 schema，只在 stats 里补数据（旧版 App 读到会忽略多出来的字段）。
    /// - trackedSince 记下这些计数从现在开始才记全，以后按历史补算等级时知道哪段是空白。
    /// - 能从别的数据推出下限的先补上：冷却档动作做过的至少 1 次（gestureLastAt 里有就是做过），
    ///   一起开着 App 的日子至少是写过日记的天数。其余的（睡觉次数、甩到屏幕边、打开降落伞）没有依据，从 0 开始。
    static func upgradeCounters(_ p: inout PetProfile, now: Date) {
        for k in countersAdded1_0 where p.stats.trackedSince[k] == nil { p.stats.trackedSince[k] = now }
        for k in p.stats.gestureLastAt.keys where (p.stats.gestureCounts[k] ?? 0) == 0 { p.stats.gestureCounts[k] = 1 }
        p.stats.activeDays = max(p.stats.activeDays, Set(p.diary.map(\.day)).count)
    }
}

enum MemoryError: Error {
    /// 文件来自更新版本的 App，这里看不懂，不能改它
    case newerSchema(Int)
}
