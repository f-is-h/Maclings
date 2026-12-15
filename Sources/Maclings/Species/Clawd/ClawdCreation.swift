import CoreGraphics
import Foundation

/// 《创造亚当》的两个姿势（1.0.0）：半躺伸手 reclineReach（亚当）、飞来伸手 flyReach（上帝）。
///
/// 原版没有这两个姿势，按原版的格子用方块部件（ClawdParts.R）拼，不缩放、不旋转：
/// - 半躺（v3，照原画里的亚当）：整个人顺着一道从左上往右下落的坡斜躺，坡面是挂载点 seat（Frame.bank），由道具层画。
///   上身四段、每段 3 行，往上每段往后退 3 格（脑袋和肩膀在左上，屁股在中下、离地 4 格）；眼睛还是原版 2×2（脸不歪）。
///   后手胳膊肘撑在左上方的坡面上；近腿顺着坡往右下伸直，脚踩在最右下的地上；远腿（阴影色）膝盖曲起、脚收回来踩在近腿上；
///   前手从肩膀往右伸、微微抬一格，小臂搭在膝盖上，过了膝盖手腕一格一格往下垂，最后一格是指头。详见下面"半躺伸手"。
/// - 飞来：身体整块离地（保持时离地 7 格），两条腿往后拖，后手往后扬，前手从肩膀一格一格往下斜着伸直，最后一格是食指。
///
/// 姿势比站着宽得多，用自己的画布（72 × 48，脚底中心在 (36, 40)）。挂载点全部手动给：自动算的按"最大实心矩形"
/// 和"身体下部 4 行以上的肢体"找，台阶身体对不上。手尖 hand 是指尖那一格的外沿中点，高度按 Intent 里的约定
/// （半躺 8.5 格 = 25.5 点，飞来 9.5 格 = 28.5 点）。
///
/// 坐标：x 相对脚底中心、向右为正；y 相对地面、向下为正（y = -1 是贴着地面的那一行）。都按朝右拼，朝左由绘制器整体镜像。
enum ClawdCreation {
    static let W = 72, H = 48, AX = 36, AY = 40
    typealias R = ClawdParts.R

    /// 一帧：部件（按顺序画，后画的盖住先画的）、两只眼睛（原版 2×2 眼睛的左上角）、手动给的挂载点（格，边坐标）
    struct Frame {
        var parts: [R]
        var eyeL: (Int, Int)
        var eyeR: (Int, Int)
        /// 伸出去那只手的指尖（外沿中点）、另一只手
        var tip: CGPoint
        var other: CGPoint
        /// 身体主体（头顶取它顶边的中点）
        var body: CGRect
        /// 半躺时身子靠着的坡面（从后往前一串点，格，边坐标），挂载点 seat 用；空 = 没有坡
        var bank: [CGPoint] = []
    }

    /// 一个姿势的帧表：开头摆姿势的几帧只放一遍，之后一直循环保持（放完了也一样，由行为层 stopGesture 收）
    struct Timeline {
        var intro: [(Double, Frame)]
        var hold: [(Double, Frame)]

        var introLength: Double { intro.reduce(0) { $0 + $1.0 } }

        /// 第几帧（intro 和 hold 连着编号，缓存用）和这一帧
        func frame(at time: Double) -> (Int, Frame) {
            var t = max(0, time)
            for (i, (d, f)) in intro.enumerated() {
                if t < d { return (i, f) }
                t -= d
            }
            let loop = hold.reduce(0) { $0 + $1.0 }
            t = t.truncatingRemainder(dividingBy: loop)
            for (i, (d, f)) in hold.enumerated() {
                if t < d { return (intro.count + i, f) }
                t -= d
            }
            return (intro.count + hold.count - 1, hold[hold.count - 1].1)
        }
    }

    /// 两个姿势各做多久（"做动作"菜单、动作片用；双宠场景里保持多久由会话决定）
    static let durations: [Intent: ClosedRange<Double>] = [.reclineReach: 5...5, .flyReach: 5...5]

