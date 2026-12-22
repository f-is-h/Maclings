import AppKit
import ScreenCaptureKit

/// 用屏幕录制权限给台前调度缩略图量真实的边：缩略图是斜着画的，看得见的顶边比窗口列表给的外框低，而且左右不一样高。
///
/// 做法：只截系统 WindowManager 画缩略图的那个窗口（截出来缩略图以外是透明的），
/// 逐列找最上面一个不透明的像素，得到左右两端的顶边高度和看得见的左右范围。
/// 结果按缩略图尺寸缓存（同一种尺寸的缩略图倾斜方式一样），量过一次就不再截图。
///
/// 没有屏幕录制权限时什么都不做，`WorldModel` 继续用估计值。
/// 只在用户从菜单里打开"让宠物看清台前调度"之后才会申请权限，启动时不弹窗。
final class StageCalibrator {
    /// 一种尺寸缩略图的真实轮廓（都是相对外框的比例）
    struct Shape {
        /// 左端、右端的顶边比外框顶低多少（占外框高度）
        var leftInset: CGFloat
        var rightInset: CGFloat
        /// 看得见的部分从外框的哪儿到哪儿（占外框宽度）
        var minX: CGFloat
        var maxX: CGFloat
    }

    static let shared = StageCalibrator()
    static let enabledKey = "stageCalibration"

    private(set) var shapes: [String: Shape] = [:]
    private var pending: Set<String> = []
    private var failedAt: [String: Date] = [:]

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// 打开：没权限就申请（系统会弹窗或者让用户去系统设置里勾）
    func enable() {
        enabled = true
        if !hasPermission { CGRequestScreenCaptureAccess() }
    }

    static func key(_ size: CGSize) -> String { "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))" }

    func shape(for size: CGSize) -> Shape? { shapes[Self.key(size)] }

    /// 每次刷新窗口列表时调用：有没量过的缩略图尺寸就去量。cgRect 是 CG 坐标（原点在左上）
    func calibrate(thumbnails: [(size: CGSize, cgRect: CGRect)]) {
        guard enabled, hasPermission else { return }
        for t in thumbnails {
            let k = Self.key(t.size)
            if shapes[k] != nil || pending.contains(k) { continue }
            if let f = failedAt[k], Date().timeIntervalSince(f) < 30 { continue }
            pending.insert(k)
            Task { await self.measure(key: k, cgRect: t.cgRect) }
        }
    }

    private func measure(key k: String, cgRect: CGRect) async {
        let result = await Self.capture(cgRect)
        await MainActor.run {
            pending.remove(k)
            if let s = result {
                shapes[k] = s
                if Brain.logging {
                    print(String(format: "  台前调度缩略图 %@：顶边左 %.2f 右 %.2f，看得见 %.2f–%.2f", k, s.leftInset, s.rightInset, s.minX, s.maxX))
                    fflush(stdout)
                }
            } else {
                if Brain.logging { print("  台前调度缩略图 \(k)：没量出来，30 秒后再试"); fflush(stdout) }
                failedAt[k] = Date()
            }
        }
    }

    /// 缩略图是系统直接合成的，WindowManager 那个同尺寸的窗口里截不到内容（2026-11-19 实测是空白）。
    /// 所以截两张同一块屏幕：一张是屏幕上实际的样子（去掉自己的宠物窗口），一张只有桌面壁纸。
    /// 两张不一样的像素就是缩略图，逐列找最上面的那一个就是它真实的顶边。
    private static let margin: CGFloat = 4

