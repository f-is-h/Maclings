// 测试窗口：在另一个进程里开一个普通窗口，按时间表移动、缩小、关掉、全屏，用来验证宠物对窗口变化的反应。
// Maclings 自己的窗口会被它忽略，所以测试窗口必须是别的进程。
//
// 用法（在沙盒外跑）：
//   swiftc -O -o .build/testwindow scripts/testwindow.swift
//   .build/testwindow [脚本]      脚本默认 "shrink"，可选：shrink（慢慢缩小）、pop（反复弹出新窗口）、fullscreen（进出全屏）、stay（只开着不动）、low（贴着 Dock 开着不动）
import AppKit

let mode = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "shrink"
let app = NSApplication.shared
app.setActivationPolicy(.regular)

func makeWindow(_ r: CGRect, title: String) -> NSWindow {
    let w = NSWindow(contentRect: r, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    w.title = title
    w.collectionBehavior = [.fullScreenPrimary]
    w.isReleasedWhenClosed = false
    w.makeKeyAndOrderFront(nil)
    return w
}

let screen = NSScreen.main!.visibleFrame
// low：窗口底边贴着 Dock 上沿（捉迷藏要躲在它后面）
let startY = mode == "low" ? screen.minY : screen.midY - 150
var main = makeWindow(CGRect(x: screen.midX - 300, y: startY, width: 600, height: 300), title: "Maclings 测试窗口")
var t = 0.0
var extra: [NSWindow] = []
print("测试窗口：\(mode)")

Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
    t += 0.05
    switch mode {
    case "shrink":
        // 前 8 秒不动（让宠物跳上来），之后每 6 秒从两边各缩 20 点（和拖着改窗口大小时一帧一小步差不多）
        if t > 8 {
            let step = Int((t - 8) / 6)
            let w = max(160, 600 - CGFloat(step) * 40)
            var f = main.frame
            if abs(f.width - w) > 1 {
                f.origin.x = screen.midX - w / 2
                f.size.width = w
                main.setFrame(f, display: true)
                print(String(format: "%.0fs 缩到宽 %.0f", t, w))
            }
        }
        if t > 50 { NSApp.terminate(nil) }
    case "pop":
        // 每 10 秒在随机位置弹出一个新窗口，弹出 3 秒后关掉
        if Int(t * 20) % 200 == 0 {
            let r = CGRect(x: .random(in: screen.minX...(screen.maxX - 400)), y: .random(in: screen.minY...(screen.maxY - 300)), width: 400, height: 260)
            extra.append(makeWindow(r, title: "弹出来的窗口"))
            print(String(format: "%.0fs 弹出新窗口", t))
        }
        if Int(t * 20) % 200 == 60, let w = extra.first { w.close(); extra.removeFirst() }
        if t > 60 { NSApp.terminate(nil) }
    case "fullscreen":
        if abs(t - 5) < 0.03 { main.toggleFullScreen(nil); print("进入全屏") }
        if abs(t - 30) < 0.03 { main.toggleFullScreen(nil); print("退出全屏") }
        if t > 45 { NSApp.terminate(nil) }
    default:
        if t > 120 { NSApp.terminate(nil) }
    }
}
app.activate(ignoringOtherApps: false)
app.run()
