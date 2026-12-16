import CoreGraphics
import Foundation

/// 所有行为的打分规则。新增行为：在这里加一条候选，再写一个 PetAction。
enum Behaviors {
    static func propose(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        var out: [Candidate] = []
        let w = ctx.world
        let n = pet.needs
        let p = pet.personality
        let cursorDist = w.cursor.distance(to: pet.headPoint)
        let cursorActive = w.cursorStillTime < 1.5

        out.append(Candidate(key: "idle", score: 0.3) { IdleAction() })
        out.append(Candidate(key: "wander", score: 0.15 + n.boredom * 0.6) { WanderAction() })

        // 0.3.0：屏幕就是地形
        let fullscreen = w.isFullscreen(near: pet.pos)
        if fullscreen && pet.onGround {
            // 有全屏应用：自觉躲到角落
            out.append(Candidate(key: "hideCorner", score: 2.5) { HideInCornerAction() })
        }
        if !ctx.quiet && !fullscreen && pet.onGround && pet.stamina > 0.8 {
            let b = w.visibleFrame(near: pet.pos)
            if min(pet.pos.x - b.minX, b.maxX - pet.pos.x) < 600 {
                out.append(Candidate(key: "climb", score: (0.04 + n.boredom * 0.3) * p.adventurousness) { ClimbAction() })
            }
        }
        if !ctx.quiet && !fullscreen && pet.stamina > 0.8, let (win, side, x) = WindowClimbAction.target(for: pet, w) {
            out.append(Candidate(key: "windowClimb", score: (0.06 + n.boredom * 0.35) * p.adventurousness) {
                WindowClimbAction(window: win, side: side, startX: x)
            })
        }
        if case .window = pet.support {
            out.append(Candidate(key: "sitEdge", score: 0.1 + 0.08 * p.curiosity) { SitEdgeAction() })
            out.append(Candidate(key: "peekOver", score: (0.08 + n.boredom * 0.15) * p.curiosity) { PeekOverAction() })
        } else if pet.support == .floor {
            // 坐在 Dock 上晃腿
            out.append(Candidate(key: "sitEdge", score: 0.05) { SitEdgeAction() })
        }

        // 整段动作：越无聊越想找点事做；做哪个由物种会什么和性格偏好决定
        let known = pet.species.renderer.gestures
        // 频率：Codex 爱玩（playfulness 1.4）但会的闲置动作少，靠性格权重 "gesture" 压回和 Clawd 差不多（见 Species.swift）
        let noisyBusy = GestureRarity.noisyInUse(by: ctx.pets, except: pet)
        if !known.isEmpty, let g = pickGesture(pet, known, quiet: ctx.quiet, noisyBusy: noisyBusy) {
            out.append(Candidate(key: "gesture", score: gestureScore(boredom: n.boredom, playfulness: p.playfulness)) { GestureAction(g) })
        }

        let tired = 1 - n.energy
        if tired > 0.45 || ctx.quiet {
            out.append(Candidate(key: "sleep", score: tired * tired * 2.2 + (ctx.quiet ? 0.6 : 0)) { SleepAction() })
        }

        if cursorDist < 320 && cursorActive {
            out.append(Candidate(key: "watchCursor", score: 0.35 + 0.3 * p.curiosity) { WatchCursorAction() })
        }

        // 对主人的信任：低的见了鼠标冲过来就躲，高的鼠标停在附近会凑过去撒娇
        let trust = pet.memory?.traits.ownerTrust ?? 0.2
        if trust < -0.15 && cursorDist < 220 && w.cursorSpeed > 250 {
            out.append(Candidate(key: "avoidCursor", score: 0.5 + (-trust)) { AvoidCursorAction() })
        }
        if trust > 0.4 && cursorDist < 220 && w.cursorStillTime > 0.5 && w.cursorStillTime < 6 {
            out.append(Candidate(key: "nuzzleCursor", score: 0.2 + trust * 0.4) { NuzzleCursorAction() })
        }

        if !ctx.quiet && cursorDist < 500 && cursorActive && abs(w.cursor.y - pet.pos.y) < 150 {
            // 别的宠物也在追：抢！
            let rival = ctx.pets.contains { $0 !== pet && $0.brain.current?.key == "chaseCursor" }
            out.append(Candidate(key: "chaseCursor", score: (0.2 + n.boredom * 0.6) * p.playfulness * (rival ? 1.8 : 1)) { ChaseCursorAction() })
        }

        if !ctx.quiet, let target = jumpTarget(pet, w) {
            out.append(Candidate(key: "jumpUp", score: (0.15 + n.boredom * 0.45) * p.adventurousness) {
                JumpToAction(target: target)
            })
        }

        // 站在窗口上、或者站在同伴头上待久了：跳下去
        if pet.support == .mount && !pet.isCarried {
            out.append(Candidate(key: "hopDown", score: 0.15 + min(pet.timeOnSupport / 20, 1) * 0.5) { HopDownAction() })
        }
        if case .window = pet.support {
            let restless = min(pet.timeOnSupport / 90, 1)
            out.append(Candidate(key: "hopDown", score: (0.08 + restless * 0.35) * p.adventurousness) { HopDownAction() })
        }

        // 和同伴：聊天、邀请一起玩、记仇的去挑衅、困了去挨着睡着的同伴睡
        if !ctx.quiet {
            // 刚打过架（冷却期内）：不主动搭理对方，气才消得下去
            for other in ctx.pets where Social.canPair(pet, other) && !Social.recentlyFought(ctx, pet, other) {
                let r = Social.relationship(ctx, pet, other)
                let social = p.sociability * (1 + r.affinity * 0.5)
                out.append(Candidate(key: "chat", score: (0.08 + n.boredom * 0.3) * social) {
                    StartSessionAction(key: "chat") { ChatSession(pet, other, context: pet.canGreet(other) ? .meet : .idle) }
                })
                let topic: Topic = [.play, .piggyback, .stack, .imitate].randomElement()!
                out.append(Candidate(key: "invite", score: (0.06 + n.boredom * 0.35) * p.playfulness * max(0.2, 1 + r.affinity)) {
                    StartSessionAction(key: "chat") { ChatSession(pet, other, context: .invite(topic)) }
                })
                if let (win, x) = HideSeekSession.hidingSpot(for: pet, w), other.onGround {
                    out.append(Candidate(key: "hideSeek", score: (0.05 + n.boredom * 0.3) * p.playfulness) {
                        StartSessionAction(key: "hideSeek") { HideSeekSession(hider: pet, seeker: other, window: win, spotX: x) }
                    })
                }
                let temper = pet.memory?.traits.temper ?? 0.3
                if r.grudge > 0.35 && Social.sinceLastFight(ctx, pet, other) > Social.provokeCooldown {
                    out.append(Candidate(key: "provoke", score: r.grudge * temper * 0.8) {
                        StartSessionAction(key: "chat") {
                            ChatSession(pet, other, context: .idle, seed: Utterance(act: .taunt, topic: .fight, mood: -2, intensity: 2))
                        }
                    })
                }
            }
            for other in ctx.pets where other !== pet && other.isSleeping && other.isGrounded
                && abs(other.pos.y - pet.pos.y) < 30 && abs(other.pos.x - pet.pos.x) < 500 && tired > 0.35 {
                let r = Social.relationship(ctx, pet, other)
                if r.affinity > 0 {
                    out.append(Candidate(key: "sleepTogether", score: tired * 1.6 * (0.5 + r.affinity)) { SleepTogetherAction(buddy: other) })
                }
            }
        }

        // 电脑状态：热、挤、断网
        out += systemCandidates(pet, ctx)
        out += systemEventCandidates(pet, ctx)
        out += weatherCandidates(pet, ctx)
        out += inputCandidates(pet, ctx)
        out += pushOffCandidates(pet, ctx)
        out += doodleCandidates(pet, ctx)
        out += nudgeWindowCandidates(pet, ctx)
        out += kickIconCandidates(pet, ctx)
        out += goHomeCandidates(pet, ctx)
        out += edgeCandidates(pet, ctx)
        out += creationCandidates(pet, ctx)

        // 饿了、渴了、脏了：跟主人抱怨
        if let m = pet.memory, !ctx.quiet {
            if m.isHungry { out.append(Candidate(key: "complain", score: 0.25) { ComplainAction(topic: .food) }) }
            if m.isThirsty { out.append(Candidate(key: "complain", score: 0.22) { ComplainAction(topic: .water) }) }
            if m.isDirty { out.append(Candidate(key: "complain", score: 0.12) { ComplainAction(topic: .bath) }) }
        }

        // 看到同伴在吃东西：馋了就冲过去抢
        for other in ctx.pets where other !== pet && other.isAlive {
            if case .food = other.props.held, other.session == nil, abs(other.pos.y - pet.pos.y) < 40,
               abs(other.pos.x - pet.pos.x) < 450 {
                let hungry = 1 - (pet.memory?.care.fullness ?? 0.6)
                out.append(Candidate(key: "stealFood", score: (0.25 + hungry) * p.playfulness * 0.8) { StealFoodAction(victim: other) })
            }
        }

        if !ctx.quiet {
            for other in ctx.pets where other !== pet && other.isGrounded && !other.isSleeping {
                let dx = abs(other.pos.x - pet.pos.x)
                let dy = abs(other.pos.y - pet.pos.y)
                if dx < 500 && dy < 40 && pet.canGreet(other) && !Social.recentlyFought(ctx, pet, other) {
                    out.append(Candidate(key: "greet", score: 0.7 * p.sociability) { GreetAction(other: other) })
                }
            }
        }
        // 刚说过话：主动开口的候选先不要（被别人搭话、打招呼不受影响）
        if Date() < pet.talkReadyAt {
            let talky: Set<String> = ["chat", "invite", "provoke", "complain"]
            return out.filter { !talky.contains($0.key) }
        }
        return out
    }

