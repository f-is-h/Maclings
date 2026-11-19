import Foundation

/// 一只宠物的事件日志：每行 {"e": 事件, "t": ISO 时间}，按时间追加。
///
/// 策略：
/// - 高频事件（walked / petted / slept / lateNight）在内存里累加，同一种最多每 60 秒合并写一行
///   （合并后的行用这段时间第一次发生的时刻，数值是总和）。
/// - 其余事件立即追加（保持打开的 FileHandle，一次 write）。
/// - 文件超过 maxBytes（默认 5MB）就滚动：改名成 events-<日期时间>.jsonl.old，再开新文件。
/// - 任何磁盘错误都只丢这一行，不崩溃、不影响内存里的统计。
final class EventLog {
    struct Line: Codable {
        let t: Date
        let e: PetEvent
    }

    private struct Agg {
        var start: Date
        var value: Double
    }

    static let mergeWindow: TimeInterval = 60

    let dir: URL
    var maxBytes: UInt64 = 5 * 1024 * 1024
    private var fileURL: URL { dir.appendingPathComponent("events.jsonl") }
    private var handle: FileHandle?
    private var size: UInt64 = 0
    private var aggs: [String: Agg] = [:]
    private let encoder = MemoryCodec.makeEncoder(pretty: false)

    init(dir: URL) {
        self.dir = dir
    }

    deinit { try? handle?.close() }

    // MARK: 写入

    func append(_ event: PetEvent, at date: Date) {
        switch event {
        case .walked(let p): accumulate("walked", p, at: date)
        case .petted(let s): accumulate("petted", s, at: date)
        case .slept(let s): accumulate("slept", s, at: date)
        case .lateNight(let s): accumulate("lateNight", s, at: date)
        default: write(Line(t: date, e: event))
        }
    }

    private func accumulate(_ kind: String, _ value: Double, at date: Date) {
        if var a = aggs[kind] {
            if date.timeIntervalSince(a.start) >= Self.mergeWindow {
                emit(kind, a)
                aggs[kind] = Agg(start: date, value: value)
            } else {
                a.value += value
                aggs[kind] = a
            }
        } else {
            aggs[kind] = Agg(start: date, value: value)
        }
    }

    private func emit(_ kind: String, _ a: Agg) {
        let e: PetEvent
        switch kind {
        case "walked": e = .walked(points: a.value)
        case "petted": e = .petted(seconds: a.value)
        case "slept": e = .slept(seconds: a.value)
        default: e = .lateNight(seconds: a.value)
        }
        write(Line(t: a.start, e: e))
    }

    /// 把攒够一分钟的高频事件写出去；force 时不管多久都写（退出前）
    func flush(now: Date, force: Bool = false) {
        guard !aggs.isEmpty else { return }
        for (kind, a) in aggs where force || now.timeIntervalSince(a.start) >= Self.mergeWindow {
            emit(kind, a)
            aggs[kind] = nil
        }
    }

    /// 写出所有攒着的，并关闭文件
    func close(now: Date) {
        flush(now: now, force: true)
        try? handle?.close()
        handle = nil
    }

    // MARK: 文件

    private func write(_ line: Line) {
        guard var data = try? encoder.encode(line) else { return }
        data.append(0x0A)
        guard openIfNeeded() else { return }
        do {
            try handle?.write(contentsOf: data)
            size += UInt64(data.count)
        } catch {
            try? handle?.close()
            handle = nil
            return
        }
        if size > maxBytes { roll(at: line.t) }
    }

    private func openIfNeeded() -> Bool {
        if handle != nil { return true }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: fileURL.path) {
                guard fm.createFile(atPath: fileURL.path, contents: nil) else { return false }
            }
            let h = try FileHandle(forWritingTo: fileURL)
            size = try h.seekToEnd()
            handle = h
            return true
        } catch {
            return false
        }
    }

    private func roll(at date: Date) {
        try? handle?.close()
        handle = nil
        let fm = FileManager.default
        var dest = dir.appendingPathComponent("events-\(MemoryCodec.fileStamp(date)).jsonl.old")
        var n = 1
        while fm.fileExists(atPath: dest.path) {
            dest = dir.appendingPathComponent("events-\(MemoryCodec.fileStamp(date))-\(n).jsonl.old")
            n += 1
        }
        try? fm.moveItem(at: fileURL, to: dest)
        size = 0
    }
}
