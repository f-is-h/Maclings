// 图标候选：用网站导出的宠物精灵图（Website/site/pets）拼几种造型，每种出 1024 大图，再出一张各尺寸缩小的对比图。
// 用法：swiftc -O -o .build/icon-candidates scripts/icon-candidates.swift && .build/icon-candidates <输出目录>
// 精灵图已经在仓库里；改了外形要更新时跑 scripts/export-website-pets.sh（不要把 MACLINGS_EXPORT_SPRITES 直接指向 Website/，它会先删掉那里的 anims/）
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : root.appendingPathComponent("build/icons").path
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

// MARK: 精灵帧

struct Anim { let img: CGImage; let frames: Int; let cols: Int }
var cache: [String: Anim] = [:]
func anim(_ pet: String, _ name: String) -> Anim {
    let key = pet + "/" + name
    if let a = cache[key] { return a }
    let petDir = root.appendingPathComponent("Website/site/pets/\(pet)")
    let json = try! JSONSerialization.jsonObject(with: Data(contentsOf: petDir.appendingPathComponent("pet.json"))) as! [String: Any]
    let list = json["anims"] as! [[String: Any]]
    let a = list.first { $0["name"] as! String == name }!
    let src = CGImageSourceCreateWithURL(petDir.appendingPathComponent(a["file"] as! String) as CFURL, nil)!
    let r = Anim(img: CGImageSourceCreateImageAtIndex(src, 0, nil)!, frames: a["frames"] as! Int, cols: a["cols"] as! Int)
    cache[key] = r
    return r
}
/// 一帧：320×400 像素（160×200 点 ×2），脚底在 (160, 320)（从左上角量）
func frame(_ pet: String, _ name: String, _ i: Int) -> CGImage {
    let a = anim(pet, name)
    let k = i % a.frames
    return a.img.cropping(to: CGRect(x: k % a.cols * 320, y: k / a.cols * 400, width: 320, height: 400))!
}

/// 把一帧画到 ctx：foot 是脚底在画布上的位置（CG 坐标，y 向上），s 是每个导出像素放大几倍，flip 水平翻转
func put(_ ctx: CGContext, _ pet: String, _ name: String, _ i: Int, foot: CGPoint, s: CGFloat, flip: Bool = false) {
    let img = frame(pet, name, i)
    ctx.saveGState()
    ctx.interpolationQuality = .none
    ctx.translateBy(x: foot.x, y: foot.y)
    if flip { ctx.scaleBy(x: -1, y: 1) }
    // 帧的脚底在 (160, 320)，CG 里图片底边在下：脚底离底边 80 像素
    ctx.draw(img, in: CGRect(x: -160 * s, y: -80 * s, width: 320 * s, height: 400 * s))
    ctx.restoreGState()
}

// MARK: 底板

let S: CGFloat = 1024
/// macOS 图标网格：824×824 的圆角方块，四边留 100，圆角约 185
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
func squircle(_ r: CGRect = tile) -> CGPath { CGPath(roundedRect: r, cornerWidth: 185, cornerHeight: 185, transform: nil) }
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func gradient(_ ctx: CGContext, _ top: UInt32, _ bottom: UInt32, in r: CGRect) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(bottom), rgb(top)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
}
/// 底板：投影 + 圆角方块 + 内容（裁在方块里）
func base(_ ctx: CGContext, clip: Bool = true, _ body: () -> Void) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.28))
    ctx.addPath(squircle()); ctx.setFillColor(rgb(0xffffff)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    if clip { ctx.addPath(squircle()); ctx.clip() }
    body()
    ctx.restoreGState()
}

// MARK: 候选

typealias Design = (name: String, title: String, draw: (CGContext) -> Void)
var designs: [Design] = []

