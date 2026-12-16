import Foundation

/// 里程碑的文案。每个 key 只会触发一次；{name} 会换成宠物的名字。
enum MilestoneBook {
    typealias Note = (zh: String, en: String, ja: String)

    static let notes: [String: Note] = [
        "adopted": ("和你相遇了。{name}的第一天，一切都是新的。", "Met you. {name}'s very first day, and everything is new.", "ご主人と出会った。{name}の最初の日、なにもかもが新しい。"),
        // 被照顾
        "firstPetted": ("第一次被摸摸头，{name}眯起了眼睛。", "First head pat. {name} squinted happily.", "はじめてなでなでされて、{name}は目をほそめた。"),
        "firstPoked": ("第一次被戳了一下，{name}愣住了。", "First poke. {name} froze.", "はじめてつんっとされて、{name}はぽかん。"),
        "firstFed": ("第一次被喂东西吃，{name}吃得很认真。", "First time being fed. {name} ate very seriously.", "はじめてごはんをもらった。{name}はまじめな顔で食べた。"),
        "firstWatered": ("第一次被喂水，咕嘟咕嘟。", "First drink of water. Glug glug.", "はじめてお水をもらった。ごくごく。"),
        "firstBathed": ("第一次洗澡，{name}变成了香香的泡泡团。", "First bath. {name} became a fluffy, sweet-smelling bubble ball.", "はじめてのお風呂。{name}はいいにおいのあわあわのかたまりに。"),
        "petted100": ("被摸了 100 次，{name}已经知道你的手是什么感觉了。", "Petted 100 times. {name} knows exactly how your hand feels now.", "100回なでてもらった。{name}はもうご主人の手の感触をおぼえた。"),
        "petted1000": ("被摸了 1000 次，你的手大概已经长在{name}的头上了。", "Petted 1000 times. Your hand has probably grown onto {name}'s head.", "1000回なでてもらった。ご主人の手は{name}の頭にはえてるかも。"),
        // 被欺负
        "firstPickedUp": ("第一次被你拎起来，脚下什么都没有，好神奇。", "First time you picked me up. Nothing under my feet. So weird.", "はじめてつまみ上げられた。足の下になんにもない、ふしぎ。"),
        "firstThrown": ("第一次被甩飞，{name}在空中想了很多事。", "First time being flung. {name} thought about a lot of things in the air.", "はじめてぶん投げられた。{name}は空中でいろんなことを考えた。"),
        "firstDizzy": ("第一次被晃得头晕，转圈圈。", "First time getting dizzy from the shaking. Round and round.", "はじめてゆらされて目がまわった。ぐるぐる。"),
        "firstWin": ("第一次打架赢了，{name}偷偷得意。", "Won a fight for the first time. {name} is secretly proud.", "はじめてケンカに勝った。{name}はこっそりドヤ顔。"),
        // 自己的生活
        "firstBubbleRide": ("第一次被鼻涕泡带着飘起来。", "First time floating away on a snot bubble.", "はじめて鼻ちょうちんでふわっとういた。"),
        "firstBubblePop": ("第一次把泡泡戳破了，啪。", "Popped a bubble for the first time. Pop.", "はじめてあわをわった。ぱちん。"),
        "firstApp": ("第一次站上了别的窗口，{name}发现桌面比想的大。", "First time standing on another window. {name} found the desktop is bigger than expected.", "はじめてほかのウィンドウに乗った。{name}はデスクトップが思ったより広いと知った。"),
        "firstCursorShake": ("第一次看到你狂甩鼠标，是不是有什么着急的事。", "First time seeing you shake the mouse like crazy. Is something urgent?", "はじめてご主人がマウスをぶんぶんふるのを見た。なにか急ぎ？"),
        "firstLateNight": ("第一次陪你熬夜，{name}强撑着没睡。", "First late night with you. {name} fought hard to stay awake.", "はじめてご主人と夜ふかし。{name}は必死でねむいのをがまん。"),
        // 和同伴
        "firstChat": ("第一次和同伴说话，叽叽咕咕。", "First chat with my buddy. Chitter chatter.", "はじめてなかまとおしゃべり。ぺちゃくちゃ。"),
        "firstQuarrel": ("第一次和同伴吵架，谁也不让谁。", "First quarrel with my buddy. Neither of us backed down.", "はじめてなかまとケンカ。どっちもゆずらない。"),
        "firstFight": ("第一次和同伴打架，毛都炸了。", "First fight with my buddy. Fur all puffed up.", "はじめてなかまとつかみあい。毛がぶわっとさかだった。"),
        "firstReconcile": ("第一次和同伴和好，吵架的事不提了。", "Made up with my buddy for the first time. We don't talk about the fight.", "はじめてなかまと仲なおり。ケンカのことはもう言わない。"),
        "firstSleepTogether": ("第一次和同伴挨着睡觉。", "First time sleeping next to my buddy.", "はじめてなかまとくっついてねた。"),
        "firstStoodOnHead": ("第一次坐在同伴头上，视野真好。", "First time sitting on my buddy's head. Great view.", "はじめてなかまの頭にのった。見晴らしさいこう。"),
        "firstBeenStoodOn": ("第一次被同伴坐在头上，{name}决定忍着。", "First time having my buddy sit on my head. {name} decided to put up with it.", "はじめてなかまに頭にのられた。{name}はがまんすることにした。"),
        "firstCarried": ("第一次被同伴背着走。", "First time being carried by my buddy.", "はじめてなかまにおんぶされた。"),
        "firstCarriedOther": ("第一次背着同伴走，{name}觉得自己很可靠。", "First time carrying my buddy. {name} feels very reliable.", "はじめてなかまをおんぶした。{name}はじぶんがたよれると思った。"),
        "firstImitated": ("第一次模仿同伴，学得有模有样。", "First time copying my buddy. Pretty convincing.", "はじめてなかまのまねをした。けっこう上手。"),
        "firstHideAndSeek": ("第一次和同伴玩捉迷藏。", "First game of hide and seek with my buddy.", "はじめてなかまとかくれんぼ。"),
        "firstHomeDecor": ("第一次给小组件上的家添了装饰。", "First decoration for the home on the widget.", "はじめてウィジェットのおうちにかざりをつけた。"),
        // 1.0.0 新加
        "firstSleep": ("第一次在你的屏幕上睡着，{name}睡得很香。", "First time falling asleep on your screen. {name} slept so well.", "はじめてご主人の画面でねむった。{name}はぐっすり。"),
        "firstGuitar": ("第一次弹电吉他，整个桌面都跟着摇滚了。", "First electric guitar solo. The whole desktop rocked along.", "はじめてエレキギターをひいた。デスクトップじゅうがロックに。"),
        "firstFallGear": ("第一次从高处慢慢飘下来，{name}觉得自己会飞了。", "First slow float down from up high. {name} thinks it can fly now.", "はじめて高いところからふわふわ降りてきた。{name}は空をとべる気がした。"),
        "firstThrownIntoEdge": ("第一次被甩到屏幕边上，咚的一声。", "First time being flung into the screen edge. Thunk.", "はじめて画面のはしまでとばされた。どん。"),
        "fed100": ("吃了你喂的 100 顿饭。", "Ate 100 meals you fed me.", "ご主人のごはんを100回食べた。"),
        "reconciled10": ("和同伴和好了 10 次，吵吵闹闹也是一家。", "Made up with my buddy 10 times. Bickering is part of being family.", "なかまと10回仲なおり。ケンカするほど仲がいい。"),
        "walked1km": ("在屏幕上走了 1 公里，{name}的小腿很结实。", "Walked 1 kilometer on your screen. {name} has strong little legs.", "画面の上を1キロ歩いた。{name}の足はじょうぶ。"),
        "activeDays30": ("和你一起过了 30 个日子（开着 App 的日子）。", "Spent 30 days with you (days the app was open).", "ご主人と30日いっしょにすごした（アプリを開いていた日）。"),
        // 陪伴
        "day1": ("认识满 1 天。", "One whole day together.", "出会って1日。"),
        "day7": ("认识满 1 周，{name}已经把这里当成家了。", "One week together. {name} already thinks of this place as home.", "出会って1週間。{name}はもうここをおうちだと思ってる。"),
        "day30": ("认识满 30 天，一个月了。", "30 days together. A whole month.", "出会って30日、ひと月たった。"),
        "day100": ("认识满 100 天，{name}的小脾气你都摸透了吧。", "100 days together. You must know all of {name}'s little moods by now.", "出会って100日。{name}のきげんのクセ、もうぜんぶわかったよね。"),
        "day365": ("认识满 1 年。谢谢你一直开着我。", "One whole year together. Thanks for always keeping me open.", "出会って1年。ずっと開いててくれてありがとう。"),
    ]

