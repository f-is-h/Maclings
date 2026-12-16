import Foundation

/// 界面语言（1.0.0）：简体中文、英文、日文。
/// 不用 .lproj / String Catalog：SwiftPM 可执行产物拼成 .app 时没有资源包，而且三种语言写在一起，改文案时不会漏掉某一种。
/// 写法：`L("中文", "English", "日本語")`，插值照常写。日志（RunLog）和调试文案只写中文，不走这里。
enum Lang: String, CaseIterable {
    case zh, en, ja

    static let defaultsKey = "app.language"

    /// 菜单里显示的名字（用这种语言自己的写法）
    var nativeName: String {
        switch self {
        case .zh: return "简体中文"
        case .en: return "English"
        case .ja: return "日本語"
        }
    }

    /// App 域里的 AppleLanguages 是不是我们写的（"系统设置 → 语言与地区 → 应用程序"也写同一个键，那个不能乱删）
    private static let ownsAppleLanguagesKey = "app.language.ownsAppleLanguages"

    /// 用户在菜单里选的语言；nil = 跟随系统
    static var override: Lang? {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(Lang.init(rawValue:)) }
        set {
            let d = UserDefaults.standard
            d.set(newValue?.rawValue, forKey: defaultsKey)
            // 系统自带的界面（关于面板、按钮、Sparkle 的更新窗口）也跟着换：下次启动生效
            if let l = newValue {
                d.set([l == .zh ? "zh-Hans" : l.rawValue], forKey: "AppleLanguages")
                d.set(true, forKey: ownsAppleLanguagesKey)
            } else if d.bool(forKey: ownsAppleLanguagesKey) {
                // 只删自己写的；用户在系统设置里给这个 App 单独设的语言保留
                d.removeObject(forKey: "AppleLanguages")
                d.removeObject(forKey: ownsAppleLanguagesKey)
            }
            cached = nil
        }
    }

    /// 跟随系统时用哪种：按首选语言顺序，第一个认识的；都不认识就用英文。
    /// 不直接读 `Locale.preferredLanguages`：它会混进我们自己写的 AppleLanguages，"跟随系统（X）"就成了用户刚选的语言。
    /// 顺序：系统设置里给这个 App 单独设的语言 → 系统的首选语言 → Locale.preferredLanguages（读不到时兜底）
    static var system: Lang {
        let d = UserDefaults.standard
        var ids: [String] = []
        if !d.bool(forKey: ownsAppleLanguagesKey), let id = Bundle.main.bundleIdentifier,
           let perApp = d.persistentDomain(forName: id)?["AppleLanguages"] as? [String] {
            ids += perApp
        }
        if let global = d.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String] {
            ids += global
        }
        ids += Locale.preferredLanguages
        for id in ids {
            let code = id.lowercased()
            if code.hasPrefix("zh") { return .zh }
            if code.hasPrefix("ja") { return .ja }
            if code.hasPrefix("en") { return .en }
        }
        return .en
    }

    private static var cached: Lang?

    /// 现在用的语言（每帧都可能读，缓存一下）
    static var current: Lang {
        if let c = cached { return c }
        #if DEBUG
        // 调试：MACLINGS_LANG=en / ja / zh 临时指定（快照看三种语言的排版用）
        if let e = DevEnv["MACLINGS_LANG"], let l = Lang(rawValue: e) { cached = l; return l }
        #endif
        let l = override ?? system
        cached = l
        return l
    }
}

/// 按当前语言挑一句。三种都必须写。
@inline(__always)
func L(_ zh: @autoclosure () -> String, _ en: @autoclosure () -> String, _ ja: @autoclosure () -> String) -> String {
    switch Lang.current {
    case .zh: return zh()
    case .en: return en()
    case .ja: return ja()
    }
}
