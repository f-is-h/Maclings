#if DEBUG
import AppKit

/// 小组件之家快照：MACLINGS_SNAPSHOT_SET=home。三格：白天挂满 12 样装饰；晚上有人在家睡觉（门缝透光、挂 Zz 牌子）；
/// 门开着、绳梯放下来，Codex 在爬，Clawd 正钻进门里（身子在小组件里的那部分不画）。
enum SnapshotHome {
    static func render(to path: String) {
        let cellW: CGFloat = 400, H: CGFloat = 380, scale: CGFloat = 2
        let size = CGSize(width: cellW * 3, height: H)
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for i in 0..<3 {
            let ox = CGFloat(i) * cellW
            let cell = CGRect(x: ox, y: 0, width: cellW, height: H)
            ctx.setFillColor(i == 1 ? CGColor(red: 0.16, green: 0.2, blue: 0.3, alpha: 1) : CGColor(red: 0.62, green: 0.74, blue: 0.62, alpha: 1))
            ctx.fill(cell)
            // 假的小组件：360×150，顶上贴着画布上沿
            let widget = CGRect(x: ox + 20, y: H - 160, width: 360, height: 150)
            let wp = CGPath(roundedRect: widget, cornerWidth: 20, cornerHeight: 20, transform: nil)
            ctx.addPath(wp); ctx.setFillColor(CGColor(gray: 0.97, alpha: 0.92)); ctx.fillPath()
            ("小组件" as NSString).draw(at: CGPoint(x: widget.minX + 18, y: widget.maxY - 34),
                                     withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.gray])
            var s = HomeScene(widget: widget, hatchX: widget.midX)
            // 第一格 Claude 家、第二格 Codex 家、第三格 Claude 家
            s.style = i == 1 ? SpeciesRegistry.codex.home : SpeciesRegistry.claude.home
            s.decor = HomeDecor.allCases
            s.time = 2.3
            switch i {
            case 1:
                s.night = true; s.occupied = true; s.sleeping = true
            case 2:
                s.decor = [.nameplate, .lantern, .bunting, .windChime]
                s.hatchOpen = 1; s.rolled = false; s.occupied = true
                s.sparkle = (.windChime, 1.0)
            default: break
            }
            HomeArt.draw(s, in: ctx, bounds: cell)
            guard i == 2 else { continue }
            let floor: CGFloat = 16
            let codex = SpeciesRegistry.codex, clawd = SpeciesRegistry.all.first { $0.id != codex.id } ?? codex
            HomeArt.ladder(in: ctx, bounds: cell, x: widget.midX, top: widget.minY, bottom: floor,
                           spacing: codex.metrics.climbStride, origin: floor + codex.metrics.climbGrip)
            ctx.setFillColor(CGColor(gray: 0.3, alpha: 0.5)); ctx.fill(CGRect(x: ox, y: 0, width: cellW, height: floor))
            // 爬绳梯的 Codex、钻进门的 Clawd（身子在小组件里的部分不画）
            for (sp, y, ph) in [(codex, floor + codex.metrics.climbStride * 5, CGFloat(0.3)), (clawd, widget.minY - clawd.metrics.height * 0.45, CGFloat(-1))] {
                var p = PetPose()
                p.stance = .climb; p.facing = 1; p.grounded = false
                p.climbPhase = ph; p.climbDir = 1
                ClimbMove.layout(&p, metrics: sp.metrics, pulled: 0, holdOffset: sp.metrics.climbGrip, holds: false)
                let x = widget.midX - sp.metrics.bodyWidth / 2
                p.occluders = [widget.offsetBy(dx: -x, dy: -y)]
                ctx.saveGState()
                ctx.translateBy(x: x, y: y)
                PetView.clipOccluders(ctx, p, bounds: cell.offsetBy(dx: -x, dy: -y))
                PetView.drawPet(in: ctx, species: sp, pose: p, particles: [], screenOrigin: CGPoint(x: x, y: y))
                ctx.restoreGState()
            }
        }
        guard let img = ctx.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("小组件之家快照 → \(path)")
    }
}
#endif
