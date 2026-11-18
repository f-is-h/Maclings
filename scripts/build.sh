#!/bin/zsh
# 编译并打包成 build/Bytelings.app
# 可选环境变量 BYTELINGS_SIGN_IDENTITY：用固定证书签名，避免每次重新编译后系统权限失效
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

swift build -c release --disable-sandbox --product Bytelings
bin_dir="$(swift build -c release --disable-sandbox --show-bin-path)"

app="$root/build/Bytelings.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/Bytelings" "$app/Contents/MacOS/Bytelings"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bytelings</string>
<key>CFBundleIdentifier</key><string>io.github.f-is-h.Bytelings</string>
<key>CFBundleName</key><string>Bytelings</string>
<key>CFBundleDisplayName</key><string>Bytelings</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

codesign --force --sign "${BYTELINGS_SIGN_IDENTITY:--}" "$app"
print "$app"