    // MARK: 半躺伸手（亚当）
    //
    // 照着原画摆（v3）：整个人顺着一道从左上往右下落的坡斜躺着，坡由道具层按挂载点画（PropsRenderer.bank）。
    // - 上身：四段、每段 3 行，往上每段往后退 3 格（45° 的台阶，脑袋那段少退一格），脑袋和肩膀在左上，屁股在中下（离地 4 格，坐在坡上）；
    // - 后手：从后背斜着往下撑，胳膊肘撑在左上方的坡面上，背和坡之间空出一点（是撑起来的，不是平躺）；
    // - 近的那条腿（身体色，画在前面）：从屁股顺着坡往右下伸直，每 3 格落 1 行，脚踩在最右下的地上；
    // - 远的那条腿（阴影色，画在后面）：膝盖曲起、顶到前手小臂下面，小腿往下收，脚踩在近腿的小腿上；
    // - 前手：从肩膀往右伸、微微往上抬一格，小臂搭在曲起的膝盖上，过了膝盖手腕一格一格往下垂，最后一格是指头
    //   （指尖在 8.5 格高 = Intent.reclineTipHeight）。
    // 坐标照旧：x 相对脚底原点、向右为正；y 相对地面、向下为正。原点在两条腿之间的地上（站着时脚底的位置）。

    /// 往后靠的上身（四段，每段 3 行，从下往上）：每段的左边 x、宽 14。sink：脑袋那一段往下沉一格（呼一口气）
    private static func reclineBody(_ xs: [Int], sink: Int = 0) -> [R] {
        [R(xs[0], -7, 14, 3), R(xs[1], -10, 14, 3), R(xs[2], -13, 14, 3), R(xs[3], -16 + sink, 14, 3)]
    }
    /// 靠到底 / 靠一半
    private static let leanFull = [-6, -9, -12, -14], leanHalf = [-6, -8, -10, -11]

    /// 后手：从后背斜着往下撑，胳膊肘撑在左上方的坡面上，小臂顺着坡往后放
    private static let propArm = [R(-15, -12, 2, 2), R(-18, -11, 3, 2)]
    private static let propArmHalf = [R(-12, -11, 2, 2), R(-14, -10, 2, 2), R(-18, -9, 4, 2)]

    /// 近的那条腿：从屁股顺着坡往右下伸直（每 2 格落 1 行，2 格粗），脚踩在右下的地上
    private static let nearLeg = [R(5, -5, 3, 2), R(7, -4, 3, 2), R(9, -3, 3, 2), R(11, -2, 4, 2)]
    /// 远的那条腿（阴影色，画在近腿后面）：大腿从屁股往右上斜，膝盖顶到前手小臂下面，小腿往下收，脚踩在近腿的小腿上
    private static let farLeg = [R(7, -8, 2, 1, .shade), R(8, -9, 2, 1, .shade), R(9, -10, 2, 1, .shade),
                                 R(10, -9, 2, 2, .shade), R(11, -7, 2, 2, .shade), R(11, -5, 2, 2, .shade)]
    /// 半躺的两条腿：远腿先画（被近腿盖住）
    private static let reclineLegs = farLeg + nearLeg

    /// 前手：从肩膀（第 3 段前沿下面）往右伸，微微往上抬一格，小臂搭在膝盖上，过了膝盖手腕一格一格往下垂，最后是指头。
    /// short：小臂短几格（还没伸到头）；longer：指头再往前探几格
    private static func limpArm(short s: Int = 0, longer: Int = 0) -> [R] {
        [R(2, -11, 4, 2), R(6, -12, 6 - s, 2), R(12 - s, -11, 2, 1), R(14 - s, -10, 1, 1), R(15 - s, -9, 2 + longer, 1)]
    }

