import AppKit

/// 脚下踩着什么
enum Support: Equatable {
    case air
    case floor
    case window(CGWindowID)
    case dragged
    /// 站在 / 坐在另一只宠物身上（对方是 mount）
    case mount
    /// 被鼻涕泡带着飘
    case floating
    /// 贴在屏幕左（-1）/ 右（1）边缘爬
    case wall(CGFloat)
    /// 倒挂在菜单栏下面
    case ceiling
}

struct Needs {
    /// 1 精神饱满，0 困死了
    var energy = Double.random(in: 0.6...1)
    /// 0 不无聊，1 无聊透了
    var boredom = Double.random(in: 0...0.4)
}

enum ReactionKind {
    case dizzy, surprised, petted, grumpy, happy
}

/// 对外界刺激的即时反应，优先级高于正在执行的行为
struct Reaction {
    var kind: ReactionKind
    var remaining: Double
}

/// 一只宠物：物理 + 感知 + 状态 + 姿态计算。
/// 外形由 species.renderer 决定，这里完全不关心长什么样。
final class Pet {
    static let gravity: CGFloat = 2200

    let species: PetSpecies
    /// 长期记忆（快照模式下没有）
    let memory: PetMemory?
    var id: UUID { memory?.id ?? fallbackID }
    private let fallbackID = UUID()
    var name: String { memory?.identity.name ?? species.displayName }
    var metrics: PetMetrics { species.metrics }
    /// 物种默认性格 + 成长带来的变化
    var personality: Personality { memory?.personality(from: species.personality) ?? species.personality }
    private(set) var isAlive = true

    // MARK: 物理
    var pos: CGPoint = .zero
    internal(set) var vel: CGVector = .zero
    var support: Support = .air
    var lastSupportFrame: CGRect?
    private var windowVel: CGVector = .zero
    var timeOnSupport: Double = 0
    var airOwnedByAction = false

    // MARK: 行走
    private var walkTarget: CGFloat?
    private var walkSpeedMul: CGFloat = 1
    private(set) var walkVelocity: CGFloat = 0
    var walkArrived: Bool { walkTarget == nil }

    // MARK: 状态（行为层可写）
    var needs = Needs()
    let brain = Brain()
    var reaction: Reaction?
    var isSleeping = false
    var lookOverride: CGPoint?
    var expressionOverride: Expression?
    var armRaiseTarget: CGFloat = 0
    var armWiggle: CGFloat = 0
    var crouchTarget: CGFloat = 1
    /// 行为指定的站姿（比如坐下）；nil 时由物理状态决定
    var stanceOverride: Stance?
    /// 行为指定的朝向（1 右，-1 左），比如生闷气时背对对方
    var facingOverride: CGFloat?
    /// 身上的道具和状态效果，由各个系统往里写
    var props = PropState()
    /// 正在说的话
    var speech: SpeechState?
    /// 到这个时间之前不主动开口（聊天、邀请、挑衅、跟主人抱怨），免得说个不停
    /// 对电脑状态的反应各自的冷却到期时间
    var systemReadyAt: [String: Date] = [:]
    /// 切到深色模式时戴上睡帽，戴到这个时间（nil 表示不归系统事件管）
    var nightcapUntil: Date?
    /// 你锁屏 / 屏幕睡了：睡着等你回来（睡饱了也不醒）
    var sleepHold = false
    var talkReadyAt = Date().addingTimeInterval(.random(in: 20...60))
    /// 说完一次话后安静一会儿（只会往后推，不会提前）
    func quietDown(_ range: ClosedRange<Double>) {
        talkReadyAt = max(talkReadyAt, Date().addingTimeInterval(.random(in: range)))
    }
    /// 骑在谁身上（support == .mount 时有效），以及是坐着（被背）还是站着（站在头上）
    weak var mount: Pet?
    var mountSitting = false
    /// 谁骑在我身上
    weak var rider: Pet?
    /// 打架时身体藏进烟尘团里
    var hidden = false
    /// 在小组件之家里（整只不画、不接收鼠标、不和同伴互动）。只能通过 leaveHome() 出来
    var atHome = false
    /// 正在爬的是家门下的绳梯：x 是绳梯中心，top 是门的高度
    var ropeX: CGFloat?
    var ropeTop: CGFloat?
    /// 进门、出门时被小组件挡住的那一块（屏幕坐标）：身子在这块里面的部分不画，看起来像钻进门里
    var homeClip: CGRect?
    /// 鼻涕泡
    var bubble = BubbleState()
    /// 鼻涕泡破了摔下来：落地后要懵一下
    var dazedOnLanding = false
    /// 正在进行的双宠互动（对话、打架、背人……），互动对象由行为持有
    weak var session: PairSession?
    /// 体力：爬墙、倒挂时消耗，在地上慢慢恢复。用完就抓不住了
    var stamina: Double = 1
    /// 呼吸起伏的相位（弧度）：每帧按当前快慢累加。不能写成 age × 速率——速率一变（睡着、醒来），
    /// 相位就跳 age × Δ速率，跑得越久跳得越远
    private var breathPhase = 0.0
    /// 爬墙（+ 往上 / - 往下）或倒挂横荡（+ 往右 / - 往左）的速度，由行为设置
    var climbVelocity: CGFloat = 0
    /// 正在打开降落伞往下飘
    var parachuting = false
    /// 少画几帧用的计数（睡着、在家时不用每帧都画）
    private var framesSinceDraw = 0
    private var lastDrawOrigin = CGPoint(x: -1e9, y: -1e9)
    /// 这一趟往下掉已经决定过要不要打开减速道具了（落地、被拿起时清掉）
    var fallRolled = false
    /// 爬的是哪个窗口的侧边（nil 表示屏幕边缘）
    var wallWindow: CGWindowID?
    /// 爬着的窗口边被前面的窗口挡住了多久（挡住一会儿就松手，免得凭空爬）
    var wallCoveredTime = 0.0
    /// 翻上窗口顶的进度（nil 表示没在翻）
    var mantleProgress: Double?
    /// 贴墙爬时一下一下的节奏（见 Pet+Climb.swift）
    var climbMove = ClimbMove()
    /// 扑鼠标扑到一半（两只扑到一起会撞成一团）
    var pouncing = false
    /// 抓着鼠标光标挂着（活泼等级 ≥ 1 的恶作剧，`ChaseCursorAction` 扑上去时抓住）。
    /// 期间窗口不接收鼠标：你照常点东西，它只是挂在光标上
    private(set) var hangingOnCursor = false
    /// 躲在哪个窗口后面（捉迷藏）
    var hideBehind: CGWindowID?
    /// 躲到屏幕边外面时允许走出屏幕多少（捉迷藏）
    var edgeSlack: CGFloat = 0
    /// 多桌面：住在哪个桌面（Spaces 给的编号；nil 表示不分桌面、哪里都在）
    var spaceID: Int?
    /// 行为把宠物定在某一点（门边探头：原点压在屏幕边线上，上面那只停在半空）。
    /// 定着时 support 是 .air，但不受重力、不被夹回屏幕里，站姿取 stanceOverride。
    /// 只由 resetActionState() 和 place() 清掉：任何打断都会自动变回"往下掉、落地"
    var perch: CGPoint?
    /// 行为指定的站姿进度（门边探头探出去多少），nil 时为 0；翻上窗口顶的进度优先
    var stanceProgressOverride: Double?
    /// 上一帧手里拿的东西（换了就重新播"掏出来"）
    var lastHeld: HeldItem?
    /// 被从这个窗口上推下去：飞出它的范围之前不落回去（窗口贴着菜单栏时没法往上弹）
    var noLandOn: CGWindowID?
    /// 脚下的窗口从系统列表里消失了多久（短暂消失不算关掉）
    var windowMissingFor: Double = 0
    /// 等着做的反应（手上的事做完再做），见 PendingReaction
    var pendingReactions: [PendingReaction] = []
    /// 正在边缘保持平衡（这时站得比平时更靠外也不掉）
    var isTeetering = false
    private var lastNewWindowStartle = -99.0
    /// 刚被什么东西吸引了注意（看一眼）
    var noticePoint: CGPoint?
    /// 刚刚被夸 / 被骂带来的心情起伏（慢慢回到 0）
    var moodBoost: Double = 0
    /// 攒着的高频统计，攒够了再记进记忆
    var walkedAccum: Double = 0
    var pettedAccum: Double = 0
    var sleptAccum: Double = 0
    /// 睡觉次数的去抖：连续睡了多久、醒了多久、这一觉记过没有（见 updateMemory）
    var sleepStreak: Double = 0
    var awakeStreak: Double = 0
    var sleepCounted = false
    /// 被甩飞、还没落地：这一趟撞上屏幕边（或飞到另一块屏幕上）就记一次"被甩到屏幕边"
    var thrownFlight = false
    /// 甩出去时所在屏幕的可见区域（多显示器时飞过交界不会反弹，而是换到另一块屏幕）
    var thrownFrame: CGRect?
    /// 正在做的整段动作（挥手、草裙舞……）
    private(set) var gesture: Gesture?
    private(set) var gestureTime = 0.0
    private(set) var gestureDuration = 0.0
    var gestureDone: Bool { gesture == nil || gestureTime >= gestureDuration }
    /// 冷却档整段动作（少见 / 稀有 / 传说）的时间表，有长期记忆时存进档案（见 GestureRarity）
    lazy var gestureSchedule = GestureSchedule(memory: { [weak self] in self?.memory })
    private var greetedAt: [UUID: Double] = [:]
    private weak var noticedPet: Pet?
    private var noticeTimer = 0.0
    private var sleepSmile = 0.0
    private(set) var age: Double = 0

