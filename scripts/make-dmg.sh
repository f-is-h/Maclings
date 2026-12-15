#!/bin/zsh
# 把 Maclings.app 做成"拖进应用程序"的 DMG：660x400 点的窗口、蜡笔背景、两个图标按约定坐标摆放。
# 只用系统自带工具（hdiutil、osascript、sips、tiffutil、ditto），不依赖 create-dmg。
# 用法：scripts/make-dmg.sh [App 路径] [输出 DMG 路径]
#   App 路径默认 build/release/Maclings.app；输出默认放在 App 所在目录，名字 Maclings-<版本>.dmg
#
# 注意：
# - 设 Finder 窗口布局要用 osascript 控制 Finder，沙箱内会被拦，需要在沙箱外运行；
#   第一次可能弹"想要控制 Finder"的授权框，要点允许。
# - 布局失败（没授权、Finder 不响应）时脚本会以非零状态退出，不会悄悄产出一个没有布局的 DMG。
# - 环境变量 MACLINGS_DMG_TITLEBAR：窗口标题栏高度，默认 28。Finder 的窗口 bounds 含标题栏，
#   要让内容区正好是 660x400，bounds 高度要多加这一截。
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

# ---- 参数 ----
app="${1:-$root/build/release/Maclings.app}"
[[ -d "$app" ]] || { print -u2 "找不到 App：$app（先跑 scripts/release.sh）"; exit 1; }
app="${app:A}"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
dmg="${2:-${app:h}/Maclings-$version.dmg}"
[[ "$dmg" = /* ]] || dmg="$PWD/$dmg"

# ---- 版式约定（Finder 坐标，原点在窗口内容区左上角）----
volname="Maclings"
win_w=660
win_h=400
win_x=200
win_y=120
icon_size=128
app_pos_x=180;  app_pos_y=200      # Maclings.app 图标中心
apps_pos_x=480; apps_pos_y=200     # Applications 替身图标中心
titlebar="${MACLINGS_DMG_TITLEBAR:-28}"
bg_dir="$root/scripts/dmg"
[[ -f "$bg_dir/background.png" && -f "$bg_dir/background@2x.png" ]] || { print -u2 "缺少背景图：$bg_dir"; exit 1; }

# 同名卷已经挂着的话，新卷会变成 "Maclings 1"，Finder 里写进去的背景引用会错，所以直接拒绝
if [[ -e "/Volumes/$volname" ]]; then
    print -u2 "/Volumes/$volname 已存在（可能是上次没卸载的 DMG 或已安装的卷），先弹出再重跑"
    exit 1
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/maclings-dmg.XXXXXX")"
mount_point=""

cleanup() {
    local code=$?
    if [[ -n "$mount_point" && -d "$mount_point" ]]; then
        detach_volume "$mount_point" || true
    fi
    rm -rf "$work"
    exit $code
}
trap cleanup EXIT

# 卸载：Finder 或 Spotlight 刚碰过会报 Resource busy，重试几次，最后才 -force
detach_volume() {
    local target="$1" i
    for i in 1 2 3 4 5; do
        hdiutil detach -quiet "$target" 2>/dev/null && { mount_point=""; return 0; }
        sleep 2
    done
    print -u2 "正常卸载失败，改用 -force"
    hdiutil detach -quiet -force "$target" && { mount_point=""; return 0; }
    return 1
}

# ---- 1. 合成 Retina 背景 ----
# 两张 PNG 都是 72dpi，合成的 tiff 里 @2x 那张必须是 144dpi，Finder 才会按 660x400 点显示。
# 实测要点：1) sips 转格式和改 dpi 要分两步；2) tiffutil 靠文件名里的 "@2x" 认 Retina 那张，
# 中间文件必须叫 bg.tiff / bg@2x.tiff，否则输出里 @2x 那张是 72dpi，背景会被放大裁切
print "合成背景图..."
sips -s format tiff "$bg_dir/background.png" --out "$work/bg.tiff" >/dev/null
sips -s format tiff "$bg_dir/background@2x.png" --out "$work/bg@2x.tiff" >/dev/null
sips -s dpiWidth 144 -s dpiHeight 144 "$work/bg@2x.tiff" >/dev/null
staging="$work/staging"
mkdir -p "$staging/.background"
tiffutil -cathidpicheck "$work/bg.tiff" "$work/bg@2x.tiff" -out "$staging/.background/background.tiff"
tiffutil -info "$staging/.background/background.tiff" | grep -q "Resolution: 144, 144" \
    || { print -u2 "背景 tiff 里没有 144dpi 的 @2x 图，Retina 屏上背景会被放大裁切"; exit 1; }
chflags hidden "$staging/.background"

# ---- 2. 摆好要放进卷里的东西 ----
ditto "$app" "$staging/Maclings.app"
ln -s /Applications "$staging/Applications"

# ---- 3. 建可写镜像并挂载 ----
app_kb="$(du -sk "$staging" | awk '{print $1}')"
size_mb=$(( app_kb / 1024 * 12 / 10 + 16 ))
rw="$work/rw.dmg"
print "创建可写镜像（${size_mb}MB，HFS+）..."
hdiutil create -quiet -srcfolder "$staging" -volname "$volname" -fs HFS+ -format UDRW -size "${size_mb}m" -ov "$rw"

# 不加 -nobrowse：Finder 必须看得到这个卷，才能对它设窗口布局
attach_out="$(hdiutil attach -noverify -noautoopen -readwrite "$rw")"
mount_point="$(print -r -- "$attach_out" | awk -F'\t' '$3 ~ /^\/Volumes\// {sub(/[ \t]+$/, "", $3); print $3}' | tail -1)"
if [[ -z "$mount_point" || ! -d "$mount_point" ]]; then
    print -u2 "解析不到挂载点，hdiutil attach 输出：$attach_out"
    exit 1
fi
print "已挂载：$mount_point"

# ---- 4. 用 Finder 设窗口布局 ----
print "设置 Finder 窗口布局（第一次可能弹授权框，请点允许）..."
win_right=$(( win_x + win_w ))
win_bottom=$(( win_y + win_h + titlebar ))
if ! layout_result="$(osascript <<APPLESCRIPT
with timeout of 90 seconds
tell application "Finder"
    tell disk "$volname"
        open
        delay 1
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {$win_x, $win_y, $win_right, $win_bottom}
        set b0 to bounds of container window
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to $icon_size
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "Maclings.app" of container window to {$app_pos_x, $app_pos_y}
        set position of item "Applications" of container window to {$apps_pos_x, $apps_pos_y}
        close
        open
        -- 重新打开后 Finder 可能把窗口挪位置，再设一次，让最终存进 .DS_Store 的就是约定的 bounds
        set the bounds of container window to {$win_x, $win_y, $win_right, $win_bottom}
        update without registering applications
        delay 2
        -- 读回结果，当作布局确实生效的证据
        set b to bounds of container window
        set p1 to position of item "Maclings.app" of container window
        set p2 to position of item "Applications" of container window
        set sz to icon size of icon view options of container window
        close
        return "boundsAfterSet=" & my joinList(b0) & " boundsFinal=" & my joinList(b) & " Maclings.app=" & my joinList(p1) & " Applications=" & my joinList(p2) & " iconSize=" & (sz as string)
    end tell
end tell
end timeout

on joinList(xs)
    set out to ""
    repeat with x in xs
        if out is not "" then set out to out & ","
        set out to out & (x as string)
    end repeat
    return "{" & out & "}"
end joinList
APPLESCRIPT
)"; then
    print -u2 "============================================================"
    print -u2 "警告：Finder 布局设置失败，这个 DMG 不会有窗口布局和背景，不要发布。"
    print -u2 "常见原因：在沙箱里跑（osascript 被拦），或没有授权控制 Finder"
    print -u2 "（系统设置 > 隐私与安全性 > 自动化）。"
    print -u2 "============================================================"
    exit 1
fi
print "Finder 读回：$layout_result"

# ---- 5. 等 .DS_Store 落盘（布局信息存在里面），再卸载 ----
for i in {1..20}; do
    [[ -s "$mount_point/.DS_Store" ]] && break
    sleep 1
done
if [[ ! -s "$mount_point/.DS_Store" ]]; then
    print -u2 "警告：等了 20 秒也没看到 .DS_Store，布局可能没有保存，不要发布"
    exit 1
fi
sleep 2
sync
rm -rf "$mount_point/.fseventsd" 2>/dev/null || true
detach_volume "$mount_point"

# ---- 6. 压缩成只读 DMG ----
mkdir -p "${dmg:h}"
rm -f "$dmg"
hdiutil convert -quiet "$rw" -format UDZO -imagekey zlib-level=9 -ov -o "$dmg"
hdiutil verify -quiet "$dmg"

size="$(du -h "$dmg" | awk '{print $1}')"
print "DMG：$dmg（$size，版本 $version）"
