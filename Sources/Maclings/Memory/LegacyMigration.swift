import Foundation

/// 从旧名字 Bytelings 搬家到 Maclings（0.3.0 改名）。
///
/// 只复制、不删除：旧目录和旧偏好原样留着，新位置已经有东西就什么都不做（绝不覆盖）。
/// debug 编译里用 `MACLINGS_DATA_DIR` 指定数据目录时（开发测试）不搬数据。
enum LegacyMigration {
    static let oldDirName = "Bytelings"
    /// 旧偏好所在的域：改名前的 Bytelings，和改名后短暂用过的 io.github.f-is-h.Maclings（新的优先）
    static let oldDefaultsDomains = ["io.github.f-is-h.Maclings", "io.github.f-is-h.Bytelings"]
    /// 要搬过来的偏好设置
    static let defaultsKeys = ["soundEnabled", "soundVolume", StageCalibrator.enabledKey]

    /// 新数据目录还不存在、旧的存在：把旧目录整个复制过来
    static func migrateDataIfNeeded(to newRoot: URL) {
        let fm = FileManager.default
        let old = newRoot.deletingLastPathComponent().appendingPathComponent(oldDirName, isDirectory: true)
        guard !fm.fileExists(atPath: newRoot.path), fm.fileExists(atPath: old.path) else { return }
        do {
            try fm.copyItem(at: old, to: newRoot)
            print("已把旧数据从 \(old.path) 复制到 \(newRoot.path)（旧目录保留）")
        } catch {
            // 复制了一半：删掉不完整的新目录，下次启动再试；旧目录没动
            try? fm.removeItem(at: newRoot)
            print("搬旧数据失败：\(error)")
        }
    }

    /// 新偏好里没有的键，从旧域里抄过来
    static func migrateDefaultsIfNeeded() {
        let d = UserDefaults.standard
        for domain in oldDefaultsDomains {
            guard let old = UserDefaults(suiteName: domain) else { continue }
            for k in defaultsKeys where d.object(forKey: k) == nil {
                if let v = old.object(forKey: k) { d.set(v, forKey: k) }
            }
        }
    }
}