    // MARK: 动画
    private(set) var pose = PetPose()
    var squash = Spring(1, stiffness: 380, damping: 11)
    var tilt = Spring(0, stiffness: 120, damping: 9)
    var facing = Spring(1, stiffness: 220, damping: 20)
    private var arm = Spring(0, stiffness: 160, damping: 14)
    private var turn: CGFloat = 0
    private var moveTime = 0.0
    var sinceLanded = 99.0
    private var lookVec = CGVector.zero
    private var idleGaze: CGPoint?
    private var idleGazeTimer = 0.0
    private var blinkTimer = Double.random(in: 1...4)
    private var blinkProgress: Double = -1
    private var walkPhase: CGFloat = 0
    /// 走路的步子进度（圈数），按走过的距离推进，见 PetMetrics.gaitStep
    private var gaitPhase: CGFloat = 0
    private var walkAmount: CGFloat = 0
    private var dangle: CGFloat = 0
    private var dizzyAmount: CGFloat = 0
    var particles: [Particle] = []
    private var heartTimer = 0.0
    var zzzTimer = 0.0
    private var pettingScore = 0.0

    // MARK: 拖拽
    private var dragOffset = CGVector.zero
    private var dragStartMouse = CGPoint.zero
    private var dragVelocity = CGVector.zero
    private var dragMoved = false

    // MARK: 窗口
    let anchor: CGPoint
    let panel: PetPanel
    let view: PetView
    var onRemove: ((Pet) -> Void)?
    /// 右键菜单里“去睡觉”需要上下文
    var lastContext: BrainContext?

    /// 画布：宠物窗口比身体大很多，留给对话气泡、鼻涕泡、打架烟尘、被背着时耷拉的腿
    static func canvasSize(for m: PetMetrics) -> CGSize {
        CGSize(width: max(300, m.bodyWidth * 4), height: m.height + 210)
    }
    /// 脚底在画布里的位置（下面留 60 点给坐在边上垂下的腿、趴在边上探下去的上身）
    static let feetInCanvas: CGFloat = 60

    init(species: PetSpecies, memory: PetMemory? = nil) {
        self.species = species
        self.memory = memory
        let m = species.metrics
        let size = Pet.canvasSize(for: m)
        anchor = CGPoint(x: size.width / 2, y: Pet.feetInCanvas)
        panel = PetPanel(size: size)
        view = PetView(frame: CGRect(origin: .zero, size: size))
        panel.contentView = view
        view.pet = self
        panel.orderFrontRegardless()
        #if DEBUG
        // 调试：MACLINGS_STAMINA=-1 让宠物一出来就累（负数表示要歇更久才缓过来），看冒汗、喘气用
        if let s = DevEnv.double("MACLINGS_STAMINA") { stamina = s }
        // 调试：MACLINGS_ENERGY=0.2 让宠物一出来就困（看会不会自己去睡觉 / 回家睡）
        if let e = DevEnv.double("MACLINGS_ENERGY") { needs.energy = e }
        #endif
    }

    func remove() {
        // 正在串门（门边探头、走回来）的：先让行为收尾，再结束串门，舞台窗口不留残影
        brain.cancel(self)
        Spaces.shared.endVisit(self, stay: true)
        rider?.dismount(fall: true)
        detachFromMount()
        isAlive = false
        // lastContext.pets 里有自己（自引用），不清掉的话收起来的宠物永远不释放
        lastContext = nil
        panel.orderOut(nil)
        panel.close()
    }

    // MARK: - 常用属性

    /// 站在 Dock 上（Dock 读得到时是一块平台）
    var onDock: Bool { support == .window(WorldModel.dockID) }
    /// 站在"地面这一层"：地上，或者 Dock 上（Dock 读不到时整条底边都是地，读得到时 Dock 那一段是 Dock）。
    /// 需要"在底下、不在窗口上"的行为用它，不要直接比 `.floor`
    var onGround: Bool { support == .floor || onDock }

    var isGrounded: Bool {
        switch support {
        case .floor, .window, .mount: return true
        default: return false
        }
    }

    /// 被背着（坐在同伴身上，被动）
    var isCarried: Bool { support == .mount && mountSitting }

    var headPoint: CGPoint { CGPoint(x: pos.x, y: pos.y + metrics.eyeHeight) }

    var bodyRect: CGRect {
        let w = metrics.bodyWidth * 1.15
        return CGRect(x: pos.x - w / 2, y: pos.y, width: w, height: metrics.height)
    }

    /// 能不能思考新行为（被拎着、在空中、正在反应时不行）
    var canThink: Bool {
        guard isGrounded, !isCarried else { return false }
        if let r = reaction, r.kind != .happy { return false }
        return true
    }

    /// 支撑方式的种类相同（忽略窗口 ID 之类的参数）
    private func sameKind(_ a: Support, _ b: Support) -> Bool {
        switch (a, b) {
        case (.window, .window), (.wall, .wall): return true
        default: return a == b
        }
    }

    func place(at p: CGPoint) {
        // 叫回 / 放到别处：先解除和同伴的一切关系
        hideBehind = nil
        edgeSlack = 0
        perch = nil
        parachuting = false
        if atHome || ropeX != nil { home?.leave(id) }
        atHome = false
        ropeX = nil
        ropeTop = nil
        homeClip = nil
        if isClimbing { support = .air }
        session?.end()
        rider?.dismount(fall: true)
        detachFromMount()
        pos = p
        vel = .zero
        support = .air
        airOwnedByAction = false
        syncWindow(cursor: NSEvent.mouseLocation)
    }

    // MARK: - 每帧更新

