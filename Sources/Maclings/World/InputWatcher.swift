import AppKit
import CoreGraphics

// 键盘感知（需要"输入监控"权限，没给就什么都不做）：
// - 按下截图快捷键（⌘⇧3 / ⌘⇧4 / ⌘⇧5，加不加 ⌃ 都算）→ 通知宠物比剪刀手；
// - 打字节奏：只数最近几秒按了几下，**不记录按了哪个键**。
// 用只读（listenOnly）的事件监听，不拦截、不修改任何按键。
// 调试（debug 编译）：MACLINGS_FAKE_TYPING=1 假装一直在打字。

final class InputWatcher {
    static let shared = InputWatcher()

    /// 截图快捷键被按下
    var onScreenshot: (() -> Void)?
    /// 开始一段连续打字（之前停了 4 秒以上）
    var onTypingStart: (() -> Void)?
    private var typingSession = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// 最近按键的时间（只存时间，不存键）
    private var stamps: [TimeInterval] = []
    var fakeTyping: Bool?
    private var retry: Timer?

    var active: Bool { tap != nil }

    /// 正在打字：最近 3 秒按了 6 下以上，且最后一下在 1.5 秒内
    var typing: Bool {
        if let f = fakeTyping { return f }
        let now = ProcessInfo.processInfo.systemUptime
        guard let last = stamps.last, now - last < 1.5 else { return false }
        return stamps.filter { now - $0 < 3 }.count >= 6
    }

    func start() {
        #if DEBUG
        if DevEnv["MACLINGS_FAKE_TYPING"] == "1" { fakeTyping = true }
        #endif
        install()
        // 用户可能之后才在系统设置里给权限：每 10 秒看一次，装上为止
        retry = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if self.tap == nil { self.install() } else { t.invalidate() }
        }
    }

    private func install() {
        guard tap == nil, CGPreflightListenEventAccess() else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: { _, type, event, info in
            if let info {
                let w = Unmanaged<InputWatcher>.fromOpaque(info).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = w.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else {
                    w.handle(event)
                }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        if Brain.logging { print("键盘感知已开启"); fflush(stdout) }
    }

    private func handle(_ e: CGEvent) {
        let f = e.flags
        let code = e.getIntegerValueField(.keyboardEventKeycode)
        // 截图：⌘⇧ + 3(20) / 4(21) / 5(23)，自动重复的不算
        if f.contains(.maskCommand) && f.contains(.maskShift) && [20, 21, 23].contains(code)
            && e.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { self.onScreenshot?() }
            return
        }
        // 带 ⌘ / ⌃ 的是快捷键，不算打字
        guard !f.contains(.maskCommand) && !f.contains(.maskControl) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let prev = stamps.last, now - prev > 4 { typingSession = false }
        stamps.append(now)
        if stamps.count > 40 { stamps.removeFirst(stamps.count - 40) }
        if !typingSession && typing {
            typingSession = true
            DispatchQueue.main.async { self.onTypingStart?() }
        }
    }

    /// 文本光标在屏幕上的位置（AppKit 坐标，原点左下）。需要辅助功能权限；拿不到就返回鼠标位置
    func caretPoint() -> CGPoint {
        if AXIsProcessTrusted(), let p = Self.axCaret() { return p }
        return NSEvent.mouseLocation
    }

    private static func axCaret() -> CGPoint? {
        let sys = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let el = focused else { return nil }
        let elem = el as! AXUIElement
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(elem, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let r = range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(elem, kAXBoundsForRangeParameterizedAttribute as CFString, r, &bounds) == .success,
              let b = bounds else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(b as! AXValue, .cgRect, &rect), rect.width + rect.height > 0 else { return nil }
        // AX 坐标原点在主屏左上角，换成 AppKit 的左下角
        let mainH = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: rect.midX, y: mainH - rect.midY)
    }
}
