import CoreGraphics
import Foundation

/// Claude（Clawd）：逐帧播放原版像素动画（数据见 Clawd/ClawdSprites.swift）。
/// 选哪套动画、播哪一帧都由 pose 决定；播放参数（起始帧、循环区间、帧率）照搬原版游戏。
struct ClaudeRenderer: PetRenderer {
    /// 每个精灵像素在屏幕上的边长（点）
    static let pixel: CGFloat = 3
    /// 身体 16×16 像素，眼睛在脚底往上第 13 行附近
    /// 攀岩一下爬 5 格；高处的手抓在身体顶上方半格（手掌顶露出身体一格），低处的手正好在胸前
    static let metrics = PetMetrics(bodyWidth: 16 * pixel, height: 16 * pixel, eyeHeight: 13 * pixel,
                                    climbStride: 5 * pixel, climbGrip: 16.5 * pixel, footReach: 5.5 * pixel,
                                    // 门边探头：脑袋那段是身体最上面 4 行（脚底往上第 12～16 格）
                                    peekHeadBottom: 12 * pixel, peekHeadTop: 16 * pixel)

    /// 一段动画怎么播：从 start 开始，播到 end 停住；有 loop 时在区间里循环。
    /// out 是循环动作收尾用的退出段（比如合上电脑）。
    struct Spec {
        var sprite: String
        var start: Int
        var end: Int? = nil
        var loop: ClosedRange<Int>? = nil
        var fps: Double
        var out: (start: Int, end: Int, fps: Double)? = nil

        /// 一次性动作的自然长度（秒）
        var length: Double { Double((end ?? start) - start + 1) / fps }

        func frame(at t: Double) -> Int {
            let f = start + Int(t * fps)
            if let l = loop, f > l.upperBound {
                return l.lowerBound + (f - l.lowerBound) % l.count
            }
            return min(f, end ?? f)
        }
    }

    /// 原版游戏里的动作表
    static let specs: [Gesture: Spec] = [
        .intent(.wave): Spec(sprite: "Waving", start: 3, end: 16, fps: 12),
        .special("hula"): Spec(sprite: "Hula", start: 6, loop: 0...53, fps: 12),
        .special("dance"): Spec(sprite: "DancingHappy", start: 4, loop: 6...38, fps: 12),
        .special("breakdance"): Spec(sprite: "BreakDancing", start: 2, loop: 4...148, fps: 14),
        .special("desktop"): Spec(sprite: "Desktop", start: 2, loop: 15...75, fps: 12, out: (76, 87, 16)),
        .special("laptop"): Spec(sprite: "Laptop", start: 2, loop: 17...33, fps: 12, out: (34, 42, 16)),
        .intent(.lookAround): Spec(sprite: "LookingAround", start: 4, end: 30, fps: 12),
        .special("sway"): Spec(sprite: "Swaying", start: 4, end: 48, fps: 12),
        .special("point"): Spec(sprite: "Pointing", start: 3, end: 42, fps: 12),
        .special("turnAround"): Spec(sprite: "Turning", start: 2, end: 26, fps: 12),
        .special("meditate"): Spec(sprite: "Meditating", start: 2, end: 59, fps: 12),
        .intent(.cheer): Spec(sprite: "JumpingHappy", start: 3, end: 20, fps: 14),
        .intent(.excited): Spec(sprite: "Excited", start: 2, end: 21, fps: 14),
        .intent(.facepalm): Spec(sprite: "Facepalm", start: 2, end: 33, fps: 12),
        .intent(.think): Spec(sprite: "Thinking", start: 2, end: 36, fps: 12),
        .intent(.idea): Spec(sprite: "Lightbulb", start: 2, end: 48, fps: 12),
        .intent(.sad): Spec(sprite: "Disappointed", start: 2, end: 42, fps: 12),
        .special("spark"): Spec(sprite: "Spark", start: 2, end: 68, fps: 13),
        .special("confetti"): Spec(sprite: "Confetti", start: 2, end: 33, fps: 12),
    ]

    var fallGears: [FallGear] { [.parachute, .umbrella, .skirt] }

    var limbColor: CGColor { CGColor(red: 0xd9/255, green: 0x77/255, blue: 0x57/255, alpha: 1) }