    func update(dt: Double, ctx: BrainContext) {
        lastContext = ctx
        age += dt
        let w = ctx.world
        updateNeeds(dt)
        updateReaction(dt)
        if let until = nightcapUntil {
            props.nightcap = Date() < until
            if !props.nightcap { nightcapUntil = nil }
        }
        applyWeather()
        animateWear(dt)
        settleTransientProps(dt)
        recoverStamina(dt)
        moodBoost *= exp(-dt / 60)
        senseCursor(dt, w)
        let before = support
        stepPhysics(CGFloat(dt), w, ctx.pets)
        if Brain.logging && !sameKind(before, support) {
            print(String(format: "%8.1f", age), species.id, "↕︎ \(before) → \(support)")
            fflush(stdout)
        }
        brain.update(self, ctx, dt: dt)
        if (atHome || ropeX != nil) && !(brain.current is GoHomeAction) { leaveHome() }
        updateBubble(dt, w)
        updateMemory(dt, w)
        updateParticles(dt)
        updatePant(dt)
        updatePose(dt, w)
        syncWindow(cursor: w.cursor)
    }

    private func updateNeeds(_ dt: Double) {
        if isSleeping {
            needs.energy = min(1, needs.energy + dt / 35)
        } else {
            let active = abs(walkVelocity) > 1 || support == .air
            // 深夜困得快
            let night = SystemEvents.shared.lateNight ? 1.6 : 1
            needs.energy = max(0, needs.energy - dt / (active ? 220 : 400) * personality.sleepiness * night)
        }
        let relief = brain.current?.boredomRelief ?? 0
        let grow = isSleeping ? -0.01 : 1.0 / 50.0
        needs.boredom = clamp(needs.boredom + dt * grow - dt * relief, 0, 1)
    }

    private func updateReaction(_ dt: Double) {
        noticeTimer = max(0, noticeTimer - dt)
        sleepSmile = max(0, sleepSmile - dt)
        guard var r = reaction else { return }
        r.remaining -= dt
        if r.kind == .petted {
            heartTimer -= dt
            if heartTimer <= 0 {
                heartTimer = 0.35
                spawnHearts(1)
            }
        }
        reaction = r.remaining > 0 ? r : nil
    }

    // MARK: - 感知鼠标

    private func senseCursor(_ dt: Double, _ w: WorldModel) {
        let c = w.cursor
        let speed = w.cursorSpeed
        let over = bodyRect.insetBy(dx: -4, dy: -4).contains(c)

        // 鼠标在身上慢慢来回蹭 = 摸头
        if over && support != .dragged && speed > 15 && speed < 900 {
            pettingScore += dt
        } else {
            pettingScore = max(0, pettingScore - dt * 0.8)
        }
        if pettingScore > 0.45 {
            needs.boredom = max(0, needs.boredom - dt * 0.3)
            if isSleeping {
                // 睡着被摸：不醒，但会在梦里笑
                if sleepSmile <= 0 { spawnHearts(1) }
                sleepSmile = 1.0
            } else if var r = reaction, r.kind == .petted {
                r.remaining = max(r.remaining, 0.8)
                reaction = r
            } else if isGrounded {
                react(.petted, 1.0)
                sound(.petted)
            }
            pettedAccum += dt
        }

        // 新窗口突然弹出来：吓一跳
        if !isSleeping, isGrounded, age - lastNewWindowStartle > 20,
           let nw = w.newWindows.first(where: { $0.frame.insetBy(dx: -220, dy: -220).contains(pos) }) {
            lastNewWindowStartle = age
            if Brain.logging { print("  \(name) 被新窗口吓了一跳"); fflush(stdout) }
            react(.surprised, 0.7)
            sound(.surprised, intensity: 0.5)
            noticePoint = CGPoint(x: nw.frame.midX, y: nw.frame.midY)
        }

        // 主人晃鼠标找光标：附近醒着的宠物会有反应
        if w.cursorShakeAge == 0, !isSleeping, canThink, session == nil, c.distance(to: headPoint) < 900,
           let ctx = lastContext {
            brain.force(CursorShakeReaction(), self, ctx)
        }

        let near = c.distance(to: headPoint)
        if isSleeping && near < 160 && speed > 2000 {
            // 睡觉时鼠标在旁边猛晃：被吵醒，有起床气
            brain.cancel(self)
            react(.grumpy, 1.5)
        } else if !isSleeping && reaction == nil && isGrounded && near < 70 && speed > 2600 {
            // 鼠标突然冲过来：吓一跳
            react(.surprised, 0.7)
            sound(.surprised)
        }
    }

    // MARK: - 反应

    func react(_ kind: ReactionKind, _ duration: Double) {
        reaction = Reaction(kind: kind, remaining: duration)
        switch kind {
        case .dizzy, .surprised, .grumpy, .petted:
            brain.cancel(self)
        case .happy:
            break
        }
        switch kind {
        case .surprised:
            spawnSweat()
            if isGrounded { hop(vy: 280, vx: 0) }
        case .grumpy:
            spawnSweat()
        case .petted:
            heartTimer = 0
            squash.velocity -= 2
        default:
            break
        }
    }

    // MARK: - 物理

