import AppKit

// 多桌面串门的行为：探头、走进来或缩回去，以及中途切走时退回原来的桌面

/// 两只一起来串门时共用的一点状态（各自的 VisitSpaceAction 都指着它）。
/// 下面那只（lower）拿主意：走进来还是缩回去；上面那只等它的决定。任何一只提前结束（被打断）就标 aborted，另一只下一帧自己收尾
final class VisitPair {
    weak var lower: Pet?
    weak var upper: Pet?
    /// nil 还没决定；true 走进来；false 缩回去
    var enter: Bool?
    /// 走进来时上面那只先跳下来：落地了没有
    var upperLanded = false
    var aborted = false

    init(lower: Pet, upper: Pet) {
        self.lower = lower
        self.upper = upper
    }
}

/// 串门：像从门后面探头一样，从屏幕边（门框）横过身子探出脑袋（`Stance.peekSide`），先探一点、停一下、再探出多一点，
/// 东张西望看鼠标，然后先站好、挥挥手走进来住下，或者缩回门后（回原来的桌面）。
/// 两只一起来时一上一下叠着探头：下面那只在地上，上面那只停在它头顶的高度（门框后的半空），
/// 互相看一眼再一起看鼠标，然后一起走进来（上面那只先跳下来）或一起缩回去。
/// 探头期间宠物被 `pet.perch` 定在门框线上（不受重力、不被夹回屏幕里），任何打断都会清掉它，自然掉下来落地
final class VisitSpaceAction: PetAction {
    let key = "visitSpace"
    enum Role { case solo, lower, upper }
    private enum Phase { case peek, enter, retreat }
    private var phase = Phase.peek
    private var t = 0.0
    /// 走进来的几步：0 等着（叠着的下面那只等上面的先跳下来）→ 1 站好、挥手 → 2 走进来
    private var enterStep = 0
    private var side: CGFloat
    private var edgeX: CGFloat = 0
    private var floorY: CGFloat = 0
    /// 屏幕边到可走范围边的距离（Dock 在侧边时不是 0）：放宽边界时要加上
    private var gap: CGFloat = 0
    /// 从哪个桌面来；调试表演时是 nil，只是走回屏幕里
    private let from: Int?
    /// 全屏 App：只探身子看看，一定缩回去
    private let peekOnly: Bool
    private let role: Role
    private let pair: VisitPair?
    /// 探出去多少（stanceProgress）
    private var progress = 0.0
    /// 东张西望时瞟向的那一点
    private var glance = CGPoint.zero

    init(from: Int? = nil, side: CGFloat? = nil, peekOnly: Bool = false, role: Role = .solo, pair: VisitPair? = nil) {
        self.from = from
        self.side = side ?? 0
        self.peekOnly = peekOnly
        self.role = pair == nil ? .solo : role
        self.pair = pair
    }

