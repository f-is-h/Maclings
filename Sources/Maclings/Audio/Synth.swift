import Foundation

// 确定性采样合成器：把一串 Note 渲染成单声道 PCM 浮点缓冲。
// 同样的输入永远得到同样的输出（噪声用自带的种子随机数，不用系统随机）。
// 在线播放和导出 WAV 用的是同一套缓冲。

enum SynthConst {
    static let sampleRate: Double = 44_100
}

/// 一个音符（或一段噪声）。时间都是"名义时间"，渲染时会按声线的语速统一缩放。
struct Note {
    /// 开始时间、时长（秒，含释放段）
    var start: Double
    var dur: Double
    /// 起止音高（Hz），按指数曲线滑过去
    var f0: Double
    var f1: Double
    /// 滑音曲线指数：<1 先快后慢，>1 先慢后快
    var glideShape: Double = 1
    var amp: Double = 1

    // ADSR（秒 / 电平）
    var attack: Double = 0.01
    var decay: Double = 0.06
    var sustain: Double = 0.8
    var release: Double = 0.06

    /// 在声线亮度上加减（-1…1）
    var brightOffset: Double = 0
    /// 强制使用的亮度（nil = 用声线的）
    var brightOverride: Double? = nil

    /// 颤音：速率 Hz、深度（音分，会再乘声线的 wobble 系数）
    var vibRate: Double = 6
    var vibCents: Double = 0
    /// 颤音淡入时间
    var vibDelay: Double = 0.05

    /// 振幅颤动（呼噜、发抖、低吼）
    var tremRate: Double = 0
    var tremDepth: Double = 0

    /// 音色滤波截止频率（Hz），0 = 按音高和亮度自动
    var cut0: Double = 0
    var cut1: Double = 0
    /// 共振（Q），大一点有元音感
    var reso: Double = 0.75

    /// 噪声占比 0…1（1 = 纯噪声，用于咔哒、水声、气声）
    var noise: Double = 0
    var noiseCut0: Double = 3000
    var noiseCut1: Double = 3000
    /// true 用带通（更像水声、嘶声），false 用低通（更像闷响、气息）
    var noiseBand: Bool = false

    /// 滑音是否按半音阶梯跳（8bit 味）。nil = 亮度高的声线自动开
    var stepped: Bool? = nil

    init(_ start: Double, _ dur: Double, _ f0: Double, _ f1: Double? = nil) {
        self.start = start
        self.dur = dur
        self.f0 = f0
        self.f1 = f1 ?? f0
    }
}

/// 后期效果参数
struct SynthFX {
    /// 回声延迟（秒）、反馈、湿声比例
    var echoDelay: Double = 0.12
    var echoFeedback: Double = 0.2
    var echoMix: Double = 0.22
    /// 回声里的低通（让回声更暖、更远）0…1，越大越闷
    var echoDamp: Double = 0.4
    /// 最大尾巴长度（秒）
    var tail: Double = 0.22
    /// 归一化后的峰值
    var peak: Double = 0.8
}

/// 种子随机数（xorshift64*），确定性
struct SynthRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        return state &* 0x2545_F491_4F6C_DD1D
    }
    /// -1…1
    mutating func bipolar() -> Double { Double(next() >> 11) / Double(1 << 53) * 2 - 1 }
    /// 0…1
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

/// FNV-1a，跨进程稳定（不用 Hasher，它每次启动加的盐不一样）
enum StableHash {
    static func fnv(_ bytes: [UInt8], seed: UInt64 = 0xCBF2_9CE4_8422_2325) -> UInt64 {
        var h = seed
        for b in bytes {
            h ^= UInt64(b)
            h = h &* 0x100_0000_01B3
        }
        return h
    }
    static func fnv(_ s: String, seed: UInt64 = 0xCBF2_9CE4_8422_2325) -> UInt64 {
        fnv(Array(s.utf8), seed: seed)
    }
    /// 小整数混合（音节用）
    static func mix32(_ x: UInt32) -> UInt32 {
        var v = x
        v ^= v >> 16; v = v &* 0x7FEB_352D
        v ^= v >> 15; v = v &* 0x846C_A68B
        v ^= v >> 16
        return v
    }
}

/// 零延迟状态变量滤波器（Cytomic / TPT 结构），任何截止频率下都稳定
struct SVF {
    private var ic1: Double = 0
    private var ic2: Double = 0
    private var g: Double = 0
    private var k: Double = 1
    private var a1: Double = 0, a2: Double = 0, a3: Double = 0
    private var lastCut: Double = -1
    private var lastQ: Double = -1

