import CoreGraphics
import Foundation

// 0.3.0：屏幕就是地形。爬墙、倒挂荡、坐在窗口边晃腿、趴在边上往里看、边缘站不稳、全屏时躲到角落。

/// 走到屏幕边缘 → 爬上去 → 可能转到菜单栏下面倒挂着荡一段 → 爬下来或者松手（够高时有机会开降落伞）
final class ClimbAction: PetAction {
    let key = "climb"
    let boredomRelief = 0.12
    private enum Phase { case toEdge, up(target: CGFloat), hang(until: Double), down, done }
    private var phase: Phase = .toEdge
    private var side: CGFloat = 1
    private var t = 0.0
    private var walkingToEdge = false

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let b = ctx.world.visibleFrame(near: pet.pos)
        side = (pet.pos.x - b.minX) < (b.maxX - pet.pos.x) ? -1 : 1
        _ = b
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if t > 150 { return false }
        let w = ctx.world
        let b = w.visibleFrame(near: pet.pos)
        // 没力气了：松手
        if pet.isClimbing && pet.stamina < 0.12 {
            pet.letGo()
            phase = .done
        }
        switch phase {
        case .toEdge:
            // 还在往下掉：等落地；落在窗口上就算了
            if pet.support == .air { return t < 5 }
            // 站在 Dock 上：先走到 Dock 靠屏幕边的那一头，跳到地上，再去屏幕边
            if pet.onDock, let d = w.dock(near: pet.pos) {
                let b2 = w.visibleFrame(near: pet.pos)
                side = (pet.pos.x - b2.minX) < (b2.maxX - pet.pos.x) ? -1 : 1
                let r = pet.walkableRange(w)
                if !walkingToEdge {
                    pet.walk(to: side < 0 ? r.lowerBound : r.upperBound, speed: 1.1)
                    walkingToEdge = true
                } else if pet.walkArrived {
                    if Brain.logging { print("    \(pet.name) 爬墙：从 Dock 这头跳下去 x=\(Int(pet.pos.x))"); fflush(stdout) }
                    pet.hop(vy: 170, vx: side * 150)
                    walkingToEdge = false
                    // 走 Dock 用掉的时间不算：下面"在空中等落地""走到屏幕边"都按跳下去之后重新计时
                    t = 0
                }
                _ = d
                return t < 20
            }
            guard pet.support == .floor else { return false }
            if !walkingToEdge {
                // 落地后再决定往哪边的屏幕边缘走
                let b2 = ctx.world.visibleFrame(near: pet.pos)
                side = (pet.pos.x - b2.minX) < (b2.maxX - pet.pos.x) ? -1 : 1
                let r = pet.walkableRange(ctx.world)
                pet.walk(to: side < 0 ? r.lowerBound : r.upperBound, speed: 1.1)
                if Brain.logging { print("    \(pet.name) 爬墙：在地上走向\(side < 0 ? "左" : "右")边 x=\(Int(pet.pos.x)) 可走 \(Int(r.lowerBound))…\(Int(r.upperBound))"); fflush(stdout) }
                walkingToEdge = true
                return true
            }
            if pet.walkArrived {
                pet.startClimbing(side: side, w)
                let top = b.maxY - pet.metrics.height - 4
                // 有时一口气爬到顶，有时爬到一半
                let target = Bool.random() ? top : b.minY + (top - b.minY) * .random(in: 0.3...0.8)
                phase = .up(target: target)
            }
            return t < 15
        case .up(let target):
            guard pet.wallSide != nil else { return false }
            pet.climbVelocity = 45
            if pet.pos.y >= target - 1 {
                pet.climbVelocity = 0
                if pet.pos.y >= b.maxY - pet.metrics.height - 6 && Double.random(in: 0...1) < 0.7 {
                    // 到顶了：转到天花板上倒挂着荡
                    pet.grabCeiling(w)
                    pet.climbVelocity = -side * 42
                    phase = .hang(until: t + .random(in: 6...14))
                } else if Double.random(in: 0...1) < 0.45 {
                    pet.letGo()
                    phase = .done
                } else {
                    phase = .down
                }
            }
        case .hang(let until):
            guard pet.support == .ceiling else { return false }
            // 荡到头了就掉个头
            if pet.pos.x <= b.minX + pet.metrics.bodyWidth * 0.7 { pet.climbVelocity = 42 }
            if pet.pos.x >= b.maxX - pet.metrics.bodyWidth * 0.7 { pet.climbVelocity = -42 }
            if t > until {
                pet.letGo()
                phase = .done
            }
        case .down:
            guard pet.wallSide != nil else { return pet.support != .floor ? true : false }
            pet.climbVelocity = -60
        case .done:
            return !pet.isGrounded
        }
        return true
    }
}

