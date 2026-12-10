import AppKit
import AVFoundation

/// 动作片：把每个物种会的动作、姿势、道具逐帧画出来，编成一段 mp4，两只并排、每段标着名字和进度。
/// 直接调用绘制器（和快照一样不读写数据、不开窗口），用来一眼看完所有动画，不用在桌面上等它们碰巧做。
/// 用法：MACLINGS_REEL=/path/out.mp4 Maclings；MACLINGS_REEL_ONLY=挥手,climb 只出名字里含这些字的片段。
/// 旁边会写一份同名 .txt 章节表（时间点 → 片段名）。
///
/// 整段动作（Gesture）按各绘制器 `gestures` 自动列出：新加的动作不用改这里就会出现在片子里。
/// 但这里只模拟 Pet 每帧填的姿态字段，行为层的位移（真的走过去、真的跳起来）、双宠互动不在这里，那些看实录。
enum SnapshotReel {
    typealias PoseFn = (_ t: Double, _ s: PetSpecies) -> PetPose

    struct Clip {
        let chapter: String
        let name: String
        let duration: Double
        var guide: SnapshotV3.Guide = .none
        /// 这一段要求物种会的整段动作；不会的那一格写"不会"
        var needs: Gesture?
        let pose: PoseFn
    }

    static let fps = 30.0
    static let paneW: CGFloat = 380, paneH: CGFloat = 340, barH: CGFloat = 40
    static let feetY: CGFloat = 80
    static let zoom: CGFloat = 1.45

    // MARK: - 基础姿态

    /// 待机的底子：时间在走、隔一会儿眨一下眼
    static func base(_ t: Double) -> PetPose {
        var p = PetPose()
        p.time = t + 0.7
        let b = (t + 0.4).truncatingRemainder(dividingBy: 3.2)
        if b > 2.9 { p.eyeOpen = CGFloat(abs(b - 3.05) / 0.15) }
        return p
    }

    static func walk(_ p: inout PetPose, t: Double, speed: CGFloat, facing: CGFloat, m: PetMetrics) {
        p.facing = facing
        p.moveSpeed = speed
        p.moveTime = t
        p.walkAmount = 1
        let dist = Double(speed) * t
        p.gaitPhase = CGFloat((dist / Double(2 * m.gaitStepLength(at: speed))).truncatingRemainder(dividingBy: 1))
        p.velocity = CGVector(dx: facing * speed, dy: 0)
    }

    static func climb(_ p: inout PetPose, t: Double, dir: CGFloat, m: PetMetrics, period: Double = 0.9) {
        p.stance = .climb; p.facing = 1; p.grounded = false; p.climbDir = dir
        let k = t / period
        p.climbStep = Int(k)
        p.climbPhase = CGFloat(k - floor(k))
        p.moveSpeed = 30; p.moveTime = t
        p.velocity = CGVector(dx: 0, dy: dir * 30)
        let ph = p.climbPhase
        let u = min(1, max(0, (ph - 0.5) / 0.5))
        let q = ph >= 0.5 ? u * u * (3 - 2 * u) : 0
        ClimbMove.layout(&p, metrics: m, pulled: q, holdOffset: m.climbGrip - dir * m.climbStride * q, holds: true)
    }

    // MARK: - 片段表

