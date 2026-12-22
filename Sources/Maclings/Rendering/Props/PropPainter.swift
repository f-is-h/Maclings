// 道具的画笔
import CoreGraphics
import Foundation

// MARK: - 画笔：同一套形状，平滑风直接画，像素风先画到小位图再放大

struct PropPainter {
    let ctx: CGContext
    /// 是否像素风
    let px: Bool
    /// 像素格大小（点）；平滑风为 1
    let s: CGFloat

    /// 最小可见尺寸：像素风一格，平滑风一点
    var unit: CGFloat { px ? s : 1 }
    /// 描边粗细
    var line: CGFloat { px ? s : 1.1 }

    static func paint(_ ctx: CGContext, style: RenderStyle, metrics m: PetMetrics, _ body: (PropPainter) -> Void) {
        switch style {
        case .smooth:
            ctx.saveGState()
            ctx.setShouldAntialias(true)
            body(PropPainter(ctx: ctx, px: false, s: 1))
            ctx.restoreGState()
        case .pixel(let s0):
            let s = max(1, s0)
            // 覆盖整张宠物画布（宽 max(300, 身宽×4)，脚底下 60 点到头顶上 150 点），坐标对齐到整格
            let half = max(300, m.bodyWidth * 4) / 2
            let x0 = floor(-half / s), x1 = ceil(half / s)
            let y0 = floor(-60 / s), y1 = ceil((m.height + 150) / s)
            let cols = Int(x1 - x0), rows = Int(y1 - y0)
            guard cols > 0, rows > 0,
                  let bm = CGContext(data: nil, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            bm.setShouldAntialias(false)
            bm.setAllowsAntialiasing(false)
            bm.interpolationQuality = .none
            bm.scaleBy(x: 1 / s, y: 1 / s)
            bm.translateBy(x: -x0 * s, y: -y0 * s)
            body(PropPainter(ctx: bm, px: true, s: s))
            guard let img = bm.makeImage() else { return }
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.setShouldAntialias(false)
            ctx.draw(img, in: CGRect(x: x0 * s, y: y0 * s, width: CGFloat(cols) * s, height: CGFloat(rows) * s))
            ctx.restoreGState()
        }
    }

    func fillStroke(_ path: CGPath, fill: CGColor?, stroke: CGColor? = Pal.outline, width: CGFloat? = nil) {
        ctx.saveGState()
        ctx.setLineJoin(.round)
        if let stroke, (width ?? line) > 0 {
            // 描边画在外面：先粗描一遍，再把填充盖上去，这样小东西不会被线吃掉
            ctx.addPath(path)
            ctx.setStrokeColor(stroke)
            ctx.setLineWidth((width ?? line) * 2)
            ctx.strokePath()
        }
        if let fill {
            ctx.addPath(path)
            ctx.setFillColor(fill)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    func stroke(_ path: CGPath, _ color: CGColor, width: CGFloat, cap: CGLineCap = .round) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(px ? .square : cap)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func circle(_ c: CGPoint, _ r: CGFloat, fill: CGColor?, stroke: CGColor? = nil, width: CGFloat? = nil) {
        let rr = px ? max(r, s * 0.5) : r
        ellipse(CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2), fill: fill, stroke: stroke, width: width)
    }

    func ellipse(_ r: CGRect, fill: CGColor?, stroke: CGColor? = nil, width: CGFloat? = nil) {
        if px, r.width <= s * 1.5, r.height <= s * 1.5 {
            // 太小的圆在像素风里就是一格
            dot(CGPoint(x: r.midX, y: r.midY), fill ?? stroke ?? Pal.outline)
            return
        }
        fillStroke(CGPath(ellipseIn: r, transform: nil), fill: fill, stroke: stroke, width: width)
    }

    /// 一个最小的点（像素风正好一格）
    func dot(_ c: CGPoint, _ color: CGColor) {
        ctx.saveGState()
        ctx.setFillColor(color)
        if px {
            ctx.fill(CGRect(x: (c.x / s).rounded(.down) * s, y: (c.y / s).rounded(.down) * s, width: s, height: s))
        } else {
            ctx.fillEllipse(in: CGRect(x: c.x - 0.7, y: c.y - 0.7, width: 1.4, height: 1.4))
        }
        ctx.restoreGState()
    }
}
