#!/bin/zsh
# 更新网站用的宠物素材：用 App 的真实绘制器导出精灵图和 pet.json，同步到 Website/site/pets/
#
#   scripts/export-website-pets.sh             导出并同步，打印改了什么
#   scripts/export-website-pets.sh --dry-run   只导出，打印和现在的差别，不写 Website/
#
# 先导到 build/website-pets/，校验齐全才同步。只替换每个物种的 anims/、pet.json 和 pets.json，目录里别的东西不动。
# 可选环境变量 MACLINGS_PETS_OUT：同步到哪个目录，默认 Website/site/pets（试脚本时指向 build/ 下的副本）
#
# 只用没打包的 debug 二进制，数据目录是临时的：不启动 App、不碰正式的宠物数据。
# 在受限的沙盒环境里（如 AI 编程助手的沙盒）要放到沙盒外跑（沙盒里连不上窗口服务器）。
set -euo pipefail
root="${0:A:h:h}"
cd "$root"

dry=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) dry=1 ;;
        *) print -u2 "不认识的参数：$arg"; exit 2 ;;
    esac
done

work="$root/build/website-pets"
new="$work/pets"
dest="${MACLINGS_PETS_OUT:-$root/Website/site/pets}"
rm -rf "$work"
mkdir -p "$new" "$work/data"

print "== 编译 debug"
swift build --disable-sandbox > "$work/build.log" 2>&1 || { tail -40 "$work/build.log" >&2; print -u2 "编译失败"; exit 1; }
bin="$(swift build --disable-sandbox --show-bin-path)/Maclings"

print "== 导出到 $new"
env MACLINGS_DATA_DIR="$work/data" MACLINGS_PIXEL=1 MACLINGS_LANG=zh MACLINGS_EXPORT_SPRITES="$new" "$bin" > /dev/null

# 校验导出齐不齐，列出和目标目录的差别；校验不过就以非 0 退出，后面不会同步
print "== 校验，和 $dest 比较"
python3 - "$new" "$dest" "$work/ids" <<'PY'
import json, os, re, sys
new, dest, ids_file = sys.argv[1:]

def load(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)

def read(path):
    with open(path, 'rb') as f:
        return f.read()

def pngs(d):
    return {f for f in os.listdir(d) if not f.startswith('.')} if os.path.isdir(d) else set()

# —— 校验 ——
bad = []
index = os.path.join(new, 'pets.json')
if not os.path.isfile(index):
    sys.exit('导出失败：没有 pets.json')
ids = [p['id'] for p in load(index)['pets']]
if not ids:
    bad.append('pets.json 里一个物种都没有')
for i in ids:
    if not re.fullmatch(r'[A-Za-z0-9_-]+', i):
        bad.append(f'物种 id 不能当目录名：{i!r}')
        continue
    pet = os.path.join(new, i, 'pet.json')
    if not os.path.isfile(pet):
        bad.append(f'{i}：没有 pet.json')
        continue
    anims = load(pet)['anims']
    if not anims:
        bad.append(f'{i}：一个动画都没有')
    for a in anims:
        f = os.path.join(new, i, a['file'])
        if not os.path.isfile(f) or not read(f).startswith(b'\x89PNG'):
            bad.append(f"{i}：缺图或图是坏的 {a['file']}")
if bad:
    sys.exit('导出不完整：\n  ' + '\n  '.join(bad))
with open(ids_file, 'w', encoding='utf-8') as f:
    f.write('\n'.join(ids) + '\n')
print(f'  导出齐全：{"、".join(ids)}')

# —— 差别 ——
changed = 0
def note(line):
    global changed
    changed += 1
    print('  ' + line)

def compare(rel):
    """这个文件变了没有；返回 True 表示两边都有但内容不同"""
    old = os.path.join(dest, rel)
    if not os.path.isfile(old):
        note(f'新增 {rel}')
    elif read(old) != read(os.path.join(new, rel)):
        note(f'改了 {rel}')
        return True
    return False

compare('pets.json')
for i in ids:
    now, was = pngs(os.path.join(new, i, 'anims')), pngs(os.path.join(dest, i, 'anims'))
    for f in sorted(now):
        compare(f'{i}/anims/{f}')
    for f in sorted(was - now):
        note(f'删掉 {i}/anims/{f}')
    if compare(f'{i}/pet.json'):
        a, b = load(os.path.join(dest, i, 'pet.json')), load(os.path.join(new, i, 'pet.json'))
        for k in sorted(a.keys() | b.keys()):
            if k != 'anims' and a.get(k) != b.get(k):
                print(f'      {k}：{a.get(k, "（没有）")} → {b.get(k, "（去掉了）")}')
        oa, ob = {x['name']: x for x in a['anims']}, {x['name']: x for x in b['anims']}
        for n in sorted(oa.keys() | ob.keys()):
            if n not in oa:
                print(f'      动画 {n}：新增')
            elif n not in ob:
                print(f'      动画 {n}：去掉了')
            elif oa[n] != ob[n]:
                d = [f'{k} {oa[n].get(k)} → {ob[n].get(k)}' for k in sorted(oa[n].keys() | ob[n].keys()) if oa[n].get(k) != ob[n].get(k)]
                print(f'      动画 {n}：{"，".join(d)}')
# 目标目录里有、这次没导出的物种：不动它，只提醒
if os.path.isdir(dest):
    for d in sorted(os.listdir(dest)):
        if d not in ids and os.path.isfile(os.path.join(dest, d, 'pet.json')):
            print(f'  注意：{d}/ 这次没有导出，留着没动')
print(f'  共 {changed} 个文件有变化' if changed else '  没有变化')
PY

if (( dry )); then
    print "只是试跑（--dry-run），没有写 $dest"
    exit 0
fi

print "== 同步"
mkdir -p "$dest"
while IFS= read -r id; do
    mkdir -p "$dest/$id"
    # 先拷到旁边的临时名，拷完整了再换上去：中途失败（磁盘满、被打断）不会留下半份 anims/
    rm -rf "$dest/$id/anims.new" "$dest/$id/anims.old"
    cp -R "$new/$id/anims" "$dest/$id/anims.new"
    [[ -d "$dest/$id/anims" ]] && mv "$dest/$id/anims" "$dest/$id/anims.old"
    mv "$dest/$id/anims.new" "$dest/$id/anims"
    rm -rf "$dest/$id/anims.old"
    cp "$new/$id/pet.json" "$dest/$id/pet.json"
done < "$work/ids"
cp "$new/pets.json" "$dest/pets.json"
print "已同步到 $dest"
