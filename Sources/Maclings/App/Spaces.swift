import AppKit

// 多桌面（Spaces）：每个普通桌面有自己的宠物；全屏 App 不算桌面，宠物只会探身子过去看看。
//
// - 认桌面：用系统私有接口（SkyLight 的 SLSCopyManagedDisplaySpaces，dlsym 动态加载）读主屏幕当前空间的
//   编号和类型（0 普通桌面、4 全屏 App），以及这块屏幕上所有空间从左到右的顺序。每个空间还有 uuid
//   （第一个桌面是空串），用来跨重启记住宠物住哪个桌面。
//   接口找不到时退回旧办法：每个第一次见到的空间放一个看不见的标记窗口；全屏靠"有窗口盖满主屏幕"推断。
// - 宠物窗口始终"在所有桌面显示"，住哪里由我们自己记（Pet.spaceID）、自己显示隐藏，不会被困在某个桌面上。
// - 切到一个没有宠物的普通桌面：过一两秒，刚才那个桌面里最好奇的那只从相邻那侧的屏幕边探身子进来，
//   走进来住下，或者缩回去；另一只偶尔也跟过来。
// - 切到全屏 App：偶尔有一只探身子进来看看，一定会缩回去，不住在全屏 App 里。
// - 探身子的时候整只宠物都画出来：这边的半个身子画在这个空间的"舞台"窗口里，留在原来桌面的半个身子
//   画在原来桌面的舞台窗口里（平移一个屏幕宽，屏幕边自然把它切成两半）。舞台窗口只属于各自的空间，
//   切换动画里跟着空间一起滑，所以快速切回去时能看到两半接在一起。中途切走，它就退回原来的桌面。
// - 被你带进全屏 App 的（拎进去、在那里召回 / 领养的）：你离开时跟着你走，不会留在里面。
// - 菜单里可以关掉：关掉就是以前的样子，两只在每个桌面都显示、一直在动。

/// 系统里的一个空间
struct SpaceInfo {
    let id: Int
    let uuid: String
    let isDesktop: Bool
}

/// 读系统的空间列表（私有接口；找不到接口或读不出来时返回 nil）
enum SystemSpaces {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let api: (main: MainConnection, copy: CopyManagedDisplaySpaces)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func sym<T>(_ names: [String], _: T.Type) -> T? {
            for n in names { if let p = dlsym(h, n) { return unsafeBitCast(p, to: T.self) } }
            return nil
        }
        guard let main = sym(["SLSMainConnectionID", "CGSMainConnectionID"], MainConnection.self),
              let copy = sym(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"], CopyManagedDisplaySpaces.self)
        else { return nil }
        return (main, copy)
    }()

    /// 主屏幕（有菜单栏的那块）上的当前空间和全部空间（按系统里从左到右的顺序）
    static func mainDisplay() -> (current: SpaceInfo, all: [SpaceInfo])? {
        guard let api, let list = api.copy(api.main())?.takeRetainedValue() as? [NSDictionary], !list.isEmpty else { return nil }
        let mainUUID = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())
            .map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        // "显示器具有单独的空间"关着时只有一项，标识是 "Main"；开着时每块屏幕一项，标识是屏幕的 UUID
        let display = list.first { d in
            guard let id = d["Display Identifier"] as? String else { return false }
            return id == "Main" || id == mainUUID
        } ?? list[0]
        guard let cur = (display["Current Space"] as? NSDictionary).flatMap(info) else { return nil }
        return (cur, (display["Spaces"] as? [NSDictionary] ?? []).compactMap(info))
    }

    private static func info(_ d: NSDictionary) -> SpaceInfo? {
        guard let id = (d["ManagedSpaceID"] as? Int) ?? (d["id64"] as? Int) else { return nil }
        return SpaceInfo(id: id, uuid: d["uuid"] as? String ?? "", isDesktop: (d["type"] as? Int ?? 0) == 0)
    }
}

final class Spaces {
    static let shared = Spaces()

    /// 全屏 App 里探身子：概率和最短间隔（你常切进去，不能每次都来）
    static let peekChance = 0.5
    static let peekCooldown: Double = 180

