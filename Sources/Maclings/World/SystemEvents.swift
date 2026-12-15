import AppKit
import AudioToolbox
import CoreAudio
import CoreMediaIO
import IOKit.ps

/// 系统事件：都不需要权限。
///
/// - 一次性的事件（`Event`）：你回来了（屏幕唤醒 / 解锁）、切换深浅色、插拔电源、音量开到最大。通过 `onEvent` 交给 App 分发给宠物。
/// - 持续的状态：电量低、在开会（麦克风或摄像头正在被别的 App 用）、深夜、你多久没碰电脑。行为层直接读。
///
/// 调试：调试菜单里的"假装……"可以触发事件、覆盖状态。
final class SystemEvents {
    static let shared = SystemEvents()

    enum Event: Equatable {
        /// 你走开了：锁屏、屏幕睡了，或者很久没碰鼠标键盘（见 `idleAwayAfter`）
        case userAway
        /// 你回来了：屏幕唤醒且没锁，或者刚解锁
        case userBack
        case darkMode(Bool)
        case pluggedIn
        /// 音量从不到最大调到了最大
        case loud
        /// 开始开会 / 会开完了
        case meeting(Bool)
        /// 按下了截图快捷键（需要输入监控权限）
        case screenshot
    }

    var onEvent: ((Event) -> Void)?

    // MARK: 状态

    /// 电池电量 0…1，接着电源没有。台式机没有电池时为 nil
    private(set) var battery: (level: Double, onAC: Bool)?
    var lowBattery: Bool { fakeLowBattery ?? (battery.map { !$0.onAC && $0.level <= 0.2 } ?? false) }
    var inMeeting: Bool { fakeMeeting ?? realMeeting }
    /// 深夜：0:00～4:59
    var lateNight: Bool { fakeLateNight ?? (Calendar.current.component(.hour, from: Date()) < 5) }
    /// 你多久没动鼠标键盘了（秒）。读的是系统的空闲时间，不需要输入监控权限
    var userIdle: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// 屏幕睡了或锁着：谁也看不见宠物，画了也白画（省电，见 `Pacing.unseen`）
    var unseen: Bool { screensAsleep || locked }
    private(set) var screensAsleep = false
    private(set) var locked = SystemEvents.screenLocked
    /// 多久没碰鼠标键盘就当你走开了（秒）：宠物就地睡下，等你一动再醒。
    /// 不然屏幕一直亮着、没锁的时候（比如整夜开着），它们困了小睡几十秒就醒，整晚在空桌面上跑来跑去。
    /// 调试（debug 编译）：MACLINGS_IDLE_AWAY=秒 改短
    static let idleAwayAfter: Double = {
        #if DEBUG
        if let v = DevEnv.double("MACLINGS_IDLE_AWAY"), v > 0 { return v }
        #endif
        return 15 * 60
    }()
    /// 这次"走开"是不是按空闲时间算的（这种情况你一碰鼠标键盘就算回来）
    private var awayByIdle = false

    /// 调试菜单的覆盖值
    var fakeLowBattery: Bool?, fakeLateNight: Bool?
    var fakeMeeting: Bool? {
        didSet { if inMeeting != lastMeeting { lastMeeting = inMeeting; fire(.meeting(inMeeting)) } }
    }

    private var realMeeting = false
    private var lastMeeting = false
    private var lastVolume: Float?
    private var lastOnAC: Bool?
    private var lastBackAt = Date.distantPast
    private var timer: Timer?
    private var tick = 0
    private var appearanceObs: NSKeyValueObservation?
    /// 现在是不是深色模式（真实切换和调试假装都会更新）
    private(set) var lastDark: Bool?

    private init() {
        #if DEBUG
        let env = DevEnv.all
        fakeLowBattery = env["MACLINGS_FAKE_LOWBATT"].map { $0 != "0" }
        fakeLateNight = env["MACLINGS_FAKE_NIGHT"].map { $0 != "0" }
        fakeMeeting = env["MACLINGS_FAKE_MEETING"].map { $0 != "0" }
        #endif
    }

