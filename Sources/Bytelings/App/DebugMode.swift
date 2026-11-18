import Foundation

/// 调试模式：直接操控宠物的入口（"表演"菜单、"摸摸头""去睡觉吧"这类直接下命令的菜单项）只在调试时出现。
/// 给别人用的版本里不让人直接下命令，宠物做什么要靠它自己和相处慢慢发生，不然把所有东西试一遍就没意思了。
/// 打开方式：用 debug 配置编译（swift build），或者启动时加环境变量 BYTELINGS_DEBUG=1。
enum DebugMode {
    static let enabled: Bool = {
        #if DEBUG
        return true
        #else
        return ProcessInfo.processInfo.environment["BYTELINGS_DEBUG"] != nil
        #endif
    }()
}
