import AppKit
import CoreGraphics

/// 别的 App 的一个窗口（坐标已转成 Cocoa 全局坐标：原点在主屏左下角，y 向上）
struct WindowInfo {
    let id: CGWindowID
    let pid: pid_t
    let owner: String
    let frame: CGRect
}

/// 可以站上去的平台：某个窗口顶边上没被别的窗口挡住的一段
struct Platform {
    let windowID: CGWindowID
    let y: CGFloat
    let minX: CGFloat
    let maxX: CGFloat
    /// 生成这段平台时窗口的 minX，窗口移动后用来换算偏移
    let windowMinX: CGFloat
}

/// 宠物眼中的桌面：屏幕、窗口、平台、鼠标。
/// 读取窗口位置不需要任何系统权限。
final class WorldModel {
    private(set) var windows: [WindowInfo] = []
    private(set) var platforms: [Platform] = []
    private(set) var screenFrames: [CGRect] = []
    private(set) var visibleFrames: [CGRect] = []
    private var primaryHeight: CGFloat = 0
    private let ownPID = getpid()

    private(set) var cursor: CGPoint = NSEvent.mouseLocation
    private(set) var cursorVelocity: CGVector = .zero
    /// 鼠标静止了多久
    private(set) var cursorStillTime: Double = 0
    var cursorSpeed: CGFloat { cursorVelocity.length }
    /// 主人快速来回晃鼠标（系统会放大光标）：最近一次发生在多久以前
    private(set) var cursorShakeAge: Double = 99
    private var shakeTurns: [Double] = []
    private var lastShakeDir: CGFloat = 0
    private var clock: Double = 0

    /// 台前调度（Stage Manager）左侧挂起的缩略图。它们在窗口列表里是 App 自己的小窗口，
    /// 和系统 WindowManager 的一个窗口完全重叠，靠这个认出来
    private(set) var stageThumbnails: Set<CGWindowID> = []
    /// 缩略图是斜着的：看得见的顶边比外框低一截（占外框高度的比例）。没有截图校准前先用估计值
    static var stageTopInsetRatio: CGFloat = 0.03
    /// 最近新出现的窗口（宠物会被吓一跳）
    private(set) var newWindows: [(frame: CGRect, at: Double)] = []
    private var knownIDs: Set<CGWindowID> = []
    private var firstRefresh = true

    /// 桌面小组件（0.5.0）：属于通知中心、在桌面层（比所有普通窗口都低）。上面有地方时可以站
    // Dock：有辅助功能权限、放在主屏底下时读到它真正占的那块（只有图标那一条，不是整条底边）。
    // 读得到时 Dock 是一块平台（id = dockID，和窗口顶一样能站、能从边上跳下去），它两边的地面是屏幕真正的底边；
    // 读不到时照旧：整条底边按 Dock 高度当地面
    static let dockID: CGWindowID = 0x7FFF_D0C0
    /// Dock 那一块（x 是 Dock 的左右，y 从屏幕底边到 Dock 顶 = 可用区域底边）
    private(set) var dock: CGRect?
    private var dockReadIn = 0

    private(set) var widgets: [WindowInfo] = []
    private var widgetIDs: Set<CGWindowID> = []
    private var widgetRefreshIn = 0
    private lazy var widgetOwnerPID: pid_t? = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier

    private var liveFrameCache: [CGWindowID: CGRect] = [:]
    private var missingCache: Set<CGWindowID> = []
    private var liveCacheAge = 0.0
    /// 上一次查到的位置、最近一次发现窗口在动的时间：用来判断要不要每帧都问
    private var liveLast: [CGWindowID: CGRect] = [:]
    private var lastLiveMove = -10.0

    // MARK: - 每帧

    func beginFrame(dt: Double) {
        // 窗口实时位置：每次问都要跨进程等窗口服务器回话（醒着时主线程七成的时间耗在这上面），所以不每帧都问。
        // - 按着鼠标（可能在拖窗口）、窗口刚动过的半秒内：每帧问，站在被拖动的窗口上要跟得紧
        // - 平时每 0.1 秒问一次（程序挪窗口、分屏快捷键这种最多慢 0.1 秒，之后进入"在动"每帧跟）
        // - 都睡着时 0.25 秒一次
        liveCacheAge += dt
        let hot = NSEvent.pressedMouseButtons != 0 || clock - lastLiveMove < 0.5
        let every = Pacing.calm ? 0.25 : hot ? 0 : 0.1
        if liveCacheAge >= every {
            liveCacheAge = 0
            liveFrameCache.removeAll(keepingCapacity: true)
            missingCache.removeAll(keepingCapacity: true)
        }

        let p = NSEvent.mouseLocation
        let raw = (p - cursor) * CGFloat(1 / dt)
        cursorVelocity = lerp(cursorVelocity, raw, smoothing(18, CGFloat(dt)))
        if p == cursor { cursorStillTime += dt } else { cursorStillTime = 0 }
        cursor = p

        // 晃鼠标检测：一秒内横向高速掉头 4 次以上
        clock += dt
        cursorShakeAge += dt
        if abs(raw.dx) > 1400 {
            let dir: CGFloat = raw.dx > 0 ? 1 : -1
            if dir != lastShakeDir {
                lastShakeDir = dir
                shakeTurns.append(clock)
            }
        }
        shakeTurns.removeAll { clock - $0 > 1.0 }
        if shakeTurns.count >= 4 && cursorShakeAge > 2 {
            cursorShakeAge = 0
            shakeTurns.removeAll()
        }
    }

