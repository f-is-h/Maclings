import CoreGraphics
import Foundation

// 小组件之家的画法：活板门、卷起来的绳梯、放下来的绳梯、挂在小组件下沿的装饰。
// 只管画，状态由 Home / GoHomeAction 给。所有东西都挂在小组件下沿下面：小组件一个挨一个排着时侧面没有空，
// 往上又贴着菜单栏，画到侧面或上面会盖住别的小组件。画法和 Codex 的像素感一样：先画到低分辨率小图再最近邻放大。

/// 家里添的装饰。rawValue 存盘用，不要改
enum HomeDecor: String, Codable, CaseIterable {
    case nameplate, lantern, bunting, hangingPlant, windChime, birdhouse
    case stringLights, mailbox, swing, clothesline, bell, starMobile

    var title: String {
        switch self {
        case .nameplate: return L("门牌", "Nameplate", "表札")
        case .lantern: return L("灯笼", "Lantern", "ちょうちん")
        case .bunting: return L("彩旗", "Bunting", "ガーランド")
        case .hangingPlant: return L("吊兰", "Hanging plant", "つりばち")
        case .windChime: return L("风铃", "Wind chime", "風鈴")
        case .birdhouse: return L("鸟屋", "Birdhouse", "小鳥の巣箱")
        case .stringLights: return L("串灯", "String lights", "イルミネーション")
        case .mailbox: return L("信箱", "Mailbox", "ポスト")
        case .swing: return L("秋千", "Swing", "ブランコ")
        case .clothesline: return L("晾衣绳", "Clothesline", "物干しロープ")
        case .bell: return L("门铃", "Doorbell", "ベル")
        case .starMobile: return L("星星挂饰", "Star mobile", "星のモビール")
        }
    }

    /// 横跨整条下沿的（一根绳子上挂一串），其余的挂在一个位置上
    var spans: Bool { self == .bunting || self == .stringLights || self == .clothesline }
}

/// 每只宠物的家长什么样（写在物种定义里，`PetSpecies.home`）
struct HomeStyle {
    /// 活板门门板的颜色、门框的颜色
    var door: UInt32 = 0xa8743f
    var doorDark: UInt32 = 0x6b4423
    /// 门牌底色
    var plate: UInt32 = 0xc8955a
    /// 门牌上主人的小头像
    var face = Face(rows: [
        "..oooooooo..",
        "..ookookoo..",
        "ooookookoooo",
        "oooooooooooo",
        "..oooooooo..",
        "..oooooooo..",
    ], palette: ["o": 0xd97757, "k": 0x0c0e2b])
    /// 门左边固定挂着的标志物（不算装饰，一直在）
    var charm: Charm = .none

    /// 小像素图：一个字符一格，从上到下一行行写，每行一样长；颜色查 palette，查不到的（一般写 '.'）透明。
    /// 整张对中贴在门牌上，门牌里面是 22×10 单位。行数、列数用偶数，不然对中后会落在半格上
    struct Face {
        var rows: [String]
        var palette: [Character: UInt32]
        /// 一格几个单位（门牌按 2 倍画：1 是 2 个像素格，0.5 是 1 个像素格，不能再细）
        var cell: CGFloat = 1
    }
    enum Charm { case none, flowerPot, antenna }
}

/// 画一帧家需要的全部状态（坐标都是画布坐标，y 向上）
struct HomeScene {
    /// 主人家的样子
    var style = HomeStyle()
    /// 小组件在画布里的位置
    var widget: CGRect
    /// 活板门中心的 x
    var hatchX: CGFloat
    /// 活板门打开的程度 0…1
    var hatchOpen: CGFloat = 0
    /// 绳梯卷着挂在门下（放下来时由绳梯窗口画）
    var rolled = true
    /// 按添加顺序
    var decor: [HomeDecor] = []
    /// 有谁在家（门缝透光）
    var occupied = false
    /// 在家里睡觉（门上挂"Zz"牌子）
    var sleeping = false
    /// 晚上（灯笼、串灯亮）
    var night = false
    var time: Double = 0
    /// 刚添的那件闪一闪：(哪件, 已经过了几秒)
    var sparkle: (HomeDecor, Double)?
    /// 门铃在晃（有人进出）：0…1
    var bellRing: CGFloat = 0
}