    private func stepPhysics(_ dt: CGFloat, _ w: WorldModel, _ pets: [Pet]) {
        let half = metrics.bodyWidth * 0.5
        // 不在墙上了就不在绳梯上；从门里出来、整只都到了门下面，就不用再挡
        if case .wall = support {} else { ropeX = nil; ropeTop = nil }
        if let clip = homeClip, ropeX == nil, !atHome, pos.y + metrics.height * 1.6 < clip.minY { homeClip = nil }
        // 保险：不在空中就不该撑着降落伞（雨伞、草裙……）。正常落地都会收，漏了的路径在这里兜底
        if support != .air && support != .dragged && (parachuting || props.parachute > 0) {
            parachuting = false
            props.parachute = max(0, props.parachute - dt * 4)
        }
        // 甩飞的那一趟不经落地就离开了空中（扒住墙、抓住光标、落到同伴身上……）：不再算
        if support != .air { thrownFlight = false }
        switch support {
        case .dragged:
            let target = w.cursor + dragOffset
            let raw = (target - pos) * (1 / dt)
            dragVelocity = lerp(dragVelocity, raw, smoothing(14, dt))
            pos = target
            vel = dragVelocity

        case .air:
            // 被行为定住（门边探头）：不受重力，原地不动
            if let p = perch {
                pos = p
                vel = .zero
                break
            }
            vel.dy = max(vel.dy - Pet.gravity * dt, -2600)
            maybeOpenFallGear(w)
            stepParachute(dt)
            let prev = pos
            pos.x += vel.dx * dt
            pos.y += vel.dy * dt
            let b = w.visibleFrame(near: CGPoint(x: pos.x, y: max(pos.y, prev.y)))
            // 被推下去：离开那个窗口的范围之前不落回它上面
            if let id = noLandOn, let f = w.liveFrame(of: id), pos.x < f.minX - half * 0.6 || pos.x > f.maxX + half * 0.6 || pos.y < f.maxY - 30 {
                noLandOn = nil
            }
            // 撞墙反弹（行为放宽了屏幕边时照样放宽：从门边探头的地方跳下来、退回去时不会一下被夹进屏幕）
            var hitEdge = false
            if pos.x < b.minX + half - edgeSlack {
                pos.x = b.minX + half - edgeSlack
                // 只算朝着这条边飞过来的（从压着屏幕边的地方往里甩不算）
                hitEdge = vel.dx < 0
                vel.dx = abs(vel.dx) * 0.45
                tilt.velocity += 3
            } else if pos.x > b.maxX - half + edgeSlack {
                pos.x = b.maxX - half + edgeSlack
                hitEdge = vel.dx > 0
                vel.dx = -abs(vel.dx) * 0.45
                tilt.velocity -= 3
            }
            // 撞天花板（菜单栏）
            let top = b.maxY - metrics.height
            if pos.y > top {
                pos.y = top
                if vel.dy > 0 { hitEdge = true }
                vel.dy = -abs(vel.dy) * 0.3
            }
            // 被甩飞的这一趟撞上了屏幕边，或者飞到了另一块屏幕上（和原来那块不重叠；Dock 显隐只改大小，不算）：记一次
            if thrownFlight && (hitEdge || (thrownFrame.map { !$0.intersects(b) } ?? false)) {
                thrownFlight = false
                remember(.thrownIntoEdge)
            }
            // Dock 是实心的一块：从两边低处横着过来撞到侧面就弹开（从上面掉下来由下面的落地检测接住）
            if let d = w.dock(near: pos), pos.y < d.maxY - 1, pos.x > d.minX, pos.x < d.maxX,
               !(prev.x > d.minX && prev.x < d.maxX) {
                let left = prev.x <= d.minX
                pos.x = left ? d.minX : d.maxX
                vel.dx = (left ? -1 : 1) * abs(vel.dx) * 0.45
                tilt.velocity += left ? 3 : -3
            }
            // 落地检测：只在往下掉时检查（单向平台，从下往上可以穿过窗口和同伴）
            if vel.dy <= 0 {
                if let host = landingHost(pets, fromY: prev.y) {
                    mountOn(host, sitting: false)
                } else if let p = w.landingPlatform(x: pos.x, fromY: prev.y, toY: pos.y), p.windowID != noLandOn,
                          // 平台表约 0.1 秒刷新一次：按窗口实时位置再核对，免得刚从边上掉下去又被旧平台接住
                          let lf = w.liveFrame(of: p.windowID), pos.x >= lf.minX - 4, pos.x <= lf.maxX + 4 {
                    land(.window(p.windowID), y: p.y)
                } else if pos.y <= w.groundY(atX: pos.x, near: pos) {
                    // 掉在 Dock 那一段（平台表还没刷新、或者从下面钻进去的）：落在 Dock 上；否则落在地上
                    if let d = w.dock(near: pos), pos.x >= d.minX, pos.x <= d.maxX {
                        land(.window(WorldModel.dockID), y: d.maxY)
                    } else {
                        land(.floor, y: w.groundY(atX: pos.x, near: pos))
                    }
                }
            }

        case .floor:
            let b = w.visibleFrame(near: pos)
            // 刚读到 Dock、脚下正好是 Dock 那一段：算站在 Dock 上
            if let d = w.dock(near: pos), pos.x >= d.minX, pos.x <= d.maxX {
                land(.window(WorldModel.dockID), y: d.maxY)
                return
            }
            let g = w.groundY(atX: pos.x, near: pos)
            if pos.y > g + 2 {
                // 走到了地面更低的另一块屏幕 / 刚读到 Dock，两边的地面其实更低
                fall()
                return
            }
            pos.y = g
            applyWalking(dt, w)
            // Dock 把地面隔成左右两段：贴着 Dock 那一侧不留余量（不钻进 Dock 里）
            let span = w.floorSpan(near: pos)
            let lo = span.lowerBound + half - (span.lowerBound <= b.minX + 1 ? edgeSlack : 0)
            let hi = span.upperBound - half + (span.upperBound >= b.maxX - 1 ? edgeSlack : 0)
            pos.x = lo <= hi ? clamp(pos.x, lo, hi) : (lo + hi) / 2
            timeOnSupport += Double(dt)

        case .window(let id):
            let b = w.visibleFrame(near: pos)
            var live = w.liveFrame(of: id)
            // 切深浅色、App 重绘时窗口会在系统列表里短暂消失一两帧：0.6 秒内按上一帧的位置继续站着，不当成窗口关了
            if live == nil {
                windowMissingFor += Double(dt)
                if windowMissingFor < 0.6, let lf = lastSupportFrame { live = lf }
            } else {
                windowMissingFor = 0
            }
            // 窗口刚缩了一截：脚下只差不到半个身子的，先扒在边上站不稳，不直接掉
            let justShrank = live.map { f in lastSupportFrame.map { $0.width - f.width > 8 } ?? false } ?? false
            let slack: CGFloat = isTeetering || justShrank ? half : 6
            if justShrank, let f = live, !w.stageThumbnails.contains(id), pos.x >= f.minX - half, pos.x <= f.maxX + half {
                pos.x = clamp(pos.x, f.minX, f.maxX)
            }
            guard let f = live,
                  pos.x >= f.minX - slack, pos.x <= f.maxX + slack,
                  f.maxY < b.maxY - 20 else {
                // 窗口关了 / 最小化了 / 被移走了：脚下一空
                if Brain.logging {
                    print(String(format: "  %@ 脚下的窗口没了：x=%.0f 窗口 %@ 余量 %.0f 刚缩小=%d", name, pos.x,
                                 live.map { "\(Int($0.minX))–\(Int($0.maxX))" } ?? "无", slack, justShrank ? 1 : 0))
                    fflush(stdout)
                }
                fall()
                return
            }
            // 台前调度的缩略图换组时会原地变大小：当作脚下的东西没了
            if w.stageThumbnails.contains(id), let last = lastSupportFrame,
               abs(last.width - f.width) > 3 || abs(last.height - f.height) > 3 {
                fall()
                return
            }
            // 窗口突然缩小，自己站到了边上：先手乱挥保持平衡
            if !isTeetering, (pos.x < f.minX + half * 0.3 || pos.x > f.maxX - half * 0.3),
               let last = lastSupportFrame, last.width - f.width > 8, let ctx = lastContext {
                brain.force(TeeterAction(dir: pos.x < f.midX ? -1 : 1), self, ctx)
            }
            if let last = lastSupportFrame {
                // 窗口改大小时宠物留在原地（只有整体移动才跟着走）
                let dx = abs(last.width - f.width) > 1 ? 0 : f.minX - last.minX
                let dy = f.maxY - last.maxY
                windowVel = lerp(windowVel, CGVector(dx: dx / dt, dy: dy / dt), smoothing(20, dt))
                pos.x += dx
                if windowVel.dy < -1100 {
                    // 窗口被猛地往下拉：宠物腾空
                    pos.y = last.maxY
                    leaveGround(owned: false)
                    vel = CGVector(dx: windowVel.dx * 0.3, dy: 0)
                    brain.cancel(self)
                    return
                }
                if abs(windowVel.dx) > 2600 {
                    // 窗口被猛甩：宠物被甩飞
                    leaveGround(owned: false)
                    vel = CGVector(dx: windowVel.dx * 0.45, dy: 350)
                    brain.cancel(self)
                    react(.surprised, 0.6)
                    return
                }
                // 窗口晃动时身体跟着晃
                tilt.velocity -= dx * 0.08
                if dy > 3 { squash.velocity -= dy * 0.15 }
            }
            lastSupportFrame = f
            pos.y = f.maxY - w.topInset(of: id, frame: f, x: pos.x)
            applyWalking(dt, w)
            timeOnSupport += Double(dt)

        case .mount:
            // 跟着脚下的同伴走；同伴被拎走、消失时掉下来
            guard let m = mount, m.isAlive, m.rider === self, m.support != .dragged, m.support != .floating else {
                dismount(fall: true)
                return
            }
            pos = m.mountPoint(sitting: mountSitting)
            vel = m.vel
            // 在同伴身上不能走：走路目标直接算到达，否则"走到边上再跳下去"会一直等
            walkVelocity = 0
            walkTarget = nil
            timeOnSupport += Double(dt)

        case .floating:
            stepFloating(dt, w)

        case .wall(let side):
            stepWall(side, dt, w)

        case .ceiling:
            stepCeiling(dt, w)
        }
    }

