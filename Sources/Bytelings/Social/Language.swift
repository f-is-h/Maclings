import Foundation

// 宠物之间的语言。说出口的是人类读不懂的文字（二进制 / 摩斯码 / Base64），
// 但听的一方会真的把文字解码回意思，再决定怎么回应。
//
// 编码格式（4 字节，见 Language.encode）：
//   明文 p0 = act(6 位) << 2 | intensity(2 位)
//   明文 p1 = topic(5 位) << 3 | (mood + 3)(3 位，0…6，7 非法)
//   v      = 变体字节（同一句话每次说法不同）
//   b0 = p0 ^ mask0(v)，b1 = p1 ^ mask1(v)
//   c  = CRC-8(b0, b1, v)（对发出去的字节算，任意 1 位翻转都能查出来）
//   发出去的字节 = [b0, b1, v, c]
// 所以同一个意思换一个变体，四个字节全都不一样，但都能解回同一个意思。
// 文字长度：二进制 35 字符，Base64 8 字符，摩斯码（base32 共 7 个字母）最坏 43 字符。

/// 一句话想做的事。rawValue 写进字节（6 位，最多 64 种），只能往后加，不要改已有的值
enum SpeechAct: UInt8, CaseIterable {
    case greet          // 打招呼
    case askMood        // 问你还好吗
    case answerMood     // 回答自己的状态（看 mood）
    case invite         // 邀请做某事（看 topic）
    case accept         // 好呀
    case decline        // 不要
    case compliment     // 夸对方
    case complain       // 抱怨（看 topic；mood ≤ -2 时是在指责对方）
    case insult         // 骂对方
    case apologize      // 道歉
    case forgive        // 原谅
    case refuse         // 不原谅 / 拒绝和好
    case threaten       // 放狠话
    case taunt          // 挑衅、嘲笑
    case laugh          // 哈哈
    case cheer          // 好耶
    case comfort        // 安慰
    case boast          // 炫耀
    case goodnight      // 晚安
    case sleepTalk      // 梦话
    case thank          // 谢谢
}

/// 话题。rawValue 写进字节（5 位，最多 32 种），只能往后加
enum Topic: UInt8, CaseIterable {
    case none
    case play           // 一起玩
    case food
    case water
    case bath
    case sleep
    case cursor         // 那个会动的箭头
    case owner          // 主人
    case window         // 窗口、地盘
    case fight
    case hideAndSeek
    case piggyback      // 背我 / 我背你
    case stack          // 叠罗汉
    case imitate        // 学我
    case weather
    case bubble         // 鼻涕泡
}

/// 一句话的意思
struct Utterance: Equatable {
    var act: SpeechAct
    var topic: Topic = .none
    /// 情绪 -3（很糟）… 3（很好）
    var mood: Int = 0
    /// 语气强度 0（轻声）… 3（大喊）
    var intensity: Int = 1
    /// 变体：同一个意思的不同说法（影响写出来的文字和翻译用词，不影响意思）
    var variant: UInt8 = 0

    /// 只比较意思，不管变体
    func means(_ other: Utterance) -> Bool {
        act == other.act && topic == other.topic && mood == other.mood && intensity == other.intensity
    }

    /// 换一个随机变体
    func varied<R: RandomNumberGenerator>(using rng: inout R) -> Utterance {
        var u = self
        u.variant = UInt8.random(in: 0...255, using: &rng)
        return u
    }
}

/// 书写方式
enum Script: String, CaseIterable {
    case binary
    case morse
    case base64
}

enum Language {
    // MARK: - 意思 ↔ 字节

    /// 意思 → 字节（4 字节）。mood 钳到 -3…3，intensity 钳到 0…3
    static func encode(_ u: Utterance) -> [UInt8] {
        let mood = min(3, max(-3, u.mood))
        let intensity = min(3, max(0, u.intensity))
        let p0 = (u.act.rawValue << 2) | UInt8(intensity)
        let p1 = (u.topic.rawValue << 3) | UInt8(mood + 3)
        let v = u.variant
        let (m0, m1) = masks(v)
        let b0 = p0 ^ m0, b1 = p1 ^ m1
        return [b0, b1, v, crc8([b0, b1, v])]
    }

    /// 字节 → 意思。长度不对、校验和不对、枚举值或情绪越界都返回 nil
    static func decode(_ bytes: [UInt8]) -> Utterance? {
        guard bytes.count == 4 else { return nil }
        let v = bytes[2]
        guard crc8([bytes[0], bytes[1], v]) == bytes[3] else { return nil }
        let (m0, m1) = masks(v)
        let p0 = bytes[0] ^ m0, p1 = bytes[1] ^ m1
        guard let act = SpeechAct(rawValue: p0 >> 2),
              let topic = Topic(rawValue: p1 >> 3) else { return nil }
        let moodBits = p1 & 0b111
        guard moodBits <= 6 else { return nil }
        return Utterance(act: act, topic: topic, mood: Int(moodBits) - 3, intensity: Int(p0 & 0b11), variant: v)
    }

    /// 由变体字节派生的两个掩码，让同一句话的字节每次都不一样
    private static func masks(_ v: UInt8) -> (UInt8, UInt8) {
        ((v &* 0xA7) ^ 0x3C, (v &* 0x5D) &+ 0x91)
    }

