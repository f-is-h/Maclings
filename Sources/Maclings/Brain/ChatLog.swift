import Foundation

/// 宠物说过的话（给菜单里的"翻译器"看）。只在内存里保留最近的若干条。
final class ChatLog {
    static let shared = ChatLog()

    struct Entry {
        let date: Date
        let speaker: String
        let listener: String
        /// 原文（人类读不懂的那串）
        let text: String
        let script: Script
        /// 翻译
        let translation: String
    }

    private(set) var entries: [Entry] = []
    /// 有新的一句时通知（翻译器窗口用）
    var onAppend: ((Entry) -> Void)?

    func append(_ e: Entry) {
        entries.append(e)
        if entries.count > 300 { entries.removeFirst(entries.count - 300) }
        onAppend?(e)
        if Brain.logging {
            print("    💬 \(e.text)  →  \(e.translation)")
            fflush(stdout)
        }
    }
}
