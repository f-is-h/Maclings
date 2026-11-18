#!/usr/bin/env python3
"""从本机安装的 Claude.app 里取出 Clawd 的逐帧像素数据，生成 Swift 数据表。

用法：python3 scripts/extract-clawd.py [Claude.app 路径]
输出：Sources/Bytelings/Species/Clawd/ClawdSprites.swift（生成文件，不要手改）

数据沿用原版的紧凑编码，运行时再解码：
- base：每个像素一个 base36 字符，是调色板下标，'.' 表示透明
- deltas：后续每一帧相对上一帧的改动，逗号分隔的“base36 位置 + 1 个值字符”
- a0：身体的包围盒 [x, y, w, h]，锚点取它的底边中点（脚底）
"""
import json, os, re, struct, sys

app = sys.argv[1] if len(sys.argv) > 1 else "/Applications/Claude.app"
asar = os.path.join(app, "Contents/Resources/app.asar")
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = os.path.join(root, "Sources/Bytelings/Species/Clawd/ClawdSprites.swift")

with open(asar, "rb") as f:
    head = f.read(16)
    header_size = struct.unpack("<I", head[4:8])[0]
    json_len = struct.unpack("<I", head[12:16])[0]
    header = json.loads(f.read(json_len))
    base = 8 + header_size
    assets = header["files"][".vite"]["files"]["renderer"]["files"]["main_window"]["files"]["assets"]["files"]
    name = next(n for n in assets if n.startswith("clawdQuestEngine") and n.endswith(".js"))
    node = assets[name]
    f.seek(base + int(node["offset"]))
    js = f.read(node["size"]).decode("utf-8")

# 精灵表是一个 JS 对象字面量：te={Name:{cat:"Core",w:24,...},...};function ne(
m = re.search(r"te=(\{[A-Za-z]+:\{cat:.*?\}\});function ne\(", js, re.S)
if not m:
    sys.exit("没找到精灵数据，原版的打包格式可能变了")
literal = m.group(1)
# 帧多的动画把 deltas 写成 "a(b(c".split("(")，先展开成数组
literal = re.sub(r'"([^"]*)"\.split\("(.)"\)', lambda s: json.dumps(s.group(1).split(s.group(2))), literal)
literal = re.sub(r'([{,])([A-Za-z_][A-Za-z0-9_]*):', r'\1"\2":', literal)
sprites = json.loads(literal)


def swift_str(s: str) -> str:
    assert '"' not in s and "\\" not in s
    return '"' + s + '"'


lines = [
    "// 由 scripts/extract-clawd.py 从本机的 Claude.app 生成，不要手改。",
    f"// 来源：{name}",
    "",
    "extension ClawdSprites {",
    "    static let raw: [String: Raw] = [",
]
for clip, v in sprites.items():
    a0 = v.get("a0") or [0, 0, v["w"], v["h"]]
    if a0[2] <= 0:
        a0 = [0, 0, v["w"], v["h"]]
    palette = ", ".join("0x" + c.lstrip("#").lower() for c in v["palette"])
    lines.append(f"        {swift_str(clip)}: Raw(")
    lines.append(f"            w: {v['w']}, h: {v['h']}, fps: {v['fps']}, box: [{', '.join(map(str, a0))}],")
    lines.append(f"            palette: [{palette}],")
    lines.append(f"            base: {swift_str(v['base'])},")
    lines.append("            deltas: [")
    for d in v["deltas"]:
        lines.append(f"                {swift_str(d)},")
    lines.append("            ]),")
lines += ["    ]", "}", ""]

os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out, "w") as f:
    f.write("\n".join(lines))
frames = sum(1 + len(v["deltas"]) for v in sprites.values())
print(f"{len(sprites)} 套动画，{frames} 帧 → {out}")
