import Foundation

/// 弹电吉他（物种特写 `.special("guitar")`）的节拍。
///
/// 两个绘制器的帧、道具层的火花和音符、扫弦声都按 `gestureTime` 对这一张表取模，所以三样东西永远对得上拍子。
/// 这是跨物种的约定（和《创造亚当》的指尖高度一样），不判断物种：新物种要弹吉他，照这里的段落和拍点画就行。
///
/// - 一格 1/12 秒（网站导出按 12fps 采样，格子对齐才不会漏帧、循环才没有接缝），一拍 5 格（144 BPM）。
/// - 一圈三段，每段 4 拍：
///   - `groove`：睁着眼，每拍往下扫一下，头顶冒音符；
///   - `solo`：闭眼陶醉（眼睛变一横），一拍扫两下（下、上），弦上迸火花；
///   - `rock`：琴头扬起来，^ ^，每拍重重扫一下，火花和音符一起冒。
/// - 挂载点约定：`hand`（朝前的手）按着琴颈，`otherHand` 是扫弦的手，火花从它那里迸出来；音符从 `headTop` 往上飘。
enum GuitarRiff {
    static let gesture = Gesture.special("guitar")

    /// 一格多长（秒）
    static let frame = 1.0 / 12
    /// 一拍几格
    static let beatFrames = 5
    static let beatsPerSection = 4
    static let sections: [Section] = [.groove, .solo, .rock]

    static var beat: Double { Double(beatFrames) * frame }
    /// 一圈多长（秒）：3 段 × 4 拍 × 5 格 = 60 格 = 5 秒
    static var loopFrames: Int { beatFrames * beatsPerSection * sections.count }
    static var loop: Double { Double(loopFrames) * frame }
    /// 做一次弹多久：一圈到两圈
    static var durations: ClosedRange<Double> { loop...(loop * 2) }

    enum Section { case groove, solo, rock }

    /// 扫弦的手在哪：高（琴弦上方）、中、低（扫过琴弦之后）
    enum Strum { case high, mid, low }

    /// 某一格的状态
    struct Moment {
        /// 圈里的第几格（0 ..< loopFrames）
        var index: Int
        var section: Section
        /// 段里的第几拍（0 ..< beatsPerSection）
        var beatInSection: Int
        /// 拍里的第几格（0 ..< beatFrames）
        var frameInBeat: Int
        /// 扫弦的手的位置
        var strum: Strum
        /// 这一格正好扫到弦上（往下扫或往上扫的那一下）
        var hit: Bool
        /// 离上一次扫到弦过了多久（秒），火花按它往外飞、变淡
        var sinceHit: Double
        /// 这一下是不是重拍（段里的第一拍）
        var accent: Bool
        /// 身子往下一顿（扫下去那一格）
        var dip: Bool
        /// 闭眼陶醉
        var eyesClosed: Bool { section == .solo }
        /// 琴头扬起来
        var neckUp: Bool { section == .rock }
    }

    /// 每拍 5 格里扫弦的手怎么走。groove / rock：一拍往下扫一下；solo：下、上各一下
    private static let strumPath: [Section: [Strum]] = [
        .groove: [.low, .low, .mid, .high, .high],
        .solo: [.low, .mid, .high, .high, .mid],
        .rock: [.low, .low, .mid, .high, .high],
    ]
    private static let hitFrames: [Section: Set<Int>] = [.groove: [0], .solo: [0, 2], .rock: [0]]

    /// 圈里第 i 格
    static func moment(index i0: Int) -> Moment {
        let i = ((i0 % loopFrames) + loopFrames) % loopFrames
        let perSection = beatFrames * beatsPerSection
        let section = sections[i / perSection]
        let inSection = i % perSection
        let beatIdx = inSection / beatFrames
        let f = inSection % beatFrames
        let hits = hitFrames[section] ?? [0]
        // 离上一次扫到弦几格（往前找，最多一拍）
        var back = 0
        while back < beatFrames, !hits.contains(((f - back) % beatFrames + beatFrames) % beatFrames) { back += 1 }
        return Moment(index: i, section: section, beatInSection: beatIdx, frameInBeat: f,
                      strum: strumPath[section]?[f] ?? .mid, hit: hits.contains(f),
                      sinceHit: Double(back) * frame, accent: beatIdx == 0, dip: f == 0)
    }

    /// 动作开始后 t 秒
    static func moment(at t: Double) -> Moment {
        let idx = Int(floor(max(0, t) / frame + 1e-6))
        var m = moment(index: idx)
        // 格子里再过了多久也算进去，火花在两格之间也会动（App 里每秒 60 帧）
        m.sinceHit += max(0, t) - Double(idx) * frame
        return m
    }

    /// 从 t0 到 t1 之间刚进入的新段落（扫弦声每段开头放一次）。没有就返回 nil
    static func sectionStart(from t0: Double, to t1: Double) -> (section: Section, count: Int)? {
        let perSection = Double(beatFrames * beatsPerSection) * frame
        let a = Int(floor(max(0, t0) / perSection + 1e-9)), b = Int(floor(max(0, t1) / perSection + 1e-9))
        if t0 <= 0 && t1 > 0 { return (sections[0], 0) }
        guard b > a else { return nil }
        return (sections[b % sections.count], b)
    }
}