// 1. 小窗口：奶油色窗口，Clawd 趴在顶边往下看，Codex 扒在右边往上爬
designs.append(("window", "小窗口", { ctx in
    base(ctx) {
        gradient(ctx, 0xffe9c7, 0xf7c98f, in: tile)
        let win = CGRect(x: 210, y: 190, width: 560, height: 470)
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x8a4b12, 0.3))
        ctx.addPath(CGPath(roundedRect: win, cornerWidth: 40, cornerHeight: 40, transform: nil)); ctx.setFillColor(rgb(0xfffaf2)); ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.addPath(CGPath(roundedRect: CGRect(x: win.minX, y: win.maxY - 70, width: win.width, height: 70), cornerWidth: 40, cornerHeight: 40, transform: nil))
        ctx.setFillColor(rgb(0xf1e2cc)); ctx.fillPath()
        ctx.fill(CGRect(x: win.minX, y: win.maxY - 70, width: win.width, height: 30))
        for (i, c) in [0xff6159, 0xffbd2e, 0x28c941].enumerated() {
            ctx.setFillColor(rgb(UInt32(c))); ctx.fillEllipse(in: CGRect(x: win.minX + 36 + CGFloat(i) * 46, y: win.maxY - 48, width: 26, height: 26))
        }
        put(ctx, "claude", "peekOver", 4, foot: CGPoint(x: 400, y: win.maxY - 4), s: 1.6)
        put(ctx, "codex", "climb", 6, foot: CGPoint(x: win.maxX + 40, y: 260), s: 1.25, flip: true)
    }
}))

// 2. 鼻涕泡：夜空，大泡泡里 Clawd 睡着飘
designs.append(("bubble", "鼻涕泡", { ctx in
    base(ctx) {
        gradient(ctx, 0x1d2453, 0x4b3a8c, in: tile)
        for (x, y, r) in [(230, 780, 6), (790, 820, 5), (700, 300, 4), (260, 330, 4), (850, 560, 6), (180, 560, 3)] as [(CGFloat, CGFloat, CGFloat)] {
            ctx.setFillColor(rgb(0xfff3c4, 0.9)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        let c = CGPoint(x: 512, y: 540), R: CGFloat = 300
        ctx.setFillColor(rgb(0xbfe6ff, 0.22)); ctx.fillEllipse(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        ctx.setStrokeColor(rgb(0xdff3ff, 0.9)); ctx.setLineWidth(10); ctx.strokeEllipse(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        ctx.setStrokeColor(rgb(0xffffff, 0.8)); ctx.setLineWidth(18); ctx.setLineCap(.round)
        ctx.addArc(center: c, radius: R - 50, startAngle: 2.2, endAngle: 2.7, clockwise: false); ctx.strokePath()
        put(ctx, "claude", "sleep", 20, foot: CGPoint(x: 512, y: 380), s: 2.6)
    }
}))

// 3. 迷你桌面：菜单栏下倒挂 Clawd，Dock 上坐着 Codex
designs.append(("desktop", "迷你桌面", { ctx in
    base(ctx) {
        gradient(ctx, 0x7fc8f8, 0xf9a8d4, in: tile)
        ctx.setFillColor(rgb(0xffffff, 0.75)); ctx.fill(CGRect(x: 100, y: 850, width: 824, height: 74))
        let dock = CGRect(x: 190, y: 150, width: 644, height: 130)
        ctx.addPath(CGPath(roundedRect: dock, cornerWidth: 44, cornerHeight: 44, transform: nil)); ctx.setFillColor(rgb(0xffffff, 0.55)); ctx.fillPath()
        for (i, c) in [0xff8a5b, 0x5b8cff, 0x48c78e, 0xffc94d].enumerated() {
            let r = CGRect(x: dock.minX + 40 + CGFloat(i) * 150, y: dock.minY + 25, width: 80, height: 80)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 20, cornerHeight: 20, transform: nil)); ctx.setFillColor(rgb(UInt32(c))); ctx.fillPath()
        }
        put(ctx, "claude", "hang", 3, foot: CGPoint(x: 360, y: 850 - 48 * 1.7 * 2), s: 1.7)
        put(ctx, "codex", "sitEdge", 8, foot: CGPoint(x: 650, y: dock.maxY), s: 1.6, flip: true)
    }
}))

// 4. 两张大脸：斜着一分为二，左橙右蓝，各一张放大的脸
designs.append(("faces", "两张大脸", { ctx in
    base(ctx) {
        ctx.setFillColor(rgb(0xf6d2b8)); ctx.fill(tile)
        ctx.move(to: CGPoint(x: 620, y: 100)); ctx.addLine(to: CGPoint(x: 924, y: 100)); ctx.addLine(to: CGPoint(x: 924, y: 924)); ctx.addLine(to: CGPoint(x: 400, y: 924)); ctx.closePath()
        ctx.setFillColor(rgb(0xc9dcff)); ctx.fillPath()
        put(ctx, "claude", "idle", 0, foot: CGPoint(x: 330, y: 170), s: 4.2)
        put(ctx, "codex", "idle", 0, foot: CGPoint(x: 720, y: 330), s: 3.3, flip: true)
    }
}))

// 5. 叠罗汉：Codex 站着，Clawd 站在它头上，两只都挥手
designs.append(("stack", "叠罗汉", { ctx in
    base(ctx) {
        gradient(ctx, 0xfff4d6, 0xffd6a5, in: tile)
        ctx.setFillColor(rgb(0xe9b98a)); ctx.fill(CGRect(x: 100, y: 100, width: 824, height: 120))
        let s: CGFloat = 2.6
        put(ctx, "codex", "gesture.wave", 6, foot: CGPoint(x: 512, y: 210), s: s)
        put(ctx, "claude", "gesture.wave", 8, foot: CGPoint(x: 512, y: 210 + 64.22 * s * 2 - 18), s: 2.2)
    }
}))

// 6. 降落伞：天空里两顶降落伞
designs.append(("parachute", "降落伞", { ctx in
    base(ctx) {
        gradient(ctx, 0x8fd3ff, 0xe8f7ff, in: tile)
        for (x, y, w) in [(250, 300, 160), (720, 700, 200), (520, 180, 120)] as [(CGFloat, CGFloat, CGFloat)] {
            ctx.setFillColor(rgb(0xffffff, 0.85))
            ctx.fillEllipse(in: CGRect(x: x - w / 2, y: y, width: w, height: w * 0.4))
            ctx.fillEllipse(in: CGRect(x: x - w / 4, y: y + w * 0.12, width: w * 0.6, height: w * 0.45))
        }
        put(ctx, "claude", "parachute", 3, foot: CGPoint(x: 360, y: 290), s: 1.7)
        put(ctx, "codex", "parachute", 9, foot: CGPoint(x: 680, y: 440), s: 1.45, flip: true)
    }
}))

// 7. 趴在图标顶上：不裁边，Clawd 趴在方块顶边、Codex 坐在右下角边上，身子探出方块外
designs.append(("perched", "趴在图标上", { ctx in
    base(ctx, clip: false) {
        ctx.saveGState(); ctx.addPath(squircle()); ctx.clip()
        gradient(ctx, 0xff9f6b, 0xe0603a, in: tile)
        // 方块正面画一个 >_ 和一个小星星
        ctx.setStrokeColor(rgb(0xffffff, 0.92)); ctx.setLineWidth(46); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: 300, y: 620)); ctx.addLine(to: CGPoint(x: 440, y: 500)); ctx.addLine(to: CGPoint(x: 300, y: 380)); ctx.strokePath()
        ctx.move(to: CGPoint(x: 500, y: 380)); ctx.addLine(to: CGPoint(x: 700, y: 380)); ctx.strokePath()
        ctx.restoreGState()
        put(ctx, "claude", "peekOver", 4, foot: CGPoint(x: 470, y: 924 - 4), s: 1.5)
        put(ctx, "codex", "sitEdge", 8, foot: CGPoint(x: 780, y: 230), s: 1.25)
    }
}))

