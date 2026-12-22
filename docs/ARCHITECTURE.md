# 架构

Maclings 怎么运转：主循环、坐标系、每帧的顺序、行为系统，以及行为和外形之间的接口 `PetPose`。
怎么往里加东西见 [EXTENDING.md](EXTENDING.md) 和 [ADDING-A-PET.md](ADDING-A-PET.md)，各个系统的细节和参数见 [INTERNALS.md](INTERNALS.md)。

## 总体架构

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

启动时还会开几个真实世界的数据源，都是单例：`SystemMonitor`（CPU、内存、网络）、`SystemEvents`（锁屏、深浅色、电源、音量、开会、深夜）、`Weather`、`InputWatcher`（键盘节奏）、`DockWatcher`、`Spaces`（多桌面）。细节见 [INTERNALS.md](INTERNALS.md#电脑状态)。

- 持续的状态（CPU 热、电量低、下雨、在打字……）由行为层在打分时直接读。
- 一次性的事件（你回来了、切深色、截图……）由 `SystemEvents.onEvent` 交给 `SystemEventReactions.handle` 分给每只宠物。
- 开会时 `BrainContext.quiet` 也为真（按安静模式挑行为）。
- 多桌面开着时，主循环只更新住在当前桌面的宠物，住在别的桌面上的暂停（`Spaces.isActive`）。
- 宠物按叠放的高低更新：先更新下面的，再更新骑在上面的（`mountDepth`），上面那只才不会慢一帧。

### 核心原则：行为和外形完全分开

- 行为层（`Pet`、`Brain`、各个行为）只算出一个 `PetPose`，不关心长什么样。
- 外形层（各个 `PetRenderer`）只读 `PetPose` 来画，不改任何状态。
- 行为层只通过 `SpeciesRegistry` 和 `PetSpecies` 认识物种，不判断具体是哪一个；物种差异写成数据（性格数值、权重、会的动作、挂载点）。
- 所以新物种只需要实现 `PetRenderer`，写好一份 `PetSpecies`，行为、物理、道具、特效就都能用。

## 坐标系

最容易出错的地方。

| 场合 | 原点 | y 方向 | 单位 |
|---|---|---|---|
| Cocoa / `Pet.pos` / `WorldModel` 里的平台 | 主屏左下角 | 向上 | 点 |
| `CGWindowListCopyWindowInfo` 返回的窗口 | 主屏左上角 | **向下** | 点 |
| 绘制器 `draw(in:pose:metrics:)`、挂载点 | **脚底中心** | 向上 | 点 |
| Clawd 精灵数据、部件 | 精灵左上角 | **向下** | 精灵像素 |
| Codex 参考画布（`P(x, y)`） | 192×208 格子左上角，脚底在 (96, 199) | **向下** | 参考像素 |

- `WorldModel.toCocoa` 负责 CG → Cocoa 的换算。
- `Pet.pos` 是**脚底中心**的位置。宠物窗口（画布 `max(300, 身宽×4)` × `身高+210`）里脚底固定在 `anchor = (宽/2, 60)`，下面那 60 点留给垂下来的腿，`syncWindow` 用它算窗口位置。
- 探针打印的 `feetY` 是 CG 坐标（y 向下），数值越大越靠屏幕底部。

## 每帧发生了什么

一只宠物的一帧是 `Pet.update`（`Pet/Pet.swift`），按这个顺序：

1. **`updateNeeds`**
   - 精力：睡觉时每 35 秒回满；醒着时活动状态约 220 秒耗尽、静止约 400 秒耗尽，再乘以 `sleepiness`。
   - 无聊：每 50 秒涨满，当前行为的 `boredomRelief` 会抵消。
2. **`updateReaction`**：反应（`Reaction`）倒计时。被摸时定时冒爱心。
3. **身上的东西**：`applyWeather`（按天气换装）、`animateWear`（戴上 / 收起的过程）、`settleTransientProps`（没人维持的生气、泡沫、斗篷慢慢消掉）、`recoverStamina`（在地上恢复体力）。
4. **`senseCursor`**（`Pet+Cursor.swift`）
   - 鼠标在身上慢慢移动（15~900 点/秒）累计 0.45 秒，算摸头。
   - 睡着时在 160 点内猛晃（>2000 点/秒）会吵醒它，带起床气。
   - 醒着时鼠标在 70 点内飞速冲过（>2600 点/秒）会吓它一跳。
   - 主人晃鼠标找光标、附近突然弹出新窗口，也在这里触发反应。
5. **`stepPhysics`**（`Pet+Physics.swift`）：按 `support`（脚下踩着什么）分情况。
   - `.air`：重力、撞墙反弹、撞菜单栏、单向平台落地检测（只在下落时检查）。
   - `.floor`：贴地走路。走到另一块更低的屏幕时会掉下去。
   - `.window(id)`：跟着窗口移动。窗口消失就掉下去；被猛地往下拉会腾空；被猛甩会被甩飞。
   - `.dragged`：跟着鼠标走，同时记录拖动速度，松手时用来甩出去。
   - `.mount`：站在 / 坐在另一只宠物身上（`mount` 指向它，`mountSitting` 区分站头顶和被背着），每帧放到对方的挂载点上。对方被拎走、飘走、消失时掉下来。
   - `.floating`：被鼻涕泡带着往上飘，到屏幕顶后左右晃，泡泡破了就掉下来，落地懵一下。
   - `.wall(side)`、`.ceiling`：贴在墙上、倒挂在菜单栏下沿（`Pet+Climb.swift`）。
   - 往下掉时会先检查同伴头顶（单向平台），所以把一只拖到另一只头上松手就会站上去。
6. **`brain.update`**：执行当前行为，或者挑一个新行为（见 [行为系统](#行为系统)）。之后自检一次：还在小组件之家或绳梯上、但当前行为已经不是回家，就让它出来（`leaveHome`）。
7. **`updateBubble`**（鼻涕泡）、**`updateMemory`**（长期记忆结算）、**`updateParticles`**（粒子特效）、**`updatePant`**（喘气的白雾）。
8. **`updatePose`**（`Pet+Pose.swift`）：用弹簧和插值算出这一帧的 `PetPose`（见 [PetPose](#petpose行为与外形之间的唯一接口)）。
9. **`syncWindow`**：移动窗口，决定这一帧要不要重画。只有鼠标在身上时才接收点击，其余区域点击穿透到下面的窗口。

## 行为系统

一套效用 AI。**不是大模型**，就是普通的打分函数，不需要网络和 API Key。

### 选择流程（`Brain.update`）

1. 当前行为的 `update` 返回 `false` 就结束它，随机冷却 0.3~1 秒。
2. 每 0.8 秒、并且 `pet.canThink` 时（站在地上，没有在做阻断性的反应）思考一次：
   1. `Behaviors.propose` 列出所有候选和基础分。
   2. 每个分数乘以性格权重 `personality.weight(key)`，再乘 0.85~1.15 的随机扰动。
   3. **空闲时**：分数取三次方后加权随机。高分大概率被选中，低分偶尔也有机会。
   4. **正在做事时**：只有最高分 > 当前分 × 1.35 + 0.25 才切换，避免来回抖动。
3. 外界打断（被拎起、吓到、摔晕、被吵醒）调用 `brain.cancel`，当前行为的 `stop` 会被调用。
4. 手上没有行为时，先做排着队的反应（`Pet.takePendingReaction`，见 [INTERNALS.md](INTERNALS.md#反应排队)），没有才打分。

### 现有行为

基础分里的"无聊""困""饿"都是 0～1；"爱玩""好奇"等是性格数值。

| key | 基础分 | 说明 |
|---|---|---|
| `idle` | 0.3 | 发呆 / 伸懒腰 / 左右看 / 原地小蹦，随机一种 |
| `wander` | 0.15 + 无聊×0.6 | 在当前平台上走一段 |
| `gesture` | (0.18 + 无聊×0.45) × 爱玩（`Behaviors.gestureScore`） | 做一段整段动作，具体哪个由 `pickGesture` 按稀有度档位和性格挑（见 [稀有度分档](EXTENDING.md#稀有度分档)）。Codex 的性格权重 `"gesture"` 是 0.65，把爱玩带来的偏高压回和 Clawd 差不多 |
| `sleep` | 困²×2.2 (+0.6 安静模式) | 困度 > 0.45 才出现；打哈欠 → 睡 → 睡饱伸懒腰 |
| `watchCursor` | 0.35 + 0.3×好奇 | 鼠标在 320 点内并且在动 |
| `chaseCursor` | (0.2 + 无聊×0.6) × 爱玩 | 鼠标在 500 点内、高度差 150 内；追上了就扑 |
| `jumpUp` | (0.15 + 无聊×0.45) × 冒险 | 找一个 25~300 点高、够宽的窗口顶跳上去 |
| `hopDown` | (0.08 + 待久了×0.35) × 冒险 | 走到窗口边，探头看一下再跳下去 |
| `hopDown`（站在同伴头上时） | 0.15 + 待久了×0.5 | 从同伴头上跳下去 |
| `greet` | 0.7 × 社交 | 另一只在 500 点内、同一高度；每对 40 秒最多一次 |
| `chat` | (0.08 + 无聊×0.3) × 社交 × (1 + 好感/2) | 两只都闲着、在同一高度 450 点内；开一个对话会话。打架冷却期（15 分钟）内不对这只同伴出现（`invite`、`hideSeek`、`provoke` 同样） |
| `invite` | (0.06 + 无聊×0.35) × 爱玩 × max(0.2, 1 + 好感) | 邀请一起玩（背人 / 叠罗汉 / 模仿），答应了就开对应会话 |
| `provoke` | 积怨 × 脾气 × 0.8 | 积怨 > 0.35、且上次打架过去 40 分钟以上时，去挑衅对方 |
| `sleepTogether` | 困 × 1.6 × (0.5 + 好感) | 同伴在附近睡着、自己也困、好感 > 0 |
| `complain` | 0.12～0.25 | 饿、渴、脏的时候冲主人（鼠标）抱怨 |
| `stealFood` | (0.25 + 饿) × 爱玩 × 0.8 | 同伴手里有吃的 |
| `chaseCursor` 加成 | ×1.8 | 另一只也在追鼠标时（抢鼠标） |
| `hideSeek` | (0.05 + 无聊×0.3) × 爱玩 | 捉迷藏：附近有能躲的窗口、两只都在地上 |
| `avoidCursor` / `nuzzleCursor` | 0.5 + 不信任 / 0.2 + 信任×0.4 | 对主人的信任低于 −0.15 时躲开冲过来的鼠标；高于 0.4 时凑到停着的鼠标旁边撒娇 |
| `climb` | (0.04 + 无聊×0.3) × 冒险 | 离屏幕左右边 600 点内、体力 > 0.8：爬墙，可能接着倒挂 |
| `windowClimb` | (0.06 + 无聊×0.35) × 冒险 | 爬窗口侧边，翻到窗口顶上 |
| `sitEdge` | 窗口顶 0.1 + 0.08×好奇，地上 0.05 | 坐在窗口顶边（或 Dock 上）晃腿 |
| `peekOver` | (0.08 + 无聊×0.15) × 好奇 | 趴在窗口顶边往下看 |
| `hideCorner` | 2.5 | 有全屏应用：躲到角落 |
| `hot` | 0.35 + 0.5 × 热度 | CPU 近 20 秒平均 > 80%，热度 = (CPU − 0.8) / 0.2；扇扇子冒汗 |
| `cramped` | 0.3（很紧 0.7） | 内存压力警告 / 严重；跑到同伴身边挤着发抖 |
| `offline` | 0.5 | 断网；举着天线找信号 |
| `lowBattery` | 0.5 | 没插电且电量 ≤ 20%；蹲着没精神、打哈欠 |
| `nagSleep` | 0.6 | 深夜（0:00～4:59）你 20 秒内动过电脑、没在开会；走到鼠标下面催你睡觉，冷却 15～30 分钟 |
| `snowman` | 0.45 | 下雪；在旁边堆雪人 |
| `watchTyping` | 0.5 | 你在打字（需要输入监控权限）；凑到光标旁边坐着盯着看，跟着掏小电脑敲。主要靠开始打字时直接叫一只过来（见 [键盘感知](INTERNALS.md#键盘感知)），这条候选只是补充 |
| `edgeTeeter` | (0.5 + 0.4×好奇) | 站在窗口顶、走到了边上；脚下一滑站不稳，85% 稳住 |
| `pushOff` | 0.3 × 使坏度 | 和同伴站在同一个窗口顶、对方靠着窗口边、不在打架冷却期、活泼等级 ≥ 1；使坏度 = 爱玩 × (0.6 + 积怨×1.5 − 好感×0.4)，> 0.2 才出现；绕到身后推它下去（见 [使坏](INTERNALS.md#使坏把同伴推下窗口)） |
| `creation` | 0.04 × (0.5 + 好感) | 彩蛋《创造亚当》。不是安静模式、两只都出现 10 分钟以上、能配对（320 点内、都醒着闲着）、站在同一块平台上、好感 ≥ 0.35 且积怨 < 0.25、不在打架冷却期、站位放得下（见 [创造亚当](INTERNALS.md#创造亚当彩蛋)）、全局冷却好了（4～8 小时，存在 `UserDefaults` 的 `creation.nextAt`，重启也记得） |
| `doodle` | (0.05 + 无聊×0.3) × 爱玩 | 活泼等级 ≥ 1。在屏幕边上涂鸦，看一会儿自己擦掉 |
| `nudgeWindow` | (0.04 + 无聊×0.25) × 爱玩 | 活泼等级 ≥ 2 + 辅助功能权限。把窗口推 2 点再推回去 |
| `kickIcon` | (0.1 + 无聊×0.3) × 爱玩 | 活泼等级 3 + Finder 自动化权限。踢桌面图标，几秒后推回去 |
| `goHome` | 困²×2.5；不困时 0.04 + 今天还没添装饰 0.3 + 无聊×0.08 | 回小组件之家睡觉 / 待一会儿 |

- 主表在 `Behaviors.propose`（`Brain/Behaviors.swift`）；按主题分的候选（`systemCandidates`、`systemEventCandidates`、`weatherCandidates`、`inputCandidates`、`pushOffCandidates`、`doodleCandidates`、`nudgeWindowCandidates`、`kickIconCandidates`、`goHomeCandidates`、`edgeCandidates`、`creationCandidates`）写在各自的文件里，由 `propose` 汇总。除了 `creation` 用全局冷却，这些候选大多每个 key 各自有冷却（`pet.systemCooldown` / `systemReady`）。
- 权重键就是表里的 key。
- 刚说过话的一段时间里（`pet.talkReadyAt`），主动开口的候选（`chat`、`invite`、`provoke`、`complain`）不参加。

不在打分里、由事件直接触发的：

- `cursorShake`：主人晃鼠标。
- `care`：菜单里喂食 / 喂水 / 洗澡。
- 系统事件的反应（`SystemEventReactions`），Dock 图标弹跳时跟着蹦的 `dockBounce`。
- `visitSpace`（切桌面时串门）和 `stepBackIn`（探头时你切走了，退回来），都由 `Spaces` 调。
- `grabbedWindow`：松手时离窗口侧边近，自己扒住（`grabWindowSideIfNear`）。
- `teeter`：脚下的窗口突然缩小，站不稳。
- `watchTyping`：开始打字时凑过来（`InputWatcher.onTypingStart` → `WatchTypingAction.invite`）。
- `snicker`、`pushedAngry`：推完窃笑、被推下去生气（`PushOffSession` 推出去之后直接接上）。
- `coolOff`：吵完、打完各走各的。

### 反应

`ReactionKind`（`Pet/Pet.swift`）是对外界刺激的即时反应，优先级高于行为：`dizzy` / `surprised` / `petted` / `grumpy` 会取消当前行为，`happy` 不会。
反应期间表情由反应决定（见 `updatePose` 里的表情优先级）。

**注意**：在双宠会话里要表现头晕之类的反应时，直接设 `pet.reaction`，不要调 `react()`，否则会把会话打断。

### 双宠会话

两只一起做的事都是一个会话对象，`PairSession`（`Brain/PairSession.swift`）的子类。每个会话一个文件（`ChatSession.swift`、`FightSession.swift`、`SulkSession.swift`、`PiggybackSession.swift`、`StackSession.swift`、`ImitateSession.swift`、`PushOff.swift`、`Creation.swift`；捉迷藏 `HideSeekSession` 在 `Play.swift`）；`Social.swift` 放通用部分：执行会话的 `SessionAction`、能不能配对、关系、打架冷却。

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
| `PushOffSession` 使坏 | 被推的朝窗口外发呆 → 使坏的（会 `tiptoe` 的先踮脚张望）放慢脚步绕到它里侧 → 出拳 0.22 秒后一推，被推的飞出窗口边 → 会话结束，使坏的换成 `SnickerAction` 窃笑，被推的落地后换成 `PushedAngryAction` 冲上面生气。细节见 [使坏](INTERNALS.md#使坏把同伴推下窗口) |
| `CreationSession`《创造亚当》 | 上帝走到站位再远 26 点的地方 → 互相看一眼 → 亚当半躺伸手、上帝飞起来鼓开红斗篷伸手 → 上帝按两个手尖的实际距离慢慢飘过来，停在指尖相隔 6 点处 → 停住 1.5 秒 → 指尖放电 0.9 秒（滋啦声）→ 两只被电得往上一蹿 → 落地头晕 → 一起笑、冒爱心。细节见 [创造亚当](INTERNALS.md#创造亚当彩蛋) |

所有宠物说过的话在 `ChatLog.shared`，菜单里的"翻译器"读它。

## PetPose：行为与外形之间的唯一接口

定义在 `Pose/PetPose.swift`，`Pet.updatePose` 每帧生成，绘制器只读。站姿 `Stance` 的原点约定写在它每个 case 的注释里。

| 字段 | 谁决定 | 含义 |
|---|---|---|
| `facing` | 走路方向 / 视线目标（有 60 点死区）/ 空中速度 | 1 向右，-1 向左，中间值是转身过程 |
| `turn` | 走路或横向飞行时 | 0 正面，1 四分之三侧面 |
| `scaleX/Y`、`tilt`、`lift` | 弹簧 | 挤压、倾斜、走路颠簸、呼吸 |
| `walkPhase`、`walkAmount` | 走路速度 | 程序化腿部动画用 |
| `gaitPhase` | 走过的距离 | 步子进度（圈数）。按距离迈步的物种用，见 `PetMetrics.gaitStep` |
| `look`、`watching` | `gazePoint` | 视线方向（长度 0~1）；是否正盯着某个东西 |
| `eyeOpen` | 随机眨眼 | 1 睁开，0 闭上 |
| `expression` | 反应 > 睡觉 > 被拎 > 行为指定 > 太困 | 7 种表情 |
| `armRaise`、`armWiggle` | 行为 + 被拎 / 吓到 | 举手、乱挥 |
| `dangle`、`dragged` | 在空中 / 被拎着 | 腿悬空晃荡 |
| `dizzy` | 头晕反应 | 头顶星星强度 |
| `gesture`、`gestureTime`、`gestureDuration` | `playGesture` | 正在做的整段动作和进度 |
| `velocity`、`moveSpeed`、`moveTime`、`sinceLanded`、`crouch` | 物理和行为的原始状态 | 给逐帧动画选帧用 |
| `stance` | 物理状态 > 行为指定（`stanceOverride`）；被行为定住（`pet.perch`）时虽然是 `.air` 也取行为指定的 | stand / walk / air / dragged / carried / carrying / sit / floating，climb / mantle / hang / sitEdge / peekOver / teeter（屏幕地形），peekSide（门边探头） |
| `stanceProgress` | 翻上窗口顶的进度 > 行为指定（`stanceProgressOverride`） | 过渡站姿的进度 0…1（mantle、peekSide） |
| `props` | 各系统写进 `pet.props`；生气、泡沫、湿身由设置它的行为每帧维持，没人维持就在 `Pet.settleTransientProps` 里慢慢消掉 | 鼻涕泡、脏、伤、手里的东西（食物、水、扇子、天线）、泡沫、湿、生气、睡帽、打架烟尘和伸出来的手脚、天气换装（伞、墨镜、围巾、雪花、雪人）；戴上 / 收起和掏出来的进度（`nightcapOn`、`sunglassesOn`、`scarfOn`、`umbrellaOn`、`heldIn`，见 [道具层](INTERNALS.md#道具层)）；《创造亚当》的红斗篷 `cloak` / `cloakOn` 和指尖电光 `zap` / `zapTo` |
| `speech` | 对话会话、抱怨 | 头上的气泡（文字、显示到第几个字、情绪） |
| `climbPhase`、`climbStep`、`climbHandY`、`climbHolds` 等 | `ClimbMove` | 攀爬一下一下的节奏、两只手抓的高度、岩点 |
| `occluders` | 捉迷藏、进出小组件之家 | 这些矩形（本地坐标）里的部分不画 |
| `pixelCell`、`pixelShiftX` | 绘制时由 `PixelArt` 填 | 像素感的格子大小、身体为对齐格子挪了多少 |
| `hidden`、`castsShadow` | 打架、站在同伴身上 | 身体隐藏（道具照画）、要不要画影子 |

绘制器反过来给行为层的只有挂载点 `PetAnchors`（`Pose/PetAnchors.swift`）：头顶、脸、嘴、两只手、背、身体框，可选的坡面 `seat` 和脖子 `neck`。道具、对话气泡、被背的同伴、鼻涕泡都按它放。

现有两只的画法不一样，正好说明这个接口能容纳什么：

- **Clawd**：原版 25 套动画逐帧播放，保持逐像素一致；原版没有的新姿势用同一个网格上的方块部件拼。
- **Codex**：矢量画，每帧原画对应一组 `Rig` 骨架参数，同时用 `tilt` 和 `scaleX/Y` 叠加弹簧效果。

一只宠物的绘制顺序（`PetView.drawPet`，快照也用它）：影子 → 身后道具 → 身体 → 身前道具 → 特效 → 对话气泡。
