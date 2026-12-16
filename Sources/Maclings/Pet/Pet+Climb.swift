import AppKit

// 屏幕就是地形：爬屏幕边缘、倒挂在菜单栏下面荡、体力、降落伞。

/// 贴墙爬是一下一下的：先伸手够下一个岩点（身子不动），再把身子拉上去一个岩点的高度；
/// 累了不是整体放慢，而是每爬一下就扒在墙上歇一会儿（歇的时候体力回来一点）。
struct ClimbMove {
    /// 已经爬了几下（奇偶决定动哪只手）
    var step = 0
    /// 这一下的进度 0…1，-1 表示没在动
    var phase: Double = -1
    /// 这一下往哪爬：1 上，-1 下
    var dir: CGFloat = 1
    /// 这一下开始时脚底的 y
    var startY: CGFloat = 0
    /// 还要歇多久
    var rest: Double = 0
    /// 岩点网格的基准（屏幕坐标 y）：岩点在 holdOrigin + k × climbStride，开始爬时定下来，爬的过程中钉在屏幕上不动
    var holdOrigin: CGFloat = 0

    /// 按姿态里已经填好的 climbPhase / climbDir，算出两只手抓的高度和附近的岩点（本地坐标）。
    /// - pulled：这一下身子已经拉上去了几成（0…1）
    /// - holdOffset：岩点网格基准离脚底多高（holdOrigin - pos.y）
    /// 快照也用它，所以只依赖尺寸、不依赖 Pet
    static func layout(_ pose: inout PetPose, metrics: PetMetrics, pulled q: CGFloat, holdOffset: CGFloat, holds: Bool) {
        let stride = metrics.climbStride, grip = metrics.climbGrip
        let ph = pose.climbPhase
        if ph >= 0 {
            // 伸手：手从原来的岩点移到下一个岩点（慢起慢停）；拉身子：两只手抓着不动，相对身子往下（往上爬时）退
            let u = min(1, max(0, ph / 0.5))
            let a = ph < 0.5 ? u * u * (3 - 2 * u) : 1
            if pose.climbDir > 0 {
                pose.climbHandY = (grip - stride) + 2 * stride * a - stride * q
                pose.climbOtherHandY = grip - stride * q
            } else {
                pose.climbHandY = grip - 2 * stride * a + stride * q
                pose.climbOtherHandY = (grip - stride) + stride * q
            }
        } else if pose.climbDir > 0 {
            // 停着：往上爬时上一下动过的手在高处，往下爬时在低处
            pose.climbHandY = grip
            pose.climbOtherHandY = grip - stride
        } else {
            pose.climbHandY = grip - stride
            pose.climbOtherHandY = grip
        }
        guard holds else { pose.climbHolds = []; return }
        // 身子附近（脚下一个到头顶上一个半）的岩点
        let lo = Int(floor((-stride - holdOffset) / stride))
        let hi = Int(ceil((metrics.height + stride * 1.5 - holdOffset) / stride))
        pose.climbHolds = lo <= hi ? (lo...hi).map { k in
            ClimbHold(y: holdOffset + CGFloat(k) * stride, tint: ((k % 5) + 5) % 5)
        } : []
    }
}

extension Pet {
    /// 正贴在墙上或倒挂着
    var isClimbing: Bool {
        switch support {
        case .wall, .ceiling: return true
        default: return false
        }
    }

    /// 墙在屏幕的哪一边（贴墙时）
    var wallSide: CGFloat? {
        if case .wall(let s) = support { return s }
        return nil
    }

    /// 墙线的 x：屏幕边缘，或者窗口的侧边（side > 0 墙在右边 = 窗口的左边缘）
    func wallLine(_ side: CGFloat, _ w: WorldModel) -> CGFloat? {
        if let x = ropeX { return x }
        if let id = wallWindow {
            guard let f = w.liveFrame(of: id) else { return nil }
            return side > 0 ? f.minX : f.maxX
        }
        let b = w.visibleFrame(near: pos)
        return side < 0 ? b.minX : b.maxX
    }

    /// 开始爬墙（屏幕边缘，或者 window 的侧边）
    func startClimbing(side: CGFloat, window: CGWindowID? = nil, _ w: WorldModel) {
        stopWalking()
        wallWindow = window
        mantleProgress = nil
        support = .wall(side)
        if let x = wallLine(side, w) { pos.x = x - side * metrics.bodyWidth / 2 }
        climbMove = ClimbMove(startY: pos.y, holdOrigin: pos.y + metrics.climbGrip)
        vel = .zero
        timeOnSupport = 0
        sound(.jump, intensity: 0.3)
    }

