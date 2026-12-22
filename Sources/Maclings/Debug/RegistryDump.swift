#if DEBUG
import Foundation

/// 调试模式：MACLINGS_REGISTRY_DUMP=1 把注册表里每个物种的数据打印成文字（性格、权重、声线、会的整段动作和每个动作的
/// 名字、档位、是否安静 / 吵……），然后退出。scripts/verify.sh 把它和基线比：整理物种定义、动作目录时，
/// 只要这份文字没变，行为层看到的东西就没变。界面语言跟 MACLINGS_LANG 走，三种语言各导一份。
enum RegistryDump {
    static func runIfRequested() -> Bool {
        guard DevEnv.has("MACLINGS_REGISTRY_DUMP") else { return false }
        for s in SpeciesRegistry.all {
            print("== \(s.id) / \(s.displayName)")
            print("metrics: \(s.metrics)")
            let p = s.personality
            print("personality: walk=\(p.walkSpeed) curiosity=\(p.curiosity) playful=\(p.playfulness) social=\(p.sociability) adventurous=\(p.adventurousness) sleepy=\(p.sleepiness)")
            for (k, v) in p.weights.sorted(by: { $0.key < $1.key }) { print("  weight \(k) = \(v)") }
            print("voice: \(s.voice)")
            print("script: \(s.script.rawValue)")
            print("style: \(s.renderer.style) pixelated=\(s.renderer.pixelated)")
            print("fallGears: \(s.renderer.fallGears.map(\.rawValue).joined(separator: ","))")
            let idle = Set(Behaviors.idleGestures(s.renderer.gestures).map(\.name))
            for (g, d) in s.renderer.gestures.sorted(by: { $0.key.name < $1.key.name }) {
                let kind: String
                switch g {
                case .intent: kind = "intent"
                case .special: kind = "special"
                }
                let n = g.name
                print("  gesture \(n) [\(kind)] \(d.lowerBound)...\(d.upperBound) name=\(g.displayName) tier=\(GestureRarity.tier(of: n).label)"
                      + " idle=\(idle.contains(n)) calm=\(GestureRarity.calm.contains(n)) noisy=\(GestureRarity.noisy.contains(n))")
            }
        }
        // 所有通用意图的名字（不管有没有物种会）
        for i in Intent.allCases { print("intent \(i.rawValue) name=\(Gesture.intent(i).displayName) idleFlourish=\(i.idleFlourish)") }
        return true
    }
}
#endif
