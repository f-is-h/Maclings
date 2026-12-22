import AppKit

// 宠物的物理：每帧按支撑方式推进位置、走路、落地、离地。

extension Pet {
    // MARK: - 物理

    func stepPhysics(_ dt: CGFloat, _ w: WorldModel, _ pets: [Pet]) {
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
}
