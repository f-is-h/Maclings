import AppKit
import ApplicationServices

/// 只读探针：`MACLINGS_PROBE=desktop`。打印能不能拿到小组件窗口、桌面图标位置、Dock 图标、废纸篓，然后退出。
/// 不建宠物、不读写长期记忆、不发 Apple 事件（不会弹 Finder 自动化授权框）。
/// 辅助功能权限按可执行文件算：要用装好的 /Applications/Maclings.app 里的那份跑，才有权限。
enum Probe {
    static func runIfRequested() -> Bool {
        guard ProcessInfo.processInfo.environment["MACLINGS_PROBE"] == "desktop" else { return false }
        _ = NSApplication.shared
        print("== 屏幕")
        for s in NSScreen.screens { print("  frame \(s.frame)  visible \(s.visibleFrame)") }
        print("  辅助功能权限：\(AXIsProcessTrusted())")

        print("== 系统窗口列表里非普通层的窗口（找小组件、桌面图标层）")
        let list = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        var byOwner: [String: [(Int, CGRect, String)]] = [:]
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
            let name = w[kCGWindowName as String] as? String ?? ""
            let onscreen = w[kCGWindowIsOnscreen as String] as? Bool ?? false
            guard layer != 0, let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd), r.width > 20, r.height > 20, onscreen else { continue }
            byOwner[owner, default: []].append((layer, r, name))
        }
        for (owner, ws) in byOwner.sorted(by: { $0.key < $1.key }) {
            print("  \(owner)：\(ws.count) 个")
            for (layer, r, name) in ws.prefix(8) {
                print("    layer \(layer)  \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))  \(name)")
            }
        }

        print("== Finder 桌面（辅助功能）")
        if AXIsProcessTrusted(), let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            let root = AXUIElementCreateApplication(finder.processIdentifier)
            for c in children(root) {
                let role = str(c, kAXRoleAttribute), title = str(c, kAXTitleAttribute) ?? ""
                print("  \(role ?? "?") \(title)  子元素 \(children(c).count)")
                if role == "AXScrollArea" {
                    for g in children(c) {
                        let items = children(g)
                        print("    \(str(g, kAXRoleAttribute) ?? "?")：\(items.count) 个")
                        for it in items.prefix(12) {
                            print("      \(str(it, kAXRoleAttribute) ?? "?") 「\(str(it, kAXTitleAttribute) ?? "")」 \(frame(it).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))×\(Int($0.height))" } ?? "无位置")  位置可改：\(settable(it, kAXPositionAttribute))")
                        }
                    }
                }
            }
        } else {
            print("  没有辅助功能权限或 Finder 没在跑")
        }

        // 宠物用的 Dock 平台范围（读不到时整条底边按 Dock 高度当地面）、踢图标能不能用
        print("== Dock 实际范围：\(DockWatcher.dockFrame().map { "\($0.integral)" } ?? "读不到（没有辅助功能权限，或 Dock 不在底下）")")
        print("== Finder 自动化权限：\(DesktopIcons.shared.canMove)")
        print("== Dock 图标（辅助功能）")
        if AXIsProcessTrusted(), let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            for list in children(AXUIElementCreateApplication(dock.processIdentifier)) {
                let items = children(list)
                print("  \(str(list, kAXRoleAttribute) ?? "?")：\(items.count) 个，比如 " +
                      items.prefix(4).map { "「\(str($0, kAXTitleAttribute) ?? "")」\(frame($0).map { "x\(Int($0.midX))" } ?? "")" }.joined(separator: " "))
            }
        }

        print("== 废纸篓")
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        do {
            let n = try FileManager.default.contentsOfDirectory(atPath: trash.path).count
            print("  能读，\(n) 项")
        } catch {
            print("  读不了：\(error.localizedDescription)")
        }
        return true
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v)
        return (v as? [AXUIElement]) ?? []
    }

    private static func str(_ e: AXUIElement, _ a: String) -> String? {
        var v: CFTypeRef?
        AXUIElementCopyAttributeValue(e, a as CFString, &v)
        return v as? String
    }

    private static func settable(_ e: AXUIElement, _ a: String) -> Bool {
        var b: DarwinBoolean = false
        AXUIElementIsAttributeSettable(e, a as CFString, &b)
        return b.boolValue
    }

    private static func frame(_ e: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p)
        AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &s)
        guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }
}
