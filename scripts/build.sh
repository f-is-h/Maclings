#!/bin/zsh
# 编译并打包成 build/DeskPets.app
# 可选环境变量 DESKPETS_SIGN_IDENTITY：用固定证书签名，避免每次重新编译后系统权限失效
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

swift build -c release --disable-sandbox --product DeskPets
bin_dir="$(swift build -c release --disable-sandbox --show-bin-path)"

app="$root/build/DeskPets.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/DeskPets" "$app/Contents/MacOS/DeskPets"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DeskPets</string>
<key>CFBundleIdentifier</key><string>io.github.f-is-h.DeskPets</string>
<key>CFBundleName</key><string>DeskPets</string>
<key>CFBundleDisplayName</key><string>DeskPets</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

codesign --force --sign "${DESKPETS_SIGN_IDENTITY:--}" "$app"
print "$app"