    private func applyWalking(_ dt: CGFloat, _ w: WorldModel) {
        guard let target = walkTarget else {
            walkVelocity = 0
            return
        }
        let r = walkableRange(w)
        let tx = clamp(target, r.lowerBound, r.upperBound)
        let d = tx - pos.x
        // 累了、电量低没精神、你在开会（蹑手蹑脚）都走得慢
        let ev = SystemEvents.shared
        let tiredMul: CGFloat = (needs.energy < 0.25 || ev.lowBattery ? 0.6 : 1) * (ev.inMeeting ? 0.6 : 1)
        let speed = personality.walkSpeed * walkSpeedMul * tiredMul
        if abs(d) <= max(1.5, speed * dt) {
            pos.x = tx
            walkTarget = nil
            walkVelocity = 0
        } else {
            let step = (d > 0 ? 1 : -1) * speed * dt
            pos.x += step
            walkVelocity = step / dt
        }
    }

    /// 当前脚下能走的范围（脚底中心的 x）
    /// macOS 窗口顶角的圆角半径（各版本、各种窗口不一样，取个中间值）
    static let windowCorner: CGFloat = 12

    /// 站在窗口顶上时，中心离窗口左右边至少多远：脚的外沿刚好踩在圆角以内
    var windowEdgeInset: CGFloat {
        let reach = metrics.footReach > 0 ? metrics.footReach : metrics.bodyWidth * 0.3
        return max(metrics.bodyWidth * 0.3, Self.windowCorner + reach)
    }

    func walkableRange(_ w: WorldModel) -> ClosedRange<CGFloat> {
        let half = metrics.bodyWidth * 0.5
        var lo: CGFloat
        var hi: CGFloat
        switch support {
        case .window(let id):
            guard let f = w.liveFrame(of: id) else { return pos.x...pos.x }
            // 窗口顶角是圆的：脚要踩在平的那一段上，不然看起来一只脚悬空
            let inset = windowEdgeInset
            lo = f.minX + inset
            hi = f.maxX - inset
            // 优先限制在没被挡住的那一段
            for p in w.platforms where p.windowID == id {
                let off = f.minX - p.windowMinX
                if pos.x >= p.minX + off - 2 && pos.x <= p.maxX + off + 2 {
                    lo = p.minX + off + inset
                    hi = p.maxX + off - inset
                    break
                }
            }
        case .mount, .floating, .dragged, .air, .wall, .ceiling:
            return pos.x...pos.x
        case .floor:
            let b = w.visibleFrame(near: pos)
            let span = w.floorSpan(near: pos)
            lo = span.lowerBound + half - (span.lowerBound <= b.minX + 1 ? edgeSlack : 0)
            hi = span.upperBound - half + (span.upperBound >= b.maxX - 1 ? edgeSlack : 0)
        }
        return lo <= hi ? lo...hi : pos.x...pos.x
    }

    private func land(_ s: Support, y: CGFloat) {
        let impact = -vel.dy
        let wasOwned = airOwnedByAction
        pos.y = y
        vel = .zero
        support = s
        lastSupportFrame = nil
        windowVel = .zero
        timeOnSupport = 0
        airOwnedByAction = false
        sinceLanded = 0
        // 落地压扁，冲击越大压得越扁
        squash.value = 1 - min(0.42, impact / 2600)
        squash.velocity = 0
        if impact > 450 { spawnDust(count: impact > 1200 ? 7 : 4) }
        if impact > 1600 && !wasOwned {
            react(.dizzy, 2.4)
            remember(.knockedDizzy)
            sound(.heavyLand)
        } else if impact > 300 {
            sound(.land, intensity: Double(min(1, impact / 1600)))
        }
        finishFall()
        if case .window(let id) = s, let app = lastContext?.world.windows.first(where: { $0.id == id })?.owner {
            remember(.visitedApp(app))
        }
    }

    /// 落下来以后的收尾（落在地上、窗口上、同伴头上都走这里）：收起降落伞类的道具、清掉下落中的状态
    func finishFall() {
        fallRolled = false
        thrownFlight = false
        if parachuting || props.parachute > 0 {
            parachuting = false
            props.parachute = 0
            sound(.land, intensity: 0.2)
        }
        pouncing = false
        if dazedOnLanding {
            // 鼻涕泡破了摔下来：懵
            dazedOnLanding = false
            react(.dizzy, 1.6)
        }
    }

    func leaveGround(owned: Bool) {
        detachFromMount()
        // 自己被拎走 / 掉下去时，背上的同伴也掉下来；自己跳起来时背上的同伴跟着
        if !owned { rider?.dismount(fall: true) }
        support = .air
        lastSupportFrame = nil
        timeOnSupport = 0
        airOwnedByAction = owned
        walkVelocity = 0
    }

    func fall() {
        let wv = walkVelocity
        leaveGround(owned: false)
        vel = CGVector(dx: wv * 0.6, dy: 0)
        brain.cancel(self)
    }

    // MARK: - 给行为层用的动作

    func walk(to x: CGFloat, speed: CGFloat = 1) {
        walkTarget = x
        walkSpeedMul = speed
        // 放完的整段动作不再留着：绘制器只要 gesture 有值就画它，留着会定在最后一帧滑过去
        if gesture != nil && gestureDone { gesture = nil }
    }

    func stopWalking() {
        walkTarget = nil
        walkVelocity = 0
    }

    /// 原地起跳
    func hop(vy: CGFloat, vx: CGFloat) {
        if isGrounded { leaveGround(owned: true) }
        vel = CGVector(dx: vx, dy: vy)
        squash.value = 1.18
    }

    /// 抛物线跳到目标点
    func jump(to target: CGPoint) {
        let g = Pet.gravity
        let apex = max(target.y, pos.y) + 50
        memory?.noteJump(height: Double(apex - pos.y))
        let vy = sqrt(2 * g * (apex - pos.y))
        let t = vy / g + sqrt(2 * (apex - target.y) / g)
        leaveGround(owned: true)
        vel = CGVector(dx: (target.x - pos.x) / t, dy: vy)
        squash.value = 1.25
    }

    /// 做一段整段动作；这个物种不会就返回 false
    @discardableResult
    func playGesture(_ g: Gesture) -> Bool {
        guard let range = species.renderer.gestures[g] else { return false }
        // 调试：整段动作取消了正在走的路（"先 walk 再 playGesture" 的写法，走路不会发生）
        if Brain.logging && walkTarget != nil {
            print(String(format: "%8.1f", age), species.id, "⚠️ 做 \(g.name) 取消了走路（\(brain.current?.key ?? "-")）")
            fflush(stdout)
        }
        stopWalking()
        gesture = g
        gestureTime = 0
        gestureDuration = Double.random(in: range)
        noteGestureStarted(g)
        // 档案计数（按动作名）：只累加内存里的统计，随 30 秒一次的快照存盘，不会每次都写盘
        memory?.noteGesture(g.name)
        return true
    }

    /// 开始做整段动作：冷却档的记下时间、抽下一次；登记过档位的记进运行日志。
    /// 不管是闲置、模仿还是别的行为触发的都算
    func noteGestureStarted(_ g: Gesture, now: Date = Date()) {
        guard let tier = GestureRarity.table[g.name] else { return }
        if tier.hasCooldown {
            gestureSchedule.noteStarted(g.name, tier, weight: personality.weight("gesture." + g.name), now: now)
        }
        RunLog.noteGesture(species: species.id, name: g.name, tier: tier)
    }