    static let recline: Timeline = {
        // 站着往下一蹲
        let squat = Frame(parts: [R(-8, -2, 2, 2), R(-4, -2, 2, 2), R(2, -2, 2, 2), R(6, -2, 2, 2),
                                  R(-12, -10, 4, 4), R(8, -10, 4, 4), R(-8, -14, 16, 12)],
                          eyeL: (-5, -12), eyeR: (5, -12),
                          tip: CGPoint(x: 12, y: -8), other: CGPoint(x: -12, y: -8), body: CGRect(x: -8, y: -14, width: 16, height: 12))
        // 往上一坐（坐到身后冒出来的坡上），腿往前伸
        // 坡面（从后往前）：胳膊肘下面最高，往前经过屁股底下，顺着近腿落到脚尖的地上。背和坡之间空着（是撑起来的）
        let bank = [CGPoint(x: -24, y: -9.5), CGPoint(x: -18, y: -9), CGPoint(x: -12, y: -10), CGPoint(x: -6, y: -4), CGPoint(x: 7, y: -3), CGPoint(x: 11, y: -1), CGPoint(x: 15, y: 0)]
        let sit = Frame(parts: [R(5, -5, 4, 2), R(8, -4, 4, 2), R(-11, -10, 3, 3), R(8, -9, 3, 3), R(-8, -15, 16, 11)],
                        eyeL: (-5, -13), eyeR: (5, -13),
                        tip: CGPoint(x: 11, y: -7.5), other: CGPoint(x: -11, y: -8.5), body: CGRect(x: -8, y: -15, width: 16, height: 11),
                        bank: bank)
        // 往后靠一半，膝盖曲起来，前手搭在膝盖上
        let lean2 = Frame(parts: reclineBody(leanHalf) + propArmHalf + reclineLegs + [R(4, -11, 4, 2), R(8, -12, 4, 2), R(12, -11, 1, 1)],
                          eyeL: (-8, -15), eyeR: (0, -15),
                          tip: CGPoint(x: 13, y: -10.5), other: CGPoint(x: -18, y: -9), body: CGRect(x: -11, y: -16, width: 19, height: 11), bank: bank)
        let body = CGRect(x: -14, y: -16, width: 21, height: 11)
        // 靠到底，手还搭在膝盖上
        let lean4 = Frame(parts: reclineBody(leanFull) + propArm + reclineLegs + [R(2, -11, 4, 2), R(6, -12, 5, 2), R(11, -11, 1, 1)],
                          eyeL: (-11, -15), eyeR: (-3, -15),
                          tip: CGPoint(x: 12, y: -10.5), other: CGPoint(x: -18, y: -10), body: body, bank: bank)
        // 手慢慢往前伸，手腕垂下来
        let half = Frame(parts: reclineBody(leanFull) + propArm + reclineLegs + limpArm(short: 2),
                         eyeL: (-11, -15), eyeR: (-3, -15),
                         tip: CGPoint(x: 15, y: -8.5), other: CGPoint(x: -18, y: -10), body: body, bank: bank)
        // 伸到头：保持
        let reach = Frame(parts: reclineBody(leanFull) + propArm + reclineLegs + limpArm(),
                          eyeL: (-11, -15), eyeR: (-3, -15),
                          tip: CGPoint(x: 17, y: -8.5), other: CGPoint(x: -18, y: -10), body: body, bank: bank)
        // 呼一口气：脑袋那一段往下沉一格
        var breathe = reach
        breathe.parts = reclineBody(leanFull, sink: 1) + propArm + reclineLegs + limpArm()
        breathe.eyeL = (-11, -14); breathe.eyeR = (-3, -14)
        // 指头往前探一下（快碰到了）
        var twitch = reach
        twitch.parts = reclineBody(leanFull) + propArm + reclineLegs + limpArm(longer: 1)
        twitch.tip = CGPoint(x: 18, y: -8.5)
        return Timeline(intro: [(0.1, squat), (0.14, sit), (0.16, lean2), (0.2, lean4), (0.24, half)],
                        hold: [(1.5, reach), (0.5, breathe), (1.3, reach), (0.35, twitch), (0.9, reach)])
    }()