    static var clips: [Clip] {
        var out: [Clip] = []
        func add(_ ch: String, _ name: String, _ d: Double, _ g: SnapshotV3.Guide = .none, needs: Gesture? = nil,
                 _ f: @escaping (inout PetPose, Double, PetSpecies) -> Void) {
            out.append(Clip(chapter: ch, name: name, duration: d, guide: g, needs: needs) { t, s in
                var p = base(t); f(&p, t, s); return p
            })
        }

        // 一、基本
        let c1 = "基本"
        add(c1, "待机（眨眼）", 4) { _, _, _ in }
        add(c1, "眼睛跟着鼠标转一圈", 4) { p, t, _ in
            p.watching = true
            let a = t / 4 * 2 * .pi
            p.look = CGVector(dx: sin(a), dy: cos(a))
        }
        add(c1, "走路 朝右", 4, .track) { p, t, s in walk(&p, t: t, speed: s.personality.walkSpeed, facing: 1, m: s.metrics) }
        add(c1, "走路 朝左", 3, .track) { p, t, s in walk(&p, t: t, speed: s.personality.walkSpeed, facing: -1, m: s.metrics) }
        add(c1, "跑", 3, .track) { p, t, s in walk(&p, t: t, speed: 108, facing: 1, m: s.metrics) }
        add(c1, "转身", 3) { p, t, _ in p.facing = Int(t / 0.75) % 2 == 0 ? 1 : -1 }
        add(c1, "落地挤扁再弹回", 2) { p, t, _ in
            let k = t.truncatingRemainder(dividingBy: 1)
            p.sinceLanded = k
            let sq = CGFloat(max(0, 1 - k / 0.3))
            p.scaleY = 1 - 0.3 * sq; p.scaleX = 1 + 0.2 * sq
        }
        add(c1, "摔晕", 3) { p, _, _ in p.expression = .dizzy; p.dizzy = 1 }
        add(c1, "表情轮一遍", 7) { p, t, _ in
            let all: [Expression] = [.normal, .happy, .sleepy, .sleeping, .dizzy, .surprised, .focused]
            p.expression = all[min(all.count - 1, Int(t))]
            if p.expression == .dizzy { p.dizzy = 1 }
            if p.expression == .happy { p.armRaise = 1 }
        }
        add(c1, "睡觉 吹鼻涕泡", 6) { p, t, _ in
            p.expression = .sleeping; p.props.nightcap = true
            let k = t.truncatingRemainder(dividingBy: 3)
            p.props.snotBubble = CGFloat(4 + k / 3 * 26)
        }
        add(c1, "鼻涕泡带着飘", 3) { p, _, _ in
            p.stance = .floating; p.grounded = false; p.dangle = 1; p.expression = .sleeping; p.props.snotBubble = 34
        }

        // 二、整段动作：按两个绘制器声明的并集，意图按枚举顺序，特写按名字
        let c2 = "整段动作"
        let all = SpeciesRegistry.all
        let declared = Set(all.flatMap { $0.renderer.gestures.keys })
        let intents = Intent.allCases.map { Gesture.intent($0) }.filter { declared.contains($0) }
        let specials = declared.filter { if case .special = $0 { return true }; return false }.sorted { $0.name < $1.name }
        for g in intents + specials {
            let lens = all.compactMap { $0.renderer.gestures[g]?.lowerBound }
            let d = min(8, max(1, lens.max() ?? 2))
            out.append(Clip(chapter: c2, name: "\(g.displayName) \(g.name)", duration: max(d, 1.5), needs: g) { t, s in
                var p = base(t)
                let own = min(8, max(0.3, s.renderer.gestures[g]?.lowerBound ?? d))
                let gt = t.truncatingRemainder(dividingBy: own)
                p.gesture = g; p.gestureTime = gt; p.gestureDuration = own
                let k = CGFloat(gt / own)
                switch g {
                case .intent(.eat): p.props.held = .food(Int(t / own) % 4)
                case .intent(.drink): p.props.held = .water
                case .intent(.bathe): p.props.bathFoam = 1
                case .intent(.shakeDry): p.props.wet = 1 - k
                case .intent(.angry): p.props.anger = 1
                case .intent(.putOn): p.props.nightcap = true; p.props.nightcapOn = k
                case .intent(.takeOff): p.props.nightcap = false; p.props.nightcapOn = 1 - k
                case .intent(.sulk), .intent(.peekBack): p.stance = .sit
                case .intent(.hurt): p.props.injury = 0.6
                case .intent(.talk):
                    let b = Language.encode(Utterance(act: .greet, topic: .play, mood: 1, intensity: 1))
                    let text = Language.write(b, in: s.script)
                    p.speech = SpeechState(text: text, shown: min(text.count, Int(gt * 14)), age: gt, mood: 1)
                default: break
                }
                return p
            })
        }

        // 三、被动状态和地形
        let c3 = "被动状态和地形"
        add(c3, "被拎着晃", 3) { p, t, _ in
            p.stance = .dragged; p.dragged = true; p.grounded = false; p.dangle = 1; p.armRaise = 1
            p.velocity = CGVector(dx: 260 * sin(t * 4), dy: 0); p.tilt = CGFloat(0.25 * sin(t * 4))
        }
        add(c3, "被甩飞 / 下落", 3) { p, t, _ in
            p.stance = .air; p.grounded = false; p.dangle = 1; p.expression = .surprised
            p.velocity = CGVector(dx: 150, dy: 500 - 400 * t)
        }
        add(c3, "被同伴背着", 2) { p, _, _ in p.stance = .carried; p.grounded = false; p.dangle = 1 }
        add(c3, "背着同伴 走", 3, .track) { p, t, s in walk(&p, t: t, speed: 40, facing: 1, m: s.metrics); p.stance = .carrying }
        add(c3, "坐着", 2) { p, _, _ in p.stance = .sit }
        add(c3, "攀岩 往上", 3.6, .wall) { p, t, s in climb(&p, t: t, dir: 1, m: s.metrics) }
        add(c3, "攀岩 往下", 2.7, .wall) { p, t, s in climb(&p, t: t, dir: -1, m: s.metrics) }
        add(c3, "攀岩 累了歇着", 2.5, .wall) { p, _, s in
            climb(&p, t: 0, dir: 1, m: s.metrics); p.climbPhase = -1; p.climbResting = true
            p.props.tired = 1; p.props.pant = 1
        }
        add(c3, "翻上窗口顶", 2, .corner) { p, t, _ in
            p.stance = .mantle; p.facing = 1; p.stanceProgress = CGFloat(min(1, t / 1.6))
        }
        add(c3, "倒挂", 2, .ceiling) { p, _, _ in p.stance = .hang; p.grounded = false }
        add(c3, "倒挂 荡过去", 3, .ceiling) { p, t, _ in
            p.stance = .hang; p.grounded = false; p.velocity = CGVector(dx: 50, dy: 0); p.moveSpeed = 50; p.moveTime = t
        }
        add(c3, "坐在窗口边晃腿", 3, .edge) { p, t, _ in p.stance = .sitEdge; p.look = CGVector(dx: 0.3 * sin(t), dy: -0.8) }
        add(c3, "趴在窗口顶往下看", 3, .windowBelow) { p, _, _ in p.stance = .peekOver; p.facing = 1 }
        add(c3, "站在边上站不稳", 3, .edge) { p, _, _ in p.stance = .teeter; p.facing = 1 }
        add(c3, "躲在窗口后面", 2) { p, t, _ in
            p.occluders = [CGRect(x: 30 - 20 * sin(t * 2), y: -100, width: 200, height: 300)]
        }

        // 四、从高处落下
        let c4 = "降落"
        for gear in FallGear.allCases {
            let label = ["parachute": "降落伞", "umbrella": "雨伞", "skirt": "草裙鼓成伞", "flap": "扑腾手臂"][gear.rawValue] ?? gear.rawValue
            add(c4, label, 3) { p, t, s in
                p.stance = .air; p.grounded = false; p.dangle = 1
                p.props.fallGear = s.renderer.fallGears.contains(gear) ? gear : .parachute
                p.props.parachute = CGFloat(min(1, t / 0.8))
                p.velocity = CGVector(dx: 25 * sin(t * 2), dy: -Double(gear.terminal) - 300 * max(0, 0.8 - t))
            }
        }

        // 五、道具和天气
        let c5 = "道具和天气"
        add(c5, "戴墨镜", 2) { p, t, _ in p.props.sunglasses = true; p.props.sunglassesOn = CGFloat(min(1, t / 1.2)) }
        add(c5, "围围巾", 2) { p, t, _ in p.props.scarf = true; p.props.scarfOn = CGFloat(min(1, t / 1.2)) }
        add(c5, "撑伞", 2) { p, t, _ in p.props.umbrellaUp = true; p.props.umbrellaOn = CGFloat(min(1, t / 1.2)) }
        add(c5, "举伞走路", 4, .track) { p, t, s in
            walk(&p, t: t, speed: s.personality.walkSpeed, facing: t < 2 ? 1 : -1, m: s.metrics)
            p.props.umbrellaUp = true; p.props.umbrellaOn = 1
        }
        add(c5, "热：扇扇子", 3) { p, _, _ in p.props.held = .fan; p.props.sunglasses = true }
        add(c5, "断网：举天线 → 找到信号", 4) { p, t, _ in p.props.held = .antenna(found: t > 2.5) }
        // 和 SnowmanAction 同一套节奏：滚 4.5 秒 → 团脑袋 1.2 → 举起 1.0 → 放上 0.7 → 拍 1.6 → 欢呼
        add(c5, "下雪 堆雪人", 11.5, .track) { p, t, s in
            let m = s.metrics
            p.props.scarf = true; p.props.snowfall = 1
            func ease(_ x: Double) -> CGFloat { let u = CGFloat(min(1, max(0, x))); return u * u * (3 - 2 * u) }
            let roll = 4.5, speed = s.personality.walkSpeed * 0.4
            let baseDX = { (v: CGFloat) in m.bodyWidth * 0.5 + SnowmanShape.radii(v, m).body }
            if t < roll {
                walk(&p, t: t, speed: speed, facing: 1, m: m)
                let v = CGFloat(t / roll) * 0.45
                let r1 = SnowmanShape.radii(v, m).body
                p.props.snowman = max(0.02, v); p.props.snowmanDX = baseDX(v)
                p.props.snowmanSpin = CGFloat(Double(speed) * t) / max(3, r1)
                return
            }
            p.props.snowmanDX = baseDX(0.45)
            var k = t - roll
            let a = s.renderer.anchors(for: p, metrics: m)
            let feet = CGPoint(x: m.bodyWidth * 0.2, y: 0)
            if k < 1.2 { p.crouch = 0.6; p.props.snowman = 0.45 + 0.25 * ease(k / 1.2); p.props.snowmanHeadAt = feet; return }
            k -= 1.2
            if k < 1.7 {
                p.stance = .carrying
                let back = s.renderer.anchors(for: p, metrics: m).back
                if k < 1 {
                    p.props.snowman = 0.7 + 0.1 * ease(k)
                    let u = ease(k / 0.4)
                    p.props.snowmanHeadAt = CGPoint(x: feet.x + (back.x - feet.x) * u, y: back.y * u)
                } else {
                    p.props.snowman = 0.8
                    let r = SnowmanShape.radii(0.8, m)
                    let top = CGPoint(x: p.props.snowmanDX, y: r.body * 2 - r.head * 0.15)
                    let u = ease((k - 1) / 0.7)
                    p.props.snowmanHeadAt = CGPoint(x: back.x + (top.x - back.x) * u, y: back.y + (top.y - back.y) * u)
                }
                _ = a
                return
            }
            k -= 1.7
            if k < 1.6 { p.props.snowman = 0.8 + 0.2 * ease(k / 1.6); p.crouch = Int(k * 5) % 2 == 0 ? 0.8 : 1; return }
            k -= 1.6
            p.props.snowman = 1
            p.gesture = .intent(.cheer); p.gestureTime = k; p.gestureDuration = 2.5
        }
        // 所有图案轮一遍：每个 2 秒画完、停一下，最后一个擦掉
        let nd = Doodle.kinds.count
        add(c5, "涂鸦 \(nd) 种图案 → 擦掉", Double(nd) * 2 + 1.5) { p, t, _ in
            let i = min(nd - 1, Int(t / 2))
            p.props.doodleDX = 58; p.props.doodleKind = i
            p.props.doodleColor = Doodle.crayons[i % Doodle.crayons.count]
            let k = t - Double(i) * 2
            p.props.doodle = CGFloat(min(1, k / 1.4))
            p.props.doodleFade = t < Double(nd) * 2 ? 1 : CGFloat(max(0, 1 - (t - Double(nd) * 2) / 1.2))
            if k < 1.4 && t < Double(nd) * 2 { p.armRaise = 0.5 }
        }
        add(c5, "累了 冒汗喘气", 3) { p, t, _ in
            p.props.tired = 1; p.props.pant = 1; p.props.pantClock = t * 0.8; p.props.sweatClock = t * 0.6
        }
        add(c5, "脏了 / 受伤", 3) { p, t, _ in p.props.dirt = 0.9; p.props.injury = t > 1.5 ? 1 : 0 }
        for script in Script.allCases {
            add(c5, "说话 \(script.rawValue)", 2.5) { p, t, _ in
                let b = Language.encode(Utterance(act: .invite, topic: .hideAndSeek, mood: 1, intensity: 1))
                let text = Language.write(b, in: script)
                p.speech = SpeechState(text: text, shown: min(text.count, Int(t * 14)), age: t, mood: 1)
            }
        }
        add(c5, "吵架（锯齿气泡）", 2.5) { p, t, s in
            let b = Language.encode(Utterance(act: .insult, topic: .fight, mood: -3, intensity: 3))
            let text = Language.write(b, in: s.script)
            p.speech = SpeechState(text: text, shown: min(text.count, Int(t * 14)), age: t, mood: -3)
            p.props.anger = 1
        }
        add(c5, "打架烟尘", 3) { p, t, s in
            p.props.fightCloud = 1; p.props.fightCloudDX = 30
            p.props.fightLimbs = SpeciesRegistry.all.map { $0.renderer.limbColor }
            p.time = t
        }
        return out
    }