    mutating func set(cutoff: Double, q: Double) {
        // 截止频率变化很小时不用重算 tan
        if abs(cutoff - lastCut) < 0.5 && q == lastQ { return }
        lastCut = cutoff; lastQ = q
        let fc = min(max(cutoff, 20), SynthConst.sampleRate * 0.45)
        g = tan(Double.pi * fc / SynthConst.sampleRate)
        k = 1 / max(q, 0.3)
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    /// 返回 (低通, 带通)
    mutating func process(_ x: Double) -> (low: Double, band: Double) {
        let v3 = x - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return (v2, v1)
    }
}

enum Synth {
    /// 把一组音符按声线渲染成单声道缓冲（已加回声、去尾、归一化）。
    /// - timeScale: 名义时间 × timeScale = 实际时间（语速）
    static func render(_ notes: [Note], voice: Voice, timeScale: Double, fx: SynthFX, seed: UInt64) -> [Float] {
        let sr = SynthConst.sampleRate
        var end = 0.0
        for n in notes { end = max(end, (n.start + n.dur) * timeScale) }
        let dryCount = Int(end * sr) + 1
        let total = dryCount + Int(fx.tail * sr)
        var buf = [Double](repeating: 0, count: total)
        var rng = SynthRandom(seed: seed)

        buf.withUnsafeMutableBufferPointer { out in
            for n in notes {
                renderNote(n, voice: voice, timeScale: timeScale, into: out, rng: &rng)
            }
        }

        applyEcho(&buf, fx: fx)
        return finish(buf, dryCount: dryCount, peak: fx.peak)
    }

    // MARK: - 单个音符

    private static func renderNote(_ n: Note, voice: Voice, timeScale k: Double,
                                   into out: UnsafeMutableBufferPointer<Double>, rng: inout SynthRandom) {
        let sr = SynthConst.sampleRate
        let start = Int(n.start * k * sr)
        let dur = max(n.dur * k, 0.004)
        let count = Int(dur * sr)
        guard count > 0, start < out.count else { return }

        let attack = max(n.attack * k, 0.003)
        let release = max(min(n.release * k, dur - attack), 0.003)
        let decay = n.decay * k
        let b = min(max(n.brightOverride ?? (voice.brightness + n.brightOffset), 0), 1)
        let bMix = b * b * (3 - 2 * b)                 // smoothstep，让两头更"纯"
        let stepped = n.stepped ?? (b > 0.55)
        let wobbleScale = 0.3 + 1.6 * voice.wobble
        let vibCents = n.vibCents * wobbleScale
        let duty = 0.5 - 0.25 * max(0, b - 0.5) * 2    // 越亮占空比越窄，越"叽"
        let ratio = n.f1 / max(n.f0, 1)
        let logRatio = log2(max(ratio, 1e-6))
        let noiseAmt = min(max(n.noise, 0), 1)
        let toneAmt = 1 - noiseAmt

        var phase = 0.0
        var toneFilter = SVF()
        var noiseFilter = SVF()
        let invSr = 1 / sr
        let twoPi = 2 * Double.pi

        for i in 0..<count {
            let idx = start + i
            if idx >= out.count { break }
            let t = Double(i) * invSr
            let u = t / dur

            // —— 包络 ——
            var env: Double
            if t < attack {
                let x = t / attack
                env = x * x * (3 - 2 * x)
            } else if t < attack + decay {
                env = 1 - (1 - n.sustain) * ((t - attack) / max(decay, 1e-6))
            } else {
                env = n.sustain
            }
            let relStart = dur - release
            if t > relStart {
                let x = (t - relStart) / release
                env *= (1 - x) * (1 - x)
            }
            if n.tremDepth > 0 {
                env *= 1 - n.tremDepth * (0.5 + 0.5 * sin(twoPi * n.tremRate * t))
            }
            env *= n.amp

            var sample = 0.0

            // —— 音调部分 ——
            if toneAmt > 0 {
                let totalSemis = 12 * logRatio
                var semis = totalSemis * pow(u, n.glideShape)
                // 阶梯滑音：按"离目标还差几个半音"取整，保证最后精确落在 f1 上
                if stepped { semis = totalSemis - (totalSemis - semis).rounded() }
                if vibCents > 0 {
                    let fade = min(t / max(n.vibDelay * k, 0.001), 1)
                    semis += vibCents / 100 * fade * sin(twoPi * n.vibRate * t)
                }
                let freq = n.f0 * exp2(semis / 12)
                let dt = freq * invSr
                phase += dt
                if phase >= 1 { phase -= floor(phase) }

                // 圆润部分：正弦为主，掺一点三角波让声音不那么"空"
                let sine = sin(twoPi * phase)
                let tri = 1 - 4 * abs(phase - 0.5)
                var osc = sine * 0.85 + tri * 0.15
                if bMix > 0.01 {
                    // 明亮部分：带 polyBLEP 抗混叠的脉冲波（8bit 味）
                    var pulse = phase < duty ? 1.0 : -1.0
                    pulse += polyBlep(phase, dt)
                    var p2 = phase - duty
                    if p2 < 0 { p2 += 1 }
                    pulse -= polyBlep(p2, dt)
                    osc = osc * (1 - bMix) + pulse * 0.6 * bMix
                }

                let cutoff: Double
                if n.cut0 > 0 {
                    cutoff = n.cut0 + (n.cut1 - n.cut0) * u
                } else {
                    cutoff = min(freq * (1.5 + 12 * b), 9000)
                }
                toneFilter.set(cutoff: cutoff, q: n.reso)
                sample += toneFilter.process(osc).low * toneAmt
            }

            // —— 噪声部分 ——
            if noiseAmt > 0 {
                let white = rng.bipolar()
                let nc = n.noiseCut0 * pow(n.noiseCut1 / max(n.noiseCut0, 1), u)
                noiseFilter.set(cutoff: nc, q: n.noiseBand ? 2.2 : 0.7)
                let f = noiseFilter.process(white)
                sample += (n.noiseBand ? f.band * 1.6 : f.low) * noiseAmt
            }

            out[idx] += sample * env
        }
    }

