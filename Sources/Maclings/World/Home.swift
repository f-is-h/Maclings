import AppKit

// 小组件之家：每只宠物把桌面上的一个系统小组件当成自己的家（一只一个，不合住）。门开在小组件下沿（活板门），
// 绳梯卷着挂在门下，要上去时放下来，顺着绳梯爬进门里住一会儿（睡觉、收拾），出来时从门里跳下去
// （常常打开降落伞）或者顺着绳梯爬下来。每天第一次回家时往自己家外面添一样装饰，存在 home.json 里（只增不改）。
//
// 每个家的画面分两个窗口：
// - 装饰窗口在小组件的那一层之上、普通窗口之下（level = 小组件层 + 1）：普通窗口盖住小组件时也会盖住家，和小组件一致；
// - 绳梯窗口和宠物一样浮在普通窗口上面（宠物爬的时候在最上面，梯子也得在）。
// 只读 WorldModel 给的小组件位置；宠物怎么走、怎么爬由 GoHomeAction 管。

/// home.json（schema 2）：每只宠物一条记录，按宠物 id 存。只增不改；读坏了改名留着，不覆盖。
/// schema 1 是两只合住一个家时的格式（顶层的 widgetSize / widgetCenter / decor），第一次读到时先另存一份备份，再迁移给一只宠物。
/// 新文件顶层仍写 schema 和空的 decor：旧版本读得懂，看到 schema 2 就只读，不会把文件当坏的改名
struct HomeFile: Codable {
    var schema = 2
    // schema 1 的字段（只读旧文件时有值；新文件里 decor 是空数组，另两个不写）
    var widgetSize: CGSize?
    var widgetCenter: CGPoint?
    var decor: [Item]?
    /// 宠物 id（uuidString）→ 它的家
    var homes: [String: Record]?

    struct Item: Codable, Equatable {
        var kind: HomeDecor
        /// 谁添的（宠物 id）
        var by: String
        /// 哪天添的（yyyy-MM-dd）
        var day: String
    }
    struct Record: Codable {
        /// 当家的小组件（窗口外框；用尺寸和中心认回来，小组件没有稳定的编号）
        var widgetSize: CGSize?
        var widgetCenter: CGPoint?
        var decor: [Item] = []
    }
}

/// 所有宠物的家：存盘、给每只认回 / 挑一个小组件（不和别的宠物抢），每帧驱动各家的画面
final class Homes {
    static let shared = Homes()
    static let enabledKey = "home.enabled"
    /// 菜单栏开关，默认开
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private var url: URL?
    private var readOnly = true
    /// 文件里所有宠物的记录（包括这次没出现的宠物，存盘时原样留着）
    private var records: [String: HomeFile.Record] = [:]
    /// schema 1 的那个合住的家：等知道有哪几只宠物以后归给其中一只
    private var legacy: HomeFile.Record?
    private var homes: [UUID: Home] = [:]
    /// 没有长期记忆的宠物（id 每次启动都变）：有家但不存盘
    private var transient: Set<UUID> = []
    private var noWidgetLogged: Set<UUID> = []

    func home(for id: UUID) -> Home? { homes[id] }

    /// 宠物被放生：它的家拆掉，存盘的记录也去掉（不然内存里的家会在下次存盘时又写回去）
    func forget(_ id: UUID) {
        homes.removeValue(forKey: id)?.clear()
        transient.remove(id)
        guard records.removeValue(forKey: id.uuidString) != nil else { return }
        save()
    }

    /// 所有家一共挂了几样（菜单标题用）
    var totalDecor: Int { homes.values.reduce(0) { $0 + $1.record.decor.count } }

    // MARK: 存盘

