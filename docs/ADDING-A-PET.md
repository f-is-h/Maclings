# 加一只新宠物

一个物种 = 一个目录：绘制器负责画，`<名字>Species.swift` 装它的全部数据，再在注册表里加一行。
行为、物理、道具、音效、记忆、菜单都从这两样东西读，不用改。

先读 [ARCHITECTURE.md](ARCHITECTURE.md) 里的坐标系和 `PetPose`。角色如果属于别人，动手前先想好归属和素材来源（见[最后一步](#6-文案和归属)）。

## 步骤一览

1. 新建 `Sources/Maclings/Species/<名字>/`，写绘制器 `<名字>Renderer.swift`，实现 `PetRenderer`。
2. 同一目录写 `<名字>Species.swift`：`extension SpeciesRegistry { static let <名字> = PetSpecies(…) }`。
3. 在 `Species/SpeciesRegistry.swift` 的 `all` 里加上它。
4. 跑注册表自检和快照，对着图改。
5. 可选：菜单栏图标帧、门牌头像、网站素材。
6. 文案和归属说明。

可以照抄的例子：逐帧像素画看 `Species/Clawd/`，矢量骨架看 `Species/Codex/`。

## 1. 绘制器

协议 `PetRenderer` 在 `Species/Species.swift`：

| 成员 | 必须写吗 | 说明 |
|---|---|---|
| `draw(in:pose:metrics:)` | 必须 | 原点在脚底中心、y 向上、单位点。只读 `pose`，不改任何状态 |
| `gestures` | 有默认（空） | 会的整段动作 → 时长范围（秒）。一次性动作上下限相同，循环动作给一个范围。不在这里的动作行为层不会让它做 |
| `anchors(for:metrics:)` | 有默认（按尺寸估算） | 这一帧的挂载点。默认值只能凑合，应该按实际画面给 |
| `fallGears` | 有默认（降落伞、雨伞） | 从高处落下时会用的减速方式。`skirt`（草裙兜风）、`flap`（扑腾手臂）要绘制器自己配合画 |
| `style` | 有默认（`.smooth`） | `.pixel(格子大小)` 或 `.smooth`，道具层按它决定画风 |
| `limbColor` | 有默认（接近白色） | 手脚的主色：打架烟尘里伸出来的手脚、剪刀手的手指用它 |
| `pixelated` | 有默认（`false`） | 矢量画的物种要不要加像素感（见 [INTERNALS.md](INTERNALS.md#像素感)）。本来就是逐像素画的不要开 |

`draw` 和 `anchors` 一定要共用同一套选帧和换算，否则道具会飘在身体外面。两只现有的宠物都是先 `pick(pose)` 选好帧，再分别拿去画和算挂载点。

### 必须能画的站姿

站姿 `Stance`（`Pose/PetPose.swift`，每个 case 的注释写了原点约定）由物理状态和同伴决定。**行为层不会先问这个物种会不会画某个站姿**，所以每一种都要有像样的画法：

| 站姿 | 什么时候 |
|---|---|
| `stand`、`walk` | 站着、走 |
| `dragged`、`air`、`carried`、`floating` | 被动的：被拎着、在空中、被同伴背着、被鼻涕泡带着飘。用户或同伴强加的，没法拒绝 |
| `carrying`、`sit` | 背着同伴（双手举过头顶）、坐在地上 |
| `climb`、`mantle`、`hang` | 贴墙攀岩、翻上窗口顶、倒挂在菜单栏下沿 |
| `sitEdge`、`peekOver`、`teeter` | 坐在窗口顶边晃腿、趴在边上往下看、在边缘站不稳 |
| `peekSide` | 多桌面串门时从屏幕边门边探头 |

- 几种地形站姿没有通用的退路：绘制器不认识某个站姿，画出来的就是它默认走到的那一支，原点对不上墙、天花板或窗口边。先画个简单的也行，但原点要按约定对齐。
- 攀岩、倒挂、探头这几种 `pose.grounded` 可能是 `false`，要在"空中"之前判断。
- 选帧顺序参考现有两只：被拎 → 站姿 → 空中 → 刚落地 → 头晕 → 整段动作 → 走 / 跑 → 表情 → 蓄力 → 站着看东西。

### 画的时候要照顾到的姿态字段

- `facing`（朝向，正负号）、`expression`（7 种表情）、`eyeOpen`（眨眼）、`look`（视线）。
- `velocity`（空中）、`moveSpeed` 和 `moveTime`（走路）、`sinceLanded`（刚落地）、`crouch`（蓄力）。
- `gesture`、`gestureTime`、`gestureDuration`。
- 攀岩：`climbPhase`、`climbStep`、`climbDir`、`climbHandY`、`climbOtherHandY`。节奏和两只手的高度行为层已经算好，绘制器只负责把手放上去（见 [INTERNALS.md](INTERNALS.md#一下一下地爬)）。
- `props.held`：拿着扇子、天线时自己把手举起来；`props.umbrellaUp`：打伞的手别跟着走路晃；`props.parachute` 和 `props.fallGear`：飘着的时候两手抓伞绳。
- `pixelCell`、`pixelShiftX`：只有 `pixelated` 的物种要管。描边加粗到至少一格，钉在地上的脚把身体的偏移补回来。

`scaleX/Y`、`tilt`、`armRaise`、`dangle`、`walkPhase` 这些是给矢量画风用的弹簧效果，用不上可以忽略。

走路别滑步：先算"一圈身体走多远"和"着地的脚相对身体退多远"是不是一样。矢量画的推荐填 `PetMetrics.gaitStep`，按 `pose.gaitPhase` 摆脚（见 [INTERNALS.md](INTERNALS.md#走路按距离迈步)）。

### 挂载点

`PetAnchors`（`Pose/PetAnchors.swift`）的坐标和 `draw` 一样，已经包含朝向和姿态：

- `headTop`（戴帽子、同伴站上来）、`face`（两眼中间）、`mouth`（吃东西、鼻涕泡）。
- `hand`（朝前、拿东西的手；没有手就给嘴边）、`otherHand`。
- `back`（被背的同伴脚底放哪）、`body`（身体主体的矩形）。
- 可选：`seat`（半躺时身后的坡面）、`neck`（围巾围在哪，身子和脑袋错开的姿势才需要）。

### 会哪些动作

`gestures` 里写得越多，它就越丰富。一个都不写也能跑，行为层会走各自的退路，只是很多场景会显得呆。

- **优先画的通用意图**：`wave`、`cheer`、`lookAround`、`think`、`yawn`、`stretch`（闲着常做），`talk`、`laugh`、`angry`、`sulk`、`punch`、`hurt`（和同伴互动），`eat`、`drink`、`bathe`、`shakeDry`（照顾），`scared`、`coverEars`、`peace`、`putOn`、`takeOff`。全部见 `Pose/Gesture.swift` 的 `Intent`。
- **行为层按名字找的特写**：`laptop`（陪你打字）、`tiptoe`（开会、使坏前张望）、`kick` 和 `march`（踢桌面图标），会就用，不会有退路。`laptop` 和 `guitar` 已经登记在 `GestureCatalog.shared`，不用再写进 `specials`。
- **有跨物种约定的**：`guitar` 照 `GuitarRiff` 的拍子；`reclineReach` 和 `flyReach` 的指尖高度照 `Intent` 里的约定。要点见 [EXTENDING.md](EXTENDING.md#好几个物种都会要对拍子的特写)。
- **自己独有的特写**：`.special("名字")`，在下一步的 `specials` 里登记。

## 2. 物种数据

`PetSpecies` 的每个字段：

| 字段 | 必须 | 说明 |
|---|---|---|
| `id` | 是 | 物种 id。存在用户的宠物档案里，也是网站素材的目录名，只能用字母、数字、`_`、`-`，**发布以后不能改**（Clawd 的 id 至今是 `"claude"` 就是这个原因） |
| `displayName` | 是 | 显示的名字，也是领养时的默认名字 |
| `metrics` | 是 | 尺寸，见下表 |
| `personality` | 是 | 性格数值和偏好权重，见下 |
| `renderer` | 是 | 上一步的绘制器 |
| `voice` | 是 | 声线：`pitch` 基础音高（Hz）、`brightness` 圆润 0 … 明亮 1、`wobble` 颤音 0…1、`tempo` 语速（1 正常）。音效和说话都按它合成 |
| `script` | 是 | 说话用的文字：`.binary`、`.morse`、`.base64`。日记固定用 Base64 |
| `home` | 否 | 小组件之家的样子（门的颜色、门牌头像、标志物），见[可选的部分](#5-可选的部分) |
| `menuBarIcon` | 否 | 菜单栏图标帧的前缀。不填就不参加菜单栏图标的值班 |
| `starter` | 否 | `true` 表示第一次运行就自动领养一只。默认 `false`，用户从菜单"领养新宠物"里领 |
| `owner` | 否 | 角色属于哪家公司，关于面板的归属说明用（`App/Attribution.swift`）。原创角色不填 |
| `specials` | 否 | 只有这个物种会的特写：名字 → `GestureInfo`（三语名字、稀有度档位、`calm`、`noisy`、`drowsyBoost`） |

`PetMetrics`（单位点）：

| 字段 | 说明 |
|---|---|
| `bodyWidth`、`height`、`eyeHeight` | 身体宽度（也决定碰撞和走路边界）、总高度、眼睛高度（算视线方向） |
| `climbStride`、`climbGrip` | 攀岩每一下爬多高（岩点间距）；扒着不动时高处那只手离脚底多高 |
| `footReach` | 站着时最外侧那只脚的外沿离中心多远，站在窗口顶上时不让脚踩到圆角外面。0 表示按身宽的 0.3 估 |
| `gaitStep`、`gaitRunFrom` | 一步的步长、从哪个速度开始步子变大。`gaitStep` 为 0 表示走路动画按时间放 |
| `peekHeadBottom`、`peekHeadTop` | 门边探头完全探出来时，脑袋的下沿、上沿离原点多高，两只叠着探头用 |

`Personality`：

- `walkSpeed`（点/秒），`curiosity`、`playfulness`、`sociability`、`adventurousness`（1 是中性），`sleepiness`（越大越容易困）。
- `weights`：对单个东西的偏好倍数，不写就是 1。key 有三种：行为 key（`"chaseCursor"`，见[现有行为](ARCHITECTURE.md#现有行为)）、`"gesture.<动作名>"`、`"decor.<装饰名>"`。
- 性格之后会随经历慢慢变，这里写的是起点。

特写在 `specials` 里登记，稀有度怎么定见 [EXTENDING.md](EXTENDING.md#稀有度分档)。动作名会存进用户档案，发布以后不要改。以后又有别的物种会同一个特写时，把它挪到 `Brain/GestureCatalog.swift` 的 `shared`。

一个最小的例子：

```swift
extension SpeciesRegistry {
    static let blob = PetSpecies(
        id: "blob",
        displayName: "Blob",
        metrics: BlobRenderer.metrics,
        personality: Personality(walkSpeed: 45, curiosity: 1, playfulness: 1, sociability: 1.1,
                                 adventurousness: 0.7, sleepiness: 1.3,
                                 weights: ["gesture.wobble": 1.5]),
        renderer: BlobRenderer(),
        voice: Voice(pitch: 500, brightness: 0.3, wobble: 0.6, tempo: 0.9),
        script: .base64,
        specials: ["wobble": GestureInfo("晃来晃去", "Wobble", "ぷるぷる", tier: .normal)]
    )
}
```

## 3. 注册

```swift
static let all: [PetSpecies] = [clawd, codex, blob]
```

顺序就是菜单、快照、网站里的顺序。新物种加在后面：双宠快照的默认主演是前两只，不会变；每个物种各画一份的快照会多出新的几行。

## 4. 自检和快照

先编译（`swift build`），下面都用 debug 二进制 `.build/debug/Maclings`：

```bash
MACLINGS_REGISTRY_TEST=1 .build/debug/Maclings                                     # 特写漏登记、重名、权重里的名字写错
MACLINGS_SNAPSHOT=$TMPDIR/a.png .build/debug/Maclings                              # 基本姿态
MACLINGS_SNAPSHOT_SET=v2 MACLINGS_SNAPSHOT=$TMPDIR/v2.png .build/debug/Maclings    # 站姿、意图、道具、气泡
MACLINGS_SNAPSHOT_SET=v3 MACLINGS_SNAPSHOT=$TMPDIR/v3.png .build/debug/Maclings    # 地形站姿，带参考线
MACLINGS_SNAPSHOT_SET=scenes MACLINGS_SNAPSHOT_CAST=claude,blob MACLINGS_SNAPSHOT=$TMPDIR/s.png .build/debug/Maclings
MACLINGS_GESTURE_STATS=1 MACLINGS_DATA_DIR=$TMPDIR/data .build/debug/Maclings      # 各动作多久做一次
```

- 基本姿态、`v2`、`v3` 会给注册表里的每个物种各画一份。
- `peek`、`guitar`、`creation` 的单只部分也是每个物种都画。要两只主演的（`scenes`、`home`，`peek` 和 `creation` 里两只搭在一起的部分）用 `MACLINGS_SNAPSHOT_CAST` 点名，默认是注册表的前两只。
- 重点看：地形站姿有没有贴住参考线，挂载点对不对（帽子、伞、手里的东西、被背的同伴），朝左朝右都看。
- 会 `reclineReach` / `flyReach` 或 `guitar` 的，再看 `=creation`、`=guitar`。
- 最后跑一遍 `scripts/verify.sh`（见 [DEBUGGING.md](DEBUGGING.md#改完代码的标准检查)）。多了一个物种，按物种画的快照和注册表导出会和基线不一样，这是正常的；存档往返必须一致。它还会报出新的物种 id 和动作名：确认名字定了，把它们加进 `scripts/fixtures/frozen-identifiers.txt`，以后就不能改了。
- 要在桌面上看它活动，用 `MACLINGS_DATA_DIR` 指向临时目录启动 debug 版，从菜单领养一只，配合 `MACLINGS_LOG=1`。

## 5. 可选的部分

### 门牌头像和家的样子

`home` 是一个 `HomeStyle`（`World/HomeArt.swift`），不填就用默认的木门（默认头像是 Clawd 的，最好自己写一个）：

- `door`、`doorDark`、`plate`：门板、门框、门牌底色。
- `face`：门牌上的小像素图。一个字符一格、从上到下一行行写，每行一样长，颜色查 `palette`，查不到的（一般写 `.`）透明。门牌里面是 22×10 单位；`cell` 是一格几个单位，1 或 0.5。行数、列数用偶数，不然对中后会落在半格上。
- `charm`：门左边固定挂着的标志物。现有 `.flowerPot`、`.antenna`，想要新的在 `HomeStyle.Charm` 加一个 case，并在 `HomeArt.swift` 里画。

用 `MACLINGS_SNAPSHOT_SET=home` 看。

### 菜单栏图标

不填 `menuBarIcon` 完全没问题：桌面上只有这种宠物时，菜单栏显示默认的 Clawd 静止帧。想让它也上去值班：

1. 选一个没用过的前缀（现有 `k`、`x`），在 `scripts/menubar-icon.py` 的 `h_frames()` 里照现有两只画 6 种状态：`normal`、`sleep`、`happy`、`angry`、`work`、`quiet`。
2. 每种状态画一张静止帧 `<前缀>-<状态>`；换班时上下滑动的帧（`-dn3`、`-dn6`、`-dn9`、`-up1`）由脚本从静止帧平移出来。状态变化时的短动画写进 `anim`，没有就直接换图。缺帧时图标会变成空白，自检查不出来。
3. 什么行为和动作算哪种状态，是 `UI/MenuBarIcon.swift` 里按行为 key 和动作名列的（`classify`）。新物种自己独有的特写默认都算 `normal`，想让它显示成开心、干活之类的，要把动作名加进对应的那一组。
4. 运行 `python3 scripts/menubar-icon.py` 重新生成 `UI/MenuBarIconFrames.swift`（生成文件，不要手改），再把前缀填进 `menuBarIcon`。

### 网站素材

```bash
scripts/export-website-pets.sh --dry-run    # 先看和现在的差别
scripts/export-website-pets.sh              # 导出并同步到 Website/site/pets/
```

它用真实的绘制器给每个物种导出精灵图和 `pet.json`，网站按 `pets.json` 认物种，不用改代码。例外是网站的标签页图标：`Website/site/desktop.js` 目前只分 Codex 和其他（其他都显示 Clawd 的图标），`scripts/website-menuicon.py` 也按两只检查动画数量，加了新的菜单栏图标帧要一起改。

## 6. 文案和归属

- 显示给用户的名字都来自数据：`displayName` 和 `specials` 里的三语名字。翻译器的台词是所有物种共用的，不用加。
- 角色属于别人的：填 `owner`，并在 `NOTICE.md` 写清归属和素材来源。从别人的 App 里提取的素材不在 MIT 许可范围内。
- 新加的菜单栏图标、网站素材等图像也要列进 `NOTICE.md`。
- README 里的介绍按需要更新。

## 检查清单

- [ ] 所有站姿都能画，原点按约定对齐，朝左朝右都对
- [ ] `draw` 和 `anchors` 用同一套选帧
- [ ] 走路不滑步
- [ ] 每个特写都登记了三语名字和档位，注册表自检通过
- [ ] 行为、道具、菜单代码里没有出现这个物种的名字或 id
- [ ] 看过基本姿态、`v2`、`v3`、`scenes`、`peek` 快照
- [ ] 新的物种 id、动作名加进了 `scripts/fixtures/frozen-identifiers.txt`
- [ ] `scripts/verify.sh` 里只有预期的差别
- [ ] 归属写进了 `owner` 和 `NOTICE.md`