    private static func capture(_ cgRect: CGRect) async -> Shape? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return nil }
        let center = CGPoint(x: cgRect.midX, y: cgRect.midY)
        guard let display = content.displays.first(where: { $0.frame.contains(center) }) else { return nil }
        // 壁纸：铺满整块屏幕、层级最低的那几个窗口（"墙纸"进程、WindowServer 的底板），不按名字找，换语言也不受影响
        let wallpaper = content.windows.filter {
            $0.windowLayer < -2_147_483_610 && $0.frame.width >= display.frame.width - 1 && $0.frame.height >= display.frame.height - 1
        }
        guard !wallpaper.isEmpty else { return nil }
        let own = content.windows.filter { $0.owningApplication?.processID == getpid() }
        let region = cgRect.insetBy(dx: -margin, dy: -margin)
        let cfg = SCStreamConfiguration()
        let scale: CGFloat = 2
        cfg.sourceRect = region.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        cfg.width = Int(region.width * scale)
        cfg.height = Int(region.height * scale)
        cfg.showsCursor = false
        guard let shot = try? await SCScreenshotManager.captureImage(
                  contentFilter: SCContentFilter(display: display, excludingWindows: own), configuration: cfg),
              let bg = try? await SCScreenshotManager.captureImage(
                  contentFilter: SCContentFilter(display: display, including: wallpaper), configuration: cfg) else { return nil }
        #if DEBUG
        if let dir = DevEnv["MACLINGS_STAGE_DUMP"] {
            for (img, tag) in [(shot, "shot"), (bg, "bg")] {
                let url = URL(fileURLWithPath: dir).appendingPathComponent("stage-\(key(cgRect.size))-\(tag).png")
                if let d = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) { try? d.write(to: url) }
            }
        }
        #endif
        return analyze(shot: shot, background: bg, scale: scale, frame: cgRect.size)
    }

    /// 两张图逐像素比，逐列找最上面一段连续不同的像素（连续几行都不同才算，避开噪点和淡淡的阴影），
    /// 拟合成一条斜线，换算成相对外框的比例
    static func analyze(shot: CGImage, background: CGImage, scale: CGFloat, frame: CGSize) -> Shape? {
        let w = shot.width, h = shot.height
        guard w > 8, h > 8, background.width == w, background.height == h else { return nil }
        func pixels(_ img: CGImage) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return buf
        }
        guard let a = pixels(shot), let b = pixels(background) else { return nil }
        func differs(_ x: Int, _ y: Int) -> Bool {
            let i = (y * w + x) * 4
            let d = abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2]))
            return d > 60
        }
        // 第 0 行是图片顶部
        var tops: [(x: Int, y: Int)] = []
        for x in 0..<w {
            var y = 0
            while y < h - 4 {
                if differs(x, y) && differs(x, y + 1) && differs(x, y + 2) && differs(x, y + 3) {
                    tops.append((x, y))
                    break
                }
                y += 1
            }
        }
        guard tops.count > w / 3 else { return nil }
        let trim = max(1, tops.count / 20)
        let body = Array(tops[trim..<(tops.count - trim)])
        guard body.count >= 4 else { return nil }
        let n = CGFloat(body.count)
        let sx = body.reduce(0) { $0 + CGFloat($1.x) }, sy = body.reduce(0) { $0 + CGFloat($1.y) }
        let sxx = body.reduce(0) { $0 + CGFloat($1.x * $1.x) }, sxy = body.reduce(0) { $0 + CGFloat($1.x * $1.y) }
        let den = n * sxx - sx * sx
        guard abs(den) > 0.001 else { return nil }
        let k = (n * sxy - sx * sy) / den, c = (sy - k * sx) / n
        // 像素 → 相对外框的比例（图比外框四周各多 margin 点）
        let x0 = CGFloat(tops.first!.x), x1 = CGFloat(tops.last!.x)
        func fx(_ px: CGFloat) -> CGFloat { (px / scale - margin) / frame.width }
        func fy(_ py: CGFloat) -> CGFloat { (py / scale - margin) / frame.height }
        return Shape(leftInset: clamp(fy(c + k * x0), 0, 0.6), rightInset: clamp(fy(c + k * x1), 0, 0.6),
                     minX: clamp(fx(x0), 0, 1), maxX: clamp(fx(x1 + 1), 0, 1))
    }
}
