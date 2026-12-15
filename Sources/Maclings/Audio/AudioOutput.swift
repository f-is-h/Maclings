import AVFoundation

// 实时播放：AVAudioEngine + 固定数量的 AVAudioPlayerNode（发声上限）。
// - 第一次真正要出声时才建引擎；空闲几秒后停掉，空闲时不占 CPU。
// - 没有输出设备、引擎启动失败时静默（隔一段时间再试），不会崩。
// - 只用输出，从不碰 inputNode，所以不会申请麦克风权限。
// - 声像（pan）和音量在生成立体声缓冲时直接烘进去，不依赖 AVAudioMixing 的 pan。
// 线程：只在主线程调用。

final class AudioOutput {
    /// 同时发声上限
    static let maxVoices = 6
    /// 最后一个声音结束后多久停引擎。重新启动要在主线程上等音频硬件（约 0.3 秒，动画会顿一下），
    /// 醒着玩的时候声音一个接一个，太短会反复重启；真正安静下来（睡着）以后照样会停
    private static let idleStop: TimeInterval = 20
    /// 启动失败后多久才重试
    private static let retryAfter: TimeInterval = 10

    private struct Slot {
        let node: AVAudioPlayerNode
        var busyUntil: TimeInterval = 0
    }

    private var engine: AVAudioEngine?
    private var slots: [Slot] = []
    private var format: AVAudioFormat?
    private var lastFailure: TimeInterval = -.infinity
    private var idleTimer: Timer?
    private var configObserver: NSObjectProtocol?

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// 调试用：引擎是否在跑（空闲时应为 false）
    var isEngineRunning: Bool { engine?.isRunning ?? false }

    /// 播放一段单声道缓冲。gain 是总音量，pan -1…1。
    func play(_ mono: [Float], gain: Float, pan: Float) {
        guard !mono.isEmpty, gain > 0.0001 else { return }
        guard let engine = readyEngine(), let format else { return }

        // 选一个空闲的声部；都在响就抢最早结束的那个
        let t = now
        var index = 0
        var earliest = TimeInterval.infinity
        for (i, s) in slots.enumerated() {
            if s.busyUntil <= t { index = i; earliest = -1; break }
            if s.busyUntil < earliest { earliest = s.busyUntil; index = i }
        }

        guard let buffer = makeBuffer(mono, format: format, gain: gain, pan: pan) else { return }
        let node = slots[index].node
        if slots[index].busyUntil > t { node.stop() }   // 抢占：先停掉旧的
        guard engine.isRunning else { return }
        node.scheduleBuffer(buffer, at: nil, options: [.interrupts], completionHandler: nil)
        if !node.isPlaying { node.play() }
        let length = Double(mono.count) / SynthConst.sampleRate
        slots[index].busyUntil = t + length
        scheduleIdleStop()
    }

    // MARK: - 引擎生命周期

    private func readyEngine() -> AVAudioEngine? {
        if let engine {
            if engine.isRunning { return engine }
            do {
                try engine.start()
                return engine
            } catch {
                teardown()
                lastFailure = now
                return nil
            }
        }
        guard now - lastFailure > Self.retryAfter else { return nil }
        if let e = build() { return e }
        lastFailure = now
        return nil
    }

    private func build() -> AVAudioEngine? {
        let engine = AVAudioEngine()
        // 没有输出设备时输出格式是 0 声道 / 0 采样率，这时连线会抛 Objective-C 异常，必须先挡住
        let hw = engine.outputNode.outputFormat(forBus: 0)
        guard hw.sampleRate > 0, hw.channelCount > 0 else { return nil }
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: SynthConst.sampleRate, channels: 2) else { return nil }

        var newSlots: [Slot] = []
        let mixer = engine.mainMixerNode
        for _ in 0..<Self.maxVoices {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: mixer, format: fmt)
            newSlots.append(Slot(node: node))
        }
        mixer.outputVolume = 1
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return nil
        }
        self.engine = engine
        self.slots = newSlots
        self.format = fmt

        // 输出设备变了（插拔耳机、切换设备）引擎会自己停掉；整个拆掉，下次播放再重建
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.teardown()
        }
        return engine
    }

    /// 立刻停掉所有正在响的声音（锁屏用）
    func stopAll() { teardown() }

    private func teardown() {
        idleTimer?.invalidate()
        idleTimer = nil
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        if let engine {
            for s in slots { s.node.stop() }
            engine.stop()
        }
        engine = nil
        slots = []
        format = nil
    }

    private func scheduleIdleStop() {
        let latest = slots.map(\.busyUntil).max() ?? now
        let delay = max(latest - now, 0) + Self.idleStop
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.stopIfIdle()
        }
    }

    private func stopIfIdle() {
        guard let engine else { return }
        let t = now
        if slots.contains(where: { $0.busyUntil > t }) {
            scheduleIdleStop()
            return
        }
        for s in slots { s.node.stop() }
        engine.stop()   // 停掉渲染线程；节点和连线保留，下次 start 即可
    }

    // MARK: - 缓冲

    /// 单声道 → 立体声，烘入音量和声像（等功率，正中间两边都是 1 倍）
    private func makeBuffer(_ mono: [Float], format: AVAudioFormat, gain: Float, pan: Float) -> AVAudioPCMBuffer? {
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(mono.count)),
              let ch = buf.floatChannelData, format.channelCount == 2 else { return nil }
        buf.frameLength = AVAudioFrameCount(mono.count)
        let (l, r) = Self.panGains(pan)
        let gl = l * gain, gr = r * gain
        let left = ch[0], right = ch[1]
        mono.withUnsafeBufferPointer { src in
            for i in 0..<src.count {
                let v = src[i]
                left[i] = v * gl
                right[i] = v * gr
            }
        }
        return buf
    }

    /// 等功率声像，乘 √2 让正中间是 1 倍，再限到 1 防止削波
    static func panGains(_ pan: Float) -> (Float, Float) {
        let p = min(max(pan.isFinite ? pan : 0, -1), 1)
        let theta = (Double(p) + 1) * Double.pi / 4
        let l = Float(min(1, cos(theta) * 2.0.squareRoot()))
        let r = Float(min(1, sin(theta) * 2.0.squareRoot()))
        return (l, r)
    }
}
