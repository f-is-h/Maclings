import AppKit

// 宠物和宠物之间的物理关系（站在头上、被背着），以及记忆、音效的小工具。

extension Pet {
    // MARK: - 记忆和音效

    /// 记一件事到长期记忆（快照模式下没有记忆，什么都不做）
    func remember(_ e: PetEvent) { memory?.record(e) }

    /// 按自己在屏幕上的位置决定左右声道
    func sound(_ cue: SoundCue, intensity: Double = 0.5) {
        SoundEngine.shared.play(cue, voice: species.voice, pan: screenPan, intensity: intensity)
    }

    var screenPan: Float {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pos) }) ?? NSScreen.main else { return 0 }
        let f = screen.frame
        return Float(clamp((pos.x - f.midX) / (f.width / 2), -1, 1))
    }

    // MARK: - 站在 / 坐在同伴身上

    /// 叠了几层（0 表示脚下不是同伴）
    var mountDepth: Int {
        var d = 0
        var m = mount
        while let x = m, d < 8 { d += 1; m = x.mount }
        return d
    }

    /// 头顶（站上来的高度），用上一帧的姿态算
    var headTopWorld: CGPoint {
        let a = species.renderer.anchors(for: pose, metrics: metrics)
        return CGPoint(x: pos.x + a.headTop.x, y: pos.y + a.headTop.y)
    }

    /// 骑在我身上的同伴脚底应该在哪
    func mountPoint(sitting: Bool) -> CGPoint {
        let a = species.renderer.anchors(for: pose, metrics: metrics)
        let p = sitting ? a.back : a.headTop
        return CGPoint(x: pos.x + p.x, y: pos.y + p.y)
    }

    /// 往下掉时会不会落到某只同伴头上
    func landingHost(_ pets: [Pet], fromY prevY: CGFloat) -> Pet? {
        for q in pets where q !== self && q.isAlive && q.rider == nil && !q.hidden && !q.atHome {
            switch q.support {
            case .dragged, .air, .floating, .wall, .ceiling: continue
            default: break
            }
            // 不能落到骑在自己身上的那只头上（防止成环）
            var m: Pet? = q
            var loops = false
            while let x = m { if x === self { loops = true; break }; m = x.mount }
            if loops { continue }
            let top = q.headTopWorld
            if abs(pos.x - top.x) < q.metrics.bodyWidth * 0.42, prevY >= top.y - 1, pos.y <= top.y {
                return q
            }
        }
        return nil
    }

    /// 落到 / 坐到同伴身上
    func mountOn(_ host: Pet, sitting: Bool) {
        let impact = -vel.dy
        support = .mount
        mount = host
        mountSitting = sitting
        host.rider = self
        vel = .zero
        timeOnSupport = 0
        airOwnedByAction = false
        sinceLanded = 0
        lastSupportFrame = nil
        squash.value = 1 - min(0.3, impact / 2600)
        // 下面那只被压得一扁
        host.squash.value = min(host.squash.value, 1 - min(0.25, 0.08 + impact / 4000))
        host.notice(self)
        pos = host.mountPoint(sitting: sitting)
        // 和落在地上一样收尾：撑着降落伞落到同伴头上，伞要收起来（以前漏了，伞会一直撑着）
        finishFall()
        // 上面那只的窗口要在下面那只之上，点击也先给上面那只
        panel.order(.above, relativeTo: host.panel.windowNumber)
        if sitting {
            remember(.carried(by: host.id))
            host.remember(.carriedOther(id))
        } else {
            remember(.stoodOnHead(of: host.id))
            host.remember(.beenStoodOn(by: id))
            sound(.land, intensity: 0.3)
        }
    }

    /// 只解除骑乘关系，不改变物理状态（给 leaveGround、拖拽用）
    func detachFromMount() {
        if let m = mount, m.rider === self { m.rider = nil }
        mount = nil
        mountSitting = false
    }

    /// 从同伴身上下来 / 掉下来
    func dismount(fall shouldFall: Bool) {
        guard support == .mount else { detachFromMount(); return }
        let v = mount?.vel ?? .zero
        detachFromMount()
        if shouldFall {
            leaveGround(owned: false)
            vel = CGVector(dx: v.dx * 0.5 + .random(in: -60...60), dy: max(v.dy, 120))
            brain.cancel(self)
        }
    }

    // MARK: - 长期记忆的每帧结算

    func updateMemory(_ dt: Double, _ w: WorldModel) {
        guard let memory else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        let late = hour >= 23 || hour < 5
        let ownerActive = w.cursorStillTime < 90
        // 在小组件之家里睡觉也算睡着（那时 isSleeping 是 false：不画、不做睡相，只是在家里睡）
        let asleep = isSleeping || sleepingAtHome
        memory.tick(dt: dt, awake: !asleep, ownerActive: ownerActive, lateNight: late && ownerActive)

        // 高频统计攒一攒再记
        walkedAccum += Double(abs(walkVelocity)) * dt
        if asleep { sleptAccum += dt }
        // 睡觉次数：连续睡满 10 秒算一次；醒来超过 30 秒再睡着才算新的一次（翻个身、被戳醒又睡着不重复算）
        if asleep {
            sleepStreak += dt
            awakeStreak = 0
            if !sleepCounted && sleepStreak >= 10 {
                sleepCounted = true
                memory.record(.fellAsleep)
            }
        } else {
            awakeStreak += dt
            sleepStreak = 0
            if awakeStreak >= 30 { sleepCounted = false }
        }
        if walkedAccum > 200 { memory.record(.walked(points: walkedAccum)); walkedAccum = 0 }
        if sleptAccum > 30 { memory.record(.slept(seconds: sleptAccum)); sleptAccum = 0 }
        // 被摸：一次摸完（不再是被摸的反应）就记一笔
        if pettedAccum > 0 && reaction?.kind != .petted { memory.record(.petted(seconds: pettedAccum)); pettedAccum = 0 }

        // 照顾状态反映到身上：脏了有污渍和苍蝇
        let c = memory.care
        props.dirt = CGFloat(clamp((0.55 - c.cleanliness) / 0.45, 0, 1))
        // 伤慢慢好
        props.injury = max(0, props.injury - CGFloat(dt / 240))
    }
}
