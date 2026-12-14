import AppKit

/// 头上的对话气泡：说的是人类读不懂的二进制 / 摩斯码 / Base64。
/// 等宽字体、最宽约 170 点、自动换行、最多 3 行（超出截断加 …）；逐字出现，刚冒出来时有个弹一下的缩放。
/// 情绪决定外形：开心圆润暖色，平静白底，难过灰蓝且尾巴往下耷拉，生气锯齿边偏红。
/// 气泡始终完整落在宠物画布里（宽 max(300, 身宽×4)、脚底居中；脚底下 30 点到头顶上 150 点）。
enum SpeechBubbleRenderer {
    static let maxWidth: CGFloat = 170
    static let maxLines = 3

    private enum Mood { case happy, calm, sad, angry }

    private struct Look {
        let fill: CGColor, line: CGColor, text: NSColor
        let lineWidth: CGFloat
        let radius: (CGRect) -> CGFloat
    }

    private static func mood(_ m: Int) -> Mood {
        if m >= 2 { return .happy }
        if m <= -2 { return .angry }
        if m <= -1 { return .sad }
        return .calm
    }

    private static func look(_ m: Mood) -> Look {
        switch m {
        case .happy:
            return Look(fill: Pal.rgb(0xfff3d9), line: Pal.rgb(0xe0953a), text: nsColor(0x7a4a12), lineWidth: 1.4,
                        radius: { $0.height / 2 })
        case .calm:
            return Look(fill: Pal.rgb(0xffffff), line: Pal.rgb(0x0c0e2b), text: nsColor(0x1d2140), lineWidth: 1.1,
                        radius: { _ in 7 })
        case .sad:
            return Look(fill: Pal.rgb(0xe3e9f2), line: Pal.rgb(0x6f83a2), text: nsColor(0x3e4c66), lineWidth: 1.1,
                        radius: { _ in 5 })
        case .angry:
            return Look(fill: Pal.rgb(0xffe0d8), line: Pal.rgb(0xd3362d), text: nsColor(0x8e1b14), lineWidth: 1.4,
                        radius: { _ in 0 })
        }
    }

