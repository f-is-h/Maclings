// 探针：不看屏幕也能确认宠物是不是真的站在窗口顶边上、有没有卡住。
// 每 2 秒打印一行：每只宠物的脚底中心 x、脚底 y（CG 坐标，y 向下，越大越靠屏幕底部），
// 以及脚下正好是哪个 App 的窗口（"-" 表示地面 / 空中）。
//
// 用法（App 要先在运行；需要在沙盒外跑，否则看不到别的进程的窗口）：
//   swiftc -O -o .build/probe scripts/probe.swift
//   .build/probe [秒数，默认 24]
import CoreGraphics
import Foundation

/// 宠物窗口里，脚底离窗口底边的距离（见 Pet.anchor）
let anchorY: CGFloat = 30

let seconds = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 24 : 24
for round in 0..<max(1, seconds / 2) {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    func rect(_ d: [String: Any]) -> CGRect {
        CGRect(dictionaryRepresentation: d[kCGWindowBounds as String] as! CFDictionary) ?? .zero
    }
    func owner(_ d: [String: Any]) -> String { d[kCGWindowOwnerName as String] as? String ?? "?" }
    func layer(_ d: [String: Any]) -> Int { d[kCGWindowLayer as String] as? Int ?? 0 }

    // 宠物窗口（排除菜单栏图标所在的第 25 层）和其他 App 的普通窗口
    let pets = list.filter { owner($0) == "Bytelings" && layer($0) != 25 }
    let others = list.filter { owner($0) != "Bytelings" && layer($0) == 0 }

    var line = "t=\(round * 2)s"
    if pets.isEmpty { line += " | 没找到宠物窗口（App 没运行，或者在沙盒里跑的）" }
    for p in pets {
        let r = rect(p)
        let feetY = r.maxY - anchorY
        let cx = r.midX
        let on = others.first {
            let o = rect($0)
            return abs(o.minY - feetY) < 2 && cx >= o.minX - 8 && cx <= o.maxX + 8
        }
        line += String(format: " | x=%.0f feetY=%.0f on=%@", cx, feetY, on.map(owner) ?? "-")
    }
    print(line)
    fflush(stdout)
    if round < seconds / 2 - 1 { Thread.sleep(forTimeInterval: 2) }
}
