import Foundation

/// 物种注册表。加一个物种：在 Species/<名字>/ 下写好绘制器和 <名字>Species.swift（`extension SpeciesRegistry { static let … }`），
/// 再把它加进下面的 `all`。行为层只通过这张表和 `PetSpecies` 认识物种，不判断具体是哪一个。
enum SpeciesRegistry {
    static let all: [PetSpecies] = [clawd, codex]

    static func species(id: String) -> PetSpecies? { all.first { $0.id == id } }
}
