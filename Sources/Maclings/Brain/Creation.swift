import CoreGraphics
import Foundation

// 《创造亚当》（1.0.0，致敬米开朗基罗的西斯廷天顶画，公有领域）：两只关系不错、闲着、站在同一块平台上、
// 隔着合适的距离时，偶尔会摆出这幅画——一只往后半躺、懒懒地伸手（亚当），一只裹着红斗篷飞过来、使劲伸手（上帝），
// 两个指尖停在差一点就碰到的地方；停一两秒，指尖之间"滋啦滋啦"放电，两只被电得一抖。是个彩蛋，很少见。
//
// 角色不按物种写死：谁演上帝按性格权重 gesture.flyReach / gesture.reclineReach 定（爱飞的演上帝），
// 两个意图每个物种都实现。站位只看挂载点（手尖 hand），见 CreationLayout。

/// 站位：两只指尖对齐要隔多远。会话、creation 快照、App 图标共用（纯函数，只读绘制器的挂载点）
enum CreationLayout {
    /// 两个指尖之间留的空隙（点）。原画里两根手指差一点就碰到，这道缝是整幅画的焦点
    static let gap: CGFloat = 6

    /// 保持阶段的姿势（摆好以后的样子）。time 取开头那段动画放完以后、还没有小动作的时刻
    static func holdPose(_ i: Intent, facing: CGFloat, time: Double = 1.5) -> PetPose {
        var p = PetPose()
        p.facing = facing
        p.gesture = .intent(i)
        p.gestureTime = time
        p.gestureDuration = 5
        p.time = time
        return p
    }

    /// 某只做某个姿势时的手尖（本地坐标：脚底原点、y 向上）
    static func tip(_ s: PetSpecies, _ i: Intent, facing: CGFloat) -> CGPoint {
        s.renderer.anchors(for: holdPose(i, facing: facing), metrics: s.metrics).hand
    }

    /// 亚当的原点在 x = 0、脸朝 dir（1 朝右，上帝在右边）时，上帝的原点 x 应该在哪（两个指尖之间空 gap 点）
    static func godX(adam: PetSpecies, god: PetSpecies, dir: CGFloat, gap: CGFloat = gap) -> CGFloat {
        let a = tip(adam, .reclineReach, facing: dir)
        let g = tip(god, .flyReach, facing: -dir)
        return a.x + dir * gap - g.x
    }
}

/// 一次《创造亚当》。a 是发起的那只（只有它推进会话），演哪个角色另外记在 god / adam 里。
///
/// 流程：上帝先走到离最终位置再远一点的地方 → 两只互相看一眼 → 亚当往后一躺、懒懒地抬手；上帝蹿起来、红斗篷鼓开、
/// 使劲伸手 → 上帝慢慢飘过来，按两个手尖（挂载点 hand）的实际距离一点点挪，停在指尖相隔 CreationLayout.gap 点的地方 →
/// 停住一会儿 → 指尖之间"滋啦滋啦"放电 → 两只被电得往上一蹿（姿势、斗篷一起收掉）→ 落地头晕 → 一起笑，冒爱心。
/// 任何一方被拎走、掉下去、离开这块平台，或者被吓到（反应会打断行为），会话就结束（被戳是开心反应、不打断行为，但会让它跳离地面，蹿起来之前"两只都得在地上"的检查会结束会话；蹿起来以后再戳只会多跳一下），两边各自收场；
/// 斗篷和电光在 end() 里收，Pet.settleTransientProps 里也会兜底（不在这个会话里就自动收起）。
final class CreationSession: PairSession {
    /// 谁演上帝、谁演亚当、上帝在亚当的哪一边（1 右边，-1 左边，也就是亚当脸朝哪边）
    struct Plan {
        let god: Pet
        let adam: Pet
        let dir: CGFloat
    }

