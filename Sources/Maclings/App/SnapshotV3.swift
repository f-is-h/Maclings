import AppKit

/// 0.3.0 的新站姿和道具：MACLINGS_SNAPSHOT_SET=v3。每格画了参考线（墙、天花板、窗口边），检查原点约定对不对。
enum SnapshotV3 {
    enum Guide { case none, wall, ceiling, edge, windowBelow, corner, track }

    static var poses: [(String, PetPose, Guide)] {
        var out: [(String, PetPose, Guide)] = []
        func add(_ name: String, _ g: Guide, _ f: (inout PetPose) -> Void) {
            var p = PetPose()
            p.time = 0.7
            f(&p)
            out.append((name, p, g))
        }
        // 攀岩一下一下的：climbPhase < 0.5 伸手、≥ 0.5 拉身子；手的高度和岩点在渲染时按物种尺寸算（见 render）
        func climb(_ p: inout PetPose, facing: CGFloat, phase: CGFloat, step: Int = 0, dir: CGFloat = 1) {
            p.stance = .climb; p.facing = facing; p.grounded = false
            p.climbPhase = phase; p.climbStep = step; p.climbDir = dir
        }
        if ProcessInfo.processInfo.environment["MACLINGS_CLIMB_SEQ"] != nil {
            // 调试：一下攀爬拆成 12 帧（看脚有没有空蹬）
            for i in 0..<12 { let ph = CGFloat(i) / 12
                add(String(format: "上 %.2f", ph), .wall) { climb(&$0, facing: 1, phase: ph) } }
            for i in 0..<12 { let ph = CGFloat(i) / 12
                add(String(format: "下 %.2f", ph), .wall) { climb(&$0, facing: 1, phase: ph, dir: -1) } }
            return out
        }
        if ProcessInfo.processInfo.environment["MACLINGS_WALK_SEQ"] == "umbrella" {
            // 调试：举着伞走 / 跑一圈拆成帧，伞应该稳稳地在同一只手上，只跟着身体上下起伏
            // （Clawd 走路按 moveTime 选帧、Codex 按 gaitPhase，两个一起推）
            for (facing, speed, n) in [(CGFloat(1), CGFloat(60), 8), (-1, 60, 4), (1, 108, 8)] {
                for i in 0..<n { let ph = CGFloat(i) / CGFloat(n)
                    add(String(format: "伞 %@ %.0f %.2f", facing > 0 ? "右" : "左", speed, ph), .track) {
                        $0.facing = facing; $0.moveSpeed = speed; $0.moveTime = 1 + Double(ph) * (speed > 75 ? 0.45 : 0.31)
                        $0.walkAmount = 1; $0.gaitPhase = ph; $0.props.umbrellaUp = true; $0.props.umbrellaOn = 1 } }
            }
            return out
        }
        if ProcessInfo.processInfo.environment["MACLINGS_WALK_SEQ"] != nil {
            // 调试：走路一圈拆成帧，地上的刻度跟着世界走（身体往前走了多远，刻度就往后挪多远），
            // 着地的脚应该一直压在同一个刻度上
            for (facing, speed, n) in [(CGFloat(1), CGFloat(60), 12), (-1, 60, 6), (1, 108, 6)] {
                for i in 0..<n { let ph = CGFloat(i) / CGFloat(n)
                    add(String(format: "走 %@ %.0f %.2f", facing > 0 ? "右" : "左", speed, ph), .track) {
                        $0.facing = facing; $0.moveSpeed = speed; $0.moveTime = 1; $0.walkAmount = 1; $0.gaitPhase = ph } }
            }
            add("背着走 0.25", .track) { $0.stance = .carrying; $0.moveSpeed = 60; $0.moveTime = 1; $0.gaitPhase = 0.25 }
            return out
        }
        add("攀岩 扒住不动", .wall) { climb(&$0, facing: -1, phase: -1, step: 1) }
        add("攀岩 近手伸向岩点", .wall) { climb(&$0, facing: 1, phase: 0.3) }
        add("攀岩 近手抓到", .wall) { climb(&$0, facing: 1, phase: 0.5) }
        add("攀岩 拉身子", .wall) { climb(&$0, facing: 1, phase: 0.72) }
        add("攀岩 远手伸", .wall) { climb(&$0, facing: -1, phase: 0.35, step: 1) }
        add("攀岩 往下", .wall) { climb(&$0, facing: -1, phase: 0.3, dir: -1) }
        add("攀岩 累了歇着", .wall) { climb(&$0, facing: 1, phase: -1, step: 1); $0.climbResting = true; $0.props.tired = 1; $0.props.pant = 1 }
        add("抱着窗口爬 伸", .wall) { climb(&$0, facing: 1, phase: 0.3); $0.climbHug = true }
        add("抱着窗口爬 蹭", .wall) { climb(&$0, facing: 1, phase: 0.75); $0.climbHug = true }
        add("抱着窗口 左", .wall) { climb(&$0, facing: -1, phase: -1, step: 1); $0.climbHug = true }
        for (i, prog) in [0.0, 0.35, 0.7, 1.0].enumerated() {
            add("mantle 右 \(i)", .corner) { $0.stance = .mantle; $0.facing = 1; $0.stanceProgress = CGFloat(prog) }
        }
        add("mantle 左 0.5", .corner) { $0.stance = .mantle; $0.facing = -1; $0.stanceProgress = 0.5 }
        add("hang 不动", .ceiling) { $0.stance = .hang; $0.grounded = false }
        add("hang 荡向右", .ceiling) { $0.stance = .hang; $0.grounded = false; $0.velocity = CGVector(dx: 50, dy: 0); $0.moveSpeed = 50; $0.moveTime = 0.4 }
        add("hang 荡向左", .ceiling) { $0.stance = .hang; $0.facing = -1; $0.grounded = false; $0.velocity = CGVector(dx: -50, dy: 0); $0.moveSpeed = 50; $0.moveTime = 0.9 }
        add("hang 累了", .ceiling) { $0.stance = .hang; $0.grounded = false; $0.props.tired = 1; $0.props.pant = 1 }
        add("sitEdge", .edge) { $0.stance = .sitEdge }
        add("sitEdge 晃腿", .edge) { $0.stance = .sitEdge; $0.time = 1.4; $0.look = CGVector(dx: 0.3, dy: -0.8) }
        add("peekOver 右", .windowBelow) { $0.stance = .peekOver; $0.facing = 1 }
        add("peekOver 左", .windowBelow) { $0.stance = .peekOver; $0.facing = -1; $0.time = 1.3 }
        add("teeter", .edge) { $0.stance = .teeter; $0.facing = 1 }
        add("teeter 左", .edge) { $0.stance = .teeter; $0.facing = -1; $0.time = 1.2 }
        add("parachute 半开", .none) { $0.stance = .air; $0.grounded = false; $0.velocity = CGVector(dx: 20, dy: -200); $0.props.parachute = 0.5; $0.dangle = 1 }
        add("parachute 打开", .none) { $0.stance = .air; $0.grounded = false; $0.velocity = CGVector(dx: 30, dy: -60); $0.props.parachute = 1; $0.dangle = 1 }
        add("雨伞", .none) { $0.stance = .air; $0.grounded = false; $0.velocity = CGVector(dx: 30, dy: -110); $0.props.parachute = 1; $0.props.fallGear = .umbrella; $0.dangle = 1 }
        add("草裙 / 扑腾", .none) { p in
            p.stance = .air; p.grounded = false; p.velocity = CGVector(dx: 0, dy: -100); p.props.parachute = 1; p.dangle = 1
            p.props.fallGear = .skirt   // Codex 不会草裙，渲染时换成扑腾
        }
        add("站着累了", .none) { $0.props.tired = 1; $0.props.pant = 1 }
        add("躲在窗口后面", .none) { $0.occluders = [CGRect(x: 8, y: -100, width: 200, height: 300)] }
        add("热：扇扇子", .none) { $0.props.held = .fan }
        add("断网：举天线", .none) { $0.props.held = .antenna(found: false) }
        add("找到信号", .none) { $0.props.held = .antenna(found: true); $0.time = 0.2 }
        add("捂耳朵", .none) { $0.gesture = .intent(.coverEars); $0.gestureTime = 0.3; $0.gestureDuration = 2 }
        add("捂耳朵 晃", .none) { $0.gesture = .intent(.coverEars); $0.gestureTime = 0.5; $0.gestureDuration = 2; $0.time = 0.5 }
        add("剪刀手", .none) { $0.gesture = .intent(.peace); $0.gestureTime = 0.2; $0.gestureDuration = 2 }
        add("剪刀手 左", .none) { $0.gesture = .intent(.peace); $0.gestureTime = 0.5; $0.gestureDuration = 2; $0.facing = -1 }
        add("掏睡帽 0.2", .none) { $0.props.nightcap = true; $0.props.nightcapOn = 0.2; $0.gesture = .intent(.putOn); $0.gestureTime = 0.2; $0.gestureDuration = 1.1 }
        add("举睡帽 0.5", .none) { $0.props.nightcap = true; $0.props.nightcapOn = 0.5; $0.gesture = .intent(.putOn); $0.gestureTime = 0.5; $0.gestureDuration = 1.1 }
        add("戴睡帽 0.9", .none) { $0.props.nightcap = true; $0.props.nightcapOn = 0.9; $0.gesture = .intent(.putOn); $0.gestureTime = 0.9; $0.gestureDuration = 1.1 }
        add("戴墨镜 0.5", .none) { $0.props.sunglasses = true; $0.props.sunglassesOn = 0.5 }
        add("撑伞 0.4", .none) { $0.props.umbrellaUp = true; $0.props.umbrellaOn = 0.4 }
        add("下雨举伞", .none) { $0.props.umbrellaUp = true }
        add("下雨举伞 走", .none) { $0.props.umbrellaUp = true; $0.velocity = CGVector(dx: 60, dy: 0); $0.facing = -1 }
        add("热：墨镜", .none) { $0.props.sunglasses = true }
        add("冷：围巾", .none) { $0.props.scarf = true; $0.facing = -1 }
        add("下雪 堆雪人", .none) { $0.props.scarf = true; $0.props.snowfall = 1; $0.props.snowman = 0.6; $0.props.snowmanDX = 70 }
        add("雪人堆好", .none) { $0.props.scarf = true; $0.props.snowfall = 1; $0.props.snowman = 1; $0.props.snowmanDX = 70 }
        // 0.5.0 涂鸦：画一半、画完（几种图案）、擦到一半
        add("涂鸦 画一半", .none) { $0.facing = 1; $0.armRaise = 0.5; $0.props.doodle = 0.5; $0.props.doodleDX = 58; $0.props.doodleKind = 2 }
        for k in 0..<Doodle.kinds.count {
            add("涂鸦 \(Doodle.kinds[k])", .none) { $0.facing = k % 2 == 0 ? 1 : -1; $0.props.doodle = 1; $0.props.doodleDX = k % 2 == 0 ? 58 : -58
                $0.props.doodleKind = k; $0.props.doodleColor = Doodle.crayons[k % Doodle.crayons.count] }
        }
        add("涂鸦 擦一半", .none) { $0.facing = 1; $0.props.doodle = 1; $0.props.doodleFade = 0.5; $0.props.doodleDX = 58; $0.props.doodleKind = 0 }
        // Clawd 用腿做文章的特写（Codex 不会，画成站着）
        for (name, t) in [("tapFoot", 0.1), ("kick", 0.05), ("kick", 0.4), ("march", 0.0), ("march", 0.3), ("tiptoe", 0.5), ("paw", 0.0)] {
            add("\(name) \(t)", .none) { $0.gesture = .special(name); $0.gestureTime = t; $0.gestureDuration = 3 }
        }
        return out
    }

