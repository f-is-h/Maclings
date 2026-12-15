# 发版：打正式版 App 和 DMG

Maclings 不签开发者证书、不公证，只做 ad-hoc 签名（`codesign -s -`）。
发给别人的是一个带"拖进应用程序"窗口的 DMG。

## 一条命令打包

```bash
scripts/release.sh            # 编译 release + 组装 App + 做 DMG
scripts/release.sh --no-dmg   # 只出 App，不做 DMG
```

产物都在 `build/release/`（已被 `.gitignore` 忽略）：

| 文件 | 说明 |
|---|---|
| `build/release/Maclings.app` | release 编译、ad-hoc 签名的 App |
| `build/release/Maclings-<版本>.dmg` | 压缩的只读 DMG（UDZO），卷名 `Maclings` |

`scripts/release.sh` 不会碰日常开发用的 `build/Maclings.app`，也不会安装或启动任何东西。

### 它做了什么

1. `scripts/release.sh` 设好 `MACLINGS_CONFIG=release`、`MACLINGS_SIGN_IDENTITY=-`（强制 ad-hoc，
   不用本机的开发证书）、`MACLINGS_APP_OUT=build/release/Maclings.app`，然后调用 `scripts/build.sh`。
   Info.plist、版本号都只在 `build.sh` 里写一份。
2. 校验签名（`codesign --verify --deep --strict`），从产物的 Info.plist 读版本号。
3. 调用 `scripts/make-dmg.sh`，生成 DMG。

### 版本号

写在 `scripts/build.sh` 生成的 Info.plist 里（`CFBundleShortVersionString`）。发版前先改它，
DMG 文件名里的版本号会自动跟上。发完打 `vX.Y.Z` 标签。

## DMG 是怎么做的

`scripts/make-dmg.sh [App 路径] [输出 DMG 路径]` 只用系统自带工具，不依赖 create-dmg：

1. 把 `scripts/dmg/background.png`（1x）和 `background@2x.png`（2x）合成 Retina 用的
   `background.tiff`，放进 DMG 的隐藏目录 `.background`。
2. 建可写镜像（HFS+）：`Maclings.app`、`Applications`（指向 `/Applications` 的符号链接）、`.background`。
3. 挂载后用 `osascript` 让 Finder 设窗口：图标视图，隐藏工具栏和状态栏，内容区 660x400 点，图标大小 128，
   背景图，`Maclings.app` 图标中心 (180, 200)，`Applications` 图标中心 (480, 200)。
   背景上两只宠物正好趴在这两个位置上方，改坐标要同步改背景图。
4. 等 `.DS_Store`（布局存在这里）写盘，卸载，用 `hdiutil convert` 压缩成 UDZO。

### 运行条件

- **必须在沙箱外跑。** `osascript` 控制 Finder 在 Claude Code 的沙箱里会被拦。
- **第一次会弹"想要控制 Finder"的授权框**，点允许。以后在 系统设置 > 隐私与安全性 > 自动化 里管理。
  没授权时脚本会明确报错退出，不会悄悄产出没有布局的 DMG。
- 打包过程中 Finder 会短暂弹出一个 Maclings 窗口，别手动去动它。
- `/Volumes/Maclings` 已存在时脚本会拒绝运行（同名卷会让 Finder 里记录的背景引用出错）：先在 Finder 里弹出旧的。
- 窗口 bounds 包含标题栏，脚本在高度上加了 28 点（环境变量 `MACLINGS_DMG_TITLEBAR` 可调），
  让内容区正好是 660x400。如果某个 macOS 版本上背景底部被裁或多出一条，调这个值。

### 踩坑记录

- `tiffutil -cathidpicheck` 靠文件名里的 `@2x` 认 Retina 那张，中间文件必须叫 `bg.tiff` / `bg@2x.tiff`，
  否则合成出来的 @2x 是 72dpi，Finder 会把背景当成 1320 点宽。脚本里有检查，不对会报错。
- `sips` 转格式和改 dpi 要分两步，一步做 dpi 不生效。
- 卸载时 Finder 或 Spotlight 刚碰过会报 `Resource busy`，脚本会重试几次，最后才 `-force`。

## 发出去之前的检查

```bash
hdiutil verify build/release/Maclings-<版本>.dmg
hdiutil attach -nobrowse -readonly -mountpoint "$TMPDIR/maclings-check" build/release/Maclings-<版本>.dmg
ls -laO "$TMPDIR/maclings-check"                       # 要有 Maclings.app、Applications、.background、.DS_Store
readlink "$TMPDIR/maclings-check/Applications"         # 要是 /Applications
codesign --verify --deep --strict "$TMPDIR/maclings-check/Maclings.app"
hdiutil detach "$TMPDIR/maclings-check"
```

另外：

- 把 DMG 拷到另一台机器（或另一个用户）上，双击打开，看窗口是不是背景图对齐、宠物是不是趴在图标上方。
  窗口外观是 Finder 渲染的，脚本只能读回坐标，没法替你看。
- 确认 release 版里没有调试入口（"表演"菜单、快照环境变量等）。

## 用户第一次打开（未签名 App 的放行）

DMG 下载后带隔离标记，系统会拦未公证的 App。在 README 和下载页里要把下面的步骤写清楚。

**macOS 14 Sonoma**：在"应用程序"里右键 Maclings，选"打开"，在弹窗里再点"打开"。

**macOS 15 Sequoia 及以后**：右键打开这条路不再放行，要走系统设置：

1. 双击打开 Maclings，会弹出"无法打开"的提示，点"完成"。
2. 打开 系统设置 > 隐私与安全性，往下滚到"安全性"，点 Maclings 旁边的"仍要打开"，
   输入登录密码或用 Touch ID 确认。
3. 再弹一次确认窗口，点"打开"。以后就能正常双击了。

**任何版本的终端办法**：把 App 拖进"应用程序"后，去掉隔离标记：

```bash
xattr -dr com.apple.quarantine /Applications/Maclings.app
```

如果提示"已损坏，无法打开"，也是同一个原因，用这条命令即可。

放行后，Maclings 还会按用到的功能分别请求权限（辅助功能、自动化 Finder 等），都是可选的，
拒绝了只是对应的调皮动作做不了。
