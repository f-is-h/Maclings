#if DEBUG
import AppKit

/// 门边探头（Stance.peekSide）的样张：MACLINGS_SNAPSHOT_SET=peek。
/// 每格一道竖线代表屏幕边（门框），线外（原来那个桌面）铺一层淡色、画上去的身子也蒙淡，看屋里露出来多少。
/// 红点是挂载点 hand（应该扒在门框线上），绿点 headTop，蓝点 face。
/// 前几行是单只：每个物种各自 stanceProgress 0 / 0.3 / 0.6 / 1.0（左边）和 0.3 / 1.0（右边）；
/// 接着是两只主演（见 SnapshotCast）一上一下叠着探头的两种搭配（左右各一），上面那只的高度用 PetMetrics.peekStackHeight（和串门的行为同一个函数）。
enum SnapshotPeek {
    struct Placed {
        let species: PetSpecies
        var pose: PetPose
        var y: CGFloat = 0
    }

    static func render(to path: String) {
        let (c, x) = SnapshotCast.pair
        func pose(_ facing: CGFloat, _ prog: CGFloat, look: CGVector = CGVector(dx: 0.8, dy: 0.15), time: Double = 0.7) -> PetPose {
            var p = PetPose()
            p.time = time
            p.stance = .peekSide
            p.facing = facing
            p.stanceProgress = prog
            p.look = CGVector(dx: look.dx * facing, dy: look.dy)
            p.watching = true
            p.castsShadow = false
            return p
        }
        /// 一上一下：lower 在地上，upper 停在 lower.peekStackHeight 的高度
        func stack(_ lower: PetSpecies, _ upper: PetSpecies, facing: CGFloat, glance: Bool) -> [Placed] {
            let h = lower.metrics.peekStackHeight(upper: upper.metrics)
            // 互相看一眼：下面的往上看、上面的往下看；否则一起看屋里
            let lo = glance ? CGVector(dx: 0.2, dy: 0.9) : CGVector(dx: 0.8, dy: 0.2)
            let up = glance ? CGVector(dx: 0.2, dy: -0.9) : CGVector(dx: 0.8, dy: 0)
            return [Placed(species: upper, pose: pose(facing, 1, look: up, time: 1.3), y: h),
                    Placed(species: lower, pose: pose(facing, 1, look: lo))]
        }
        var cells: [(String, CGFloat, [Placed])] = []
        for s in SpeciesRegistry.all {
            for prog: CGFloat in [0, 0.3, 0.6, 1] {
                cells.append(("\(s.id) 左边 \(prog)", 1, [Placed(species: s, pose: pose(1, prog))]))
            }
            for prog: CGFloat in [0.3, 1] {
                cells.append(("\(s.id) 右边 \(prog)", -1, [Placed(species: s, pose: pose(-1, prog))]))
            }
        }
        let single = cells
        var stacks: [(String, CGFloat, [Placed])] = []
        stacks.append(("下 \(c.displayName) 上 \(x.displayName) 左边", 1, stack(c, x, facing: 1, glance: false)))
        stacks.append(("下 \(c.displayName) 上 \(x.displayName) 右边 对看", -1, stack(c, x, facing: -1, glance: true)))
        stacks.append(("下 \(x.displayName) 上 \(c.displayName) 左边", 1, stack(x, c, facing: 1, glance: false)))
        stacks.append(("下 \(x.displayName) 上 \(c.displayName) 右边 对看", -1, stack(x, c, facing: -1, glance: true)))
        stacks.append(("下 \(c.displayName) 上 \(x.displayName) 0.3", 1, stack(c, x, facing: 1, glance: false).map { var q = $0; q.pose.stanceProgress = 0.3; return q }))
        stacks.append(("下 \(x.displayName) 上 \(c.displayName) 0.3", -1, stack(x, c, facing: -1, glance: false).map { var q = $0; q.pose.stanceProgress = 0.3; return q }))
        // 戴着东西探头（天气换装每帧都在写）：围巾、墨镜、睡帽要挂在屋里那颗脑袋上
        var worn: [(String, CGFloat, [Placed])] = []
        for s in SpeciesRegistry.all {
            for (n, f) in [("围巾", { (p: inout PetPose) in p.props.scarf = true }),
                           ("墨镜", { (p: inout PetPose) in p.props.sunglasses = true }),
                           ("睡帽", { (p: inout PetPose) in p.props.nightcap = true })] {
                var q = pose(n == "墨镜" ? -1 : 1, 1)
                f(&q)
                worn.append(("\(s.id) \(n)", q.facing, [Placed(species: s, pose: q)]))
            }
        }
        // 整张和分开的几张（文件名后面加 -<物种显示名小写> / -stack / -worn）
        let base = path.hasSuffix(".png") ? String(path.dropLast(4)) : path
        sheet(single + stacks + worn, to: path)
        let per = single.count / SpeciesRegistry.all.count
        for (i, s) in SpeciesRegistry.all.enumerated() {
            sheet(Array(single[i * per ..< (i + 1) * per]), to: base + "-\(s.displayName.lowercased()).png")
        }
        sheet(stacks, to: base + "-stack.png")
        sheet(worn, to: base + "-worn.png")
    }

