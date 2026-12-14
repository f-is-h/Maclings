import CoreGraphics
import Foundation

/// 涂鸦（活泼等级 ≥ 1）：走到屏幕角落，掏出蜡笔在"屏幕上"画一个小涂鸦，退一步欣赏，过一会儿自己擦掉。
/// 涂鸦是道具（`PropState.doodle`），画在宠物自己的窗口里，不碰你的屏幕内容。
enum Doodle {
    /// 画什么：每种是几笔，每笔是一串点（-1…1，y 向上）
    static let kinds = ["爱心", "星星", "笑脸", "太阳", "小花", "小房子", "波浪",
                         "月亮", "小鱼", "猫脸", "云", "彩虹", "螺旋", "音符", "提示符"]
    /// 蜡笔颜色
    static let crayons: [UInt32] = [0xe5484d, 0x3e7bfa, 0x2fa84f, 0xf08c1a, 0x9b5de5, 0xe85d9e]

    /// 涂鸦半宽（点）：约身高的四成；像素风至少 11 格宽，不然画出来只是一团
    static func halfSize(_ m: PetMetrics, cell: CGFloat) -> CGFloat {
        max(8, m.height * 0.21, cell * 5.5)
    }

    static func halfSize(_ pet: Pet) -> CGFloat {
        if case .pixel(let s) = pet.species.renderer.style { return halfSize(pet.metrics, cell: s) }
        return halfSize(pet.metrics, cell: 0)
    }