/// 像素画布：在 rect 里先画到每格 cell 点的小图（不抗锯齿），再最近邻放大。格子对齐画布原点
enum PixelCanvas {
    static func draw(in ctx: CGContext, rect: CGRect, cell: CGFloat, _ body: (CGContext) -> Void) {
        let t = ctx.userSpaceToDeviceSpaceTransform
        let scale = max(0.5, sqrt(abs(t.a * t.d - t.b * t.c)))
        let cp = max(1, (cell * scale).rounded()) / scale
        let x0 = floor(rect.minX / cp) * cp, y0 = floor(rect.minY / cp) * cp
        let nx = Int(ceil((rect.maxX - x0) / cp)), ny = Int(ceil((rect.maxY - y0) / cp))
        guard nx > 0, ny > 0, nx * ny < 4_000_000,
              let off = CGContext(data: nil, width: nx, height: ny, bitsPerComponent: 8, bytesPerRow: nx * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        off.scaleBy(x: 1 / cp, y: 1 / cp)
        off.translateBy(x: -x0, y: -y0)
        off.setShouldAntialias(false)
        body(off)
        guard let img = off.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: x0, y: y0, width: CGFloat(nx) * cp, height: CGFloat(ny) * cp))
        ctx.restoreGState()
    }
}

enum HomeArt {
    /// 像素格大小（点）
    static let cell: CGFloat = 1
    /// 门和单件装饰按几倍画（画法按 1 倍写，像素格跟着变粗，和宠物差不多大）
    static let k: CGFloat = 2
    /// 活板门半宽（1 倍下）：放大后 68 点宽，宠物钻得进去
    static let hatchHalf: CGFloat = 17
    /// 装饰最多往下挂多深（窗口要留这么多）
    static let depth: CGFloat = 96

    /// 挂单件装饰的位置：从活板门往两边，右、左、右、左……，超出小组件宽度的不挂
    static func slots(widget w: CGRect, hatchX: CGFloat, count: Int) -> [CGFloat] {
        var out: [CGFloat] = []
        var n = 0
        while out.count < count && n < 40 {
            let ring = CGFloat(n / 2), side: CGFloat = n % 2 == 0 ? 1 : -1
            let x: CGFloat = hatchX + side * (hatchHalf * HomeArt.k + 50 + ring * 62)   // 门左边留给标志物
            n += 1
            if x > w.minX + 26 && x < w.maxX - 26 { out.append(x) } else if ring > 20 { break }
        }
        return out
    }

    static func draw(_ s: HomeScene, in ctx: CGContext, bounds: CGRect) {
        PixelCanvas.draw(in: ctx, rect: bounds, cell: cell) { c in
            let y0 = s.widget.minY
            let singles = s.decor.filter { !$0.spans }
            let xs = slots(widget: s.widget, hatchX: s.hatchX, count: singles.count)
            // 横跨的只挂最新的一样（挂两三根绳子太乱），在最后面；绳上的东西避开门和单件装饰
            if let d = s.decor.last(where: { $0.spans }) {
                span(d, c, s, sag: 14, avoid: [s.hatchX] + Array(xs.prefix(singles.count)), avoidHalf: d == .clothesline ? 20 : 16)
            }
            // 门：在门的位置按 k 倍画
            var local = s
            local.hatchX = 0
            local.widget.origin.y = 0
            c.saveGState()
            c.translateBy(x: s.hatchX, y: y0); c.scaleBy(x: k, y: k)
            hatch(c, local)
            c.restoreGState()
            // 单件：挂得下几样挂几样。门牌总挂着，其余挂最近添的（挂不下的算收在屋里）
            var shown = Array(singles.suffix(xs.count))
            if singles.contains(.nameplate) && !shown.contains(.nameplate) && !shown.isEmpty {
                shown.removeFirst(); shown.insert(.nameplate, at: 0)
            }
            if let i = shown.firstIndex(of: .nameplate), i != 0 { shown.remove(at: i); shown.insert(.nameplate, at: 0) }
            for (d, x) in zip(shown, xs) {
                c.saveGState()
                c.translateBy(x: x, y: y0); c.scaleBy(x: k, y: k)
                single(d, c, local, x: 0, y0: 0)
                c.restoreGState()
                if let (sd, st) = s.sparkle, sd == d { sparkle(c, at: CGPoint(x: x, y: y0 - 26), t: st) }
            }
            if let (sd, st) = s.sparkle, sd.spans { sparkle(c, at: CGPoint(x: s.widget.midX, y: y0 - 18), t: st) }
        }
    }

