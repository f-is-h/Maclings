# Maclings 开发文档

给后续开发看的：架构怎么转、扩展时改哪里、参数什么意思、踩过哪些坑。
项目简介和运行方式见 [README](../README.md)。

---

## 1. 总体架构

```
           ┌──────────── AppDelegate：60fps 主循环 ────────────┐
           │                                                    │
  WorldModel.refresh()（每 0.1s）     WorldModel.beginFrame()（每帧）
  窗口 → 平台                          鼠标位置 / 速度 / 静止时长
           │                                                    │
           └──────────────► Pet.update(dt, ctx) ◄───────────────┘
                                  │
     ┌──────────┬─────────────┬───┴────────┬──────────────┬──────────────┬──────────────┬──────────────┐
  updateNeeds updateReaction senseCursor  stepPhysics   brain.update   updateBubble   updateMemory   updatePose
  精力/无聊    反应倒计时      摸头/吓到/   重力/落地/骑窗/ 选行为/执行/   鼻涕泡         长期记忆结算    → PetPose
                              晃鼠标      站同伴头上      双宠会话                                       │
                                                                                     PetView.drawPet ◄──┘
                                                  影子 → 身后道具 → 身体 → 身前道具 → 特效 → 对话气泡

  每帧最后：PetCollisions（宠物之间碰撞）→ MemoryStore.tick（关系结算）→ 每 30 秒存盘
```

0.4.0 起，启动时还会开几个真实世界的数据源（都是单例，见 8.6）：`SystemMonitor`、`SystemEvents`、`Weather`、`InputWatcher`、`Spaces`。
持续的状态（CPU 热、电量低、下雨、在打字……）由行为层在打分时直接读；一次性的事件（你回来了、切深色、截图……）由 `SystemEvents.onEvent` 交给 `SystemEventReactions.handle` 分给每只宠物。
开会时 `BrainContext.quiet` 也为真（按安静模式挑行为）。多桌面开着时，主循环只更新住在当前桌面的宠物，住在别的桌面上的暂停（`Spaces.isActive`）。

核心原则：**行为和外形完全分开**。
- 行为层（Pet、Brain、Behaviors）只算出一个 `PetPose`，不关心长什么样。
- 外形层（各个 `PetRenderer`）只读 `PetPose` 来画，不改任何状态。
- 新物种只需要实现 `PetRenderer`，所有行为、物理、特效自动可用。

### 目录

| 目录 | 内容 |
|---|---|
| `App/` | 入口 `main.swift`、主循环 `AppDelegate`、菜单 `AppDelegate+Menu`（每只宠物的右键菜单、表演场景、假装开关、天气菜单）、多桌面 `Spaces`（含系统空间读取 `SystemSpaces`、串门行为 `VisitSpaceAction`、切走时退回来的 `StepBackInAction`）、权限、调试快照 `Snapshot*` |
| `World/` | `WorldModel`：屏幕、窗口、平台、鼠标、晃鼠标检测；0.4.0 起还有真实世界的数据源：`SystemMonitor`（CPU / 内存 / 网络）、`SystemEvents`（锁屏、深浅色、电源、音量、开会、深夜）、`Weather`（Open-Meteo）、`InputWatcher`（键盘节奏、截图快捷键、文本光标位置） |
| `Pet/` | `Pet`：一只宠物的状态和每帧逻辑；`Pet+Interaction`（站在同伴身上、记忆和音效小工具）、`Pet+Bubble`（鼻涕泡）、`Pet+Climb`（攀岩、倒挂）、`PetCollisions`（宠物之间碰撞）、`PetWindow` |
| `Brain/` | `Brain`：打分和选择；`Behaviors`：候选行为；`PairSession` + `Social`：双宠会话（对话、打架、生闷气、背人、叠罗汉、模仿）；`Activities`：一起睡、吃喝洗澡、抢食、晃鼠标反应、抱怨；`Terrain`：地形行为（爬窗口、站不稳、扒住窗口侧边）；`PushOff`：使坏把同伴推下窗口；`Creation`：《创造亚当》彩蛋（1.0.0，站位 `CreationLayout` + 会话 `CreationSession`）；对真实世界的反应 `SystemReactions` / `SystemEventReactions` / `WeatherReactions` / `InputReactions`；`ChatLog`、`Diary` |
| `Social/` | 宠物语言：`Language`（编码、三种文字、翻译）、`Phrasebook`（翻译词库）、`Dialogue`（对话决策） |
| `Memory/` | 长期记忆：`MemoryStore`（存盘、关系）、`PetMemory`（统计、成长、照顾、里程碑、日记）、`EventLog`、`Persistence`、`MilestoneBook` |
| `Audio/` | 合成音效：`SoundEngine`（接口和缓存）、`Synth`、`CueLibrary`（每个音效的乐谱）、`Speech`（字节念成宠物语）、`AudioOutput` |
| `UI/` | 翻译器、成长档案、日记窗口 |
| `Species/` | `Pose`（接口）、`Species`（物种、性格、声线）、各物种绘制器、`Props`（道具层）、`Props/SpeechBubble`、`Effects`、`RenderKit` |
| `Species/Clawd/` | Clawd 逐帧数据（生成文件）、解码和挂载点 `ClawdClip`、部件画法 `ClawdParts` / `ClawdPoses` |
| `Core/` | 数学小工具：向量运算、`lerp`、`smoothing`、`Spring` |
| `scripts/` | 打包 `build.sh`、提取 Clawd 数据 `extract-clawd.py`、探针 `probe.swift`、把选定的 1024 图标做成 `.icns` 的 `make-icns.sh`（1.0.0，还没接进 `build.sh`） |

---

## 2. 坐标系（最容易出错的地方）

| 场合 | 原点 | y 方向 | 单位 |
|---|---|---|---|
| Cocoa / `Pet.pos` / `WorldModel` 里的平台 | 主屏左下角 | 向上 | 点 |
| `CGWindowListCopyWindowInfo` 返回的窗口 | 主屏左上角 | **向下** | 点 |
| 绘制器 `draw(in:pose:metrics:)` | **脚底中心** | 向上 | 点 |
| Clawd 精灵数据 | 精灵左上角 | **向下** | 精灵像素 |
| Codex 参考画布（`P(x, y)`） | 192×208 格子左上角，脚底在 (96, 199) | **向下** | 参考像素 |

- `WorldModel.toCocoa` 负责 CG → Cocoa 的换算。
- `Pet.pos` 是**脚底中心**的位置。宠物窗口（画布 `max(300, 身宽×4)` × `身高+180`）里脚底固定在 `anchor = (宽/2, 30)`，`syncWindow` 用它算窗口位置。
- 探针打印的 `feetY` 是 CG 坐标（y 向下），数值越大越靠屏幕底部。

---

## 3. 每帧发生了什么（`Pet.update`）

1. **`updateNeeds`**
   - 精力：睡觉时每 35 秒回满；醒着时活动状态约 220 秒耗尽、静止约 400 秒耗尽，再乘以 `sleepiness`。
   - 无聊：每 50 秒涨满，当前行为的 `boredomRelief` 会抵消。
2. **`updateReaction`**：反应（`Reaction`）倒计时。被摸时定时冒爱心。
3. **`senseCursor`**
   - 鼠标在身上慢慢移动（15~900 点/秒）累计 0.45 秒，算摸头。
   - 睡着时在 160 点内猛晃（>2000 点/秒）会吵醒它，带起床气。
   - 醒着时鼠标在 70 点内飞速冲过（>2600 点/秒）会吓它一跳。
4. **`stepPhysics`**：按 `support`（脚下踩着什么）分六种情况。
   - `.air`：重力、撞墙反弹、撞菜单栏、单向平台落地检测（只在下落时检查）。
   - `.floor`：贴地走路。走到另一块更低的屏幕时会掉下去。
   - `.window(id)`：跟着窗口移动。窗口消失就掉下去；被猛地往下拉会腾空；被猛甩会被甩飞。
   - `.dragged`：跟着鼠标走，同时记录拖动速度，松手时用来甩出去。
   - `.mount`：站在 / 坐在另一只宠物身上（`mount` 指向它，`mountSitting` 区分站头顶和被背着），每帧放到对方的挂载点上。对方被拎走、飘走、消失时掉下来。
   - `.floating`：被鼻涕泡带着往上飘，到屏幕顶后左右晃，泡泡破了就掉下来，落地懵一下。
   - 往下掉时会先检查同伴头顶（单向平台），所以把一只拖到另一只头上松手就会站上去。
5. **`brain.update`**：执行当前行为，或者挑一个新行为（见第 4 节）。
6. **`updateParticles`**：粒子特效。
7. **`updatePose`**：用弹簧和插值算出这一帧的 `PetPose`（见第 6 节）。
8. **`syncWindow`**：移动窗口。只有鼠标在身上时才接收点击，其余区域点击穿透到下面的窗口。

---

## 4. 行为系统（效用 AI）

**不是大模型**，就是普通的打分函数，不需要网络和 API Key。

### 选择流程（`Brain.update`）

1. 当前行为的 `update` 返回 `false` 就结束它，随机冷却 0.3~1 秒。
2. 每 0.8 秒、并且 `pet.canThink` 时（站在地上，没有在做阻断性的反应）思考一次：
   1. `Behaviors.propose` 列出所有候选和基础分。
   2. 每个分数乘以性格权重 `personality.weight(key)`，再乘 0.85~1.15 的随机扰动。
   3. **空闲时**：分数取三次方后加权随机。高分大概率被选中，低分偶尔也有机会。
   4. **正在做事时**：只有最高分 > 当前分 × 1.35 + 0.25 才切换，避免来回抖动。
3. 外界打断（被拎起、吓到、摔晕、被吵醒）调用 `brain.cancel`，当前行为的 `stop` 会被调用。

### 现有行为

| key | 基础分 | 说明 |
|---|---|---|
| `idle` | 0.3 | 发呆 / 伸懒腰 / 左右看 / 原地小蹦，随机一种 |
| `wander` | 0.15 + 无聊×0.6 | 在当前平台上走一段 |
| `gesture` | (0.18 + 无聊×0.45) × 爱玩（`Behaviors.gestureScore`） | 做一段整段动作，具体哪个由 `pickGesture` 按稀有度档位和性格挑（见 5.2「稀有度分档」）。Codex 的性格权重 `"gesture"` 是 0.65，把爱玩带来的偏高压回和 Clawd 差不多 |
| `sleep` | 困²×2.2 (+0.6 安静模式) | 困度 > 0.45 才出现；打哈欠 → 睡 → 睡饱伸懒腰 |
| `watchCursor` | 0.35 + 0.3×好奇 | 鼠标在 320 点内并且在动 |
| `chaseCursor` | (0.2 + 无聊×0.6) × 爱玩 | 鼠标在 500 点内、高度差 150 内；追上了就扑 |
| `jumpUp` | (0.15 + 无聊×0.45) × 冒险 | 找一个 25~300 点高、够宽的窗口顶跳上去 |
| `hopDown` | (0.08 + 待久了×0.35) × 冒险 | 走到窗口边，探头看一下再跳下去 |
| `greet` | 0.7 × 社交 | 另一只在 500 点内、同一高度；每对 40 秒最多一次 |
| `chat` | (0.08 + 无聊×0.3) × 社交 × (1 + 好感/2) | 两只都闲着、在同一高度 450 点内；开一个对话会话。打架冷却期（15 分钟）内不对这只同伴出现（`invite`、`hideSeek`、`provoke` 同样） |
| `invite` | (0.06 + 无聊×0.35) × 爱玩 | 邀请一起玩（背人 / 叠罗汉 / 模仿），答应了就开对应会话 |
| `provoke` | 积怨 × 脾气 × 0.8 | 积怨 > 0.35、且上次打架过去 40 分钟以上时，去挑衅对方 |
| `sleepTogether` | 困 × 1.6 × (0.5 + 好感) | 同伴在附近睡着、自己也困、好感 > 0 |
| `complain` | 0.12～0.25 | 饿、渴、脏的时候冲主人（鼠标）抱怨 |
| `stealFood` | (0.25 + 饿) × 爱玩 × 0.8 | 同伴手里有吃的 |
| `chaseCursor` 加成 | ×1.8 | 另一只也在追鼠标时（抢鼠标） |
| `hot` | 0.35 + 0.5 × 热度 | 0.4.0。CPU 近 20 秒平均 > 80%，热度 = (CPU − 0.8) / 0.2；扇扇子冒汗 |
| `cramped` | 0.3（很紧 0.7） | 0.4.0。内存压力警告 / 严重；跑到同伴身边挤着发抖 |
| `offline` | 0.5 | 0.4.0。断网；举着天线找信号 |
| `lowBattery` | 0.5 | 0.4.0。没插电且电量 ≤ 20%；蹲着没精神、打哈欠 |
| `nagSleep` | 0.6 | 0.4.0。深夜（0:00～4:59）你 20 秒内动过电脑、没在开会；走到鼠标下面催你睡觉，冷却 15～30 分钟 |
| `snowman` | 0.45 | 0.4.0。下雪；在旁边堆雪人 |
| `watchTyping` | 0.5 | 0.4.0。你在打字（需要输入监控权限）；凑到光标旁边坐着盯着看，跟着掏小电脑敲。主要靠开始打字时直接叫一只过来（见 8.6），这条候选只是补充 |
| `edgeTeeter` | (0.5 + 0.4×好奇) | 0.4.0。站在窗口顶、走到了边上；脚下一滑站不稳，85% 稳住 |
| `pushOff` | 0.3 × 使坏度 | 0.4.0。和同伴站在同一个窗口顶、对方靠着窗口边、不在打架冷却期；使坏度 = 爱玩 × (0.6 + 积怨×1.5 − 好感×0.4)，> 0.2 才出现；绕到身后推它下去（见 8.6） |
| `creation` | 0.04 × (0.5 + 好感) | 1.0.0 彩蛋《创造亚当》。不是安静模式、两只都出现 10 分钟以上、能配对（320 点内、都醒着闲着）、站在同一块平台上、好感 ≥ 0.35 且积怨 < 0.25、不在打架冷却期、站位放得下（见 8.8）、全局冷却好了（4～8 小时，存在 `UserDefaults` 的 `creation.nextAt`，重启也记得） |

0.4.0 新增的候选都在 `Behaviors.propose` 末尾按组加入（`systemCandidates`、`systemEventCandidates`、`weatherCandidates`、`inputCandidates`、`pushOffCandidates`、`edgeCandidates`），都要求站在地上，每个 key 各自有冷却（`pet.systemCooldown` / `systemReady`），权重键就是表里的 key。

不在打分里、由事件直接触发的：`cursorShake`（主人晃鼠标）、`care`（菜单里喂食 / 喂水 / 洗澡）、系统事件的反应（`SystemEventReactions`，见 8.6）、串门 `visitSpace`（切桌面时 `Spaces` 调）、探身子时你切走了退回来的 `stepBackIn`（`Spaces.pullBack` 调）、扒住窗口侧边 `grabbedWindow`（松手时 `grabWindowSideIfNear` 调）、开始打字时凑过来的 `watchTyping`（`InputWatcher.onTypingStart` → `WatchTypingAction.invite`）、推完窃笑 `snicker` 和被推下去生气 `pushedAngry`（`PushOffSession` 推出去之后直接接上）。

### 反应（`ReactionKind`）

反应优先级高于行为：`dizzy` / `surprised` / `petted` / `grumpy` 会取消当前行为，`happy` 不会。
反应期间表情由反应决定（见 `updatePose` 里的表情优先级）。
**注意**：在双宠会话里要表现头晕之类的反应时，直接设 `pet.reaction`，不要调 `react()`，否则会把会话打断。

### 双宠会话（`PairSession`）

两只一起做的事都是一个会话对象（`Brain/PairSession.swift`、`Brain/Social.swift`，后来加的在各自的文件里：`PushOff.swift`、`Creation.swift`）：

- 两只各执行一个 `SessionAction`，指向同一个会话。只有发起方 `a` 每帧调用一次 `session.step`，`b` 只看会话结束了没有。
- 任何一方被拎走、被撞飞、被送回家，`session.partnerLeft` / `bothPresent` 会让会话结束，两边各自收场，不会有一方傻等。每个会话都有超时。
- 开会话：`XxxSession(a, b).begin(key:ctx)`；在打分里用 `StartSessionAction` 包一层。
- `MACLINGS_LOG=1` 时会打印每个会话结束的时长和原因（`⏹ ChatSession 结束（12.0s）……`）。

| 会话 | 流程 |
|---|---|
| `ChatSession` 对话 | 走近 → 轮流说话。每句：`Dialogue` 选意思 → `Language.encode` 成字节 → 按说话者的 `Script` 写成文字 → 冒气泡、`SoundEngine.speak` 念出来、记进翻译器 → 听者**只拿到文字**，`Language.read` + `decode` 解回意思 → `Dialogue.impact` 改关系和心情 → `Dialogue.reply` 决定回什么、有什么后果。带后果的最后一句说完才执行后果 |
| 后果 `Consequence` | `.quarrel` 进入吵架（头上冒 💢）；`.fight` → `FightSession`（打架冷却期内改成 `Social.coolOff` 分开冷静，不再动手）；`.sulk` → `SulkSession`；`.reconcile` 和好（冒爱心、积怨减少）；`.accept(topic)` → 背人 / 叠罗汉 / 模仿；`.decline` 失望 |
| `FightSession` 打架 | 走近 → 先真打 2～3 个回合（`skirmish`：一只出拳 `.punch`，0.22 秒后打中，被打的 `.hurt` 往后弹；被打退了先凑过去再出拳；一般是挨打的还手，偶尔同一只连打）→ 打急了两只钻进烟尘团（身体隐藏，由平滑画风的那只画烟尘；烟尘里伸出双方颜色的手脚 `props.fightLimbs`，往外飞零食、袜子、螺母、骨头）→ 按胆量、脾气和运气分输赢，输的贴创可贴、头晕被弹开 → 自动进入生闷气。真打阶段卡住超过 3 秒也直接进烟尘 |
| `SulkSession` 生闷气 | 背对背，各自时不时偷看；两只同时偷看就被抓到，赶紧转回去 → 结束后按两只的"软度"（好感 − 积怨/2 − 脾气 + 随机）决定：开口的概率 0.15～0.9，脾气软的那只先开口（`.afterFight`），可能和好也可能继续僵；不开口就 `Social.coolOff` 各走各的 |
| `CoolOffAction` 分开冷静（不是会话） | 脾气大的那只跺跺脚（跺完再走，最多等 3.2 秒）、走开 220～380 点，背对着对方坐着生闷气；留下的那只跺跺脚、转过身去。10～18 秒，期间 `canPair` 算忙，谁也不找谁 |
| `PiggybackSession` 背人 | 骑的那只走到旁边跳上背 → 下面那只驮着走几段 → 跳下来，冒爱心 |
| `StackSession` 叠罗汉 | 跳上同伴头顶 → 站高了看能不能跳到更高的窗口，能就跳，不能就挥挥手跳下来 |
| `ImitateSession` 模仿 | 一只做动作，另一只学；不会的动作就乱学一个，被笑 |
| `PushOffSession` 使坏（0.4.0） | 被推的朝窗口外发呆 → 使坏的（会 `tiptoe` 的先踮脚张望）放慢脚步绕到它里侧 → 出拳 0.22 秒后一推，被推的飞出窗口边 → 会话结束，使坏的换成 `SnickerAction` 窃笑，被推的落地后换成 `PushedAngryAction` 冲上面生气。细节见 8.6 |
| `CreationSession`《创造亚当》（1.0.0） | 上帝走到站位再远 26 点的地方 → 互相看一眼 → 亚当半躺伸手、上帝飞起来鼓开红斗篷伸手 → 上帝按两个手尖的实际距离慢慢飘过来，停在指尖相隔 6 点处 → 停住 1.5 秒 → 指尖放电 0.9 秒（滋啦声）→ 两只被电得往上一蹿 → 落地头晕 → 一起笑、冒爱心。细节见 8.8 |

所有宠物说过的话在 `ChatLog.shared`，菜单里的"翻译器"读它。

---

## 5. 扩展指南

### 5.1 加一个新行为

1. 在 `Behaviors.swift` 写一个类实现 `PetAction`：
   - `key`：唯一字符串，也是性格权重的 key。
   - `start`：开始时做的事（开始走路、设置视线等）。
   - `update`：每帧调用，返回 `false` 表示做完了。
   - `boredomRelief`：做这件事时每秒消除多少无聊，可选。
   - `stop`：默认调用 `pet.resetActionState()` 清理状态。行为留下了别的状态，就要自己清理。
2. 在 `Behaviors.propose` 里加一条 `Candidate`，写好出现条件和基础分。
   - 分数大致在 0~1 之间，参考上表。
   - 和鼠标相关的行为，安静模式（`ctx.quiet`）下记得不要出现。
3. 想让某个物种更爱或更不爱做，在 `SpeciesRegistry` 的 `weights` 里加 `"key": 倍数`。

**行为能用的 Pet API**

- 移动：`walk(to:speed:)`、`stopWalking()`、`hop(vy:vx:)`、`jump(to:)`
- 动作：`playGesture(_:)`、`stopGesture()`
  - **整段动作和走路不能同时做**：`playGesture` 会让它停步；两个绘制器只要 `pose.gesture` 有值就画动作的帧、不画走路。所以"先挥手再走"要先 `playGesture`，等 `gestureDone` 再 `walk`；**不要**先 `walk` 再紧接着 `playGesture`（走路会被取消）。
  - 放完的动作（`gestureDone`）不会自己清掉，但一走路就清：`walk(to:)` 里清一次，每帧走着时再检查一次（边做边走、做完还在走的情况）。不清的话会定在最后一帧整只滑过去。
- 姿态：`lookOverride`、`expressionOverride`、`armRaiseTarget`、`armWiggle`、`crouchTarget`、`isSleeping`
- 反应和特效：`react(_:_:)`、`spawnHearts(_:)`、`notice(_:)`
- 只读状态：`pos`、`support`、`isGrounded`、`walkArrived`、`gestureDone`、`needs`、`timeOnSupport`、`walkableRange(_:)`

### 5.2 加一个整段动作（Gesture）

整段动作是有名字的一段动画（挥手、草裙舞……）。行为层只说"做哪个"，每个物种自己决定怎么画、会不会做。

整段动作 `Gesture` 有两类：
- `.intent(Intent)`：通用意图，行为层按含义调用（挥手、出拳、吃东西、生闷气……）。在 `Pose.swift` 的 `enum Intent` 里加 case；闲着时能随便做的，在 `idleFlourish` 里返回 true。
- `.special("名字")`：某个物种独有的特写（草裙舞、敲电脑……），不需要改 `Pose.swift`。