    var gestures: [Gesture: ClosedRange<Double>] {
        var out: [Gesture: ClosedRange<Double>] = [:]
        for (g, s) in Self.specs {
            if s.loop != nil {
                let tail = s.out.map { Double($0.end - $0.start + 1) / $0.fps } ?? 0
                switch g.name {
                case "desktop", "laptop": out[g] = (6 + tail)...(16 + tail)
                case "breakdance": out[g] = 6...10
                default: out[g] = 4...8
                }
            } else {
                out[g] = s.length...s.length
            }
        }
        // 部件拼的意图：循环的给范围，一次性的等于帧表总长
        for (i, a) in ClawdParts.intents {
            if a.loop {
                out[.intent(i)] = ClawdParts.loopDurations[i] ?? 1.5...3
            } else {
                out[.intent(i)] = a.length...a.length
            }
        }
        // 用腿做文章的部件特写
        for (name, a) in ClawdParts.legSpecials {
            out[.special(name)] = a.loop ? (ClawdParts.legSpecialDurations[name] ?? 2...4) : a.length...a.length
        }
        // 《创造亚当》的半躺伸手、飞来伸手（ClawdCreation）
        for (i, d) in ClawdCreation.durations { out[.intent(i)] = d }
        // 弹电吉他（ClawdGuitar，节拍见 GuitarRiff）
        out[GuitarRiff.gesture] = GuitarRiff.durations
        return out
    }

    var style: RenderStyle { .pixel(Self.pixel) }

    /// 选好的一帧：哪套动画、第几帧、要不要镜像、精灵像素单位的偏移（y 向下为正）
    struct Pick {
        var clip: ClawdSprites.Clip
        var frame: Int
        var flip: Bool
        var shift: CGVector = .zero
    }

    func draw(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics) {
        let k = pick(pose)
        let clip = k.clip
        guard let img = clip.image(k.frame) else { return }
        let p = Self.pixel
        ctx.interpolationQuality = .none
        if k.flip { ctx.scaleBy(x: -1, y: 1) }
        // 锚点（脚底中心）对齐原点；精灵坐标 y 向下，所以图片底边在 (ay - h) 处
        let rect = CGRect(x: (k.shift.dx - clip.ax) * p, y: (clip.ay - CGFloat(clip.h) - k.shift.dy) * p,
                          width: CGFloat(clip.w) * p, height: CGFloat(clip.h) * p)
        ctx.draw(img, in: rect)
    }

    /// 挂载点：取这一帧预先算好的精灵坐标，按 draw 的同一套换算（偏移、镜像）变成点
    func anchors(for pose: PetPose, metrics m: PetMetrics) -> PetAnchors {
        let k = pick(pose)
        let a = k.clip.anchors[k.clip.clamped(k.frame)]
        let p = Self.pixel
        func pt(_ s: CGPoint) -> CGPoint {
            let x = (s.x - k.clip.ax + k.shift.dx) * p
            return CGPoint(x: k.flip ? -x : x, y: (k.clip.ay - s.y - k.shift.dy) * p)
        }
        let c0 = pt(CGPoint(x: a.body.minX, y: a.body.minY)), c1 = pt(CGPoint(x: a.body.maxX, y: a.body.maxY))
        let body = CGRect(x: min(c0.x, c1.x), y: min(c0.y, c1.y), width: abs(c1.x - c0.x), height: abs(c1.y - c0.y))
        // 朝向前方的手：镜像之后在屏幕上看哪只在朝向那一侧
        let l = pt(a.handL), r = pt(a.handR)
        var hand = pose.facing >= 0 ? (l.x > r.x ? l : r) : (l.x < r.x ? l : r)
        // 攀岩时两只手都贴着墙、x 差不多，按 x 选会在帧之间来回跳：固定取伸高的那只
        if pose.stance == .climb, !(pose.dragged) { hand = l.y >= r.y ? l : r }
        var other = hand == l ? r : l
        // 举着伞走 / 跑：原版走路帧里手的端点每帧上下、前后跳（手臂摆动、和腿连在一起），伞跟着会一步一晃。
        // 改用站着时那只手的位置，只跟着身体上下起伏
        if pose.props.umbrellaUp, pose.grounded, pose.stance == .stand, pose.moveSpeed > 5 {
            var still = pose
            still.moveSpeed = 0
            let s = anchors(for: still, metrics: m)
            hand = CGPoint(x: s.hand.x, y: s.hand.y + (body.maxY - s.body.maxY))
            other = CGPoint(x: s.otherHand.x, y: s.otherHand.y + (body.maxY - s.body.maxY))
        }
        let head = pt(a.headTop)
        var out = PetAnchors(headTop: head, face: pt(a.face), mouth: pt(a.mouth), hand: hand, otherHand: other, back: head, body: body)
        // 《创造亚当》半躺：身子靠着的坡面（格 → 点，朝左镜像）
        if k.clip.name == "creation", let bank = ClawdCreation.bank(pose) {
            out.seat = bank.map { CGPoint(x: (k.flip ? -$0.x : $0.x) * p, y: -$0.y * p) }
        }
        return out
    }