    func stopGesture() { gesture = nil }

    /// 行为结束时清理它留下的临时状态
    func resetActionState() {
        leaveHome()
        gesture = nil
        stopWalking()
        lookOverride = nil
        expressionOverride = nil
        armRaiseTarget = 0
        armWiggle = 0
        crouchTarget = 1
        isSleeping = false
        stanceOverride = nil
        stanceProgressOverride = nil
        perch = nil
        facingOverride = nil
        climbVelocity = 0
        // 行为结束时还挂在墙上 / 天花板上 / 光标上：松手
        if isClimbing { letGo() }
        releaseCursor()
        speech = nil
        props.held = nil
    }

    func canGreet(_ other: Pet) -> Bool {
        age - (greetedAt[other.id] ?? -999) > 40
    }

    func markGreeted(_ other: Pet) { greetedAt[other.id] = age }

    /// 有人走过来了：转头看它
    func notice(_ other: Pet) {
        noticedPet = other
        noticeTimer = 3
    }

    func respondToGreeting(from other: Pet) {
        notice(other)
        guard !isSleeping, support != .dragged else { return }
        react(.happy, 1.2)
        if isGrounded { hop(vy: 260, vx: 0) }
        spawnHearts(1)
    }

    // MARK: - 抓着光标挂着

    /// 伸手抓住光标：之后跟着光标走（用拖拽的物理和姿势），头顶贴着光标尖
    func grabCursor() {
        let top = species.renderer.anchors(for: pose, metrics: metrics).headTop
        dragOffset = CGVector(dx: -top.x, dy: -(top.y + 2))
        dragVelocity = .zero
        dragMoved = false
        pouncing = false
        parachuting = false
        props.parachute = 0
        lastSupportFrame = nil
        support = .dragged
        hangingOnCursor = true
    }

    /// 松手：按光标最近的速度甩出去。
    /// 是它自己扑上去抓的，不算"被拎起 / 被甩 / 摔晕"：不记进成长记录，落地按自己跳的算（不摔晕，也不影响对主人的信任）
    func releaseCursor() {
        guard hangingOnCursor else { return }
        hangingOnCursor = false
        support = .air
        airOwnedByAction = true
        vel = (dragVelocity * 0.6).clamped(to: 1400)
    }

    /// 光标最近的移动速度（点/秒），挂着时用来判断是不是被甩了
    var hangSpeed: CGFloat { dragVelocity.length }

    // MARK: - 鼠标操作（来自 PetView）

    func mouseDown() {
        if support == .floating {
            // 点一下飘着的鼻涕泡：啪
            popBubble()
            return
        }
        dragStartMouse = NSEvent.mouseLocation
        dragOffset = pos - dragStartMouse
        dragMoved = false
    }

    func mouseDragged() {
        guard !dragMoved, NSEvent.mouseLocation.distance(to: dragStartMouse) > 4 else { return }
        dragMoved = true
        brain.cancel(self)
        isSleeping = false
        stopWalking()
        detachFromMount()
        rider?.dismount(fall: true)
        session?.partnerLeft(self)
        hideBehind = nil
        parachuting = false
        fallRolled = false
        thrownFlight = false
        support = .dragged
        remember(.pickedUp)
        sound(.surprised, intensity: 0.4)
        lastSupportFrame = nil
        dragVelocity = .zero
        reaction = Reaction(kind: .surprised, remaining: 0.5)
    }

    func mouseUp() {
        if dragMoved {
            // 松手：按拖动速度甩出去
            support = .air
            airOwnedByAction = false
            // 松手速度打六折、封顶 1600：飞得慢一点，能看清它在空中的样子
            vel = (dragVelocity * 0.6).clamped(to: 1600)
            dragMoved = false
            // 轻轻放在窗口侧边旁边：自己伸手扒住
            if vel.length < 350, grabWindowSideIfNear() { return }
            if vel.length > 500 {
                thrownFlight = true
                thrownFrame = lastContext?.world.visibleFrame(near: pos)
                remember(.thrown(speed: Double(vel.length)))
                sound(.jump, intensity: 0.8)
            }
        } else if isSleeping {
            brain.cancel(self)
            react(.grumpy, 1.3)
            sound(.grumpy)
        } else {
            // 戳一下：开心地蹦起来
            hop(vy: 420, vx: 0)
            react(.happy, 0.8)
            if Bool.random() { spawnHearts(1) }
            remember(.poked)
            sound(.poke)
        }
    }

    // MARK: - 特效

    func spawnHearts(_ count: Int) {
        for _ in 0..<count {
            particles.append(Particle(kind: .heart,
                                      pos: CGPoint(x: .random(in: -12...12), y: metrics.height * 0.9),
                                      vel: CGVector(dx: .random(in: -20...20), dy: 45),
                                      life: 1.2, size: 7))
        }
    }

    func spawnDust(count: Int) {
        for i in 0..<count {
            let side: CGFloat = i % 2 == 0 ? 1 : -1
            particles.append(Particle(kind: .dust,
                                      pos: CGPoint(x: side * .random(in: 4...metrics.bodyWidth * 0.45), y: 3),
                                      vel: CGVector(dx: side * .random(in: 40...120), dy: .random(in: 10...40)),
                                      life: 0.5, size: .random(in: 4...7)))
        }
    }

    func spawnSweat() {
        let side: CGFloat = facing.target
        particles.append(Particle(kind: .sweat,
                                  pos: CGPoint(x: side * metrics.bodyWidth * 0.45, y: metrics.height * 0.9),
                                  vel: CGVector(dx: side * 25, dy: 20),
                                  life: 0.7, size: 3.5))
    }

    private func updateParticles(_ dt: Double) {
        if isSleeping {
            zzzTimer -= dt
            if zzzTimer <= 0 {
                zzzTimer = 0.95
                let side: CGFloat = facing.target
                particles.append(Particle(kind: .zzz,
                                          pos: CGPoint(x: side * metrics.bodyWidth * 0.3, y: metrics.height * 0.95),
                                          vel: CGVector(dx: side * 12, dy: 22),
                                          life: 2.2, size: .random(in: 9...12)))
            }
        }
        let fdt = CGFloat(dt)
        for i in particles.indices {
            particles[i].age += dt
            particles[i].pos = particles[i].pos + particles[i].vel * fdt
            if particles[i].kind == .dust { particles[i].vel = particles[i].vel * 0.9 }
            if particles[i].kind == .sweat { particles[i].vel.dy -= 120 * fdt }
        }
        particles.removeAll { $0.age >= $0.life }
    }

    // MARK: - 姿态

