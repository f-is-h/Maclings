import AppKit

enum ParticleKind {
    case heart, zzz, dust, sweat
}

/// 特效粒子，坐标相对脚底（不跟随身体翻转）
struct Particle {
    var kind: ParticleKind
    var pos: CGPoint
    var vel: CGVector
    var age: Double = 0
    var life: Double
    var size: CGFloat
}

/// 所有物种共用的特效（爱心、Zzz、尘土、汗滴、头晕星星、影子）
enum EffectsRenderer {
    /// 睡觉的 z：画成矢量路径（字形轮廓只取一次），不走文字渲染。
    /// 文字渲染会按画到屏幕上的实际大小缓存字形位图，z 飘起来时一直在变大，每帧一份新缓存、一直不释放（睡一晚上涨几百 MB）
    static let zzzFontSize: CGFloat = 16
    static let zBaseline: CGFloat = -NSFont.systemFont(ofSize: zzzFontSize, weight: .heavy).descender
    static let zPath: CGPath = {
        let font = NSFont.systemFont(ofSize: zzzFontSize, weight: .heavy) as CTFont
        var ch: [UniChar] = Array("z".utf16)
        var g: [CGGlyph] = [0]
        guard CTFontGetGlyphsForCharacters(font, &ch, &g, 1), let p = CTFontCreatePathForGlyph(font, g[0], nil) else {
            return CGPath(rect: CGRect(x: 0, y: 0, width: 8, height: 8), transform: nil)
        }
        return p
    }()

    private static let heartColor = CGColor(srgbRed: 1.0, green: 0.42, blue: 0.55, alpha: 1)
    private static let dustColor = CGColor(srgbRed: 0.85, green: 0.84, blue: 0.80, alpha: 1)
    private static let sweatColor = CGColor(srgbRed: 0.45, green: 0.72, blue: 1.0, alpha: 1)
    private static let starColor = CGColor(srgbRed: 1.0, green: 0.84, blue: 0.25, alpha: 1)
    private static let zzzColor = NSColor(srgbRed: 0.48, green: 0.58, blue: 0.88, alpha: 1)

