import CoreGraphics
import Foundation

/// Clawd 的逐帧像素数据（数据表在生成文件 ClawdSprites.swift 里）
enum ClawdSprites {
    /// 原版的紧凑编码，见 scripts/extract-clawd.py
    struct Raw {
        let w: Int
        let h: Int
        let fps: Int
        /// 身体包围盒 [x, y, w, h]（y 向下）
        let box: [Int]
        let palette: [UInt32]
        let base: String
        let deltas: [String]
    }

    /// 一帧的挂载点，精灵像素坐标（y 向下，以像素边为单位，像素 (x, y) 占 x…x+1）。
    /// 手分左右两只存：朝向前方的是哪只要等镜像之后在屏幕空间里选。
    struct FrameAnchors {
        /// 身体方块（身体色 + 阴影色 + 眼睛色构成的最大实心矩形）
        var body: CGRect
        /// 眼睛包围盒（0～2 个，按 x 排序）
        var eyes: [CGRect]
        var headTop: CGPoint
        var face: CGPoint
        var mouth: CGPoint
        /// 精灵左侧、右侧的手（肢体端点；找不到时是身体那一侧的中部）
        var handL: CGPoint
        var handR: CGPoint
        /// 自动算出来的结果可靠；不可靠的帧沿用了前一个可靠帧
        var reliable: Bool
    }

    /// 像素的颜色类别
    enum Ink { case body, shade, eye, prop }

    static func ink(_ rgb: UInt32) -> Ink {
        switch rgb & 0xffffff {
        case 0xd97757, 0xd87656: return .body
        case 0xbe684d, 0xbf694d: return .shade
        case 0x141413, 0x000000: return .eye
        default: return .prop
        }
    }

    /// 解码后的一套动画
    final class Clip {
        let name: String
        let w: Int
        let h: Int
        /// 锚点（脚底中心），精灵像素坐标，y 向下
        let ax: CGFloat
        let ay: CGFloat
        /// 每帧的调色板下标，255 为透明
        let frames: [[UInt8]]
        /// 每帧不透明像素的包围盒
        let boxes: [(x0: Int, x1: Int, y0: Int, y1: Int)]
        let palette: [UInt32]
        /// 每帧的挂载点
        let anchors: [FrameAnchors]
        private var images: [CGImage?]

        var count: Int { frames.count }

        /// 用现成的像素帧建一套动画（部件拼的新姿势用）。override 可以改掉自动算的挂载点（比如画在身上的手）
        init(name: String, w: Int, h: Int, ax: Int, ay: Int, palette: [UInt32], frames: [[UInt8]],
             override: ((inout FrameAnchors) -> Void)? = nil) {
            self.name = name
            self.w = w
            self.h = h
            self.ax = CGFloat(ax)
            self.ay = CGFloat(ay)
            self.palette = palette
            self.frames = frames
            boxes = frames.map { Clip.bounds($0, w: w, h: h) }
            var list = Clip.computeAnchors(frames, w: w, h: h, palette: palette)
            if let override {
                for i in list.indices { override(&list[i]) }
            }
            anchors = list
            images = Array(repeating: nil, count: frames.count)
        }

        init(name: String, raw: Raw) {
            self.name = name
            w = raw.w
            h = raw.h
            palette = raw.palette
            let box = raw.box[2] > 0 ? raw.box : [0, 0, raw.w, raw.h]
            ax = CGFloat(box[0]) + CGFloat(box[2]) / 2
            ay = CGFloat(box[1] + box[3])

            var cur = raw.base.utf8.map { Clip.value($0) }
            var frames = [cur]
            for d in raw.deltas {
                if !d.isEmpty {
                    for token in d.split(separator: ",") {
                        let bytes = Array(token.utf8)
                        var pos = 0
                        for b in bytes.dropLast() { pos = pos * 36 + Int(Clip.value(b)) }
                        cur[pos] = Clip.value(bytes[bytes.count - 1])
                    }
                }
                frames.append(cur)
            }
            self.frames = frames
            boxes = frames.map { Clip.bounds($0, w: raw.w, h: raw.h) }
            anchors = Clip.computeAnchors(frames, w: raw.w, h: raw.h, palette: raw.palette)
            images = Array(repeating: nil, count: frames.count)
        }

