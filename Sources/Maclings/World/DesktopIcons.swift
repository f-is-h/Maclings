import AppKit
import ApplicationServices

/// 桌面图标（0.5.0）。
/// - 读位置：辅助功能，从 Finder 的辅助功能树里找桌面上的图标（`AXImage`），拿名字和位置。图标顶上可以站（`WorldModel`）。
/// - 挪图标：Finder 自动化（Apple 事件，`set desktop position`）。只在活泼等级「大闹」、并且已经授权时才挪：
///   平时用 `AEDeterminePermissionToAutomateTarget` 只查不问，不会弹授权框；你在菜单里选「大闹」时才申请一次。
/// - 复原：每次挪动记账（存在 UserDefaults），过几秒推回去；App 退出时、下次启动时也把没推回去的推回去。
///   图标已经不在推开的位置上（你自己挪过）就不动它。
final class DesktopIcons {
    static let shared = DesktopIcons()

    struct Icon {
        let id: CGWindowID      // 合成的编号，平台和 `.window(id)` 用（高位置 1，不会和真窗口撞）
        let name: String        // Finder 里显示的名字
        let frame: CGRect       // AppKit 坐标，只有图标图片那一块
    }

    private(set) var icons: [Icon] = []
    private var lastRead = Date.distantPast
    /// 最近一次当场挪图标的时间：比它早开始的读取结果作废（读的是挪之前的位置）
    private var movedAt = Date.distantPast
    /// 空跑时图标没真的动：这之前不重读，免得读回原位
    private var holdUntil = Date.distantPast

    // MARK: 读

    private let queue = DispatchQueue(label: "maclings.desktop-icons")
    private var reading = false

