#if DEBUG
import AppKit

/// 累了喘气的白雾逐帧自测：MACLINGS_SNAPSHOT_SET=tiredpuff。
/// 有像素感的那只主演（默认 Codex，见 SnapshotCast.pixelated）站着、累到底（tired = 1），每 1/60 秒画一帧，共 60 帧，10 列一行。
/// `MACLINGS_PUFF_T0=900 MACLINGS_PUFF_DK=0.0013889` 模拟跑了一刻钟、在地上恢复体力（累每帧减 1/720）：
/// 白雾应该照样一口一口平滑地变；加 `MACLINGS_PUFF_OLD=1` 用旧算法（time × 随累变的速率）对照，会一帧大一帧小。
enum SnapshotTiredPuff {
    static func render(to path: String) {
        let s = SnapshotCast.pixelated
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
        let env = DevEnv.all
        let t0 = Double(env["MACLINGS_PUFF_T0"] ?? "") ?? 10
        // 模拟真实运行：在地上恢复体力时"累"每帧减一点（1/720），从 0.9 开始
        let dk = CGFloat(Double(env["MACLINGS_PUFF_DK"] ?? "") ?? 0)
        // 和宠物一样按当前快慢累加进度（MACLINGS_PUFF_OLD=1 不给，退回按 time 算的旧算法对照）
        let old = env["MACLINGS_PUFF_OLD"] != nil
        var pantClock = t0 * 0.96, sweatClock = t0 * 9 * 0.96
        for i in 0..<frames {
            var p = PetPose()
            p.time = t0 + Double(i) / 60
            p.props.tired = dk > 0 ? 0.9 - dk * CGFloat(i) : 1
            p.props.pant = 1
            let k = Double(p.props.tired)
            pantClock += (1.0 / 60) * (0.6 + 0.4 * k)
            sweatClock += (1.0 / 60) * 9 * (0.8 + 0.4 * k)
            if !old { p.props.pantClock = pantClock; p.props.sweatClock = sweatClock }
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
#endif