        private static func bounds(_ f: [UInt8], w: Int, h: Int) -> (x0: Int, x1: Int, y0: Int, y1: Int) {
            var x0 = w, x1 = -1, y0 = h, y1 = -1
            for (i, v) in f.enumerated() where v != 255 {
                let x = i % w, y = i / w
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
            return (x0, x1, y0, y1)
        }

        // MARK: 挂载点

        /// 逐帧算挂载点。算不准的帧（身体翻转时）沿用前一个可靠帧
        private static func computeAnchors(_ frames: [[UInt8]], w: Int, h: Int, palette: [UInt32]) -> [FrameAnchors] {
            let inks = palette.map { ClawdSprites.ink($0) }
            var out: [FrameAnchors] = []
            var lastGood: FrameAnchors?
            for f in frames {
                let kinds: [Ink?] = f.map { $0 == 255 || Int($0) >= inks.count ? nil : inks[Int($0)] }
                var a = frameAnchors(kinds, w: w, h: h)
                if a.reliable {
                    lastGood = a
                } else if let g = lastGood {
                    a = g
                    a.reliable = false
                }
                out.append(a)
            }
            // 开头就不可靠的帧，往后找第一个可靠帧
            if let first = out.firstIndex(where: { $0.reliable }), first > 0 {
                for i in 0..<first { out[i] = out[first]; out[i].reliable = false }
            }
            return out
        }

        private static func frameAnchors(_ k: [Ink?], w: Int, h: Int) -> FrameAnchors {
            func at(_ x: Int, _ y: Int) -> Ink? { x >= 0 && x < w && y >= 0 && y < h ? k[y * w + x] : nil }
            let t = torso(k, w: w, h: h)
            let body = CGRect(x: t.x, y: t.y, width: t.w, height: t.h)
            let cx = CGFloat(t.x) + CGFloat(t.w) / 2
            let cy = CGFloat(t.y) + CGFloat(t.h) / 2

            // 眼睛：身体框外扩 1 格之内的眼睛色像素，按 8 连通分块（道具里的黑点不算）
            var eyePixels = Set<Int>()
            for y in (t.y - 1)...(t.y + t.h) {
                for x in (t.x - 1)...(t.x + t.w) where at(x, y) == .eye { eyePixels.insert(y * w + x) }
            }
            var eyeBlobs: [CGRect] = []
            var seen = Set<Int>()
            for p in eyePixels.sorted() where !seen.contains(p) {
                var todo = [p]
                seen.insert(p)
                var x0 = w, x1 = -1, y0 = h, y1 = -1
                while let q = todo.popLast() {
                    let x = q % w, y = q / w
                    x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let n = (y + dy) * w + (x + dx)
                            if eyePixels.contains(n), !seen.contains(n) { seen.insert(n); todo.append(n) }
                        }
                    }
                }
                eyeBlobs.append(CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
            }
            eyeBlobs.sort { $0.minX < $1.minX }

            // 身体太窄、太高、眼睛多于两块，或者两只眼睛上下排（身体横过来了）就算不准。都出现在霹雳舞里
            var reliable = t.w >= 14 && t.h <= 15 && eyeBlobs.count <= 2
            if eyeBlobs.count == 2, abs(eyeBlobs[1].midY - eyeBlobs[0].midY) > abs(eyeBlobs[1].midX - eyeBlobs[0].midX) {
                reliable = false
            }

            let headTop = CGPoint(x: cx, y: CGFloat(t.y))
            var face = CGPoint(x: cx, y: CGFloat(t.y) + 3)
            var mouth = CGPoint(x: cx, y: CGFloat(t.y) + 5.5)
            if !eyeBlobs.isEmpty {
                let u = eyeBlobs.dropFirst().reduce(eyeBlobs[0]) { $0.union($1) }
                face = CGPoint(x: u.midX, y: u.midY)
                // 嘴在两眼中间、眼睛下面空一格
                mouth = CGPoint(x: u.midX, y: u.maxY + 1.5)
            }

            // 手：去掉身体方块后剩下的身体色 / 阴影色连通块里，伸到身体下部 4 行以上的那些
            // （只在最下面几行和身体下面的是腿；盘腿坐时身体方块会把腿的上半截也包进去）
            var limbs: [[(Int, Int)]] = []
            var used = Set<Int>()
            func inTorso(_ x: Int, _ y: Int) -> Bool { x >= t.x && x < t.x + t.w && y >= t.y && y < t.y + t.h }
            func limbInk(_ x: Int, _ y: Int) -> Bool {
                let i = at(x, y)
                return (i == .body || i == .shade) && !inTorso(x, y)
            }
            for y in 0..<h {
                for x in 0..<w where limbInk(x, y) && !used.contains(y * w + x) {
                    var comp: [(Int, Int)] = []
                    var todo = [(x, y)]
                    used.insert(y * w + x)
                    while let (px, py) = todo.popLast() {
                        comp.append((px, py))
                        for (nx, ny) in [(px + 1, py), (px - 1, py), (px, py + 1), (px, py - 1)]
                        where limbInk(nx, ny) && !used.contains(ny * w + nx) {
                            used.insert(ny * w + nx)
                            todo.append((nx, ny))
                        }
                    }
                    // 要贴着身体方块（彩纸之类和身体同色的碎片不算），并且不能只是腿
                    let touches = comp.contains { p in
                        p.0 >= t.x - 1 && p.0 <= t.x + t.w && p.1 >= t.y - 1 && p.1 <= t.y + t.h
                    }
                    // 端点只在身体下部 2 行以上找：手臂连着腿的（Running 的后侧、Facepalm 的右边缘）不会被当成伸到脚底的手
                    let upper = comp.filter { $0.1 < t.y + t.h - 2 }
                    if touches && comp.contains(where: { $0.1 < t.y + t.h - 4 }) && !upper.isEmpty { limbs.append(upper) }
                }
            }
            // 每个肢体块的端点：沿“身体中心 → 肢体重心”方向投影最远的那一截（1 格厚）的中心
            func tip(_ c: [(Int, Int)]) -> (point: CGPoint, reach: CGFloat) {
                let n = CGFloat(c.count)
                let gx = c.reduce(0) { $0 + CGFloat($1.0) + 0.5 } / n
                let gy = c.reduce(0) { $0 + CGFloat($1.1) + 0.5 } / n
                var dx = gx - cx, dy = gy - cy
                let len = max(0.001, (dx * dx + dy * dy).squareRoot())
                dx /= len; dy /= len
                let proj = c.map { (CGFloat($0.0) + 0.5 - cx) * dx + (CGFloat($0.1) + 0.5 - cy) * dy }
                let far = proj.max() ?? 0
                let end = c.indices.filter { proj[$0] >= far - 1 }
                let ex = end.reduce(0) { $0 + CGFloat(c[$1].0) + 0.5 } / CGFloat(end.count)
                let ey = end.reduce(0) { $0 + CGFloat(c[$1].1) + 0.5 } / CGFloat(end.count)
                return (CGPoint(x: ex, y: ey), far)
            }
            let tips = limbs.map { (tip($0), $0.reduce(0) { $0 + CGFloat($1.0) + 0.5 } / CGFloat($0.count)) }
            let right = tips.filter { $0.1 >= cx }.max { $0.0.reach < $1.0.reach }?.0.point
            let left = tips.filter { $0.1 < cx }.max { $0.0.reach < $1.0.reach }?.0.point
            let handR = right ?? CGPoint(x: CGFloat(t.x + t.w), y: cy)
            let handL = left ?? CGPoint(x: CGFloat(t.x), y: cy)

            return FrameAnchors(body: body, eyes: eyeBlobs, headTop: headTop, face: face, mouth: mouth,
                                handL: handL, handR: handR, reliable: reliable)
        }

