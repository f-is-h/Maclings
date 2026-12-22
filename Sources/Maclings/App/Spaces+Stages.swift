import AppKit

// 多桌面的舞台窗口：探身子的时候，两边的半个身子画在各自空间的舞台窗口里

extension Spaces {
    // MARK: 舞台窗口

    func stageKey(_ space: Int, _ p: Pet) -> String { "\(space)|\(p.id.uuidString)" }

    /// 在当前空间上给每只宠物备好舞台窗口（窗口只能在你所在的空间上创建）
    func prepareStages() {
        guard enabled, let c = current else { return }
        for p in pets() where p.isAlive && stages[stageKey(c, p)] == nil {
            stages[stageKey(c, p)] = makeStage(for: p)
        }
        // 收起后又叫回来的宠物是新对象、id 不变：各个空间上沿用的旧舞台还指着旧对象，改指新的
        // （别的空间上的舞台没法在这里重建，窗口只能建在当前空间）
        for p in pets() where p.isAlive {
            let suffix = "|\(p.id.uuidString)"
            for (k, s) in stages where k.hasSuffix(suffix) {
                if let v = s.contentView as? PetView, v.pet !== p { v.pet = p }
            }
        }
        // 已经不存在的空间、已经收起来的宠物：关掉它们的舞台
        let alive = Set(pets().filter(\.isAlive).map(\.id.uuidString))
        for (k, s) in stages {
            let parts = k.split(separator: "|")
            guard parts.count == 2 else { continue }
            let goneSpace = !order.isEmpty && Int(parts[0]).map { !order.contains($0) } == true
            if goneSpace || !alive.contains(String(parts[1])) {
                s.orderOut(nil)
                s.close()
                stages[k] = nil
            }
        }
    }

    func makeStage(for p: Pet) -> PetPanel {
        let f = p.panel.frame
        let s = PetPanel(size: f.size)
        s.setFrame(f, display: false)
        // 不接收鼠标：探身子的时候点不到、拎不起来（拎起来会和"退回原来的桌面"打架）
        s.ignoresMouseEvents = true
        // 不在所有桌面显示：只属于创建时所在的空间，切换动画里跟着那个空间滑动
        s.collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary]
        s.isReleasedWhenClosed = false
        let v = PetView(frame: CGRect(origin: .zero, size: f.size))
        v.autoresizingMask = [.width, .height]
        v.pet = p
        s.contentView = v
        s.alphaValue = 0
        // 一直摆在那个空间上（用透明度显示隐藏）：收起来再摆出来会跑到你当时所在的空间
        s.orderFrontRegardless()
        return s
    }

    func hideStage(of p: Pet, on space: Int) {
        if let s = stages[stageKey(space, p)], s.alphaValue != 0 { s.alphaValue = 0 }
    }

    func hideStages(of p: Pet) {
        let suffix = "|\(p.id.uuidString)"
        for (k, s) in stages where k.hasSuffix(suffix) && s.alphaValue != 0 { s.alphaValue = 0 }
    }

    /// 每帧：把探身子的宠物画到两边的舞台上
    func syncStages() {
        guard !crossings.isEmpty else { return }
        crossings.removeAll { $0.pet == nil }
        for c in crossings {
            guard let p = c.pet else { continue }
            let f = p.panel.frame
            if let s = stages[stageKey(c.here, p)] { show(s, at: f) }
            if let h = c.home, let s = stages[stageKey(h, p)] { show(s, at: f.offsetBy(dx: c.offset, dy: 0)) }
        }
    }

    private func show(_ s: PetPanel, at f: CGRect) {
        if s.frame != f { s.setFrame(f, display: false) }
        if s.alphaValue != 1 { s.alphaValue = 1 }
        s.contentView?.needsDisplay = true
    }
}
