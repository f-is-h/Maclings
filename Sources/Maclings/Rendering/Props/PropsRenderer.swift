import CoreGraphics
import Foundation

// 道具和服装层：只按挂载点画，所有物种、所有动画通用，不判断物种。
// 平滑风（.smooth）：矢量、细深色描边，和 Codex 的画风一致。
// 像素风（.pixel(s)）：同一套形状先画到“1 格 = 1 像素”的小位图里（关抗锯齿），再按 s 倍最近邻放大，
// 格子以脚底原点对齐，所以和物种本身的像素在同一张格子上；颜色只用纯色，不用渐变。

enum PropsRenderer {
    /// 画在宠物身体后面的：降落伞（绳子被手握住、伞衣在头顶）、绕到身后的苍蝇、身后的泡沫团、脚下的水洼
    static func drawBehind(in ctx: CGContext, props: PropState, anchors: PetAnchors, style: RenderStyle,
                           pose: PetPose, metrics: PetMetrics) {
        guard props.dirt > 0.2 || props.bathFoam > 0.05 || props.wet > 0.5 || props.parachute > 0.01
                || !pose.climbHolds.isEmpty || props.level(props.umbrellaUp, props.umbrellaOn) > 0.01 || props.snowman > 0.01
                || props.doodle > 0.01 || props.level(props.cloak, props.cloakOn) > 0.01
                || (anchors.seat != nil && !props.seatHidden) else { return }
        PropPainter.paint(ctx, style: style, metrics: metrics) { p in
            let s = Scene(p: p, a: anchors, pose: pose, m: metrics)
            // 《创造亚当》v3：半躺的身子靠着的那道土坡
            if let seat = anchors.seat, !props.seatHidden { s.bank(seat) }
            // 《创造亚当》的红斗篷：在一切后面，像贝壳一样从背后包住身子
            let ck = props.level(props.cloak, props.cloakOn)
            if ck > 0.01 { s.cloak(ck) }
            if !pose.climbHolds.isEmpty && pose.stance == .climb { s.climbHolds() }
            if props.snowman > 0.01 { s.snowman(props.snowman, dx: props.snowmanDX, headAt: props.snowmanHeadAt, spin: props.snowmanSpin) }
            if props.doodle > 0.01 && props.doodleFade > 0.01 {
                s.doodle(props.doodle, fade: props.doodleFade, dx: props.doodleDX, kind: props.doodleKind, color: Pal.rgb(props.doodleColor))
            }
            let um = props.level(props.umbrellaUp, props.umbrellaOn)
            if um > 0.01 && props.parachute < 0.01 {
                // 从手里掏出收着的伞，"啪"地撑开；收伞倒过来
                s.pop(min(1, um / 0.3), at: anchors.hand) { s.umbrella(um) }
                if um > 0.95 { s.rainOnUmbrella() }
            }
            if props.parachute > 0.01 {
                switch props.fallGear {
                case .parachute: s.parachute(props.parachute)
                case .umbrella: s.umbrella(props.parachute)
                case .skirt: s.skirtCanopy(props.parachute)
                case .flap: break   // 物种自己画
                }
            }
            if props.wet > 0.5 && pose.grounded && pose.stance != .carried { s.puddle(props.wet) }  // 脚踩着地才有水洼
            if props.bathFoam > 0.05 { s.foam(props.bathFoam, front: false) }
            if props.dirt > 0.2 { s.flies(props.dirt, front: false) }
        }
    }

    /// 画在宠物身体前面的
    static func drawFront(in ctx: CGContext, props: PropState, anchors: PetAnchors, style: RenderStyle,
                          pose: PetPose, metrics: PetMetrics) {
        let any = props.snotBubble > 0.5 || props.dirt > 0.02 || props.injury > 0.02 || props.held != nil || props.heldAway != nil
            || props.bathFoam > 0.05 || props.wet > 0.05 || props.anger > 0.05 || props.level(props.nightcap, props.nightcapOn) > 0.01 || props.fightCloud > 0.02
            || props.tired > 0.05 || pose.gesture == .intent(.peace) || props.level(props.sunglasses, props.sunglassesOn) > 0.01 || props.level(props.scarf, props.scarfOn) > 0.01 || props.snowfall > 0.01
            || (props.zap > 0.01 && props.zapTo != nil) || pose.gesture == GuitarRiff.gesture
        guard any else { return }
        PropPainter.paint(ctx, style: style, metrics: metrics) { p in
            let s = Scene(p: p, a: anchors, pose: pose, m: metrics)
            // 由里到外：身上的 → 头上戴的 → 手里拿的 → 脸前的 → 盖住一切的烟尘
            if props.dirt > 0.02 { s.dirtSpots(props.dirt) }
            if props.wet > 0.05 { s.drops(props.wet) }
            if props.injury > 0.02 { s.bandages(props.injury) }
            if props.bathFoam > 0.05 { s.foam(props.bathFoam, front: true) }
            let sc = props.level(props.scarf, props.scarfOn), sg = props.level(props.sunglasses, props.sunglassesOn)
            let nc = props.level(props.nightcap, props.nightcapOn)
            if sc > 0.01 {
                let wear = anchors.neck.map { CGPoint(x: $0.midX, y: $0.midY) }
                    ?? CGPoint(x: anchors.face.x, y: anchors.face.y - anchors.body.height * 0.25)
                s.putOn(sc, at: wear) { s.scarf() }
            }
            if sg > 0.01 { s.putOn(sg, at: anchors.face) { s.sunglasses() } }
            if nc > 0.01 { s.putOn(nc, at: anchors.headTop) { s.nightcap() } }
            if let h = props.heldAway, props.held == nil { s.pop(props.heldAwayT, at: CGPoint(x: anchors.hand.x, y: anchors.hand.y + 2)) { s.held(h) } }
            if let h = props.held { s.pop(props.heldIn ?? 1, at: CGPoint(x: anchors.hand.x, y: anchors.hand.y + 2)) { s.held(h) } }
            if pose.gesture == .intent(.peace) { s.peaceFingers(props) }
            // 弹电吉他：弦上迸火花、头顶飘音符（节拍见 GuitarRiff）
            if pose.gesture == GuitarRiff.gesture { s.guitarFx() }
            if props.snotBubble > 0.5 { s.snot(props.snotBubble) }
            if props.anger > 0.05 { s.anger(props.anger) }
            if props.tired > 0.05 { s.tired(props.tired) }
            if props.dirt > 0.2 { s.flies(props.dirt, front: true) }
            if props.snowfall > 0.01 { s.snowflakes(props.snowfall) }
            if props.fightCloud > 0.02 { s.fightCloud(props.fightCloud, dx: props.fightCloudDX, limbs: props.fightLimbs) }
            // 指尖之间放电：盖在最上面
            if props.zap > 0.01, let to = props.zapTo { s.zap(props.zap, to: to) }
        }
    }
}

// MARK: - 一帧道具场景

/// 把挂载点、姿态和画笔放在一起，各个道具的画法都在这里
struct Scene {
    let p: PropPainter
    let a: PetAnchors
    let pose: PetPose
    let m: PetMetrics

    var t: CGFloat { CGFloat(pose.time) }
    var dir: CGFloat { pose.facing >= 0 ? 1 : -1 }
    var ctx: CGContext { p.ctx }

    // MARK: 工具

    /// 按下标算的伪随机数 0…1（每帧稳定，不闪）
    func hash(_ i: Int, _ salt: Int) -> CGFloat {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return CGFloat(x - floor(x))
    }
}
