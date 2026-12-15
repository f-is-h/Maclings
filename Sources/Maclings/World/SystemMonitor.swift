import Darwin
import Foundation
import Network

/// 电脑状态：CPU 有多忙、内存紧不紧、有没有网。都不需要权限。
///
/// 每 2 秒采样一次；CPU 用最近约 20 秒的平均，免得编译一下就热得扇扇子。
/// 调试（只在 debug 编译里有）：环境变量 `MACLINGS_FAKE_CPU=0.95`、`MACLINGS_FAKE_MEM=2`（0 正常 / 1 偏紧 / 2 很紧）、`MACLINGS_FAKE_OFFLINE=1`，
/// 或者调试菜单里的"假装电脑……"开关，覆盖真实值。
final class SystemMonitor {
    static let shared = SystemMonitor()

    struct Status: Equatable {
        /// 0…1，近 20 秒所有核心的平均占用
        var cpu: Double = 0
        /// 0 正常，1 偏紧（系统发出警告），2 很紧
        var memory: Int = 0
        var online = true

        var hot: Bool { cpu > 0.8 }
    }

    private(set) var status = Status()
    /// 调试菜单的覆盖值
    var fakeCPU: Double?, fakeMemory: Int?, fakeOffline: Bool?

    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var samples: [Double] = []
    private var timer: Timer?
    private let path = NWPathMonitor()
    private var realOnline = true

    private init() {
        #if DEBUG
        let env = DevEnv.all
        fakeCPU = env["MACLINGS_FAKE_CPU"].flatMap(Double.init)
        fakeMemory = env["MACLINGS_FAKE_MEM"].flatMap { Int($0) }
        fakeOffline = env["MACLINGS_FAKE_OFFLINE"].map { $0 != "0" }
        #endif
    }

    func start() {
        guard timer == nil else { return }
        path.pathUpdateHandler = { [weak self] p in
            DispatchQueue.main.async { self?.realOnline = p.status == .satisfied }
        }
        path.start(queue: DispatchQueue(label: "maclings.network"))
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }
    }

    private func sample() {
        if let c = cpuNow() {
            samples.append(c)
            if samples.count > 10 { samples.removeFirst(samples.count - 10) }
        }
        var s = Status()
        s.cpu = fakeCPU ?? (samples.isEmpty ? 0 : samples.reduce(0, +) / Double(samples.count))
        s.memory = fakeMemory ?? memoryLevel()
        s.online = !(fakeOffline ?? !realOnline)
        if Brain.logging && (s.hot != status.hot || s.memory != status.memory || s.online != status.online) {
            print(String(format: "    电脑状态：CPU %.0f%% 内存 %d %@", s.cpu * 100, s.memory, s.online ? "在线" : "断网"))
            fflush(stdout)
        }
        status = s
    }

    /// 自上次采样以来所有核心的忙碌比例
    private func cpuNow() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let user = UInt64(t.0), sys = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        let busy = user + sys + nice, total = busy + idle
        defer { lastTicks = (busy, total) }
        guard let last = lastTicks, total > last.total else { return nil }
        return Double(busy - last.busy) / Double(total - last.total)
    }

    /// 系统的内存压力等级：kern.memorystatus_vm_pressure_level 1 正常、2 警告、4 严重
    private func memoryLevel() -> Int {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return 0 }
        return level >= 4 ? 2 : level >= 2 ? 1 : 0
    }
}
