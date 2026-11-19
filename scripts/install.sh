#!/bin/zsh
# 打包并安装到 /Applications/Maclings.app，然后重启宠物。
# 系统权限（屏幕录制等）认的是 /Applications 里这一份；签名固定，重新安装不会丢授权。
set -euo pipefail
root="${0:A:h:h}"
# 开发期间默认装调试版（带调试菜单）；发版时用 scripts/install.sh --release
config=debug
[[ "${1:-}" == "--release" ]] && config=release
MACLINGS_CONFIG=$config "$root/scripts/build.sh"
pkill -x Maclings || true
sleep 1
rm -rf /Applications/Maclings.app
ditto "$root/build/Maclings.app" /Applications/Maclings.app
open /Applications/Maclings.app
print "已安装并启动（$config）：/Applications/Maclings.app"