    /// 接触阴影：宠物站的都是一条边（窗口顶、Dock 上沿），侧面看没有"地面"可以投影，
    /// 所以不画椭圆（下半个会落进窗口内容里，像个黑团），只在边线下面贴一条薄薄的暗带，像脚把边压下去一点。
    /// 中间深、两头渐隐；像素风是一排半透明的格子；斜着的边（台前调度缩略图）跟着斜
    static func drawShadow(in ctx: CGContext, pose: PetPose, metrics m: PetMetrics, style: RenderStyle) {
        guard pose.grounded, pose.castsShadow, !pose.hidden else { return }
        let w = m.bodyWidth * 0.8 * pose.scaleX
        ctx.saveGState()
        if pose.groundSlope != 0 { ctx.rotate(by: atan(pose.groundSlope)) }
        switch style {
        case .pixel(let s):
            // 一排格子：中间 0.2，最外两格 0.1
            let n = max(2, Int((w / s).rounded()))
            for i in 0..<n {
                let edge = i == 0 || i == n - 1
                ctx.setFillColor(CGColor(gray: 0, alpha: edge ? 0.1 : 0.2))
                ctx.fill(CGRect(x: (CGFloat(i) - CGFloat(n) / 2) * s, y: -s, width: s, height: s))
            }
        case .smooth:
            // 两条叠起来：贴着边线的深一点，下面一条淡一点；左右用渐变收尾
            let colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0)]
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors as CFArray, locations: [0, 0.3, 0.7, 1]) else { break }
            for (y0, h, a) in [(CGFloat(-1.3), CGFloat(1.3), CGFloat(0.22)), (-2.6, 1.3, 0.1)] {
                ctx.saveGState()
                ctx.clip(to: CGRect(x: -w / 2, y: y0, width: w, height: h))
                ctx.setAlpha(a)
                ctx.drawLinearGradient(g, start: CGPoint(x: -w / 2, y: 0), end: CGPoint(x: w / 2, y: 0), options: [])
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }

    static func draw(in ctx: CGContext, particles: [Particle], pose: PetPose, metrics m: PetMetrics) {
        for p in particles {
            let t = CGFloat(p.age / p.life)
            ctx.saveGState()
            switch p.kind {
            case .dust:
                ctx.setAlpha((1 - t) * 0.6)
                ctx.setFillColor(dustColor)
                let r = p.size * (0.6 + t)
                ctx.fillEllipse(in: CGRect(x: p.pos.x - r, y: p.pos.y - r, width: r * 2, height: r * 2))
            case .heart:
                ctx.setAlpha(t < 0.7 ? 1 : (1 - t) / 0.3)
                let pop = min(1, t * 6)
                ctx.setFillColor(heartColor)
                fillHeart(ctx, center: p.pos, size: p.size * (0.5 + 0.5 * pop))
            case .zzz:
                ctx.setAlpha(t < 0.2 ? t / 0.2 : (1 - t) / 0.8)
                // 矢量路径按大小缩放（见 zPath 的说明）
                ctx.translateBy(x: p.pos.x, y: p.pos.y)
                let s = p.size * (0.7 + 0.5 * t) / EffectsRenderer.zzzFontSize
                ctx.scaleBy(x: s, y: s)
                // 原来按文字画时 draw(at:) 的点是字框左下角，字形本身离底边有一点（下行部分）：往上挪一点保持原来的位置
                ctx.translateBy(x: 0, y: EffectsRenderer.zBaseline)
                ctx.addPath(EffectsRenderer.zPath)
                ctx.setFillColor(zzzColor.cgColor)
                ctx.fillPath()
            case .sweat:
                ctx.setAlpha(1 - t)
                ctx.setFillColor(sweatColor)
                fillDrop(ctx, center: p.pos, size: p.size)
            }
            ctx.restoreGState()
        }

        // 头晕：头顶绕圈的星星
        if pose.dizzy > 0.01 {
            ctx.saveGState()
            ctx.setAlpha(min(1, pose.dizzy))
            ctx.setFillColor(starColor)
            for i in 0..<3 {
                let a = pose.time * 5 + Double(i) * 2.094
                let c = CGPoint(x: CGFloat(cos(a)) * m.bodyWidth * 0.42,
                                y: m.height + 8 + CGFloat(sin(a)) * 4)
                fillStar(ctx, center: c, radius: 4.5)
            }
            ctx.restoreGState()
        }
    }

    private static func fillHeart(_ ctx: CGContext, center c: CGPoint, size s: CGFloat) {
        let r = s * 0.55
        ctx.fillEllipse(in: CGRect(x: c.x - s * 0.5 - r, y: c.y + s * 0.15 - r, width: r * 2, height: r * 2))
        ctx.fillEllipse(in: CGRect(x: c.x + s * 0.5 - r, y: c.y + s * 0.15 - r, width: r * 2, height: r * 2))
        ctx.move(to: CGPoint(x: c.x - s * 1.03, y: c.y + s * 0.02))
        ctx.addLine(to: CGPoint(x: c.x + s * 1.03, y: c.y + s * 0.02))
        ctx.addLine(to: CGPoint(x: c.x, y: c.y - s * 1.05))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func fillDrop(_ ctx: CGContext, center c: CGPoint, size s: CGFloat) {
        ctx.fillEllipse(in: CGRect(x: c.x - s, y: c.y - s, width: s * 2, height: s * 2))
        ctx.move(to: CGPoint(x: c.x - s * 0.9, y: c.y + s * 0.4))
        ctx.addLine(to: CGPoint(x: c.x, y: c.y + s * 2.0))
        ctx.addLine(to: CGPoint(x: c.x + s * 0.9, y: c.y + s * 0.4))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func fillStar(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        for i in 0..<10 {
            let a = CGFloat(i) * .pi / 5 + .pi / 2
            let rr = i % 2 == 0 ? r : r * 0.45
            let p = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
        }
        ctx.closePath()
        ctx.fillPath()
    }
}
