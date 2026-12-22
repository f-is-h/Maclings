# 把 Website/site/pets 里的精灵图切成两只并排的动图（奶油色背景），存到 docs/media/
# 注意：docs/media/ 里现在用的是透明背景的版本，不是这个脚本的直接输出；重跑会覆盖它们
import json, math, re, subprocess, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PETS = ROOT + "/Website/site/pets"
OUT = ROOT + "/docs/media"
FF = "/opt/homebrew/bin/ffmpeg"
BG = "0xFCF5E6"
CW, CH = 320, 400   # 每格像素

def meta(pet):
    d = json.load(open(f"{PETS}/{pet}/pet.json"))
    return {a["name"]: a for a in d["anims"]}

META = {p: meta(p) for p in ("claude", "codex")}

def frames_chain(pet, anim, total, flip=False, crop=None):
    """一只宠物一段动画的滤镜链：切帧、截掉空格、补到 total 帧（停在最后一帧）"""
    a = META[pet][anim]
    rows = math.ceil(a["frames"] / a["cols"])
    f = f"untile={a['cols']}x{rows},trim=end_frame={a['frames']},setpts=N/({a['fps']}*TB)"
    if total > a["frames"]:
        f += f",tpad=stop_mode=clone:stop={total - a['frames']}"
    if crop:
        f += f",crop={crop}"
    if flip:
        f += ",hflip"
    return f

def bbox(pet, anim):
    """所有帧不透明像素的并集外框（单格坐标）"""
    a = META[pet][anim]
    rows = math.ceil(a["frames"] / a["cols"])
    vf = f"untile={a['cols']}x{rows},trim=end_frame={a['frames']},alphaextract,bbox=min_val=8"
    r = subprocess.run([FF, "-hide_banner", "-i", f"{PETS}/{pet}/anims/{anim}.png", "-vf", vf, "-f", "null", "-"],
                       capture_output=True, text=True)
    xs0, ys0, xs1, ys1 = [], [], [], []
    for m in re.finditer(r"x1:(\d+) x2:(\d+) y1:(\d+) y2:(\d+)", r.stderr):
        x1, x2, y1, y2 = map(int, m.groups())
        xs0.append(x1); xs1.append(x2); ys0.append(y1); ys1.append(y2)
    if not xs0:
        return (0, 0, CW - 1, CH - 1)
    return (min(xs0), min(ys0), max(xs1), max(ys1))

def make_pair(name, anim_l, anim_r=None, flip_right=True, pad=24, scale=2.0, fps=None):
    """左 Clawd、右 Codex（右边翻转成面对面）"""
    anim_r = anim_r or anim_l
    al, ar = META["claude"][anim_l], META["codex"][anim_r]
    total = max(al["frames"], ar["frames"])
    rate = fps or al["fps"]
    # 两只用同一个竖直范围，脚底对齐
    bl, br = bbox("claude", anim_l), bbox("codex", anim_r)
    y0 = max(0, min(bl[1], br[1]) - pad)
    y1 = min(CH - 1, max(bl[3], br[3]) + pad)
    h = y1 - y0 + 1
    def hcrop(b):
        x0 = max(0, b[0] - pad); x1 = min(CW - 1, b[2] + pad)
        return x0, x1 - x0 + 1
    lx, lw = hcrop(bl)
    rx, rw = hcrop(br)
    h -= h % 2
    lw -= lw % 2; rw -= rw % 2
    W = lw + rw
    sw, sh = int(W * scale) // 2 * 2, int(h * scale) // 2 * 2
    # Codex 脸上的提示符和胸前标志不能镜像，所以 Codex 放左边不翻，Clawd 放右边翻过来，面对面
    fl = frames_chain("claude", anim_l, total, flip=flip_right, crop=f"{lw}:{h}:{lx}:{y0}")
    fr = frames_chain("codex", anim_r, total, crop=f"{rw}:{h}:{rx}:{y0}")
    graph = (
        f"[0:v]{fl}[l];[1:v]{fr}[r];[r][l]hstack=2,format=rgba[fg];"
        f"color=c={BG}:s={W}x{h}:r={rate}:d={total / rate:.4f}[bg];[bg][fg]overlay=format=auto,"
        f"scale={sw}:{sh}:flags=neighbor,split[a][b];"
        f"[a]palettegen=max_colors=64:reserve_transparent=0:stats_mode=full[p];[b][p]paletteuse=dither=none"
    )
    out = f"{OUT}/{name}.gif"
    cmd = [FF, "-v", "error", "-y",
           "-i", f"{PETS}/claude/anims/{anim_l}.png",
           "-i", f"{PETS}/codex/anims/{anim_r}.png",
           "-filter_complex", graph, "-r", str(rate), "-frames:v", str(total), "-loop", "0", out]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode:
        print(name, "FAILED", r.stderr[-2000:]); return
    print(f"{name}: {sw}x{sh} frames={total} fps={rate} size={os.path.getsize(out)//1024}KB")

JOBS = {
    "hello":     ("gesture.wave",),
    "walk":      ("walk",),
    "sleep":     ("sleep",),
    "parachute": ("parachute",),
    "dragged":   ("dragged",),
    "climb":     ("climb",),
    "sit-edge":  ("sitEdge",),
    "hang":      ("hang",),
    "dizzy":     ("dizzy",),
    "eat":       ("gesture.eat",),
    "peek":      ("peekOver",),
    "laptop":    ("gesture.laptop",),
}

only = sys.argv[1:]
for name, args in JOBS.items():
    if only and name not in only:
        continue
    make_pair(name, *args)