    /// 根据姿态挑动画和帧
    func pick(_ pose: PetPose) -> Pick {
        let flip = pose.facing < 0
        let jumping = ClawdSprites.clip("Jumping")
        func parts(_ f: ClawdParts.Fig) -> Pick { Pick(clip: ClawdParts.clip(f), frame: 0, flip: flip) }

        // 被拎着：举手、腿悬空
        if pose.dragged || pose.stance == .dragged { return Pick(clip: jumping, frame: 11, flip: flip, shift: jumpShift(jumping, 11)) }

        // 被动站姿（必须能画，优先于整段动作）
        switch pose.stance {
        case .carried: return parts(ClawdParts.carried(pose, flip: flip))
        case .floating: return parts(ClawdParts.floating(pose, flip: flip))
        case .carrying: return parts(ClawdParts.carrying(pose, flip: flip))
        case .sit:
            if pose.expression == .sleeping {
                // 睡着就是原版冥想的坐姿，慢慢呼吸
                let s = Spec(sprite: "", start: 10, loop: 10...45, fps: 5)
                return Pick(clip: ClawdSprites.clip("Meditating"), frame: s.frame(at: pose.time), flip: flip)
            }
            return parts(ClawdParts.sit(pose, flip: flip))
        case .climb, .mantle, .hang, .sitEdge, .peekOver, .teeter, .peekSide:
            // 地形站姿（Clawd/ClawdTerrain.swift）：这些站姿下 grounded 可能是 false，必须在空中帧之前判断
            if let k = terrainPick(pose) { return k }
        default: break
        }

        // 在空中：按竖直速度选帧（原版的规则），并把脚底对齐到第 0 帧的位置
        if !pose.grounded {
            let vy = -pose.velocity.dy  // 原版 y 向下
            let f = vy < -300 ? 5 : vy < -80 ? 6 : vy < 80 ? 7 : vy < 300 ? 10 : 11
            return Pick(clip: jumping, frame: f, flip: flip, shift: jumpShift(jumping, f))
        }

        // 刚落地：压扁的两帧
        if pose.sinceLanded < 0.12 { return Pick(clip: jumping, frame: pose.sinceLanded < 0.06 ? 13 : 14, flip: flip) }

        if pose.expression == .dizzy {
            let c = ClawdSprites.clip("Dizzy")
            return Pick(clip: c, frame: Spec(sprite: "", start: 3, loop: 8...30, fps: 14).frame(at: pose.time), flip: flip)
        }

        if let g = pose.gesture, let s = Self.specs[g] {
            let c = ClawdSprites.clip(s.sprite)
            if let o = s.out {
                let tail = Double(o.end - o.start + 1) / o.fps
                let left = pose.gestureDuration - pose.gestureTime
                if left < tail {
                    return Pick(clip: c, frame: min(o.end, o.start + Int((tail - left) * o.fps)), flip: flip)
                }
            }
            return Pick(clip: c, frame: s.frame(at: pose.gestureTime), flip: flip)
        }

        // 《创造亚当》：自己的画布和手动挂载点（ClawdCreation），在部件查表之前
        if let k = ClawdCreation.pick(pose, flip: flip) { return k }
        if pose.gesture == GuitarRiff.gesture { return parts(ClawdGuitar.fig(pose)) }
        if case .special(let n)? = pose.gesture, let a = ClawdParts.legSpecials[n] {
            return parts(a.fig(at: pose.gestureTime))
        }
        // 原版没有动画的通用意图：部件拼的
        if case .intent(let i)? = pose.gesture, let a = ClawdParts.intents[i] {
            return parts(a.fig(at: pose.gestureTime))
        }

        // 站着举扇子 / 天线：前手举起来（部件拼的）
        if pose.stance == .stand, pose.grounded, pose.moveSpeed <= 5 {
            switch pose.props.held {
            case .fan?:
                let up = Int(pose.time * 8) % 2
                return parts(ClawdParts.fig { $0.eyes = .flat; $0.arms = [ClawdParts.R(-4, 4, 4, 4), ClawdParts.R(16, 1 + up, 3, 4)] })
            case .antenna?:
                return parts(ClawdParts.fig { $0.look = (0, -1); $0.arms = [ClawdParts.R(-4, 4, 4, 4), ClawdParts.R(16, -3, 3, 6)] })
            default: break
            }
        }

        if pose.moveSpeed > 5 {
            // 快了就跑，慢了就走；脚步频率跟着速度变
            if pose.moveSpeed > 75 {
                let s = Spec(sprite: "Running", start: 5, loop: 5...16, fps: 16 * Double(pose.moveSpeed) / 110)
                return Pick(clip: ClawdSprites.clip("Running"), frame: s.frame(at: pose.moveTime), flip: flip)
            }
            let s = Spec(sprite: "Walking", start: 4, loop: 5...9, fps: 19 * Double(pose.moveSpeed) / 70)
            return Pick(clip: ClawdSprites.clip("Walking"), frame: s.frame(at: pose.moveTime), flip: flip)
        }

        switch pose.expression {
        case .sleeping:
            // 坐下闭眼，慢慢呼吸
            let s = Spec(sprite: "", start: 10, loop: 10...45, fps: 5)
            return Pick(clip: ClawdSprites.clip("Meditating"), frame: s.frame(at: pose.time), flip: flip)
        case .happy:
            let s = Spec(sprite: "", start: 8, loop: 8...20, fps: 12)
            return Pick(clip: ClawdSprites.clip("Excited"), frame: s.frame(at: pose.time), flip: flip)
        case .surprised:
            return Pick(clip: jumping, frame: 7, flip: flip, shift: jumpShift(jumping, 7))
        case .sleepy:
            return Pick(clip: ClawdSprites.clip("Disappointed"), frame: 24, flip: flip)
        default:
            break
        }

        // 蓄力：蹲下
        if pose.crouch < 0.9 { return Pick(clip: jumping, frame: 4, flip: flip) }

        // 站着：只转眼珠看目标（原版鼠标指向的做法）
        return eyesOnly(pose.look)
    }