    /// 最多每 3 秒读一次，在后台读（问 Finder 要辅助功能树是跨进程的，Finder 卡住时不能拖住动画）
    func refreshIfNeeded() {
        guard !reading, Date().timeIntervalSince(lastRead) > 3, Date() > holdUntil else { return }
        lastRead = Date()
        let startedAt = Date()
        guard AXIsProcessTrusted(),
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            icons = []; return
        }
        let pid = finder.processIdentifier
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        reading = true
        queue.async { [weak self] in
            let out = Self.readIcons(pid: pid, primaryH: primaryH)
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                guard startedAt > self.movedAt else { self.lastRead = .distantPast; return }
                self.icons = out
            }
        }
    }

    /// 桌面是 Finder 应用下面的 AXScrollArea（普通 Finder 窗口是 AXWindow、菜单栏是 AXMenuBar，都不进去），
    /// 图标是它里面（可能再隔一层分组）的 AXImage
    private static func readIcons(pid: pid_t, primaryH: CGFloat) -> [Icon] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var out: [Icon] = []
        func collect(_ e: AXUIElement, depth: Int) {
            for c in children(e) {
                if str(c, kAXRoleAttribute) == "AXImage" {
                    guard let name = str(c, kAXTitleAttribute), !name.isEmpty, let r = frame(c) else { continue }
                    let cocoa = CGRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height)
                    out.append(Icon(id: 0x8000_0000 | CGWindowID(truncatingIfNeeded: abs(name.hashValue) & 0x7fff_ffff), name: name, frame: cocoa))
                } else if depth < 2 {
                    collect(c, depth: depth + 1)
                }
            }
        }
        for area in children(app) where str(area, kAXRoleAttribute) == "AXScrollArea" {
            collect(area, depth: 0)
        }
        return out
    }

    func icon(id: CGWindowID) -> Icon? { icons.first { $0.id == id } }

    // MARK: 挪

    /// 已经允许操控 Finder 了吗（只查不问，不弹框）
    var canMove: Bool { permission(ask: false) == noErr }

    /// 申请 Finder 自动化权限（会弹系统授权框）。只在用户自己选「大闹」时调
    func requestPermission() {
        DispatchQueue.global().async { _ = self.permission(ask: true) }
    }

    private func permission(ask: Bool) -> OSStatus {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first != nil else { return -600 }
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
    }

    /// 某个图标现在的桌面位置（Finder 的坐标：原点在主屏左上角）
    func position(of name: String) -> CGPoint? {
        let r = run("tell application \"Finder\" to get desktop position of (first item of desktop whose displayed name is \(quote(name)))")
        guard let r, r.numberOfItems == 2 else { return nil }
        return CGPoint(x: CGFloat(r.atIndex(1)?.int32Value ?? 0), y: CGFloat(r.atIndex(2)?.int32Value ?? 0))
    }

    @discardableResult
    func setPosition(of name: String, _ p: CGPoint) -> Bool {
        run("tell application \"Finder\" to set desktop position of (first item of desktop whose displayed name is \(quote(name))) to {\(Int(p.x)), \(Int(p.y))}") != nil
    }

    /// 横着推一段（点，正数往右）。成功就记账，delay 秒后推回去
    func shove(_ name: String, dx: CGFloat, restoreAfter delay: Double, ignoreMischief: Bool = false) -> Bool {
        // 调试：MACLINGS_KICK_DRYRUN=1 只打日志、不真的挪（自测踢图标的流程时不动真实桌面）
        if DebugMode.enabled, ProcessInfo.processInfo.environment["MACLINGS_KICK_DRYRUN"] == "1" {
            if Brain.logging { print("    （空跑）要把「\(name)」横着挪 \(Int(dx)) 点"); fflush(stdout) }
            moveCached(name, dx: dx)
            return true
        }
        guard ignoreMischief || Mischief.allows(3), canMove, let from = position(of: name) else { return false }
        guard setPosition(of: name, CGPoint(x: from.x + dx, y: from.y)) else { return false }
        // 记实际落到哪（Finder 开着"对齐网格"时会吸附，和算出来的不一样，推回时要按实际位置认）
        let to = position(of: name) ?? CGPoint(x: from.x + dx, y: from.y)
        guard abs(to.x - from.x) > 1 || abs(to.y - from.y) > 1 else { return false }
        ledger.append(Entry(name: name, from: from, to: to))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.restore(name) }
        moveCached(name, dx: to.x - from.x)
        return true
    }

    /// 接着上一次 shove 再推一段（分几下推，看得出在滑）；账本里的终点跟着改，推回时回到最初的位置
    @discardableResult
    func shoveMore(_ name: String, dx: CGFloat) -> Bool {
        if DebugMode.enabled, ProcessInfo.processInfo.environment["MACLINGS_KICK_DRYRUN"] == "1" {
            if Brain.logging { print("    （空跑）再挪 \(Int(dx)) 点"); fflush(stdout) }
            moveCached(name, dx: dx)
            return true
        }
        guard canMove, let i = ledger.lastIndex(where: { $0.name == name }), let cur = position(of: name),
              setPosition(of: name, CGPoint(x: cur.x + dx, y: cur.y)) else { return false }
        let to = position(of: name) ?? CGPoint(x: cur.x + dx, y: cur.y)
        var l = ledger
        l[i] = Entry(name: name, from: l[i].from, to: to)
        ledger = l
        moveCached(name, dx: to.x - cur.x)
        return true
    }

    /// 刚挪过的图标：先按挪的距离改掉记住的位置（下一次读要等几秒，站在上面的宠物不能因为旧位置掉下去），再尽快重读
    private func moveCached(_ name: String, dx: CGFloat) {
        icons = icons.map { $0.name == name ? Icon(id: $0.id, name: $0.name, frame: $0.frame.offsetBy(dx: dx, dy: 0)) : $0 }
        movedAt = Date()
        lastRead = .distantPast
        if DebugMode.enabled, ProcessInfo.processInfo.environment["MACLINGS_KICK_DRYRUN"] == "1" { holdUntil = Date().addingTimeInterval(8) }
    }

    /// 把推开的图标推回去（还在推开的位置上才推）
    func restore(_ name: String? = nil) {
        // 没有要推回去的、或者权限被收回了（发 Apple 事件会弹授权框）：先不动，账留着下次再推
        guard !ledger.isEmpty, canMove else { return }
        for e in ledger where name == nil || e.name == name {
            if let cur = position(of: e.name), abs(cur.x - e.to.x) < 2, abs(cur.y - e.to.y) < 2,
               setPosition(of: e.name, e.from) {
                // 当场改掉记住的位置：还站在上面的宠物跟着平台被带回去，不会因为旧位置掉下来
                moveCached(e.name, dx: e.from.x - cur.x)
            }
        }
        ledger.removeAll { name == nil || $0.name == name }
        lastRead = .distantPast
    }

    /// 启动时：上次没推回去的推回去（只在仍然有权限时，不弹框）
    func restoreLeftovers() {
        guard !ledger.isEmpty else { return }
        guard canMove else { return }
        restore()
    }

    // MARK: 账本

    private struct Entry: Codable { let name: String; let from: CGPoint; let to: CGPoint }
    private let ledgerKey = "desktopIcons.ledger"
    private var ledger: [Entry] {
        get { (UserDefaults.standard.data(forKey: ledgerKey)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: ledgerKey) }
    }

    // MARK: 工具

    private func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func run(_ src: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        let r = NSAppleScript(source: src)?.executeAndReturnError(&err)
        if let err, Brain.logging { print("    Finder 脚本出错：\(err[NSAppleScript.errorMessage] ?? err)"); fflush(stdout) }
        return err == nil ? r : nil
    }

    static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v)
        return (v as? [AXUIElement]) ?? []
    }

    static func str(_ e: AXUIElement, _ a: String) -> String? {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, a as CFString, &v)
        return v as? String
    }

    static func frame(_ e: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p)
        AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &s)
        guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }
}

