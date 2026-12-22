import AppKit
import Darwin

/// 运行日志：宠物自己莫名其妙退出时，事后能查到是怎么退出的。
/// - 写在 `~/Library/Logs/Maclings/maclings.log`（不进长期记忆目录）；debug 编译里设了 MACLINGS_DATA_DIR（测试）就写在那个目录里。超过 1 MB 换成 .1 留一份。
/// - 记：启动（版本、进程号）、退出方式（菜单、系统要求退出时谁发的、收到 SIGTERM / SIGINT / SIGHUP 时谁发的）、
///   睡眠 / 唤醒 / 关机、每 10 分钟一次心跳（内存占用、这 10 分钟用了多少 CPU）。
/// - 1.0.0：整段动作（定了档位的，见 GestureInfo.tier）。少见 / 稀有 / 传说每次一行（物种、动作、档位）；
///   常见 / 普通 / 偶尔太多（两只每小时上百次），并进心跳后面一行按物种、动作计数，免得把退出原因冲出 1 MB 的轮转。
/// - "正在运行"标记（run.state）每分钟更新一次，正常退出时删掉。启动时标记还在、那个进程也不在了：
///   上次是被直接杀掉的（SIGKILL、断电、崩溃），日志里记下它最后一次心跳的时间。
enum RunLog {
    private static let dir: URL = {
        #if DEBUG
        if let d = DevEnv["MACLINGS_DATA_DIR"] { return URL(fileURLWithPath: d) }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Maclings")
    }()
    private static var logURL: URL { dir.appendingPathComponent("maclings.log") }
    private static var stateURL: URL { dir.appendingPathComponent("run.state") }
    private static let started = Date()
    private static var lastCPU = cpuSeconds()
    private static var beatIn = beatInterval
    /// 心跳间隔：平时 10 分钟；debug 编译里 MACLINGS_HEARTBEAT=秒 改短（量内存涨得快不快）
    private static let beatInterval: Double = {
        #if DEBUG
        if let v = DevEnv.double("MACLINGS_HEARTBEAT"), v > 0 { return v }
        #endif
        return 600
    }()
    private static var stateIn = 0.0

    private struct State: Codable { var pid: Int32; var started: Date; var lastBeat: Date; var footprintMB: Int }

    // MARK: 启动 / 退出