1. 决定是意图还是特写。
2. 在会做这个动作的物种的绘制器里：
   - 在 `gestures` 里返回它的时长范围。一次性动作上下限相同；循环动作给一个随机范围。
   - 在 `draw` 里根据 `pose.gesture` 和 `pose.gestureTime` 画出来。
3. **定档**：给它写一条 `GestureInfo`（三语名字、稀有度档位 `tier`、`calm`、`noisy`、`drowsyBoost`，见 `Pose/GestureInfo.swift`）。意图写在 `Intent.info` 的 switch 里（漏了编译不过）；只有一个物种会的特写写在 `Species/<物种>/<物种>Species.swift` 的 `specials` 里；好几个物种都会的写在 `Brain/GestureCatalog.swift` 的 `shared` 里。特写漏写、写重、和意图重名，或者性格权重里的名字写错，`MACLINGS_REGISTRY_TEST=1` 会报（`scripts/verify.sh` 会跑）。`tier` 不写就是没定档：按"普通"算，运行日志也不记它。`pickGesture` 会自动把它算进候选。档内再用性格权重 `"gesture.<名字>": 倍数` 调物种差异。
4. 想在特定场景触发（比如打招呼挥手），在对应行为里调用 `pet.playGesture(.intent(.xxx))`。返回 `false` 表示这个物种不会，要准备退路。

**两个物种都会、要对拍子的特写**（1.0.0 的弹电吉他 `.special("guitar")`）：节拍写在共用的 `Species/GuitarRiff.swift`（一格 1/12 秒、一拍 5 格、三段各 4 拍，一圈 5 秒：groove 睁眼头顶冒音符 → solo 闭眼一拍扫两下、弦上迸火花 → rock 琴头扬起 ^ ^）。两个绘制器、道具层的火花音符、扫弦声都按 `gestureTime` 查这张表，不判断物种。挂载点约定：`hand` 按琴颈，`otherHand` 扫弦（火花从这里迸出），音符从 `headTop` 飘。稀有度是**传说档**（有声音，几天一次），同一时间只允许一只弹，只在第一段开头响扫弦。性格权重 Clawd `gesture.guitar` 0.45、Codex 0.6（除期望间隔）；没标 `calm`，安静模式不弹。

#### 稀有度分档（1.0.0，`Brain/GestureRarity.swift`）

闲置整段动作分 6 档，每个动作的档位写在它的 `GestureInfo.tier` 里，用 `GestureCatalog.info` 查（性格权重决定档内偏好）。

| 档位 | 机制 | 期望频率（单只，整天醒着） | 动作 |
|---|---|---|---|
| 常见 | 基础权重 1 × 性格权重 | 每个几分钟一次 | lookAround、think、stretch、laptop、yawn、idea |
| 普通 | 基础权重 0.5 | 每个 10～25 分钟一次 | wave、cheer、desktop、sway、meditate、tapFoot、tiptoe、turnAround、point |
| 偶尔 | 基础权重 0.2 | 每个半小时～两小时一次 | excited、dance、march、paw、kick |
| 少见 | 冷却：最短 40 分钟 + 额外等待均值 110 分钟 ÷ 性格权重 | 整档合计每小时 1 次以内（Clawd 合计约 19 次 / 天；每个动作约 3～5 小时一次） | hula、spark、confetti |
| 稀有 | 冷却：最短 1.5 小时 + 2 小时 ÷ 性格权重 | 一天几次（breakdance 约 3 次） | breakdance |
| 传说 | 冷却：最短 24 小时 + 24 小时 ÷ 性格权重 | 几天一次，一天都没有很正常（guitar 约 2.5～3 天一次，60%～70% 的日子没有） | guitar |

- **常见 / 普通 / 偶尔**：没有冷却，按"基础权重 × 性格权重"在可做的动作里抽签（困了标了 `drowsyBoost` 的 meditate 再加成）。
- **少见及以上（冷却档）**：每只宠物每个动作有一个"下次可做时间"。开始做的那一刻（`Pet.playGesture` → `noteGestureStarted`，不管是闲置还是别的行为触发）重新抽：现在 + 最短间隔 + 指数分布的额外等待（均值 = 档位额外均值 ÷ 性格权重，权重夹在 0.2～3）。到点之后以基础权重 0.6 × 性格权重参加抽签，一般几分钟内就会被抽中。性格权重仍然起作用：Codex `gesture.guitar` 0.6 比 Clawd 0.45 等得短。
  - 时间按**墙上时间**算，存在档案 `PetStats.gestureNextAt` / `gestureLastAt`（见 8.1），App 重启、电脑关机都接着算。
  - 第一次遇到（新宠物、旧档案里没有这个字段）不算"马上可做"：在 0 到一个平均间隔之间随机放一个时间，免得升级后第一次启动两只同时弹吉他。
  - 同一只两次冷却档动作至少隔 20 分钟（`GestureRarity.cooldownGap`），电脑关了一夜、几个同时到期时不会扎堆。
  - 没有长期记忆（快照、统计模拟）时时间表只在内存里。
- **吵的动作**（`GestureInfo.noisy`，目前只有 guitar）：同一时间只允许一只做（`pickGesture` 看到同伴在弹就不挑，`GestureAction.start` 再检查一次）。吉他只在第一段开头响一次扫弦。
- **模仿游戏**（`ImitateSession`）不拿冷却档的动作来模仿，"乱学一个"也不挑；其余按档位基础权重挑。
- 《创造亚当》的 `reclineReach` / `flyReach` 不是闲置动作（不是 `idleFlourish`），不定档，频率由 `creation` 候选自己的 4～8 小时全局冷却管（见 8.8）。
- 运行日志：冷却档的每次一行（`🎭 codex guitar（传说）`），常见～偶尔太多（两只每小时上百次），每 10 分钟心跳后合成一行按物种、动作计数，免得把退出原因冲出 1 MB 的轮转。

**给新动作定档的原则**

1. **有声音、特别吵的特写优先往稀有端放**（吉他有扫弦声，所以比没声音的霹雳舞更稀有，放传说档），并标上 `noisy: true`。
2. 动静大、占屏幕、看多了会腻的大特写（满地彩带、草裙舞、火花）放少见；霹雳舞这类长时间的大动作放稀有。
3. 安静、短、像"发呆的一种"的放常见；一般的手势放普通；动静稍大的放偶尔。
4. 定完跑统计入口确认：`MACLINGS_GESTURE_STATS=1 MACLINGS_DATA_DIR=<临时目录> .build/debug/Maclings`（见第 10 节），看两物种的"每 24 小时"和"某天一次都没有"是否符合上表。

**Clawd 加动作**：在 `ClaudeRenderer.specs` 里加一行 `Spec`，填精灵名、起始帧、结束帧或循环区间、帧率。
用 `MACLINGS_CLIPS` 生成动画总览图来查帧号。

**Codex 加动作**：在 `CodexRenderer` 里加一个 `Row`（每帧时长 + 每帧的 `Rig` 骨架参数），然后在 `pick` 里接上。

**两只配合、要对齐位置的意图**（1.0.0 的 `reclineReach` / `flyReach`，见 8.8）：两只站在同一块平台上，行为层只能左右挪，所以手尖的**高度**是写在 `Intent` 里的跨物种约定（`Intent.reclineTipHeight` 25.5 点、`flyTipHeight` 28.5 点，v3 起；v1、v2 是 19.5 / 22.5），**水平距离**由行为层按挂载点 `hand` 算。新物种实现这两个意图时：手尖 `hand` 给看得见的最外沿（不是手的圆心），高度照约定；做完先跑 `MACLINGS_SNAPSHOT_SET=creation` 看四种搭配的指尖放大图。这种"摆好就一直保持"的意图：开头一段摆姿势，之后循环保持动作，`gestureTime` 超过时长也照样画保持的样子，由行为层 `stopGesture()` 收；不要标成 `idleFlourish`，模仿乱学时也排除掉（`CreationSession.gestures`）。

### 5.3 加一个新物种

1. 写一个绘制器实现 `PetRenderer`：
   - `draw(in:pose:metrics:)`：坐标原点在脚底中心、y 向上。
   - `gestures`：会的整段动作。不实现就是什么都不会，行为层不会让它做。
   - `anchors(for:metrics:)`：这一帧的挂载点（头顶、脸、嘴、手、背、身体框），必须和实际画出来的位置对应。道具、被背的同伴、鼻涕泡都放在这里。
   - `style`：`.pixel(格子大小)` 或 `.smooth`，道具层按它画。
   - 被动站姿（`Stance` 的 dragged / air / carried / floating）必须都能画，还有 carrying、sit。
   - 一个 `static let metrics`：身体宽度（也决定碰撞和走路边界）、总高度、眼睛高度（用来算视线方向）。
2. 在 `SpeciesRegistry` 里加一个 `PetSpecies`，写好性格数值、声线 `Voice`、书写方式 `Script`，并把它放进 `all`。可选的：`menuBarIcon`（菜单栏图标帧的前缀，不填就不上图标）、`starter`（第一次运行就领养）、`owner`（角色属于哪家公司，关于面板的归属说明用）。
3. 快照模式会自动给它画一行，用来检查各种姿态；`MACLINGS_SNAPSHOT_SET=v2` 检查新姿态、意图、道具和气泡，`=scenes` 检查和别的物种叠在一起。

**画的时候要照顾到的姿态字段**：`facing`（朝向，正负号）、`expression`（7 种表情）、`dragged`、`grounded` 和 `velocity`（空中）、`moveSpeed` 和 `moveTime`（走路）、`sinceLanded`（刚落地）、`crouch`（蓄力）、`gesture`。
其余字段（挤压、倾斜、手臂、腿悬空等）是给矢量画风用的，用不上可以忽略。

### 5.4 加一种反应

1. `ReactionKind` 里加一个 case。
2. `Pet.react` 里决定它会不会打断行为、触发时要做什么（冒汗、蹦一下等）。
3. `Pet.updatePose` 的表情优先级里决定它对应什么表情。
4. 在合适的地方调用 `pet.react(.xxx, 持续秒数)`。

### 5.5 感知一样新的真实世界的东西（0.4.0）

先分清是**持续的状态**还是**一次性的事件**：

- **持续的状态**（CPU 热、电量低、下雨、在打字）：
  1. 在 `World/` 里对应的单例上加一个只读属性（`SystemMonitor.status`、`SystemEvents.lowBattery`、`Weather.raining`……），再加一个 `fakeXxx` 覆盖值和对应的 `MACLINGS_FAKE_*` 环境变量。
  2. 在 `Brain/` 对应的 `xxxCandidates` 里加一条候选，用 `pet.systemReady("key")` 判断冷却，在行为的 `start` 里 `pet.systemCooldown("key", 秒数范围)`。
  3. 只是换装（伞、墨镜、围巾）的不要做成行为，在 `Pet.applyWeather` 这类每帧函数里写 `props` 的开关，道具层按挂载点画。开关一变不要直接画出来，戴上 / 收起的过程按 5.6 走。
- **一次性的事件**（你回来了、切深色、截图）：
  1. 在 `SystemEvents.Event` 里加一个 case，检测到时调 `fire(.xxx)`。外部模块（比如 `InputWatcher.onScreenshot`）也走 `SystemEvents.shared.fire`。
  2. 在 `SystemEventReactions.react` 里决定怎么反应。大多数用 `GestureSequenceAction`：每一步给几个备选动作，取这个物种会的第一个，都不会就跳过。正在和同伴做事、被拎着、在空中的不打断。
  3. 在 `scheduleFakeEvents` 的名字表和调试菜单的"假装：……"里各加一项。
- 都要在调试菜单（`showOffMenu`）里加假装开关，并在 `MACLINGS_LOG=1` 时打印状态变化。需要权限的（输入监控、辅助功能），没给权限时要安静地什么都不做，给了之后能自己装上（`InputWatcher` 每 10 秒重试一次）。

### 5.6 加一样戴的 / 拿的东西（0.4.0）

**约定**：戴的东西、拿的东西都要有过程，不要一下子出现、一下子消失。戴的先从手里掏出来，再挪到戴的位置；摘下来倒着走一遍。拿的从手里由小变大地冒出来。现成的睡帽、墨镜、围巾、伞、手持道具都是这么做的（见 7.3）。

1. **戴的东西**（帽子、眼镜、围巾、伞这类有开关的）：
   1. 在 `PropState` 里加开关 `xxx` 和进度 `xxxOn: CGFloat?`（0 没戴 … 1 戴好，nil 表示没人管）。
   2. 在 `Pet.animateWear` 里加一行 `step(&props.xxxOn, props.xxx)`，进度就会按开关自己推（戴上约 1 秒、收起约 0.6 秒）。
   3. 道具层用 `props.level(props.xxx, props.xxxOn)` 取进度，画的时候包在 `s.putOn(进度, at: 戴的位置) { … }` 里；举在手里撑开的（伞）用 `s.pop`，开合跟着进度。
   4. `drawFront` / `drawBehind` 开头"有没有东西要画"的判断也要看 `level` 而不是开关，否则开关一关，收起的过程就被截掉了。
2. **拿在手里的东西**：加到 `HeldItem` 里就行。`props.held` 一换，`animateWear` 自动把 `heldIn` 归零，`drawFront` 已经用 `s.pop` 包好。注意放下时目前是直接消失的，没有收回去的过程。
3. 快照里进度是 nil，直接按开关画。想看中间过程，在 v3 快照里加一格把 `xxxOn` 设成 0.2、0.6 之类（参考"掏睡帽 0.2""戴睡帽 0.6"）。

---

## 6. PetPose：行为与外形之间的唯一接口

`Pet.updatePose` 每帧生成，绘制器只读。

| 字段 | 谁决定 | 含义 |
|---|---|---|
| `facing` | 走路方向 / 视线目标（有 60 点死区）/ 空中速度 | 1 向右，-1 向左，中间值是转身过程 |
| `turn` | 走路或横向飞行时 | 0 正面，1 四分之三侧面 |
| `scaleX/Y`、`tilt`、`lift` | 弹簧 | 挤压、倾斜、走路颠簸、呼吸 |
| `walkPhase`、`walkAmount` | 走路速度 | 程序化腿部动画用 |
| `look`、`watching` | `gazePoint` | 视线方向（长度 0~1）；是否正盯着某个东西 |
| `eyeOpen` | 随机眨眼 | 1 睁开，0 闭上 |
| `expression` | 反应 > 睡觉 > 被拎 > 行为指定 > 太困 | 7 种表情 |
| `armRaise`、`armWiggle` | 行为 + 被拎 / 吓到 | 举手、乱挥 |
| `dangle`、`dragged` | 在空中 / 被拎着 | 腿悬空晃荡 |
| `dizzy` | 头晕反应 | 头顶星星强度 |
| `gesture`、`gestureTime`、`gestureDuration` | `playGesture` | 正在做的整段动作和进度 |
| `velocity`、`moveSpeed`、`moveTime`、`sinceLanded`、`crouch` | 物理和行为的原始状态 | 给逐帧动画选帧用 |
| `stance` | 物理状态 > 行为指定（`stanceOverride`）；被行为定住（`pet.perch`）时虽然是 `.air` 也取行为指定的 | stand / walk / air / dragged / carried / carrying / sit / floating，以及 0.3.0 起的地形站姿和 1.0.0 的门边探头 `peekSide`（原点约定见 `Pose.swift`） |
| `stanceProgress` | 翻上窗口顶的进度 > 行为指定（`stanceProgressOverride`） | 过渡站姿的进度 0…1（mantle、peekSide） |
| `props` | 各系统写进 `pet.props`；生气、泡沫、湿身由设置它的行为每帧维持，没人维持就在 `Pet.settleTransientProps` 里慢慢消掉 | 鼻涕泡、脏、伤、手里的东西（食物、水、扇子、天线）、泡沫、湿、生气、睡帽、打架烟尘和伸出来的手脚、天气换装（伞、墨镜、围巾、雪花、雪人）；戴上 / 收起和掏出来的进度（`nightcapOn`、`sunglassesOn`、`scarfOn`、`umbrellaOn`、`heldIn`，见 7.3）；1.0.0《创造亚当》的红斗篷 `cloak` / `cloakOn` 和指尖电光 `zap` / `zapTo`（见 7.3、8.8） |
| `speech` | 对话会话、抱怨 | 头上的气泡（文字、显示到第几个字、情绪） |
| `hidden`、`castsShadow` | 打架、站在同伴身上 | 身体隐藏（道具照画）、要不要画影子 |

**两只的画法不一样**（见 `docs/ROADMAP.md` 第三节的决定）
- **Clawd**：原版 25 套动画逐帧播放，保持逐像素一致；原版没有的新姿势用同一个网格上的方块部件拼。
- **Codex**：矢量画，每帧原画对应一组 `Rig` 骨架参数，同时用 `tilt` 和 `scaleX/Y` 叠加弹簧效果。

---

## 7. 两个物种的实现细节

### 7.1 Clawd（`ClaudeRenderer` + `Clawd/`）

- **数据来源**：`scripts/extract-clawd.py` 从 `/Applications/Claude.app/Contents/Resources/app.asar` 里的 `clawdQuestEngine-*.js` 提取，生成 `ClawdSprites.swift`。**不要手改生成文件**，Claude 更新后重新运行脚本即可。
- **数据编码**（沿用原版）：
  - `base`：每个像素一个 base36 字符，是调色板下标，`.` 表示透明。
  - `deltas`：后续每帧相对上一帧的改动，逗号分隔的"base36 位置 + 1 个值字符"。帧多的动画在原版里写成 `"...".split("(")`，脚本会先展开。
  - `box`：身体包围盒 `[x, y, w, h]`，锚点取它底边中点（脚底）。
- **解码**：`ClawdSprites.clip(name)` 第一次用到时解码并缓存，每帧的 `CGImage` 也是懒生成。
- **尺寸**：`ClaudeRenderer.pixel = 3`，每个精灵像素 3 点。原版游戏里约 4.8 点。
- **选帧优先级**（`pick`）：被拎 → 空中（按竖直速度选 Jumping 的第 5/6/7/10/11 帧）→ 刚落地（第 13/14 帧）→ 头晕 → 整段动作 → 走 / 跑（速度 > 75 点/秒算跑）→ 睡觉、开心、吃惊、困 → 蓄力 → 站着只转眼珠。
- **空中帧对齐**：原版会把空中帧的脚底挪回第 0 帧的高度（`jumpShift`），被拎和吃惊时也要用，否则会凭空浮起来。
- **转眼珠**：`LookingAroundEyesOnly` 每帧的眼睛重心算出偏移表，按视线方向挑最近的一帧（原版算法）。
- **朝向**：精灵默认朝右，朝左时整体镜像。转眼珠的帧不镜像。
- **挂载点**：`ClawdClip` 解码时逐帧算好（身体 = 身体色构成的最大实心矩形；眼睛按颜色、只在身体框附近找；手 = 贴着身体的肢体块沿外伸方向最远的一格）。不可靠的帧（霹雳舞翻转、Spark 最后一帧）沿用前一帧。`pick()` 返回 `Pick`，`draw` 和 `anchors` 共用同一套换算。
- **新姿势**（`ClawdParts` 部件 DSL + `ClawdPoses`）：4 种站姿（被背、背人、坐、飘）和 16 个原版没有的意图。选帧优先级：被拎 → 站姿 → 空中 → 刚落地 → 头晕 → 原版动作 → 《创造亚当》 → 部件意图 → 走 / 跑 → 表情 → 蓄力 → 转眼珠。
- **《创造亚当》的两个姿势**（1.0.0，`Clawd/ClawdCreation.swift`）：半躺伸手 `reclineReach`、飞来伸手 `flyReach`，也是按原版格子用 `ClawdParts.R` 方块拼，不缩放、不旋转。
  - 半躺（v3，照原画里的亚当）：整个人顺着一道从左上往右下落的坡斜躺：头和肩在左上，屁股在中下（离地 4 格），近腿（身体色）顺着坡往右下伸直、每 2 格落 1 行，脚踩在最右下的地上；远腿（阴影色，画在后面）膝盖曲起、顶到前手小臂下面，脚收回来踩在近腿上；后手胳膊肘撑在左上方的坡面上；前手从肩膀往右伸、微微抬一格，小臂搭在膝盖上，过了膝盖手腕往下垂，指尖 8.5 格高。坡面写在帧的 `bank` 里，经挂载点 `PetAnchors.seat` 交给道具层画一道土坡（见 7.3），App 里在平地上也是躺在这道坡上；图标里不画这道小坡（`props.seatHidden`），改画整片山坡。
  - （v2，已被 v3 取代）身体还是 16 × 12 那么多格，分成四段、每段 3 行，往上每段往后退 3～4 格（脑袋那段少退一格，像抬头看上帝），用台阶表达往后靠的斜线；眼睛还是原版 2×2（脸不歪）。后手从后背下段斜着撑下去、胳膊肘撑地（不贴着背，背上的台阶才看得出来）；近的那条腿膝盖高高曲起成 "^"，远的那条顺着地往前伸；前手从肩膀斜着往上抬两格、小臂搭在膝盖尖上，和脑袋之间空出天空（v1 的手臂和上身同一高度，连成一条横杠，像张桌子），过了膝盖手腕一格一格往下垂，最后一格是指头。保持时偶尔呼一口气（脑袋那段沉一格）、指头往前探一格。
  - 飞来（v4 起的画法；v5 起默认是 Codex 演上帝，Clawd 只在角色互换时飞）：原版 16 × 12 的身子横着，头比指尖高 9 格；前手从身子前沿最下面两行水平地伸出去，接一个 3 格高的拳头和一格食指，指尖 16.5 格高；两条腿按 45° 的 2 格台阶往后下方拖；后手往后上方搂着斗篷里的小天使。外面描一圈深色的格子（`clip(outline:)`，指尖前面那一列不描）。
  - 比站着宽得多，用自己的画布（72 × 48，脚底中心在 (36, 40)），不走 `ClawdParts.clip`（40 × 46 的画布会把伸出去的手裁掉）。挂载点全部手动给：台阶身体对不上自动算的"最大实心矩形"和"身体下部 4 行以上的肢体"。手尖 `hand` 是指尖那一格的外沿中点，高度按 8.8 的约定（8.5 格、9.5 格）。
  - 帧表 `Timeline`：开头几帧只放一遍，之后循环保持，`gestureTime` 超过时长也照样保持。
  - 这类新姿势先在格子上画字符草稿（B 身体、S 阴影、E 眼睛），在 3 点一格的缩小图上看轮廓认不认得出，再写成部件。这次试过把整个身体按 26.6° / 33.7° 旋转再取整，角会变尖、像宝石，不像同一只，所以用台阶。