    private var partner: Pet? { role == .lower ? pair?.upper : role == .upper ? pair?.lower : nil }
    /// 是两只一起来的
    var inPair: Bool { pair != nil }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let w = ctx.world
        let cursor = NSEvent.mouseLocation
        // 真串门在主屏幕的左右边上（要和相邻空间接得上）；调试表演在鼠标所在的屏幕
        let screen = from != nil ? Spaces.mainFrame : (NSScreen.screens.first { $0.frame.contains(cursor) }?.frame ?? Spaces.mainFrame)
        let b = w.visibleFrame(near: CGPoint(x: screen.midX, y: screen.midY))
        if side == 0 { side = cursor.x < screen.midX ? -1 : 1 }
        let half = pet.metrics.bodyWidth * 0.5
        // 原点压在门框线（屏幕边）上，身子在门框外；上面那只停在下面那只头顶的高度
        // （往屏幕里收半点：正好压在右边缘上时，按位置找屏幕会找到右边接着的另一块显示器）
        edgeX = side < 0 ? screen.minX + 0.5 : screen.maxX - 0.5
        gap = side < 0 ? b.minX - screen.minX : screen.maxX - b.maxX
        // 门框线那里的地面（Dock 在底部、没撑满屏宽时，屏幕边的地面是屏幕底，不是 Dock 顶）
        floorY = w.groundY(atX: edgeX, near: CGPoint(x: screen.midX, y: screen.midY))
        var y = floorY
        if role == .upper, let lower = pair?.lower { y += lower.metrics.peekStackHeight(upper: pet.metrics) }
        let at = CGPoint(x: edgeX, y: y)
        pet.place(at: at)
        pet.perch = at
        pet.stanceOverride = .peekSide
        pet.stanceProgressOverride = 0
        // 松手站到地上时还在门框线上：边界放宽到能站在那里（半个身子在屏幕外）
        pet.edgeSlack = half + gap + 1
        pet.facingOverride = -side
        // 朝向是弹簧：直接转好，不要在门框上转身
        pet.facing.value = -side
        pet.facing.target = -side
        pet.lookOverride = cursor
        glance = CGPoint(x: edgeX - side * 380, y: floorY + 320)
        if Brain.logging {
            let who = role == .solo ? "" : role == .lower ? "（叠着，下面）" : "（叠着，上面）"
            print(String(format: "%8.1f", pet.age), pet.species.id, "来\(peekOnly ? "探身子" : "串门")（\(side < 0 ? "左" : "右")边）\(who)")
            fflush(stdout)
        }
    }

    /// 0…1 的慢起慢停
    private func ease(_ u: Double) -> Double {
        let x = min(1, max(0, u))
        return x * x * (3 - 2 * x)
    }

    /// 探头的进度：0～0.5 秒探出一点（0.35），停一下，1.3～1.9 秒探出多一点（1）。上面那只晚 0.25 秒
    private func peekProgress(_ t: Double) -> Double {
        let u = role == .upper ? t - 0.25 : t
        return 0.35 * ease(u / 0.5) + 0.65 * ease((u - 1.3) / 0.6)
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        let mouse = NSEvent.mouseLocation
        switch phase {
        case .peek:
            // 同伴提前走了（被打断）：自己也收尾
            if pair?.aborted == true || (pair != nil && partner?.isAlive != true) { return false }
            progress = peekProgress(t)
            pet.stanceProgressOverride = progress
            if let q = partner {
                // 叠着：探出来以后先互相看一眼，再一起看鼠标，中间瞟一眼屋里别处
                if t > 2.0 && t < 2.9 {
                    pet.lookOverride = CGPoint(x: q.pos.x - side * 20, y: q.pos.y + q.metrics.eyeHeight)
                } else if t > 3.5 && t < 4.0 {
                    pet.lookOverride = glance
                } else {
                    pet.lookOverride = mouse
                }
                if role == .lower, t > 4.6 {
                    // 下面那只拿主意：胆子大、好奇的走进来住下
                    let cur = (pet.personality.curiosity + q.personality.curiosity) / 2
                    let enter = from == nil || Double.random(in: 0...1) < 0.55 + 0.4 * cur
                    pair?.enter = enter
                    decide(pet, enter: enter)
                } else if role == .upper, let e = pair?.enter {
                    decide(pet, enter: e)
                } else if role == .upper, t > 8 {
                    // 等不到决定（不该发生）：缩回去
                    decide(pet, enter: false)
                }
            } else {
                // 单只：看鼠标 → 瞟一眼屋里别处 → 看一眼地上 → 再看鼠标
                if t > 2.3 && t < 2.9 {
                    pet.lookOverride = glance
                } else if t > 2.9 && t < 3.4 {
                    pet.lookOverride = CGPoint(x: edgeX - side * 200, y: floorY)
                } else {
                    pet.lookOverride = mouse
                }
                if t > 4.2 {
                    // 胆子大、好奇的走进来住下；胆小的看一眼就缩回去。全屏 App 只看看
                    decide(pet, enter: !peekOnly && (from == nil || Double.random(in: 0...1) < 0.55 + 0.4 * pet.personality.curiosity))
                }
            }
            return true

        case .enter:
            switch enterStep {
            case 0:
                // 叠着的下面那只：等上面那只先跳下来落地（最多等 1.5 秒）
                if role == .lower && !(pair?.upperLanded ?? true) && t < 1.5 { return true }
                if role == .upper {
                    // 上面那只：从门框后往屋里跳下来，落在下面那只前面一个身位
                    pet.stanceOverride = nil
                    pet.stanceProgressOverride = nil
                    pet.perch = nil
                    pet.airOwnedByAction = true
                    pet.vel = CGVector(dx: -side * 200, dy: 130)
                    enterStep = 1
                    t = 0
                    return true
                }
                // 先恢复正常站姿（站在门框线上，半个身子还在屏幕外）
                pet.stanceOverride = nil
                pet.stanceProgressOverride = nil
                pet.perch = nil
                enterStep = 1
                t = 0
                return true
            case 1:
                // 落稳了再冲你挥挥手（playGesture 会让它停步，不能边走边挥）
                guard pet.isGrounded || t > 2 else { return true }
                if role == .upper { pair?.upperLanded = true }
                guard t > 0.15 else { return true }
                pet.lookOverride = mouse
                pet.playGesture(.intent(.wave))
                enterStep = 2
                t = 0
                return true
            case 2:
                guard pet.gestureDone || t > 3 else { return true }
                pet.facingOverride = nil
                pet.lookOverride = nil
                // 叠着时上面那只先下来、站在前面，走得更靠里
                let depth: CGFloat = role == .upper ? 3.8 : 2.5
                pet.walk(to: edgeX - side * pet.metrics.bodyWidth * depth, speed: 1)
                enterStep = 3
                t = 0
                return true
            default:
                return !(pet.walkArrived || t > 6)
            }

        case .retreat:
            // 先缩回只露一点（0.5 秒），再整个退到门框后面
            if t < 0.5 {
                pet.stanceProgressOverride = progress * (1 - ease(t / 0.5))
                return true
            }
            pet.stanceProgressOverride = 0
            if var p = pet.perch {
                p.x += side * pet.metrics.bodyWidth * 2.2 * CGFloat(dt)
                pet.perch = p
                return abs(p.x - edgeX) < pet.metrics.bodyWidth * 1.1 && t < 2
            }
            return false
        }
    }

    /// 定下来：走进来，或者缩回去
    private func decide(_ pet: Pet, enter: Bool) {
        t = 0
        if enter {
            phase = .enter
            if Brain.logging { print("    串门：\(pet.name) 走进来住下"); fflush(stdout) }
        } else {
            phase = .retreat
            if Brain.logging { print("    串门：\(pet.name) 缩回去"); fflush(stdout) }
            // 退到屏幕外：边界放得更宽（朝向不变，不在门框上转身）
            pet.edgeSlack = pet.metrics.bodyWidth * 1.5 + gap
            pet.lookOverride = nil
        }
    }

    func stop(_ pet: Pet) {
        let crossing = Spaces.shared.isCrossing(pet)
        let wasPerched = pet.perch != nil
        // 走进来了就住下；缩回去了就回原来的桌面；还在探头时被打断：普通桌面住下，全屏 App 回去
        let stay: Bool? = phase == .enter ? true : phase == .retreat ? false : nil
        // 还没定下来就结束了：告诉同伴，它下一帧自己收尾
        if phase == .peek { pair?.aborted = true }
        pet.resetActionState()   // 清掉定住点和站姿：接下来就是普通的往下掉、落地
        pet.edgeSlack = 0
        if wasPerched && crossing && stay != false {
            // 探头时被打断、要在这里住下：挪进屏幕里往下跳（上面那只多让一个身位，不落到同伴头上），不卡在半空或屏幕外
            let half = pet.metrics.bodyWidth / 2
            let extra = role == .upper ? pet.metrics.bodyWidth * 1.3 : 0
            pet.pos.x = edgeX - side * (half + gap + 1 + extra)
            pet.airOwnedByAction = true
            pet.vel = CGVector(dx: -side * 60, dy: 80)
        } else if wasPerched && stay == false {
            // 缩回去：回到原来的桌面时站在地上（上面那只不从半空掉下来）
            pet.pos.y = floorY + 2
        }
        if Brain.logging {
            print("    串门结束：\(pet.name) \(phase == .enter ? "走进来" : phase == .retreat ? "缩回去" : "被打断")，x=\(Int(pet.pos.x))，离屏幕边 \(Int(abs(pet.pos.x - edgeX)))")
            fflush(stdout)
        }
        if from == nil {
            // 调试表演：缩回去的再走回屏幕里
            return
        }
        Spaces.shared.endVisit(pet, stay: stay)
    }
}