/// 坐在窗口顶边（或 Dock 上）晃腿
final class SitEdgeAction: PetAction {
    let key = "sitEdge"
    let boredomRelief = 0.03
    private var t = 0.0
    private let duration = Double.random(in: 8...20)

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.stanceOverride = .sitEdge
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        // 东张西望，有时看鼠标
        if ctx.world.cursorStillTime < 2 && ctx.world.cursor.distance(to: pet.headPoint) < 500 {
            pet.lookOverride = ctx.world.cursor
        } else {
            let s = sin(t * 0.5)
            pet.lookOverride = CGPoint(x: pet.pos.x + CGFloat(s) * 300, y: pet.pos.y - 120)
        }
        return t < duration && pet.isGrounded
    }
}

/// 趴在窗口顶边上，探出上半身往下看窗口里面在干什么
final class PeekOverAction: PetAction {
    let key = "peekOver"
    let boredomRelief = 0.06
    private var t = 0.0
    private let duration = Double.random(in: 5...11)

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        let dir: CGFloat = Bool.random() ? 1 : -1
        pet.stanceOverride = .peekOver
        pet.facingOverride = dir
        pet.lookOverride = CGPoint(x: pet.pos.x + dir * 60, y: pet.pos.y - 300)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        // 看到什么有意思的了
        if t > duration * 0.6 && pet.gesture == nil && Double.random(in: 0...1) < dt * 0.3 {
            pet.spawnHearts(1)
        }
        if case .window = pet.support { return t < duration }
        return false
    }
}

/// 窗口突然缩小，站在了边上：手乱挥保持平衡，然后要么稳住往里走，要么掉下去
final class TeeterAction: PetAction {
    let key = "teeter"
    private let dir: CGFloat
    private var t = 0.0
    private let saved: Bool
    private let slipTo: CGFloat?
    private var backing = false

    /// - slipTo：开始时脚下滑到哪（脚底中心 x），自己走到边上探头时用
    /// - saveChance：稳住的概率
    init(dir: CGFloat, slipTo: CGFloat? = nil, saveChance: Double = 0.65) {
        self.dir = dir
        self.slipTo = slipTo
        saved = Double.random(in: 0...1) < saveChance
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        if let x = slipTo { pet.pos.x = x }
        pet.isTeetering = true
        pet.stanceOverride = .teeter
        pet.facingOverride = dir
        pet.spawnSweat()
        pet.sound(.scared, intensity: 0.6)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if t < 1.1 { return pet.isGrounded }
        if backing {
            // 退回站稳的地方之前一直算"站不稳"（脚下余量放宽），免得退着退着掉下去
            if pet.walkArrived || t > 3 { pet.isTeetering = false; return false }
            return pet.isGrounded
        }
        pet.stanceOverride = nil
        if saved {
            // 稳住了，往里退几步，擦汗
            pet.facingOverride = nil
            pet.walk(to: pet.pos.x - dir * 45, speed: 1.2)
            backing = true
            return true
        }
        pet.isTeetering = false
        pet.hop(vy: 120, vx: dir * 80)
        pet.sound(.surprised)
        return false
    }

    func stop(_ pet: Pet) {
        pet.isTeetering = false
        pet.resetActionState()
    }
}

/// 有全屏应用时：自觉躲到屏幕角落，坐着安静待着
final class HideInCornerAction: PetAction {
    let key = "hideCorner"
    private var arrived = false

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let r = pet.walkableRange(ctx.world)
        let b = ctx.world.visibleFrame(near: pet.pos)
        let toLeft = pet.pos.x - b.minX < b.maxX - pet.pos.x
        pet.walk(to: toLeft ? r.lowerBound : r.upperBound, speed: 1.3)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard ctx.world.isFullscreen(near: pet.pos) else { return false }
        if pet.walkArrived && !arrived {
            arrived = true
            pet.stanceOverride = .sit
            pet.expressionOverride = .sleepy
        }
        return true
    }
}

/// 攀岩爬窗口：走到一个窗口侧边，跳起来扒住，手脚并用往上爬，爬到顶翻上去站在窗口上
final class WindowClimbAction: PetAction {
    let key = "windowClimb"
    let boredomRelief = 0.12
    private let window: CGWindowID
    private let side: CGFloat
    private let startX: CGFloat
    private enum Phase { case walk, jump, climb, mantle, done }
    private var phase: Phase = .walk {
        didSet {
            if Brain.logging { print("    爬窗口 → \(phase)"); fflush(stdout) }
        }
    }
    private var t = 0.0