    /// 调试（debug 编译）：MACLINGS_FAKE_EVENTS=userBack,dark,light,plug,loud 从第 5 秒起每 7 秒触发一个
    private func scheduleFakeEvents() {
        #if DEBUG
        guard let list = DevEnv["MACLINGS_FAKE_EVENTS"] else { return }
        let map: [String: Event] = ["away": .userAway, "userBack": .userBack, "dark": .darkMode(true), "light": .darkMode(false), "plug": .pluggedIn, "loud": .loud, "screenshot": .screenshot]
        for (i, name) in list.split(separator: ",").enumerated() {
            guard let e = map[String(name)] else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5 + Double(i) * 7) { [weak self] in self?.fire(e) }
        }
        #endif
    }

    func start() {
        guard timer == nil else { return }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = false
            RunLog.write("🖥 屏幕亮了")
            if !Self.screenLocked { self?.userBack() }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = false
            RunLog.write("🔓 解锁")
            self?.userBack()
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = true
            SoundEngine.shared.silenceNow()
            RunLog.write("🔒 锁屏")
            self?.userAway()
        }
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = true
            SoundEngine.shared.silenceNow()
            RunLog.write("🖥 屏幕睡了")
            self?.userAway()
        }
        lastDark = Self.isDark
        appearanceObs = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let dark = Self.isDark
                if dark != self.lastDark { self.lastDark = dark; self.fire(.darkMode(dark)) }
            }
        }
        scheduleFakeEvents()
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    /// 触发一个事件（调试菜单也走这里）
    func fire(_ e: Event) {
        if Brain.logging { print("    系统事件：\(e)"); fflush(stdout) }
        if case .darkMode(let d) = e { lastDark = d }
        onEvent?(e)
    }

    /// 你走开了还没回来（锁屏、屏幕睡了、很久没碰电脑）
    private(set) var away = false

    private func userAway(idle: Bool = false) {
        guard !away else { return }
        away = true
        awayByIdle = idle
        fire(.userAway)
    }

    private func userBack() {
        // 唤醒和解锁常常前后脚到，30 秒内只算一次
        guard away || Date().timeIntervalSince(lastBackAt) > 30 else { return }
        away = false
        awayByIdle = false
        lastBackAt = Date()
        fire(.userBack)
    }

    private func poll() {
        tick += 1
        // 很久没碰鼠标键盘：当你走开了；按这个算的走开，一碰就算回来（锁屏、屏幕睡了的那种等解锁 / 唤醒）
        let idle = userIdle
        // 刚启动的前 10 秒不算（宠物还没放出来，事件会丢）。
        // 刚回来（解锁、屏幕亮）的 15 分钟内也不算：解锁那一刻系统的空闲时间还没清零（锁着的那段也算空闲），
        // 不挡的话刚说"回来了"马上又判"走开了"，宠物醒了又被叫去睡
        let sinceBack = Date().timeIntervalSince(lastBackAt)
        if tick > 10 && !away && !unseen && idle >= Self.idleAwayAfter && sinceBack >= Self.idleAwayAfter {
            RunLog.write("🚶 \(Int(idle / 60)) 分钟没碰电脑，当你走开了")
            userAway(idle: true)
        } else if away && awayByIdle && idle < 3 {
            RunLog.write("👋 你回来了")
            userBack()
        }
        // 音量：每秒看一次，调到最大（且没静音）的那一下才算
        if let v = Self.outputVolume() {
            if v >= 0.94, let last = lastVolume, last < 0.94 { fire(.loud) }
            lastVolume = v
        }
        // 开会：每 3 秒看一次麦克风和摄像头
        if tick % 3 == 0 {
            realMeeting = Self.micInUse() || Self.cameraInUse()
            if fakeMeeting == nil && realMeeting != lastMeeting {
                lastMeeting = realMeeting
                fire(.meeting(realMeeting))
            }
        }
        // 电源：每 5 秒看一次
        if tick % 5 == 1 {
            battery = Self.readBattery()
            if let b = battery {
                if b.onAC, lastOnAC == false { fire(.pluggedIn) }
                lastOnAC = b.onAC
            }
        }
    }

    // MARK: 读系统

    static var screenLocked: Bool {
        CGSessionCopyCurrentDictionary().flatMap { ($0 as NSDictionary)["CGSSessionScreenIsLocked"] as? Bool } == true
    }

    static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var dev = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let r = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return r == noErr && dev != 0 ? dev : nil
    }

    /// 默认输出设备的音量 0…1；静音时当作 0
    static func outputVolume() -> Float? {
        guard let dev = defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(dev, &addr), AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &muted) == noErr, muted != 0 {
            return 0
        }
        var vol: Float32 = 0
        size = UInt32(MemoryLayout<Float32>.size)
        addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                          mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &vol) == noErr ? vol : nil
    }

    /// 有别的 App 正在用麦克风（不录音，只读系统给的每个进程"在不在用输入"）。
    /// 不能看设备的"在跑"属性：输入输出是同一个设备（耳机等）时，我们自己放声音也会让它变成"在跑"
    static func micInUse() -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        var procs = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &procs) == noErr else { return false }
        let me = getpid()
        for p in procs {
            var pid: pid_t = 0
            var n = UInt32(MemoryLayout<pid_t>.size)
            var a = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(p, &a, 0, nil, &n, &pid) == noErr, pid != me else { continue }
            var running: UInt32 = 0
            n = UInt32(MemoryLayout<UInt32>.size)
            a.mSelector = kAudioProcessPropertyIsRunningInput
            if AudioObjectGetPropertyData(p, &a, 0, nil, &n, &running) == noErr, running != 0 { return true }
        }
        return false
    }

    /// 有摄像头正在被某个 App 用（不打开摄像头，只读设备属性）
    static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(0))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [CMIODeviceID](repeating: 0, count: Int(size) / MemoryLayout<CMIODeviceID>.size)
        var got: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &got, &ids) == noErr else { return false }
        addr.mSelector = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        for id in ids {
            var on: UInt32 = 0
            var n: UInt32 = 0
            if CMIOObjectGetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &n, &on) == noErr, on != 0 { return true }
        }
        return false
    }

    static func readBattery() -> (level: Double, onAC: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (Double(cur) / Double(max), onAC)
        }
        return nil
    }
}
