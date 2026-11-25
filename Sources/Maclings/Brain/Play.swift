import CoreGraphics
import Foundation

// 从 0.2.0 挪过来的：捉迷藏、对主人的信任（躲着鼠标 / 黏着鼠标）。

// MARK: - 捉迷藏

/// 一只捂着眼睛数数，另一只躲到窗口后面（身体被窗口挡住）；找到了一起欢呼，找不到就认输。
/// 只在两只都站在地面（Dock 上方）时玩：地面在所有窗口后面，躲到窗口后面才说得通。
final class HideSeekSession: PairSession {
    private enum Phase { case hide, seek, found(until: Double), done }
    private var phase: Phase = .hide
    /// 躲在哪个窗口后面；nil 表示躲到屏幕边外面
    private let window: CGWindowID?
    private var spotX: CGFloat
    private var seekLegs = 0
    /// 躲在屏幕边外面的：已经开始走回来了
    private var walkedBack = false
    private var giveUpAt = Double.random(in: 18...28)

    /// 找个地方躲：优先躲到盖住地面的窗口后面，没有就躲到屏幕边外面（只露一点点）
    static func hidingSpot(for hider: Pet, _ w: WorldModel) -> (CGWindowID?, CGFloat)? {
        guard hider.support == .floor else { return nil }
        if let s = windowSpot(for: hider, w) { return (s.0, s.1) }
        let b = w.visibleFrame(near: hider.pos)
        let toLeft = hider.pos.x - b.minX < b.maxX - hider.pos.x
        let half = hider.metrics.bodyWidth / 2
        return (nil, toLeft ? b.minX + half - hider.metrics.bodyWidth * 0.8 : b.maxX - half + hider.metrics.bodyWidth * 0.8)
    }

    private static func windowSpot(for hider: Pet, _ w: WorldModel) -> (CGWindowID, CGFloat)? {
        guard hider.support == .floor else { return nil }
        let r = hider.walkableRange(w)
        let floorY = hider.pos.y
        let options = w.windows.compactMap { win -> (CGWindowID, CGFloat)? in
            let f = win.frame
            guard f.width > 160, f.minY < floorY + hider.metrics.height * 0.6, f.maxY > floorY + hider.metrics.height + 20,
                  !w.stageThumbnails.contains(win.id) else { return nil }
            let lo = max(f.minX + hider.metrics.bodyWidth, r.lowerBound), hi = min(f.maxX - hider.metrics.bodyWidth, r.upperBound)
            guard lo < hi, abs((lo + hi) / 2 - hider.pos.x) < 900 else { return nil }
            return (win.id, .random(in: lo...hi))
        }
        return options.randomElement()
    }

