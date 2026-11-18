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
        private var images: [CGImage?]

        var count: Int { frames.count }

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
            boxes = frames.map { f in
                var x0 = raw.w, x1 = -1, y0 = raw.h, y1 = -1
                for (i, v) in f.enumerated() where v != 255 {
                    let x = i % raw.w, y = i / raw.w
                    x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                }
                return (x0, x1, y0, y1)
            }
            images = Array(repeating: nil, count: frames.count)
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
