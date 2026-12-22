#if DEBUG
import Foundation

/// 调试模式：MACLINGS_REGISTRY_DUMP=1 把注册表里每个物种的数据打印成文字（性格、权重、声线、会的整段动作和每个动作的
/// 名字、档位、是否安静 / 吵……），然后退出。scripts/verify.sh 把它和基线比：整理物种定义、动作目录时，
/// 只要这份文字没变，行为层看到的东西就没变。界面语言跟 MACLINGS_LANG 走，三种语言各导一份。
enum RegistryDump {
    /// MACLINGS_FROZEN_IDS=1：打印存进用户档案的标识符（物种 id、动作名、里程碑 key、装饰名……），一行一个。
    /// scripts/verify.sh 拿它和仓库里的 scripts/fixtures/frozen-identifiers.txt 比：
    /// 这些名字只能加、不能改也不能删，改了旧档案里对应的记录就对不上了。
    static func dumpFrozenIfRequested() -> Bool {
        guard DevEnv.has("MACLINGS_FROZEN_IDS") else { return false }
        for s in SpeciesRegistry.all { print("species \(s.id)") }
        for i in Intent.allCases { print("gesture \(i.rawValue)") }
        let specials = Set(SpeciesRegistry.all.flatMap { s in
            s.renderer.gestures.keys.compactMap { g -> String? in
                if case .special(let n) = g { return n }
                return nil
            }
        })
        for n in specials.sorted() { print("gesture \(n)") }
        for k in MilestoneBook.allKeys { print("milestone \(k)") }
        for d in HomeDecor.allCases { print("decor \(d.rawValue)") }
        for f in FallGear.allCases { print("fallGear \(f.rawValue)") }
        for sc in Script.allCases { print("script \(sc.rawValue)") }
        return true
    }

    static func runIfRequested() -> Bool {
        if dumpFrozenIfRequested() { return true }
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
                let info = GestureCatalog.info(g)
                print("  gesture \(n) [\(kind)] \(d.lowerBound)...\(d.upperBound) name=\(info.name) tier=\(info.effectiveTier.label)"
                      + " idle=\(idle.contains(n)) calm=\(info.calm) noisy=\(info.noisy)")
            }
        }
        // 所有通用意图的名字（不管有没有物种会）
        for i in Intent.allCases { print("intent \(i.rawValue) name=\(i.info.name) idleFlourish=\(i.idleFlourish)") }
        return true
    }
}

/// 调试模式：MACLINGS_REGISTRY_TEST=1 检查注册表里按名字对应的东西有没有写漏、写重、写错，有问题退出码 1。
/// 这些都是字符串，编译器查不出来。scripts/verify.sh 会跑。
enum RegistryTest {
    /// nil = 没要求跑；否则是退出码
    static func runIfRequested() -> Int32? {
        guard DevEnv.has("MACLINGS_REGISTRY_TEST") else { return nil }
        let problems = findProblems(SpeciesRegistry.all)
        for p in problems { print("  失败 \(p)") }
        print(problems.isEmpty ? "注册表自检：通过" : "注册表自检：\(problems.count) 个问题")
        return problems.isEmpty ? 0 : 1
    }

    private static func findProblems(_ all: [PetSpecies]) -> [String] {
        var out: [String] = []

        // 目录本身：特写名不和意图撞，不重复登记，三种语言的名字都写了
        var owners: [String: (owner: String, info: GestureInfo)] = [:]
        let tables = [("共用表", GestureCatalog.shared)] + all.map { ($0.id, $0.specials) }
        for (owner, table) in tables {
            for (name, info) in table.sorted(by: { $0.key < $1.key }) {
                if Intent(rawValue: name) != nil { out.append("\(owner)：特写 \(name) 和通用意图重名") }
                if info.lacksName { out.append("\(owner)：特写 \(name) 的三语名字没写全") }
                guard let first = owners[name] else { owners[name] = (owner, info); continue }
                if first.owner == "共用表" {
                    out.append("\(owner)：特写 \(name) 在共用表里已经有了，删掉一处")
                } else if first.info != info {
                    out.append("\(owner)：特写 \(name) 和 \(first.owner) 里定义得不一样，挪到共用表")
                }
            }
        }
        for i in Intent.allCases where i.info.lacksName { out.append("通用意图 \(i.rawValue) 的三语名字没写全") }

        for s in all {
            // 会做的特写都要在目录里
            let names = s.renderer.gestures.keys.compactMap { g -> String? in
                if case .special(let n) = g { return n }
                return nil
            }
            for n in names.sorted() where owners[n] == nil {
                out.append("\(s.id)：绘制器会做特写 \(n)，但动作目录里没有（写进这个物种的 specials 或 GestureCatalog.shared）")
            }
            // 性格权重里的名字要对得上。不带这两个前缀的是行为 key，不在这里查
            for key in s.personality.weights.keys.sorted() {
                if key.hasPrefix("gesture.") {
                    let n = String(key.dropFirst("gesture.".count))
                    if Intent(rawValue: n) == nil && owners[n] == nil { out.append("\(s.id)：性格权重 \(key) 没有对应的动作") }
                } else if key.hasPrefix("decor.") {
                    let n = String(key.dropFirst("decor.".count))
                    if HomeDecor(rawValue: n) == nil { out.append("\(s.id)：性格权重 \(key) 没有对应的装饰") }
                }
            }
        }
        return out
    }
}

private extension GestureInfo {
    var lacksName: Bool { zh.isEmpty || en.isEmpty || ja.isEmpty }
}
#endif
