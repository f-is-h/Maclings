import AppKit

/// 菜单栏图标（方案 H：动作联动版）。
/// 格子里平时只站一只（物种在 `PetSpecies.menuBarIcon` 里填了帧前缀的才参加值班），按它正在做的事显示 6 种简化状态之一；状态变化时播一小段，然后停在静止帧上。
/// 帧数据在生成文件 MenuBarIconFrames.swift 里（python3 scripts/menubar-icon.py）。
/// 限频（用户要求别切得太频繁）：
/// - 新状态要持续 `settle` 秒才算数；
/// - 两次图标变化至少隔 `minGap` 秒，期间的变化只记最后一个；
/// - 换班至少隔 `swapGap` 秒；
/// - 进入安静（开会、锁屏、全屏、安静模式）立即生效、不播动画；屏幕看不见时也不播动画。
final class MenuBarIcon {
    enum State: String, CaseIterable {
        case normal, sleep, happy, angry, work, quiet
        /// 动静大小：两只不同时显示大的那只
        var rank: Int {
            switch self {
            case .angry: return 5
            case .happy: return 4
            case .work: return 3
            case .normal: return 2
            case .sleep: return 1
            case .quiet: return 0
            }
        }
    }

    static let settle = 10.0
    static let minGap = 30.0
    static let swapGap = 120.0

    /// 默认帧的前缀：刚启动、桌面上的宠物都没有图标时显示它的静止帧
    private static let defaultPet = "k"

    private weak var button: NSStatusBarButton?
    private var images: [String: NSImage] = [:]
    /// 每只宠物（按图标前缀，"k" / "x"）的候选状态和它开始的时间（防抖用）
    private var pending: [String: (state: State, since: Double)] = [:]
    /// 每只宠物已经认定的状态
    private var settled: [String: State] = [:]
    private var shown: (pet: String, state: State)?
    private var lastChange = -Double.infinity
    private var lastSwap = -Double.infinity
    private var checkCountdown = 0.0
    private var animTimer: Timer?

    init(button: NSStatusBarButton?) {
        self.button = button
        show("\(Self.defaultPet)-\(State.normal.rawValue)")
        shown = (Self.defaultPet, .normal)
        settled[Self.defaultPet] = .normal
    }

    /// 主循环里每帧调用；内部每秒才真正看一次
    func tick(dt: Double, now: Double, pets: [Pet], world: WorldModel, quiet: Bool, unseen: Bool) {
        checkCountdown -= dt
        guard checkCountdown <= 0 else { return }
        checkCountdown = 1

        // 只有开会和安静模式算“安静”。全屏时菜单栏本来就藏起来了，锁屏、熄屏时也没人看，
        // 这些情况下照常按宠物的状态走（只是不播动画），免得图标老是灰着
        let ownerQuiet = quiet
        var raw: [String: State] = [:]
        for pet in pets {
            guard let p = pet.species.menuBarIcon else { continue }   // 没有图标的不参加值班
            let s = ownerQuiet ? .quiet : Self.classify(pet)
            if let old = raw[p], old.rank >= s.rank { continue }   // 同一物种有好几只：取动静大的
            raw[p] = s
        }
        if raw.isEmpty {
            // 桌面上一只都没有：保持原样。有宠物但都没有图标：回到默认帧，不停在已经走掉的那只的状态上
            if !pets.isEmpty { showDefault(now: now) }
            return
        }

        // 防抖：每只的新状态要持续 settle 秒才认定；安静立即生效
        for (p, s) in raw {
            if pending[p]?.state != s { pending[p] = (s, now) }
            if s == .quiet || now - pending[p]!.since >= Self.settle { settled[p] = s }
        }
        for p in settled.keys where raw[p] == nil { settled[p] = nil }   // 这只不在桌面上了

        // 值班：动静大的；一样大不换班
        guard let cur = shown else { return }
        var pet = cur.pet
        if settled[pet] == nil, let any = settled.keys.sorted().first { pet = any }
        // 别的几只里动静最大的（一样大按前缀排，结果固定）
        let others = settled.filter { $0.key != pet }
        if let other = others.min(by: { ($1.value.rank, $0.key) < ($0.value.rank, $1.key) })?.key, let o = settled[other], let c = settled[pet], o.rank > c.rank {
            pet = other
        }
        guard let state = settled[pet] else { return }
        if pet == cur.pet && state == cur.state { return }

        let forced = state == .quiet || settled[cur.pet] == nil
        if !forced {
            if now - lastChange < Self.minGap { return }          // 等到了再按当时的最新状态换（自然只记最后一个）
            if pet != cur.pet && now - lastSwap < Self.swapGap {
                // 换班太勤：先不换人；值班这只自己的状态变了照常换
                pet = cur.pet
                guard let s = settled[pet], s != cur.state else { return }
                apply(pet: pet, state: s, animate: !unseen, now: now)
                return
            }
        }
        apply(pet: pet, state: state, animate: !unseen && state != .quiet, now: now)
    }