- **腿部件**（0.4.0，`Clawd/ClawdLegs.swift`）：新姿势里的腿用 `ClawdParts.Leg` 描述每条腿在干什么（`down` 着地、`up` 抬起、`kickFront` / `kickBack` 踢），`ClawdParts.legs([...])` 生成矩形，不要再直接写腿的矩形。身体离地高度 `ground` 要和着地的腿一样长。用腿做文章的 Clawd 特写放在 `legSpecials`：点脚 `tapFoot`、踢一脚 `kick`、原地踏步 `march`、踮脚张望 `tiptoe`、刨地 `paw`，闲着时按性格权重偶尔出现（`gesture.tapFoot` 0.6、`kick` 0.5、`march` 0.5、`tiptoe` 0.6、`paw` 0.3）；开会时也用 `tiptoe` 蹑手蹑脚。害怕（`.scared`）时中间两条腿发软、抖得离地。调试模式下右键菜单的"做动作（调试）"可以让这一只直接做任意动作。原版 25 套动画不受影响。
- **爬窗口边**（0.4.0）：窗口侧边和屏幕边缘用同一套攀岩姿势（`ClawdTerrain.climbPose`，四条腿交替），以前"抱着边往上蹭"的 `hugCycle` / `hugStill` 不再用。`pose.climbHug` 现在只表示"爬的是窗口边"：手越过墙线伸进窗口那一侧（`climbGrip(reach:)`，近处的手露出两格，远处的手露出一个指尖）。

- **弹电吉他**（1.0.0，`Clawd/ClawdGuitar.swift`）：部件拼的原创画法。微侧身（身子右边两列阴影色、眼睛在 (2,2)、(9,2)），淡紫琴身、深色琴颈的电吉他斜抱在身前，琴头朝右上；rock 段换成更陡的琴颈。调色板在末尾追加了 4 种吉他色（琴颈用 0x2a2540，不用眼睛的黑，挂载点按颜色认眼睛）。吉他放在 `Fig.gear` 里：盖在身体和眼睛上、`over` 下面，**不参与挂载点计算**（`ClawdParts.clip` 先按不带它的样子算一份挂载点再整份换上，否则琴盖在身上会把身体框切小）；扫弦的手用 `Fig.hand2` 指定（画在身上，自动算不出来）。

### 7.2 Codex（`CodexRenderer`）

- **腿的统一画法**（0.4.0）：所有姿势的腿都走 `drawLeg(hip:foot:knee:)`。胯固定在身体底下（`hipX` 83 / 109，`hipY` 176），腿是顺着胯→脚方向的圆角长条（宽 18、圆角 8），自然长度 `legLength` = 23（原版站姿 176 → 199）。胯到脚比自然长度短时膝盖弯成两段（`knee` 指定往哪边顶），比 `legReach` 远时脚被拉回，所以哪个姿势的腿都不会忽长忽短。竖直的腿直接按原版矩形画，站姿和改动前逐像素一致（改腿之后用快照逐像素对比确认）。新姿势只需要给脚的位置，不要再单独写腿的长度。
- **攀岩的腿**（0.4.0，`climbFeet` + `drawFeetLeg` 的侧身分支）：侧身攀岩是上面统一画法的例外。
  - **胯**：侧身时两个胯都长在躯干靠墙的那一半（参考像素 x = 96 + 18 / 96 + 26），离墙还有一段距离，腿才能横着蹬到墙上。
  - **腿是直的**：不弯膝盖（`drawLeg(straight: true)`），从胯一直伸到脚踩的那一点。靠里的胯离墙更远，所以长度按到落脚点的距离算，夹在 `legLength`（23）到 46 参考像素之间，不受 `legReach` 限制。
  - **脚钉在墙上**：每一下有一只"撑着"的脚和一只"换步"的脚（按 `climbStep` 奇偶轮换）。伸手的前半下身子不动，两只脚都不动；拉身子的后半下，撑着的脚相对身子退一级（`climbStride`），在屏幕上就是钉在墙上不动，只改腿的角度；换步的脚同时迈一级，正好接上下一下当撑着的脚。两只脚的进度用和 `Pet+Climb` 里身体位移同一条慢起慢停曲线，所以对得上。
  - **落脚点**：以平时的落脚高度 `fBot`（脚底原点上方 4.4 点）为准，往上爬时撑着的脚从 +8 点（差不多胯的高度，腿几乎横着蹬墙）退到 −8 点，跨度正好一级 16 点；往下爬倒过来。扒着不动时按这一下拉完的位置摆。
  - 拉身子时身体没有额外的起伏（`lift` = 0），只有脑袋比身子晚一点跟上（`headDY` ±1.5 点）。
  - 为什么这么做见第 11 节；调试用 `MACLINGS_CLIMB_SEQ=1` 把一下攀爬拆开看（见 8.5）。
- **走路按距离迈步**（0.4.0，`gait` + `drawStrideLegs`）：走路是"帧序和每帧时长照搬原版"的例外。
  - 原版跑步行是 8 帧按时间放（7 × 120 ms + 220 ms），腿只前后平移 7 参考像素（约 2.7 点）。这里 Codex 每秒走几十点，着地的脚只跟得上身体的八分之一，看起来整只在滑。
  - 现在 `Pet` 按走过的距离推进 `pose.gaitPhase`（每圈左右各一步，步长 `PetMetrics.gaitStepLength(at:)`，Codex 是 2 × 12 × k ≈ 9.1 点；比 80 点/秒快时步长跟着变大，最多 1.25 倍）。绘制器用同一个函数算脚伸多远，两边一致，脚才钉得住。
  - 着地的半圈：脚相对胯从 +12 匀速退到 −12 参考像素，正好等于身体这半圈走的距离，在屏幕上不动；抬起的半圈：慢起慢落地往前迈，抬高 8（背着同伴走时 5）。
  - 胯固定在身体下面，腿斜着从胯伸到脚底（`Legs.stride`），抬脚时膝盖往前弯。腿长不变，所以着地的腿越斜胯越低：身体在两脚叉开时最低，约 1.3 点。手和同侧的腿反着摆，屏幕往前偏 9（和原版跑步行一样）。
  - Codex 走路速度同时从 85 降到 60：腿只有 23 参考像素（约 8.7 点）长，每秒 85 点要迈九步以上，碎得发虚。现在约每秒 6.6 步。
  - 调试：`MACLINGS_SNAPSHOT_SET=v3 MACLINGS_WALK_SEQ=1` 把一圈拆成帧，地上的红刻度跟着世界往后挪，着地的脚应该一直压在同一道刻度上。
- **捂耳朵**（0.4.0）：手臂画成从肩膀绕到脑袋侧面的一整条弧线，弯着胳膊按住两侧，不再是两根直胶囊。
- **像素感**（0.5.0，`Species/PixelArt.swift`，绘制器声明 `pixelated = true`）：真实应用里的 Codex 是像素画（原版精灵图的轮廓是 1 个原画像素的台阶）。这里不重画，把矢量画的身体和身上的道具先画到低分辨率的小图上再按最近邻放大，新姿势自动带锯齿。
  - **格子多大**：菜单栏"Codex 像素感"选关 / 1 / 1.5 / 2 点，默认 1 点（`UserDefaults` 的 `pixelArt.size`）。原版是 1 个原画像素一格，但 Maclings 里 1 原画像素只有 0.38 点（Retina 上不到 1 个设备像素），照原比例做根本看不出锯齿，所以格子要放大到 1 点以上。一格取整到整数个设备像素，放大后格子一样大。1.5 点起胸口的 `>-` 只剩两三格高，2 点就认不出了。
  - **小图里不抗锯齿**：开着抗锯齿时，细于一格的描边会被混成浅色，轮廓糊成一片。所以关掉抗锯齿，每格只取一种颜色；描边按 `PetPose.pixelCell` 加粗到至少一格（`o = max(3, 格子 × 1.05 / k)`，1 点时还是原来的 3）。
  - **格子对齐屏幕，不对齐窗口**：宠物窗口按小数点跟着走，格子要是跟着窗口，钉在地上的脚每帧会重新栅格化、来回抖一格。`PetView` 把窗口在屏幕上的位置传给 `drawPet(screenOrigin:)`，横向格子按屏幕设备像素对齐；纵向只对齐到整设备像素，格子跟着脚底走（脚不会沉进地面一格）。
  - **身体整体对齐到格子**：往左挪 0～1 格，落在格线上，所以移动时按整格跳，形状每帧一样，脸上的字不会闪。挪了多少写进 `PetPose.pixelShiftX`，走路着地的脚往右补回来（`gait` 里，朝左时反过来），在屏幕上位置不变，栅格化也就不变。
  - **道具跟着变**：开着像素感时 `drawPet` 给道具层传 `.pixel(格子)`，道具用 Clawd 那套像素画法，格子一样大。平滑画法会强制打开抗锯齿，伞绳之类的细线在低分辨率里还会断。
  - 影子、特效、对话气泡不过这一遍。Clawd 本来就是逐像素画的，不过（`pixelated` 默认 false）。
  - 菜单栏"Codex 像素感"选格子大小，只在 debug 版出现；release 固定默认 1 点，也不读之前存的 `pixelArt.size` 偏好。
  - 调试：`MACLINGS_PIXEL=1.5` 临时改格子大小（0 关），快照、舞台窗口都走同一个 `drawPet`。`MACLINGS_SNAPSHOT_SET=pixelwalk` 按真实屏幕位置连续画 36 帧走路（默认 47 点/秒、起点带小数，每帧走的不是整格，对齐和补偿才会真的用上；`MACLINGS_PW_SPEED` 可改），只截脚底那一条、一帧一行。着地的脚只能单调地慢慢变（腿的圆头随腿的角度转，矢量版也这样），不能来回跳一格。加 `MACLINGS_PIXEL_NOCOMP=1` 关掉补偿对照，会看到来回跳。

- **参考**：ChatGPT.app 里 `codex-spritesheet-v6.*.webp`（8 列 × 11 行，每格 192×208），只作参考，不内嵌。
- **原版帧表**（每帧毫秒数，最后一帧更长）：

  | 行 | 原版状态 | 帧数 | 时长 | 这里的用途 |
  |---|---|---|---|---|
  | 0 | idle | 6 | 280/110/110/140/140/320 ×6 | 站着（第 1、5 帧眨眼） |
  | 1 / 2 | running-right / left | 8 | 120，末帧 220 | 0.4.0 起不用：走路改成按距离迈步（见上面"走路按距离迈步"） |
  | 3 | waving | 4 | 140，末帧 280 | `.wave` |
  | 4 | jumping | 5 | 140，末帧 280 | `.happyHop`、空中、落地、蓄力 |
  | 5 | failed | 8 | 140，末帧 240 | `.facepalm`、头晕、吃惊 |
  | 6 | waiting | 6 | 150，末帧 260 | `.think` |
  | 7 | running（干活） | 6 | 120，末帧 220 | `.laptop` |
  | 8 | review | 6 | 150，末帧 280 | `.excited`、开心反应 |
  | 9 / 10 | 16 个转头方向 | 16 | — | **没有照搬**，改成屏幕在脑袋上往鼠标方向滑 |

- 原版非待机动作会连播三遍再回待机，所以 `.wave`、`.facepalm`、`.excited` 的时长是三遍。
- **尺寸**：`k = 0.38`，参考画布 1 像素 = 0.38 点，身体约 54 点宽。
- **骨架 `Rig`**：整体抬高 / 下蹲、头部偏移、歪头 `headTilt`、全身倾斜 `tilt`、屏幕滑动方向、脸、左右手、左右腿、腿的姿势 `legs`（站 / 坐 / 耷拉）、背面 `back`、偷看 `peek`、笔记本。手位有下垂、摆动、平举、上举、挥手、抱头、托腮、打字、托举、捂肚、捂耳、到嘴边、出拳、搓头、挡脸、乱挥。手臂画成从肩膀到手的胶囊。
- 0.2.0 新增 4 种站姿和 19 个意图（原版没有的都是照着原版风格设计的）。带手的动作朝左时整体镜像，原版的 5 个动作不镜像。
- **《创造亚当》的两个姿势**（1.0.0，`flyReachRig` / `reclineReachRig`）：不是帧表，按 `gestureTime` 插值摆好再保持。都按朝右写、朝左整体镜像，照 `peekOverRig` 的做法：`rig.pre` 转身体，`headTilt` 把头转回来，手用 `pin()` 钉在最终坐标上。
  - 飞来（v5，Codex 默认演上帝）：照原画整个人横过来往前飞，矢量画连大脑袋一起转：身子绕脖子往前倒 `flyAlpha` 1.4 弧度，脑袋只转回来一点（绝对前倾 `flyHeadLean` 0.55 弧度，头顶朝着亚当、俯身看前下方）；两条腿用 `Legs.chain` 往后拖直、膝盖微弯，一上一下扑腾；前手的肩膀挪到身子前下角（`Rig.shoulderR` = `flyShoulder`），手臂从脑袋下面笔直地往前伸，指尖外沿在 (`flyTipX` 50, `flyTipHeight`)；后手往后上方搂着斗篷里的小天使。原点在脖子正下方的地上。`pose.creationTilt` 让手臂绕肩膀再往下转（只有图标用）。 v6 起躯干拉长 `flyStretch` 44 参考像素（`Rig.torsoStretch`，胯和腿跟着往后挪），躯干加腿差不多是平时的两倍，横过来是原画那种长条。
  - 半躺（v4 起的画法；v5 起 Clawd 默认演亚当，Codex 只在角色互换时躺）：照原画"斜躺的 V 字"，关节点按原画量（原画 1 像素 ≈ 0.42 点）。v5 起原点在屁股正下方的地上（v4 在伸直那条腿的脚尖，躺下的 0.7 秒里整个人会往后滑 54 点），脚尖在 `adamFoot` = 54。屁股坐在身后的坡上（`seat`），上身往后靠 0.3 弧度，大脑袋再往后仰；后手胳膊肘撑在坡上；前手的肩膀挪到脑袋右后方（`Rig.shoulderR`），手臂几乎水平地伸到指尖 (44, 49.5)，手腕垂着；远腿膝盖曲起、顶在手臂下面，近腿顺着坡往右下伸直。腿用 `Legs.chain`。
  - 伸出去的手：`Rig.wristR`（手腕耷拉下去的那一段）+ 比手臂粗一圈的拳头 + `Rig.fingerR`（一根食指）。先画完描边再填色。挂载点 `hand` 是食指尖的外沿（`pointerTip`），不是手的圆心。手尖位置都是先按最终坐标（指尖外沿 → 食指 → 拳头 → 手腕）倒推，再用 `pin` / `refPoint` 换回骨架坐标，所以手尖一定落在约定的高度上。

- **弹电吉他**（1.0.0，`guitarRig` / `drawGuitar`）：屏幕往左偏 7（微侧身），电吉他是几个椭圆拼的双切角琴身（上亮下暗的淡紫）+ 深色琴颈、琴头、拾音器，在琴自己的坐标里写再转过去，整体放大 `guitarScale` 1.5。按琴颈的手臂在琴后面（`.abs`），手掌用 `gripFront` 盖在琴颈上；扫弦的手是新的 `Arm.front`（绝对位置、画在身前）。solo 段脑袋左右歪、rock 段跟着重音点头。

### 7.3 道具层和对话气泡（`Props.swift`、`Props/SpeechBubble.swift`）

- 只按 `PetAnchors` 定位，不判断物种。`.pixel(s)` 时先画到"1 格 = 1 像素"的小位图再最近邻放大，和 Clawd 的格子对齐；`.smooth` 时平滑、细深色描边。
- 食物 4 种（`FoodNames.all`：小鱼干、饭团、草莓、曲奇）、一杯水、泡沫、水珠、污渍和苍蝇、创可贴、💢、睡帽、鼻涕泡、打架烟尘。
- 1.0.0 新增（《创造亚当》，见 8.8）：
  - **土坡**（v3，挂载点 `seat`，画在一切后面）：半躺伸手时身子靠着的那道坡。顶面就是 `seat` 那串点，后面圆圆地落回地面；褐色的土、坡面一道草绿的边；开头 0.3 秒跟着 `gestureTime` 从地里拱起来。不是开关道具，有 `seat` 就画；`props.seatHidden` 关掉（图标自己画整片山坡时用）。
  - **红斗篷**（`cloak` / `cloakOn`，画在一切后面）：鼓起来的一大团，像贝壳（也像原画里那个"大脑"）一样把身子整个兜在里面（v2：中心只比身子稍微靠后、靠上，躯干和拖在后面的腿都在斗篷里，只有伸出去的手臂露在外面）。只按身体框 `anchors.body` 和朝向摆：大小 = 身体框的比例再加一圈固定余量（小而方的 Clawd 也能露出一大圈），底边稍平、前端往下压一点。另一只手 `otherHand` 底下画一个大一点的小天使，物种的后手画在它上面，像原画里上帝的左臂搂着斗篷里的人。外沿是一圈慢慢起伏的圆鼓包；里面一大块背光的深红衬里（外面只留一圈亮红的边，身子不管什么颜色都压得住）、几道布褶、几个小天使（圆脸、腮红、小翅膀）和一闪一闪的星星。格子粗的像素风（3 点一格）画不下小天使的细节，只画一小块脸色加一格白翅膀，星星一格亮黄。展开的过程 `cloakOn` 由 `Pet.animateWear` 推（展开约 0.8 秒、收起约 0.5 秒），从背后那一点由小变大地鼓出来，快满时多鼓一下；不是用手拿的，不触发"戴上"动作。
    - v4 起颜色是深暗红（`Pal.cloak` 0x9c2f27，衬里 0x5e1813），底下拖一条青绿飘带（`Pal.sash`）。v6 的大小：中心在身子后面 0.2 个身宽、往下 0.1 个身高，半径 0.66 个身宽 / 0.78 个身高再加 6 点（上帝身子拉长以后身体框更宽）。
  - **指尖电光**（`zap` / `zapTo`，盖在最上面）：从这一只的手尖劈到 `zapTo`（另一只的手尖，本地坐标，会话每帧按挂载点算好）。锯齿形的小闪电（橙边、亮黄芯，什么背景上都看得见），中间一小团光晕、几根火花往外蹦，每 0.05 秒换一个形状。只由一只画：会话按画风挑（平滑 / 像素感细的那只，和打架烟尘一样不判断物种），Clawd 3 点一格画出来的电光太粗。
  - 两个都是临时外观：会话的 `end()` 里收，`Pet.settleTransientProps` 里兜底（不在 `CreationSession` 里就把斗篷收起、电光很快消掉）。
- 1.0.0 弹电吉他的特效（`Scene.guitarFx`，`pose.gesture` 是吉他时画，不是开关道具）：火花是黄色小折线（垫一格橙色），从扫弦的手 `otherHand` 往朝向那边张开，从身体框外沿开始飞、0.36 秒没了，不钻到地底下；音符是黄色 ♪ ♫，最近三拍各一个从 `headTop` 上方往上飘；groove 段身前低处还有一个灰色的。像素风一格按物种格子（Clawd 3 点），像素感的 Codex 1 点格时用 2 点的块。只看 `gestureTime`，快照和网站导出里也有。
- 0.4.0 新增：扇子、天线（`HeldItem.fan` / `.antenna(found:)`）；剪刀手的手指（`.peace` 时画，颜色取 `props.handColor`，由 Pet 按物种的 `limbColor` 填）；雨伞（`umbrellaUp`，只在站着 / 走着、手空着、没在做整段动作时举；0.5.0 起固定拿在朝前的手上，走路时手不跟着摆：Codex 举伞那只手臂抬到胸口不动，Clawd 原版走路帧里手的端点每帧跳，改用站着时的手位、只跟着身体上下起伏。逐帧快照 `MACLINGS_SNAPSHOT_SET=v3 MACLINGS_WALK_SEQ=umbrella`）、墨镜、围巾、身边飘的雪花、雪人（`snowman` 0→1 从下往上堆起来，位置 `snowmanDX`）；打架烟尘里伸出来的双方手脚（`fightLimbs`，取各自绘制器的 `limbColor`）和往外飞的零食、袜子、螺母、骨头（`flyingJunk`）。
- **草裙兜风**（0.4.0，`skirtCanopy`）：Clawd 的降落工具 `FallGear.skirt` 改成把草裙脱下来举过头顶：腰带在头顶拱成一道弧连着两只手，草叶被风兜得往上翻、鼓成一团。
- **戴上 / 收起的过程**（0.4.0，`Pet.animateWear` + `Scene.putOn` / `Scene.pop`）：睡帽、墨镜、围巾、伞的开关（`nightcap`、`sunglasses`、`scarf`、`umbrellaUp`）一变，东西不是一下子出现的。
  - 进度 `nightcapOn` / `sunglassesOn` / `scarfOn` / `umbrellaOn`（0 没戴 … 1 戴好）由 `Pet.animateWear` 每帧按开关推：戴上约 1 秒，收起约 0.6 秒。
  - `putOn`：前 30% 从手里掏出来（从小变大，抖两下），后 70% 从手挪到戴的位置（睡帽 `headTop`、墨镜 `face`、围巾在脸往下四分之一个身体高），同时从 0.55 倍长到原大小。收起时倒着走一遍，就是摘下来塞回手里。
  - 伞用 `pop`：伞面从一开始就跟着进度撑开，前 30% 再叠一层从手里由小变大冒出来的缩放；撑满（> 0.95）才画雨点打在伞上。
  - 手里的东西（`props.held`）一换，`heldIn` 归零，0.35 秒内从手里由小变大地冒出来（`pop`）。
  - 进度是 nil（快照）时直接按开关画；`PropState.level(开关, 进度)` 统一取值。
  - **以后新加的戴的东西、拿的东西都走这套过程，不要生硬切换**，步骤见 5.6。
- 气泡：等宽字体最宽 170 点、最多 3 行；逐字出现；开心 / 平静 / 难过 / 生气四种样式；始终夹在画布里。

## 8. 0.2.0 新增的系统

### 8.1 长期记忆（`Memory/`）