    /// 现在在哪个空间（nil：还没认出来，或者功能关着）
    private(set) var current: Int?
    /// 当前空间是不是普通桌面（全屏 App 不是）
    private(set) var currentIsDesktop = true
    /// 上一个空间（串门的从这里来）
    private var previous: Int?
    private var pets: () -> [Pet] = { [] }
    /// 切空间的次数：延迟执行的串门用它判断"中间又切走了没有"
    private var switchSerial = 0

    /// 系统接口读到的：空间编号 → uuid、从左到右的顺序
    private var uuidByID: [Int: String] = [:]
    private var order: [Int] = []
    /// 已知是全屏 App 的空间
    private var fullscreenIDs: Set<Int> = []

    /// 退回旧办法时用：空间编号 → 标记窗口
    private var markers: [Int: NSPanel] = [:]
    private var nextMarkerID = 1_000_000

    /// 每只宠物在每个空间上的舞台窗口（"空间|宠物"）。只能在那个空间上创建，之后一直留在那里
    private var stages: [String: PetPanel] = [:]

    /// 正在探身子 / 串门的：跨在两个空间的接缝上
    private struct Crossing {
        weak var pet: Pet?
        /// 原来住的桌面
        let home: Int?
        /// 正在探进来的空间
        let here: Int
        /// 这边的横坐标 + offset = 原来那个桌面上的横坐标（差一个屏幕宽）
        let offset: CGFloat
        /// 切走后正在原来的桌面上走回来：只画在那个桌面的舞台上（here 就是原来的桌面）
        var returning = false
    }
    private var crossings: [Crossing] = []
    private var lastPeek = -Double.infinity

