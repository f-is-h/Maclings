import AppKit
import ApplicationServices

/// Dock：App 启动时图标在 Dock 里弹跳，站在 Dock 上面的宠物跟着蹦。
/// - 启动用 `NSWorkspace` 的通知（不需要权限）。
/// - 图标在哪：有辅助功能权限时从 Dock 进程的辅助功能树里找同名的 `AXDockItem`，拿到它的位置；
///   没有权限就不知道图标在哪，只让 Dock 上的宠物转头看一眼、小跳一下。
/// - 只认放在屏幕底下的 Dock（放在左右两边、或者自动隐藏的不管）。
final class DockWatcher {
    static let shared = DockWatcher()

    /// App 开始启动：图标在屏幕上的 x（不知道就是 nil）、App 名字
    var onAppLaunch: ((CGFloat?, String) -> Void)?

    private var observer: NSObjectProtocol?

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular, app.processIdentifier != getpid() else { return }
            let name = app.localizedName ?? ""
            // 刚开始启动时 Dock 里可能还没有这个图标（没固定在 Dock 上的 App），稍等一下再找
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                let x = Self.iconX(named: name)
                if Brain.logging { print("    Dock：\(name) 启动了，图标 x=\(x.map { String(format: "%.0f", $0) } ?? "不知道")"); fflush(stdout) }
                self.onAppLaunch?(x, name)
            }
        }
    }

    /// Dock 在主屏底下吗：可见区域底边比屏幕底边高
    static var dockAtBottom: Bool {
        guard let s = NSScreen.screens.first else { return false }
        return s.visibleFrame.minY - s.frame.minY > 8
    }

    /// Dock 放在屏幕底下时，它真正占的那块（AppKit 坐标，主屏）：从 Dock 的辅助功能树里读图标列表（AXList）的位置和大小。
    /// 系统给的可用区域是按 Dock 高度整条横切的，Dock 没占满宽度时两边其实空着；这里拿到的才是 Dock 本身。
    /// 没有辅助功能权限、Dock 不在底下（左右两边、自动隐藏）时返回 nil。读一次要几毫秒，调用方自己隔一会儿再读
    static func dockFrame() -> CGRect? {
        guard AXIsProcessTrusted(), dockAtBottom, let screen = NSScreen.screens.first,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        for e in children(root) {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &role)
            guard (role as? String) == kAXListRole as String else { continue }
            var posRef: CFTypeRef?, sizeRef: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &posRef)
            AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &sizeRef)
            var p = CGPoint.zero, sz = CGSize.zero
            if let posRef, CFGetTypeID(posRef) == AXValueGetTypeID() { AXValueGetValue(posRef as! AXValue, .cgPoint, &p) }
            if let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() { AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz) }
            guard sz.width > 20, sz.height > 10 else { continue }
            // 辅助功能坐标原点在主屏左上角、y 向下；换成 AppKit（主屏左下角、y 向上）
            return CGRect(x: p.x, y: screen.frame.maxY - p.y - sz.height, width: sz.width, height: sz.height)
        }
        return nil
    }

    /// 从 Dock 的辅助功能树里找某个 App 图标的中心 x（AppKit 坐标）。没权限、找不到返回 nil
    static func iconX(named name: String) -> CGFloat? {
        guard !name.isEmpty, AXIsProcessTrusted(), dockAtBottom,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        for list in children(root) {
            for item in children(list) {
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &title)
                guard (title as? String) == name else { continue }
                var posRef: CFTypeRef?, sizeRef: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posRef)
                AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeRef)
                var p = CGPoint.zero, sz = CGSize.zero
                if let posRef, CFGetTypeID(posRef) == AXValueGetTypeID() { AXValueGetValue(posRef as! AXValue, .cgPoint, &p) }
                if let sizeRef, CFGetTypeID(sizeRef) == AXValueGetTypeID() { AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz) }
                guard sz.width > 0 else { return nil }
                // 辅助功能的坐标原点在主屏左上角，x 方向和 AppKit 一样
                return p.x + sz.width / 2
            }
        }
        return nil
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v)
        return (v as? [AXUIElement]) ?? []
    }
}
