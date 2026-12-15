import Foundation

/// 调试模式：直接操控宠物的入口（"表演"菜单、"摸摸头""去睡觉吧"这类直接下命令的菜单项）只在调试时出现。
/// 给别人用的版本里不让人直接下命令，宠物做什么要靠它自己和相处慢慢发生，不然把所有东西试一遍就没意思了。
/// 只看编译配置：debug 编译（swift build）恒为开，release 编译（swift build -c release，发布用）恒为关，
/// 没有任何运行时开关（环境变量、偏好）能在 release 里打开它。
enum DebugMode {
    #if DEBUG
    static let enabled = true
    #else
    static let enabled = false
    #endif
}

#if DEBUG
/// 开发用环境变量（`MACLINGS_` 开头的快照、假装、日志、临时数据目录……）的唯一读取入口。
/// 只在 debug 编译里存在：release 编译里没有这个类型，读取处必须包在 `#if DEBUG` 里，
/// 漏了的话 release 直接编译不过，变量名也不会进发布的二进制。
enum DevEnv {
    static var all: [String: String] { ProcessInfo.processInfo.environment }
    static subscript(_ name: String) -> String? { all[name] }
    /// 设了就算（不管值是什么）
    static func has(_ name: String) -> Bool { self[name] != nil }
    static func double(_ name: String) -> Double? { self[name].flatMap(Double.init) }
}
#endif