    @inline(__always)
    private static func polyBlep(_ t: Double, _ dt: Double) -> Double {
        if t < dt {
            let x = t / dt
            return x + x - x * x - 1
        } else if t > 1 - dt {
            let x = (t - 1) / dt
            return x * x + x + x + 1
        }
        return 0
    }

    // MARK: - 后期

    /// 带阻尼的反馈回声 + 一个很近的早期反射，营造一点小房间的空气感
    private static func applyEcho(_ buf: inout [Double], fx: SynthFX) {
        guard fx.echoMix > 0 else { return }
        let sr = SynthConst.sampleRate
        let d = max(Int(fx.echoDelay * sr), 1)
        let early = max(Int(0.023 * sr), 1)
        var line = [Double](repeating: 0, count: buf.count)
        var lp = 0.0
        buf.withUnsafeMutableBufferPointer { b in
            line.withUnsafeMutableBufferPointer { l in
                for i in 0..<b.count {
                    let fromLine = i >= d ? l[i - d] : 0
                    lp += (fromLine - lp) * (1 - fx.echoDamp)
                    l[i] = b[i] + lp * fx.echoFeedback
                }
                for i in 0..<b.count {
                    let wetEcho = i >= d ? l[i - d] : 0
                    let wetEarly = i >= early ? b[i - early] * 0.18 : 0
                    b[i] = b[i] + (wetEcho + wetEarly) * fx.echoMix
                }
            }
        }
    }

    /// 裁掉尾巴的静音、两端淡入淡出、归一化到目标峰值
    private static func finish(_ buf: [Double], dryCount: Int, peak: Double) -> [Float] {
        var maxAbs = 0.0
        for v in buf { maxAbs = max(maxAbs, abs(v)) }
        guard maxAbs > 1e-9 else { return [Float](repeating: 0, count: max(dryCount, 1)) }

        // 尾巴里低于 -54 dB 的部分裁掉，但干声部分全保留
        let threshold = maxAbs * 0.004
        var last = buf.count - 1
        while last > dryCount && abs(buf[last]) < threshold { last -= 1 }
        let count = last + 1

        let gain = peak / maxAbs
        var out = [Float](repeating: 0, count: count)
        let fadeIn = min(64, count / 4)
        let fadeOut = min(Int(0.03 * SynthConst.sampleRate), count / 3)
        for i in 0..<count {
            var g = gain
            if i < fadeIn { g *= Double(i) / Double(fadeIn) }
            let fromEnd = count - 1 - i
            if fromEnd < fadeOut { g *= Double(fromEnd) / Double(fadeOut) }
            out[i] = Float(buf[i] * g)
        }
        return out
    }
}
