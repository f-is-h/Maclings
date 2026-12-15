import Foundation

/// 活泼等级：恶作剧能闹到什么程度。菜单栏里选，存在 UserDefaults。
/// 越往上越会动你的东西，动了都会自己复原；需要权限的那几级没给权限就等于下一级。
enum Mischief {
    static let defaultsKey = "mischief.level"
    static let defaultLevel = 1

    /// 菜单里的几档（等级、名字、说明）
    static let levels: [(level: Int, name: String, note: String)] = [
        (0, "乖巧", "只卖萌，不恶作剧"),
        (1, "调皮", "抓着鼠标光标挂着、在屏幕角落涂鸦、互相使坏；不碰你的东西"),
        (2, "捣蛋", "还会轻轻推一下窗口，推完推回去（需要辅助功能权限）"),
        (3, "大闹", "还会推桌面图标，推完推回去（需要 Finder 自动化权限）"),
    ]

    /// 现在的等级。debug 编译里 `MACLINGS_MISCHIEF=3` 可以临时覆盖
    static var level: Int {
        get {
            #if DEBUG
            if let e = DevEnv["MACLINGS_MISCHIEF"], let v = Int(e) { return v }
            #endif
            guard UserDefaults.standard.object(forKey: defaultsKey) != nil else { return defaultLevel }
            return UserDefaults.standard.integer(forKey: defaultsKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    /// 至少到了这一级
    static func allows(_ needed: Int) -> Bool { level >= needed }
}
