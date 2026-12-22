#if DEBUG
import AppKit

/// 《创造亚当》的快照：MACLINGS_SNAPSHOT_SET=creation。
/// 上半部分：每个物种两个姿势的几个进度帧、左右朝向（红点是挂载点 hand，蓝点是 otherHand，两道短横线是指尖高度的约定）；
/// 下半部分：两只按 CreationLayout 摆在一起的完整构图（四种搭配：默认、角色互换、各自左右镜像），右边是两个指尖的放大图。
enum SnapshotCreation {
    static func render(to path: String) {
        let species = SpeciesRegistry.all
        func pose(_ i: Intent, _ t: Double, facing: CGFloat = 1, _ f: (inout PetPose) -> Void = { _ in }) -> PetPose {
            var p = CreationLayout.holdPose(i, facing: facing, time: t)
            f(&p)
            return p
        }
        let recline: [(String, PetPose)] = [0.05, 0.18, 0.35, 0.55, 0.75, 1.0, 1.5, 2.6, 4.1].map { t in
            (String(format: "半躺 %.2f", t), pose(.reclineReach, t))
        } + [("半躺 朝左", pose(.reclineReach, 1.5, facing: -1)), ("半躺 眨眼", pose(.reclineReach, 1.5) { $0.eyeOpen = 0 })]
        let fly: [(String, PetPose)] = [0.1, 0.3, 0.45, 0.6, 0.8, 1.5, 1.95].map { t in
            (String(format: "飞来 %.2f", t), pose(.flyReach, t) { $0.props.cloak = true; $0.props.cloakOn = CGFloat(min(1, t / 0.9)) })
        } + [("飞来 朝左", pose(.flyReach, 1.5, facing: -1) { $0.props.cloak = true }),
             ("飞来 不带斗篷", pose(.flyReach, 1.5)),
             ("飞来 斗篷收起 0.4", pose(.flyReach, 1.5) { $0.props.cloak = false; $0.props.cloakOn = 0.4 })]
        let rows: [[(String, PetPose)]] = species.flatMap { _ in [recline, fly] }

        let cellW: CGFloat = 180, cellH: CGFloat = 190, cols = max(recline.count, fly.count)
        let pairW: CGFloat = 460, pairH: CGFloat = 210, zoomW: CGFloat = 360
        let pairs = combos()
        let width = max(cellW * CGFloat(cols), pairW + zoomW)
        let height = cellH * CGFloat(rows.count) + pairH * CGFloat(pairs.count)
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

        // 上半部分：单只的进度帧
        for (ri, row) in rows.enumerated() {
            let s = species[ri / 2]
            let oy = height - CGFloat(ri + 1) * cellH
            for (ci, (name, p)) in row.enumerated() {
                let ox = CGFloat(ci) * cellW
                frame(ctx, CGRect(x: ox, y: oy, width: cellW, height: cellH), "\(s.displayName) \(name)")
                ctx.saveGState()
                ctx.translateBy(x: ox + cellW / 2, y: oy + 36)
                ground(ctx, width: cellW)
                PetView.drawPet(in: ctx, species: s, pose: p, particles: [])
                marks(ctx, s, p)
                ctx.restoreGState()
            }
        }

        // 下半部分：两只摆在一起
        for (pi, c) in pairs.enumerated() {
            let oy = height - cellH * CGFloat(rows.count) - CGFloat(pi + 1) * pairH
            frame(ctx, CGRect(x: 0, y: oy, width: pairW, height: pairH), c.title)
            ctx.saveGState()
            ctx.translateBy(x: pairW / 2, y: oy + 40)
            ground(ctx, width: pairW)
            drawPair(ctx, c)
            ctx.restoreGState()
            // 放大看两个指尖
            let zoom: CGFloat = 7
            let z = CGRect(x: pairW, y: oy, width: zoomW, height: pairH)
            frame(ctx, z, "指尖放大 ×\(Int(zoom))")
            let mid = c.tipMid
            ctx.saveGState()
            ctx.clip(to: z.insetBy(dx: 1, dy: 1))
            ctx.translateBy(x: z.midX, y: z.midY)
            ctx.scaleBy(x: zoom, y: zoom)
            ctx.translateBy(x: -mid.x, y: -mid.y)
            drawPair(ctx, c)
            ctx.restoreGState()
        }

        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    /// 一种搭配：谁演亚当、谁演上帝，亚当朝哪边；两只的原点（亚当在 0）和姿势都按 CreationLayout 算好
    struct Combo {
        var title: String
        var adam: PetSpecies, god: PetSpecies
        var adamPose: PetPose, godPose: PetPose
        var adamX: CGFloat, godX: CGFloat
        /// 两个指尖的中点（画布坐标，原点在亚当脚底再往左挪 adamX）
        var tipMid: CGPoint
    }

    static func combos(zap: CGFloat = 1) -> [Combo] {
        let c = SpeciesRegistry.claude, x = SpeciesRegistry.codex
        var out: [Combo] = []
        for (adam, god) in [(c, x), (x, c)] {
            for dir in [CGFloat(1), -1] {
                var ap = CreationLayout.holdPose(.reclineReach, facing: dir)
                var gp = CreationLayout.holdPose(.flyReach, facing: -dir)
                ap.time = 1.5; gp.time = 1.5
                gp.props.cloak = true
                gp.castsShadow = false
                let gx = CreationLayout.godX(adam: adam, god: god, dir: dir)
                // 两只整体居中：亚当往反方向挪一半
                let ax = -gx / 2
                let at = adam.renderer.anchors(for: ap, metrics: adam.metrics).hand
                let gt = god.renderer.anchors(for: gp, metrics: god.metrics).hand
                // 电光从上帝的指尖劈到亚当的指尖（上帝的本地坐标）
                gp.props.zap = zap
                gp.props.zapTo = CGPoint(x: ax + at.x - (ax + gx), y: at.y)
                let mid = CGPoint(x: (ax + at.x + ax + gx + gt.x) / 2, y: (at.y + gt.y) / 2)
                let title = "\(adam.displayName) 演亚当（朝\(dir > 0 ? "右" : "左")） · \(god.displayName) 演上帝 · 空 \(Int(CreationLayout.gap)) 点"
                out.append(Combo(title: title, adam: adam, god: god, adamPose: ap, godPose: gp, adamX: ax, godX: ax + gx, tipMid: mid))
            }
        }
        return out
    }

    private static func drawPair(_ ctx: CGContext, _ c: Combo) {
        ctx.saveGState()
        ctx.translateBy(x: c.adamX, y: 0)
        PetView.drawPet(in: ctx, species: c.adam, pose: c.adamPose, particles: [])
        ctx.restoreGState()
        ctx.saveGState()
        ctx.translateBy(x: c.godX, y: 0)
        PetView.drawPet(in: ctx, species: c.god, pose: c.godPose, particles: [])
        ctx.restoreGState()
    }

    private static func frame(_ ctx: CGContext, _ r: CGRect, _ name: String) {
        ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
        ctx.setLineWidth(1)
        ctx.stroke(r)
        (name as NSString).draw(at: CGPoint(x: r.minX + 4, y: r.maxY - 15),
                                withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.darkGray])
    }