    func stepWall(_ side: CGFloat, _ dt: CGFloat, _ w: WorldModel) {
        let b = w.visibleFrame(near: pos)
        guard let line = wallLine(side, w) else {
            // 爬着的窗口没了
            if Brain.logging { print("    \(name) 爬着的窗口没了"); fflush(stdout) }
            wallWindow = nil
            mantleProgress = nil
            fall()
            return
        }
        timeOnSupport += Double(dt)

        // 正在翻上窗口顶：原点放在顶角，进度走完就站到窗口上
        if let p = mantleProgress, let id = wallWindow, let f = w.liveFrame(of: id) {
            pos = CGPoint(x: line, y: f.maxY)
            vel = .zero
            let np = p + Double(dt) / 1.3
            if np >= 1 {
                mantleProgress = nil
                wallWindow = nil
                support = .window(id)
                lastSupportFrame = nil
                pos.x = line + side * metrics.bodyWidth / 2
                climbVelocity = 0
                sinceLanded = 0
                remember(.visitedApp(w.windows.first { $0.id == id }?.owner ?? ""))
            } else {
                mantleProgress = np
            }
            return
        }

        pos.x = line - side * metrics.bodyWidth / 2
        // 绳梯爬到脚底进了门为止（身子早就钻进小组件里了）；屏幕边缘停在菜单栏下面
        let climbTop = ropeTop ?? (b.maxY - metrics.height - 2)
        advanceClimbMove(Double(dt), top: climbTop)

        if let id = wallWindow, let f = w.liveFrame(of: id) {
            // 爬着的这段边被前面的窗口挡住了：挡住超过 0.3 秒就松手掉下去（窗口只是被拖着扫过去的话不算）
            if w.edgeCovered(of: id, x: line, ys: pos.y...(pos.y + metrics.height * 0.8)) {
                wallCoveredTime += Double(dt)
                if wallCoveredTime > 0.3 {
                    if Brain.logging { print("    \(name) 爬着的窗口边被别的窗口挡住了，松手"); fflush(stdout) }
                    wallCoveredTime = 0
                    letGo()
                    return
                }
            } else {
                wallCoveredTime = 0
            }
            // 爬到窗口顶：翻上去
            if pos.y + metrics.height >= f.maxY && climbVelocity > 0 {
                mantleProgress = 0
                sound(.jump, intensity: 0.4)
                return
            }
            // 往下爬到窗口下沿以下：抓不住了
            if pos.y < f.minY - metrics.height * 0.5 {
                if Brain.logging { print(String(format: "    %@ 爬到窗口下沿以下 y=%.0f 下沿 %.0f", name, pos.y, f.minY)); fflush(stdout) }
                if pos.y <= b.minY { landOnFloorFromWall(side, b) } else { letGo() }
                return
            }
        }
        // 往下爬到底：站回地上
        if pos.y <= b.minY && climbVelocity < 0 {
            landOnFloorFromWall(side, b)
            return
        }
        // 屏幕边缘爬到顶：停在菜单栏下面（绳梯：停在门口）
        let top = climbTop
        if pos.y > top || pos.y < b.minY {
            // 碰到头 / 到底了：这一下就此打住
            pos.y = clamp(pos.y, b.minY, top)
            vel.dy = 0
            if climbMove.phase >= 0 { climbMove.phase = -1; climbMove.step += 1 }
            climbMove.startY = pos.y
        }
    }

