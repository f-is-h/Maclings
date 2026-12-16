import Foundation

// 翻译器英文词库（对应 Phrasebook.swift 的中文版，结构一一对应）。
// 不是逐字直译：按英语口语习惯改写成短句、俏皮、偶尔带 "~"，保留每句的意思和情绪档位。
// "{L}" 会换成听者的名字。不要在这里写死任何物种的名字；"主人" 一律写 the human / our human。
// 分支条件和每组句子数与中文版保持一致（或更多），不能返回空数组。

enum PhrasebookEN {
    /// 拼出一行：tone 为空是 "Name: text"，否则 "Name (tone): text"
    static func format(speaker: String, tone: String, text: String) -> String {
        tone.isEmpty ? "\(speaker): \(text)" : "\(speaker) (\(tone)): \(text)"
    }

    /// 英文说法
    static func candidates(_ u: Utterance) -> [String] {
        let t = u.topic, m = u.mood
        switch u.act {
        case .greet:
            if t == .sleep {
                return m >= 0 ? ["Rise and shine, {L}! The sun's poking your butt~", "Morning! I dreamed about you. You were stealing snacks.", "You're up, you're up! What are we playing today?"]
                              : ["...Morning.", "Don't talk to me, I haven't booted yet.", "Mmh... what time is it..."]
            }
            if m >= 1 { return ["Hi~ {L}!", "Well hello, {L}, you look extra round today!", "{L}! {L}! Over here, over here!", "Fancy running into you here!"] }
            if m <= -1 { return ["...Oh. It's you.", "Hm.", "You again, {L}.", "Hmph."] }
            return ["Hey there.", "Oh, hey {L}.", "Yo, just passing by.", "What are you up to?"]

        case .askMood:
            if m <= -1 { return ["...You okay?", "Hey, you look weird.", "{L}, are you grumpy again?"] }
            return ["How's your day going?", "{L}, are you happy? Happy?", "Hey, you doing alright?", "How many stars is your mood today?"]

        case .answerMood:
            if m >= 2 {
                switch t {
                case .food: return ["Just ate, so happy I'm fizzing!", "My belly is a perfect little ball!", "Full tummy, heart at 100%!"]
                case .sleep: return ["Slept great, battery at 100%!", "Just woke up, feeling fresh!", "Had a great dream, I'm so pumped!"]
                case .bath: return ["Fresh out of the bath, smell so good!", "Sniff me, I smell amazing, right?", "Squeaky clean and sparkling!"]
                case .owner: return ["The human just patted my head! Hehe.", "The human smiled at me today!", "Got a head pat, I'm fizzing with joy!"]
                default: return ["Super good! Today is the perfect day!", "So good I want to spin in circles!", "Fantastic! I could jump to the ceiling right now!"]
                }
            }
            if m == 1 { return ["Pretty good~", "Not bad at all!", "Yep, today's okay!", "Thanks to you, I'm kinda happy."] }
            if m == 0 { return ["Eh, so-so.", "Fine, nothing special.", "Just an ordinary day.", "Neither good nor bad."] }
            switch t {
            case .food: return ["A little hungry...", "My tummy is growling...", "I want food..."]
            case .water: return ["So thirsty...", "My throat's about to smoke...", "I want water..."]
            case .sleep: return ["Sleepy... my eyelids are fighting...", "So sleepy, I want a nap...", "One bar of battery left..."]
            case .bath: return ["I'm all sticky, ugh...", "So itchy, I need a bath...", "Do I smell a bit funky..."]
            case .fight: return ["Where I got hit still hurts...", "Everything aches...", "Ow... don't touch me..."]
            default:
                if m <= -2 { return ["Terrible. Don't mess with me.", "Awful.", "Nothing is going right today!", "Not good at all, hmph."] }
                return ["Kinda droopy...", "Not great...", "A bit grumpy today."]
            }

        case .invite:
            switch t {
            case .none: return ["Hang out with me for a bit?", "{L}, come sit with me?", "Wanna just zone out together?"]
            case .play: return ["Wanna play together?", "{L}, play with me! Just for a little bit!", "I'm so bored, let's play something!", "Play, play, play!"]
            case .food: return ["Wanna go find a snack?", "I found something yummy, you get half!", "{L}, hungry? Let's eat!"]
            case .water: return ["Wanna grab a drink?", "Let's get some water, my treat!", "Come on, hydration time!"]
            case .bath: return ["Bath time together?", "{L}, you smell a little... wanna go wash up?", "Bubble bath! You in?"]
            case .sleep: return ["Wanna take a nap together?", "I'm sleepy, you nap too?", "{L}, lean on me and sleep."]
            case .cursor: return ["Let's go catch that arrow!", "{L}, the arrow's back! Hurry!", "We'll corner it from both sides, we've got it this time!"]
            case .owner: return ["Wanna go bug the human?", "Wanna go be cute at the human together?", "{L}, let's go cause a little trouble for the human?"]
            case .window: return ["Wanna go sit on that window?", "The view from the top of that window is amazing, coming?", "Let's go conquer that window together!"]
            case .fight: return ["Let's scuffle!", "{L}, dare you to spar with me?", "Wrestling match! The loser has to meow!"]
            case .hideAndSeek: return ["Um... wanna play hide and seek?", "Hide and seek! I hide, you seek!", "{L}, hide and seek? I promise I won't hide too far."]
            case .piggyback: return ["Give me a piggyback~", "{L}, want me to carry you around once?", "Horsey ride! Who carries who first?"]
            case .stack: return ["Let's stack up! I wanna reach that window!", "Stand on my shoulders and we'll grow taller together!", "{L}, stacked up, we'd be the tallest on the whole desktop!"]
            case .imitate: return ["Copy me! Whatever I do, you do!", "Let's play copycat!", "{L}, let's see who copies better!"]
            case .weather: return ["Looks nice out, wanna go soak it up?", "It's about to rain, wanna watch it together?", "Let's go look at the sky from the window!"]
            case .bubble: return ["Snot bubble contest!", "{L}, let's see whose snot bubble is bigger!", "Bubble time? Mine can get this big!"]
            }

        case .accept:
            let special: [Topic: String] = [
                .hideAndSeek: "Okay! You hide, I'll count to ten!", .bath: "Fine... but no splashing me!", .food: "Food? Be right there!",
                .fight: "Bring it on, who's scared!", .sleep: "Okay... zzz...", .piggyback: "Hop on, hold tight!",
                .stack: "I'm on the bottom, be careful up there!", .bubble: "Watch my super bubble!", .cursor: "Leave it to me!",
                .imitate: "Okay! You go first!", .owner: "Let's go, cuteness attack!", .window: "Charge! Conquer the window!",
            ]
            let generic = m >= 0 ? ["Sure!", "Let's go, let's go!", "I've been waiting for you to say that!", "Yay, off we go!"]
                                 : ["Fine, I'll keep you company for a bit.", "...Okay.", "Mm, sure."]
            return (special[t].map { [$0] } ?? []) + generic

        case .decline:
            if m <= -2 { return ["Leave me alone.", "No! Go away!", "Not in the mood.", "{L}, go play by yourself."] }
            let special: [Topic: String] = [
                .bath: "A bath? Absolutely not!", .sleep: "I'm not sleepy! I can play for a hundred more years!", .food: "Not hungry... (stomach growls)",
                .fight: "No fighting, fighting is bad.", .play: "I'm tired, I can't play anymore...", .hideAndSeek: "Last time you hid until dark. I'm out!",
                .piggyback: "You're too heavy!", .stack: "Last time you stepped on me and it hurt!", .imitate: "That game is so babyish.",
            ]
            return (special[t].map { [$0] } ?? []) + ["Nope.", "Not right now...", "Maybe next time, for real!", "Go on without me."]

        case .compliment:
            let special: [Topic: String] = [
                .play: "That move you just did was so cool!", .food: "You pick the best snacks!", .bath: "You smell so nice after a bath!",
                .hideAndSeek: "You hide so well, it took me forever!", .fight: "Your punches are so fast!", .bubble: "Your snot bubble is so round!",
                .imitate: "You copy me so well!", .owner: "The human definitely likes you best.",
            ]
            return (special[t].map { [$0] } ?? []) + ["Your pixels are so tidy today!", "{L} is the best!", "You're so good at this!", "I think you look extra cute today."]

        case .complain:
            if m <= -2 {
                switch t {
                case .food: return ["You stole my dried fish again!", "That's my snack! Give it back!", "{L}, did you eat my food?"]
                case .window: return ["This is my spot! You're squishing me!", "{L}, you're standing on my window!", "Move over, I got here first!"]
                case .cursor: return ["I saw the arrow first!", "You scared the arrow away!", "{L}, stop fighting me for the arrow!"]
                case .play, .hideAndSeek, .imitate: return ["You're cheating!", "Doesn't count, you peeked!", "{L}, you don't follow the rules at all!"]
                case .sleep: return ["Your snoring is so loud!", "{L}, you're squishing me! Scoot over!", "You woke me up!"]
                case .bubble: return ["You blew a snot bubble in my face!", "Ewww, gross!", "{L}, stay away from me!"]
                case .fight: return ["You hit way too hard!", "That last one was a sneak attack!", "{L}, that's a foul!"]
                case .owner: return ["You stole the human from me!", "The human petted you just now, not fair!", "{L}, you only know how to suck up to the human!"]
                default: return ["This is all your fault!", "{L}, you're so annoying!", "Can't you give it a rest for one minute?"]
                }
            }
            switch t {
            case .food: return ["My tummy is flat as a pancake...", "Why isn't dinner ready yet...", "I really want some dried fish..."]
            case .water: return ["So thirsty I could die...", "Where's the water, where's the water...", "My throat is so dry."]
            case .bath: return ["I'm so itchy...", "I feel kinda grubby.", "I want a bath but I don't want to touch water..."]
            case .sleep: return ["So sleepy I could die...", "I really want to sleep...", "I can't keep my eyes open..."]
            case .cursor: return ["That arrow keeps wiggling around.", "The arrow ran off again, can't catch it!", "That arrow is so smug."]
            case .owner: return ["The human hasn't looked at me in forever...", "Did the human forget about us?", "The human only cares about typing."]
            case .window: return ["Why did this window move again!", "I just climbed up and the window closed...", "This window's too slippery, I can't stand."]
            case .weather: return ["It's so stuffy today.", "It's raining out, can't go anywhere...", "The sun is so harsh."]
            case .fight: return ["That last hit really hurt...", "I got a bump on my head...", "No more fighting, it hurts."]
            default: return ["So boooored...", "Meh.", "Sigh...", "{L}, don't you think we have way too much free time?"]
            }

        case .insult:
            switch t {
            case .fight: return ["Loser!", "Is that a punch or a tickle?", "{L}, you fight like you're dancing!"]
            case .food: return ["Glutton!", "{L}, you big old bottomless pit!", "Eat any more and you'll turn into a ball!"]
            case .sleep: return ["Lazybones!", "{L}, all you know how to do is sleep!", "Sleepyhead!"]
            default: return ["Dummy!", "You garbled mess!", "You crooked-pixel weirdo!", "Your code is nothing but bugs!", "{L}, are you missing a few bytes?", "Stinky {L}!"]
            }

        case .apologize:
            switch t {
            case .fight: return ["I shouldn't have hit you, does it hurt?", "Sorry, I hit too hard...", "{L}, let's stop fighting, okay?"]
            case .food: return ["Here's your dried fish back, sorry...", "I shouldn't have eaten your stuff.", "Next time you get most of it, so don't be mad."]
            case .window: return ["You can have the spot, don't be mad.", "I shouldn't have squished you...", "Sorry, I'll scoot over."]
            default:
                if m <= -1 { return ["...Fine, my bad.", "Hmph, sorry, okay?", "I-I didn't do it on purpose..."] }
                return ["I'm sorry...", "That was my fault.", "Um... I was wrong, please don't be mad?", "{L}, forgive me, pleeease."]
            }

        case .forgive:
            if m >= 2 { return ["I stopped being mad ages ago! Hug!", "I forgive you, we're still best friends!", "Hehe, it's fine, it's fine!"] }
            return ["Okay, I forgive you.", "Hmph, I'll let it slide this time.", "It's fine, hug!", "Don't let it happen again, {L}."]

        case .refuse:
            return ["I don't forgive you!", "Hmph, like sorry fixes anything?", "I'm not making up with you!", "Go away, I'm still mad.", "{L}, you say that every single time!"]

        case .threaten:
            switch t {
            case .fight: return ["Come on, let's fight!", "Don't you dare run!", "{L}, eat my fist!"]
            case .window: return ["Step on my spot again, I dare you!", "{L}, come up here and I'll push you off!", "This window has room for me, not you!"]
            case .food: return ["Steal my snack again and I'll bite you!", "Try touching my dried fish, I dare you!", "{L}, that's mine!"]
            default: return ["Do that again and I won't go easy on you!", "Just you wait!", "Wanna bet I flip all your bits?", "I'm counting to three! One, two...", "{L}, you're toast!"]
            }

        case .taunt:
            switch t {
            case .fight: return ["Who was it that got beat up and cried?", "{L}, come on, loser!", "That's all the strength you've got?"]
            case .hideAndSeek: return ["I was hiding in plain sight and you still can't find me?", "I'm right here~ can't find me~", "{L}, are your eyes okay?"]
            case .imitate: return ["That's nothing like me!", "Were you copying me or a duck?", "{L}, go practice for another hundred years!"]
            case .cursor: return ["The arrow only likes me~", "Missed again!", "{L}, you'll never catch it~"]
            case .bubble: return ["Your snot bubble is so tiny~", "Pop! There goes your bubble!", "{L}, your nose is running~"]
            case .food: return ["Eat any more and you'll turn into a ball~", "{L}, you've got a crumb on your face~", "So what if you eat fast~"]
            case .window: return ["The tallest window is mine~", "{L}, you can't climb up here, huh~", "The view up here is great, too bad you can't see it~"]
            case .owner: return ["The human petted me just now~", "{L}, the human's ignoring you~", "The human likes me better, nyah~"]
            case .sleep: return ["{L}, you drool when you sleep~", "The sleepyhead's napping again~", "Your snoring sounds like a tractor~"]
            default: return ["Nyah nyah nyah~", "Can't catch me~", "That's it?", "{L}, you're so slow~", "Ha, silly goose."]
            }

        case .laugh:
            return ["Hahahaha!", "Pfft...", "Hehehe.", "I'm dying!", "Haha, {L}, you're so funny!"]

        case .cheer:
            switch t {
            case .food: return ["Dinner time!", "Food! Yay!", "Long live dried fish!"]
            case .play, .hideAndSeek, .piggyback, .stack, .imitate, .bubble, .cursor:
                return ["Let's play!", "Off we go, off we go!", "Best day ever!", "{L} is the best!"]
            default: return ["Yay!", "Awesome!", "Woohoo~!", "We did it!"]
            }

        case .comfort:
            switch t {
            case .fight: return ["Still hurts? I'll blow on it for you.", "Fwoo, owie, fly away.", "Next time I'll protect you."]
            case .food: return ["I've got one more bite here, it's yours.", "Don't go hungry, have some of mine.", "Let's go find food together."]
            case .sleep: return ["Sleep if you're sleepy, I'll keep watch.", "Lean on me for a bit.", "I'll sing you a lullaby... zero one zero one..."]
            default: return ["It's okay, I'm here.", "Don't be sad, have a head pat.", "It'll get better, {L}.", "Want half of my dried fish?"]
            }

        case .boast:
            switch t {
            case .play: return ["I jumped super high just now!", "I ran across the whole screen in one go!", "{L}, can you jump that high?"]
            case .food: return ["I had three helpings today!", "I snagged the biggest piece!", "I'm the fastest eater!"]
            case .cursor: return ["I caught the arrow, just for a second!", "The arrow stopped on my head just now!", "The arrow is scared of me!"]
            case .window: return ["I climbed the tallest window!", "The best window is mine!", "I can nap on a window edge without falling off!"]
            case .hideAndSeek: return ["I hide so well nobody can find me!", "I've never lost at hide and seek!", "Last time it took you three whole minutes to find me!"]
            case .fight: return ["I'm a really good fighter!", "I've never lost a fight!", "{L}, you can't beat me!"]
            case .owner: return ["The human petted me five times today!", "The human likes me best!", "The human gave me a new nickname!"]
            case .bubble: return ["My snot bubble is bigger than my head!", "I can blow two bubbles at once!", "Look, there's a rainbow in my bubble!"]
            case .bath: return ["I glow after a bath!", "I never cry in the bath!", "Sniff, smell good, right?"]
            case .sleep: return ["I can sleep until it gets dark!", "I snore the loudest!", "I never roll over when I sleep."]
            default: return ["I'm the cutest on the whole desktop!", "Look at me! I can spin!", "I got cooler again today."]
            }

        case .goodnight:
            // 深夜催主人睡觉
            if t == .owner { return ["It's so late, go to bed!", "Still up? You'll get panda eyes!", "I'm sleepy already, you should sleep too...", "Shut the computer! Sleep!", "Do it tomorrow, sleep first~"] }
            if m <= -1 { return ["...Sleeping.", "Night. Don't bother me.", "Hmph, bedtime."]  }
            return ["Night night~", "See you tomorrow, {L}.", "Sweet dreams.", "I'm off to bed... zzz..."]

        case .sleepTalk:
            switch t {
            case .food: return ["Mmh... dried fish... so many...", "Nom nom nom...", "One more... helping..."]
            case .bath: return ["No... bath...", "Water... so cold...", "Bubbles..."]
            case .fight: return ["Take this... whirlwind fist...", "Hmph... not forgiving...", "Hyah... hah..."]
            default: return ["Mmh... dried fish...", "Zero... one... zero...", "Five... more minutes...", "Hehe... caught the arrow...", "{L}... don't steal..."]
            }

        case .thank:
            if m <= -1 { return ["...Thanks.", "Mm, thanks.", "Hmph... thanks."] }
            return ["Thank you, {L}!", "Hehe, thanks.", "You're so nice.", "Thanks... (blushes)"]
        }
    }