    /// 放下来的绳梯：两根绳子、一级级横档。横档按爬的那只的岩点间距排（spacing、origin 是画布坐标），手正好抓在横档上
    static func ladder(in ctx: CGContext, bounds: CGRect, x: CGFloat, top: CGFloat, bottom: CGFloat, spacing: CGFloat, origin: CGFloat) {
        guard top - bottom > 1 else { return }
        PixelCanvas.draw(in: ctx, rect: bounds, cell: cell) { c in
            let half: CGFloat = 10
            // 横档
            var k = ceil((bottom + 2 - origin) / spacing)
            while origin + k * spacing < top - 2 {
                let y = origin + k * spacing
                fill(c, CGRect(x: x - half, y: y - 2, width: half * 2, height: 3), Pal.rgb(0x5e3b1e))
                fill(c, CGRect(x: x - half, y: y - 1, width: half * 2, height: 2), Pal.rgb(0xb07a44))
                k += 1
            }
            // 两根绳子
            for sx in [-half, half] {
                fill(c, CGRect(x: x + sx - 2, y: bottom, width: 4, height: top - bottom), Pal.rgb(0x5e3b1e))
                fill(c, CGRect(x: x + sx - 1, y: bottom, width: 2, height: top - bottom), Pal.rgb(0xd6b27a))
            }
            // 末端的结
            for sx in [-half, half] { fill(c, CGRect(x: x + sx - 2, y: bottom - 2, width: 4, height: 3), Pal.rgb(0x8a5a32)) }
        }
    }

    // MARK: 活板门、绳梯卷

    private static func hatch(_ c: CGContext, _ s: HomeScene) {
        let x = s.hatchX, y0 = s.widget.minY
        // 门框
        fill(c, CGRect(x: x - hatchHalf, y: y0 - 5, width: hatchHalf * 2, height: 5), Pal.outline)
        fill(c, CGRect(x: x - hatchHalf + 1, y: y0 - 4, width: hatchHalf * 2 - 2, height: 4), Pal.rgb(s.style.doorDark))
        let o = min(1, max(0, s.hatchOpen))
        if o < 0.05 {
            // 关着：一块门板，门缝透光说明有人在家
            fill(c, CGRect(x: x - hatchHalf + 3, y: y0 - 4, width: hatchHalf * 2 - 6, height: 3), Pal.rgb(s.style.door))
            fill(c, CGRect(x: x - 1, y: y0 - 4, width: 2, height: 3), Pal.rgb(s.style.doorDark))
            if s.occupied { fill(c, CGRect(x: x - hatchHalf + 3, y: y0 - 5, width: hatchHalf * 2 - 6, height: 1), Pal.rgb(0xffd66b)) }
        } else {
            // 开着：门洞是黑的（里面有人就透出暖光），门板绕左边的合页往下翻
            fill(c, CGRect(x: x - hatchHalf + 3, y: y0 - 4, width: hatchHalf * 2 - 6, height: 3), s.occupied ? Pal.rgb(0xffd66b) : Pal.rgb(0x1b1420))
            let a = CGFloat.pi / 2 * o
            let len = hatchHalf * 2 - 6
            let hx = x - hatchHalf + 3, hy = y0 - 4
            let path = CGMutablePath()
            path.move(to: CGPoint(x: hx, y: hy))
            path.addLine(to: CGPoint(x: hx + cos(a) * len, y: hy - sin(a) * len))
            c.addPath(path)
            c.setStrokeColor(Pal.outline); c.setLineWidth(4); c.strokePath()
            c.addPath(path)
            c.setStrokeColor(Pal.rgb(s.style.door)); c.setLineWidth(2); c.strokePath()
        }
        charm(c, s, x: x - hatchHalf - 9, y0: y0 - 5)
        if s.sleeping {
            // 门把手上挂"Zz"牌子
            let sway = CGFloat(sin(s.time * 1.2)) * 1
            line(c, CGPoint(x: x + 6, y: y0 - 5), CGPoint(x: x + 5 + sway, y: y0 - 9), Pal.rgb(0x5e3b1e), 1)
            let r = CGRect(x: x - 1 + sway, y: y0 - 17, width: 13, height: 8)
            fill(c, r, Pal.outline); fill(c, r.insetBy(dx: 1, dy: 1), Pal.rgb(0xf3e3c3))
            // 两个小 Z
            for (zx, zs) in [(r.minX + 2.5, CGFloat(4)), (r.minX + 7.5, CGFloat(3))] {
                let zy = r.minY + 2
                fill(c, CGRect(x: zx, y: zy + zs - 1, width: zs, height: 1), Pal.rgb(0x3a4a8a))
                fill(c, CGRect(x: zx, y: zy, width: zs, height: 1), Pal.rgb(0x3a4a8a))
                fill(c, CGRect(x: zx + zs / 2 - 0.5, y: zy + 1, width: 1, height: max(1, zs - 2)), Pal.rgb(0x3a4a8a))
            }
        }
        if s.rolled {
            // 卷起来的绳梯挂在门下：两根系绳 + 一卷
            let ry = y0 - 12
            for sx: CGFloat in [-9, 9] { fill(c, CGRect(x: x + sx - 0.5, y: ry + 5, width: 1, height: 3), Pal.rgb(0x8a5a32)) }
            let roll = CGRect(x: x - 12, y: ry, width: 24, height: 6)
            fill(c, roll, Pal.outline)
            fill(c, roll.insetBy(dx: 1, dy: 1), Pal.rgb(0xd6b27a))
            for k in 0..<4 { fill(c, CGRect(x: roll.minX + 4 + CGFloat(k) * 5, y: roll.minY + 1, width: 1, height: 4), Pal.rgb(0x9a6a3c)) }
        }
    }