    private static func ground(_ ctx: CGContext, width: CGFloat) {
        ctx.setFillColor(CGColor(srgbRed: 0.78, green: 0.84, blue: 0.72, alpha: 1))
        ctx.fill(CGRect(x: -width / 2, y: -8, width: width, height: 8))
    }

    /// 挂载点：hand 红点、otherHand 蓝点；指尖高度的约定（Intent.reclineTipHeight / flyTipHeight）画两道短横线
    private static func marks(_ ctx: CGContext, _ s: PetSpecies, _ p: PetPose) {
        let a = s.renderer.anchors(for: p, metrics: s.metrics)
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.3, alpha: 0.7))
        ctx.setLineWidth(0.5)
        for y in [Intent.reclineTipHeight, Intent.flyTipHeight] {
            ctx.move(to: CGPoint(x: -88, y: y)); ctx.addLine(to: CGPoint(x: -78, y: y))
            ctx.move(to: CGPoint(x: 78, y: y)); ctx.addLine(to: CGPoint(x: 88, y: y))
        }
        ctx.strokePath()
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: a.hand.x - 1.2, y: a.hand.y - 1.2, width: 2.4, height: 2.4))
        ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.3, blue: 0.95, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: a.otherHand.x - 1.2, y: a.otherHand.y - 1.2, width: 2.4, height: 2.4))
        ctx.restoreGState()
    }
}
#endif