- 数据目录 `~/Library/Application Support/Maclings/`（环境变量 `MACLINGS_DATA_DIR` 可改）：`store.json`、`relationships.json`、`pets/<uuid>/profile.json`（+ 每天一份 `.bak`）、`pets/<uuid>/events.jsonl`（事件日志，超过 5MB 滚动）。
- 所有经历通过 `pet.remember(PetEvent)` 进入记忆：写日志、累加 `PetStats`、推动 `Traits` 成长、检查里程碑（`MilestoneBook`，42 个，见下面"成长记录和里程碑"）。高频事件（走路、被摸、睡觉、深夜）每分钟合并一行。
- 成长很慢、有上限、会缓慢回归中性；30 天正常相处大约让黏人、社交涨 0.2。`personality(from:)` = 物种默认 + 成长偏移 + 偏好权重。
- 照顾：饱 8 小时、渴 6 小时、脏 36 小时见底（睡着减半）；App 没开时也会降，但最多降到 0.35。喂一次饱 +0.7、喂一次水 +0.7、洗一次澡直接满（1.0.0 起：饿了渴了一次就够，从见底也只要两次，不用花太多精力照顾）。
- 1.0.0：`PetStats.gestureLastAt` / `gestureNextAt`（动作名 → 时间）记冷却档整段动作上次开始、下次可做的时间（见 5.2「稀有度分档」）。旧档案没有这两个字段，`mergeDefaults` 补成空字典，没升 schema（旧版 App 能读新档案，但存盘时会丢掉它不认识的字段；再装回新版会重新走一遍升级）。
- **成长记录和里程碑（1.0.0）**：1.0.0 不做数字等级，但从这一版起把成长原始数据记全，以后加等级时能按历史补算。
  - 只计数、不写日志：整段动作、行为、自己跳很频繁，分别由 `Pet.playGesture` → `PetMemory.noteGesture(名字)`、`Brain.start` → `noteBehavior(key)`、`Pet.jump(to:)` → `noteJump(height:)` 累加 `gestureCounts` / `behaviorCounts` / `jumpCount`、`maxJumpHeight`。只改内存里的统计，随 30 秒一次的快照存盘，不往 `events.jsonl` 写行，也**不推偏好**（`record(.gesture)` / `record(.behavior)` 会推 `gesture.<名字>` 偏好，那会改变整段动作稀有度和冷却的频率，要接通得另外评估）。在这之前生产代码里没有发出点，这三项一直是 0。
  - 新事件（各自一行日志，很少发生）：`.fellAsleep`（`Pet.updateMemory` 里连续睡满 10 秒算一次，醒来超过 30 秒再睡着才算新的一次；`isSleeping` 和在小组件之家里睡都算）→ `sleepCount`；`.thrownIntoEdge`（被甩飞（速度 > 500）的那一趟在空中撞上屏幕左右边或菜单栏，或者飞到了另一块不重叠的屏幕上，一趟只记一次；`Pet.thrownFlight` 在落地、被拎起、不经落地离开空中时清掉）→ `thrownIntoEdgeCount`；`.openedFallGear(kind:)`（`openFallGear()`，降落伞、雨伞、草裙、扑腾都算）→ `fallGearCounts`。这三种只计数、不推性格。单屏时宠物飞不出屏幕（空中碰边会弹回来），多显示器时飞过交界会直接到另一块屏幕上（`visibleFrame(near:)` 按位置换屏，不反弹），所以"被扔出屏幕"按"撞上屏幕边或飞到另一块屏幕"记。
  - 一起开着 App 的日子：`housekeep` 每 5 秒比一次本地日期，换了一天 `activeDays` 加 1（`lastActiveDay` 记到哪天）。
  - 年龄：`PetMemory.firstMetAt` 就是 `identity.adoptedAt`（旧档案也一直有），`ageDays` = 认识满几天。档案里显示"认识 N 天了"（满一年显示"N 年零 M 天"）。
  - 其余要求的累计数早就有：被摸、喂食、喂水、洗澡、拎起、甩飞、打架、和好、睡了多久、走过的距离、聊天（说话的那只记一句）。
  - 里程碑：`MilestoneBook.entries` 是有序的条件表，每条只看 `PetStats`（物种无关），每次 `record` / `noteGesture` 后整表比一遍；认识满 1 / 7 / 30 / 100 / 365 天在 `tick` 里比，日期按领养时间精确算（那天 App 没开也是准的）。1.0.0 新加 8 个：`firstSleep`、`firstGuitar`（传说档动作）、`firstFallGear`、`firstThrownIntoEdge`、`fed100`、`reconciled10`、`walked1km`（1 点按 1/72 英寸算）、`activeDays30`。加新里程碑只改 `entries` 和 `notes`，**不要改名、删除已有的 key**（档案里存的是 key）。达成时冒爱心、出一声（原来就有），不弹窗；当天达成的在日记最前面记一句（`DiaryWriter.compose(milestones:)`，用 `PetMemory.milestones(onDay:)` 取，补发的不算）。
  - 成长档案（`InfoPages.profile(memory:species:)`）：头部是第一次见面的日期，"年龄"一节写认识几天、一起开着 App 的日子；统计里加了撞屏幕边、睡着次数、飘下来次数、走了约几米；里程碑写"已有几个"（不写总数，不像清单），没发生的只显示成一排问号，不写条件、不催。
  - **旧档案升级**（不升 schema；旧版 App 能读新档案，但存盘时会丢掉它不认识的字段，再装回新版会重新盖 `trackedSince`、补发的里程碑失去 `backfilled` 标记）：
    - 判断依据是 `stats` 里没有 `trackedSince`（在 `mergeDefaults` 之前判断）。`MemoryMigration.upgradeCounters` 给 `countersAdded1_0` 里的每个计数记下 `trackedSince[计数] = 读档时间`（"从这时起才记全"，以后补算等级时据此知道哪段是空白）；冷却表 `gestureLastAt` 里有的动作次数补成至少 1；`activeDays` 至少是写过日记的天数（界面上注明"按日记估算"）。睡觉次数、撞屏幕边、打开降落伞没有依据，从 0 开始。
    - 读档后 `MemoryStore.loadPet` 在挂好时钟之后调 `catchUpMilestones()`：条件已经满足、还没有的里程碑补上。认识天数的按精确日期补；其余的不知道哪天达成，日期记成读档时间、带 `backfilled: true`（`Milestone` 新加的 Optional 字段，nil 时不写进文件，老里程碑的字节不变），界面显示"早于 某天"。补发的不进 `newMilestones`、不回调 `onMilestone`（升级后第一次启动不会连冒爱心），也不进日记。以后的版本新加里程碑也走这条路。
    - 取舍：补发日期用"升级时"并标"早于"，而不是猜一个更早的日子；第一次弹吉他本可以用 `gestureLastAt` 里的时间，但那是"最近一次"不是"第一次"，所以同样标"早于"。
- 存盘：每 30 秒、系统睡眠前、正常退出和 SIGTERM 时（`saveAndClose`）。文件损坏会备份并跳过，不影响其他宠物。
- 启动时按记忆恢复宠物名单；"送回家"只是 `isActive = false`，菜单里能叫回来。
- **关系会自己恢复，不会一路掉到底**（0.4.0 修正，之前两只掉到好感 −1、积怨 1 之后每 35 秒打一架、整夜不停）：
  - 递减：`Social.updateRelationship` 统一经过 `Relationship.damped`。积怨上涨 × (1 − 积怨)²，好感下跌 × (好感+1)/2；越到底，坏事的影响越小，到底了就不再往下扣。好事不打折。直接调 `MemoryStore.updateRelationship` 的（自检）不经过递减。
  - 时间：积怨 2 天从 1 退到 0（`grudgeFadeSeconds`）；好感低于平常（0.3）时每天回升 0.6（`affinityRecoverPerDay`），高于平常的不往下掉。按真实时间结算，App 没开也算。
  - 打架冷却：上次打架（`lastFight`）15 分钟内两只不主动找对方（打招呼、聊天、邀请、捉迷藏、推下窗口都不出现），被动发生的对话（抢食后理论、生完闷气开口）的 `.fight` 后果改成分开冷静；40 分钟内不主动挑衅。见 `Social.fightCooldown` / `provokeCooldown`。

### 8.2 语言（`Social/`）

- 一句话 4 字节：意思 + 强度、话题 + 情绪、变体、CRC-8 校验。同一个意思换变体，四个字节都不一样（`Utterance.varied(using:)`）。
- 三种文字：Clawd 用摩斯码（字节转 base32 再逐字母转摩斯），Codex 用二进制，日记用 Base64。都能 100% 读回。
- 翻译 `Language.translate`：词库在 `Phrasebook.swift`，按意思、话题、情绪、强度挑说法。
- 对话决策 `Dialogue`：由好感、积怨、心情、精力、脾气算"亲近度"和"火气"，决定接话、答应、顶嘴、动手、原谅还是生闷气。`MACLINGS_LANG_TEST=1` 跑自检和模拟对话。

### 8.3 音效（`Audio/`）

- 全部代码合成，确定性（同样的输入永远同样的声音），首次合成后缓存。
- 每个物种的 `Voice`（音高、亮度、颤音、语速）决定嗓子：Clawd 软糯圆润，Codex 明亮 8bit。
- 27 个音效的乐谱在 `CueLibrary.swift`，音高写成相对声线的半音数。
- 1.0.0 新增 `zap`（《创造亚当》指尖放电，"滋啦、滋啦～叮"）：两小段电流嗡嗡（方波 + 55 Hz 的振幅颤动，一段比一段高、尾巴往下掉，滤波压在 2.6 kHz 以下）、每段撒 5 个极短的带通噪声当噼啪声（固定种子，每次一样）、最后一声小小的正弦"叮"。噼啪声比嗡嗡声轻（归一化按最响的那一下算，噼啪太响整段就显得小声），峰值 0.7、回声减半。导出量过：Codex 嗓子 0.58 秒、RMS 0.12，和 `splash`（0.10）、`punch`（0.17）差不多。只让画电光的那只出声，两只一起放会叠响。
- `speak(bytes)`：字节 → 五声音阶上的音节，情绪改变语调。
- 1.0.0 新增 `guitar`（弹电吉他）：三下闷音扫弦 + 一下带颤音的长音，每下是强力和弦（根音、五度、八度）加一点拨片噪声。`Pet.update` 在吉他每段开头放一次（一圈三次），intensity 选段落：groove 原调、solo 高四度且最后一下推弦、rock 高五度更响。导出量过约 1 秒、平均 −17 dB，和 `zap` 差不多。
- 没有声卡、引擎失败时静默；空闲 3 秒停引擎；同时最多 6 个声音。菜单里可以关声音、调音量。

### 8.4 其他

- **鼻涕泡**（`Pet+Bubble`）：睡着后随呼吸鼓缩，偶尔吹大泡泡；大到一定程度（爱冒险的更容易）会带着飘到屏幕顶，到时间、被鼠标碰到或被点一下就破，掉下来懵。
- **碰撞**（`PetCollisions`）：同一高度走着撞上会互相弹开；被甩飞 / 撞飞的砸到另一只会把它撞飞（自己跳的不算，同一个会话里的两只也不算）。
- **晃鼠标**：`WorldModel` 检测一秒内横向高速掉头 4 次；附近醒着的宠物害怕、兴奋或一脸不解（看胆量）。
- **日记**（`Diary.swift`）：过零点时按当天统计的变化给每只写一篇；日记窗口里还会显示今天到现在的预览。

---

### 8.5 0.3.0：屏幕就是地形

- **新支撑面**（`Support`）：`.wall(side)` 贴在屏幕左右边缘或窗口侧边（`pet.wallWindow`）、`.ceiling` 倒挂在菜单栏下沿。站姿对应 `climb` / `hang`；原点约定写在 `Pose.swift` 的 `Stance` 注释里（攀岩时身体竖直、墙在 x = facing × 身宽 / 2；天花板在 y = 身高）。`Pet+Climb.swift`。
- **攀岩和抱着爬**：屏幕边缘没东西可抱，用攀岩的样子（手轮流往上够、腿往上蹬）；窗口侧边原来用抱着边往上蹭的样子（`pose.climbHug`，像爬树），0.4.0 起也改用攀岩姿势（抱着爬手长腿短、腿长不统一），`climbHug` 只用来让手伸进窗口那一侧。爬到窗口顶时进入 `mantle` 站姿（`pose.stanceProgress` 0→1，约 1.3 秒）：手扒住边、撑起来、腿翻上去，最后站在窗口顶上。行为是 `WindowClimbAction`：走到窗口侧边 → 跳起来扒住 → 爬 → 翻上去。
- **一下一下地爬**（`ClimbMove`，`Pet+Climb.swift`）：贴墙爬不是匀速往上滑，而是一下一下的：前半下伸手够下一个岩点（身子不动），后半下把身子拉上去一个岩点的高度（慢起慢停）。`climbVelocity` 只决定方向和平均快慢，一下至少 0.5 秒；行为喊停时先把这一下爬完。累了不整体放慢，而是每爬一下就扒在墙上歇一会儿（越累歇越久，歇的时候体力回来一点）。
  - 姿态字段：`climbPhase`（这一下的进度，-1 是停着）、`climbStep`（奇偶决定动哪只手）、`climbDir`、`climbResting`、两只手抓的高度 `climbHandY` / `climbOtherHandY`、附近的岩点 `climbHolds`。手的高度和岩点由 `ClimbMove.layout` 统一算（快照也用它），绘制器只负责把手放上去。
  - 每个物种在 `PetMetrics` 里给出 `climbStride`（岩点间距 = 每一下爬多高）和 `climbGrip`（扒着不动时高处那只手离脚底多高）。Clawd 是 5 格 / 16.5 格，手的高度取整到格子；Codex 是 16 / 66 点。
  - 岩点只在屏幕边缘有（窗口侧边是抱着爬的），开始爬时以当前位置定下网格，爬的过程中钉在屏幕上不动；由道具层画在身体后面，离身子远的渐隐。像素风不描边（描边会连成一条虚线）。
  - 累了的白雾只在真喘得厉害（tired > 0.35）时出现，爬墙时只在停下来歇的时候喘，频率约 0.6～1 次/秒、淡入淡出。以前边爬边以每秒两三次的频率闪，看起来像出了故障。
  - **白雾、汗珠的进度要累加，不能写成 time × 速率**（0.5.0，真正的"爬高以后白雾极快地闪"）：原来是 `ph = (time × (0.6 + 0.4 × 累)) mod 1`。爬完在地上恢复体力时"累"每帧变 1/720，相位每帧就跳 time × 0.4 / 720 圈，跑了一刻钟就是每帧跳半圈，白雾一帧大一帧小（每秒 30 次）。刚启动的几十秒里 time 很小，所以短测试测不出来。现在宠物每帧把进度累加进 `PropState.pantClock` / `sweatClock`，绘制器只读；呼吸起伏 `breathPhase` 同理（睡着、醒来时速率会变）。凡是"速率随状态变"的动画都要这样写。`MACLINGS_SNAPSHOT_SET=tiredpuff MACLINGS_PUFF_T0=900 MACLINGS_PUFF_DK=0.0013889` 复现，加 `MACLINGS_PUFF_OLD=1` 对照旧算法。
  - 白雾不能跟着脑袋的每一个小动作走（0.5.0）：Clawd 累了喘气的原版帧里脑袋每 0.1～0.15 秒挪一格（3 点），白雾挂在头顶上就以每秒七八次左右跳一格；Codex 转身时白雾瞬间跳到另一边。现在由宠物每帧维护 `PropState.pant`（该不该喘，约 0.4 秒淡入、0.25 秒淡出）、`pantAt`（平滑追头顶，约 0.25 秒跟上）、`pantFacing`（平滑的朝向），绘制器只读这几个值；"上"的方向站着时固定朝上，爬墙、倒挂才按身体中心 → 头顶算，头的半径用固定的身宽一半。快照不给 `pantAt` 就直接用当前头顶。
  - 屏幕边缘爬到顶以后还想往上，就扒着不动，不再每一下伸手、被顶回来、再伸手（那样每次被顶回来的一帧算"停着"，两只手也来回换）。
  - Codex 的两只脚怎么跟着这一下走（撑着的脚钉在墙上、换步的脚迈一级），见 7.2"攀岩的腿"。
  - 调试：`MACLINGS_CLIMB_TRACE=1` 每爬一下打一行日志（高度、体力、累）；`MACLINGS_DEMO_ONCE=1` 让演示场景只放一次；`MACLINGS_SNAPSHOT_SET=v3 MACLINGS_CLIMB_SEQ=1 MACLINGS_SNAPSHOT=out.png` 只画攀爬分帧：一下攀爬往上、往下各拆成 12 帧（climbPhase 0、1/12……11/12），看脚有没有空蹬。快照里脚底原点是固定的，身子不会真的往上走，所以撑着的脚在格子里看起来是往下退的，这是对的。
- **体力** `pet.stamina`：爬墙约 25 秒、倒挂约 18 秒用完，在地上 30 秒恢复；快用完时 `props.tired` 变大（冒汗、喘气），用完就松手。
- **降落伞**：从墙上 / 天花板松手、离地够高时，按冒险程度有机会打开（`pet.parachuting`），下落速度限制在约 70 点/秒，左右飘，落地收起。
- **新站姿**：`sitEdge` 坐在窗口顶边（或 Dock 上）晃腿；`peekOver` 趴在窗口顶边探头往下看；`teeter` 窗口突然缩小时在边上手乱挥，65% 稳住往里退，35% 掉下去。1.0.0 又加了 `peekSide`（多桌面串门时从屏幕边门边探头，见 8.6"多桌面"）。
- **遮挡**：`pose.occluders`（本地坐标的矩形）里的部分不画、也不接收点击。捉迷藏躲在窗口后面时用它；没有能躲的窗口就躲到屏幕边外面（`pet.edgeSlack` 允许走出屏幕）。
- **窗口短暂消失不算关掉**：切深浅色、App 重绘时，窗口会在系统窗口列表里消失一两帧。站在窗口上的宠物 `liveFrame` 拿不到时，0.6 秒内（`Pet.windowMissingFor`）按上一帧的位置 `lastSupportFrame` 继续站着，超过 0.6 秒才当成窗口关了、脚下一空。原来一切深色模式，站在窗口顶上的都会掉下来。
- **窗口事件**：`WorldModel.newWindows` 记录新弹出的大窗口（一次冒出很多的不算），附近的宠物吓一跳、看一眼；`isFullscreen(near:)` 检测盖满整块屏幕的窗口，地上的宠物会躲到角落坐着。
- **台前调度缩略图**：`WorldModel.stageThumbnails` 认出缩略图（和 WindowManager 的窗口完全重叠）；站在上面时脚底比外框顶边低 `stageTopInsetRatio`（没授权时的估计值 0.03；实测各缩略图在 0～0.1 之间）；缩略图换组原地变大小时当作脚下的东西没了。缩略图上下只隔十几点，平台不套用"顶上 30 点内有窗口就站不下"的规则，只扣真正压住顶边的部分。
- **台前调度精确边缘**（`World/StageCalibrator.swift`，需要屏幕录制权限，默认关）：菜单「让宠物看清台前调度的缩略图」打开后才申请权限。缩略图是系统直接合成的，和它同尺寸的 WindowManager 窗口截出来是空白（2026-11-19 实测），所以用 ScreenCaptureKit 对同一块屏幕截两张：实际画面（去掉自己的宠物窗口）和只有壁纸（层级最低、铺满屏幕的那几个窗口）。两张不一样的像素就是缩略图，逐列找最上面连续几行都不同的像素，拟合成一条斜线，得到左右两端的顶边高度和看得见的左右范围，按缩略图尺寸缓存。`topInset(of:frame:x:)` 按 x 在两端之间插值，平台只取看得见的那段。`MACLINGS_STAGE_DUMP=<目录>` 会把截到的图存下来，`MACLINGS_LOG=1` 打印量出来的比例。
- **窗口缩小站不稳**（0.4.0 补充：自己走到窗口边上也会站不稳，见 8.6）：窗口刚缩了一截、宠物中心离新边缘不到半个身宽时，先拉回边上进入 `TeeterAction`；超过半个身宽就直接掉。窗口改大小时宠物留在屏幕原地，只有整体移动才跟着走。落到平台上时按窗口实时位置再核对一次（平台表约 0.1 秒才刷新），避免从边上掉下去又被旧平台接住、来回抖。
- **对主人的信任** `Traits.ownerTrust`：摸、喂、洗澡加，拎起、甩飞、摔晕减，比性格变得快。低于 -0.15 时鼠标冲过来就躲（`avoidCursor`），高于 0.4 时鼠标停在附近会凑过去冒爱心（`nuzzleCursor`）。成长档案里能看到。
- **两只一起扑鼠标**：都在扑（`pet.pouncing`）时空中撞上会撞成一团、各自头晕。
- **调试**：`MACLINGS_SNAPSHOT_SET=v3` 画新站姿和参考线；`MACLINGS_LOG=1` 会打印支撑面变化（`↕︎ floor → wall(1.0)`）和谁打断了行为（`✋`）；`scripts/testwindow.swift` 在另一个进程里开测试窗口（缩小、弹出、全屏、贴着 Dock）；配合调试场景「放到窗口边上」（`MACLINGS_DEMO_SCENES=放到窗口边上 MACLINGS_DEMO_INTERVAL=5`）测站不稳。开着台前调度时新开的测试窗口会被收进左边的缩略图里。

### 8.6 0.4.0：感知真实世界

- **电脑状态**（`World/SystemMonitor.swift`，不需要权限）：每 2 秒采样。CPU 用 `host_statistics(HOST_CPU_LOAD_INFO)` 算近 20 秒平均（超过 80% 算热）；内存压力读 `kern.memorystatus_vm_pressure_level`（警告 = 1、严重 = 2）；网络用 `NWPathMonitor`。
- **反应**（`Brain/SystemReactions.swift`）：热 → 掏出扇子扇风、冒汗（`HotAction`）；内存紧 → 跑到同伴身边挤着发抖，没有同伴就缩到屏幕角落（`CrampedAction`）；断网 → 举着天线慢慢走来走去找信号，网回来时天线变绿、跳一下（`SearchSignalAction`）。都是闲着时的候选，每种各有冷却（`Pet.systemReadyAt`），性格权重键是 `hot` / `cramped` / `offline`。
- 扇子、天线是手持道具（`HeldItem.fan` / `.antenna`）。站着拿着时两个绘制器各自把前手举起来（Codex 改骨架手臂，Clawd 用部件拼一个举手站姿），这是绘制器读 `props.held` 决定的，行为层不管手怎么摆。
- 调试：`MACLINGS_FAKE_CPU=0.95`、`MACLINGS_FAKE_MEM=2`、`MACLINGS_FAKE_OFFLINE=1` 覆盖真实值；调试版"表演"菜单里有"假装电脑很热 / 内存很紧 / 断网"开关。`MACLINGS_LOG=1` 时电脑状态一变就打一行日志。

#### 系统事件（`World/SystemEvents.swift` + `Brain/SystemEventReactions.swift`，不需要权限）