/// 站在一个桌面图标上使坏（活泼等级「大闹」+ Finder 自动化权限），窃笑；几秒后图标被推回原位（账本负责，行为被打断也会推回去）：
/// - 同一排旁边不远处还有图标：把旁边那个踢开一段；
/// - 旁边没有（图标竖着排成一列很常见）：在脚下的图标上跺脚，把它连同自己往屏幕里面滑一段（`riding`）
final class KickIconAction: PetAction {
    let key = "kickIcon"
    let boredomRelief = 0.15
    struct Plan {
        let target: DesktopIcons.Icon
        let dir: CGFloat
        let standX: CGFloat
        /// 踢的是脚下那个（自己跟着滑）
        let riding: Bool
    }
    private let plan: Plan
    /// 表演：不看活泼等级
    var ignoreMischief = false
    private var t = 0.0
    private var phase = 0
    private var target: DesktopIcons.Icon { plan.target }
    private var dir: CGFloat { plan.dir }

    init(_ plan: Plan) { self.plan = plan }

    static func target(for pet: Pet, _ w: WorldModel) -> Plan? {
        guard case .window(let id) = pet.support, id & 0x8000_0000 != 0,
              let me = DesktopIcons.shared.icon(id: id) else { return nil }
        let half = pet.metrics.bodyWidth * 0.5
        for other in DesktopIcons.shared.icons where other.id != id && abs(other.frame.midY - me.frame.midY) < 12 {
            let gap = other.frame.midX > me.frame.midX ? other.frame.minX - me.frame.maxX : me.frame.minX - other.frame.maxX
            guard gap > 0, gap < 90 else { continue }
            let d: CGFloat = other.frame.midX > me.frame.midX ? 1 : -1
            // 站到这个图标靠那边的边上
            let x = d > 0 ? me.frame.maxX - half * 0.6 : me.frame.minX + half * 0.6
            return Plan(target: other, dir: d, standX: x, riding: false)
        }
        // 往屏幕里面滑（离哪边屏幕边近就往另一边）；滑过去的地方不能压着别的图标
        let b = w.visibleFrame(near: CGPoint(x: me.frame.midX, y: me.frame.midY))
        let d: CGFloat = me.frame.midX > b.midX ? -1 : 1
        let dest = me.frame.union(me.frame.offsetBy(dx: d * KickIconAction.slide, dy: 0))
        guard !DesktopIcons.shared.icons.contains(where: { $0.id != id && $0.frame.insetBy(dx: -8, dy: -8).intersects(dest) }) else { return nil }
        return Plan(target: me, dir: d, standX: me.frame.midX, riding: true)
    }

