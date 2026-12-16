// 生成网站的链接预览图 Website/site/og.png（1200×630）：夜空壁纸 + 两只宠物 + 标题
// 用法（在仓库根目录）：swiftc -O -o .build/website-og scripts/website-og.swift && .build/website-og
// 宠物外形重新导出、或标题文案变了之后跑一次。精灵图取自 Website/site/pets/
import AppKit

let site = FileManager.default.currentDirectoryPath + "/Website/site/"
let W = 1200, H = 630
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
// CG 原点在左下，统一翻成左上
ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)

// 背景渐变
let grad = CGGradient(colorsSpace: cs, colors: [rgb(0x120c2e), rgb(0x2a1f5c), rgb(0x4a2a73)] as CFArray, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: H), options: [])
// 像素星星
var seed: UInt64 = 11
func rnd() -> CGFloat { seed = (seed &* 16807) % 2147483647; return CGFloat(seed) / 2147483647 }
ctx.setFillColor(rgb(0xfff3c4))
for _ in 0..<120 { let s: CGFloat = rnd() < 0.15 ? 6 : 3; ctx.fill(CGRect(x: floor(rnd() * 400) * 3, y: floor(rnd() * 120) * 3, width: s, height: s)) }
// 月亮
ctx.setFillColor(rgb(0xffe9a8)); ctx.fillEllipse(in: CGRect(x: 1040, y: 40, width: 110, height: 110))
ctx.setFillColor(rgb(0x1e1546)); ctx.fillEllipse(in: CGRect(x: 1066, y: 28, width: 98, height: 98))
// 远处的像素山和地面
ctx.setFillColor(rgb(0x3a2466))
var x = 0; while x < W { let h = 60 + Int((sin(Double(x) / 90) + 1) * 30); ctx.fill(CGRect(x: x, y: H - 120 - h, width: 24, height: h + 120)); x += 24 }
ctx.setFillColor(rgb(0x241848)); ctx.fill(CGRect(x: 0, y: H - 110, width: W, height: 110))

// 宠物：从网站导出的精灵图里取一帧，最近邻放大
func frame(_ pet: String, _ anim: String, _ i: Int, cols: Int) -> CGImage? {
    guard let img = NSImage(contentsOfFile: site + "pets/\(pet)/anims/\(anim).png"),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let cw = cg.width / cols, ch = 400
    return cg.cropping(to: CGRect(x: (i % cols) * cw, y: (i / cols) * ch, width: cw, height: ch))
}
func draw(_ im: CGImage?, x: CGFloat, footY: CGFloat, scale: CGFloat, flip: Bool = false) {
    guard let im = im else { return }
    let w = CGFloat(im.width) * scale, h = CGFloat(im.height) * scale
    ctx.saveGState()
    ctx.interpolationQuality = .none
    ctx.translateBy(x: x, y: footY)
    if flip { ctx.scaleBy(x: -1, y: 1) }
    ctx.scaleBy(x: 1, y: -1)               // 图片按 CG 原生方向画
    ctx.draw(im, in: CGRect(x: -w / 2, y: 0, width: w, height: h))
    ctx.restoreGState()
}
draw(frame("claude", "idle", 0, cols: 12), x: 800, footY: CGFloat(H) - 30, scale: 1.05)
draw(frame("codex", "idle", 0, cols: 12), x: 1010, footY: CGFloat(H) - 30, scale: 1.05, flip: true)

// 文字：实色描边 + 右下投影（和网站横幅一样），再填色
func text(_ s: String, font: NSFont, color: CGColor, at p: CGPoint, outline: CGFloat) {
    let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
    let ink = NSColor(cgColor: rgb(0x1d1530))!
    if outline != 0 {
        // 和网站的 --outline 一样：8 个方向零模糊的实色描边，再加一层右下投影
        let st: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        let o = abs(outline) / 3
        for (dx, dy) in [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (2, 2), (1.5, 2), (2, 1.5)] as [(CGFloat, CGFloat)] {
            NSAttributedString(string: s, attributes: st).draw(at: CGPoint(x: p.x + dx * o, y: p.y + dy * o))
        }
    }
    NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: color)!]).draw(at: p)
    NSGraphicsContext.restoreGraphicsState()
}
let big = NSFont(name: "ChalkboardSE-Bold", size: 132) ?? NSFont.boldSystemFont(ofSize: 132)
let mid = NSFont(name: "ChalkboardSE-Bold", size: 40) ?? NSFont.boldSystemFont(ofSize: 40)
let small = NSFont(name: "ChalkboardSE-Regular", size: 28) ?? NSFont.systemFont(ofSize: 28)
text("Maclings", font: big, color: rgb(0xff7a59), at: CGPoint(x: 64, y: 120), outline: -16)
text("two tiny pets took over this Mac.", font: mid, color: rgb(0xfff8ec), at: CGPoint(x: 70, y: 300), outline: -12)
text("can you get them all to sleep?", font: mid, color: rgb(0xffe66d), at: CGPoint(x: 70, y: 356), outline: -12)
text("free · open source · macOS 14+", font: small, color: rgb(0xd6cfff), at: CGPoint(x: 72, y: 520), outline: 0)
text("maclings.fi5h.xyz", font: small, color: rgb(0xfff8ec), at: CGPoint(x: 72, y: 560), outline: 0)

let out = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: out)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: site + "og.png"))
print("ok")
