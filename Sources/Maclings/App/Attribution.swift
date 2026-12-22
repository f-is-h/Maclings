/// 关于面板里的归属说明：角色名和所有者来自注册表（`PetSpecies.displayName`、`owner`），这里只管拼句子
enum Attribution {
    /// characters 按注册表的顺序；公司数按不同的所有者算（两个角色可以属于同一家）。一个都没有时是空的
    static func text(_ characters: [(name: String, owner: String)]) -> String {
        guard !characters.isEmpty else { return "" }
        let companies = Set(characters.map(\.owner)).count
        return L(zh(characters, companies), en(characters, companies), ja(characters, companies))
    }

    private static func zh(_ c: [(name: String, owner: String)], _ companies: Int) -> String {
        let list = c.map { "\($0.name) 属于 \($0.owner)" }.joined(separator: "，")
        let who = companies == 1 ? "这家公司" : companies == 2 ? "两家公司都" : "这几家公司都"
        return "粉丝作品。\(list)，本项目和\(who)没有关系。"
    }

    private static func en(_ c: [(name: String, owner: String)], _ companies: Int) -> String {
        let parts = c.map { "\($0.name) belongs to \($0.owner)" }
        // 两项用 and，三项起用逗号加 ", and"
        let list = parts.count <= 2 ? parts.joined(separator: " and ")
            : parts.dropLast().joined(separator: ", ") + ", and " + parts[parts.count - 1]
        let who = companies == 1 ? "the company" : companies == 2 ? "either company" : "any of these companies"
        return "A fan project. \(list). Not affiliated with \(who)."
    }

    private static func ja(_ c: [(name: String, owner: String)], _ companies: Int) -> String {
        let list = c.map { "\($0.name) は \($0.owner)" }.joined(separator: "、")
        let who = companies == 1 ? "同社と" : companies == 2 ? "両社と" : "いずれの会社とも"
        return "ファン作品です。\(list) のキャラクターで、本プロジェクトは\(who)関係ありません。"
    }
}