    /// 启动时：读 home.json（root 是长期记忆的目录；记忆只读时这里也只读）
    func attach(root: URL, readOnly: Bool) {
        let u = root.appendingPathComponent("home.json")
        url = u
        self.readOnly = readOnly
        guard let data = FileManager.default.contents(atPath: u.path) else { return }
        do {
            let f = try JSONDecoder().decode(HomeFile.self, from: data)
            if f.schema > 2 { self.readOnly = true }
            records = f.homes ?? [:]
            if f.schema <= 1 && (f.widgetSize != nil || !(f.decor ?? []).isEmpty) {
                legacy = HomeFile.Record(widgetSize: f.widgetSize, widgetCenter: f.widgetCenter, decor: f.decor ?? [])
                // 迁移前先原样另存一份（复制，不动原文件；之后存盘才换成新格式）
                if !self.readOnly {
                    let dest = u.deletingLastPathComponent().appendingPathComponent("home.json.v1-\(Int(Date().timeIntervalSince1970))")
                    if (try? FileManager.default.copyItem(at: u, to: dest)) == nil { self.readOnly = true }
                }
            }
        } catch {
            // 读坏了：改名留着，从空的开始（不覆盖原文件）；只读时连改名也不做，这次就不存了
            guard !readOnly else { self.readOnly = true; return }
            let dest = u.deletingLastPathComponent().appendingPathComponent("home.json.corrupt-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: u, to: dest)
        }
    }

    fileprivate func save() {
        guard !readOnly, let url else { return }
        for (id, h) in homes where !transient.contains(id) { records[id.uuidString] = h.record }
        var f = HomeFile()
        f.decor = []
        f.homes = records
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(f) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    // MARK: 每帧

    /// residents：现在在的宠物（顺序决定先给谁挑小组件）；persistent = 有长期记忆（id 跨启动不变，才存盘）
    func tick(dt: Double, world w: WorldModel, residents: [(id: UUID, name: String, persistent: Bool, style: HomeStyle)]) {
        guard Homes.enabled else {
            homes.values.forEach { $0.clear() }
            return
        }
        // 新来的宠物：建它的家（有存过的记录就接着用；schema 1 的合住的家归给添装饰最多的那只）
        var changed = false
        for r in residents where homes[r.id] == nil {
            if !r.persistent { transient.insert(r.id) }
            let h = Home(id: r.id, name: r.name, style: r.style, record: records[r.id.uuidString] ?? HomeFile.Record(), owner: self)
            homes[r.id] = h
        }
        if let old = legacy {
            legacy = nil
            let ids = residents.filter(\.persistent).map(\.id)
            func count(_ id: UUID) -> Int { old.decor.filter { $0.by == id.uuidString }.count }
            // 门牌是谁挂的就归谁；都对不上（调试添的、换了宠物）就归添得最多的，再不行归第一只
            let byNameplate = old.decor.first.flatMap { first in ids.first { $0.uuidString == first.by } }
            if let owner = byNameplate ?? ids.max(by: { count($0) < count($1) }) ?? ids.first,
               let h = homes[owner], h.record.widgetSize == nil, h.record.decor.isEmpty {
                h.record = old
                changed = true
                if Brain.logging { print("    小组件之家：旧的合住的家归给 \(h.name)（\(old.decor.count) 样装饰）"); fflush(stdout) }
            }
        }
        let present = Set(residents.map(\.id))
        for (id, h) in homes where !present.contains(id) { h.clear() }
        changed = resolve(w, dt: dt, residents.compactMap { homes[$0.id] }) || changed
        if changed { save() }
        for r in residents { homes[r.id]?.tick(dt: dt, world: w) }
    }

    /// 给每个家认回 / 挑小组件，一个小组件只住一只：
    /// 1. 存过的：同尺寸里离存的中心 40 点内最近的、还没被别家占的；
    /// 2. 认不回来超过 10 秒：同尺寸里最近的空着的（被挪了），没有同尺寸的就重新挑（搬家，装饰跟着走）；
    /// 3. 没家的：挑整个家看得见、离屏幕中间最近的空小组件；都被挡着就挑靠屏幕边的（中间最常被窗口盖住）。
    /// 小组件不够分时，后面的宠物这次没有家（不出回家的候选）
    private func resolve(_ w: WorldModel, dt: Double, _ hs: [Home]) -> Bool {
        let ws = w.widgets
        var taken: Set<CGWindowID> = []
        var changed = false
        var pending: [Home] = []
        func sameSize(_ a: CGSize, _ b: CGSize) -> Bool { abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4 }
        func dist(_ r: CGRect, _ c: CGPoint) -> CGFloat { hypot(r.midX - c.x, r.midY - c.y) }
        // 1
        for h in hs {
            guard let size = h.record.widgetSize, let c = h.record.widgetCenter else { pending.append(h); continue }
            let near = ws.filter { !taken.contains($0.id) && sameSize($0.frame.size, size) && dist($0.frame, c) < 40 }
            if let best = near.min(by: { dist($0.frame, c) < dist($1.frame, c) }) {
                taken.insert(best.id)
                changed = h.settle(on: best.frame) || changed
            } else {
                pending.append(h)
            }
        }
        // 2、3
        for h in pending {
            if let size = h.record.widgetSize, let c = h.record.widgetCenter {
                h.lostFor += dt
                h.frame = nil
                guard h.lostFor >= 10 else { continue }
                let same = ws.filter { !taken.contains($0.id) && sameSize($0.frame.size, size) }
                if let best = same.min(by: { dist($0.frame, c) < dist($1.frame, c) }) {
                    taken.insert(best.id)
                    changed = h.settle(on: best.frame) || changed
                    continue
                }
                // 同尺寸的还在、只是都被别家占了：再等等（多半是窗口列表这一刻不全）
                if ws.contains(where: { sameSize($0.frame.size, size) }) { continue }
            }
            let free = ws.filter { !taken.contains($0.id) }
            guard !free.isEmpty else {
                h.frame = nil
                if Brain.logging && !noWidgetLogged.contains(h.id) {
                    noWidgetLogged.insert(h.id)
                    print("    小组件之家：没有空着的小组件给 \(h.name)（每只要住不同的小组件）"); fflush(stdout)
                }
                continue
            }
            let vf = w.visibleFrame(near: free[0].frame.origin)
            let visible = free.filter { Home.houseVisible(of: $0.frame, w) }
            let pick = visible.min(by: { abs($0.frame.midX - vf.midX) < abs($1.frame.midX - vf.midX) })
                ?? free.min(by: { min($0.frame.minX - vf.minX, vf.maxX - $0.frame.maxX) < min($1.frame.minX - vf.minX, vf.maxX - $1.frame.maxX) })!
            taken.insert(pick.id)
            h.coveredFor = 0
            h.record.widgetSize = pick.frame.size
            _ = h.settle(on: pick.frame)
            changed = true
            noWidgetLogged.remove(h.id)
            if Brain.logging { print("    小组件之家：\(h.name) 住进 \(Int(pick.frame.width))×\(Int(pick.frame.height)) 的小组件（x \(Int(pick.frame.minX))）"); fflush(stdout) }
        }
        return changed
    }
}

/// 一只宠物的家：当家的小组件、门和绳梯的状态、装饰窗口
final class Home {
    let id: UUID
    let name: String
    /// 主人家的样子（物种定义里的）
    let style: HomeStyle
    var record: HomeFile.Record
    private unowned let owner: Homes

    /// 当家的小组件（窗口外框，AppKit 坐标）；nil：关了、没有小组件、还没认出来
    fileprivate(set) var frame: CGRect?
    fileprivate var lostFor = 0.0
    fileprivate var coveredFor = 0.0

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

    fileprivate init(id: UUID, name: String, style: HomeStyle, record: HomeFile.Record, owner: Homes) {
        self.id = id
        self.name = name
        self.style = style
        self.record = record
        self.owner = owner
    }

    /// 认定住在这个小组件（窗口外框）上；挪了位置就记下来。返回要不要存盘
    fileprivate func settle(on f: CGRect) -> Bool {
        frame = f
        lostFor = 0
        guard let c = record.widgetCenter, hypot(f.midX - c.x, f.midY - c.y) <= 2 else {
            record.widgetCenter = CGPoint(x: f.midX, y: f.midY)
            return true
        }
        return false
    }

    /// 关掉、宠物不在了：不画
    fileprivate func clear() {
        frame = nil
        hidePanels()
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
        print("    小组件之家：\(name) 没回家，\(why)"); fflush(stdout)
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

    /// 绳梯正在用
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
        record.decor.last?.day != Home.dayKey() && record.decor.count < HomeDecor.allCases.count
    }

    /// 添一样：从还没有的里按 weight 挑（性格偏好由调用方给），存盘
    @discardableResult
    func decorate(by petID: UUID, weight: (HomeDecor) -> Double) -> HomeDecor? {
        let have = Set(record.decor.map(\.kind))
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
        record.decor.append(.init(kind: pick, by: petID.uuidString, day: Home.dayKey()))
        owner.save()
        return pick
    }

    /// 刚添的那件闪一闪（出门的时候给大家看）
    func showOff(_ d: HomeDecor) { sparkle = (d, 0) }

    #if DEBUG
    /// 调试：直接添一件（表演用）
    func debugAddNext() -> HomeDecor? { decorate(by: id) { _ in 1 } }
    #endif

    // MARK: 每帧

    fileprivate func tick(dt: Double, world w: WorldModel) {
        time += dt
        guard frame != nil else { hidePanels(); return }
        // 家一直被窗口挡着（累计半小时、没人在家），而有空着的小组件看得见：搬过去（装饰跟着走），下一帧重新挑
        if visible(w) { coveredFor = 0 } else { coveredFor += dt }
        if coveredFor > 1800 && occupants.isEmpty && ropes.isEmpty && w.widgets.contains(where: { Home.houseVisible(of: $0.frame, w) }) {
            if Brain.logging { print("    小组件之家：\(name) 的家被挡了半小时，搬家"); fflush(stdout) }
            record.widgetSize = nil
            record.widgetCenter = nil
            coveredFor = 0
            clear()
            return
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

    // MARK: 窗口

    /// 现在这一帧的画面状态（画布坐标原点 = origin）
    func scene(origin: CGPoint) -> HomeScene? {
        guard let f = card else { return nil }
        let hour = Calendar.current.component(.hour, from: Date())
        var s = HomeScene(widget: f.offsetBy(dx: -origin.x, dy: -origin.y), hatchX: f.midX - origin.x)
        s.style = style
        s.hatchOpen = hatchOpen
        s.rolled = ropeShown < 2
        s.decor = record.decor.map(\.kind)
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
        // 装饰在轻轻晃：每秒重画 10 次就够；都睡着时每秒 4 次（灯笼、串灯慢慢闪还看得出来）
        redrawIn -= 1.0 / 60
        if redrawIn <= 0 && !Pacing.unseen {
            redrawIn = Pacing.calm ? 0.25 : 0.1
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
        // 和像素画的离屏小画布同一个颜色空间、8 位存：不然每次重画都要把整张图逐像素转一遍颜色
        colorSpace = .sRGB
        let v = OverlayView(frame: .zero)
        v.panel = self
        contentView = v
        v.wantsLayer = true
        v.layer?.contentsFormat = .RGBA8Uint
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