    // MARK: - 屏幕

    private func refreshScreens() {
        let screens = NSScreen.screens
        screenFrames = screens.map(\.frame)
        visibleFrames = screens.map(\.visibleFrame)
        primaryHeight = screens.first?.frame.height ?? 0
    }

    /// 某点所在屏幕的可用区域（去掉菜单栏和 Dock）。不在任何屏幕内就找最近的。
    func visibleFrame(near p: CGPoint) -> CGRect {
        if let i = screenFrames.firstIndex(where: { $0.contains(p) }) { return visibleFrames[i] }
        var best = visibleFrames.first ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (i, f) in screenFrames.enumerated() {
            let dx = max(f.minX - p.x, 0, p.x - f.maxX)
            let dy = max(f.minY - p.y, 0, p.y - f.maxY)
            let d = dx * dx + dy * dy
            if d < bestDist { bestDist = d; best = visibleFrames[i] }
        }
        return best
    }

    private func toCG(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    private func toCocoa(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    // MARK: - 窗口

    /// 重新读取所有窗口并计算平台（约每 0.1 秒一次）
    func refresh() {
        refreshScreens()
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return }
        var result: [WindowInfo] = []
        var wmRects: [CGRect] = []
        for d in list {
            if (d[kCGWindowOwnerName as String] as? String) == "WindowManager",
               (d[kCGWindowLayer as String] as? Int) == 0,
               let bd = d[kCGWindowBounds as String] as? NSDictionary,
               let r = CGRect(dictionaryRepresentation: bd as CFDictionary) {
                wmRects.append(r)
                continue
            }
            // 只要普通窗口层（排除菜单栏、Dock、浮动面板等）
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let id = (d[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
                  r.width >= 120, r.height >= 60 else { continue }
            if let alpha = d[kCGWindowAlpha as String] as? Double, alpha < 0.1 { continue }
            let owner = d[kCGWindowOwnerName as String] as? String ?? ""
            result.append(WindowInfo(id: id, pid: pid, owner: owner, frame: toCocoa(r)))
        }
        windows = result  // 顺序：从前到后
        // 和 WindowManager 窗口完全重叠的小窗口就是台前调度的缩略图
        let thumbs = result.filter { w in
            w.frame.width < 260 && wmRects.contains { abs($0.width - w.frame.width) < 1 && abs($0.height - w.frame.height) < 1 && abs(primaryHeight - $0.maxY - w.frame.minY) < 1 }
        }
        stageThumbnails = Set(thumbs.map(\.id))
        // 有屏幕录制权限时，量一下缩略图真实的斜边
        StageCalibrator.shared.calibrate(thumbnails: thumbs.map { ($0.frame.size, toCG($0.frame)) })
        // 新出现的窗口：一次冒出很多的（切换桌面、取消隐藏、台前调度换组）不算
        let ids = Set(result.map(\.id))
        let fresh = ids.subtracting(knownIDs)
        if !firstRefresh && fresh.count <= 2 {
            for w in result where fresh.contains(w.id) && w.frame.width > 200 && w.frame.height > 150 && !stageThumbnails.contains(w.id) {
                newWindows.append((w.frame, clock))
            }
        }
        newWindows.removeAll { clock - $0.at > 1.5 }
        knownIDs = ids
        firstRefresh = false
        // 小组件很少动：每秒读一次就够（读窗口列表不便宜）
        widgetRefreshIn -= 1
        if widgetRefreshIn <= 0 {
            widgetRefreshIn = 10
            refreshWidgets()
        }
        DesktopIcons.shared.refreshIfNeeded()
        // Dock 很少变：每 2 秒读一次（读辅助功能树要几毫秒）
        dockReadIn -= 1
        if dockReadIn <= 0 {
            dockReadIn = 20
            refreshDock()
        }
        rebuildPlatforms()
    }

    private func refreshDock() {
        guard let f = DockWatcher.dockFrame(), let main = screenFrames.first, let vf = visibleFrames.first,
              vf.minY - main.minY > 8, f.width > 40, f.minX >= main.minX - 1, f.maxX <= main.maxX + 1 else {
            dock = nil; return
        }
        dock = CGRect(x: f.minX, y: main.minY, width: f.width, height: vf.minY - main.minY)
    }

    /// 这块屏幕上 Dock 那一块（Dock 不在这块屏幕、读不到时 nil）
    func dock(near p: CGPoint) -> CGRect? {
        guard let d = dock, let main = screenFrames.first, screenFrame(near: p) == main else { return nil }
        return d
    }

    /// 某点所在屏幕的整块范围（不在任何屏幕内就找最近的）
    func screenFrame(near p: CGPoint) -> CGRect {
        if let f = screenFrames.first(where: { $0.contains(p) }) { return f }
        return screenFrames.min(by: { dist2($0, p) < dist2($1, p) }) ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func dist2(_ f: CGRect, _ p: CGPoint) -> CGFloat {
        let dx = max(f.minX - p.x, 0, p.x - f.maxX), dy = max(f.minY - p.y, 0, p.y - f.maxY)
        return dx * dx + dy * dy
    }

    /// 地面高度：Dock 读得到时，Dock 左右两边是屏幕真正的底边、Dock 那一段是 Dock 顶；否则是可用区域底边
    func groundY(atX x: CGFloat, near p: CGPoint) -> CGFloat {
        let b = visibleFrame(near: p)
        guard let d = dock(near: p) else { return b.minY }
        return x >= d.minX && x <= d.maxX ? d.maxY : d.minY
    }

    /// 站在地上（不是 Dock 上）时能走的那一段：Dock 读得到时被 Dock 隔成左右两段
    func floorSpan(near p: CGPoint) -> ClosedRange<CGFloat> {
        let b = visibleFrame(near: p)
        guard let d = dock(near: p) else { return b.minX...b.maxX }
        return p.x < d.midX ? b.minX...max(b.minX, d.minX) : min(b.maxX, d.maxX)...b.maxX
    }

    func isWidget(_ id: CGWindowID) -> Bool { widgetIDs.contains(id) }

    private func refreshWidgets() {
        if widgetOwnerPID == nil || NSRunningApplication(processIdentifier: widgetOwnerPID!) == nil {
            widgetOwnerPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier
        }
        guard let owner = widgetOwnerPID,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            widgets = []; widgetIDs = []; return
        }
        var out: [WindowInfo] = []
        for d in list {
            guard let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid == owner,
                  let layer = d[kCGWindowLayer as String] as? Int, layer < 0,
                  let id = (d[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
                  r.width >= 100, r.height >= 100,
                  // 盖满整块屏幕的（通知中心本身的背景之类）不算
                  !screenFrames.contains(where: { $0.width <= r.width + 1 && $0.height <= r.height + 1 }) else { continue }
            out.append(WindowInfo(id: id, pid: pid, owner: "小组件", frame: toCocoa(r)))
        }
        widgets = out
        widgetIDs = Set(out.map(\.id))
    }

    private func rebuildPlatforms() {
        var out: [Platform] = []
        // 小组件、桌面图标排在所有窗口后面：普通窗口都在它们前面，盖住顶边的部分站不了
        let icons = DesktopIcons.shared.icons.map { WindowInfo(id: $0.id, pid: 0, owner: "桌面图标", frame: $0.frame) }
        let all = windows + widgets + icons
        for (i, w) in all.enumerated() {
            let y = w.frame.maxY - topInset(of: w.id, frame: w.frame)
            let vf = visibleFrame(near: CGPoint(x: w.frame.midX, y: y - 1))
            // 贴着菜单栏的窗口（最大化）顶上站不下
            guard y < vf.maxY - 40, y > vf.minY + 10 else { continue }
            var lo = w.frame.minX, hi = w.frame.maxX
            if stageThumbnails.contains(w.id), let shape = StageCalibrator.shared.shape(for: w.frame.size) {
                // 量过的缩略图：只有看得见的那段能站
                lo = w.frame.minX + w.frame.width * shape.minX + 4
                hi = w.frame.minX + w.frame.width * shape.maxX - 4
            }
            var segs: [(CGFloat, CGFloat)] = [(max(lo, vf.minX), min(hi, vf.maxX))]
            // 扣掉被前面窗口挡住的部分。普通窗口：顶边上方 30 点内有窗口也算挡住（站不下）；
            // 台前调度缩略图上下只隔十几点，宠物又浮在所有窗口上面，只扣真正压住顶边的
            let thumb = stageThumbnails.contains(w.id)
            for j in 0..<i {
                let f = all[j].frame
                guard f.minY < y + (thumb ? 2 : 30), f.maxY > y - 2 else { continue }
                segs = segs.flatMap { s -> [(CGFloat, CGFloat)] in
                    if f.maxX <= s.0 || f.minX >= s.1 { return [s] }
                    var parts: [(CGFloat, CGFloat)] = []
                    if f.minX > s.0 { parts.append((s.0, f.minX)) }
                    if f.maxX < s.1 { parts.append((f.maxX, s.1)) }
                    return parts
                }
            }
            for s in segs where s.1 - s.0 > 40 {
                out.append(Platform(windowID: w.id, y: y, minX: s.0, maxX: s.1, windowMinX: w.frame.minX))
            }
        }
        // Dock 在所有窗口上面，不会被挡
        if let d = dock { out.append(Platform(windowID: WorldModel.dockID, y: d.maxY, minX: d.minX, maxX: d.maxX, windowMinX: d.minX)) }
        platforms = out
    }

    /// 窗口 id 的竖直侧边 x 上、ys 这一段有没有被它前面的窗口挡住（windows 按从前到后排）。
    /// 宠物的窗口浮在所有窗口上面，爬着的边被挡住了它还画在上面，看起来就是凭空扒着空气爬
    func edgeCovered(of id: CGWindowID, x: CGFloat, ys: ClosedRange<CGFloat>) -> Bool {
        for win in windows {
            if win.id == id { return false }
            if stageThumbnails.contains(win.id) { continue }
            let f = win.frame
            if f.minX < x - 2, f.maxX > x + 2, f.minY < ys.upperBound, f.maxY > ys.lowerBound { return true }
        }
        return false
    }

    /// 站在这个窗口上时脚底比外框顶边低多少（只有台前调度缩略图不是 0）。
    /// 量过真实轮廓的缩略图顶边是斜的，按 x 在左右两端之间插值；没量过用估计值
    func topInset(of id: CGWindowID, frame: CGRect, x: CGFloat? = nil) -> CGFloat {
        guard stageThumbnails.contains(id) else { return 0 }
        guard let s = StageCalibrator.shared.shape(for: frame.size) else { return frame.height * WorldModel.stageTopInsetRatio }
        guard let x else { return frame.height * (s.leftInset + s.rightInset) / 2 }
        let x0 = frame.minX + frame.width * s.minX, x1 = frame.minX + frame.width * s.maxX
        let t = x1 > x0 ? clamp((x - x0) / (x1 - x0), 0, 1) : 0.5
        return frame.height * (s.leftInset + (s.rightInset - s.leftInset) * t)
    }

    /// 宠物所在的屏幕上有没有全屏应用（有窗口盖满了整块屏幕）
    func isFullscreen(near p: CGPoint) -> Bool {
        guard let screen = screenFrames.first(where: { $0.contains(p) }) ?? screenFrames.first else { return false }
        return windows.contains { $0.frame.minX <= screen.minX + 1 && $0.frame.maxX >= screen.maxX - 1
            && $0.frame.minY <= screen.minY + 1 && $0.frame.maxY >= screen.maxY - 1 }
    }

    /// 某个窗口当前的实时位置（每帧最多查一次）。窗口没了或最小化返回 nil。
    func liveFrame(of id: CGWindowID) -> CGRect? {
        if id == WorldModel.dockID { return dock }
        // 桌面图标不是窗口：用最近读到的位置（不走缓存：被踢开时位置是当场改的）
        if id & 0x8000_0000 != 0 { return DesktopIcons.shared.icon(id: id)?.frame }
        if let f = liveFrameCache[id] { return f }
        if missingCache.contains(id) { return nil }
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let d = list.first,
              (d[kCGWindowIsOnscreen as String] as? Bool) == true,
              let bd = d[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: bd as CFDictionary) else {
            missingCache.insert(id)
            return nil
        }
        let f = toCocoa(r)
        liveFrameCache[id] = f
        if let old = liveLast[id], old != f { lastLiveMove = clock }
        liveLast[id] = f
        if liveLast.count > 64 { liveLast = [id: f] }
        return f
    }

    /// 从 fromY 落到 toY 的过程中，会踩到哪个平台（取最高的）
    func landingPlatform(x: CGFloat, fromY: CGFloat, toY: CGFloat) -> Platform? {
        var best: Platform?
        for p in platforms where x >= p.minX && x <= p.maxX && fromY >= p.y - 0.5 && toY <= p.y {
            if best == nil || p.y > best!.y { best = p }
        }
        return best
    }
}
