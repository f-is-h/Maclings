# DeskPets

没有任何功能、只负责可爱和调皮的 macOS 桌面宠物。Codex 由代码绘制；Claude 逐帧播放从本机 Claude.app 提取的原版像素动画。

## 运行

```bash
scripts/build.sh
open build/DeskPets.app
```

菜单栏会出现一个爪印图标：添加宠物、召回、安静模式、系统权限、退出。

调试外形：把所有物种的各种姿态画到一张图上

```bash
DESKPETS_SNAPSHOT=/tmp/pets.png build/DeskPets.app/Contents/MacOS/DeskPets
```

把 Clawd 全部 25 套原版动画抽帧排成一张图（`DESKPETS_CLIPS_STEP` 是抽帧间隔）：

```bash
DESKPETS_CLIPS=/tmp/clips.png DESKPETS_CLIPS_STEP=4 build/DeskPets.app/Contents/MacOS/DeskPets
```

Claude.app 更新后重新生成 Clawd 的帧数据：

```bash
python3 scripts/extract-clawd.py
```

## 当前能做的事

- 从屏幕顶上掉下来，落在窗口顶边或 Dock 上
- 窗口顶边就是平台：站在上面会跟着窗口走；窗口被关掉、最小化就掉下去；窗口被猛甩会被甩飞
- 眼睛跟着鼠标转（Clawd 用原版的眼珠帧，Codex 用原版的转头）
- 用鼠标拎起来会悬空乱蹬，松手按速度甩出去，撞墙反弹，落地压扁，摔狠了头晕
- Clawd 为了保持逐像素一致，不做缩放和旋转：没有呼吸、挤压和倾斜，眨眼也只在原版动画里有；Codex 保留这些效果
- 鼠标在身上慢慢蹭 = 摸头（冒爱心）；睡着时被摸会在梦里笑
- 单击：开心蹦一下；睡觉时单击或在旁边猛晃鼠标：被吵醒，有起床气
- 自主行为：发呆、伸懒腰、东张西望、散步、追鼠标并扑上去、跳上更高的窗口、走到窗口边探头再跳下、困了打哈欠睡觉、两只相遇会挥手打招呼
- 整段动作（`Gesture`）：越无聊越想做，按性格挑。Claude 会原版全部 19 个（挥手、草裙舞、跳舞、霹雳舞、敲台式机、敲笔记本、
  东张西望、摇摆、指方向、转身、冥想、开心跳、兴奋、捂脸、思考、灵光一闪、失望、火花、撒彩带）；
  Codex 会原版的 6 个（挥手、起跳、抱头、托腮思考、抱笔记本干活、开心）
- 右键：摸摸头 / 去睡觉 / 送它回家

## 开发

架构、扩展步骤（加行为 / 动作 / 物种 / 反应）、关键参数、调试工具和踩坑记录见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)。
后续版本的方向和功能清单见 [docs/ROADMAP.md](docs/ROADMAP.md)。

## 结构

```
Sources/DeskPets/
  App/        入口、菜单栏、主循环（60fps）、权限、调试快照
  World/      WorldModel：屏幕、窗口、平台（窗口顶边去掉被遮挡部分）、鼠标
  Pet/        Pet：物理、感知、反应、姿态计算；PetWindow：透明不抢焦点的小窗口
  Brain/      效用 AI：Brain 负责打分和选择，Behaviors 定义所有行为
  Species/    外形层：PetPose（行为与外形之间的唯一接口）、各物种绘制器、通用特效
```

### 行为与外形分离

行为层每帧算出一个 `PetPose`（朝向、挤压、倾斜、视线、表情、手脚状态…），绘制器只读它来画。
新增或替换形象只需要实现 `PetRenderer` 协议，并在 `SpeciesRegistry` 里注册，行为和特效自动可用。
物种通过 `gestures` 声明自己会哪些整段动作，行为层只会让它做会的那些。
以后要支持用户自定义形象，可以写一个读取描述文件（JSON）的通用 `PetRenderer`。

### 性格

`Personality` 里的数值和每个行为的权重决定性格。同一套行为，乘上不同权重就是不同的性格：
Claude 温吞、好奇、爱社交；Codex 走得快、爱折腾、不容易困。

## 已知事项

- Claude：`Species/Clawd/ClawdSprites.swift` 是脚本从本机 Claude.app 提取生成的原版逐帧像素数据（25 套动画、1093 帧），
  播放参数（起始帧、循环区间、帧率）照搬原版游戏，逐像素一致。这份数据属于原版素材，公开发布前需要替换
- Codex：矢量重画，每帧原画对应一组骨架参数，帧序和每帧时长照搬 ChatGPT 桌面版；外形接近原版但不是逐像素一致。
  鼠标在附近时，屏幕会在脑袋上滑向鼠标的方向（没有照搬原版的 16 方向转头）
- 系统权限（辅助功能 / 输入监控 / 屏幕录制）申请入口已在菜单里，当前玩法都不依赖它们
- `build.sh` 默认临时签名（ad-hoc），每次重新编译后系统会把它当成新 App，已授予的权限需要重新授权。
  设置 `DESKPETS_SIGN_IDENTITY` 用固定证书签名可以避免
