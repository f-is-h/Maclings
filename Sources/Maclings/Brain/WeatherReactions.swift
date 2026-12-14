import CoreGraphics
import Foundation

// 对真实天气的反应。换装（伞、墨镜、围巾）由 Pet.applyWeather 每帧决定，这里只放需要整段动作的：
// 下雪时在旁边堆个雪人；热天偶尔推推墨镜（用通用意图，不会的物种跳过）。

/// 堆雪人（下雪时）：
/// 1. 推着一个雪球往前滚，球越滚越大（球贴在手前面，上面的雪渣跟着转）；
/// 2. 蹲下团一个小雪球当脑袋；
/// 3. 举过头顶（同背同伴一样的 carrying 姿势，脑袋放在 back 挂载点上）；
/// 4. 放到身子上；5. 拍拍打打安上眼睛和鼻子；6. 欢呼、看一会儿，然后化掉。
/// 动作只用通用的走、蹲、举、整段动作，不判断物种；脑袋的位置按挂载点算好写进道具状态。
final class SnowmanAction: PetAction {
    let key = "snowman"
    private var t = 0.0
    private let roll = Double.random(in: 4...5.5)
    private let scoop = 1.2, lift = 1.0, place = 0.7, pat = 1.6
    private let admire = Double.random(in: 4...6)
    private var cheered = false
    private var dir: CGFloat = 1
    /// 身子停在世界里的哪（滚完以后不再跟着宠物动）
    private var baseX: CGFloat = 0
    private var lastX: CGFloat = 0

    private var built: Double { roll + scoop + lift + place + pat }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let r = pet.walkableRange(ctx.world)
        // 往地方大的那边滚，滚 60～90 点（走不到也没关系，原地接着团）
        dir = (r.upperBound - pet.pos.x) >= (pet.pos.x - r.lowerBound) ? 1 : -1
        let dist = CGFloat.random(in: 60...90)
        pet.walk(to: min(r.upperBound, max(r.lowerBound, pet.pos.x + dir * dist)), speed: 0.4)
        lastX = pet.pos.x
        pet.props.snowman = 0
        pet.props.snowmanSpin = 0
        pet.props.snowmanHeadAt = nil
        pet.systemCooldown(key, 300...600)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard pet.isGrounded, Weather.shared.snowing || t > roll else { return false }
        t += dt
        let m = pet.metrics
        let anchors = pet.species.renderer.anchors(for: pet.pose, metrics: m)
        func ease(_ x: Double) -> CGFloat { let u = CGFloat(min(1, max(0, x))); return u * u * (3 - 2 * u) }

        if t < roll {
            // 1. 推着雪球滚：球贴在身子前面，跟着宠物走
            pet.facingOverride = dir
            let v = CGFloat(t / roll) * 0.45
            let r1 = SnowmanShape.radii(v, m).body
            pet.props.snowman = max(0.02, v)
            pet.props.snowmanDX = dir * (m.bodyWidth * 0.5 + r1)
            baseX = pet.pos.x + pet.props.snowmanDX
            pet.props.snowmanSpin += dir * abs(pet.pos.x - lastX) / max(3, r1)
            lastX = pet.pos.x
            return true
        }
        pet.stopWalking()
        pet.facingOverride = dir
        pet.props.snowmanDX = baseX - pet.pos.x
        var k = t - roll
        if k < scoop {
            // 2. 蹲下在脚边团脑袋
            pet.crouchTarget = 0.6
            pet.props.snowman = 0.45 + 0.25 * ease(k / scoop)
            pet.props.snowmanHeadAt = CGPoint(x: dir * m.bodyWidth * 0.2, y: 0)
            return true
        }
        k -= scoop
        let r = SnowmanShape.radii(pet.props.snowman, m)
        let top = CGPoint(x: pet.props.snowmanDX, y: r.body * 2 - r.head * 0.15)
        if k < lift {
            // 3. 举过头顶
            pet.crouchTarget = 1
            pet.stanceOverride = .carrying
            pet.props.snowman = 0.7 + 0.1 * ease(k / lift)
            let from = CGPoint(x: dir * m.bodyWidth * 0.2, y: 0), to = anchors.back
            let u = ease(k / 0.4)
            pet.props.snowmanHeadAt = CGPoint(x: from.x + (to.x - from.x) * u, y: from.y + (to.y - from.y) * u)
            return true
        }
        k -= lift
        if k < place {
            // 4. 放到身子上
            let u = ease(k / place)
            let from = anchors.back
            pet.props.snowmanHeadAt = CGPoint(x: from.x + (top.x - from.x) * u, y: from.y + (top.y - from.y) * u)
            return true
        }
        k -= place
        pet.stanceOverride = nil
        pet.props.snowmanHeadAt = nil
        if k < pat {
            // 5. 拍拍打打，安上眼睛、鼻子、纽扣
            pet.props.snowman = 0.8 + 0.2 * ease(k / pat)
            pet.crouchTarget = Int(k * 5) % 2 == 0 ? 0.8 : 1
            return true
        }
        // 6. 堆好了：欢呼、看一会儿
        pet.crouchTarget = 1
        pet.props.snowman = 1
        if !cheered { cheered = true; pet.playGesture(.intent(.cheer)) }
        return t < built + admire
    }

    func stop(_ pet: Pet) {
        pet.props.snowman = 0
        pet.props.snowmanHeadAt = nil
        pet.props.snowmanSpin = 0
        pet.resetActionState()
    }
}

extension Behaviors {
    static func weatherCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard pet.isGrounded, pet.props.held == nil else { return [] }
        var out: [Candidate] = []
        if Weather.shared.snowing && pet.systemReady("snowman") && pet.age > 20 {
            out.append(Candidate(key: "snowman", score: 0.45 * pet.personality.weight("snowman")) { SnowmanAction() })
        }
        return out
    }
}
