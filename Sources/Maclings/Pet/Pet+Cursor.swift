import AppKit

// 宠物和鼠标：感知鼠标、抓着光标挂着、鼠标操作。

extension Pet {
    // MARK: - 感知鼠标

    func senseCursor(_ dt: Double, _ w: WorldModel) {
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
}
