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
    /// 导出跑步、倒挂时身体每秒移动多少点，攀爬一下多少秒。动画和 pet.json 用同一份：网站按位移推进帧，两边不一致脚就会滑
    static let runSpeed: CGFloat = 108, hangSpeed: CGFloat = 50
    static let climbStep = 0.9

    /// 走一圈要 cycle 秒的步态，导出多少帧才正好是整数圈（循环接缝处脚不跳）：
    /// 找最少的圈数 k，让 k 圈的帧数取整后帧率离 fps 不超过 2%（找不到就用偏得最少的）。
    /// 帧率跟着微调成 n / (k × cycle)，这样 n 帧不多不少就是 k 圈走过的距离。
    static func wholeLoop(cycle: Double, near fps: Double = 12) -> (frames: Int, fps: Double) {
        var best = (frames: 1, fps: 1 / cycle), bestOff = Double.infinity
        for k in 1...12 {
            let laps = Double(k) * cycle
            let n = max(1, Int((laps * fps).rounded()))
            let real = Double(n) / laps, off = abs(real / fps - 1)
            if off < bestOff { best = (n, real); bestOff = off }
            if off <= 0.02 { break }
        }
        return best
    }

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
        for (name, speed) in [("walk", s.personality.walkSpeed), ("run", runSpeed)] {
            let step = 2 * m.gaitStepLength(at: speed)
            let cycle = Double(step / speed)             // 走一圈两步要多久
            // 步长为 0 的物种（Clawd）不用 gaitPhase，原版逐帧动画按 moveTime 选帧：照旧 12fps 取 8 帧
            let (n, fps) = step > 0 ? wholeLoop(cycle: cycle) : (8, 12)
            add(name, fps: fps, frames: n) { p, t in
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
            let k = t / climbStep; p.climbStep = Int(k); p.climbPhase = CGFloat(k - floor(k))
            p.moveSpeed = 30; p.moveTime = t
            let ph = p.climbPhase, u = min(1, max(0, (ph - 0.5) / 0.5)), q = ph >= 0.5 ? u * u * (3 - 2 * u) : 0
            ClimbMove.layout(&p, metrics: m, pulled: q, holdOffset: m.climbGrip - m.climbStride * q, holds: true)
        }
        add("hang", frames: 18) { p, t in
            p.stance = .hang; p.grounded = false; p.moveSpeed = hangSpeed; p.moveTime = t; p.velocity = CGVector(dx: hangSpeed, dy: 0)
        }
        add("sitEdge", frames: 24) { p, t in p.stance = .sitEdge; p.look = CGVector(dx: 0.3 * sin(t), dy: -0.8) }
        add("peekOver", frames: 24) { p, _ in p.stance = .peekOver; p.facing = 1 }
        // 这个物种会的所有整段动作，各放一遍
        // 弹电吉他单独导出成循环的 "guitar"（一整圈三段，见下面），不进 gesture.* 这一组
        // 《创造亚当》的两个姿势要两只配合着摆才成立，不单独导出（网站会把所有 gesture.* 当成能随便做的小动作）
        let gs = s.renderer.gestures.keys.filter { $0 != GuitarRiff.gesture && !CreationSession.gestures.contains($0) }
            .sorted { $0.name < $1.name }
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
        // 弹电吉他：一整圈（groove 睁眼 → solo 闭眼迸火花 → rock 琴头扬起），按 GuitarRiff 的 12fps 格子采样，首尾接得上，
        // 网站循环播放。名字就叫 "guitar"（不带 gesture. 前缀：网站不会把它混进随机动作里，由网站自己决定什么时候弹）
        if s.renderer.gestures[GuitarRiff.gesture] != nil {
            let n = GuitarRiff.loopFrames
            add("guitar", fps: 1 / GuitarRiff.frame, frames: n) { p, t in
                p.gesture = GuitarRiff.gesture
                // 取第二圈（上一圈还没飘完的音符、火花接着画，首尾才接得上），每格取中间的时刻（不压在格子边上）
                p.gestureTime = GuitarRiff.loop + t + GuitarRiff.frame / 2
                p.gestureDuration = GuitarRiff.loop * 3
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
                // 网站按位移推进帧要用的参数（点/秒、秒、点），和上面导出动画时用的是同一份
                "runSpeed": runSpeed, "hangSpeed": hangSpeed, "climbStep": climbStep, "climbStride": m.climbStride,
                // 说话用哪种"语言"
                "speech": s.script.rawValue,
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
        // 这里故意点名：安装窗口的背景和 App 图标是品牌图，主演就是这两只，加了新物种也不换
        do {
            ctx.saveGState()
            ctx.translateBy(x: appIcon.x, y: top)
            var p = PetPose(); p.time = 0.7; p.stance = .peekOver; p.facing = 1
            PetView.drawPet(in: ctx, species: SpeciesRegistry.clawd, pose: p, particles: [])
            ctx.restoreGState()
        }
        do {
            ctx.saveGState()
            ctx.translateBy(x: appsIcon.x + 14, y: top)
            var p = PetPose(); p.time = 1.2; p.stance = .sitEdge; p.facing = -1; p.look = CGVector(dx: -0.6, dy: -0.4)
            PetView.drawPet(in: ctx, species: SpeciesRegistry.codex, pose: p, particles: [])
            ctx.restoreGState()
        }
    }

    // MARK: - App 图标（致敬米开朗基罗《创造亚当》，西斯廷天顶画，公有领域）

    /// 一种配色（v7 只留"神性"夜空一种，按强度出几张）：天空（从下往上几段颜色）、山坡和坡沿的微光、上帝身后的光、发光强度
    struct IconStyle {
        let name: String, title: String
        let sky: [(UInt32, CGFloat)]
        let hill: UInt32, hillTop: UInt32, hillShade: UInt32
        let glow: UInt32
        /// 神性的强度：星座电路、放射光、光环、斗篷和山丘的辉光、缝里的光芒都按它放大（0 = 都不画）
        var divine: CGFloat = 1
    }

    /// v7：从 v6 的暖色黄昏出发，换成深夜的"机器人创世"：深蓝紫的夜空里星点连成电路，上帝身后有放射光和光环，
    /// 斗篷边缘、山丘边缘微微发光，两根手指之间的缝发出神圣的光芒。icon-divine 是主版本，soft / strong 是强度变体
    static let iconStyles: [IconStyle] = [
        IconStyle(name: "divine", title: "神性夜空", sky: divineSky,
                  hill: 0x283b35, hillTop: 0x3f5a4c, hillShade: 0x1b2925, glow: 0xffd98a, divine: 1),
        IconStyle(name: "divine-soft", title: "神性夜空（弱）", sky: divineSky,
                  hill: 0x283b35, hillTop: 0x3f5a4c, hillShade: 0x1b2925, glow: 0xffd98a, divine: 0.6),
        IconStyle(name: "divine-strong", title: "神性夜空（强）", sky: divineSky,
                  hill: 0x283b35, hillTop: 0x3f5a4c, hillShade: 0x1b2925, glow: 0xffd98a, divine: 1.45),
    ]
    private static let divineSky: [(UInt32, CGFloat)] = [(0x3a2869, 0), (0x1c1747, 0.4), (0x0b0c26, 1)]

    /// 图标网格：1024 画布，824 × 824 的圆角方块，四边留 100，圆角约 185
    static let iconCanvas: CGFloat = 1024
    static let iconTile = CGRect(x: 100, y: 100, width: 824, height: 824)
    /// 宠物 1 点画成几个图标像素（上帝）。MACLINGS_ICON_SCALE 可以临时改（试构图用）
    static let iconScale = CGFloat(DevEnv.double("MACLINGS_ICON_SCALE") ?? 2.8)
    /// 亚当（Clawd）在图标里比上帝再放大多少（v7：躺在山坡上被挤得太小，放大到和 Codex 的比例感差不多、略大）
    static let iconAdamScale: CGFloat = 1.45
    /// 两个指尖之间那道缝的中点在图标里的位置（CG 坐标，y 向上；MACLINGS_ICON_FOCUS=x,y 临时改）：略偏左下
    static let iconFocus: CGPoint = {
        let v = (DevEnv["MACLINGS_ICON_FOCUS"] ?? "").split(separator: ",").compactMap { Double($0) }
        return v.count == 2 ? CGPoint(x: v[0], y: v[1]) : CGPoint(x: 540, y: 470)
    }()
    /// 图标里两只手臂朝对方额外倾斜多少（弧度，PetPose.creationTilt）：亚当的手往右上伸，上帝的手斜着往左下指
    static let iconAdamTilt: CGFloat = 0.1, iconGodTilt: CGFloat = 0.32
    /// 两个指尖之间那道缝的方向（从亚当的指尖指向上帝的指尖，弧度，往右上）
    static let iconGapAngle: CGFloat = 0.35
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
        let I = st.divine
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        let squircle = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
        // 投影 + 底
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: Pal.rgb(0x000000, 0.3))
        ctx.addPath(squircle); ctx.setFillColor(Pal.rgb(st.sky[0].0)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(squircle); ctx.clip()
        // 夜空
        let sky = CGGradient(colorsSpace: space, colors: st.sky.map { Pal.rgb($0.0) } as CFArray, locations: st.sky.map(\.1))!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])

        // 站位（v5 起的对角线构图）：Clawd 演亚当在左下（朝右），Codex 演上帝在右上（朝左）；
        // 两只的手臂都朝对方额外倾斜（creationTilt），两个指尖沿斜线隔开 gap，缝的中点落在 iconFocus。
        // v7：亚当按 iconAdamScale 放大（两只各用自己的缩放，缝照样按图标像素算）
        // 故意点名：图标的主演就是这两只，不跟着注册表或 SnapshotCast 变
        let adam = SpeciesRegistry.clawd, god = SpeciesRegistry.codex
        let S = iconScale, SA = iconScale * iconAdamScale
        var ap = CreationLayout.holdPose(.reclineReach, facing: 1)
        var gp = CreationLayout.holdPose(.flyReach, facing: -1)
        ap.time = 1.5; gp.time = 1.5
        ap.creationTilt = iconAdamTilt
        gp.creationTilt = iconGodTilt
        let aa = adam.renderer.anchors(for: ap, metrics: adam.metrics)
        let ga = god.renderer.anchors(for: gp, metrics: god.metrics)
        let f = iconFocus
        let gapPx = CreationLayout.gap * (S + SA) / 2
        let half = CGVector(dx: cos(iconGapAngle) * gapPx / 2, dy: sin(iconGapAngle) * gapPx / 2)
        let ax = (f.x - half.dx - aa.hand.x * SA).rounded()
        let ay = (f.y - half.dy - aa.hand.y * SA).rounded()
        // 上帝的原点对齐到 Codex 像素感的格子（原点落在格线上，像素感就不用再挪，手尖和挂载点一致）
        let cell = max(1, (S * PixelArt.size).rounded())
        let gx = ((f.x + half.dx - ga.hand.x * S) / cell).rounded() * cell
        let gy = ((f.y + half.dy - ga.hand.y * S) / cell).rounded() * cell
        func g(_ p: CGPoint) -> CGPoint { CGPoint(x: gx + p.x * S, y: gy + p.y * S) }
        let gb = ga.body
        let godC = g(CGPoint(x: gb.midX, y: gb.midY))

        // 星点：一颗颗像素小方块，几颗大的带十字光
        if I > 0 {
            var rng = SplitMix(seed: 7)
            for _ in 0..<70 {
                let p = CGPoint(x: tile.minX + CGFloat(rng.next() % 824), y: tile.minY + 260 + CGFloat(rng.next() % 564))
                let sz = CGFloat(3 + rng.next() % 3)
                ctx.setFillColor(Pal.rgb(0xe8f0ff, min(1, (0.25 + CGFloat(rng.next() % 50) / 100) * min(1, I))))
                ctx.fill(CGRect(x: (p.x / 3).rounded() * 3, y: (p.y / 3).rounded() * 3, width: sz, height: sz))
            }
            for (x, y, r) in [(205, 860, 11), (330, 790, 8), (600, 890, 9), (860, 900, 7), (160, 700, 7)] as [(CGFloat, CGFloat, CGFloat)] {
                ctx.setFillColor(Pal.rgb(0xfff6dc, min(1, 0.9 * I)))
                ctx.fill(CGRect(x: x - r, y: y - 2, width: r * 2, height: 4))
                ctx.fill(CGRect(x: x - 2, y: y - r, width: 4, height: r * 2))
            }
        }
        // 星座连成电路：几颗"星"是电路板上的焊点，横平竖直的走线连着，拐角是 45° 的斜切，淡淡的青色
        if I > 0 {
            let traces: [[CGPoint]] = [
                [CGPoint(x: 140, y: 820), CGPoint(x: 240, y: 820), CGPoint(x: 280, y: 860), CGPoint(x: 400, y: 860)],
                [CGPoint(x: 240, y: 820), CGPoint(x: 240, y: 720), CGPoint(x: 300, y: 660)],
                [CGPoint(x: 400, y: 860), CGPoint(x: 400, y: 760), CGPoint(x: 440, y: 720), CGPoint(x: 520, y: 720)],
                [CGPoint(x: 400, y: 860), CGPoint(x: 560, y: 860), CGPoint(x: 600, y: 900)],
                [CGPoint(x: 140, y: 620), CGPoint(x: 190, y: 620), CGPoint(x: 230, y: 580)],
                [CGPoint(x: 760, y: 900), CGPoint(x: 820, y: 840), CGPoint(x: 900, y: 840)],
            ]
            ctx.saveGState()
            ctx.setLineWidth(3); ctx.setLineCap(.square); ctx.setLineJoin(.miter)
            ctx.setStrokeColor(Pal.rgb(0x7fe3ff, min(0.9, 0.22 * I)))
            for tr in traces {
                ctx.move(to: tr[0]); for q in tr.dropFirst() { ctx.addLine(to: q) }
            }
            ctx.strokePath()
            ctx.setFillColor(Pal.rgb(0xb8f3ff, min(1, 0.55 * I)))
            for tr in traces { for q in [tr[0], tr[tr.count - 1]] { ctx.fill(CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10)) } }
            ctx.restoreGState()
        }

        // 上帝身后：一大团暖光，加一圈放射光（像宗教画里的光芒）
        let glow = CGGradient(colorsSpace: space, colors: [Pal.rgb(st.glow, min(0.9, 0.45 * I)), Pal.rgb(st.glow, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(glow, startCenter: godC, startRadius: 0, endCenter: godC, endRadius: 360, options: [])
        if I > 0 {
            ctx.saveGState()
            let rays = 18
            for i in 0..<rays {
                let a0 = CGFloat(i) / CGFloat(rays) * 2 * .pi + 0.1
                let a1 = a0 + .pi / CGFloat(rays) * 0.55
                let ray = CGMutablePath()
                ray.move(to: godC)
                ray.addLine(to: CGPoint(x: godC.x + cos(a0) * 520, y: godC.y + sin(a0) * 520))
                ray.addLine(to: CGPoint(x: godC.x + cos(a1) * 520, y: godC.y + sin(a1) * 520))
                ray.closeSubpath()
                ctx.addPath(ray)
            }
            ctx.clip()
            let rayFill = CGGradient(colorsSpace: space, colors: [Pal.rgb(0xffe3a0, min(0.6, 0.16 * I)), Pal.rgb(0xffe3a0, 0)] as CFArray,
                                     locations: [0.25, 1])!
            ctx.drawRadialGradient(rayFill, startCenter: godC, startRadius: 0, endCenter: godC, endRadius: 520, options: [])
            ctx.restoreGState()
        }

        // 山坡（像 v1）：山丘从左边鼓起来托住亚当，坡面照着亚当姿势身下那道坡（挂载点 seat）走，过了脚尖往右下落；
        // 坡沿一道青色的微光
        let seat = (aa.seat ?? [CGPoint(x: -72, y: 50), CGPoint(x: 45, y: 24)]).map { CGPoint(x: ax + $0.x * SA, y: ay + $0.y * SA) }
        let s0 = seat[0], s1 = seat[seat.count - 1]
        let top = CGMutablePath()
        top.move(to: CGPoint(x: tile.minX - 10, y: s0.y + 70))
        top.addQuadCurve(to: s0, control: CGPoint(x: s0.x - 30, y: s0.y + 20))
        for q in seat.dropFirst() { top.addLine(to: q) }
        top.addCurve(to: CGPoint(x: s1.x + 300, y: tile.minY - 10),
                     control1: CGPoint(x: s1.x + 90, y: s1.y - 10), control2: CGPoint(x: s1.x + 170, y: tile.minY + 120))
        let hill = top.mutableCopy()!
        hill.addLine(to: CGPoint(x: tile.minX - 10, y: tile.minY - 10))
        hill.closeSubpath()
        ctx.addPath(hill); ctx.setFillColor(Pal.rgb(st.hill)); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(hill); ctx.clip()
        ctx.setFillColor(Pal.rgb(st.hillShade, 0.6))
        ctx.fillEllipse(in: CGRect(x: tile.minX - 100, y: tile.minY - 150, width: 560, height: 320))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 22 * I, color: Pal.rgb(0x8ff5e0, min(1, 0.8 * I)))
        ctx.addPath(top); ctx.setStrokeColor(Pal.rgb(I > 0 ? 0x7fd8c0 : st.hillTop, I > 0 ? min(1, 0.55 + 0.25 * I) : 1))
        ctx.setLineWidth(10); ctx.strokePath()
        ctx.restoreGState()

        // 缝里神圣的光芒：一团白金色的光，叠一颗像素十字星
        let spark = CGGradient(colorsSpace: space, colors: [Pal.rgb(0xffffff, 1), Pal.rgb(0xfff1b0, 0.75), Pal.rgb(0xffe680, 0)] as CFArray,
                               locations: [0, 0.25, 1])!
        ctx.drawRadialGradient(spark, startCenter: f, startRadius: 0, endCenter: f, endRadius: 60 + 40 * I, options: [])

        // 上帝（斗篷边缘发光：整只带一圈暖色辉光）
        gp.props.cloak = true
        gp.castsShadow = false
        gp.props.zap = 0
        ctx.saveGState()
        if I > 0 { ctx.setShadow(offset: .zero, blur: 30 * I, color: Pal.rgb(0xffcf7a, min(1, 0.7 * I))) }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.translateBy(x: gx, y: gy)
        ctx.scaleBy(x: S, y: S)
        PetView.drawPet(in: ctx, species: god, pose: gp, particles: [])
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        // 亚当
        ctx.saveGState()
        ctx.translateBy(x: ax, y: ay)
        ctx.scaleBy(x: SA, y: SA)
        // 山坡上面画过了：不再画姿势自带的那道小土坡，也不画影子（他躺在坡上）
        ap.props.seatHidden = true
        ap.castsShadow = false
        PetView.drawPet(in: ctx, species: adam, pose: ap, particles: [])
        ctx.restoreGState()
        // 缝里的像素十字星（画在两只上面，小尺寸下也看得出那里在发光）
        if I > 0 {
            let q: CGFloat = 6
            ctx.setFillColor(Pal.rgb(0xffffff, 0.95))
            let c = CGPoint(x: (f.x / q).rounded() * q, y: (f.y / q).rounded() * q)
            ctx.fill(CGRect(x: c.x - q / 2, y: c.y - q * 2.5, width: q, height: q * 5))
            ctx.fill(CGRect(x: c.x - q * 2.5, y: c.y - q / 2, width: q * 5, height: q))
            ctx.setFillColor(Pal.rgb(0x9ff0ff, min(1, 0.8 * I)))
            for (dx, dy) in [(-2, -2), (2, -2), (-2, 2), (2, 2)] as [(CGFloat, CGFloat)] {
                ctx.fill(CGRect(x: c.x + dx * q - q / 2, y: c.y + dy * q - q / 2, width: q, height: q))
            }
        }
        ctx.restoreGState()
    }

    /// 图标里撒星点用的小随机数（固定种子，每次导出一样）
    private struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> Int {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return Int((z ^ (z >> 31)) % 1_000_000)
        }
    }
}
#endif