    /// 这个场景用到的两个意图（模仿时乱学别挑到它们）
    static let gestures: Set<Gesture> = [.intent(.reclineReach), .intent(.flyReach)]
    /// 上帝先停在比最终位置再远这么多的地方，摆好姿势以后再慢慢飘过来（点）
    static let approachRoom: CGFloat = 26
    /// 飘过来的速度（点/秒）
    static let approachSpeed: CGFloat = 15

    private weak var god: Pet?
    private weak var adam: Pet?
    private let dir: CGFloat
    /// 画电光的那只：画风细的（Clawd 3 点一格的像素画出来的电光太粗），和打架烟尘一样按画风挑，不判断物种
    private weak var zapper: Pet?
    private enum Phase {
        case gather, look(until: Double), pose(until: Double), approach(until: Double), hold(until: Double)
        case zap(until: Double), jolt(until: Double), laugh(until: Double), done
    }
    private var phase = Phase.gather
    private var zapStarted = false
    private var laughed = false

    init(_ plan: Plan, initiator: Pet) {
        god = plan.god
        adam = plan.adam
        dir = plan.dir
        let other = initiator === plan.god ? plan.adam : plan.god
        super.init(initiator, other)
        zapper = plan.god.species.renderer.style == .smooth || plan.adam.species.renderer.style != .smooth ? plan.god : plan.adam
    }

    // MARK: 站位和选角

    /// 两个手尖之间现在的空隙（点，按上一帧的姿势和挂载点算）。还没摆好姿势时也能算，只是没意义
    private func currentGap(_ adam: Pet, _ god: Pet) -> CGFloat {
        let a = adam.species.renderer.anchors(for: adam.pose, metrics: adam.metrics).hand
        let g = god.species.renderer.anchors(for: god.pose, metrics: god.metrics).hand
        return dir * ((god.pos.x + g.x) - (adam.pos.x + a.x))
    }

    /// 谁演上帝：两个意图都会的才能演；都能演时，按性格权重 gesture.flyReach / gesture.reclineReach（爱飞的演上帝），
    /// 一样就看谁更爱冒险
    static func cast(_ p: Pet, _ q: Pet) -> (god: Pet, adam: Pet)? {
        func can(_ x: Pet, _ i: Intent) -> Bool { x.species.renderer.gestures[.intent(i)] != nil }
        func flier(_ x: Pet) -> Double { x.personality.weight("gesture.flyReach") / x.personality.weight("gesture.reclineReach") }
        let pq = can(p, .flyReach) && can(q, .reclineReach), qp = can(q, .flyReach) && can(p, .reclineReach)
        switch (pq, qp) {
        case (true, false): return (p, q)
        case (false, true): return (q, p)
        case (false, false): return nil
        case (true, true):
            let fp = flier(p), fq = flier(q)
            if abs(fp - fq) > 0.01 { return fp > fq ? (p, q) : (q, p) }
            return p.personality.adventurousness >= q.personality.adventurousness ? (p, q) : (q, p)
        }
    }

    /// 能不能在这里演：两只站在同一块平台上；上帝要站的位置（和先停的远一点的位置）都在它能走的范围里，
    /// 亚当身后留得出躺下去的地方。show：表演用，上帝在哪边都行（站不下就换到另一边）
    static func plan(_ p: Pet, _ q: Pet, _ w: WorldModel, show: Bool = false) -> Plan? {
        guard p.isGrounded, q.isGrounded, p.support == q.support, p.support != .mount, let (god, adam) = cast(p, q) else { return nil }
        let side: CGFloat = god.pos.x >= adam.pos.x ? 1 : -1
        for dir in show ? [side, -side] : [side] {
            let sep = CreationLayout.godX(adam: adam.species, god: god.species, dir: dir)
            let target = adam.pos.x + sep
            let gr = god.walkableRange(w), ar = adam.walkableRange(w)
            // 身后要留的地方：至少 0.9 个身宽；半躺姿势身后有坡（挂载点 seat）或撑地的手伸得更远时，按最远的那一点留
            let ra = adam.species.renderer.anchors(for: CreationLayout.holdPose(.reclineReach, facing: 1), metrics: adam.metrics)
            let back = ((ra.seat ?? []) + [ra.otherHand, CGPoint(x: ra.body.minX, y: 0)]).map(\.x).min() ?? 0
            let room = max(adam.metrics.bodyWidth * 0.9, -back)
            guard gr.contains(target), gr.contains(target + dir * approachRoom),
                  ar.contains(adam.pos.x - dir * room) || show else { continue }
            // 不是表演时还要"隔着合适的距离"：差不多就是站位要的距离，不用走一大段
            if !show {
                let d = abs(god.pos.x - adam.pos.x)
                guard d > abs(sep) * 0.6, d < abs(sep) + 140, (god.pos.x - adam.pos.x) * dir > 0 else { continue }
            }
            return Plan(god: god, adam: adam, dir: dir)
        }
        return nil
    }