    private static let homesKey = "spaces.homes"

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "spaces.homeOnly") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "spaces.homeOnly")
            for c in crossings { if let p = c.pet { endVisit(p, stay: true) } }
            identify()
            for p in pets() { p.spaceID = newValue ? current : nil }
            prepareStages()
            applyVisibility()
        }
    }

    /// 主屏幕（空间是按它来认的，探身子也在它的左右边上）
    static var mainFrame: CGRect { NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900) }

    func start(pets: @escaping () -> [Pet]) {
        self.pets = pets
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.spaceChanged()
        }
        identify()
        #if DEBUG
        if DevEnv.has("MACLINGS_SPACES_TEST") { runSelfTest() }
        #endif
        if Brain.logging {
            print("    多桌面：\(SystemSpaces.mainDisplay() != nil ? "用系统空间编号" : "系统接口不可用，用标记窗口")，现在在 \(label(current))")
            fflush(stdout)
        }
    }

    // MARK: 认空间

    private func identify() {
        guard enabled else { current = nil; currentIsDesktop = true; return }
        if let s = SystemSpaces.mainDisplay() {
            current = s.current.id
            currentIsDesktop = s.current.isDesktop
            uuidByID = Dictionary(s.all.map { ($0.id, $0.uuid) }, uniquingKeysWith: { a, _ in a })
            order = s.all.map(\.id)
            fullscreenIDs = Set(s.all.filter { !$0.isDesktop }.map(\.id))
            if !s.current.isDesktop { fullscreenIDs.insert(s.current.id) }
        } else {
            identifyByMarker()
            currentIsDesktop = !coversMainScreen()
            if let c = current {
                if currentIsDesktop { fullscreenIDs.remove(c) } else { fullscreenIDs.insert(c) }
            }
        }
    }

    /// 旧办法：看哪个标记窗口在当前空间上；都不在就是新空间，再放一个
    private func identifyByMarker() {
        if let id = markers.first(where: { $0.value.isOnActiveSpace })?.key {
            current = id
            return
        }
        let id = nextMarkerID
        nextMarkerID += 1
        let m = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        m.isOpaque = false
        m.backgroundColor = .clear
        m.ignoresMouseEvents = true
        m.hasShadow = false
        m.hidesOnDeactivate = false
        // 不在所有桌面显示：标记只属于它出生的那个空间。允许出现在全屏 App 的空间里
        m.collectionBehavior = [.ignoresCycle, .stationary, .fullScreenAuxiliary]
        m.alphaValue = 0.01
        m.isReleasedWhenClosed = false
        m.orderFrontRegardless()
        markers[id] = m
        current = id
    }

    /// 旧办法里判断全屏 App：有别的 App 的普通窗口盖满了整块主屏幕（连菜单栏一起）
    private func coversMainScreen() -> Bool {
        let screen = CGDisplayBounds(CGMainDisplayID()).insetBy(dx: 1, dy: 1)
        let me = Int(getpid())
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return list.contains { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? Int) != me,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary) else { return false }
            return r.contains(screen)
        }
    }

    private func label(_ id: Int?) -> String {
        guard let id else { return "?" }
        return "#\(id)\(fullscreenIDs.contains(id) ? "（全屏）" : "")"
    }

    /// 宠物现在是否在你眼前（该更新、该显示）
    func isActive(_ p: Pet) -> Bool {
        guard enabled, let c = current else { return true }
        return p.spaceID == nil || p.spaceID == c
    }

    /// 正在探身子（这时由舞台窗口画，自己的窗口藏着）
    func isCrossing(_ p: Pet) -> Bool { crossings.contains { $0.pet === p } }

    /// 按每只住在哪里显示或隐藏
    func applyVisibility() {
        for p in pets() where p.isAlive {
            p.panel.collectionBehavior.insert(.canJoinAllSpaces)
            let crossing = isCrossing(p)
            // 正被拎着的：拎着它切空间，就是把它带过去
            if p.support == .dragged && !crossing { p.spaceID = enabled ? current : nil }
            if isActive(p) && !crossing {
                if !p.panel.isVisible { p.panel.orderFrontRegardless() }
            } else if p.panel.isVisible {
                p.panel.orderOut(nil)
            }
        }
        saveHomes()
    }

    // MARK: 宠物的去留

    /// 新领养 / 叫回的宠物：住在当前空间（在全屏 App 里的话，你离开时它跟着你走）。
    /// 启动时恢复的（restoring）：回到上次住的桌面，那个桌面没了就住在当前空间
    func adopt(_ p: Pet, restoring: Bool = false) {
        p.panel.collectionBehavior.insert(.canJoinAllSpaces)
        guard enabled else { p.spaceID = nil; return }
        p.spaceID = current
        if restoring, let u = (UserDefaults.standard.dictionary(forKey: Self.homesKey) as? [String: String])?[p.id.uuidString],
           let id = uuidByID.first(where: { $0.value == u })?.key, !fullscreenIDs.contains(id) {
            p.spaceID = id
        }
        prepareStages()
        applyVisibility()
    }

    /// 启动恢复完：当前空间上没有宠物（都住在别的桌面）就像切过来一样来一只
    func afterRestore() {
        guard enabled, let c = current, !pets().contains(where: { $0.isAlive && $0.spaceID == c }) else { return }
        scheduleVisit(serial: switchSerial)
    }

    /// 把所有宠物叫到当前空间
    func gatherHere() {
        for c in crossings { if let p = c.pet { endVisit(p, stay: true) } }
        identify()
        for p in pets() { p.spaceID = current }
        prepareStages()
        applyVisibility()
    }

    /// 宠物被放生：去掉"它住在哪个桌面"的记录
    func forget(_ id: UUID) {
        guard var d = UserDefaults.standard.dictionary(forKey: Self.homesKey) as? [String: String],
              d.removeValue(forKey: id.uuidString) != nil else { return }
        UserDefaults.standard.set(d, forKey: Self.homesKey)
    }

    /// 记下每只住在哪个桌面（按 uuid，重启后还认得）
    private func saveHomes() {
        guard enabled, !uuidByID.isEmpty else { return }
        let old = UserDefaults.standard.dictionary(forKey: Self.homesKey) as? [String: String] ?? [:]
        var d = old
        for p in pets() where p.isAlive && !isCrossing(p) {
            if let s = p.spaceID, !fullscreenIDs.contains(s), let u = uuidByID[s] { d[p.id.uuidString] = u }
        }
        if d != old { UserDefaults.standard.set(d, forKey: Self.homesKey) }
    }

    private func spaceChanged() {
        guard enabled else { return }
        // 通知来的时候系统状态有时还没更新，稍等一下再看
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            let before = current
            identify()
            guard current != before, let now = current else { return }
            previous = before
            switchSerial += 1
            // 正在探身子的：你离开了那个空间，它就退回原来的桌面
            for c in crossings where c.here != now && !c.returning { pullBack(c) }
            // 被你带进全屏 App 的：跟着你走
            if let b = before, fullscreenIDs.contains(b) {
                for p in pets() where p.spaceID == b && !isCrossing(p) { p.spaceID = now }
            }
            // 住的桌面被删掉了：搬到这里
            if !order.isEmpty {
                for p in pets() where p.spaceID.map({ !order.contains($0) }) ?? false && !isCrossing(p) { p.spaceID = now }
            }
            prepareStages()
            applyVisibility()
            let here = pets().filter { $0.isAlive && $0.spaceID == now }
            if Brain.logging {
                print("    切换桌面：\(label(before)) → \(label(now))，这里住着 \(here.map(\.name))")
                fflush(stdout)
            }
            if here.isEmpty { scheduleVisit(serial: switchSerial) }
        }
    }

    /// 你到了一个没有宠物的空间：过一会儿来一只（普通桌面偶尔再来第二只；全屏 App 只是偶尔有一只探身子看看）
    private func scheduleVisit(serial: Int) {
        let peekOnly = !currentIsDesktop
        // 调试模式下每次都来，方便上手试
        if peekOnly && !DebugMode.enabled {
            guard CACurrentMediaTime() - lastPeek > Self.peekCooldown, Double.random(in: 0...1) < Self.peekChance else { return }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 1.5...3.5)) { [self] in
            guard serial == switchSerial, enabled, let here = current,
                  !pets().contains(where: { $0.spaceID == here }) else { return }
            guard let p = pickVisitor() else { return }
            if peekOnly { lastPeek = CACurrentMediaTime() }
            visit(p, to: here, peekOnly: peekOnly)
            // 第二只偶尔也跟过来（全屏 App 不跟）
            guard !peekOnly, Double.random(in: 0...1) < 0.35 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 4...9)) { [self] in
                guard serial == switchSerial, current == here, let q = pickVisitor() else { return }
                visit(q, to: here, peekOnly: false)
            }
        }
    }

    /// 挑一只来串门：优先刚才那个空间里的，醒着、闲着、最好奇的
    private func pickVisitor() -> Pet? {
        let others = pets().filter { $0.isAlive && !$0.atHome && $0.spaceID != current && !$0.isSleeping && !$0.isCarried
            && $0.session == nil && $0.mount == nil && $0.rider == nil && $0.support != .dragged && !isCrossing($0) }
        let fromPrev = others.filter { $0.spaceID == previous }
        let pool = fromPrev.isEmpty ? others : fromPrev
        return pool.max { $0.personality.curiosity + .random(in: 0...0.4) < $1.personality.curiosity + .random(in: 0...0.4) }
    }

    private func visit(_ p: Pet, to space: Int, peekOnly: Bool) {
        let from = p.spaceID
        // 从哪一侧进来：原来的桌面在左边，就从左边屏幕边探进来（切换动画里两边才接得上）
        let side: CGFloat
        if let f = from, let i = order.firstIndex(of: f), let j = order.firstIndex(of: space) {
            side = i < j ? -1 : 1
        } else {
            side = NSEvent.mouseLocation.x < Self.mainFrame.midX ? -1 : 1
        }
        prepareStages()
        crossings.append(Crossing(pet: p, home: from, here: space, offset: -side * Self.mainFrame.width))
        p.spaceID = space
        applyVisibility()
        if let ctx = p.lastContext {
            p.brain.force(VisitSpaceAction(from: from, side: side, peekOnly: peekOnly), p, ctx)
        } else {
            endVisit(p, stay: false)
        }
    }

    /// 串门结束：stay 为真住在这里，为假回原来的桌面（站在留在那边的半个身子所在的地方）；
    /// nil 是被打断了：普通桌面就住下，全屏 App 回去
    func endVisit(_ p: Pet, stay: Bool?) {
        guard let i = crossings.firstIndex(where: { $0.pet === p }) else { return }
        let c = crossings.remove(at: i)
        hideStages(of: p)
        let stays = (stay ?? true) && !fullscreenIDs.contains(c.here)
        if !stays, let home = c.home {
            let half = p.metrics.bodyWidth / 2, m = Self.mainFrame
            p.place(at: CGPoint(x: clamp(p.pos.x + c.offset, m.minX + half, m.maxX - half), y: p.pos.y))
            p.spaceID = home
            if Brain.logging { print("    \(p.name) 回到 \(label(home))"); fflush(stdout) }
        }
        applyVisibility()
    }

    /// 探身子探到一半你切走了：退回原来的桌面，从屏幕边走回来
    private func pullBack(_ c: Crossing) {
        guard let p = c.pet else { crossings.removeAll { $0.pet == nil }; return }
        crossings.removeAll { $0.pet === p }
        p.brain.cancel(p)
        hideStage(of: p, on: c.here)
        guard let home = c.home else { applyVisibility(); return }
        let x = p.pos.x + c.offset
        p.place(at: CGPoint(x: x, y: p.pos.y))
        p.spaceID = home
        if Brain.logging { print("    \(p.name) 探身子时你切走了：退回 \(label(home))"); fflush(stdout) }
        // 走回来的路上继续画在原来桌面的舞台上：切换动画可能还没播完，自己的窗口在所有桌面显示、不跟着空间滑。
        // 走回来（StepBackInAction 结束）再换回自己的窗口
        // （那个桌面这次还没去过、没有舞台的，只能直接用自己的窗口）
        if stages[stageKey(home, p)] != nil {
            crossings.append(Crossing(pet: p, home: nil, here: home, offset: 0, returning: true))
            syncStages()
        } else {
            applyVisibility()
        }
        // 还有一部分在屏幕外：放宽边界
        let edge: CGFloat = c.offset > 0 ? 1 : -1
        let half = p.metrics.bodyWidth / 2, m = Self.mainFrame
        let b = p.lastContext?.world.visibleFrame(near: CGPoint(x: m.midX, y: m.midY)) ?? m
        let over = edge > 0 ? x - (b.maxX - half) : (b.minX + half) - x
        if let ctx = p.lastContext {
            p.brain.force(StepBackInAction(edge: edge), p, ctx)
            p.edgeSlack = max(0, over) + 1
        } else {
            endVisit(p, stay: true)
        }
    }

    // MARK: 舞台窗口

    private func stageKey(_ space: Int, _ p: Pet) -> String { "\(space)|\(p.id.uuidString)" }

    /// 在当前空间上给每只宠物备好舞台窗口（窗口只能在你所在的空间上创建）
    private func prepareStages() {
        guard enabled, let c = current else { return }
        for p in pets() where p.isAlive && stages[stageKey(c, p)] == nil {
            stages[stageKey(c, p)] = makeStage(for: p)
        }
        // 已经不存在的空间、已经收起来的宠物：关掉它们的舞台
        let alive = Set(pets().filter(\.isAlive).map(\.id.uuidString))
        for (k, s) in stages {
            let parts = k.split(separator: "|")
            guard parts.count == 2 else { continue }
            let goneSpace = !order.isEmpty && Int(parts[0]).map { !order.contains($0) } == true
            if goneSpace || !alive.contains(String(parts[1])) {
                s.orderOut(nil)
                s.close()
                stages[k] = nil
            }
        }
    }

    private func makeStage(for p: Pet) -> PetPanel {
        let f = p.panel.frame
        let s = PetPanel(size: f.size)
        s.setFrame(f, display: false)
        // 不接收鼠标：探身子的时候点不到、拎不起来（拎起来会和"退回原来的桌面"打架）
        s.ignoresMouseEvents = true
        // 不在所有桌面显示：只属于创建时所在的空间，切换动画里跟着那个空间滑动
        s.collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary]
        s.isReleasedWhenClosed = false
        let v = PetView(frame: CGRect(origin: .zero, size: f.size))
        v.autoresizingMask = [.width, .height]
        v.pet = p
        s.contentView = v
        s.alphaValue = 0
        // 一直摆在那个空间上（用透明度显示隐藏）：收起来再摆出来会跑到你当时所在的空间
        s.orderFrontRegardless()
        return s
    }

    private func hideStage(of p: Pet, on space: Int) {
        if let s = stages[stageKey(space, p)], s.alphaValue != 0 { s.alphaValue = 0 }
    }

    private func hideStages(of p: Pet) {
        let suffix = "|\(p.id.uuidString)"
        for (k, s) in stages where k.hasSuffix(suffix) && s.alphaValue != 0 { s.alphaValue = 0 }
    }

    /// 每帧：把探身子的宠物画到两边的舞台上
    func syncStages() {
        guard !crossings.isEmpty else { return }
        crossings.removeAll { $0.pet == nil }
        for c in crossings {
            guard let p = c.pet else { continue }
            let f = p.panel.frame
            if let s = stages[stageKey(c.here, p)] { show(s, at: f) }
            if let h = c.home, let s = stages[stageKey(h, p)] { show(s, at: f.offsetBy(dx: c.offset, dy: 0)) }
        }
    }

    private func show(_ s: PetPanel, at f: CGRect) {
        if s.frame != f { s.setFrame(f, display: false) }
        if s.alphaValue != 1 { s.alphaValue = 1 }
        s.contentView?.needsDisplay = true
    }
}

