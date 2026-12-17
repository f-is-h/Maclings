import Foundation

// 翻译器的词库：把 Utterance 翻成口语化、有性格的话。中文在这个文件，英文 PhrasebookEN.swift、日文 PhrasebookJA.swift（1.0.0）。
// 选句规则：先按 act → topic → 情绪档位找到一组说法，再用变体字节挑一句；
// 语气标签（小声、气鼓鼓……）按 mood、intensity 和变体字节挑。所以同一句话的翻译是确定的。
// "{L}" 会换成听者的名字。不要在这里写死任何物种的名字。

enum Phrasebook {
    static func translate(_ u: Utterance, speaker: String, listener: String) -> String {
        let lines = candidates(u)
        let v = Int(u.variant)
        var text = lines[v % lines.count].replacingOccurrences(of: "{L}", with: listener)
        text = adjustPunctuation(text, act: u.act, mood: u.mood, intensity: u.intensity)
        let tones = toneTags(u)
        let tone = tones.isEmpty ? "" : tones[(v / 7) % tones.count]
        switch Lang.current {
        case .zh: return tone.isEmpty ? "\(speaker)：\(text)" : "\(speaker)（\(tone)）：\(text)"
        case .en: return PhrasebookEN.format(speaker: speaker, tone: tone, text: text)
        case .ja: return PhrasebookJA.format(speaker: speaker, tone: tone, text: text)
        }
    }

    /// 这句话（含变体）选中的那条原始说法，不带名字和语气
    static func line(_ u: Utterance) -> String {
        let lines = candidates(u)
        return lines[Int(u.variant) % lines.count]
    }

    /// 某句话所有可能的说法（按当前界面语言；自检用来统计多样性）
    static func candidates(_ u: Utterance) -> [String] {
        switch Lang.current {
        case .zh: return candidatesZH(u)
        case .en: return PhrasebookEN.candidates(u)
        case .ja: return PhrasebookJA.candidates(u)
        }
    }

    /// 语气标签（按当前界面语言），空数组表示不加
    static func toneTags(_ u: Utterance) -> [String] {
        switch Lang.current {
        case .zh: return toneTagsZH(u)
        case .en: return PhrasebookEN.toneTags(u)
        case .ja: return PhrasebookJA.toneTags(u)
        }
    }

    private static func adjustPunctuation(_ s: String, act: SpeechAct, mood: Int, intensity: Int) -> String {
        switch Lang.current {
        case .zh: return adjustPunctuationZH(s, act: act, mood: mood, intensity: intensity)
        case .en: return PhrasebookEN.adjustPunctuation(s, act: act, mood: mood, intensity: intensity)
        case .ja: return PhrasebookJA.adjustPunctuation(s, act: act, mood: mood, intensity: intensity)
        }
    }

