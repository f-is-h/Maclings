import AppKit
import ApplicationServices
import CoreGraphics

/// 系统权限。当前版本的玩法都不依赖它们，先把申请入口准备好，后续玩法会用到：
/// - 辅助功能：推动别的窗口、控制鼠标指针
/// - 输入监控：感知打字节奏（只统计频率，不记录按键内容）
/// - 屏幕录制：读取窗口标题（例如认出正在用哪个 App）
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var inputMonitoring: Bool { CGPreflightListenEventAccess() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    /// "辅助功能"在系统设置里的名字：macOS 27 改叫"设备控制和数据访问"。跟着系统叫，用户才找得到（三种语言都用系统自己的译名）
    static var accessibilityName: String {
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            return L("设备控制和数据访问", "Device Control and Data Access", "デバイスの制御とデータへのアクセス")
        }
        return L("辅助功能", "Accessibility", "アクセシビリティ")
    }

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)   // 这个系统框自带"打开系统设置"按钮
    }

    // 系统只在第一次申请时弹框；之前拒绝过、或者列表里已经有这个 App 但开关是关的，再申请就什么都不显示。
    // 所以申请完还没拿到，就直接打开系统设置里对应的页面，让用户自己打开开关。
    static func requestInputMonitoring() {
        if !CGRequestListenEventAccess() { openSettings("Privacy_ListenEvent") }
    }
    static func requestScreenRecording() {
        if !CGRequestScreenCaptureAccess() { openSettings("Privacy_ScreenCapture") }
    }

    static func openSettings(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    static func requestAll() {
        requestAccessibility()
        requestInputMonitoring()
        requestScreenRecording()
    }
}
