import CoreGraphics
import Foundation

/// 宠物之间的碰撞：走路撞上会弹开，被甩飞的撞上另一只会把它撞飞。
final class PetCollisions {
    /// 每一对的冷却，避免一直触发
    private var cooldown: [String: Double] = [:]

    func resolve(_ pets: [Pet], dt: Double) {
        for k in cooldown.keys { cooldown[k]! -= dt }
        for i in pets.indices {
            for j in (i + 1)..<pets.count {
                check(pets[i], pets[j])
            }
        }
    }

    private func key(_ a: Pet, _ b: Pet) -> String { [a.id.uuidString, b.id.uuidString].sorted().joined() }

    private func related(_ a: Pet, _ b: Pet) -> Bool {
        a.mount === b || b.mount === a || a.rider === b || b.rider === a
    }

    private func check(_ a: Pet, _ b: Pet) {
        guard a.isAlive, b.isAlive, !a.hidden, !b.hidden, !a.atHome, !b.atHome, !related(a, b) else { return }
        // 正在一起做事（背人、叠罗汉、打架……）的两只不互相弹开
        if let s = a.session, s === b.session { return }
        // 一起来串门的两只（叠着探头、一起走进来）也不互相弹开
        if Spaces.shared.isCrossing(a) && Spaces.shared.isCrossing(b) { return }
        if a.support == .dragged || b.support == .dragged || a.support == .floating || b.support == .floating { return }
        if a.isClimbing || b.isClimbing { return }
        let k = key(a, b)
        let ready = (cooldown[k] ?? 0) <= 0

        // 空中高速撞上另一只
        // 两只同时扑鼠标，在空中撞成一团
        if a.pouncing && b.pouncing && ready && a.bodyRect.intersects(b.bodyRect) {
            let dir: CGFloat = b.pos.x >= a.pos.x ? 1 : -1
            a.pouncing = false
            b.pouncing = false
            a.vel = CGVector(dx: -dir * 220, dy: 150)
            b.vel = CGVector(dx: dir * 220, dy: 150)
            a.reaction = Reaction(kind: .dizzy, remaining: 1.6)
            b.reaction = Reaction(kind: .dizzy, remaining: 1.6)
            a.sound(.punch, intensity: 0.7)
            b.spawnDust(count: 5)
            a.remember(.collided(with: b.id))
            b.remember(.collided(with: a.id))
            cooldown[k] = 2
            return
        }

        // 只有被甩飞 / 被撞飞的才算"砸过来"，自己跳的不算
        func flying(_ p: Pet) -> Bool { p.support == .air && !p.airOwnedByAction && p.vel.length > 520 }
        let flyer: Pet? = flying(a) ? a : (flying(b) ? b : nil)
        if let f = flyer, ready, a.bodyRect.insetBy(dx: 4, dy: 4).intersects(b.bodyRect.insetBy(dx: 4, dy: 4)) {
            let t = f === a ? b : a
            let v = f.vel
            t.knock(CGVector(dx: v.dx * 0.6, dy: max(260, abs(v.dy) * 0.3)))
            f.vel = CGVector(dx: -v.dx * 0.3, dy: max(v.dy * 0.3, 150))
            let hard = v.length > 1000
            t.react(hard ? .dizzy : .surprised, hard ? 1.8 : 0.8)
            if hard { f.react(.dizzy, 1.4) }
            t.sound(.punch, intensity: hard ? 0.9 : 0.5)
            t.sound(.hurt, intensity: 0.5)
            t.spawnDust(count: 5)
            a.remember(.collided(with: b.id))
            b.remember(.collided(with: a.id))
            cooldown[k] = 1.2
            return
        }

        // 同一高度走着撞上：轻轻弹开
        guard a.isGrounded, b.isGrounded, a.support != .mount, b.support != .mount,
              abs(a.pos.y - b.pos.y) < 6 else { return }
        let minGap = (a.metrics.bodyWidth + b.metrics.bodyWidth) / 2 * 0.72
        let dx = b.pos.x - a.pos.x
        let overlap = minGap - abs(dx)
        guard overlap > 0 else { return }
        let dir: CGFloat = dx >= 0 ? 1 : -1
        a.pos.x -= dir * overlap / 2
        b.pos.x += dir * overlap / 2
        let pushing = abs(a.walkVelocity) > 20 || abs(b.walkVelocity) > 20
        if pushing && ready && a.session == nil && b.session == nil {
            // 迎面撞上：都"啵"地往后弹一下
            a.stopWalking()
            b.stopWalking()
            a.hop(vy: 180, vx: -dir * 90)
            b.hop(vy: 180, vx: dir * 90)
            a.sound(.poke, intensity: 0.4)
            a.remember(.collided(with: b.id))
            b.remember(.collided(with: a.id))
            cooldown[k] = 2.5
        }
    }
}

extension Pet {
    /// 被撞飞
    func knock(_ v: CGVector) {
        if isGrounded { leaveGround(owned: false) }
        rider?.dismount(fall: true)
        vel = v
        brain.cancel(self)
        session?.partnerLeft(self)
    }
}
