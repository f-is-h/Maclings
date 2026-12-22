#!/bin/zsh
# 回归检查：改完代码（尤其是只搬文件、改名字的重构）后跑一遍，确认画面和存档格式没变。
#
#   scripts/verify.sh --baseline   在一份确认没问题的代码上跑：把结果存成基线 build/baseline/
#   scripts/verify.sh              和基线逐字节比较，有不一样的就失败
#   scripts/verify.sh --quick      同上，但不导出网站精灵图（那一步最慢）
#
# 做了什么：
#   1. debug、release 两种配置各编译一次（release 能查出 #if DEBUG 包漏的地方）
#   2. 各种调试快照（姿态、道具、双宠场景……）
#   3. 物种注册表导出（每个物种的性格、权重、会的动作和动作的名字、档位），三种语言各一份
#      注册表自检（动作目录、性格权重里的名字对不对得上）、记忆自检、语言自检；固定档案往返（scripts/fixtures/memory-1.0.0 读入再存盘，
#      和 scripts/fixtures/memory-1.0.0-expected 比，这一项不依赖本机基线）
#      存进用户档案的标识符（物种 id、动作名、里程碑 key、装饰名）和 scripts/fixtures/frozen-identifiers.txt 比：只能加，不能改、不能删
#   4. 导出网站用的精灵图和 pet.json（导到 build/verify/ 下面，不碰 Website/）
#
# 只用没打包的 debug 二进制，数据目录指向 build/verify/ 下的临时目录：不启动 App、不碰正式的宠物数据。
# 在受限的沙盒环境里（如 AI 编程助手的沙盒）要放到沙盒外跑（沙盒里连不上窗口服务器）。
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

mode="check"
quick=0
for arg in "$@"; do
    case "$arg" in
        --baseline) mode="baseline" ;;
        --quick) quick=1 ;;
        *) print -u2 "不认识的参数：$arg"; exit 2 ;;
    esac
done

out="$root/build/verify"
base="$root/build/baseline"
rm -rf "$out"
mkdir -p "$out/snap" "$out/logs" "$out/data"

print "== 编译 debug"
swift build --disable-sandbox 2>&1 | tail -1
print "== 编译 release"
swift build -c release --disable-sandbox 2>&1 | tail -1
bin="$(swift build --disable-sandbox --show-bin-path)/Maclings"

# 每次运行都固定这三样，结果才和本机存过的偏好、系统语言无关
run() {
    env MACLINGS_DATA_DIR="$out/data" MACLINGS_PIXEL=1 MACLINGS_LANG=zh "$@" "$bin"
}

print "== 源码里的调试文字"
python3 "$root/scripts/check-debug-strings.py"

print "== 快照"
run MACLINGS_SNAPSHOT="$out/snap/default.png"
for set in v2 v3 scenes creation guitar home peek pixelwalk tiredpuff; do
    run MACLINGS_SNAPSHOT_SET="$set" MACLINGS_SNAPSHOT="$out/snap/$set.png"
done
run MACLINGS_SNAPSHOT_LOOK=1 MACLINGS_SNAPSHOT="$out/snap/look.png"
run MACLINGS_SNAPSHOT_SET=v3 MACLINGS_CLIMB_SEQ=1 MACLINGS_SNAPSHOT="$out/snap/climbseq.png"
run MACLINGS_SNAPSHOT_SET=v3 MACLINGS_WALK_SEQ=1 MACLINGS_SNAPSHOT="$out/snap/walkseq.png"
run MACLINGS_CLIPS="$out/snap/clips.png" MACLINGS_CLIPS_STEP=4

# 日志里的随机 UUID 和临时目录换成固定的字样再比
normalize() {
    sed -E -e 's/[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}/UUID/g' -e "s#$out#OUT#g" -e "s#$root#ROOT#g"
}

print "== 物种注册表导出（三种语言）"
for lang in zh en ja; do
    env MACLINGS_DATA_DIR="$out/data" MACLINGS_LANG="$lang" MACLINGS_REGISTRY_DUMP=1 "$bin" > "$out/logs/registry-$lang.log"
done
print "== 注册表自检"
run MACLINGS_REGISTRY_TEST=1 || { print -u2 "注册表自检失败"; exit 1; }

print "== 语言自检"
run MACLINGS_LANG_TEST=1 > "$out/logs/lang.raw" 2>&1 || { tail -20 "$out/logs/lang.raw"; print -u2 "语言自检失败"; exit 1; }
normalize < "$out/logs/lang.raw" > "$out/logs/lang.log"

