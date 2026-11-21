import AppKit

// 多桌面（Spaces）：每个桌面有自己的宠物。
//
// - 系统没有公开的"桌面编号"接口。我们在每个第一次见到的桌面上放一个看不见的 1×1 小窗口当标记
//   （不在所有桌面显示，所以它只属于那个桌面），之后哪个标记在当前桌面上，就知道现在是第几个桌面。
// - 宠物窗口始终"在所有桌面显示"，显示还是隐藏由这里决定（orderFront / orderOut），不交给系统，
//   所以宠物不会被困在某个桌面上。每只宠物记住自己住在哪个桌面（Pet.spaceID）。
// - 切到某个桌面：只显示住在那里的宠物，其他的暂停（它们看不见这个桌面的窗口，乱走会掉下去）。
// - 切到一个没有宠物的桌面：过一两秒，刚才那个桌面里最好奇的那只从屏幕边探头，走进来后就住在这里；
//   另一只偶尔也跟过来。胆小的探一眼会缩回去（回到原来的桌面）。
// - 菜单里可以关掉：关掉就是以前的样子，两只在每个桌面都显示、一直在动。

final class Spaces {
    static let shared = Spaces()

    /// 桌面编号 → 标记窗口
    private var markers: [Int: NSPanel] = [:]
    private var nextID = 0
    /// 现在在哪个桌面（nil：还没认出来，或者功能关着）
    private(set) var current: Int?
    /// 上一个桌面（串门的从这里来）
    private var previous: Int?
    private var pets: () -> [Pet] = { [] }
    /// 切桌面的次数：延迟执行的串门用它判断"中间又切走了没有"
    private var switchSerial = 0

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "spaces.homeOnly") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "spaces.homeOnly")
            identify()
            if newValue { for p in pets() { p.spaceID = current } }
            applyVisibility()
        }
    }

    func start(pets: @escaping () -> [Pet]) {
        self.pets = pets
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.spaceChanged()
        }
        identify()
    }

    // MARK: 认桌面

    private func makeMarker() -> NSPanel {
        let m = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        m.isOpaque = false
        m.backgroundColor = .clear
        m.ignoresMouseEvents = true
        m.hasShadow = false
        // 不在所有桌面显示：标记只属于它出生的那个桌面。允许出现在全屏 App 的桌面里
        m.collectionBehavior = [.ignoresCycle, .stationary, .fullScreenAuxiliary]
        m.alphaValue = 0.01
        m.isReleasedWhenClosed = false
        m.orderFrontRegardless()
        return m
    }

    /// 认出当前桌面；第一次见到的桌面放一个新标记
    private func identify() {
        guard enabled else { current = nil; return }
        if let id = markers.first(where: { $0.value.isOnActiveSpace })?.key {
            current = id
            return
        }
        let id = nextID
        nextID += 1
        markers[id] = makeMarker()
        current = id
        if Brain.logging { print("    认出新桌面 #\(id)"); fflush(stdout) }
    }

    /// 宠物现在是否在你眼前（该更新、该显示）
    func isActive(_ p: Pet) -> Bool {
        guard enabled, let c = current else { return true }
        return p.spaceID == nil || p.spaceID == c
    }

    /// 按每只住在哪个桌面显示或隐藏
    func applyVisibility() {
        for p in pets() where p.isAlive {
            p.panel.collectionBehavior.insert(.canJoinAllSpaces)
            // 正被拎着的：拎着它切桌面，就是把它带过去
            if p.support == .dragged { p.spaceID = enabled ? current : nil }
            if isActive(p) {
                if !p.panel.isVisible { p.panel.orderFrontRegardless() }
            } else if p.panel.isVisible {
                p.panel.orderOut(nil)
            }
        }
    }

    // MARK: 宠物的去留

    /// 新领养 / 叫回的宠物：住在当前桌面
    func adopt(_ p: Pet) {
        p.panel.collectionBehavior.insert(.canJoinAllSpaces)
        p.spaceID = enabled ? current : nil
    }

    /// 把所有宠物叫到当前桌面
    func gatherHere() {
        identify()
        for p in pets() { p.spaceID = current }
        applyVisibility()
    }

    private func spaceChanged() {
        guard enabled else { return }
        // 通知来的时候窗口状态有时还没更新，稍等一下再看
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            let before = current
            identify()
            guard current != before else { return }
            previous = before
            switchSerial += 1
            applyVisibility()
            let here = pets().filter { $0.isAlive && $0.spaceID == current }
            if Brain.logging {
                print("    切换桌面：#\(before.map(String.init) ?? "?") → #\(current.map(String.init) ?? "?")，这里住着 \(here.map(\.name))")
                fflush(stdout)
            }
            if here.isEmpty { scheduleVisit(serial: switchSerial) }
        }
    }

    /// 你到了一个没有宠物的桌面：过一会儿来一只，偶尔再来第二只
    private func scheduleVisit(serial: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 1.5...3.5)) { [self] in
            guard serial == switchSerial, enabled, let here = current,
                  !pets().contains(where: { $0.spaceID == here }) else { return }
            guard let p = pickVisitor() else { return }
            visit(p, to: here)
            // 第二只偶尔也跟过来
            guard Double.random(in: 0...1) < 0.35 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 4...9)) { [self] in
                guard serial == switchSerial, current == here, let q = pickVisitor() else { return }
                visit(q, to: here)
            }
        }
    }

    /// 挑一只来串门：优先刚才那个桌面里的，醒着、闲着、最好奇的
    private func pickVisitor() -> Pet? {
        let others = pets().filter { $0.isAlive && $0.spaceID != current && !$0.isSleeping && !$0.isCarried
            && $0.session == nil && $0.mount == nil && $0.rider == nil && $0.support != .dragged }
        let fromPrev = others.filter { $0.spaceID == previous }
        let pool = fromPrev.isEmpty ? others : fromPrev
        return pool.max { $0.personality.curiosity + .random(in: 0...0.4) < $1.personality.curiosity + .random(in: 0...0.4) }
    }

    private func visit(_ p: Pet, to space: Int) {
        let from = p.spaceID
        p.spaceID = space
        applyVisibility()
        if let ctx = p.lastContext { p.brain.force(VisitSpaceAction(from: from), p, ctx) }
    }

    /// 串门的探头后缩回去了：回到原来的桌面
    func sendBack(_ p: Pet, to space: Int?) {
        p.spaceID = space
        applyVisibility()
    }
}