    static func start() {
        running = true
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 上一次有没有正常退出
        if let data = FileManager.default.contents(atPath: stateURL.path),
           let s = try? JSONDecoder.withDates.decode(State.self, from: data) {
            if s.pid != getpid() && kill(s.pid, 0) == 0 && processName(s.pid)?.contains("Maclings") == true {
                write("⚠️ 另一个 Maclings 还在运行（进程 \(s.pid)，\(stamp(s.started)) 启动）")
            } else {
                write("⚠️ 上次没有正常退出：进程 \(s.pid)，\(stamp(s.started)) 启动，最后一次心跳 \(stamp(s.lastBeat))（当时内存 \(s.footprintMB) MB）。多半是被直接杀掉（SIGKILL）、崩溃或断电")
            }
        }
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        write("▶︎ 启动：版本 \(v)，进程 \(getpid())，\(Bundle.main.bundlePath)")
        write("   权限：辅助功能 \(AXIsProcessTrusted() ? "有" : "没有")")
        lastCPU = cpuSeconds()
        saveState()
        installSignalHandlers()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in write("💤 系统睡眠") }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in write("☀︎ 系统唤醒") }
        ws.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { _ in write("⏻ 系统要关机 / 注销") }
        ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { _ in write("切到别的用户") }
    }

    /// 正常退出：记下原因，删掉"正在运行"标记
    static func finish(_ why: String) {
        flushGestureTally()
        write("■ 退出：\(why)（运行了 \(duration(Date().timeIntervalSince(started)))，内存 \(footprintMB()) MB）")
        try? FileManager.default.removeItem(at: stateURL)
    }

    /// 系统 / 别的 App 用 Apple 事件要求退出（注销、关机、活动监视器"退出"、osascript quit）时，谁发的
    static func quitRequester() -> String {
        guard let e = NSAppleEventManager.shared().currentAppleEvent,
              let pidDesc = e.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)) else { return "不是 Apple 事件（可能是菜单或 ⌘Q）" }
        let pid = pid_t(pidDesc.int32Value)
        let reason = e.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)).map { " 原因 \(fourCC($0.typeCodeValue != 0 ? $0.typeCodeValue : $0.enumCodeValue))" } ?? ""
        return "Apple 事件，发送方 \(processName(pid) ?? "?")（进程 \(pid)）\(reason)"
    }

    // MARK: 每帧

    private static var calmTime = 0.0
    private static var unseenTime = 0.0
    private static var beatTime = 0.0

    static func tick(dt: Double, pets: Int) {
        beatTime += dt
        if Pacing.calm { calmTime += dt }
        if Pacing.unseen { unseenTime += dt }
        stateIn -= dt
        if stateIn <= 0 {
            stateIn = 60
            saveState()
        }
        beatIn -= dt
        if beatIn <= 0 {
            beatIn = beatInterval
            let cpu = cpuSeconds()
            let used = cpu - lastCPU
            lastCPU = cpu
            let calm = beatTime > 0 ? Int(calmTime / beatTime * 100) : 0
            let unseen = beatTime > 0 ? Int(unseenTime / beatTime * 100) : 0
            calmTime = 0; unseenTime = 0; beatTime = 0
            write("♥︎ 心跳：内存 \(footprintMB()) MB，这段时间 CPU \(String(format: "%.0f", used)) 秒（安静 \(calm)%，看不见 \(unseen)%），宠物 \(pets) 只，已运行 \(duration(Date().timeIntervalSince(started)))")
            flushGestureTally()
        }
    }

    // MARK: 整段动作

    /// 只有正式运行（start 过）才记；快照、统计模拟这些调试模式不写日志
    private static var running = false
    /// 心跳之间攒着的常见 / 普通 / 偶尔：物种 → 动作名 → 次数
    private static var gestureTally: [String: [String: Int]] = [:]

    /// 开始了一段登记过档位的整段动作（Pet.noteGestureStarted 调）
    static func noteGesture(species: String, name: String, tier: GestureTier) {
        guard running else { return }
        if tier.hasCooldown {
            write("🎭 \(species) \(name)（\(tier.label)）")
        } else {
            gestureTally[species, default: [:]][name, default: 0] += 1
        }
    }

    /// 心跳时写一行：🎭 这段时间 claude lookAround(常见)×5 think(常见)×3 …；codex …
    private static func flushGestureTally() {
        guard !gestureTally.isEmpty else { return }
        let parts = gestureTally.keys.sorted().map { sp -> String in
            let items = gestureTally[sp]!.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .map { "\($0.key)(\(GestureCatalog.info(named: $0.key).effectiveTier.label))×\($0.value)" }
            return "\(sp) " + items.joined(separator: " ")
        }
        gestureTally = [:]
        write("🎭 这段时间：" + parts.joined(separator: "；"))
    }

    // MARK: 信号

    /// SIGTERM / SIGINT / SIGHUP：信号处理函数里只记下发送方、往管道写一个字节（异步信号安全），收尾放在主线程做
    private static func installSignalHandlers() {
        var fds: [Int32] = [-1, -1]
        guard pipe(&fds) == 0 else { return }
        sigPipeWrite = fds[1]
        sigSenderPID = 0
        sigNumber = 0
        let src = DispatchSource.makeReadSource(fileDescriptor: fds[0], queue: .main)
        src.setEventHandler {
            var b: UInt8 = 0
            _ = read(fds[0], &b, 1)
            let pid = sigSenderPID, sig = sigNumber
            let name = sig == SIGTERM ? "SIGTERM" : sig == SIGINT ? "SIGINT" : sig == SIGHUP ? "SIGHUP" : "信号 \(sig)"
            onSignal?("收到 \(name)，发送方 \(processName(pid) ?? "?")（进程 \(pid)）")
        }
        src.resume()
        signalSource = src
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            var sa = sigaction()
            sa.__sigaction_u.__sa_sigaction = { sig, info, _ in
                sigSenderPID = info?.pointee.si_pid ?? 0
                sigNumber = sig
                var b: UInt8 = 1
                _ = Darwin.write(sigPipeWrite, &b, 1)
            }
            sa.sa_flags = SA_SIGINFO
            sigemptyset(&sa.sa_mask)
            sigaction(sig, &sa, nil)
        }
    }
    private static var signalSource: DispatchSourceRead?
    /// 收到退出信号时调（AppDelegate 在这里存盘、退出）
    static var onSignal: ((String) -> Void)?

    // MARK: 工具

    private static func saveState() {
        let s = State(pid: getpid(), started: started, lastBeat: Date(), footprintMB: footprintMB())
        guard let data = try? JSONEncoder.withDates.encode(s) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    static func write(_ line: String) {
        let text = "\(stamp(Date())) \(line)\n"
        if Brain.logging { print("    运行日志：\(line)"); fflush(stdout) }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
           (attrs[.size] as? Int ?? 0) > 1_000_000 {
            let old = logURL.appendingPathExtension("1")
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: logURL, to: old)
        }
        if let h = try? FileHandle(forWritingTo: logURL) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        } else {
            try? Data(text.utf8).write(to: logURL)
        }
    }

    /// 内存占用（和活动监视器"内存"一列一样的 phys_footprint）
    static func footprintMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// 进程累计用掉的 CPU 秒数（用户态 + 内核态）
    static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
    }

    private static func processName(_ pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        if let n = NSRunningApplication(processIdentifier: pid)?.localizedName { return n }
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&mib, 4, &kp, &size, nil, 0) == 0, size > 0 else { return nil }
        return withUnsafeBytes(of: kp.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func fourCC(_ v: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((v >> $0) & 0xff) }, encoding: .macOSRoman) ?? "\(v)"
    }

    private static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: d)
    }

    private static func duration(_ s: TimeInterval) -> String {
        let h = Int(s) / 3600, m = Int(s) % 3600 / 60
        return h > 0 ? "\(h) 小时 \(m) 分" : "\(m) 分"
    }
}

// 信号处理函数里只能碰这几个（不经过懒加载的全局变量）
private var sigPipeWrite: Int32 = -1
private var sigSenderPID: pid_t = 0
private var sigNumber: Int32 = 0

private extension JSONDecoder {
    static var withDates: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
private extension JSONEncoder {
    static var withDates: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
}