    /// 英文语气标签，空数组表示不加
    static func toneTags(_ u: Utterance) -> [String] {
        let m = u.mood, i = u.intensity
        if u.act == .sleepTalk { return ["sleep-talking", "mumbling", "rolling over"] }
        let hostile: Set<SpeechAct> = [.insult, .threaten, .taunt, .refuse, .complain]
        if i >= 3 {
            if m <= -1 { return ["yelling", "stomping", "at the top of their lungs"] }
            if m >= 1 { return ["shouting", "bouncing", "excitedly"] }
            return ["loudly"]
        }
        if i <= 0 {
            if m <= -2 { return ["coldly", "sulkily"] }
            if u.act == .apologize || u.act == .invite || u.act == .thank { return ["whispering", "shyly", "bashfully"] }
            return ["whispering", "muttering", "softly"]
        }
        if m <= -2 {
            if hostile.contains(u.act) { return ["huffing", "glaring", "hands on hips"] }
            return ["gloomily", "listlessly", "coldly"]
        }
        if m >= 2 { return ["happily", "grinning", "swaying side to side"] }
        if u.act == .taunt { return ["making a face", "smirking"] }
        return []
    }

    /// 按语气强度改标点：大喊时句号变感叹号，轻声时感叹号变波浪号
    static func adjustPunctuation(_ s: String, act: SpeechAct, mood: Int, intensity: Int) -> String {
        if act == .sleepTalk { return s }
        if intensity >= 3 {
            // 先把省略号藏起来，免得 "..." 被换成 "!!!"
            let hidden = "\u{1}"
            return s.replacingOccurrences(of: "...", with: hidden)
                .replacingOccurrences(of: "?", with: "?!")
                .replacingOccurrences(of: ".", with: "!")
                .replacingOccurrences(of: "~", with: "!")
                .replacingOccurrences(of: hidden, with: "...")
        }
        if intensity <= 0 {
            // 心情差时小声说是闷闷的句号，心情不差是软软的波浪号
            return s.replacingOccurrences(of: "!", with: mood <= -2 ? "." : "~")
        }
        return s
    }
}
