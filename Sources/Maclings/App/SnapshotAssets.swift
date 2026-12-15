#if DEBUG
import AppKit

/// 给 App 以外的地方用的素材（只在调试编译里用，不读写数据）：
/// - MACLINGS_EXPORT_SPRITES=<目录>：每个物种一张精灵图 + pet.json，再加一份 pets.json 索引。网站、README 动图都从这里取。
///   pet.json 就是"宠物描述格式"：以后加新宠物，导出来格式一样，网站不用改代码。
/// - MACLINGS_DMG_BG=<png 路径>：DMG 安装窗口的背景（660×400 点，另存一份 @2x），两只趴在 App 图标和"应用程序"图标上。
enum SnapshotAssets {
    // MARK: - 精灵图

    struct Anim {
        let name: String
        let fps: Double
        let frames: Int
        let loop: Bool
        let pose: (Int, PetSpecies) -> PetPose
    }

    /// 每格的尺寸（点）和脚底在格子里的位置（从左上角量，y 向下，方便网页用）
    static let cellW: CGFloat = 160, cellH: CGFloat = 200, footY: CGFloat = 160
    /// 导出倍数：像素风要整倍放大才清楚
    static let scale: CGFloat = 2
    /// 每张图一行最多几帧（长动作折行）
    static let maxCols = 12

    static func anims(for s: PetSpecies) -> [Anim] {
        var out: [Anim] = []
        func base(_ t: Double) -> PetPose { var p = PetPose(); p.time = t + 0.7; return p }
        func add(_ name: String, fps: Double = 12, frames: Int, loop: Bool = true, _ f: @escaping (inout PetPose, Double) -> Void) {
            out.append(Anim(name: name, fps: fps, frames: frames, loop: loop) { i, _ in
                let t = Double(i) / fps
                var p = base(t); f(&p, t); return p
            })
        }
        let m = s.metrics
        add("idle", frames: 36) { p, t in
            let b = t.truncatingRemainder(dividingBy: 3)
            if b > 2.75 { p.eyeOpen = CGFloat(abs(b - 2.875) / 0.125) }
        }
        for (name, speed) in [("walk", s.personality.walkSpeed), ("run", CGFloat(108))] {
            let step = 2 * m.gaitStepLength(at: speed)
            let cycle = Double(step / speed)             // 走一圈两步要多久
            let n = max(8, Int((cycle * 12).rounded()))
            add(name, frames: n) { p, t in
                p.moveSpeed = speed; p.moveTime = t; p.walkAmount = 1
                p.gaitPhase = CGFloat((t / cycle).truncatingRemainder(dividingBy: 1))
                p.velocity = CGVector(dx: speed, dy: 0)
            }
        }
        add("jump", frames: 1) { p, _ in p.stance = .air; p.grounded = false; p.velocity = CGVector(dx: 60, dy: 300) }
        add("fall", frames: 1) { p, _ in p.stance = .air; p.grounded = false; p.dangle = 1; p.velocity = CGVector(dx: 60, dy: -300) }
        add("land", frames: 6, loop: false) { p, t in
            p.sinceLanded = t; let k = CGFloat(max(0, 1 - t / 0.4)); p.scaleY = 1 - 0.3 * k; p.scaleX = 1 + 0.2 * k
        }
        add("dragged", frames: 24) { p, t in
            p.stance = .dragged; p.dragged = true; p.grounded = false; p.dangle = 1; p.armRaise = 1
            p.velocity = CGVector(dx: 220 * sin(t * 2 * .pi / 2), dy: 0)
        }
        add("dizzy", frames: 24) { p, _ in p.expression = .dizzy; p.dizzy = 1 }
        add("sleep", fps: 8, frames: 32) { p, t in
            p.expression = .sleeping
            p.props.snotBubble = CGFloat(6 + 18 * (0.5 - 0.5 * cos(t / 4 * 2 * .pi)))
        }
        add("parachute", frames: 24) { p, t in
            p.stance = .air; p.grounded = false; p.dangle = 1; p.props.parachute = 1
            p.velocity = CGVector(dx: 25 * sin(t * 2), dy: -70)
        }
        add("climb", frames: 22) { p, t in
            p.stance = .climb; p.facing = 1; p.grounded = false; p.climbDir = 1
            let k = t / 0.9; p.climbStep = Int(k); p.climbPhase = CGFloat(k - floor(k))
            p.moveSpeed = 30; p.moveTime = t
            let ph = p.climbPhase, u = min(1, max(0, (ph - 0.5) / 0.5)), q = ph >= 0.5 ? u * u * (3 - 2 * u) : 0
            ClimbMove.layout(&p, metrics: m, pulled: q, holdOffset: m.climbGrip - m.climbStride * q, holds: true)
        }
        add("hang", frames: 18) { p, t in
            p.stance = .hang; p.grounded = false; p.moveSpeed = 50; p.moveTime = t; p.velocity = CGVector(dx: 50, dy: 0)
        }
        add("sitEdge", frames: 24) { p, t in p.stance = .sitEdge; p.look = CGVector(dx: 0.3 * sin(t), dy: -0.8) }
        add("peekOver", frames: 24) { p, _ in p.stance = .peekOver; p.facing = 1 }
        // 这个物种会的所有整段动作，各放一遍
        let gs = s.renderer.gestures.keys.sorted { $0.name < $1.name }
        for g in gs {
            let d = min(4, s.renderer.gestures[g]!.lowerBound)
            let n = max(6, min(48, Int((d * 12).rounded())))
            add("gesture.\(g.name)", frames: n, loop: false) { p, t in
                p.gesture = g; p.gestureTime = t; p.gestureDuration = Double(n) / 12
                switch g {
                case .intent(.eat): p.props.held = .food(1)
                case .intent(.drink): p.props.held = .water
                case .intent(.bathe): p.props.bathFoam = 1
                case .intent(.angry): p.props.anger = 1
                default: break
                }
            }
        }
        return out
    }

