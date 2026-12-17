import AppKit

/// 第一次启动时的欢迎窗（1.0.0）：怎么玩、不需要权限、数据在哪。只出现一次。
/// 从旧版本升级上来的（已经有宠物了）不弹，直接记成看过。
enum Welcome {
    static let shownKey = "welcome.shown"
    private static var window: InfoWindow?

    static func showIfNeeded(firstRun: Bool) {
        let d = UserDefaults.standard
        guard !d.bool(forKey: shownKey) else { return }
        d.set(true, forKey: shownKey)
        guard firstRun else { return }
        // 等两只从屏幕顶上掉下来、落了地再弹
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { show() }
    }

    static func show() {
        let w = window ?? InfoWindow(title: L("欢迎来到 Maclings", "Welcome to Maclings", "Maclings へようこそ"), size: CGSize(width: 440, height: 500))
        w.onClose = { window = nil }
        window = w
        w.show(text())
    }

    static func text() -> NSAttributedString {
        var t = RichText()
        t.title(L("两只小家伙搬进来了！", "Two little roommates just moved in!", "小さな同居人がやってきました！"))
        t.line(L("Clawd 和 Codex 会在你的窗口上走来走去、爬墙、聊天、睡觉，偶尔干点坏事。它们没什么用，只负责可爱。",
                 "Clawd and Codex will wander along your windows, climb, chat, nap, and get into a little trouble now and then. They're not useful. They're just cute.",
                 "Clawd と Codex がウインドウの上を歩いたり、よじ登ったり、おしゃべりしたり、お昼寝したり、たまにいたずらしたりします。役には立ちません。かわいいだけです。"),
               secondary: true)

        t.heading(L("怎么和它们玩", "How to play", "遊びかた"))
        t.line(L("• 点一下：戳戳它", "• Click: give it a poke", "• クリック：つつく"))
        t.line(L("• 拖着走：拎起来，甩出去它会飞", "• Drag: pick it up. Fling it and it flies", "• ドラッグ：つまみ上げる。投げると飛んでいきます"))
        t.line(L("• 鼠标在它身上慢慢来回蹭：摸摸它", "• Rub the pointer slowly back and forth over it: pets", "• ポインタで体をゆっくりなでる：なでなで"))
        t.line(L("• 右键点它：喂零食、喂水、洗澡、看档案和日记", "• Right-click it: snacks, water, baths, its profile and diary",
                 "• 右クリック：おやつ、お水、お風呂、成長の記録と日記"))
        t.line(L("• 菜单栏里的小图标：照顾大家、翻译它们的对话、调活泼等级", "• The little icon in the menu bar: care for everyone, translate their chatter, set the mischief level",
                 "• メニューバーの小さなアイコン：みんなのお世話、おしゃべりの翻訳、やんちゃ度の設定"))

        t.heading(L("不需要任何权限", "No permissions needed", "権限はいりません"))
        t.line(L("默认什么权限都不要。“更多设置 → 系统权限”里有几个可选的，给了会多一些花样，比如打字时凑过来看。",
                 "Out of the box they need nothing. A few optional permissions under More settings → Permissions unlock extra tricks, like coming over to watch you type.",
                 "最初は何の権限もいりません。「その他の設定 → システムの権限」で任意の権限を許可すると、タイプ中に見に来るなど芸が増えます。"))

        t.heading(L("它们会记住你", "They remember you", "あなたのことを覚えています"))
        t.line(L("成长记录、日记和性格变化都存在这台 Mac 上，不上传：", "Their growth, diaries and personalities stay on this Mac and are never uploaded:",
                 "成長の記録・日記・性格の変化はこの Mac にだけ保存され、アップロードされません："))
        t.mono((MemoryStore.defaultRoot().path as NSString).abbreviatingWithTildeInPath)
        t.line(L("想重新开始或卸载时，退出 Maclings，把这个文件夹和 App 一起删掉就行。",
                 "To start over or uninstall, quit Maclings and delete this folder along with the app.",
                 "やり直したいときやアンインストールするときは、Maclings を終了して、このフォルダと App を削除してください。"),
               secondary: true)
        return t.out
    }
}