// 8. 涂鸦：白纸上蜡笔画的心，两只并排站在下面
designs.append(("doodle", "涂鸦", { ctx in
    base(ctx) {
        ctx.setFillColor(rgb(0xfffdf6)); ctx.fill(tile)
        ctx.setStrokeColor(rgb(0xe5484d, 0.85)); ctx.setLineWidth(26); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        let p = CGMutablePath()
        for i in 0...60 {
            let t = CGFloat(i) / 60 * 2 * .pi
            let x = 16 * pow(sin(t), 3), y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
            let q = CGPoint(x: 512 + x * 15, y: 640 + y * 15)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        ctx.addPath(p); ctx.strokePath()
        put(ctx, "claude", "gesture.cheer", 6, foot: CGPoint(x: 370, y: 200), s: 2)
        put(ctx, "codex", "gesture.cheer", 6, foot: CGPoint(x: 660, y: 200), s: 1.7, flip: true)
    }
}))

// 9～11. 创造亚当（米开朗基罗，公有领域）：左下 Clawd 半躺在山坡上懒懒地伸手，右上 Codex 裹着红斗篷飞来使劲伸手，
// 两只的手在正中间差一点碰上，中间一点小火花
func creation(_ ctx: CGContext, sky: (UInt32, UInt32), hill: UInt32, cloak: UInt32, spark: Bool) {
    gradient(ctx, sky.0, sky.1, in: tile)
    // 山坡
    ctx.setFillColor(rgb(hill))
    ctx.move(to: CGPoint(x: 100, y: 100)); ctx.addLine(to: CGPoint(x: 100, y: 470))
    ctx.addCurve(to: CGPoint(x: 600, y: 100), control1: CGPoint(x: 330, y: 470), control2: CGPoint(x: 470, y: 300))
    ctx.closePath(); ctx.fillPath()
    // 红斗篷：一团鼓起来的椭圆，裹着 Codex
    ctx.saveGState()
    ctx.translateBy(x: 690, y: 530); ctx.rotate(by: -0.35)
    ctx.setFillColor(rgb(cloak)); ctx.fillEllipse(in: CGRect(x: -210, y: -150, width: 420, height: 300))
    ctx.setStrokeColor(rgb(0x000000, 0.12)); ctx.setLineWidth(10)
    ctx.strokeEllipse(in: CGRect(x: -170, y: -110, width: 340, height: 220))
    ctx.restoreGState()
    // Clawd 伸手（point 第 16 帧，手朝右），Codex 出拳的那一帧翻过来朝左
    put(ctx, "claude", "gesture.point", 16, foot: CGPoint(x: 300, y: 340), s: 2.3)
    put(ctx, "codex", "gesture.wave", 12, foot: CGPoint(x: 662, y: 395), s: 2.0)
    if spark {
        ctx.setFillColor(rgb(0xfff2a8))
        let c = CGPoint(x: 516, y: 524)
        for (dx, dy, w, h) in [(-3, -16, 6, 32), (-16, -3, 32, 6)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            ctx.fill(CGRect(x: c.x + dx, y: c.y + dy, width: w, height: h))
        }
    }
}
designs.append(("creation-fresco", "创造亚当·壁画", { ctx in
    base(ctx) { creation(ctx, sky: (0xe9dcc0, 0xc9b48e), hill: 0x8a9a5b, cloak: 0xc0392b, spark: true) }
}))
designs.append(("creation-sky", "创造亚当·天空", { ctx in
    base(ctx) { creation(ctx, sky: (0x8fd3ff, 0xe8f7ff), hill: 0x7cc46a, cloak: 0xff6b6b, spark: true) }
}))
designs.append(("creation-dusk", "创造亚当·黄昏", { ctx in
    base(ctx) { creation(ctx, sky: (0xffb88c, 0xffe3b3), hill: 0x6f9e5a, cloak: 0x8e44ad, spark: true) }
}))

// MARK: 输出

func render(_ d: Design, size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / S, y: CGFloat(size) / S)
    ctx.interpolationQuality = .high
    d.draw(ctx)
    return ctx.makeImage()!
}
func save(_ img: CGImage, _ path: String) {
    try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

// 对比图：每行一个候选，依次是 512、128、64、32、16（小尺寸按 Finder 实际大小原样画，不放大）
let sizes = [256, 128, 64, 32, 16]
let rowH = 290, labelW = 150
let sheetW = labelW + sizes.reduce(0) { $0 + $1 + 30 }
let sheet = CGContext(data: nil, width: sheetW, height: rowH * designs.count, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
sheet.setFillColor(rgb(0xececec)); sheet.fill(CGRect(x: 0, y: 0, width: sheetW, height: rowH * designs.count))
NSGraphicsContext.current = NSGraphicsContext(cgContext: sheet, flipped: false)
for (i, d) in designs.enumerated() {
    save(render(d, size: 1024), "\(out)/\(i + 1)-\(d.name).png")
    let y = rowH * (designs.count - 1 - i)
    ("\(i + 1). \(d.title)" as NSString).draw(at: CGPoint(x: 12, y: y + rowH / 2), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 18)])
    var x = labelW
    for s in sizes {
        sheet.draw(render(d, size: s), in: CGRect(x: x, y: y + (rowH - s) / 2, width: s, height: s))
        x += s + 30
    }
}
save(sheet.makeImage()!, "\(out)/compare.png")
print("图标候选 → \(out)")
