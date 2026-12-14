import Foundation

/// 省电：屏幕上没有醒着的宠物（都睡着、都在家里）时，各处少干活——读窗口列表、画家的装饰、画睡着的宠物都降频。
/// 醒着、在玩的时候一切照常。由 AppDelegate 每帧更新
enum Pacing {
    static var calm = false
    /// 屏幕睡了或锁着：谁也看不见。宠物不重画，主循环降到每秒 20 次（宠物这时已经睡下了，见 `SystemEvents.userAway`）
    static var unseen = false
}
