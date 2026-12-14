import CoreGraphics
import Foundation

// 使坏：两只站在同一个窗口顶上，一只站在边上发呆时，另一只（会的先踮脚张望一下）悄悄挪到它身后，一推——
// 被推的掉下去，推的那只捂嘴窃笑；掉下去的落地后冲着上面生气跺脚，记一笔仇（之后更容易去挑衅）。
// 只在调皮、关系不太好（或者记着仇）时偶尔发生，冷却很长。

final class PushOffSession: PairSession {
    /// a 是使坏的，b 是被推的；edgeDir 是 b 附近的窗口边在哪一侧（-1 左、1 右）
    private let edgeDir: CGFloat
    private enum Phase { case sneak, windUp(at: Double), done }
    private var phase = Phase.sneak
    /// 开始挪过去的时刻（会话的 age）
    private var sneakFrom: Double?

    init(_ a: Pet, _ b: Pet, edgeDir: CGFloat) {
        self.edgeDir = edgeDir
        super.init(a, b)
    }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let a, let b else { end(); return }
        switch phase {
        case .sneak:
            // 被推的那只朝着外面发呆；使坏的踮着脚绕到它里侧
            b.facingOverride = edgeDir
            b.lookOverride = CGPoint(x: b.pos.x + edgeDir * 200, y: b.pos.y - 60)
            let spot = b.pos.x - edgeDir * (b.metrics.bodyWidth * 0.5 + a.metrics.bodyWidth * 0.45)
            // 会踮脚张望的先踮起脚看看有没有人注意（原地做，playGesture 会让它停步），看完再放慢脚步挪过去
            if age < 0.1, a.species.renderer.gestures[.special("tiptoe")] != nil { a.playGesture(.special("tiptoe")) }
            if sneakFrom == nil {
                guard a.gestureDone || age > 3 else { return }
                sneakFrom = age
                a.walk(to: spot, speed: 0.55)
            }
            let since = age - (sneakFrom ?? age)
            if since > 0.5 && (abs(a.pos.x - spot) < 5 || (a.walkArrived && since > 1)) || since > 6 {
                a.stopWalking()
                a.stopGesture()
                a.facingOverride = edgeDir
                a.playGesture(.intent(.punch))
                phase = .windUp(at: age)
            }
        case .windUp(let at):
            guard age - at > 0.22 else { return }
            phase = .done
            push(ctx, a, b)
        case .done:
            break
        }
    }

    private func push(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
        if Brain.logging { print("    \(a.name) 把 \(b.name) 推下去了 b=\(b.pos) a=\(a.pos) support=\(a.support) \(b.support)"); fflush(stdout) }
        a.systemCooldown("pushOff", 900...1800)
        Social.updateRelationship(ctx, b, a) { r in r.grudge += 0.25; r.affinity -= 0.05 }
        end()
        b.facingOverride = nil
        b.lookOverride = nil
        b.sound(.surprised, intensity: 0.8)
        a.sound(.punch, intensity: 0.5)
        // 往边外推；窗口贴着菜单栏时往上弹不起来，所以离开这个窗口之前不让它落回去
        if case .window(let id) = b.support { b.noLandOn = id }
        b.knock(CGVector(dx: edgeDir * 260, dy: 90))
        // 这里还在 a 的会话行为的 update 里，换行为要等这一帧走完
        let dir = edgeDir
        DispatchQueue.main.async { [weak a, weak b] in
            guard let a, let b else { return }
            // 推完：探头往下看，窃笑
            a.brain.force(SnickerAction(victim: b, dir: dir), a, ctx)
            // 掉下去的：落地摔懵（反应会打断行为）过去之后，再冲上面生气
            var tries = 0
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak a, weak b] timer in
                tries += 1
                guard let a, let b, b.isAlive, tries < 50, b.support != .dragged else { timer.invalidate(); return }
                guard b.isGrounded, b.reaction == nil else { return }
                timer.invalidate()
                b.brain.force(PushedAngryAction(pusher: a), b, b.lastContext ?? ctx)
            }
        }
    }
}

