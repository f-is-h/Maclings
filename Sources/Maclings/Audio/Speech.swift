import Foundation

// 宠物语：把一句话的字节念成一串音节。
// - 每个字节拆成两个半字节，各念一个音节（字节多于 8 个时每个字节一个音节，最多 40 个）。
// - 音高取自五声音阶（怎么跳都好听），由半字节决定；元音、辅音、长短、小花样由
//   "字节 + 位置 + 前一个音节"的哈希决定。所以同样的字节永远念成同样的声音。
// - mood 决定整体语调：开心上扬轻快；难过下沉、慢；生气急促、偏方波、更响。

/// 说话时的情绪风格
enum SpeechStyle: Equatable {
    case neutral
    case happy(Int)    // 1…3
    case sad(Int)      // 1…3
    case angry(Int)    // 1…3
}

/// 一个音节的排布（不含音色细节），先排好再决定要不要合成，时长就不依赖音频设备
struct Syllable {
    var start: Double      // 实际时间（秒）
    var dur: Double
    var semi: Double       // 相对声线基础音高
    var glide: Double      // 音节内滑音（半音）
    var vowel: Int         // 0 a, 1 i, 2 u, 3 e, 4 o
    var onset: Int         // 0 无, 1 爆破, 2 鼻音, 3 流音（从下往上）, 4 气音, 5 滑下来
    var chirp: Bool        // 叽叽：一个音节念成两个小音
}

struct SpeechPlan {
    var syllables: [Syllable]
    var style: SpeechStyle
    /// 语气强度 0…3（轻声 … 大喊）
    var loudness: Int
    /// 嘴巴念完的时间（不含回声尾巴），行为层用它决定气泡显示多久
    var duration: Double
}

enum Speech {
    /// 五声音阶（半音），覆盖一个半八度，围绕基础音高
    private static let scale: [Double] = [-5, -3, 0, 2, 4, 7, 9, 12, 14]
    /// 元音对应的共振（截止频率相对音高的倍数、Q），越大越"亮"像 i，越小越"闷"像 u
    private static let vowelColor: [(open: Double, q: Double)] = [
        (6.0, 2.2),   // a
        (9.0, 3.0),   // i
        (2.0, 2.0),   // u
        (7.0, 2.8),   // e
        (3.2, 2.4),   // o
    ]
    /// 辅音分布：无辅音多一点
    private static let onsetTable: [Int] = [0, 0, 1, 1, 2, 3, 4, 5, 2, 0]

    static let maxSyllables = 40

    // MARK: - 风格

    /// 只靠 mood 就能决定基础风格；如果字节能被 Language 解出来，再看内容判断是"生气"还是"难过"
    static func style(bytes: [UInt8], mood: Int) -> (SpeechStyle, Int) {
        let m = min(max(mood, -3), 3)
        let u = Language.decode(bytes)
        let loud = min(max(u?.intensity ?? 1, 0), 3)
        if m > 0 { return (.happy(m), loud) }
        if m == 0 { return (.neutral, loud) }
        // 负面情绪：骂人、放狠话、挑衅、抱怨或者大声说 → 生气；否则 → 难过
        var angry = false
        if let u {
            switch u.act {
            case .insult, .threaten, .taunt, .refuse: angry = true
            default: angry = u.intensity >= 2
            }
        }
        return (angry ? .angry(-m) : .sad(-m), loud)
    }

    // MARK: - 排布

    static func plan(bytes: [UInt8], voice: Voice, mood: Int) -> SpeechPlan {
        let (style, loud) = style(bytes: bytes, mood: mood)

        // 字节 → 原始音节值（每个 0…15 或 0…255）
        var values: [(v: Int, byte: UInt8)] = []
        if bytes.count <= 8 {
            for b in bytes {
                values.append((Int(b >> 4), b))
                values.append((Int(b & 0x0F), b))
            }
        } else {
            for b in bytes.prefix(maxSyllables) { values.append((Int(b), b)) }
        }
        if values.isEmpty {
            // 空话也"嗯"一声，保证有时长
            values = [(0, 0)]
        }

        // 语速：声线 × 情绪
        var tempo = max(voice.tempo, 0.3)
        var gapScale = 1.0
        var durScale = 1.0
        switch style {
        case .neutral: break
        case .happy(let m): tempo *= 1 + 0.06 * Double(m)
        case .sad(let m): tempo *= 1 - 0.1 * Double(m); durScale = 1 + 0.08 * Double(m)
        case .angry(let m): tempo *= 1 + 0.1 * Double(m); gapScale = 0.4; durScale = 0.85
        }
        if loud == 0 { tempo *= 0.92 }
        let k = 1 / tempo

        var out: [Syllable] = []
        var t = 0.0
        var prevV = 0
        var prevSemi = 0.0
        // 滚动混合：把前面所有音节都揉进来。Language 的字节大多是小数值（高半字节常为 0），
        // 直接拿半字节当音高会念成一个调；混合后仍然确定，而且前面一处不同，后面的旋律全跟着变
        var roll: UInt32 = 0xB17E
        let count = values.count
        for (i, item) in values.enumerated() {
            roll = StableHash.mix32(roll &+ UInt32(item.v) &* 0x9E37 &+ UInt32(i) &* 131)
            let h = StableHash.mix32(roll ^ UInt32(item.byte) ^ UInt32(prevV << 20))
            let last = i == count - 1

            // 音高：五声音阶上的位置；跳得太远就往回折一个八度，听起来像旋律
            var semi = scale[Int(roll >> 7) % scale.count]
            if semi - prevSemi > 9, semi - 12 >= scale[0] { semi -= 12 }
            if prevSemi - semi > 9, semi + 12 <= scale[scale.count - 1] { semi += 12 }
            if i == 0 { semi = min(semi, 7) }

            let vowel = Int((h >> 3) % 5)
            let onset = onsetTable[Int((h >> 7) % 10)]
            let long = (h >> 11) & 3 == 0
            let legato = (h >> 13) % 4 == 0 && i > 0
            let chirp = (h >> 15) % 7 == 0 && !last
            let hop = (h >> 18) % 5 == 0

            var dur = (long ? 0.13 : 0.08) * durScale
            var glide = hop ? 4.0 : 0.0
            var gap = legato ? 0.0 : 0.025 * gapScale

            // 情绪对每个音节的影响
            let pos = count > 1 ? Double(i) / Double(count - 1) : 0
            switch style {
            case .neutral: break
            case .happy(let m):
                semi += 0.8 * Double(m) + 1.0 * Double(m) * pos
                glide += 0.7 * Double(m)
            case .sad(let m):
                semi += -0.9 * Double(m) - 1.4 * Double(m) * pos
                glide -= 0.8 * Double(m)
            case .angry(let m):
                semi += -1 + ((i & 1) == 0 ? 0.0 : 1.5)
                glide -= 0.6 * Double(m)
                dur *= 0.9
                gap *= 0.8
            }

            // 尾音：开心往上挑，难过往下掉，平常一半概率像问句一样上挑
            if last {
                dur *= 1.5
                switch style {
                case .happy: glide += 5
                case .sad: glide -= 5
                case .angry: glide -= 2; dur *= 0.8
                case .neutral: glide += (h & 1) == 0 ? 3 : -2
                }
            }

            let realDur = dur * k
            out.append(Syllable(start: t, dur: realDur, semi: semi, glide: glide,
                                vowel: vowel, onset: onset, chirp: chirp))
            t += realDur + gap * k
            prevV = item.v
            prevSemi = semi
        }
        let duration = (out.last.map { $0.start + $0.dur } ?? 0.2)
        return SpeechPlan(syllables: out, style: style, loudness: loud, duration: duration)
    }

