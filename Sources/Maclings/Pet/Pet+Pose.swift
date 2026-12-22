import AppKit

// 每帧算出姿态（PetPose），并把窗口同步到宠物的位置。

extension Pet {
    // MARK: - 姿态

    func updatePose(_ dtD: Double, _ w: WorldModel) {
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

    func syncWindow(cursor: CGPoint) {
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
