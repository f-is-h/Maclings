import CoreGraphics
import Foundation

// 模仿：一只做动作，另一只照着学

// MARK: - 模仿

final class ImitateSession: PairSession {
    private var round = 0
    private var rounds = Int.random(in: 2...3)
    private enum Phase { case show, copy(Gesture?), react(until: Double) }
    private var phase: Phase = .show
    private var shown: Gesture?

    init(imitator: Pet, model: Pet) { super.init(model, imitator) }

    /// a 是被模仿的，b 是学的
    override func step(_ ctx: BrainContext, dt: Double) {
        guard let model = a, let copier = b else { end(); return }
        Social.face(model, copier)
        Social.face(copier, model)
        switch phase {
        case .show:
            if model.gesture == nil || model.gestureDone {
                // 冷却档（少见 / 稀有 / 传说）不拿来模仿，其余按档位基础权重挑（GestureRarity）
                let options = model.species.renderer.gestures.keys.filter {
                    if case .intent(let i) = $0 { return i.idleFlourish || i == .laugh || i == .angry || i == .stretch }
                    return true
                }.filter { !GestureCatalog.info($0).effectiveTier.hasCooldown }.sorted { $0.name < $1.name }
                shown = GestureRarity.weightedPick(options)
                if let g = shown { model.playGesture(g) } else { model.hop(vy: 300, vx: 0) }
                phase = .copy(shown)
            }
        case .copy(let g):
            if model.gesture == nil || model.gestureDone {
                // 会就照做，不会就乱学一个
                var attempt = g
                if let g, copier.species.renderer.gestures[g] == nil || Double.random(in: 0...1) < 0.25 {
                    // 乱学一个（不挑《创造亚当》那两个：要两只配合、还要摆很久；也不挑冷却档的，吉他、霹雳舞不会漏进来）
                    let wild = copier.species.renderer.gestures.keys.filter {
                        $0 != g && !CreationSession.gestures.contains($0) && !GestureCatalog.info($0).effectiveTier.hasCooldown
                    }.sorted { $0.name < $1.name }
                    attempt = GestureRarity.weightedPick(wild)
                }
                if let x = attempt { copier.playGesture(x) } else { copier.hop(vy: 300, vx: 0) }
                copier.remember(.imitated(model.id))
                phase = .react(until: age + max(1.5, copier.gestureDuration))
                shownMatched = attempt == g
            }
        case .react(let until):
            if age > until {
                if shownMatched {
                    model.playGesture(.intent(.cheer))
                    model.spawnHearts(1)
                } else {
                    // 学得不像：笑出声
                    model.playGesture(.intent(.laugh))
                    model.sound(.laugh)
                    copier.playGesture(.intent(.facepalm))
                }
                round += 1
                if round >= rounds {
                    Social.updateRelationship(ctx, model, copier) { $0.affinity += 0.03 }
                    end()
                } else {
                    phase = .show
                }
            }
        }
    }

    private var shownMatched = false
}
