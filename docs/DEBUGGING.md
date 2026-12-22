# 调试与验证

宠物的行为大多靠碰巧发生，外形又只能用眼睛看，所以这个项目有一批专门的调试入口：快照、动作片、自检、假装开关、日志、探针。
改完代码先跑[标准检查](#改完代码的标准检查)，再按改动的内容挑下面的工具。

## 只在 debug 编译里有

发布用的 release 编译（`swift build -c release`，`scripts/build.sh` 默认就是 release）里：

- `DebugMode.enabled` 恒为 `false`，没有任何运行时开关能打开它。
- 所有 `MACLINGS_` 环境变量都不读，包括 `MACLINGS_DATA_DIR` 和 `MACLINGS_LOG`。读取入口 `DevEnv`（`App/DebugMode.swift`）只在 `#if DEBUG` 下存在，release 里漏包一处就编译不过；快照、动作片、素材导出、探针、音效导出、语言 / 记忆自检这些文件都在 `Debug/`，整个包在 `#if DEBUG` 里，变量名和调试菜单文字都不进发布的二进制。
- 运行日志（`RunLog`，写 `~/Library/Logs/Maclings/`）不是调试功能，release 照常写。
- 所以下面这些用法**必须用 debug 版**：`.build/debug/Maclings`，或 `MACLINGS_CONFIG=debug scripts/build.sh` 打出来的 `build/Maclings.app`（`scripts/install.sh` 不加 `--release` 时也是 debug 版）。对 release 版加这些变量会被静默忽略，**它会当成普通启动：真的开窗口、读写正式数据目录**。尤其是 `MACLINGS_DATA_DIR`：在 release 上不生效，测试数据会直接写进正式的宠物记忆。

编译和运行：

```bash
swift build                                     # debug 版：.build/debug/Maclings
MACLINGS_CONFIG=debug scripts/build.sh          # 打包 debug 版：build/Maclings.app
MACLINGS_DATA_DIR=<临时目录> MACLINGS_LOG=1 .build/debug/Maclings
```

- 快照、动作片、导出、自检这类入口画完 / 跑完就退出（都在 `App/main.swift` 开头分派），不启动宠物、不读写长期记忆，不会和正在运行的 App 冲突。
- 在受限的沙盒环境里，`swift build` 要加 `--disable-sandbox`；运行 App、快照、`pkill`、探针要放到沙盒外（见 [PITFALLS.md](PITFALLS.md#构建和环境)）。

## 改完代码的标准检查

```bash
scripts/verify.sh --baseline    # 在一份确认没问题的代码上跑：把结果存成本机基线 build/baseline/
scripts/verify.sh               # 改完后跑：和基线逐字节比较，有不一样的就失败
scripts/verify.sh --quick       # 同上，但跳过最慢的网站素材导出
```

它做这些事，全部用没打包的 debug 二进制和 `build/verify/` 下的临时数据目录，不启动 App：

1. debug、release 两种配置各编译一次（release 能查出 `#if DEBUG` 包漏的地方），再查源码里有没有调试文字漏在 `#if DEBUG` 外面（`scripts/check-debug-strings.py`）。
2. 出一套快照：基本姿态、`v2`、`v3`、`scenes`、`creation`、`guitar`、`home`、`peek`、`pixelwalk`、`tiredpuff`、转头、攀爬分帧、走路分帧、Clawd 动画总览。
3. 导出物种注册表（三种语言），跑注册表自检、语言自检、记忆自检。
4. 固定档案往返：把 `scripts/fixtures/memory-1.0.0` 读入再存盘，和 `memory-1.0.0-expected` 比。这一项不依赖本机基线，**任何时候都必须一致**，否则用户的旧档案会出问题。
5. 存进档案的标识符（物种 id、动作名、里程碑 key、装饰名……）和 `scripts/fixtures/frozen-identifiers.txt` 比：只能加，不能改、不能删。加了新的也会先报出来，确认名字定了以后把它们加进那个文件。
6. 导出网站用的精灵图和 `pet.json`。

怎么看结果：

- 只搬文件、改名字的重构：应该全部一致。
- 有意改了外形、性格、文案：对应的快照或注册表导出会不一样。差别列在 `build/verify/*.diff`，新图在 `build/verify/snap/`，和 `build/baseline/snap/` 对着看，确认只有想要的差别，再重新存一次基线。
- 基线是本机的，不进仓库；换机器、换系统版本后要重新存。第 4、5 项没过时不会存基线。

标准检查覆盖不到行为和手感，还要按改动补：

| 改了什么 | 再做什么 |
|---|---|
| 外形、姿势、道具 | 看快照（至少 `v2`、`v3`、`scenes`），必要时出一段动作片 |
| 行为 | `MACLINGS_LOG=1` 启动，确认行为真的被选中、正常结束。双宠互动加 `MACLINGS_DEMO=1` 自动触发，并且一定加 `MACLINGS_DATA_DIR` 指向临时目录 |
| 物理、平台 | 跑[探针](#不看屏幕的探针)；窗口变化用 `scripts/testwindow.swift` |
| 动作的档位、性格权重 | `MACLINGS_GESTURE_STATS` 看频率 |
| `#if DEBUG`、菜单、环境变量 | 打一份 release 包，跑 `scripts/check-release.sh <App 路径>`：查源码和二进制里有没有带进 `MACLINGS_`、调试菜单文字、本机路径 |
| 拖拽、点击、摸头、串门 | 只能上手试。汇报时说明哪些没有实测 |

在桌面上试时，先停掉旧进程（`pkill -x Maclings`）再启动新的。`scripts/install.sh` 会打包、替换 `/Applications` 里的那份并重启，适合日常自用（默认装 debug 版，`--release` 装正式版）。

## 快照

都是 `MACLINGS_SNAPSHOT=out.png <可执行文件>` 再加下表的变量。

| 内容 | 变量 | 看什么 |
|---|---|---|
| 基本姿态 | （不加） | 每个物种的各种基本姿态。改外形后先看它 |
| 意图和道具 | `MACLINGS_SNAPSHOT_SET=v2` | 站姿、所有意图、道具、对话气泡，每格带名字 |
| 地形站姿 | `=v3` | 攀岩、倒挂、坐边……带墙线、天花板等参考线；拿着和戴着的东西，以及戴上过程的中间几格 |
| 双宠场景 | `=scenes` | 站头顶、背人、聊天、吵架、打架、生闷气、一起睡、抢零食，检查挂载点对齐 |
| 门边探头 | `=peek` | `peekSide` 的各档进度、左右两边、戴着东西、一上一下叠着探头。竖线是屏幕边（门框），线外蒙淡；红点 hand、绿点 headTop、蓝点 face，橙色虚线是上面那只停的高度 |
| 《创造亚当》 | `=creation`，加 `MACLINGS_PIXEL=1` | 两个姿势的进度帧、斗篷展开收起、四种搭配按站位摆在一起和指尖放大图 |
| 弹电吉他 | `=guitar`，加 `MACLINGS_PIXEL=1` | 三段各一拍的逐格、三个重拍、朝左、墨镜、睡帽、眨眼；红点 hand、蓝点 otherHand、绿点 headTop |
| 小组件之家 | `=home` | 三格：白天挂满、晚上有人在家睡、门开着爬梯子 |
| 像素感走路 | `=pixelwalk` | 连续 36 帧走路的脚底条，看着地的脚抖不抖。`MACLINGS_PW_SPEED` 改速度，`MACLINGS_PIXEL_NOCOMP=1` 关掉补偿对照 |
| 喘气白雾 | `=tiredpuff` | 累了站着，每 1/60 秒一帧画 60 帧，看白雾是不是平滑地变大、变淡。`MACLINGS_PUFF_T0=900 MACLINGS_PUFF_DK=0.0013889` 模拟跑了一刻钟、正在恢复体力，`MACLINGS_PUFF_OLD=1` 用旧算法对照 |
| 攀爬分帧 | `=v3`，加 `MACLINGS_CLIMB_SEQ=1` | 一下攀爬往上、往下各拆成 12 帧（`climbPhase` 0、1/12……11/12），看脚有没有空蹬。脚底原点是固定的，身子不会真的往上走，所以撑着的脚在格子里看起来是往下退的，这是对的 |
| 走路分帧 | `=v3`，加 `MACLINGS_WALK_SEQ=1` | 走路一圈拆成帧（朝右、朝左、跑），地上刻度跟着世界挪，看着地的脚滑不滑。写成 `MACLINGS_WALK_SEQ=umbrella` 看举着伞走 |
| 转头 | `MACLINGS_SNAPSHOT_LOOK=1`（不用 SET） | 矢量物种的 16 个视线方向 |

- `MACLINGS_SNAPSHOT_CAST=a,b`：`scenes`、`creation`、`home`、`peek`、`tiredpuff`、`pixelwalk` 和转头快照由哪两只主演（物种 id，Clawd 的 id 是 `claude`；只写一个就两个位置都用它）。默认是注册表的前两只。
- `MACLINGS_PIXEL=1.5`：临时改像素感的格子大小，0 关。不写时用调试菜单存过的设置，要可复现就明确写上。
- `MACLINGS_LANG=en` / `ja` / `zh`：临时换界面语言。

## 视频和导出

| 工具 | 用法 | 用途 |
|---|---|---|
| 动作片 | `MACLINGS_REEL=out.mp4`；`MACLINGS_REEL_ONLY=挥手,攀岩` 只出名字或章节含这些字的片段 | 逐帧播放基本动作、所有整段动作（按绘制器的 `gestures` 自动列出，不会的写"不会"）、被动状态和地形、降落、道具和天气，旁边写同名 `.txt` 章节表。只模拟姿态，不跑行为和物理。受限的沙盒里找不到视频编码器 |
| Clawd 动画总览 | `MACLINGS_CLIPS=out.png MACLINGS_CLIPS_STEP=4` | 25 套动画按间隔抽帧，帧号标在下面，查帧号用 |
| 网站素材 | `scripts/export-website-pets.sh`（先加 `--dry-run`） | 编译 debug、导到 `build/website-pets/`、校验，再同步到 `Website/site/pets/`（只换每个物种的 `anims/`、`pet.json` 和 `pets.json`）。`MACLINGS_PETS_OUT` 换同步目标 |
| 精灵图 | `MACLINGS_EXPORT_SPRITES=<目录>` | 上面脚本用的底层入口。**不要直接指向 `Website/`**：它会先删掉目标目录下每个物种的整个 `anims/` 再全部重画。弹电吉他导出成循环的 `guitar`（不带 `gesture.` 前缀，60 帧一整圈，从第二圈取帧，首尾接得上），不进网站的随机动作池；《创造亚当》的两个姿势要两只配合才成立，不导出 |
| App 图标 | `MACLINGS_PIXEL=1 MACLINGS_ICON=<目录>`（可选 `MACLINGS_ICON_SCALE`、`MACLINGS_ICON_FOCUS=x,y`） | 同一种配色三种强度的 1024 图标 + 各尺寸对比图 `compare.png`，见 [App 图标](INTERNALS.md#app-图标) |
| DMG 背景 | `MACLINGS_DMG_BG=<png 路径>` | 安装窗口的背景图，另存一份 @2x |
| 音效导出 | `MACLINGS_SOUNDS=<目录>` | 每个音效、每只的几句示例说话导出成 WAV |

## 自检和统计

| 工具 | 用法 | 用途 |
|---|---|---|
| 注册表自检 | `MACLINGS_REGISTRY_TEST=1` | 特写有没有登记、重名、重复定义、三语名字写全，性格权重里的动作名和装饰名对不对得上。有问题退出码 1 |
| 注册表导出 | `MACLINGS_REGISTRY_DUMP=1` | 把每个物种的尺寸、性格、权重、声线、会的动作和档位打印成文字。整理物种定义时，这份文字没变，行为层看到的东西就没变 |
| 冻结的标识符 | `MACLINGS_FROZEN_IDS=1` | 把存进用户档案的标识符一行一个打印出来，`verify.sh` 拿它和 `scripts/fixtures/frozen-identifiers.txt` 比 |
| 语言自检 | `MACLINGS_LANG_TEST=1` | 编码往返、损坏检测、翻译、模拟对话 |
| 记忆自检 | `MACLINGS_MEMORY_TEST=<临时目录>` | 存读、损坏容错、离线补算、30 天成长模拟、计数、里程碑、旧档案升级、成长档案文字，并把档案画成 `<临时目录>/memtest/profile.png` 查排版。指向正式数据目录会直接报错退出 |
| 固定档案往返 | 再加 `MACLINGS_MEMORY_FIXTURE=<目录>` | 读入一份固定的档案再存盘，结果在 `<临时目录>/memtest/roundtrip`。`verify.sh` 用它 |
| 整段动作频率 | `MACLINGS_GESTURE_STATS=1`（或 `=天数`，默认 200 天） | 用真的 `pickGesture`、`GestureSchedule`、`gestureScore` 模拟注册表里每个物种很多天，打印每档、每个动作平均每 24 小时几次、平均间隔、某天一次都没有的比例，以及闲置决策里选整段动作的比例。其他候选按典型场景简化（假设印在输出里），所以只看相对比例和冷却档频率 |

## 日志

- **行为日志** `MACLINGS_LOG=1`：打印到终端。
  - 每次选中行为：`时间 物种 行为 [动作 时长]`；谁打断了行为（`✋`）；支撑面变化（`↕︎ floor → wall(1.0)`）。
  - 每句话（原文 → 翻译）；每个会话结束的时长和原因（`⏹ …`）。
  - 系统事件、天气、电脑状态变化，键盘感知有没有开启、开始打字时叫过来的是谁，反应排队和丢弃。
  - 切空间（`切换桌面：#1 → #307（全屏），这里住着 []`）、串门、探身子、走进来、缩回去、退回。
  - 扒住窗口边的打算和结束原因、推下窗口、没回小组件之家的原因、台前调度缩略图量出来的比例。
  - `⚠️ 做 … 取消了走路`：写行为时把 `walk` 和 `playGesture` 的顺序写反了。
- **运行日志** `~/Library/Logs/Maclings/maclings.log`：release 也写；debug 版设了 `MACLINGS_DATA_DIR` 就写在那个目录里。记启动、退出方式（菜单 / Apple 事件发送方 / 信号发送方）、上次被直接杀掉、睡眠唤醒、每 10 分钟一次心跳（内存、CPU、安静占比、看不见占比）、整段动作、屏幕睡了 / 亮了、锁屏 / 解锁、走开 / 回来。`MACLINGS_HEARTBEAT=60` 把心跳改成每分钟一次。
- `MACLINGS_CLIMB_TRACE=1`：每爬一下打一行（高度、体力、累）。

## 直接触发场景

- **调试菜单**：菜单栏的"表演"（场景、假装开关、假装事件）和"像素感"，右键菜单里的"摸摸头""去睡觉吧""做动作""表演（某某主演）"。正式版里没有这些，是因为直接下命令会让人很快玩腻。
- **自动表演** `MACLINGS_DEMO=1`：每 22 秒自动表演"表演"菜单里的下一个场景，配合日志和探针验证。
  - `MACLINGS_DEMO_SCENES=背人,打架` 只演这几个，`MACLINGS_DEMO_INTERVAL=5` 改间隔，`MACLINGS_DEMO_ONCE=1` 只演一次，`MACLINGS_DEMO_LEAD=codex` 指定主演（物种 id，默认第一只）。
- 有些场景会先把宠物放到合适的位置，1.5 秒后再演，条件凑不齐就在日志里说明原因：
  - "放到窗口边上"配合 `scripts/testwindow.swift` 的 `shrink`，测窗口缩小时站不稳；"放到窗口侧边"测扒住。
  - "踢图标""推窗口"不看活泼等级和冷却，但要有对应的权限；推窗口还要有一个一直垂到屏幕底部的窗口。
  - "从屏幕边探头串门"不真的切桌面，只演探头那段。
  - "回小组件之家""回家睡觉"：家被窗口挡着就不表演，`MACLINGS_HOME_FORCE=1` 照样回。

### 假装真实世界

不用真的等 CPU 热、下雪、深夜、开会。调试菜单里有对应的开关，也可以用环境变量，都覆盖真实值：

| 变量 | 作用 |
|---|---|
| `MACLINGS_FAKE_CPU=0.95`、`MACLINGS_FAKE_MEM=2`、`MACLINGS_FAKE_OFFLINE=1` | 电脑状态 |
| `MACLINGS_FAKE_EVENTS=away,userBack,dark,light,plug,loud,screenshot` | 从第 5 秒起每 7 秒按顺序触发一个一次性事件 |
  | `MACLINGS_FAKE_LOWBATT=1` / `MACLINGS_FAKE_NIGHT=1` / `MACLINGS_FAKE_MEETING=1` | 电量低、深夜、在开会（值不是 `0` 就算开） |
  | `MACLINGS_FAKE_WEATHER=rain\|snow\|hot\|cold\|clear\|thunder` | 假装天气，不联网 |
  | `MACLINGS_FAKE_TYPING=1` | 假装一直在打字（不会触发"开始打字时叫一只过来"，只走打分候选） |
| `MACLINGS_IDLE_AWAY=秒` | 多久没碰鼠标键盘算你走开了（默认 15 分钟） |

### 改宠物的状态

| 变量 | 作用 |
|---|---|
| `MACLINGS_STAMINA=-1` | 一出来就累（负数表示要歇更久才缓过来），看冒汗、喘气 |
| `MACLINGS_ENERGY=0.2` | 一出来就困 |
| `MACLINGS_MISCHIEF=0…3` | 临时改活泼等级 |
| `MACLINGS_HOME_STAY=8` | 在小组件之家只待几秒 |
| `MACLINGS_HOME_LADDER=1` | 出门总爬梯子（0 总是跳下来） |
| `MACLINGS_KICK_DRYRUN=1` | 踢桌面图标只打日志，不真的挪 |
| `MACLINGS_SPACES_TEST=1` | 不真的切桌面，走一遍探身子、缩回去、切走再走回来，配合 `MACLINGS_LOG=1` 看每个舞台窗口的状态 |
| `MACLINGS_STAGE_DUMP=<目录>` | 把量台前调度缩略图时截到的图存下来 |

## 不看屏幕的探针

- **位置探针**：每 2 秒打印每只宠物的位置和脚下的窗口，不看屏幕也能确认没卡住。`feetY` 是 CG 坐标（y 向下），数值越大越靠屏幕底部。

  ```bash
  swiftc -O -o .build/probe scripts/probe.swift
  .build/probe [秒数]
  ```

- **测试窗口**：`scripts/testwindow.swift` 在另一个进程里开一个窗口，按参数缩小、反复弹出、进出全屏、贴着 Dock 不动。Maclings 会忽略自己的窗口，所以测试窗口必须是别的进程。开着台前调度时，新开的测试窗口会被收进左边的缩略图里。
- **桌面探针** `MACLINGS_PROBE=desktop`（`Debug/Probe.swift`）：打印屏幕、Dock 实际范围、Finder 自动化权限、非普通层的窗口（按 App 分组）、Finder 桌面和 Dock 的辅助功能树、废纸篓能不能读，然后退出，不发 Apple 事件。辅助功能权限按启动它的进程算：从终端跑，算的是终端的权限；要看 App 自己的权限，用 `open -n --env MACLINGS_PROBE=desktop --stdout 文件 -a /Applications/Maclings.app`（装的必须是 debug 版）。

## 查内存和 CPU

```bash
open -n --env MACLINGS_DATA_DIR=<临时目录> --env MACLINGS_HEARTBEAT=60 --env MallocStackLogging=1 build/Maclings.app
heap <pid> -sortBySize              # 隔几分钟各跑一次，按类型对比涨了什么
malloc_history <pid> <地址>          # 看分配栈
sample <pid> 8                      # 看主线程在忙什么
```

- 用 `open` 启动，权限才算 App 自己的。`build/Maclings.app` 必须是 `MACLINGS_CONFIG=debug` 打的，release 版不认这两个变量，会写正式数据。
- 开着 `MallocStackLogging` 时 CPU 数不准。
- 调试版和发布版 CPU 差不多（主要花在系统绘图和窗口合成上）。

## 脚本用的环境变量

下面这些是打包脚本读的，和 App 里的调试变量无关：

| 变量 | 脚本 | 作用 |
|---|---|---|
| `MACLINGS_CONFIG` | `build.sh` | `release`（默认）或 `debug` |
| `MACLINGS_APP_OUT` | `build.sh` | 产物路径，默认 `build/Maclings.app` |
| `MACLINGS_SIGN_IDENTITY` | `build.sh`、`release.sh` | 用指定的证书签名 |
| `MACLINGS_FEED_URL` | `build.sh` | 正式版的 Sparkle 更新源地址 |
| `MACLINGS_ALLOW_ADHOC` | `release.sh` | 没有发布证书时，打一份不能发布的临时签名版 |
| `MACLINGS_DMG_TITLEBAR` | `make-dmg.sh` | Finder 窗口标题栏的高度 |
| `MACLINGS_PETS_OUT` | `export-website-pets.sh` | 同步到哪个目录 |

发版步骤见 [RELEASING.md](RELEASING.md)。
