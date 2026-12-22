// 天气菜单和城市输入
import AppKit

// MARK: - 天气菜单（菜单栏里的全局项）

extension AppDelegate {
    func weatherMenu() -> NSMenuItem {
        let wx = Weather.shared
        let item = NSMenuItem(title: wx.summary, action: nil, keyEquivalent: "")
        let m = NSMenu()
        let on = ClosureMenuItem(title: L("按天气换装", "Dress for the weather", "天気に合わせて着替える")) { wx.enabled.toggle() }
        on.state = wx.enabled ? .on : .off
        m.addItem(on)
        m.addItem(.separator())
        let cur = wx.city
        for c in Weather.presets {
            let it = ClosureMenuItem(title: Weather.displayName(c)) { wx.city = c }
            it.state = c == cur ? .on : .off
            m.addItem(it)
        }
        if !Weather.presets.contains(cur) {
            let it = NSMenuItem(title: cur.name, action: nil, keyEquivalent: "")
            it.state = .on
            m.addItem(it)
        }
        m.addItem(ClosureMenuItem(title: L("其他城市…", "Other city…", "ほかの都市…")) { Self.askCity() })
        m.addItem(.separator())
        let note = NSMenuItem(title: L("天气数据来自 Open-Meteo，只发送城市的经纬度", "Weather from Open-Meteo. Only the city's coordinates are sent.",
                                       "天気は Open-Meteo から。送るのは都市の緯度経度だけです"), action: nil, keyEquivalent: "")
        note.isEnabled = false
        m.addItem(note)
        item.submenu = m
        return item
    }

    /// 弹框输入城市名，用 Open-Meteo 地名搜索换成经纬度
    static func askCity() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("输入城市名", "Enter a city", "都市名を入力")
        alert.informativeText = L("中文、日文、英文都可以，例如：横滨、Kyoto、London", "Any language works, e.g. Yokohama, 京都, London",
                                  "日本語・英語・中国語どれでも OK。例：横浜、Kyoto、London")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: L("确定", "OK", "OK"))
        alert.addButton(withTitle: L("取消", "Cancel", "キャンセル"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        Weather.lookup(name) { result in
            switch result {
            case .found(let city):
                Weather.shared.city = city
            case .notFound, .failed:
                let a = NSAlert()
                if case .failed = result {
                    a.messageText = L("没能连上天气服务", "Couldn't reach the weather service", "天気サービスにつながりませんでした")
                    a.informativeText = L("检查一下网络，过一会儿再试。", "Check your connection and try again in a bit.", "ネットワークを確認して、少ししてからもう一度どうぞ。")
                } else {
                    a.messageText = L("没有找到“\(name)”", "Couldn't find “\(name)”", "「\(name)」が見つかりませんでした")
                }
                a.runModal()
            }
        }
    }
}