    /// 一个按累计数判断的里程碑。条件只看统计（物种无关），所以旧档案升级时能按已有数据补发
    struct Entry {
        let key: String
        let reached: (PetStats) -> Bool
    }

    /// 屏幕上的"点"换算成米：按 1 点 = 1/72 英寸算（真实屏幕上一点比这略小，只是个好懂的说法）
    static let pointsPerMeter = 72 / 0.0254

    /// 按累计数判断的里程碑，按在档案里展示的顺序排。加新的只改这里和 notes；不要改名、删除已有的 key（档案里存的是 key）
    static let entries: [Entry] = [
        Entry(key: "firstPetted") { $0.pettedCount > 0 },
        Entry(key: "firstPoked") { $0.pokedCount > 0 },
        Entry(key: "firstFed") { $0.fedCount > 0 },
        Entry(key: "firstWatered") { $0.wateredCount > 0 },
        Entry(key: "firstBathed") { $0.bathedCount > 0 },
        Entry(key: "firstSleep") { $0.sleepCount > 0 || $0.sleptSeconds > 0 },
        Entry(key: "firstPickedUp") { $0.pickedUpCount > 0 },
        Entry(key: "firstThrown") { $0.thrownCount > 0 },
        Entry(key: "firstThrownIntoEdge") { $0.thrownIntoEdgeCount > 0 },
        Entry(key: "firstDizzy") { $0.dizzyCount > 0 },
        Entry(key: "firstFallGear") { !$0.fallGearCounts.isEmpty },
        Entry(key: "firstApp") { !$0.appsVisited.isEmpty },
        Entry(key: "firstBubbleRide") { $0.bubbleFloats > 0 },
        Entry(key: "firstBubblePop") { $0.bubblePops > 0 },
        Entry(key: "firstCursorShake") { $0.cursorShakesSeen > 0 },
        Entry(key: "firstLateNight") { $0.lateNightSeconds >= 60 },
        // 传说档动作：旧档案里没有计数，但冷却时间表记过上次弹的时间
        Entry(key: "firstGuitar") { ($0.gestureCounts["guitar"] ?? 0) > 0 || $0.gestureLastAt["guitar"] != nil },
        Entry(key: "firstHomeDecor") { $0.homeDecorations > 0 },
        Entry(key: "firstChat") { $0.chats > 0 },
        Entry(key: "firstQuarrel") { $0.quarrels > 0 },
        Entry(key: "firstFight") { $0.fights > 0 },
        Entry(key: "firstWin") { $0.fightsWon > 0 },
        Entry(key: "firstReconcile") { $0.reconciles > 0 },
        Entry(key: "firstSleepTogether") { $0.sleptTogether > 0 },
        Entry(key: "firstStoodOnHead") { $0.stoodOnHeadCount > 0 },
        Entry(key: "firstBeenStoodOn") { $0.beenStoodOnCount > 0 },
        Entry(key: "firstCarried") { $0.carriedCount > 0 },
        Entry(key: "firstCarriedOther") { $0.carriedOtherCount > 0 },
        Entry(key: "firstImitated") { $0.imitateCount > 0 },
        Entry(key: "firstHideAndSeek") { $0.hideAndSeekGames > 0 },
        Entry(key: "petted100") { $0.pettedCount >= 100 },
        Entry(key: "petted1000") { $0.pettedCount >= 1000 },
        Entry(key: "fed100") { $0.fedCount >= 100 },
        Entry(key: "reconciled10") { $0.reconciles >= 10 },
        Entry(key: "walked1km") { $0.walkedPoints >= 1000 * MilestoneBook.pointsPerMeter },
        Entry(key: "activeDays30") { $0.activeDays >= 30 },
    ]

    /// 档案里展示的全部里程碑（有序）：相遇、认识天数、按累计数的
    static var allKeys: [String] { ["adopted"] + dayMarks.map(\.key) + entries.map(\.key) }

    /// 认识满多少天触发哪个里程碑（日期按领养时间精确算）
    static let dayMarks: [(days: Double, key: String)] = [
        (1, "day1"), (7, "day7"), (30, "day30"), (100, "day100"), (365, "day365"),
    ]

    static func note(for key: String, name: String) -> String {
        let text: String
        if let n = notes[key] {
            text = L(n.zh, n.en, n.ja)
        } else {
            text = key
        }
        return text.replacingOccurrences(of: "{name}", with: name)
    }
}
