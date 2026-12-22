import CoreGraphics
import Foundation

/// 0.3.0「屏幕就是地形」的六种站姿：攀岩（窗口侧边是抱着爬）、翻上窗口顶、倒挂、坐边、趴边往下看、站不稳。
///
/// 做法：
/// - 攀岩、翻上去、趴边、坐边、站不稳都用部件拼（侧身的画法照原版 Walking 第 5 帧以后：背面描阴影、远处手脚用阴影色）；
/// - 倒挂 = 原版走路帧上下翻过来（脚抓着天花板，朝向不变）。翻转只做上下翻，像素一格对一格，不会走样；
///   挂载点用原图算好的再跟着一起变换。
///
/// 原点约定严格按 Pose/PetPose.swift 里每个站姿的注释（单位换成精灵像素，1 像素 = ClawdRenderer.pixel 点）：
/// - climb：脚底中心为原点，墙在 x = facing × bodyWidth / 2（身体靠墙那一侧的边），身体竖直占 y = 0…height；
/// - mantle：原点是窗口顶角，墙线 x = 0、顶边 y = 0，按 stanceProgress 分段；
/// - hang：天花板在 y = height，最低点 y = 0；
/// - sitEdge / peekOver / teeter：原点就在边上。
enum ClawdTerrain {
    /// 整数正交变换（旋转 90° 的倍数 / 翻转），作用在“脚底中心为原点、y 向上”的精灵像素坐标上：
    /// X = xx·x + xy·y + tx，Y = yx·x + yy·y + ty
    struct Xf: Hashable {
        var xx: Int, xy: Int, yx: Int, yy: Int
        var tx: CGFloat, ty: CGFloat

        /// 上下翻：脚朝上，朝向不变
        static func flipV(_ tx: CGFloat, _ ty: CGFloat) -> Xf { Xf(xx: 1, xy: 0, yx: 0, yy: -1, tx: tx, ty: ty) }

        func apply(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: CGFloat(xx) * x + CGFloat(xy) * y + tx, y: CGFloat(yx) * x + CGFloat(yy) * y + ty)
        }

