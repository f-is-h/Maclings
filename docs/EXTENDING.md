# 扩展指南

加行为、加整段动作、加反应、加感知、加道具各要改哪里。加一个新物种单独写在 [ADDING-A-PET.md](ADDING-A-PET.md)。
先读 [ARCHITECTURE.md](ARCHITECTURE.md) 里的行为系统和 `PetPose`。改完按 [DEBUGGING.md](DEBUGGING.md#改完代码的标准检查) 验证。

通用约定：

- 不要在绘制器里改状态，也不要在行为里写死某个物种的画法、判断物种 id。物种差异写成数据。
- 用户能看到的文字一律写成 `L("中文", "English", "日本語")`（`Core/L10n.swift`），三种都要写。运行日志和调试文案只写中文。
- 直接给宠物下命令的入口只放在调试菜单里，用 `#if DEBUG` 包住。开发用的环境变量一律通过 `DevEnv` 读，读取处也包在 `#if DEBUG` 里（见 [DEBUGGING.md](DEBUGGING.md#只在-debug-编译里有)）。

## 加一个新行为

1. 在 `Brain/` 里写一个类实现 `PetAction`（基本行为在 `Behaviors.swift`，成主题的放自己的文件，比如 `Doodle.swift`）：
   - `key`：唯一字符串，也是性格权重的 key。
   - `start`：开始时做的事（开始走路、设置视线等）。
   - `update`：每帧调用，返回 `false` 表示做完了。
   - `boredomRelief`：做这件事时每秒消除多少无聊，可选。
   - `stop`：默认调用 `pet.resetActionState()` 清理状态。行为留下了别的状态，就要自己清理。
2. 在 `Behaviors.propose` 里加一条 `Candidate`，写好出现条件和基础分。
   - 分数大致在 0~1 之间，参考[现有行为](ARCHITECTURE.md#现有行为)的表。
   - 和鼠标相关的行为，安静模式（`ctx.quiet`）下记得不要出现。
3. 想让某个物种更爱或更不爱做，在 `Species/<名字>/<名字>Species.swift` 的 `personality.weights` 里加 `"key": 倍数`。

**行为能用的 Pet API**

- 移动：`walk(to:speed:)`、`stopWalking()`、`hop(vy:vx:)`、`jump(to:)`
- 动作：`playGesture(_:)`、`stopGesture()`
  - **整段动作和走路不能同时做**：`playGesture` 会让它停步；两个绘制器只要 `pose.gesture` 有值就画动作的帧、不画走路。所以"先挥手再走"要先 `playGesture`，等 `gestureDone` 再 `walk`；**不要**先 `walk` 再紧接着 `playGesture`（走路会被取消）。
  - 放完的动作（`gestureDone`）不会自己清掉，但一走路就清：`walk(to:)` 里清一次，每帧走着时再检查一次（边做边走、做完还在走的情况）。不清的话会定在最后一帧整只滑过去。
- 姿态：`lookOverride`、`expressionOverride`、`armRaiseTarget`、`armWiggle`、`crouchTarget`、`isSleeping`
- 反应和特效：`react(_:_:)`、`spawnHearts(_:)`、`notice(_:)`
- 只读状态：`pos`、`support`、`isGrounded`、`walkArrived`、`gestureDone`、`needs`、`timeOnSupport`、`walkableRange(_:)`

写新行为前值得先看一眼 [PITFALLS.md](PITFALLS.md#行为和动作) 里"行为和动作"那一节。

## 加一个整段动作

整段动作是有名字的一段动画（挥手、草裙舞……）。行为层只说"做哪个"，每个物种自己决定怎么画、会不会做。

整段动作 `Gesture` 有两类：
- `.intent(Intent)`：通用意图，行为层按含义调用（挥手、出拳、吃东西、生闷气……）。在 `Pose/Gesture.swift` 的 `enum Intent` 里加 case；闲着时能随便做的，在 `idleFlourish` 里返回 true。
- `.special("名字")`：某个物种独有的特写（草裙舞、敲电脑……），不需要改 `Pose/`。

1. 决定是意图还是特写。
2. 在会做这个动作的物种的绘制器里：
   - 在 `gestures` 里返回它的时长范围。一次性动作上下限相同；循环动作给一个随机范围；`gestures` 里没有的动作行为层不会让它做。
   - 在 `draw` 里根据 `pose.gesture` 和 `pose.gestureTime` 画出来。
3. **定档**：给它写一条 `GestureInfo`（三语名字、稀有度档位 `tier`、`calm`、`noisy`、`drowsyBoost`，见 `Pose/GestureInfo.swift`）。意图写在 `Intent.info` 的 switch 里（漏了编译不过）；只有一个物种会的特写写在 `Species/<物种>/<物种>Species.swift` 的 `specials` 里；好几个物种都会的写在 `Brain/GestureCatalog.swift` 的 `shared` 里。特写漏写、写重、和意图重名，或者性格权重里的名字写错，`MACLINGS_REGISTRY_TEST=1` 会报（`scripts/verify.sh` 会跑）。动作名会存进用户档案，定了就不能改，新名字要加进 `scripts/fixtures/frozen-identifiers.txt`。只在特定场景用的意图不定档。`tier` 不写就是没定档：按"普通"算，运行日志也不记它。`pickGesture` 会自动把它算进候选。档内再用性格权重 `"gesture.<名字>": 倍数` 调物种差异。
4. 想在特定场景触发（比如打招呼挥手），在对应行为里调用 `pet.playGesture(.intent(.xxx))`。返回 `false` 表示这个物种不会，要准备退路。

### 在现有物种上画

- **Clawd**：原版有对应动画的，在 `ClawdRenderer.specs` 里加一行 `Spec`，填精灵名、起始帧、结束帧或循环区间、帧率（用 `MACLINGS_CLIPS` 生成动画总览图来查帧号）。原版没有的用方块部件拼：意图加到 `ClawdParts.intents`（`ClawdPoses.swift`），用腿做文章的特写加到 `ClawdParts.legSpecials`（`ClawdLegs.swift`）。
- **Codex**：在 `CodexRenderer+Frames.swift` 里加一个 `Row`（每帧时长 + 每帧的 `Rig` 骨架参数），在 `gestures` 里写时长，在 `row(for:)` 里接上。不是帧表、要按进度插值的，写成单独的 `xxxRig` 函数，在 `CodexRenderer+Pick.swift` 里接。

### 稀有度分档

档位定义在 `Brain/GestureRarity.swift`。闲置整段动作分 6 档，每个动作的档位写在它的 `GestureInfo.tier` 里，用 `GestureCatalog.info` 查（性格权重决定档内偏好）。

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
  - 时间按**墙上时间**算，存在档案 `PetStats.gestureNextAt` / `gestureLastAt`，App 重启、电脑关机都接着算。
  - 第一次遇到（新宠物、旧档案里没有这个字段）不算"马上可做"：在 0 到一个平均间隔之间随机放一个时间，免得升级后第一次启动两只同时弹吉他。
  - 同一只两次冷却档动作至少隔 20 分钟（`GestureRarity.cooldownGap`），电脑关了一夜、几个同时到期时不会扎堆。
  - 没有长期记忆（快照、统计模拟）时时间表只在内存里。
- **吵的动作**（`GestureInfo.noisy`，目前只有 guitar）：同一时间只允许一只做（`pickGesture` 看到同伴在弹就不挑，`GestureAction.start` 再检查一次）。吉他只在第一段开头响一次扫弦。
- **模仿游戏**（`ImitateSession`）不拿冷却档的动作来模仿，"乱学一个"也不挑；其余按档位基础权重挑。
- 《创造亚当》的 `reclineReach` / `flyReach` 不是闲置动作（不是 `idleFlourish`），不定档，频率由 `creation` 候选自己的 4～8 小时全局冷却管。
- 运行日志：冷却档的每次一行（`🎭 codex guitar（传说）`），常见～偶尔太多（两只每小时上百次），每 10 分钟心跳后合成一行按物种、动作计数，免得把退出原因冲出 1 MB 的轮转。

**给新动作定档的原则**

1. **有声音、特别吵的特写优先往稀有端放**（吉他有扫弦声，所以比没声音的霹雳舞更稀有，放传说档），并标上 `noisy: true`。
2. 动静大、占屏幕、看多了会腻的大特写（满地彩带、草裙舞、火花）放少见；霹雳舞这类长时间的大动作放稀有。
3. 安静、短、像"发呆的一种"的放常见；一般的手势放普通；动静稍大的放偶尔。
4. 定完跑统计入口确认：`MACLINGS_GESTURE_STATS=1 MACLINGS_DATA_DIR=<临时目录> .build/debug/Maclings`，看每个物种的"每 24 小时"和"某天一次都没有"是否符合上表。

### 好几个物种都会、要对拍子的特写

例子是弹电吉他 `.special("guitar")`：节拍写在共用的 `Rendering/GuitarRiff.swift`（一格 1/12 秒、一拍 5 格、三段各 4 拍，一圈 5 秒：groove 睁眼头顶冒音符 → solo 闭眼一拍扫两下、弦上迸火花 → rock 琴头扬起 ^ ^）。两个绘制器、道具层的火花音符、扫弦声都按 `gestureTime` 查这张表，不判断物种。

- 挂载点约定：`hand` 按琴颈，`otherHand` 扫弦（火花从这里迸出），音符从 `headTop` 飘。
- 名字和档位登记在 `GestureCatalog.shared`：传说档、`noisy`（同一时间只允许一只弹），没标 `calm`（安静模式不弹）。
- 性格权重 Clawd `gesture.guitar` 0.45、Codex 0.6，用来除期望间隔。

### 两只配合、要对齐位置的意图

例子是《创造亚当》的 `reclineReach` / `flyReach`（见 [创造亚当](INTERNALS.md#创造亚当彩蛋)）。两只站在同一块平台上，行为层只能左右挪，所以手尖的**高度**是写在 `Intent` 里的跨物种约定（`Intent.reclineTipHeight`、`Intent.flyTipHeight`，都是 49.5 点），**水平距离**由行为层按挂载点 `hand` 算。

- 手尖 `hand` 给看得见的最外沿（不是手的圆心），高度照约定。
- 这是"摆好就一直保持"的意图：开头一段摆姿势，之后循环保持动作，`gestureTime` 超过时长也照样画保持的样子，由行为层 `stopGesture()` 收。
- 不要标成 `idleFlourish`，模仿乱学时也排除掉（`CreationSession.gestures`）。
- 做完先跑 `MACLINGS_SNAPSHOT_SET=creation`，看四种搭配的指尖放大图。

## 加一种反应

1. `ReactionKind`（`Pet/Pet.swift`）里加一个 case。
2. `Pet.react`（`Pet+Reaction.swift`）里决定它会不会打断行为、触发时要做什么（冒汗、蹦一下等）。
3. `Pet.updatePose`（`Pet+Pose.swift`）的表情优先级里决定它对应什么表情。
4. 在合适的地方调用 `pet.react(.xxx, 持续秒数)`。

## 感知一样新的真实世界的东西

先分清是**持续的状态**还是**一次性的事件**：

- **持续的状态**（CPU 热、电量低、下雨、在打字）：
  1. 在 `World/` 里对应的单例上加一个只读属性（`SystemMonitor.status`、`SystemEvents.lowBattery`、`Weather.raining`……），再加一个 `fakeXxx` 覆盖值和对应的 `MACLINGS_FAKE_*` 环境变量。
  2. 在 `Brain/` 对应的 `xxxCandidates` 里加一条候选，用 `pet.systemReady("key")` 判断冷却，在行为的 `start` 里 `pet.systemCooldown("key", 秒数范围)`。
  3. 只是换装（伞、墨镜、围巾）的不要做成行为，在 `Pet.applyWeather` 这类每帧函数里写 `props` 的开关，道具层按挂载点画。开关一变不要直接画出来，戴上 / 收起的过程按[下一节](#加一样戴的或拿的东西)走。
- **一次性的事件**（你回来了、切深色、截图）：
  1. 在 `SystemEvents.Event` 里加一个 case，检测到时调 `fire(.xxx)`。外部模块（比如 `InputWatcher.onScreenshot`）也走 `SystemEvents.shared.fire`。
  2. 在 `SystemEventReactions.react` 里决定怎么反应。大多数用 `GestureSequenceAction`：每一步给几个备选动作，取这个物种会的第一个，都不会就跳过。正在和同伴做事、被拎着、在空中的不打断。
  3. 在 `scheduleFakeEvents` 的名字表和调试菜单的"假装：……"里各加一项。
- 都要在调试菜单（`showOffMenu`，`Debug/AppDelegate+DebugMenu.swift`）里加假装开关，并在 `MACLINGS_LOG=1` 时打印状态变化。需要权限的（输入监控、辅助功能），没给权限时要安静地什么都不做，给了之后能自己装上（`InputWatcher` 每 10 秒重试一次）。

## 加一样戴的或拿的东西

**约定**：戴的东西、拿的东西都要有过程，不要一下子出现、一下子消失。戴的先从手里掏出来，再挪到戴的位置；摘下来倒着走一遍。拿的从手里由小变大地冒出来。现成的睡帽、墨镜、围巾、伞、手持道具都是这么做的（见 [道具层](INTERNALS.md#戴上和收起的过程)）。

1. **戴的东西**（帽子、眼镜、围巾、伞这类有开关的）：
   1. 在 `PropState`（`Pose/PropState.swift`）里加开关 `xxx` 和进度 `xxxOn: CGFloat?`（0 没戴 … 1 戴好，nil 表示没人管）。
   2. 在 `Pet.animateWear` 里加一行 `step(&props.xxxOn, props.xxx)`，进度就会按开关自己推（戴上约 1 秒、收起约 0.9 秒）。站着、手上没别的动作时，`animateWear` 还会让会 `.putOn` / `.takeOff` 的物种伸手去拿。
   3. 道具层（`Rendering/Props/`）用 `props.level(props.xxx, props.xxxOn)` 取进度，画的时候包在 `s.putOn(进度, at: 戴的位置) { … }` 里；举在手里撑开的（伞）用 `s.pop`，开合跟着进度。
   4. `drawFront` / `drawBehind` 开头"有没有东西要画"的判断也要看 `level` 而不是开关，否则开关一关，收起的过程就被截掉了。
2. **拿在手里的东西**：加到 `HeldItem` 里，再在 `Rendering/Props/Props+Held.swift` 里画出来就行。`props.held` 一换，`animateWear` 自动把 `heldIn` 归零，`drawFront` 已经用 `s.pop` 包好；放下时记进 `heldAway`，0.35 秒缩回手里再消失。
3. 快照里进度是 nil，直接按开关画。想看中间过程，在 v3 快照里加一格把 `xxxOn` 设成 0.2、0.6 之类（参考"掏睡帽 0.2""戴睡帽 0.6"）。
