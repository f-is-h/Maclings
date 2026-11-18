import AppKit

// 调试模式：各自画完 / 跑完就退出，不启动宠物，也不读写长期记忆
if Snapshot.renderIfRequested() { exit(0) }
if SoundExport.runIfRequested() { exit(0) }
if LanguageSelfTest.runIfRequested() { exit(0) }
if MemorySelfTest.runIfRequested() { exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
