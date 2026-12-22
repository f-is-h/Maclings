import CoreGraphics
import Foundation

// 背人：一只跳到另一只头上坐着，被背着走几段

// MARK: - 背人

final class PiggybackSession: PairSession {
    private enum Phase { case approach, hop, ride(legs: Int), off }
    private var phase: Phase = .approach
    var rider: Pet? { a }
    var carrier: Pet? { b }

    init(rider: Pet, carrier: Pet) { super.init(rider, carrier) }

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let r = a, let c = b else { end(); return }
        if age > 40 { r.dismount(fall: false); end(); return }
        switch phase {
        case .approach:
            Social.face(c, r)
            let gap = abs(c.pos.x - r.pos.x)
            if gap > 26 && age < 6 {
                r.walk(to: c.pos.x - (c.pos.x > r.pos.x ? 22 : -22), speed: 1.2)
            } else {
                r.stopWalking()
                r.jump(to: c.mountPoint(sitting: true))
                phase = .hop
            }
        case .hop:
            c.stopWalking()
            if r.support == .mount, r.mount === c {
                // 落在头上了：改成坐着
                r.mountSitting = true
                phase = .ride(legs: .random(in: 3...4))
                r.expressionOverride = .happy
                r.sound(.happy, intensity: 0.6)
                c.lookOverride = nil
                c.facingOverride = nil
            } else if r.support == .air, r.vel.dy <= 0,
                      r.pos.distance(to: c.mountPoint(sitting: true)) < 16 {
                r.mountOn(c, sitting: true)
            } else if r.isGrounded && age > 3 {
                // 没跳上去
                if Brain.logging {
                    let mp = c.mountPoint(sitting: true)
                    print(String(format: "    背人没跳上去：落在 %@ (%.0f, %.0f)，背上的点 (%.0f, %.0f)", "\(r.support)", r.pos.x, r.pos.y, mp.x, mp.y))
                    fflush(stdout)
                }
                r.playGesture(.intent(.sad))
                end()
            }
        case .ride(let legs):
            if !r.isCarried { end(); return }
            if c.walkArrived {
                if legs <= 0 {
                    phase = .off
                    r.hop(vy: 320, vx: (Bool.random() ? 1 : -1) * 140)
                } else {
                    let range = c.walkableRange(ctx.world)
                    let d = CGFloat.random(in: 120...240) * (Bool.random() ? 1 : -1)
                    var tx = clamp(c.pos.x + d, range.lowerBound, range.upperBound)
                    if abs(tx - c.pos.x) < 60 { tx = clamp(c.pos.x - d, range.lowerBound, range.upperBound) }
                    c.walk(to: tx, speed: 0.75)
                    phase = .ride(legs: legs - 1)
                }
            }
        case .off:
            if r.isGrounded {
                r.spawnHearts(1)
                c.spawnHearts(1)
                Social.updateRelationship(ctx, r, c) { $0.affinity += 0.04 }
                end()
            }
        }
    }
}