    static func render(to path: String) {
        let species = SpeciesRegistry.all
        let ps = poses
        let cols = 6, cell: CGFloat = 190
        let rowsPer = (ps.count + cols - 1) / cols
        let rows = rowsPer * species.count
        let size = CGSize(width: cell * CGFloat(cols), height: cell * CGFloat(rows))
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (si, s) in species.enumerated() {
            for (i, (name, pose0, guide)) in ps.enumerated() {
                var pose = pose0
                if !s.renderer.fallGears.contains(pose.props.fallGear) { pose.props.fallGear = .flap }
                if pose.stance == .climb {
                    // 攀岩的手和岩点按这个物种的尺寸算（脚底正好在一个岩点格上）
                    let ph = pose.climbPhase
                    let u = min(1, max(0, (ph - 0.5) / 0.5))
                    let q = ph >= 0.5 ? u * u * (3 - 2 * u) : 0
                    ClimbMove.layout(&pose, metrics: s.metrics, pulled: q,
                                     holdOffset: s.metrics.climbGrip - pose.climbDir * s.metrics.climbStride * q, holds: !pose.climbHug)
                }
                let row = si * rowsPer + i / cols, col = i % cols
                let ox = CGFloat(col) * cell, oy = CGFloat(rows - 1 - row) * cell
                ctx.saveGState()
                ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
                ctx.stroke(CGRect(x: ox, y: oy, width: cell, height: cell))
                (name as NSString).draw(at: CGPoint(x: ox + 4, y: oy + 4),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.darkGray])
                ctx.translateBy(x: ox + cell / 2, y: oy + 70)
                // 参考线
                let m = s.metrics
                ctx.setStrokeColor(CGColor(srgbRed: 0.3, green: 0.5, blue: 0.9, alpha: 0.8))
                ctx.setFillColor(CGColor(srgbRed: 0.75, green: 0.82, blue: 0.95, alpha: 1))
                ctx.setLineWidth(1.5)
                let f: CGFloat = pose.facing >= 0 ? 1 : -1
                switch guide {
                case .wall:
                    let x = f * m.bodyWidth / 2
                    ctx.fill(CGRect(x: f > 0 ? x : x - 12, y: -60, width: 12, height: 170))
                case .ceiling:
                    ctx.fill(CGRect(x: -90, y: m.height, width: 180, height: 10))
                case .edge:
                    ctx.fill(CGRect(x: -90, y: -60, width: 180, height: 60))
                    ctx.setFillColor(CGColor(srgbRed: 0.55, green: 0.65, blue: 0.85, alpha: 1))
                    ctx.fill(CGRect(x: -90, y: -3, width: 180, height: 3))
                case .windowBelow:
                    // 趴在窗口顶边中间：窗口在身体正下方
                    ctx.fill(CGRect(x: -80, y: -60, width: 160, height: 60))
                case .corner:
                    // 窗口在 facing 那一侧，顶角在原点
                    ctx.fill(CGRect(x: f > 0 ? 0 : -150, y: -60, width: 150, height: 60))
                case .track:
                    // 世界坐标里每 6 点一道刻度；身体相对世界走了 gaitPhase 圈 × 2 步
                    let dist = pose.gaitPhase * 2 * m.gaitStepLength(at: pose.moveSpeed) * f
                    ctx.fill(CGRect(x: -90, y: -6, width: 180, height: 6))
                    ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.2, blue: 0.2, alpha: 1))
                    var x = -90 - dist.truncatingRemainder(dividingBy: 6)
                    while x < 90 { ctx.fill(CGRect(x: x - 0.4, y: -6, width: 0.8, height: 6)); x += 6 }
                case .none:
                    break
                }
                PetView.clipOccluders(ctx, pose, bounds: CGRect(x: -cell / 2, y: -70, width: cell, height: cell))
                PetView.drawPet(in: ctx, species: s, pose: pose, particles: [])
                ctx.restoreGState()
            }
        }
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
