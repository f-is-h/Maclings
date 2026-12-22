// Codex 1.0.0《创造亚当》：飞来伸手、半躺伸手

import CoreGraphics
import Foundation

extension CodexRenderer {
    // MARK: - 1.0.0《创造亚当》（两个都朝右写，朝左整体镜像；指尖高度按 Intent 里的约定）

    /// 食指、垂下来的手掌的粗细（参考像素）
    static let fingerWidth: CGFloat = 8, palmWidth: CGFloat = 15

    /// 从指尖外沿往回推：食指末端圆心 = 外沿 − 方向 ×（半个食指宽 + 描边）
    func fingerInset(_ o: CGFloat) -> CGFloat { Self.fingerWidth / 2 + o }

    /// 按最终坐标（点、脚底原点、朝右）给出的指尖外沿、食指方向，倒推食指末端和拳头圆心的位置
    private func pointerChain(tip: CGPoint, dir d: CGVector, finger: CGFloat, o: CGFloat) -> (fingerEnd: CGPoint, fist: CGPoint) {
        let k = Self.k
        let end = CGPoint(x: tip.x - d.dx * fingerInset(o) * k, y: tip.y - d.dy * fingerInset(o) * k)
        return (end, CGPoint(x: end.x - d.dx * finger * k, y: end.y - d.dy * finger * k))
    }

