import AppKit

/// 调试用：把每个物种的各种姿态画到一张 PNG 上，方便检查外形，不用盯着桌面看。
/// 用法：DESKPETS_SNAPSHOT=/path/out.png DeskPets
enum Snapshot {
    static func renderIfRequested() -> Bool {
        guard let path = ProcessInfo.processInfo.environment["DESKPETS_SNAPSHOT"] else { return false }
        let poses: [(String, PetPose)] = [
            ("normal", PetPose()),
            ("look", { var p = PetPose(); p.look = CGVector(dx: 0.9, dy: 0.4); return p }()),
            ("walk", { var p = PetPose(); p.walkAmount = 1; p.walkPhase = 1.2; p.lift = 1.4; p.turn = 1; return p }()),
            ("walkL", { var p = PetPose(); p.facing = -1; p.walkAmount = 1; p.walkPhase = 4; p.turn = 1; return p }()),
            ("happy", { var p = PetPose(); p.expression = .happy; p.armRaise = 1; return p }()),
            ("sleep", { var p = PetPose(); p.expression = .sleeping; p.scaleY = 0.88; p.scaleX = 1.1; return p }()),
            ("squash", { var p = PetPose(); p.scaleY = 0.65; p.scaleX = 1.28; return p }()),
            ("dangle", { var p = PetPose(); p.dangle = 1; p.expression = .surprised; p.armRaise = 1; p.tilt = 0.25; return p }()),
            ("dizzy", { var p = PetPose(); p.expression = .dizzy; p.dizzy = 1; p.time = 0.3; return p }()),
            ("left", { var p = PetPose(); p.facing = -1; p.look = CGVector(dx: -0.8, dy: 0); p.expression = .focused; return p }()),
        ]
        let cell: CGFloat = 130
        let species = SpeciesRegistry.all
        let size = CGSize(width: cell * CGFloat(poses.count), height: cell * CGFloat(species.count))
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.93, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (row, s) in species.enumerated() {
            for (col, (_, pose)) in poses.enumerated() {
                ctx.saveGState()
                ctx.translateBy(x: CGFloat(col) * cell + cell / 2, y: CGFloat(species.count - 1 - row) * cell + 25)
                EffectsRenderer.drawShadow(in: ctx, pose: pose, metrics: s.metrics)
                ctx.saveGState()
                s.renderer.draw(in: ctx, pose: pose, metrics: s.metrics)
                ctx.restoreGState()
                EffectsRenderer.draw(in: ctx, particles: [], pose: pose, metrics: s.metrics)
                ctx.restoreGState()
            }
        }
        if let img = ctx.makeImage() {
            let rep = NSBitmapImageRep(cgImage: img)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        return true
    }
}
