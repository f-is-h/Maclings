#!/usr/bin/env python3
# 从 App 的菜单栏图标帧导出网站标签页图标用的帧：Website/site/menuicon-frames.js
# 用法：python3 scripts/website-menuicon.py（改了 scripts/menubar-icon.py 并重新生成 MenuBarIconFrames.swift 之后跑）
import re, json, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(ROOT, 'Sources/Maclings/UI/MenuBarIconFrames.swift'), encoding='utf-8').read()
frames = dict(re.findall(r'^\s*"([\w-]+)": "([0-9]+)",?$', src, re.M))
anims = {}
for name, body in re.findall(r'^\s*"([\w-]+)": \[(\(.*\))\],?$', src, re.M):
    anims[name] = [[n, float(s)] for n, s in re.findall(r'\("([\w-]+)", ([0-9.]+)\)', body)]
assert len(frames) > 80 and len(anims) == 12, (len(frames), len(anims))
for v in frames.values(): assert len(v) == 24 * 18
out = ('/* 生成文件，不要手改：python3 scripts/website-menuicon.py。帧取自 App 的 Sources/Maclings/UI/MenuBarIconFrames.swift（菜单栏图标方案 H）。\n'
       ' * 每帧 24×18 格，一个字符一格：0 透明，1–9 不透明度。anims：每种状态的短动画 [帧, 秒]，最后一项是静止帧。 */\n'
       'window.MacMenuIcon = ' + json.dumps({'w': 24, 'h': 18, 'frames': frames, 'anims': anims}, separators=(',', ':')) + ';\n')
open(os.path.join(ROOT, 'Website/site/menuicon-frames.js'), 'w', encoding='utf-8').write(out)
print(len(frames), len(anims), len(out))