    private static func nsColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    /// 字体只建一次：每帧现建偶尔会拿到坏掉的字体对象，CoreText 往属性字典里塞 nil 直接崩溃
    private static let regularFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
    private static let boldFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .bold)

    /// 在头顶上方画对话气泡
    static func draw(in ctx: CGContext, speech: SpeechState, anchors: PetAnchors, metrics: PetMetrics) {
        let md = mood(speech.mood)
        let lk = look(md)
        let fontSize: CGFloat = 10
        let font = md == .angry ? boldFont : regularFont
        // 等宽字体：直接用字宽，不每帧量字符串（2026-11-19 遇到过量字符串时 CoreText 崩溃）
        let charW = font.maximumAdvancement.width > 0 ? font.maximumAdvancement.width : fontSize * 0.6
        let padX: CGFloat = md == .happy ? 10 : 8, padY: CGFloat = 5
        let lineH = ceil(font.ascender - font.descender) + 1
        let maxChars = max(4, Int((maxWidth - padX * 2) / charW))

        // 换行和截断按全文算（气泡大小不会随着打字跳动），再按 shown 显示前缀
        let lines = wrap(speech.text, width: maxChars, maxLines: maxLines)
        guard !lines.isEmpty else { return }
        let total = lines.reduce(0) { $0 + $1.count }
        let shown = min(max(speech.shown, 0), total)
        let longest = lines.map(\.count).max() ?? 0

        let w = max(30, CGFloat(longest) * charW + padX * 2)
        let h = CGFloat(lines.count) * lineH + padY * 2
        let dir: CGFloat = anchors.hand.x >= anchors.body.midX ? 1 : -1  // 朝前那只手在哪边，脸就朝哪边

        // 位置：在头顶上方，稍微偏向脸朝的那边；夹在画布里
        let canvasHalf = max(300, metrics.bodyWidth * 4) / 2
        let canvasTop = metrics.height + 150
        let margin: CGFloat = 5
        let gap: CGFloat = md == .sad ? 16 : 13
        var box = CGRect(x: anchors.headTop.x + dir * min(24, w * 0.2) - w / 2, y: anchors.headTop.y + gap, width: w, height: h)
        box.origin.x = min(max(box.minX, -canvasHalf + margin), canvasHalf - margin - w)
        box.origin.y = min(box.minY, canvasTop - margin - h)
        if md == .angry { box.origin.x += sin(CGFloat(speech.age) * 45) * 0.8 }  // 气得发抖

        // 尾巴：从气泡底边指向脸 / 嘴
        let tip = CGPoint(x: lerp(anchors.headTop.x, anchors.face.x, 0.5) + dir * 3, y: anchors.headTop.y + 3)
        let baseX = min(max(tip.x + dir * 6, box.minX + 12), box.maxX - 12)

        // 弹出：0.28 秒内从小放大并回弹一下，以尾巴尖为中心
        let a = min(1, speech.age / 0.28)
        var pop = CGFloat(easeOutBack(a)) * 0.75 + 0.25
        if pop > 1 {
            // 回弹放大时也不能超出画布：按尾巴尖到画布边的距离限制放大倍数
            let ext: CGFloat = 4  // 锯齿和描边伸出去的量
            let limits = [(canvasHalf - tip.x) / max(1, box.maxX + ext - tip.x),
                          (canvasHalf + tip.x) / max(1, tip.x - box.minX + ext),
                          (canvasTop - tip.y) / max(1, box.maxY + ext - tip.y)]
            pop = min(pop, max(1, limits.min() ?? 1))
        }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(min(1, speech.age / 0.12)))
        ctx.translateBy(x: tip.x, y: tip.y)
        ctx.scaleBy(x: pop, y: pop)
        ctx.translateBy(x: -tip.x, y: -tip.y)

        let bubble = bubblePath(box, md, lk, age: speech.age)
        let tail = tailPath(box: box, baseX: baseX, tip: tip, mood: md)
        // 先把气泡和尾巴一起粗描一遍，再一起填色，两者就连成一个整体
        ctx.setLineJoin(.round)
        for p in [bubble, tail] {
            ctx.addPath(p)
            ctx.setStrokeColor(lk.line)
            ctx.setLineWidth(lk.lineWidth * 2)
            ctx.strokePath()
        }
        ctx.setFillColor(lk.fill)
        ctx.addPath(bubble); ctx.fillPath()
        ctx.addPath(tail); ctx.fillPath()
        if md == .happy {
            // 开心：左上角一点高光
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.85))
            ctx.fillEllipse(in: CGRect(x: box.minX + 6, y: box.maxY - 6, width: 5, height: 2.6))
        }

        // 文字
        let old = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: lk.text]
        var left = shown
        var caret: CGPoint?
        for (i, line) in lines.enumerated() {
            let n = min(left, line.count)
            let y = box.maxY - padY - CGFloat(i + 1) * lineH + 1
            // 弹出动画那几帧（还在缩放）不画字：系统按画到屏幕上的实际大小缓存字形位图，缩放中每帧都是新大小，
            // 每说一句话就多缓存一批、一直不释放
            if n > 0 && a >= 1 { (String(line.prefix(n)) as NSString).draw(at: CGPoint(x: box.minX + padX, y: y), withAttributes: attrs) }
            if n < line.count, caret == nil { caret = CGPoint(x: box.minX + padX + CGFloat(n) * charW, y: y) }
            left -= n
        }
        NSGraphicsContext.current = old
        // 还没说完：一个闪烁的光标块
        if let c = caret, sin(speech.age * 14) > -0.2 {
            ctx.setFillColor(lk.text.cgColor.copy(alpha: 0.7) ?? lk.line)
            ctx.fill(CGRect(x: c.x + 0.5, y: c.y + 1.5 - font.descender * 0.3, width: charW - 1, height: lineH - 4))
        }
        ctx.restoreGState()
    }

    // MARK: - 形状

    private static func bubblePath(_ r: CGRect, _ m: Mood, _ lk: Look, age: Double) -> CGPath {
        if m == .angry { return jagged(r, amp: 3.2, step: 8) }
        let rad = min(lk.radius(r), r.height / 2, r.width / 2)
        return CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
    }

    /// 锯齿边：沿着矩形四条边往外交替顶出尖角
    private static func jagged(_ r: CGRect, amp: CGFloat, step: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                       CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        var first = true
        for i in 0..<4 {
            let a = corners[i], b = corners[(i + 1) % 4]
            let len = hypot(b.x - a.x, b.y - a.y)
            let n = max(2, Int((len / step).rounded()))
            // 外法线（逆时针走，右手边是外面）
            let nx = (b.y - a.y) / len, ny = -(b.x - a.x) / len
            for k in 0..<n {
                let t0 = CGFloat(k) / CGFloat(n), tm = (CGFloat(k) + 0.5) / CGFloat(n)
                let p0 = CGPoint(x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0)
                let pm = CGPoint(x: a.x + (b.x - a.x) * tm + nx * amp, y: a.y + (b.y - a.y) * tm + ny * amp)
                if first { path.move(to: p0); first = false } else { path.addLine(to: p0) }
                path.addLine(to: pm)
            }
        }
        path.closeSubpath()
        return path
    }

    /// 尾巴：底边上一段宽口收成一个尖，难过时软软地往下垂（弯得更厉害、更长）
    private static func tailPath(box: CGRect, baseX: CGFloat, tip: CGPoint, mood: Mood) -> CGPath {
        let path = CGMutablePath()
        let half: CGFloat = mood == .happy ? 6 : 5
        let y = box.minY + 2
        let l = CGPoint(x: baseX - half, y: y), r = CGPoint(x: baseX + half, y: y)
        path.move(to: l)
        switch mood {
        case .sad:
            // 耷拉：往外弯出去再垂下来
            let sag = (tip.x >= baseX ? 1 : -1) * CGFloat(8)
            path.addQuadCurve(to: tip, control: CGPoint(x: l.x + sag, y: tip.y + 2))
            path.addQuadCurve(to: r, control: CGPoint(x: r.x + sag * 1.4, y: tip.y + 7))
        case .angry:
            path.addLine(to: CGPoint(x: (l.x + tip.x) / 2 - 2, y: (y + tip.y) / 2))
            path.addLine(to: tip)
            path.addLine(to: CGPoint(x: (r.x + tip.x) / 2 + 2, y: (y + tip.y) / 2 + 1))
            path.addLine(to: r)
        default:
            path.addQuadCurve(to: tip, control: CGPoint(x: (l.x + tip.x) / 2, y: (y + tip.y) / 2 + 2))
            path.addQuadCurve(to: r, control: CGPoint(x: (r.x + tip.x) / 2 + 1, y: (y + tip.y) / 2 + 4))
        }
        path.closeSubpath()
        return path
    }

    // MARK: - 换行

    /// 按空格贪心换行；没有空格的长串（Base64）按字符硬折。超过 maxLines 行时最后一行截断加 …
    static func wrap(_ text: String, width: Int, maxLines: Int) -> [String] {
        var lines: [String] = []
        var cur = ""
        for word in text.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
            var w = word
            if !cur.isEmpty {
                if cur.count + 1 + w.count <= width { cur += " " + w; continue }
                lines.append(cur); cur = ""
            }
            while w.count > width {
                lines.append(String(w.prefix(width)))
                w = String(w.dropFirst(width))
            }
            cur = w
        }
        if !cur.isEmpty { lines.append(cur) }
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            var last = lines[maxLines - 1]
            if last.count >= width { last = String(last.prefix(width - 1)) }
            lines[maxLines - 1] = last + "…"
        }
        return lines
    }

    private static func easeOutBack(_ x: Double) -> Double {
        let c1 = 1.9, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }
}
