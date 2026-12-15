#if DEBUG
import AppKit

/// 弹电吉他的快照：MACLINGS_SNAPSHOT_SET=guitar（建议带 MACLINGS_PIXEL=1）。
/// 每个物种两行：三段（groove 睁眼 / solo 闭眼 / rock 琴头扬起）各取一拍的 5 格，再加朝左、戴墨镜和睡帽（看挂载点）、
/// 一圈里的几个重拍。红点是挂载点 hand（按琴颈的手），蓝点是 otherHand（扫弦的手），绿点是 headTop。
enum SnapshotGuitar {
    static func render(to path: String) {
        let species = SpeciesRegistry.all
        func pose(_ i: Int, facing: CGFloat = 1, _ f: (inout PetPose) -> Void = { _ in }) -> PetPose {
            var p = PetPose()
            p.time = 0.7
            p.facing = facing
            p.gesture = GuitarRiff.gesture
            p.gestureTime = (Double(i) + 0.5) * GuitarRiff.frame
            p.gestureDuration = GuitarRiff.loop
            f(&p)
            return p
        }
        let per = GuitarRiff.beatFrames * GuitarRiff.beatsPerSection
        var cells: [(String, PetPose)] = []
        for (si, name) in ["groove", "solo", "rock"].enumerated() {
            for k in 0..<GuitarRiff.beatFrames {
                let i = si * per + GuitarRiff.beatFrames + k   // 段里的第 2 拍（不是重拍）
                cells.append(("\(name) 第\(i)格", pose(i)))
            }
        }
        cells += [
            ("groove 重拍 第0格", pose(0)), ("solo 重拍 第20格", pose(per)), ("rock 重拍 第40格", pose(2 * per)),
            ("朝左 groove", pose(per / 2, facing: -1)), ("朝左 rock", pose(2 * per + 1, facing: -1)),
            ("墨镜", pose(per + 1) { $0.props.sunglasses = true }), ("睡帽", pose(2 * per + 1) { $0.props.nightcap = true }),
            ("眨眼 groove", pose(3) { $0.eyeOpen = 0 }),
        ]
        let cols = 9
        let rowsPer = (cells.count + cols - 1) / cols
        let cellW: CGFloat = 150, cellH: CGFloat = 170
        let width = cellW * CGFloat(cols), height = cellH * CGFloat(rowsPer * species.count)
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (si, s) in species.enumerated() {
            for (ci, (name, p)) in cells.enumerated() {
                let row = si * rowsPer + ci / cols
                let ox = CGFloat(ci % cols) * cellW, oy = height - CGFloat(row + 1) * cellH
                let r = CGRect(x: ox, y: oy, width: cellW, height: cellH)
                ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
                ctx.setLineWidth(1)
                ctx.stroke(r)
                ("\(s.displayName) \(name)" as NSString).draw(at: CGPoint(x: r.minX + 4, y: r.maxY - 15),
                    withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.darkGray])
                ctx.saveGState()
                ctx.translateBy(x: ox + cellW / 2, y: oy + 30)
                ctx.setFillColor(CGColor(srgbRed: 0.78, green: 0.84, blue: 0.72, alpha: 1))
                ctx.fill(CGRect(x: -cellW / 2, y: -8, width: cellW, height: 8))
                PetView.drawPet(in: ctx, species: s, pose: p, particles: [])
                let a = s.renderer.anchors(for: p, metrics: s.metrics)
                for (pt, c) in [(a.hand, (0.9, 0.1, 0.1)), (a.otherHand, (0.1, 0.3, 0.95)), (a.headTop, (0.1, 0.7, 0.2))] {
                    ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
                    ctx.fillEllipse(in: CGRect(x: pt.x - 1.2, y: pt.y - 1.2, width: 2.4, height: 2.4))
                }
                ctx.restoreGState()
            }
        }
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        print("弹吉他快照 → \(path)")
    }
}
#endif
