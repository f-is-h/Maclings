#if DEBUG
import CoreGraphics

/// 0.2.0 新增的姿态、意图、道具和对话气泡，给快照模式 DESKPETS_SNAPSHOT_SET=v2 用。
/// 绘制器和道具层的修改都要在这张图上检查。
enum SnapshotV2 {
    static var poses: [(String, PetPose)] {
        var out: [(String, PetPose)] = []
        func add(_ name: String, _ f: (inout PetPose) -> Void) {
            var p = PetPose()
            p.time = 0.7
            f(&p)
            out.append((name, p))
        }

        // 被动站姿 + 新站姿
        add("stand") { _ in }
        add("dragged") { $0.stance = .dragged; $0.dragged = true; $0.grounded = false; $0.dangle = 1 }
        add("air") { $0.stance = .air; $0.grounded = false; $0.velocity = CGVector(dx: 80, dy: -300); $0.dangle = 1 }
        add("carried") { $0.stance = .carried; $0.grounded = false; $0.dangle = 1 }
        add("carrying") { $0.stance = .carrying; $0.armRaise = 1 }
        add("sit") { $0.stance = .sit }
        add("sit+sleep") { $0.stance = .sit; $0.expression = .sleeping; $0.props.nightcap = true }
        add("floating") { $0.stance = .floating; $0.grounded = false; $0.dangle = 1; $0.props.snotBubble = 34 }

        // 每个通用意图（做到一半的样子）
        for i in Intent.allCases {
            add(i.rawValue) { $0.gesture = .intent(i); $0.gestureTime = 0.5; $0.gestureDuration = 2 }
        }

        // 道具
        add("snot small") { $0.expression = .sleeping; $0.props.snotBubble = 8 }
        add("snot big") { $0.expression = .sleeping; $0.props.snotBubble = 26 }
        add("dirty") { $0.props.dirt = 0.9 }
        add("injured") { $0.props.injury = 1; $0.expression = .sleepy }
        for k in 0..<4 {
            add("food \(k)") { $0.gesture = .intent(.eat); $0.gestureTime = 0.3; $0.gestureDuration = 2; $0.props.held = .food(k) }
        }
        add("water") { $0.gesture = .intent(.drink); $0.gestureTime = 0.3; $0.gestureDuration = 2; $0.props.held = .water }
        add("bath") { $0.gesture = .intent(.bathe); $0.gestureTime = 0.5; $0.gestureDuration = 3; $0.props.bathFoam = 1 }
        add("wet") { $0.gesture = .intent(.shakeDry); $0.gestureTime = 0.3; $0.gestureDuration = 1; $0.props.wet = 1 }
        add("anger") { $0.gesture = .intent(.angry); $0.gestureTime = 0.4; $0.gestureDuration = 2; $0.props.anger = 1 }
        add("fight cloud") { $0.props.fightCloud = 1; $0.props.fightCloudDX = 30 }

        // 对话气泡
        add("say binary") {
            let b = Language.encode(Utterance(act: .greet, topic: .play, mood: 2, intensity: 1))
            $0.speech = SpeechState(text: Language.write(b, in: .binary), shown: 99, age: 1, mood: 2)
        }
        add("say morse") {
            let b = Language.encode(Utterance(act: .invite, topic: .hideAndSeek, mood: 1, intensity: 1))
            $0.speech = SpeechState(text: Language.write(b, in: .morse), shown: 99, age: 1, mood: 1)
        }
        add("say base64") {
            let b = Language.encode(Utterance(act: .complain, topic: .food, mood: -1, intensity: 2))
            $0.speech = SpeechState(text: Language.write(b, in: .base64), shown: 99, age: 1, mood: -1)
        }
        add("say angry") {
            let b = Language.encode(Utterance(act: .insult, topic: .fight, mood: -3, intensity: 3))
            $0.speech = SpeechState(text: Language.write(b, in: .binary), shown: 99, age: 1, mood: -3)
            $0.props.anger = 1
        }
        return out
    }
}
#endif
