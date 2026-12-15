import CoreGraphics
import Foundation

/// 用方块部件拼 Clawd 原版没有的姿势。
///
/// 和原版帧走同一条路：先拼成“调色板下标”的像素网格，再包成 `ClawdSprites.Clip`，
/// 位图和挂载点都由 Clip 生成。所以新姿势和原版在同一个 3pt 网格上逐像素对齐，
/// 挂载点也一定和画出来的位置一致。
///
/// 坐标约定（和原版精灵一样 y 向下，单位是精灵像素）：
/// - `Fig` 里身体、手、眼睛的坐标都相对**身体方块左上角**；腿相对**身体底边**（y = 0 是身体下面第一行）。
/// - 精灵默认朝右（+x 是前方），朝左时由绘制器整体镜像。
enum ClawdParts {
    /// 画布 40×46 像素，脚底中心在 (20, 38)。脚线下面留 8 行给被背着时耷拉的腿
    static let W = 40, H = 46, AX = 20, AY = 38

    /// 调色板：和原版一致（眼睛、阴影、身体），另加原版思考气泡的蓝色；
    /// 后面四个是电吉他（ClawdGuitar）的淡紫琴身、深紫阴影、琴颈和高光。
    /// 琴颈不用眼睛的 0x141413：挂载点按颜色认眼睛，会把琴颈当成眼睛
    enum Ink: UInt8 { case eye = 0, shade = 1, body = 2, blue = 3, guitar = 4, guitarShade = 5, neck = 6, shine = 7 }
    static let palette: [UInt32] = [0x141413, 0xbe684d, 0xd97757, 0x699acb, 0xa597ea, 0x6f5fc9, 0x2a2540, 0xece8ff]

    /// 一个矩形部件
    struct R: CustomStringConvertible {
        var x: Int, y: Int, w: Int, h: Int
        var ink: Ink = .body
        init(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ ink: Ink = .body) {
            self.x = x; self.y = y; self.w = w; self.h = h; self.ink = ink
        }
        var description: String { "\(x),\(y),\(w),\(h),\(ink.rawValue)" }
        func moved(_ dx: Int, _ dy: Int) -> R { R(x + dx, y + dy, w, h, ink) }
    }

    /// 眼睛样式（每只眼睛的基准位置是原版 2×2 眼睛的左上角）
    enum Eyes: String {
        case open       // ■ 原版 2×2
        case tall       // 瞪大（2×3）
        case closed     // ◡ 闭眼（原版冥想的画法）
        case happy      // ^（原版开心的画法）
        case flat       // 一条线（眨眼、困、难过）
        case squeeze    // > <（使劲、疼、捂耳朵）
        case angry      // 内侧往下斜
        case none       // 背面
    }

    /// 一只用部件拼出来的 Clawd
    struct Fig: CustomStringConvertible {
        /// 身体左边相对脚底中心的 x
        var x = -8
        /// 身体底边离脚线多高（站着时 = 腿长 4）
        var ground = 4
        var w = 16, h = 12
        var body: Ink = .body
        var eyes: Eyes = .open
        /// 右眼单独的样式（不对称表情用），nil 和左眼一样
        var eyesR: Eyes? = nil
        var eyeL = (2, 2), eyeR = (12, 2)
        /// 视线偏移（-1…1）
        var look = (0, 0)
        var arms: [R] = Fig.stdArms
        var legs: [R] = Fig.stdLegs
        /// 盖在身体上面画的部件（搭在身上的手、阴影、符号）
        var over: [R] = []
        /// 显式指定的前手位置（像素边坐标），手画在身上、自动算不出来时用
        var hand: (CGFloat, CGFloat)? = nil
        /// 显式指定的另一只手（精灵左边那只，像素边坐标）。弹吉他扫弦的手画在身上，自动算不出来
        var hand2: (CGFloat, CGFloat)? = nil
        /// 拿在身前的器具（电吉他），盖在身体和眼睛上、`over` 下面。不参与挂载点计算：
        /// 挂载点按不带它的样子算（身体框是身体色的最大实心矩形，琴盖在身上会把身体框切小）
        var gear: [R] = []

        static let stdArms = [R(-4, 4, 4, 4), R(16, 4, 4, 4)]
        static let stdLegs = [R(0, 0, 2, 4), R(4, 0, 2, 4), R(10, 0, 2, 4), R(14, 0, 2, 4)]

        /// 每条腿的长度（左到右），用来做抬脚、踮脚
        static func legs(_ lens: [Int], dx: Int = 0, ink: Ink = .body) -> [R] {
            zip(stdLegs, lens).map { R($0.x + dx, 0, 2, $1, ink) }
        }

        /// 缓存用的 key：把所有字段写成字符串
        var description: String {
            func list(_ rs: [R]) -> String { rs.map(\.description).joined(separator: ";") }
            let head = "\(x)|\(ground)|\(w)x\(h)|\(body.rawValue)|\(eyes.rawValue)|\(eyesR?.rawValue ?? "-")"
            let eyePos = "|\(eyeL.0),\(eyeL.1),\(eyeR.0),\(eyeR.1),\(look.0),\(look.1)"
            let handKey = hand.map { "\($0.0),\($0.1)" } ?? "-"
            let hand2Key = hand2.map { "\($0.0),\($0.1)" } ?? "-"
            return head + eyePos + "|" + list(arms) + "|" + list(legs) + "|" + list(over) + "|" + handKey
                + "|" + hand2Key + "|" + list(gear)
        }
    }

