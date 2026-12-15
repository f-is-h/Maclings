import Foundation

// 音效系统的对外接口。
// 约定：所有声音都由代码实时合成，不用任何音频文件；萌、治愈、有点魔性。

/// 声线：每个物种一种
struct Voice {
    /// 基础音高（Hz）
    var pitch: Double
    /// 音色：0 圆润（接近正弦）… 1 明亮（方波 / 8bit 味）
    var brightness: Double
    /// 颤音、滑音的程度 0…1
    var wobble: Double
    /// 说话快慢：1 正常，越大越快
    var tempo: Double

    static let neutral = Voice(pitch: 520, brightness: 0.4, wobble: 0.3, tempo: 1)
}

/// 预设音效
enum SoundCue: String, CaseIterable {
    case poke        // 被戳了一下
    case petted      // 被摸，舒服
    case jump
    case land        // 普通落地
    case heavyLand   // 摔得很重
    case happy
    case surprised
    case dizzy
    case grumpy      // 起床气
    case yawn
    case snore       // 一次呼噜（睡觉时反复调用）
    case bubbleGrow  // 鼻涕泡变大（循环调用，音高由调用方用 intensity 表示大小）
    case bubblePop
    case eat         // 啊呜
    case drink       // 咕嘟
    case splash      // 洗澡、甩水
    case punch       // 打架出拳
    case hurt        // 被打中
    case laugh
    case angry
    case sad
    case confused    // 不解
    case scared
    case wave        // 打招呼
    case found       // 捉迷藏找到了
    case sulk        // 哼
    case zap         // 《创造亚当》指尖放电：滋啦、滋啦～叮
    case guitar      // 弹电吉他：每段开头一小句扫弦（锵锵锵～锵——），intensity 决定是哪一段
}

/// 音效引擎（单例）。线程：只在主线程调用。
final class SoundEngine {
    static let shared = SoundEngine()

