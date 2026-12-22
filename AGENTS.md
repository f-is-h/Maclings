# Maclings

macOS 桌面宠物（Swift，macOS 14+，SwiftPM，唯一的第三方依赖是自动更新用的 Sparkle）。没有实用功能，只负责可爱和调皮。
这份文件写给所有贡献者，人和各种 AI 编程助手都适用。对外的贡献说明（英文）见 `CONTRIBUTING.md`。

动手前先读相关文档。总览和索引是 `docs/DEVELOPMENT.md`，细节按主题分开：

- `docs/ARCHITECTURE.md`：整体架构
- `docs/EXTENDING.md`：加行为、动作、道具等的步骤
- `docs/ADDING-A-PET.md`：加一个新物种
- `docs/INTERNALS.md`：各系统的实现细节和参数
- `docs/DEBUGGING.md`：快照、自检、日志等调试方法
- `docs/PITFALLS.md`：踩坑记录

## 目录

源码都在 `Sources/Maclings/` 下：

- `App/` 入口、主循环、菜单、多桌面；`Brain/` 行为；`Pet/` 单只宠物的状态和物理；`World/` 对屏幕、系统、天气的感知
- `Pose/` 姿态接口（`PetPose`、`Gesture`、`PetAnchors` 等，行为和绘制之间的约定）
- `Rendering/` 所有物种共用的绘制设施（`PixelArt`、`RenderKit`、特效）和道具层 `Rendering/Props/`
- `Species/` 物种：`Species.swift`（物种的字段和绘制器协议）、`SpeciesRegistry.swift`（注册表）、`Clawd/`、`Codex/`
- `Social/` 宠物语言和台词；`Memory/` 长期记忆；`Audio/` 音效；`UI/` 窗口和菜单栏图标；`Core/` 语言和数学工具
- `Debug/` 只给调试用的文件

## 约定

- 代码注释、文档、提交信息用简体中文。
- **行为和外形分开**：行为层只产出 `PetPose`，绘制器只读 `PetPose`。不要在绘制器里改状态，也不要在行为里写死某个物种的画法。
- 整段动作 `Gesture` 分两类：`.intent(Intent)` 是行为层按含义调用的通用意图（挥手、出拳、吃东西……）；`.special("名字")` 是按名字叫的特写（草裙舞、弹吉他……），多数是某个物种独有的。绘制器在 `gestures` 里声明会哪些，行为层通过 `pet.playGesture` 调用，并处理"这个物种不会"的情况。
- 特写的名字、稀有度档位、安静 / 吵写成 `GestureInfo`：只有一个物种会的放那个物种的 `PetSpecies.specials`，好几个物种都会的放 `GestureCatalog.shared`（`Brain/GestureCatalog.swift`）。漏登记、重复登记由注册表自检报出来（`scripts/verify.sh` 会跑）。
- 一个物种的全部数据（尺寸、性格、声线、文字、家的样子、菜单栏图标、归属……）都写在 `Species/<名字>/<名字>Species.swift`，画法放同一个目录；`SpeciesRegistry.all` 里只加一项。行为、道具、菜单和界面代码里不要判断具体是哪个物种（搬旧数据的一次性迁移除外）。
- **冻结的标识符**：物种 id、动作名（`Intent` 的 rawValue 和特写名）、行为 key、里程碑 key、`UserDefaults` 键都存在用户的档案或偏好里，不能改名，看着别扭也不行。例如 Clawd 的物种 id 是 `"claude"`，网站素材目录 `Website/site/pets/claude/` 也跟着它。要改显示的名字就改 `displayName` 或 `GestureInfo` 里的文字。
- 被动状态（`Stance` 里的 dragged / air / carried / floating）是用户或同伴强加的，每个物种都必须能画。
- 道具、对话气泡、被背的同伴都按挂载点 `PetAnchors` 放，不要在道具代码里判断物种。
- 界面三种语言（简体中文、英文、日文，1.0.0）：用户能看到的文字一律写成 `L("中文", "English", "日本語")`（`Core/L10n.swift`），三种都要写；翻译器台词在 `Social/Phrasebook.swift`（中文）、`PhrasebookEN.swift`、`PhrasebookJA.swift`，结构一一对应。运行日志和调试文案只写中文。调试时 `MACLINGS_LANG=en` / `ja` 临时切换语言。
- 不让用户直接给宠物下命令：直接触发行为的入口（"表演"菜单、"摸摸头""去睡觉吧"之类）只在调试模式出现，用 `#if DEBUG` 包住，不要用运行时的 `if DebugMode.enabled`（那样菜单文字还会进发布的二进制）。照顾类（喂食、喂水、洗澡）和查看类（档案、日记、翻译器）可以正常给。
- 调试模式只看编译配置：debug 编译恒开，release 编译恒关，没有运行时开关。开发用的 `MACLINGS_` 环境变量一律通过 `DevEnv` 读（只在 `#if DEBUG` 下存在），新加的读取处也要包在 `#if DEBUG` 里，release 编译不过就说明漏了。只给调试用的文件放 `Sources/Maclings/Debug/`，并且整个文件包在 `#if DEBUG` 里。
- 性格差异用 `Personality.weights` 表达（`"行为key"` 或 `"gesture.<名字>"`），不要在行为里判断物种。
- `Sources/Maclings/Species/Clawd/ClawdSprites.swift` 是生成文件，**不要手改**，用 `python3 scripts/extract-clawd.py` 重新生成（要本机装有 Claude 桌面版）。
- `Sources/Maclings/UI/MenuBarIconFrames.swift`（菜单栏图标帧）是生成文件，**不要手改**，改 `scripts/menubar-icon.py` 后重新运行；样张和对比页输出到 `build/menubar/`。网站用的 `Website/site/menuicon-frames.js` 也是生成文件，随后跑 `python3 scripts/website-menuicon.py`。
- 网站的宠物素材（`Website/site/pets/`）用 `scripts/export-website-pets.sh` 更新，不要把 `MACLINGS_EXPORT_SPRITES` 直接指向 `Website/`：它会先删掉目标目录里每个物种的 `anims/`。
- Clawd 的原版 25 套动画保持逐像素一致（不缩放、不任意角度旋转），选帧参数照搬原版游戏。原版没有的新姿势用方块部件按同样的格子拼；贴墙、倒挂允许 90° / 180° 旋转；挤压按整格变化。
- Codex 是矢量重画，帧序和每帧时长照搬 ChatGPT 原版。显示时加像素感（`PixelArt`，画到低分辨率再最近邻放大），画法照常写矢量，不要手画像素。例外是走路：按走过的距离迈步、着地的脚钉在地上（原版按时间放会滑步），见 `docs/INTERNALS.md`。

