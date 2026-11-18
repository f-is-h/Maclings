import Foundation

/// 调试模式：BYTELINGS_SOUNDS=<目录> 把每个音效和几句示例说话渲染成 WAV 文件，方便试听。
/// 文件：<物种>-<cue>.wav、<物种>-bubbleGrow-series.wav（泡泡从小到大一串再破掉）、<物种>-speak-<名字>.wav。
/// 用的是和实时播放同一套合成缓冲，不碰音频设备。
enum SoundExport {
    static func runIfRequested() -> Bool {
        guard let dir = ProcessInfo.processInfo.environment["BYTELINGS_SOUNDS"], !dir.isEmpty else { return false }
        let url = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            print("无法创建目录 \(url.path)：\(error)")
            return true
        }

        let sentences: [(String, Utterance)] = [
            ("greet", Utterance(act: .greet, topic: .none, mood: 2, intensity: 1)),
            ("compliment", Utterance(act: .compliment, topic: .none, mood: 2, intensity: 1)),
            ("invite", Utterance(act: .invite, topic: .play, mood: 1, intensity: 2)),
            ("insult", Utterance(act: .insult, topic: .window, mood: -3, intensity: 3)),
            ("sad", Utterance(act: .complain, topic: .food, mood: -2, intensity: 0)),
            ("goodnight", Utterance(act: .goodnight, topic: .sleep, mood: 1, intensity: 0)),
        ]

        var written: [String] = []
        var slowest = (name: "", ms: 0.0)
        func save(_ name: String, _ pcm: [Float]) {
            let file = url.appendingPathComponent("\(name).wav")
            do {
                try wav(pcm).write(to: file)
                written.append(file.path)
            } catch {
                print("写入失败 \(file.path)：\(error)")
            }
        }
        func timed<T>(_ name: String, _ body: () -> T) -> T {
            let t0 = ProcessInfo.processInfo.systemUptime
            let r = body()
            let ms = (ProcessInfo.processInfo.systemUptime - t0) * 1000
            if ms > slowest.ms { slowest = (name, ms) }
            return r
        }

        for species in SpeciesRegistry.all {
            let v = species.voice
            for cue in SoundCue.allCases {
                let name = "\(species.id)-\(cue.rawValue)"
                save(name, timed(name) { SoundEngine.renderCue(cue, voice: v, intensity: 0.5) })
            }
            // 鼻涕泡从小到大：0、0.25、0.5、0.75、1 依次排开，中间空 0.15 秒，最后破掉
            var series: [Float] = []
            for i in 0...4 {
                series += SoundEngine.renderCue(.bubbleGrow, voice: v, intensity: Double(i) / 4)
                series += [Float](repeating: 0, count: Int(0.15 * SynthConst.sampleRate))
            }
            series += SoundEngine.renderCue(.bubblePop, voice: v, intensity: 0.5)
            save("\(species.id)-bubbleGrow-series", series)

            for (label, u) in sentences {
                let name = "\(species.id)-speak-\(label)"
                let r = timed(name) { SoundEngine.renderSpeech(Language.encode(u), voice: v, mood: u.mood) }
                save(name, r.samples)
                let melody = Speech.plan(bytes: Language.encode(u), voice: v, mood: u.mood).syllables
                    .map { String(format: "%.0f", $0.semi) }.joined(separator: " ")
                print(String(format: "  %@：念完 %.2f 秒，音高 [%@]", name, r.duration, melody))
            }
        }

        print("已导出 \(written.count) 个文件到 \(url.path)：")
        for p in written { print(p) }
        print(String(format: "合成最慢：%@ %.1f ms", slowest.name, slowest.ms))
        return true
    }

    /// 单声道 16-bit PCM 44.1kHz WAV
    static func wav(_ samples: [Float]) -> Data {
        let sr = UInt32(SynthConst.sampleRate)
        let dataBytes = UInt32(samples.count * 2)
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataBytes)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16)
        u16(1)              // PCM
        u16(1)              // 单声道
        u32(sr)
        u32(sr * 2)         // 字节率
        u16(2)              // 块对齐
        u16(16)             // 位深
        d.append(contentsOf: Array("data".utf8)); u32(dataBytes)
        d.reserveCapacity(d.count + Int(dataBytes))
        for s in samples {
            let c = max(-1, min(1, s))
            u16(UInt16(bitPattern: Int16((c * 32767).rounded())))
        }
        return d
    }
}
