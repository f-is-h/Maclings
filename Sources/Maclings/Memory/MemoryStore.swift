import Foundation

// 所有宠物的记忆、宠物之间的关系，以及它们在磁盘上的存放。
// 现在是只在内存里的最简实现，由记忆模块填充持久化。

/// 两只宠物之间的关系（对称，存一份）
struct Relationship: Codable, Equatable {
    /// 好感 -1 … 1
    var affinity: Double = 0.3
    /// 积怨 0 … 1（吵架、被打会涨，和好、时间会消）
    var grudge: Double = 0
    var chats: Int = 0
    var quarrels: Int = 0
    var fights: Int = 0
    /// 每只赢了几次（key 是宠物 ID 字符串）
    var wins: [String: Int] = [:]
    var sleptTogether: Int = 0
    var lastFight: Date?
    var lastReconcile: Date?

    /// 平常的好感：好感偏低时会随时间慢慢回到这里
    static let baselineAffinity = 0.3

    /// 一次变化的递减：越到底，坏事的影响越小（积怨涨得越来越慢、好感跌得越来越慢），
    /// 不会因为接连几次冲突就一路掉到底、再也爬不回来。好事不打折。
    static func damped(_ new: Relationship, from old: Relationship) -> Relationship {
        var r = new
        let dg = new.grudge - old.grudge
        if dg > 0 { r.grudge = old.grudge + dg * (1 - old.grudge) * (1 - old.grudge) }
        let da = new.affinity - old.affinity
        if da < 0 { r.affinity = old.affinity + da * (old.affinity + 1) / 2 }
        r.affinity = min(1, max(-1, r.affinity))
        r.grudge = min(1, max(0, r.grudge))
        return r
    }
}