| 事件 / 状态 | 怎么检测 | 宠物的反应 |
|---|---|---|
| 你走开了 `userAway` | 锁屏（`com.apple.screenIsLocked`）、屏幕睡了，或 15 分钟没碰鼠标键盘（`SystemEvents.idleAwayAfter`，启动 10 秒后才开始算；调试 `MACLINGS_IDLE_AWAY=秒`）（0.5.0） | 就地睡下（`sleepHold`，睡饱了也不醒，一直睡到你回来）。期间鼻涕泡不飘起来、在地上破了也不醒（原来每 20～40 秒就被吵醒一次，走开的时间里只睡了一半）；别的原因被吵醒的（被同伴碰醒等，醒了 `sleepHold` 就没了），每 30 秒检查一次，迷迷糊糊再睡下（`SystemEventReactions.keepAsleep`） |
| 你回来了 `userBack` | 屏幕唤醒且没锁，或刚解锁；按空闲时间算的走开，一碰鼠标键盘就算回来；30 秒内只算一次 | 醒着的：打哈欠、伸懒腰。还睡着的：先让你看 1.8～3 秒睡相，再打哈欠、伸懒腰、东张西望 |
| 深色 / 浅色 `darkMode` | 观察 `NSApp.effectiveAppearance` | 深色：东张西望、打哈欠，戴睡帽 40～80 秒；浅色：捂脸、伸懒腰，摘睡帽 |
| 插上电源 `pluggedIn` | 每 5 秒读 `IOPSCopyPowerSourcesInfo`，从电池变成接电 | 精力 +0.3，欢呼 |
| 音量开到最大 `loud` | 每秒读默认输出设备音量，从不到 0.94 变成 ≥ 0.94（静音算 0） | 捂耳朵（睡着的也被吵醒） |
| 开会 `meeting` | 每 3 秒看一次：别的进程在用麦克风输入，或摄像头 `DeviceIsRunningSomewhere` | 开始时踮脚 / 捂耳朵；开会期间 `ctx.quiet` 为真、`SoundEngine` 不出声、走路 ×0.6 |
| 截图 `screenshot` | `InputWatcher` 认出截图快捷键（需要输入监控权限） | 转过来比剪刀手（`.peace`，不会的欢呼） |
| 电量低（状态） | 没接电且电量 ≤ 20% | 候选 `lowBattery`；走路 ×0.6 |
| 深夜（状态） | 0:00～4:59 | 精力消耗 ×1.6；你还在用电脑时候选 `nagSleep`：走到鼠标下面用宠物语催你睡觉（翻译器里能看到，词库在 `Phrasebook` 的 `.goodnight` + `.owner`） |

- 一次性事件由 `SystemEventReactions.handle` 分给每只，错开 0.25～0.7 秒各自反应。大多数反应是 `GestureSequenceAction`：按顺序做几段整段动作，每步取这个物种会的第一个。
- **反应排队**（`PendingReaction`，`Pet.pendingReactions`）：每个反应带 `key`、过期时间 `expires`、到时再核对的 `valid` 和生成动作的 `make`。
  - 现在不方便的先排进队列，不打断：`busyForReaction`（不在当前桌面、不在地上、被拎着、和同伴做事、在爬、站在同伴头上、站不稳、有强加的站姿）、睡着、或者 `doingSomething`（手上的行为不是 idle / wander / watchCursor / gesture，比如走去爬墙、追鼠标、吃东西）。打断这些会松手掉下来，或者把有目的的事做到一半丢掉。
  - 同一个 `key` 只留最新的一个（先切深色又切回浅色，只剩"摘帽子"）。
  - `Brain` 在手上没有行为、`busyForReaction` 为假、没睡着时调 `takePendingReaction`：过期的、`valid` 不再成立的直接丢掉（比如开会已经结束），取到第一个有效的就 `force` 开始。
  - 各反应的等待上限：截图 3 秒（晚了就没意义）、音量最大 6 秒、开会 30 秒（还得在开会）、深浅色 120 秒、你走开 1 小时，其他见 `SystemEventReactions`。
  - 深浅色共用一个 `key`（`appearance`），戴 / 摘睡帽是序列里的一步（`GestureSequenceAction` 的 `.run` / `.wait`）：深色"张望 → 掏出睡帽戴上 → 打哈欠"，浅色"捂脸 → 摘睡帽 → 伸懒腰"。`valid` 核对现在还是不是那个模式、帽子戴没戴，切过去又切回来的不会白戴一次。睡着的直接戴上，不排队。
  - `MACLINGS_LOG=1` 打印"先记下，做完手上的事再做：xxx"和"丢掉过时的反应：xxx"。
- `userIdle`（你多久没动鼠标键盘）读的是 `CGEventSource.secondsSinceLastEventType`，不需要输入监控权限。

#### 天气（`World/Weather.swift` + `Brain/WeatherReactions.swift` + `Pet.applyWeather`）

- 用免费、不要 Key 的 Open-Meteo（`/v1/forecast?current=temperature_2m,weather_code,is_day`），每 30 分钟取一次；取不到保持上一次，一直取不到就当作没有天气。WMO 天气代码归成晴、多云、雾、雨、雪、雷雨六类。
- 不申请定位权限：菜单栏的天气菜单里选城市（东京、大阪、札幌、福冈、那霸、上海、北京、台北、首尔，默认东京），"其他城市…"用 Open-Meteo 的地名搜索换成经纬度。只发经纬度。城市和开关存在 `UserDefaults`（`weather.enabled` / `weather.city` / `weather.lat` / `weather.lon`）。
- 换装规则（每帧由 `Pet.applyWeather` 写进 `props`，不判断物种）：下雨 / 雷雨举伞；晴天白天 ≥ 28°C 戴墨镜（睡着不戴）；≤ 8°C 或下雪围围巾；下雪身边飘雪花。
- 需要整段动作的放在 `WeatherReactions`：下雪时候选 `snowman`，冷却 5～10 分钟。0.5.0 起是真的"堆"：推着雪球往地方大的那边慢慢滚 4～5.5 秒（球贴在手前面、越滚越大，球上几粒雪渣跟着转 `snowmanSpin`）→ 蹲下在脚边团脑袋 → 用背同伴的 `carrying` 姿势举过头顶（脑袋放在 `back` 挂载点）→ 放到身子上 → 一蹲一蹲地拍出眼睛、鼻子、纽扣 → 欢呼、看 4～6 秒。脑袋在手里时的位置由行为按挂载点算好写进 `snowmanHeadAt`，身子和脑袋的半径两边共用 `SnowmanShape.radii`，不判断物种。

#### 键盘感知（`World/InputWatcher.swift` + `Brain/InputReactions.swift`，需要输入监控权限）

- 用只读（`listenOnly`）的 `CGEventTap` 监听 keyDown，不拦截、不修改按键。**只记按键的时间，不记按了哪个键**（最多留 40 个时间戳）。没给权限就什么都不做；每 10 秒看一次，权限给了就自己装上。
- 截图：⌘⇧3 / 4 / 5（keycode 20 / 21 / 23，加不加 ⌃ 都算，自动重复的不算）→ `SystemEvents.fire(.screenshot)`。带 ⌘ / ⌃ 的其他按键算快捷键，不算打字。
- 正在打字：最近 3 秒按了 6 下以上、最后一下在 1.5 秒内。
- **开始打字时主动叫一只过来**（`InputWatcher.onTypingStart` → `WatchTypingAction.invite`）：离上一下按键超过 4 秒再按，算新的一段打字；这一段第一次满足"正在打字"时回调一次。`invite` 有 70% 的概率挑一只过来：活着、站在地上、没睡、没被拎着、没在和同伴做事、手里空着、`watchTyping` 冷却好了、现在不是正在看打字的，取好奇 + 0～0.3 随机最高的那只，`brain.force` 直接开始。只来一只。
  - 回调只在真实按键时触发。调试菜单的"假装在打字"打开时也会调一次 `invite`；`MACLINGS_FAKE_TYPING=1` 不会，它只是让"正在打字"一直为真，靠打分候选。
  - 打分候选 `watchTyping`（0.5 分，站在地上、手空着、正在打字、冷却好了、出现 15 秒后）还在，只是补充。为什么要主动叫见第 11 节。
- **凑过来看**（`WatchTypingAction`）：走到光标旁边（离光标约 0.9 个身宽，不挡在正下方）坐下，眼睛跟着光标。之后每 2.5～5 秒来一下：你在打字时 55% 掏出自己的小电脑跟着一起敲（`.special("laptop")`，两只都会；它是站着的特写，敲完坐回去），不然就思考 / 歪头 / 兴奋；你停下超过 1.2 秒，它也停下来歪头想、恍然大悟（`think` / `idea`）。你停下 4 秒就走开，最长 40 秒，冷却 45～120 秒。
- 光标位置 `caretPoint()`：有辅助功能权限时用 AX（焦点元素的选中范围 → `kAXBoundsForRangeParameterizedAttribute`，坐标原点在主屏左上角，要翻成 AppKit 的左下角）；没有就用鼠标位置代替。

#### 权限申请（`App/Permissions.swift`）

- 菜单栏"系统权限"里有辅助功能、输入监控、屏幕录制三项和"一次申请全部"。
- 辅助功能用 `AXIsProcessTrustedWithOptions`（带 prompt），系统框自带"打开系统设置"按钮。
- 输入监控 / 屏幕录制：`CGRequestListenEventAccess` / `CGRequestScreenCaptureAccess` 返回 false（申请完还没拿到权限）时，`Permissions.openSettings` 用 `x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent` / `?Privacy_ScreenCapture` 直接打开系统设置里对应的页面，让用户自己打开开关。原因：系统只在第一次申请时弹框，之前拒绝过、或者列表里已经有这个 App 但开关是关的，再申请什么都不显示，看起来就像菜单坏了。
- 只有这两个菜单项（和"一次申请全部"）会打开设置页。台前调度精确边缘（`StageCalibrator`）打开时自己调 `CGRequestScreenCaptureAccess`，没弹框时不会打开设置页。

#### 多桌面（`App/Spaces.swift`）

每个普通桌面有自己的宠物；全屏 App 不算桌面（0.4.0 后期重做过两次，见第 11 节踩坑）。

- **认空间**（`SystemSpaces`）：系统没有公开接口，用 SkyLight 的私有函数 `SLSMainConnectionID` + `SLSCopyManagedDisplaySpaces`（`dlopen` + `dlsym` 动态加载，旧名字 `CGS…` 也试）读主屏幕（`CGMainDisplayID`，"显示器具有单独的空间"关着时标识是 `Main`）的当前空间和全部空间：`ManagedSpaceID` 是编号，`type` 0 是普通桌面、4 是全屏 App，`uuid` 第一个桌面是空串；`Spaces` 数组是从左到右的顺序。`activeSpaceDidChangeNotification` 来了以后等 0.15 秒再读。
  - 接口找不到（系统改了）时退回旧办法：每个第一次见到的空间放一个看不见的 1×1 标记窗口（不设 `.canJoinAllSpaces`，只属于出生的那个空间），看哪个 `isOnActiveSpace`；全屏靠"有别的 App 的普通窗口盖满整块主屏幕"推断（`coversMainScreen`）。这时没有顺序和 uuid：探身子从离鼠标近的一侧进来，重启后不记得住哪里。
  - `MACLINGS_LOG=1` 启动时打印用的是哪种（`多桌面：用系统空间编号，现在在 #1`）。
- **宠物住哪里**：`Pet.spaceID`。宠物窗口**始终** `.canJoinAllSpaces`，显示还是隐藏由 `Spaces.applyVisibility` 自己 `orderFront` / `orderOut` 决定，不交给系统，所以宠物不会被困在某个桌面上。只有住在当前空间的宠物在更新、在显示（`isActive`），别的暂停；暂停的宠物收到系统事件时一律排进反应队列（`busyForReaction` 里算忙），回来后再按当时的状态核对。串门、走回来（`visitSpace`、`stepBackIn`）期间 `canPair` 算忙，同伴不会来打招呼把它拉走。
- **记住住处**：每次显示隐藏后把每只住的桌面按 uuid 存进 UserDefaults `spaces.homes`（宠物 id → 桌面 uuid）；启动恢复时（`adopt(restoring: true)`）回到那个桌面，桌面没了就住当前空间。叫回、新领养的住当前空间。住的桌面被删掉了，切空间时搬到当前空间。
- **串门**（普通桌面）：切到一个没有宠物的普通桌面，1.5～3.5 秒后从刚才那个空间挑一只醒着、闲着、最好奇的，`VisitSpaceAction` 让它从**原来桌面那一侧**的主屏幕边（原来的在左边就从左边）**门边探头**（1.0.0，`Stance.peekSide`，见下面）：0.5 秒探出一点（进度 0.35）、停一下、1.3～1.9 秒探出多一点（1），看鼠标 → 瞟一眼屋里别处 → 看一眼地上 → 再看鼠标，4.2 秒时按 0.55 + 0.4×好奇 的概率先恢复站姿（站在门框线上、半个身子在屏幕外）、挥挥手、挥完再走进来**住下**，否则先缩回只露一点、再整个退到门框外，回原来的桌面。中间你又切走了就取消（`switchSerial`）。
  - **两只一起来**（`pairChance` 0.4）：第一只挑好以后再 `pickVisitor(excluding:)` 挑第二只，要和第一只住同一个桌面（同一侧来）；挑不出来就退回单只。随机一只在下面（地上），一只在上面，停在下面那只头顶的高度 `lower.metrics.peekStackHeight(upper:)`（上面那颗脑袋的下沿落在下面那颗脑袋顶上，按两个物种的 `peekHeadBottom` / `peekHeadTop` 算，快照也用它）。两个 `VisitSpaceAction` 共用一个 `VisitPair`：上面那只晚 0.25 秒探；2.0～2.9 秒互相看一眼，再一起看鼠标；4.6 秒时下面那只按两只的平均好奇拿主意，上面那只照办。走进来：上面那只先往屋里跳下来（落在前面一个身位），落地后下面那只再站好，两只各自挥手、走进来（上面那只走得更靠里）；缩回去：两只一起缩、一起退。一起来时不再有"第二只稍后单独来"；单只来的照旧 35% 的概率 4～9 秒后第二只也跟过来。
  - **定在门框线上**：探头期间宠物被 `pet.perch` 定住（`support` 是 `.air`，但不受重力、不被夹回屏幕里，站姿取 `stanceOverride`，进度取 `stanceProgressOverride`）。`perch` 只在 `resetActionState()` 和 `place()` 里清，所以任何打断都会变回普通的"往下掉、落地"，不会卡在半空。空中撞屏幕边也按 `edgeSlack` 放宽（1.0.0 起），从门框线上松手、跳下来时不会一下被夹进屏幕。
  - **打断**：探头时被打断（`stop` 时还在 `.peek`）就标 `VisitPair.aborted`，同伴下一帧自己收尾；要在这里住下的挪进屏幕里往下跳（上面那只多让一个身位，不落到同伴头上）。`pullBack`（你切走）时上面那只直接放到原来桌面的地上；落点夹在主屏边线上（不出主屏：原点出了主屏，按位置找屏幕会找到相邻的外接屏，地面、可走范围都按那块算），两只都在边线上，上面那只先走、走得更靠里（`StepBackInAction(extra:)`），下面那只晚 0.8 秒再走（`delay`），前后脚走回来。地面一律按主屏、按门框线那里取（`groundY(atX:near:)`，Dock 在底部没撑满屏宽时屏幕边的地面是屏幕底）。收起（送回家）正在串门的宠物时，`Pet.remove()` 先打断行为、再 `endVisit`，舞台不留残影；同伴看到它不在了（`isAlive` 为假）就自己收尾。一起来的两只跨着接缝时不互相碰撞（`PetCollisions`），也不会落到对方头上（定住的那只是 `.air`，不当落脚点）。
- **门边探头的姿势**（`Stance.peekSide`，约定写在 `Pose.swift`）：原点是门框线（屏幕边）上、脚下那条线上的一点；facing 指向屋里；身子主要在门框外，上半身往屋里歪，露出脑袋（两只眼睛靠前、看 `pose.look`）和一只扒着门框的手（挂载点 `hand`）；`stanceProgress` 0 只露一点 … 1 脑袋和手完全探出来。绘制器画整只（门框外那半由原来桌面的舞台画），不画影子。
  - Clawd（`ClawdTerrain.peekSide`）：身体还是 16 × 12 格，分三段每段 4 行，屁股那段整个在门框外，胸口、脑袋两段按档往屋里挪整格（台阶，不旋转）；眼睛挨近、靠前（脑袋段右边留两格）；手是屁股段第 2～3 行门框线上的一小块（下面一行阴影），和胸口之间空一行。进度分四档（脑袋露 4 / 6 / 7 / 8 格，胸口 1 / 2 / 3 / 4 格，手 0 / 1 / 2 / 3 格），挂载点手动给。
  - Codex（`peekSideRig`）：脚站在门框外 17 点，整个身子绕脚底往屋里歪 0.08 → 0.28 弧度，大脑袋顺着脖子再探 −22 → 30 参考像素（`peekHeadDX`）、只转回来一点；骨架右手 p > 0.3 以后从门框后伸出来扒在门框线上、下巴底下（手掌盖在脑袋前面）；屏幕往屋里、往鼠标那边滑。身体框横得很宽，围巾按挂载点 `neck`（下巴和躯干顶之间、靠下巴那边）围，不按身体框估。
  - 挂载点 `PetAnchors.neck`（1.0.0）：围巾围在哪，nil 时道具层照旧按 face 和 body 估。脑袋和身子错开的姿势由绘制器给。
- **探身子**（全屏 App）：切到全屏 App 时，概率 `peekChance` = 0.5、距上次至少 `peekCooldown` = 180 秒，才有一只门边探头进来看看，**一定缩回去**，不跟第二只。调试模式（`DebugMode.enabled`）下不看概率和间隔，每次都来，方便上手试。
- **整只画出来**（舞台窗口）：每只宠物在每个空间上有一个"舞台"窗口（`stages`，键是"空间|宠物 id"），不设 `.canJoinAllSpaces`，只属于创建时你所在的空间，所以只能在你到某个空间时给那里备好（`prepareStages`），之后一直摆在那里、用透明度显示隐藏（收起来再摆出来会跑到你当时所在的空间）。探身子期间（`crossings`）宠物自己的窗口藏起来，`syncStages` 每帧把它画到两个舞台上：这边的舞台和它的窗口同一个位置；原来桌面的舞台平移一个屏幕宽（`offset` = −side × 屏幕宽），屏幕边自然把它切成"头在这边、屁股在那边"。切换动画里两个舞台各跟着自己的空间滑，两半接在一起。
- **结束**（`endVisit`）：走进来就住下；缩回去就站到原来桌面上那半身子所在的位置（`x + offset`，夹在屏幕里）；探头时被打断，普通桌面住下、全屏 App 回去。**探到一半你切走了**（`pullBack`）：退回原来的桌面，放在那边的位置，露在屏幕外的部分用 `edgeSlack` 放宽，`StepBackInAction` 从屏幕边走回来。走回来的路上**继续画在原来桌面的舞台上**（`returning`），走完才换回自己的窗口：0.15 秒后切换动画可能还没播完，自己的窗口在所有桌面显示、不跟着空间滑，提前换会让半个身子停在屏幕边不动。那个桌面这次还没去过、没有舞台时只能直接用自己的窗口。
- 探身子期间点不到、拎不起来（舞台不接收鼠标；拎起来会和退回原来的桌面打架）。
- 启动恢复完当前空间没有宠物（都住在别的桌面）时，`afterRestore` 像切过来一样来一只。
- 自测：`MACLINGS_SPACES_TEST=1 MACLINGS_LOG=1` 启动，不真的切空间，假装宠物原来住在看不见的桌面 #-1，走一遍"探身子 → 缩回去"和"探身子 → 切走 → 走回来"，打印自己的窗口和每个舞台的透明度、位置。
- **被带进全屏 App 的**（拎进去、在全屏 App 里召回或领养的）：你离开那个全屏空间时跟着你走（`spaceID` 改成你去的空间），不会留在里面。全屏 App 里的宠物照旧按 0.3.0 的规则躲到角落。
- 菜单栏"把大家叫到这里"调 `gatherHere`，把所有宠物的 `spaceID` 改成当前空间。
- 菜单栏"每个桌面住各自的宠物（切过去会来串门）"可以关掉：关掉后 `spaceID` 不再起作用，两只在每个空间都显示、一直在动（0.3.0 的样子）。

#### 地形补充

- **窗口顶不踩圆角**：站在窗口顶上时，中心离左右边至少 `windowEdgeInset` = max(身宽 × 0.3, 圆角 12 + `footReach`)，脚的外沿刚好踩在平的那一段上。`PetMetrics.footReach`：Clawd 5.5 格，Codex 22 参考像素。
- **走到窗口边站不稳**（`edgeCandidates`）：站在窗口顶、走到真正的窗口边上（离可走范围的端点 < 5 点）时，候选 `edgeTeeter`：脚下一滑，滑到只剩一只脚踩着（`TeeterAction(slipTo:saveChance: 0.85)`），手乱挥，大多稳住往里退，偶尔掉下去。冷却 25～60 秒。稳住后退回去的过程中 `isTeetering` 一直为真（脚下余量放宽），免得退着退着掉下去。
- **放到窗口侧边会扒住**（`grabWindowSideIfNear` + `GrabbedWindowAction`）：拎起来轻轻松手（甩出速度 < 350）、身子挨着某个窗口的侧边（水平 26 点以内，高度在窗口下沿附近到顶边下面一个身高之间）时，自己伸手扒住。先扒稳 0.8 秒，然后决定：往上爬翻上去（窗口顶没贴着菜单栏、体力 > 0.4 时概率 0.45 + 0.2×冒险，体力不够时 0.1）、往下爬到底（0.3），或者跳下去。爬的速度 75 点/秒，体力 < 0.12 就松手。

#### 使坏：把同伴推下窗口（`Brain/PushOff.swift`）

- **触发**（`pushOffCandidates`，候选 `pushOff`）：不在安静模式；自己站在窗口顶上、出现 30 秒以上、`pushOff` 冷却好了；同伴能配对（`Social.canPair`：横向 160 点内、同一高度、都闲着）并且站在同一个窗口上。同伴离哪边的窗口边近，就往哪边推，要求：
  - 同伴离那条边不到 1.4 个身宽，自己在它里侧；
  - 窗口那一边外面到屏幕边还有 1.5 个身宽以上的空（贴着屏幕边的推不下去）；
  - 使坏度 = 爱玩 × (0.6 + 积怨×1.5 − 好感×0.4) > 0.2，分数 0.3 × 使坏度。所以只有调皮、关系不太好或者记着仇的才会干，默认性格下 Codex（爱玩 1.4）比 Claude（0.85）更爱干。