#if DEBUG
// MARK: 自测（MACLINGS_SPACES_TEST=1，只在 debug 编译里有）
// 不真的切空间：假装宠物原来住在一个看不见的桌面 #-1（在当前空间上给它备一个舞台），
// 先完整走一遍"探身子 → 缩回去"，再走一遍"探身子 → 你切走了 → 退回去走回来"，打印窗口状态。

extension Spaces {
    fileprivate static let fakeHome = -1

    private func dump(_ title: String, _ p: Pet) {
        let mine = stages.filter { $0.key.hasSuffix("|\(p.id.uuidString)") }.sorted { $0.key < $1.key }
        let st = mine.map { k, s in "\(k.split(separator: "|")[0]):α\(Int(s.alphaValue)) x=\(Int(s.frame.minX))" }.joined(separator: " ")
        print("    自测[\(title)] 自己的窗口\(p.panel.isVisible ? "显示" : "藏着") x=\(Int(p.panel.frame.minX)) pos.x=\(Int(p.pos.x)) 住在 \(label(p.spaceID)) 跨接缝 \(isCrossing(p)) 舞台 \(st) 行为 \(p.brain.current?.key ?? "-")")
        fflush(stdout)
    }

    func runSelfTest() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            guard let p = pets().first(where: \.isAlive), let here = current else { print("    自测：没有宠物"); return }
            print("    自测 1：探身子 → 缩回去（屏幕宽 \(Int(Self.mainFrame.width))）")
            p.spaceID = Self.fakeHome
            visit(p, to: here, peekOnly: true)
            stages[stageKey(Self.fakeHome, p)] = makeStage(for: p)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in dump("探身子 1.5 秒", p) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [self] in
                dump("缩回去以后", p)
                print("    自测 2：探身子 → 切走 → 退回去")
                p.spaceID = Self.fakeHome
                visit(p, to: here, peekOnly: true)
                stages[stageKey(Self.fakeHome, p)] = makeStage(for: p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
                    dump("切走前", p)
                    // 假装你切到了它原来的桌面
                    current = Self.fakeHome
                    for c in crossings where c.here != Self.fakeHome && !c.returning { pullBack(c) }
                    applyVisibility()
                    dump("刚退回", p)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in dump("走回来 0.5 秒", p) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [self] in
                        dump("走回来以后", p)
                        current = here
                        p.spaceID = here
                        applyVisibility()
                        dump("还原", p)
                    }
                }
            }
        }
    }
}
#endif