    static func strokes(_ kind: Int) -> [[CGPoint]] {
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ n: Int = 16) -> [CGPoint] {
            (0...n).map { i in let a = CGFloat(i) / CGFloat(n) * 2 * .pi + .pi / 2; return P(cx + cos(a) * r, cy + sin(a) * r) }
        }
        switch kind % kinds.count {
        case 0:  // 爱心：从下尖一笔绕回来
            return [(0...24).map { i in
                let t = CGFloat(i) / 24 * 2 * .pi
                let x = 16 * pow(sin(t), 3), y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
                return P(x / 17, y / 17 + 0.15)
            }]
        case 1:  // 五角星：一笔画
            return [(0...5).map { i in let a = CGFloat(i * 2) / 5 * 2 * .pi + .pi / 2; return P(cos(a) * 0.95, sin(a) * 0.95) }]
        case 2:  // 笑脸：脸、两只眼、嘴
            return [circle(0, 0, 0.95), [P(-0.35, 0.2), P(-0.35, 0.4)], [P(0.35, 0.2), P(0.35, 0.4)],
                    (0...8).map { i in let a = CGFloat.pi * (1.15 + 0.7 * CGFloat(i) / 8); return P(cos(a) * 0.55, sin(a) * 0.55) }]
        case 3:  // 太阳：圆 + 八道光
            var out = [circle(0, 0, 0.45, 12)]
            for i in 0..<8 { let a = CGFloat(i) / 8 * 2 * .pi; out.append([P(cos(a) * 0.62, sin(a) * 0.62), P(cos(a) * 0.95, sin(a) * 0.95)]) }
            return out
        case 4:  // 小花：茎、两片叶子、花心、五片花瓣
            var out: [[CGPoint]] = [[P(0, -1), P(0, 0.2)], [P(0, -0.55), P(0.35, -0.35), P(0, -0.45)], circle(0, 0.45, 0.14, 8)]
            for i in 0..<5 { let a = CGFloat(i) / 5 * 2 * .pi + .pi / 2; out.append(circle(cos(a) * 0.32, 0.45 + sin(a) * 0.32, 0.18, 8)) }
            return out
        case 5:  // 小房子：墙、屋顶、门
            return [[P(-0.7, -0.95), P(-0.7, 0.1), P(0.7, 0.1), P(0.7, -0.95), P(-0.7, -0.95)],
                    [P(-0.9, 0.05), P(0, 0.85), P(0.9, 0.05)], [P(-0.15, -0.95), P(-0.15, -0.45), P(0.2, -0.45), P(0.2, -0.95)]]
        case 6:  // 两道波浪
            return [0.3, -0.3].map { y in (0...16).map { i in let x = CGFloat(i) / 16 * 2 - 1; return P(x * 0.95, y + sin(x * 2 * .pi) * 0.2) } }
        case 7:  // 月亮：外弧一笔，里弧绕回来
            let outer = (0...14).map { i -> CGPoint in let a = (0.35 + 1.3 * CGFloat(i) / 14) * .pi; return P(cos(a) * 0.9, sin(a) * 0.9) }
            let inner = (0...14).map { i -> CGPoint in let a = (1.6 - 1.2 * CGFloat(i) / 14) * .pi; return P(0.3 + cos(a) * 0.62, sin(a) * 0.75) }
            return [outer + inner + [outer[0]]]
        case 8:  // 小鱼：身子、尾巴、眼睛
            let body = (0...16).map { i -> CGPoint in let a = CGFloat(i) / 16 * 2 * .pi; return P(0.25 + cos(a) * 0.7, sin(a) * 0.55) }
            return [body, [P(-0.45, 0), P(-0.95, 0.5), P(-0.95, -0.5), P(-0.45, 0)], circle(0.55, 0.15, 0.08, 6)]
        case 9:  // 猫脸：脸、两只耳朵、眼睛、胡子
            return [circle(0, -0.1, 0.75), [P(-0.6, 0.3), P(-0.55, 0.95), P(-0.15, 0.62)], [P(0.6, 0.3), P(0.55, 0.95), P(0.15, 0.62)],
                    [P(-0.3, 0.05), P(-0.3, 0.2)], [P(0.3, 0.05), P(0.3, 0.2)], [P(-0.1, -0.2), P(0, -0.3), P(0.1, -0.2)],
                    [P(-0.35, -0.3), P(-0.95, -0.2)], [P(-0.35, -0.4), P(-0.95, -0.5)], [P(0.35, -0.3), P(0.95, -0.2)], [P(0.35, -0.4), P(0.95, -0.5)]]
        case 10:  // 云：平底、上面三个鼓包
            var pts = [P(-0.95, -0.55)]
            for (cx, cy, r) in [(-0.55, -0.2, 0.4), (0, 0.05, 0.55), (0.55, -0.2, 0.4)] as [(CGFloat, CGFloat, CGFloat)] {
                pts += (0...8).map { i in let a = CGFloat.pi * (1 - CGFloat(i) / 8); return P(cx + cos(a) * r, cy + sin(a) * r) }
            }
            return [pts + [P(0.95, -0.55), P(-0.95, -0.55)]]
        case 11:  // 彩虹：三道弧
            return [0.95, 0.45].map { r in (0...14).map { i in let a = CGFloat.pi * CGFloat(i) / 14; return P(cos(a) * r, -0.6 + sin(a) * r * 1.4) } }
        case 12:  // 螺旋
            return [(0...40).map { i in let u = CGFloat(i) / 40; let a = u * 5 * .pi; return P(cos(a) * u * 0.95, sin(a) * u * 0.95) }]
        case 13:  // 音符：两个符头、两根杆、一道横梁
            return [circle(-0.5, -0.65, 0.25, 10), circle(0.45, -0.45, 0.25, 10), [P(-0.27, -0.6), P(-0.27, 0.75)], [P(0.68, -0.4), P(0.68, 0.95)],
                    [P(-0.27, 0.75), P(0.68, 0.95)]]
        default:  // 命令行提示符 >_
            return [[P(-0.85, 0.55), P(-0.25, 0), P(-0.85, -0.55)], [P(0, -0.6), P(0.85, -0.6)]]
        }
    }
}

final class DoodleAction: PetAction {
    let key = "doodle"
    let boredomRelief = 0.12
    private enum Phase { case walk, draw, admire, erase }
    private var phase = Phase.walk
    private var t = 0.0
    private let targetX: CGFloat
    private let side: CGFloat
    private let kind = Int.random(in: 0..<Doodle.kinds.count)
    private let drawFor = Double.random(in: 3...4.5)
    private let admireFor = Double.random(in: 4...7)
    private let eraseFor = 1.6