    private func updatePose(_ dtD: Double, _ w: WorldModel) {
        let dt = CGFloat(dtD)

        // 挤压回弹 + 呼吸
        squash.target = crouchTarget
        squash.step(dt)

        // 倾斜
        switch support {
        case .dragged:
            tilt.target = clamp(-vel.dx * 0.0004, -0.6, 0.6) + CGFloat(sin(age * 3)) * 0.05
        case .air:
            tilt.target = clamp(-vel.dx * 0.00015, -0.3, 0.3)
        default:
            tilt.target = reaction?.kind == .dizzy ? CGFloat(sin(age * 6)) * 0.18 : 0
        }
        tilt.step(dt)

        if gesture != nil {
            let t0 = gestureTime
            gestureTime += dtD
            // 弹电吉他：只在第一段开头放一小句扫弦（和画面同一套拍子，见 GuitarRiff；每段都响太吵）
            if gesture == GuitarRiff.gesture, !gestureDone, let s = GuitarRiff.sectionStart(from: t0, to: gestureTime), s.count == 0 {
                sound(.guitar, intensity: 0.4)
            }
        }
        // 走着走着动作放完了：清掉，换回走路的样子（walk 里也清，这里管"边走边放、放完还在走"）
        if gesture != nil && gestureDone && walkTarget != nil { gesture = nil }
        sinceLanded += dtD

        // 走路（爬墙、倒挂横荡也算在动）
        let moving = abs(walkVelocity) > 5 && isGrounded
        let climbing = isClimbing && abs(climbVelocity) > 1
        moveTime = (moving || climbing) ? moveTime + dtD : 0
        walkAmount = lerp(walkAmount, moving ? 1 : 0, smoothing(10, dt))
        walkPhase += abs(walkVelocity) * dt * 0.16
        // 步子按走过的距离推进（不按时间）：速度怎么变，着地的脚都钉在地上
        if moving && metrics.gaitStep > 0 {
            let v = abs(walkVelocity)
            gaitPhase = (gaitPhase + v * dt / (2 * metrics.gaitStepLength(at: v))).truncatingRemainder(dividingBy: 1)
        }
        let dangling = support == .dragged || support == .air || support == .floating || isCarried
        dangle = lerp(dangle, dangling ? 1 : 0, smoothing(12, dt))
        dizzyAmount = lerp(dizzyAmount, reaction?.kind == .dizzy ? 1 : 0, smoothing(6, dt))

        // 手
        var armTarget = armRaiseTarget
        if support == .dragged { armTarget += 0.8 }
        if reaction?.kind == .surprised { armTarget = 1 }
        arm.target = min(armTarget, 1.2)
        arm.step(dt)
        let wiggle = support == .dragged ? 0.7 : armWiggle

        // 眨眼（偶尔连眨两下）
        blinkTimer -= dtD
        if blinkTimer <= 0 {
            blinkProgress = 0
            blinkTimer = Double.random(in: 0...1) < 0.2 ? 0.28 : .random(in: 1.8...5.5)
        }
        var eyeOpen: CGFloat = 1
        if blinkProgress >= 0 {
            blinkProgress += dtD / 0.16
            if blinkProgress >= 1 {
                blinkProgress = -1
            } else {
                eyeOpen = CGFloat(abs(blinkProgress * 2 - 1))
            }
        }

        // 视线
        let gaze = gazePoint(dtD, w)
        let watching = !isSleeping && (lookOverride != nil || (noticeTimer > 0 && noticedPet != nil)
            || w.cursor.distance(to: headPoint) < 280 && w.cursorStillTime < 4)
        var desired = CGVector.zero
        if let g = gaze {
            let d = g - headPoint
            let len = max(d.length, 1)
            let s = min(1, len / 160)
            desired = CGVector(dx: d.dx / len * s, dy: d.dy / len * s)
        }
        lookVec = lerp(lookVec, desired, smoothing(10, dt))

        // 朝向：贴墙时朝墙 > 行为指定 > 走路时看路 > 站着时看目标（有死区，避免来回翻）
        if case .wall(let side) = support {
            facing.target = side
        } else if support == .ceiling, abs(climbVelocity) > 1 {
            facing.target = climbVelocity > 0 ? 1 : -1
        } else if let f = facingOverride {
            facing.target = f
        } else if moving {
            facing.target = walkVelocity > 0 ? 1 : -1
        } else if let g = gaze, !isSleeping, isGrounded {
            if g.x > pos.x + 60 { facing.target = 1 } else if g.x < pos.x - 60 { facing.target = -1 }
        } else if support == .air, abs(vel.dx) > 50 {
            facing.target = vel.dx > 0 ? 1 : -1
        }
        facing.step(dt)

        // 侧身：走路或横向飞行时侧过身，站定时转回正面
        let sideways = moving || (support == .air && abs(vel.dx) > 80)
        turn = lerp(turn, sideways ? 1 : 0, smoothing(sideways ? 9 : 6, dt))

        // 表情
        var expr: Expression = .normal
        if let r = reaction {
            switch r.kind {
            case .dizzy: expr = .dizzy
            case .surprised: expr = .surprised
            case .petted, .happy: expr = .happy
            case .grumpy: expr = .sleepy
            }
        } else if isSleeping {
            expr = sleepSmile > 0 ? .happy : .sleeping
        } else if support == .dragged && !hangingOnCursor {
            expr = vel.length > 900 ? .surprised : .normal
        } else if let e = expressionOverride {
            expr = e
        } else if needs.energy < 0.2 {
            expr = .sleepy
        }

        // 呼吸：睡觉时更慢更深
        let breathRate = isSleeping ? 1.4 : 2.2
        let breathAmp: CGFloat = isSleeping ? 0.035 : 0.015
        breathPhase = (breathPhase + dt * breathRate).truncatingRemainder(dividingBy: 2 * .pi)
        let breath = 1 + CGFloat(sin(breathPhase)) * breathAmp
        let sy = clamp(squash.value, 0.5, 1.5) * breath
        let sx = 1 + (1 - squash.value) * 0.8

        pose = PetPose(
            facing: facing.value,
            // 转身经过正面时侧身程度跟着归零，像真的转过来
            turn: min(turn, abs(facing.value)),
            scaleX: sx,
            scaleY: sy,
            tilt: tilt.value,
            lift: abs(sin(walkPhase)) * 1.5 * walkAmount,
            walkPhase: walkPhase,
            walkAmount: walkAmount,
            look: lookVec,
            eyeOpen: eyeOpen,
            expression: expr,
            armRaise: arm.value,
            armWiggle: wiggle,
            dangle: dangle,
            dizzy: dizzyAmount,
            grounded: isGrounded,
            time: age,
            gesture: gesture,
            gestureTime: gestureTime,
            gestureDuration: gestureDuration,
            dragged: support == .dragged,
            velocity: vel,
            moveSpeed: moving ? abs(walkVelocity) : (climbing ? abs(climbVelocity) : 0),
            moveTime: moveTime,
            sinceLanded: isGrounded ? sinceLanded : 99,
            crouch: crouchTarget,
            watching: watching,
            props: props,
            speech: speech
        )
        pose.stance = currentStance(moving: moving)
        pose.stanceProgress = CGFloat(mantleProgress ?? stanceProgressOverride ?? 0)
        pose.gaitPhase = gaitPhase
        // 窗口边和屏幕边缘用同一套攀岩姿势（四条腿交替、Codex 腿长统一）；旧的"抱着边爬"手长腿短，不再用
        pose.climbHug = wallWindow != nil   // 爬的是窗口边：姿势和屏幕边一样，Clawd 的手伸进窗口那一侧
        if case .wall = support, mantleProgress == nil { fillClimbPose(&pose) }
        pose.grounded = isGrounded
        pose.hidden = hidden
        // 飞来伸手（《创造亚当》）时身子悬在空中，脚下没有贴着边的那条影子
        // 门边探头：身子藏在门框外，脚下不画影子
        pose.castsShadow = support != .mount && gesture != .intent(.flyReach) && pose.stance != .peekSide
        if case .window(let id) = support, w.stageThumbnails.contains(id), let f = w.liveFrame(of: id) {
            pose.groundSlope = (w.topInset(of: id, frame: f, x: pos.x - 10) - w.topInset(of: id, frame: f, x: pos.x + 10)) / 20
        }
        if let id = hideBehind, onGround, let f = w.liveFrame(of: id) {
            pose.occluders = [f.offsetBy(dx: -pos.x, dy: -pos.y)]
        }
        if let clip = homeClip { pose.occluders.append(clip.offsetBy(dx: -pos.x, dy: -pos.y)) }
    }