        /// 逆变换（正交矩阵的逆就是转置）
        func invert(_ X: CGFloat, _ Y: CGFloat) -> CGPoint {
            let u = X - tx, v = Y - ty
            return CGPoint(x: CGFloat(xx) * u + CGFloat(yx) * v, y: CGFloat(xy) * u + CGFloat(yy) * v)
        }
    }

    private struct Key: Hashable {
        var clip: ObjectIdentifier
        var frame: Int
        var xf: Xf
    }

    private static var cache: [Key: (ClawdSprites.Clip, CGVector)] = [:]

    /// 把某一帧按 xf 变换成单帧 Clip。返回的 Clip 锚点在 (0, 0)，配套的 shift 让 draw / anchors 的换算正好落在变换后的位置
    /// （Pick.shift 是精灵像素、y 向下：shift = (左边, -上边)）。
    static func transformed(_ c: ClawdSprites.Clip, _ frame: Int, _ xf: Xf) -> (ClawdSprites.Clip, CGVector) {
        let f = c.clamped(frame)
        let key = Key(clip: ObjectIdentifier(c), frame: f, xf: xf)
        if let hit = cache[key] { return hit }

        // 原图四个角变换后的包围盒
        let corners = [(-c.ax, c.ay - CGFloat(c.h)), (CGFloat(c.w) - c.ax, c.ay - CGFloat(c.h)),
                       (-c.ax, c.ay), (CGFloat(c.w) - c.ax, c.ay)].map { xf.apply($0.0, $0.1) }
        let left = corners.map(\.x).min()!, right = corners.map(\.x).max()!
        let bottom = corners.map(\.y).min()!, top = corners.map(\.y).max()!
        let nw = Int((right - left).rounded()), nh = Int((top - bottom).rounded())

        let src = c.frames[f]
        var px = [UInt8](repeating: 255, count: nw * nh)
        for ny in 0..<nh {
            for nx in 0..<nw {
                // 新像素中心 → 原图里的像素
                let u = xf.invert(left + CGFloat(nx) + 0.5, top - CGFloat(ny) - 0.5)
                let sx = Int((u.x + c.ax - 0.5).rounded()), sy = Int((c.ay - u.y - 0.5).rounded())
                if sx >= 0, sx < c.w, sy >= 0, sy < c.h { px[ny * nw + nx] = src[sy * c.w + sx] }
            }
        }

        // 挂载点：原图算好的点一起变换（旋转后的图自动算不准：手的判定依赖“上下”）
        func pt(_ s: CGPoint) -> CGPoint {
            let q = xf.apply(s.x - c.ax, c.ay - s.y)
            return CGPoint(x: q.x - left, y: top - q.y)
        }
        func rect(_ r: CGRect) -> CGRect {
            let a = pt(CGPoint(x: r.minX, y: r.minY)), b = pt(CGPoint(x: r.maxX, y: r.maxY))
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        }
        let a0 = c.anchors[f]
        let clip = ClawdSprites.Clip(name: "\(c.name)·xf", w: nw, h: nh, ax: 0, ay: 0, palette: c.palette, frames: [px]) { a in
            a.body = rect(a0.body)
            a.eyes = a0.eyes.map(rect).sorted { $0.minX < $1.minX }
            a.headTop = pt(a0.headTop)
            a.face = pt(a0.face)
            a.mouth = pt(a0.mouth)
            a.handL = pt(a0.handL)
            a.handR = pt(a0.handR)
            a.reliable = a0.reliable
        }
        let out = (clip, CGVector(dx: left, dy: -top))
        cache[key] = out
        return out
    }

    private static var handCache: [String: ClawdSprites.Clip] = [:]

    /// 部件拼的一帧，两只手的挂载点手动指定（手垂在身体下部 4 行里时自动算不出来），头顶也可以手动指定
    /// （横趴着时头在身体一端，不在身体框正中）。坐标和 Fig.hand 一样：相对身体方块左上角的精灵像素
    /// face / body 也可以手动指定（门边探头：身体是台阶，自动算的脸和身体框会落到门框外的屁股上）。
    /// face 给了时 mouth 在它下面两格
    static func clip(_ f: Fig, hands l: (CGFloat, CGFloat), _ r: (CGFloat, CGFloat), head: (CGFloat, CGFloat)? = nil,
                     face: (CGFloat, CGFloat)? = nil, body: CGRect? = nil) -> ClawdSprites.Clip {
        var key = "\(f)#\(l)#\(r)#\(head.map { "\($0)" } ?? "-")"
        if face != nil || body != nil { key += "#\(face.map { "\($0)" } ?? "-")#\(body.map { "\($0)" } ?? "-")" }
        if let c = handCache[key] { return c }
        let base = ClawdParts.clip(f)
        let tx = CGFloat(ClawdParts.AX + f.x), ty = CGFloat(ClawdParts.AY - f.ground - f.h)
        let c = ClawdSprites.Clip(name: "parts", w: base.w, h: base.h, ax: ClawdParts.AX, ay: ClawdParts.AY,
                                  palette: base.palette, frames: base.frames) { a in
            a.handL = CGPoint(x: tx + l.0, y: ty + l.1)
            a.handR = CGPoint(x: tx + r.0, y: ty + r.1)
            if let head { a.headTop = CGPoint(x: tx + head.0, y: ty + head.1) }
            if let face {
                a.face = CGPoint(x: tx + face.0, y: ty + face.1)
                a.mouth = CGPoint(x: tx + face.0, y: ty + face.1 + 2)
            }
            if let body { a.body = body.offsetBy(dx: tx, dy: ty) }
        }
        handCache[key] = c
        return c
    }

    // MARK: 部件拼的身体（都按朝右、站立的方向拼，需要时再变换）

    typealias R = ClawdParts.R
    typealias Fig = ClawdParts.Fig

    /// 视线（y 向上的单位向量）→ 部件的眼睛偏移（精灵 y 向下）
    static func lookCells(_ v: CGVector) -> (Int, Int) {
        (Int(min(1, max(-1, v.dx * 1.2)).rounded()), Int(min(1, max(-1, -v.dy * 1.2)).rounded()))
    }

    /// 累了就是半闭眼（眨眼、睡着、头晕照常）
    static func tiredEyes(_ pose: PetPose) -> ClawdParts.Eyes {
        let e = ClawdParts.eyes(for: pose)
        return pose.props.tired > 0.6 && e == .open ? .flat : e
    }

    // MARK: 攀岩（朝右拼：墙在身体右边 x = 16，也就是脚底中心右边 bodyWidth / 2）

    /// 部件拼好的一帧，带上挂载点（相对身体左上角的精灵像素）：两只手，以及可选的头顶
    struct Framed {
        var fig: Fig
        var hands: ((CGFloat, CGFloat), (CGFloat, CGFloat))
        var head: (CGFloat, CGFloat)? = nil
        var face: (CGFloat, CGFloat)? = nil
        var body: CGRect? = nil
        var clip: ClawdSprites.Clip { ClawdTerrain.clip(fig, hands: hands.0, hands.1, head: head, face: face, body: body) }
    }

    /// 侧身那只眼睛的位置（靠墙那只手顺着墙伸上去会挡住最边上两列，所以往里收一点）
    static let sideEye = (10, 2)

    /// 攀岩的一个姿势。侧面对着观众（照原版 Walking 第 5 帧以后的侧身：背面那一侧描阴影，
    /// 远处的手脚是阴影色、近处的是身体色），脸朝墙，只露出一只眼睛。
    /// - nearHigh：伸高的是近处那只手（另一只收在胸前）
    /// - reach：高处那只手伸出身体顶多少格
    /// - lift：身体被蹬起来几格（0 / 1）。脚底还是在 y = 0，所以腿跟着变长
    /// - near / far：靠墙那两条腿的长度（不算 lift），≤ 2 就是弯起来踩在高处（脚尖朝墙）
    /// - back：背面那两条腿的长度（不算 lift）
    /// - glance：回头看观众（两只眼睛转到背面那一侧）
    static func climbFig(nearHigh: Bool, reach: Int, lift: Int, near: Int, far: Int, back: (Int, Int),
                         eyes: ClawdParts.Eyes, look: (Int, Int), glance: Bool = false) -> Framed {
        var f = Fig()
        f.ground = 4 + lift
        // 背面两列阴影（侧身的厚度）
        var over = [R(0, 0, 2, 12, .shade)]
        if nearHigh {
            // 近处的手顺着墙往上伸：身体色，压在身上的那截描阴影边；远处的手在胸前按着墙，透出一小块阴影
            over += [R(13, -reach, 3, reach + 4), R(12, 0, 1, 4, .shade), R(12, 4, 4, 1, .shade), R(13, 7, 3, 2, .shade)]
            f.arms = []
        } else {
            // 远处的手伸高：阴影色，只露出身体顶上那截；近处的手收在胸前、手掌按在墙上
            f.arms = [R(13, -reach, 3, reach + 1, .shade)]
            over += [R(12, 5, 4, 2), R(11, 5, 1, 2, .shade), R(11, 7, 5, 1, .shade)]
        }
        f.over = over
        // 靠墙的腿：蹬直的贴着墙（脚尖顶在墙上），弯起来的往里收、脚尖斜着踩到墙上高一点的地方
        func wallLeg(_ len: Int, _ ink: ClawdParts.Ink) -> [R] {
            let l = len + lift
            if len <= 2 { return [R(11, 0, 2, l, ink), R(13, l - 1, 3, 1, ink)] }
            return [R(14, 0, 2, l, ink)]
        }
        // 背面的两条腿悬着（够不着墙）。远的先画，近的盖在上面
        f.legs = [R(1, 0, 2, back.0 + lift, .shade)] + wallLeg(far, .shade) + [R(5, 0, 2, back.1 + lift)] + wallLeg(near, .body)
        if glance {
            f.eyes = eyes
            f.eyeL = (2, 2)
            f.eyeR = (7, 2)
            f.look = (0, 0)
        } else {
            f.eyes = .none
            f.eyesR = eyes
            f.eyeR = sideEye
            f.look = look
        }
        let high = (CGFloat(14.5), CGFloat(-reach) + 0.5)
        let chest = (CGFloat(15.5), CGFloat(6))
        return Framed(fig: f, hands: (high, chest))
    }

    /// 两只手抓在任意高度的攀岩姿势（攀岩节奏用）。手的高度用"身体方块里的行"表示：0 是身体顶行，负数在头顶上方
    /// - nearRow / farRow：近处（身体色）和远处（阴影色）那只手的行
    /// - 其余参数同 climbFig
    static func climbGrip(nearRow rn: Int, farRow rf: Int, lift: Int, near: Int, far: Int, back: (Int, Int),
                          eyes: ClawdParts.Eyes, look: (Int, Int), glance: Bool = false, backKick: Int = 0,
                          reach: Bool = false) -> Framed {
        var f = Fig()
        f.ground = 4 + lift
        var over = [R(0, 0, 2, 12, .shade)]
        // 远处的手：在身体顶上方时露出一截（阴影色，画在身体后面）；在身体范围里就藏在身后，只透出一小块阴影
        if rf <= 0 {
            f.arms = [R(13, rf, 3, 1 - rf, .shade)]
        } else {
            f.arms = []
            over.append(R(13, min(rf, 9), 3, 2, .shade))
        }
        // 近处的手：高过肩膀就是一条顺着墙竖起来的胳膊；在胸前就是按在墙上的手掌
        if rn <= 3 {
            over += [R(13, rn, 3, 4 - rn), R(12, max(0, rn), 1, 4 - max(0, rn), .shade), R(12, 4, 4, 1, .shade)]
        } else {
            let r = min(rn, 9)
            over += [R(12, r, 4, 2), R(11, r, 1, 2, .shade), R(11, r + 2, 5, 1, .shade)]
        }
        // 爬窗口边：手越过墙线扒在窗口这一侧（露出两格），远处的手露出一个指尖
        if reach {
            over.append(R(16, min(max(rn, -2), 9) + (rn <= 3 ? 0 : 0), 2, 2))
            f.arms.append(R(16, min(max(rf, -1), 9) + 1, 1, 1, .shade))
        }
        f.over = over
        func wallLeg(_ len: Int, _ ink: ClawdParts.Ink) -> [R] {
            let l = len + lift
            // 抬起来的腿：膝盖弯着，脚往墙那边横着踩上去（脚尖碰到墙线）
            if len <= 2 { return [R(11, 0, 2, l, ink), R(11, l - 1, 5, 1, ink)] }
            // 蹬着的腿：竖着撑住，脚尖勾一格到墙线上
            return [R(14, 0, 2, l, ink), R(16, l - 1, 1, 1, ink)]
        }
        // 离墙远的两条腿也在爬：蹬着时伸直，抬起来时缩短、脚尖往墙那边勾
        func backLeg(_ x: Int, _ len: Int, _ ink: ClawdParts.Ink) -> [R] {
            let l = len + lift
            if len <= 2 { return [R(x + backKick, 0, 2, l, ink), R(x + backKick + 2, l - 1, 2, 1, ink)] }
            return [R(x, 0, 2, l, ink)]
        }
        f.legs = backLeg(1, back.0, .shade) + wallLeg(far, .shade) + backLeg(5, back.1, .body) + wallLeg(near, .body)
        if glance {
            f.eyes = eyes
            f.eyeL = (2, 2)
            f.eyeR = (7, 2)
            f.look = (0, 0)
        } else {
            f.eyes = .none
            f.eyesR = eyes
            f.eyeR = sideEye
            f.look = look
        }
        let nearPt = (CGFloat(14.5), CGFloat(rn) + 0.5)
        let farPt = (CGFloat(14.5), CGFloat(rf) + 0.5)
        return Framed(fig: f, hands: rn <= rf ? (nearPt, farPt) : (farPt, nearPt))
    }

    /// 按姿态里的攀岩节奏选一帧：手抓在行为层给的岩点高度上（取整到格子），腿和身子跟着"伸手 → 拉上去"变
    static func climbPose(_ pose: PetPose, eyes: ClawdParts.Eyes) -> Framed {
        let p = ClawdRenderer.pixel
        let ph = pose.climbPhase
        let even = pose.climbStep % 2 == 0
        // 腿：伸手时同侧的腿弯起来踩高；拉身子时蹬直、身子被顶起一格；停着两腿一长一短扒住
        // 四条腿交替两两一组爬（像螃蟹）：偶数下抬"靠墙近腿 + 后面远腿"，奇数下抬另外两条
        var lift = 0, near = 4, far = 3, back = (3, 4)
        if ph >= 0 && ph < 0.5 {
            (near, far, back) = even ? (1, 4, (1, 4)) : (4, 1, (4, 1))
        } else if ph >= 0.5 {
            lift = ph < 0.88 ? 1 : 0
            (near, far, back) = (4, 4, (4, 4))
        }
        // 本地 y → 身体方块里的行（身体顶行是 0，行往下数）。手掌是两格高，取中心
        func row(_ y: CGFloat) -> Int { Int((CGFloat(4 + lift + 12) - 1 - y / p).rounded()) }
        let moving = row(pose.climbHandY), other = row(pose.climbOtherHandY)
        // 偶数下动近处的手，奇数下动远处的手（停着时 step 已经加过 1，所以上一下动的手要倒过来算）
        let movingIsNear = ph >= 0 ? even : !even
        let rn = clamp(movingIsNear ? moving : other, -8, 9)
        let rf = clamp(movingIsNear ? other : moving, -8, 9)
        let look = pose.climbDir < 0 ? (0, 1) : (0, -1)
        let glance = ph < 0 && !pose.climbResting && pose.time.truncatingRemainder(dividingBy: 4.5) > 3.6
        let kick = 0
        return climbGrip(nearRow: rn, farRow: rf, lift: lift, near: near, far: far, back: back,
                         eyes: eyes, look: glance ? (0, 0) : look, glance: glance, backKick: kick, reach: pose.climbHug)
    }

    // MARK: 抱着窗口边爬（像爬树；朝右拼：窗口侧边在 x = 16，窗口在右边）

    /// 抱着窗口边的一个姿势：侧身、脸朝窗口，近处那只手横过身体、越过墙线搭在窗口这一侧（露出 2 格），
    /// 远处那只手藏在边后面，只在墙线外露出一个指尖；近处的腿也绕过墙线夹着边。
    /// - handRow：抱住的那只手在身体方块里的行（负数就是伸过了头顶）
    /// - ground：身体底边离脚线多高（2 是缩着、4 是伸直），腿跟着变长变短，脚底始终在 y = 0
    static func hugFig(handRow r: Int, ground: Int, eyes: ClawdParts.Eyes, look: (Int, Int), glance: Bool = false) -> Framed {
        var f = Fig()
        f.ground = ground
        var over = [R(0, 0, 2, 12, .shade)]
        if r >= 4 {
            // 手在胸前：小臂横过身体，越过墙线
            over += [R(9, r, 7, 2), R(16, r, 2, 2), R(8, r, 1, 2, .shade), R(8, r + 2, 8, 1, .shade), R(16, r + 1, 2, 1, .shade)]
        } else {
            // 手伸过头顶往上挪：顺着墙竖起来，手掌勾过墙线
            over += [R(13, r, 3, 5 - r), R(16, r, 2, 2), R(12, max(0, r), 1, 5 - max(0, r), .shade),
                     R(12, 5, 4, 1, .shade), R(16, r + 1, 2, 1, .shade)]
        }
        f.over = over
        // 远处那只手藏在边后面，只露出一个指尖
        f.arms = [R(16, max(r, -1) + 3, 1, 1, .shade)]
        // 腿：背面的悬着，靠墙的夹住边（脚尖绕过墙线）
        let l = ground
        f.legs = [R(1, 0, 2, max(1, l - 2), .shade), R(5, 0, 2, max(1, l - 1)),
                  R(13, 0, 2, l, .shade), R(15, l - 1, 2, 1, .shade),
                  R(10, 0, 2, l), R(12, l - 1, 6, 1)]
        if glance {
            f.eyes = eyes
            f.eyeL = (2, 2)
            f.eyeR = (7, 2)
        } else {
            f.eyes = .none
            f.eyesR = eyes
            f.eyeR = sideEye
            f.look = look
        }
        let hand = (CGFloat(17.5), CGFloat(r) + 1)
        let other = (CGFloat(16.5), CGFloat(max(r, -1) + 3) + 0.5)
        return Framed(fig: f, hands: (hand, other))
    }

    /// 像爬树一样一拱一拱：缩着抱住 → 手往上挪 → 身子蹭上去、腿伸直 → 腿收一点跟上。往下爬倒着放
    static func hugCycle(_ step: Int, down: Bool, eyes: ClawdParts.Eyes) -> Framed {
        let i = down ? 3 - step % 4 : step % 4
        let look = down ? (0, 1) : (0, -1)
        // 使劲蹭的那一拍眯眼
        let effort: ClawdParts.Eyes = eyes == .open ? .squeeze : eyes
        switch i {
        case 0: return hugFig(handRow: 4, ground: 2, eyes: eyes, look: look)
        case 1: return hugFig(handRow: -2, ground: 2, eyes: eyes, look: look)
        case 2: return hugFig(handRow: 0, ground: 4, eyes: effort, look: look)
        default: return hugFig(handRow: 4, ground: 3, eyes: eyes, look: look)
        }
    }

    /// 抱着边不动，每 4.5 秒回头看观众一眼
    static func hugStill(_ pose: PetPose) -> Framed {
        let glance = pose.time.truncatingRemainder(dividingBy: 4.5) > 3.6
        return hugFig(handRow: 4, ground: 3, eyes: tiredEyes(pose), look: (0, 0), glance: glance)
    }

    // MARK: 翻上窗口顶（朝右拼：墙线 x = 0，窗口在右边，顶边 y = 0）

    /// 翻上去的一帧：部件 + 平移（精灵像素，y 向下为正；部件的脚底中心在平移前的 (0, 0)）。
    /// 按进度分 6 段，平移都是整数格
    static func mantle(_ pose: PetPose) -> (Framed, CGVector) {
        let p = pose.stanceProgress
        let effort: ClawdParts.Eyes = pose.eyeOpen < 0.5 ? .flat : .squeeze
        if p < 0.15 {
            // 0：还贴在墙上，头顶刚到边，两只手伸上去勾住顶边（手指搭在窗口顶上）
            var k = climbFig(nearHigh: true, reach: 2, lift: 0, near: 4, far: 2, back: (3, 2),
                             eyes: tiredEyes(pose), look: (0, -1))
            k.fig.arms = [R(13, -2, 3, 3, .shade), R(16, -2, 2, 1, .shade)]
            // 两只手都在上面，去掉胸前那只
            k.fig.over.removeAll { $0.y == 7 && $0.ink == .shade }
            k.fig.over += [R(16, -1, 2, 1)]
            k.hands = ((17, -0.5), (17, -1.5))
            return (k, CGVector(dx: -8, dy: 16))
        }
        if p < 0.42 {
            // 0.35：两只手撑在顶边上往上拉，头露出边（身体还在墙外），使劲得眯眼
            var f = Fig()
            f.eyes = .none
            f.eyesR = effort
            f.eyeR = sideEye
            f.look = (1, 0)
            // 近手从肩膀弯过来，小臂平放在窗口顶上；远手在后面，露出一截
            f.over = [R(0, 0, 2, 12, .shade), R(13, 2, 3, 2), R(16, 2, 3, 2), R(12, 2, 1, 2, .shade), R(12, 4, 4, 1, .shade)]
            f.arms = [R(14, 1, 6, 3, .shade)]
            // 腿在墙上乱蹬
            f.legs = [R(1, 0, 2, 3, .shade), R(13, 0, 2, 2, .shade), R(15, 1, 1, 1, .shade), R(5, 0, 2, 4), R(9, 0, 2, 4)]
            return (Framed(fig: f, hands: ((18.5, 3), (19.5, 2.5))), CGVector(dx: -8, dy: 12))
        }
        if p < 0.6 {
            // 胳膊撑直，胸口拉过顶边，身体还在墙外
            var f = Fig()
            f.eyes = .none
            f.eyesR = effort
            f.eyeR = sideEye
            f.look = (1, 0)
            f.over = [R(0, 0, 2, 12, .shade), R(13, 5, 3, 4), R(16, 8, 3, 2), R(12, 5, 1, 4, .shade), R(12, 9, 7, 1, .shade)]
            f.arms = [R(16, 7, 4, 3, .shade)]
            f.legs = [R(1, 0, 2, 2, .shade), R(13, 0, 2, 4, .shade), R(5, 0, 2, 3), R(9, 0, 2, 2), R(11, 1, 1, 1)]
            return (Framed(fig: f, hands: ((17.5, 9), (19, 8.5))), CGVector(dx: -8, dy: 6))
        }
        if p < 0.82 {
            // 0.7：肚子压在边上、身子往前趴，一条腿甩上来翘在后面，另外两条还耷拉在墙外
            var f = Fig()
            f.x = -6
            f.ground = 0
            f.w = 17
            f.h = 10
            f.eyes = .none
            f.eyesR = effort
            f.eyeR = (12, 2)
            f.look = (1, 0)
            f.over = [R(0, 0, 2, 10, .shade)]
            // 两只手往前撑在顶上
            f.arms = [R(15, 7, 4, 3, .shade), R(17, 6, 3, 4)]
            f.legs = [R(0, 0, 2, 4, .shade), R(3, 0, 2, 3)]
            f.over += [R(-3, 2, 3, 2), R(-3, 4, 3, 1, .shade)]
            return (Framed(fig: f, hands: ((19.5, 9.5), (18.5, 9.5)), head: (11, 0)), CGVector(dx: 0, dy: 0))
        }
        if p < 0.95 {
            // 爬上来了，蹲着喘口气（转回正面）
            var f = Fig()
            f.ground = 2
            f.legs = Fig.legs([2, 2, 2, 2])
            f.arms = [R(-3, 7, 3, 3), R(16, 7, 3, 3)]
            f.eyes = pose.eyeOpen < 0.5 ? .flat : .happy
            return (Framed(fig: f, hands: ((-1.5, 9.5), (17.5, 9.5))), CGVector(dx: 8, dy: 0))
        }
        // 1：站在顶上，脚底中心在 x = bodyWidth / 2、y = 0
        var f = Fig()
        f.eyes = tiredEyes(pose)
        return (Framed(fig: f, hands: ((-2, 6), (18, 6))), CGVector(dx: 8, dy: 0))
    }

    /// 倒挂不动（翻转前）：脚固定抓着天花板，身体左右轻轻晃一格
    static func hangStill(_ pose: PetPose, look: CGVector) -> Fig {
        let tired = pose.props.tired > 0.6
        // 不累时慢慢晃；累了就是快速哆嗦
        let sway = tired ? [1, 0][Int(pose.time * 14) % 2] : [0, 1, 0, -1][Int(pose.time * 1.6) % 4]
        return ClawdParts.fig {
            $0.x = -8 + sway
            $0.legs = Fig.legs([4, 4, 4, 4], dx: -sway)
            $0.eyes = tiredEyes(pose)
            $0.look = lookCells(look)
        }
    }

    /// 坐在边上：屁股在原点（身体底边就是窗口边），手撑在身体两边，腿垂下去轮流前后晃
    static func sitEdge(_ pose: PetPose, flip: Bool) -> Fig {
        let lens: [[Int]] = [[5, 3, 5, 3], [4, 4, 4, 4], [3, 5, 3, 5], [4, 4, 4, 4]]
        let i = Int(pose.time * 5) % lens.count
        // 晃到最前面时外侧的腿往外踢一格
        var legs = Fig.legs(lens[i])
        if i == 0 { legs[3].x += 1 }
        if i == 2 { legs[0].x -= 1 }
        return ClawdParts.fig {
            $0.ground = 0
            $0.arms = [R(-3, 8, 3, 4), R(16, 8, 3, 4)]
            $0.legs = legs
            $0.eyes = ClawdParts.eyes(for: pose)
            $0.look = ClawdParts.look(for: pose, flip: flip)
        }
    }

    /// 趴在边上往下看（朝右拼）：身体平趴，肚子贴着边（身体底边 y = 0），比站着矮、长；
    /// 头在右边，两只手从头两边垂到边下面扒着，眼睛往下看；后面两条腿翘起来轮流晃。原点是身体中心正下方
    static func peekOver(_ pose: PetPose, look: (Int, Int)) -> Framed {
        var f = Fig()
        f.x = -9
        f.ground = 0
        f.w = 18
        f.h = 9
        // 背面（屁股那头）描阴影
        f.over = [R(0, 0, 2, 9, .shade)]
        // 头那一截：两只眼睛挨得近一点（侧着趴），默认往下看
        f.eyes = ClawdParts.eyes(for: pose)
        f.eyeL = (9, 4)
        f.eyeR = (14, 4)
        f.look = (look.0, max(0, look.1) + 1)
        // 两只手垂到边下面一点点扒着：远的阴影色、近的身体色
        f.arms = [R(15, 6, 2, 5, .shade), R(10, 6, 2, 5)]
        // 腿翘在后面轮流晃（相对身体顶边往上伸，四个相位）
        let kick = [(3, 1), (2, 2), (1, 3), (2, 2)][Int(pose.time * 4) % 4]
        f.legs = []
        f.arms += [R(1, -kick.0, 2, kick.0, .shade), R(-1, -kick.0, 2, 1, .shade),
                   R(4, -kick.1, 2, kick.1), R(2, -kick.1, 2, 1)]
        return Framed(fig: f, hands: ((11, 10.5), (16, 10.5)), head: (13, 0))
    }

    /// 门边探头（朝右拼：门框线 x = 0，屋里在右边，脚底 y = 0）。
    /// 身体照原版 16 × 12 那么多格，分成三段、每段 4 行：屁股那段整个藏在门框外，往上每段往屋里挪几格
    /// （整格台阶，不旋转），就是"上半身往里歪"；脑袋那段探进门框，两只眼睛挨得近、靠前（侧着脸），看 look。
    /// 一只手从门框边伸出来扒着（屁股那段的第 2～3 行，比胸口那段低一行，中间空一行，看得出是手）。
    /// 按 stanceProgress 分四档：每档是 (脑袋、胸口露进门框几格, 手露几格)。
    static func peekSide(_ pose: PetPose, look: (Int, Int)) -> Framed {
        let stages: [(head: Int, chest: Int, hand: Int)] = [(4, 1, 0), (6, 2, 1), (7, 3, 2), (8, 4, 3)]
        let p = pose.stanceProgress
        let s = stages[p < 0.25 ? 0 : p < 0.55 ? 1 : p < 0.85 ? 2 : 3]
        var f = Fig()
        // 身体方块就是屁股那段（4 行），右边缘贴着门框线（在 x = -1 那一列），整个在门框外
        f.x = -16
        f.ground = 4
        f.h = 4
        let dc = s.chest, dh = s.head
        // 胸口、脑袋两段画在 arms 里（在身体方块之前画、在眼睛之前画）；背后那只手垂在胸口那段后面
        f.arms = [R(dc, -4, 16, 4), R(dh, -8, 16, 4), R(dc - 3, -3, 3, 3)]
        // 扒着门框的手：门框线在方块里的 x = 16。手掌两行，下面描一行阴影（同原版搭在身上的手）
        if s.hand > 0 {
            f.over = [R(16, 1, s.hand, 2)]
            if s.hand > 1 { f.over.append(R(16, 3, s.hand, 1, .shade)) }
        }
        // 侧着脸：两只眼睛挨近、靠前（脑袋那段的右边留两格），第 1 行开始，上下左右各能转一格
        f.eyes = tiredEyes(pose)
        f.eyeL = (dh + 8, -7)
        f.eyeR = (dh + 12, -7)
        f.look = look
        let hand = (CGFloat(16) + CGFloat(max(1, s.hand)) / 2, CGFloat(2))
        let back = (CGFloat(dc) - 1.5, CGFloat(-1.5))
        // 脸（两眼之间）和身体框手动给：台阶身体自动算出来的会落在门框外的屁股那段上，围巾、墨镜、气泡就挂错地方。
        // 侧着脸：头顶（戴帽子的地方）在两眼正上方；身体框取脑袋、胸口两段靠前的 12 格（探进屋里的上半身）
        return Framed(fig: f, hands: (back, hand), head: (CGFloat(dh) + 11, -8), face: (CGFloat(dh) + 11, -6),
                      body: CGRect(x: dh + 4, y: -8, width: 12, height: 8))
    }

    /// 站不稳：身体往悬空那边探出去两格，后脚踮起来，两只手反方向画圈乱挥，眼睛瞪大
    static func teeter(_ pose: PetPose) -> Fig {
        // 一只手的四个位置（右手；左手镜像）：举高 → 平伸 → 往下 → 斜上
        let right = [R(16, -2, 3, 6), R(16, 3, 5, 3), R(16, 6, 3, 5), R(16, 1, 4, 4)]
        let leftArm = [R(-3, -2, 3, 6), R(-5, 3, 5, 3), R(-3, 6, 3, 5), R(-4, 1, 4, 4)]
        let i = Int(pose.time * 9) % 4
        // 身体前后晃一格（脚不动）
        let lean = i % 2 == 0 ? 2 : 1
        return ClawdParts.fig {
            $0.x = -8 + lean
            $0.legs = Fig.legs([3, 3, 4, 4], dx: -lean)
            $0.arms = [leftArm[(i + 2) % 4], right[i]]
            $0.eyes = pose.eyeOpen < 0.5 ? .flat : .tall
            $0.eyesR = pose.eyeOpen < 0.5 ? .flat : .open
        }
    }
}

