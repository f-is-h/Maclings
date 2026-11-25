import AppKit
import ApplicationServices

/// 推窗口（活泼等级 ≥ 2，需要辅助功能权限）：站在地上、紧挨着一个窗口的侧边时，用力推一下，
/// 窗口往外挪 2 点；窃笑几秒后再推回原位。你在这期间自己挪过窗口，就不推回去（不跟你抢）。
enum WindowNudger {
    /// 按 pid 和位置找到窗口的辅助功能元素（frame 是 AppKit 坐标）
    static func axWindow(pid: pid_t, frame: CGRect) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let want = CGRect(x: frame.minX, y: primaryH - frame.maxY, width: frame.width, height: frame.height)
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &v)
        for w in (v as? [AXUIElement]) ?? [] {
            guard let p = position(w), let s = size(w) else { continue }
            if abs(p.x - want.minX) < 2 && abs(p.y - want.minY) < 2 && abs(s.width - want.width) < 2 && abs(s.height - want.height) < 2 {
                return w
            }
        }
        return nil
    }

    /// 窗口左上角（辅助功能坐标：原点在主屏左上角，y 向下）
    static func position(_ e: AXUIElement) -> CGPoint? {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &v)
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        AXValueGetValue(v as! AXValue, .cgPoint, &p)
        return p
    }

    static func size(_ e: AXUIElement) -> CGSize? {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &v)
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        AXValueGetValue(v as! AXValue, .cgSize, &s)
        return s
    }

    @discardableResult
    static func setPosition(_ e: AXUIElement, _ p: CGPoint) -> Bool {
        var q = p
        guard let v = AXValueCreate(.cgPoint, &q) else { return false }
        return AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, v) == .success
    }
}

final class NudgeWindowAction: PetAction {
    let key = "nudgeWindow"
    let boredomRelief = 0.15
    private let window: WindowInfo
    /// 宠物在窗口的哪一边（-1 左边、1 右边）；窗口往另一边挪
    private let side: CGFloat
    private let standX: CGFloat
    private var t = 0.0
    private var phase = 0
    private var ax: AXUIElement?
    private var original: CGPoint?
    private var nudged: CGPoint?
    private let gloat = Double.random(in: 2.5...4.5)

    init(window: WindowInfo, side: CGFloat, standX: CGFloat) {
        self.window = window
        self.side = side
        self.standX = standX
    }

    /// 挑一个能推的窗口：地上、窗口侧边离得不远、窗口挡在身子高度上、外面还有地方挪
    static func target(for pet: Pet, _ w: WorldModel) -> (WindowInfo, CGFloat, CGFloat)? {
        guard pet.support == .floor, !w.isFullscreen(near: pet.pos) else { return nil }
        let half = pet.metrics.bodyWidth * 0.5, mid = pet.pos.y + pet.metrics.height * 0.5
        let screen = w.visibleFrame(near: pet.pos)
        var best: (WindowInfo, CGFloat, CGFloat)?
        var bestD = CGFloat.greatestFiniteMagnitude
        for win in w.windows where !w.stageThumbnails.contains(win.id) && win.frame.width >= 300 {
            let f = win.frame
            guard f.minY < mid, f.maxY > mid + 20 else { continue }
            for side: CGFloat in [-1, 1] {
                let x = side < 0 ? f.minX - half - 1 : f.maxX + half + 1
                guard x - half > screen.minX + 4, x + half < screen.maxX - 4 else { continue }
                // 站的地方不能被别的窗口压着（站在另一个窗口里面推不合理）
                let d = abs(x - pet.pos.x)
                if d < 260 && d < bestD { bestD = d; best = (win, side, x) }
            }
        }
        return best
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.systemCooldown(key, 1200...2400)
        pet.walk(to: standX)
        if Brain.logging { print("    \(pet.name) 去推 \(window.owner) 的窗口（在它\(side < 0 ? "左" : "右")边）"); fflush(stdout) }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard pet.isGrounded else { return false }
        t += dt
        switch phase {
        case 0:  // 走过去
            if abs(pet.pos.x - standX) < 4 {
                pet.stopWalking()
                pet.facingOverride = -side
                // 窗口还在原地才推（走过去的路上你可能已经挪了它）
                guard let f = ctx.world.liveFrame(of: window.id), abs(f.minX - window.frame.minX) < 2,
                      let e = WindowNudger.axWindow(pid: window.pid, frame: f), let p = WindowNudger.position(e) else { return false }
                ax = e; original = p
                phase = 1; t = 0
            }
            return t < 10
        case 1:  // 蓄力、出拳
            pet.crouchTarget = 0.85
            if t > 0.35 {
                pet.crouchTarget = 1
                pet.playGesture(.intent(.punch))
                phase = 2; t = 0
            }
        case 2:  // 拳头打到时窗口挪 2 点
            if t > 0.2, let e = ax, let o = original {
                let q = CGPoint(x: o.x - side * 2, y: o.y)
                if WindowNudger.setPosition(e, q) { nudged = q }
                pet.sound(.poke, intensity: 0.5)
                if Brain.logging { print("    \(pet.name) 把窗口推了 2 点：\(nudged != nil ? "成功" : "没推动")"); fflush(stdout) }
                phase = 3; t = 0
            }
        case 3:  // 窃笑
            if t > 0.3 && t - dt <= 0.3 { pet.playGesture(.intent(.laugh)) }
            if t > gloat {
                pet.playGesture(.intent(.punch))
                phase = 4; t = 0
            }
        default:  // 再推回去
            if t > 0.2 {
                restore()
                return false
            }
        }
        return true
    }

    /// 推回原位。你挪过的（不在推完的位置上）就不动
    private func restore() {
        guard let e = ax, let o = original, let n = nudged else { return }
        nudged = nil
        if let cur = WindowNudger.position(e), abs(cur.x - n.x) < 1, abs(cur.y - n.y) < 1 {
            WindowNudger.setPosition(e, o)
        }
    }

    func stop(_ pet: Pet) {
        restore()
        pet.resetActionState()
    }
}

extension Behaviors {
    static func nudgeWindowCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard Mischief.allows(2), !ctx.quiet, pet.systemReady("nudgeWindow"), pet.age > 60,
              pet.props.held == nil, AXIsProcessTrusted(),
              let (win, side, x) = NudgeWindowAction.target(for: pet, ctx.world) else { return [] }
        let score = (0.04 + pet.needs.boredom * 0.25) * pet.personality.playfulness
        return [Candidate(key: "nudgeWindow", score: score) { NudgeWindowAction(window: win, side: side, standX: x) }]
    }
}