    /// 一共推多远、分几下推
    static let slide: CGFloat = 60
    static let steps = 3

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.systemCooldown(key, 1200...2400)
        pet.walk(to: plan.standX, speed: 0.6)
        if Brain.logging { print("    \(pet.name) 要\(plan.riding ? "跺脚把脚下" : "把旁边")的图标「\(target.name)」\(plan.riding ? "滑开" : "踢开")"); fflush(stdout) }
    }

    private var stomps = 0
    private var pushed = 0
    private var failed = false

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        // 跺脚时会小跳离地：跺脚那一段允许在空中，别的时候离地（被拖走、掉下去）就算了
        guard pet.isGrounded || (phase == 1 && plan.riding && t < 3) else { return false }
        switch phase {
        case 0:
            if abs(pet.pos.x - plan.standX) < 4 || t > 6 {
                pet.stopWalking()
                pet.facingOverride = dir
                if !plan.riding {
                    // 会踢的踢一脚，不会的出拳
                    if !pet.playGesture(.special("kick")) { pet.playGesture(.intent(.punch)) }
                }
                phase = 1; t = 0
            }
        case 1:
            if plan.riding {
                // 跺两下脚：会踏步的踏步，不会的原地小跳两下（落地时"咚"一声）
                if stomps == 0 {
                    stomps = 1
                    if pet.playGesture(.special("march")) { stomps = 2 } else { pet.hop(vy: 150, vx: 0) }
                    t = 0
                } else if stomps == 1 && pet.isGrounded && t > 0.45 {
                    pet.sound(.poke, intensity: 0.5)
                    pet.hop(vy: 170, vx: 0)
                    stomps = 2; t = 0
                } else if stomps == 2 && pet.isGrounded && t > 0.5 {
                    pet.sound(.poke, intensity: 0.6)
                    phase = 2; t = 0
                }
            } else if t > 0.3 {
                phase = 2; t = 0
            }
        case 2:
            // 分几下推开：图标一下一下地滑，站在上面的跟着滑
            let step = dir * KickIconAction.slide / CGFloat(KickIconAction.steps)
            guard pushed < KickIconAction.steps else { phase = 3; t = 0; return true }
            guard pushed == 0 || t > 0.14 else { return true }
            // 图标比身子还窄、走不到正中：推之前先站正，跟着滑才不会滑出图标
            if pushed == 0 && plan.riding, let f = DesktopIcons.shared.icon(id: target.id)?.frame { pet.pos.x = f.midX }
            let ok = pushed == 0
                ? DesktopIcons.shared.shove(target.name, dx: step, restoreAfter: .random(in: 6...10), ignoreMischief: ignoreMischief)
                : DesktopIcons.shared.shoveMore(target.name, dx: step)
            if Brain.logging { print("    踢图标「\(target.name)」第 \(pushed + 1) 下：\(ok ? "挪了" : "没挪动")"); fflush(stdout) }
            guard ok else {
                failed = pushed == 0
                phase = 3; t = 0
                return true
            }
            pet.sound(.poke, intensity: 0.5)
            // 站在上面的不用手动挪：脚下的平台动了，物理会带着它一起走
            pushed += 1
            t = 0
        default:
            if failed { return false }
            if t > 0.4 && t - dt <= 0.4 { pet.playGesture(.intent(.laugh)) }
            return t < 3
        }
        return true
    }
}

extension Behaviors {
    static func kickIconCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard Mischief.allows(3), !ctx.quiet, pet.systemReady("kickIcon"), pet.props.held == nil,
              let plan = KickIconAction.target(for: pet, ctx.world), DesktopIcons.shared.canMove else { return [] }
        let score = (0.1 + pet.needs.boredom * 0.3) * pet.personality.playfulness
        return [Candidate(key: "kickIcon", score: score) { KickIconAction(plan) }]
    }
}
