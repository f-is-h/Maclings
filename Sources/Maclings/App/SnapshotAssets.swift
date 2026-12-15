#if DEBUG
import AppKit

/// 给 App 以外的地方用的素材（只在调试编译里用，不读写数据）：
/// - MACLINGS_EXPORT_SPRITES=<目录>：每个物种一张精灵图 + pet.json，再加一份 pets.json 索引。网站、README 动图都从这里取。
///   pet.json 就是"宠物描述格式"：以后加新宠物，导出来格式一样，网站不用改代码。
/// - MACLINGS_DMG_BG=<png 路径>：DMG 安装窗口的背景（660×400 点，另存一份 @2x），两只趴在 App 图标和"应用程序"图标上。
/// - MACLINGS_ICON=<目录>：App 图标（致敬《创造亚当》），几种配色各一张 1024 × 1024，再加一张各尺寸缩小的对比图。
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
            try? fm.removeItem(atPath: animDir)   // 只清自己生成的 anims/，目录里别的文件不动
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

    // MARK: - App 图标（致敬米开朗基罗《创造亚当》，西斯廷天顶画，公有领域）

    /// 一种配色：天空（从下往上几段颜色）、山坡和坡顶的亮边、上帝身后的光、天上要不要撒几颗小星星
    struct IconStyle {
        let name: String, title: String
        let sky: [(UInt32, CGFloat)]
        let hill: UInt32, hillTop: UInt32, hillShade: UInt32
        let glow: UInt32
        /// 低低的一线远山（偏冷）
        let far: UInt32
        var stars = false
    }

    static let iconStyles: [IconStyle] = [
        IconStyle(name: "fresco", title: "壁画米色", sky: [(0xdcc497, 0), (0xf4e8cc, 1)],
                  hill: 0x8f8a5c, hillTop: 0xa3a96e, hillShade: 0x6e6544, glow: 0xfffaea, far: 0xc9cfc8),
        IconStyle(name: "sky", title: "天空蓝", sky: [(0xdff2ff, 0), (0x76bff2, 1)],
                  hill: 0x7f9a55, hillTop: 0x9cba6a, hillShade: 0x5f7140, glow: 0xffffff, far: 0xb7d3e3),
        // 黄昏：地平线一道橙光，往上很快变成紫蓝（橙色的 Clawd 衬在紫色上才看得清，整片暖色会把它吃掉）
        IconStyle(name: "dusk", title: "暖色黄昏", sky: [(0xffb27a, 0), (0xe08a92, 0.28), (0x7a5aa8, 0.6), (0x3b3478, 1)],
                  hill: 0x4f5c39, hillTop: 0x6d7849, hillShade: 0x3f4a2d, glow: 0xffd9a8, far: 0x8a6f9a, stars: true),
    ]

    /// 图标网格：1024 画布，824 × 824 的圆角方块，四边留 100，圆角约 185
    static let iconCanvas: CGFloat = 1024
    static let iconTile = CGRect(x: 100, y: 100, width: 824, height: 824)
    /// 宠物 1 点画成几个图标像素。3.25：亚当撑地的胳膊肘和上帝整团斗篷都在圆角方块里，32 像素下也认得出两个小家伙
    /// （v2 的两个姿势比 v1 舒展，3.5 会把两头裁掉）。MACLINGS_ICON_SCALE 可以临时改（试构图用）
    static let iconScale = CGFloat(DevEnv.double("MACLINGS_ICON_SCALE") ?? 3.25)
    /// 两个指尖之间那道缝的中点在图标里的位置（MACLINGS_ICON_FOCUS=x,y 临时改）
    static let iconFocus: CGPoint = {
        let v = (DevEnv["MACLINGS_ICON_FOCUS"] ?? "").split(separator: ",").compactMap { Double($0) }
        return v.count == 2 ? CGPoint(x: v[0], y: v[1]) : CGPoint(x: 532, y: 506)
    }()

    /// MACLINGS_ICON=<目录>：每种配色一张 1024 的 icon-<名字>.png，再出一张 compare.png（每种一行：256、128、64、32、16，
    /// 都从 1024 那张一半一半缩下来，和 iconutil / sips 做 .icns 时一样，不按小倍率重画）
    static func exportIcons(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let sizes = [256, 128, 64, 32, 16]
        var masters: [(IconStyle, CGImage)] = []
        for st in iconStyles {
            guard let ctx = CGContext(data: nil, width: Int(iconCanvas), height: Int(iconCanvas), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            drawIcon(ctx, st)
            guard let img = ctx.makeImage() else { continue }
            savePNG(img, (dir as NSString).appendingPathComponent("icon-\(st.name).png"))
            masters.append((st, img))
        }
        // 对比图：灰底，每种一行
        let rowH = 300, labelW = 170, gapW = 36
        let sheetW = labelW + sizes.reduce(0) { $0 + $1 + gapW }
        guard let sheet = CGContext(data: nil, width: sheetW, height: rowH * masters.count, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        sheet.setFillColor(CGColor(gray: 0.925, alpha: 1))
        sheet.fill(CGRect(x: 0, y: 0, width: sheetW, height: rowH * masters.count))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: sheet, flipped: false)
        for (i, (st, img)) in masters.enumerated() {
            let y = rowH * (masters.count - 1 - i)
            ("\(i + 1). \(st.title)" as NSString).draw(at: CGPoint(x: 14, y: y + rowH / 2 - 8),
                                                     withAttributes: [.font: NSFont.boldSystemFont(ofSize: 17)])
            var x = labelW
            var cur = img
            for s in sizes {
                // 一半一半往下缩（每次 .high），直到这个尺寸
                while cur.width > s, let half = downscale(cur, to: max(s, cur.width / 2)) { cur = half }
                sheet.draw(cur, in: CGRect(x: x, y: y + (rowH - s) / 2, width: s, height: s))
                x += s + gapW
            }
        }
        if let img = sheet.makeImage() { savePNG(img, (dir as NSString).appendingPathComponent("compare.png")) }
        print("App 图标 → \(dir)")
    }

    private static func downscale(_ img: CGImage, to s: Int) -> CGImage? {
        guard let c = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(img, in: CGRect(x: 0, y: 0, width: s, height: s))
        return c.makeImage()
    }

    private static func savePNG(_ img: CGImage, _ path: String) {
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// 一张图标：圆角方块（带轻投影）里，左下是山坡，Clawd 半躺在坡上懒懒地伸手；右上是 Codex 裹着红斗篷飞过来使劲伸手；
    /// 两个指尖在画面正中差一点碰上，中间一丝小电光。站位和 App 里的双宠场景一样按 CreationLayout（挂载点）算
    static func drawIcon(_ ctx: CGContext, _ st: IconStyle) {
        let tile = iconTile
        let squircle = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
        // 投影 + 底
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: Pal.rgb(0x000000, 0.26))
        ctx.addPath(squircle); ctx.setFillColor(Pal.rgb(st.sky[0].0)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(squircle); ctx.clip()
        // 天空
        let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: st.sky.map { Pal.rgb($0.0) } as CFArray,
                             locations: st.sky.map(\.1))!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
        if st.stars {
            // 几颗小星星（十字形，像素风）
            for (x, y, r) in [(210, 820, 9), (330, 870, 6), (450, 790, 7), (610, 880, 6), (250, 690, 5), (845, 860, 7), (395, 720, 5)] as [(CGFloat, CGFloat, CGFloat)] {
                ctx.setFillColor(Pal.rgb(0xfff4d6, 0.9))
                ctx.fill(CGRect(x: x - r, y: y - 2, width: r * 2, height: 4))
                ctx.fill(CGRect(x: x - 2, y: y - r, width: 4, height: r * 2))
            }
        }

        // 站位：Clawd 演亚当（朝右），Codex 演上帝（朝左），两个指尖的中点落在 iconFocus
        let adam = SpeciesRegistry.claude, god = SpeciesRegistry.codex
        let S = iconScale
        var ap = CreationLayout.holdPose(.reclineReach, facing: 1)
        var gp = CreationLayout.holdPose(.flyReach, facing: -1)
        ap.time = 1.5; gp.time = 1.5
        let at = adam.renderer.anchors(for: ap, metrics: adam.metrics).hand
        let gt = god.renderer.anchors(for: gp, metrics: god.metrics).hand
        let gap = CreationLayout.gap
        let f = iconFocus
        // 亚当的原点：手尖在缝的左边；上帝的原点：和 App 里一样隔 godX，横向对齐到 Codex 像素感的格子
        // （格子是整数个图标像素，原点落在格线上，像素感就不用再挪，手尖和挂载点一致）
        let ax = (f.x - (at.x + gap / 2) * S).rounded()
        let ay = (f.y - (at.y + gt.y) / 2 * S).rounded()
        let cell = max(1, (S * PixelArt.size).rounded())
        let gx = ((ax + CreationLayout.godX(adam: adam, god: god, dir: 1) * S) / cell).rounded() * cell
        let gy = ay

        // 上帝身后的光：一大团柔和的亮光
        let glowC = CGPoint(x: gx + 6 * S, y: gy + 52 * S)
        let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [Pal.rgb(st.glow, 0.85), Pal.rgb(st.glow, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(glow, startCenter: glowC, startRadius: 0, endCenter: glowC, endRadius: 330, options: [])

        // 远景：很低的一道偏冷的地平线（原画里亚当的坡后面、上帝底下是一大片空着的天，远处只有一线淡淡的远山）
        let far = CGMutablePath()
        far.move(to: CGPoint(x: tile.minX - 10, y: tile.minY - 10))
        far.addLine(to: CGPoint(x: tile.minX - 10, y: tile.minY + 110))
        far.addCurve(to: CGPoint(x: tile.maxX + 10, y: tile.minY + 96),
                     control1: CGPoint(x: tile.minX + 300, y: tile.minY + 150), control2: CGPoint(x: tile.maxX - 220, y: tile.minY + 80))
        far.addLine(to: CGPoint(x: tile.maxX + 10, y: tile.minY - 10))
        far.closeSubpath()
        ctx.addPath(far); ctx.setFillColor(Pal.rgb(st.far)); ctx.fillPath()

        // 山坡：照原画，亚当身下是一道从左上往右下落的土坡，坡面就是半躺姿势的挂载点 seat（和 App 里那道小土坡同一条线，
        // 胳膊肘、屁股、伸直的那条腿都搭在坡面上）；坡顶在亚当肩背的左上方、出了画面，
        // 坡的右边沿在亚当脚下面往下断开，右边一大片是空着的天（上帝在天上）
        let seat = (adam.renderer.anchors(for: ap, metrics: adam.metrics).seat ?? [CGPoint(x: -60, y: 24), CGPoint(x: 54, y: 0)])
            .map { CGPoint(x: ax + $0.x * S, y: ay + $0.y * S) }
        let s0 = seat[0], s1 = seat[seat.count - 1]
        let hill = CGMutablePath()
        hill.move(to: CGPoint(x: tile.minX - 10, y: tile.minY - 10))
        // 坡顶：从画面左边很高的地方，顺着坡的斜度落到胳膊肘底下
        hill.addLine(to: CGPoint(x: tile.minX - 10, y: s0.y + (s0.x - tile.minX + 10) * 0.9 + 20))
        hill.addQuadCurve(to: s0, control: CGPoint(x: s0.x - 40, y: s0.y + 26))
        for q in seat.dropFirst() { hill.addLine(to: q) }
        // 坡的右边沿：过了脚尖一点，往下断开（参差的岩壁），往左下收进去，右下让给天空
        hill.addLine(to: CGPoint(x: s1.x + 14, y: s1.y - 6))
        hill.addLine(to: CGPoint(x: s1.x - 4, y: s1.y - 46))
        hill.addLine(to: CGPoint(x: s1.x - 2, y: s1.y - 90))
        hill.addLine(to: CGPoint(x: s1.x - 50, y: s1.y - 150))
        hill.addLine(to: CGPoint(x: s1.x - 70, y: s1.y - 230))
        hill.addLine(to: CGPoint(x: s1.x - 150, y: tile.minY - 10))
        hill.closeSubpath()
        ctx.addPath(hill); ctx.setFillColor(Pal.rgb(st.hill)); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(hill); ctx.clip()
        // 岩壁那一面背光：沿右边沿一条深色
        let cliff = CGMutablePath()
        cliff.move(to: CGPoint(x: s1.x - 26, y: s1.y - 8))
        cliff.addLine(to: CGPoint(x: s1.x + 40, y: s1.y - 8))
        cliff.addLine(to: CGPoint(x: s1.x - 110, y: tile.minY - 10))
        cliff.addLine(to: CGPoint(x: s1.x - 210, y: tile.minY - 10))
        cliff.closeSubpath()
        ctx.addPath(cliff); ctx.setFillColor(Pal.rgb(st.hillShade, 0.7)); ctx.fillPath()
        // 坡面一道亮边（草）
        let rim = CGMutablePath()
        rim.move(to: CGPoint(x: tile.minX - 10, y: s0.y + (s0.x - tile.minX + 10) * 0.9 + 20))
        rim.addQuadCurve(to: s0, control: CGPoint(x: s0.x - 40, y: s0.y + 26))
        for q in seat.dropFirst() { rim.addLine(to: q) }
        rim.addLine(to: CGPoint(x: s1.x + 14, y: s1.y - 6))
        ctx.addPath(rim); ctx.setStrokeColor(Pal.rgb(st.hillTop)); ctx.setLineWidth(16); ctx.strokePath()
        // 坡下面一块深一点的阴影
        ctx.setFillColor(Pal.rgb(st.hillShade, 0.6))
        ctx.fillEllipse(in: CGRect(x: tile.minX - 120, y: tile.minY - 160, width: 520, height: 300))
        ctx.restoreGState()
        // 两只（缝中间先垫一小团暖光：小尺寸下也看得出那里是焦点）
        let spark = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                               colors: [Pal.rgb(0xfff6c0, 0.95), Pal.rgb(0xffe680, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(spark, startCenter: f, startRadius: 0, endCenter: f, endRadius: 64, options: [])
        ctx.saveGState()
        ctx.translateBy(x: ax, y: ay)
        ctx.scaleBy(x: S, y: S)
        // 整片山坡上面画过了：不再画姿势自带的那道小土坡，脚下也不画影子（他躺在坡上，不是站在地上）
        ap.props.seatHidden = true
        ap.castsShadow = false
        PetView.drawPet(in: ctx, species: adam, pose: ap, particles: [])
        ctx.restoreGState()
        gp.props.cloak = true
        gp.castsShadow = false
        // 电光不画：原画的焦点就是两个指尖之间那道空着的缝，电光会把它填上（缝底下垫的那团暖光照样标出焦点）
        gp.props.zap = 0
        gp.props.zapTo = CGPoint(x: (ax + at.x * S - gx) / S, y: (ay + at.y * S - gy) / S)
        ctx.saveGState()
        ctx.translateBy(x: gx, y: gy)
        ctx.scaleBy(x: S, y: S)
        PetView.drawPet(in: ctx, species: god, pose: gp, particles: [])
        ctx.restoreGState()
        ctx.restoreGState()
    }
}
#endif