final class MemoryStore {
    /// 数据目录。debug 编译里环境变量 MACLINGS_DATA_DIR 可以改（开发测试时用，避免写进正式数据）；release 里不认
    static func defaultRoot() -> URL {
        #if DEBUG
        if let custom = DevEnv["MACLINGS_DATA_DIR"] {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Maclings", isDirectory: true)
    }

    /// 积怨完全消退需要的时间（线性）：2 天
    static let grudgeFadeSeconds = 2.0 * 86400
    /// 好感偏低时回到平常（baselineAffinity）的速度：每天回升多少
    static let affinityRecoverPerDay = 0.6
    /// 主文件的备份最多一天做一份
    static let backupInterval: TimeInterval = 86400

    let root: URL
    private(set) var pets: [PetMemory] = []
    private var relationships: [String: Relationship] = [:]

    /// 时钟（测试时换成模拟时间），会同步给所有宠物
    var clock: () -> Date = { Date() } {
        didSet { for p in pets { p.clock = clock } }
    }
    /// load 时遇到的问题（损坏文件、回退备份等），给日志或界面看
    private(set) var loadWarnings: [String] = []
    /// 数据来自更新版本的 App：只读，不会覆盖它
    private(set) var isReadOnly = false

    private var createdAt: Date?
    private var settledAt: Date?
    /// 每个文件上次写出的内容（用来跳过没变化的写入）
    private var written: [URL: Data] = [:]
    private var stamps: [URL: Date] = [:]

    init(root: URL) {
        self.root = root
    }

    private var storeURL: URL { root.appendingPathComponent("store.json") }
    private var relationshipsURL: URL { root.appendingPathComponent("relationships.json") }
    private var petsDir: URL { root.appendingPathComponent("pets", isDirectory: true) }
    private func petDir(_ id: UUID) -> URL { petsDir.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func profileURL(_ id: UUID) -> URL { petDir(id).appendingPathComponent("profile.json") }

    private func now() -> Date { MemoryCodec.rounded(clock()) }

    // MARK: - 读

    /// 从磁盘读入所有宠物和关系。第一次运行时什么都没有。
    /// 损坏的文件改名成 <原名>.corrupt-<时间> 留着，其余照常读，不会崩溃；
    /// 宠物离线期间的照顾状态下降、积怨消退在这里补算。
    func load() {
        pets = []
        relationships = [:]
        loadWarnings = []
        isReadOnly = false
        written = [:]
        stamps = [:]
        let t = now()
        let fm = FileManager.default
        try? fm.createDirectory(at: petsDir, withIntermediateDirectories: true)

        // 全局信息
        var lastSaved: Date?
        if let data = fm.contents(atPath: storeURL.path) {
            do {
                var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? { throw CocoaError(.coderReadCorrupt) }()
                let schema = (obj["schema"] as? Int) ?? 1
                if schema > MemoryCodec.currentSchema { throw MemoryError.newerSchema(schema) }
                MemoryMigration.migrate(&obj)
                let f = try MemoryCodec.makeDecoder().decode(StoreFile.self, from: JSONSerialization.data(withJSONObject: obj))
                createdAt = f.createdAt
                lastSaved = f.savedAt
            } catch MemoryError.newerSchema(let v) {
                isReadOnly = true
                loadWarnings.append("store.json 是更新版本（schema \(v)）写的，本次只读，不会覆盖")
            } catch {
                quarantine(storeURL, reason: "store.json 损坏")
            }
        }
        if createdAt == nil { createdAt = t }

        // 关系
        settledAt = lastSaved
        if let data = fm.contents(atPath: relationshipsURL.path) {
            do {
                var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? { throw CocoaError(.coderReadCorrupt) }()
                let schema = (obj["schema"] as? Int) ?? 1
                if schema > MemoryCodec.currentSchema { throw MemoryError.newerSchema(schema) }
                MemoryMigration.migrate(&obj)
                if obj["settledAt"] == nil { obj["settledAt"] = MemoryCodec.string(from: lastSaved ?? t) }
                let f = try MemoryCodec.makeDecoder().decode(RelationshipsFile.self, from: JSONSerialization.data(withJSONObject: obj))
                relationships = f.items
                settledAt = f.settledAt
            } catch MemoryError.newerSchema(let v) {
                isReadOnly = true
                loadWarnings.append("relationships.json 是更新版本（schema \(v)）写的，本次只读")
            } catch {
                quarantine(relationshipsURL, reason: "relationships.json 损坏")
            }
        }
        if settledAt == nil { settledAt = t }
        settleRelationships()

        // 宠物
        let dirs = (try? fm.contentsOfDirectory(at: petsDir, includingPropertiesForKeys: nil)) ?? []
        for dir in dirs where UUID(uuidString: dir.lastPathComponent) != nil {
            if let m = loadPet(in: dir, now: t) { pets.append(m) }
        }
        pets.sort { ($0.identity.adoptedAt, $0.id.uuidString) < ($1.identity.adoptedAt, $1.id.uuidString) }
        sweepReleased()
    }

    private func loadPet(in dir: URL, now t: Date) -> PetMemory? {
        let file = dir.appendingPathComponent("profile.json")
        let bak = dir.appendingPathComponent("profile.json.bak")
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return nil }
        var profile: PetProfile?
        var usedBackup = false
        do {
            profile = try MemoryMigration.decodeProfile(try Data(contentsOf: file), now: t)
        } catch MemoryError.newerSchema(let v) {
            isReadOnly = true
            loadWarnings.append("\(dir.lastPathComponent) 是更新版本（schema \(v)）写的，本次只读")
            return nil
        } catch {
            quarantine(file, reason: "\(dir.lastPathComponent)/profile.json 损坏")
            if let data = fm.contents(atPath: bak.path), let p = try? MemoryMigration.decodeProfile(data, now: t) {
                profile = p
                usedBackup = true
                loadWarnings.append("\(dir.lastPathComponent) 已回退到备份（可能少了最近一天的变化）")
            }
        }
        guard let profile else {
            loadWarnings.append("\(dir.lastPathComponent) 没有可用的备份，这只宠物没能读回来")
            return nil
        }
        let m = PetMemory(profile: profile)
        m.clock = clock
        m.log = EventLog(dir: dir)
        m.applyOffline(seconds: t.timeIntervalSince(profile.savedAt))
        // 已经满足条件但还没有的里程碑（旧档案升级、新版本新加的）静默补上；要在挂好时钟之后
        m.catchUpMilestones()
        if usedBackup { written[file] = nil }
        return m
    }

    /// 把坏文件改名留作证据：<名字>.corrupt-<时间>
    private func quarantine(_ url: URL, reason: String) {
        let fm = FileManager.default
        let stamp = MemoryCodec.fileStamp(now())
        var dest = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".corrupt-" + stamp)
        var n = 1
        while fm.fileExists(atPath: dest.path) {
            dest = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".corrupt-" + stamp + "-\(n)")
            n += 1
        }
        do {
            try fm.moveItem(at: url, to: dest)
            loadWarnings.append("\(reason)，已改名为 \(dest.lastPathComponent)")
        } catch {
            loadWarnings.append("\(reason)，改名备份也失败了：\(error.localizedDescription)")
        }
    }

    // MARK: - 宠物和关系

    /// 领养一只新宠物（物种默认状态）
    @discardableResult
    func adopt(speciesID: String, name: String) -> PetMemory {
        let t = now()
        let id = UUID()
        let m = PetMemory(identity: PetIdentity(id: id, speciesID: speciesID, name: name, adoptedAt: t))
        m.clock = clock
        m.log = EventLog(dir: petDir(id))
        m.unlock("adopted")
        pets.append(m)
        save()
        return m
    }

    func memory(id: UUID) -> PetMemory? { pets.first { $0.id == id } }

    enum ReleaseResult { case released, notFound, active, readOnly, failed }

    /// 放生改名后的目录前缀：`load` 只认 UUID 名字的目录，这种不会被当成宠物，下次启动顺手清掉
    static let releasingPrefix = ".releasing-"

    /// 放生：只能放生收起来（休息中）的宠物。数据直接删除（菜单里会先确认一次），和别的宠物的关系一起去掉。
    /// 先把它实际读进来的那个目录原子改名成 `.releasing-<id>`：改名失败就什么都没改；
    /// 改名成功才改内存、存盘，最后删改名后的目录（删到一半失败只留隐藏残留，不会出现"档案没了但还算在名单里"）
    func release(id: UUID) -> ReleaseResult {
        guard !isReadOnly else { return .readOnly }
        // 手动复制数据可能出现两只同 id：优先挑休息中的那只
        guard let m = pets.first(where: { $0.id == id && !$0.isActive }) ?? memory(id: id) else { return .notFound }
        guard !m.isActive else { return .active }
        let fm = FileManager.default
        // 删实际读进来的目录（load 不校验目录名和档案里的 id），并且必须就在 pets/ 下面
        guard let dir = m.log?.dir.standardizedFileURL,
              dir.deletingLastPathComponent().standardizedFileURL.path == petsDir.standardizedFileURL.path else { return .failed }
        let tomb = petsDir.appendingPathComponent(Self.releasingPrefix + id.uuidString, isDirectory: true)
        if fm.fileExists(atPath: dir.path) {
            m.flushLog()
            m.log?.close(now: now())
            if fm.fileExists(atPath: tomb.path) { try? fm.removeItem(at: tomb) }
            do { try fm.moveItem(at: dir, to: tomb) } catch { return .failed }
        } else {
            // 目录已经被手动删掉了：数据本来就不在，照常从名单和关系里去掉（不再写日志，免得把目录建回来）
            m.log = nil
        }
        pets.removeAll { $0 === m }
        if !pets.contains(where: { $0.id == id }) {
            relationships = relationships.filter { !$0.key.split(separator: "|").contains(Substring(id.uuidString)) }
        }
        written = written.filter { !$0.key.path.hasPrefix(dir.path + "/") }
        save()
        try? fm.removeItem(at: tomb)
        return .released
    }

    /// 上次放生没删干净的残留
    private func sweepReleased() {
        guard !isReadOnly else { return }
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: petsDir, includingPropertiesForKeys: nil)) ?? []
        for d in dirs where d.lastPathComponent.hasPrefix(Self.releasingPrefix) { try? fm.removeItem(at: d) }
    }

    private func key(_ a: UUID, _ b: UUID) -> String {
        [a.uuidString, b.uuidString].sorted().joined(separator: "|")
    }

    func relationship(_ a: UUID, _ b: UUID) -> Relationship {
        relationships[key(a, b)] ?? Relationship()
    }

    func updateRelationship(_ a: UUID, _ b: UUID, _ change: (inout Relationship) -> Void) {
        var r = relationship(a, b)
        change(&r)
        r.affinity = min(1, max(-1, r.affinity))
        r.grudge = min(1, max(0, r.grudge))
        relationships[key(a, b)] = r
    }

    /// 积怨随时间慢慢消退（2 天从 1 退到 0），偏低的好感慢慢回到平常。按真实时间结算，所以 App 没开的时候也算；
    /// load / save / tick 都会调用，不用担心谁没调。
    private func settleRelationships() {
        let t = now()
        defer { settledAt = t }
        guard let last = settledAt else { return }
        let elapsed = t.timeIntervalSince(last)
        guard elapsed > 0 else { return }
        let drop = elapsed / Self.grudgeFadeSeconds
        let rise = elapsed / 86400 * Self.affinityRecoverPerDay
        for (k, var r) in relationships where r.grudge > 0 || r.affinity < Relationship.baselineAffinity {
            r.grudge = max(0, r.grudge - drop)
            // 气会消：好感偏低的慢慢回到平常；好感高的不往下掉
            if r.affinity < Relationship.baselineAffinity {
                r.affinity = min(Relationship.baselineAffinity, r.affinity + rise)
            }
            relationships[k] = r
        }
    }

    /// 可选：每帧或每秒调用，结算关系随时间的变化（也可以不调，save 时会结算）
    func tick(dt: Double) {
        guard dt > 0, let last = settledAt, now().timeIntervalSince(last) >= 1 else { return }
        settleRelationships()
    }

    // MARK: - 写

    /// 把所有状态写到磁盘（事件日志是实时追加的，这里写快照）。
    /// 原子写（先写临时文件再替换），内容没变的文件不重写，可以放心每 30 秒调一次。
    /// 退出前请调用 saveAndClose()，把还没满一分钟的高频事件也写进日志。
    func save() {
        guard !isReadOnly else { return }
        let fm = FileManager.default
        do { try fm.createDirectory(at: root, withIntermediateDirectories: true) } catch { return }
        settleRelationships()
        let t = now()

        if createdAt == nil { createdAt = t }
        let created = createdAt ?? t
        writeSnapshot(to: storeURL, at: t) { StoreFile(createdAt: created, savedAt: $0) }
        let items = relationships
        writeSnapshot(to: relationshipsURL, at: t) { RelationshipsFile(items: items, settledAt: $0) }
        for p in pets {
            p.flushLog()
            let url = profileURL(p.id)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            backupIfDue(url)
            writeSnapshot(to: url, at: t) { p.makeProfile(savedAt: $0) }
        }
    }

    /// 退出时调用：存盘，并把所有日志缓冲写出、关闭文件
    func saveAndClose() {
        save()
        let t = now()
        for p in pets { p.log?.close(now: t) }
    }

    /// 写一个快照文件。内容里带"保存时间"，所以先用上次的时间编码一遍，
    /// 和上次写出的字节一样就说明没有变化，跳过。
    private func writeSnapshot<T: Encodable>(to url: URL, at t: Date, _ make: (Date) -> T) {
        let encoder = MemoryCodec.makeEncoder(pretty: true)
        if let prev = stamps[url], let old = written[url],
           let probe = try? encoder.encode(make(prev)), probe == old { return }
        guard let data = try? encoder.encode(make(t)) else { return }
        do {
            try data.write(to: url, options: .atomic)
            written[url] = data
            stamps[url] = t
        } catch {
            loadWarnings.append("写入 \(url.lastPathComponent) 失败：\(error.localizedDescription)")
        }
    }

    /// 覆盖主文件之前，如果备份超过一天没更新，就把现有的（读得出来的）主文件复制成 .bak
    private func backupIfDue(_ url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        let bak = url.appendingPathExtension("bak")
        if let attrs = try? fm.attributesOfItem(atPath: bak.path),
           let m = attrs[.modificationDate] as? Date,
           Date().timeIntervalSince(m) < Self.backupInterval { return }
        guard let data = fm.contents(atPath: url.path), (try? MemoryMigration.decodeProfile(data)) != nil else { return }
        try? data.write(to: bak, options: .atomic)
    }
}
