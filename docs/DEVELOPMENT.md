# DeskPets 开发文档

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
     ┌──────────┬─────────────┬───┴────────┬──────────────┬──────────────┐
  updateNeeds updateReaction senseCursor  stepPhysics   brain.update   updatePose
  精力/无聊    反应倒计时      摸头/吓到    重力/落地/骑窗  选行为/执行    → PetPose
                                                                         │
                                                         PetView.draw ◄──┘
                                                 影子 → renderer.draw → 特效
```

核心原则：**行为和外形完全分开**。
- 行为层（Pet、Brain、Behaviors）只算出一个 `PetPose`，不关心长什么样。
- 外形层（各个 `PetRenderer`）只读 `PetPose` 来画，不改任何状态。
- 新物种只需要实现 `PetRenderer`，所有行为、物理、特效自动可用。

### 目录

| 目录 | 内容 |
|---|---|
| `App/` | 入口 `main.swift`、主循环和菜单栏 `AppDelegate`、权限 `Permissions`、调试快照 `Snapshot` |
| `World/` | `WorldModel`：屏幕、窗口、平台、鼠标 |
| `Pet/` | `Pet`：一只宠物的全部状态和每帧逻辑；`PetWindow`：透明小窗口、鼠标事件、右键菜单 |
| `Brain/` | `Brain`：效用 AI 的打分和选择；`Behaviors`：所有候选行为和具体行为实现 |
| `Species/` | `Pose`（接口）、`Species`（物种和性格）、各物种绘制器、`Effects`（通用特效）、`RenderKit` |
| `Species/Clawd/` | Clawd 逐帧数据（生成文件）和解码器 |
| `Core/` | 数学小工具：向量运算、`lerp`、`smoothing`、`Spring` |
| `scripts/` | 打包 `build.sh`、提取 Clawd 数据 `extract-clawd.py`、探针 `probe.swift` |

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
- `Pet.pos` 是**脚底中心**的位置。宠物窗口里脚底固定在 `anchor = (宽/2, 24)`，`syncWindow` 用它算窗口位置。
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
4. **`stepPhysics`**：按 `support`（脚下踩着什么）分四种情况。
   - `.air`：重力、撞墙反弹、撞菜单栏、单向平台落地检测（只在下落时检查）。
   - `.floor`：贴地走路。走到另一块更低的屏幕时会掉下去。
   - `.window(id)`：跟着窗口移动。窗口消失就掉下去；被猛地往下拉会腾空；被猛甩会被甩飞。
   - `.dragged`：跟着鼠标走，同时记录拖动速度，松手时用来甩出去。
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
| `gesture` | (0.18 + 无聊×0.45) × 爱玩 | 做一段整段动作，具体哪个由 `pickGesture` 按性格挑 |
| `sleep` | 困²×2.2 (+0.6 安静模式) | 困度 > 0.45 才出现；打哈欠 → 睡 → 睡饱伸懒腰 |
| `watchCursor` | 0.35 + 0.3×好奇 | 鼠标在 320 点内并且在动 |
| `chaseCursor` | (0.2 + 无聊×0.6) × 爱玩 | 鼠标在 500 点内、高度差 150 内；追上了就扑 |
| `jumpUp` | (0.15 + 无聊×0.45) × 冒险 | 找一个 25~300 点高、够宽的窗口顶跳上去 |
| `hopDown` | (0.08 + 待久了×0.35) × 冒险 | 走到窗口边，探头看一下再跳下去 |
| `greet` | 0.7 × 社交 | 另一只在 500 点内、同一高度；每对 40 秒最多一次 |

### 反应（`ReactionKind`）

反应优先级高于行为：`dizzy` / `surprised` / `petted` / `grumpy` 会取消当前行为，`happy` 不会。
反应期间表情由反应决定（见 `updatePose` 里的表情优先级）。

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
- 姿态：`lookOverride`、`expressionOverride`、`armRaiseTarget`、`armWiggle`、`crouchTarget`、`isSleeping`
- 反应和特效：`react(_:_:)`、`spawnHearts(_:)`、`notice(_:)`
- 只读状态：`pos`、`support`、`isGrounded`、`walkArrived`、`gestureDone`、`needs`、`timeOnSupport`、`walkableRange(_:)`

### 5.2 加一个整段动作（Gesture）

整段动作是有名字的一段动画（挥手、草裙舞……）。行为层只说"做哪个"，每个物种自己决定怎么画、会不会做。

1. 在 `Pose.swift` 的 `enum Gesture` 里加一个 case。
2. 在会做这个动作的物种的绘制器里：
   - 在 `gestures` 里返回它的时长范围。一次性动作上下限相同；循环动作给一个随机范围。
   - 在 `draw` 里根据 `pose.gesture` 和 `pose.gestureTime` 画出来。
3. 不用改行为层：`pickGesture` 会自动把它算进候选。想调整出现频率，在性格里加 `"gesture.<名字>": 倍数`。
4. 想在特定场景触发（比如打招呼挥手），在对应行为里调用 `pet.playGesture(.xxx)`。返回 `false` 表示这个物种不会，要准备退路。

**Clawd 加动作**：在 `ClaudeRenderer.specs` 里加一行 `Spec`，填精灵名、起始帧、结束帧或循环区间、帧率。
用 `DESKPETS_CLIPS` 生成动画总览图来查帧号。

**Codex 加动作**：在 `CodexRenderer` 里加一个 `Row`（每帧时长 + 每帧的 `Rig` 骨架参数），然后在 `pick` 里接上。

### 5.3 加一个新物种

1. 写一个绘制器实现 `PetRenderer`：
   - `draw(in:pose:metrics:)`：坐标原点在脚底中心、y 向上。
   - `gestures`：会的整段动作。不实现就是什么都不会，行为层不会让它做。
   - 一个 `static let metrics`：身体宽度（也决定碰撞和走路边界）、总高度、眼睛高度（用来算视线方向）。
2. 在 `SpeciesRegistry` 里加一个 `PetSpecies`，写好性格数值，并把它放进 `all`。
3. 快照模式会自动给它画一行，用来检查各种姿态。

**画的时候要照顾到的姿态字段**：`facing`（朝向，正负号）、`expression`（7 种表情）、`dragged`、`grounded` 和 `velocity`（空中）、`moveSpeed` 和 `moveTime`（走路）、`sinceLanded`（刚落地）、`crouch`（蓄力）、`gesture`。
其余字段（挤压、倾斜、手臂、腿悬空等）是给矢量画风用的，用不上可以忽略。

### 5.4 加一种反应

1. `ReactionKind` 里加一个 case。
2. `Pet.react` 里决定它会不会打断行为、触发时要做什么（冒汗、蹦一下等）。
3. `Pet.updatePose` 的表情优先级里决定它对应什么表情。
4. 在合适的地方调用 `pet.react(.xxx, 持续秒数)`。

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

**两只现在的画法不一样**
- **Clawd**：逐帧播放原版像素动画，只用到原始状态字段来选帧。为了逐像素一致，**不做缩放和旋转**，所以没有呼吸、挤压、倾斜。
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

### 7.2 Codex（`CodexRenderer`）

- **参考**：ChatGPT.app 里 `codex-spritesheet-v6.*.webp`（8 列 × 11 行，每格 192×208），只作参考，不内嵌。
- **原版帧表**（每帧毫秒数，最后一帧更长）：

  | 行 | 原版状态 | 帧数 | 时长 | 这里的用途 |
  |---|---|---|---|---|
  | 0 | idle | 6 | 280/110/110/140/140/320 ×6 | 站着（第 1、5 帧眨眼） |
  | 1 / 2 | running-right / left | 8 | 120，末帧 220 | 走路（左边用镜像） |
  | 3 | waving | 4 | 140，末帧 280 | `.wave` |
  | 4 | jumping | 5 | 140，末帧 280 | `.happyHop`、空中、落地、蓄力 |
  | 5 | failed | 8 | 140，末帧 240 | `.facepalm`、头晕、吃惊 |
  | 6 | waiting | 6 | 150，末帧 260 | `.think` |
  | 7 | running（干活） | 6 | 120，末帧 220 | `.laptop` |
  | 8 | review | 6 | 150，末帧 280 | `.excited`、开心反应 |
  | 9 / 10 | 16 个转头方向 | 16 | — | **没有照搬**，改成屏幕在脑袋上往鼠标方向滑 |

- 原版非待机动作会连播三遍再回待机，所以 `.wave`、`.facepalm`、`.excited` 的时长是三遍。
- **尺寸**：`k = 0.38`，参考画布 1 像素 = 0.38 点，身体约 54 点宽。
- **骨架 `Rig`**：整体抬高 / 下蹲、头部偏移、屏幕滑动方向、脸、左右手（下垂 / 摆动 / 平举 / 上举 / 挥手 / 抱头 / 托腮 / 打字）、左右腿、笔记本。手臂画成从肩膀到手的胶囊，抱头、托腮、挥手、打字的手画在头前面。

---

## 8. 关键参数

| 参数 | 位置 | 现值 | 调整方向 |
|---|---|---|---|
| 重力 | `Pet.gravity` | 2200 点/秒² | 调小 → 跳得高、飘得久 |
| 甩出速度 | `Pet.mouseUp` | 拖动速度 × 0.6，上限 1600 | 调大 → 飞得快 |
| 摔晕阈值 | `Pet.land` | 落地速度 > 1600（自己跳的不算） | — |
| 走路速度 | `Personality.walkSpeed` | Claude 50，Codex 85 | — |
| 思考间隔 | `Brain.update` | 0.8 秒 | — |
| 切换阈值 | `Brain.update` | 当前分 × 1.35 + 0.25 | 调小 → 更容易半路改主意 |
| 窗口刷新 | `AppDelegate.tick` | 0.1 秒 | — |
| 平台过滤 | `WorldModel.refresh` / `rebuildPlatforms` | 窗口 ≥ 120×60、透明度 ≥ 0.1；离菜单栏 40 点内的顶边不算；被挡后剩余 > 40 点宽才算 | — |

**性格**（`SpeciesRegistry`）

| | Claude | Codex |
|---|---|---|
| 走路速度 | 50 | 85 |
| 好奇 | 1.25 | 0.9 |
| 爱玩 | 0.85 | 1.4 |
| 社交 | 1.25 | 0.9 |
| 冒险 | 0.8 | 1.4 |
| 易困 | 1.1 | 0.75 |
| 偏好 | 看鼠标、敲电脑、思考、灵光一闪、冥想；少跳霹雳舞 | 追鼠标、抱笔记本、蹦；少抱头 |

---

## 9. 调试工具

| 工具 | 用法 | 用途 |
|---|---|---|
| 姿态快照 | `DESKPETS_SNAPSHOT=out.png <App 可执行文件>` | 把每个物种的各种姿态画到一张图上，然后退出。改外形后先看它 |
| Codex 转头快照 | 再加 `DESKPETS_SNAPSHOT_LOOK=1` | 只画 Codex 的 16 个视线方向 |
| Clawd 动画总览 | `DESKPETS_CLIPS=out.png DESKPETS_CLIPS_STEP=4 <可执行文件>` | 25 套动画按间隔抽帧，帧号标在下面，查帧号用 |
| 行为日志 | `DESKPETS_LOG=1 <可执行文件>` | 每次选中行为时打印 `时间 物种 行为 [动作 时长]` |
| 探针 | `swiftc -O -o .build/probe scripts/probe.swift`，然后 `.build/probe [秒数]` | 每 2 秒打印每只宠物的位置和脚下的窗口，不看屏幕也能确认没卡住 |

可执行文件在 `build/DeskPets.app/Contents/MacOS/DeskPets`（打包后），或者 `.build/debug/DeskPets`（`swift build` 后）。
快照和动画总览不会和正在运行的 App 冲突，它们画完就退出。

**改完代码的验证流程**

1. `swift build --disable-sandbox` 编译。
2. 动了外形的话，跑快照看图。
3. `scripts/build.sh` 打包，停掉旧进程（`pkill -x DeskPets`），重新启动。
4. 动了行为的话，加 `DESKPETS_LOG=1` 启动，看日志确认行为真的被选中、正常结束。
5. 动了物理或平台的话，跑探针。

---

## 10. 踩过的坑

- **SwiftPM 在 Claude Code 的沙盒里报 "Invalid manifest"**：`swift build` 要加 `--disable-sandbox`（`build.sh` 已经加了）。
- **运行 App、`pkill`、探针要在沙盒外**：沙盒里连不上窗口服务器，也看不到别的进程。
- **权限每次重编都丢**：`build.sh` 默认用临时签名（ad-hoc），系统每次都当成新 App。设置环境变量 `DESKPETS_SIGN_IDENTITY` 用固定证书签名可以避免。
- **后台运行时日志是空的**：输出到管道时 stdout 是整块缓冲的，打印后要 `fflush(stdout)`。
- **SwiftPM 的产物路径**：打包脚本用 `swift build --show-bin-path` 取路径，实际在 `.build/out/Products/Release`，不是 `.build/release`。
- **Swift 编译器报"表达式太复杂"**：长的 CGFloat 算式拆成几个带类型的 `let`。
- **修改 `reaction?.remaining` 时报独占访问冲突**：先复制到局部变量，改完再写回。
- **窗口被菜单栏挤下来**：`PetPanel.constrainFrameRect` 已经重写成不做限制，宠物才能贴着屏幕顶。
- **Codex 转头的 3D 版本试过又撤掉了**：整个脑袋按 3D 旋转、屏幕做透视投影。实际效果不如简单的屏幕滑动，见 git 历史。
- **CGContext 渐变不会自动延伸**：`drawLinearGradient` 不加 `.drawsBeforeStartLocation / .drawsAfterEndLocation` 时，超出起止点的区域不上色。

---

## 11. 已知限制和后续方向

- **还没做的**：宠物之间打架和受伤、恶作剧、和更多桌面元素互动（Dock 图标、菜单栏、文件等，需要辅助功能权限）。权限申请入口已经在菜单里。
- **Clawd 的数据是原版素材**：公开发布前需要替换成自己画的。
- **Codex 只做了原版 6 个动作**：原版 16 方向转头没有照搬。
- **只在单屏上测过**：多屏的地面高度切换有代码，但没实测。
- **没有自动化测试**：目前靠快照、日志和探针手动验证。