    /// 中文说法
    static func candidatesZH(_ u: Utterance) -> [String] {
        let t = u.topic, m = u.mood
        switch u.act {
        case .greet:
            if t == .sleep {
                return m >= 0 ? ["早安呀{L}！太阳晒屁股啦～", "早！我梦见你了，梦里你在偷吃零食。", "醒啦醒啦！今天玩什么？"]
                              : ["……早。", "别跟我说话，我还没开机。", "唔……几点了……"]
            }
            if m >= 1 { return ["嗨～{L}！", "哟，{L}，今天看起来很圆嘛！", "{L}{L}！看这边看这边！", "你也在这儿溜达呀？好巧！"] }
            if m <= -1 { return ["……哦，是你啊。", "嗯。", "又是你，{L}。", "哼。"] }
            return ["你好呀。", "嘿，{L}。", "哟，路过。", "在忙什么呢？"]

        case .askMood:
            if m <= -1 { return ["……你没事吧？", "喂，你看起来怪怪的。", "{L}，你是不是又不高兴了？"] }
            return ["今天过得咋样？", "{L}，开心吗开心吗？", "嘿，你还好吧？", "今天心情几颗星？"]

        case .answerMood:
            if m >= 2 {
                switch t {
                case .food: return ["刚吃饱，幸福得冒泡！", "肚子圆滚滚的，完美！", "吃饱饱，心情满格！"]
                case .sleep: return ["睡饱了，电量 100%！", "刚睡醒，神清气爽！", "做了个好梦，现在超有劲！"]
                case .bath: return ["刚洗完，香喷喷的！", "闻闻我，是不是很香？", "干干净净，闪闪发光！"]
                case .owner: return ["主人刚摸了我的头！嘿嘿。", "主人今天对我笑了！", "被摸摸了，开心到冒泡！"]
                default: return ["超级好！今天是完美的一天！", "好得不得了，想转圈圈！", "棒极了！我现在能跳到天花板！"]
                }
            }
            if m == 1 { return ["还不错～", "挺好的呀！", "嗯嗯，今天还行！", "托你的福，还挺开心。"] }
            if m == 0 { return ["就那样吧。", "还行，没什么特别的。", "普普通通的一天。", "说不上好也说不上坏。"] }
            switch t {
            case .food: return ["有点饿……", "肚子在咕咕叫……", "想吃东西……"]
            case .water: return ["好渴……", "嗓子要冒烟了……", "想喝水……"]
            case .sleep: return ["困……眼皮在打架……", "好困，想睡觉……", "电量只剩一格了……"]
            case .bath: return ["身上黏糊糊的，难受……", "好痒，想洗澡……", "我是不是有点臭了……"]
            case .fight: return ["刚才被打的地方还在疼……", "浑身酸痛……", "疼……别碰我……"]
            default:
                if m <= -2 { return ["糟透了，别惹我。", "烂透了。", "今天什么都不顺！", "一点都不好，哼。"] }
                return ["有点蔫……", "不太好……", "今天有点烦。"]
            }

        case .invite:
            switch t {
            case .none: return ["陪我待一会儿嘛？", "{L}，过来坐坐？", "我们一起发会儿呆吧？"]
            case .play: return ["要不要一起玩？", "{L}，陪我玩嘛！就一会儿！", "好无聊，我们来玩点什么吧？", "来玩来玩！"]
            case .food: return ["一起去找点吃的吧？", "我发现了好吃的，分你一半！", "{L}，饿不饿？一起开饭吧！"]
            case .water: return ["去喝口水吧？", "一起去喝水，我请客！", "走，补充水分去！"]
            case .bath: return ["一起洗澡澡？", "{L}，你闻起来……要不要一起去洗洗？", "泡泡浴！一起去吗？"]
            case .sleep: return ["一起睡个午觉吧？", "我困了，你也睡一会儿？", "{L}，靠着我睡吧。"]
            case .cursor: return ["我们一起去抓那个箭头！", "{L}，箭头又出现了！快来！", "两面包抄，这次一定抓到它！"]
            case .owner: return ["去找主人玩吧？", "一起去主人那边卖个萌？", "{L}，我们去给主人捣点乱？"]
            case .window: return ["去那个窗口上坐坐？", "那扇窗户顶上风景超好，去吗？", "一起去占领那个窗口！"]
            case .fight: return ["来比划比划！", "{L}，敢不敢跟我切磋一下？", "来摔跤！输的人学猫叫！"]
            case .hideAndSeek: return ["那个……要不要一起玩捉迷藏？", "捉迷藏！我先藏你来找！", "{L}，玩捉迷藏吗？我保证不躲太远。"]
            case .piggyback: return ["背我一下嘛～", "{L}，我背你走一圈？", "骑大马！谁先背谁？"]
            case .stack: return ["来叠罗汉！我想够那个窗口！", "你踩我肩上，我们一起长高！", "{L}，叠起来我们就是全桌面最高的！"]
            case .imitate: return ["你学我！我做什么你做什么！", "来玩学样子游戏！", "{L}，我们来比谁学得像！"]
            case .weather: return ["外面天气好像不错，去晒晒？", "要下雨了，一起去看雨？", "一起去窗边看天吧！"]
            case .bubble: return ["来比赛吹鼻涕泡！", "{L}，看谁的鼻涕泡大！", "吹泡泡吗？我的能吹这——么大！"]
            }

        case .accept:
            let special: [Topic: String] = [
                .hideAndSeek: "好！你藏，我数到十！", .bath: "好吧……但不许泼我水！", .food: "吃的？马上到！",
                .fight: "来就来，谁怕谁！", .sleep: "好……呼……", .piggyback: "上来吧，抓紧了！",
                .stack: "我在下面，你小心点！", .bubble: "看我的超级大泡泡！", .cursor: "包在我身上！",
                .imitate: "好！你先来！", .owner: "走，去卖萌！", .window: "冲啊，占领窗口！",
            ]
            let generic = m >= 0 ? ["好呀！", "走走走！", "就等你这句话！", "好耶，出发！"]
                                 : ["行吧，就陪你一会儿。", "……好吧。", "嗯，可以。"]
            return (special[t].map { [$0] } ?? []) + generic

        case .decline:
            if m <= -2 { return ["别烦我。", "不要！走开！", "没心情。", "{L}，你自己玩去。"] }
            let special: [Topic: String] = [
                .bath: "洗澡？绝对不要！", .sleep: "我还不困！还能再玩一百年！", .food: "不饿……（肚子咕咕叫）",
                .fight: "不打，打架不好。", .play: "我累了，玩不动了……", .hideAndSeek: "上次你藏到天黑，不玩了！",
                .piggyback: "你太重了！", .stack: "上次你踩得我好疼！", .imitate: "这游戏好幼稚。",
            ]
            return (special[t].map { [$0] } ?? []) + ["不要。", "现在不想……", "下次吧，下次一定！", "你自己去吧。"]

        case .compliment:
            let special: [Topic: String] = [
                .play: "你刚才那下好帅！", .food: "你挑的零食最好吃！", .bath: "你洗完香香的！",
                .hideAndSeek: "你藏得太好了，我找了好久！", .fight: "你出拳好快！", .bubble: "你的鼻涕泡好圆！",
                .imitate: "你学得太像了！", .owner: "主人肯定最喜欢你。",
            ]
            return (special[t].map { [$0] } ?? []) + ["你今天的像素好整齐！", "{L}最棒了！", "你好厉害呀！", "我觉得你今天特别可爱。"]

        case .complain:
            if m <= -2 {
                switch t {
                case .food: return ["你又抢我的小鱼干！", "那是我的零食！还给我！", "{L}，你是不是偷吃了我的饭？"]
                case .window: return ["这是我的地盘！你挤到我了！", "{L}，你踩到我的窗口了！", "让开，这块是我先占的！"]
                case .cursor: return ["箭头是我先看到的！", "你把箭头吓跑了！", "{L}，别跟我抢箭头！"]
                case .play, .hideAndSeek, .imitate: return ["你玩赖！", "不算不算，你偷看了！", "{L}，你根本不守规则！"]
                case .sleep: return ["你打呼噜好吵！", "{L}，你压到我了！睡过去点！", "你吵醒我了！"]
                case .bubble: return ["你把鼻涕泡吹到我脸上了！", "咦——好恶心！", "{L}，离我远点！"]
                case .fight: return ["你下手太重了！", "刚才那下是偷袭！", "{L}，你犯规！"]
                case .owner: return ["主人都被你抢走了！", "主人刚才摸的是你，不公平！", "{L}，你就会讨好主人！"]
                default: return ["都怪你！", "{L}，你烦死了！", "你就不能消停一会儿吗？"]
                }
            }
            switch t {
            case .food: return ["肚子饿扁了……", "怎么还没开饭……", "好想吃小鱼干……"]
            case .water: return ["渴死了……", "水呢水呢……", "嗓子干干的。"]
            case .bath: return ["身上好痒……", "感觉自己脏兮兮的。", "想洗澡又不想碰水……"]
            case .sleep: return ["困死了……", "好想睡觉……", "眼睛睁不开了……"]
            case .cursor: return ["那个箭头老是晃来晃去。", "箭头又跑了，抓不到！", "箭头好嚣张。"]
            case .owner: return ["主人好久没理我了……", "主人是不是忘了我们？", "主人只顾着打字。"]
            case .window: return ["这窗口怎么又挪地方了！", "刚爬上去窗口就关了……", "窗户太滑了，站不稳。"]
            case .weather: return ["今天好闷啊。", "外面在下雨，出不去……", "太阳好晒。"]
            case .fight: return ["刚才那下好痛……", "我的头上起包了……", "下次不打了，疼。"]
            default: return ["好无聊啊……", "没意思。", "唉——", "{L}，你说我们是不是很闲？"]
            }

        case .insult:
            switch t {
            case .fight: return ["手下败将！", "就你这拳头，挠痒痒呢？", "{L}，你打架像在跳舞！"]
            case .food: return ["贪吃鬼！", "{L}，你这个饭桶！", "吃那么多，小心变成球！"]
            case .sleep: return ["大懒虫！", "{L}，你就知道睡！", "瞌睡虫！"]
            default: return ["笨蛋！", "你这个乱码！", "像素都长歪了的家伙！", "你的代码全是 bug！", "{L}，你是不是少了几个字节？", "臭{L}！"]
            }

        case .apologize:
            switch t {
            case .fight: return ["刚才不该打你的，疼不疼？", "对不起，我下手重了……", "{L}，我们别打了，好不好？"]
            case .food: return ["小鱼干还你，对不起……", "我不该偷吃你的东西。", "下次分你一大半，别生气了。"]
            case .window: return ["地盘让给你，别生气了。", "我不该挤你的……", "对不起，我挪过去点。"]
            default:
                if m <= -1 { return ["……行吧，算我不对。", "哼，对不起行了吧。", "我、我又不是故意的……"] }
                return ["对不起……", "刚才是我不好。", "那个……我错了，别生气了好不好？", "{L}，原谅我嘛。"]
            }

        case .forgive:
            if m >= 2 { return ["早就不生气啦！来抱抱！", "原谅你啦，我们还是好朋友！", "嘿嘿，没事没事！"] }
            return ["好啦，原谅你了。", "哼，这次就算了。", "没事啦，抱抱！", "下不为例哦，{L}。"]

        case .refuse:
            return ["不原谅！", "哼，说对不起有用吗？", "我才不要和你和好！", "走开，我还在生气。", "{L}，你每次都这么说！"]

        case .threaten:
            switch t {
            case .fight: return ["来啊，打一架！", "有本事别跑！", "{L}，看拳！"]
            case .window: return ["再踩我地盘试试？", "{L}，敢上来我就推你下去！", "这窗口有我没你！"]
            case .food: return ["再抢我零食，我就咬你！", "敢碰我的小鱼干试试？", "{L}，那是我的！"]
            default: return ["再这样我就不客气了！", "你等着！", "信不信我把你的字节全翻转！", "我数到三！一、二……", "{L}，你完蛋了！"]
            }

        case .taunt:
            switch t {
            case .fight: return ["刚才是谁被打哭了？", "{L}，再来呀，手下败将！", "就这点力气？"]
            case .hideAndSeek: return ["我藏得这么明显你都找不到？", "我在这儿呢～找不到吧～", "{L}，你是不是眼睛不好？"]
            case .imitate: return ["学得一点都不像！", "你那是学我还是学鸭子？", "{L}，再练一百年吧！"]
            case .cursor: return ["箭头只喜欢我～", "你又扑空啦！", "{L}，你是抓不到的～"]
            case .bubble: return ["你的鼻涕泡好小哦～", "噗，泡泡破了！", "{L}，鼻涕流下来啦！"]
            case .food: return ["吃那么多，小心变成球～", "{L}，你嘴角还有饭粒～", "吃得快有什么了不起～"]
            case .window: return ["最高的窗口是我的～", "{L}，你爬不上来吧～", "上面风景真好，可惜你看不到～"]
            case .owner: return ["主人刚才摸的是我～", "{L}，主人都不理你～", "主人更喜欢我，略～"]
            case .sleep: return ["{L}，你睡觉流口水～", "瞌睡虫又要睡啦～", "你打呼像拖拉机～"]
            default: return ["略略略～", "抓不到我～", "就这？", "{L}，你好慢哦～", "哈，笨笨的。"]
            }

        case .laugh:
            return ["哈哈哈哈！", "噗——", "嘿嘿嘿。", "笑死我了！", "哈哈，{L}你好好笑！"]

        case .cheer:
            switch t {
            case .food: return ["开饭啦！", "有吃的！好耶！", "小鱼干万岁！"]
            case .play, .hideAndSeek, .piggyback, .stack, .imitate, .bubble, .cursor:
                return ["玩咯！", "出发出发！", "今天最开心了！", "{L}最好啦！"]
            default: return ["好耶！", "太棒啦！", "耶——！", "成功啦！"]
            }

        case .comfort:
            switch t {
            case .fight: return ["还疼吗？我给你吹吹。", "呼呼，痛痛飞走了。", "下次我保护你。"]
            case .food: return ["我这儿还有一口，给你。", "别饿着，先吃我的。", "我们一起去找吃的。"]
            case .sleep: return ["困了就睡吧，我帮你看着。", "靠着我睡一会儿。", "我给你唱摇篮曲……零一零一……"]
            default: return ["没事的，我在呢。", "别难过啦，给你摸摸头。", "会好起来的，{L}。", "要不要分你一半我的小鱼干？"]
            }

        case .boast:
            switch t {
            case .play: return ["我刚才跳得超高！", "我一口气跑过了整个屏幕！", "{L}，你能跳那么高吗？"]
            case .food: return ["我今天吃了三份！", "最大的那块被我抢到了！", "我吃饭最快！"]
            case .cursor: return ["我抓到箭头了，就一下下！", "箭头刚才停在我头上！", "箭头怕我！"]
            case .window: return ["我爬上了最高的那个窗口！", "最好的窗口是我的！", "我能在窗口边上睡觉都不掉下去！"]
            case .hideAndSeek: return ["我藏得谁都找不到！", "捉迷藏我从来没输过！", "上次你找了我三分钟！"]
            case .fight: return ["我可是很能打的！", "打架我没输过！", "{L}，你打不过我的！"]
            case .owner: return ["主人今天摸了我五次！", "主人最喜欢我！", "主人给我起了新外号！"]
            case .bubble: return ["我的鼻涕泡比我脑袋还大！", "我能一次吹两个泡泡！", "看，泡泡里有彩虹！"]
            case .bath: return ["我洗完澡全身发光！", "我洗澡从来不哭！", "闻闻，香吧！"]
            case .sleep: return ["我能一觉睡到天黑！", "我打呼噜最响！", "我睡觉从来不翻身。"]
            default: return ["我是全桌面最可爱的！", "看我！我会转圈圈！", "我今天又变帅了。"]
            }

        case .goodnight:
            // 深夜催主人睡觉
            if t == .owner { return ["很晚了，快去睡觉！", "还不睡？眼睛要变成熊猫了！", "我都困了，你也去睡吧……", "关电脑！睡觉！", "明天再弄嘛，先睡觉～"] }
            if m <= -1 { return ["……睡了。", "晚安。别吵我。", "哼，睡觉。"] }
            return ["晚安～", "明天见，{L}。", "做个好梦哦。", "我先睡啦……呼……"]

        case .sleepTalk:
            switch t {
            case .food: return ["唔……小鱼干……好多……", "吧唧吧唧……", "再来……一份……"]
            case .bath: return ["不要……洗澡……", "水……好冷……", "泡泡……"]
            case .fight: return ["看我……旋风拳……", "哼……不原谅……", "嘿……哈……"]
            default: return ["唔……小鱼干……", "零……一……零……", "再玩……五分钟……", "嘿嘿……抓到箭头了……", "{L}……别抢……"]
            }

        case .thank:
            if m <= -1 { return ["……谢了。", "嗯，谢谢。", "哼……谢谢。"] }
            return ["谢谢你，{L}！", "嘿嘿，谢啦。", "你真好。", "谢谢……（脸红）"]
        }
    }

