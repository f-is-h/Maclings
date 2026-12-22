# 发版步骤

发布版（正式版）用固定的自签名证书签名，带 Sparkle 自动更新；DMG 上传到 GitHub Release，更新源是 `main` 分支上的 `appcast.xml`。

## 一次性准备

### (a) 代码签名证书 Maclings-CodeSigning

1. 打开「钥匙串访问」，菜单「钥匙串访问 → 证书助理 → 创建证书」。
2. 名称填 `Maclings-CodeSigning`，身份类型选「自签名根证书」，证书类型选「代码签名」，并勾选「让我覆盖这些默认值」。
3. 后面几页按顺序：
   - 有效期：**改成 3660 天或更长**（算上闰年满 10 年）。默认只有 365 天，到期就得换证书，所有用户要重新授权一次系统权限。
   - 证书信息：证书会随 App 一起分发，**清空电子邮件**；「名称（通用名称）」会预填成自己的名字，**改成 `Maclings-CodeSigning`**，不能留空。
   - 密钥对：默认的 2048 位、RSA 即可。
   - 密钥使用扩展：只勾「签名」；扩展密钥使用：只勾「代码签名」。
   - 主题备用名称：如果预填了邮箱，清空或不包括这个扩展。
   - 钥匙串：选「登录」。

   其余保持默认。建好后显示"不受信任"是正常的，不用改信任设置。不要和别的 App 共用一张证书。
4. 在钥匙串的「我的证书」分类里右键这张证书导出带密码的 `.p12` 备份，放在仓库外（`.gitignore` 已拦 `*.p12`，仍然不要放进仓库目录）。
5. 取指纹写进仓库：

```bash
security find-certificate -c Maclings-CodeSigning -Z | awk '/SHA-1/{print $NF}' > scripts/release-signing.sha1
```

确认有效期，以及主题里没有邮箱和本名：

```bash
security find-certificate -c Maclings-CodeSigning -p | openssl x509 -noout -dates -subject
```

重做证书时，先删掉旧证书，再到「密钥」分类删掉同名的公钥和私钥（只删证书会把它们留下），然后再建新的。
第一次用新证书签名会弹钥匙串授权框，输入登录密码后点「始终允许」。

`scripts/release.sh` 读 `scripts/release-signing.sha1`，并校验签名要求里钉的是这张证书。

### (b) Sparkle EdDSA 密钥

```bash
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account xyz.fi5h.maclings
```

- 私钥留在登录钥匙串，命令会打印公钥，把公钥（一行 base64）写进 `scripts/sparkle/public-ed-key.txt`。`scripts/build.sh` 读它写进 Info.plist 的 `SUPublicEDKey`；文件为空时打出来的 App 不带更新源。
- 导出备份到仓库外，**绝不提交**（`.gitignore` 已拦 `*-Sparkle-Ed25519.key`）：

```bash
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account xyz.fi5h.maclings -x ~/安全位置/Maclings-Sparkle-Ed25519.key
```

私钥丢了就没法再发能被老版本接受的更新，备份很重要。

（工具不在时先 `swift package resolve`。）

## 每次发版

1. 改 `scripts/build.sh` 里的 `CFBundleShortVersionString`（如 1.0.1）和 `CFBundleVersion`。**build 号必须递增**（比 appcast 里已有的最大值大），版本号也必须更大。
2. 打包 DMG：`scripts/release.sh`。产出 `build/release/Maclings-<版本>.dmg`。第一次布局 DMG 时要在沙箱外跑，并允许它控制 Finder（系统设置 → 隐私与安全性 → 自动化）。
3. Sparkle 签名并更新 appcast：`scripts/sparkle-release.sh [发布说明.md]`。它会读版本和 build 号，检查 Info.plist 里有 `SUFeedURL` / `SUPublicEDKey`，用钥匙串里的私钥签名并验证，再把新条目插到 `appcast.xml` 最前面。脚本不上传、不推送。
4. 在 GitHub 建 Release `v<版本>`，上传 DMG（文件名必须是 `Maclings-<版本>.dmg`，appcast 里的下载地址按这个拼）。
5. 提交并推送 `appcast.xml` 到 `main`。**先上传 DMG 再推 appcast**，否则用户会拿到 404。
6. 打标签 `v<版本>` 并推送。

## 注意事项

- **权限连续性靠同一张证书。** 辅助功能、自动化等系统授权认的是签名要求里的证书，换证书等于所有用户要重新授权一次，所以证书和备份要保管好，不要随意更换。0.x 版本是开发证书或临时签名，所以 1.0.0 用户第一次装需要重新授权一次。
- **Gatekeeper 首次打开**：自签名证书没有公证，用户第一次要放行：macOS 14 是「右键 → 打开」，macOS 15 及以后是在「系统设置 → 隐私与安全性」里点「仍要打开」。通过 Sparkle 更新的不会再弹。
- **更新源**是 `https://raw.githubusercontent.com/f-is-h/Maclings/main/appcast.xml`，也就是 `main` 分支上的文件，推送后缓存可能有几分钟延迟。
- **debug 版和临时签名版没有「检查更新」**：`scripts/build.sh` 只在 release 配置、固定证书签名、公钥文件非空时才写 `SUFeedURL` / `SUPublicEDKey`。
- 没有证书时 `scripts/release.sh` 会拒绝打包；`MACLINGS_ALLOW_ADHOC=1` 可以打一份临时签名的试用包，但它不能发布。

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

- **必须在沙箱外跑。** `osascript` 控制 Finder 在命令沙箱里会被拦。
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
