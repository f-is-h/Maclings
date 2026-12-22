#if DEBUG
import AppKit

/// 调试模式：MACLINGS_MEMORY_TEST=<临时目录> 在这个目录里跑记忆系统的自检
/// （存读一致、容错、离线补算、30 天成长模拟、日志合并和滚动），打印摘要后退出。
/// 目录必须由环境变量给出；没给就是普通启动（返回 false），给了空值或指向正式数据目录就报错退出。
/// 绝不碰正式数据目录：所有 MemoryStore 都用 <临时目录>/memtest 下的子目录。
enum MemorySelfTest {
    static func runIfRequested() -> Bool {
        guard let dir = DevEnv["MACLINGS_MEMORY_TEST"] else { return false }
        guard !dir.trimmingCharacters(in: .whitespaces).isEmpty else {
            print("错误：MACLINGS_MEMORY_TEST 必须是一个临时目录路径，不能为空")
            exit(2)
        }
        let base = URL(fileURLWithPath: dir, isDirectory: true).standardizedFileURL
        let real = MemoryStore.defaultRoot().standardizedFileURL.path
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].standardizedFileURL.path
        if base.path == real || base.path.hasPrefix(real + "/") || real.hasPrefix(base.path + "/") || base.path.hasPrefix(appSupport + "/Maclings") || base.path == appSupport {
            print("错误：MACLINGS_MEMORY_TEST 不能指向正式数据目录：\(base.path)")
            exit(2)
        }
        var t = Runner(base: base.appendingPathComponent("memtest", isDirectory: true))
        t.run()
        print(t.failures == 0 ? "\n全部通过（\(t.checks) 项检查）" : "\n有 \(t.failures) 项失败（共 \(t.checks) 项）")
        exit(t.failures == 0 ? 0 : 1)
    }

    // MARK: -

    /// 模拟时钟
    final class SimClock {
        var t = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(_ s: Double) { t = t.addingTimeInterval(s) }
    }

    /// 固定种子的随机数，保证每次跑出来的数字一样
    struct Rng {
        var s: UInt64
        mutating func next() -> Double {
            s &+= 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
        mutating func pick<T>(_ a: [T]) -> T { a[Int(next() * Double(a.count)) % a.count] }
    }

    struct Runner {
        let base: URL
        var checks = 0
        var failures = 0
        let fm = FileManager.default
        let species = SpeciesRegistry.claude.personality

        init(base: URL) { self.base = base }

        mutating func check(_ ok: Bool, _ msg: String) {
            checks += 1
            if !ok { failures += 1 }
            print("  \(ok ? "通过" : "失败")  \(msg)")
        }

        func f(_ v: Double, _ d: Int = 3) -> String { String(format: "%.\(d)f", v) }

        mutating func run() {
            try? fm.removeItem(at: base)
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
            print("自检目录：\(base.path)")
            basics()
            growthSimulation()
            logRolling()
            offline()
            corruption()
            futureSchema()
            gestureTiming()
            countersAndMilestones()
            legacyUpgrade()
            release()
            roundTrip()
        }

        // MARK: 11. 固定档案往返（重构时的安全网）

        /// `MACLINGS_MEMORY_FIXTURE=<目录>`：把一份固定的档案（scripts/fixtures/memory-1.0.0，1.0.0 的格式）复制进自检目录，
        /// 用固定的时钟读入再存盘，结果留在 <自检目录>/memtest/roundtrip。scripts/verify.sh 拿它和
        /// scripts/fixtures/memory-1.0.0-expected 逐字节比：字段名、物种 id、里程碑 key 被改动，或者读入时丢了东西，都会对不上。
        /// 没给这个变量就跳过。
        mutating func roundTrip() {
            guard let fixture = DevEnv["MACLINGS_MEMORY_FIXTURE"], !fixture.isEmpty else { return }
            print("\n[11] 固定档案往返（\(fixture)）")
            let src = URL(fileURLWithPath: fixture, isDirectory: true)
            let root = base.appendingPathComponent("roundtrip")
            do { try fm.copyItem(at: src, to: root) } catch { check(false, "复制固定档案失败：\(error)"); return }
            let expected = ((try? fm.contentsOfDirectory(atPath: src.appendingPathComponent("pets").path)) ?? [])
                .filter { UUID(uuidString: $0) != nil }
            // 固定的时钟：比档案里所有时间都晚，离线补算（照顾衰减、积怨消退、认识天数）每次结果一样
            let now = Date(timeIntervalSince1970: 1_803_000_000)
            let store = MemoryStore(root: root)
            store.clock = { now }
            store.load()
            check(!store.isReadOnly && store.loadWarnings.isEmpty, "照常读入，没有警告、不是只读")
            check(store.pets.count == expected.count && !expected.isEmpty, "\(expected.count) 只都读回来了")
            check(store.pets.allSatisfy { SpeciesRegistry.species(id: $0.identity.speciesID) != nil }, "档案里的物种 id 都认得")
            let enc = MemoryCodec.makeEncoder(pretty: false)
            let before = store.pets.map { try? enc.encode($0.makeProfile(savedAt: now)) }
            store.save()

            let again = MemoryStore(root: root)
            again.clock = { now }
            again.load()
            let after = again.pets.map { try? enc.encode($0.makeProfile(savedAt: now)) }
            check(before == after && again.loadWarnings.isEmpty, "存盘后再读，快照一致")
            print("  往返结果：\(root.path)")
        }

        // MARK: 10. 放生（1.0.0）

        mutating func release() {
            print("\n[10] 放生休息中的宠物")
            let root = base.appendingPathComponent("release")
            let pets = root.appendingPathComponent("pets")
            let store = MemoryStore(root: root)
            let a = store.adopt(speciesID: "claude", name: "A")
            let b = store.adopt(speciesID: "codex", name: "B")
            store.updateRelationship(a.id, b.id) { $0.affinity = 0.8 }
            store.save()
            func relKeys() -> [String] {
                let url = root.appendingPathComponent("relationships.json")
                guard let d = fm.contents(atPath: url.path),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let items = o["items"] as? [String: Any] else { return [] }
                return Array(items.keys)
            }
            check(relKeys().contains { $0.contains(b.id.uuidString) }, "放生前关系表里有它")
            check(store.release(id: a.id) == .active, "在桌面上的不能放生")
            b.isActive = false
            check(store.release(id: b.id) == .released, "休息中的可以放生")
            check(store.release(id: b.id) == .notFound, "重复放生：已经不在了")
            check(store.memory(id: b.id) == nil && store.pets.count == 1, "放生后名单里没有了")
            check(!fm.fileExists(atPath: pets.appendingPathComponent(b.id.uuidString).path), "放生后数据目录删掉了")
            check(!relKeys().contains { $0.contains(b.id.uuidString) }, "关系表里没有它的键了")
            store.saveAndClose()

            // 删到一半失败留下的残留：不被当成宠物，下次启动清掉
            let tomb = pets.appendingPathComponent(MemoryStore.releasingPrefix + b.id.uuidString)
            try? fm.createDirectory(at: tomb, withIntermediateDirectories: true)
            try? fm.copyItem(at: pets.appendingPathComponent(a.id.uuidString).appendingPathComponent("profile.json"),
                             to: tomb.appendingPathComponent("profile.json"))
            let again = MemoryStore(root: root)
            again.load()
            check(again.pets.map(\.id) == [a.id], "重新读取后只剩没放生的，残留不算宠物")
            check(!fm.fileExists(atPath: tomb.path), "放生残留在启动时清掉")

            // 目录已经被手动删掉：照常放生，不把目录建回来
            let d = again.adopt(speciesID: "codex", name: "D")
            again.updateRelationship(a.id, d.id) { $0.affinity = 0.5 }
            d.isActive = false
            again.save()
            let dDir = pets.appendingPathComponent(d.id.uuidString)
            try? fm.removeItem(at: dDir)
            check(again.release(id: d.id) == .released, "目录已不在也能放生")
            again.saveAndClose()
            check(again.memory(id: d.id) == nil && !fm.fileExists(atPath: dDir.path), "目录不在：名单去掉了，目录没被建回来")
            check(!relKeys().contains { $0.contains(d.id.uuidString) }, "目录不在：关系也去掉了")

            // 只读时不能放生
            let ro = base.appendingPathComponent("release-ro")
            let s1 = MemoryStore(root: ro)
            let c = s1.adopt(speciesID: "claude", name: "C")
            c.isActive = false
            s1.saveAndClose()
            let content = "{\"createdAt\":\"2030-01-01T00:00:00.000Z\",\"savedAt\":\"2030-01-01T00:00:00.000Z\",\"schema\":99}"
            try? content.write(to: ro.appendingPathComponent("store.json"), atomically: true, encoding: .utf8)
            let s2 = MemoryStore(root: ro)
            s2.load()
            check(s2.isReadOnly && s2.release(id: c.id) == .readOnly, "只读时不能放生")
            check(fm.fileExists(atPath: ro.appendingPathComponent("pets").appendingPathComponent(c.id.uuidString).path), "只读时数据目录还在")
        }

        // MARK: 8. 1.0.0 补齐的计数、新里程碑（实时）

        mutating func countersAndMilestones() {
            print("\n[8] 1.0.0 补齐的计数和新里程碑")
            let clock = SimClock()
            let root = base.appendingPathComponent("counters")
            let store = MemoryStore(root: root)
            store.clock = { clock.t }
            let m = store.adopt(speciesID: "claude", name: "小克")
            _ = m.takeNewMilestones()
            check(m.stats.trackedSince.isEmpty, "新宠物：trackedSince 为空（所有计数从领养起记全）")
            store.save()
            let logURL = root.appendingPathComponent("pets/\(m.id.uuidString)/events.jsonl")
            func logLines() -> Int {
                m.flushLog(force: true)
                return ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").split(separator: "\n").count
            }
            m.record(.poked)   // 先写一行，日志文件存在
            let before = logLines()
            for i in 0 ..< 300 { m.noteGesture(i % 3 == 0 ? "laptop" : "wave") }
            for _ in 0 ..< 50 { m.noteBehavior("walk") }
            m.noteJump(height: 80); m.noteJump(height: 40)
            check(m.stats.gestureCounts["laptop"] == 100 && m.stats.gestureCounts["wave"] == 200, "整段动作按名字计数（laptop 100、wave 200）")
            check(m.stats.behaviorCounts["walk"] == 50 && m.stats.jumpCount == 2 && m.stats.maxJumpHeight == 80, "行为计数、跳的次数和最高")
            check(logLines() == before, "高频计数不写事件日志（\(before) 行没变）")
            check(m.traits.preferences.isEmpty, "只计数不推偏好（偏好仍为空）")
            check(!m.hasMilestone("firstGuitar"), "没弹过吉他：没有吉他里程碑")
            m.noteGesture("guitar")
            m.record(.fellAsleep); m.record(.fellAsleep)
            m.record(.thrown(speed: 900)); m.record(.thrownIntoEdge)
            m.record(.openedFallGear(kind: "parachute")); m.record(.openedFallGear(kind: "umbrella")); m.record(.openedFallGear(kind: "parachute"))
            let s = m.stats
            check(s.sleepCount == 2 && s.thrownIntoEdgeCount == 1 && s.fallGearCounts == ["parachute": 2, "umbrella": 1], "睡觉次数、撞屏幕边、打开减速的东西（按种类）")
            let fresh = m.takeNewMilestones().map(\.key)
            let want = ["firstGuitar", "firstSleep", "firstThrown", "firstThrownIntoEdge", "firstFallGear"]
            check(want.allSatisfy(fresh.contains) && m.milestones.allSatisfy { $0.backfilled == nil }, "实时达成的新里程碑进了队列、没有补发标记（\(fresh.joined(separator: " "))）")
            for _ in 0 ..< 100 { m.record(.fed(kind: 0)) }
            for _ in 0 ..< 10 { m.record(.reconciled(with: UUID())) }
            m.record(.walked(points: 1000 * MilestoneBook.pointsPerMeter))
            check(m.hasMilestone("fed100") && m.hasMilestone("reconciled10") && m.hasMilestone("walked1km"), "喂 100 顿、和好 10 次、走 1 公里")
            // 一起开着 App 的日子：跨过零点加 1，同一天只算一次
            let d0 = m.stats.activeDays
            for _ in 0 ..< 3 { m.tick(dt: 5, awake: true, ownerActive: true, lateNight: false); clock.advance(5) }
            check(m.stats.activeDays == d0 + 1, "第一次 tick 记下今天（\(d0) -> \(m.stats.activeDays)）")
            clock.advance(86400)
            for _ in 0 ..< 3 { m.tick(dt: 5, awake: true, ownerActive: true, lateNight: false); clock.advance(5) }
            check(m.stats.activeDays == d0 + 2 && m.hasMilestone("day1"), "过了一天：日子 +1，认识满 1 天")
            let day1 = m.milestones.first { $0.key == "day1" }
            check(day1.map { abs($0.date.timeIntervalSince(m.identity.adoptedAt) - 86400) < 0.002 } == true, "认识满 N 天的日期按领养时间精确算")
            check(m.ageDays == 1 && !InfoPages.ageLine(0).contains("0") && InfoPages.ageLine(400).contains("400") && InfoPages.ageLine(400).contains("35"), "年龄：认识 \(m.ageDays) 天；文案")
            // 日记：当天达成的里程碑记一句
            let today = m.milestones(onDay: DiaryWriter.dayKey(clock.t))
            let entry = DiaryWriter.compose(name: "小克", day: "x", today: m.stats, base: m.stats, care: m.care, milestones: today)
            check(!today.isEmpty && entry.translation.contains(MilestoneBook.note(for: today[0].key, name: "小克")) && Language.read(entry.text, in: .base64) != nil,
                  "日记里记一句当天的里程碑：\(entry.translation)")
            store.save()
            let again = MemoryStore(root: root)
            again.clock = { clock.t }
            again.load()
            check(sameProfiles(store, again), "新计数、新里程碑存盘读回一致")
        }

        // MARK: 9. 旧档案升级：补计数、补里程碑

        mutating func legacyUpgrade() {
            print("\n[9] 旧档案升级（1.0.0 之前写的 profile.json）")
            let clock = SimClock()
            let root = base.appendingPathComponent("legacy")
            let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
            let adopted = clock.t.addingTimeInterval(-40 * 86400 - 3600)
            let firstPettedAt = adopted.addingTimeInterval(600)
            let A = MemoryCodec.string(from: adopted), P = MemoryCodec.string(from: firstPettedAt)
            let G = MemoryCodec.string(from: clock.t.addingTimeInterval(-3 * 86400))
            let saved = MemoryCodec.string(from: clock.t.addingTimeInterval(-3600))
            // 0.5.0 / 1.0.0 开发版的样子：有计数，没有 trackedSince、sleepCount 等，里程碑只有两个
            let old = """
            {"schema":1,"identity":{"id":"\(id.uuidString)","speciesID":"claude","name":"老克","adoptedAt":"\(A)"},
             "isActive":true,
             "stats":{"pettedCount":150,"fedCount":3,"reconciles":2,"sleptSeconds":900,"walkedPoints":5000,
                      "gestureCounts":{},"gestureLastAt":{"guitar":"\(G)"},"gestureNextAt":{}},
             "milestones":[{"key":"adopted","date":"\(A)","note":"和你相遇了。"},{"key":"firstPetted","date":"\(P)","note":"第一次被摸摸头，老克眯起了眼睛。"}],
             "diary":[{"day":"2026-01-01","text":"","translation":"a"},{"day":"2026-01-02","text":"","translation":"b"},{"day":"2026-01-02","text":"","translation":"c"}],
             "savedAt":"\(saved)"}
            """
            let dir = root.appendingPathComponent("pets/\(id.uuidString)")
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? Data(old.utf8).write(to: dir.appendingPathComponent("profile.json"))

            let store = MemoryStore(root: root)
            store.clock = { clock.t }
            store.load()
            guard let m = store.memory(id: id) else { check(false, "旧档案读不出来"); return }
            check(store.loadWarnings.isEmpty, "旧档案缺新字段：照常读入，没有警告")
            let s = m.stats
            let now = MemoryCodec.rounded(clock.t)
            check(MemoryMigration.countersAdded1_0.allSatisfy { s.trackedSince[$0] == now }, "trackedSince 记下新计数从升级这一刻才开始记")
            check(s.pettedCount == 150 && s.fedCount == 3 && s.walkedPoints == 5000 && s.sleepCount == 0, "已有累计数不变，新计数从 0 开始")
            check(s.gestureCounts["guitar"] == 1, "冷却表里弹过吉他：动作次数补成至少 1")
            check(s.activeDays == 2, "一起开着 App 的日子按日记天数估（2 个不同的日子）")
            let byKey = Dictionary(m.milestones.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            check(byKey["firstPetted"]?.date == MemoryCodec.rounded(firstPettedAt) && byKey["firstPetted"]?.backfilled == nil, "已有的里程碑日期不变、不算补发")
            let filled = ["petted100", "firstFed", "firstReconcile", "firstSleep", "firstGuitar"]
            check(filled.allSatisfy { byKey[$0]?.backfilled == true && byKey[$0]?.date == now }, "按累计数补发：\(filled.joined(separator: " "))（标记补发，日期是升级时）")
            check(byKey["petted1000"] == nil && byKey["fed100"] == nil && byKey["firstFight"] == nil && byKey["day100"] == nil, "没达到的不补")
            let dayOK = [(1.0, "day1"), (7, "day7"), (30, "day30")].allSatisfy { d, k in
                byKey[k].map { $0.backfilled == nil && abs($0.date.timeIntervalSince(adopted) - d * 86400) < 0.002 } == true
            }
            check(dayOK, "认识满 1 / 7 / 30 天按领养时间补上精确日期")
            check(m.takeNewMilestones().allSatisfy { $0.backfilled != true }, "补发的不进新里程碑队列（不冒爱心、不出声）")
            check(m.milestones(onDay: DiaryWriter.dayKey(clock.t)).isEmpty, "补发的不进今天的日记")
            let count = m.milestones.count
            store.save()

            // 存盘后再读：不重复补、trackedSince 不重新盖章、快照一致（时钟不动，免得离线补算改了照顾状态）
            let again = MemoryStore(root: root)
            again.clock = { clock.t }
            again.load()
            let m2 = again.memory(id: id)
            check(m2?.milestones.count == count && m2?.stats.trackedSince == s.trackedSince, "再读一次：不重复补发（\(count) 个），trackedSince 不变")
            let enc = MemoryCodec.makeEncoder(pretty: false)
            let stamp = Date(timeIntervalSince1970: 0)
            check((try? enc.encode(m.makeProfile(savedAt: stamp))) == (try? enc.encode(m2?.makeProfile(savedAt: stamp))), "升级后存盘读回，快照一致")
            let json = (try? String(contentsOf: dir.appendingPathComponent("profile.json"), encoding: .utf8)) ?? ""
            check(json.contains("\"schema\" : 1") && json.contains("\"backfilled\" : true") && json.components(separatedBy: "\"backfilled\"").count - 1 == filled.count,
                  "没升 schema；只有补发的里程碑带 backfilled 字段")

            // 成长档案文字
            let page = InfoPages.profile(memory: m, species: SpeciesRegistry.claude)
            let text = page.string
            let total = MilestoneBook.allKeys.count
            check(text.contains(InfoPages.ageLine(40)) && text.contains("\(count)") && text.contains("\(total - count)") && text.contains(InfoPages.beforeDate("")) && text.contains("？"),
                  "成长档案：年龄、已有 \(count) 个（共 \(total)）、补发标\u{201C}早于\u{201D}、没达成的是问号")
            check(Set(MilestoneBook.allKeys).count == total && MilestoneBook.allKeys.allSatisfy { MilestoneBook.notes[$0] != nil }, "里程碑 key 不重复、都有文案（\(total) 个）")
            renderPNG(page, to: base.appendingPathComponent("profile.png"))
        }

        /// 把档案文字画成一张图，自己看排版用（只在自检目录里）
        func renderPNG(_ text: NSAttributedString, to url: URL) {
            let width: CGFloat = 460
            let bounds = text.boundingRect(with: CGSize(width: width - 28, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
            let size = CGSize(width: width, height: ceil(bounds.height) + 28)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.white.setFill()
            CGRect(origin: .zero, size: size).fill()
            text.draw(with: CGRect(x: 14, y: 14, width: width - 28, height: size.height - 28), options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print("  成长档案样张：\(url.path)")
        }

        // MARK: 7. 冷却档整段动作的时间表（1.0.0）

        mutating func gestureTiming() {
            print("\n[7] 冷却档整段动作的时间表")
            // 旧档案：stats 里没有 gestureLastAt / gestureNextAt，照样能读
            let old = """
            {"schema":1,"identity":{"id":"11111111-2222-3333-4444-555555555555","speciesID":"codex","name":"旧","adoptedAt":"2030-01-01T00:00:00.000Z"},            "stats":{"fedCount":3},"savedAt":"2030-01-02T00:00:00.000Z"}
            """
            let p = try? MemoryMigration.decodeProfile(Data(old.utf8))
            check(p != nil && p?.stats.fedCount == 3 && p?.stats.gestureNextAt.isEmpty == true, "旧档案缺新字段：能解码，时间表为空")

            // 存盘再读回来：下次可做的时间不变（重启不重置）
            let clock = SimClock()
            let root = base.appendingPathComponent("gesture")
            let store = MemoryStore(root: root)
            store.clock = { clock.t }
            let m = store.adopt(speciesID: "codex", name: "小码")
            let sched = GestureSchedule(memory: { m }, rand: { 0.5 })
            let now = clock.t
            check(!sched.isReady("guitar", .legendary, weight: 1, now: now), "第一次遇到不是马上可做")
            sched.noteStarted("guitar", .legendary, weight: 1, now: now)
            let next = m.gestureTiming("guitar").next
            check(m.gestureTiming("guitar").last != nil && next.map { $0.timeIntervalSince(now) >= 24 * 3600 } == true, "做完至少 24 小时后才可再做")
            store.save()
            let again = MemoryStore(root: root)
            again.clock = { clock.t }
            again.load()
            let m2 = again.pets.first { $0.id == m.id }
            let back = m2?.gestureTiming("guitar").next
            check(back != nil && next != nil && abs(back!.timeIntervalSince(next!)) < 0.002,
                  "存盘读回：下次可做的时间一致（\(String(describing: back)) / \(String(describing: next))）")
            if let m2, let next {
                let s2 = GestureSchedule(memory: { m2 })
                check(!s2.isReady("guitar", .legendary, weight: 1, now: next.addingTimeInterval(-60)), "重启后冷却还在")
                check(s2.isReady("guitar", .legendary, weight: 1, now: next.addingTimeInterval(60)), "到点之后可做")
            }
        }

        // MARK: 1. 基本事件、统计、里程碑

        mutating func basics() {
            print("\n[1] 基本事件、统计、里程碑")
            let clock = SimClock()
            let store = MemoryStore(root: base.appendingPathComponent("basic"))
            store.clock = { clock.t }
            let a = store.adopt(speciesID: "claude", name: "小克")
            clock.advance(1)
            let b = store.adopt(speciesID: "codex", name: "小码")
            check(a.hasMilestone("adopted") && !a.takeNewMilestones().isEmpty, "领养触发里程碑，且能被取走")
            check(a.takeNewMilestones().isEmpty, "里程碑队列取完就空")

            a.care.fullness = 0.2
            a.record(.fed(kind: 0))
            check(abs(a.care.fullness - 0.9) < 1e-9, "喂食 +0.7（0.2 -> 0.9）")
            a.care.fullness = 0.9
            a.record(.fed(kind: 1))
            check(a.care.fullness == 1, "喂食封顶 1")

            a.record(.petted(seconds: 2)); clock.advance(2)
            a.record(.petted(seconds: 2)); clock.advance(30)
            a.record(.petted(seconds: 3))
            check(a.stats.pettedCount == 2 && a.stats.pettedSeconds == 7, "摸：相隔 5 秒内算同一次（2 次、7 秒）")

            a.record(.poked); a.record(.watered); a.record(.bathed)
            a.record(.pickedUp); a.record(.thrown(speed: 1200)); a.record(.knockedDizzy)
            a.record(.behavior("walk")); a.record(.gesture("laptop")); a.record(.slept(seconds: 30)); a.record(.walked(points: 42))
            a.record(.jumped(height: 55)); a.record(.visitedApp("Xcode")); a.record(.floatedOnBubble); a.record(.bubblePopped); a.record(.sawCursorShake)
            a.record(.chatted(with: b.id, act: "hi")); a.record(.quarreled(with: b.id)); a.record(.fought(with: b.id, won: true))
            a.record(.reconciled(with: b.id)); a.record(.sleptTogether(with: b.id))
            a.record(.carried(by: b.id)); a.record(.carriedOther(b.id)); a.record(.stoodOnHead(of: b.id)); a.record(.beenStoodOn(by: b.id))
            a.record(.imitated(b.id)); a.record(.playedHideAndSeek(with: b.id, wasHider: true, found: true)); a.record(.collided(with: b.id))
            a.record(.lateNight(seconds: 120))
            let s = a.stats
            check(s.pokedCount == 1 && s.wateredCount == 1 && s.bathedCount == 1 && s.fedCount == 2, "被照顾计数")
            check(s.pickedUpCount == 1 && s.thrownCount == 1 && s.maxThrowSpeed == 1200 && s.dizzyCount == 1, "被欺负计数和最大甩飞速度")
            check(s.behaviorCounts["walk"] == 1 && s.gestureCounts["laptop"] == 1 && s.walkedPoints == 42 && s.sleptSeconds == 30, "行为、动作、走路、睡觉")
            check(s.jumpCount == 1 && s.maxJumpHeight == 55 && s.appsVisited["Xcode"] == 1, "跳、去过的 App")
            check(s.bubbleFloats == 1 && s.bubblePops == 1 && s.cursorShakesSeen == 1, "泡泡、甩鼠标")
            check(s.chats == 1 && s.quarrels == 1 && s.fights == 1 && s.fightsWon == 1 && s.reconciles == 1 && s.sleptTogether == 1, "同伴互动计数")
            check(s.carriedCount == 1 && s.carriedOtherCount == 1 && s.stoodOnHeadCount == 1 && s.beenStoodOnCount == 1 && s.imitateCount == 1 && s.hideAndSeekGames == 1 && s.collisions == 1, "同伴互动计数（背、坐头、模仿、捉迷藏、碰撞）")
            check(s.lateNightSeconds == 120, "深夜时长")
            let keys = a.milestones.map(\.key)
            let expect = ["adopted", "firstPetted", "firstPoked", "firstFed", "firstWatered", "firstBathed", "firstPickedUp", "firstThrown", "firstDizzy",
                          "firstApp", "firstBubbleRide", "firstBubblePop", "firstCursorShake", "firstChat", "firstQuarrel", "firstFight", "firstWin", "firstReconcile",
                          "firstSleepTogether", "firstStoodOnHead", "firstBeenStoodOn", "firstCarried", "firstCarriedOther", "firstImitated", "firstHideAndSeek", "firstLateNight"]
            check(expect.allSatisfy(keys.contains), "里程碑全部触发（\(keys.count) 个）")
            let before = a.milestones.count
            a.record(.petted(seconds: 1)); a.record(.fed(kind: 0)); a.record(.thrown(speed: 10))
            check(a.milestones.count == before, "里程碑只触发一次")
            check(MilestoneBook.note(for: "firstPetted", name: "小克").contains("小克"), "里程碑文案带名字")

            // 里程碑：摸 100 次
            for _ in 0 ..< 100 { clock.advance(10); a.record(.petted(seconds: 1)) }
            check(a.hasMilestone("petted100") && !a.hasMilestone("petted1000"), "被摸 100 次里程碑")

            // 心情
            clock.advance(1)
            let c = store.adopt(speciesID: "claude", name: "小心情")
            c.care = CareState(fullness: 1, hydration: 1, cleanliness: 1)
            let happy = c.mood
            c.care = CareState(fullness: 0.05, hydration: 0.05, cleanliness: 0.05)
            let sad = c.mood
            check(happy > 0.4 && sad < -0.4 && c.isHungry && c.isThirsty && c.isDirty && c.needsCare, "心情：饱足开心 \(f(happy, 2))，三项见底难过 \(f(sad, 2))")
            c.care = CareState(fullness: 0.8, hydration: 0.8, cleanliness: 0.8)
            let calm = c.mood
            c.record(.thrown(speed: 800))
            check(c.mood < calm - 0.2, "刚被甩过心情下降（\(f(calm, 2)) -> \(f(c.mood, 2))）")
            clock.advance(1200)
            check(c.mood > calm - 0.1, "过一阵子心情恢复")
            clock.advance(5 * 86400)
            check(c.mood < calm - 0.2, "5 天没人理，心情低落（\(f(c.mood, 2))）")

            // 存盘、重读
            let rel = (a.id, b.id)
            store.updateRelationship(rel.0, rel.1) { $0.chats = 3; $0.grudge = 0.4; $0.wins[a.id.uuidString] = 1; $0.lastFight = clock.t }
            for p in store.pets { p.tick(dt: 1, awake: true, ownerActive: true, lateNight: false) }
            store.saveAndClose()
            let store2 = MemoryStore(root: base.appendingPathComponent("basic"))
            store2.clock = { clock.t }
            store2.load()
            check(store2.pets.count == 3 && store2.loadWarnings.isEmpty, "重新读入 3 只宠物，没有警告")
            check(sameProfiles(store, store2), "存盘再读入，快照完全一致")
            check(store2.relationship(rel.0, rel.1) == store.relationship(rel.0, rel.1) && store2.relationship(rel.0, rel.1).chats == 3, "关系被持久化")
            check(store2.pets.map(\.id) == store.pets.map(\.id), "宠物顺序一致")

            print("  文件：")
            for p in ["store.json", "relationships.json", "pets/\(a.id.uuidString)/profile.json", "pets/\(a.id.uuidString)/events.jsonl"] {
                let u = base.appendingPathComponent("basic").appendingPathComponent(p)
                let sz = (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? -1
                print("    \(p)  \(sz) 字节")
            }
            let log = (try? String(contentsOf: base.appendingPathComponent("basic/pets/\(a.id.uuidString)/events.jsonl"), encoding: .utf8)) ?? ""
            print("  事件日志前 3 行：")
            for l in log.split(separator: "\n").prefix(3) { print("    \(l)") }
            let lines = log.split(separator: "\n")
            check(lines.allSatisfy { l in
                guard let o = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any] else { return false }
                return o["t"] is String && o["e"] != nil
            }, "事件日志每行都是 {t, e}（\(lines.count) 行）")
        }

        func sameProfiles(_ x: MemoryStore, _ y: MemoryStore) -> Bool {
            let enc = MemoryCodec.makeEncoder(pretty: false)
            let stamp = Date(timeIntervalSince1970: 0)
            guard x.pets.count == y.pets.count else { return false }
            for (p, q) in zip(x.pets, y.pets) {
                guard let d1 = try? enc.encode(p.makeProfile(savedAt: stamp)), let d2 = try? enc.encode(q.makeProfile(savedAt: stamp)), d1 == d2 else { return false }
            }
            return true
        }

        // MARK: 2. 30 天模拟

        mutating func growthSimulation() {
            print("\n[2] 30 天模拟：A 正常照顾，B 没人照顾（只被甩）")
            let clock = SimClock()
            let root = base.appendingPathComponent("sim")
            let store = MemoryStore(root: root)
            store.clock = { clock.t }
            let a = store.adopt(speciesID: "claude", name: "A")
            clock.advance(1)
            let b = store.adopt(speciesID: "codex", name: "B")
            a.randomBool = { true }
            b.randomBool = { false }
            var rng = Rng(s: 42)
            let behaviors = ["walk", "sit", "watchCursor", "chaseCursor", "climb", "nap"]
            let gestures = ["laptop", "laptop", "think", "idea", "cheer", "breakdance", "meditate", "lookAround"]
            var moodSumA = 0.0, moodSumB = 0.0, moodN = 0.0
            let start = clock.t

            for day in 0 ..< 30 {
                let dayStart = clock.t
                for hour in 0 ..< 10 {
                    // 每小时的事件
                    a.record(.petted(seconds: 4))
                    if hour % 3 == 0 { a.record(.fed(kind: 0)) }
                    if hour % 2 == 0 { a.record(.watered) }
                    if hour == 0 { a.record(.bathed) }
                    for _ in 0 ..< 20 { a.record(.behavior(rng.pick(behaviors))); b.record(.behavior(rng.pick(behaviors))) }
                    for _ in 0 ..< 4 { a.record(.gesture(rng.pick(gestures))) }
                    if hour < 3 { a.record(.poked); a.record(.pickedUp); a.record(.thrown(speed: 900 + rng.next() * 600)); b.record(.pickedUp); b.record(.thrown(speed: 900 + rng.next() * 600)) }
                    if hour == 5 && day % 2 == 0 { a.record(.knockedDizzy) }
                    for _ in 0 ..< 2 { a.record(.visitedApp(rng.pick(["Xcode", "Safari", "Terminal"]))) }
                    a.record(.jumped(height: 30)); a.record(.floatedOnBubble)
                    for _ in 0 ..< 2 {
                        a.record(.chatted(with: b.id, act: "hi")); b.record(.chatted(with: a.id, act: "hi"))
                        store.updateRelationship(a.id, b.id) { $0.chats += 1; $0.affinity += 0.002 }
                    }
                    if hour == 4 {
                        a.record(.quarreled(with: b.id)); b.record(.quarreled(with: a.id))
                        store.updateRelationship(a.id, b.id) { $0.quarrels += 1; $0.grudge += 0.3; $0.affinity -= 0.05 }
                        if day % 3 == 0 {
                            a.record(.fought(with: b.id, won: day % 2 == 0)); b.record(.fought(with: a.id, won: day % 2 != 0))
                            store.updateRelationship(a.id, b.id) { $0.fights += 1; $0.grudge += 0.2; $0.lastFight = clock.t }
                        }
                    }
                    if hour == 6 {
                        a.record(.reconciled(with: b.id)); b.record(.reconciled(with: a.id))
                        store.updateRelationship(a.id, b.id) { $0.grudge -= 0.2; $0.affinity += 0.05; $0.lastReconcile = clock.t }
                    }
                    if hour == 7 { a.record(.sleptTogether(with: b.id)); b.record(.sleptTogether(with: a.id)) }

                    for _ in 0 ..< 720 {
                        a.tick(dt: 5, awake: true, ownerActive: true, lateNight: false)
                        b.tick(dt: 5, awake: true, ownerActive: true, lateNight: false)
                        a.record(.walked(points: 3))
                        clock.advance(5)
                        store.tick(dt: 5)
                    }
                    if hour % 3 == 2 { moodSumA += a.mood; moodSumB += b.mood; moodN += 1 }
                }
                if day % 2 == 0 {
                    // 深夜陪主人 1 小时
                    for _ in 0 ..< 720 {
                        a.tick(dt: 5, awake: true, ownerActive: true, lateNight: true)
                        b.tick(dt: 5, awake: true, ownerActive: true, lateNight: true)
                        clock.advance(5)
                    }
                }
                // 睡 1 小时
                a.record(.slept(seconds: 3600))
                for _ in 0 ..< 720 {
                    a.tick(dt: 5, awake: false, ownerActive: false, lateNight: false)
                    b.tick(dt: 5, awake: false, ownerActive: false, lateNight: false)
                    clock.advance(5)
                }
                // 剩下的时间 App 没开：一次大跳（离线补算）
                let rest = 86400 - clock.t.timeIntervalSince(dayStart)
                a.tick(dt: rest, awake: false, ownerActive: false, lateNight: false)
                b.tick(dt: rest, awake: false, ownerActive: false, lateNight: false)
                clock.advance(rest)
                if day % 7 == 0 { store.save() }
            }
            // 再陪一小时，让"满 30 天"的里程碑有机会触发
            for _ in 0 ..< 720 {
                a.tick(dt: 5, awake: true, ownerActive: true, lateNight: false)
                b.tick(dt: 5, awake: true, ownerActive: true, lateNight: false)
                clock.advance(5)
            }
            let days = clock.t.timeIntervalSince(start) / 86400

            for (name, p) in [("A", a), ("B", b)] {
                let t = p.traits
                print("  \(name) 的特质偏移（\(f(days, 1)) 天后）：好奇 \(f(t.curiosity)) 爱玩 \(f(t.playfulness)) 社交 \(f(t.sociability)) 冒险 \(f(t.adventurousness)) 困 \(f(t.sleepiness))")
                print("     黏人 \(f(t.affection)) 胆量 \(f(t.boldness)) (方向 \(t.boldnessDirection)) 夜猫子 \(f(t.nightOwl)) 脾气 \(f(t.temper))")
                let top = t.preferences.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key)=\(f($0.value, 2))" }.joined(separator: " ")
                print("     偏好：\(top)")
                let pers = p.personality(from: species)
                print("     性格（对比物种默认）：好奇 \(f(species.curiosity, 2))->\(f(pers.curiosity, 2)) 爱玩 \(f(species.playfulness, 2))->\(f(pers.playfulness, 2)) 社交 \(f(species.sociability, 2))->\(f(pers.sociability, 2)) 冒险 \(f(species.adventurousness, 2))->\(f(pers.adventurousness, 2)) 困 \(f(species.sleepiness, 2))->\(f(pers.sleepiness, 2))")
                print("     照顾 饱 \(f(p.care.fullness, 2)) 渴 \(f(p.care.hydration, 2)) 净 \(f(p.care.cleanliness, 2))  现在心情 \(f(p.mood, 2))  里程碑 \(p.milestones.count) 个")
                let s = p.stats
                print("     统计：陪伴 \(f(s.companionSeconds / 3600, 1)) 小时，主人在场醒着 \(f(s.awakeWithOwnerSeconds / 3600, 1)) 小时，最长会话 \(f(s.longestSessionSeconds / 3600, 1)) 小时，会话 \(s.sessions) 次，摸 \(s.pettedCount) 次，甩 \(s.thrownCount) 次，深夜 \(f(s.lateNightSeconds / 3600, 1)) 小时，睡 \(f(s.sleptSeconds / 3600, 1)) 小时")
            }
            print("     平均心情：A \(f(moodSumA / moodN, 2))  B \(f(moodSumB / moodN, 2))")
            print("     里程碑（A）：" + a.milestones.map(\.key).joined(separator: " "))
            let r = store.relationship(a.id, b.id)
            print("     A-B 关系：好感 \(f(r.affinity, 2)) 积怨 \(f(r.grudge, 2)) 聊 \(r.chats) 吵 \(r.quarrels) 打 \(r.fights)")

            // 范围检查
            for (name, p) in [("A", a), ("B", b)] {
                let t = p.traits
                let vals = [t.curiosity, t.playfulness, t.sociability, t.adventurousness, t.sleepiness]
                check(vals.allSatisfy { abs($0) <= 0.4 + 1e-9 }, "\(name) 五个偏移都在 ±0.4 内")
                check(t.affection >= 0 && t.affection <= 0.85 && t.temper >= 0.05 && t.temper <= 0.85 && abs(t.boldness) <= 0.8 && t.nightOwl >= 0 && t.nightOwl <= 0.8, "\(name) 黏人、脾气、胆量、夜猫子在上下限内")
                let pers = p.personality(from: species)
                check([pers.curiosity, pers.playfulness, pers.sociability, pers.adventurousness, pers.sleepiness].allSatisfy { $0 >= 0.2 && $0 <= 2.2 }, "\(name) 合成后的性格在合理范围")
                check(t.preferences.values.allSatisfy { $0 >= -0.5 && $0 <= 0.6 }, "\(name) 偏好权重在 -0.5…0.6")
            }
            check(a.traits.affection - 0.3 >= 0.05 && a.traits.affection - 0.3 <= 0.5, "A 被好好照顾 30 天：黏人 +\(f(a.traits.affection - 0.3)) （明显但有限）")
            check(a.traits.sociability > 0.02 && a.traits.sociability < 0.4, "A 社交偏移 \(f(a.traits.sociability))")
            check(a.traits.nightOwl > 0.03, "A 常陪主人熬夜：夜猫子 \(f(a.traits.nightOwl))")
            check(a.traits.boldnessDirection == 1 && a.traits.boldness > 0.05, "A 被甩往胆大长（\(f(a.traits.boldness))）")
            check(b.traits.boldnessDirection == -1 && b.traits.boldness < -0.05, "B 被甩往警惕长（\(f(b.traits.boldness))）")
            check(b.traits.affection < 0.3, "B 长期没人照顾：黏人下降到 \(f(b.traits.affection))")
            check(moodSumB / moodN < moodSumA / moodN - 0.3 && moodSumB / moodN < 0, "没人照顾的 B 心情更低")
            check((a.personality(from: species).weights["gesture.laptop"] ?? 0) > 1.6, "A 爱用电脑的偏好被乘进权重（\(f(a.personality(from: species).weights["gesture.laptop"] ?? 0, 2))）")
            check(a.hasMilestone("day7") && a.hasMilestone("day30") && !a.hasMilestone("day100"), "陪伴天数里程碑")
            // 一天的变化不应该改变性格
            check(a.traits.affection - 0.3 < 0.5 && abs(a.traits.boldness) < 0.5, "不会被推到极端")

            store.saveAndClose()
            // 日志合并
            let logURL = root.appendingPathComponent("pets/\(a.id.uuidString)/events.jsonl")
            let text = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            var walked = 0.0, petted = 0.0, lateNight = 0.0, slept = 0.0, nWalked = 0, nTotal = 0
            for line in text.split(separator: "\n") {
                nTotal += 1
                guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let e = o["e"] as? [String: Any] else { continue }
                if let w = e["walked"] as? [String: Any] { walked += w["points"] as? Double ?? 0; nWalked += 1 }
                if let w = e["petted"] as? [String: Any] { petted += w["seconds"] as? Double ?? 0 }
                if let w = e["lateNight"] as? [String: Any] { lateNight += w["seconds"] as? Double ?? 0 }
                if let w = e["slept"] as? [String: Any] { slept += w["seconds"] as? Double ?? 0 }
            }
            let logSize = (try? fm.attributesOfItem(atPath: logURL.path)[.size] as? Int) ?? 0
            print("  A 的日志：\(nTotal) 行，\(logSize / 1024) KB（走路事件 \(a.stats.walkedPoints / 3) 次合并成 \(nWalked) 行）")
            check(walked == a.stats.walkedPoints && petted == a.stats.pettedSeconds && lateNight == a.stats.lateNightSeconds && slept == a.stats.sleptSeconds, "合并后日志里的走路、摸、深夜、睡觉总和和统计一致")
            check(Double(nWalked) < a.stats.walkedPoints / 3 / 5, "走路事件合并写入（\(nWalked) 行 < 调用 \(Int(a.stats.walkedPoints / 3)) 次的 1/5）")

            // 重新读入对比
            let store2 = MemoryStore(root: root)
            store2.clock = { clock.t }
            store2.load()
            check(sameProfiles(store, store2), "模拟后存盘、重新读入，快照一致")
            check(store2.relationship(a.id, b.id) == store.relationship(a.id, b.id), "模拟后关系一致")
        }

        // MARK: 3. 日志滚动

        mutating func logRolling() {
            print("\n[3] 日志滚动")
            let dir = base.appendingPathComponent("roll")
            let log = EventLog(dir: dir)
            log.maxBytes = 4000
            var t = Date(timeIntervalSince1970: 1_800_000_000)
            for i in 0 ..< 300 { log.append(.behavior("b\(i)"), at: t); t.addTimeInterval(1) }
            log.close(now: t)
            let files = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
            let olds = files.filter { $0.hasSuffix(".jsonl.old") }
            check(!olds.isEmpty && files.contains("events.jsonl"), "超过上限后滚动：\(files.sorted().joined(separator: ", "))")
            let size = (try? fm.attributesOfItem(atPath: dir.appendingPathComponent("events.jsonl").path)[.size] as? Int) ?? 0
            check(size > 0 && size <= 4000 + 200, "当前日志文件重新从头写（\(size) 字节）")
        }

        // MARK: 4. 离线补算

        mutating func offline() {
            print("\n[4] 离线补算（照顾状态下降有下限，积怨消退）")
            let root = base.appendingPathComponent("offline")
            let c0 = SimClock()
            let store = MemoryStore(root: root)
            store.clock = { c0.t }
            let x = store.adopt(speciesID: "claude", name: "X")
            c0.advance(1)
            let y = store.adopt(speciesID: "codex", name: "Y")
            c0.advance(1)
            let z = store.adopt(speciesID: "claude", name: "Z")
            x.care = CareState(fullness: 0.9, hydration: 0.9, cleanliness: 0.9)
            z.care = CareState(fullness: 0.2, hydration: 0.2, cleanliness: 0.2)
            y.isActive = false
            store.updateRelationship(x.id, y.id) { $0.grudge = 0.5; $0.affinity = -1 }
            store.saveAndClose()

            func reload(after seconds: Double) -> MemoryStore {
                let s = MemoryStore(root: root)
                s.clock = { c0.t.addingTimeInterval(seconds) }
                s.load()
                return s
            }
            let s1 = reload(after: 2 * 3600)
            let x1 = s1.memory(id: x.id)!
            check(abs(x1.care.fullness - (0.9 - 2.0 / 8 * 0.5)) < 1e-6 && abs(x1.care.hydration - (0.9 - 2.0 / 6 * 0.5)) < 1e-6, "离线 2 小时：饱 \(f(x1.care.fullness)) 渴 \(f(x1.care.hydration))")
            check(abs(s1.relationship(x.id, y.id).grudge - (0.5 - 7200 / MemoryStore.grudgeFadeSeconds)) < 1e-6, "离线 2 小时积怨 0.5 -> \(f(s1.relationship(x.id, y.id).grudge, 4))")
            check(abs(s1.relationship(x.id, y.id).affinity - (-1 + 2.0 / 24 * MemoryStore.affinityRecoverPerDay)) < 1e-6, "离线 2 小时好感 -1 -> \(f(s1.relationship(x.id, y.id).affinity, 4))")
            let s2 = reload(after: 3 * 86400)
            let x2 = s2.memory(id: x.id)!, z2 = s2.memory(id: z.id)!, y2 = s2.memory(id: y.id)!
            check(abs(x2.care.fullness - 0.35) < 1e-9 && abs(x2.care.hydration - 0.35) < 1e-9 && abs(x2.care.cleanliness - 0.35) < 1e-9, "离线 3 天：都停在下限 0.35（\(f(x2.care.fullness)) \(f(x2.care.hydration)) \(f(x2.care.cleanliness))）")
            check(z2.care.fullness == 0.2 && z2.care.hydration == 0.2 && z2.care.cleanliness == 0.2, "本来就低于下限的不再降")
            check(y2.care == CareState(), "被送回家的宠物不算离线下降")
            check(s2.relationship(x.id, y.id).grudge == 0, "离线 3 天积怨消退到 0")
            check(s2.relationship(x.id, y.id).affinity == Relationship.baselineAffinity, "离线 3 天好感回到平常 \(Relationship.baselineAffinity)，不会超过")
            // 递减：到底了坏事不再扣，积怨越高涨得越慢，好事不打折
            var floor = Relationship(); floor.affinity = -1; floor.grudge = 1
            var worse = floor; worse.affinity -= 0.05; worse.grudge += 0.25
            check(Relationship.damped(worse, from: floor) == floor, "到底了：坏事不再往下扣")
            var mid = Relationship(); mid.affinity = 0; mid.grudge = 0.5
            var hit = mid; hit.affinity -= 0.1; hit.grudge += 0.2
            let d = Relationship.damped(hit, from: mid)
            check(abs(d.affinity - -0.05) < 1e-9 && abs(d.grudge - 0.55) < 1e-9, "半路：好感 -0.1 折成 \(f(d.affinity, 3))，积怨 +0.2 折成 +\(f(d.grudge - 0.5, 3))")
            var nice = floor; nice.affinity += 0.06; nice.grudge -= 0.3
            check(Relationship.damped(nice, from: floor) == nice, "好事不打折")
        }

        // MARK: 5. 损坏容错

        mutating func corruption() {
            print("\n[5] 损坏文件容错")
            let root = base.appendingPathComponent("corrupt")
            let clock = SimClock()
            let store = MemoryStore(root: root)
            store.clock = { clock.t }
            let p1 = store.adopt(speciesID: "claude", name: "有备份的")
            clock.advance(1)
            let p2 = store.adopt(speciesID: "codex", name: "没备份的")
            clock.advance(1)
            let p3 = store.adopt(speciesID: "claude", name: "好好的")
            for p in [p1, p2, p3] { p.record(.petted(seconds: 3)); p.record(.fed(kind: 0)) }
            store.updateRelationship(p1.id, p3.id) { $0.chats = 5 }
            clock.advance(10)
            store.save()   // 第二次写：此时生成 .bak
            p1.record(.poked)
            clock.advance(10)
            store.saveAndClose()

            let garbage = Data("{ 这不是 json".utf8)
            func prof(_ p: PetMemory) -> URL { root.appendingPathComponent("pets/\(p.id.uuidString)/profile.json") }
            check(fm.fileExists(atPath: prof(p1).path + ".bak"), "第二次存盘生成了备份")
            try? garbage.write(to: prof(p1))
            try? garbage.write(to: prof(p2))
            try? fm.removeItem(atPath: prof(p2).path + ".bak")
            try? garbage.write(to: root.appendingPathComponent("relationships.json"))
            try? garbage.write(to: root.appendingPathComponent("store.json"))

            let s = MemoryStore(root: root)
            s.clock = { clock.t }
            s.load()
            for w in s.loadWarnings { print("    警告：\(w)") }
            check(s.pets.count == 2 && s.memory(id: p1.id) != nil && s.memory(id: p3.id) != nil && s.memory(id: p2.id) == nil, "损坏后仍读回其余宠物（有备份的回退、好的不受影响、没备份的丢失）")
            check(s.memory(id: p3.id)?.stats.pettedCount == 1, "好的宠物数据完整")
            let all = (try? fm.subpathsOfDirectory(atPath: root.path)) ?? []
            check(all.filter { $0.contains(".corrupt-") }.count == 4, "4 个坏文件都改名备份了（.corrupt-<时间>）")
            check(s.relationship(p1.id, p3.id).chats == 0, "关系文件损坏：回到空关系，不崩溃")
            s.save()
            let s2 = MemoryStore(root: root)
            s2.clock = { clock.t }
            s2.load()
            check(s2.pets.count == 2 && s2.loadWarnings.isEmpty, "修复后再存、再读都正常")
            check(p2.log != nil && fm.fileExists(atPath: root.appendingPathComponent("pets/\(p2.id.uuidString)/events.jsonl").path), "没读回来的宠物，事件日志文件仍然留在磁盘上")
        }

        // MARK: 6. 更新版本的数据

        mutating func futureSchema() {
            print("\n[6] 更新版本的数据：只读，不覆盖")
            let root = base.appendingPathComponent("future")
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            let content = "{\"createdAt\":\"2030-01-01T00:00:00.000Z\",\"savedAt\":\"2030-01-01T00:00:00.000Z\",\"schema\":99}"
            try? content.write(to: root.appendingPathComponent("store.json"), atomically: true, encoding: .utf8)
            let s = MemoryStore(root: root)
            s.load()
            s.save()
            let after = (try? String(contentsOf: root.appendingPathComponent("store.json"), encoding: .utf8)) ?? ""
            check(s.isReadOnly && after == content && !fm.fileExists(atPath: root.appendingPathComponent("relationships.json").path), "schema 99：标记只读，保存不会改动任何文件")
        }
    }
}
#endif