    /// 总开关
    var enabled = UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "soundEnabled") }
    }
    /// 锁屏、屏幕睡眠时一律不出声（不改用户设置）。
    /// 每次出声前现查：通知可能漏掉（比如锁着屏时才启动），所以再直接问一次系统锁没锁。
    var suppressed: Bool { SystemEvents.shared.unseen || SystemEvents.screenLocked }
    /// 刚锁屏、屏幕刚睡：正在响的声音立刻停掉
    func silenceNow() { if outputCreated { output.stopAll() } }
    private var outputCreated = false
    /// 总音量 0…1
    /// 默认"很小声"；用户选过的档位会记住
    var volume: Float = {
        let saved = UserDefaults.standard.object(forKey: "soundVolume") as? Float
        // 旧版的"很小声"（0.04）还是太大，自动换成新的"很小声"
        if let v = saved, abs(v - 0.04) > 0.001 { return v }
        return 0.015
    }() {
        didSet { UserDefaults.standard.set(volume, forKey: "soundVolume") }
    }

    /// 播放一个音效。
    /// - pan: -1 左 … 1 右（按宠物在屏幕上的水平位置）
    /// - intensity: 0…1，部分音效会用它调音高或长度（比如鼻涕泡越大音越高）
    func play(_ cue: SoundCue, voice: Voice, pan: Float = 0, intensity: Double = 0.5) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.play(cue, voice: voice, pan: pan, intensity: intensity) }
            return
        }
        guard enabled, !suppressed, !SystemEvents.shared.inMeeting, volume > 0 else { return }
        let q = Self.quantize(intensity)
        let key = "\(cue.rawValue)|\(Self.voiceKey(voice))|\(q)"
        let samples: [Float]
        if let cached = cueCache.get(key) {
            samples = cached
        } else {
            samples = Self.renderCue(cue, voice: voice, intensity: intensity)
            cueCache.put(key, samples)
        }
        output.play(samples, gain: min(volume, 1), pan: pan)
    }

    /// 把一句话的字节"念"出来：同样的字节永远念成同样的声音，不同的话听起来不一样。
    /// - mood: -3…3，影响语调（开心上扬、生气急促、难过下沉）
    /// - returns: 这句话念完要多久（秒），行为层用它决定气泡显示多久
    @discardableResult
    func speak(_ bytes: [UInt8], voice: Voice, mood: Int, pan: Float = 0) -> Double {
        // 先排音节：时长只取决于字节、声线和情绪，跟有没有声卡、开没开声音无关
        let plan = Speech.plan(bytes: bytes, voice: voice, mood: mood)
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.speak(bytes, voice: voice, mood: mood, pan: pan) }
            return plan.duration
        }
        guard enabled, !suppressed, !SystemEvents.shared.inMeeting, volume > 0 else { return plan.duration }
        let key = "\(bytes.map { String($0, radix: 16) }.joined(separator: "."))|\(Self.voiceKey(voice))|\(mood)"
        let samples: [Float]
        if let cached = speechCache.get(key) {
            samples = cached
        } else {
            samples = Self.render(plan: plan, voice: voice, bytes: bytes)
            speechCache.put(key, samples)
        }
        output.play(samples, gain: min(volume, 1), pan: pan)
        return plan.duration
    }

    // MARK: - 内部实现
    // 结构：CueLibrary / Speech 写"乐谱" → Synth 渲染成单声道缓冲（带缓存）→ AudioOutput 播放。
    // 导出 WAV 走同一套渲染（renderCue / renderSpeech），不碰音频设备。

    /// 播放用的输出，第一次出声时才创建
    private lazy var output: AudioOutput = { outputCreated = true; return AudioOutput() }()
    private var cueCache = BufferCache(limit: 96)
    private var speechCache = BufferCache(limit: 24)

    /// intensity 量化成 0…20 共 21 档（鼻涕泡会被循环调用，缓存不能无限长）
    static func quantize(_ x: Double) -> Int {
        Int((min(max(x.isFinite ? x : 0.5, 0), 1) * 20).rounded())
    }

    static func renderCue(_ cue: SoundCue, voice: Voice, intensity: Double) -> [Float] {
        let q = quantize(intensity)
        let score = CueLibrary.score(cue, voice: voice, intensity: Double(q) / 20)
        let seed = StableHash.fnv("\(cue.rawValue)|\(voiceKey(voice))|\(q)")
        return Synth.render(score.notes, voice: voice, timeScale: CueLibrary.timeScale(for: voice), fx: score.fx, seed: seed)
    }

    static func renderSpeech(_ bytes: [UInt8], voice: Voice, mood: Int) -> (samples: [Float], duration: Double) {
        let plan = Speech.plan(bytes: bytes, voice: voice, mood: mood)
        return (render(plan: plan, voice: voice, bytes: bytes), plan.duration)
    }

    private static func render(plan: SpeechPlan, voice: Voice, bytes: [UInt8]) -> [Float] {
        let score = Speech.score(plan, voice: voice)
        let seed = StableHash.fnv(bytes, seed: StableHash.fnv("speak|\(voiceKey(voice))"))
        // 音节时间已经按语速排好，这里不再缩放
        return Synth.render(score.notes, voice: voice, timeScale: 1, fx: score.fx, seed: seed)
    }

    private static func voiceKey(_ v: Voice) -> String {
        func r(_ x: Double) -> Int { Int((x.isFinite ? x * 100 : 0).rounded()) }
        return "\(r(v.pitch))-\(r(v.brightness))-\(r(v.wobble))-\(r(v.tempo))"
    }
}

/// 简单的有上限缓存：满了就丢掉最久没用的
private struct BufferCache {
    let limit: Int
    private var items: [String: [Float]] = [:]
    private var order: [String] = []

    init(limit: Int) { self.limit = limit }

    mutating func get(_ key: String) -> [Float]? {
        guard let v = items[key] else { return nil }
        if let i = order.firstIndex(of: key) { order.remove(at: i) }
        order.append(key)
        return v
    }

    mutating func put(_ key: String, _ value: [Float]) {
        if items[key] == nil { order.append(key) }
        items[key] = value
        while order.count > limit {
            items.removeValue(forKey: order.removeFirst())
        }
    }
}