    /// "gesture" 候选的基础分（Brain 之后还会乘性格权重 "gesture" 和随机扰动）。统计入口 MACLINGS_GESTURE_STATS 也用它
    static func gestureScore(boredom: Double, playfulness: Double) -> Double {
        (0.18 + boredom * 0.45) * playfulness
    }

    /// 闲着时能随便做的：物种特写，和意图里标了 idleFlourish 的（其余意图只在特定场景由行为指定）
    static func idleGestures(_ known: [Gesture: ClosedRange<Double>]) -> [Gesture] {
        known.keys.filter { g in
            switch g {
            case .special: return true
            case .intent(let i): return i.idleFlourish
            }
        }.sorted { $0.name < $1.name }
    }

    /// 按稀有度档位和性格权重随机挑一个动作（档位见 GestureRarity）。
    /// 冷却档（少见及以上）只有冷却过了才参加；别的宠物在做吵的动作时不挑吵的；
    /// 安静模式下只做安静的动作；困了更想冥想。now 可以换成模拟时间（统计入口用）
    static func pickGesture(_ pet: Pet, _ known: [Gesture: ClosedRange<Double>], quiet: Bool,
                            noisyBusy: Bool, now: Date = Date()) -> Gesture? {
        pickGesture(personality: pet.personality, energy: pet.needs.energy, schedule: pet.gestureSchedule,
                    known, quiet: quiet, noisyBusy: noisyBusy, now: now)
    }

