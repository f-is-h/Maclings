import CoreGraphics
import Foundation

// 叠罗汉：一只站到另一只头上，看看能不能跳到更高的窗口

// MARK: - 叠罗汉

final class StackSession: PairSession {
    private enum Phase { case approach, climb, onTop(since: Double), leap, done }
    private var phase: Phase = .approach

    init(climber: Pet, base: Pet) { super.init(climber, base) }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let up = a, let base = b else { end(); return }
        if age > 25 { end(); return }
        switch phase {
        case .approach:
            base.stopWalking()
            Social.face(base, up)
            let gap = abs(base.pos.x - up.pos.x)
            if gap > 40 && age < 6 {
                up.walk(to: base.pos.x - (base.pos.x > up.pos.x ? 34 : -34), speed: 1.2)
            } else {
                up.stopWalking()
                up.jump(to: base.headTopWorld)
                phase = .climb
            }
        case .climb:
            if up.support == .mount && up.mount === base {
                phase = .onTop(since: age)
                base.crouchTarget = 0.88
                base.lookOverride = CGPoint(x: base.pos.x, y: base.pos.y + 400)
                up.sound(.happy, intensity: 0.5)
            } else if up.isGrounded && age > 3 {
                up.playGesture(.intent(.sad))
                end()
            }
        case .onTop(let since):
            if up.support != .mount { end(); return }
            if age - since > 1.2 {
                // 站高了，看看能不能跳到更高的窗口
                if let t = Behaviors.jumpTarget(up, ctx.world) {
                    up.jump(to: t)
                    phase = .leap
                    base.playGesture(.intent(.cheer))
                } else {
                    if up.gesture == nil || up.gestureDone { up.playGesture(.intent(.wave)) }
                    if age - since > 4.5 {
                        up.hop(vy: 300, vx: (Bool.random() ? 1 : -1) * 220)
                        phase = .leap
                    }
                }
            }
        case .leap:
            base.crouchTarget = 1
            // 又落回头上了：再跳一次
            if up.support == .mount && up.mount === base {
                up.hop(vy: 300, vx: (Bool.random() ? 1 : -1) * 220)
            }
            if up.isGrounded && up.support != .mount {
                Social.updateRelationship(ctx, up, base) { $0.affinity += 0.03 }
                phase = .done
                end()
            }
        case .done:
            break
        }
    }

    override func end() {
        b?.crouchTarget = 1
        super.end()
    }
}