    // MARK: 冷却（彩蛋：很少见）

    /// 下次最早什么时候能再演（存在 UserDefaults，重启也记得；表演不看它）
    private static let nextKey = "creation.nextAt"
    static var ready: Bool { Date().timeIntervalSince1970 >= UserDefaults.standard.double(forKey: nextKey) }
    static func cooldown(hours: ClosedRange<Double>) {
        UserDefaults.standard.set(Date().timeIntervalSince1970 + .random(in: hours) * 3600, forKey: nextKey)
    }

    // MARK: 推进

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let god, let adam else { end(); return }
        if age > 28 { endNote = "超时"; finish(); return }
        // 摆姿势之前（含摆着的时候）两只都得站在同一块平台上；蹿起来以后就不管了
        switch phase {
        case .jolt, .laugh, .done: break
        default:
            guard god.isGrounded, adam.isGrounded, god.support == adam.support else {
                endNote = "有一方离开了平台"
                finish()
                return
            }
        }

        switch phase {
        case .gather:
            // 上帝走到离最终位置再远一点的地方（面朝走的方向，眼睛看着亚当），亚当转过来等着
            adam.facingOverride = dir
            adam.lookOverride = god.headPoint
            god.lookOverride = adam.headPoint
            let target = adam.pos.x + CreationLayout.godX(adam: adam.species, god: god.species, dir: dir) + dir * Self.approachRoom
            if abs(god.pos.x - target) > 2 {
                guard age < 7 else { endNote = "走不到位置"; finish(); return }
                if god.walkArrived { god.walk(to: target, speed: 1) }
                return
            }
            god.stopWalking()
            Social.face(god, adam)
            phase = .look(until: age + 0.9)

        case .look(let until):
            // 互相看一眼
            Social.face(god, adam)
            Social.face(adam, god)
            guard age > until else { return }
            adam.lookOverride = nil
            god.lookOverride = nil
            adam.facingOverride = dir
            god.facingOverride = -dir
            guard adam.playGesture(.intent(.reclineReach)), god.playGesture(.intent(.flyReach)) else {
                endNote = "有一方不会这个姿势"; finish(); return
            }
            // 冷却从真摆出姿势开始算：前面走位、对视时被打断，你一眼都没看到，不该白等 4～8 小时
            CreationSession.cooldown(hours: 4...8)
            // 斗篷从收着开始展开；cloakOn 第一次用之前是 nil，这一帧生成姿势时会按满尺寸画出来闪一下
            if god.props.cloakOn == nil { god.props.cloakOn = 0 }
            god.props.cloak = true
            god.sound(.jump, intensity: 0.3)
            phase = .pose(until: age + 1.25)

        case .pose(let until):
            if age > until { phase = .approach(until: age + 3.2) }

        case .approach(let until):
            // 上帝慢慢飘过来：按两个手尖的实际距离一点点挪（直接挪位置，不走路：走路会把放完的姿势清掉）
            let left = currentGap(adam, god) - CreationLayout.gap
            if left > 0.3 && age < until {
                let nx = god.pos.x - dir * min(left, Self.approachSpeed * CGFloat(dt))
                if god.walkableRange(ctx.world).contains(nx) {
                    god.pos.x = nx
                    return
                }
            }
            phase = .hold(until: age + 1.5)

        case .hold(let until):
            // 停住：整幅画的那一刻
            if age > until { phase = .zap(until: age + 0.9) }

        case .zap(let until):
            guard let z = zapper else { phase = .jolt(until: age); return }
            let other = z === god ? adam : god
            if !zapStarted {
                zapStarted = true
                z.sound(.zap)
                Social.updateRelationship(ctx, adam, god) { $0.affinity += 0.05 }
            }
            // 电光从画它的那只的手尖劈到另一只的手尖（本地坐标），亮度一闪一闪
            let tip = other.species.renderer.anchors(for: other.pose, metrics: other.metrics).hand
            z.props.zapTo = CGPoint(x: other.pos.x + tip.x - z.pos.x, y: other.pos.y + tip.y - z.pos.y)
            z.props.zap = 0.65 + 0.35 * CGFloat(sin(age * 47))
            guard age > until else { return }
            // 被电得往上一蹿：姿势、斗篷、电光一起收掉，各自往后跳一点。直接设反应，不调 react()（会打断会话）
            clearProps()
            for (p, back) in [(adam, -dir), (god, dir)] {
                p.stopGesture()
                p.facingOverride = nil
                p.reaction = Reaction(kind: .surprised, remaining: 0.5)
                p.hop(vy: 260, vx: back * 60)
            }
            phase = .jolt(until: age + 0.7)

        case .jolt(let until):
            // 落地以后晕一下（头上转星星）
            guard age > until else { return }
            guard adam.isGrounded, god.isGrounded else {
                if age > until + 2 { endNote = "被电飞了没落地"; finish() }
                return
            }
            for p in [adam, god] { p.reaction = Reaction(kind: .dizzy, remaining: 1.1) }
            phase = .laugh(until: age + 1.2)

        case .laugh(let until):
            // 晕完了一起笑，冒爱心
            guard age > until else { return }
            if !laughed {
                laughed = true
                Social.face(adam, god)
                Social.face(god, adam)
                adam.playGesture(.intent(.laugh))
                god.playGesture(.intent(.laugh))
                adam.spawnHearts(1)
                god.spawnHearts(1)
                adam.sound(.laugh, intensity: 0.4)
                phase = .laugh(until: age + 1.8)
                return
            }
            endNote = "演完了"
            finish()

        case .done:
            break
        }
    }

    private func clearProps() {
        god?.props.cloak = false
        zapper?.props.zap = 0
        zapper?.props.zapTo = nil
    }

    private func finish() {
        phase = .done
        end()
    }

    override func end() {
        clearProps()
        super.end()
    }
}

extension Behaviors {
    /// 《创造亚当》的候选：两只关系不错、都闲着、站在同一块平台上、隔着合适的距离时，偶尔来一次（彩蛋）。
    /// 分数很低、冷却 4～8 小时（重启也记得），出现 10 分钟以后才有，安静模式不演；性格权重键是 creation
    static func creationCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard !ctx.quiet, pet.age > 600, pet.isGrounded, CreationSession.ready else { return [] }
        var out: [Candidate] = []
        for other in ctx.pets where other.age > 600 && Social.canPair(pet, other, maxDistance: 320) && !Social.recentlyFought(ctx, pet, other) {
            let r = Social.relationship(ctx, pet, other)
            guard r.affinity >= 0.35, r.grudge < 0.25, let plan = CreationSession.plan(pet, other, ctx.world) else { continue }
            out.append(Candidate(key: "creation", score: 0.04 * (0.5 + r.affinity)) {
                StartSessionAction(key: "creation") {
                    // 冷却在真摆出姿势时才扣（见 .look），走位、对视阶段被打断不算一次
                    CreationSession(plan, initiator: pet)
                }
            })
        }
        return out
    }
}
