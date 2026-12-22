import AppKit

#if DEBUG
// 调试模式：各自画完 / 跑完就退出，不启动宠物，也不读写长期记忆（只在 debug 编译里有）
if Snapshot.renderIfRequested() { exit(0) }
if SoundExport.runIfRequested() { exit(0) }
if LanguageSelfTest.runIfRequested() { exit(0) }
if MemorySelfTest.runIfRequested() { exit(0) }
if Probe.runIfRequested() { exit(0) }
if GestureStats.runIfRequested() { exit(0) }
if RegistryDump.runIfRequested() { exit(0) }
if let code = RegistryTest.runIfRequested() { exit(code) }
#endif

// 0.3.0 从 Bytelings 改名：第一次启动时把旧数据和偏好复制过来（旧的保留，不覆盖新的）
LegacyMigration.migrateDefaultsIfNeeded()
// 用 MACLINGS_DATA_DIR 指向临时目录测试时（只在 debug 编译里认）不搬数据
#if DEBUG
let customDataDir = DevEnv.has("MACLINGS_DATA_DIR")
#else
let customDataDir = false
#endif
if !customDataDir {
    LegacyMigration.migrateDataIfNeeded(to: MemoryStore.defaultRoot())
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
