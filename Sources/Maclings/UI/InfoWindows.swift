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

    /// 成长档案：身份、年龄、陪伴、性格变化、统计、里程碑
    static func profile(_ pet: Pet) -> NSAttributedString {
        guard let m = pet.memory else { return NSAttributedString() }
        return profile(memory: m, species: pet.species)
    }

    /// 只读记忆和物种（自检也用它生成文字和样张）
    static func profile(memory m: PetMemory, species: PetSpecies) -> NSAttributedString {
        var t = RichText()
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        switch Lang.current {
        case .zh: df.locale = Locale(identifier: "zh_CN")
        case .en: df.locale = Locale(identifier: "en_US")
        case .ja: df.locale = Locale(identifier: "ja_JP")
        }
        let name = m.identity.name
        t.title(L("\(name) 的成长档案", "\(name)'s Growth Profile", "\(name) の成長きろく"))
        t.line("\(species.displayName) · " + L("第一次见面 \(df.string(from: m.firstMetAt))", "first met \(df.string(from: m.firstMetAt))", "出会った日 \(df.string(from: m.firstMetAt))"), secondary: true)

        // 年龄：从第一次见面算起，只是纪念，没有等级
        let s = m.stats
        t.heading(L("年龄", "Age", "とし"))
        t.line(ageLine(m.ageDays))
        let estimated = s.trackedSince["activeDays"] != nil
        t.line(L("一起开着 App 的日子：\(s.activeDays) 天", "Days with the app open together: \(s.activeDays)", "アプリを開いていっしょにすごした日：\(s.activeDays) 日")
               + (estimated ? L("（升级到 1.0.0 之前的按日记估算，可能偏少）", " (days before 1.0.0 are estimated from the diary, so it may be a bit low)", "（1.0.0 より前の分は日記から見つもったので、少なめかも）") : ""), secondary: true)

        t.heading(L("现在", "Right now", "いまの様子"))
        t.bar(L("饱  ", "Full", "おなか"), m.care.fullness)
        t.bar(L("不渴", "Hydrated", "お水"), m.care.hydration)
        t.bar(L("干净", "Clean", "きれい"), m.care.cleanliness)
        t.bar(L("心情", "Mood", "きぶん"), (m.mood + 1) / 2, left: L("低", "low", "低"), right: L("高", "high", "高"))

        t.heading(L("性格（和刚领养时比）", "Personality (vs. when you first met)", "せいかく（出会ったころとくらべて）"))
        let base = species.personality
        let now = m.personality(from: base)
        func delta(_ a: Double, _ b: Double) -> String {
            let d = b - a
            if abs(d) < 0.005 { return L("没变", "same", "そのまま") }
            return String(format: "%@%.2f", d > 0 ? "+" : "", d)
        }
        t.line(L("好奇 \(delta(base.curiosity, now.curiosity))　爱玩 \(delta(base.playfulness, now.playfulness))　社交 \(delta(base.sociability, now.sociability))",
                 "Curious \(delta(base.curiosity, now.curiosity))　Playful \(delta(base.playfulness, now.playfulness))　Social \(delta(base.sociability, now.sociability))",
                 "好奇心 \(delta(base.curiosity, now.curiosity))　あそび好き \(delta(base.playfulness, now.playfulness))　社交的 \(delta(base.sociability, now.sociability))"))
        t.line(L("冒险 \(delta(base.adventurousness, now.adventurousness))　容易困 \(delta(base.sleepiness, now.sleepiness))",
                 "Adventurous \(delta(base.adventurousness, now.adventurousness))　Sleepy \(delta(base.sleepiness, now.sleepiness))",
                 "ぼうけん \(delta(base.adventurousness, now.adventurousness))　ねむがり \(delta(base.sleepiness, now.sleepiness))"))
        let tr = m.traits
        t.bar(L("黏人  ", "Clingy", "あまえんぼ"), tr.affection)
        t.bar(L("胆量  ", "Courage", "どきょう"), (tr.boldness + 1) / 2, left: L("警惕", "wary", "びびり"), right: L("胆大", "bold", "大胆"))
        t.bar(L("夜猫子", "Night owl", "夜型"), tr.nightOwl)
        t.bar(L("脾气  ", "Temper", "きしょう"), tr.temper, left: L("温和", "mild", "おだやか"), right: L("火爆", "fiery", "短気"))
        t.bar(L("信任你", "Trusts you", "ご主人への信頼"), (tr.ownerTrust + 1) / 2, left: L("躲着", "avoids", "にげる"), right: L("黏着", "sticks close", "べったり"))

        t.heading(L("统计", "Stats", "とうけい"))
        t.line(L(String(format: "一起待了 %.1f 小时（你在电脑前时醒着 %.1f 小时）", s.companionSeconds / 3600, s.awakeWithOwnerSeconds / 3600),
                 String(format: "%.1f hours together (%.1f of them awake while you were at the computer)", s.companionSeconds / 3600, s.awakeWithOwnerSeconds / 3600),
                 String(format: "いっしょにいた時間 %.1f 時間（ご主人がパソコンの前にいるときに起きていたのは %.1f 時間）", s.companionSeconds / 3600, s.awakeWithOwnerSeconds / 3600)))
        t.line(L("被摸 \(s.pettedCount) 次 · 被戳 \(s.pokedCount) 次 · 被喂 \(s.fedCount) 次 · 喝水 \(s.wateredCount) 次 · 洗澡 \(s.bathedCount) 次",
                 "Petted \(s.pettedCount) · Poked \(s.pokedCount) · Fed \(s.fedCount) · Drinks \(s.wateredCount) · Baths \(s.bathedCount)",
                 "なでられ \(s.pettedCount) 回 · つつかれ \(s.pokedCount) 回 · ごはん \(s.fedCount) 回 · お水 \(s.wateredCount) 回 · お風呂 \(s.bathedCount) 回"))
        t.line(L(String(format: "被拎起 %d 次 · 被甩飞 %d 次（最快 %.0f，撞上屏幕边 %d 次）· 摔晕 %d 次",
                         s.pickedUpCount, s.thrownCount, s.maxThrowSpeed, s.thrownIntoEdgeCount, s.dizzyCount),
                 String(format: "Picked up %d · Flung %d (top speed %.0f, hit the screen edge %d) · Dizzy %d",
                        s.pickedUpCount, s.thrownCount, s.maxThrowSpeed, s.thrownIntoEdgeCount, s.dizzyCount),
                 String(format: "つまみ上げ %d 回 · ぶん投げ %d 回（最高速 %.0f、画面のはしにゴン %d 回）· 目をまわした %d 回",
                        s.pickedUpCount, s.thrownCount, s.maxThrowSpeed, s.thrownIntoEdgeCount, s.dizzyCount)))
        let fallGears = s.fallGearCounts.values.reduce(0, +)
        let meters = s.walkedPoints / MilestoneBook.pointsPerMeter
        t.line(L(String(format: "走了约 %.0f 米 · 睡着 %d 次、一共 %.1f 小时 · 从高处飘下来 %d 次 · 坐鼻涕泡飘起来 %d 次",
                         meters, s.sleepCount, s.sleptSeconds / 3600, fallGears, s.bubbleFloats),
                 String(format: "Walked about %.0f m · Slept %d times, %.1f hours in all · Floated down %d · Bubble rides %d",
                        meters, s.sleepCount, s.sleptSeconds / 3600, fallGears, s.bubbleFloats),
                 String(format: "歩いたきょり 約 %.0f m · ねむった %d 回、合計 %.1f 時間 · ふわふわ降りた %d 回 · 鼻ちょうちんでういた %d 回",
                        meters, s.sleepCount, s.sleptSeconds / 3600, fallGears, s.bubbleFloats)))
        t.line(L("聊天 \(s.chats) 句 · 吵架 \(s.quarrels) 次 · 打架 \(s.fights) 次（赢 \(s.fightsWon)）· 和好 \(s.reconciles) 次 · 一起睡 \(s.sleptTogether) 次",
                 "Chats \(s.chats) · Quarrels \(s.quarrels) · Fights \(s.fights) (won \(s.fightsWon)) · Made up \(s.reconciles) · Slept together \(s.sleptTogether)",
                 "おしゃべり \(s.chats) 言 · 口ゲンカ \(s.quarrels) 回 · つかみあい \(s.fights) 回（勝ち \(s.fightsWon)）· 仲なおり \(s.reconciles) 回 · いっしょにねた \(s.sleptTogether) 回"))
        t.line(L("站在同伴头上 \(s.stoodOnHeadCount) 次 · 被背 \(s.carriedCount) 次 · 背别人 \(s.carriedOtherCount) 次",
                 "Stood on buddy's head \(s.stoodOnHeadCount) · Carried \(s.carriedCount) · Carried buddy \(s.carriedOtherCount)",
                 "なかまの頭にのった \(s.stoodOnHeadCount) 回 · おんぶされた \(s.carriedCount) 回 · おんぶした \(s.carriedOtherCount) 回"))
        if !s.appsVisited.isEmpty {
            let top = s.appsVisited.sorted { $0.value > $1.value }.prefix(5).map { L("\($0.key)（\($0.value)）", "\($0.key) (\($0.value))", "\($0.key)（\($0.value)）") }
            t.line(L("最常待的窗口：", "Favorite windows: ", "よくいるウィンドウ：") + top.joined(separator: L("、", ", ", "、")))
        }
        let favorite = s.gestureCounts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3)
            .map { L("\(GestureCatalog.info(named: $0.key).name)（\($0.value)）", "\(GestureCatalog.info(named: $0.key).name) (\($0.value))", "\(GestureCatalog.info(named: $0.key).name)（\($0.value)）") }
        if !favorite.isEmpty { t.line(L("最常做的动作：", "Favorite moves: ", "よくやるうごき：") + favorite.joined(separator: L("、", ", ", "、"))) }
        if let since = s.trackedSince["gestureCounts"] {
            t.line(L("睡觉次数、动作次数、撞屏幕边、飘下来这几项从 \(df.string(from: since)) 起才开始记。",
                     "Sleep counts, move counts, screen-edge hits and float-downs have only been tracked since \(df.string(from: since)).",
                     "ねむった回数・うごきの回数・画面のはしにゴン・ふわふわ降りた回数は、\(df.string(from: since)) から数えはじめました。"), secondary: true)
        }

        // 里程碑：只是纪念。没发生的显示成问号，不写条件，也不催
        let reached = Set(m.milestones.map(\.key))
        let unknown = MilestoneBook.allKeys.filter { !reached.contains($0) }.count
        // 只写已有几个，不写总数：不像一张要完成的清单
        t.heading(L("里程碑（已有 \(m.milestones.count) 个）", "Milestones (\(m.milestones.count) so far)", "おもいで（いま \(m.milestones.count) 個）"))
        if m.milestones.isEmpty { t.line(L("还没有。", "None yet.", "まだありません。"), secondary: true) }
        for ms in m.milestones.sorted(by: { $0.date > $1.date }) {
            let when = ms.backfilled == true ? beforeDate(df.string(from: ms.date)) : df.string(from: ms.date)
            let note = MilestoneBook.notes[ms.key] != nil ? MilestoneBook.note(for: ms.key, name: m.identity.name) : ms.note
            t.line("\(when)  \(note)")
        }
        if unknown > 0 {
            t.line("")
            t.line(String(repeating: "？ ", count: unknown).trimmingCharacters(in: .whitespaces), secondary: true)
            t.line(L("还有 \(unknown) 件事没发生过，慢慢来。", "\(unknown) more things haven't happened yet. Take your time.", "まだ起きていないことが \(unknown) 個あるよ。ゆっくりね。"), secondary: true)
        }
        if m.milestones.contains(where: { $0.backfilled == true }) {
            t.line(L("写着\u{201C}早于\u{201D}的是升级时按以前的记录补上的，不知道具体是哪天。",
                     "Entries marked \u{201C}before\u{201D} were filled in from older records during the upgrade, so the exact day is unknown.",
                     "「より前」とついているものは、アップデートのときに前の記録から足したので、正確な日はわかりません。"), secondary: true)
        }
        return t.out
    }

    /// 补发的里程碑不知道具体哪天："早于 日期"
    static func beforeDate(_ date: String) -> String {
        L("早于 \(date)", "before \(date)", "\(date) より前")
    }

    /// "认识 N 天"
    static func ageLine(_ days: Int) -> String {
        if days <= 0 { return L("今天刚认识。", "Just met today.", "今日出会ったばかり。") }
        if days >= 365 {
            let y = days / 365, d = days % 365
            return L("认识 \(days) 天了" + (d == 0 ? "（整整 \(y) 年）。" : "（\(y) 年零 \(d) 天）。"),
                     "Together for \(days) days" + (d == 0 ? " (exactly \(y) year\(y == 1 ? "" : "s"))." : " (\(y) year\(y == 1 ? "" : "s") and \(d) day\(d == 1 ? "" : "s"))."),
                     "出会って \(days) 日" + (d == 0 ? "（ちょうど \(y) 年）。" : "（\(y) 年と \(d) 日）。"))
        }
        return L("认识 \(days) 天了。", "Together for \(days) day\(days == 1 ? "" : "s").", "出会って \(days) 日。")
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
