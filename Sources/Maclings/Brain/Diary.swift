import Foundation

/// 写日记：把一天里的经历挑几件写下来。正文用它自己的语言（Base64），附翻译。
enum DiaryWriter {
    static func dayKey(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// today：今天到现在的统计；base：今天开始时的统计；milestones：这一天真正达成的里程碑（不含升级补发的）
    static func compose(name: String, day: String, today s: PetStats, base b: PetStats, care: CareState,
                        milestones: [Milestone] = []) -> DiaryEntry {
        var lines: [(Utterance, String)] = []
        let petted = s.pettedCount - b.pettedCount
        let fed = s.fedCount - b.fedCount
        let fights = s.fights - b.fights
        let won = s.fightsWon - b.fightsWon
        let reconciles = s.reconciles - b.reconciles
        let chats = s.chats - b.chats
        let floats = s.bubbleFloats - b.bubbleFloats
        let thrown = s.thrownCount - b.thrownCount
        let slept = (s.sleptSeconds - b.sleptSeconds) / 3600
        let together = s.sleptTogether - b.sleptTogether
        let walked = s.walkedPoints - b.walkedPoints
        let decorated = s.homeDecorations - b.homeDecorations

        if petted > 0 {
            lines.append((Utterance(act: .compliment, topic: .owner, mood: 2, intensity: 1),
                          petted >= 10
                            ? L("主人今天摸了我 \(petted) 次，我要化掉了。", "My human petted me \(petted) times today. I'm melting.", "ご主人に今日 \(petted) 回もなでてもらった。とろけちゃう。")
                            : L("主人摸了我 \(petted) 次，好舒服。", "My human petted me \(petted) times. So cozy.", "ご主人に \(petted) 回なでてもらった。きもちいい。")))
        }
        if fed > 0 {
            lines.append((Utterance(act: .cheer, topic: .food, mood: 2, intensity: 1), L("吃了 \(fed) 顿好吃的。", "Had \(fed) yummy meals.", "おいしいごはんを \(fed) 回食べた。")))
        } else if care.fullness < 0.3 {
            lines.append((Utterance(act: .complain, topic: .food, mood: -2, intensity: 2), L("今天都没人喂我，好饿……", "Nobody fed me today. So hungry...", "今日はだれもごはんくれなかった。おなかすいた……")))
        }
        if fights > 0 {
            if won > 0 && won == fights {
                lines.append((Utterance(act: .boast, topic: .fight, mood: 2, intensity: 2), L("打了 \(fights) 架，全赢了！哼哼。", "Fought \(fights) times and won every one! Hehe.", "\(fights) 回ケンカして、ぜんぶ勝った！えへん。")))
            } else if won == 0 {
                lines.append((Utterance(act: .complain, topic: .fight, mood: -2, intensity: 1), L("打了 \(fights) 架，一次都没赢。明天再说。", "Fought \(fights) times, never won. Tomorrow, then.", "\(fights) 回ケンカして、1回も勝てなかった。あしたリベンジ。")))
            } else {
                lines.append((Utterance(act: .boast, topic: .fight, mood: 0, intensity: 1), L("打了 \(fights) 架，赢了 \(won) 次。", "Fought \(fights) times, won \(won).", "\(fights) 回ケンカして、\(won) 回勝った。")))
            }
        }
        if reconciles > 0 {
            lines.append((Utterance(act: .forgive, topic: .none, mood: 1, intensity: 0), L("不过最后还是和好了。", "But we made up in the end.", "でも最後は仲直りした。")))
        }
        if together > 0 {
            lines.append((Utterance(act: .goodnight, topic: .sleep, mood: 2, intensity: 0), L("挨着同伴睡了一觉，它打呼好吵。", "Napped next to my buddy. The snoring was so loud.", "なかまとくっついてお昼寝。いびきがうるさかった。")))
        }
        if floats > 0 {
            lines.append((Utterance(act: .boast, topic: .bubble, mood: 3, intensity: 2), L("睡着的时候被鼻涕泡带着飞起来了！", "Floated away on a snot bubble while I slept!", "寝てるあいだに鼻ちょうちんで空にういちゃった！")))
        }
        if thrown >= 3 {
            lines.append((Utterance(act: .complain, topic: .owner, mood: -1, intensity: 1), L("被主人扔来扔去 \(thrown) 次，头还晕。", "Got tossed around \(thrown) times. Still dizzy.", "ご主人に \(thrown) 回ぽいぽいされて、まだ目がまわる。")))
        }
        if chats >= 10 {
            lines.append((Utterance(act: .laugh, topic: .play, mood: 2, intensity: 1), L("和同伴聊了 \(chats) 句，话真多。", "Chatted \(chats) lines with my buddy. We talk a lot.", "なかまと \(chats) 言もおしゃべり。よくしゃべるなあ。")))
        }
        if slept > 1 {
            lines.append((Utterance(act: .sleepTalk, topic: .sleep, mood: 1, intensity: 0), L(String(format: "睡了 %.1f 个小时。", slept), String(format: "Slept %.1f hours.", slept), String(format: "%.1f 時間ねた。", slept))))
        }
        if decorated > 0, let d = HomeDecor(rawValue: s.lastHomeDecor) {
            lines.append((Utterance(act: .boast, topic: .none, mood: 2, intensity: 1), L("给小组件上的家挂了\(d.title)，好看！", "Hung a \(d.title.lowercased()) on my widget home. Pretty!", "ウィジェットのおうちに\(d.title)をかけた。かわいい！")))
        }
        if lines.isEmpty {
            lines.append((Utterance(act: .answerMood, topic: .none, mood: 0, intensity: 0),
                          walked > 2000
                            ? L("今天走了好多路。", "Walked so much today.", "今日はいっぱい歩いた。")
                            : L("平平静静的一天。", "A quiet, calm day.", "のんびり静かな一日。")))
        }
        // 里程碑放在最前面，不会被下面的"最多 4 句"截掉；只写一句，不催什么
        if let first = milestones.first {
            let note = MilestoneBook.note(for: first.key, name: name)
            let more = milestones.count > 1
                ? L("今天一共有 \(milestones.count) 件值得记住的事。", " Today had \(milestones.count) memorable things in all.", "今日はおぼえておきたいことが全部で \(milestones.count) 個あった。")
                : ""
            lines.insert((Utterance(act: .boast, topic: .none, mood: 2, intensity: 1), L("记一下：", "Note to self: ", "メモ：") + note + more), at: 0)
        }
        let picked = Array(lines.prefix(4))
        let bytes = picked.flatMap { Language.encode($0.0) }
        return DiaryEntry(day: day, text: Language.write(bytes, in: .base64),
                          translation: picked.map(\.1).joined(separator: ""))
    }
}
