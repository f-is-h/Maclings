import AppKit

// 小组件之家：宠物把桌面上的一个系统小组件当成家。门开在小组件下沿（活板门），绳梯卷着挂在门下，
// 要上去时放下来，顺着绳梯爬进门里住一会儿（睡觉、收拾），出来时从门里跳下去（常常打开降落伞）或者顺着绳梯爬下来。
// 每天第一次回家时往家外面添一样装饰，存在 home.json 里（和两只宠物共享，只增不改）。
//
// 画面分两个窗口：
// - 装饰窗口在小组件的那一层之上、普通窗口之下（level = 小组件层 + 1）：普通窗口盖住小组件时也会盖住家，和小组件一致；
// - 绳梯窗口和宠物一样浮在普通窗口上面（宠物爬的时候在最上面，梯子也得在）。
// 只读 WorldModel 给的小组件位置；宠物怎么走、怎么爬由 GoHomeAction 管。

/// home.json：只增不改。读坏了改名留着，不覆盖
struct HomeFile: Codable {
    var schema = 1
    /// 当家的小组件（用尺寸和中心认回来；小组件没有稳定的编号）
    var widgetSize: CGSize?
    var widgetCenter: CGPoint?
    struct Item: Codable, Equatable {
        var kind: HomeDecor
        /// 谁添的（宠物 id）
        var by: String
        /// 哪天添的（yyyy-MM-dd）
        var day: String
    }
    var decor: [Item] = []
}

final class Home {
    static let shared = Home()
    static let enabledKey = "home.enabled"
    /// 菜单栏开关，默认开
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private(set) var file = HomeFile()
    private var url: URL?
    private var readOnly = true

    /// 当家的小组件（AppKit 坐标）；nil：关了、没有小组件、还没挑
    private(set) var frame: CGRect?
    private var lostFor = 0.0
    private var coveredFor = 0.0

    // 画面状态
    private(set) var hatchOpen: CGFloat = 0
    /// 想让门开着（有人进出）
    var hatchWanted: Set<UUID> = []
    private(set) var occupants: Set<UUID> = []
    private(set) var sleepers: Set<UUID> = []
    /// 绳梯：放到哪（底端 y）、谁在用、横档怎么排；shown 是已经放下来的长度
    struct Rope { var bottom: CGFloat; var spacing: CGFloat; var origin: CGFloat }
    private var ropes: [UUID: Rope] = [:]
    private var ropeShown: CGFloat = 0
    private var sparkle: (HomeDecor, Double)?
    private var bellRing: CGFloat = 0
    private var time = 0.0

    private var decorPanel: OverlayPanel?
    private var ladderPanel: OverlayPanel?
    private var redrawIn = 0.0

    // MARK: 存盘