/// 串门：从屏幕左右边缘探出半个身子，东张西望，然后走进来住下，或者缩回去（回原来的桌面）
final class VisitSpaceAction: PetAction {
    let key = "visitSpace"
    private enum Phase { case peek, enter, retreat }
    private var phase = Phase.peek
    private var t = 0.0
    /// 走进来：挥完手开始走了没有
    private var enterWalking = false
    private var side: CGFloat
    private var edgeX: CGFloat = 0
    /// 屏幕边到可走范围边的距离（Dock 在侧边时不是 0）：放宽边界时要加上
    private var gap: CGFloat = 0
    /// 从哪个桌面来；调试表演时是 nil，只是走回屏幕里
    private let from: Int?
    /// 全屏 App：只探身子看看，一定缩回去
    private let peekOnly: Bool

    init(from: Int? = nil, side: CGFloat? = nil, peekOnly: Bool = false) {
        self.from = from
        self.side = side ?? 0
        self.peekOnly = peekOnly
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let w = ctx.world
        let cursor = NSEvent.mouseLocation
        // 真串门在主屏幕的左右边上（要和相邻空间接得上）；调试表演在鼠标所在的屏幕
        let screen = from != nil ? Spaces.mainFrame : (NSScreen.screens.first { $0.frame.contains(cursor) }?.frame ?? Spaces.mainFrame)
        let b = w.visibleFrame(near: CGPoint(x: screen.midX, y: screen.midY))
        if side == 0 { side = cursor.x < screen.midX ? -1 : 1 }
        let half = pet.metrics.bodyWidth * 0.5
        // 一半身子在屏幕外
        edgeX = side < 0 ? screen.minX : screen.maxX
        gap = side < 0 ? b.minX - screen.minX : screen.maxX - b.maxX
        pet.place(at: CGPoint(x: edgeX - side * half * 0.1, y: b.minY + 2))
        pet.edgeSlack = half * 0.9 + gap
        pet.facingOverride = -side
        pet.lookOverride = cursor
        if Brain.logging {
            print(String(format: "%8.1f", pet.age), pet.species.id, "来\(peekOnly ? "探身子" : "串门")（\(side < 0 ? "左" : "右")边）")
            fflush(stdout)
        }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        switch phase {
        case .peek:
            pet.lookOverride = NSEvent.mouseLocation
            if t > 0.6 && t - dt <= 0.6 { pet.playGesture(.intent(.lookAround)) }
            if t > 3.2 && pet.gestureDone {
                t = 0
                // 胆子大、好奇的走进来住下；胆小的看一眼就缩回去。全屏 App 只看看
                if !peekOnly && (from == nil || Double.random(in: 0...1) < 0.55 + 0.4 * pet.personality.curiosity) {
                    phase = .enter
                    if Brain.logging { print("    串门：走进来住下"); fflush(stdout) }
                    // 先冲你挥挥手，挥完再走进来（playGesture 会让它停步，不能边走边挥）
                    pet.playGesture(.intent(.wave))
                } else {
                    phase = .retreat
                    pet.facingOverride = side
                    if Brain.logging { print("    串门：缩回去"); fflush(stdout) }
                    pet.edgeSlack = pet.metrics.bodyWidth * 1.2 + gap
                    pet.walk(to: edgeX + side * pet.metrics.bodyWidth * 0.7, speed: 0.8)
                }
            }
            return true
        case .enter:
            if !enterWalking {
                guard pet.gestureDone || t > 3 else { return true }
                enterWalking = true
                pet.facingOverride = nil
                pet.walk(to: edgeX - side * pet.metrics.bodyWidth * 2.5, speed: 1)
                t = 0
                return true
            }
            return !(pet.walkArrived || t > 5)
        case .retreat:
            return !(pet.walkArrived || t > 4)
        }
    }