    private func showDefault(now: Double) {
        pending = [:]
        settled = [:]
        guard let cur = shown, cur.pet != Self.defaultPet || cur.state != .normal else { return }
        apply(pet: Self.defaultPet, state: .normal, animate: false, now: now)
    }

    private func apply(pet: String, state: State, animate: Bool, now: Double) {
        guard let cur = shown else { return }
        let target = "\(pet)-\(state.rawValue)"
        var seq: [(String, Double)]
        if !animate {
            seq = [(target, 0)]
        } else if pet != cur.pet {
            let out = "\(cur.pet)-\(cur.state.rawValue)"
            seq = [("\(out)-dn3", 0.09), ("\(out)-dn6", 0.09), ("\(out)-dn9", 0.09), ("empty", 0.26),
                   ("\(target)-dn9", 0.09), ("\(target)-dn6", 0.09), ("\(target)-dn3", 0.09), ("\(target)-up1", 0.11),
                   (target, 0)]
        } else {
            seq = MenuBarIconFrames.anims[target] ?? [(target, 0)]
        }
        if pet != cur.pet { lastSwap = now }
        lastChange = now
        shown = (pet, state)
        play(seq)
    }

    private func play(_ seq: [(String, Double)]) {
        animTimer?.invalidate()
        animTimer = nil
        var i = 0
        func step() {
            let (name, hold) = seq[i]
            show(name)
            i += 1
            guard i < seq.count else { return }
            let t = Timer(timeInterval: hold, repeats: false) { _ in step() }
            RunLoop.main.add(t, forMode: .common)
            animTimer = t
        }
        step()
    }

    private func show(_ name: String) {
        button?.image = image(name)
    }

    // MARK: - 动作归类

    private static let sleepKeys: Set<String> = ["sleep", "sleepTogether"]
    private static let angryKeys: Set<String> = ["fight", "complain", "sulk", "provoke", "loud"]
    private static let workKeys: Set<String> = ["watchTyping", "doodle"]
    private static let happyKeys: Set<String> = ["stealFood", "kickIcon", "pushOff", "piggyback", "stack", "snowman", "care"]
    private static let sleepGestures: Set<String> = ["meditate"]
    private static let angryGestures: Set<String> = ["angry", "punch", "hurt", "sulk", "coverEars", "scared"]
    private static let workGestures: Set<String> = ["laptop", "desktop"]
    private static let happyGestures: Set<String> = ["dance", "guitar", "hula", "breakdance", "confetti", "cheer", "excited",
                                                     "laugh", "eat", "drink", "bathe"]

    static func classify(_ pet: Pet) -> State {
        if pet.isSleeping { return .sleep }
        if let g = pet.gesture?.name {
            if angryGestures.contains(g) { return .angry }
            if happyGestures.contains(g) { return .happy }
            if workGestures.contains(g) { return .work }
            if sleepGestures.contains(g) { return .sleep }
        }
        if let k = pet.brain.current?.key {
            if sleepKeys.contains(k) { return .sleep }
            if angryKeys.contains(k) { return .angry }
            if workKeys.contains(k) { return .work }
            if happyKeys.contains(k) { return .happy }
        }
        return .normal
    }

    // MARK: - 帧 → 模板图

    private func image(_ name: String) -> NSImage? {
        if let im = images[name] { return im }
        guard let data = MenuBarIconFrames.frames[name] else { return nil }
        let w = MenuBarIconFrames.width, h = MenuBarIconFrames.height
        let alpha: [UInt8] = data.utf8.map { c in
            let v = Int(c) - 48
            return v <= 0 ? 0 : v >= 9 ? 255 : UInt8(v * 255 / 10)
        }
        // 宠物是从格子底边探头的，身体压在 18pt 的下半截，按 18pt 居中会显得比别的图标低。
        // 底下补 4pt 透明，整体往上挪 2pt，身体就落在菜单栏中线附近（所有帧都一样补，换帧不会跳）
        let pad = 4, fh = h + pad
        let im = NSImage(size: NSSize(width: w, height: fh))
        for scale in [1, 2] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: fh * scale,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: w * scale * 4, bitsPerPixel: 32),
                  let buf = rep.bitmapData else { continue }
            for y in 0..<(fh * scale) {
                for x in 0..<(w * scale) {
                    let a = y / scale < h ? alpha[(y / scale) * w + x / scale] : 0
                    let o = (y * w * scale + x) * 4
                    buf[o] = 0; buf[o + 1] = 0; buf[o + 2] = 0; buf[o + 3] = a   // 预乘：黑色 RGB 恒为 0
                }
            }
            rep.size = NSSize(width: w, height: fh)
            im.addRepresentation(rep)
        }
        im.isTemplate = true
        im.accessibilityDescription = "Maclings"
        images[name] = im
        return im
    }
}
