import AppKit

/// 一个只读的文本窗口（翻译器、成长档案、日记共用），内容是带格式的文字
final class InfoWindow: NSObject, NSWindowDelegate {
    let panel: NSPanel
    private let textView: NSTextView
    var onClose: (() -> Void)?

    init(title: String, size: CGSize = CGSize(width: 460, height: 560)) {
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                        styleMask: [.titled, .closable, .resizable, .utilityWindow],
                        backing: .buffered, defer: false)
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: size))
        scroll.hasVerticalScroller = true
        scroll.autoresizingMask = [.width, .height]
        textView = NSTextView(frame: CGRect(origin: .zero, size: size))
        textView.isEditable = false
        textView.isSelectable = true
        textView.textContainerInset = CGSize(width: 14, height: 14)
        textView.autoresizingMask = [.width]
        textView.backgroundColor = .textBackgroundColor
        scroll.documentView = textView
        panel.contentView = scroll
        super.init()
        panel.delegate = self
        panel.center()
    }

    func show(_ text: NSAttributedString, scrollToEnd: Bool = false) {
        textView.textStorage?.setAttributedString(text)
        if scrollToEnd { textView.scrollToEndOfDocument(nil) }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func update(_ text: NSAttributedString, scrollToEnd: Bool) {
        guard panel.isVisible else { return }
        textView.textStorage?.setAttributedString(text)
        if scrollToEnd { textView.scrollToEndOfDocument(nil) }
    }

    func windowWillClose(_ notification: Notification) { onClose?() }
}

/// 拼带格式文字的小工具
struct RichText {
    private(set) var out = NSMutableAttributedString()

    mutating func title(_ s: String) {
        out.append(NSAttributedString(string: s + "\n", attributes: [.font: NSFont.systemFont(ofSize: 17, weight: .bold),
                                                                     .foregroundColor: NSColor.labelColor]))
    }
    mutating func heading(_ s: String) {
        out.append(NSAttributedString(string: "\n" + s + "\n", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                                                                            .foregroundColor: NSColor.labelColor]))
    }
    mutating func line(_ s: String, secondary: Bool = false) {
        out.append(NSAttributedString(string: s + "\n", attributes: [.font: NSFont.systemFont(ofSize: 12),
                                                                     .foregroundColor: secondary ? NSColor.secondaryLabelColor : NSColor.labelColor]))
    }
    mutating func mono(_ s: String) {
        out.append(NSAttributedString(string: s + "\n", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                                                                     .foregroundColor: NSColor.secondaryLabelColor]))
    }
    /// 0…1 的条
    mutating func bar(_ name: String, _ v: Double, left: String = "", right: String = "") {
        let n = 20
        let k = Int((clamp(v, 0, 1) * Double(n)).rounded())
        let bar = String(repeating: "█", count: k) + String(repeating: "░", count: n - k)
        out.append(NSAttributedString(string: "\(name)  ", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        out.append(NSAttributedString(string: "\(left) \(bar) \(right)\n",
                                      attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                                                   .foregroundColor: NSColor.secondaryLabelColor]))
    }
}

enum InfoPages {
    /// 翻译器：它们说过的话，原文 + 翻译
    static func translator() -> NSAttributedString {
        var t = RichText()
        t.title(L("翻译器", "Translator", "ほんやく"))
        t.line(L("它们之间说的话人类读不懂：Clawd 用摩斯码，Codex 用二进制。这里是翻译。", "Humans can't read what they say to each other: Clawd uses Morse code, Codex uses binary. Here's the translation.", "ふたりの会話は人間には読めません。Clawd はモールス信号、Codex は2進数で話します。ここでほんやくします。"), secondary: true)
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let entries = ChatLog.shared.entries
        if entries.isEmpty { t.line(L("\n还没有说过话。", "\nNothing said yet.", "\nまだ何も話していません。")) }
        for e in entries {
            t.heading("\(f.string(from: e.date))  \(e.speaker) → \(e.listener)")
            t.mono(e.text)
            t.line(e.translation)
        }
        return t.out
    }

