import CoreGraphics

// 绘制风格和挂载点。

/// 绘制风格：道具层按它来决定怎么画
enum RenderStyle: Equatable {
    /// 像素风：每个像素格多少点
    case pixel(CGFloat)
    /// 平滑矢量
    case smooth
}

/// 挂载点：道具、被背的同伴、鼻涕泡都挂在这里。
/// 坐标和绘制器一样：原点在脚底中心、y 向上、单位点；已经考虑了朝向和姿态（x 正方向就是屏幕右边）。
struct PetAnchors {
    /// 头顶中心（同伴站上来、戴帽子的地方）
    var headTop: CGPoint
    /// 两眼中间
    var face: CGPoint
    /// 嘴 / 鼻子（鼻涕泡、吃东西）
    var mouth: CGPoint
    /// 拿东西的手（没有手的物种给嘴边）
    var hand: CGPoint
    /// 另一只手（倒挂、拉降落伞绳、捂耳朵这类要用两只手的场合）
    var otherHand: CGPoint
    /// 被背的同伴脚底放的位置
    var back: CGPoint
    /// 身体主体的矩形
    var body: CGRect
    /// 1.0.0《创造亚当》v3：半躺时身子靠着的坡面，从后往前一串点（脚底原点、y 向上）。道具层按它在身后画一道土坡；nil = 没有坡
    var seat: [CGPoint]? = nil
    /// 围巾围在哪：中心是脖子，宽是围巾那一圈的宽度（高度不用）。nil = 按 face 和 body 估（脸下面、身体那么宽）。
    /// 身子歪着、脑袋和身体错开的姿势（门边探头的 Codex）按身体框估会横出去一大截，由绘制器给
    var neck: CGRect? = nil
}