    /// 推进一下一下的攀爬节奏。climbVelocity 只决定方向和平均快慢；爬到一半行为喊停也会先把这一下爬完
    /// top：屏幕边缘能爬到的最高处。已经顶到那里还想往上，就扒着不动（不再一下一下地伸手、被顶回来、再伸手）
    private func advanceClimbMove(_ dt: Double, top: CGFloat) {
        var m = climbMove
        defer { climbMove = m }
        let stride = metrics.climbStride
        let want: CGFloat = climbVelocity > 0.5 ? 1 : (climbVelocity < -0.5 ? -1 : 0)
        if m.phase < 0 {
            vel = .zero
            if m.rest > 0 {
                // 扒在墙上歇口气
                m.rest -= dt
                stamina = min(1, stamina + dt / 12)
                props.tired = CGFloat(clamp((0.5 - stamina) / 0.4, 0, 1))
                return
            }
            guard want != 0, !(want > 0 && pos.y >= top - 0.5) else { m.startY = pos.y; return }
            m.dir = want
            m.phase = 0
            m.startY = pos.y
        }
        // 一下（伸手 + 拉身子）至少半秒，再快就看不清了；绳梯好爬，0.3 秒一下（八百多点的梯子十几秒爬完）
        let dur = max(ropeX != nil ? 0.3 : 0.5, Double(stride / max(1, abs(climbVelocity))))
        m.phase += dt / dur
        let ph = min(1, m.phase)
        // 前一半伸手、身子不动；后一半把身子拉上去（慢起慢停）
        let q = ph < 0.5 ? 0 : smoothstep((ph - 0.5) / 0.5)
        pos.y = m.startY + m.dir * stride * CGFloat(q)
        vel = CGVector(dx: 0, dy: ph < 0.5 ? 0 : m.dir * stride * 2 / CGFloat(dur))
        if ropeX == nil { drainStamina(dt / 25) }   // 回家的绳梯不累
        if m.phase >= 1 {
            if Pet.climbTrace {
                print(String(format: "    %@ 爬了第 %d 下 y=%.0f 体力 %.2f 累 %.2f", name, m.step + 1, pos.y, stamina, props.tired))
                fflush(stdout)
            }
            m.step += 1
            m.phase = -1
            m.startY = pos.y
            // 累了每一下都要歇，越累歇越久；不累时偶尔停一小下，节奏不那么机械
            let tired = Double(props.tired)
            m.rest = tired > 0.05 ? (0.35 + 1.4 * tired) * .random(in: 0.75...1.2)
                                  : (Double.random(in: 0...1) < 0.12 ? .random(in: 0.2...0.45) : 0.06)
        }
    }

    /// MACLINGS_CLIMB_TRACE=1：每爬一下打一行日志（只在 debug 编译里认）
    #if DEBUG
    static let climbTrace = DevEnv.has("MACLINGS_CLIMB_TRACE")
    #else
    static let climbTrace = false
    #endif

    private func smoothstep(_ x: Double) -> Double {
        let u = min(1, max(0, x))
        return u * u * (3 - 2 * u)
    }

    /// 把攀爬节奏、两只手抓的高度、附近的岩点写进姿态（本地坐标）
    func fillClimbPose(_ pose: inout PetPose) {
        let m = climbMove
        pose.climbPhase = CGFloat(m.phase)
        pose.climbStep = m.step
        pose.climbDir = m.dir
        pose.climbResting = m.phase < 0 && m.rest > 0
        ClimbMove.layout(&pose, metrics: metrics, pulled: (pos.y - m.startY) * m.dir / metrics.climbStride,
                         holdOffset: m.holdOrigin - pos.y, holds: wallWindow == nil && ropeX == nil)
    }

    private func landOnFloorFromWall(_ side: CGFloat, _ b: CGRect) {
        pos.y = b.minY
        climbVelocity = 0
        wallWindow = nil
        support = .floor
        timeOnSupport = 0
    }

    /// 从墙顶转到天花板上倒挂
    func grabCeiling(_ w: WorldModel) {
        let b = w.visibleFrame(near: pos)
        let side = wallSide ?? 0
        support = .ceiling
        pos.y = b.maxY - metrics.height
        pos.x = clamp(pos.x - side * metrics.bodyWidth * 0.3, b.minX + metrics.bodyWidth, b.maxX - metrics.bodyWidth)
        vel = .zero
        sound(.jump, intensity: 0.2)
    }

    func stepCeiling(_ dt: CGFloat, _ w: WorldModel) {
        let b = w.visibleFrame(near: pos)
        pos.y = b.maxY - metrics.height
        let speed = climbVelocity * CGFloat(0.55 + 0.45 * stamina)
        pos.x = clamp(pos.x + speed * dt, b.minX + metrics.bodyWidth * 0.6, b.maxX - metrics.bodyWidth * 0.6)
        vel = CGVector(dx: speed, dy: 0)
        timeOnSupport += Double(dt)
        drainStamina(Double(dt) / 18)
    }

    private func drainStamina(_ amount: Double) {
        stamina = max(0, stamina - amount)
        props.tired = CGFloat(clamp((0.5 - stamina) / 0.4, 0, 1))
    }