extension ClawdRenderer {
    /// 地形站姿选帧。不是这几种时返回 nil
    func terrainPick(_ pose: PetPose) -> Pick? {
        let p = Self.pixel
        let m = Self.metrics
        let flip = pose.facing < 0
        let tired = clamp(pose.props.tired, 0, 1)
        /// 累了动作变慢
        let slow = Double(1 - 0.5 * tired)
        /// 累了哆嗦：一格的抖动
        let shake = tired > 0.6 && Int(pose.time * 14) % 2 == 0 ? 1 : 0
        /// 镜像之前（朝右时）的屏幕视线
        let look = CGVector(dx: flip ? -pose.look.dx : pose.look.dx, dy: pose.look.dy)

        func xf(_ c: ClawdSprites.Clip, _ f: Int, _ t: ClawdTerrain.Xf, dx: CGFloat = 0, dy: CGFloat = 0) -> Pick {
            let (clip, shift) = ClawdTerrain.transformed(c, f, t)
            return Pick(clip: clip, frame: 0, flip: flip, shift: CGVector(dx: shift.dx + dx, dy: shift.dy + dy))
        }
        func parts(_ f: ClawdParts.Fig) -> ClawdSprites.Clip { ClawdParts.clip(f) }

        switch pose.stance {
        case .climb:
            // 部件直接按新约定拼：脚底中心是原点，身体靠墙的边在 x = bodyWidth / 2，不用旋转
            let jitter = CGFloat(-shake)  // shift 是 y 向下，往上抖一格
            // 节奏由行为层定（一下一下：伸手 → 拉上去 → 可能歇一会儿），这里只按进度选帧
            let eyes = ClawdTerrain.tiredEyes(pose)
            // 只有停下来的时候才哆嗦
            let dy = pose.climbPhase < 0 ? jitter : 0
            let k = ClawdTerrain.climbPose(pose, eyes: eyes)
            return Pick(clip: k.clip, frame: 0, flip: flip, shift: CGVector(dx: 0, dy: dy))

        case .mantle:
            let (k, shift) = ClawdTerrain.mantle(pose)
            return Pick(clip: k.clip, frame: 0, flip: flip, shift: shift)

        case .hang:
            // 上下翻：脚线翻到 y = height（天花板），头顶翻到 y = 0
            let t = ClawdTerrain.Xf.flipV(0, m.height / p)
            let up = CGVector(dx: look.dx, dy: -look.dy)
            if abs(pose.velocity.dx) > 5 || pose.moveSpeed > 5 {
                // 倒挂着沿天花板走：原版走路循环翻过来
                let speed = max(pose.moveSpeed, abs(pose.velocity.dx))
                let s = Spec(sprite: "Walking", start: 4, loop: 5...9, fps: max(6, 19 * Double(speed) / 70) * slow)
                return xf(ClawdSprites.clip("Walking"), s.frame(at: pose.moveTime), t, dx: CGFloat(shake))
            }
            return xf(parts(ClawdTerrain.hangStill(pose, look: up)), 0, t)

        case .sitEdge:
            return Pick(clip: ClawdTerrain.clip(ClawdTerrain.sitEdge(pose, flip: flip), hands: (-1.5, 10), (17.5, 10)), frame: 0, flip: flip)

        case .peekOver:
            // 默认往下看，水平方向跟着 pose.look
            let k = ClawdTerrain.peekOver(pose, look: ClawdTerrain.lookCells(look))
            return Pick(clip: k.clip, frame: 0, flip: flip)

        case .teeter:
            return Pick(clip: parts(ClawdTerrain.teeter(pose)), frame: 0, flip: flip)

        case .peekSide:
            // 门边探头：原点在门框线上，按朝右拼、朝左镜像；眼睛跟着 pose.look 转一格
            let k = ClawdTerrain.peekSide(pose, look: ClawdTerrain.lookCells(look))
            return Pick(clip: k.clip, frame: 0, flip: flip)

        default:
            return nil
        }
    }
}
