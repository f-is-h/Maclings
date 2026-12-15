import AppKit

/// 回小组件之家：走到门下 → 门打开、绳梯放下来 → 一下一下爬上去，身子慢慢钻进小组件里 → 在家里待着
/// （困了就睡到精神回来；不困就待一两分钟，每天第一次回家时在里面敲敲打打，给家外面添一样装饰）
/// → 出门：从门里跳下来打开降落伞飘下去，或者顺着绳梯爬下来。
///
/// 在家时整只不画、不接收鼠标、不和同伴互动；任何打断（喂食、表演、被叫回、每帧自检）都会经 leaveHome() 从门里掉出来。
final class GoHomeAction: PetAction {
    let key = "goHome"
    let boredomRelief = 0.05
    enum Purpose { case sleep, visit }
    let purpose: Purpose
    /// 调试（MACLINGS_HOME_FORCE=1 的表演）：家被窗口挡着也照样回家
    var ignoreCover = false
    private enum Phase { case walk, lower, climb, inside, open, ladderDown, retreat, done }
    private var phase: Phase = .walk {
        didSet { t = 0; if Brain.logging { print("    \(name) 回家 → \(phase)"); fflush(stdout) } }
    }
    private var name = ""
    private var t = 0.0
    private var inside = 0.0
    private var stay: Double
    private var knocks = 0
    private var newDecor: HomeDecor?
    private var startedOnFloor = false

    init(purpose: Purpose) {
        self.purpose = purpose
        stay = purpose == .sleep ? 0 : .random(in: 40...110)
        #if DEBUG
        // 调试：MACLINGS_HOME_STAY=8 在家只待几秒（看完整进出用）
        if let s = DevEnv.double("MACLINGS_HOME_STAY") { stay = s }
        #endif
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        name = pet.name
        if purpose == .visit { pet.systemCooldown("homeVisit", 900...2400) }
        guard let x = pet.home?.hatchX else { return }
        startedOnFloor = pet.onGround
        pet.walk(to: x - pet.metrics.bodyWidth / 2, speed: purpose == .sleep ? 0.8 : 1.1)
        if Brain.logging { print("    \(pet.name) 回小组件之家（\(purpose == .sleep ? "睡觉" : "待一会儿")）"); fflush(stdout) }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        guard let home = pet.home, let door = home.doorY, let x = home.hatchX else { return false }
        switch phase {
        case .walk:
            guard pet.isGrounded else { return false }
            if pet.walkArrived {
                // 到了门下：家又被窗口挡住、或者梯子有人在用，就算了
                let clear = ignoreCover || home.visible(ctx.world)
                guard abs(pet.pos.x - (x - pet.metrics.bodyWidth / 2)) < 6, clear, !home.ropeBusy else {
                    if Brain.logging { print("    \(pet.name) 到了门下但回不去：\(clear ? "梯子有人在用 / 没走到" : "家被窗口挡着")"); fflush(stdout) }
                    return false
                }
                pet.facingOverride = 1
                home.hatchWanted.insert(pet.id)
                home.ringBell()
                home.lowerRope(for: pet.id, bottom: pet.pos.y, spacing: pet.metrics.climbStride, origin: pet.pos.y + pet.metrics.climbGrip)
                pet.sound(.jump, intensity: 0.2)
                phase = .lower
            }
            return t < 25
        case .lower:
            // 放梯子时家被窗口挡住了：收梯子，不去了（stop 里收）
            guard ignoreCover || home.visible(ctx.world) else { logCovered(pet); return false }
            if home.ropeReady(for: pet.id) && t > 0.4 {
                pet.startRopeClimb(x: x, top: door, ctx.world)
                phase = .climb
            }
            return t < 4
        case .climb:
            guard pet.ropeX != nil else { return false }   // 掉下来了
            // 爬到一半家被窗口挡住了：看不见家、只剩一条梯子很怪，顺着梯子爬回地上
            if !ignoreCover && !home.visible(ctx.world) {
                logCovered(pet)
                phase = .retreat
                return true
            }
            pet.climbVelocity = 75
            if pet.pos.y >= door - 0.5 {
                pet.enterHome(sleeping: purpose == .sleep)
                home.raiseRope(for: pet.id)
                home.hatchWanted.remove(pet.id)
                pet.sound(.happy, intensity: 0.3)
                phase = .inside
            }
            return t < 60
        case .inside:
            guard pet.atHome else { return false }   // 被叫回、被放到别处了
            inside += dt
            pet.needs.energy = min(1, pet.needs.energy + dt / (purpose == .sleep ? 45 : 300))
            pet.needs.boredom = max(0, pet.needs.boredom - dt * 0.004)
            // 每天第一次回家：在里面敲敲打打，添一样装饰（出门时给大家看）
            if newDecor == nil && purpose == .visit && home.canDecorateToday && inside > 4 {
                if knocks < 6 {
                    if inside > 4 + Double(knocks) * 0.45 {
                        knocks += 1
                        pet.sound(.poke, intensity: 0.35)
                        home.ringBell()
                    }
                } else if let d = home.decorate(by: pet.id, weight: { pet.personality.weight("decor.\($0.rawValue)") }) {
                    newDecor = d
                    pet.remember(.decoratedHome(item: d.rawValue))
                    if Brain.logging { print("    \(pet.name) 给家里添了\(d.title)"); fflush(stdout) }
                }
            }
            // 该出门了：睡够了 / 待够了 / 饿了渴了（在家里没人喂）
            let care = pet.memory?.care
            let needy = (care?.fullness ?? 1) < 0.2 || (care?.hydration ?? 1) < 0.2
            let done = purpose == .sleep ? (pet.needs.energy >= 0.98 && inside > 20) || (stay > 0 && inside > stay) : inside > stay
            guard done || needy || inside > 900 else { return true }
            // 门被窗口挡着就再等等（最多多等三分钟）
            if !ignoreCover && !home.visible(ctx.world) && inside < stay + 180 && !needy { return true }
            home.setSleeping(pet.id, false)
            home.hatchWanted.insert(pet.id)
            home.ringBell()
            phase = .open
        case .open:
            guard pet.atHome else { return false }
            guard t > 0.5 else { return true }
            // 一开始站在地上、梯子那一列到地面都空着：有时顺着绳梯爬下来；否则从门里跳下去
            let floorY = ctx.world.groundY(atX: x, near: CGPoint(x: x, y: door - 1))
            if let d = newDecor { home.showOff(d) }
            var ladderChance = 0.35
            #if DEBUG
            // 调试：MACLINGS_HOME_LADDER=1 出门总爬梯子（0 总跳）
            if let v = DevEnv.double("MACLINGS_HOME_LADDER") { ladderChance = v }
            #endif
            if startedOnFloor && Double.random(in: 0...1) < ladderChance {
                home.lowerRope(for: pet.id, bottom: floorY, spacing: pet.metrics.climbStride, origin: door - pet.metrics.climbStride * 3)
                phase = .ladderDown
            } else {
                pet.jumpOutOfHome()
                phase = .done
            }
        case .ladderDown:
            if pet.atHome {
                // 等绳梯放到底，再从门口抓上梯子往下爬
                guard home.ropeReady(for: pet.id) else { return t < 4 }
                pet.atHome = false
                home.exitKeepingRope(pet.id)
                pet.pos = CGPoint(x: x - pet.metrics.bodyWidth / 2, y: door)
                pet.startRopeClimb(x: x, top: door, ctx.world)
                home.hatchWanted.remove(pet.id)
                return true
            }
            if pet.ropeX != nil {
                pet.climbVelocity = -75
                return t < 60
            }
            // 到地上了（stepWall 落地后就不在梯子上了）
            home.raiseRope(for: pet.id)
            return false
        case .retreat:
            if pet.ropeX != nil {
                pet.climbVelocity = -75
                return t < 60
            }
            home.raiseRope(for: pet.id)
            return false
        case .done:
            // 跳下去以后等落地
            return !pet.isGrounded && t < 30
        }
        return true
    }

