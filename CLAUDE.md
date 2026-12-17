# Maclings

macOS 桌面宠物（Swift，macOS 14+，SwiftPM，唯一的第三方依赖是自动更新用的 Sparkle）。没有实用功能，只负责可爱和调皮。
完整的架构、扩展步骤、参数和踩坑记录见 `docs/DEVELOPMENT.md`，动手前先读相关章节。

## 约定

- 代码注释、文档、提交信息用简体中文。
- **行为和外形分开**：行为层只产出 `PetPose`，绘制器只读 `PetPose`。不要在绘制器里改状态，也不要在行为里写死某个物种的画法。
- 整段动作 `Gesture` 分两类：`.intent(Intent)` 是行为层按含义调用的通用意图（挥手、出拳、吃东西……）；`.special("名字")` 是物种独有的特写（草裙舞、敲电脑……）。绘制器在 `gestures` 里声明会哪些，行为层通过 `pet.playGesture` 调用，并处理"这个物种不会"的情况。
- 被动状态（`Stance` 里的 dragged / air / carried / floating）是用户或同伴强加的，每个物种都必须能画。
- 道具、对话气泡、被背的同伴都按挂载点 `PetAnchors` 放，不要在道具代码里判断物种。
- 界面三种语言（简体中文、英文、日文，1.0.0）：用户能看到的文字一律写成 `L("中文", "English", "日本語")`（`Core/L10n.swift`），三种都要写；翻译器台词在 `Social/Phrasebook.swift`（中文）、`PhrasebookEN.swift`、`PhrasebookJA.swift`，结构一一对应。运行日志和调试文案只写中文。调试时 `MACLINGS_LANG=en` / `ja` 临时切换语言。
- 不让用户直接给宠物下命令：直接触发行为的入口（"表演"菜单、"摸摸头""去睡觉吧"之类）只在调试模式出现，用 `#if DEBUG` 包住，不要用运行时的 `if DebugMode.enabled`（那样菜单文字还会进发布的二进制）。照顾类（喂食、喂水、洗澡）和查看类（档案、日记、翻译器）可以正常给。
- 调试模式只看编译配置：debug 编译恒开，release 编译恒关，没有运行时开关。开发用的 `MACLINGS_` 环境变量一律通过 `DevEnv` 读（只在 `#if DEBUG` 下存在），新加的读取处也要包在 `#if DEBUG` 里，只给调试用的整个文件也包起来；release 编译不过就说明漏了。
- 性格差异用 `Personality.weights` 表达（`"行为key"` 或 `"gesture.<名字>"`），不要在行为里判断物种。
- `Sources/Maclings/Species/Clawd/ClawdSprites.swift` 是生成文件，**不要手改**，用 `python3 scripts/extract-clawd.py` 重新生成。
- `Sources/Maclings/UI/MenuBarIconFrames.swift`（菜单栏图标帧）是生成文件，**不要手改**，改 `scripts/menubar-icon.py` 后重新运行；样张和对比页输出到 `build/menubar/`。
- Clawd 的原版 25 套动画保持逐像素一致（不缩放、不任意角度旋转），选帧参数照搬原版游戏。原版没有的新姿势用方块部件按同样的格子拼；贴墙、倒挂允许 90° / 180° 旋转；挤压按整格变化。
- Codex 是矢量重画，帧序和每帧时长照搬 ChatGPT 原版。显示时加像素感（`PixelArt`，画到低分辨率再最近邻放大），画法照常写矢量，不要手画像素。例外是走路：按走过的距离迈步、着地的脚钉在地上（原版按时间放会滑步），见 `docs/DEVELOPMENT.md` 7.2。

## 长期记忆

- 数据在 `~/Library/Application Support/Maclings/`，是用户的宠物成长记录，**不要删除或覆盖**。
- 开发测试时用环境变量 `MACLINGS_DATA_DIR` 指向临时目录。快照、动画总览等调试模式不读写数据。
- **所有 `MACLINGS_` 环境变量只对 debug 版有效**（`.build/debug/Maclings`、`MACLINGS_CONFIG=debug scripts/build.sh`）。release 版（`scripts/build.sh` 默认）不认，加了快照变量也会当普通启动、写正式数据目录。

## 构建与验证

在 Claude Code 里：`swift build` 要加 `--disable-sandbox`；运行 App、`pkill`、探针都要在沙盒外跑。

```bash
swift build --disable-sandbox                                   # 编译
swift build -c release --disable-sandbox                        # 发布配置编译（检查 #if DEBUG 有没有包错）
MACLINGS_SNAPSHOT=$TMPDIR/s.png .build/debug/Maclings           # 姿态快照，改外形后必看（只有 debug 版有）
scripts/build.sh                                                # 打包到 build/Maclings.app
scripts/install.sh                                              # 打包、装到 /Applications 并重启（日常用这个，系统权限认这一份）
pkill -x Maclings                                               # 停掉旧进程
build/Maclings.app/Contents/MacOS/Maclings                      # 启动（后台运行）
MACLINGS_LOG=1 build/Maclings.app/Contents/MacOS/Maclings       # 带行为日志启动（要 MACLINGS_CONFIG=debug 打的包）
swiftc -O -o .build/probe scripts/probe.swift && .build/probe   # 探针：位置和脚下的窗口
```

- 改了外形：看快照。
- 改了行为：用 `MACLINGS_LOG=1` 跑，确认行为真的被选中、正常结束。双宠互动加 `MACLINGS_DEMO=1` 自动表演各个场景，并用 `MACLINGS_DATA_DIR` 指向临时目录。
- 改了道具或姿势：再看 `MACLINGS_SNAPSHOT_SET=v2`、`=v3` 和 `=scenes` 三张快照。
- 改了物理或平台：跑探针。
- 拖拽、点击、摸头这类手感只能让用户上手试，汇报时要说明哪些没有实测。
- 子代理（subagent）只用快照等调试模式验证，不要启动或结束正在运行的 App（用户的宠物正在运行，并且在积累记忆）。

## 版本

- 版本号写在 `scripts/build.sh` 生成的 Info.plist 里（`CFBundleShortVersionString`），发版时同步改，并打 `vX.Y.Z` 标签。
- v0.1.0：两只宠物外形和原版动作基本复刻完成。
- v0.2.0：两只之间的物理和交流、成长和照顾、音效、鼻涕泡。
- v0.3.0：爬墙、倒挂、降落伞、坐边、探头、站不稳、捉迷藏、窗口事件、全屏、对主人的信任。
- v0.4.0：电脑状态、天气换装、系统事件、键盘感知、多桌面、使坏推下窗口、戴东西的过程、Codex 按距离迈步。
- v1.0.0：第一个公开版。三语界面、Sparkle 自动更新（发版步骤见 `docs/RELEASING.md`）、关于和赞助、欢迎窗、登录时启动、菜单整理。
- v0.5.0：Codex 像素感、活泼等级、动外部的东西（桌面图标、Dock、窗口、小组件）、省电、运行日志、动作片。