- **过程**（`PushOffSession`）：被推的朝着窗口外发呆、看着下面；会 `tiptoe` 的（现在只有 Clawd）先原地踮脚张望一下有没有人注意，看完（最多 3 秒）再以 0.55 倍速走到紧贴它里侧的位置，到了（开始走后最多 6 秒）就面朝外出拳 `.punch`，0.22 秒后一推：被推的惊叫，`knock(±260, 90)` 往边外飞；会话结束。
- **推完**：使坏的换成 `SnickerAction`：面朝外、盯着对方，先愣 0.6 秒，再笑两轮（`.laugh`）。被推的落地、并且摔懵之类的反应结束后，换成 `PushedAngryAction`：转身看着推它的，0.8 秒后头上冒 💢（`props.anger`）、跺脚（`.angry`），约 4 秒。
- **冷却**：真推出去时才给使坏的设 15～30 分钟（900～1800 秒）冷却，半路被打断的不算。
- **记仇**：推出去时两只的关系积怨 +0.25、好感 −0.05（关系是一对共用一份）。积怨超过 0.35 就会出现挑衅 `provoke`；积怨高了，`pushOff` 的使坏度也更高。
- **不落回原窗口**：被推的飞出去时记下 `pet.noLandOn = 窗口 id`，空中落地检测跳过这个窗口；横向出了窗口左右边 0.3 个身宽以上，或者掉到窗口顶边下面 30 点以下时清掉。原因见第 11 节。
- 表演场景"把同伴推下窗口"：找一个宽 > 400、右边到屏幕边还有 150 点以上空的窗口（不算台前调度缩略图），把 b 放在右边边上、a 放在它左边 120 点，1.2 秒后直接开 `PushOffSession(a, b, edgeDir: 1)`，不经过打分。

#### 菜单重组

- **每只宠物的操作都在右键菜单**（`AppDelegate.petMenu`，`PetView.rightMouseDown` 直接用它）：第一行是加粗的名字（同一个物种有好几只时靠它分辨），然后是状态、喂零食、喂水、洗澡、成长档案、日记、送回家。调试模式下还有摸摸头、去睡觉吧、"做动作（调试）"（这个物种会的全部整段动作，通用意图在前、物种特写在后，名字取 `Gesture.displayName` 的中文），以及"表演（调试，某某主演）"：指定这一只当主角表演场景（`perform(scene:lead:)`，需要等落地再重试的场景用 `lastLead` 沿用主角）。
- **菜单栏只留全局项**：给大家分零食、提示"右键点宠物可以喂它……"、召回所有宠物（到这个桌面）、翻译器、表演（调试）、声音、天气、安静模式、只住在一个桌面、权限等。"表演"和"Codex 像素感"只在 debug 编译里有（`#if DEBUG`），release 里不编译进去。
- **1.0.0 重排**（`AppDelegate+Menu.swift` 的 `buildStatusMenu`，`menuNeedsUpdate` 只调它）：
  1. 每只宠物一个子菜单（复用 `petMenu(_:header: false)`，在别的桌面的标出来），≥ 2 只在当前桌面时有"照顾大家 ▸ 分零食 / 一起喂水 / 一起洗澡"（只照顾当前桌面上的），翻译器；
  2. 把大家叫到这里、休息中的宠物（有收起来的才出现）、领养新宠物（原来的"领养 / 叫回"拆开了，不好懂）；
  3. 安静模式（存 `quietMode`）、活泼等级、声音、天气、"更多设置 ▸"（登录时启动 `SMAppService.mainApp`、语言、小组件之家、每个桌面住各自的宠物、台前调度、系统权限、在 Finder 中显示数据、自动检查更新）；
  4. 检查更新（`Updater`，只有带更新源的正式版才有）、关于（系统标准关于面板 + credits 里的链接和数据位置）、赞助；退出。
- 右键菜单最后一项原来叫"送 X 回家"，和小组件之家的"回家睡觉"撞名，改成"让 X 先去休息（收起来）"。
- 照顾时宠物不在地上（飘着、被拎着）：先戳破鼻涕泡，每 0.5 秒看一次，落地了再做，最多等 8 秒（`care(_:_:tries:)`）。
- 系统权限：每项第二行写用途，补上 Finder 自动化；"一次申请全部"保留。
- 第一次启动（`store.pets` 为空）2.5 秒后弹欢迎窗（`UI/Welcome.swift`，`welcome.shown`），从旧版本升上来的不弹。
- 1.0.0 前 Clawd 的默认名字是 "Claude"：启动时没改过名的（"Claude"、"Claude 2"……）改成 Clawd（`renameLegacyClaude`），物种 id 仍是 `claude`。
- 读数据的警告（`MemoryStore.loadWarnings`）写进运行日志；数据来自更新版本、只读时弹框告诉用户。

#### 0.4.0 的调试方法

- 环境变量（都覆盖真实值，只在 debug 版生效）：

  | 变量 | 作用 |
  |---|---|
  | `MACLINGS_FAKE_CPU=0.95` / `MACLINGS_FAKE_MEM=2` / `MACLINGS_FAKE_OFFLINE=1` | 电脑状态 |
  | `MACLINGS_FAKE_EVENTS=away,userBack,dark,light,plug,loud,screenshot` | 只在调试模式生效：从第 5 秒起每 7 秒按顺序触发一个一次性事件 |
  | `MACLINGS_FAKE_LOWBATT=1` / `MACLINGS_FAKE_NIGHT=1` / `MACLINGS_FAKE_MEETING=1` | 电量低、深夜、在开会（值不是 `0` 就算开） |
  | `MACLINGS_FAKE_WEATHER=rain\|snow\|hot\|cold\|clear\|thunder` | 假装天气，不联网 |
  | `MACLINGS_FAKE_TYPING=1` | 假装一直在打字（不会触发"开始打字时叫一只过来"，只走打分候选） |

- 调试版"表演"菜单下半部分有假装开关（再点一次恢复）：电脑很热、内存很紧、断网、电量低、在开会、深夜、在打字（打开时还会马上叫一只过来，和真的开始打字一样）、下雨、下雪、又晴又热、很冷；再往下是点一下触发一次的"假装：你走开了 / 你回来了 / 切到深色 / 切到浅色 / 插上电源 / 音量开到最大 / 按了截图快捷键"。
- 新增表演场景：`从屏幕边探头串门`（不真的切桌面，只演探头那段）、`放到窗口侧边`（模拟拎起来放到一个高度 > 300 的窗口侧边旁边，测扒住）、`把同伴推下窗口`（两只放到同一个窗口顶上直接开推，见上面"使坏"）。
- `MACLINGS_LOG=1` 会打印系统事件（`系统事件：…`）、天气（`天气：东京 rain 16.0°C`）、"键盘感知已开启"、开始打字时叫过来的是谁（`开始打字：某某 凑过来看`）、切空间（`切换桌面：#1 → #307（全屏），这里住着 []`）、串门 / 探身子 / 走进来 / 缩回去 / 回到哪个空间 / 切走时退回、扒住窗口边的打算和结束原因、推下窗口（`某某 把 某某 推下去了`，带两只的位置和支撑面）。
- 快照：`MACLINGS_SNAPSHOT_SET=v3` 里加了扇扇子、举天线、找到信号、捂耳朵、剪刀手、举伞、墨镜、围巾、堆雪人、雪人堆好和 Clawd 的五个腿部特写，以及戴东西的中间过程（掏睡帽 0.2、戴睡帽 0.6、戴墨镜 0.5、撑伞 0.4）；`=scenes` 的打架格子画出了烟尘里的手脚。
- 攀爬分帧：v3 快照再加 `MACLINGS_CLIMB_SEQ=1`，只画一下攀爬往上、往下各 12 帧（见 8.5）。

### 8.7 0.5.0：动外部的东西

- **活泼等级**（`Brain/Mischief.swift`）：菜单栏"活泼等级"选，存在 `UserDefaults` 的 `mischief.level`，默认 1。debug 版可以用 `MACLINGS_MISCHIEF=3` 临时覆盖。
  - 0 乖巧：不恶作剧（连两只之间推下窗口都不做）。
  - 1 调皮：抓光标、涂鸦、推下窗口。都不碰你的东西。
  - 2 捣蛋：再加推窗口 2 点，需要辅助功能权限。
  - 3 大闹：再加踢桌面图标，需要 Finder 自动化权限。
  - 菜单里选到 2 / 3 时才去申请权限；平时只查不问，不弹框。没给权限的那一级等于下一级。
- **抓住光标挂着**（`ChaseCursorAction`，等级 ≥ 1，扑的时候 35% 概率）：往上扑、头顶碰到光标（横向 35 点内、高度差 14 点内）时 `Pet.grabCursor()`。
  - 用拖拽的物理和姿势（`support = .dragged`），`dragOffset` 让头顶贴着光标尖。
  - 挂着期间 `hangingOnCursor` 为真，窗口不接收鼠标，你照常点东西。
  - 3～7 秒后松手。你按下鼠标（`CGEventSource.buttonState`，不需要权限）、光标甩得比 2200 点/秒快、光标停 2.5 秒以上，也会提前松手，按光标最近的速度甩出去。
  - 行为被打断时 `resetActionState` 里也会松手。
- **涂鸦**（`Brain/Doodle.swift`，等级 ≥ 1，冷却 10～20 分钟）：在地上、离屏幕左右边 700 点内时，走到靠边的地方，面朝屏幕边。
  - 画 3～4.5 秒，涂鸦一笔一笔按长度出现；欢呼一下，欣赏 4～7 秒，再用手抹掉（1.6 秒变淡）。
  - 涂鸦是道具 `PropState.doodle*`，画在宠物自己的窗口里，跟着身体风格：Clawd 和开着像素感的 Codex 是像素涂鸦。像素风至少 11 格宽（`Doodle.halfSize`），不然只是一团。
  - 图案在 `Doodle.strokes`，每次随机挑一种：爱心、星星、笑脸、太阳、小花、小房子、波浪、月亮、小鱼、猫脸、云、彩虹、螺旋、音符、提示符 `>_`。蜡笔颜色随机。新图案用 -1…1 的坐标写几笔，像素风下太挤的笔画会糊成一团（三道彩虹就是），写完在动作片里看一眼。
- **Dock 当平台**（`WorldModel.dock` / `groundY` / `floorSpan`，`DockWatcher.dockFrame()`）：系统给的可用区域按 Dock 高度整条横切，Dock 没占满宽度时两边其实空着。有辅助功能权限、Dock 在主屏底下时，每 2 秒从 Dock 的辅助功能树读图标列表（AXList）的左右范围：
  - Dock 是一块平台（`WorldModel.dockID`，`liveFrame` 返回它，在所有窗口上面、不被挡），和窗口顶一样能站、坐边、探头、从边上跳下去；
  - Dock 左右两边的地面是屏幕真正的底边，地面被 Dock 隔成两段（`floorSpan`），贴 Dock 那侧不留余量；从两边低处横着撞到 Dock 侧面会弹开；
  - "地面这一层"统一用 `pet.onGround`（地上或 Dock 上），不要直接比 `.floor`；量高度（开降落伞、梯子放到哪）用 `groundY(atX:near:)`；爬屏幕边时站在 Dock 上先走到那一头跳下去；
  - 读不到（没权限、Dock 在左右两边或自动隐藏）时照旧：整条底边按 Dock 高度当地面。
  - 层次：Dock 在第 20 层，宠物平时在 `.floating`（第 3 层）。身子碰到 Dock 那一块（左右各放宽一个身宽、往下放宽 40 点）时，宠物窗口抬到 Dock 上面一层（`Pet.aboveDockLevel`），离开就放回去，不然坐在 Dock 边上垂下的腿会被 Dock 盖住。
- **Dock 跟着蹦**（`World/DockWatcher.swift` + `Brain/DockReactions.swift`，不分等级）：
  - `NSWorkspace.willLaunchApplicationNotification`（不需要权限）。0.25 秒后有辅助功能权限就去 Dock 的辅助功能树里找同名的图标、拿 x。
  - 站在 Dock 上（读得到 Dock 时是站在 Dock 平台上；读不到时是地面、Dock 在屏幕底下）的宠物：图标在身边 110 点内的跟着蹦三下（间隔 0.5 秒，和图标弹跳差不多）；远的、不知道图标在哪的一半概率看一眼小跳一下。开会时不蹦。
- **小组件当平台**（`WorldModel.widgets`）：桌面小组件是通知中心（`com.apple.notificationcenterui`）的窗口，在桌面层（层级约 −2147483601），`.excludeDesktopElements` 会把它们排除掉，所以每秒单独读一次。
  - 平台计算时排在所有普通窗口后面，被窗口盖住的顶边站不了。贴着菜单栏摆的小组件顶上没地方，本来就站不了。
- **小组件之家**（`World/Home.swift`、`World/HomeArt.swift`、`Brain/GoHome.swift`、`Pet/Pet+Home.swift`）：每只宠物各把一个小组件当家（一只一个，不合住；以后加宠物也一样），像树屋。
  - 卡片和窗口：系统小组件的窗口四周各有约 8 点透明边（窗口一个挨一个排，看得见的卡片之间隔 16 点；8 点是按截图量的，小号 180×180 的没单独确认）。认小组件、存盘用窗口外框（`frame`）；门、装饰、遮挡判断、身子钻进去的裁剪都用卡片（`card`，`Home.cardInset`）。之前按窗口外框挂，门和卡片之间会隔一条缝。
  - 为什么都挂在下沿：小组件常贴着菜单栏摆，卡片之间只隔 16 点，画到上面或侧面会盖住菜单栏或别的小组件。所以门（活板门，68 点宽）开在下沿正中，绳梯卷着挂在门下，装饰也挂在下沿下面。
  - 挑哪个（`Homes.resolve`，一个小组件只住一只）：先给存过的认回来（同尺寸、离存的中心 40 点内、没被别家占）；认不回来超过 10 秒再认同尺寸里最近的空小组件（真被挪了），一个同尺寸的都没有了才重新挑。没家的挑整个家现在看得见、离屏幕中间最近的空小组件，都被挡着就挑靠屏幕边的。小组件比宠物少时，后面的宠物这次没有家（不出回家的候选，日志打一次）。家累计被挡半小时、没人在家、有看得见的小组件，就搬家（装饰跟着走）。
  - 两个窗口：装饰窗口在小组件层之上、普通窗口之下（`CGWindowLevelForKey(.desktopIconWindow) + 3`，小组件是 +2；实测系统窗口顺序是"普通 → 装饰 → 小组件"），普通窗口盖住小组件时也盖住家；绳梯窗口在 `.floating - 1`，和宠物一样浮在普通窗口上（宠物爬的时候在最上面，梯子也得在）。
  - 回家（`GoHomeAction`）：走到门下 → 门开、绳梯放下来（每秒 900 点）→ 按攀岩的一下一下爬上去（`ropeX` 当墙线，0.3 秒一下、不耗体力，八百多点十几秒）→ 身子进到小组件里的部分不画（`homeClip` 当遮挡）→ 脚到门口就进家（`atHome`：整只不画、不接收鼠标、不碰撞、不被挑去互动）。困了回家睡到精神回来（比在地上睡分高一点）；不困偶尔回去待 40～110 秒，每天第一次回去在里面敲 6 下（门铃跟着晃），添一样装饰。出门：从门里跳下来，出门总会打开降落伞（雨伞、草裙……随物种）；一开始站在地上、梯子那一列到地面都空着时，35% 顺着绳梯爬下来。饿了渴了提前出门；家被窗口挡着就在里面多等（最多三分钟）。放梯子时、爬到一半家被窗口挡住了：收梯子，在梯子上的顺着梯子爬回地上（`.retreat`）。
  - 什么时候不回家：整个家（卡片 + 下面挂装饰的 `HomeArt.depth` 那一条）有一点被普通窗口挡着（装饰在普通窗口下面，挡住了只剩浮在上面的绳梯，很怪；梯子那一列被挡不要紧）、绳梯正在用、门下那个位置不在脚下这块平台上、安静模式。`MACLINGS_LOG=1` 时会打印没回家的原因（每个原因最多一分钟一次）。困了时回家睡（2.5 分）和地上睡（2.2 分）都在候选里，按分数的三次方随机挑，地上睡、挨着睡照样会有。在家睡觉按睡着记账（`sleepingAtHome`）。
  - **只有一个出口**：`leaveHome()`。`resetActionState` 一开始就调它，所以任何 `brain.force` / `cancel`（喂食、表演、被拖、关掉开关）都会让它从门里掉出来（打开降落伞）；`place(at:)` 直接清掉在家状态；每帧自检：在家或在梯子上、但当前行为不是 `GoHomeAction`，也会出来。在家的宠物挂在梯子顶上，不算站在地上，`canThink` / `canPair` 和各种挑同伴的地方本来就排除；另外排除了碰撞、落到同伴头上、多桌面挑串门的。
  - 装饰（`HomeDecor`，12 样）：门牌（总是第一件）、灯笼（晚上或有人在家时亮）、彩旗、吊兰、风铃、鸟屋、串灯（晚上闪）、信箱、秋千、晾衣绳、门铃（有人进出时晃）、星星挂饰。挑哪样按性格权重 `decor.<名字>`。门和单件装饰按 2 倍画（像素格 2 点），横跨的（彩旗、串灯、晾衣绳）只挂最新的一样、避开门和单件；单件挂不下时挂门牌和最近添的几样。门缝透光表示有人在家，门把手上挂"Zz"牌子表示在睡觉。每家的样子写在物种定义里（`PetSpecies.home` = `HomeStyle`：门板和门框颜色、门牌底色、门牌上主人的小头像、门左边一直挂着的标志物），画法只读它、不判断物种：Claude 家暖色木门、奶油色门牌橙色方块头像、门边吊一盆橙花；Codex 家蓝灰色门、淡蓝门牌蓝色云朵头像、门边挂一个会闪蓝灯的小天线。单件装饰从门两边 84 点开始挂，门左边留给标志物。
  - 存盘：`home.json` 在长期记忆目录下，单独一个文件，schema 2 按宠物 id 存每只的家（`homes`），只在挑小组件、小组件被挪、添装饰时原子写入；读坏了改名成 `.corrupt-时间戳` 留着，不覆盖；长期记忆只读时也不写；没有长期记忆的宠物（id 每次启动都变）有家但不存。顶层仍写 `schema` 和空的 `decor`，0.5.0 早期版本读到会进只读、不会当坏文件改名。schema 1（两只合住一个家）第一次读到时先复制一份 `home.json.v1-时间戳`，再把那个家归给挂门牌的宠物（对不上就归添得最多的，再不行归第一只）。事件 `.decoratedHome(item:)`（统计 `homeDecorations` / `lastHomeDecor`，日记"给小组件上的家挂了……"，里程碑 `firstHomeDecor`）。
  - 菜单栏"小组件之家"开关（默认开，标题里显示一共挂了几样）。
- **推窗口**（`Brain/WindowNudge.swift`，等级 ≥ 2 + 辅助功能，冷却 20～40 分钟）：在地上、260 点内有一个窗口的侧边挡在身子高度上，宽度 ≥ 300、外面还有地方站。条件很难碰巧凑齐（窗口要一直垂到地面附近），测试用表演「推窗口」：不看等级和冷却，没有现成的就把宠物放到一个垂到地面的窗口旁边再推，只重放一次；没有这样的窗口会在日志里说，把一个窗口拖到屏幕最下面再试。
  - 走过去，面朝窗口，蹲一下、出拳。窗口用辅助功能往外挪 2 点（按 pid + 位置大小找 `AXWindow`），窃笑 2.5～4.5 秒，再出拳推回原位。
  - 推回去之前看一眼：窗口不在推完的位置上（你挪过）就不动。行为被打断时 `stop` 里也推回去。
- **桌面图标**（`World/DesktopIcons.swift`）：
  - 读：辅助功能，Finder 应用下面（跳过 `AXWindow`）三层以内的 `AXImage` 就是桌面图标，取名字和位置，最多 3 秒读一次，辅助功能调用超时 0.25 秒（Finder 卡住时不拖住动画）。图标排在小组件后面当平台，编号是合成的（最高位置 1），`liveFrame` 认得。
  - 踢图标（`KickIconAction`，等级 3 + Finder 自动化，冷却 20～40 分钟）：站在一个图标上、同一排 90 点内还有一个图标时，走到这边的边上，先往后缩一下蓄力，再踢一脚（不会踢的出拳）；踢出去 0.16 秒、脚碰到的那一刻脚尖扬起一团尘土、身子一震、"咚"一声，图标沿一个小弧飞出去 70 点，先快后慢地停下（`KickIconAction.flight`，8 步、每步 0.04 秒），然后窃笑。6～10 秒后推回去。旁边没有图标（图标竖着排成一列很常见）时，在脚下的图标上跺两下脚（会踏步的踏步，不会的原地小跳两下，跺脚时允许离地），站到图标正中，第二下落地时脚下的图标贴着地先快后慢地往屏幕里面滑 60 点（滑过去的地方不能压着别的图标），宠物由平台带着一起滑（不要再手动挪，会算两遍）。
    - 旁边有图标时每次随机挑一种使坏法（`KickIconAction.Verb`）：踢一脚（上面说的）、屁股砸（蹲下蓄力跳到旁边那个图标正上方，落地压扁、两边扬尘、坐下，图标往下一沉再滑开 60 点，自己坐在上面跟着走）、冲过去滑（退到自己图标另一头，快步助跑跳上去，图标载着它滑出去 100 点）。后两种滑出去的路上压着别的图标时只踢。原因：宠物站在图标顶上，旁边那个和脚一样高，踢只扫过它的顶边，"踢中"的感觉天生弱，跳到它上面去整更看得出是在整它。
    - 挪图标走 `DesktopIcons.kick`，在后台线程按轨迹一步步挪：Finder 脚本一次几十毫秒，0.5.0 之前在主线程上一下读、挪、再读，连跑三下宠物就定住了，踢的那一下没有力道。每一步都回主线程改掉记住的位置（`moveCached`），并丢掉挪之前开始的读取结果，免得站在上面的宠物按旧位置掉下去。最后读一次实际位置记账（开着"对齐网格"会吸附）。
    - `MACLINGS_KICK_DRYRUN=1` 只打日志、不真的挪，用来自测流程。表演「踢图标」不看活泼等级，会先把宠物放到一个图标上（优先旁边有图标的），只重放一次。
  - 挪用 Finder 的 `set desktop position`（按显示名找 `first item of desktop whose displayed name is …`），只相对挪，不管坐标原点在哪。
  - 权限：`AEDeterminePermissionToAutomateTarget` 带 `askUserIfNeeded = false` 只查不问；菜单里选"大闹"时才带 `true` 申请。`Info.plist` 有 `NSAppleEventsUsageDescription`。
  - **账本**：每次挪动记在 `UserDefaults` 的 `desktopIcons.ledger`（名字、原位置、推到哪）。到时间、`SIGTERM`、正常退出时推回去，下次启动时也会把上次没推回去的推回去。推回之前看图标还在不在推开的位置上（你挪过的不动）。权限被收回时不推（发 Apple 事件会弹框），账留着。
