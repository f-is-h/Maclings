import CoreGraphics
import Foundation

/// App 启动、图标在 Dock 里弹跳：站在 Dock 上面的宠物跟着蹦（数据来自 DockWatcher）
enum DockReactions {
    static func appLaunched(iconX: CGFloat?, pets: [Pet], context: () -> BrainContext?) {
        guard DockWatcher.dockAtBottom, let ctx = context(), !ctx.quiet else { return }
        for pet in pets where pet.isAlive && pet.onGround && !pet.isSleeping && !pet.busyForReaction && !pet.doingSomething {
            // 站在 Dock 上才算：读得到 Dock 时看是不是站在 Dock 平台上；读不到时整条底边都按 Dock 算（底边不在 Dock 的屏幕不算）
            if ctx.world.dock != nil {
                guard pet.onDock else { continue }
            } else {
                let b = ctx.world.visibleFrame(near: pet.pos)
                guard abs(pet.pos.y - b.minY) < 4 else { continue }
            }
            let near = iconX.map { abs($0 - pet.pos.x) < 110 } ?? false
            // 离得远的、不知道图标在哪的：只有一半的概率注意到
            guard near || Bool.random() else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 0.05...0.3)) { [weak pet] in
                guard let pet, pet.isAlive, pet.isGrounded, pet.session == nil else { return }
                pet.brain.force(DockBounceAction(iconX: iconX, near: near), pet, ctx)
            }
        }
    }
}

/// 跟着 Dock 图标蹦：就在图标旁边的跟着节奏蹦三下，远的转头看一眼、小跳一下
final class DockBounceAction: PetAction {
    let key = "dockBounce"
    private let iconX: CGFloat?
    private let near: Bool
    private var t = 0.0
    private var hops = 0
    private var nextHop = 0.0

    init(iconX: CGFloat?, near: Bool) {
        self.iconX = iconX
        self.near = near
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.stopWalking()
        if let x = iconX {
            pet.lookOverride = CGPoint(x: x, y: pet.pos.y - 20)
            pet.facingOverride = x >= pet.pos.x ? 1 : -1
        }
        pet.expressionOverride = near ? .happy : .surprised
        nextHop = near ? 0.1 : 0.35
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        let total = near ? 3 : 1
        // Dock 图标大约 0.5 秒一跳
        if hops < total && t >= nextHop && pet.isGrounded {
            pet.hop(vy: near ? 330 : 220, vx: 0)
            hops += 1
            nextHop = t + 0.5
            if hops == 1 { pet.sound(.jump, intensity: 0.3) }
        }
        return hops < total || !pet.isGrounded || t < nextHop + 0.4
    }
}