    func stop(_ pet: Pet) {
        pet.resetActionState()
        pet.edgeSlack = 0
        // 走进来了就住下；缩回去了就回原来的桌面；还在探头时被打断：普通桌面住下，全屏 App 回去
        let stay: Bool? = phase == .enter ? true : phase == .retreat ? false : nil
        if Brain.logging {
            print("    串门结束：\(phase == .enter ? "走进来" : phase == .retreat ? "缩回去" : "被打断")，x=\(Int(pet.pos.x))，离屏幕边 \(Int(abs(pet.pos.x - edgeX)))")
            fflush(stdout)
        }
        if from == nil {
            // 调试表演：缩回去的再走回屏幕里
            return
        }
        Spaces.shared.endVisit(pet, stay: stay)
    }
}

/// 探身子时你切走了：它退回原来的桌面，从屏幕边走回来
final class StepBackInAction: PetAction {
    let key = "stepBackIn"
    /// 在屏幕的哪条边（-1 左、1 右）
    private let edge: CGFloat
    private var t = 0.0

    init(edge: CGFloat) { self.edge = edge }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let m = Spaces.mainFrame
        let b = ctx.world.visibleFrame(near: CGPoint(x: m.midX, y: m.midY))
        let half = pet.metrics.bodyWidth / 2
        pet.facingOverride = -edge
        pet.walk(to: edge > 0 ? b.maxX - half * 2.4 : b.minX + half * 2.4, speed: 0.9)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        return !(pet.walkArrived || t > 4)
    }

    func stop(_ pet: Pet) {
        pet.resetActionState()
        pet.edgeSlack = 0
        Spaces.shared.endVisit(pet, stay: true)
    }
}