    /// 同上，只用到挑动作需要的东西（统计入口不用造 Pet 和窗口）
    static func pickGesture(personality: Personality, energy: Double, schedule: GestureSchedule,
                            _ known: [Gesture: ClosedRange<Double>], quiet: Bool,
                            noisyBusy: Bool, now: Date) -> Gesture? {
        // 安静模式下只做安静的动作
        let calm: Set<String> = ["lookAround", "think", "meditate", "laptop", "desktop", "sway", "idea", "stretch", "yawn"]
        var options: [Gesture] = []
        var weights: [Double] = []
        for g in idleGestures(known) where !quiet || calm.contains(g.name) {
            if noisyBusy && GestureRarity.noisy.contains(g.name) { continue }
            let tier = GestureRarity.tier(of: g.name)
            let pw = personality.weight("gesture." + g.name)
            guard pw > 0 else { continue }
            if tier.hasCooldown && !schedule.isReady(g.name, tier, weight: pw, now: now) { continue }
            var w = tier.baseWeight * pw
            if g.name == "meditate" { w *= 1 + (1 - energy) * 2 }
            options.append(g)
            weights.append(w)
        }
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        var r = Double.random(in: 0..<total)
        for (g, w) in zip(options, weights) {
            r -= w
            if r < 0 { return g }
        }
        return options.last
    }

