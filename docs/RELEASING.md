# 发版步骤

发布版（正式版）用固定的自签名证书签名，带 Sparkle 自动更新；DMG 上传到 GitHub Release，更新源是 `main` 分支上的 `appcast.xml`。

## 一次性准备

### (a) 代码签名证书 Maclings-CodeSigning

1. 打开「钥匙串访问」，菜单「钥匙串访问 → 证书助理 → 创建证书」。
2. 名称填 `Maclings-CodeSigning`，身份类型选「自签名根证书」，证书类型选「代码签名」，建在登录钥匙串。
3. 和 Blenny 的 `Blenny-CodeSigning` 做法一样，但**不要复用 Blenny 的证书**，两个 App 各用各的。
4. 在钥匙串里右键这张证书导出带密码的 `.p12` 备份，放在仓库外（`.gitignore` 已拦 `*.p12`，仍然不要放进仓库目录）。
5. 取指纹写进仓库：

```bash
security find-certificate -c Maclings-CodeSigning -Z | awk '/SHA-1/{print $NF}' > scripts/release-signing.sha1
```

`scripts/release.sh` 读这个文件，并校验签名要求里钉的是这张证书。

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
- **Gatekeeper 首次打开**：自签名证书没有公证，用户第一次要「右键 → 打开」，或在「系统设置 → 隐私与安全性」里点「仍要打开」。通过 Sparkle 更新的不会再弹。
- **更新源**是 `https://raw.githubusercontent.com/f-is-h/Maclings/main/appcast.xml`，也就是 `main` 分支上的文件，推送后缓存可能有几分钟延迟。
- **debug 版和临时签名版没有「检查更新」**：`scripts/build.sh` 只在 release 配置、固定证书签名、公钥文件非空时才写 `SUFeedURL` / `SUPublicEDKey`。
- 没有证书时 `scripts/release.sh` 会拒绝打包；`MACLINGS_ALLOW_ADHOC=1` 可以打一份临时签名的试用包，但它不能发布。