- **废纸篓**：没做。`~/.Trash` 受隐私保护，没有完全磁盘访问权限读不到（探针实测），不值得为它要这个权限。
- **探针**（`App/Probe.swift`）：`MACLINGS_PROBE=desktop` 打印屏幕、Dock 实际范围、Finder 自动化权限、非普通层的窗口（按 App 分组）、Finder 桌面和 Dock 的辅助功能树、废纸篓能不能读，然后退出，不发 Apple 事件。辅助功能权限按启动它的进程算：从终端或 Claude Code 跑，算的是终端的权限；要看 App 自己的权限，用 `open -n --env MACLINGS_PROBE=desktop --stdout 文件 -a /Applications/Maclings.app`（装的必须是 debug 版，release 里没有探针）。

### 8.8 1.0.0：《创造亚当》彩蛋（`Brain/Creation.swift`）

致敬米开朗基罗的西斯廷天顶画（公有领域）：两只关系不错、闲着、站在同一块平台上、隔着合适的距离时，偶尔会摆出这幅画。一只往后半躺、懒懒地伸手（亚当），一只裹着红斗篷飞过来、使劲伸手（上帝）。两个指尖停在差一点就碰到的地方，停一两秒，指尖之间"滋啦滋啦"放电，两只被电得一抖。App 图标也是这一幕（见下面"图标"）。

- **两个通用意图**（`Pose.swift`）：`reclineReach`（半躺伸手）、`flyReach`（飞来伸手），两个绘制器都实现。画法见 7.1、7.2。两只站在同一块平台上，会话只能左右挪，所以伸出去那只手的**指尖高度是跨物种的约定**：
  - 半躺 `Intent.reclineTipHeight` = 49.5 点（Clawd 16.5 格）；
  - 飞来 `Intent.flyTipHeight` = 49.5 点，和半躺一样高：原画里两根手指在同一高度、两臂几乎水平地对着伸。
  - 历史：v1、v2 是 19.5 / 22.5，v3 是 25.5 / 28.5，v4 起 49.5 / 49.5（按原画量：亚当的指尖比脚尖高很多，两只的手同一高度）。Clawd 半躺整个人连同身下的坡抬高 8 格，躺在土丘顶上；Codex 飞来横着飞在高处。
  - 半躺可以带一道坡：挂载点 `seat`（从后往前一串点）。道具层在身后画一道土坡（`Scene.bank`），开头 0.3 秒从地里拱起来。站位 `plan` 留身后地方时也按 seat 和撑地的手最远的那一点算。
  - 新物种照这两个数做，搭配谁都能指尖对指尖。飞来时原点仍是脚底在地面上的那一点，身子画在上面；这时 `Pet.updatePose` 不画脚下那条贴边的影子。
- **站位**（`CreationLayout`，纯函数，会话、`creation` 快照、App 图标共用）：
  - 用两个姿势"保持阶段"的挂载点 `hand` 算上帝的原点应该在亚当的哪里（`godX`），两个指尖之间空 `gap` = 6 点。
  - 只读绘制器的挂载点，不判断物种。
- **谁演上帝**（`CreationSession.cast`）：两个意图都会的才能演。都能演时，按性格权重 `gesture.flyReach / gesture.reclineReach` 的比值，爱飞的演上帝，一样就看谁更爱冒险。
  - 默认 Clawd 带 `gesture.reclineReach: 1.5`、Codex 带 `gesture.flyReach: 1.5`，所以 Clawd 演亚当、Codex 演上帝（蓝色和深红斗篷相配）。v4 曾经反过来，v5 换回来。
  - 不判断物种。
- **触发**（`creationCandidates`，候选 `creation`）：
  - 不是安静模式、两只都出现 10 分钟以上；
  - `Social.canPair`（320 点内、都醒着闲着、同一高度），并且站在同一块平台上；
  - 好感 ≥ 0.35、积怨 < 0.25、不在打架冷却期；
  - 站位放得下（`plan`）：上帝要站的位置和先停的远 26 点的位置都在它能走的范围里，亚当身后留得出躺下去的地方，现在的距离在站位要的 0.6 倍到再远 140 点之间；
  - 全局冷却 4～8 小时（`UserDefaults` 的 `creation.nextAt`，真开始演时才设，重启也记得）。
  - 分数 0.04 × (0.5 + 好感)，按三次方抽签，很难抽中：两只常在一起闲着时，大概一天一两次。
- **流程**（`CreationSession`，a 是发起的那只，演哪个角色另外记）：
  1. `gather`：上帝走到站位再远 26 点的地方，边走边看着亚当；亚当转过来等着。
  2. `look`：互相看 0.9 秒。
  3. `pose`：两只同时做 `reclineReach` / `flyReach`，上帝的斗篷鼓开（`props.cloak`），蹿起来时"啵咿"一声（`jump`）。等 1.25 秒，两个开头的动画都放完。
  4. `approach`：上帝按两个手尖的实际距离（上一帧的挂载点）每秒挪 15 点，停在指尖相隔 6 点的地方。是直接挪 `pos.x`、夹在它能走的范围里，不用 `walk`：走路会把放完的姿势清掉，而且这时不该迈步。
  5. `hold`：停 1.5 秒，这就是那幅画。
  6. `zap`：0.9 秒。画电光的那只（按画风挑，见 7.3）放一次 `zap` 音效，每帧把电光劈到对方的手尖，亮度一闪一闪。两只的好感 +0.05。
  7. `jolt`：姿势、斗篷、电光一起收掉，两只各自往后一蹿（`hop`，直接设 `surprised` 反应，不调 `react()`，它会打断会话）。
  8. 落地后头晕 1.1 秒（直接设 `dizzy` 反应），然后一起笑、各冒一颗爱心，会话结束。
- **打断**：
  - 任何一方被拎走（`bothPresent`），或者被吓到（反应会 `brain.cancel`，会话跟着结束），会话就结束。被戳是 `.happy` 反应，不打断行为，但会让它跳离地面：蹿起来之前"两只都得在地上"的检查会结束会话，蹿起来以后再戳只会多跳一下。两边各自收场（`resetActionState` 清掉姿势和朝向）。冷却在真摆出姿势时才扣，走位、对视阶段被打断不算一次（调试表演也会扣）。
  - 蹿起来之前，任何一方不在地上、或者两只不在同一块平台上（窗口关了、被撞飞），也结束。
  - 走不到位置（7 秒）、有一方不会这个姿势、总时长超过 28 秒，都会结束。
  - 斗篷和电光在 `end()` 里收，`Pet.settleTransientProps` 兜底。`MACLINGS_LOG=1` 时打印结束原因。
- **没实测的**：会话的时序、手感（飘过来的快慢、停多久、被电以后的一蹿）只能在真 App 里看。用 debug 版加 `MACLINGS_LOG=1`，右键某只"表演（调试）→ 创造亚当"，或 `MACLINGS_DEMO=1 MACLINGS_DEMO_SCENES=创造亚当`。
  - 表演不看关系、冷却和距离。上帝在哪边站不下就换到另一边，再走过去。
  - 日志里会打印谁演谁、上帝在哪边，最后是 `⏹ CreationSession 结束（…）演完了`。
- **快照**：`MACLINGS_SNAPSHOT_SET=creation MACLINGS_PIXEL=1 MACLINGS_SNAPSHOT=out.png`。
  - 上半部分：每个物种两个姿势的进度帧、朝左、眨眼、斗篷展开和收起的中间过程。红点是 `hand`，蓝点是 `otherHand`，两边的短横线是两个指尖高度的约定。
  - 下半部分：四种搭配（默认、角色互换、各自左右镜像）按 `CreationLayout` 摆在一起，带电光，右边是两个指尖的 7 倍放大图。改了这两个姿势或道具，看一眼四种搭配的缝是不是都还在、电光是不是连着两个指尖。
- **App 图标**（`SnapshotAssets.exportIcons`）：`MACLINGS_PIXEL=1 MACLINGS_ICON=<目录> .build/debug/Maclings`。
  - 用真实绘制器 `PetView.drawPet` 画 1024 × 1024：macOS 图标网格（824 × 824 的圆角方块，四边留 100，圆角 185，带轻投影）。v5 是对角线构图：左下是绿色山丘从左边鼓起来托住 Clawd（亚当），坡面照着他姿势的 `seat` 走，过了脚尖圆圆地往右下落；右上是 Codex（上帝）横着飞、裹着深红斗篷。两只的手臂都朝对方额外倾斜（`PetPose.creationTilt`，只有图标用：亚当 `iconAdamTilt` > 0 时换成手臂明显往右上伸的版本（v6：每 3 格抬 1 行，比平时长 3 格、高 5 行，手腕只垂一格），上帝 `iconGodTilt` 斜着往左下指），两个指尖沿 `iconGapAngle` 的斜线隔开 `CreationLayout.gap`，缝的中点在 `iconFocus`（中间偏左、偏上）。缝里不画电光，只垫一小团暖光；上帝身后一大团柔光。App 里的场景不倾斜，两只指尖照约定在同一高度。
  - 上帝按 `iconScale` 2.8 个图标像素画，亚当再放大 `iconAdamScale` 1.45 倍（v7：躺在山坡上被挤得太小，放大到和 Codex 的比例感差不多、略大），两指之间的缝按两只缩放的平均算。缝的中点在 (540, 470)。亚当的抬手版本（`creationTilt` > 0）上身少躺平一点（靠一半的身子）。上帝的原点对齐到 Codex 像素感的格子。图标里不画姿势自带的那道小坡（`seatHidden`），改画整片山丘。 v10：抬手版本的两条腿（`iconLegs`，只影响图标）都是 2 格粗：伸直的那条从屁股前下角出来，每 3 格落 1 行贴着坡面伸出去，身下的坡面也换成贴着它底边走的 `iconBank`（`ClawdCreation.bank` 和选帧一样按 `creationTilt` 挑），身子、两条腿之间不再留洞；屈起的那条大腿比小腿粗，大腿底下的空当用阴影色填上。
  - v7 只留"神性夜空"一种配色（从 v6 的暖色黄昏出发）：深蓝紫的夜空，像素星点，几组星座连成电路走线（横平竖直、45° 斜切、方焊点，淡青色，放在两只身后的空处）；上帝身后一团暖光加 18 道放射光；上帝整只带一圈暖色辉光（斗篷边缘发光）；山丘深绿，坡沿一道青色微光；两指之间的缝一团白金色光芒，叠一颗像素十字星。按 `IconStyle.divine` 的强度出三张：`icon-divine.png`（主版本，1，v9 定稿）、`icon-divine-soft.png`（0.6）、`icon-divine-strong.png`（1.45）。再出一张 `compare.png`（导出程序自带的各尺寸对比），每种一行 256、128、64、32、16，都从 1024 那张一半一半缩下来。
  - 一定带 `MACLINGS_PIXEL=1`，不然像素感的格子大小取决于调试菜单存过的设置。
  - `MACLINGS_ICON_SCALE`、`MACLINGS_ICON_FOCUS=x,y` 可以临时改缩放和焦点位置，试构图用。
- **做成 `.icns`**：`scripts/make-icns.sh <选定的 1024 PNG> [输出]`，用 `sips` 缩出 16、32、128、256、512 的 1x、2x，再 `iconutil` 打包。定稿的图标（v10 神性夜空标准版）放在 `Resources/AppIcon-1024.png`，生成的 `Resources/Maclings.icns` 一起提交；`scripts/build.sh` 把它复制到 App 的 `Contents/Resources`，Info.plist 带 `CFBundleIconFile`。换图标时重新导出、重新生成 icns 再提交。

## 9. 关键参数

| 参数 | 位置 | 现值 | 调整方向 |
|---|---|---|---|
| 重力 | `Pet.gravity` | 2200 点/秒² | 调小 → 跳得高、飘得久 |
| 甩出速度 | `Pet.mouseUp` | 拖动速度 × 0.6，上限 1600 | 调大 → 飞得快 |
| 摔晕阈值 | `Pet.land` | 落地速度 > 1600（自己跳的不算） | — |
| 走路速度 | `Personality.walkSpeed` | Clawd 50，Codex 60（0.4.0 前 85） | Codex 的步长 `PetMetrics.gaitStep` 跟着走路速度定，改速度时看一眼 `MACLINGS_WALK_SEQ` 快照 |
| 思考间隔 | `Brain.update` | 0.8 秒 | — |
| 切换阈值 | `Brain.update` | 当前分 × 1.35 + 0.25 | 调小 → 更容易半路改主意 |
| 窗口刷新 | `AppDelegate.tick` | 0.1 秒 | — |
| 平台过滤 | `WorldModel.refresh` / `rebuildPlatforms` | 窗口 ≥ 120×60、透明度 ≥ 0.1；离菜单栏 40 点内的顶边不算；被挡后剩余 > 40 点宽才算 | — |
| 窗口顶圆角 | `Pet.windowCorner` | 12 点 | 调大 → 站得离窗口边更远 |
| CPU 算热 | `SystemMonitor.Status.hot` | 近 20 秒平均 > 80% | — |
| 电量低 | `SystemEvents.lowBattery` | 没接电且 ≤ 20% | — |
| 深夜 | `SystemEvents.lateNight` | 0:00～4:59，精力消耗 ×1.6 | — |
| 天气换装 | `Weather.sunny` / `cold` | 墨镜：晴天白天 ≥ 28°C；围巾：≤ 8°C 或下雪 | — |
| 正在打字 | `InputWatcher.typing` | 3 秒内 ≥ 6 下，最后一下在 1.5 秒内 | — |
| 开始打字叫一只 | `InputWatcher.onTypingStart` / `WatchTypingAction.invite` | 停 4 秒以上再打算新的一段；70% 概率来一只；冷却 45～120 秒 | 调大概率 → 更常来看 |
| 戴上 / 收起 | `Pet.animateWear` | 戴上 1 秒、收起 0.6 秒；手里的东西冒出来 0.35 秒 | — |
| Codex 攀岩腿长 | `CodexRenderer.drawFeetLeg` | 按到落脚点的距离，夹在 23～46 参考像素 | 上限调小 → 靠里的腿踩不到墙 |
| 推下窗口 | `pushOffCandidates` / `PushOffSession` | 使坏度 > 0.2；冷却 15～30 分钟；一推 (±260, 90)；积怨 +0.25 | — |
| 整段动作稀有度 | `GestureRarity` / `GestureTier` | 6 档；基础权重 1 / 0.5 / 0.2；少见 40 分钟 + 110 分钟、稀有 1.5 小时 + 2 小时、传说 24 小时 + 24 小时（额外部分 ÷ 性格权重）；冷却档之间至少隔 20 分钟 | 改完跑 `MACLINGS_GESTURE_STATS` |
| 《创造亚当》 | `creationCandidates` / `CreationSession` / `CreationLayout` | 分数 0.04 × (0.5 + 好感)；好感 ≥ 0.35、积怨 < 0.25；全局冷却 4～8 小时；指尖空 6 点；先停远 26 点、每秒飘 15 点；停 1.5 秒、电 0.9 秒；好感 +0.05 | 分数、冷却调大调小 → 更常 / 更少见 |

**性格**（`SpeciesRegistry`）

| | Clawd | Codex |
|---|---|---|
| 走路速度 | 50 | 60 |
| 好奇 | 1.25 | 0.9 |
| 爱玩 | 0.85 | 1.4 |
| 社交 | 1.25 | 0.9 |
| 冒险 | 0.8 | 1.4 |
| 易困 | 1.1 | 0.75 |
| 偏好 | 看鼠标、敲电脑、思考、灵光一闪、冥想；少跳霹雳舞；《创造亚当》里爱演半躺的亚当 | 追鼠标、抱笔记本、蹦；少抱头；《创造亚当》里爱演飞来的上帝；整段动作总倾向 `"gesture"` 0.65（1.0.0，压回和 Clawd 差不多：闲置决策里约 17%～18%，之前 Codex 约 42%） |

---

## 10. 调试工具

**本节所有调试工具只在 debug 编译里有**（1.0.0 起）。发布用的 release 编译（`swift build -c release`，`scripts/build.sh` 默认就是 release）里：

- `DebugMode.enabled` 恒为 `false`，没有任何运行时开关能打开它（`MACLINGS_DEBUG` 已经去掉）。
- 所有 `MACLINGS_` 环境变量都不读，包括 `MACLINGS_DATA_DIR` 和 `MACLINGS_LOG`。读取入口 `DevEnv`（`App/DebugMode.swift`）只在 `#if DEBUG` 下存在，release 里漏包一处就编译不过；快照、动作片、素材导出、探针、音效导出、语言 / 记忆自检这些文件整个包在 `#if DEBUG` 里，变量名和调试菜单文字都不进发布的二进制。
- 运行日志（`RunLog`，写 `~/Library/Logs/Maclings/`）不是调试功能，release 照常写。
- 所以下面这些用法**必须用 debug 版**：`.build/debug/Maclings`，或 `MACLINGS_CONFIG=debug scripts/build.sh` 打出来的 `build/Maclings.app`（`scripts/install.sh` 不加 `--release` 时也是 debug 版）。对 release 版加这些变量会被静默忽略，**它会当成普通启动：真的开窗口、读写正式数据目录**。尤其是 `MACLINGS_DATA_DIR`：在 release 上不生效，测试数据会直接写进用户的正式记忆。
- 网站、README、DMG、App 图标用的素材（`MACLINGS_EXPORT_SPRITES`、`MACLINGS_DMG_BG`、`MACLINGS_REEL`、`MACLINGS_ICON`）同样只能用 debug 二进制导出。
  - `MACLINGS_EXPORT_SPRITES` 会删掉目标目录下每个物种的整个 `anims/` 再全部重画、重写 `pet.json`。所以不要直接指向 `Website/`。更新网站素材用 `scripts/export-website-pets.sh`：编译 debug、导到 `build/website-pets/`、校验，再同步到 `Website/site/pets/`（只换每个物种的 `anims/`、`pet.json` 和 `pets.json`）；先加 `--dry-run` 看和现在的差别，不写。
  - 弹电吉他导出成循环的 `guitar`（不带 `gesture.` 前缀，60 帧一整圈，从第二圈取帧，首尾接得上），不进网站的随机动作池。