    /// 找一个够得着的、更高的窗口顶
    static func jumpTarget(_ pet: Pet, _ w: WorldModel) -> CGPoint? {
        let half = pet.metrics.bodyWidth * 0.5
        let options = w.platforms.compactMap { pl -> CGPoint? in
            let dy = pl.y - pet.pos.y
            // 桌面图标只有 64 点左右宽：站得下就行（不然永远跳不上去）
            let minWidth = pl.windowID & 0x8000_0000 != 0 ? pet.metrics.bodyWidth * 0.9 : pet.metrics.bodyWidth * 1.6
            guard dy > 25, dy < 300, pl.maxX - pl.minX > minWidth else { return nil }
            let lo = pl.minX + half
            let hi = pl.maxX - half
            let tx = clamp(pet.pos.x + .random(in: -80...80), lo, hi)
            guard abs(tx - pet.pos.x) < 260 else { return nil }
            return CGPoint(x: tx, y: pl.y)
        }
        return options.randomElement()
    }
}

// MARK: - 具体行为

/// 发呆：随机挑一种小动作（发呆 / 伸懒腰 / 东张西望 / 原地小蹦）
final class IdleAction: PetAction {
    let key = "idle"
    private var t = 0.0
    private let duration = Double.random(in: 2...5)
    private let variant = Int.random(in: 0..<4)
    private var hopped = false

    func start(_ pet: Pet, _ ctx: BrainContext) { pet.stopWalking() }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        switch variant {
        case 1: // 伸懒腰：先蹲，再拉长举手，再恢复
            if t < 0.5 {
                pet.crouchTarget = 0.82
            } else if t < 1.5 {
                pet.crouchTarget = 1.14
                pet.armRaiseTarget = 1
                pet.expressionOverride = .happy
            } else {
                pet.crouchTarget = 1
                pet.armRaiseTarget = 0
                pet.expressionOverride = nil
            }
        case 2: // 左看看右看看
            let side: CGFloat = sin(t * 1.6) > 0 ? 1 : -1
            pet.lookOverride = CGPoint(x: pet.pos.x + side * 300, y: pet.pos.y + 60)
        case 3: // 原地小蹦一下
            if t > 0.4 && !hopped {
                hopped = true
                pet.hop(vy: 300, vx: 0)
            }
        default:
            break
        }
        return t < duration
    }
}

/// 做一段整段动作（挥手、草裙舞、敲电脑、灵光一闪……），做完就结束
final class GestureAction: PetAction {
    let key = "gesture"
    let boredomRelief = 0.12
    private let gesture: Gesture

    init(_ g: Gesture) { gesture = g }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        // 吵的动作同一时间只允许一只：挑的时候还没人做、开始时被同伴抢先了就算了（gestureDone 为真，马上结束）
        if GestureRarity.noisy.contains(gesture.name) && GestureRarity.noisyInUse(by: ctx.pets, except: pet) { return }
        pet.playGesture(gesture)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool { !pet.gestureDone }
}

/// 在当前平台上随便走走
final class WanderAction: PetAction {
    let key = "wander"
    let boredomRelief = 0.04
    private var t = 0.0
    private var pause = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let r = pet.walkableRange(ctx.world)
        let dir: CGFloat = Bool.random() ? 1 : -1
        let dist = CGFloat.random(in: 60...260)
        var target = pet.pos.x + dir * dist
        if target < r.lowerBound || target > r.upperBound { target = pet.pos.x - dir * dist }
        pet.walk(to: clamp(target, r.lowerBound, r.upperBound))
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if pet.walkArrived {
            pause += dt
            return pause < 0.6
        }
        return t < 10
    }
}

