import AppKit

// 多桌面（Spaces）：宠物"住"在启动时的那个桌面，切到别的桌面时会有一只过来串门，从屏幕边上探头看看，
// 然后要么走进来陪你，要么缩回去。你回到家里那个桌面时，串门的回家。
// 系统没有公开的桌面编号接口，所以用一个看不见的 1×1 小窗口当"家"的记号：它不跟着切桌面，
// 它在当前桌面上，就说明你在家。串门靠临时给宠物窗口打开"在所有桌面显示"。
// 菜单里可以关掉（关掉就是以前的样子：在每个桌面都显示）。

final class Spaces {
    static let shared = Spaces()

    private var marker: NSPanel?
    /// 你现在在不在宠物家里那个桌面
    private(set) var atHome = true
    var onChange: (() -> Void)?

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "spaces.homeOnly") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "spaces.homeOnly"); apply() }
    }

    var pets: () -> [Pet] = { [] }

    func start(pets: @escaping () -> [Pet]) {
        self.pets = pets
        let m = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        m.isOpaque = false
        m.backgroundColor = .clear
        m.ignoresMouseEvents = true
        m.collectionBehavior = [.ignoresCycle, .stationary]
        m.alphaValue = 0.01
        m.orderFrontRegardless()
        marker = m
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.spaceChanged()
        }
        apply()
    }

    /// 按开关设置每只宠物的窗口
    func apply() {
        for p in pets() {
            if enabled && !p.visiting {
                p.panel.collectionBehavior.remove(.canJoinAllSpaces)
            } else {
                p.panel.collectionBehavior.insert(.canJoinAllSpaces)
            }
        }
        atHome = true
        onChange?()
    }

    /// 把"家"搬到你现在这个桌面，所有宠物都过来（召回所有宠物时用）。
    /// 做法：先让记号窗口和宠物窗口临时出现在所有桌面，下一轮再取消，它们就留在当前桌面上
    func moveHomeHere() {
        guard enabled, let marker else { return }
        let all = pets()
        marker.collectionBehavior.insert(.canJoinAllSpaces)
        for p in all {
            p.visiting = false
            p.hiddenAway = false
            p.edgeSlack = 0
            p.panel.collectionBehavior.insert(.canJoinAllSpaces)
            p.panel.orderFrontRegardless()
        }
        marker.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            marker.collectionBehavior.remove(.canJoinAllSpaces)
            for p in all { p.panel.collectionBehavior.remove(.canJoinAllSpaces) }
            atHome = true
            onChange?()
        }
    }

    /// 新领养 / 叫回的宠物：在家里那个桌面上出现
    func adopt(_ p: Pet) {
        guard enabled, marker != nil else { return }
        if atHome {
            p.panel.collectionBehavior.remove(.canJoinAllSpaces)
        } else {
            // 你不在家时领养的：先在这儿陪你，等你回家时一起回去
            p.visiting = true
        }
    }

    private func spaceChanged() {
        guard enabled, let marker else { return }
        // 通知来的时候窗口状态有时还没更新，稍等一下再看
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            atHome = marker.isOnActiveSpace
            if Brain.logging { print("    切换桌面：\(atHome ? "回到家里" : "离开了家")"); fflush(stdout) }
            if atHome { comeHome() } else { maybeVisit() }
            onChange?()
        }
    }

    /// 回家：串门的宠物窗口不再跟着切桌面，缩回去藏着的重新出现
    private func comeHome() {
        for p in pets() where p.visiting {
            p.visiting = false
            if p.panel.isVisible == false { p.panel.orderFrontRegardless() }
            p.panel.collectionBehavior.remove(.canJoinAllSpaces)
            p.edgeSlack = 0
            if p.hiddenAway {
                p.hiddenAway = false
                p.brain.cancel(p)
            }
        }
    }

    /// 你去了别的桌面：过一会儿，挑一只闲着的过来串门（已经有串门的就不再来了）
    private func maybeVisit() {
        let all = pets()
        if let v = all.first(where: { $0.visiting }) {
            // 缩回去藏着的那只，再跟过来探一次头
            if v.hiddenAway { schedule(v) }
            return
        }
        let delay = Double.random(in: 1.5...4)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard !atHome, enabled, !pets().contains(where: { $0.visiting }) else { return }
            let candidates = pets().filter { $0.isAlive && !$0.isSleeping && !$0.isCarried && $0.session == nil && $0.mount == nil && $0.rider == nil }
            // 好奇心强的更愿意来
            guard let p = candidates.max(by: { $0.personality.curiosity + .random(in: 0...0.4) < $1.personality.curiosity + .random(in: 0...0.4) })
            else { return }
            schedule(p)
        }
    }

    private func schedule(_ p: Pet) {
        p.visiting = true
        p.hiddenAway = false
        p.panel.collectionBehavior.insert(.canJoinAllSpaces)
        p.panel.orderFrontRegardless()
        if let ctx = p.lastContext { p.brain.force(VisitSpaceAction(), p, ctx) }
    }
}

/// 串门：从屏幕左右边缘探出半个身子，东张西望，然后走进来陪你，或者缩回去
final class VisitSpaceAction: PetAction {
    let key = "visitSpace"
    private enum Phase { case peek, enter, retreat }
    private var phase = Phase.peek
    private var t = 0.0
    private var side: CGFloat = -1
    private var edgeX: CGFloat = 0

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
                // 胆子大、好奇的走进来；胆小的看一眼就缩回去
                if Double.random(in: 0...1) < 0.35 + 0.5 * pet.personality.curiosity {
                    phase = .enter
                    pet.facingOverride = nil
                    if Brain.logging { print("    串门：走进来"); fflush(stdout) }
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
            // 走进来就当这里是家了（直到你回家那个桌面）
            return !(pet.walkArrived || t > 5)
        case .retreat:
            if pet.walkArrived || t > 4 {
                // 调试表演时你其实就在家：不藏，直接结束（stop 会把它推回屏幕里）
                if Spaces.shared.atHome { return false }
                pet.hiddenAway = true
                pet.panel.orderOut(nil)
                return false
            }
            return true
        }
    }

    func stop(_ pet: Pet) {
        pet.resetActionState()
        // 藏起来的那只保持在屏幕外，回家时再出现
        if !pet.hiddenAway { pet.edgeSlack = 0 }
    }
}
