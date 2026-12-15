import CoreGraphics

/// Clawd 弹电吉他（`.special("guitar")`）：原版没有的特写，用方块部件按原版格子拼（原创，不照抄任何一帧）。
///
/// 微微侧着身（身子右边两列是阴影色、两只眼睛往左挪一点），怀里斜抱一把淡紫琴身、深色琴颈的电吉他，琴头朝右上。
/// 前手（朝向那一侧）按着琴颈，另一只手在琴身上扫弦。节拍和段落全听 `GuitarRiff`：
/// groove 睁眼、solo 闭眼（眼睛变一横）、rock 琴头扬起来 ^ ^；扫下去那一格身子往下一顿。
/// 火花和音符是道具层按挂载点画的（`hand` 按琴颈、`otherHand` 扫弦），这里只画身子和吉他。
///
/// 坐标同 `ClawdParts`：相对身体方块左上角，身体 16 × 12，y 向下。
enum ClawdGuitar {
    typealias R = ClawdParts.R

    /// 选帧：按动作开始后过了多久，查 GuitarRiff 的这一格
    static func fig(_ pose: PetPose) -> ClawdParts.Fig {
        fig(GuitarRiff.moment(at: pose.gestureTime), blink: pose.eyeOpen < 0.5)
    }

    static func fig(_ m: GuitarRiff.Moment, blink: Bool = false) -> ClawdParts.Fig {
        ClawdParts.fig { f in
            // 扫下去那一格膝盖一弯，整个身子（连着琴）往下沉一格
            if m.dip {
                f.ground = 3
                f.legs = ClawdParts.legs([.down(3), .down(3), .down(3), .down(3)], ground: 3)
            }
            // 微侧身：两只眼睛往左挪，右边露出侧面
            f.eyeL = (2, 2); f.eyeR = (9, 2)
            switch m.section {
            case .groove: f.eyes = blink ? .flat : .open
            case .solo: f.eyes = .flat
            case .rock: f.eyes = .happy
            }
            let up = m.neckUp
            // 背后那只手藏在身子后面（扫弦的是它，伸到身前来了），只剩按琴颈的前手
            f.arms = [up ? R(16, -1, 2, 4) : R(16, 2, 2, 3)]
            f.gear = side + (up ? raised : level)
            // 按琴颈的手盖在琴颈上；扫弦的手盖在琴身的弦上
            let fret = up ? R(16, -3, 3, 2) : R(16, 0, 3, 2)
            let (sx, sy) = strumHand(m.strum)
            f.over = [fret, R(fret.x, fret.y + 2, fret.w, 1, .shade)]
                + [R(sx, sy, 3, 2), R(sx, sy + 2, 3, 1, .shade), R(sx - 1, sy, 1, 2, .shade)]
            f.hand = (CGFloat(fret.x) + CGFloat(fret.w) / 2, CGFloat(fret.y) + 1)
            f.hand2 = (CGFloat(sx) + 1.5, CGFloat(sy) + 1)
        }
    }

    /// 侧面：身子右边两列阴影色（画在吉他下面）
    private static let side = [R(14, 0, 2, 12, .shade)]

    /// 扫弦的手（3 × 2，左上角）：高在琴弦上方，低在扫过之后
    private static func strumHand(_ s: GuitarRiff.Strum) -> (Int, Int) {
        switch s {
        case .high: return (8, 5)
        case .mid: return (7, 7)
        case .low: return (6, 9)
        }
    }

    /// 琴身（淡紫、左下一圈深紫）和拾音器，两种握法共用
    private static let body: [R] = ClawdParts.pattern([
        ".....GGG.....",   // y5  上面的琴角
        "....GGGGG....",   // y6
        "..GGGGNGG....",   // y7
        ".GGGGNWGG....",   // y8
        "GGGGNWNGG....",   // y9
        "GGGWNNGG.....",   // y10
        "DGGNGGGD.....",   // y11
        ".DGGGGD......",   // y12
        "..DDDD.......",   // y13
    ], 4, 5)

    /// 平着抱：琴颈 45° 往右上，琴头在头顶右边
    private static let level: [R] = body + ClawdParts.pattern([
        ".........N.N",    // y-4 弦钮
        "........GGGG",    // y-3 琴头
        ".......GGGD.",    // y-2
        "......NN....",    // y-1 琴颈（两格宽的台阶）
        ".....NW.....",    // y0
        "....NN......",    // y1
        "...WN.......",    // y2
        "..NN........",    // y3
        ".NN.........",    // y4
        "NN..........",    // y5
    ], 11, -4)

    /// 琴头扬起来：琴颈陡得多（每两行往右一格），过了头顶就伸到身子外面，琴头高出脑袋一大截
    private static let raised: [R] = body + ClawdParts.pattern([
        "......N.N",       // y-7 弦钮
        ".....GGGG",       // y-6 琴头
        ".....GGGD",       // y-5
        ".....NN..",       // y-4 琴颈
        ".....WN..",       // y-3
        "....NN...",       // y-2
        "....NW...",       // y-1
        "...NN....",       // y0
        "...NN....",       // y1
        "..NW.....",       // y2
        "..NN.....",       // y3
        ".NN......",       // y4
        "NN.......",       // y5
    ], 12, -7)
}
