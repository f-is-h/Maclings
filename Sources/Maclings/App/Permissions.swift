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

    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func requestInputMonitoring() { _ = CGRequestListenEventAccess() }
    static func requestScreenRecording() { _ = CGRequestScreenCaptureAccess() }

    static func requestAll() {
        requestAccessibility()
        requestInputMonitoring()
        requestScreenRecording()
    }
}