    // MARK: 飞来伸手（上帝）

    /// 飞着的身体和后面拖着的腿、往后扬的后手。flutter：腿扑腾的另一拍
    private static func flyBody(flutter: Bool = false) -> [R] {
        let legs = flutter ? [R(-14, -8, 6, 2, .shade), R(-11, -6, 3, 2)] : [R(-13, -8, 5, 2, .shade), R(-12, -6, 4, 2)]
        let back = flutter ? R(-11, -15, 3, 3) : R(-11, -14, 3, 3)
        return legs + [back, R(-8, -17, 16, 12)]
    }

    /// 前手从肩膀（身体第 4～6 行）伸出去，一格一格往下斜，最后一格是伸直的食指
    private static let godArm = [R(8, -13, 3, 3), R(11, -12, 3, 3), R(14, -11, 3, 3), R(17, -10, 2, 2), R(19, -9, 2, 1), R(21, -8, 1, 1)]

    static let fly: Timeline = {
        let squat = Frame(parts: [R(-8, -2, 2, 2), R(-4, -2, 2, 2), R(2, -2, 2, 2), R(6, -2, 2, 2),
                                  R(-12, -10, 4, 4), R(8, -10, 4, 4), R(-8, -14, 16, 12)],
                          eyeL: (-5, -12), eyeR: (5, -12),
                          tip: CGPoint(x: 12, y: -8), other: CGPoint(x: -12, y: -8), body: CGRect(x: -8, y: -14, width: 16, height: 12))
        // 往上一蹿：腿垂着，两手举起来
        let jump = Frame(parts: [R(-8, -7, 2, 3), R(-4, -7, 2, 4), R(2, -7, 2, 4), R(6, -7, 2, 3),
                                 R(-12, -20, 4, 4), R(8, -20, 4, 4), R(-8, -19, 16, 12)],
                         eyeL: (-5, -17), eyeR: (5, -17),
                         tip: CGPoint(x: 12, y: -18), other: CGPoint(x: -12, y: -18), body: CGRect(x: -8, y: -19, width: 16, height: 12))
        // 停在空中：腿往后收，前手往前抬
        let settle = Frame(parts: [R(-10, -6, 2, 3, .shade), R(-6, -6, 2, 3), R(-11, -14, 3, 3), R(8, -14, 4, 3), R(-8, -17, 16, 12)],
                           eyeL: (-4, -15), eyeR: (6, -15),
                           tip: CGPoint(x: 12, y: -12.5), other: CGPoint(x: -11, y: -13.5), body: CGRect(x: -8, y: -17, width: 16, height: 12))
        // 腿往后拖直，手伸到一半
        let half = Frame(parts: flyBody() + [R(8, -13, 3, 3), R(11, -12, 3, 3), R(14, -11, 2, 2)],
                         eyeL: (-4, -15), eyeR: (6, -15),
                         tip: CGPoint(x: 16, y: -10), other: CGPoint(x: -11, y: -13.5), body: CGRect(x: -8, y: -17, width: 16, height: 12))
        // 伸直：保持，腿一扑一扑
        let reach = Frame(parts: flyBody() + godArm,
                          eyeL: (-4, -15), eyeR: (6, -15),
                          tip: CGPoint(x: 22, y: -7.5), other: CGPoint(x: -11, y: -13.5), body: CGRect(x: -8, y: -17, width: 16, height: 12))
        var flutter = reach
        flutter.parts = flyBody(flutter: true) + godArm
        flutter.other = CGPoint(x: -11, y: -14.5)
        // v3：半躺的指尖抬到 8.5 格，飞来的跟着抬到 9.5 格，飞到位以后整个人再高 2 格
        let up = lift(2)
        return Timeline(intro: [(0.1, squat), (0.12, jump), (0.14, up(settle)), (0.18, up(half))],
                        hold: [(0.45, up(reach)), (0.45, up(flutter))])
    }()