/// 串门：从屏幕左右边缘探出半个身子，东张西望，然后走进来住下，或者缩回去（回原来的桌面）
final class VisitSpaceAction: PetAction {
    let key = "visitSpace"
    private enum Phase { case peek, enter, retreat }
    private var phase = Phase.peek
    private var t = 0.0
    private var side: CGFloat = -1
    private var edgeX: CGFloat = 0
    /// 从哪个桌面来（缩回去时回那里）；调试表演时是 nil，只是走回屏幕里
    private let from: Int?

    init(from: Int? = nil) { self.from = from }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let w = ctx.world
        let cursor = NSEvent.mouseLocation
        let b = w.visibleFrame(near: cursor)
        side = cursor.x < b.midX ? -1 : 1
        let half = pet.metrics.bodyWidth * 0.5
        // 一半身子在屏幕外
        edgeX = side < 0 ? b.minX : b.maxX
        pet.place(at: CGPoint(x: edgeX - side * half * 0.1, y: b.minY + 2))
        pet.edgeSlack = half * 0.9
        pet.facingOverride = -side
        pet.lookOverride = cursor
        if Brain.logging { print(String(format: "%8.1f", pet.age), pet.species.id, "来串门（\(side < 0 ? "左" : "右")边）"); fflush(stdout) }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        switch phase {
        case .peek:
            pet.lookOverride = NSEvent.mouseLocation
            if t > 0.6 && t - dt <= 0.6 { pet.playGesture(.intent(.lookAround)) }
            if t > 3.2 && pet.gestureDone {
                t = 0
                // 胆子大、好奇的走进来住下；胆小的看一眼就缩回去
                if from == nil || Double.random(in: 0...1) < 0.55 + 0.4 * pet.personality.curiosity {
                    phase = .enter
                    pet.facingOverride = nil
                    if Brain.logging { print("    串门：走进来住下"); fflush(stdout) }
                    pet.walk(to: edgeX - side * pet.metrics.bodyWidth * 2.5, speed: 1)
                    pet.playGesture(.intent(.wave))
                } else {
                    phase = .retreat
                    pet.facingOverride = side
                    if Brain.logging { print("    串门：缩回去"); fflush(stdout) }
                    pet.edgeSlack = pet.metrics.bodyWidth * 1.2
                    pet.walk(to: edgeX + side * pet.metrics.bodyWidth * 0.7, speed: 0.8)
                }
            }
            return true
        case .enter:
            return !(pet.walkArrived || t > 5)
        case .retreat:
            if pet.walkArrived || t > 4 {
                if from != nil { Spaces.shared.sendBack(pet, to: from) }
                return false
            }
            return true
        }
    }

    func stop(_ pet: Pet) {
        pet.resetActionState()
        pet.edgeSlack = 0
    }
}