        /// 身体色 / 阴影色 / 眼睛色构成的最大实心矩形（直方图 + 单调栈）
        private static func torso(_ k: [Ink?], w: Int, h: Int) -> (x: Int, y: Int, w: Int, h: Int) {
            var heights = [Int](repeating: 0, count: w)
            var best = (x: 0, y: 0, w: 0, h: 0)
            for y in 0..<h {
                for x in 0..<w {
                    let i = k[y * w + x]
                    heights[x] = (i == .body || i == .shade || i == .eye) ? heights[x] + 1 : 0
                }
                var stack: [(x: Int, h: Int)] = []
                for x in 0...w {
                    let cur = x < w ? heights[x] : 0
                    var start = x
                    while let top = stack.last, top.h >= cur {
                        stack.removeLast()
                        if top.h * (x - top.x) > best.w * best.h {
                            best = (top.x, y - top.h + 1, x - top.x, top.h)
                        }
                        start = top.x
                    }
                    stack.append((start, cur))
                }
            }
            return best
        }

        /// base36 字符 → 调色板下标；'.' → 255（透明）
        private static func value(_ c: UInt8) -> UInt8 {
            switch c {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): return c - UInt8(ascii: "0")
            case UInt8(ascii: "a")...UInt8(ascii: "z"): return c - UInt8(ascii: "a") + 10
            default: return 255
            }
        }

        func clamped(_ i: Int) -> Int { max(0, min(count - 1, i)) }

        /// 第 i 帧的位图（第一次用到时生成并缓存）
        func image(_ i: Int) -> CGImage? {
            let i = clamped(i)
            if let img = images[i] { return img }
            var rgba = [UInt8](repeating: 0, count: w * h * 4)
            for (p, v) in frames[i].enumerated() where v != 255 && Int(v) < palette.count {
                let c = palette[Int(v)]
                rgba[p * 4] = UInt8((c >> 16) & 0xff)
                rgba[p * 4 + 1] = UInt8((c >> 8) & 0xff)
                rgba[p * 4 + 2] = UInt8(c & 0xff)
                rgba[p * 4 + 3] = 255
            }
            guard let provider = CGDataProvider(data: Data(rgba) as CFData),
                  let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false,
                                    intent: .defaultIntent) else { return nil }
            images[i] = img
            return img
        }
    }

    private static var cache: [String: Clip] = [:]

    static func clip(_ name: String) -> Clip {
        if let c = cache[name] { return c }
        guard let raw = raw[name] else { fatalError("没有 Clawd 动画数据：\(name)") }
        let c = Clip(name: name, raw: raw)
        cache[name] = c
        return c
    }

    static var names: [String] { raw.keys.sorted() }
}
