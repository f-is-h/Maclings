import Foundation

/// 两只宠物一起做的事（对话、打架、背人、一起睡……）的共享状态。
/// 两边的行为都持有同一个会话；任何一方被拎走、掉下去、消失时，会话通知另一方收场，避免一方傻等。
class PairSession {
    weak var a: Pet?
    weak var b: Pet?
    /// 会话已经结束（任何一方读到后自己收场）
    private(set) var ended = false
    var age: Double = 0
    /// 结束原因（日志用）
    var endNote = ""

    init(_ a: Pet, _ b: Pet) {
        self.a = a
        self.b = b
        a.session = self
        b.session = self
    }

    func other(than p: Pet) -> Pet? { p === a ? b : a }

    /// 推进逻辑（只在发起方 a 的那一帧调用一次），子类重写
    func step(_ ctx: BrainContext, dt: Double) {}

    /// 有一方离开了（被拎走、掉下去、被送回家）
    func partnerLeft(_ p: Pet) { end() }

    func end() {
        guard !ended else { return }
        ended = true
        if Brain.logging {
            print(String(format: "    ⏹ %@ 结束（%.1fs）%@", "\(type(of: self))", age, endNote))
            fflush(stdout)
        }
        if a?.session === self { a?.session = nil }
        if b?.session === self { b?.session = nil }
    }

    /// 两边是否都还在、都还能继续
    var bothPresent: Bool {
        guard !ended, let a, let b, a.isAlive, b.isAlive else { return false }
        return a.support != .dragged && b.support != .dragged
    }
}
