import Foundation

// 每个 SoundCue 的"乐谱"。音高都写成相对声线基础音高的半音数，
// 所以同一个音效换一只宠物就自动换了嗓子；亮度、颤音、语速也由声线决定。

/// 一个音效的乐谱：音符 + 后期 + 播放增益
struct CueScore {
    var notes: [Note]
    var fx: SynthFX
}

enum CueLibrary {
    /// 声线对应的后期：Claude 回声更长更暖，Codex 短促的"slapback"更像游戏机
    static func baseFX(for voice: Voice) -> SynthFX {
        var fx = SynthFX()
        let b = voice.brightness
        fx.echoDelay = 0.14 - 0.06 * b        // Claude ≈ 0.125s，Codex ≈ 0.095s
        fx.echoFeedback = 0.24 - 0.1 * b
        fx.echoMix = 0.26 - 0.1 * b
        fx.echoDamp = 0.55 - 0.4 * b
        fx.tail = 0.16
        fx.peak = 0.8
        return fx
    }

    /// 名义时间 → 实际时间的缩放。音效对语速只做温和的跟随，不然 Claude 的音效会拖沓
    static func timeScale(for voice: Voice) -> Double {
        pow(max(voice.tempo, 0.2), -0.6)
    }

    static func score(_ cue: SoundCue, voice: Voice, intensity: Double) -> CueScore {
        let f = voice.pitch
        func st(_ s: Double) -> Double { f * exp2(s / 12) }
        var fx = baseFX(for: voice)
        var n: [Note] = []

        switch cue {

        case .poke:
            // "噗叽！"：一个短低音被戳得往上一弹
            var a = Note(0, 0.05, st(-5), st(-2))
            a.attack = 0.004; a.release = 0.02; a.amp = 0.7
            var b = Note(0.045, 0.11, st(4), st(11))
            b.glideShape = 0.5; b.attack = 0.004; b.decay = 0.04; b.sustain = 0.6; b.release = 0.05
            var click = Note(0, 0.015, f)
            click.noise = 1; click.noiseCut0 = 5000; click.noiseCut1 = 2500; click.amp = 0.35
            click.attack = 0.001; click.release = 0.01
            n = [a, b, click]

        case .petted:
            // 舒服的"咕噜噜～嗯～"：低低的呼噜（振幅颤动）再接一个满足的上扬哼声
            var purr = Note(0, 0.36, st(-12), st(-11))
            purr.tremRate = 24; purr.tremDepth = 0.55; purr.attack = 0.06; purr.release = 0.12
            purr.brightOverride = min(voice.brightness, 0.35); purr.amp = 0.75
            var hum = Note(0.26, 0.4, st(0), st(4))
            hum.glideShape = 1.6; hum.attack = 0.06; hum.release = 0.18; hum.sustain = 0.9
            hum.vibCents = 30; hum.vibRate = 5; hum.vibDelay = 0.15
            hum.brightOffset = -0.15
            hum.cut0 = st(0) * 2; hum.cut1 = st(4) * 4
            n = [purr, hum]
            fx.peak = 0.6

        case .jump:
            // "啵咿～"：弹簧一样往上滑
            var a = Note(0, 0.22, st(-5), st(12))
            a.glideShape = 0.6; a.attack = 0.005; a.decay = 0.08; a.sustain = 0.7; a.release = 0.08
            a.vibCents = 25; a.vibRate = 14; a.vibDelay = 0.06
            n = [a]

        case .land:
            // 软软的"噗"：一个低音轻落加一点气声
            var a = Note(0, 0.11, st(-10), st(-16))
            a.glideShape = 0.5; a.attack = 0.003; a.decay = 0.04; a.sustain = 0.5; a.release = 0.05
            a.brightOffset = -0.2
            var puff = Note(0, 0.08, f)
            puff.noise = 1; puff.noiseCut0 = 1200; puff.noiseCut1 = 300; puff.amp = 0.5
            puff.attack = 0.002; puff.release = 0.05
            n = [a, puff]
            fx.peak = 0.65

        case .heavyLand:
            // 很重的"咚！"+ 闷哼"呜呃"，有点疼但很卡通
            var thud = Note(0, 0.3, st(-19), st(-31))
            thud.glideShape = 0.4; thud.attack = 0.002; thud.decay = 0.1; thud.sustain = 0.4; thud.release = 0.14
            thud.brightOverride = 0.15
            var dust = Note(0, 0.22, f)
            dust.noise = 1; dust.noiseCut0 = 1800; dust.noiseCut1 = 150; dust.amp = 0.8
            dust.attack = 0.002; dust.decay = 0.05; dust.sustain = 0.4; dust.release = 0.12
            var oof = Note(0.2, 0.28, st(-1), st(-8))
            oof.glideShape = 1.4; oof.attack = 0.02; oof.release = 0.12; oof.amp = 0.6
            oof.vibCents = 40; oof.vibRate = 7
            oof.cut0 = st(-1) * 3; oof.cut1 = st(-8) * 1.5
            n = [thud, dust, oof]
            fx.peak = 0.85

        case .happy:
            // 五声音阶小琶音"哆咪嗦哆～"，最后一个音带颤音
            let steps: [Double] = [0, 4, 7, 12]
            for (i, s) in steps.enumerated() {
                let last = i == steps.count - 1
                var a = Note(Double(i) * 0.075, last ? 0.26 : 0.08, st(s - 0.6), st(s))
                a.glideShape = 0.4; a.attack = 0.005; a.decay = 0.03; a.sustain = 0.75
                a.release = last ? 0.14 : 0.03
                if last { a.vibCents = 35; a.vibRate = 7; a.vibDelay = 0.04 }
                n.append(a)
            }

        case .surprised:
            // "哇！"：急速上冲再停住，带一点颤
            var a = Note(0, 0.32, st(-2), st(14))
            a.glideShape = 0.25; a.attack = 0.005; a.decay = 0.08; a.sustain = 0.8; a.release = 0.12
            a.vibCents = 30; a.vibRate = 9; a.vibDelay = 0.1
            a.cut0 = st(0) * 2; a.cut1 = st(14) * 5; a.reso = 1.4
            n = [a]

        case .dizzy:
            // 晕乎乎：慢而深的颤音，音高绕着圈往下掉
            var a = Note(0, 0.66, st(6), st(-6))
            a.glideShape = 1.3; a.attack = 0.04; a.release = 0.2; a.sustain = 0.85
            a.vibCents = 160; a.vibRate = 4.5; a.vibDelay = 0.02
            a.tremRate = 4.5; a.tremDepth = 0.25
            var b = Note(0.05, 0.6, st(9), st(-3))
            b.amp = 0.35; b.attack = 0.06; b.release = 0.2
            b.vibCents = 160; b.vibRate = 3.7; b.vibDelay = 0.02
            n = [a, b]

        case .grumpy:
            // 起床气的"嗯——"：低沉、有点粗糙的哼
            var a = Note(0, 0.5, st(-7), st(-10))
            a.attack = 0.04; a.release = 0.15; a.sustain = 0.85
            a.brightOffset = 0.25; a.tremRate = 28; a.tremDepth = 0.3
            a.cut0 = st(-7) * 2.5; a.cut1 = st(-10) * 2; a.reso = 1.6
            n = [a]
            fx.peak = 0.7

        case .yawn:
            // "啊～哈～呜"：先张嘴上扬，再长长地往下打个哈欠，最后合嘴
            var a = Note(0, 0.32, st(-3), st(5))
            a.glideShape = 0.8; a.attack = 0.08; a.sustain = 0.9; a.release = 0.04
            a.cut0 = st(-3) * 1.5; a.cut1 = st(5) * 5; a.reso = 1.6
            a.brightOffset = 0.1
            var b = Note(0.3, 0.55, st(5), st(-8))
            b.glideShape = 1.5; b.attack = 0.03; b.sustain = 0.85; b.release = 0.22
            b.cut0 = st(5) * 5; b.cut1 = st(-8) * 1.2; b.reso = 1.6
            b.vibCents = 25; b.vibRate = 5; b.vibDelay = 0.2
            b.brightOffset = 0.1
            var breath = Note(0, 0.8, f)
            breath.noise = 1; breath.noiseCut0 = 900; breath.noiseCut1 = 600; breath.amp = 0.12
            breath.attack = 0.1; breath.release = 0.3
            n = [a, b, breath]
            fx.peak = 0.65

        case .snore:
            // 一呼一吸：吸气是带颤动的"呼噜"，呼气是一声细细的口哨"噗～"
            var inhaleNoise = Note(0, 0.5, f)
            inhaleNoise.noise = 1; inhaleNoise.noiseCut0 = 400; inhaleNoise.noiseCut1 = 1100
            inhaleNoise.attack = 0.2; inhaleNoise.release = 0.12; inhaleNoise.amp = 0.6
            inhaleNoise.tremRate = 22; inhaleNoise.tremDepth = 0.6
            var rumble = Note(0, 0.5, st(-24), st(-22))
            rumble.attack = 0.2; rumble.release = 0.12; rumble.amp = 0.55
            rumble.tremRate = 22; rumble.tremDepth = 0.7
            rumble.brightOverride = 0.3
            var whistle = Note(0.55, 0.45, st(12), st(5))
            whistle.glideShape = 0.8; whistle.attack = 0.06; whistle.release = 0.25; whistle.amp = 0.45
            whistle.brightOverride = 0; whistle.vibCents = 20; whistle.vibRate = 5
            var exhale = Note(0.53, 0.47, f)
            exhale.noise = 1; exhale.noiseCut0 = 1800; exhale.noiseCut1 = 700; exhale.noiseBand = true
            exhale.attack = 0.05; exhale.release = 0.3; exhale.amp = 0.25
            n = [inhaleNoise, rumble, whistle, exhale]
            fx.peak = 0.45
            fx.echoMix *= 0.5

        case .bubbleGrow:
            // 泡泡"噗"地胀一下：intensity 越大越高、越短、越细（越来越透明的感觉）
            let i = min(max(intensity, 0), 1)
            let base = -4 + 22 * i
            var a = Note(0, 0.2 - 0.08 * i, st(base), st(base + 3 + 2 * i))
            a.glideShape = 0.5; a.attack = 0.01; a.decay = 0.05; a.sustain = 0.6; a.release = 0.07
            a.brightOverride = max(0, voice.brightness - 0.35) * (1 - i)
            a.vibCents = 15; a.vibRate = 10
            n = [a]
            fx.peak = 0.5 - 0.1 * i

        case .bubblePop:
            // 清脆的"啵！"：极快的下滑正弦 + 高频咔哒 + 一粒亮晶晶的余音
            var pop = Note(0, 0.05, st(15), st(-10))
            pop.glideShape = 0.35; pop.attack = 0.001; pop.decay = 0.02; pop.sustain = 0.5; pop.release = 0.02
            pop.brightOverride = 0
            var click = Note(0, 0.012, f)
            click.noise = 1; click.noiseCut0 = 7000; click.noiseCut1 = 3000; click.noiseBand = true
            click.attack = 0.0005; click.release = 0.008; click.amp = 0.6
            var sparkle = Note(0.05, 0.09, st(24), st(26))
            sparkle.attack = 0.003; sparkle.release = 0.06; sparkle.amp = 0.25
            sparkle.brightOverride = 0
            n = [pop, click, sparkle]

        case .eat:
            // "啊——呜！"张嘴（滤波打开）→ 合嘴（滤波关上）→ 两下"吧唧"
            var ah = Note(0, 0.17, st(0), st(3))
            ah.attack = 0.02; ah.sustain = 0.9; ah.release = 0.03
            ah.cut0 = st(0) * 2; ah.cut1 = st(3) * 7; ah.reso = 1.8; ah.brightOffset = 0.2
            var wu = Note(0.16, 0.2, st(3), st(-5))
            wu.glideShape = 0.6; wu.attack = 0.01; wu.sustain = 0.85; wu.release = 0.08
            wu.cut0 = st(3) * 6; wu.cut1 = st(-5) * 1.1; wu.reso = 1.8; wu.brightOffset = 0.2
            n = [ah, wu]
            for k in 0..<2 {
                let t0 = 0.42 + Double(k) * 0.12
                var chomp = Note(t0, 0.05, st(-7 + Double(k) * 2), st(-10 + Double(k) * 2))
                chomp.attack = 0.002; chomp.release = 0.03; chomp.amp = 0.5
                chomp.cut0 = 900; chomp.cut1 = 400
                var click = Note(t0, 0.015, f)
                click.noise = 1; click.noiseCut0 = 3000; click.noiseCut1 = 1500
                click.attack = 0.001; click.release = 0.01; click.amp = 0.3
                n += [chomp, click]
            }
            fx.peak = 0.75

        case .drink:
            // "咕嘟、咕嘟"：低音快速上滑 + 共振滤波，像气泡从喉咙里冒上来；最后"哈～"
            for k in 0..<2 {
                let t0 = Double(k) * 0.17
                var gu = Note(t0, 0.075, st(-12), st(-4))
                gu.glideShape = 0.5; gu.attack = 0.004; gu.release = 0.03
                gu.cut0 = 300; gu.cut1 = 1600; gu.reso = 3.5; gu.brightOverride = 0.5
                var du = Note(t0 + 0.07, 0.07, st(-8), st(0))
                du.glideShape = 0.5; du.attack = 0.004; du.release = 0.03; du.amp = 0.7
                du.cut0 = 500; du.cut1 = 2200; du.reso = 3.5; du.brightOverride = 0.5
                n += [gu, du]
            }
            var ha = Note(0.38, 0.22, st(4), st(7))
            ha.attack = 0.02; ha.release = 0.15; ha.amp = 0.45; ha.brightOffset = -0.2
            var breath = Note(0.38, 0.2, f)
            breath.noise = 1; breath.noiseCut0 = 2500; breath.noiseCut1 = 1200; breath.amp = 0.2
            breath.attack = 0.02; breath.release = 0.15
            n += [ha, breath]

        case .splash:
            // 哗啦：一段向下扫的带通噪声（水花）+ 几颗随机音高的小水珠"叮"
            var wash = Note(0, 0.45, f)
            wash.noise = 1; wash.noiseBand = true; wash.noiseCut0 = 5500; wash.noiseCut1 = 1200
            wash.attack = 0.005; wash.decay = 0.1; wash.sustain = 0.45; wash.release = 0.25; wash.amp = 0.8
            n = [wash]
            var rng = SynthRandom(seed: StableHash.fnv("splash-drops"))
            for k in 0..<6 {
                let t0 = 0.03 + Double(k) * 0.07 + rng.unit() * 0.03
                let s = 10 + rng.unit() * 14
                var drop = Note(t0, 0.05, st(s), st(s + 7))
                drop.glideShape = 0.4; drop.attack = 0.002; drop.release = 0.035
                drop.amp = 0.35 - 0.03 * Double(k); drop.brightOverride = 0
                n.append(drop)
            }

        case .punch:
            // 卡通"呼——砰！"：一下挥拳风声，再一个快速下坠的低音加噪声爆点
            var whoosh = Note(0, 0.09, f)
            whoosh.noise = 1; whoosh.noiseBand = true; whoosh.noiseCut0 = 900; whoosh.noiseCut1 = 3500
            whoosh.attack = 0.05; whoosh.release = 0.03; whoosh.amp = 0.45
            var bonk = Note(0.085, 0.2, st(-5), st(-26))
            bonk.glideShape = 0.35; bonk.attack = 0.002; bonk.decay = 0.06; bonk.sustain = 0.5; bonk.release = 0.1
            bonk.brightOffset = 0.15
            var hit = Note(0.085, 0.07, f)
            hit.noise = 1; hit.noiseCut0 = 4000; hit.noiseCut1 = 400
            hit.attack = 0.001; hit.decay = 0.02; hit.sustain = 0.4; hit.release = 0.04
            n = [whoosh, bonk, hit]
            fx.peak = 0.85

        case .hurt:
            // 委屈的"呜～"：开头一点抽噎（音高轻轻一顿），然后带颤音往下滑
            var sob = Note(0, 0.06, st(6), st(4))
            sob.attack = 0.01; sob.release = 0.02; sob.amp = 0.6; sob.brightOffset = -0.1
            var wu = Note(0.07, 0.48, st(5), st(-3))
            wu.glideShape = 1.2; wu.attack = 0.03; wu.sustain = 0.85; wu.release = 0.2
            wu.vibCents = 55; wu.vibRate = 7; wu.vibDelay = 0.08
            wu.cut0 = st(5) * 3; wu.cut1 = st(-3) * 1.5; wu.reso = 1.4; wu.brightOffset = -0.1
            n = [sob, wu]
            fx.peak = 0.7

        case .laugh:
            // "嘻嘻嘻哈哈"：一串上下跳的小音，每个音都往上蹦一下，越笑越往下掉
            let seq: [Double] = [9, 5, 10, 6, 9, 4, 7]
            for (k, s) in seq.enumerated() {
                let last = k == seq.count - 1
                var a = Note(Double(k) * 0.08, last ? 0.14 : 0.065, st(s - 2), st(s + 1))
                a.glideShape = 0.5; a.attack = 0.004; a.decay = 0.02; a.sustain = 0.7
                a.release = last ? 0.08 : 0.025
                a.cut0 = st(s) * 1.5; a.cut1 = st(s) * 6; a.reso = 1.5
                a.amp = 1 - 0.05 * Double(k)
                var h = Note(Double(k) * 0.08, 0.02, f)
                h.noise = 1; h.noiseCut0 = 3000; h.noiseCut1 = 2000; h.amp = 0.12
                h.attack = 0.002; h.release = 0.015
                n += [a, h]
            }

        case .angry:
            // 急促的"叽叽叽叽！"：偏方波、低吼颤动、一个比一个高
            let seq: [Double] = [-3, 0, -2, 2, 5]
            for (k, s) in seq.enumerated() {
                let last = k == seq.count - 1
                var a = Note(Double(k) * 0.07, last ? 0.14 : 0.055, st(s + 1), st(s - 1))
                a.attack = 0.003; a.decay = 0.02; a.sustain = 0.85; a.release = last ? 0.06 : 0.015
                a.brightOverride = min(voice.brightness + 0.45, 1)
                a.tremRate = 32; a.tremDepth = 0.35
                a.stepped = true
                n.append(a)
            }
            fx.peak = 0.85
            fx.echoMix *= 0.6

        case .sad:
            // "呜……呜……"：两声往下沉，第二声更低更长
            var a = Note(0, 0.26, st(3), st(0))
            a.attack = 0.05; a.release = 0.1; a.sustain = 0.85
            a.vibCents = 40; a.vibRate = 5; a.brightOffset = -0.15
            a.cut0 = st(3) * 3; a.cut1 = st(0) * 2
            var b = Note(0.28, 0.4, st(0), st(-9))
            b.glideShape = 1.4; b.attack = 0.05; b.release = 0.22; b.sustain = 0.8
            b.vibCents = 50; b.vibRate = 4.5; b.brightOffset = -0.15
            b.cut0 = st(0) * 3; b.cut1 = st(-9) * 1.3
            n = [a, b]
            fx.peak = 0.65

        case .confused:
            // "嗯？"：闭着嘴哼（滤波很低），尾巴往上一挑
            var a = Note(0, 0.42, st(-3), st(8))
            a.glideShape = 3.2; a.attack = 0.03; a.sustain = 0.9; a.release = 0.1
            a.cut0 = st(-3) * 1.2; a.cut1 = st(8) * 3.5; a.reso = 2
            a.vibCents = 15; a.vibRate = 6
            n = [a]
            fx.peak = 0.7

        case .scared:
            // 发抖的"咿咿咿"：高音 + 快速深颤音 + 振幅抖动，往上缩
            var a = Note(0, 0.5, st(8), st(11))
            a.attack = 0.01; a.release = 0.12; a.sustain = 0.85
            a.vibCents = 90; a.vibRate = 11; a.vibDelay = 0.01
            a.tremRate = 13; a.tremDepth = 0.45
            a.cut0 = st(8) * 3; a.cut1 = st(11) * 4; a.reso = 1.5
            n = [a]
            fx.peak = 0.7

        case .wave:
            // 打招呼"嗨～呀！"：短的低音接一个带颤音的高音
            var hi = Note(0, 0.09, st(2), st(5))
            hi.attack = 0.01; hi.release = 0.03
            hi.cut0 = st(2) * 2; hi.cut1 = st(5) * 6; hi.reso = 1.4
            var ya = Note(0.1, 0.3, st(9), st(7))
            ya.glideShape = 0.6; ya.attack = 0.01; ya.release = 0.14
            ya.vibCents = 40; ya.vibRate = 6.5; ya.vibDelay = 0.06
            ya.cut0 = st(9) * 5; ya.cut1 = st(7) * 3; ya.reso = 1.4
            n = [hi, ya]

        case .found:
            // 欢快的小号角"嗒嗒嗒——哒！"：短短短长，最后一个高八度带颤音，更亮一点
            let steps: [(Double, Double, Double)] = [(0, 0.065, 0), (0.08, 0.065, 4), (0.16, 0.065, 7), (0.26, 0.38, 12)]
            for (k, (t0, d, s)) in steps.enumerated() {
                let last = k == steps.count - 1
                var a = Note(t0, d, st(s))
                a.attack = 0.004; a.decay = 0.03; a.sustain = 0.8; a.release = last ? 0.18 : 0.02
                a.brightOffset = 0.25
                a.cut0 = st(s) * 3; a.cut1 = st(s) * (last ? 8 : 4)
                if last { a.vibCents = 30; a.vibRate = 6.5; a.vibDelay = 0.1 }
                // 加一个五度和声让它更像号角
                var fifth = a
                fifth.f0 = st(s + 7); fifth.f1 = fifth.f0; fifth.amp = 0.3
                n += [a, fifth]
            }

        case .sulk:
            // 鼻子里"哼！"：先一口气（h），然后短促闭嘴往下的鼻音
            var h = Note(0, 0.05, f)
            h.noise = 1; h.noiseCut0 = 2500; h.noiseCut1 = 1500; h.amp = 0.4
            h.attack = 0.005; h.release = 0.03
            var hm = Note(0.03, 0.18, st(-2), st(-7))
            hm.glideShape = 0.7; hm.attack = 0.01; hm.decay = 0.05; hm.sustain = 0.7; hm.release = 0.07
            hm.cut0 = st(-2) * 2.2; hm.cut1 = st(-7) * 1.3; hm.reso = 2.2
            hm.brightOffset = 0.1
            n = [h, hm]
            fx.peak = 0.7

        case .zap:
            // 指尖放电"滋啦、滋啦～叮"：两小段电流嗡嗡（快速振幅颤动的方波，一段比一段高一点、尾巴往下掉），
            // 每段里撒一把极短的高频噪声当噼啪声（种子固定，每次都一样），最后一声小小的、亮晶晶的"叮"。
            // 嗡嗡声的亮度、滤波都压着，只要可爱不要刺耳；峰值和回声都比一般音效小一点
            var rng = SynthRandom(seed: StableHash.fnv("zap-crackle"))
            for k in 0..<2 {
                let t0 = Double(k) * 0.2
                var buzz = Note(t0, 0.15, st(-10 + Double(k) * 2), st(-15 + Double(k) * 2))
                buzz.glideShape = 1.6; buzz.attack = 0.004; buzz.decay = 0.03; buzz.sustain = 0.7; buzz.release = 0.05
                buzz.brightOverride = 0.8; buzz.stepped = false
                buzz.tremRate = 55; buzz.tremDepth = 0.75
                buzz.cut0 = 2600; buzz.cut1 = 1500
                n.append(buzz)
                // 噼啪声比嗡嗡声轻：归一化按最响的那一下算，噼啪太响整段就显得小声
                for _ in 0..<5 {
                    var click = Note(t0 + rng.unit() * 0.13, 0.008 + rng.unit() * 0.006, f)
                    click.noise = 1; click.noiseBand = true
                    click.noiseCut0 = 4000 + rng.unit() * 2200; click.noiseCut1 = 2600
                    click.attack = 0.0005; click.release = 0.005; click.amp = 0.22 + rng.unit() * 0.18
                    n.append(click)
                }
            }
            var ding = Note(0.4, 0.15, st(19), st(24))
            ding.glideShape = 0.5; ding.attack = 0.003; ding.release = 0.11; ding.amp = 0.45
            ding.brightOverride = 0; ding.vibCents = 20; ding.vibRate = 9
            n.append(ding)
            fx.peak = 0.7
            fx.echoMix *= 0.5

        case .guitar:
            // 电吉他的一小句"锵、锵、锵～锵——"：三下短促的闷音扫弦，再一下放开的长音带颤音。
            // 每下是一个强力和弦（根音 + 五度 + 八度，方波味、滤波压着），开头一点噪声当拨片刮弦的声音。
            // intensity 选段落：< 0.4 groove（低）、< 0.7 solo（高四度、最后一下往上推弦）、其余 rock（高五度、更响）
            let shift: Double = intensity < 0.4 ? 0 : (intensity < 0.7 ? 5 : 7)
            let root = -17 + shift
            let hits: [(Double, Double)] = [(0, 0.09), (0.14, 0.09), (0.28, 0.09), (0.42, 0.5)]
            for (k, (t0, d)) in hits.enumerated() {
                let last = k == hits.count - 1
                for (iv, amp) in [(0.0, 1.0), (7.0, 0.7), (12.0, 0.45)] {
                    let bend = last && intensity >= 0.4 && intensity < 0.7 ? 2.0 : 0
                    var a = Note(t0, d, st(root + iv), st(root + iv + bend))
                    a.glideShape = 2.5
                    a.attack = 0.003; a.decay = last ? 0.12 : 0.03; a.sustain = last ? 0.6 : 0.4; a.release = last ? 0.22 : 0.03
                    a.brightOverride = 0.85; a.stepped = false
                    a.cut0 = st(root) * 9; a.cut1 = st(root) * (last ? 4 : 6); a.reso = 1.3
                    if last { a.vibCents = 25; a.vibRate = 6; a.vibDelay = 0.15 }
                    a.amp = amp * (last ? 0.9 : 0.7)
                    n.append(a)
                }
                var pick = Note(t0, 0.02, f)
                pick.noise = 1; pick.noiseBand = true; pick.noiseCut0 = 3500; pick.noiseCut1 = 2200
                pick.attack = 0.001; pick.release = 0.012; pick.amp = 0.25
                n.append(pick)
            }
            fx.peak = intensity >= 0.7 ? 0.72 : 0.62
            fx.echoMix *= 0.7
        }

        return CueScore(notes: n, fx: fx)
    }
}