    /// 整帧往上挪 n 格（部件、眼睛、挂载点一起）
    private static func lift(_ n: Int) -> (Frame) -> Frame {
        { f in
            var g = f
            g.parts = f.parts.map { R($0.x, $0.y - n, $0.w, $0.h, $0.ink) }
            g.eyeL = (f.eyeL.0, f.eyeL.1 - n); g.eyeR = (f.eyeR.0, f.eyeR.1 - n)
            let d = CGFloat(n)
            g.tip.y -= d; g.other.y -= d
            g.body = f.body.offsetBy(dx: 0, dy: -d)
            return g
        }
    }

    static let timelines: [Intent: Timeline] = [.reclineReach: recline, .flyReach: fly]

    // MARK: 光栅化和选帧

    private static var cache: [String: ClawdSprites.Clip] = [:]

    /// 把一帧画成单帧 Clip（按姿势、帧号、眼睛样式缓存），挂载点用手动给的
    static func clip(_ key: String, _ f: Frame, eyes: ClawdParts.Eyes) -> ClawdSprites.Clip {
        let k = "\(key)|\(eyes.rawValue)"
        if let c = cache[k] { return c }
        var px = [UInt8](repeating: 255, count: W * H)
        func put(_ r: R, _ ox: Int, _ oy: Int) {
            for y in max(0, oy + r.y)..<min(H, oy + r.y + r.h) {
                for x in max(0, ox + r.x)..<min(W, ox + r.x + r.w) { px[y * W + x] = r.ink.rawValue }
            }
        }
        for r in f.parts { put(r, AX, AY) }
        for (i, e) in [f.eyeL, f.eyeR].enumerated() {
            for r in ClawdParts.eye(eyes, left: i == 0) { put(r, AX + e.0, AY + e.1) }
        }
        // 挂载点：格坐标 → 画布的边坐标
        func cv(_ p: CGPoint) -> CGPoint { CGPoint(x: CGFloat(AX) + p.x, y: CGFloat(AY) + p.y) }
        let eyeRects = [f.eyeL, f.eyeR].map { CGRect(x: CGFloat(AX + $0.0), y: CGFloat(AY + $0.1), width: 2, height: 2) }
        let u = eyeRects[0].union(eyeRects[1])
        let body = f.body.offsetBy(dx: CGFloat(AX), dy: CGFloat(AY))
        let c = ClawdSprites.Clip(name: "creation", w: W, h: H, ax: AX, ay: AY, palette: ClawdParts.palette, frames: [px]) { a in
            a.body = body
            a.eyes = eyeRects
            a.headTop = CGPoint(x: body.midX, y: body.minY)
            a.face = CGPoint(x: u.midX, y: u.midY)
            a.mouth = CGPoint(x: u.midX, y: u.maxY + 1.5)
            // 朝前的手（绘制器按屏幕上谁更靠前来选）就是指尖
            a.handR = cv(f.tip)
            a.handL = cv(f.other)
            a.reliable = true
        }
        cache[k] = c
        return c
    }

    /// 这一帧身子靠着的坡面（格，相对脚底原点、y 向下，按朝右）；不是半躺或这一帧没有坡就返回 nil
    static func bank(_ pose: PetPose) -> [CGPoint]? {
        guard case .intent(let i)? = pose.gesture, let tl = timelines[i] else { return nil }
        let f = tl.frame(at: pose.gestureTime).1
        return f.bank.isEmpty ? nil : f.bank
    }

    /// 选帧：不是这两个意图就返回 nil
    static func pick(_ pose: PetPose, flip: Bool) -> ClaudeRenderer.Pick? {
        guard case .intent(let i)? = pose.gesture, let tl = timelines[i] else { return nil }
        let (idx, f) = tl.frame(at: pose.gestureTime)
        return ClaudeRenderer.Pick(clip: clip("\(i.rawValue)#\(idx)", f, eyes: ClawdParts.eyes(for: pose)), frame: 0, flip: flip)
    }
}
