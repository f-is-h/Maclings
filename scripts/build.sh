#!/bin/zsh
# 编译并打包成 build/Maclings.app
# 可选环境变量 MACLINGS_SIGN_IDENTITY：用固定证书签名，避免每次重新编译后系统权限失效
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

# 默认打正式版（release）。MACLINGS_CONFIG=debug 打调试版（带调试菜单和 MACLINGS_ 调试开关），scripts/install.sh 日常开发用的就是它
config="${MACLINGS_CONFIG:-release}"
swift build -c "$config" --disable-sandbox --product Maclings
bin_dir="$(swift build -c "$config" --disable-sandbox --show-bin-path)"

# MACLINGS_APP_OUT：产物路径，默认 build/Maclings.app（scripts/release.sh 用它输出到 build/release/）
app="${MACLINGS_APP_OUT:-$root/build/Maclings.app}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/Maclings" "$app/Contents/MacOS/Maclings"
# 正式版去掉调试符号表：里面记着编译机上源文件和目标文件的绝对路径（含系统用户名），会随 DMG 发出去。
# 只去调试符号（-S），函数名还在，崩溃报告照样能看懂。之后再签名，所以必须放在 codesign 之前
if [[ "$config" == "release" ]]; then
    strip -S "$app/Contents/MacOS/Maclings"
    if grep -a -q "/Users/" "$app/Contents/MacOS/Maclings"; then
        print -u2 "正式版二进制里还有本机路径（/Users/），不能发布"
        exit 1
    fi
fi
# Sparkle（自动更新，1.0.0）：framework 在 SwiftPM 产物目录里，放进 Contents/Frameworks（可执行文件的 rpath 指向这里）
[[ -d "$bin_dir/Sparkle.framework" ]] || { print -u2 "找不到 $bin_dir/Sparkle.framework（先 swift package resolve）"; exit 1; }
mkdir -p "$app/Contents/Frameworks"
ditto "$bin_dir/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
# App 图标：Resources/Maclings.icns（由 scripts/make-icns.sh 从 Resources/AppIcon-1024.png 生成，换图标时重新生成再提交）
cp "$root/Resources/Maclings.icns" "$app/Contents/Resources/Maclings.icns"
# 第三方许可证（Sparkle）：随 App 一起分发；升级 Sparkle 时同步更新
cp "$root/Resources/ThirdPartyLicenses.txt" "$app/Contents/Resources/ThirdPartyLicenses.txt"
# 三种界面语言（1.0.0）：有这几个 .lproj，系统自带的界面（关于面板、按钮、Sparkle 的更新窗口）才会跟着换语言
for lp in en zh-Hans ja; do ditto "$root/Resources/$lp.lproj" "$app/Contents/Resources/$lp.lproj"; done

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Maclings</string>
<key>CFBundleIdentifier</key><string>xyz.fi5h.maclings</string>
<key>CFBundleName</key><string>Maclings</string>
<key>CFBundleDisplayName</key><string>Maclings</string>
<key>CFBundleIconFile</key><string>Maclings</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>100</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>ja</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>At the Wild mischief level, your pets give desktop icons a little push, then put them back where they were.</string>
</dict></plist>
PLIST

# Sparkle 更新源：只有正式版、用固定证书签名、仓库里有 EdDSA 公钥（scripts/sparkle/public-ed-key.txt）时才写进 Info.plist。
# 没写的 App 里不会出现"检查更新"，也不会联网查更新（见 Sources/Maclings/App/Updater.swift）
feed_url="${MACLINGS_FEED_URL:-https://raw.githubusercontent.com/f-is-h/Maclings/main/appcast.xml}"
ed_key_file="$root/scripts/sparkle/public-ed-key.txt"
plist="$app/Contents/Info.plist"

# 签名身份：MACLINGS_SIGN_IDENTITY 优先；否则用 scripts/setup-signing.sh 生成的开发证书；都没有就临时签名（每次编译系统都会当成新 App）
keychain="$HOME/Library/Keychains/maclings-signing.keychain-db"
keychain_args=()
if [[ -z "${MACLINGS_SIGN_IDENTITY:-}" && -f "$keychain" ]]; then
    # 口令公开没有实际危害：这是 scripts/setup-signing.sh 自己建的独立钥匙串，里面只有一张自签名的开发证书，
    # 和登录钥匙串、发布证书（Maclings-CodeSigning）都无关
    security unlock-keychain -p "maclings-dev-signing" "$keychain"
    MACLINGS_SIGN_IDENTITY="$(security find-certificate -c "Maclings Dev Signing" -Z "$keychain" | awk '/SHA-1/ {print $NF}')"
    keychain_args=(--keychain "$keychain")
fi
if [[ -z "${MACLINGS_SIGN_IDENTITY:-}" ]]; then
    print "提示：没有固定签名证书，系统权限会在每次编译后失效。先跑 scripts/setup-signing.sh"
    MACLINGS_SIGN_IDENTITY="-"
fi
identity="$MACLINGS_SIGN_IDENTITY"

if [[ "$config" == "release" && "$identity" != "-" && -s "$ed_key_file" ]]; then
    /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $feed_url" "$plist"
    /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $(tr -d '[:space:]' < "$ed_key_file")" "$plist"
    # 默认不联网检查，也不让 Sparkle 在第二次启动时弹窗询问；用户在"更多设置"里自己打开
    /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool false" "$plist"
    print "Sparkle：更新源 $feed_url"
else
    print "Sparkle：这一份不带更新源（不是正式版 / 临时签名 / 还没有 EdDSA 公钥）"
fi

# 由内向外签：先签 Sparkle 里的 XPC、Autoupdate、Updater.app，再签 framework，最后签 App
sparkle="$app/Contents/Frameworks/Sparkle.framework"
for nested in "$sparkle/Versions/Current/XPCServices/Installer.xpc" "$sparkle/Versions/Current/XPCServices/Downloader.xpc" \
              "$sparkle/Versions/Current/Autoupdate" "$sparkle/Versions/Current/Updater.app"; do
    [[ -e "$nested" ]] || { print -u2 "Sparkle.framework 里缺少 $nested"; exit 1; }
    codesign --force --sign "$identity" "${keychain_args[@]}" --options runtime --preserve-metadata=entitlements "$nested"
done
codesign --force --sign "$identity" "${keychain_args[@]}" --options runtime "$sparkle"
codesign --force --sign "$identity" "${keychain_args[@]}" --identifier "xyz.fi5h.maclings" "$app"
codesign --verify --deep --strict "$app"
print "$app"
