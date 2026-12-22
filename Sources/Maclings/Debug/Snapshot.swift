#if DEBUG
import AppKit

/// 调试用：把每个物种的各种姿态画到一张 PNG 上，方便检查外形，不用盯着桌面看。
/// 用法：MACLINGS_SNAPSHOT=/path/out.png Maclings
enum Snapshot {
    static func renderIfRequested() -> Bool {
        if let path = DevEnv["MACLINGS_CLIPS"] {
            renderClawdClips(to: path, step: Int(DevEnv["MACLINGS_CLIPS_STEP"] ?? "") ?? 3)
            return true
        }
        if let dir = DevEnv["MACLINGS_EXPORT_SPRITES"] {
            SnapshotAssets.exportSprites(to: dir)
            return true
        }
        if let path = DevEnv["MACLINGS_DMG_BG"] {
            SnapshotAssets.renderDMG(to: path)
            return true
        }
        if let dir = DevEnv["MACLINGS_ICON"] {
            // App 图标（致敬《创造亚当》）：几种配色的 1024 图 + 各尺寸对比图
            SnapshotAssets.exportIcons(to: dir)
            return true
        }
        if let path = DevEnv["MACLINGS_REEL"] {
            SnapshotReel.render(to: path)
            return true
        }
        guard let path = DevEnv["MACLINGS_SNAPSHOT"] else { return false }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "v3" {
            SnapshotV3.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "pixelwalk" {
            SnapshotPixelWalk.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "home" {
            SnapshotHome.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "tiredpuff" {
            SnapshotTiredPuff.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "peek" {
            // 多桌面串门的门边探头：单只的几档进度、左右两边、一上一下叠着探头
            SnapshotPeek.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "scenes" {
            SnapshotScenes.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "creation" {
            // 《创造亚当》的两个姿势、四种搭配和指尖放大图
            SnapshotCreation.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "guitar" {
            // 弹电吉他：三段各一拍的逐格、朝左、戴东西，带挂载点
            SnapshotGuitar.render(to: path)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_SET"] == "v2" {
            // 0.2.0 的新姿态、意图、道具、对话气泡，每格带名字
            render(SnapshotV2.poses, species: SpeciesRegistry.all, cols: 8, to: path, cell: 170, labels: true)
            return true
        }
        if DevEnv["MACLINGS_SNAPSHOT_LOOK"] != nil {
            // 矢量物种（默认 Codex）的 16 个转头方向，顺序和原版精灵图第 10、11 行一致（从正上方顺时针）
            let looks = (0..<16).map { i -> (String, PetPose) in
                var p = PetPose(); p.watching = true
                p.look = CGVector(dx: sin(CGFloat(i) * .pi / 8), dy: cos(CGFloat(i) * .pi / 8))
                return ("look\(i)", p)
            }
            render(looks, species: [SnapshotCast.pixelated], cols: 8, to: path)
            return true
        }
        let poses: [(String, PetPose)] = [
            ("normal", PetPose()),
            ("look", { var p = PetPose(); p.look = CGVector(dx: 0.9, dy: 0.4); return p }()),
            ("walk", { var p = PetPose(); p.moveSpeed = 50; p.moveTime = 0.4; p.walkAmount = 1; p.walkPhase = 1.2; p.lift = 1.4; p.turn = 1; return p }()),
            ("walkL", { var p = PetPose(); p.facing = -1; p.moveSpeed = 50; p.moveTime = 0.6; p.walkAmount = 1; p.walkPhase = 4; p.turn = 1; return p }()),
            ("happy", { var p = PetPose(); p.expression = .happy; p.armRaise = 1; return p }()),
            ("sleep", { var p = PetPose(); p.expression = .sleeping; p.scaleY = 0.88; p.scaleX = 1.1; return p }()),
            ("squash", { var p = PetPose(); p.scaleY = 0.65; p.scaleX = 1.28; return p }()),
            ("dangle", { var p = PetPose(); p.dangle = 1; p.expression = .surprised; p.armRaise = 1; p.tilt = 0.25; return p }()),
            ("dizzy", { var p = PetPose(); p.expression = .dizzy; p.dizzy = 1; p.time = 0.3; return p }()),
            ("left", { var p = PetPose(); p.facing = -1; p.look = CGVector(dx: -0.8, dy: 0); p.expression = .focused; return p }()),
            ("run", { var p = PetPose(); p.facing = -1; p.moveSpeed = 90; p.moveTime = 0.5; p.walkAmount = 1; return p }()),
            ("air", { var p = PetPose(); p.grounded = false; p.velocity = CGVector(dx: 100, dy: 500); p.dangle = 1; return p }()),
            ("drag", { var p = PetPose(); p.grounded = false; p.dragged = true; p.dangle = 1; p.armRaise = 1; return p }()),
            ("land", { var p = PetPose(); p.sinceLanded = 0.03; p.scaleY = 0.7; p.scaleX = 1.2; return p }()),
            ("laptop", { var p = PetPose(); p.gesture = .special("laptop"); p.gestureTime = 3; p.gestureDuration = 10; return p }()),
            ("hula", { var p = PetPose(); p.gesture = .special("hula"); p.gestureTime = 1.5; p.gestureDuration = 6; p.armRaise = 1; return p }()),
            ("watch", { var p = PetPose(); p.watching = true; p.look = CGVector(dx: 0.7, dy: 0.7); return p }()),
            ("think", { var p = PetPose(); p.gesture = .intent(.think); p.gestureTime = 0.2; p.gestureDuration = 4; return p }()),
            ("fail", { var p = PetPose(); p.gesture = .intent(.facepalm); p.gestureTime = 0.2; p.gestureDuration = 4; return p }()),
            ("wave", { var p = PetPose(); p.gesture = .intent(.wave); p.gestureTime = 0.2; p.gestureDuration = 2; return p }()),
            ("idea", { var p = PetPose(); p.gesture = .intent(.idea); p.gestureTime = 2; p.gestureDuration = 4; return p }()),
        ]
        render(poses, species: SpeciesRegistry.all, cols: poses.count, to: path)
        return true
    }

    /// 每个物种占若干行，每行 cols 个姿态
    static func render(_ poses: [(String, PetPose)], species: [PetSpecies], cols: Int, to path: String,
                       cell: CGFloat = 130, labels: Bool = false) {
        let rowsPer = (poses.count + cols - 1) / cols
        let rows = rowsPer * species.count
        let size = CGSize(width: cell * CGFloat(cols), height: cell * CGFloat(rows))
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (si, s) in species.enumerated() {
            for (i, (_, pose)) in poses.enumerated() {
                let row = si * rowsPer + i / cols, col = i % cols
                ctx.saveGState()
                ctx.translateBy(x: CGFloat(col) * cell + cell / 2, y: CGFloat(rows - 1 - row) * cell + 25)
                PetView.drawPet(in: ctx, species: s, pose: pose, particles: [])
                ctx.restoreGState()
                if labels {
                    let name = poses[i].0 as NSString
                    name.draw(at: CGPoint(x: CGFloat(col) * cell + 4, y: CGFloat(rows - 1 - row) * cell + 4),
                              withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium),
                                               .foregroundColor: NSColor.darkGray])
                    ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
                    ctx.stroke(CGRect(x: CGFloat(col) * cell, y: CGFloat(rows - 1 - row) * cell, width: cell, height: cell))
                }
            }
        }
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }

    /// 把 Clawd 每套动画按 step 抽帧排成一行，帧号标在下面
    private static func renderClawdClips(to path: String, step: Int) {
        let names = ClawdSprites.names
        let px: CGFloat = 2
        let cellW: CGFloat = 44 * px, cellH: CGFloat = 40 * px + 12
        let maxCols = names.map { (ClawdSprites.clip($0).count + step - 1) / step }.max() ?? 1
        let labelW: CGFloat = 110
        let size = CGSize(width: labelW + cellW * CGFloat(maxCols), height: cellH * CGFloat(names.count))
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.interpolationQuality = .none
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let font = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: 9)]
        for (row, name) in names.enumerated() {
            let clip = ClawdSprites.clip(name)
            let y = size.height - CGFloat(row + 1) * cellH
            (name as NSString).draw(at: CGPoint(x: 4, y: y + cellH / 2), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 11)])
            for (col, f) in stride(from: 0, to: clip.count, by: step).enumerated() {
                let x = labelW + CGFloat(col) * cellW
                ctx.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
                ctx.stroke(CGRect(x: x, y: y, width: cellW, height: cellH))
                if let img = clip.image(f) {
                    ctx.draw(img, in: CGRect(x: x + 2, y: y + 12, width: CGFloat(clip.w) * px, height: CGFloat(clip.h) * px))
                }
                ("\(f)" as NSString).draw(at: CGPoint(x: x + 2, y: y + 1), withAttributes: font)
            }
        }
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}
#endif
