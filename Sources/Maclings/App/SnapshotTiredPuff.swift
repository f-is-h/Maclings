import AppKit

/// 累了喘气的白雾逐帧自测：MACLINGS_SNAPSHOT_SET=tiredpuff。
/// Codex 站着、累到底（tired = 1），从 0 秒起每 1/60 秒画一帧，共 60 帧，10 列一行，只截头顶那一块。
enum SnapshotTiredPuff {
    static func render(to path: String) {
        let s = SpeciesRegistry.codex
        let frames = 60, cols = 10
        let cw: CGFloat = 90, ch: CGFloat = 110, scale: CGFloat = 2
        let rows = (frames + cols - 1) / cols
        let size = CGSize(width: cw * CGFloat(cols), height: ch * CGFloat(rows))
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.55, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        let t0 = Double(ProcessInfo.processInfo.environment["MACLINGS_PUFF_T0"] ?? "") ?? 10
        for i in 0..<frames {
            var p = PetPose()
            p.time = t0 + Double(i) / 60
            p.props.tired = 1
            p.props.pant = 1
            p.castsShadow = false
            let col = i % cols, row = i / cols
            let x = CGFloat(col) * cw + cw / 2, y = size.height - CGFloat(row + 1) * ch + 8
            ctx.saveGState()
            ctx.clip(to: CGRect(x: CGFloat(col) * cw + 1, y: size.height - CGFloat(row + 1) * ch + 1, width: cw - 2, height: ch - 2))
            ctx.translateBy(x: x, y: y)
            PetView.drawPet(in: ctx, species: s, pose: p, particles: [], screenOrigin: CGPoint(x: x, y: y))
            ctx.restoreGState()
        }
        guard let img = ctx.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("白雾逐帧自测 → \(path)")
    }
}
