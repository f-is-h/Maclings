import AppKit

/// 鼻涕泡：睡着后随呼吸一鼓一缩；偶尔吹出一个大的，大到能带着宠物飘起来，飘到屏幕最上面，随时可能"啪"地破掉。
struct BubbleState {
    /// 现在的半径（点）
    var radius: CGFloat = 0
    /// 呼吸相位
    var phase: Double = 0
    /// 正在吹的大泡泡要长到多大（0 表示没在吹）
    var target: CGFloat = 0
    /// 这个大泡泡会不会带着飘起来
    var willFloat = false
    /// 飘了多久、多久后破
    var floatTime: Double = 0
    var popAfter: Double = 0
    /// 距离下一次吹大泡泡
    var cooldown: Double = .random(in: 6...14)
    /// 打呼噜的节奏
    var snoreTimer: Double = .random(in: 1...3)
    var growSoundTimer: Double = 0
    /// 下一个大泡泡一定会飘起来（"表演"菜单用）
    var forceFloat = false
}

extension Pet {
    /// 能带着宠物飘起来的半径
    static let floatRadius: CGFloat = 22

    func updateBubble(_ dt: Double, _ w: WorldModel) {
        defer { props.snotBubble = bubble.radius }

        if support == .floating {
            // 飘着的时候泡泡保持大小，轻轻胀缩
            bubble.phase += dt * 1.2
            bubble.radius = bubble.target + CGFloat(sin(bubble.phase)) * 1.2
            bubble.floatTime += dt
            // 鼠标碰到泡泡也会破
            let c = CGPoint(x: pos.x + species.renderer.anchors(for: pose, metrics: metrics).mouth.x,
                            y: pos.y + species.renderer.anchors(for: pose, metrics: metrics).mouth.y + bubble.radius)
            if bubble.floatTime > bubble.popAfter || w.cursor.distance(to: c) < bubble.radius * 0.9 {
                popBubble()
            }
            return
        }

        guard isSleeping, isGrounded else {
            // 醒着：泡泡很快缩没（大泡泡直接破）
            if bubble.radius > 6 { popBubble() }
            bubble.radius = max(0, bubble.radius - CGFloat(dt) * 20)
            bubble.target = 0
            return
        }

        // 打呼噜
        bubble.snoreTimer -= dt
        if bubble.snoreTimer <= 0 {
            bubble.snoreTimer = .random(in: 2.6...4.2)
            if Double.random(in: 0...1) < 0.45 { sound(.snore, intensity: 0.4) }
        }

        bubble.phase += dt * 1.4
        if bubble.target > 0 {
            // 吹大泡泡：一呼一吸地慢慢变大
            let breath = max(0, sin(bubble.phase))
            bubble.radius = min(bubble.target, bubble.radius + CGFloat(dt) * (2.2 + 3 * breath))
            bubble.growSoundTimer -= dt
            if bubble.growSoundTimer <= 0 {
                bubble.growSoundTimer = 1.6
                sound(.bubbleGrow, intensity: Double(bubble.radius / 30))
            }
            if bubble.radius >= bubble.target - 0.5 {
                if bubble.willFloat {
                    startFloating(w)
                } else if Double.random(in: 0...1) < dt * 0.6 {
                    // 没飘起来的大泡泡，迟早会破
                    popBubble()
                }
            }
        } else {
            // 平时：随呼吸一鼓一缩的小泡泡
            bubble.radius = CGFloat(max(0, sin(bubble.phase))) * 6
            bubble.cooldown -= dt
            if bubble.cooldown <= 0 {
                bubble.cooldown = .random(in: 14...40)
                // 爱冒险的更容易吹出能飘起来的大泡泡
                // 你走开了（sleepHold）就不飘起来：没人看，飘起来破了掉下去还会把它摔醒
                bubble.willFloat = bubble.forceFloat || (!sleepHold && Double.random(in: 0...1) < 0.35 * personality.adventurousness)
                bubble.forceFloat = false
                bubble.target = bubble.willFloat ? .random(in: 24...30) : .random(in: 11...19)
            }
        }
    }

    private func startFloating(_ w: WorldModel) {
        rider?.dismount(fall: true)
        detachFromMount()
        support = .floating
        vel = CGVector(dx: .random(in: -10...10), dy: 0)
        bubble.floatTime = 0
        bubble.popAfter = .random(in: 10...40)
        remember(.floatedOnBubble)
    }

    /// 被鼻涕泡带着飘：慢慢升到屏幕最上面，左右飘荡
    func stepFloating(_ dt: CGFloat, _ w: WorldModel) {
        let b = w.visibleFrame(near: pos)
        let ceiling = b.maxY - metrics.height - bubble.radius * 2 - 6
        let want: CGFloat = pos.y < ceiling ? 38 : 0
        vel.dy = lerp(vel.dy, want, smoothing(1.5, dt))
        vel.dx = lerp(vel.dx, CGFloat(sin(age * 0.4)) * 18, smoothing(0.8, dt))
        pos.x = clamp(pos.x + vel.dx * dt, b.minX + metrics.bodyWidth, b.maxX - metrics.bodyWidth)
        pos.y = min(pos.y + vel.dy * dt, ceiling) + CGFloat(sin(age * 1.3)) * 0.15
        tilt.target = CGFloat(sin(age * 0.9)) * 0.08
    }

    /// 啪！
    func popBubble() {
        guard bubble.radius > 0.5 || support == .floating else { return }
        let r = bubble.radius
        let mouth = species.renderer.anchors(for: pose, metrics: metrics).mouth
        bubble.radius = 0
        bubble.target = 0
        bubble.willFloat = false
        bubble.cooldown = .random(in: 20...50)
        sound(.bubblePop, intensity: Double(min(1, r / 30)))
        remember(.bubblePopped)
        // 泡泡碎片
        for i in 0..<8 {
            let a = Double(i) / 8 * 2 * .pi
            particles.append(Particle(kind: .dust,
                                      pos: CGPoint(x: mouth.x, y: mouth.y + r * 0.6),
                                      vel: CGVector(dx: CGFloat(cos(a)) * 90, dy: CGFloat(sin(a)) * 90),
                                      life: 0.35, size: 2.5))
        }
        if support == .floating {
            // 掉下来，落地时懵一下
            dazedOnLanding = true
            leaveGround(owned: false)
            vel = CGVector(dx: vel.dx, dy: 60)
            brain.cancel(self)
        } else if isSleeping && !sleepHold {
            // 在地上破了：吓醒，一脸懵（你走开了的时候不醒，咂咂嘴接着睡，等你回来再醒）
            brain.cancel(self)
            react(.surprised, 0.6)
            playGesture(.intent(.confused))
        }
    }
}