    // MARK: - 渲染

    static func render(to path: String) {
        var list = clips
        if let only = ProcessInfo.processInfo.environment["MACLINGS_REEL_ONLY"] {
            let keys = only.split(separator: ",").map { $0.lowercased() }
            list = list.filter { c in keys.contains { c.name.lowercased().contains($0) || c.chapter.contains($0) } }
        }
        let species = SpeciesRegistry.all
        let scale: CGFloat = 2
        let size = CGSize(width: paneW * CGFloat(species.count), height: paneH + barH)
        let W = Int(size.width * scale), H = Int(size.height * scale)
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { print("动作片：建不了输出文件"); return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        var chapters: [String] = []
        var frame: Int64 = 0
        var lastChapter = ""
        for (ci, clip) in list.enumerated() {
            let sec = Int(Double(frame) / fps)
            if clip.chapter != lastChapter { chapters.append("\n## \(clip.chapter)"); lastChapter = clip.chapter }
            chapters.append(String(format: "%d:%02d  %@", sec / 60, sec % 60, clip.name))
            let n = Int((clip.duration * fps).rounded())
            for i in 0..<n {
                let t = Double(i) / fps
                guard let pool = adaptor.pixelBufferPool else { break }
                var pb: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
                guard let buf = pb else { break }
                CVPixelBufferLockBaseAddress(buf, [])
                if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: W, height: H, bitsPerComponent: 8,
                                       bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                    ctx.scaleBy(x: scale, y: scale)
                    drawFrame(ctx, size: size, clip: clip, index: ci, total: list.count, t: t, species: species)
                }
                CVPixelBufferUnlockBaseAddress(buf, [])
                while !input.isReadyForMoreMediaData { usleep(1000) }
                adaptor.append(buf, withPresentationTime: CMTime(value: frame, timescale: CMTimeScale(fps)))
                frame += 1
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if writer.status != .completed { print("动作片：编码失败 \(String(describing: writer.error))"); return }
        let txt = url.deletingPathExtension().appendingPathExtension("txt")
        let total = Int(Double(frame) / fps)
        let head = "Maclings 动作片：\(list.count) 段，共 \(total / 60) 分 \(total % 60) 秒\n"
        try? (head + chapters.joined(separator: "\n") + "\n").write(to: txt, atomically: true, encoding: .utf8)
        print("动作片：\(path)（\(list.count) 段，\(total) 秒），章节表 \(txt.path)")
    }

    private static func drawFrame(_ ctx: CGContext, size: CGSize, clip: Clip, index: Int, total: Int, t: Double,
                                  species: [PetSpecies]) {
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        // 顶栏：章节、名字、进度
        let barY = size.height - barH
        ctx.setFillColor(CGColor(gray: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: barY, width: size.width, height: barH))
        ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1))
        ctx.fill(CGRect(x: 0, y: barY, width: size.width * CGFloat(t / clip.duration), height: 3))
        let title = "\(index + 1)/\(total)  \(clip.chapter) · \(clip.name)" as NSString
        title.draw(at: CGPoint(x: 12, y: barY + 12), withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                                                                         .foregroundColor: NSColor.white])
        let clock = String(format: "%.1f / %.1f s", t, clip.duration) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                                                    .foregroundColor: NSColor(white: 0.75, alpha: 1)]
        clock.draw(at: CGPoint(x: size.width - clock.size(withAttributes: attrs).width - 12, y: barY + 14), withAttributes: attrs)

        for (si, s) in species.enumerated() {
            let ox = CGFloat(si) * paneW
            ctx.saveGState()
            ctx.clip(to: CGRect(x: ox, y: 0, width: paneW, height: paneH))
            if si > 0 {
                ctx.setFillColor(CGColor(gray: 0.82, alpha: 1))
                ctx.fill(CGRect(x: ox, y: 0, width: 1, height: paneH))
            }
            let can = clip.needs.map { s.renderer.gestures[$0] != nil } ?? true
            if !can {
                ("不会" as NSString).draw(at: CGPoint(x: ox + paneW / 2 - 14, y: paneH / 2), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 14, weight: .regular), .foregroundColor: NSColor.gray])
                ctx.restoreGState()
                continue
            }
            let pose = clip.pose(t, s)
            if clip.guide == .none {
                // 地面
                ctx.setFillColor(CGColor(gray: 0.86, alpha: 1))
                ctx.fill(CGRect(x: ox, y: 0, width: paneW, height: feetY))
            }
            (s.displayName as NSString).draw(at: CGPoint(x: ox + 10, y: paneH - 22), withAttributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.darkGray])
            // 放大一些，原尺寸在视频里太小
            ctx.translateBy(x: ox + paneW / 2, y: feetY)
            ctx.scaleBy(x: zoom, y: zoom)
            SnapshotV3.drawGuide(clip.guide, in: ctx, pose: pose, metrics: s.metrics)
            PetView.clipOccluders(ctx, pose, bounds: CGRect(x: -paneW / 2 / zoom, y: -feetY / zoom, width: paneW / zoom, height: paneH / zoom))
            PetView.drawPet(in: ctx, species: s, pose: pose, particles: [])
            // 挡在前面的窗口画成半透明，看得出它躲在哪
            ctx.resetClip()
            ctx.clip(to: CGRect(x: -paneW / 2 / zoom, y: -feetY / zoom, width: paneW / zoom, height: paneH / zoom))
            for r in pose.occluders {
                ctx.setFillColor(CGColor(srgbRed: 0.75, green: 0.82, blue: 0.95, alpha: 0.85))
                ctx.fill(r)
            }
            ctx.restoreGState()
        }
    }
}
