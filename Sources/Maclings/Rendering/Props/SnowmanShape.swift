// 雪人的尺寸
import CoreGraphics
import Foundation

/// 雪人的尺寸：行为层（滚球时球贴着手、脑袋放到哪）和道具层共用
enum SnowmanShape {
    /// 进度 v 时身子和脑袋的半径：0…0.45 滚身子，0.45…0.8 团脑袋
    static func radii(_ v: CGFloat, _ m: PetMetrics) -> (body: CGFloat, head: CGFloat) {
        let k = max(14, m.bodyWidth * 0.32)
        let b1 = min(1, v / 0.45), b2 = min(1, max(0, (v - 0.45) / 0.35))
        return (k * 0.62 * b1, k * 0.42 * b2)
    }
}
