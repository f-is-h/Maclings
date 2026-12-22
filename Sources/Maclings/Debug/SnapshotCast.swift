#if DEBUG
import Foundation

/// 需要一对宠物的快照由谁主演（只在 debug 编译里有）。
/// 默认是注册表的前两只；`MACLINGS_SNAPSHOT_CAST=a,b`（物种 id，Clawd 的 id 是 claude）换成任意一对，只写一个就两个位置都用它。
/// 对 `MACLINGS_SNAPSHOT_SET=scenes / creation / home / peek / tiredpuff / pixelwalk` 和 `MACLINGS_SNAPSHOT_LOOK` 有效。
enum SnapshotCast {
    /// 两个位置上的物种。注册表里只有一个物种时两个位置都是它
    static let pair: (first: PetSpecies, second: PetSpecies) = {
        let cast = requested ?? Array(SpeciesRegistry.all.prefix(2))
        return (cast[0], cast[cast.count - 1])
    }()

    /// 测像素感用的物种：主演里第一个 `renderer.pixelated` 的（矢量画的），都不是就取第一只
    static var pixelated: PetSpecies {
        [pair.first, pair.second].first { $0.renderer.pixelated } ?? pair.first
    }

    /// 环境变量里点的主演；没写、个数不对或有不认识的 id 就不算（后两种会提示一句）
    private static var requested: [PetSpecies]? {
        guard let v = DevEnv["MACLINGS_SNAPSHOT_CAST"], !v.isEmpty else { return nil }
        let ids = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let found = ids.compactMap { SpeciesRegistry.species(id: $0) }
        guard (1...2).contains(ids.count), found.count == ids.count else {
            print("MACLINGS_SNAPSHOT_CAST=\(v) 不对，改用默认主演。要写一到两个物种 id，现有：" + SpeciesRegistry.all.map(\.id).joined(separator: "、"))
            return nil
        }
        return found
    }
}
#endif