    private static func sheet(_ cells: [(String, CGFloat, [Placed])], to path: String) {
        let cellW: CGFloat = 220, cellH: CGFloat = 200, cols = 6
        let rows = (cells.count + cols - 1) / cols
        let size = CGSize(width: cellW * CGFloat(cols), height: cellH * CGFloat(rows))
        let scale: CGFloat = 3
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (i, (name, facing, placed)) in cells.enumerated() {
            let ox = CGFloat(i % cols) * cellW, oy = CGFloat(rows - 1 - i / cols) * cellH
            let cell = CGRect(x: ox, y: oy, width: cellW, height: cellH)
            // 门框线：朝右（从左边屏幕边探进来）时在格子左边三分之一处，朝左时在右边三分之一处
            let frameX = facing > 0 ? ox + cellW * 0.38 : ox + cellW * 0.62
            let groundY = oy + 34
            let outside = facing > 0 ? CGRect(x: ox, y: oy, width: frameX - ox, height: cellH)
                                     : CGRect(x: frameX, y: oy, width: ox + cellW - frameX, height: cellH)
            ctx.saveGState()
            ctx.clip(to: cell)
            // 地面
            ctx.setFillColor(CGColor(gray: 0.82, alpha: 1))
            ctx.fill(CGRect(x: ox, y: oy, width: cellW, height: groundY - oy))
            for p in placed {
                ctx.saveGState()
                ctx.translateBy(x: frameX, y: groundY + p.y)
                PetView.drawPet(in: ctx, species: p.species, pose: p.pose, particles: [])
                ctx.restoreGState()
            }
            // 门框外：蒙一层淡色（原来那个桌面）
            ctx.setFillColor(CGColor(gray: 0.95, alpha: 0.72))
            ctx.fill(outside)
            // 挂载点
            for p in placed {
                let a = p.species.renderer.anchors(for: p.pose, metrics: p.species.metrics)
                // 身体框（虚线）
                ctx.setStrokeColor(CGColor(srgbRed: 0.6, green: 0.2, blue: 0.8, alpha: 0.7))
                ctx.setLineWidth(0.5)
                ctx.setLineDash(phase: 0, lengths: [1.5, 1.5])
                ctx.stroke(a.body.offsetBy(dx: frameX, dy: groundY + p.y))
                ctx.setLineDash(phase: 0, lengths: [])
                for (pt, col) in [(a.hand, CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1)),
                                  (a.headTop, CGColor(srgbRed: 0.1, green: 0.7, blue: 0.2, alpha: 1)),
                                  (a.face, CGColor(srgbRed: 0.1, green: 0.3, blue: 0.95, alpha: 1))] {
                    ctx.setFillColor(col)
                    ctx.fillEllipse(in: CGRect(x: frameX + pt.x - 1.2, y: groundY + p.y + pt.y - 1.2, width: 2.4, height: 2.4))
                }
            }
            // 门框线（屏幕边）和上面那只停的高度
            ctx.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.3, blue: 0.45, alpha: 1))
            ctx.setLineWidth(1.2)
            ctx.move(to: CGPoint(x: frameX, y: oy)); ctx.addLine(to: CGPoint(x: frameX, y: oy + cellH))
            ctx.strokePath()
            for p in placed where p.y > 0 {
                ctx.setStrokeColor(CGColor(srgbRed: 0.9, green: 0.5, blue: 0.1, alpha: 0.8))
                ctx.setLineWidth(0.6)
                ctx.setLineDash(phase: 0, lengths: [2, 2])
                ctx.move(to: CGPoint(x: ox, y: groundY + p.y)); ctx.addLine(to: CGPoint(x: ox + cellW, y: groundY + p.y))
                ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
            }
            ctx.restoreGState()
            ctx.setStrokeColor(CGColor(gray: 0.75, alpha: 1))
            ctx.setLineWidth(1)
            ctx.stroke(cell)
            (name as NSString).draw(at: CGPoint(x: ox + 5, y: oy + cellH - 16),
                                    withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.darkGray])
        }
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
#endif