    // MARK: 门边的标志物

    /// 门左边一直挂着的东西（x 是挂点，y0 是门框下沿）
    private static func charm(_ c: CGContext, _ s: HomeScene, x: CGFloat, y0: CGFloat) {
        let rope = Pal.rgb(0x8a6a48)
        let sway = CGFloat(sin(s.time * 1.1)) * 0.8
        switch s.style.charm {
        case .none:
            break
        case .flowerPot:
            // 吊着的小花盆：陶土盆、几片叶子、两朵橙花
            // 绳子从小组件下沿垂下来（y0 比下沿低 5 点，是门框的高度）
            line(c, CGPoint(x: x, y: y0 + 5), CGPoint(x: x + sway, y: y0 - 4), rope, 1)
            let px = (x + sway).rounded()
            fill(c, CGRect(x: px - 6, y: y0 - 13, width: 12, height: 9), Pal.outline)
            fill(c, CGRect(x: px - 5, y: y0 - 12, width: 10, height: 6), Pal.rgb(0xb5542f))
            fill(c, CGRect(x: px - 6, y: y0 - 6, width: 12, height: 2), Pal.rgb(0x8a3a1f))
            fill(c, CGRect(x: px - 4, y: y0 - 10, width: 8, height: 1), Pal.rgb(0xd46a3f))
            // 叶子和花从盆口往上长（盆挂在下面，花朝上冒出盆口）
            fill(c, CGRect(x: px - 1, y: y0 - 4, width: 1, height: 4), Pal.rgb(0x4a8a3a))
            fill(c, CGRect(x: px - 4, y: y0 - 3, width: 3, height: 2), Pal.rgb(0x5aa04a))
            fill(c, CGRect(x: px + 1, y: y0 - 2, width: 3, height: 2), Pal.rgb(0x5aa04a))
            for (fx, fy) in [(px - 4, y0), (px + 2, y0 + 1)] {
                fill(c, CGRect(x: fx, y: fy, width: 3, height: 3), Pal.rgb(0xf08a4b))
                fill(c, CGRect(x: fx + 1, y: fy + 1, width: 1, height: 1), Pal.rgb(0xffe08a))
            }
        case .antenna:
            // 倒挂的小天线：一根杆、一个碟子，碟子底下的灯一闪一闪
            let px = (x + sway).rounded()
            // 杆子顶到小组件下沿（y0 + 5），不然和小组件之间空着一截，像飘在半空
            fill(c, CGRect(x: px - 1, y: y0 - 9, width: 2, height: 14), Pal.rgb(0x5a6680))
            fill(c, CGRect(x: x - 3, y: y0 + 3, width: 6, height: 2), Pal.rgb(0x3d465a))
            let dish = CGMutablePath()
            dish.addArc(center: CGPoint(x: px, y: y0 - 9), radius: 7, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
            dish.closeSubpath()
            c.addPath(dish); c.setFillColor(Pal.outline); c.fillPath()
            let inner = CGMutablePath()
            inner.addArc(center: CGPoint(x: px, y: y0 - 9), radius: 6, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
            inner.closeSubpath()
            c.addPath(inner); c.setFillColor(Pal.rgb(0xb8c4d8)); c.fillPath()
            fill(c, CGRect(x: px - 6, y: y0 - 10, width: 12, height: 1), Pal.rgb(0xdfe6f2))
            fill(c, CGRect(x: px - 0.5, y: y0 - 19, width: 1, height: 4), Pal.rgb(0x5a6680))
            let blink = 0.35 + 0.65 * max(0, sin(s.time * 3))
            c.setFillColor(Pal.rgb(0x7ff6ff, 0.35 * CGFloat(blink)))
            c.fillEllipse(in: CGRect(x: px - 4, y: y0 - 24, width: 8, height: 8))
            fill(c, CGRect(x: px - 1.5, y: y0 - 21.5, width: 3, height: 3), Pal.rgb(0x7ff6ff, max(0.4, CGFloat(blink))))
        }
    }

    // MARK: 横跨的

    private static func span(_ d: HomeDecor, _ c: CGContext, _ s: HomeScene, sag: CGFloat, avoid: [CGFloat], avoidHalf: CGFloat) {
        let w = s.widget, y0 = w.minY - 1
        let x0 = w.minX + 6, x1 = w.maxX - 6
        func at(_ u: CGFloat) -> CGPoint { CGPoint(x: x0 + (x1 - x0) * u, y: y0 - sag * 4 * u * (1 - u)) }
        // 绳子
        var u: CGFloat = 0
        let step = 1 / max(1, (x1 - x0))
        let ropeColor = d == .stringLights ? Pal.rgb(0x2b2b33) : Pal.rgb(0x8a6a48)
        while u <= 1 {
            let p = at(u)
            fill(c, CGRect(x: p.x, y: p.y, width: 1, height: 1), ropeColor)
            u += step
        }
        let n = Int((x1 - x0) / (d == .clothesline ? 46 : (d == .bunting ? 24 : 22)))
        guard n > 1 else { return }
        for i in 1..<n {
            let p = at(CGFloat(i) / CGFloat(n))
            if avoid.contains(where: { abs($0 - p.x) < avoidHalf + (abs($0 - s.hatchX) < 1 ? hatchHalf * k - 10 : 0) }) { continue }
            switch d {
            case .bunting:
                let colors: [UInt32] = [0xe8574a, 0xf2c14e, 0x4fb0c6, 0x8bc34a, 0xb57edc]
                let tri = CGMutablePath()
                tri.move(to: CGPoint(x: p.x - 7, y: p.y)); tri.addLine(to: CGPoint(x: p.x + 7, y: p.y))
                tri.addLine(to: CGPoint(x: p.x, y: p.y - 15)); tri.closeSubpath()
                c.addPath(tri); c.setFillColor(Pal.rgb(colors[i % colors.count])); c.fillPath()
            case .stringLights:
                let colors: [UInt32] = [0xff6b6b, 0xffd66b, 0x6bd6ff, 0x9dff6b, 0xff9de0]
                let lit = s.night ? 1 : 0.55
                let tw = 0.75 + 0.25 * sin(s.time * 2.3 + Double(i) * 1.7)
                if s.night {
                    c.setFillColor(Pal.rgb(colors[i % colors.count], 0.25 * CGFloat(tw)))
                    c.fillEllipse(in: CGRect(x: p.x - 7, y: p.y - 14, width: 14, height: 14))
                }
                fill(c, CGRect(x: p.x - 1, y: p.y - 3, width: 2, height: 3), Pal.rgb(0x2b2b33))
                fill(c, CGRect(x: p.x - 2.5, y: p.y - 10, width: 5, height: 7), Pal.rgb(colors[i % colors.count], CGFloat(lit * tw)))
            default:
                // 晾衣绳：一只橙袜子、一只蓝袜子、一件小白衣服轮着晾（按 2 倍画）
                c.saveGState()
                c.translateBy(x: p.x, y: p.y); c.scaleBy(x: HomeArt.k, y: HomeArt.k)
                defer { c.restoreGState() }
                let p = CGPoint.zero
                let k = i % 3
                fill(c, CGRect(x: p.x - 0.5, y: p.y - 2, width: 1, height: 3), Pal.rgb(0x5e3b1e))   // 夹子
                if k == 2 {
                    let r = CGRect(x: p.x - 5, y: p.y - 9, width: 10, height: 8)
                    fill(c, r, Pal.outline); fill(c, r.insetBy(dx: 1, dy: 1), Pal.rgb(0xf4f4f4))
                    fill(c, CGRect(x: r.minX - 2, y: r.maxY - 4, width: 2, height: 3), Pal.rgb(0xf4f4f4))
                    fill(c, CGRect(x: r.maxX, y: r.maxY - 4, width: 2, height: 3), Pal.rgb(0xf4f4f4))
                } else {
                    let col = k == 0 ? Pal.rgb(0xd97757) : Pal.rgb(0x5b7be8)
                    fill(c, CGRect(x: p.x - 2, y: p.y - 9, width: 4, height: 8), col)
                    fill(c, CGRect(x: p.x - 2, y: p.y - 11, width: 6, height: 3), col)
                    fill(c, CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 1), Pal.rgb(0xf4f4f4))
                }
            }
        }
    }

    // MARK: 挂在一个位置上的

    private static func single(_ d: HomeDecor, _ c: CGContext, _ s: HomeScene, x: CGFloat, y0: CGFloat) {
        let t = s.time
        let wood = Pal.rgb(0x9a6a3c), woodDark = Pal.rgb(0x5e3b1e), rope = Pal.rgb(0x8a6a48)
        // 挂钩
        fill(c, CGRect(x: x - 1, y: y0 - 2, width: 2, height: 2), Pal.outline)
        switch d {
        case .nameplate:
            line(c, CGPoint(x: x - 1, y: y0 - 1), CGPoint(x: x - 8, y: y0 - 8), rope, 1)
            line(c, CGPoint(x: x + 1, y: y0 - 1), CGPoint(x: x + 8, y: y0 - 8), rope, 1)
            let r = CGRect(x: x - 12, y: y0 - 20, width: 24, height: 12)
            fill(c, r, Pal.outline); fill(c, r.insetBy(dx: 1, dy: 1), Pal.rgb(s.style.plate))
            // 主人的小头像（一家一只）
            face(c, s.style.face, center: CGPoint(x: r.midX, y: r.midY))
        case .lantern:
            let lit = s.night || s.occupied
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: x, y: y0 - 7), rope, 1)
            if lit {
                c.setFillColor(Pal.rgb(0xffb347, 0.25 + 0.05 * CGFloat(sin(t * 3))))
                c.fillEllipse(in: CGRect(x: x - 11, y: y0 - 27, width: 22, height: 22))
            }
            fill(c, CGRect(x: x - 3, y: y0 - 9, width: 6, height: 2), woodDark)
            let body = CGRect(x: x - 5, y: y0 - 21, width: 10, height: 12)
            c.setFillColor(Pal.outline); c.fillEllipse(in: body.insetBy(dx: -1, dy: -1))
            c.setFillColor(lit ? Pal.rgb(0xff6a3d) : Pal.rgb(0xc8402f)); c.fillEllipse(in: body)
            fill(c, CGRect(x: x - 1, y: body.minY + 1, width: 2, height: body.height - 2), lit ? Pal.rgb(0xffc06b) : Pal.rgb(0xe0604a))
            fill(c, CGRect(x: x - 3, y: body.minY - 1, width: 6, height: 2), woodDark)
            fill(c, CGRect(x: x - 0.5, y: body.minY - 5, width: 1, height: 4), Pal.rgb(0xf2c14e))
        case .hangingPlant:
            let pot = CGRect(x: x - 7, y: y0 - 21, width: 14, height: 7)
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: pot.minX, y: pot.maxY), rope, 1)
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: pot.maxX - 1, y: pot.maxY), rope, 1)
            fill(c, pot, Pal.outline); fill(c, pot.insetBy(dx: 1, dy: 1), Pal.rgb(0xc0673a))
            fill(c, CGRect(x: pot.minX + 1, y: pot.maxY - 2, width: pot.width - 2, height: 1), Pal.rgb(0xe08a5a))
            // 垂下来的藤，轻轻晃
            for (i, len) in [(0, CGFloat(14)), (1, 20), (2, 11)].map({ ($0.0, $0.1) }) {
                let vx = pot.minX + 3 + CGFloat(i) * 4
                for k in stride(from: CGFloat(0), to: len, by: 1) {
                    let sx = CGFloat(sin(t * 0.9 + Double(i) + Double(k) * 0.15)) * k * 0.06
                    fill(c, CGRect(x: vx + sx, y: pot.minY - k, width: 1, height: 1), Pal.rgb(0x3f8a3a))
                    if Int(k) % 4 == 2 { fill(c, CGRect(x: vx + sx + (i % 2 == 0 ? 1 : -2), y: pot.minY - k, width: 2, height: 2), Pal.rgb(0x6cc04a)) }
                }
            }
        case .windChime:
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: x, y: y0 - 6), rope, 1)
            fill(c, CGRect(x: x - 8, y: y0 - 8, width: 16, height: 2), wood)
            for (i, len) in [CGFloat(9), 13, 11, 7].enumerated() {
                let tx = x - 6 + CGFloat(i) * 4 + CGFloat(sin(t * 1.4 + Double(i) * 0.8)) * 0.8
                fill(c, CGRect(x: tx - 1, y: y0 - 8 - len, width: 3, height: len), Pal.outline)
                fill(c, CGRect(x: tx, y: y0 - 8 - len + 1, width: 1, height: len - 2), Pal.rgb(0xd5dde6))
            }
            fill(c, CGRect(x: x - 1, y: y0 - 23, width: 2, height: 3), Pal.rgb(0xf2c14e))
        case .birdhouse:
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: x, y: y0 - 5), rope, 1)
            let roof = CGMutablePath()
            roof.move(to: CGPoint(x: x - 9, y: y0 - 11)); roof.addLine(to: CGPoint(x: x + 9, y: y0 - 11))
            roof.addLine(to: CGPoint(x: x, y: y0 - 4)); roof.closeSubpath()
            c.addPath(roof); c.setFillColor(Pal.rgb(0xa0402d)); c.fillPath()
            let r = CGRect(x: x - 6, y: y0 - 23, width: 12, height: 12)
            fill(c, r, Pal.outline); fill(c, r.insetBy(dx: 1, dy: 1), Pal.rgb(0xe0b070))
            c.setFillColor(Pal.rgb(0x2b1d14)); c.fillEllipse(in: CGRect(x: x - 2, y: y0 - 18, width: 4, height: 4))
            fill(c, CGRect(x: x - 0.5, y: y0 - 21, width: 1, height: 2), woodDark)
        case .mailbox:
            fill(c, CGRect(x: x - 0.5, y: y0 - 6, width: 1, height: 5), woodDark)
            let r = CGRect(x: x - 8, y: y0 - 15, width: 16, height: 9)
            fill(c, r, Pal.outline); fill(c, r.insetBy(dx: 1, dy: 1), Pal.rgb(0x3f6fb5))
            fill(c, CGRect(x: r.minX + 2, y: r.midY, width: r.width - 4, height: 1), Pal.rgb(0x2a4c80))
            // 小红旗：有时竖着（有信）
            let up = Int(t / 40) % 3 == 0
            fill(c, CGRect(x: r.maxX, y: r.minY + 2, width: 1, height: up ? 9 : 4), Pal.rgb(0x2b2b33))
            fill(c, CGRect(x: r.maxX + 1, y: up ? r.minY + 8 : r.minY + 2, width: 4, height: 3), Pal.rgb(0xe8574a))
        case .swing:
            let a = CGFloat(sin(t * 1.1)) * 0.14
            let len: CGFloat = 28
            for sx: CGFloat in [-9, 9] {
                let top = CGPoint(x: x + sx, y: y0 - 1)
                line(c, top, CGPoint(x: top.x + sin(a) * len, y: top.y - cos(a) * len), rope, 1)
            }
            let seat = CGPoint(x: x + sin(a) * len, y: y0 - 1 - cos(a) * len)
            fill(c, CGRect(x: seat.x - 12, y: seat.y - 3, width: 24, height: 4), Pal.outline)
            fill(c, CGRect(x: seat.x - 11, y: seat.y - 2, width: 22, height: 2), wood)
        case .bell:
            let a = CGFloat(sin(t * 9)) * 0.35 * s.bellRing
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: x, y: y0 - 5), rope, 1)
            c.saveGState()
            c.translateBy(x: x, y: y0 - 5); c.rotate(by: a)
            let bell = CGMutablePath()
            bell.move(to: CGPoint(x: -2, y: 0)); bell.addLine(to: CGPoint(x: 2, y: 0))
            bell.addLine(to: CGPoint(x: 5, y: -9)); bell.addLine(to: CGPoint(x: -5, y: -9)); bell.closeSubpath()
            c.addPath(bell); c.setFillColor(Pal.outline); c.fillPath()
            let inner = CGMutablePath()
            inner.move(to: CGPoint(x: -1.5, y: -1)); inner.addLine(to: CGPoint(x: 1.5, y: -1))
            inner.addLine(to: CGPoint(x: 4, y: -8)); inner.addLine(to: CGPoint(x: -4, y: -8)); inner.closeSubpath()
            c.addPath(inner); c.setFillColor(Pal.rgb(0xe6b422)); c.fillPath()
            fill(c, CGRect(x: -1, y: -11, width: 2, height: 2), Pal.rgb(0x8a6a20))
            c.restoreGState()
        case .starMobile:
            line(c, CGPoint(x: x, y: y0 - 2), CGPoint(x: x, y: y0 - 5), rope, 1)
            fill(c, CGRect(x: x - 9, y: y0 - 6, width: 18, height: 1), woodDark)
            for (i, len) in [CGFloat(6), 12, 8].enumerated() {
                let sx = x - 8 + CGFloat(i) * 8
                fill(c, CGRect(x: sx, y: y0 - 6 - len, width: 1, height: len), Pal.rgb(0x8a8a9a))
                star(c, CGPoint(x: sx + 0.5, y: y0 - 9 - len), r: 4, rot: CGFloat(t * 0.6 + Double(i)), Pal.rgb(0xffd23f))
            }
        default:
            break
        }
    }

    /// 把物种自带的小头像对中贴上去。同一行里连着的同色格子并成一条填
    private static func face(_ c: CGContext, _ f: HomeStyle.Face, center: CGPoint) {
        let top = center.y + CGFloat(f.rows.count) * f.cell / 2
        for (j, row) in f.rows.enumerated() {
            let px = Array(row)
            let left = center.x - CGFloat(px.count) * f.cell / 2
            var i = 0
            while i < px.count {
                var end = i + 1
                while end < px.count, px[end] == px[i] { end += 1 }
                if let color = f.palette[px[i]] {
                    fill(c, CGRect(x: left + CGFloat(i) * f.cell, y: top - CGFloat(j + 1) * f.cell,
                                   width: CGFloat(end - i) * f.cell, height: f.cell), Pal.rgb(color))
                }
                i = end
            }
        }
    }

    // MARK: 工具

    private static func sparkle(_ c: CGContext, at p: CGPoint, t: Double) {
        guard t < 3 else { return }
        let a = CGFloat(t < 0.4 ? t / 0.4 : max(0, (3 - t) / 2.6))
        for i in 0..<4 {
            let ang = Double(i) * .pi / 2 + t * 1.5
            let d = 12 + 3 * sin(t * 4 + Double(i))
            let q = CGPoint(x: p.x + CGFloat(cos(ang) * d), y: p.y + CGFloat(sin(ang) * d))
            star(c, q, r: 3, rot: CGFloat(t * 2), Pal.rgb(0xfff2a8, a))
        }
    }

    private static func star(_ c: CGContext, _ p: CGPoint, r: CGFloat, rot: CGFloat, _ color: CGColor) {
        let path = CGMutablePath()
        for k in 0..<10 {
            let rr = k % 2 == 0 ? r : r * 0.45
            let ang = rot + CGFloat(k) * .pi / 5 + .pi / 2
            let q = CGPoint(x: p.x + cos(ang) * rr, y: p.y + sin(ang) * rr)
            if k == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        c.addPath(path); c.setFillColor(color); c.fillPath()
    }

    private static func fill(_ c: CGContext, _ r: CGRect, _ color: CGColor) {
        c.setFillColor(color); c.fill(r)
    }

    private static func line(_ c: CGContext, _ a: CGPoint, _ b: CGPoint, _ color: CGColor, _ w: CGFloat) {
        c.move(to: a); c.addLine(to: b)
        c.setStrokeColor(color); c.setLineWidth(w); c.strokePath()
    }
}