    init(hider: Pet, seeker: Pet, window: CGWindowID?, spotX: CGFloat) {
        self.window = window
        self.spotX = spotX
        super.init(hider, seeker)
    }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let hider = a, let seeker = b else { end(); return }
        switch phase {
        case .hide:
            // 找的那只背过身捂眼睛数数
            seeker.facingOverride = hider.pos.x >= seeker.pos.x ? -1 : 1
            if seeker.gesture == nil || seeker.gestureDone { seeker.playGesture(.intent(.coverEars)) }
            if window == nil { hider.edgeSlack = hider.metrics.bodyWidth * 0.8 }
            hider.walk(to: spotX, speed: 1.6)
            if hider.walkArrived || age > 8 {
                hider.hideBehind = window
                hider.lookOverride = seeker.headPoint
                phase = .seek
                seeker.stopGesture()
                seeker.facingOverride = nil
                seeker.playGesture(.intent(.lookAround))
                seeker.sound(.confused, intensity: 0.4)
            }
        case .seek:
            if seeker.walkArrived && (seeker.gesture == nil || seeker.gestureDone) {
                seekLegs += 1
                let r = seeker.walkableRange(ctx.world)
                // 越找越靠近
                let guess = seekLegs > 2 ? hider.pos.x + .random(in: -120...120) : .random(in: r.lowerBound...r.upperBound)
                // 这一段要么原地张望，要么走过去（张望会让它停步，不能边走边张望）
                let look = Bool.random()
                if look {
                    seeker.playGesture(.intent(.lookAround))
                } else {
                    seeker.walk(to: clamp(guess, r.lowerBound, r.upperBound), speed: 1.1)
                }
                if Brain.logging {
                    print("    找第 \(seekLegs) 段：\(look ? "原地张望" : "走向 \(Int(guess))")，身上的动作 \(seeker.gesture.map { "\($0)" } ?? "无")")
                    fflush(stdout)
                }
            }
            if abs(seeker.pos.x - hider.pos.x) < 45 {
                // 找到了！
                reveal(hider, seeker, found: true)
                phase = .found(until: age + 2.5)
            } else if age > giveUpAt {
                // 找不到，认输：躲的那只自己跳出来
                reveal(hider, seeker, found: false)
                phase = .found(until: age + 2.5)
            }
        case .found(let until):
            // 躲在屏幕边外面的：笑完 / 欢呼完再走回来（边做动作边走会被取消），走回来才结束（结束时收回 edgeSlack）
            if window == nil && !walkedBack && (hider.gestureDone || age > until) {
                walkedBack = true
                let b = ctx.world.visibleFrame(near: hider.pos)
                hider.walk(to: clamp(hider.pos.x, b.minX + hider.metrics.bodyWidth, b.maxX - hider.metrics.bodyWidth), speed: 1.2)
            }
            let back = window != nil || (walkedBack && hider.walkArrived)
            if age > until && back || age > until + 5 {
                Social.updateRelationship(ctx, hider, seeker) { $0.affinity += 0.04 }
                phase = .done
                end()
            }
        case .done:
            break
        }
    }

    private func reveal(_ hider: Pet, _ seeker: Pet, found: Bool) {
        hider.hideBehind = nil
        seeker.stopWalking()
        Social.face(hider, seeker)
        Social.face(seeker, hider)
        if found {
            seeker.playGesture(.intent(.excited))
            seeker.sound(.found)
            hider.playGesture(.intent(.laugh))
        } else {
            hider.hop(vy: 300, vx: 0)
            hider.playGesture(.intent(.cheer))
            hider.sound(.laugh)
            seeker.playGesture(.intent(.sad))
        }
        hider.remember(.playedHideAndSeek(with: seeker.id, wasHider: true, found: found))
        seeker.remember(.playedHideAndSeek(with: hider.id, wasHider: false, found: found))
    }

    override func end() {
        a?.hideBehind = nil
        a?.edgeSlack = 0
        super.end()
    }
}

// MARK: - 对主人的信任

/// 信任低：鼠标冲过来就往旁边躲
final class AvoidCursorAction: PetAction {
    let key = "avoidCursor"
    private var t = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let c = ctx.world.cursor
        let r = pet.walkableRange(ctx.world)
        let away: CGFloat = c.x > pet.pos.x ? -1 : 1
        pet.walk(to: clamp(pet.pos.x + away * 160, r.lowerBound, r.upperBound), speed: 1.8)
        pet.expressionOverride = .surprised
        pet.spawnSweat()
        pet.sound(.scared, intensity: 0.4)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        // 跑开后回头警惕地看着鼠标
        pet.lookOverride = ctx.world.cursor
        if pet.walkArrived { pet.expressionOverride = .focused }
        return t < 3
    }
}

/// 信任高：鼠标停在附近时凑过去，仰头看着，冒小爱心
final class NuzzleCursorAction: PetAction {
    let key = "nuzzleCursor"
    private var t = 0.0
    private var hearts = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.walk(to: ctx.world.cursor.x, speed: 1.0)
        pet.expressionOverride = .happy
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        let c = ctx.world.cursor
        pet.lookOverride = c
        if abs(c.x - pet.pos.x) > 30 && t < 4 { pet.walk(to: c.x, speed: 1.0) }
        hearts -= dt
        if pet.walkArrived && hearts <= 0 {
            hearts = 1.2
            pet.spawnHearts(1)
        }
        return t < 5 && c.distance(to: pet.headPoint) < 260
    }
}
