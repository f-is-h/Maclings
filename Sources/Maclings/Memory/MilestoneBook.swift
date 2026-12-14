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
        // 陪伴
        "day1": "陪伴满 1 天。",
        "day7": "陪伴满 1 周，{name}已经把这里当成家了。",
        "day30": "陪伴满 30 天，一个月了。",
        "day100": "陪伴满 100 天，{name}的小脾气你都摸透了吧。",
        "day365": "陪伴满 1 年。谢谢你一直开着我。",
    ]

    /// 陪伴满多少天触发哪个里程碑
    static let dayMarks: [(days: Double, key: String)] = [
        (1, "day1"), (7, "day7"), (30, "day30"), (100, "day100"), (365, "day365"),
    ]

    static func note(for key: String, name: String) -> String {
        (notes[key] ?? key).replacingOccurrences(of: "{name}", with: name)
    }
}
