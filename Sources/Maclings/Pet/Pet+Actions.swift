import AppKit

// 给行为层用的动作：走、跳、整段动作、打招呼。

extension Pet {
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
        guard let tier = GestureCatalog.info(g).tier else { return }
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
}