    /// 飞来伸手（上帝，v5 起 Codex 默认演）：照原画，整个人横过来往前飞（矢量画，连大脑袋一起转）。
    /// - 身子绕脖子往前倒 flyAlpha（快横着了），脑袋只转回来一点，头顶朝着前方的亚当、俯身往前下方看；
    /// - 两条腿用 .chain 往后拖直、膝盖微弯，一上一下扑腾（原画里上帝的腿在斗篷里往后伸）；
    /// - 前手的肩膀挪到身子前下角（flyShoulder），手臂从脑袋下面笔直地往前伸，攥着拳头伸出食指，
    ///   指尖外沿在 (flyTipX, flyTipHeight)；pose.creationTilt 绕肩膀再往下转（只有图标用）；
    /// - 后手往后上方张开，搂着斗篷里的小天使。
    /// 原点是脚底在地面上的那一点，放在脖子正下方。0～0.3 秒蹲一下，0.3～0.9 秒蹿起来、横过来、手伸出去，之后保持（轻轻上下浮）
    func flyReachRig(_ pose: PetPose) -> (Rig, Bool) {
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        let t = pose.gestureTime
        let crouch = smooth(CGFloat(t / 0.22)) * (1 - smooth(CGFloat((t - 0.28) / 0.14)))
        let u = smooth(CGFloat((t - 0.3) / 0.6))
        var r = Rig(squat: 6 * crouch)
        let alpha: CGFloat = Self.flyAlpha * u
        let bob = CGFloat(sin(pose.time * 2.1)) * 0.6 * u
        let neck0 = P(96, 140)
        let neck = CGPoint(x: lerp(neck0.x, Self.flyNeck.x, u), y: lerp(neck0.y, Self.flyNeck.y, u) + bob)
        let local = CGAffineTransform(translationX: -neck0.x, y: -neck0.y)
            .concatenating(CGAffineTransform(rotationAngle: -alpha))
            .concatenating(CGAffineTransform(translationX: neck.x, y: neck.y))
        r.pre = facingPre(local, f)
        r.headTilt = (Self.flyAlpha - Self.flyHeadLean) * u
        r.look = CGVector(dx: 0.55 * u, dy: -0.55 * u)
        // 飞到位以后两眼 | | 直直地盯着那根手指（对称的脸，朝左镜像也不会变成 _< 眨眼）
        r.face = pose.eyeOpen < 0.5 ? .blink : (u < 0.5 ? .happy : .bars)
        if let e = expressionFace(pose.expression), pose.expression != .normal { r.face = e }
        let mirror = f < 0
        let w = { (p: CGPoint) in CGPoint(x: f * p.x, y: p.y) }
        let ref = { (p: CGPoint) in self.refPoint(w(p), pose, r, mirror: mirror) }
        // 腿：往后拖直、膝盖微弯，一上一下扑腾
        let kick = CGFloat(sin(pose.time * 3.2)) * 1.4 * u
        // 躯干拉长（v6）：胯跟着往后挪，腿整体往后挪同样多
        r.torsoStretch = Self.flyStretch * u
        let st = r.torsoStretch
        let back = st * k
        let hipL = CGPoint(x: Self.hipX[0], y: Self.hipY + st), hipR = CGPoint(x: Self.hipX[1], y: Self.hipY + st)
        let hangL = CGPoint(x: Self.hipX[0], y: 199 + st), hangR = CGPoint(x: Self.hipX[1], y: 199 + st)
        func leg(_ hip: CGPoint, _ hang: CGPoint, _ knee: CGPoint, _ foot: CGPoint) -> [CGPoint] {
            [hip, lerp(CGPoint(x: hip.x, y: 188), ref(knee), u), lerp(hang, ref(foot), u)]
        }
        let n = Self.flyNeck
        r.legs = .chain(far: leg(hipL, hangL, CGPoint(x: n.x - 28 - back, y: n.y + 1 + kick), CGPoint(x: n.x - 47 - back, y: n.y - 3 + kick)),
                        near: leg(hipR, hangR, CGPoint(x: n.x - 26 - back, y: n.y - 8 - kick), CGPoint(x: n.x - 45 - back, y: n.y - 13 - kick)))
        // 前手：肩膀在身子前下角，手臂笔直；指尖 → 食指 → 拳头，按最终坐标定好再换回骨架坐标
        let o = max(3, pose.pixelCell * 1.05 / k)
        let sh = CGPoint(x: Self.flyShoulder.x, y: Self.flyShoulder.y + bob)
        let tilt = -pose.creationTilt
        func turn(_ p: CGPoint) -> CGPoint {
            let dx = p.x - sh.x, dy = p.y - sh.y
            return CGPoint(x: sh.x + dx * cos(tilt) - dy * sin(tilt), y: sh.y + dx * sin(tilt) + dy * cos(tilt))
        }
        let tip = turn(CGPoint(x: Self.flyTipX, y: Intent.flyTipHeight + bob))
        let d0 = Self.flyFingerDir
        let d = CGVector(dx: d0.dx * cos(tilt) - d0.dy * sin(tilt), dy: d0.dx * sin(tilt) + d0.dy * cos(tilt))
        let chain = pointerChain(tip: tip, dir: d, finger: 20, o: o)
        r.shoulderR = u > 0.3 ? ref(sh) : nil
        // 起飞前手垂在身边，飞到位时伸直；食指在后半段才伸出来
        let fist = lerp(CGPoint(x: 13.7 * (1 - u), y: 8.7), chain.fist, u)
        r.armR = pin(w(fist), pose, r, mirror: mirror)
        let g = smooth((u - 0.5) / 0.5)
        let a = ref(fist), b = ref(chain.fingerEnd)
        r.fingerR = CGVector(dx: (b.x - a.x) * g, dy: (b.y - a.y) * g)
        // 后手：往后上方张开，搂着斗篷里的小天使（斗篷按挂载点 otherHand 把一个小天使画在这只手底下）
        r.armL = pin(w(lerp(CGPoint(x: -13.7, y: 8.7), Self.flyBackHand, u)), pose, r, mirror: mirror)
        return (r, mirror)
    }

