// Codex 0.3.0 地形站姿：攀岩、翻上窗口、倒挂、坐边、探头、站不稳

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 0.3.0 地形站姿（原点约定见 Stance 的注释）

    /// 小幅发抖（点），累了时用
    private func jitter(_ t: Double, _ amount: CGFloat, salt: Double = 0) -> CGFloat {
        CGFloat(sin(t * 47 + salt) + sin(t * 31 + salt * 1.7)) * 0.5 * amount
    }

    /// 最终坐标（点，脚底原点）→ 骨架里的绝对手位。用在要钉在地形上的手（抓天花板、扒窗口边）
    func pin(_ p: CGPoint, _ pose: PetPose, _ rig: Rig, mirror: Bool) -> Arm {
        let q = refPoint(p, pose, rig, mirror: mirror)
        return .abs(q.x, q.y)
    }

    /// 最终坐标（点，脚底原点）→ 参考画布坐标。脚钉在墙上 / 边上时用（.feet 的参数）
    func refPoint(_ p: CGPoint, _ pose: PetPose, _ rig: Rig, mirror: Bool) -> CGPoint {
        let q = p.applying(bodyTransform(pose, rig, mirror: mirror).inverted())
        return CGPoint(x: q.x / Self.k + 96, y: 199 - q.y / Self.k)
    }

    /// 按朝右写好的整体变换，朝左时左右翻过来（pre 在镜像之后作用，所以要两边各乘一次镜像）
    func facingPre(_ t: CGAffineTransform, _ f: CGFloat) -> CGAffineTransform {
        let s = CGAffineTransform(scaleX: f, y: 1)
        return s.concatenating(t).concatenating(s)
    }

    func smooth(_ x: CGFloat) -> CGFloat {
        let u = min(1, max(0, x))
        return u * u * (3 - 2 * u)
    }

    func lerp(_ a: CGFloat, _ b: CGFloat, _ u: CGFloat) -> CGFloat { a + (b - a) * u }
    func lerp(_ a: CGPoint, _ b: CGPoint, _ u: CGFloat) -> CGPoint { CGPoint(x: lerp(a.x, b.x, u), y: lerp(a.y, b.y, u)) }

    /// 攀岩时身体（躯干、腿、肩膀）往墙那边挪多少（参考像素）：侧面看身子贴着墙，大脑袋留在原地
    private static let climbShift: CGFloat = 22

    /// 攀岩的手脚和身体（朝右写，点坐标，脚底原点，墙在 x = bodyWidth / 2）。
    /// hands.near 是靠观众这只（骨架右手 armR，也就是 anchors 的 hand），feet 是骨架左右两条腿
    private struct ClimbLimbs {
        var near: CGPoint
        var far: CGPoint
        var footL: CGPoint
        var footR: CGPoint
        var lift: CGFloat = 0
        var headDY: CGFloat = 0
        var look = CGVector(dx: 0.75, dy: 0.2)
        var face: Face = .prompt
    }

    /// 攀岩两只脚相对脚底原点的高度：q 是这一下身子拉上去了几成（0…1）
    private func climbFeet(q: CGFloat, down: Bool, fBot: CGFloat) -> (planted: CGFloat, free: CGFloat) {
        let d: CGFloat = down ? -1 : 1
        let stride = Self.metrics.climbStride
        // 往上爬：撑着的脚从差不多胯的高度（+8，腿几乎横着蹬墙）退到身子下面（-8）；往下爬倒过来。
        // 落脚点整体放高一点，腿才不会一直斜向下
        let base = fBot + (down ? -8 : 8)
        return (base - d * stride * q, base - d * stride + d * stride * q)
    }

    private func climbLimbs(_ pose: PetPose) -> ClimbLimbs {
        let m = Self.metrics
        let t = pose.time
        let tired = min(1, max(0, pose.props.tired))
        let handX = m.bodyWidth / 2 - 4.8   // 手掌半径 + 描边 ≈ 4.8 点
        let footX = m.bodyWidth / 2 - 4.5
        let stride: CGFloat = 16             // 一步够多高（点）
        let hTop: CGFloat = 71, fBot: CGFloat = 4.4
        let ph = pose.climbPhase
        let down = pose.climbDir < 0
        // 两只手抓在行为层给的岩点高度上：偶数下动近处的手，奇数下动远处的手（停着时 step 已经加过 1，倒过来算）
        let movingIsNear = ph >= 0 ? pose.climbStep % 2 == 0 : pose.climbStep % 2 != 0
        if ph >= 0 {
            var l = ClimbLimbs(near: .zero, far: .zero, footL: .zero, footR: .zero)
            // 伸手：手离开墙一点、画一道弧够到下一个岩点；拉身子：两手抓着岩点不动
            let out = ph < 0.5 ? 4 * sin(.pi * ph / 0.5) : 0
            let moving = CGPoint(x: handX - out, y: pose.climbHandY)
            let other = CGPoint(x: handX, y: pose.climbOtherHandY)
            l.near = movingIsNear ? moving : other
            l.far = movingIsNear ? other : moving
            // 脚（直腿，只绕胯转）：脚踩的点钉在墙上，身子动的时候只改腿的角度。
            // 每一下有一只"撑着"的脚：拉身子时它在屏幕上不动（相对身子退 stride）；
            // 另一只"换步"的脚同时往前迈一级，正好接上下一下当撑着的脚。伸手时身子不动，两只脚也都不动。
            // 腿够不着的目标只决定方向，所以脚可以给到身子下面挺远，腿长不变
            let q = ph < 0.5 ? 0 : smooth((ph - 0.5) / 0.5)
            let feet = climbFeet(q: q, down: down, fBot: fBot)
            l.footL = CGPoint(x: footX, y: movingIsNear ? feet.planted : feet.free)
            l.footR = CGPoint(x: footX - (ph < 0.5 ? 0 : 3 * sin(.pi * q)), y: movingIsNear ? feet.free : feet.planted)
            l.lift = 0
            // 脑袋比身子晚一点跟上（往上爬时稍微落后在下面，往下爬时落后在上面）
            l.headDY = (down ? 1 : -1) * 1.5 * sin(.pi * q)
            if down {
                l.look = CGVector(dx: 0.6, dy: -0.6)   // 往下爬：盯着脚下，小心翼翼
                l.face = sin(t * 1.7) > 0.93 ? .blink : .wide
            } else {
                l.look = CGVector(dx: 0.75, dy: ph < 0.5 ? 0.45 : 0.25)   // 伸手时抬头看着要抓的岩点
                l.face = tired > 0.4 ? .pant : (ph >= 0.5 ? .squint : .prompt)   // 拉身子时使劲眯眼
            }
            return l
        }
        // 扒着墙不动：两手一高一低扒住，脚一高一低蹬着，轻轻呼吸；隔一会儿回头看看观众
        // 两只手抓在岩点上（一高一低）
        let hi = CGPoint(x: handX, y: pose.climbHandY), lo = CGPoint(x: handX, y: pose.climbOtherHandY)
        let feet = climbFeet(q: 1, down: down, fBot: fBot)
        var l = ClimbLimbs(near: movingIsNear ? hi : lo, far: movingIsNear ? lo : hi,
                           footL: CGPoint(x: footX, y: movingIsNear ? feet.planted : feet.free),
                           footR: CGPoint(x: footX, y: movingIsNear ? feet.free : feet.planted))
        l.lift = CGFloat(sin(t * 2)) * 0.8
        l.face = Self.idle.rig(at: t).face
        let cyc = t.truncatingRemainder(dividingBy: 7)
        let back = smooth(CGFloat((cyc - 4.2) / 0.35)) * (1 - smooth(CGFloat((cyc - 5.8) / 0.35)))
        if back > 0 {
            l.look = CGVector(dx: 0.75 - 0.95 * back, dy: 0.2 - 0.25 * back)
            if back > 0.6 { l.face = .happy }
        }
        if tired > 0.35 {
            // 累了：挂在墙上大口喘气，身子一沉一沉
            let breath = CGFloat(sin(t * 6))
            l.lift = -2 + breath * 1.5 * tired
            l.headDY = -2
            l.face = breath > -0.3 ? .pant : .squint
            l.look = CGVector(dx: 0.6, dy: -0.1)
        }
        return l
    }

    /// 抱着窗口边往上爬（像爬树）：靠观众的手臂环过边沿、手搭在墙线另一边，另一只手在边后面只露一点；
    /// 短腿夹着边。往上爬是一拱一拱的：先把手往上挪，再收腿把身子蹭上去
    private func hugLimbs(_ pose: PetPose) -> ClimbLimbs {
        let m = Self.metrics
        let t = pose.time
        let tired = min(1, max(0, pose.props.tired))
        let wall = m.bodyWidth / 2
        let nearX = wall + 3.5, farX = wall - 3, footX = wall - 2.5
        // 一下爬多高和行为层一致，拉身子时手才不会在边上打滑
        let stride = m.climbStride
        let hLow: CGFloat = 26, fLow: CGFloat = 4.4
        if pose.climbPhase >= 0 {
            let down = pose.climbDir < 0
            // 进度由行为层给：前一半伸手、后一半蹭上去；往下爬倒着放
            let u = down ? 1 - pose.climbPhase : pose.climbPhase
            var l = ClimbLimbs(near: .zero, far: .zero, footL: .zero, footR: .zero)
            if u < 0.5 {
                // 伸：腿夹住，手往上挪，身子拉长
                let a = smooth(u / 0.5)
                let hy = hLow + stride * a
                l.near = CGPoint(x: nearX, y: hy); l.far = CGPoint(x: farX, y: hy + 14)
                l.footL = CGPoint(x: footX, y: fLow + stride * (1 - u / 0.5) * 0.6)
                l.footR = CGPoint(x: footX - 1.5, y: fLow + 4 + stride * (1 - u / 0.5) * 0.6)
                l.lift = 3 * sin(.pi * a)
                l.face = tired > 0.4 ? .pant : .happy
            } else {
                // 拱：手抱住，收腿把身子蹭上去（身子缩一下）
                let b = smooth((u - 0.5) / 0.5)
                let hy = hLow + stride * (1 - b)
                l.near = CGPoint(x: nearX, y: hy); l.far = CGPoint(x: farX, y: hy + 14)
                l.footL = CGPoint(x: footX - 3 * sin(.pi * b), y: fLow + stride * 0.6 * b)
                l.footR = CGPoint(x: footX - 1.5 - 3 * sin(.pi * b), y: fLow + 4 + stride * 0.6 * b)
                l.lift = -3 * sin(.pi * b)
                l.face = tired > 0.4 ? .pant : .squint
            }
            l.look = down ? CGVector(dx: 0.6, dy: -0.5) : CGVector(dx: 0.7, dy: 0.25)
            if down { l.face = .wide }
            return l
        }
        // 抱着边歇着，隔一会儿回头看看观众
        var l = ClimbLimbs(near: CGPoint(x: nearX, y: hLow + 6), far: CGPoint(x: farX, y: hLow + 19),
                           footL: CGPoint(x: footX, y: fLow + 3), footR: CGPoint(x: footX - 1.5, y: fLow + 8))
        l.lift = CGFloat(sin(t * 2)) * 0.8
        l.face = Self.idle.rig(at: t).face
        l.look = CGVector(dx: 0.7, dy: 0.15)
        let cyc = t.truncatingRemainder(dividingBy: 7)
        let back = smooth(CGFloat((cyc - 4.2) / 0.35)) * (1 - smooth(CGFloat((cyc - 5.8) / 0.35)))
        if back > 0 {
            l.look = CGVector(dx: 0.7 - 0.9 * back, dy: 0.15 - 0.2 * back)
            if back > 0.6 { l.face = .happy }
        }
        if tired > 0.35 {
            let breath = CGFloat(sin(t * 6))
            l.lift = -2 + breath * 1.5 * tired
            l.headDY = -2
            l.face = breath > -0.3 ? .pant : .squint
        }
        return l
    }

    /// 按"朝右"写好的整体变换（local）和手脚的最终坐标（朝右写）搭骨架：朝左时整体镜像，手脚钉在镜像后的位置。
    /// 手臂画在身后，只把手掌盖在脑袋前面（扒墙、扒边的手不能被大脑袋挡住）
    private func terrainRig(_ base: Rig, _ pose: PetPose, f: CGFloat, local: CGAffineTransform,
                            near: CGPoint, far: CGPoint, footL: CGPoint, footR: CGPoint, legsFront: Bool) -> (Rig, Bool) {
        var r = base
        let mirror = f < 0
        r.pre = facingPre(local, f)
        r.gripFront = true
        let w = { (p: CGPoint) in CGPoint(x: f * p.x, y: p.y) }
        // 骨架右手（side +1）镜像后正好是 anchors 认的那只 hand
        r.armR = pin(w(near), pose, r, mirror: mirror)
        r.armL = pin(w(far), pose, r, mirror: mirror)
        r.legs = .feet(refPoint(w(footL), pose, r, mirror: mirror), refPoint(w(footR), pose, r, mirror: mirror), front: legsFront)
        if legsFront && r.legSide == 0 { r.legSide = 1 }
        r.legL = (0, 0); r.legR = (0, 0)
        return (r, mirror)
    }

    /// 攀岩：身体竖直、头朝上，侧面对着观众，屏幕脸转到墙那一侧盯着墙。
    /// 躯干和腿往墙那边挪（侧面看身子贴墙），大脑袋的边缘正好贴着墙线 x = facing × bodyWidth / 2；原点是脚底中心。
    func climbRig(_ pose: PetPose) -> (Rig, Bool) {
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let tired = min(1, max(0, pose.props.tired))
        let hug = false   // 窗口边也用攀岩姿势（旧的"抱着边爬"手长腿短）
        let l = hug ? hugLimbs(pose) : climbLimbs(pose)
        // 抱着窗口边时身子贴得更紧
        let shift = hug ? Self.climbShift + 6 : Self.climbShift
        var r = Rig(lift: l.lift, headDY: l.headDY, look: l.look, face: l.face)
        r.armRFront = hug
        if let e = expressionFace(pose.expression), pose.expression != .normal { r.face = e }
        // 脑袋不跟着身子挪：边缘留在墙线上（看墙时屏幕那一侧会多鼓出 look.dx × 4，一并扣掉）
        r.headDX = -shift - 5 - l.look.dx * 4
        // 累了：沿着墙（竖直方向）发抖，不把手脚抖离墙
        let shake = jitter(pose.time, 0.7 * tired)
        let local = CGAffineTransform(translationX: shift * Self.k, y: shake)
        return terrainRig(r, pose, f: f, local: local, near: l.near, far: l.far,
                          footL: CGPoint(x: l.footL.x, y: l.footL.y + shake), footR: CGPoint(x: l.footR.x, y: l.footR.y + shake),
                          legsFront: true)
    }

    /// 翻上窗口顶的一个关键姿势（朝右写，点坐标，原点是窗口顶角，窗口在 x > 0、y < 0）
    private struct MantleKey {
        var pos: CGPoint        // 骨架脚底原点放在哪
        var angle: CGFloat      // 整体绕脚底转多少（负 = 往窗口那边趴）
        var shift: CGFloat      // 躯干往墙那边挪多少（参考像素，同攀岩）
        var headOff: CGFloat    // 脑袋相对原位的水平偏移（参考像素，不含 shift）
        var headTilt: CGFloat
        var near: CGPoint, far: CGPoint, footL: CGPoint, footR: CGPoint
        var look: CGVector
        var face: Face
    }

    /// 翻上去：0 贴在墙上、一只手刚扒到边 → 0.35 两手撑在顶上把身子拉起来、头露出边 →
    /// 0.7 肚子压在边角上、一条腿翻上来 → 1 站在顶上（脚底中心 x = facing × bodyWidth / 2、y = 0）
    func mantleRig(_ pose: PetPose) -> (Rig, Bool) {
        let m = Self.metrics
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let p = min(1, max(0, pose.stanceProgress))
        let half = m.bodyWidth / 2
        let k = Self.k
        let shift = Self.climbShift
        let handX = half - 4.8, footX = half - 4.5
        // 0：和攀岩时扒着不动一样（墙线从 x = bodyWidth / 2 平移到 0），高的那只手搭到顶边上
        let y0: CGFloat = 4.5 - 66
        let k0 = MantleKey(pos: CGPoint(x: -half, y: y0), angle: 0, shift: shift, headOff: -5 - 0.75 * 4, headTilt: 0,
                           near: CGPoint(x: 0.8, y: 4.5), far: CGPoint(x: handX - half, y: y0 + 52),
                           footL: CGPoint(x: footX - half, y: y0 + 4.4), footR: CGPoint(x: footX - half, y: y0 + 16.4),
                           look: CGVector(dx: 0.75, dy: 0.3), face: .prompt)
        // 0.35：两手撑在顶上，身子拉上来，屏幕露出边；脚在墙上蹬
        let y1: CGFloat = -33
        let k1 = MantleKey(pos: CGPoint(x: -half + 1, y: y1), angle: -0.1, shift: shift, headOff: -4, headTilt: 0.05,
                           near: CGPoint(x: 11, y: 4.5), far: CGPoint(x: 4, y: 4.5),
                           footL: CGPoint(x: -4.5, y: y1 + 3), footR: CGPoint(x: -4.5, y: y1 + 15),
                           look: CGVector(dx: 0.7, dy: 0.15), face: .squint)
        // 0.7：肚子压在边角上（躯干中心放在边角外上方），身子往窗口那边趴，一条腿翻上来踩在顶上，另一条还挂在墙上
        let a2: CGFloat = -1.05, s2: CGFloat = 8
        let torso = CGPoint(x: s2 * k, y: (199 - 164) * k).applying(CGAffineTransform(rotationAngle: a2))
        let k2 = MantleKey(pos: CGPoint(x: 3 - torso.x, y: 7 - torso.y), angle: a2, shift: s2, headOff: -1, headTilt: 0.55,
                           near: CGPoint(x: 24, y: 4.5), far: CGPoint(x: 15, y: 4.5),
                           footL: CGPoint(x: -4.5, y: -11), footR: CGPoint(x: 5, y: 4.4),
                           look: CGVector(dx: 0.6, dy: 0), face: .squint)
        // 1：站在顶上，和普通站姿一样（手垂着、脚并着）
        let k3 = MantleKey(pos: CGPoint(x: half, y: 0), angle: 0, shift: 0, headOff: 0, headTilt: 0,
                           near: CGPoint(x: half + 36 * k, y: 23 * k), far: CGPoint(x: half - 36 * k, y: 23 * k),
                           footL: CGPoint(x: half - 13 * k, y: 8.5 * k), footR: CGPoint(x: half + 13 * k, y: 8.5 * k),
                           look: .zero, face: .happy)
        if p >= 0.98 {
            // 已经站稳：直接用站姿的骨架（方块腿、手垂着），免得和后面的 stand 接不上
            let r = Rig(face: .happy)
            var out = r
            out.pre = facingPre(CGAffineTransform(translationX: half, y: 0), f)
            return (out, f < 0)
        }
        let keys = [k0, k1, k2, k3]
        let stops: [CGFloat] = [0, 0.35, 0.7, 0.98]
        var i = 0
        while i < 2 && p > stops[i + 1] { i += 1 }
        let raw = (p - stops[i]) / (stops[i + 1] - stops[i])
        let u = smooth(raw)
        let a = keys[i], b = keys[i + 1]
        // 用力的时候身子微微发抖
        let strain = jitter(pose.time, 0.45, salt: 1) * sin(.pi * raw) * (i < 2 ? 1 : 0.4)
        let pos = lerp(a.pos, b.pos, u)
        let angle = lerp(a.angle, b.angle, u)
        let sh = lerp(a.shift, b.shift, u)
        var r = Rig()
        r.look = CGVector(dx: lerp(a.look.dx, b.look.dx, u), dy: lerp(a.look.dy, b.look.dy, u))
        r.face = u < 0.5 ? a.face : b.face
        if i == 2 && raw > 0.6 { r.face = .happy }
        r.headDX = -sh + lerp(a.headOff, b.headOff, u)
        r.headTilt = lerp(a.headTilt, b.headTilt, u)
        let local = CGAffineTransform(translationX: sh * k, y: 0)
            .concatenating(CGAffineTransform(rotationAngle: angle))
            .concatenating(CGAffineTransform(translationX: pos.x, y: pos.y + strain))
        return terrainRig(r, pose, f: f, local: local,
                          near: lerp(a.near, b.near, u), far: lerp(a.far, b.far, u),
                          footL: lerp(a.footL, b.footL, u), footR: lerp(a.footR, b.footR, u), legsFront: true)
    }

    /// 倒挂（长臂猿式）：两只手抓着天花板，身子吊在下面，腿悬空晃。
    /// 天花板在 y = height，最低点 y = 0。手的位置按最终坐标钉在天花板上，身子绕天花板摆。
    func hangRig(_ pose: PetPose) -> (Rig, Bool) {
        let m = Self.metrics
        let t = pose.time
        let tired = min(1, max(0, pose.props.tired))
        let moving = abs(pose.velocity.dx) > 5
        let d: CGFloat = moving ? (pose.velocity.dx > 0 ? 1 : -1) : (pose.facing >= 0 ? 1 : -1)
        let mirror = d < 0
        // 吊着时脑袋缩进肩膀，腿蜷短一点，才放得进 height 这么高
        var r = Rig(lift: 7, headDY: -17)
        r.face = expressionFace(pose.expression) ?? Self.idle.rig(at: t).face
        let ceilingY = m.height - 3.5  // 手心的高度（手是半径约 4.7 点的圆头）
        let hands: (front: CGPoint, back: CGPoint)
        let swing: CGFloat
        var legPh = CGFloat(t) * (1 - 0.5 * tired)
        if moving {
            // 两手交替往前抓：抓住的手相对身体往后退，另一只从后面荡到前面（中途离开天花板一点）
            let stride: CGFloat = 50
            let u = CGFloat(pose.moveTime) * max(pose.moveSpeed, abs(pose.velocity.dx)) / stride
            let q = u.truncatingRemainder(dividingBy: 2)
            let half = q.truncatingRemainder(dividingBy: 1)
            let hold = CGPoint(x: d * stride * (0.5 - half), y: ceilingY)
            let reach = CGPoint(x: d * stride * (half - 0.5), y: ceilingY - sin(.pi * half) * 9)
            hands = q < 1 ? (hold, reach) : (reach, hold)
            swing = -d * 0.13 * cos(2 * .pi * half)
            legPh = u * 2.2
            r.gripFront = true  // 两手交替经过头顶，手掌要盖在脑袋前面才看得见
            r.look = CGVector(dx: 0.5, dy: 0.1)
        } else {
            let w = m.bodyWidth * 0.5
            hands = (CGPoint(x: d * w, y: ceilingY), CGPoint(x: -d * w, y: ceilingY))
            r.gripFront = false
            swing = CGFloat(sin(t * 1.5)) * 0.05 * (1 - 0.4 * tired)
        }
        if tired > 0.4 {
            r.face = sin(t * 6) > -0.3 ? .pant : .squint
            r.headDY -= 1
        }
        // 发抖沿着天花板（横向）
        let shake = jitter(t, 0.8 * tired)
        r.pre = CGAffineTransform(translationX: shake, y: m.height).rotated(by: swing).translatedBy(x: 0, y: -m.height)
        // 腿：短短地垂着，前后交替晃
        let a = sin(legPh * 2.4) * 5, b = sin(legPh * 2.4 + 2.2) * 5
        r.legs = .feet(CGPoint(x: 80 + a, y: 187), CGPoint(x: 112 + b, y: 187), front: true)
        // 骨架右手（side +1）是前面那只：镜像后正好朝 d
        r.armR = pin(hands.front, pose, r, mirror: mirror)
        r.armL = pin(hands.back, pose, r, mirror: mirror)
        return (r, mirror)
    }

    /// 坐在窗口顶边上：屁股（身体底边）在原点，腿垂到边下面轮流晃，两手撑在边上
    func sitEdgeRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let gesture = upperBody(pose)
        var (r, m) = gesture ?? (sitIdle(pose), false)
        r.lift = 0
        r.squat = max(r.squat, 0) + 13  // 身体底边正好落在原点
        if gesture == nil {
            r.armL = .abs(56, 197); r.armR = .abs(136, 197)
            if pose.look.length > 0.15 {
                let len = pose.look.length
                r.look = CGVector(dx: pose.look.dx / len, dy: pose.look.dy / len) * min(1, len * 1.4)
                if r.look.dx < -0.3, r.face == .prompt { r.face = .promptLeft }
            }
        }
        // 两条腿轮流往前踢（画面上就是脚一上一下、一前一后）
        let s1 = CGFloat(sin(t * 3.4)), s2 = CGFloat(sin(t * 3.4 + .pi))
        let foot = { (side: CGFloat, s: CGFloat) -> CGPoint in
            CGPoint(x: 96 + side * 16 - s * 3, y: 234 - max(0, s) * 11)
        }
        r.legs = .feet(foot(-1, s1), foot(1, s2), front: true)
        r.legL = (0, 0); r.legR = (0, 0)
        return (r, m)
    }

    /// 趴在窗口顶边上往下看：身子平趴在边上（骨架转 -90°，躯干贴着 y = 0），大脑袋再转回来立着，
    /// 下巴搁在边上、稍微探到边下面一点，屏幕往下滑着看窗口里面；两只手扒在下巴两边，后面的腿翘起来轮流晃。
    /// 原点在整个身子（脚尖到脑袋前沿）中间的正下方
    func peekOverRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        var r = Rig()
        let idle = Self.idle.rig(at: t).face
        r.face = expressionFace(pose.expression) ?? (idle == .blink ? .blink : .wide)
        // 好奇地往下看，偶尔歪一下头
        r.look = CGVector(dx: 0.15 + 0.1 * CGFloat(sin(t * 0.9)), dy: -0.7)
        r.headTilt = .pi / 2 + 0.06 * CGFloat(sin(t * 1.3))
        // 躯干（骨架 x 半宽 12.5 点 + 描边）贴着边；骨架 +y 转过去朝 facing
        let pos = CGPoint(x: -37, y: 13.6)
        // 脑袋要挪到的位置（最终坐标里的位移，点）：往前伸、往下沉到下巴过边
        let neck = CGPoint(x: pos.x + 22.4, y: pos.y)
        let want = CGPoint(x: 13 - (neck.x + 0.4), y: -4 - (neck.y - 1.5))
        // 骨架转了 -90°：骨架 x = 最终的 -y，骨架 y = 最终的 x；再扣掉看东西时脑袋自带的位移
        r.headDX = -want.y / k - r.look.dx * 4
        r.headDY = want.x / k - (r.look.dy * 3 - max(0, -r.look.dy) * 6)
        let local = CGAffineTransform(rotationAngle: -.pi / 2).concatenating(CGAffineTransform(translationX: pos.x, y: pos.y))
        // 腿从屁股往后上方翘，两条轮流晃（骨架左腿在上面那条）
        let hipUp = CGPoint(x: pos.x + 7.2, y: pos.y + 4.6), hipDown = CGPoint(x: pos.x + 7.2, y: pos.y - 4.6)
        let kick = { (hip: CGPoint, ph: Double) -> CGPoint in
            let a = 1.0 + 0.55 * CGFloat(sin(t * 3.6 + ph))
            return CGPoint(x: hip.x - 10 * cos(a), y: hip.y + 10 * sin(a))
        }
        // 手扒在下巴两边的边上
        return terrainRig(r, pose, f: f, local: local,
                          near: CGPoint(x: 37, y: 3.8), far: CGPoint(x: -11, y: 3.8),
                          footL: kick(hipUp, 0), footR: kick(hipDown, 2.4), legsFront: false)
    }

    /// 门边探头（朝右写：门框线 x = 0，屋里在右边，原点是门框线上脚下那一点）。
    /// 脚站在门框外（`peekFootX`），整个身子绕脚底往屋里歪 `peekLean`，大脑袋再顺着脖子往屋里探 `peekHeadDX`，
    /// 只转回来一点（`headTilt`），躯干留在门框外；靠门框那只手（骨架右手 = 挂载点 hand）扒在门框线上、下巴底下，
    /// 手掌盖在脑袋前面。屏幕往屋里、往 pose.look 那边滑。stanceProgress 0 → 1 连续插值：歪得更多、脑袋探得更远、
    /// 手从门框后面伸出来扒住
    private static let peekFootX: CGFloat = -17
    private static let peekLean: (CGFloat, CGFloat) = (0.08, 0.28)
    private static let peekHeadDX: (CGFloat, CGFloat) = (-22, 30)

    func peekSideRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        let p = smooth(min(1, max(0, pose.stanceProgress)))
        var r = Rig()
        r.face = expressionFace(pose.expression) ?? Self.idle.rig(at: t).face
        // 视线：按 pose.look（屏幕坐标）换到朝右写的骨架里，总是带一点往屋里看
        let lx = pose.look.dx * f, ly = pose.look.dy
        let len = max(0.001, sqrt(lx * lx + ly * ly))
        let s = min(1, len * 1.4)
        r.look = len > 0.15 ? CGVector(dx: max(0.35, lx / len * s), dy: ly / len * s) : CGVector(dx: 0.6, dy: 0)
        if r.look.dx < -0.3, r.face == .prompt { r.face = .promptLeft }
        r.headDX = lerp(Self.peekHeadDX.0, Self.peekHeadDX.1, p)
        r.headTilt = lerp(0.03, 0.1, p) + 0.02 * CGFloat(sin(t * 1.3))
        // 轻轻呼吸：身子歪的角度跟着一起一伏
        let lean = lerp(Self.peekLean.0, Self.peekLean.1, p) + 0.008 * CGFloat(sin(t * 2.2))
        let foot = Self.peekFootX
        let local = CGAffineTransform(rotationAngle: -lean).concatenating(CGAffineTransform(translationX: foot, y: 0))
        // 手：p < 0.3 还藏在门框后面，之后伸出来扒住门框（手心在门框线里面一点、下巴底下）
        let h = smooth((p - 0.3) / 0.7)
        let near = lerp(CGPoint(x: -7, y: 15), CGPoint(x: 2.5, y: 18), h)
        // 另一只手垂在门框外的身后
        let far = CGPoint(x: foot - 13, y: 9)
        return terrainRig(r, pose, f: f, local: local, near: near, far: far,
                          footL: CGPoint(x: foot - 13 * k, y: 8.5 * k), footR: CGPoint(x: foot + 13 * k, y: 8.5 * k),
                          legsFront: false)
    }

    /// 站在边缘快掉下去：身子往悬空那边（facing）歪，两手画圈乱挥，后脚翘起，脸紧张地往下看
    func teeterRig(_ pose: PetPose) -> (Rig, Bool) {
        let t = pose.time
        let mirror = pose.facing < 0
        let ph = CGFloat(t * 9)
        var r = Rig(face: sin(t * 5) > 0 ? .wide : .wavy)
        r.tilt = -(0.2 + 0.07 * CGFloat(sin(t * 6)))
        r.headDX = 3
        r.look = CGVector(dx: 0.55, dy: -0.55)
        r.armR = .windmill(ph)
        r.armL = .windmill(ph + 2.2)
        r.legL = (dx: -5, lift: 6 + 3 * CGFloat(sin(t * 6)))
        return (r, mirror)
    }
}