    /// side：往哪边的屏幕边走（-1 左、1 右），targetX：站在哪画
    init(side: CGFloat, targetX: CGFloat) {
        self.side = side
        self.targetX = targetX
    }

    /// 能不能画：在地上（屏幕底边或 Dock 上面）、离屏幕边不太远、手里空着
    static func target(for pet: Pet, _ w: WorldModel, reach: CGFloat = 700) -> (side: CGFloat, x: CGFloat)? {
        guard pet.onGround, pet.props.held == nil else { return nil }
        let b = w.visibleFrame(near: pet.pos)
        let toLeft = pet.pos.x - b.minX, toRight = b.maxX - pet.pos.x
        let side: CGFloat = toLeft < toRight ? -1 : 1
        guard min(toLeft, toRight) < reach else { return nil }
        // 站的位置：身子 + 涂鸦都在屏幕里，涂鸦在宠物和屏幕边之间
        let gap = pet.metrics.bodyWidth * 0.5 + Doodle.halfSize(pet) * 2 + 26
        return (side, side < 0 ? b.minX + gap : b.maxX - gap)
    }

    func start(_ pet: Pet, _ ctx: BrainContext) {
        pet.systemCooldown(key, 600...1200)
        pet.walk(to: targetX)
        if Brain.logging { print("    \(pet.name) 去屏幕\(side < 0 ? "左" : "右")边涂鸦：\(Doodle.kinds[kind])"); fflush(stdout) }
    }

    func update(_ pet: Pet, _ ctx: BrainContext, dt: Double) -> Bool {
        guard pet.isGrounded else { return false }
        t += dt
        let dx = side * (pet.metrics.bodyWidth * 0.5 + Doodle.halfSize(pet) + 8)
        let spot = CGPoint(x: pet.pos.x + dx, y: pet.pos.y + pet.metrics.height * 0.3)
        switch phase {
        case .walk:
            if abs(pet.pos.x - targetX) < 6 || t > 12 {
                pet.stopWalking()
                pet.facingOverride = side
                pet.props.doodleDX = dx
                pet.props.doodleKind = kind
                pet.props.doodleColor = Doodle.crayons.randomElement()!
                pet.props.doodleFade = 1
                phase = .draw; t = 0
            }
        case .draw:
            pet.lookOverride = spot
            pet.expressionOverride = .focused
            pet.armRaiseTarget = 0.5
            pet.armWiggle = 1
            pet.props.doodle = max(0.02, CGFloat(t / drawFor))
            if t >= drawFor {
                pet.props.doodle = 1
                pet.armWiggle = 0
                pet.armRaiseTarget = 0
                pet.expressionOverride = nil
                pet.playGesture(.intent(.cheer))
                pet.sound(.happy, intensity: 0.5)
                phase = .admire; t = 0
            }
        case .admire:
            pet.lookOverride = spot
            if t >= admireFor {
                pet.stopGesture()
                phase = .erase; t = 0
            }
        case .erase:
            // 用手掌抹掉
            pet.lookOverride = spot
            pet.armRaiseTarget = 0.4
            pet.armWiggle = 1
            pet.props.doodleFade = max(0, 1 - CGFloat(t / eraseFor))
            if t >= eraseFor { return false }
        }
        return true
    }

    func stop(_ pet: Pet) {
        pet.props.doodle = 0
        pet.props.doodleFade = 1
        pet.resetActionState()
    }
}

extension Behaviors {
    static func doodleCandidates(_ pet: Pet, _ ctx: BrainContext) -> [Candidate] {
        guard Mischief.allows(1), !ctx.quiet, pet.systemReady("doodle"), pet.age > 40,
              let (side, x) = DoodleAction.target(for: pet, ctx.world) else { return [] }
        let score = (0.05 + pet.needs.boredom * 0.3) * pet.personality.playfulness
        return [Candidate(key: "doodle", score: score) { DoodleAction(side: side, targetX: x) }]
    }
}
