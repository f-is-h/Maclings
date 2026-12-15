import CoreGraphics
import Foundation

/// 《创造亚当》的两个姿势（1.0.0）：半躺伸手 reclineReach（亚当）、飞来伸手 flyReach（上帝）。
///
/// 原版没有这两个姿势，按原版的格子用方块部件（ClawdParts.R）拼，不缩放、不旋转：
/// - 半躺（照原画里的亚当）：身体还是 16 × 12 那么多格，分成四段、每段 3 行，往上每段往后退 3～4 格，
///   用台阶表达"往后靠的斜线"；眼睛还是原版 2×2 的方块（脸不歪，还是同一只）。后手从后背斜着撑下去、胳膊肘撑地，
///   近的那条腿膝盖高高曲起成 "^"，远的那条顺着地往前伸；前手从肩膀斜着往上抬，小臂搭在膝盖尖上，
///   过了膝盖手腕一格一格往下垂（软软的），最后一格是指头。
/// - 飞来：身体整块离地 5 格，两条腿往后拖，后手往后扬，前手从肩膀一格一格往下斜着伸直，最后一格是食指。
///
/// 姿势比站着宽得多，用自己的画布（72 × 48，脚底中心在 (36, 40)）。挂载点全部手动给：自动算的按"最大实心矩形"
/// 和"身体下部 4 行以上的肢体"找，台阶身体对不上。手尖 hand 是指尖那一格的外沿中点，高度按 Intent 里的约定
/// （半躺 6.5 格 = 19.5 点，飞来 7.5 格 = 22.5 点）。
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
    // 照着原画摆：屁股坐在地上，上身顺着斜线往后靠（四段、每段 3 行、往上每段往后退 3～4 格），
    // 脑袋那一段少退一格（抬头看着上帝）；后手从后背斜着撑下去，胳膊肘撑地（撑在下段，不把背上的台阶填平）；
    // 近的那条腿膝盖高高曲起（"^"），远的那条顺着地往前伸；前手从肩膀斜着往上抬、搭在膝盖尖上（和脑袋之间空出天空，
    // 不会和身子连成一条横杠），过了膝盖手腕软软地一格一格垂下去，
    // 最后一格是指头（指尖在 6.5 格高）。

    /// 往后靠的身体（四段，每段 3 行，从下往上）：每段的左边 x。sink：脑袋那一段往下沉一格（呼一口气）
    private static func reclineBody(_ xs: [Int], sink: Int = 0) -> [R] {
        [R(xs[0], -3, 16, 3), R(xs[1], -6, 16, 3), R(xs[2], -9, 16, 3), R(xs[3], -12 + sink, 16, 3)]
    }
    /// 靠到底 / 靠一半
    private static let leanFull = [-5, -9, -13, -16], leanHalf = [-6, -8, -10, -12]

    /// 后手：从后背斜着撑下去，胳膊肘撑在地上、小臂往后平放在地上
    private static let propArm = [R(-15, -7, 2, 2), R(-17, -5, 2, 2), R(-19, -3, 2, 1), R(-22, -2, 5, 2)]
    private static let propArmHalf = [R(-12, -7, 2, 2), R(-14, -5, 2, 2), R(-16, -3, 2, 1), R(-19, -2, 5, 2)]

    /// 腿：远的那条顺着地往前伸（阴影色）；近的那条膝盖高高曲起成一个尖尖的 "^"（大腿、小腿都是 2 格粗的斜台阶），
    /// 脚收回来踩在远的那条腿上
    private static let reclineLegs = [R(11, -2, 9, 2, .shade),
                                      R(7, -5, 2, 2), R(8, -6, 2, 1), R(9, -7, 2, 1), R(10, -8, 2, 1),   // 大腿
                                      R(11, -7, 2, 1), R(12, -6, 2, 1), R(13, -5, 2, 3)]                // 小腿、脚

    /// 前手：从肩膀（第 3 段前沿下面）斜着往上抬两格，小臂搭在膝盖尖上，过了膝盖手腕一格一格往下垂，最后是指头。
    /// short：小臂短几格（还没伸到头）；longer：指头再往前探几格
    private static func limpArm(short s: Int = 0, longer: Int = 0) -> [R] {
        [R(3, -8, 2, 2), R(5, -9, 2, 2), R(7, -10, 6 - s, 2), R(13 - s, -9, 2, 1), R(15 - s, -8, 1, 1), R(16 - s, -7, 2 + longer, 1)]
    }

    static let recline: Timeline = {
        // 站着往下一蹲
        let squat = Frame(parts: [R(-8, -2, 2, 2), R(-4, -2, 2, 2), R(2, -2, 2, 2), R(6, -2, 2, 2),
                                  R(-12, -10, 4, 4), R(8, -10, 4, 4), R(-8, -14, 16, 12)],
                          eyeL: (-5, -12), eyeR: (5, -12),
                          tip: CGPoint(x: 12, y: -8), other: CGPoint(x: -12, y: -8), body: CGRect(x: -8, y: -14, width: 16, height: 12))
        // 屁股坐到地上，腿往前伸
        let sit = Frame(parts: [R(8, -2, 5, 2, .shade), R(-11, -8, 3, 3), R(8, -7, 3, 3), R(-8, -12, 16, 12)],
                        eyeL: (-5, -10), eyeR: (5, -10),
                        tip: CGPoint(x: 11, y: -5.5), other: CGPoint(x: -11, y: -6.5), body: CGRect(x: -8, y: -12, width: 16, height: 12))
        // 往后靠一半，膝盖曲起来，前手搭在膝盖上
        let lean2 = Frame(parts: reclineBody(leanHalf) + propArmHalf + reclineLegs + [R(5, -9, 7, 2), R(12, -8, 1, 1)],
                          eyeL: (-9, -11), eyeR: (1, -11),
                          tip: CGPoint(x: 13, y: -7.5), other: CGPoint(x: -19, y: -1), body: CGRect(x: -12, y: -12, width: 22, height: 12))
        // 靠到底，手还搭在膝盖上
        let lean4 = Frame(parts: reclineBody(leanFull) + propArm + reclineLegs + [R(3, -8, 2, 2), R(5, -9, 2, 2), R(7, -10, 5, 2), R(12, -9, 1, 1)],
                          eyeL: (-13, -11), eyeR: (-3, -11),
                          tip: CGPoint(x: 13, y: -8.5), other: CGPoint(x: -22, y: -1), body: CGRect(x: -16, y: -12, width: 27, height: 12))
        let body = CGRect(x: -16, y: -12, width: 27, height: 12)
        // 手慢慢往前伸，手腕垂下来
        let half = Frame(parts: reclineBody(leanFull) + propArm + reclineLegs + limpArm(short: 2),
                         eyeL: (-13, -11), eyeR: (-3, -11),
                         tip: CGPoint(x: 16, y: -6.5), other: CGPoint(x: -22, y: -1), body: body)
        // 伸到头：保持
        let reach = Frame(parts: reclineBody(leanFull) + propArm + reclineLegs + limpArm(),
                          eyeL: (-13, -11), eyeR: (-3, -11),
                          tip: CGPoint(x: 18, y: -6.5), other: CGPoint(x: -22, y: -1), body: body)
        // 呼一口气：脑袋那一段往下沉一格
        var breathe = reach
        breathe.parts = reclineBody(leanFull, sink: 1) + propArm + reclineLegs + limpArm()
        breathe.eyeL = (-13, -10); breathe.eyeR = (-3, -10)
        // 指头往前探一下（快碰到了）
        var twitch = reach
        twitch.parts = reclineBody(leanFull) + propArm + reclineLegs + limpArm(longer: 1)
        twitch.tip = CGPoint(x: 19, y: -6.5)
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
        return Timeline(intro: [(0.1, squat), (0.12, jump), (0.14, settle), (0.18, half)],
                        hold: [(0.45, reach), (0.45, flutter)])
    }()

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

    /// 选帧：不是这两个意图就返回 nil
    static func pick(_ pose: PetPose, flip: Bool) -> ClaudeRenderer.Pick? {
        guard case .intent(let i)? = pose.gesture, let tl = timelines[i] else { return nil }
        let (idx, f) = tl.frame(at: pose.gestureTime)
        return ClaudeRenderer.Pick(clip: clip("\(i.rawValue)#\(idx)", f, eyes: ClawdParts.eyes(for: pose)), frame: 0, flip: flip)
    }
}
