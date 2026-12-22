/// 动作目录：按动作查它的名字、档位、安静 / 吵（`GestureInfo`）。
/// 查找顺序：通用意图 → 好几个物种都会的特写（`shared`）→ 各物种自己声明的特写（`PetSpecies.specials`）→ 兜底。
/// 有没有漏登记、重复登记由 `MACLINGS_REGISTRY_TEST=1` 检查（scripts/verify.sh 会跑）。
enum GestureCatalog {
    /// 不止一个物种会的特写。只有一个物种会的写在那个物种的 `specials` 里
    static let shared: [String: GestureInfo] = [
        "laptop": GestureInfo("敲笔记本", "Type on laptop", "ノートPCをカタカタ", tier: .common, calm: true),
        "guitar": GestureInfo("弹电吉他", "Play electric guitar", "エレキギターをひく", tier: .legendary, noisy: true),
    ]

    /// 全部特写（共用的优先；同名重复由自检报出来）
    private static let specials: [String: GestureInfo] = SpeciesRegistry.all.reduce(into: shared) { all, species in
        all.merge(species.specials) { first, _ in first }
    }

    static func info(_ gesture: Gesture) -> GestureInfo {
        switch gesture {
        case .intent(let i): return i.info
        // 按名字完整地查：成长档案只存了名字，会把意图名也包成 .special 来问
        case .special(let name): return info(named: name)
        }
    }

    /// 按名字查（意图的 rawValue 或特写名）。没登记的：名字就是原始 key、没定档
    static func info(named name: String) -> GestureInfo {
        registered(name) ?? GestureInfo(name, name, name)
    }

    /// 只查登记过的，没有就是 nil
    static func registered(_ name: String) -> GestureInfo? {
        Intent(rawValue: name)?.info ?? specials[name]
    }
}
