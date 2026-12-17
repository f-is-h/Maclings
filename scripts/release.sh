#!/bin/zsh
# 打正式版：release 编译 -> build/release/Maclings.app（用固定的发布证书签名）-> build/release/Maclings-<版本>.dmg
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

# 强制 release 配置。签名用固定的自签名发布证书（和 Blenny 一样：登录钥匙串里的 "Maclings-CodeSigning"，
# 指纹钉在 scripts/release-signing.sha1）。同一张证书签的各个版本，系统权限不用重新给，Sparkle 也认得出是同一个 App。
# 没有这张证书时拒绝打包；MACLINGS_ALLOW_ADHOC=1 可以打一份临时签名的（不带更新源，不能发布）
export MACLINGS_CONFIG=release
pin_file="$root/scripts/release-signing.sha1"
if [[ -n "${MACLINGS_SIGN_IDENTITY:-}" ]]; then
    :
elif [[ -s "$pin_file" ]]; then
    export MACLINGS_SIGN_IDENTITY="$(tr -d '[:space:]' < "$pin_file")"
elif [[ "${MACLINGS_ALLOW_ADHOC:-}" == "1" ]]; then
    export MACLINGS_SIGN_IDENTITY=-
else
    print -u2 "没有发布证书：按 docs/RELEASING.md 建好 Maclings-CodeSigning，把 SHA-1 写进 scripts/release-signing.sha1（或设 MACLINGS_ALLOW_ADHOC=1 打一份不能发布的）"
    exit 1
fi
export MACLINGS_APP_OUT="$app"
"$root/scripts/build.sh"

codesign --verify --deep --strict "$app"
if [[ "$MACLINGS_SIGN_IDENTITY" != "-" && -s "$pin_file" ]]; then
    # 确认签名要求钉在这张证书上（同一张证书 = 权限连续、Sparkle 认得）
    req="$(codesign -dr - "$app" 2>&1)"
    pin="$(tr -d '[:space:]' < "$pin_file")"
    [[ "$req" == *"${pin:l}"* || "$req" == *"${pin:u}"* ]] || { print -u2 "签名要求里没有钉死的证书指纹：$req"; exit 1; }
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
print "release 版 App：$app（版本 $version）"

if (( make_dmg )); then
    "$root/scripts/make-dmg.sh" "$app"
fi
