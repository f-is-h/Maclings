#if DEBUG
import AppKit

/// 像素感走路自测：MACLINGS_SNAPSHOT_SET=pixelwalk。
/// 有像素感的那只主演（默认 Codex，见 SnapshotCast.pixelated）按 60 点/秒连续走 36 帧（每帧 1/60 秒），每帧画在它真实的屏幕位置上（画布就是屏幕坐标，格子对齐画布），
/// 只截脚底那一条（身体下面露出来的脚，5 点高），一帧一行从上往下排。着地的那只脚在它着地的半圈里应该一格都不动（竖着看是一根直柱子），
/// 身体按整格往前跳。
enum SnapshotPixelWalk {
    static func render(to path: String) {
        let s = SnapshotCast.pixelated
        // 速度和起点故意不对齐格子（每帧走的不是整格、起点带小数），身体对齐和脚的补偿才会真的用上
        let env = DevEnv.all
        let speed = CGFloat(Double(env["MACLINGS_PW_SPEED"] ?? "") ?? 47), dt: CGFloat = 1 / 60, frames = 36
        let rowH: CGFloat = 6, width: CGFloat = 150
        let scale: CGFloat = 2
        let size = CGSize(width: width * 2 + 20, height: rowH * CGFloat(frames))
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        // 左边朝右走，右边朝左走
        for (col, facing) in [(0, CGFloat(1)), (1, -1)] {
            var phase: CGFloat = 0
            let x0: CGFloat = CGFloat(col) * (width + 20) + (facing > 0 ? 30.3 : width - 30.3)
            for i in 0..<frames {
                let x = x0 + facing * speed * dt * CGFloat(i)
                var p = PetPose()
                p.time = Double(i) * Double(dt)
                p.facing = facing
                p.moveSpeed = speed; p.moveTime = 1; p.walkAmount = 1
                p.velocity = CGVector(dx: facing * speed, dy: 0)
                p.gaitPhase = phase
                p.castsShadow = false
                let y = size.height - rowH * CGFloat(i + 1) + 1   // 从上往下排，脚底离行底 1 点
                ctx.saveGState()
                ctx.clip(to: CGRect(x: CGFloat(col) * (width + 20), y: y - 1, width: width, height: rowH - 1))
                ctx.translateBy(x: x, y: y)
                PetView.drawPet(in: ctx, species: s, pose: p, particles: [], screenOrigin: .zero)
                ctx.restoreGState()
                phase = (phase + speed * dt / (2 * s.metrics.gaitStepLength(at: speed))).truncatingRemainder(dividingBy: 1)
            }
        }
        guard let img = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("像素感走路自测 → \(path)")
    }
}
#endif
