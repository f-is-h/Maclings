import AppKit
import Sparkle

/// 自动更新（Sparkle 2，做法照搬用户的 Blenny 项目）。
/// - Info.plist 里有 HTTPS 的 SUFeedURL 和 SUPublicEDKey 才启用；scripts/build.sh 只在正式版、配好 EdDSA 公钥时写这两个键。
///   所以 debug 编译、`swift build` 直接跑的二进制里没有"检查更新"，也不会联网。
/// - 默认不自动检查（SUEnableAutomaticChecks = false），用户可以在"更多设置"里打开。
final class Updater: NSObject {
    static let shared = Updater()
    private var controller: SPUStandardUpdaterController?

    /// 菜单里要不要放"检查更新"
    var isAvailable: Bool { controller != nil }

    func start() {
        guard controller == nil, Self.configured else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func check(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(sender)
    }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Info.plist 里的 feed 是 HTTPS、公钥像样（32 字节的 base64）
    private static var configured: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:)), feed.scheme == "https",
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32 else { return false }
        return true
    }
}
