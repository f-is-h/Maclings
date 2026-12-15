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
# App 图标：Resources/Maclings.icns（由 scripts/make-icns.sh 从 Resources/AppIcon-1024.png 生成，换图标时重新生成再提交）
cp "$root/Resources/Maclings.icns" "$app/Contents/Resources/Maclings.icns"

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
<key>CFBundleShortVersionString</key><string>0.5.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>活泼等级选「大闹」时，宠物会推一下桌面图标，推完再推回原位。</string>
</dict></plist>
PLIST

# 优先用 scripts/setup-signing.sh 生成的固定证书；没有就退回临时签名（每次编译系统都会当成新 App）
keychain="$HOME/Library/Keychains/maclings-signing.keychain-db"
if [[ -z "${MACLINGS_SIGN_IDENTITY:-}" && -f "$keychain" ]]; then
    security unlock-keychain -p "maclings-dev-signing" "$keychain"
    MACLINGS_SIGN_IDENTITY="$(security find-certificate -c "Maclings Dev Signing" -Z "$keychain" | awk '/SHA-1/ {print $NF}')"
    codesign --force --sign "$MACLINGS_SIGN_IDENTITY" --keychain "$keychain" "$app"
else
    [[ -z "${MACLINGS_SIGN_IDENTITY:-}" ]] && print "提示：没有固定签名证书，系统权限会在每次编译后失效。先跑 scripts/setup-signing.sh"
    codesign --force --sign "${MACLINGS_SIGN_IDENTITY:--}" "$app"
fi
print "$app"
