import CoreGraphics
import Foundation

// 对键盘的反应（数据来自 InputWatcher，需要输入监控权限）：
// 截图比剪刀手走 SystemEvents 的一次性事件；这里是"你在打字时，凑到光标旁边趴着盯着看"。

/// 打字时凑过去看：沿着脚下这层走到光标正下方旁边，坐下，眼睛跟着光标；你停下不打了它就走开
final class WatchTypingAction: PetAction {
    let key = "watchTyping"
    private var t = 0.0
    private var arrived = false
    private var idle = 0.0
    private var nextTick = 1.5

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.systemCooldown(key, 45...120)
        go(pet, ctx)
    }

    private func go(_ pet: Pet, _ ctx: BrainContext) {
        let caret = InputWatcher.shared.caretPoint()
        let r = pet.walkableRange(ctx.world)
        // 站在光标旁边一点（靠近自己这一侧），别正好挡在光标下面
        let side: CGFloat = pet.pos.x < caret.x ? -1 : 1
        let x = min(max(caret.x + side * pet.metrics.bodyWidth * 0.9, r.lowerBound + 10), r.upperBound - 10)
        pet.lookOverride = caret
        pet.walk(to: x, speed: 1.2)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        let typing = InputWatcher.shared.typing
        idle = typing ? 0 : idle + dt
        if idle > 4 { return false }            // 不打了：看够了
        pet.lookOverride = InputWatcher.shared.caretPoint()
        if !arrived {
            if pet.walkArrived || t > 8 {
                arrived = true
                pet.stopWalking()
                pet.stanceOverride = .sit
            }
            return true
        }
        // 盯着看一会儿，然后有样学样：掏出自己的小电脑跟着一起敲；你停一下它也停下来歪头想、恍然大悟
        if pet.gestureDone && pet.stanceOverride == nil { pet.stanceOverride = .sit }   // 敲完电脑坐回去
        nextTick -= dt
        if nextTick <= 0 && pet.gestureDone {
            nextTick = .random(in: 2.5...5)
            let has = { (g: Gesture) in pet.species.renderer.gestures[g] != nil }
            let laptop = Gesture.special("laptop")
            if typing && has(laptop) && Double.random(in: 0...1) < 0.55 {
                // 敲电脑是站着的特写
                pet.stanceOverride = nil
                pet.playGesture(laptop)
            } else if !typing && idle > 1.2 {
                pet.playGesture([.intent(.idea), .intent(.think)].randomElement()!)
            } else {
                pet.playGesture([.intent(.think), .intent(.confused), .intent(.excited)].randomElement()!)
            }
        }
        return t < 40
    }
}

extension WatchTypingAction {
    /// 你开始打字：挑一只闲着、冷却好了的凑过来（不是每次都来，也只来一只）
    static func invite(_ pets: [Pet], _ ctx: BrainContext) {
        guard Double.random(in: 0...1) < 0.7 else { return }
        let free = pets.filter { $0.isAlive && $0.isGrounded && !$0.isSleeping && !$0.isCarried && $0.session == nil
            && $0.props.held == nil && $0.systemReady("watchTyping") && $0.brain.current?.key != "watchTyping" }
        guard let p = free.max(by: { $0.personality.curiosity + .random(in: 0...0.3) < $1.personality.curiosity + .random(in: 0...0.3) })
        else { return }
        if Brain.logging { print("    开始打字：\(p.name) 凑过来看"); fflush(stdout) }
        p.brain.force(WatchTypingAction(), p, ctx)
    }
}

extension Behaviors {
    static func inputCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard pet.isGrounded, pet.props.held == nil, InputWatcher.shared.typing,
              pet.systemReady("watchTyping"), pet.age > 15 else { return [] }
        return [Candidate(key: "watchTyping", score: 0.5 * pet.personality.weight("watchTyping")) { WatchTypingAction() }]
    }
}
