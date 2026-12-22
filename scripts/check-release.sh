#!/bin/zsh
# 检查正式版（release）二进制里没有带进不该公开的东西：
#   - 调试用环境变量的名字（MACLINGS_）、调试菜单的文字（表演、假装）：说明有调试代码没包在 #if DEBUG 里
#   - 编译机上的绝对路径（/Users/）
#
#   scripts/check-release.sh [App 路径]    默认查 build/release/Maclings.app；没有就先跑 scripts/release.sh --no-dmg
#
# 先拿 debug 二进制当对照：它里面一定有这些字样，查不到说明检查本身坏了。
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

app="${1:-$root/build/release/Maclings.app}"
bin="$app/Contents/MacOS/Maclings"
[[ -f "$bin" ]] || { print -u2 "找不到 $bin（先打一份正式版）"; exit 2; }

# 按字节搜：strings 只吐 ASCII，查不到中文
count() { LC_ALL=C grep -a -c -- "$1" "$2" || true; }
patterns=("MACLINGS_" "表演" "假装" "/Users/")

debug_bin="$(swift build --disable-sandbox --show-bin-path)/Maclings"
if [[ -f "$debug_bin" ]]; then
    for p in "MACLINGS_" "表演" "假装"; do
        (( $(count "$p" "$debug_bin") > 0 )) || { print -u2 "对照失败：debug 二进制里查不到 $p，检查方法有问题"; exit 2; }
    done
else
    print "提示：没有 debug 二进制（先 swift build），跳过对照"
fi

fail=0
for p in $patterns; do
    n=$(count "$p" "$bin")
    if (( n > 0 )); then
        print -u2 "不通过：$p 出现了 $n 处"
        fail=1
    else
        print "通过：没有 $p"
    fi
done
(( fail )) && exit 1
print "正式版二进制干净：$bin"
