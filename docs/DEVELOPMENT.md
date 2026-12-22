# Maclings 开发文档

Maclings 是一个 macOS 桌面宠物：Swift 写的 SwiftPM 项目，macOS 14+，唯一的第三方依赖是自动更新用的 [Sparkle](https://sparkle-project.org)。
没有实用功能，只负责可爱和调皮。项目介绍见 [README](../README.zh-CN.md)，贡献流程见 [CONTRIBUTING.md](../CONTRIBUTING.md)。

这一页是总览和索引。

## 去哪看什么

| 想做的事 | 文档 |
|---|---|
| 弄懂它怎么转：主循环、坐标系、行为系统、`PetPose` | [ARCHITECTURE.md](ARCHITECTURE.md) |
| 加一只新宠物 | [ADDING-A-PET.md](ADDING-A-PET.md) |
| 加行为、整段动作、反应、感知、道具 | [EXTENDING.md](EXTENDING.md) |
| 查某个系统的细节、某个参数是多少 | [INTERNALS.md](INTERNALS.md) |
| 编译、验证改动、快照、日志、假装下雪 | [DEBUGGING.md](DEBUGGING.md) |
| 遇到怪事，或者想知道为什么写成这样 | [PITFALLS.md](PITFALLS.md) |
| 打正式版、发版 | [RELEASING.md](RELEASING.md) |
| 以后想做什么 | [ROADMAP.md](ROADMAP.md) |

第一次来：先读下面的核心原则，再读 [ARCHITECTURE.md](ARCHITECTURE.md)，然后按 [DEBUGGING.md](DEBUGGING.md#改完代码的标准检查) 存一份基线，就可以动手了。

## 跑起来

```bash
swift build
MACLINGS_DATA_DIR=<临时目录> .build/debug/Maclings    # 用临时数据启动 debug 版
MACLINGS_SNAPSHOT=out.png .build/debug/Maclings       # 不启动，只把各种姿态画成一张图
scripts/verify.sh --baseline                          # 改之前：存一份基线
scripts/verify.sh                                     # 改完后：标准回归检查
```

测试一定用 debug 版。release 版不认任何 `MACLINGS_` 环境变量，会当成普通启动、写进正式的宠物数据目录 `~/Library/Application Support/Maclings/`。

## 核心原则

1. **行为和外形分开。** 行为层每帧只算出一个 `PetPose`，绘制器只读它来画。绘制器不改状态，行为不关心长什么样。
2. **不判断物种。** 物种之间的差异写成数据：性格数值和权重、会哪些动作、挂载点、`PetSpecies` 的各个字段。行为、道具、菜单代码里不出现具体是哪一只。
3. **东西按挂载点放。** 道具、气泡、被背的同伴都按绘制器给的 `PetAnchors` 定位。
4. **不让用户直接给宠物下命令。** 照顾和查看可以，"让它跳个舞"只在调试菜单里有。做什么要靠它自己和相处慢慢发生。
5. **恶作剧都会复原。** 动了用户的东西（窗口、桌面图标）一定推回去，用户自己动过的就不再碰。
6. **权限都是可选的。** 没给就安静地少一些花样。
7. **存进档案的名字不能改。** 物种 id、动作名、行为 key、里程碑 key、`UserDefaults` 键都在用户机器上存着。
8. **调试代码不进正式版。** 全部包在 `#if DEBUG` 里，没有运行时开关。

## 目录

源码在 `Sources/Maclings/`：

| 目录 | 内容 |
|---|---|
| `App/` | 入口 `main.swift`，主循环 `AppDelegate`；菜单 `AppDelegate+Menu`（菜单栏）、`+PetMenu`（每只宠物）、`+Settings`、`+WeatherMenu`；多桌面 `Spaces`、`Spaces+Stages`（舞台窗口）、`SystemSpaces`（系统空间列表）；权限、自动更新、运行日志、省电 `Pacing`、归属说明 `Attribution`、调试开关 `DebugMode` |
| `Pet/` | 一只宠物：`Pet`（状态和每帧的顺序），`Pet+Physics`、`+Pose`、`+Actions`（给行为用的动作）、`+Cursor`、`+Reaction`、`+Wear`、`+Climb`、`+Bubble`、`+Home`、`+Interaction`；宠物之间的碰撞 `PetCollisions`；窗口和绘制顺序 `PetWindow` |
| `Pose/` | 行为和绘制之间的约定：`PetPose`（姿态、站姿、表情）、`Gesture`（通用意图和特写）、`GestureInfo`（动作的名字、档位）、`PetAnchors`（挂载点）、`PropState`（道具状态） |
| `Brain/` | 行为：`Brain`（选择）、`Behaviors`（打分表和基本行为）、`GestureCatalog` / `GestureRarity`（动作目录、稀有度）；双宠会话 `PairSession`、`Social` 和每个会话一个文件；一起睡、吃喝洗澡 `Activities`，地形 `Terrain`，捉迷藏 `Play`，串门 `SpaceVisits`，回家 `GoHome`，恶作剧，彩蛋 `Creation`；对真实世界的反应 `…Reactions` |
| `World/` | 感知：`WorldModel`（屏幕、窗口、平台、鼠标）、`SystemMonitor`、`SystemEvents`、`Weather`、`InputWatcher`、`DockWatcher`、`DesktopIcons`、`StageCalibrator`（台前调度）；小组件之家 `Home`、`HomeArt` |
| `Rendering/` | 所有物种共用的绘制设施：`PixelArt`（像素感）、`RenderKit`、`Effects`（粒子和影子）、`GuitarRiff`（吉他节拍）；道具层 `Props/` |
| `Species/` | `Species.swift`（`PetSpecies`、`PetMetrics`、`Personality`、`PetRenderer` 协议）、`SpeciesRegistry.swift`（注册表）；`Clawd/`、`Codex/` 各是一个物种的绘制器和数据 |
| `Social/` | 宠物语言：`Language`（编码、三种文字、翻译）、`Dialogue`（对话决策）、`Phrasebook`（三种语言的台词） |
| `Memory/` | 长期记忆：`MemoryStore`（存盘、关系）、`PetMemory`（统计、成长、照顾）、`EventLog`、`Persistence`、`MilestoneBook`、旧版搬家 `LegacyMigration` |
| `Audio/` | 合成音效：`SoundEngine`（接口和缓存）、`Synth`、`CueLibrary`（每个音效的乐谱）、`Speech`（字节念成宠物语）、`AudioOutput` |
| `UI/` | 翻译器、成长档案、日记窗口 `InfoWindows`，欢迎窗 `Welcome`，菜单栏图标 `MenuBarIcon`（帧数据 `MenuBarIconFrames` 是生成文件） |
| `Core/` | 界面语言 `L10n`、数学小工具 `MathKit` |
| `Debug/` | 只给调试用的文件，每个整体包在 `#if DEBUG` 里：快照 `Snapshot*`、自检、探针、频率统计、注册表导出、调试菜单 |

仓库里的其他目录：

| 目录 | 内容 |
|---|---|
| `scripts/` | 打包 `build.sh`、安装 `install.sh`、发版 `release.sh` / `make-dmg.sh` / `sparkle-release.sh`；回归检查 `verify.sh`、正式版检查 `check-release.sh`、调试文字检查 `check-debug-strings.py`；生成脚本 `extract-clawd.py`（Clawd 帧数据）、`menubar-icon.py`（菜单栏图标帧）、`make-icns.sh`（App 图标）、`export-website-pets.sh`（网站素材）；探针 `probe.swift`、测试窗口 `testwindow.swift`；`fixtures/` 是回归用的固定档案和冻结的标识符清单 |
| `Resources/` | App 图标、第三方许可证、系统界面用的语言标记 |
| `Website/` | 网站（Cloudflare），`site/pets/` 是从 App 导出的精灵图 |
| `docs/` | 这些文档，`media/` 是 README 用的动图 |

**生成文件，不要手改**：`Species/Clawd/ClawdSprites.swift`（`scripts/extract-clawd.py`）、`UI/MenuBarIconFrames.swift`（`scripts/menubar-icon.py`）、`Website/site/menuicon-frames.js`（`scripts/website-menuicon.py`）。
