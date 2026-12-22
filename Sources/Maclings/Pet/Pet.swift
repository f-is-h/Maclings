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
    var windowVel: CGVector = .zero
    var timeOnSupport: Double = 0
    var airOwnedByAction = false

    // MARK: 行走
    var walkTarget: CGFloat?
    var walkSpeedMul: CGFloat = 1
    var walkVelocity: CGFloat = 0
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
    var breathPhase = 0.0
    /// 爬墙（+ 往上 / - 往下）或倒挂横荡（+ 往右 / - 往左）的速度，由行为设置
    var climbVelocity: CGFloat = 0
    /// 正在打开降落伞往下飘
    var parachuting = false
    /// 少画几帧用的计数（睡着、在家时不用每帧都画）
    var framesSinceDraw = 0
    var lastDrawOrigin = CGPoint(x: -1e9, y: -1e9)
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
    var hangingOnCursor = false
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
    var lastNewWindowStartle = -99.0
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
    var gesture: Gesture?
    var gestureTime = 0.0
    var gestureDuration = 0.0
    var gestureDone: Bool { gesture == nil || gestureTime >= gestureDuration }
    /// 冷却档整段动作（少见 / 稀有 / 传说）的时间表，有长期记忆时存进档案（见 GestureRarity）
    lazy var gestureSchedule = GestureSchedule(memory: { [weak self] in self?.memory })
    var greetedAt: [UUID: Double] = [:]
    weak var noticedPet: Pet?
    var noticeTimer = 0.0
    var sleepSmile = 0.0
    private(set) var age: Double = 0

    // MARK: 动画
    var pose = PetPose()
    var squash = Spring(1, stiffness: 380, damping: 11)
    var tilt = Spring(0, stiffness: 120, damping: 9)
    var facing = Spring(1, stiffness: 220, damping: 20)
    var arm = Spring(0, stiffness: 160, damping: 14)
    var turn: CGFloat = 0
    var moveTime = 0.0
    var sinceLanded = 99.0
    var lookVec = CGVector.zero
    var idleGaze: CGPoint?
    var idleGazeTimer = 0.0
    var blinkTimer = Double.random(in: 1...4)
    var blinkProgress: Double = -1
    var walkPhase: CGFloat = 0
    /// 走路的步子进度（圈数），按走过的距离推进，见 PetMetrics.gaitStep
    var gaitPhase: CGFloat = 0
    var walkAmount: CGFloat = 0
    var dangle: CGFloat = 0
    var dizzyAmount: CGFloat = 0
    var particles: [Particle] = []
    var heartTimer = 0.0
    var zzzTimer = 0.0
    var pettingScore = 0.0

    // MARK: 拖拽
    var dragOffset = CGVector.zero
    var dragStartMouse = CGPoint.zero
    var dragVelocity = CGVector.zero
    var dragMoved = false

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
}
