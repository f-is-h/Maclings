# 从动作片里截片段：裁掉标题栏和名字标签，两只的画面拼在一起，背景换成奶油色
import subprocess, os, sys
FF = "/opt/homebrew/bin/ffmpeg"
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = ROOT + "/build/reel/maclings-reel.mp4"
OUT = ROOT + "/docs/media"

Y0, Y1 = 230, 640          # 场景区（地面在 y=600，打架的烟尘会盖过地面）
LX, RX, W = 100, 860, 620  # 左右两半各取一块
GROUND = 600 - 230         # 地面线在裁剪后的位置

def clip(name, start, dur, top=230, fps=10, scale=0.65, sim=0.012):
    Y0 = top; GROUND = 600 - top
    h = Y1 - Y0
    tw, th = int(W * 2 * scale) // 2 * 2, int(h * scale) // 2 * 2
    graph = (
        f"[0:v]fps={fps},split[a][b];"
        f"[a]crop={W}:{h}:{LX}:{Y0}[l];[b]crop={W}:{h}:{RX}:{Y0}[r];"
        # 背景灰和地面灰各抠一次，两张透明度相乘再贴回去（连着两个 colorkey 会互相覆盖透明度）
        f"[l][r]hstack=2,format=rgba,split=3[s1][s2][s3];"
        f"[s1]colorkey=0xF4F4F4:{sim}:0,alphaextract[a1];[s2]colorkey=0xE1E1E1:{sim}:0,alphaextract[a2];"
        f"[a1][a2]blend=all_mode=multiply[al];[s3][al]alphamerge[fg];"
        f"color=c=0xFCF5E6:s={W*2}x{h}:r={fps},"
        f"drawbox=x=0:y={GROUND}:w={W*2}:h={h-GROUND}:color=0xF4E9D3:t=fill,"
        f"drawbox=x=0:y={GROUND}:w={W*2}:h=4:color=0xE6D6B8:t=fill[bg];"
        f"[bg][fg]overlay=shortest=1,scale={tw}:{th}:flags=neighbor,split[c][d];"
        f"[c]palettegen=max_colors=96:stats_mode=diff[p];[d][p]paletteuse=dither=none:diff_mode=rectangle"
    )
    out = f"{OUT}/{name}.gif"
    r = subprocess.run([FF, "-v", "error", "-y", "-ss", str(start), "-t", str(dur), "-i", SRC,
                        "-filter_complex", graph, "-loop", "0", out], capture_output=True, text=True)
    if r.returncode:
        print(name, "FAILED", r.stderr[-1500:]); return
    print(f"{name}: {tw}x{th} {dur}s@{fps} size={os.path.getsize(out)//1024}KB")

CLIPS = {
    "argue":   (285.0, 5.4),
    "snowman": (229.5, 9.4, 320),
}
only = sys.argv[1:]
for n, args in CLIPS.items():
    if not only or n in only:
        clip(n, *args)
