#!/bin/bash
# 把选定的 1024×1024 App 图标 PNG 做成 .icns：sips 缩出各个尺寸，iconutil 打包。
# 用法：scripts/make-icns.sh <1024 的 PNG> [输出的 .icns，默认 build/Maclings.icns]
# 图标集里 16、32、128、256、512 各一份 1x 和 2x（icon_16x16.png、icon_16x16@2x.png …… icon_512x512@2x.png）。
# 1024 的图标候选用 debug 版导出：MACLINGS_PIXEL=1 MACLINGS_ICON=<目录> .build/debug/Maclings（见 docs/INTERNALS.md「App 图标」）。
# 定稿的图标：scripts/make-icns.sh Resources/AppIcon-1024.png Resources/Maclings.icns，scripts/build.sh 会把它复制进 App（Info.plist 的 CFBundleIconFile）。
set -euo pipefail

src="${1:?用法：scripts/make-icns.sh <1024 的 PNG> [输出的 .icns]}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${2:-$root/build/Maclings.icns}"

w=$(sips -g pixelWidth "$src" | awk '/pixelWidth/ {print $2}')
h=$(sips -g pixelHeight "$src" | awk '/pixelHeight/ {print $2}')
if [ "$w" != 1024 ] || [ "$h" != 1024 ]; then
    echo "要 1024×1024 的 PNG，这张是 ${w}×${h}：$src" >&2
    exit 1
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/maclings-icon.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# iconutil 要求目录名以 .iconset 结尾
set="$tmp/Maclings.iconset"
mkdir -p "$set"

for s in 16 32 128 256 512; do
    sips -z "$s" "$s" "$src" --out "$set/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    if [ "$d" -eq 1024 ]; then
        cp "$src" "$set/icon_${s}x${s}@2x.png"
    else
        sips -z "$d" "$d" "$src" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
    fi
done

mkdir -p "$(dirname "$out")"
iconutil -c icns "$set" -o "$out"
echo "图标 → $out"
