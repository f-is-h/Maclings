import CoreGraphics
import Foundation

// 分开冷静：吵完、打完还气不过，各自走开待着

// MARK: - 分开冷静

/// 吵完、打完还是气不过：走开的那只气呼呼地走远，背对着对方坐下生闷气；留下的那只冲它跺跺脚，转过身去。
/// 这段时间不和对方搭话（canPair 里算"忙"），气慢慢消掉。
final class CoolOffAction: PetAction {
    let key = "coolOff"
    private weak var other: Pet?
    private let leaving: Bool
    private var t = 0.0
    private var arrived = false
    /// 走开的目标（跺完脚才出发）、出发的时刻
    private var leaveTo: CGFloat?
    private var walkFrom = 0.0
    private let duration = Double.random(in: 10...18)

    init(from other: Pet, leaving: Bool) {
        self.other = other
        self.leaving = leaving
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        if let o = other { Social.face(pet, o) }
        if leaving {
            // 往远离对方的方向走；那边没地方了就往另一边绕开
            let r = pet.walkableRange(ctx.world)
            let away: CGFloat = (other?.pos.x ?? pet.pos.x) <= pet.pos.x ? 1 : -1
            let d = CGFloat.random(in: 220...380)
            var tx = clamp(pet.pos.x + away * d, r.lowerBound + 10, r.upperBound - 10)
            if abs(tx - pet.pos.x) < 120 { tx = clamp(pet.pos.x - away * d, r.lowerBound + 10, r.upperBound - 10) }
            leaveTo = tx
            pet.playGesture(.intent(.angry))
            pet.sound(.angry, intensity: 0.5)
        } else {
            pet.playGesture(.intent(.angry))
        }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if leaving && !arrived {
            // 跺完脚再走开（边跺脚边走会定着滑过去）
            if let tx = leaveTo {
                guard pet.gestureDone || t > 3.2 else { return true }
                leaveTo = nil
                walkFrom = t
                pet.lookOverride = nil
                pet.facingOverride = nil
                pet.walk(to: tx, speed: 1.3)
                return true
            }
            if pet.walkArrived || t - walkFrom > 7 { arrived = true; pet.stopWalking() } else { return true }
        }
        if !leaving && !arrived && pet.gestureDone { arrived = true }
        guard arrived else { return true }
        pet.stanceOverride = .sit
        // 背对着对方生闷气
        if let o = other { pet.facingOverride = o.pos.x >= pet.pos.x ? -1 : 1 }
        pet.lookOverride = nil
        if pet.gestureDone && t < duration - 1 { pet.playGesture(.intent(.sulk)) }
        return t < duration
    }
}

extension Social {
    /// 分开冷静：脾气大的那只走开，另一只冲它跺跺脚，各自待着
    static func coolOff(_ a: Pet, _ b: Pet, _ ctx: BrainContext) {
        let ta = a.memory?.traits.temper ?? 0.3, tb = b.memory?.traits.temper ?? 0.3
        let (leaver, stayer) = ta + .random(in: -0.2...0.2) >= tb ? (a, b) : (b, a)
        leaver.brain.force(CoolOffAction(from: stayer, leaving: true), leaver, ctx)
        stayer.brain.force(CoolOffAction(from: leaver, leaving: false), stayer, ctx)
    }
}