    /// 飞来伸手的几个参数（朝右写，点；原点是脖子正下方的地面）：身子往前倒多少、脑袋往前探多少（绝对角度）、脖子在哪、
    /// 肩膀（手臂的根）在哪、指尖的 x、食指方向、后手搂到哪里
    private static let flyAlpha: CGFloat = 1.4
    private static let flyHeadLean: CGFloat = 0.55
    private static let flyNeck = CGPoint(x: 0, y: 70)
    private static let flyShoulder = CGPoint(x: 6, y: 58)
    static let flyTipX: CGFloat = 50
    private static let flyFingerDir = CGVector(dx: 0.97, dy: -0.24)
    private static let flyBackHand = CGPoint(x: -38, y: 98)
    /// 躯干拉长多少（参考像素）：平时躯干 34、腿 23；拉长 44 以后躯干加腿差不多是平时的两倍，横过来是原画那种长条
    private static let flyStretch: CGFloat = 44

    /// 半躺伸手（亚当，v4 起 Codex 默认演）：照原画里亚当"斜躺的 V 字"摆，关节点按原画量出来
    /// （原画 1 像素 ≈ 0.42 点，原点在屁股正下方的地上（v5：v4 原点在脚尖，躺下时整个人往后滑 54 点））：
    /// - 屁股坐在身后的坡上（挂载点 seat，道具层画），上身往后靠 0.3 弧度，大脑袋再往后仰一点、看着前上方的上帝；
    /// - 后手（骨架左手）胳膊肘撑在左后方的坡上；
    /// - 前手（骨架右手）从脑袋右后方（肩膀，藏在脑袋后面）几乎水平地伸出去，手腕软软地垂着，食指尖外沿在
    ///   (creationTipX, reclineTipHeight)；
    /// - 远的那条腿（画在身子后面）膝盖曲起、顶在伸出去的手臂下面，脚收回来；近的那条腿顺着坡往右下伸直、膝盖微弯，脚尖在原点。
    /// 腿比平时长得多（原画的比例），用 .chain 一段一段画，不受平时腿长的限制。
    /// 0～0.7 秒往后坐、躺下去，0.6～1.1 秒手抬起来，之后保持（慢慢呼吸）
    func reclineReachRig(_ pose: PetPose) -> (Rig, Bool) {
        let f: CGFloat = pose.facing >= 0 ? 1 : -1
        let k = Self.k
        let t = pose.gestureTime
        let lie = smooth(CGFloat(t / 0.7))
        let reach = smooth(CGFloat((t - 0.6) / 0.5))
        let breath = CGFloat(sin(pose.time * 1.6)) * 0.4 * lie
        var r = Rig()
        // 身子：屁股中心挪到 hip，上身往后靠 beta；脖子的位置由屁股和上身长度倒推
        let beta = Self.adamLean * lie
        let neck0 = P(96, 140)
        let torso = (Self.hipY - 140) * k
        let hip = lerp(P(96, Self.hipY), Self.adamHip, lie)
        let neck = CGPoint(x: hip.x - torso * sin(beta), y: hip.y + torso * cos(beta) + breath)
        let local = CGAffineTransform(translationX: -neck0.x, y: -neck0.y)
            .concatenating(CGAffineTransform(rotationAngle: beta))
            .concatenating(CGAffineTransform(translationX: neck.x, y: neck.y))
        r.pre = facingPre(local, f)
        // 脑袋再往后仰一点，脸朝前上方（上帝）
        r.headTilt = (Self.adamHeadBack - Self.adamLean) * lie
        r.look = CGVector(dx: 0.7 * lie, dy: 0.35 * lie)
        r.face = pose.eyeOpen < 0.5 ? .blink : (lie < 0.5 ? .prompt : .flat)
        if let e = expressionFace(pose.expression), pose.expression != .normal { r.face = e }
        let mirror = f < 0
        let w = { (p: CGPoint) in CGPoint(x: f * p.x, y: p.y) }
        let ref = { (p: CGPoint) in self.refPoint(w(p), pose, r, mirror: mirror) }
        // 腿：从两个胯出发，一段一段连到膝盖、脚（参考坐标）。起身前按站着的样子（胯 → 脚底）
        let hipL = CGPoint(x: Self.hipX[0], y: Self.hipY), hipR = CGPoint(x: Self.hipX[1], y: Self.hipY)
        let standL = CGPoint(x: Self.hipX[0], y: 199), standR = CGPoint(x: Self.hipX[1], y: 199)
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { lerp(a, b, lie) }
        let farKnee = mix(CGPoint(x: Self.hipX[0], y: 188), ref(Self.adamKnee))
        let farFoot = mix(standL, ref(Self.adamFarFoot))
        let nearKnee = mix(CGPoint(x: Self.hipX[1], y: 188), ref(Self.adamNearKnee))
        let nearFoot = mix(standR, ref(CGPoint(x: Self.adamFoot, y: 0)))
        r.legs = .chain(far: [hipL, farKnee, farFoot], near: [hipR, nearKnee, nearFoot])
        // 后手：胳膊肘撑在左后方的坡上
        r.armL = pin(w(lerp(CGPoint(x: -13.7, y: 8.7), Self.adamElbow, lie)), pose, r, mirror: mirror)
        // 前手：肩膀挪到脑袋右后方（藏在脑袋后面），手臂几乎水平；指尖 → 食指 → 耷拉下去的拳头 → 手腕，按最终坐标倒推
        let o = max(3, pose.pixelCell * 1.05 / k)
        let chain = pointerChain(tip: CGPoint(x: Self.creationTipX, y: Intent.reclineTipHeight + breath * 0.3),
                                 dir: CGVector(dx: 0.95, dy: -0.3), finger: 17, o: o)
        let wrist = CGPoint(x: chain.fist.x - 3, y: chain.fist.y + 1.6)
        let rest = CGPoint(x: 13.7, y: 8.7)
        let wr = lerp(rest, wrist, reach)
        r.shoulderR = lie > 0.3 ? ref(Self.adamShoulder) : nil
        r.armR = pin(w(wr), pose, r, mirror: mirror)
        let a = ref(wr)
        let b = ref(lerp(rest, chain.fist, reach))
        let c = ref(lerp(rest, chain.fingerEnd, reach))
        r.wristR = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        let g = smooth((reach - 0.5) / 0.5)
        r.fingerR = CGVector(dx: (c.x - b.x) * g, dy: (c.y - b.y) * g)
        // 身后的坡（道具层画）：胳膊肘、屁股、伸直那条腿的底下
        r.seat = Self.adamSeat.map { w($0) }
        return (r, mirror)
    }

