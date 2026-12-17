#!/bin/zsh
# 给 scripts/release.sh 产出的 DMG 做 Sparkle 签名，并更新 appcast.xml。
# 前提：已跑过 scripts/release.sh，build/release/ 下有 Maclings.app 和 Maclings-<版本>.dmg；
#       EdDSA 私钥在登录钥匙串里（账户 xyz.fi5h.maclings，见 docs/RELEASING.md）。
# 本脚本不上传、不推送，只打印下一步。
# 用法：scripts/sparkle-release.sh [发布说明.md]
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

account="xyz.fi5h.maclings"
app="$root/build/release/Maclings.app"
plist="$app/Contents/Info.plist"
notes="${1:-}"

[[ -f "$plist" ]] || { print -u2 "找不到 $plist（先跑 scripts/release.sh）"; exit 1; }
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
dmg="$root/build/release/Maclings-$version.dmg"
[[ -f "$dmg" ]] || { print -u2 "找不到 $dmg（先跑 scripts/release.sh，别带 --no-dmg）"; exit 1; }

# 没有更新源的 App 不能发布：用户装上后永远收不到更新
for key in SUFeedURL SUPublicEDKey; do
    /usr/libexec/PlistBuddy -c "Print :$key" "$plist" >/dev/null 2>&1 \
        || { print -u2 "$plist 里没有 $key。build.sh 只在「release 配置 + 固定证书签名 + scripts/sparkle/public-ed-key.txt 非空」时才写，先按 docs/RELEASING.md 配好证书和 EdDSA 公钥，再重跑 scripts/release.sh"; exit 1; }
done

tool="$root/.build/artifacts/sparkle/Sparkle/bin/sign_update"
[[ -x "$tool" ]] || { print -u2 "找不到 $tool（先 swift package resolve）"; exit 1; }

print "签名 $dmg ..."
signature="$("$tool" --account "$account" -p "$dmg")"
[[ -n "$signature" ]] || { print -u2 "sign_update 没有输出签名"; exit 1; }
"$tool" --account "$account" --verify "$dmg" "$signature"
print "签名验证通过"

args=(--dmg "$dmg" --version "$version" --build "$build" --signature "$signature")
[[ -n "$notes" ]] && args+=(--notes "$notes")
python3 "$root/scripts/sparkle/appcast.py" "${args[@]}"

print ""
print "下一步（本脚本不会替你做）："
print "  1. 在 GitHub 建 Release v$version，上传 $dmg（文件名必须是 Maclings-$version.dmg）"
print "  2. 提交并推送 appcast.xml 到 main（更新源是 main 分支上的 appcast.xml）"
print "  3. 打标签 v$version 并推送"
