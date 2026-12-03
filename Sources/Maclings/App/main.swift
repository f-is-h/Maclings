import AppKit

// 调试模式：各自画完 / 跑完就退出，不启动宠物，也不读写长期记忆
if Snapshot.renderIfRequested() { exit(0) }
if SoundExport.runIfRequested() { exit(0) }
if LanguageSelfTest.runIfRequested() { exit(0) }
if MemorySelfTest.runIfRequested() { exit(0) }
if Probe.runIfRequested() { exit(0) }

// 0.3.0 从 Bytelings 改名：第一次启动时把旧数据和偏好复制过来（旧的保留，不覆盖新的）
LegacyMigration.migrateDefaultsIfNeeded()
if ProcessInfo.processInfo.environment["MACLINGS_DATA_DIR"] == nil {
    LegacyMigration.migrateDataIfNeeded(to: MemoryStore.defaultRoot())
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