| 工具 | 用法 | 用途 |
|---|---|---|
| 运行日志 | `~/Library/Logs/Maclings/maclings.log`（release 也写；debug 版设了 `MACLINGS_DATA_DIR` 就在那个目录里）；debug 版 `MACLINGS_HEARTBEAT=60` 每分钟一次心跳 | 启动、退出方式（菜单 / Apple 事件发送方 / 信号发送方）、上次被直接杀掉、睡眠唤醒、心跳（内存、CPU、安静占比、看不见占比）、整段动作（冷却档每次一行，其余每次心跳汇总一行，1.0.0）、屏幕睡了 / 亮了、锁屏 / 解锁、按空闲时间算的走开 / 回来（0.5.0） |
| 整段动作频率统计 | `MACLINGS_GESTURE_STATS=1`（或 `=天数`，默认 200 天）`MACLINGS_DATA_DIR=<临时目录> .build/debug/Maclings` | 用真的 `pickGesture`、`GestureSchedule`、`gestureScore` 模拟两物种很多天，打印每档、每个动作平均每 24 小时几次、平均间隔、某天一次都没有的比例，以及闲置决策里选整段动作的比例；不造窗口、不读写记忆、不写运行日志就退出（1.0.0）。其他候选按典型场景简化（假设印在输出里），所以只看相对比例和冷却档频率 |
| 姿态快照 | `MACLINGS_SNAPSHOT=out.png <App 可执行文件>` | 把每个物种的各种姿态画到一张图上，然后退出。改外形后先看它 |
| Codex 转头快照 | 再加 `MACLINGS_SNAPSHOT_LOOK=1` | 只画 Codex 的 16 个视线方向 |
| 动作片（视频） | `MACLINGS_REEL=out.mp4 <可执行文件>`（要在沙盒外跑，沙盒里找不到视频编码器）；`MACLINGS_REEL_ONLY=挥手,攀岩` 只出名字或章节含这些字的片段 | 两只并排逐帧播放：基本动作、所有整段动作（按绘制器的 `gestures` 自动列出，不会的写"不会"）、被动状态和地形、降落、道具和天气。旁边写同名 `.txt` 章节表。只模拟姿态，不跑行为和物理（0.5.0） |
| Clawd 动画总览 | `MACLINGS_CLIPS=out.png MACLINGS_CLIPS_STEP=4 <可执行文件>` | 25 套动画按间隔抽帧，帧号标在下面，查帧号用 |
| 0.2.0 姿态 | `MACLINGS_SNAPSHOT_SET=v2 MACLINGS_SNAPSHOT=out.png` | 新站姿、所有意图、道具、对话气泡，每格带名字 |
| 双宠场景 | `MACLINGS_SNAPSHOT_SET=scenes MACLINGS_SNAPSHOT=out.png` | 站头顶、背人、聊天、吵架、打架、生闷气、一起睡、抢零食，检查挂载点对齐 |
| 门边探头 | `MACLINGS_SNAPSHOT_SET=peek MACLINGS_SNAPSHOT=out.png` | 多桌面串门的 `peekSide`：两个物种各自进度 0 / 0.3 / 0.6 / 1（左边）和 0.3 / 1（右边），一上一下叠着探头的两种搭配（左右、对看、进度 0.3）。竖线是屏幕边（门框），线外蒙淡；红点 hand、绿点 headTop、蓝点 face，橙色虚线是上面那只停的高度（1.0.0） |
| 《创造亚当》 | `MACLINGS_SNAPSHOT_SET=creation MACLINGS_PIXEL=1 MACLINGS_SNAPSHOT=out.png` | 两个姿势的进度帧、斗篷展开收起、四种搭配按站位摆在一起和指尖放大图（1.0.0，见 8.8） |
| 弹电吉他 | `MACLINGS_SNAPSHOT_SET=guitar MACLINGS_PIXEL=1 MACLINGS_SNAPSHOT=out.png` | 每个物种三段各一拍的逐格、三个重拍、朝左、墨镜、睡帽、眨眼；红点 hand、蓝点 otherHand、绿点 headTop（1.0.0） |
| App 图标 | `MACLINGS_PIXEL=1 MACLINGS_ICON=<目录>`（可选 `MACLINGS_ICON_SCALE`、`MACLINGS_ICON_FOCUS=x,y`）；做成 `.icns`：`scripts/make-icns.sh <1024 PNG> [输出]` | 三种配色的 1024 图标 + 各尺寸对比图 `compare.png`（1.0.0，见 8.8） |
| 攀爬分帧 | `MACLINGS_SNAPSHOT_SET=v3 MACLINGS_CLIMB_SEQ=1 MACLINGS_SNAPSHOT=out.png` | 一下攀爬往上、往下各拆成 12 帧，看脚有没有空蹬（0.4.0） |
| 走路分帧 | `MACLINGS_SNAPSHOT_SET=v3 MACLINGS_WALK_SEQ=1 MACLINGS_SNAPSHOT=out.png` | 走路一圈拆成帧（朝右、朝左、跑），地上刻度跟着世界挪，看着地的脚滑不滑（0.4.0） |
| 像素感 | 菜单栏"Codex 像素感"（只在 debug 版有）；`MACLINGS_PIXEL=1.5`（0 关）；`MACLINGS_SNAPSHOT_SET=pixelwalk MACLINGS_SNAPSHOT=out.png` | 改 Codex 的像素格大小；连续走路帧的脚底条，看着地的脚抖不抖（0.5.0）。release 固定默认 1 点，不读存过的偏好 |
| 活泼等级 | `MACLINGS_MISCHIEF=0…3` | 临时改活泼等级（0.5.0） |
| 累了 | `MACLINGS_STAMINA=-1`（调试模式） | 一出来就累（负数表示要歇更久才缓过来），看冒汗、喘气（0.5.0） |
| 喘气白雾逐帧 | `MACLINGS_SNAPSHOT_SET=tiredpuff MACLINGS_SNAPSHOT=out.png`；加 `MACLINGS_PUFF_T0=900 MACLINGS_PUFF_DK=0.0013889` 模拟跑了一刻钟、正在恢复体力，`MACLINGS_PUFF_OLD=1` 用旧算法对照 | Codex 站着累了，每 1/60 秒一帧画 60 帧，看白雾是不是一口一口平滑地变大、变淡（0.5.0） |
| 小组件之家 | `MACLINGS_SNAPSHOT_SET=home MACLINGS_SNAPSHOT=out.png`；表演"回小组件之家""回家睡觉""给家添一样装饰"（家被窗口挡着就不表演，`MACLINGS_HOME_FORCE=1` 照样回）；`MACLINGS_HOME_STAY=8` 在家只待几秒，`MACLINGS_HOME_LADDER=1` 出门总爬梯子（0 总跳）；`MACLINGS_ENERGY=0.2` 一出来就困 | 快照三格：白天挂满、晚上有人在家睡、门开着爬梯子（0.5.0） |
| 演示主演 | `MACLINGS_DEMO_LEAD=codex`（配合 `MACLINGS_DEMO`） | 指定演示场景由哪只主演（物种 id），不给就是第一只（0.5.0） |
| 桌面探针 | `MACLINGS_PROBE=desktop`（要看 App 自己的权限就用 `open -n --env … --stdout …`） | 小组件、桌面图标、Dock、废纸篓能拿到什么（0.5.0） |
| 行为日志 | `MACLINGS_LOG=1 <可执行文件>` | 每次选中行为时打印 `时间 物种 行为 [动作 时长]`；还会打印每句话（原文 → 翻译）和会话结束原因 |
| 调试模式 | 只看编译配置：debug 编译恒开，release 编译恒关（1.0.0 起没有 `MACLINGS_DEBUG`） | 菜单栏的"表演"菜单（场景、假装开关、假装事件）、"Codex 像素感"，右键菜单里的"摸摸头""去睡觉吧""做动作""表演（某某主演）"这类直接下命令的菜单项。这些都用 `#if DEBUG` 包着，release 里根本不编译进去（直接下命令会让人很快玩腻） |
| 假装真实世界 | `MACLINGS_FAKE_*`（见 8.6） | 不用真的等 CPU 热、下雪、深夜、开会，也不用真按截图键 |
| 自动表演 | 再加 `MACLINGS_DEMO=1`（可选 `MACLINGS_DEMO_SCENES=背人,打架`） | 每 22 秒自动表演"表演"菜单里的下一个场景，配合日志和探针验证 |
| 临时数据目录 | `MACLINGS_DATA_DIR=<目录>`（只有 debug 版认） | 测试时用，不碰用户的正式记忆。release 版不认，会写正式数据 |
| 音效导出 | `MACLINGS_SOUNDS=<目录>` | 每个音效、每只的几句示例说话导出成 WAV |
| 语言自检 | `MACLINGS_LANG_TEST=1` | 编码往返、损坏检测、翻译、模拟对话 |
| 注册表自检 | `MACLINGS_REGISTRY_TEST=1` | 特写有没有登记、重名、重复定义，性格权重里的动作名和装饰名对不对得上；有问题退出码 1 |
| 记忆自检 | `MACLINGS_MEMORY_TEST=<临时目录>` | 存读、损坏容错、离线补算、30 天成长模拟；1.0.0 起还有补齐的计数（只计数不写日志、不推偏好）、新里程碑、认识天数的精确日期、日记里记一句、旧档案升级（补计数、补发里程碑、不重复、不升 schema）、成长档案文字，并把档案画成 `<临时目录>/memtest/profile.png` 自查排版 |
| 探针 | `swiftc -O -o .build/probe scripts/probe.swift`，然后 `.build/probe [秒数]` | 每 2 秒打印每只宠物的位置和脚下的窗口，不看屏幕也能确认没卡住 |

可执行文件用 `.build/debug/Maclings`（`swift build` 后），或者 `MACLINGS_CONFIG=debug scripts/build.sh` 打出来的 `build/Maclings.app/Contents/MacOS/Maclings`。`scripts/build.sh` 默认打的是 release，上面的环境变量对它都不起作用。
快照和动画总览不会和正在运行的 App 冲突，它们画完就退出。

**改完代码的验证流程**

1. `swift build --disable-sandbox` 编译。
2. 动了外形的话，跑快照看图。
3. `MACLINGS_CONFIG=debug scripts/build.sh` 打包（或 `scripts/install.sh`，默认装 debug 版），停掉旧进程（`pkill -x Maclings`），重新启动。发版前再用 release 编一次，确认 `#if DEBUG` 没包多也没包少。
4. 动了行为的话，加 `MACLINGS_LOG=1` 启动，看日志确认行为真的被选中、正常结束。双宠互动用 `MACLINGS_DEMO=1` 自动触发，并且一定加 `MACLINGS_DATA_DIR` 指向临时目录。
5. 动了物理或平台的话，跑探针。

---

## 11. 踩过的坑

- **多桌面不能靠"窗口只属于一个桌面"来放宠物**：最初的做法是宠物窗口平时只属于启动时的"家"，串门时临时打开 `.canJoinAllSpaces`。问题是我们没法把窗口送到指定的桌面，只能开关"在所有桌面显示"：留在家里的那只只能等你回去（期间暂停、对深浅色都没反应），串门的那只则会跟着你划到每一个桌面，看起来像在屏幕坐标不变地瞬移；重启时你在哪个桌面哪里就成了家，用户看来就是"一只不见了"。现在宠物窗口始终在所有桌面显示，住哪里由我们自己记、自己显示隐藏。
- **放完的整段动作留着会让宠物静止滑行**：`gestureDone` 只是时间到了，`gesture` 还在。捉迷藏里找的那只每段先张望、下一段直接 `walk`，张望没被清掉，绘制器一直画它的最后一帧，于是整只定住从屏幕一边滑到另一边。同类问题："先 `walk` 再 `playGesture`"会让走路被取消（串门走进来没走、Clawd 推人时没走到就隔空推）。还有分开冷静时按固定 0.7 秒出发走开（Codex 跺脚要 1.5～3 秒，会边跺边滑），捉迷藏躲在屏幕边外的那只被找到时先走回来再笑（笑把走回来取消了，结束时一收 `edgeSlack` 就跳进来）。现在一走路就清掉放完的动作，这几处都改成先做动作、做完再走；`MACLINGS_LOG=1` 时 `playGesture` 取消正在走的路会打印 `⚠️ 做 … 取消了走路`，新写行为时看一眼。
- **Codex 走路滑步**：照搬原版跑步行（8 帧按时间放、腿只平移 ±7 参考像素），每秒 85 点走起来，着地的脚只跟得上身体的八分之一，像整只在冰上滑；Clawd 每圈只走 18 点左右，和像素腿迈一步差不多，看不出来。按时间放的步子还有个毛病：走着走着速度变了（累了、开会），步子会跳。现在按走过的距离迈步、着地的脚钉住（见 7.2）。以后给新物种画走路，先算"一圈身体走多远"和"着地的脚相对身体退多远"是不是一样。
- **全屏 App 也是一个空间**：第一版多桌面只认"空间"，全屏 App（比如全屏的浏览器）也被当成一个没有宠物的桌面：每次切进去，最好奇的那只就来串门、住在里面，你切回普通桌面时那里还有另一只，不算空桌面，它就一直留在全屏 App 里，用户看来就是"它跑到另一个桌面去了"。标记窗口没法知道空间类型，所以改成读系统的空间列表（私有接口，带退回）。
- **"在所有桌面显示"的窗口不跟着空间滑**：切换动画里它停在屏幕上不动，所以探身子时不能用宠物自己的窗口画，要用只属于那个空间的舞台窗口。
- **SwiftPM 在受限的沙盒里（比如 AI 编程助手的命令沙盒）报 "Invalid manifest"**：`swift build` 要加 `--disable-sandbox`（`build.sh` 已经加了）。
- **运行 App、`pkill`、探针要在沙盒外**：沙盒里连不上窗口服务器，也看不到别的进程。
- **权限每次重编都丢**：临时签名（ad-hoc）时系统每次都当成新 App。先跑一次 `scripts/setup-signing.sh`：它生成一张自签名代码签名证书，放进单独的钥匙串 `~/Library/Keychains/maclings-signing.keychain-db`（不碰登录钥匙串，不改系统信任设置）。之后 `build.sh` 自动用它签名，签名要求固定为 `identifier "xyz.fi5h.maclings" and certificate leaf = H"..."`，重编不影响已经给的权限，可以用 `codesign -dr - build/Maclings.app` 确认。换电脑或删了这个钥匙串就要重新授权。也可以用 `MACLINGS_SIGN_IDENTITY` 指定别的证书。
- **后台运行时日志是空的**：输出到管道时 stdout 是整块缓冲的，打印后要 `fflush(stdout)`。
- **SwiftPM 的产物路径**：打包脚本用 `swift build --show-bin-path` 取路径，实际在 `.build/out/Products/Release`，不是 `.build/release`。
- **Swift 编译器报"表达式太复杂"**：长的 CGFloat 算式拆成几个带类型的 `let`。
- **修改 `reaction?.remaining` 时报独占访问冲突**：先复制到局部变量，改完再写回。
- **窗口被菜单栏挤下来**：`PetPanel.constrainFrameRect` 已经重写成不做限制，宠物才能贴着屏幕顶。
- **Codex 转头的 3D 版本试过又撤掉了**：整个脑袋按 3D 旋转、屏幕做透视投影。实际效果不如简单的屏幕滑动，见 git 历史。
- **CGContext 渐变不会自动延伸**：`drawLinearGradient` 不加 `.drawsBeforeStartLocation / .drawsAfterEndLocation` 时，超出起止点的区域不上色。
- **`react()` 会打断当前行为**：`dizzy` 等反应会 `brain.cancel`，在会话里用它会把会话提前结束（打架结束后直接没了生闷气）。会话里直接设 `pet.reaction`。
- **碰撞把自己跳的当成被扔的**：跳上同伴背的那一下速度很快，被当成"砸过来"把同伴撞飞。现在只有不是自己发起的飞行才算，同一个会话里的两只也不碰撞。
- **`brain.cancel` 会清掉睡觉和整段动作**：跨越"离开地面"的状态（被鼻涕泡带着飘、被背着）不能只靠行为维持。飘着用独立的 `support = .floating`，被背着用 `support = .mount`。
- **退出时只调 `save()` 会丢不到一分钟的合并日志**：退出要用 `saveAndClose()`。`pkill` 发的是 SIGTERM，`applicationWillTerminate` 不会被调用，所以单独用信号源处理。
- **`brain.force` 会让正在爬的宠物松手**：`Brain.start` 换动作前会先调旧动作的 `stop`，默认的 `resetActionState()` 里有 `if isClimbing { letGo() }`。所以要让宠物进入攀爬状态的新动作，必须在新动作自己的 `start` 里调 `startClimbing`，不能先扒墙再 `force`（`GrabbedWindowAction` 就是这样做的）。
- **开会检测要按进程判断麦克风**：不能看输入设备的"正在运行"属性。耳机这类输入输出是同一个设备的，我们自己放声音也会让它变成"在跑"，宠物一出声就以为你在开会。现在用 `kAudioHardwarePropertyProcessObjectList` 逐个进程看 `kAudioProcessPropertyIsRunningInput`，排除自己的 pid。摄像头用 CoreMediaIO 的 `kCMIODevicePropertyDeviceIsRunningSomewhere`，不打开摄像头，不需要权限。
- **专注模式 / 勿扰没做**：状态文件在 `~/Library/DoNotDisturb/` 下，受 TCC 保护，没有"完全磁盘访问权限"读不到；`INFocusStatusCenter` 需要开发者账号才能开的能力（entitlement）。为了这一个反应去要完全磁盘访问权限不值得，所以没做。开会检测（麦克风 / 摄像头）已经覆盖了"该安静"的主要场景。
- **切桌面通知来的时候窗口状态还没更新**：`activeSpaceDidChangeNotification` 回调里立刻读 `isOnActiveSpace` 有时是旧值，要延后约 0.15 秒再读。
- **不在家时留守的宠物要暂停**：`WorldModel` 只看得到当前桌面的窗口，留在家里那个桌面的宠物脚下的窗口在平台表里没了，会当成"窗口消失"掉下去。所以不在家时主循环只更新来串门的那只。
- **AX 光标坐标原点在主屏左上角**：和 `CGWindowListCopyWindowInfo` 一样 y 向下，要用主屏高度翻成 AppKit 坐标。
- **事件监听可能被系统停掉**：`CGEventTap` 回调太慢或用户输入时会收到 `tapDisabledByTimeout` / `tapDisabledByUserInput`，要重新 `tapEnable`。
- **输入监控 / 屏幕录制的系统框只弹一次**：`CGRequestListenEventAccess` / `CGRequestScreenCaptureAccess` 只在第一次申请时弹框。之前拒绝过、或者系统设置的列表里已经有这个 App 但开关是关的，再申请什么都不显示，菜单点了像没反应。现在返回 false 就直接打开系统设置对应的页面（见 8.6"权限申请"）。
- **打字时凑过来看，光靠打分很难被选中**：`watchTyping` 原来只是 0.5 分的普通候选，闲着时要和一堆候选一起按分数三次方抽签，正在做事时还要超过当前分 × 1.35 + 0.25 才换，打了半天字也常常一只都不来。现在开始打字时由 `InputWatcher.onTypingStart` 直接叫一只过来（`WatchTypingAction.invite`），候选只是补充。
- **Codex 攀岩：拉身子时不要再叠一层身体起伏**：身体位移本身已经是慢起慢停（`Pet+Climb` 里的 smoothstep），原来绘制器又加了一个 `lift = 4.5 × sin(π × q)`，叠起来往上爬时会冲过头再落回，往下爬时会先往上顶一下再下去。现在 `lift` = 0，只保留脑袋晚一点跟上。
- **Codex 攀岩：脚抬太高会空蹬**：腿短、长度有上限，脚的目标抬到胯附近或更高时腿够不着，只能朝目标方向转，就绕着胯甩一圈，看起来像在空中蹬。现在落脚点最高只到差不多胯的高度，腿长按到落脚点的距离算（23～46 参考像素），撑着的脚钉在墙上、只改角度（见 7.2）。
- **推下窗口：窗口贴着菜单栏时会落回原窗口**：一推的速度带一点往上（dy = 90），窗口顶离菜单栏很近时一弹就被天花板（菜单栏）挡回，还没飞出窗口边就往下落，又落回原来的窗口上，看起来像没推动。所以被推的记下 `noLandOn`，离开这个窗口的范围之前不落回它上面。
- **临时外观不要靠收尾路径清理**：生气原来只在"好好聊完 / 和好 / 跺完脚"时清零，洗澡泡沫只在洗完时清零。点喂食会直接结束正在进行的生闷气、顶掉洗澡，吵架收尾、睡着、被拎走也不走那几条路径，结果生气和泡沫一直挂着（睡着了还冒 💢）。现在由 `Pet.settleTransientProps` 统一处理：打架会话、吵起来的对话（`ChatSession.quarrel`）和 `pushedAngry` 期间保持生气，其余时间每秒 −0.18；不在洗澡时泡沫每秒 −1.2、湿身每秒 −0.35。新加这类临时外观也照这个做，不要指望每条打断路径都记得清。
- **推下窗口：等摔懵结束再生气**：掉得高时落地会摔懵（`react(.dizzy)`），反应会 `brain.cancel` 打断当前行为。如果一推就给被推的开始 `PushedAngryAction`，落地一摔懵就被冲掉了，不会生气。所以推完先不给它行为，每 0.2 秒看一次（最多 10 秒），等它站在地上、反应结束了再 `brain.force(PushedAngryAction)`；中途被拎走就算了。
- **文字的字形缓存会无限涨（0.5.0 查出来的内存泄漏）**：系统按"字体 + 画到屏幕上的实际大小"缓存字形位图，不释放。睡觉飘起来的 z 原来是字号每帧变大地画，每帧一份新缓存，两只睡一晚上能涨到几百 MB（实测 5 分钟涨 14 MB）。只换成"固定字号 + 缩放画布"没用（缓存看的是实际大小）。现在 z 画成缓存好的矢量路径（`EffectsRenderer.zPath`）；对话气泡弹出缩放那几帧不画字。以后画文字：要么固定大小不缩放，要么转成路径。
- **离屏小图贴回窗口要同一个颜色空间**：窗口默认按广色域 / 16 位浮点存内容，像素感、家的像素画这些 sRGB 小图每贴一次都要逐像素转颜色，主线程一半时间花在这上面。宠物窗口和家的窗口都设成 `colorSpace = .sRGB`、图层 `contentsFormat = .RGBA8Uint`。
- **爬着的窗口边被前面的窗口挡住，宠物凭空扒着空气爬（0.5.0）**：站在窗口顶上时会扣掉被前面窗口挡住的部分（`rebuildPlatforms`），爬侧边时原来只看"窗口还在不在、到没到顶 / 底"。宠物的窗口浮在所有窗口上面，后面那个窗口被盖住后它照样画在最上面接着爬。现在 `WorldModel.edgeCovered` 查侧边这一段前面有没有窗口：爬着时被挡住超过 0.3 秒就松手掉下来（只是被拖着扫过去的不算），挑窗口去爬时被挡住的侧边不选。
- **屏幕亮着、没锁时宠物整夜在跑（0.5.0 从运行日志查出来）**：原来只有锁屏、屏幕睡了才算你走开。屏幕整夜亮着时，两只困了只小睡几十秒（睡 35 秒精力就回满）就醒，接着在空桌面上玩一整夜，CPU 一直 20%～30%，心跳里"安静"几乎是 0%。现在 15 分钟没碰鼠标键盘也算走开，就地睡到你回来。屏幕睡了 / 锁着（`Pacing.unseen`）时宠物和家的装饰都不画，主循环每 3 帧才跑一次。
- **站在窗口上每帧问一次窗口位置很贵**：`CGWindowListCopyWindowInfo` 要跨进程等窗口服务器回话，醒着时主线程七成的时间耗在这里（算在 WindowServer 头上）。现在 `liveFrame` 平时 0.1 秒问一次；按着鼠标（可能在拖窗口）或窗口刚动过的半秒内每帧问，拖窗口时照样跟得紧。程序挪窗口、分屏快捷键这种第一下最多慢 0.1 秒。
- **原地不动时每秒画 30 次**：宠物窗口位置没变时隔一帧画一次（原版动画本身最多每秒十几帧）；窗口一挪就每帧画，因为像素感的格子按屏幕对齐，不重画身子会和窗口错开半格抖。
- **怎么查内存和 CPU**：`open -n --env MACLINGS_DATA_DIR=临时目录 --env MACLINGS_HEARTBEAT=60 --env MallocStackLogging=1 build/Maclings.app`（用 `open` 启动，权限才算 App 自己的；`build/Maclings.app` 必须是 `MACLINGS_CONFIG=debug` 打的，release 版不认这两个变量，会写正式数据），隔几分钟各跑一次 `heap <pid> -sortBySize` 按类型对比涨了什么，`malloc_history <pid> <地址>` 看分配栈；CPU 用 `sample <pid> 8` 看主线程。开着 MallocStackLogging 时 CPU 数不准。调试版和发布版 CPU 差不多（主要花在系统绘图和窗口合成上）。
- **并行开发时的撞名**：0.2.0 几个模块分头写再合并，其中两个模块各自定义了 `SeededRandom` 撞名，合并时把音效里的改成 `SynthRandom`。

---

## 12. 已知限制和后续方向

- **还没做的**：动用户东西的恶作剧（宠物之间的使坏，比如把同伴推下窗口，0.4.0 已经有了）、和更多桌面元素互动（桌面图标、小组件、Dock，计划在 0.5.0）。捉迷藏已在 0.3.0 做完。详见 `docs/ROADMAP.md`。
- **Clawd 的数据是原版素材**：归 Anthropic 所有，不在 MIT 许可范围内，见 `NOTICE.md`。
- **Codex 的原版 16 方向转头没有照搬**；0.2.0 新增的动作是照着原版风格设计的。
- **只在单屏上测过**：多屏的地面高度切换有代码，但没实测。
- **多桌面用了私有接口**：`SLSCopyManagedDisplaySpaces` 系统升级可能改，改了会退回标记窗口的旧办法（全屏靠窗口大小推断，见 8.6 多桌面）。只按主屏幕的空间认，副屏各自切桌面不管。舞台窗口在非当前空间上挪位置、改透明度是否一直留在原空间，靠用户实机切换验证。
- **专注模式没做**：原因见第 11 节。
- **拖拽到窗口侧边扒住、串门、打字时盯着看、推下窗口**这类手感和时机只能让用户上手试，快照和假装开关只能验证画面和流程。
- **没有自动化测试**：目前靠快照、日志和探针手动验证。