    /// 找一个能爬的窗口：侧边下沿够得着（离脚下不超过 140 点）、比现在高不少、顶上不贴着菜单栏、侧边旁边能站
    static func target(for pet: Pet, _ w: WorldModel) -> (CGWindowID, CGFloat, CGFloat)? {
        guard pet.isGrounded, pet.support != .mount else { return nil }
        let r = pet.walkableRange(w)
        let half = pet.metrics.bodyWidth / 2
        let options = w.windows.compactMap { win -> (CGWindowID, CGFloat, CGFloat)? in
            let f = win.frame
            let vf = w.visibleFrame(near: CGPoint(x: f.midX, y: f.maxY - 1))
            guard !w.stageThumbnails.contains(win.id), f.minY - pet.pos.y < 140, f.minY - pet.pos.y > -40,
                  f.maxY - pet.pos.y > 150, f.maxY < vf.maxY - 40 else { return nil }
            // 左侧边（宠物在窗口左边，墙在右）或右侧边
            // 侧边被前面的窗口挡住的不爬（爬上去就是扒着空气）
            let ys = f.minY...f.maxY
            var sides: [(CGFloat, CGFloat)] = []
            if f.minX - half > r.lowerBound, !w.edgeCovered(of: win.id, x: f.minX, ys: ys) { sides.append((1, f.minX - half)) }
            if f.maxX + half < r.upperBound, !w.edgeCovered(of: win.id, x: f.maxX, ys: ys) { sides.append((-1, f.maxX + half)) }
            guard let s = sides.min(by: { abs($0.1 - pet.pos.x) < abs($1.1 - pet.pos.x) }),
                  abs(s.1 - pet.pos.x) < 1600 else { return nil }
            return (win.id, s.0, s.1)
        }
        return options.randomElement()
    }

    init(window: CGWindowID, side: CGFloat, startX: CGFloat) {
        self.window = window
        self.side = side
        self.startX = startX
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.walk(to: startX, speed: 1.2)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        // 一下一下地爬比原来匀速慢，累了还要歇，给足时间
        if t > 150 { return false }
        guard let f = ctx.world.liveFrame(of: window) else { return false }
        if pet.isClimbing && pet.stamina < 0.12 {
            pet.letGo()
            phase = .done
        }
        switch phase {
        case .walk:
            if !pet.isGrounded { return false }
            if pet.walkArrived {
                if Brain.logging {
                    print(String(format: "    爬窗口：到了 x=%.0f y=%.0f，窗口下沿 %.0f 顶 %.0f", pet.pos.x, pet.pos.y, f.minY, f.maxY))
                    fflush(stdout)
                }
                pet.facingOverride = side
                // 侧边下沿就在脚边：直接扒上去；高一点：跳起来抓
                if f.minY - pet.pos.y < 20 {
                    pet.startClimbing(side: side, window: window, ctx.world)
                    phase = .climb
                } else {
                    pet.hop(vy: CGFloat(sqrt(2 * Double(Pet.gravity) * Double(f.minY - pet.pos.y + 30))), vx: 0)
                    phase = .jump
                }
            }
            return t < 12
        case .jump:
            // 跳到最高点附近就扒住侧边
            if pet.support == .air && pet.vel.dy <= 40 && pet.pos.y >= f.minY - 10 {
                pet.startClimbing(side: side, window: window, ctx.world)
                phase = .climb
            } else if pet.isGrounded && t > 1 {
                return false
            }
        case .climb:
            if pet.wallSide == nil {
                // 已经翻上去了，或者掉下来了
                return false
            }
            pet.climbVelocity = 75
            if pet.mantleProgress != nil { phase = .mantle }
        case .mantle:
            if pet.mantleProgress == nil {
                if case .window = pet.support {
                    pet.spawnHearts(1)
                    pet.sound(.happy, intensity: 0.5)
                    phase = .done
                    t = 50
                    return true
                }
                return false
            }
        case .done:
            return !pet.isGrounded || t < 51.2
        }
        return true
    }
}