    /// 亚当的关节点（点，朝右写，原点在屁股正下方的地上，伸直那条腿的脚尖在 x = adamFoot）：按原画量出来，原画 1 像素 ≈ 0.42 点。
    /// 原画里（500 × 227 那张）：头 (60, 75)、肩 (95, 95)、指尖 (185, 100)、膝 (125, 125)、肘 (20, 163)、脚 (210, 216)
    static let creationTipX: CGFloat = 44
    private static let adamLean: CGFloat = 0.3
    private static let adamHeadBack: CGFloat = 0.12
    private static let adamHip = CGPoint(x: 0, y: 24)
    private static let adamShoulder = CGPoint(x: 12, y: 50)
    private static let adamKnee = CGPoint(x: 23, y: 41)
    private static let adamFarFoot = CGPoint(x: 30, y: 14)
    private static let adamNearKnee = CGPoint(x: 29, y: 11)
    private static let adamElbow = CGPoint(x: -26, y: 21)
    /// 身后那道坡的顶面（从后往前）
    private static let adamSeat = [CGPoint(x: -46, y: 18), CGPoint(x: -26, y: 17.5), CGPoint(x: -10, y: 16.5),
                                   CGPoint(x: 14, y: 14), CGPoint(x: 30, y: 7.5), CGPoint(x: 57, y: 0)]
    private static let adamFoot: CGFloat = 54
}