/// 推完往下看着对方窃笑
final class SnickerAction: PetAction {
    let key = "snicker"
    private weak var victim: Pet?
    private let dir: CGFloat
    private var t = 0.0
    private var laughs = 0

    init(victim: Pet, dir: CGFloat) { self.victim = victim; self.dir = dir }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        pet.facingOverride = dir
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if let v = victim { pet.lookOverride = v.headPoint }
        // 先愣一下看对方掉下去，再笑两轮
        if t > 0.6 && pet.gestureDone && laughs < 2 {
            laughs += 1
            pet.playGesture(.intent(.laugh))
            pet.sound(.happy, intensity: 0.4)
        }
        return t < 0.6 || laughs < 2 || !pet.gestureDone
    }
}

/// 被推下去：等落地，转身冲着推它的那只生气跺脚
final class PushedAngryAction: PetAction {
    let key = "pushedAngry"
    private weak var pusher: Pet?
    private var landedAt: Double?
    private var t = 0.0

    init(pusher: Pet) { self.pusher = pusher }

    func start(_ pet: Pet, _ ctx: BrainContext) {}

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        guard pet.isGrounded else { return t < 8 }
        if landedAt == nil {
            landedAt = t
            pet.stopWalking()
        }
        let since = t - landedAt!
        if let p = pusher {
            pet.lookOverride = p.headPoint
            pet.facingOverride = p.pos.x >= pet.pos.x ? 1 : -1
        }
        // 先摔懵一下，再气鼓鼓地跺脚
        if since > 0.8 && pet.gestureDone && since < 4 {
            pet.props.anger = 1
            pet.playGesture(.intent(.angry))
            pet.sound(.angry, intensity: 0.6)
        }
        return since < 4.5 || !pet.gestureDone
    }

    // 生气不在这里清零：Pet.settleTransientProps 会让它慢慢消掉
}

extension Behaviors {
    /// 两只站在同一个窗口顶上，对方站在边上：可能偷偷推它下去
    static func pushOffCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        // 使坏是恶作剧：活泼等级「乖巧」时不做
        guard Mischief.allows(1), !ctx.quiet, case .window(let id) = pet.support, pet.systemReady("pushOff"), pet.age > 30,
              let f = ctx.world.liveFrame(of: id) else { return [] }
        var out: [Candidate] = []
        for other in ctx.pets where Social.canPair(pet, other, maxDistance: 160) && !Social.recentlyFought(ctx, pet, other) {
            guard case .window(let oid) = other.support, oid == id else { continue }
            // 对方离哪边的窗口边近、而且自己在它里侧
            let toLeft = other.pos.x - f.minX, toRight = f.maxX - other.pos.x
            let edgeDir: CGFloat = toLeft < toRight ? -1 : 1
            let edgeGap = min(toLeft, toRight)
            // 窗口那一边外面得有地方掉下去（贴着屏幕边的推不下去）
            let screen = ctx.world.visibleFrame(near: other.pos)
            let room = edgeDir > 0 ? screen.maxX - f.maxX : f.minX - screen.minX
            guard room > other.metrics.bodyWidth * 1.5, edgeGap < other.metrics.bodyWidth * 1.4,
                  (other.pos.x - pet.pos.x) * edgeDir > 0 else { continue }
            let r = Social.relationship(ctx, pet, other)
            let mischief = pet.personality.playfulness * (0.6 + r.grudge * 1.5 - r.affinity * 0.4)
            guard mischief > 0.2 else { continue }
            out.append(Candidate(key: "pushOff", score: 0.3 * mischief) {
                StartSessionAction(key: "pushOff") { PushOffSession(pet, other, edgeDir: edgeDir) }
            })
        }
        return out
    }
}