    private func logCovered(_ pet: Pet) {
        if Brain.logging { print("    \(pet.name) 回家途中家被窗口挡住了，不回了"); fflush(stdout) }
    }

    func stop(_ pet: Pet) {
        pet.home?.raiseRope(for: pet.id)
        pet.home?.hatchWanted.remove(pet.id)
        pet.resetActionState()   // 还在家里 / 梯子上的话，这里会经 leaveHome() 出来
    }
}

extension Pet {
    /// 脚下踩着的窗口（站在地上是 nil）
    var standingWindow: CGWindowID? {
        if case .window(let id) = support { return id }
        return nil
    }
}

extension Behaviors {
    /// 回家：困了回家睡（比在地上睡更想），不困偶尔回去待一会儿（每天第一次回去会添装饰，所以更想去）
    static func goHomeCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard Homes.enabled, let home = pet.home, let x = home.hatchX, let door = home.doorY, !ctx.quiet, pet.age > 30,
              pet.isGrounded, !pet.isCarried, pet.rider == nil, pet.session == nil, pet.props.held == nil,
              pet.support != .mount, door - pet.pos.y > 200, !home.ropeBusy else { return [] }
        // 整个家（卡片 + 下面的装饰）都得看得见：挡住一点，就只剩浮在窗口上面的绳梯，很怪。
        // 绳梯和宠物一样浮在窗口上面，梯子那一列被挡不要紧
        guard home.visible(ctx.world) else { home.noteBlocked("家被窗口挡着"); return [] }
        // 门下那个位置走得到（在同一块平台上）
        let standX = x - pet.metrics.bodyWidth / 2
        let r = pet.walkableRange(ctx.world)
        guard standX > r.lowerBound + 2, standX < r.upperBound - 2 else { home.noteBlocked("门下不在 \(pet.name) 脚下这块平台上"); return [] }
        let p = pet.personality
        let w = p.weight("goHome")
        var out: [Candidate] = []
        let tired = 1 - pet.needs.energy
        if tired > 0.45 {
            out.append(Candidate(key: "goHome", score: tired * tired * 2.5 * w) { GoHomeAction(purpose: .sleep) })
        } else if pet.systemReady("homeVisit") {
            let score = (0.04 + (home.canDecorateToday ? 0.3 : 0) + pet.needs.boredom * 0.08) * w
            out.append(Candidate(key: "goHome", score: score) { GoHomeAction(purpose: .visit) })
        }
        return out
    }
}
