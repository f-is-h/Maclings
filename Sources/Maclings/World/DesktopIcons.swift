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

    /// 一脚踢飞：按 path（相对起点的累计位移，Finder 坐标、y 向下）每隔 interval 秒挪一下，在后台线程跑，
    /// 不拖住主线程的动画（Finder 脚本一次几十毫秒，在主线程上连跑几次宠物就定住了，踢的那一下就没了力道）。
    /// 每一步都在主线程改掉记住的位置（站在上面的宠物跟着走）。done(成功) 在主线程回调；成功的记账，delay 秒后推回去
    func kick(_ name: String, path: [CGPoint], interval: Double, restoreAfter delay: Double,
              ignoreMischief: Bool = false, done: @escaping (Bool) -> Void) {
        let dry = Self.kickDryRun
        guard dry || ((ignoreMischief || Mischief.allows(3)) && canMove) else { done(false); return }
        queue.async { [weak self] in
            guard let self else { return }
            let from = dry ? CGPoint.zero : self.position(of: name)
            guard let from else { DispatchQueue.main.async { done(false) }; return }
            var last = CGPoint.zero
            for (i, off) in path.enumerated() {
                if i > 0 { Thread.sleep(forTimeInterval: interval) }
                if !dry, !self.setPosition(of: name, CGPoint(x: from.x + off.x, y: from.y + off.y)) {
                    if i == 0 { DispatchQueue.main.async { done(false) }; return }
                    break
                }
                let d = CGPoint(x: off.x - last.x, y: off.y - last.y)
                last = off
                DispatchQueue.main.async { self.moveCached(name, dx: d.x, finderDY: d.y) }
            }
            if dry {
                DispatchQueue.main.async {
                    if Brain.logging { print("    （空跑）把「\(name)」踢飞 \(Int(last.x)) 点"); fflush(stdout) }
                    done(true)
                }
                return
            }
            // 记实际落到哪（开着"对齐网格"会吸附），推回时按实际位置认
            let to = self.position(of: name) ?? CGPoint(x: from.x + last.x, y: from.y + last.y)
            DispatchQueue.main.async {
                guard abs(to.x - from.x) > 1 || abs(to.y - from.y) > 1 else { done(false); return }
                self.ledger.append(Entry(name: name, from: from, to: to))
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.restore(name) }
                done(true)
            }
        }
    }

    /// 刚挪过的图标：先按挪的距离改掉记住的位置（下一次读要等几秒，站在上面的宠物不能因为旧位置掉下去），再尽快重读
    private func moveCached(_ name: String, dx: CGFloat, finderDY: CGFloat = 0) {
        icons = icons.map { $0.name == name ? Icon(id: $0.id, name: $0.name, frame: $0.frame.offsetBy(dx: dx, dy: -finderDY)) : $0 }
        movedAt = Date()
        lastRead = .distantPast
        if Self.kickDryRun { holdUntil = Date().addingTimeInterval(8) }
    }

    /// 调试（debug 编译）：MACLINGS_KICK_DRYRUN=1 只打日志、不真的挪图标；release 恒为 false
    private static let kickDryRun: Bool = {
        #if DEBUG
        return DevEnv["MACLINGS_KICK_DRYRUN"] == "1"
        #else
        return false
        #endif
    }()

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
        /// 对旁边那个图标做什么（riding 时不看）
        var verb: Verb = .kick
        /// 自己脚下那个图标（冲过去滑时在上面助跑）
        var mine: CGRect = .zero
    }
    /// 对旁边那个图标的几种使坏法，每次随机挑一种。
    /// 宠物站在图标顶上，旁边那个和脚一样高，脚踢只扫过它的顶边，所以另外两种都是跳到它上面去整：
    /// - kick：在自己这边的边上踢一脚，图标沿小弧飞开；
    /// - slam：跳过去一屁股砸在它上面，图标被砸得往下一沉、再滑开，自己坐在上面跟着走；
    /// - surf：退到自己图标的另一头助跑，跳上去，图标载着它滑出去很远，像踩滑板
    enum Verb: String, CaseIterable { case kick, slam, surf }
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
            // 滑出去的路上不能压着别的图标；压着的话只踢（踢得近）
            let lane = other.frame.union(other.frame.offsetBy(dx: d * KickIconAction.surfSlide, dy: 0))
            let clear = !DesktopIcons.shared.icons.contains { $0.id != other.id && $0.id != id && $0.frame.insetBy(dx: -8, dy: -8).intersects(lane) }
            let verb: Verb = clear ? Verb.allCases.randomElement()! : .kick
            // 踢：站到这个图标靠那边的边上；砸：站在中间；滑：退到另一头助跑
            let x: CGFloat
            switch verb {
            case .kick: x = d > 0 ? me.frame.maxX - half * 0.6 : me.frame.minX + half * 0.6
            case .slam: x = me.frame.midX
            case .surf: x = d > 0 ? me.frame.minX + half * 0.6 : me.frame.maxX - half * 0.6
            }
            return Plan(target: other, dir: d, standX: x, riding: false, verb: verb, mine: me.frame)
        }
        // 往屏幕里面滑（离哪边屏幕边近就往另一边）；滑过去的地方不能压着别的图标
        let b = w.visibleFrame(near: CGPoint(x: me.frame.midX, y: me.frame.midY))
        let d: CGFloat = me.frame.midX > b.midX ? -1 : 1
        let dest = me.frame.union(me.frame.offsetBy(dx: d * KickIconAction.slide, dy: 0))
        guard !DesktopIcons.shared.icons.contains(where: { $0.id != id && $0.frame.insetBy(dx: -8, dy: -8).intersects(dest) }) else { return nil }
        return Plan(target: me, dir: d, standX: me.frame.midX, riding: true)
    }

    /// 一共推多远；踩着滑出去的远一些
    static let slide: CGFloat = 60
    static let surfSlide: CGFloat = 100

    /// 图标飞出去的轨迹（相对起点的累计位移，Finder 坐标 y 向下）：先快后慢地滑出去；
    /// 踢的那种再往上蹦一下落回原来那一排，踩着滑的贴着地
    static func flight(dir: CGFloat, distance: CGFloat, hop: CGFloat, steps: Int = 8) -> [CGPoint] {
        (1...steps).map { i in
            let u = CGFloat(i) / CGFloat(steps)
            let x = dir * distance * (1 - (1 - u) * (1 - u))   // 越来越慢，像在桌面上擦着停下
            let y = -hop * 4 * u * (1 - u)                      // 一个小弧，最后一步回到 0
            return CGPoint(x: x.rounded(), y: y.rounded())
        }
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.systemCooldown(key, 1200...2400)
        pet.walk(to: plan.standX, speed: 0.6)
        let how = plan.riding ? "跺脚把脚下的图标滑开" : ["kick": "把旁边的图标踢开", "slam": "跳过去一屁股砸旁边的图标", "surf": "助跑跳上旁边的图标滑出去"][plan.verb.rawValue]!
        if Brain.logging { print("    \(pet.name) 要\(how)：「\(target.name)」"); fflush(stdout) }
    }

    private var stomps = 0
    /// 0 还没发出去、1 在飞、2 飞完了、-1 没踢动
    private var flying = 0

    /// 踢中那一下：脚尖那里扬起一小团尘土往前喷，身子一震，"咚"一声，图标开始飞
    private func launch(_ pet: Pet, hop: CGFloat, distance: CGFloat, feetDust: Bool = false) {
        let tipX = dir * pet.metrics.bodyWidth * 0.55
        if feetDust { pet.spawnDust(count: 10) }
        for _ in 0..<(feetDust ? 0 : 6) {
            pet.particles.append(Particle(kind: .dust, pos: CGPoint(x: tipX, y: .random(in: 2...8)),
                                          vel: CGVector(dx: dir * .random(in: 60...160), dy: .random(in: 10...70)),
                                          life: 0.45, size: .random(in: 4...7)))
        }
        pet.squash.value = 0.88
        pet.sound(.poke, intensity: 0.9)
        flying = 1
        let path = KickIconAction.flight(dir: dir, distance: distance, hop: hop)
        if Brain.logging { print("    踢中「\(target.name)」，飞 \(Int(distance)) 点"); fflush(stdout) }
        DesktopIcons.shared.kick(target.name, path: path, interval: 0.04, restoreAfter: .random(in: 6...10),
                                 ignoreMischief: ignoreMischief) { [weak self] ok in
            self?.flying = ok ? 2 : -1
            if Brain.logging && !ok { print("    「\(self?.target.name ?? "")」没踢动"); fflush(stdout) }
        }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        // 跺脚时会小跳离地：跺脚那一段允许在空中，别的时候离地（被拖走、掉下去）就算了
        guard pet.isGrounded || (phase == 1 && plan.riding && t < 3) || phase == 5 else { return false }
        switch phase {
        case 0:
            if abs(pet.pos.x - plan.standX) < 4 || t > 6 {
                pet.stopWalking()
                pet.facingOverride = dir
                phase = 1; t = 0
            }
        case 1:
            if plan.riding {
                // 跺两下脚：会踏步的踏步，不会的原地小跳两下（落地时"咚"一声），第二下落地时脚下的图标滑出去
                if stomps == 0 {
                    stomps = 1
                    if pet.playGesture(.special("march")) { stomps = 2 } else { pet.hop(vy: 150, vx: 0) }
                    t = 0
                } else if stomps == 1 && pet.isGrounded && t > 0.45 {
                    pet.sound(.poke, intensity: 0.5)
                    pet.hop(vy: 170, vx: 0)
                    stomps = 2; t = 0
                } else if stomps == 2 && pet.isGrounded && t > 0.5 {
                    // 图标比身子还窄、走不到正中：先站正，跟着滑才不会滑出图标
                    if let f = DesktopIcons.shared.icon(id: target.id)?.frame { pet.pos.x = f.midX }
                    launch(pet, hop: 0, distance: KickIconAction.slide)
                    phase = 2; t = 0
                }
            } else if plan.verb == .kick {
                // 蓄力：往后缩一下，再踢出去
                pet.crouchTarget = 0.75
                if t > 0.35 {
                    pet.crouchTarget = 1
                    if !pet.playGesture(.special("kick")) { pet.playGesture(.intent(.punch)) }
                    phase = 2; t = 0
                }
            } else if plan.verb == .slam {
                // 蹲下蓄力，高高跳到旁边那个图标的正上方
                pet.crouchTarget = 0.7
                if t > 0.4 {
                    pet.crouchTarget = 1
                    pet.jump(to: CGPoint(x: target.frame.midX, y: target.frame.maxY))
                    phase = 5; t = 0
                }
            } else {
                // 助跑：快步冲到自己图标的边上，起跳落到旁边那个上面
                let edge = dir > 0 ? plan.mine.maxX - pet.metrics.bodyWidth * 0.3 : plan.mine.minX + pet.metrics.bodyWidth * 0.3
                if t < 0.05 { pet.walk(to: edge, speed: 2) }
                if abs(pet.pos.x - edge) < 6 || pet.walkArrived && t > 0.3 {
                    pet.stopWalking()
                    pet.jump(to: CGPoint(x: target.frame.midX, y: target.frame.maxY))
                    phase = 5; t = 0
                }
                if t > 3 { return false }
            }
        case 5:
            // 在空中：落到目标图标上那一刻才动手
            if case .window(let id) = pet.support, id == target.id, pet.isGrounded {
                pet.pos.x = target.frame.midX
                if plan.verb == .slam {
                    // 一屁股坐下去：压扁、两边扬尘、"咚"，图标往下一沉再滑开
                    pet.squash.value = 0.62
                    pet.stanceOverride = .sit
                    launch(pet, hop: -9, distance: KickIconAction.slide, feetDust: true)
                } else {
                    // 落上去就滑：前冲的劲带着图标一路滑出去
                    pet.squash.value = 0.85
                    launch(pet, hop: 0, distance: KickIconAction.surfSlide, feetDust: true)
                    pet.playGesture(.intent(.excited))
                }
                phase = 2; t = 0
            } else if pet.isGrounded && t > 0.3 {
                return false   // 没落准（掉到别处了），算了
            }
            if t > 3 { return false }
        case 2:
            // 脚伸出去碰到图标的那一刻才飞（踢一脚的动作前一小段是抬腿）
            if flying == 0 && t > 0.16 && plan.verb == .kick && !plan.riding { launch(pet, hop: 14, distance: KickIconAction.slide + 10) }
            if flying == -1 { return false }
            if flying == 2 { phase = 3; t = 0 }
            if t > 4 { return false }   // Finder 一直没回话
        default:
            // 看着它飞远，然后窃笑
            if t > 0.3 && t - dt <= 0.3 { pet.playGesture(.intent(.laugh)) }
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