extension Behaviors {
    /// 站在窗口边上（走到头了）：往下看一眼，脚下一滑，手乱挥保持平衡。大多能稳住，偶尔掉下去
    static func edgeCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard case .window(let id) = pet.support, !pet.isTeetering, pet.systemReady("edgeTeeter"),
              let f = ctx.world.liveFrame(of: id) else { return [] }
        let inset = pet.windowEdgeInset
        // 只算真正的窗口边（不是被别的窗口挡住的那一段的边）
        let dir: CGFloat
        if pet.pos.x - (f.minX + inset) < 5 { dir = -1 } else if (f.maxX - inset) - pet.pos.x < 5 { dir = 1 } else { return [] }
        let p = pet.personality
        return [Candidate(key: "edgeTeeter", score: (0.5 + 0.4 * p.curiosity) * p.weight("edgeTeeter")) {
            pet.systemCooldown("edgeTeeter", 25...60)
            // 滑到半个身子探出去、只剩一只脚踩着的位置
            let x = dir < 0 ? f.minX + pet.metrics.bodyWidth * 0.15 : f.maxX - pet.metrics.bodyWidth * 0.15
            return TeeterAction(dir: dir, slipTo: x, saveChance: 0.85)
        }]
    }
}

extension Pet {
    /// 被放到窗口侧边旁边（身子挨着侧边、高度在窗口范围里）：扒住侧边，然后自己决定往上爬、往下爬还是跳下去
    func grabWindowSideIfNear() -> Bool {
        guard let ctx = lastContext else { return false }
        let w = ctx.world
        let half = metrics.bodyWidth / 2
        for win in w.windows where !w.stageThumbnails.contains(win.id) {
            // 用实时位置（爬的时候也按它找墙线），拿不到就不抓
            guard let f = w.liveFrame(of: win.id) else { continue }
            // 脚在窗口下沿附近到顶边下面一个身高之间才抓得住
            guard pos.y > f.minY - metrics.height * 0.4, pos.y + metrics.height * 0.8 < f.maxY else { continue }
            let side: CGFloat
            if abs(pos.x - (f.minX - half)) < 26 { side = 1 } else if abs(pos.x - (f.maxX + half)) < 26 { side = -1 } else { continue }
            if Brain.logging { print("    \(name) 被放到窗口边上，扒住了（\(win.owner)）"); fflush(stdout) }
            // 先换动作再扒墙：换动作时旧动作收尾会松手
            brain.force(GrabbedWindowAction(window: win.id, side: side), self, ctx)
            return true
        }
        return false
    }
}

/// 被放到窗口侧边上扒住以后：愣一下，然后往上爬翻上去、往下爬到底，或者干脆跳下去
final class GrabbedWindowAction: PetAction {
    let key = "grabbedWindow"
    private enum Plan { case up, down, jump }
    private var plan: Plan = .up
    private var t = 0.0
    private let window: CGWindowID
    private let side: CGFloat

    init(window: CGWindowID, side: CGFloat) {
        self.window = window
        self.side = side
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.startClimbing(side: side, window: window, ctx.world)
        pet.facingOverride = side
        // 窗口顶贴着菜单栏就翻不上去，不往上爬
        let f = ctx.world.liveFrame(of: window)
        let canTop = f.map { $0.maxY < ctx.world.visibleFrame(near: pet.pos).maxY - 40 } ?? false
        // 爱冒险的多往上爬，累了的多往下、多跳
        let brave = pet.personality.adventurousness
        let r = Double.random(in: 0...1)
        let up = !canTop ? 0 : pet.stamina > 0.4 ? 0.45 + 0.2 * brave : 0.1
        plan = r < up ? .up : (r < up + 0.3 ? .down : .jump)
        pet.spawnSweat()
        if Brain.logging { print(String(format: "    扒住窗口边，打算：%@ 体力 %.2f", "\(plan)", pet.stamina)); fflush(stdout) }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        guard pet.wallSide != nil else {
            if Brain.logging && t < 30 { print(String(format: "    扒窗口结束：%@ y=%.0f t=%.1f", "\(pet.support)", pet.pos.y, t)); fflush(stdout); t = 30 }
            return !pet.isGrounded && t < 38
        }
        if pet.stamina < 0.12 { pet.letGo(); return false }
        if t < 0.8 { pet.climbVelocity = 0; return true }   // 先扒稳、喘口气
        switch plan {
        case .up: pet.climbVelocity = 75
        case .down: pet.climbVelocity = -75
        case .jump:
            if t > 1.6 {
                let side = pet.wallSide ?? 0
                pet.letGo()
                pet.hop(vy: 180, vx: -side * 120)
                return false
            }
        }
        return t < 60
    }

    func stop(_ pet: Pet) {
        pet.climbVelocity = 0
        pet.resetActionState()
    }
}