    /// 空中的帧往上缩了，按原版把它的脚底挪回第 0 帧的高度、水平居中
    private func jumpShift(_ c: ClawdSprites.Clip, _ f: Int) -> CGVector {
        let a = c.boxes[0], b = c.boxes[f]
        return CGVector(dx: CGFloat(a.x0 + a.x1 - b.x0 - b.x1) / 2, dy: CGFloat(a.y1 - b.y1))
    }

    /// LookingAroundEyesOnly 每帧眼睛的位置偏移，用来按视线方向挑帧
    private static let eyeFrames: [(dx: CGFloat, dy: CGFloat, f: Int)] = {
        let c = ClawdSprites.clip("LookingAroundEyesOnly")
        // 最暗的颜色就是眼睛
        func lum(_ v: UInt32) -> Double {
            Double((v >> 16) & 0xff) * 0.3 + Double((v >> 8) & 0xff) * 0.6 + Double(v & 0xff) * 0.1
        }
        let eye = UInt8(c.palette.indices.min { lum(c.palette[$0]) < lum(c.palette[$1]) } ?? 0)
        let centers: [(CGFloat, CGFloat)] = c.frames.map { f in
            var sx = 0, sy = 0, n = 0
            for (i, v) in f.enumerated() where v == eye { sx += i % c.w; sy += i / c.w; n += 1 }
            return n > 0 ? (CGFloat(sx) / CGFloat(n), CGFloat(sy) / CGFloat(n)) : (0, 0)
        }
        var seen = Set<String>()
        var out: [(CGFloat, CGFloat, Int)] = []
        for (i, ctr) in centers.enumerated() {
            let dx = (ctr.0 - centers[0].0).rounded(), dy = (ctr.1 - centers[0].1).rounded()
            if seen.insert("\(dx),\(dy)").inserted { out.append((dx, dy, i)) }
        }
        return out
    }()

    private func eyesOnly(_ look: CGVector) -> Pick {
        // 原版：水平 ±1，往下看的幅度加倍
        let n = clamp(look.dx * 1.2, -1, 1)
        let r = clamp(-look.dy * 1.2, -1, 1)
        let tdy = r < 0 ? r : r * 2
        let best = Self.eyeFrames.min { ($0.dx - n) * ($0.dx - n) + ($0.dy - tdy) * ($0.dy - tdy)
            < ($1.dx - n) * ($1.dx - n) + ($1.dy - tdy) * ($1.dy - tdy) }
        return Pick(clip: ClawdSprites.clip("LookingAroundEyesOnly"), frame: best?.f ?? 0, flip: false)
    }
}
