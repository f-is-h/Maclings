#!/bin/zsh
# 打正式版：release 编译 -> build/release/Maclings.app（ad-hoc 签名）-> build/release/Maclings-<版本>.dmg
# 复用 scripts/build.sh 组装 App，Info.plist 和版本号只在 build.sh 里写一份。
# 不会动 build/Maclings.app（日常开发用的那份），也不会安装或启动任何东西。
# 用法：scripts/release.sh [--no-dmg]
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

make_dmg=1
[[ "${1:-}" == "--no-dmg" ]] && make_dmg=0

out="$root/build/release"
app="$out/Maclings.app"
rm -rf "$out"
mkdir -p "$out"

# 强制 release 配置 + ad-hoc 签名（"-"），不用本机的开发证书，免得产物带上开发者个人证书
export MACLINGS_CONFIG=release
export MACLINGS_SIGN_IDENTITY=-
export MACLINGS_APP_OUT="$app"
"$root/scripts/build.sh"

codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
print "release 版 App：$app（版本 $version）"

if (( make_dmg )); then
    "$root/scripts/make-dmg.sh" "$app"
fi
