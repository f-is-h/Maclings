import Foundation

/// 省电：屏幕上没有醒着的宠物（都睡着、都在家里）时，各处少干活——读窗口列表、画家的装饰、画睡着的宠物都降频。
/// 醒着、在玩的时候一切照常。由 AppDelegate 每帧更新
enum Pacing {
    static var calm = false
}