    // MARK: - 合成

    static func score(_ plan: SpeechPlan, voice: Voice) -> CueScore {
        let f = voice.pitch
        func st(_ s: Double) -> Double { f * exp2(s / 12) }
        var fx = CueLibrary.baseFX(for: voice)
        var brightShift = 0.15          // 说话时比音效稍亮一点，元音才听得出
        var trem = 0.0
        var vib = 22.0
        var noiseBreath = 0.0
        switch plan.style {
        case .neutral: break
        case .happy(let m): vib += 6 * Double(m)
        case .sad(let m): brightShift -= 0.1 * Double(m); vib += 18 * Double(m)
        case .angry(let m): brightShift += 0.15 * Double(m); trem = 0.12 * Double(m); vib = 8
        }
        if plan.loudness == 0 { noiseBreath = 0.12; brightShift -= 0.1 }   // 轻声：带气声

        var notes: [Note] = []
        for s in plan.syllables {
            let p0 = st(s.semi)
            var startSemi = s.semi
            switch s.onset {
            case 3: startSemi -= 3        // 流音：从下面滑上来
            case 5: startSemi += 2.5      // 从上面滑下来
            default: break
            }
            let color = vowelColor[s.vowel]
            let pieces = s.chirp ? 2 : 1
            let pieceDur = s.dur / Double(pieces)
            for p in 0..<pieces {
                let t0 = s.start + Double(p) * pieceDur
                let from = p == 0 ? st(startSemi) : p0
                let to = st(s.semi + s.glide * (p == pieces - 1 ? 1 : 0.4))
                var n = Note(t0, pieceDur * (s.chirp ? 0.9 : 1), from, to)
                n.glideShape = s.onset == 3 || s.onset == 5 ? 0.35 : 1.3
                n.attack = s.onset == 1 ? 0.004 : 0.012
                n.decay = 0.04; n.sustain = 0.85
                n.release = min(0.05, pieceDur * 0.4)
                n.brightOffset = brightShift
                n.vibCents = vib; n.vibRate = 6.5; n.vibDelay = 0.04
                n.tremRate = 30; n.tremDepth = trem
                // 元音：滤波器的开口；鼻音开头从闭嘴慢慢打开
                let open = p0 * color.open * (0.6 + voice.brightness)
                n.cut0 = s.onset == 2 ? p0 * 1.1 : open * 0.7
                n.cut1 = open
                n.reso = color.q
                n.amp = s.chirp ? 0.85 : 1
                notes.append(n)
            }
            // 爆破 / 气音辅音：一小段噪声
            if s.onset == 1 || s.onset == 4 {
                var c = Note(s.start, s.onset == 1 ? 0.014 : 0.035, f)
                c.noise = 1
                c.noiseBand = s.onset == 4
                c.noiseCut0 = s.onset == 1 ? 4000 : 6000
                c.noiseCut1 = s.onset == 1 ? 1500 : 4000
                c.attack = 0.001; c.release = s.onset == 1 ? 0.01 : 0.025
                c.amp = s.onset == 1 ? 0.3 : 0.18
                notes.append(c)
            }
            if noiseBreath > 0 {
                var b = Note(s.start, s.dur, f)
                b.noise = 1; b.noiseCut0 = 2200; b.noiseCut1 = 1200
                b.attack = 0.02; b.release = 0.04; b.amp = noiseBreath
                notes.append(b)
            }
        }

        switch plan.style {
        case .angry: fx.peak = 0.88; fx.echoMix *= 0.5
        case .sad: fx.peak = 0.62
        default: fx.peak = 0.72
        }
        fx.peak = min(fx.peak + 0.04 * Double(plan.loudness - 1), 0.9)
        return CueScore(notes: notes, fx: fx)
    }
}