    /// 每帧：喘气白雾慢慢淡入淡出。真喘得厉害才喘；贴墙爬时只在停下来（歇着、爬到头）时喘，正在够、正在拉身子时不喘
    func updatePant(_ dt: Double) {
        let reaching = isClimbing && mantleProgress == nil && climbMove.phase >= 0
        let want: CGFloat = props.tired > 0.35 && !reaching ? 1 : 0
        // 出来慢一点（约 0.4 秒），收回去快一点（约 0.25 秒）
        let rate: CGFloat = want > props.pant ? 2.5 : 4
        props.pant = want > props.pant ? min(want, props.pant + rate * CGFloat(dt)) : max(want, props.pant - rate * CGFloat(dt))
        // 喘气、汗珠的进度按当前快慢累加（快慢公式和绘制器里快照用的一样）
        let k = Double(min(1, max(0, props.tired)))
        if props.tired > 0.05 {
            props.sweatClock = ((props.sweatClock ?? 0) + dt * 9 * (0.8 + 0.4 * k)).truncatingRemainder(dividingBy: 1200)
        } else {
            props.sweatClock = nil
        }
        props.pantClock = props.pant > 0 ? ((props.pantClock ?? 0) + dt * (0.6 + 0.4 * k)).truncatingRemainder(dividingBy: 1000) : nil
        // 白雾跟着的位置：平滑地追头顶（约 0.25 秒跟上），离得太远（换了姿势、被拎走）就直接跳过去
        guard props.pant > 0 else { props.pantAt = nil; props.pantFacing = nil; return }
        let top = species.renderer.anchors(for: pose, metrics: metrics).headTop
        let f = 1 - CGFloat(exp(-dt / 0.25))
        if let at = props.pantAt, hypot(top.x - at.x, top.y - at.y) < 30 {
            props.pantAt = CGPoint(x: at.x + (top.x - at.x) * f, y: at.y + (top.y - at.y) * f)
        } else {
            props.pantAt = top
        }
        let face = min(1, max(-1, pose.facing))
        props.pantFacing = props.pantFacing.map { $0 + (face - $0) * f } ?? face
    }

    /// 每帧：在地上慢慢恢复体力
    func recoverStamina(_ dt: Double) {
        guard !isClimbing else { return }
        stamina = min(1, stamina + dt / 30)
        props.tired = CGFloat(clamp((0.5 - stamina) / 0.4, 0, 1))
    }

    /// 松手掉下去；够高的话有时打开降落伞
    func letGo() {
        guard isClimbing else { return }
        let side = wallSide ?? 0
        let height = pos.y - (lastContext?.world.groundY(atX: pos.x, near: pos) ?? pos.y)
        wallWindow = nil
        mantleProgress = nil
        support = .air
        airOwnedByAction = false
        climbVelocity = 0
        vel = CGVector(dx: -side * 60, dy: 0)
        let brave = personality.adventurousness
        fallRolled = true
        if height > 220 && Double.random(in: 0...1) < 0.35 + 0.2 * brave {
            openFallGear()
        } else {
            sound(.scared, intensity: 0.5)
        }
    }

    /// 随机挑一种这个物种会的减速方式打开（降落伞、雨伞、草裙、扑腾……）
    func openFallGear() {
        props.fallGear = species.renderer.fallGears.randomElement() ?? .parachute
        props.parachute = 0
        parachuting = true
        remember(.openedFallGear(kind: props.fallGear.rawValue))
        sound(.surprised, intensity: 0.4)
    }

    /// 从高处往下掉（不管是怎么掉下来的）：掉了一段、离地面还远时掷一次骰子，决定要不要打开减速的东西
    func maybeOpenFallGear(_ w: WorldModel) {
        guard !parachuting, !fallRolled, !airOwnedByAction, vel.dy < -220 else { return }
        let height = pos.y - w.groundY(atX: pos.x, near: pos)
        guard height > 260 else { return }
        fallRolled = true
        if Double.random(in: 0...1) < 0.3 + 0.2 * personality.adventurousness { openFallGear() }
    }

    /// 空中每帧：降落伞打开后慢慢飘
    func stepParachute(_ dt: CGFloat) {
        guard parachuting else {
            props.parachute = max(0, props.parachute - dt * 4)
            return
        }
        props.parachute = min(1, props.parachute + dt * 2.5)
        if props.parachute > 0.4 {
            let gear = props.fallGear
            var limit = gear.terminal
            if gear == .flap { limit += CGFloat(sin(age * 14)) * 60 }   // 拍一下顿一下
            vel.dy = max(vel.dy, -limit - (1 - props.parachute) * 300)
            let drift: CGFloat = gear == .umbrella ? 55 : gear == .skirt ? 25 : 40
            vel.dx = lerp(vel.dx, CGFloat(sin(age * 0.7)) * drift, smoothing(1.2, dt))
        }
    }
}