    /// 中文语气标签，空数组表示不加
    static func toneTagsZH(_ u: Utterance) -> [String] {
        let m = u.mood, i = u.intensity
        if u.act == .sleepTalk { return ["说梦话", "迷迷糊糊", "翻了个身"] }
        let hostile: Set<SpeechAct> = [.insult, .threaten, .taunt, .refuse, .complain]
        if i >= 3 {
            if m <= -1 { return ["大吼", "气得跳脚", "扯着嗓子"] }
            if m >= 1 { return ["大喊", "蹦起来", "兴奋地"] }
            return ["大声"]
        }
        if i <= 0 {
            if m <= -2 { return ["冷冷地", "闷闷地"] }
            if u.act == .apologize || u.act == .invite || u.act == .thank { return ["小声", "扭扭捏捏", "不好意思地"] }
            return ["小声", "嘀咕", "轻轻地"]
        }
        if m <= -2 {
            if hostile.contains(u.act) { return ["气鼓鼓", "瞪眼", "叉腰"] }
            return ["闷闷不乐", "没精打采", "冷冷地"]
        }
        if m >= 2 { return ["开心", "笑眯眯", "摇头晃脑"] }
        if u.act == .taunt { return ["做鬼脸", "坏笑"] }
        return []
    }

    /// 按语气强度改标点：大喊时句号变感叹号，轻声时感叹号变波浪号
    private static func adjustPunctuationZH(_ s: String, act: SpeechAct, mood: Int, intensity: Int) -> String {
        if act == .sleepTalk { return s }
        if intensity >= 3 {
            return s.replacingOccurrences(of: "？", with: "？！")
                .replacingOccurrences(of: "。", with: "！")
                .replacingOccurrences(of: "～", with: "！")
        }
        if intensity <= 0 {
            // 心情差时小声说是闷闷的句号，心情不差是软软的波浪号
            return s.replacingOccurrences(of: "！", with: mood <= -2 ? "。" : "～")
        }
        return s
    }
}