    /// 启动时：读 home.json（root 是长期记忆的目录；记忆只读时这里也只读）
    func attach(root: URL, readOnly: Bool) {
        let u = root.appendingPathComponent("home.json")
        url = u
        self.readOnly = readOnly
        guard let data = FileManager.default.contents(atPath: u.path) else { return }
        do {
            let f = try JSONDecoder().decode(HomeFile.self, from: data)
            if f.schema > 1 { self.readOnly = true }
            file = f
        } catch {
            // 读坏了：改名留着，从空的开始（不覆盖原文件）；只读时连改名也不做，这次就不存了
            guard !readOnly else { self.readOnly = true; return }
            let dest = u.deletingLastPathComponent().appendingPathComponent("home.json.corrupt-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: u, to: dest)
        }
    }

    private func save() {
        guard !readOnly, let url else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(file) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    // MARK: 几何

    /// 系统小组件的窗口四周各有一圈透明边（实测窗口一个挨一个排，看得见的卡片之间却隔着缝；截图量出来约 8 点）。
    /// 认小组件、存盘用窗口外框；门、装饰、遮挡、身子钻进去的裁剪都按看得见的卡片算
    static let cardInset: CGFloat = 8
    static func card(of windowFrame: CGRect) -> CGRect { windowFrame.insetBy(dx: cardInset, dy: cardInset) }

    /// 当家的小组件看得见的卡片
    var card: CGRect? { frame.map(Home.card(of:)) }
    var hatchX: CGFloat? { card.map { $0.midX } }
    /// 门的高度（卡片下沿）：爬到脚底到这里就算进门了
    var doorY: CGFloat? { card?.minY }

    /// 整个家（卡片 + 下面挂装饰的那一条）都没被普通窗口挡住。挡住一点就不回家：
    /// 装饰在普通窗口下面，挡住了只看得见浮在上面的绳梯，很怪
    func visible(_ w: WorldModel) -> Bool {
        guard let f = frame else { return false }
        return Home.houseVisible(of: f, w)
    }

    /// 任意小组件（窗口外框）当家时整个家看不看得见（挑家、搬家时用）
    static func houseVisible(of windowFrame: CGRect, _ w: WorldModel) -> Bool {
        let c = card(of: windowFrame)
        let r = CGRect(x: c.minX, y: c.minY - HomeArt.depth, width: c.width, height: c.height + HomeArt.depth)
        return !w.windows.contains { !w.stageThumbnails.contains($0.id) && $0.frame.intersects(r) }
    }

    /// 调试日志：为什么没回家（每个原因最多 60 秒打一次）
    func noteBlocked(_ why: String) {
        guard Brain.logging, time - (blockedLoggedAt[why] ?? -999) > 60 else { return }
        blockedLoggedAt[why] = time
        print("    小组件之家：没回家，\(why)"); fflush(stdout)
    }
    private var blockedLoggedAt: [String: Double] = [:]

    // MARK: 进出

    func enter(_ id: UUID, sleeping: Bool) {
        occupants.insert(id)
        if sleeping { sleepers.insert(id) } else { sleepers.remove(id) }
    }

    func setSleeping(_ id: UUID, _ on: Bool) {
        if on { sleepers.insert(id) } else { sleepers.remove(id) }
    }

    func leave(_ id: UUID) {
        occupants.remove(id)
        sleepers.remove(id)
        hatchWanted.remove(id)
        ropes[id] = nil
    }

    func isInside(_ id: UUID) -> Bool { occupants.contains(id) }

    /// 有谁正在用绳梯（一次只让一只爬）
    var ropeBusy: Bool { !ropes.isEmpty }

    /// 出门顺着绳梯爬下来：人不在家里了，梯子先留着
    func exitKeepingRope(_ id: UUID) {
        occupants.remove(id)
        sleepers.remove(id)
    }

    /// 放下绳梯（到 bottom），横档按爬的那只的岩点排
    func lowerRope(for id: UUID, bottom: CGFloat, spacing: CGFloat, origin: CGFloat) {
        ropes[id] = Rope(bottom: bottom, spacing: spacing, origin: origin)
    }

    func raiseRope(for id: UUID) { ropes[id] = nil }

    /// 绳梯已经放到底了
    func ropeReady(for id: UUID) -> Bool {
        guard let r = ropes[id], let f = card else { return false }
        return ropeShown >= f.minY - r.bottom - 1
    }

    func ringBell() { bellRing = 1 }

    // MARK: 装饰

    static func dayKey(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// 今天还没添过、也还有没添的
    var canDecorateToday: Bool {
        file.decor.last?.day != Home.dayKey() && file.decor.count < HomeDecor.allCases.count
    }

    /// 添一样：从还没有的里按 weight 挑（性格偏好由调用方给），存盘，添好以后闪一闪
    @discardableResult
    func decorate(by petID: UUID, weight: (HomeDecor) -> Double) -> HomeDecor? {
        let have = Set(file.decor.map(\.kind))
        let left = HomeDecor.allCases.filter { !have.contains($0) }
        guard !left.isEmpty else { return nil }
        // 门牌总是第一件
        let pick: HomeDecor
        if left.contains(.nameplate) {
            pick = .nameplate
        } else {
            let ws = left.map { max(0.05, weight($0)) }
            var r = Double.random(in: 0..<ws.reduce(0, +))
            var chosen = left[0]
            for (d, wgt) in zip(left, ws) { r -= wgt; if r < 0 { chosen = d; break } }
            pick = chosen
        }
        file.decor.append(.init(kind: pick, by: petID.uuidString, day: Home.dayKey()))
        save()
        return pick
    }

    /// 刚添的那件闪一闪（出门的时候给大家看）
    func showOff(_ d: HomeDecor) { sparkle = (d, 0) }

    /// 调试：直接添一件（表演用）
    func debugAddNext() -> HomeDecor? { decorate(by: UUID()) { _ in 1 } }

    // MARK: 每帧

    func tick(dt: Double, world w: WorldModel) {
        time += dt
        guard Home.enabled else {
            frame = nil
            hidePanels()
            return
        }
        resolveWidget(w, dt: dt)
        guard frame != nil else { hidePanels(); return }
        // 家一直被窗口挡着（累计半小时、没人在家），而别的小组件看得见：搬过去（装饰跟着走）
        if visible(w) { coveredFor = 0 } else { coveredFor += dt }
        if coveredFor > 1800 && occupants.isEmpty && ropes.isEmpty && w.widgets.contains(where: { Home.houseVisible(of: $0.frame, w) }) {
            if Brain.logging { print("    小组件之家：家被挡了半小时，搬家"); fflush(stdout) }
            file.widgetSize = nil
            file.widgetCenter = nil
            resolveWidget(w, dt: dt)
            guard frame != nil else { return }
        }
        guard let f = card else { return }
        // 门：有人要进出就开，否则关（开得快、关得慢一点）
        let target: CGFloat = hatchWanted.isEmpty ? 0 : 1
        hatchOpen += (target - hatchOpen) * CGFloat(min(1, dt * (target > hatchOpen ? 7 : 4)))
        // 绳梯：放下来 / 收上去（每秒 900 点，845 点的梯子不到一秒）
        let want = ropes.values.map { f.minY - $0.bottom }.max() ?? 0
        if ropeShown < want { ropeShown = min(want, ropeShown + CGFloat(dt) * 900) }
        if ropeShown > want { ropeShown = max(want, ropeShown - CGFloat(dt) * 700) }
        bellRing = max(0, bellRing - CGFloat(dt) * 0.6)
        if let (d, t) = sparkle { sparkle = t > 3 ? nil : (d, t + dt) }
        syncPanels(f)
    }

    /// 认回当家的小组件：尺寸一样里离存的中心最近的；认不回来超过 10 秒就重新挑一个（搬家，装饰跟着走）
    private func resolveWidget(_ w: WorldModel, dt: Double) {
        let ws = w.widgets
        guard !ws.isEmpty else { frame = nil; return }
        if let size = file.widgetSize, let c = file.widgetCenter {
            let same = ws.filter { abs($0.frame.width - size.width) < 4 && abs($0.frame.height - size.height) < 4 }
            // 离存的中心太远的先不认（窗口列表某一刻不全时会跳到隔壁同尺寸的上）；丢了 10 秒还是它，就认它（真被挪了）
            if let best = same.min(by: { dist($0.frame, c) < dist($1.frame, c) }), dist(best.frame, c) < 40 || lostFor >= 10 {
                frame = best.frame
                lostFor = 0
                if dist(best.frame, c) > 2 {
                    // 小组件被挪了：跟着走
                    file.widgetCenter = CGPoint(x: best.frame.midX, y: best.frame.midY)
                    save()
                }
                return
            }
            lostFor += dt
            if lostFor < 10 || ws.contains(where: { abs($0.frame.width - size.width) < 4 && abs($0.frame.height - size.height) < 4 }) {
                frame = nil; return
            }
        }
        // 第一次（或搬家）：挑门现在看得见的里离屏幕中间最近的；都被挡着就挑靠屏幕边的（中间最常被窗口盖住）
        let vf = w.visibleFrame(near: ws[0].frame.origin)
        let visible = ws.filter { Home.houseVisible(of: $0.frame, w) }
        let pick: WindowInfo
        if let v = visible.min(by: { abs($0.frame.midX - vf.midX) < abs($1.frame.midX - vf.midX) }) {
            pick = v
        } else if let e = ws.min(by: { min($0.frame.minX - vf.minX, vf.maxX - $0.frame.maxX) < min($1.frame.minX - vf.minX, vf.maxX - $1.frame.maxX) }) {
            pick = e
        } else { return }
        coveredFor = 0
        file.widgetSize = pick.frame.size
        file.widgetCenter = CGPoint(x: pick.frame.midX, y: pick.frame.midY)
        frame = pick.frame
        lostFor = 0
        save()
        if Brain.logging { print("    小组件之家：住进 \(Int(pick.frame.width))×\(Int(pick.frame.height)) 的小组件（x \(Int(pick.frame.minX))）"); fflush(stdout) }
    }

    private func dist(_ r: CGRect, _ c: CGPoint) -> CGFloat { hypot(r.midX - c.x, r.midY - c.y) }

    // MARK: 窗口

    /// 现在这一帧的画面状态（画布坐标原点 = origin）
    func scene(origin: CGPoint) -> HomeScene? {
        guard let f = card else { return nil }
        let hour = Calendar.current.component(.hour, from: Date())
        var s = HomeScene(widget: f.offsetBy(dx: -origin.x, dy: -origin.y), hatchX: f.midX - origin.x)
        s.hatchOpen = hatchOpen
        s.rolled = ropeShown < 2
        s.decor = file.decor.map(\.kind)
        s.occupied = !occupants.isEmpty
        s.sleeping = !sleepers.isEmpty
        s.night = hour >= 19 || hour < 6
        s.time = time
        s.sparkle = sparkle
        s.bellRing = bellRing
        return s
    }

    private func syncPanels(_ f: CGRect) {
        // 装饰窗口：卡片下沿往下 depth，左右多留一点给闪光
        let dr = CGRect(x: f.minX - 16, y: f.minY - HomeArt.depth - 14, width: f.width + 32, height: HomeArt.depth + 16).integral
        if decorPanel == nil {
            decorPanel = OverlayPanel(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)) { [weak self] ctx, bounds, origin in
                guard let s = self?.scene(origin: origin) else { return }
                HomeArt.draw(s, in: ctx, bounds: bounds)
            }
        }
        decorPanel?.place(dr)
        // 绳梯窗口：放下来时才有
        if ropeShown >= 2, let r = ropes.values.min(by: { $0.bottom < $1.bottom }) ?? lastRope {
            lastRope = r
            let top = f.minY, bottom = f.minY - ropeShown
            let lr = CGRect(x: f.midX - 16, y: bottom - 4, width: 32, height: top - bottom + 4).integral
            if ladderPanel == nil {
                ladderPanel = OverlayPanel(level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)) { [weak self] ctx, bounds, origin in
                    guard let self, let f = self.card, let r = self.lastRope else { return }
                    HomeArt.ladder(in: ctx, bounds: bounds, x: f.midX - origin.x, top: f.minY - origin.y,
                                   bottom: f.minY - self.ropeShown - origin.y, spacing: r.spacing, origin: r.origin - origin.y)
                }
            }
            ladderPanel?.place(lr)
            ladderPanel?.redraw()
        } else {
            ladderPanel?.orderOut(nil)
        }
        // 装饰在轻轻晃：每秒重画 20 次就够
        redrawIn -= 1.0 / 60
        if redrawIn <= 0 {
            redrawIn = 0.05
            decorPanel?.redraw()
        }
    }
    private var lastRope: Rope?

    private func hidePanels() {
        decorPanel?.orderOut(nil)
        ladderPanel?.orderOut(nil)
    }
}

/// 不接收鼠标、透明、所有桌面都显示的辅助窗口，内容由闭包画（画布坐标原点在窗口左下角，origin 是窗口在屏幕上的位置）
final class OverlayPanel: NSPanel {
    private let paint: (CGContext, CGRect, CGPoint) -> Void

    init(level: NSWindow.Level, paint: @escaping (CGContext, CGRect, CGPoint) -> Void) {
        self.paint = paint
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let v = OverlayView(frame: .zero)
        v.panel = self
        contentView = v
    }

    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func place(_ r: CGRect) {
        if frame != r { setFrame(r, display: false) }
        if !isVisible { orderFrontRegardless() }
    }

    func redraw() { contentView?.needsDisplay = true }

    fileprivate func draw(_ ctx: CGContext, _ bounds: CGRect) { paint(ctx, bounds, frame.origin) }
}

private final class OverlayView: NSView {
    weak var panel: OverlayPanel?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        panel?.draw(ctx, bounds)
    }
}