    static func exportSprites(to dir: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var index: [[String: Any]] = []
        for s in SpeciesRegistry.all {
            let list = anims(for: s)
            let sub = (dir as NSString).appendingPathComponent(s.id)
            let animDir = (sub as NSString).appendingPathComponent("anims")
            try? fm.removeItem(atPath: sub)
            try? fm.createDirectory(atPath: animDir, withIntermediateDirectories: true)
            var animJSON: [[String: Any]] = []
            for a in list {
                // 每个动画一张图：从左到右、从上到下排，每行最多 maxCols 帧
                let cols = min(a.frames, maxCols), rows = (a.frames + cols - 1) / cols
                let cw = Int(cellW * scale), ch = Int(cellH * scale)
                guard let ctx = CGContext(data: nil, width: cw * cols, height: ch * rows, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                ctx.interpolationQuality = .none
                for i in 0..<a.frames {
                    ctx.saveGState()
                    let ox = CGFloat(i % cols * cw)
                    let oy = CGFloat((rows - 1 - i / cols) * ch)   // CG 原点在左下
                    ctx.clip(to: CGRect(x: ox, y: oy, width: CGFloat(cw), height: CGFloat(ch)))
                    ctx.translateBy(x: ox + CGFloat(cw) / 2, y: oy + (cellH - footY) * scale)
                    ctx.scaleBy(x: scale, y: scale)
                    PetView.drawPet(in: ctx, species: s, pose: a.pose(i, s), particles: [])
                    ctx.restoreGState()
                }
                let file = "anims/\(a.name).png"
                if let img = ctx.makeImage() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: (sub as NSString).appendingPathComponent(file)))
                }
                animJSON.append(["name": a.name, "file": file, "frames": a.frames, "cols": cols, "fps": a.fps, "loop": a.loop])
            }
            let m = s.metrics
            let json: [String: Any] = [
                "format": "maclings-pet/1",
                "id": s.id, "name": s.displayName,
                "scale": scale,
                "cell": ["w": cellW, "h": cellH], "foot": ["x": cellW / 2, "y": footY],
                "body": ["width": m.bodyWidth, "height": m.height],
                "pixelated": s.renderer.pixelated || s.renderer.style != .smooth,
                "personality": ["walkSpeed": s.personality.walkSpeed, "curiosity": s.personality.curiosity,
                                "playfulness": s.personality.playfulness, "sociability": s.personality.sociability,
                                "adventurousness": s.personality.adventurousness, "sleepiness": s.personality.sleepiness],
                "facing": "right",
                "anims": animJSON,
            ]
            if let d = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
                try? d.write(to: URL(fileURLWithPath: (sub as NSString).appendingPathComponent("pet.json")))
            }
            index.append(["id": s.id, "name": s.displayName, "path": "\(s.id)/pet.json"])
        }
        if let d = try? JSONSerialization.data(withJSONObject: ["format": "maclings-pets/1", "pets": index], options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: URL(fileURLWithPath: (dir as NSString).appendingPathComponent("pets.json")))
        }
        print("精灵图 → \(dir)")
    }

    // MARK: - DMG 背景

    /// 窗口 660×400（点），App 图标中心 (180, 200)、"应用程序"图标中心 (480, 200)（Finder 坐标，原点左上），图标 128 点
    static let dmgSize = CGSize(width: 660, height: 400)
    static let appIcon = CGPoint(x: 180, y: 200), appsIcon = CGPoint(x: 480, y: 200), iconSize: CGFloat = 128

    static func renderDMG(to path: String) {
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        for k in [1, 2] {
            let s = CGFloat(k)
            guard let ctx = CGContext(data: nil, width: Int(dmgSize.width * s), height: Int(dmgSize.height * s), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.scaleBy(x: s, y: s)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            drawDMG(ctx)
            let out = k == 1 ? path : (path as NSString).deletingPathExtension + "@2x.png"
            if let img = ctx.makeImage() {
                try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            }
        }
        print("DMG 背景 → \(path)")
    }

    private static func drawDMG(_ ctx: CGContext) {
        let W = dmgSize.width, H = dmgSize.height
        // 奶油色的桌面，底下一条草地，几颗星星
        ctx.setFillColor(CGColor(srgbRed: 0.99, green: 0.96, blue: 0.90, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.88, blue: 0.79, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: 46))
        ctx.setFillColor(CGColor(srgbRed: 0.86, green: 0.80, blue: 0.70, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 46, width: W, height: 3))
        let stars: [(CGFloat, CGFloat, UInt32)] = [(60, 350, 0xf0b429), (330, 372, 0xe5484d), (610, 340, 0x3e7bfa), (300, 70, 0x2fa84f), (560, 80, 0x9b5de5)]
        for (x, y, c) in stars {
            ctx.setFillColor(Pal.rgb(c, 0.55))
            for (dx, dy, w, h) in [(-1, -4, 2, 8), (-4, -1, 8, 2)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                ctx.fill(CGRect(x: x + dx, y: y + dy, width: w, height: h))
            }
        }
        // 蜡笔画的箭头：从 App 指向"应用程序"（Finder 坐标换成 CG 坐标）
        let y = H - appIcon.y
        let crayon = Pal.rgb(0xe5484d, 0.85)
        ctx.setStrokeColor(crayon)
        ctx.setLineWidth(3.5)
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [9, 8])
        let path = CGMutablePath()
        path.move(to: CGPoint(x: appIcon.x + 78, y: y + 6))
        path.addCurve(to: CGPoint(x: appsIcon.x - 82, y: y + 6),
                      control1: CGPoint(x: appIcon.x + 130, y: y + 60), control2: CGPoint(x: appsIcon.x - 130, y: y + 60))
        ctx.addPath(path); ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        let tip = CGPoint(x: appsIcon.x - 82, y: y + 6)
        ctx.move(to: CGPoint(x: tip.x - 14, y: tip.y + 12)); ctx.addLine(to: tip); ctx.addLine(to: CGPoint(x: tip.x - 17, y: tip.y - 4))
        ctx.strokePath()
        // 手写体的一句话
        let note = "drag me home!" as NSString
        let font = NSFont(name: "Chalkboard SE Bold", size: 17) ?? NSFont.boldSystemFont(ofSize: 17)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(srgbRed: 0.45, green: 0.32, blue: 0.24, alpha: 1)]
        let sz = note.size(withAttributes: attrs)
        note.draw(at: CGPoint(x: (appIcon.x + appsIcon.x) / 2 - sz.width / 2, y: y + 58), withAttributes: attrs)

        // 两只趴在图标顶上：Clawd 趴在 App 图标上往下看，Codex 坐在"应用程序"图标的顶边上晃腿
        let top = y + iconSize / 2 - 6
        let all = SpeciesRegistry.all
        if let clawd = all.first(where: { $0.id == "claude" }) {
            ctx.saveGState()
            ctx.translateBy(x: appIcon.x, y: top)
            var p = PetPose(); p.time = 0.7; p.stance = .peekOver; p.facing = 1
            PetView.drawPet(in: ctx, species: clawd, pose: p, particles: [])
            ctx.restoreGState()
        }
        if let codex = all.first(where: { $0.id == "codex" }) {
            ctx.saveGState()
            ctx.translateBy(x: appsIcon.x + 14, y: top)
            var p = PetPose(); p.time = 1.2; p.stance = .sitEdge; p.facing = -1; p.look = CGVector(dx: -0.6, dy: -0.4)
            PetView.drawPet(in: ctx, species: codex, pose: p, particles: [])
            ctx.restoreGState()
        }
    }
}
#endif