    /// 把字符图案变成 1×1 的部件：B 身体、S 阴影、E 眼睛色、L 蓝色；
    /// 吉他：G 淡紫琴身、D 深紫阴影、N 琴颈、W 高光；其余透明
    static func pattern(_ rows: [String], _ x: Int, _ y: Int) -> [R] {
        var out: [R] = []
        for (dy, row) in rows.enumerated() {
            for (dx, ch) in row.enumerated() {
                let ink: Ink?
                switch ch {
                case "B": ink = .body
                case "S": ink = .shade
                case "E": ink = .eye
                case "L": ink = .blue
                case "G": ink = .guitar
                case "D": ink = .guitarShade
                case "N": ink = .neck
                case "W": ink = .shine
                default: ink = nil
                }
                if let ink { out.append(R(x + dx, y + dy, 1, 1, ink)) }
            }
        }
        return out
    }

    /// 搭在身体前面的手（原版 Excited / Facepalm 的画法）：身体色，靠里的一端和下面一行描阴影色。
    /// fromRight 为 true 表示手从右边伸进来（里端在左），false 表示从左边伸进来
    static func armOver(_ x: Int, _ y: Int, _ w: Int, _ h: Int, fromRight: Bool) -> [R] {
        let edge = fromRight ? x : x + w - 1
        return [R(x, y, w, h), R(edge, y, 1, h, .shade), R(x, y + h, w, 1, .shade)]
    }

    static func fig(_ edit: (inout Fig) -> Void) -> Fig {
        var f = Fig()
        edit(&f)
        return f
    }

    // MARK: 光栅化

    private static var cache: [String: ClawdSprites.Clip] = [:]

    /// 把一只 Fig 画成单帧的 Clip（按内容缓存）
    static func clip(_ f: Fig) -> ClawdSprites.Clip {
        let key = f.description
        if let c = cache[key] { return c }
        var px = [UInt8](repeating: 255, count: W * H)
        func put(_ r: R, _ ox: Int, _ oy: Int) {
            for y in max(0, oy + r.y)..<min(H, oy + r.y + r.h) {
                for x in max(0, ox + r.x)..<min(W, ox + r.x + r.w) { px[y * W + x] = r.ink.rawValue }
            }
        }
        let tx = AX + f.x, ty = AY - f.ground - f.h
        for r in f.legs { put(r, tx, ty + f.h) }
        for r in f.arms { put(r, tx, ty) }
        put(R(0, 0, f.w, f.h, f.body), tx, ty)
        for (i, (ex, ey)) in [f.eyeL, f.eyeR].enumerated() {
            let style = i == 0 ? f.eyes : (f.eyesR ?? f.eyes)
            for r in eye(style, left: i == 0) { put(r, tx + ex + f.look.0, ty + ey + f.look.1) }
        }
        // 器具（吉他）：挂载点按不带它的样子算，所以先另外算一份
        var bare: ClawdSprites.FrameAnchors?
        if !f.gear.isEmpty {
            var g = f
            g.gear = []
            bare = clip(g).anchors.first
            for r in f.gear { put(r, tx, ty) }
        }
        for r in f.over { put(r, tx, ty) }

        let hand = f.hand.map { CGPoint(x: CGFloat(tx) + $0.0, y: CGFloat(ty) + $0.1) }
        let hand2 = f.hand2.map { CGPoint(x: CGFloat(tx) + $0.0, y: CGFloat(ty) + $0.1) }
        let c = ClawdSprites.Clip(name: "parts", w: W, h: H, ax: AX, ay: AY, palette: palette, frames: [px]) { a in
            if let bare { a = bare }
            if let hand { a.handR = hand }
            if let hand2 { a.handL = hand2 }
        }
        cache[key] = c
        return c
    }

    /// 一只眼睛的像素，相对原版 2×2 眼睛的左上角（ClawdCreation 也用）
    static func eye(_ s: Eyes, left: Bool) -> [R] {
        let e = Ink.eye
        switch s {
        case .open: return [R(0, 0, 2, 2, e)]
        case .tall: return [R(0, -1, 2, 3, e)]
        case .closed: return [R(-1, 0, 1, 1, e), R(2, 0, 1, 1, e), R(0, 1, 2, 1, e)]
        case .happy: return [R(0, 0, 2, 1, e), R(-1, 1, 1, 1, e), R(2, 1, 1, 1, e)]
        case .flat: return [R(left ? -1 : 0, 1, 3, 1, e)]
        case .squeeze:
            return left ? pattern(["E..", ".EE", "E.."], -1, -1) : pattern(["..E", "EE.", "..E"], 0, -1)
        case .angry:
            return left ? [R(-1, 0, 2, 1, e), R(-1, 1, 3, 1, e)] : [R(1, 0, 2, 1, e), R(0, 1, 3, 1, e)]
        case .none: return []
        }
    }

    // MARK: 动画

    /// 一段部件动画：每帧（时长，画面）
    struct Anim {
        var frames: [(Double, Fig)]
        var loop: Bool

        var length: Double { frames.reduce(0) { $0 + $1.0 } }

        func fig(at t: Double) -> Fig {
            var t = max(0, t)
            if loop { t = t.truncatingRemainder(dividingBy: length) }
            for (d, f) in frames {
                if t < d { return f }
                t -= d
            }
            return frames[frames.count - 1].1
        }
    }

    /// 帧率 fps 的等长帧
    static func even(_ fps: Double, loop: Bool, _ figs: [Fig]) -> Anim {
        Anim(frames: figs.map { (1 / fps, $0) }, loop: loop)
    }
}