    /// 由物理状态和行为指定推出站姿
    private func currentStance(moving: Bool) -> Stance {
        switch support {
        case .dragged: return .dragged
        case .air: return perch != nil ? (stanceOverride ?? .stand) : .air
        case .floating: return .floating
        case .wall: return mantleProgress != nil ? .mantle : .climb
        case .ceiling: return .hang
        case .mount: if mountSitting { return .carried }
        default: break
        }
        if let s = stanceOverride { return s }
        if let r = rider, r.isCarried, !moving { return .carrying }
        if let r = rider, r.isCarried, moving { return .carrying }
        return moving ? .walk : .stand
    }

    /// 现在该看哪里
    private func gazePoint(_ dt: Double, _ w: WorldModel) -> CGPoint? {
        if isSleeping { return nil }
        if reaction?.kind == .petted {
            // 被摸时抬头享受
            return CGPoint(x: pos.x + facing.target * 20, y: pos.y + 400)
        }
        if let o = lookOverride { return o }
        if let n = noticePoint, age - lastNewWindowStartle < 2.5 { return n }
        if noticeTimer > 0, let other = noticedPet, other.isAlive { return other.headPoint }
        if w.cursor.distance(to: headPoint) < 650 && w.cursorStillTime < 4 { return w.cursor }
        idleGazeTimer -= dt
        if idleGazeTimer <= 0 || idleGaze == nil {
            idleGaze = CGPoint(x: pos.x + .random(in: -300...300), y: pos.y + .random(in: -50...200))
            idleGazeTimer = .random(in: 1.5...4)
        }
        return idleGaze
    }

    // MARK: - 同步窗口

    static let aboveDockLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)

    private func syncWindow(cursor: CGPoint) {
        panel.setFrameOrigin(NSPoint(x: pos.x - anchor.x, y: pos.y - anchor.y))
        // Dock 在普通浮动窗口上面（第 20 层）：宠物身子碰到 Dock 那一块时抬到 Dock 上面一层，
        // 不然坐在 Dock 边上垂下来的腿、贴着 Dock 走的身子会被 Dock 盖住。离开就放回原来的层（不压着菜单、档案窗口这些）
        let nearDock = lastContext?.world.dock.map { $0.insetBy(dx: -metrics.bodyWidth, dy: 0).intersects(bodyRect.insetBy(dx: 0, dy: -40)) } ?? false
        let level: NSWindow.Level = nearDock ? Pet.aboveDockLevel : .floating
        if panel.level != level { panel.level = level }
        // 只有鼠标在身上时才接收点击，其余区域点击穿透到下面的窗口
        // 躲在窗口后面的部分不接收点击（让给前面的窗口）
        let hidden = pose.occluders.contains { $0.offsetBy(dx: pos.x, dy: pos.y).contains(cursor) }
        let hot = !hangingOnCursor && !atHome && (support == .dragged || (bodyRect.insetBy(dx: -6, dy: -6).contains(cursor) && !hidden))
        if panel.ignoresMouseEvents == hot { panel.ignoresMouseEvents = !hot }
        // 睡着时每秒画 15 次就够（呼吸、Zz 都是慢动作）；在家里整只不画，偶尔刷一下就行。被拎着、在动的照常每帧画
        // 醒着原地不动（窗口位置没变）：每秒画 30 次就够，原版动画本身最多每秒十几帧。
        // 窗口一挪就每帧画：像素感的格子按屏幕对齐，位置变了这一帧必须重画，不然身子会和窗口错开半格抖
        framesSinceDraw += 1
        let origin = panel.frame.origin
        let moved = origin != lastDrawOrigin
        let every = atHome ? 30 : moved || support == .dragged ? 1 : isSleeping && vel == .zero ? 4 : 2
        // 屏幕睡了 / 锁着：不画（攒着的帧数让屏幕一亮就马上补画一次）
        if framesSinceDraw >= every && !Pacing.unseen {
            framesSinceDraw = 0
            lastDrawOrigin = origin
            view.needsDisplay = true
        }
    }
}

// MARK: - 天气换装

extension Pet {
    /// 每帧按真实天气换装。道具层只读 props，这里不判断物种
    /// 临时外观（生气、泡沫、湿身）由设置它的行为每帧维持；没人维持了（行为结束、被打断、睡着、被拎走）就自己慢慢消掉，
    /// 不会因为某条收尾路径漏了清理就一直挂着
    private func settleTransientProps(_ dt: Double) {
        let fighting = session is FightSession || (session as? ChatSession)?.quarrel == true || brain.current?.key == "pushedAngry"
        if !fighting { props.anger = max(0, props.anger - CGFloat(dt * 0.18)) }
        // 《创造亚当》的斗篷和电光：不在这个会话里就收起来（会话自己也会收，这里兜底）
        if !(session is CreationSession) {
            props.cloak = false
            props.zap = max(0, props.zap - CGFloat(dt * 4))
            if props.zap == 0 { props.zapTo = nil }
        }
        if !(brain.current is BathAction) {
            props.bathFoam = max(0, props.bathFoam - CGFloat(dt * 1.2))
            props.wet = max(0, props.wet - CGFloat(dt * 0.35))
        }
    }

    func applyWeather() {
        props.handColor = species.renderer.limbColor
        let wx = Weather.shared
        props.sunglasses = wx.sunny && !isSleeping
        props.scarf = wx.cold
        props.snowfall = wx.snowing ? 1 : 0
        // 举伞只在站着、走着、手空着的时候（降落伞、攀爬、被拎着、睡觉都不举）
        props.umbrellaUp = wx.raining && isGrounded && !isSleeping && props.held == nil
            && props.parachute < 0.01 && !isClimbing && gesture == nil
    }
}

// MARK: - 戴上 / 收起的过程

extension Pet {
    /// 帽子、墨镜、围巾、伞：开关一变，不是一下子出现，而是先掏出来再戴上（约 1 秒），摘下来倒着走（约 0.6 秒）。
    /// 手里的东西换了：从手里冒出来（0.35 秒）
    func animateWear(_ dt: Double) {
        let d = CGFloat(dt)
        func step(_ p: inout CGFloat?, _ on: Bool) {
            var v = p ?? 0
            // 刚开始戴 / 刚开始摘：用手去拿（会这个动作、站着、手上没在做别的动作时）
            if (on && v <= 0.001) || (!on && v >= 0.999) {
                let g: Gesture = .intent(on ? .putOn : .takeOff)
                if isGrounded && !isSleeping && gesture == nil && species.renderer.gestures[g] != nil { playGesture(g) }
            }
            v = on ? min(1, v + d / 1.0) : max(0, v - d / 0.9)
            p = v
        }
        step(&props.nightcapOn, props.nightcap)
        step(&props.sunglassesOn, props.sunglasses)
        step(&props.scarfOn, props.scarf)
        step(&props.umbrellaOn, props.umbrellaUp)
        // 斗篷：从背后鼓出来（约 0.8 秒），收起约 0.5 秒。不是用手拿的，不触发"戴上"动作
        if props.cloak || (props.cloakOn ?? 0) > 0 {
            let v = props.cloakOn ?? 0
            props.cloakOn = props.cloak ? min(1, v + d / 0.8) : max(0, v - d / 0.5)
        }
        if props.held != lastHeld {
            // 放下 / 换掉的那件：先缩回手里再消失
            if let old = lastHeld { props.heldAway = old; props.heldAwayT = 1 }
            lastHeld = props.held
            props.heldIn = 0
        }
        if props.heldAway != nil {
            props.heldAwayT -= d / 0.35
            if props.heldAwayT <= 0 || props.held != nil { props.heldAway = nil; props.heldAwayT = 0 }
        }
        props.heldIn = min(1, (props.heldIn ?? 1) + d / 0.35)
    }
}
