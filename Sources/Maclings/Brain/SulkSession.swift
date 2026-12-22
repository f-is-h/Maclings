import CoreGraphics
import Foundation

// 打完架之后的生闷气

// MARK: - 生闷气（背对背，偶尔偷看）

final class SulkSession: PairSession {
    private var duration = Double.random(in: 14...26)
    private var peekTimer: [ObjectIdentifier: Double] = [:]
    private var peekingUntil: [ObjectIdentifier: Double] = [:]
    private var started = false

    override func step(_ ctx: BrainContext, dt: Double) {
        guard let a, let b else { end(); return }
        if !started {
            started = true
            for p in [a, b] {
                peekTimer[ObjectIdentifier(p)] = .random(in: 2.5...6)
                p.sound(.sulk, intensity: 0.5)
            }
        }
        for (p, q) in [(a, b), (b, a)] {
            let id = ObjectIdentifier(p)
            // 背对着对方
            p.facingOverride = q.pos.x >= p.pos.x ? -1 : 1
            p.lookOverride = nil
            let peeking = (peekingUntil[id] ?? 0) > age
            if !peeking && (p.gesture == nil || p.gestureDone) {
                p.playGesture(.intent(.sulk))
            }
            peekTimer[id, default: 4] -= dt
            if peekTimer[id]! <= 0 && !peeking {
                peekTimer[id] = .random(in: 3...7)
                peekingUntil[id] = age + 1.1
                p.playGesture(.intent(.peekBack))
                // 两只同时偷看：被抓到了，赶紧转回去
                let qid = ObjectIdentifier(q)
                if (peekingUntil[qid] ?? 0) > age {
                    p.sound(.sulk, intensity: 0.7)
                    q.sound(.sulk, intensity: 0.7)
                    peekingUntil[id] = age + 0.3
                    peekingUntil[qid] = age + 0.3
                    p.playGesture(.intent(.sulk))
                    q.playGesture(.intent(.sulk))
                }
            }
        }
        if age > duration {
            end()
            // 脾气小、好感高的那只先开口；两只都还气着，就各走各的（不然一开口又吵起来）
            func softness(_ p: Pet, _ q: Pet) -> Double {
                let m = Social.mind(ctx, of: p, toward: q)
                return m.affinity - m.grudge * 0.5 - m.temper + .random(in: -0.3...0.3)
            }
            let (sa, sb) = (softness(a, b), softness(b, a))
            let (first, second) = sa >= sb ? (a, b) : (b, a)
            let talk = min(0.9, max(0.15, 0.6 + max(sa, sb)))
            if Double.random(in: 0...1) < talk {
                ChatSession(first, second, context: .afterFight).begin(key: "chat", ctx)
            } else {
                if Brain.logging { print("    生完闷气还是不想说话：各走各的"); fflush(stdout) }
                Social.coolOff(first, second, ctx)
            }
        }
    }
}