/// 探身子时你切走了：它退回原来的桌面，从屏幕边走回来
final class StepBackInAction: PetAction {
    let key = "stepBackIn"
    /// 在屏幕的哪条边（-1 左、1 右）
    private let edge: CGFloat
    /// 比平时多往里走多远（叠着探头时上面那只走在后面，停得更靠里）
    private let extra: CGFloat
    /// 先站着等多久再走（叠着探头的下面那只让上面那只先走）
    private let delay: Double
    private var t = 0.0
    private var target: CGFloat = 0
    private var walking = false

    init(edge: CGFloat, extra: CGFloat = 0, delay: Double = 0) { self.edge = edge; self.extra = extra; self.delay = delay }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        let m = Spaces.mainFrame
        let b = ctx.world.visibleFrame(near: CGPoint(x: m.midX, y: m.midY))
        let half = pet.metrics.bodyWidth / 2
        pet.facingOverride = -edge
        let d = half * 2.4 + extra
        target = edge > 0 ? b.maxX - d : b.minX + d
        if delay <= 0 { pet.walk(to: target, speed: 0.9); walking = true }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        t += dt
        if !walking {
            if t >= delay { pet.walk(to: target, speed: 0.9); walking = true }
            return true
        }
        return !(pet.walkArrived || t > 5 + delay)
    }

    func stop(_ pet: Pet) {
        pet.resetActionState()
        pet.edgeSlack = 0
        Spaces.shared.endVisit(pet, stay: true)
    }
}
