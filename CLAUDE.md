# DeskPets

macOS 桌面宠物（Swift，macOS 14+，SwiftPM，无第三方依赖）。没有实用功能，只负责可爱和调皮。
完整的架构、扩展步骤、参数和踩坑记录见 `docs/DEVELOPMENT.md`，动手前先读相关章节。

## 约定

- 代码注释、文档、提交信息用简体中文。
- **行为和外形分开**：行为层只产出 `PetPose`，绘制器只读 `PetPose`。不要在绘制器里改状态，也不要在行为里写死某个物种的画法。
- 物种特有的动作用 `Gesture` + 绘制器的 `gestures` 声明，行为层通过 `pet.playGesture` 调用，并处理"这个物种不会"的情况。
- 性格差异用 `Personality.weights` 表达（`"行为key"` 或 `"gesture.<名字>"`），不要在行为里判断物种。
- `Sources/DeskPets/Species/Clawd/ClawdSprites.swift` 是生成文件，**不要手改**，用 `python3 scripts/extract-clawd.py` 重新生成。
- Clawd 要保持和原版逐像素一致：不做缩放、旋转，选帧参数照搬原版游戏。
- Codex 是矢量重画，帧序和每帧时长照搬 ChatGPT 原版。

## 构建与验证

在 Claude Code 里：`swift build` 要加 `--disable-sandbox`；运行 App、`pkill`、探针都要在沙盒外跑。

```bash
swift build --disable-sandbox                                   # 编译
DESKPETS_SNAPSHOT=$TMPDIR/s.png .build/debug/DeskPets           # 姿态快照，改外形后必看
scripts/build.sh                                                # 打包到 build/DeskPets.app
pkill -x DeskPets                                               # 停掉旧进程
build/DeskPets.app/Contents/MacOS/DeskPets                      # 启动（后台运行）
DESKPETS_LOG=1 build/DeskPets.app/Contents/MacOS/DeskPets       # 带行为日志启动
swiftc -O -o .build/probe scripts/probe.swift && .build/probe   # 探针：位置和脚下的窗口
```

- 改了外形：看快照。
- 改了行为：用 `DESKPETS_LOG=1` 跑，确认行为真的被选中、正常结束。
- 改了物理或平台：跑探针。
- 拖拽、点击、摸头这类手感只能让用户上手试，汇报时要说明哪些没有实测。

## 版本

- 版本号写在 `scripts/build.sh` 生成的 Info.plist 里（`CFBundleShortVersionString`），发版时同步改，并打 `vX.Y.Z` 标签。
- 当前：v0.1.0（两只宠物外形和原版动作基本复刻完成）。之后的新功能从 0.2.0 开始。
