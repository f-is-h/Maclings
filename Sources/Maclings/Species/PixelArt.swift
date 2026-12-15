import CoreGraphics
import Foundation

/// 像素感：把矢量画的物种（Codex）先画到低分辨率的小图上，再按最近邻放大，看起来像真实应用里的像素画。
///
/// - 格子对齐屏幕（不是对齐宠物窗口）：窗口跟着宠物按小数点移动，格子要是跟着窗口走，钉在地上的脚每帧会重新栅格化、抖一格。
/// - 身体整体对齐到格子：移动时按整格跳，形状不会因为落在格子的不同位置而闪；偏移量通过 `PetPose.pixelShiftX` 告诉绘制器，
///   钉在屏幕上的东西（走路着地的脚）把它补回去，在屏幕上的位置每帧不变，栅格化也就不变。
/// - 一格是整数个设备像素（Retina 上 1 点 = 2 像素），放大后的格子大小一致。
/// - 小图里不抗锯齿：每格要么是这个颜色要么是那个，轮廓、脸上的字都是硬台阶，和原版像素画一样（开着抗锯齿会糊成一片）。
///   描边细于一格会断，所以绘制器按 `PetPose.pixelCell` 把描边加粗到至少一格。道具本身的半透明照样保留。
/// - 只有身体和身上的道具过这一遍；影子、特效、对话气泡照常画。
enum PixelArt {
    static let defaultsKey = "pixelArt.size"
    /// 默认格子大小（点）
    static let defaultSize: CGFloat = 1
    #if DEBUG
    /// 菜单里的几档（只在 debug 编译里能调）
    static let presets: [(name: String, size: CGFloat)] = [("关", 0), ("细（1 点）", 1), ("中（1.5 点）", 1.5), ("粗（2 点）", 2)]
    #endif

    #if DEBUG
    private static let envOverride: CGFloat? = DevEnv.double("MACLINGS_PIXEL").map { CGFloat($0) }
    /// 测试用：`MACLINGS_PIXEL_NOCOMP=1` 不告诉绘制器身体挪了多少（着地的脚不补偿），自测里用来对照
    static let noCompensation = DevEnv.has("MACLINGS_PIXEL_NOCOMP")

    /// 现在的格子大小（点），0 表示关。只在 debug 编译里能调：菜单"Codex 像素感"选（存在 UserDefaults），
    /// `MACLINGS_PIXEL=1.5` 可以临时覆盖（快照对比用）
    static var size: CGFloat {
        get {
            if let v = envOverride { return v }
            guard UserDefaults.standard.object(forKey: defaultsKey) != nil else { return defaultSize }
            return CGFloat(UserDefaults.standard.double(forKey: defaultsKey))
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: defaultsKey) }
    }
    #else
    static let noCompensation = false
    /// release 固定用默认格子，不读之前存的偏好，菜单里也没有调整项
    static var size: CGFloat { defaultSize }
    #endif

    /// 最大画布（点，原点在脚底中心）：够放头顶的伞、倒挂、降落伞，又不会每帧分配太大的图
    private static let maxBox = CGRect(x: -170, y: -120, width: 340, height: 360)

    /// 在 ctx（原点在脚底中心、y 向上、没有旋转）里按像素感画 body。
    /// screenOrigin：ctx 所在窗口左下角在屏幕上的位置（点），用来让格子对齐屏幕；快照传 nil，按画布对齐。
    /// body 收到的第二个参数是身体往左挪了多少点（绘制器把钉在屏幕上的东西往右补回去），第三个是实际的格子大小（点）
    static func draw(in ctx: CGContext, cell: CGFloat, screenOrigin: CGPoint?, body: (CGContext, CGFloat, CGFloat) -> Void) {
        let t = ctx.userSpaceToDeviceSpaceTransform
        let scale = max(0.5, sqrt(abs(t.a * t.d - t.b * t.c)))
        let cellDev = max(1, (cell * scale).rounded())
        let cp = cellDev / scale

        // 脚底中心在"屏幕设备像素"里的位置：窗口位置 + 窗口里的位置
        let o = ctx.convertToDeviceSpace(CGPoint.zero)
        let wx = o.x + (screenOrigin?.x ?? 0) * scale
        let wy = o.y + (screenOrigin?.y ?? 0) * scale
        // 横向对齐到格子（往左挪 0…1 格）；纵向只对齐到整设备像素（脚底在地面上，不能沉下去一格）
        let phaseX = (wx.truncatingRemainder(dividingBy: cellDev) + cellDev).truncatingRemainder(dividingBy: cellDev)
        let phaseY = wy - floor(wy)
        let shiftX = phaseX / scale

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: -shiftX, y: -phaseY / scale)

        let box = ctx.boundingBoxOfClipPath.intersection(maxBox)
        guard !box.isNull, box.width > 0, box.height > 0 else { return }
        let x0 = floor(box.minX / cp) * cp, y0 = floor(box.minY / cp) * cp
        let nx = Int(ceil((box.maxX - x0) / cp)), ny = Int(ceil((box.maxY - y0) / cp))
        guard nx > 0, ny > 0, nx * ny < 1_000_000,
              let off = CGContext(data: nil, width: nx, height: ny, bitsPerComponent: 8, bytesPerRow: nx * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        off.scaleBy(x: 1 / cp, y: 1 / cp)
        off.translateBy(x: -x0, y: -y0)
        off.setShouldAntialias(false)
        body(off, shiftX, cp)

        guard let img = off.makeImage() else { return }
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: x0, y: y0, width: CGFloat(nx) * cp, height: CGFloat(ny) * cp))
    }
}