    /// CRC-8（多项式 0x07，初值 0xB7）
    private static func crc8(_ bytes: [UInt8]) -> UInt8 {
        var crc: UInt8 = 0xB7
        for b in bytes {
            crc ^= b
            for _ in 0..<8 { crc = (crc & 0x80) != 0 ? (crc << 1) ^ 0x07 : crc << 1 }
        }
        return crc
    }

    // MARK: - 字节 ↔ 文字

    /// 字节 → 写出来的文字
    static func write(_ bytes: [UInt8], in script: Script) -> String {
        switch script {
        case .binary:
            return bytes.map { b in
                let s = String(b, radix: 2)
                return String(repeating: "0", count: 8 - s.count) + s
            }.joined(separator: " ")
        case .base64:
            return Data(bytes).base64EncodedString()
        case .morse:
            // 先写成 base32（RFC 4648 字母表，不带填充），再逐字母转成摩斯码。
            // 每 4 个字母算一个"词"，词之间用 " / "
            let letters = base32(bytes)
            var words: [String] = []
            var i = 0
            while i < letters.count {
                let chunk = letters[i..<min(i + 4, letters.count)]
                words.append(chunk.map { morseTable[$0] }.joined(separator: " "))
                i += 4
            }
            return words.joined(separator: " / ")
        }
    }

    /// 写出来的文字 → 字节（听的一方用它来"听懂"）。容忍多余空白；任何非法字符都返回 nil
    static func read(_ text: String, in script: Script) -> [UInt8]? {
        switch script {
        case .binary:
            let bits = text.filter { !$0.isWhitespace }
            guard !bits.isEmpty, bits.count % 8 == 0, bits.allSatisfy({ $0 == "0" || $0 == "1" }) else { return nil }
            let chars = Array(bits)
            return stride(from: 0, to: chars.count, by: 8).map { UInt8(String(chars[$0..<$0 + 8]), radix: 2)! }
        case .base64:
            var s = text.filter { !$0.isWhitespace }
            guard !s.isEmpty else { return nil }
            while s.count % 4 != 0 { s += "=" }
            return Data(base64Encoded: s).map { [UInt8]($0) }
        case .morse:
            var letters: [Int] = []
            // 词分隔符 "/" 和字母分隔空白都当成分隔
            let tokens = text.split(whereSeparator: { $0.isWhitespace || $0 == "/" })
            for token in tokens {
                var code = ""
                for ch in token {
                    switch ch {
                    case "·", ".", "•", "∙", "⋅": code.append("·")
                    case "−", "-", "–", "—", "_", "‒": code.append("−")
                    default: return nil
                    }
                }
                guard let idx = morseIndex[code] else { return nil }
                letters.append(idx)
            }
            return unbase32(letters)
        }
    }

    // MARK: - 便捷：意思 ↔ 文字

    /// 把一句话说出口（编码 + 书写）
    static func speak(_ u: Utterance, in script: Script) -> String {
        write(encode(u), in: script)
    }

    /// 听懂一句话（读 + 解码）。听不懂返回 nil
    static func hear(_ text: String, in script: Script) -> Utterance? {
        read(text, in: script).flatMap(decode)
    }

    // MARK: - base32 和摩斯码

    /// base32 字母表 A–Z 2–7 对应的国际摩斯码
    static let morseTable: [String] = [
        "·−", "−···", "−·−·", "−··", "·", "··−·", "−−·", "····",       // A–H
        "··", "·−−−", "−·−", "·−··", "−−", "−·", "−−−", "·−−·",        // I–P
        "−−·−", "·−·", "···", "−", "··−", "···−", "·−−", "−··−",       // Q–X
        "−·−−", "−−··",                                                 // Y–Z
        "··−−−", "···−−", "····−", "·····", "−····", "−−···",          // 2–7
    ]
    private static let morseIndex: [String: Int] = {
        var d: [String: Int] = [:]
        for (i, c) in morseTable.enumerated() { d[c] = i }
        return d
    }()

    /// 字节 → base32 字母序号（0…31），不带填充
    private static func base32(_ bytes: [UInt8]) -> [Int] {
        var out: [Int] = []
        var buffer = 0, bits = 0
        for b in bytes {
            buffer = (buffer << 8) | Int(b)
            bits += 8
            while bits >= 5 {
                out.append((buffer >> (bits - 5)) & 31)
                bits -= 5
            }
        }
        if bits > 0 { out.append((buffer << (5 - bits)) & 31) }
        return out
    }

    /// base32 字母序号 → 字节。末尾凑不满一字节的位必须是 0，长度不合法返回 nil
    private static func unbase32(_ letters: [Int]) -> [UInt8]? {
        guard !letters.isEmpty else { return nil }
        let totalBits = letters.count * 5
        let byteCount = totalBits / 8
        // 合法的无填充 base32 长度：剩余位数必须少于 5（否则多出了一个字母）
        guard byteCount > 0, totalBits - byteCount * 8 < 5 else { return nil }
        var out: [UInt8] = []
        var buffer = 0, bits = 0
        for l in letters {
            buffer = ((buffer << 5) | l) & 0xFFFF
            bits += 5
            if bits >= 8 {
                out.append(UInt8((buffer >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        guard buffer & ((1 << bits) - 1) == 0 else { return nil }
        return out
    }

    // MARK: - 翻译

    /// 翻译成中文给人看（菜单里的翻译器用）。同一句话（含变体）的翻译是确定的
    static func translate(_ u: Utterance, speaker: String, listener: String) -> String {
        Phrasebook.translate(u, speaker: speaker, listener: listener)
    }
}