    /// 成长档案：身份、陪伴、性格变化、统计、里程碑
    static func profile(_ pet: Pet) -> NSAttributedString {
        var t = RichText()
        guard let m = pet.memory else { return t.out }
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        t.title("\(m.identity.name) 的成长档案")
        t.line("\(pet.species.displayName) · 领养于 \(df.string(from: m.identity.adoptedAt)) · 相处第 \(Int(m.companionDays) + 1) 天", secondary: true)

        t.heading("现在")
        t.bar("饱  ", m.care.fullness)
        t.bar("不渴", m.care.hydration)
        t.bar("干净", m.care.cleanliness)
        t.bar("心情", (m.mood + 1) / 2, left: "低", right: "高")

        t.heading("性格（和刚领养时比）")
        let base = pet.species.personality
        let now = m.personality(from: base)
        func delta(_ a: Double, _ b: Double) -> String {
            let d = b - a
            if abs(d) < 0.005 { return "没变" }
            return String(format: "%@%.2f", d > 0 ? "+" : "", d)
        }
        t.line("好奇 \(delta(base.curiosity, now.curiosity))　爱玩 \(delta(base.playfulness, now.playfulness))　社交 \(delta(base.sociability, now.sociability))")
        t.line("冒险 \(delta(base.adventurousness, now.adventurousness))　容易困 \(delta(base.sleepiness, now.sleepiness))")
        let tr = m.traits
        t.bar("黏人  ", tr.affection)
        t.bar("胆量  ", (tr.boldness + 1) / 2, left: "警惕", right: "胆大")
        t.bar("夜猫子", tr.nightOwl)
        t.bar("脾气  ", tr.temper, left: "温和", right: "火爆")
        t.bar("信任你", (tr.ownerTrust + 1) / 2, left: "躲着", right: "黏着")

        let s = m.stats
        t.heading("统计")
        t.line(String(format: "一起待了 %.1f 小时（你在电脑前时醒着 %.1f 小时）", s.companionSeconds / 3600, s.awakeWithOwnerSeconds / 3600))
        t.line("被摸 \(s.pettedCount) 次 · 被戳 \(s.pokedCount) 次 · 被喂 \(s.fedCount) 次 · 喝水 \(s.wateredCount) 次 · 洗澡 \(s.bathedCount) 次")
        t.line(String(format: "被拎起 %d 次 · 被甩飞 %d 次（最快 %.0f）· 摔晕 %d 次", s.pickedUpCount, s.thrownCount, s.maxThrowSpeed, s.dizzyCount))
        t.line(String(format: "走了 %.0f 点 · 睡了 %.1f 小时 · 坐鼻涕泡飘起来 %d 次", s.walkedPoints, s.sleptSeconds / 3600, s.bubbleFloats))
        t.line("聊天 \(s.chats) 句 · 吵架 \(s.quarrels) 次 · 打架 \(s.fights) 次（赢 \(s.fightsWon)）· 和好 \(s.reconciles) 次 · 一起睡 \(s.sleptTogether) 次")
        t.line("站在同伴头上 \(s.stoodOnHeadCount) 次 · 被背 \(s.carriedCount) 次 · 背别人 \(s.carriedOtherCount) 次")
        if !s.appsVisited.isEmpty {
            let top = s.appsVisited.sorted { $0.value > $1.value }.prefix(5).map { "\($0.key)（\($0.value)）" }
            t.line("最常待的窗口：" + top.joined(separator: "、"))
        }
        let favorite = s.gestureCounts.sorted { $0.value > $1.value }.prefix(3).map(\.key)
        if !favorite.isEmpty { t.line("最常做的动作：" + favorite.joined(separator: "、")) }

        t.heading("里程碑")
        if m.milestones.isEmpty { t.line("还没有。", secondary: true) }
        for ms in m.milestones.reversed() {
            t.line("\(df.string(from: ms.date))  \(ms.note)")
        }
        return t.out
    }

    /// 日记：用它自己的文字写的，下面是翻译
    static func diary(_ pet: Pet) -> NSAttributedString {
        var t = RichText()
        guard let m = pet.memory else { return t.out }
        t.title(L("\(m.identity.name) 的日记", "\(m.identity.name)'s Diary", "\(m.identity.name) の日記"))
        t.line(L("每天一篇，用它自己的文字写（Base64），下面是翻译。", "One entry a day, written in its own script (Base64). Translation below.", "1日1ページ、ふたり自身の文字（Base64）で書きます。下はほんやく。"), secondary: true)
        if m.diary.isEmpty { t.line(L("\n还没有写过日记。今天结束时会写第一篇。", "\nNo diary yet. The first entry gets written at the end of today.", "\nまだ日記はありません。今日の終わりに最初の1ページを書きます。")) }
        for d in m.diary.reversed() {
            t.heading(d.day)
            t.mono(d.text)
            t.line(d.translation)
        }
        return t.out
    }
}