print "== 记忆自检（含固定档案往返）"
run MACLINGS_MEMORY_TEST="$out/memory" MACLINGS_MEMORY_FIXTURE="$root/scripts/fixtures/memory-1.0.0" > "$out/logs/memory.raw" 2>&1 \
    || { grep -n "失败" "$out/logs/memory.raw" || tail -20 "$out/logs/memory.raw"; print -u2 "记忆自检失败"; exit 1; }
# 自检里领养的宠物 id 是随机的，文件大小和警告的先后跟着变：只比每项检查的结论
normalize < "$out/logs/memory.raw" | grep -E '^ +(通过|失败) |^\[|通过（' > "$out/logs/memory.log"
rm -f "$out/logs/"*.raw

# 往返结果：只留会被读回来的三种文件，和仓库里的期望结果比
rt="$out/roundtrip"
mkdir -p "$rt"
( cd "$out/memory/memtest/roundtrip" && find . \( -name store.json -o -name relationships.json -o -name profile.json \) -print0 \
    | while IFS= read -r -d '' f; do mkdir -p "$rt/${f:h}"; cp "$f" "$rt/$f"; done )
expected="$root/scripts/fixtures/memory-1.0.0-expected"

if (( ! quick )); then
    print "== 导出网站素材（到 build/verify/sprites）"
    run MACLINGS_EXPORT_SPRITES="$out/sprites" > /dev/null
fi

# 先比不依赖本机基线的两项（期望结果在仓库里）。这两项不过就不存基线：免得把改坏的结果存成"正确"
fail=0
print "== 固定档案往返"
if [[ ! -d "$expected" ]]; then
    print -u2 "  没有期望结果 $expected"
    fail=1
elif diff -r "$expected" "$rt" > "$out/roundtrip.diff"; then
    print "  一致"
else
    print -u2 "  和 $expected 不一样（见 $out/roundtrip.diff）"
    fail=1
fi

print "== 存进档案的标识符"
frozen="$root/scripts/fixtures/frozen-identifiers.txt"
env MACLINGS_DATA_DIR="$out/data" MACLINGS_FROZEN_IDS=1 "$bin" > "$out/frozen-identifiers.txt"
# 只能加、不能改也不能删：期望文件里的每一行都还得在
missing="$(comm -23 <(sort "$frozen") <(sort "$out/frozen-identifiers.txt"))"
added="$(comm -13 <(sort "$frozen") <(sort "$out/frozen-identifiers.txt"))"
if [[ -n "$missing" ]]; then
    print -u2 "  这些标识符不见了（改名或删除会让旧档案对不上）："
    print -u2 "$missing"
    fail=1
elif [[ -n "$added" ]]; then
    print "  多了新的（确认后加进 $frozen）："
    print "$added"
    fail=1
else
    print "  一致"
fi

if [[ "$mode" == "baseline" ]]; then
    (( fail )) && { print -u2 "上面的检查没过，不存基线"; exit 1; }
    if [[ -d "$base" ]]; then
        print "== 新基线和旧基线的差别"
        diff -rq "$base/snap" "$out/snap" || true
        diff -rq "$base/logs" "$out/logs" || true
        [[ -d "$out/sprites" && -d "$base/sprites" ]] && { diff -rq "$base/sprites" "$out/sprites" || true; }
    fi
    mkdir -p "$base"
    rm -rf "$base/snap" "$base/logs"
    cp -R "$out/snap" "$out/logs" "$base/"
    # --quick 没导出素材：旧的素材基线留着
    if [[ -d "$out/sprites" ]]; then
        rm -rf "$base/sprites"
        cp -R "$out/sprites" "$base/"
    fi
    print "基线已存到 $base"
fi

if [[ "$mode" == "check" ]]; then
    [[ -d "$base" ]] || { print -u2 "没有基线：先在确认没问题的代码上跑 scripts/verify.sh --baseline"; exit 2; }
    print "== 和基线比较"
    dirs=(snap logs)
    (( quick )) || dirs+=(sprites)
    for d in $dirs; do
        if diff -rq "$base/$d" "$out/$d" > "$out/$d.diff"; then
            print "  $d：一致（$(find "$out/$d" -type f | wc -l | tr -d ' ') 个文件）"
        else
            print -u2 "  $d：有不一样的"
            cat "$out/$d.diff" >&2
            fail=1
        fi
    done
fi

(( fail )) && { print -u2 "有不一致，见上"; exit 1; }
print "全部通过"
