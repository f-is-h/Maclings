import Foundation

/// 里程碑的文案。每个 key 只会触发一次；{name} 会换成宠物的名字。
enum MilestoneBook {
    static let notes: [String: String] = [
        "adopted": "和你相遇了。{name}的第一天，一切都是新的。",
        // 被照顾
        "firstPetted": "第一次被摸摸头，{name}眯起了眼睛。",
        "firstPoked": "第一次被戳了一下，{name}愣住了。",
        "firstFed": "第一次被喂东西吃，{name}吃得很认真。",
        "firstWatered": "第一次被喂水，咕嘟咕嘟。",
        "firstBathed": "第一次洗澡，{name}变成了香香的泡泡团。",
        "petted100": "被摸了 100 次，{name}已经知道你的手是什么感觉了。",
        "petted1000": "被摸了 1000 次，你的手大概已经长在{name}的头上了。",
        // 被欺负
        "firstPickedUp": "第一次被你拎起来，脚下什么都没有，好神奇。",
        "firstThrown": "第一次被甩飞，{name}在空中想了很多事。",
        "firstDizzy": "第一次被晃得头晕，转圈圈。",
        "firstWin": "第一次打架赢了，{name}偷偷得意。",
        // 自己的生活
        "firstBubbleRide": "第一次被鼻涕泡带着飘起来。",
        "firstBubblePop": "第一次把泡泡戳破了，啪。",
        "firstApp": "第一次站上了别的窗口，{name}发现桌面比想的大。",
        "firstCursorShake": "第一次看到你狂甩鼠标，是不是有什么着急的事。",
        "firstLateNight": "第一次陪你熬夜，{name}强撑着没睡。",
        // 和同伴
        "firstChat": "第一次和同伴说话，叽叽咕咕。",
        "firstQuarrel": "第一次和同伴吵架，谁也不让谁。",
        "firstFight": "第一次和同伴打架，毛都炸了。",
        "firstReconcile": "第一次和同伴和好，吵架的事不提了。",
        "firstSleepTogether": "第一次和同伴挨着睡觉。",
        "firstStoodOnHead": "第一次坐在同伴头上，视野真好。",
        "firstBeenStoodOn": "第一次被同伴坐在头上，{name}决定忍着。",
        "firstCarried": "第一次被同伴背着走。",
        "firstCarriedOther": "第一次背着同伴走，{name}觉得自己很可靠。",
        "firstImitated": "第一次模仿同伴，学得有模有样。",
        "firstHideAndSeek": "第一次和同伴玩捉迷藏。",
        "firstHomeDecor": "第一次给小组件上的家添了装饰。",
        // 1.0.0 新加
        "firstSleep": "第一次在你的屏幕上睡着，{name}睡得很香。",
        "firstGuitar": "第一次弹电吉他，整个桌面都跟着摇滚了。",
        "firstFallGear": "第一次从高处慢慢飘下来，{name}觉得自己会飞了。",
        "firstThrownIntoEdge": "第一次被甩到屏幕边上，咚的一声。",
        "fed100": "吃了你喂的 100 顿饭。",
        "reconciled10": "和同伴和好了 10 次，吵吵闹闹也是一家。",
        "walked1km": "在屏幕上走了 1 公里，{name}的小腿很结实。",
        "activeDays30": "和你一起过了 30 个日子（开着 App 的日子）。",
        // 陪伴
        "day1": "认识满 1 天。",
        "day7": "认识满 1 周，{name}已经把这里当成家了。",
        "day30": "认识满 30 天，一个月了。",
        "day100": "认识满 100 天，{name}的小脾气你都摸透了吧。",
        "day365": "认识满 1 年。谢谢你一直开着我。",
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
        (notes[key] ?? key).replacingOccurrences(of: "{name}", with: name)
    }
}