/// 打哈欠 → 睡觉 → 睡饱了伸个懒腰
final class SleepAction: PetAction {
    let key = "sleep"
    private var t = 0.0
    private var waking = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.expressionOverride = .sleepy
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if t < 1.3 {
            // 打哈欠
            pet.armRaiseTarget = t < 0.9 ? 0.7 : 0
            pet.crouchTarget = t < 0.9 ? 1.08 : 0.95
            return true
        }
        // sleepHold：你锁屏走开了，一直睡到你回来
        if (pet.needs.energy < 0.98 || pet.sleepHold) && waking == 0 {
            pet.isSleeping = true
            pet.armRaiseTarget = 0
            pet.crouchTarget = 0.86
            return true
        }
        // 睡醒
        waking += dt
        pet.isSleeping = false
        pet.expressionOverride = waking < 0.6 ? .sleepy : .happy
        pet.crouchTarget = waking < 0.5 ? 1.12 : 1
        pet.armRaiseTarget = waking < 0.8 ? 1 : 0
        return waking < 1.3
    }

    func stop(_ pet: Pet) {
        // 被拎走、被打断了就不再"等你回来"
        pet.sleepHold = false
        pet.resetActionState()
    }
}

/// 盯着鼠标看
final class WatchCursorAction: PetAction {
    let key = "watchCursor"
    private var t = 0.0
    private let duration = Double.random(in: 2...4.5)

    func start(_ pet: Pet, _ ctx: BrainContext) { pet.stopWalking() }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        let c = ctx.world.cursor
        pet.lookOverride = c
        // 鼠标越近越往前探
        pet.crouchTarget = c.distance(to: pet.headPoint) < 150 ? 0.94 : 1
        return t < duration && c.distance(to: pet.headPoint) < 450
    }
}

/// 追鼠标，追到了就扑上去
final class ChaseCursorAction: PetAction {
    let key = "chaseCursor"
    let boredomRelief = 0.08
    private var t = 0.0
    private var pounced = false
    /// 扑上去时抓不抓光标（活泼等级 ≥ 1，三成左右；调试表演可以指定一定抓）
    private let wantsGrab: Bool

    init(grab: Bool? = nil) {
        wantsGrab = grab ?? (Mischief.allows(1) && Double.random(in: 0..<1) < 0.35)
    }
    /// 抓着光标挂了多久、打算挂多久、光标停了多久
    private var hang = -1.0
    private let hangFor = Double.random(in: 3...7)
    private var still = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {}

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if hang >= 0 { return updateHang(pet, ctx, dt: dt) }
        if pounced {
            // 往上扑的时候头顶碰到光标：伸手抓住，挂在上面（只差一点，贴上去不会跳一下）
            let c = ctx.world.cursor
            if wantsGrab, !pet.isGrounded, abs(c.x - pet.pos.x) < 35, abs(c.y - (pet.pos.y + pet.metrics.height)) < 14 {
                pet.grabCursor()
                pet.expressionOverride = .happy
                pet.sound(.happy, intensity: 0.6)
                hang = 0
                if Brain.logging { print("    \(pet.name) 抓住光标挂着（打算 \(String(format: "%.1f", hangFor)) 秒）"); fflush(stdout) }
                return true
            }
            if pet.isGrounded {
                pet.react(.happy, 0.8)
                return false
            }
            return t < 6
        }
        let c = ctx.world.cursor
        pet.lookOverride = c
        pet.expressionOverride = .focused
        let dx = c.x - pet.pos.x
        let dy = c.y - pet.pos.y
        if abs(dx) < 40 && dy > 10 && dy < 200 && pet.isGrounded {
            // 扑！
            let vy = min(sqrt(2 * Pet.gravity * (dy + 25)), 950)
            pet.stopWalking()
            pet.hop(vy: vy, vx: dx * 2)
            pet.pouncing = true
            pet.armRaiseTarget = 1
            pounced = true
            return true
        }
        if abs(dx) < 20 {
            pet.stopWalking()
        } else {
            pet.walk(to: c.x, speed: 1.7)
        }
        return t < 7 && c.distance(to: pet.headPoint) < 600
    }

    /// 挂在光标上：晃腿、开心；挂够了、你一点鼠标、光标停太久就松手，甩得太快就被甩下来
    private func updateHang(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        if pet.support != .dragged {
            // 已经松手了：等落地
            if pet.isGrounded { pet.react(.happy, 0.8); return false }
            return hang < hangFor + 6
        }
        hang += dt
        still = ctx.world.cursorStillTime > 0.2 ? still + dt : 0
        let shaken = pet.hangSpeed > 2200
        let clicked = CGEventSource.buttonState(.combinedSessionState, button: .left) || CGEventSource.buttonState(.combinedSessionState, button: .right)
        if hang > hangFor || shaken || clicked || still > 2.5 {
            pet.releaseCursor()
            pet.expressionOverride = shaken ? .surprised : nil
            if shaken { pet.sound(.surprised, intensity: 0.6) }
            if Brain.logging {
                let why = shaken ? "被甩下来" : clicked ? "你点了鼠标" : still > 2.5 ? "光标不动了" : "挂够了"
                print("    \(pet.name) 松开光标：\(why)"); fflush(stdout)
            }
        }
        return true
    }
}