## 长期记忆

- 数据在 `~/Library/Application Support/Maclings/`，是用户的宠物成长记录，**不要删除或覆盖**。
- 开发测试时用环境变量 `MACLINGS_DATA_DIR` 指向临时目录。快照、动画总览等调试模式不读写数据。
- **所有 `MACLINGS_` 环境变量只对 debug 版有效**（`.build/debug/Maclings`、`MACLINGS_CONFIG=debug scripts/build.sh`）。release 版（`scripts/build.sh` 默认）不认，加了快照变量也会当普通启动、写正式数据目录。

## 构建与验证

在受限的沙盒环境里（如 AI 编程助手的沙盒）：`swift build` 要加 `--disable-sandbox`；运行 App、快照、`scripts/verify.sh`、`pkill`、探针都要在沙盒外跑（沙盒里连不上窗口服务器）。普通终端里直接 `swift build` 就行。

```bash
swift build --disable-sandbox                                   # 编译
swift build -c release --disable-sandbox                        # 发布配置编译（检查 #if DEBUG 有没有包错）
scripts/verify.sh --baseline                                    # 改之前，在确认没问题的代码上跑：生成本机基线 build/baseline/
scripts/verify.sh                                               # 改完后跑：标准回归检查（--quick 跳过最慢的网站素材导出）
MACLINGS_SNAPSHOT=$TMPDIR/s.png .build/debug/Maclings           # 姿态快照，改外形后必看（只有 debug 版有）
scripts/build.sh                                                # 打包到 build/Maclings.app（默认 release）
scripts/check-release.sh build/Maclings.app                     # 查 release 包里有没有带进调试文字和本机路径（不写路径就查 build/release/ 里的正式版）
scripts/install.sh                                              # 打包调试版、替换 /Applications 里那份并重启（开发者本机日常用，系统权限认这一份）
pkill -x Maclings                                               # 停掉旧进程
build/Maclings.app/Contents/MacOS/Maclings                      # 启动（后台运行）
MACLINGS_LOG=1 build/Maclings.app/Contents/MacOS/Maclings       # 带行为日志启动（要 MACLINGS_CONFIG=debug 打的包）
swiftc -O -o .build/probe scripts/probe.swift && .build/probe   # 探针：位置和脚下的窗口
```

- 改完代码都跑 `scripts/verify.sh`：编译两种配置、出各种快照、导出物种注册表、跑注册表 / 语言 / 记忆自检和固定档案往返，再和本机基线逐字节比。只搬文件、改名字的重构必须完全一致；有意改了外形或文案时，对应的文件会报不一样，逐个看过确认是想要的，再重新生成基线。基线不进仓库，换机器要重新生成。
- 动了 `#if DEBUG`、环境变量或菜单：打一份 release 包，跑 `scripts/check-release.sh`。
- 改了外形：看快照。
- 改了行为：用 `MACLINGS_LOG=1` 跑，确认行为真的被选中、正常结束。双宠互动加 `MACLINGS_DEMO=1` 自动表演各个场景，并用 `MACLINGS_DATA_DIR` 指向临时目录。
- 改了道具或姿势：再看 `MACLINGS_SNAPSHOT_SET=v2`、`=v3` 和 `=scenes` 三张快照。
- 改了物理或平台：跑探针。
- 拖拽、点击、摸头这类手感只能由人上手试，提交或汇报时要说明哪些没有实测。
- 子代理（subagent）和没人盯着的自动化只用快照等调试模式验证，不要启动或结束正在运行的 App（包括跑 `scripts/install.sh`）：开发者本机可能正开着正式版，宠物在积累记忆。

## 版本

- 版本号写在 `scripts/build.sh` 生成的 Info.plist 里（`CFBundleShortVersionString`），发版时同步改，并打 `vX.Y.Z` 标签。
- v0.1.0：两只宠物外形和原版动作基本复刻完成。
- v0.2.0：两只之间的物理和交流、成长和照顾、音效、鼻涕泡。
- v0.3.0：爬墙、倒挂、降落伞、坐边、探头、站不稳、捉迷藏、窗口事件、全屏、对主人的信任。
- v0.4.0：电脑状态、天气换装、系统事件、键盘感知、多桌面、使坏推下窗口、戴东西的过程、Codex 按距离迈步。
- v1.0.0：第一个公开版。三语界面、Sparkle 自动更新（发版步骤见 `docs/RELEASING.md`）、关于和赞助、欢迎窗、登录时启动、菜单整理。
- v0.5.0：Codex 像素感、活泼等级、动外部的东西（桌面图标、Dock、窗口、小组件）、省电、运行日志、动作片。
