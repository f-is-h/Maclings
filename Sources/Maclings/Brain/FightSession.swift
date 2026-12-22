import CoreGraphics
import Foundation

// 打架：走近、真打几个回合、滚成一团、分出胜负

// MARK: - 打架

final class FightSession: PairSession {
    /// 走近 → 先你一拳我一拳真打几个回合 → 越打越乱滚成一团烟尘（往外飞东西）→ 分出胜负
    private enum Phase { case approach, skirmish, brawl(until: Double), after(until: Double) }
    private var phase: Phase = .approach
    private var hitTimer = 0.0
    /// 真打阶段：还剩几个回合、这一回合谁出拳、回合开始 / 出拳的时间、拳头打中没有
    private var rounds = 0
    private var attackerIsA = true
    private var roundStart = 0.0
    private var punchAt: Double?
    private var landed = false

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let a, let b else { end(); return }
        switch phase {
        case .approach:
            a.props.anger = 1
            b.props.anger = 1
            Social.face(a, b)
            Social.face(b, a)
            let gap = abs(b.pos.x - a.pos.x)
            // 不在同一高度（一只在窗口上、一只在地上，或者被拖走了）就打不起来：瞪一眼算了，不隔空打
            if !reachable(a, b) && (age > 1.5 || abs(a.pos.y - b.pos.y) > 40) {
                callOff("够不着对方"); return
            }
            if gap > 34 && age < 4 {
                let mid = (a.pos.x + b.pos.x) / 2
                a.walk(to: mid - (b.pos.x > a.pos.x ? 16 : -16), speed: 1.8)
                b.walk(to: mid + (b.pos.x > a.pos.x ? 16 : -16), speed: 1.8)
            } else {
                // 走了 4 秒还没凑到一起（中间隔着窗口边、走不过去）
                guard gap < 60 else { callOff("走不到一起"); return }
                a.stopWalking()
                b.stopWalking()
                rounds = .random(in: 2...3)
                attackerIsA = Bool.random()
                startRound(a, b)
                phase = .skirmish
            }

        case .skirmish:
            Social.face(a, b)
            Social.face(b, a)
            let atk = attackerIsA ? a : b, def = attackerIsA ? b : a
            guard let punchAt else {
                // 被打退了就先凑过去再出拳（最多追 1.5 秒）
                let gap = abs(b.pos.x - a.pos.x)
                if (gap > 40 && age - roundStart < 1.5) || !atk.isGrounded || !def.isGrounded {
                    if atk.isGrounded && gap > 40 { atk.walk(to: def.pos.x + (atk.pos.x < def.pos.x ? -30 : 30), speed: 2.4) }
                    if age - roundStart > 3 { closeIn(ctx, a, b) }
                    return
                }
                atk.stopWalking()
                _ = atk.playGesture(.intent(.punch))
                self.punchAt = age
                return
            }
            let t = age - punchAt
            if !landed && t > 0.22 {
                landed = true
                atk.stopWalking()
                // 打中：被打的往后弹一下、哎哟一声
                _ = def.playGesture(.intent(.hurt))
                let away: CGFloat = def.pos.x >= atk.pos.x ? 1 : -1
                def.hop(vy: 130, vx: away * 120)
                atk.sound(.punch, intensity: .random(in: 0.6...0.9))
                def.sound(.hurt, intensity: .random(in: 0.5...0.8))
            }
            if t > 1.0 && atk.isGrounded && def.isGrounded {
                rounds -= 1
                if rounds > 0 {
                    // 一般是挨打的还手，偶尔同一只连打
                    if Double.random(in: 0...1) < 0.75 { attackerIsA.toggle() }
                    startRound(a, b)
                } else {
                    closeIn(ctx, a, b)
                }
            }
            // 保险：卡住了也要往下走
            else if t > 3 { closeIn(ctx, a, b) }

        case .brawl(let until):
            hitTimer -= dt
            if hitTimer <= 0 {
                hitTimer = .random(in: 0.16...0.34)
                let p = Bool.random() ? a : b
                p.sound(Bool.random() ? .punch : .hurt, intensity: .random(in: 0.4...0.9))
            }
            if age > until { resolve(ctx, a, b) }

        case .after(let until):
            if age > until {
                end()
                // 打完架背对背生闷气
                SulkSession(a, b).begin(key: "sulk", ctx)
            }
        }
    }

    /// 两只在同一块平台上、高度差不多（走得过去）
    private func reachable(_ a: Pet, _ b: Pet) -> Bool {
        a.isGrounded && b.isGrounded && abs(a.pos.y - b.pos.y) < 30 && a.support == b.support
    }

    /// 滚成一团之前再确认一次挨着：被弹开到别的平台上、被拖走了，就不打了（不然烟尘团画在一只身上，另一只瞬移进去）
    private func closeIn(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
        if reachable(a, b) && abs(a.pos.x - b.pos.x) < 70 { enterCloud(ctx, a, b) } else { callOff("被分开了") }
    }

    /// 打不起来：收起怒气，各自收场（不记打架）
    private func callOff(_ why: String) {
        if Brain.logging { print("    打架：没打起来，\(why)"); fflush(stdout) }
        for p in [a, b] {
            p?.props.anger = 0
            p?.stopWalking()
        }
        endNote = "没打起来：\(why)"
        end()
    }

    private func startRound(_ a: Pet, _ b: Pet) {
        roundStart = age
        punchAt = nil
        landed = false
    }

    /// 打急了，两只滚成一团烟尘
    private func enterCloud(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
                if Brain.logging { print("    打架：滚成一团（真打了 \(String(format: "%.1f", age))s）"); fflush(stdout) }
                a.stopWalking()
                b.stopWalking()
                a.stopGesture()
                b.stopGesture()
                // 钻进烟尘团（怒气符号也收起来：身体藏起来时特效照画，会留在原地）
                a.hidden = true
                b.hidden = true
                a.props.anger = 0
                b.props.anger = 0
                // 烟尘团盖住两只，由画风平滑的那只来画（像素风的画出来边缘太碎）
                let drawer = b.species.renderer.style == .smooth && a.species.renderer.style != .smooth ? b : a
                let other = drawer === a ? b : a
                drawer.props.fightCloud = 1
                drawer.props.fightCloudDX = (other.pos.x - drawer.pos.x) / 2
                drawer.props.fightLimbs = [drawer.species.renderer.limbColor, other.species.renderer.limbColor]
                phase = .brawl(until: age + .random(in: 2.8...4.2))
                Social.updateRelationship(ctx, a, b) { r in
                    r.fights += 1
                    r.lastFight = Date()
                }
    }

    private func resolve(_ ctx: BrainContext, _ a: Pet, _ b: Pet) {
        cleanup()
        func power(_ p: Pet) -> Double {
            .random(in: 0...1) + (p.memory?.traits.boldness ?? 0) * 0.3 + (p.memory?.traits.temper ?? 0.3) * 0.2
        }
        let (winner, loser) = power(a) >= power(b) ? (a, b) : (b, a)
        let dir: CGFloat = loser.pos.x >= winner.pos.x ? 1 : -1
        loser.props.injury = 1
        winner.props.injury = max(winner.props.injury, 0.35)
        loser.hop(vy: 260, vx: dir * 160)
        winner.hop(vy: 200, vx: -dir * 80)
        // 直接设反应，不走 react()：react 会打断当前行为，把打架会话提前结束
        loser.reaction = Reaction(kind: .dizzy, remaining: 1.6)
        loser.sound(.hurt, intensity: 0.8)
        winner.sound(.angry, intensity: 0.6)
        Social.updateRelationship(ctx, a, b) { r in
            r.wins[winner.id.uuidString, default: 0] += 1
            r.grudge += 0.25
            r.affinity -= 0.05
        }
        winner.remember(.fought(with: loser.id, won: true))
        loser.remember(.fought(with: winner.id, won: false))
        phase = .after(until: age + 1.6)
    }

    private func cleanup() {
        for p in [a, b] {
            p?.hidden = false
            p?.props.fightCloud = 0
        }
    }

    override func end() {
        cleanup()
        super.end()
    }
}