/// 蓄力 → 跳到更高的窗口上
final class JumpToAction: PetAction {
    let key = "jumpUp"
    let boredomRelief = 0.1
    private let target: CGPoint
    private var t = 0.0
    private var jumped = false
    private var landedTime = 0.0

    init(target: CGPoint) { self.target = target }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.lookOverride = target
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if !jumped {
            // 预备动作：先蹲下蓄力（这一下是可爱的关键）
            pet.crouchTarget = 0.7
            if t > 0.32 {
                pet.crouchTarget = 1
                pet.jump(to: target)
                jumped = true
            }
            return true
        }
        if pet.isGrounded {
            pet.lookOverride = nil
            landedTime += dt
            return landedTime < 0.3
        }
        return t < 4
    }
}

/// 走到窗口边缘，往下探头看看，然后跳下去
final class HopDownAction: PetAction {
    let key = "hopDown"
    let boredomRelief = 0.06
    private var t = 0.0
    private var peek = 0.0
    private var dir: CGFloat = 1
    private var hopped = false
    private var landedTime = 0.0

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let r = pet.walkableRange(ctx.world)
        dir = (r.upperBound - pet.pos.x) < (pet.pos.x - r.lowerBound) ? 1 : -1
        pet.walk(to: dir > 0 ? r.upperBound : r.lowerBound)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if !hopped {
            guard pet.walkArrived else { return t < 12 }
            peek += dt
            pet.lookOverride = CGPoint(x: pet.pos.x + dir * 80, y: pet.pos.y - 250)
            if peek > 0.9 {
                pet.lookOverride = nil
                pet.hop(vy: 260, vx: dir * 230)
                hopped = true
            }
            return true
        }
        if pet.isGrounded {
            landedTime += dt
            return landedTime < 0.3
        }
        return t < 15
    }
}

/// 走过去和另一只宠物打招呼
final class GreetAction: PetAction {
    let key = "greet"
    let boredomRelief = 0.1
    private weak var other: Pet?
    private var t = 0.0
    private var arrived = false
    private var celebrate = 0.0

    init(other: Pet) { self.other = other }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        guard let other else { return }
        pet.markGreeted(other)
        other.markGreeted(pet)
        other.notice(pet)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        guard let other, other.isAlive else { return false }
        pet.lookOverride = other.headPoint
        let dx = other.pos.x - pet.pos.x
        if !arrived {
            if abs(dx) > 75 && abs(other.pos.y - pet.pos.y) < 60 {
                pet.walk(to: other.pos.x - (dx > 0 ? 65 : -65), speed: 1.2)
                return t < 9
            }
            arrived = true
            pet.stopWalking()
            // 会挥手的就挥手，不会的蹦一下
            if !pet.playGesture(.intent(.wave)) {
                pet.hop(vy: 320, vx: 0)
                pet.react(.happy, 1.2)
            }
            pet.spawnHearts(2)
            other.respondToGreeting(from: pet)
            return true
        }
        celebrate += dt
        if pet.gesture != nil { return !pet.gestureDone }
        pet.armWiggle = celebrate < 1.0 ? 1 : 0
        return celebrate < 1.3
    }
}
