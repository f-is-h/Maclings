import Foundation

/// 活泼等级：恶作剧能闹到什么程度。菜单栏里选，存在 UserDefaults。
/// 越往上越会动你的东西，动了都会自己复原；需要权限的那几级没给权限就等于下一级。
enum Mischief {
    static let defaultsKey = "mischief.level"
    static let defaultLevel = 1

    /// 菜单里的几档（等级、名字、说明）
    static var levels: [(level: Int, name: String, note: String)] {
        [
            (0, L("乖巧", "Angelic", "いい子"), L("只卖萌，不恶作剧", "just cute, no pranks", "かわいいだけ、いたずらなし")),
            (1, L("调皮", "Playful", "やんちゃ"), L("抓着鼠标光标挂着、在屏幕角落涂鸦、互相使坏；不碰你的东西",
                                                "hang off your cursor, doodle in corners, prank each other; your stuff stays untouched",
                                                "カーソルにぶら下がる、すみっこに落書き、おたがいにいたずら。あなたの物には触りません")),
            (2, L("捣蛋", "Naughty", "わんぱく"), L("还会轻轻推一下窗口，推完推回去（需要“\(Permissions.accessibilityName)”权限）",
                                                "also gives windows a little shove, then puts them back (needs \(Permissions.accessibilityName))",
                                                "ウインドウをちょっと押して元に戻す（「\(Permissions.accessibilityName)」が必要）")),
            (3, L("大闹", "Wild", "大あばれ"), L("还会推桌面图标，推完推回去（需要 Finder 自动化权限）",
                                             "also pushes desktop icons around, then puts them back (needs Finder automation)",
                                             "デスクトップのアイコンも押して元に戻す（Finder のオートメーションが必要）")),
        ]
    }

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
