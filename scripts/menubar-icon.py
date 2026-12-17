#!/usr/bin/env python3
"""菜单栏图标候选方案样张（只出图，不改 App 代码）。

单色模板图：像素只有不透明黑色和全透明。1 格 = 1pt，@1x 一格 1px，@2x 是 @1x 的最近邻 ×2。
画布统一 18pt 高。Clawd 照 ClawdParts 的比例（身体 16×12，眼 2×2 在 x=2/12、y=2，手在 y=4，腿 2×4）。
Codex 的云朵脑袋照 CodexRenderer.headPath 的轮廓手工落格（顶上两个鼓包、两侧鼓出、屏幕偏右、>_ 脸）。

运行：python3 scripts/menubar-icon.py
App 用的是方案 H：导出 Sources/Maclings/UI/MenuBarIconFrames.swift（生成文件）。A–G 是落选方案，留着只为对比页能重新生成。
输出：A/ … H/ 下的 <名字>.png 与 <名字>@2x.png，以及对比页 index.html（D–H 的动画帧内嵌，file:// 也能播）
E/F/G/H 是两只都出场的动态方案；半透明像素只用在 E 的“开会/锁屏”帧和 H 的“安静”状态。
H 是动作联动版：6 种状态 × 两只，状态变化时播一小段再停住（页面里的播放器只播一遍，不循环）。
"""
import base64
import json
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'build', 'menubar')   # 样张和对比页（不入库）
H = 18


# ---------------------------------------------------------------- 画布

class G:
    def __init__(self, w, h=H):
        self.w, self.h = w, h
        self.px = [[0] * w for _ in range(h)]

    def put(self, x, y, v=1):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[y][x] = v

    def rect(self, x, y, w, h, v=1):
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                self.put(xx, yy, v)

    def pat(self, rows, x, y):
        """字符画：# 填，o 挖空，其余不动"""
        for dy, row in enumerate(rows):
            for dx, ch in enumerate(row):
                if ch == '#':
                    self.put(x + dx, y + dy, 1)
                elif ch == 'o':
                    self.put(x + dx, y + dy, 0)

    def ascii(self):
        return '\n'.join(''.join('#' if v == 1 else ('+' if v else '.') for v in r) for r in self.px)

    def dim(self, a=0.5):
        """整张变半透明（模板图里系统按 alpha 画成灰）"""
        self.px = [[v * a for v in r] for r in self.px]


class Sprite(G):
    """单独一层：记下自己画过（含挖空）的格子，合成时整块盖到底图上"""
    def __init__(self, w, h=H):
        super().__init__(w, h)
        self.mask = [[False] * w for _ in range(h)]

    def put(self, x, y, v=1):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[y][x] = v
            self.mask[y][x] = True


def layer(dst, draw, halo=False):
    """draw(sprite) 画一层再合成到 dst。halo=True：先在底图上把这一层外扩 1 格挖空，前后两只叠着也分得开"""
    s = Sprite(dst.w, dst.h)
    draw(s)
    cells = [(x, y) for y in range(s.h) for x in range(s.w) if s.mask[y][x]]
    if halo:
        for (x, y) in cells:
            for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
                dst.put(x + dx, y + dy, 0)
    for (x, y) in cells:
        dst.px[y][x] = s.px[y][x]


def png(path, g, scale):
    w, h = g.w * scale, g.h * scale
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        row = g.px[y // scale]
        for x in range(w):
            raw += bytes((0, 0, 0, int(round(255 * row[x // scale]))))

    def chunk(t, d):
        c = struct.pack('>I', len(d)) + t + d
        return c + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)

    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
    data += chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(data)


REG = {}  # (组, 名字) -> 宽（pt）


def save(group, name, g):
    REG[(group, name)] = g.w
    d = os.path.join(OUT, group)
    os.makedirs(d, exist_ok=True)
    png(os.path.join(d, name + '.png'), g, 1)
    png(os.path.join(d, name + '@2x.png'), g, 2)
    print(f'== {group}/{name}  {g.w}x{g.h}pt')
    print(g.ascii())


# ---------------------------------------------------------------- Clawd 部件

EYE = {  # 相对 2×2 眼睛左上角挖空的像素，照 ClawdParts.eye
    'open': lambda l: [(0, 0), (1, 0), (0, 1), (1, 1)],
    'tall': lambda l: [(0, -1), (1, -1), (0, 0), (1, 0), (0, 1), (1, 1)],
    'closed': lambda l: [(-1, 0), (2, 0), (0, 1), (1, 1)],
    'flat': lambda l: [((-1 if l else 0) + i, 1) for i in range(3)],
    'squeeze': lambda l: ([(-1, -1), (0, 0), (1, 0), (-1, 1)] if l else [(2, -1), (0, 0), (1, 0), (2, 1)]),
}


def clawd(g, x, y, w=16, h=12, eyes='open', eyes_r=None, look=(0, 0), ex=(2, 12), ey=2,
          arm_l=(4, 4, 3), arm_r=(4, 4, 3)):
    """身体左上角 (x, y)。arm_* = (相对身体顶的 y, 宽, 高)，None 不画；宽为负表示竖着举起"""
    g.rect(x, y, w, h)
    for side, a in ((-1, arm_l), (1, arm_r)):
        if a is None:
            continue
        ay, aw, ah = a
        ax = x - aw if side < 0 else x + w
        g.rect(ax, y + ay, aw, ah)
    for i, e in enumerate([eyes, eyes_r or eyes]):
        for (dx, dy) in EYE[e](i == 0):
            g.put(x + ex[i] + look[0] + dx, y + ey + look[1] + dy, 0)


# ---------------------------------------------------------------- Codex 脑袋（15×12，手工落格）
# 对照 headPath：圆角方块 + 顶上鼓包（两个大的夹一个小的，小的在 16pt 下并进缝里）+ 两侧鼓出 + 下巴两侧鼓包。
# 屏幕偏右（参考坐标 60…146），脸是 >_：> 在左，_ 在右下。o 是屏幕（挖空），# 是脑袋和脸。

CODEX_HEAD = [
    '...####.####...',
    '..###########..',
    '.#############.',
    '.#############.',
    '#####ooooooo###',
    '####o#ooooooo##',
    '####oo#oooooo##',
    '####o#ooo##oo##',
    '#####ooooooo###',
    '.#############.',
    '.#############.',
    '..###########..',
]

CODEX_HEAD_HAPPY = [  # ^^ 脸
    '...####.####...',
    '..###########..',
    '.#############.',
    '.#############.',
    '#####ooooooo###',
    '####ooooooooo##',
    '####o#ooo#ooo##',
    '#####o#o#o#oo##',
    '#####ooooooo###',
    '.#############.',
    '.#############.',
    '..###########..',
]


# ---------------------------------------------------------------- 方案 A：探头偷看

def scheme_a():
    # A1：头从底边冒出来，两侧小手扒着；上面空出来的地方留给 D 的 z 和 !
    g = G(24)
    clawd(g, 4, 8)
    save('A', 'A1-peek', g)

    # A2：自带一条台面（底边横线），头从台面后面冒出来，小手扒在台面上
    g = G(24)
    g.rect(0, 16, 24, 2)              # 台面
    clawd(g, 4, 6, arm_l=None, arm_r=None, ey=3)
    g.rect(4, 15, 16, 3, 0)
    g.rect(0, 16, 24, 2)
    g.rect(4, 15, 16, 1, 0)           # 头和台面之间留 1 格缝
    g.rect(0, 13, 4, 3)               # 左手扒在台面上
    g.rect(20, 13, 4, 3)              # 右手
    g.rect(4, 13, 1, 2, 0)            # 手和头之间也留缝
    g.rect(19, 13, 1, 2, 0)
    save('A', 'A2-ledge', g)

    # A3：极简，只露一截方脑袋，眼睛瞪大（2×3）往旁边瞄，不带手
    g = G(16)
    clawd(g, 0, 9, ey=3, eyes='tall', look=(-1, 0), arm_l=None, arm_r=None)
    save('A', 'A3-wide', g)

    # A4（对照）：不探头，整只 Clawd 站着（身体 + 手 + 四条腿），轮廓最大
    g = G(24)
    clawd(g, 4, 1)
    for lx in (0, 4, 10, 14):
        g.rect(4 + lx, 13, 2, 4)
    save('A', 'A4-full', g)


# ---------------------------------------------------------------- 方案 B：两指相触

SPARK8 = ['...##...',
          '...##...',
          '..####..',
          '########',
          '########',
          '..####..',
          '...##...',
          '...##...']

SPARK5 = ['..#..',
          '.###.',
          '#####',
          '.###.',
          '..#..']


def scheme_b():
    # B1：横向，左 Clawd 方块手臂 + 方块指头，右 Codex 圆拳伸食指，中间光点
    g = G(30)
    g.rect(0, 7, 6, 4)                # Clawd 的方块手臂（从画外伸进来）
    g.rect(6, 8, 3, 2)                # 方块指头
    g.pat(SPARK8, 11, 5)              # 光点（两侧各空 2 格）
    g.rect(21, 8, 3, 2)               # Codex 食指
    g.pat(['.####.',
           '######',
           '######',
           '######',
           '######',
           '.####.'], 23, 6)          # Codex 圆拳
    g.pat(['.#',
           '##',
           '##',
           '.#'], 28, 7)              # Codex 圆管手臂（从画外伸进来）
    save('B', 'B1-touch', g)

    # B2：斜着，照应用图标的构图：Clawd 从左下阶梯状伸上来，Codex 从右上斜着伸下来
    g = G(24)
    g.pat(['......###',
           '...######',
           '.######..',
           '#####....',
           '####.....',
           '###......',
           '##.......'], 0, 11)       # Clawd：阶梯手臂（方块台阶），指头在 (6..8, 11)
    g.pat(SPARK5, 9, 7)               # 光点，中心 (11, 9)，四周都空 1 格以上
    g.pat(['......###',
           '....#####',
           '.#######.',
           '#####....',
           '#####....',
           '#####....',
           '.###.....'], 15, 0)       # Codex：圆管手臂 + 圆拳（5×5）
    g.rect(13, 6, 2, 1)               # 食指指向光点
    save('B', 'B2-diagonal', g)


# ---------------------------------------------------------------- 方案 C：两只并排

def scheme_c():
    # C1：原尺寸，Clawd（带手和腿）+ Codex 云朵脑袋，底部对齐
    g = G(39)
    clawd(g, 4, 2, arm_l=(4, 4, 3), arm_r=(4, 3, 3))
    for lx in (0, 4, 10, 14):
        g.rect(4 + lx, 14, 2, 4)
    g.pat(CODEX_HEAD, 24, 4)
    g.rect(27, 16, 2, 2)              # Codex 的小身子露一截
    g.rect(32, 16, 2, 2)
    save('C', 'C1-side', g)

    # C2：紧凑，只要两个头：Clawd 身体（不带手）+ Codex 脑袋，中间空 1 格
    g = G(32)
    clawd(g, 0, 3, arm_l=None, arm_r=None)
    for lx in (0, 4, 10, 14):
        g.rect(lx, 15, 2, 3)
    g.pat(CODEX_HEAD_HAPPY, 17, 4)
    save('C', 'C2-heads', g)

    # C3：叠在一起，Codex 躲在 Clawd 背后探出半个头，用 1 格镂空分开（最窄）
    g = G(28)
    g.pat(CODEX_HEAD, 13, 1)
    g.rect(0, 4, 17, 14, 0)           # Clawd 外圈（上边、右边）挖 1 格
    clawd(g, 0, 5, arm_l=None, arm_r=None)
    g.rect(0, 17, 16, 1, 0)           # 最下面一行做成腿缝
    for lx in (0, 4, 10, 14):
        g.rect(lx, 17, 2, 1)
    save('C', 'C3-overlap', g)


# ---------------------------------------------------------------- 方案 D：会动的图标（以 A1 为底）

Z4 = ['####',
      '..#.',
      '.#..',
      '####']

Z3 = ['###',
      '..#',
      '.#.',
      '###']


def d_frame(eyes='open', look=(0, 0), dy=0, extra=None, arm_l=(4, 4, 3), arm_r=(4, 4, 3)):
    g = G(24)
    clawd(g, 4, 8 + dy, eyes=eyes, look=look, arm_l=arm_l, arm_r=arm_r)
    if extra:
        extra(g)
    return g


def scheme_d():
    frames = {}
    frames['awake'] = d_frame()
    frames['blink'] = d_frame(eyes='flat')
    frames['look-l'] = d_frame(look=(-1, 0))
    frames['look-r'] = d_frame(look=(1, 0))

    # 睡着：闭眼（◡），身子沉下去 1 格，手垂下来，头顶飘 z
    def z1(g):
        g.pat(Z3, 17, 3)

    def z2(g):
        g.pat(Z3, 15, 4)
        g.pat(Z4, 19, 0)
    frames['sleep-1'] = d_frame(eyes='closed', dy=1, extra=z1, arm_l=(5, 4, 3), arm_r=(5, 4, 3))
    frames['sleep-2'] = d_frame(eyes='closed', dy=1, extra=z2, arm_l=(5, 4, 3), arm_r=(5, 4, 3))

    # 闹腾：一蹦一蹦，眼睛乱转，左右手轮流举起来，头顶冒 !
    def bang(g):
        g.rect(11, 0, 2, 3)
        g.rect(11, 4, 2, 1)

    def arm_up_l(g, y):
        g.rect(1, y - 3, 3, 5)

    def arm_up_r(g, y):
        g.rect(20, y - 3, 3, 5)
    frames['wild-1'] = d_frame(look=(-1, -1), dy=-1, arm_l=None, extra=lambda g: arm_up_l(g, 7))
    frames['wild-2'] = d_frame(eyes='squeeze', extra=bang)
    frames['wild-3'] = d_frame(look=(1, -1), dy=-1, arm_r=None, extra=lambda g: arm_up_r(g, 7))
    frames['wild-4'] = d_frame(eyes='tall', extra=bang)
    for k, g in frames.items():
        save('D', k, g)


# ---------------------------------------------------------------- Codex：可换脸的画法（动态方案用）
# 脑袋轮廓只留屏幕（o），脸另外按像素点上去，方便眨眼（光标熄灭）、张望（整张脸平移 1 格）、换表情。

CX_BIG = [  # 15×12，与 CODEX_HEAD 同轮廓
    '...####.####...',
    '..###########..',
    '.#############.',
    '.#############.',
    '#####ooooooo###',
    '####ooooooooo##',
    '####ooooooooo##',
    '####ooooooooo##',
    '#####ooooooo###',
    '.#############.',
    '.#############.',
    '..###########..',
]
CX_MINI = [  # 13×10，叠罗汉时骑在 Clawd 头上用
    '...###.###...',
    '..#########..',
    '.###########.',
    '###ooooooo###',
    '##ooooooooo##',
    '##ooooooooo##',
    '##ooooooooo##',
    '###ooooooo###',
    '.###########.',
    '..#########..',
]
CX_FACE = {
    'big': {
        '>_': [(5, 5), (6, 6), (5, 7), (9, 7), (10, 7)],
        '>': [(5, 5), (6, 6), (5, 7)],                               # 光标灭 = 眨眼
        '^^': [(4, 7), (5, 6), (6, 7), (8, 7), (9, 6), (10, 7)],
        '--': [(5, 6), (6, 6), (9, 6), (10, 6)],                     # 闭眼
        '><': [(5, 5), (6, 6), (5, 7), (10, 5), (9, 6), (10, 7)],    # 急了
    },
    'mini': {
        '>_': [(3, 4), (4, 5), (3, 6), (7, 6), (8, 6)],
        '>': [(3, 4), (4, 5), (3, 6)],
        '^^': [(3, 5), (4, 4), (5, 5), (7, 5), (8, 4), (9, 5)],
        '--': [(3, 5), (4, 5), (7, 5), (8, 5)],
    },
}


def codex(g, x, y, face='>_', look=(0, 0), mini=False, feet=False):
    g.pat(CX_MINI if mini else CX_BIG, x, y)
    for fx, fy in CX_FACE['mini' if mini else 'big'][face]:
        g.put(x + fx + look[0], y + fy + look[1], 1)
    if feet and mini:                 # 两只小脚踩在下面那只头顶
        g.rect(x + 3, y + 10, 2, 1)
        g.rect(x + 8, y + 10, 2, 1)


def bang(g, x=11):
    g.rect(x, 0, 2, 3)
    g.rect(x, 4, 2, 1)


def zz(g, small=None, big=None):
    if small:
        g.pat(Z3, *small)
    if big:
        g.pat(Z4, *big)


# ---------------------------------------------------------------- 方案 E：轮流值班（24×18）
# 两只都从底边“探头”：Clawd 身体 16×12 + 两侧手（顶在 y=6），Codex 大头 15×12（x=5，顶在 y=6）。
# 换班：一只往下缩 3 格一帧、缩没了空一拍，另一只往上冒 3 格一帧，最后多冒 1 格再落回（弹一下）。

EW = 24


def e_k(eyes='open', look=(0, 0), dy=0, arm_l=(4, 4, 3), arm_r=(4, 4, 3), extra=None, dim=False):
    g = G(EW)
    clawd(g, 4, 6 + dy, eyes=eyes, look=look, arm_l=arm_l, arm_r=arm_r)
    if extra:
        extra(g)
    if dim:
        g.dim()
    return g


def e_x(face='>_', look=(0, 0), dy=0, extra=None, dim=False):
    g = G(EW)
    codex(g, 5, 6 + dy, face=face, look=look)
    if extra:
        extra(g)
    if dim:
        g.dim()
    return g


def scheme_e():
    f = {}
    # Clawd 值班
    f['k-awake'] = e_k()
    f['k-blink'] = e_k(eyes='flat')
    f['k-look-l'] = e_k(look=(-1, 0))
    f['k-look-r'] = e_k(look=(1, 0))
    for i, dy in enumerate((3, 6, 9), 1):
        f[f'k-dy{dy}'] = e_k(dy=dy)
    f['k-pop'] = e_k(dy=-1)
    f['empty'] = G(EW)
    # Codex 值班：眨眼 = 光标灭
    f['x-awake'] = e_x()
    f['x-blink'] = e_x(face='>')
    f['x-look-l'] = e_x(look=(-1, 0))
    f['x-look-r'] = e_x(look=(1, 0))
    for dy in (3, 6, 9):
        f[f'x-dy{dy}'] = e_x(dy=dy)
    f['x-pop'] = e_x(dy=-1)

    # 状态联动：睡着 / 吵架 / 开会·锁屏
    sleep_arm = (5, 4, 3)
    f['k-sleep-1'] = e_k(eyes='closed', dy=1, arm_l=sleep_arm, arm_r=sleep_arm, extra=lambda g: zz(g, small=(17, 2)))
    f['k-sleep-2'] = e_k(eyes='closed', dy=1, arm_l=sleep_arm, arm_r=sleep_arm,
                         extra=lambda g: zz(g, small=(15, 2), big=(19, 0)))
    f['k-fight-1'] = e_k(eyes='squeeze', extra=bang)
    f['k-fight-2'] = e_k(look=(-1, -1), dy=-1, arm_l=None, extra=lambda g: g.rect(1, 2, 3, 5))
    f['k-away'] = e_k(eyes='closed', dy=1, arm_l=sleep_arm, arm_r=sleep_arm, dim=True)
    f['x-sleep-1'] = e_x(face='--', dy=1, extra=lambda g: zz(g, small=(17, 2)))
    f['x-sleep-2'] = e_x(face='--', dy=1, extra=lambda g: zz(g, small=(15, 2), big=(19, 0)))
    f['x-fight-1'] = e_x(face='><', extra=bang)
    f['x-fight-2'] = e_x(face='><', look=(0, -1), dy=-1)
    f['x-away'] = e_x(face='--', dy=1, dim=True)
    for k, g in f.items():
        save('E', k, g)


def swap(a, b):
    """a 缩回去，b 冒上来"""
    return ([(f'{a}-dy3', 90), (f'{a}-dy6', 90), (f'{a}-dy9', 90), ('empty', 260),
             (f'{b}-dy9', 90), (f'{b}-dy6', 90), (f'{b}-dy3', 90), (f'{b}-pop', 110)])


E_LOOP = ([('k-awake', 1600), ('k-blink', 140), ('k-awake', 900), ('k-look-l', 650), ('k-look-r', 650),
           ('k-awake', 800), ('k-blink', 140), ('k-awake', 700)]
          + swap('k', 'x')
          + [('x-awake', 1300), ('x-blink', 450), ('x-awake', 450), ('x-blink', 450), ('x-awake', 800),
             ('x-look-l', 650), ('x-look-r', 650), ('x-awake', 900)]
          + swap('x', 'k'))

E_STATUS = ([('k-sleep-1', 700), ('k-sleep-2', 700)] * 3 + [('k-fight-1', 170), ('k-fight-2', 170)] * 5
            + [('k-away', 2000)]
            + [('x-sleep-1', 700), ('x-sleep-2', 700)] * 3 + [('x-fight-1', 170), ('x-fight-2', 170)] * 5
            + [('x-away', 2000)])


# ---------------------------------------------------------------- 方案 F：叠罗汉（24×18，叠着时只占中间 20）
# 叠着：Codex 小头（13×10）踩两只小脚站在 Clawd 头顶；Clawd 只露上半截身子（顶在 y=11）和 2 格宽的小手。
# 睡觉：Codex 从右边滑下来，靠在 Clawd 右肩（叠在前面，外扩 1 格挖空隔开），Clawd 坐高一点露出眼睛。

FW = 24


def f_stack(k_eyes='open', k_look=(0, 0), x_face='>_', x_look=(0, 0)):
    g = G(FW)
    clawd(g, 4, 11, eyes=k_eyes, look=k_look, arm_l=(4, 2, 3), arm_r=(4, 2, 3))
    codex(g, 5, 0, face=x_face, look=x_look, mini=True, feet=True)
    return g


def f_pair(kx, ky, xx, xy, k_eyes='open', x_face='>_', extra=None, arms=None):
    g = G(FW)
    clawd(g, kx, ky, eyes=k_eyes, arm_l=arms, arm_r=arms)
    layer(g, lambda s: codex(s, xx, xy, face=x_face, mini=True), halo=True)
    if extra:
        extra(g)
    return g


def scheme_f():
    f = {}
    f['stack'] = f_stack()
    f['stack-blink'] = f_stack(k_eyes='flat')                         # Clawd 眨眼
    f['stack-cursor'] = f_stack(x_face='>')                           # Codex 眨眼（光标灭）
    f['stack-lr'] = f_stack(k_look=(-1, 0), x_look=(1, 0))           # 各看一边
    f['stack-rl'] = f_stack(k_look=(1, 0), x_look=(-1, 0))
    f['stack-each'] = f_stack(k_look=(0, -1), x_face='^^')            # 下面的抬眼看，上面的笑
    f['stack-yawn'] = f_stack(k_eyes='flat', x_face='--')             # 困了
    # 滑下来：先往右挪到肩膀边上悬着，再落到右下方（中途右边出画几格），Clawd 同时往左上坐起来
    # 靠着：16+1+13 塞不进 24，所以 Clawd 往左出画 4 格（只丢掉左眼那一侧），Codex 整只留在画布里，
    # 叠在 Clawd 右边、外扩 1 格挖空；Clawd 的右眼留在挖空外面。
    f['slide-1'] = f_pair(4, 11, 11, 0, k_eyes='flat', x_face='--', arms=(4, 2, 3))
    f['slide-2'] = f_pair(0, 9, 11, 4, k_eyes='flat', x_face='--')
    nap = (-4, 7, 11, 8)
    f['nap'] = f_pair(*nap, k_eyes='closed', x_face='--')
    f['nap-z1'] = f_pair(*nap, k_eyes='closed', x_face='--', extra=lambda g: zz(g, small=(15, 3)))
    f['nap-z2'] = f_pair(*nap, k_eyes='closed', x_face='--', extra=lambda g: zz(g, small=(14, 3), big=(18, 0)))
    f['wake'] = f_pair(*nap)
    f['climb-2'] = f_pair(0, 9, 11, 4)
    f['climb-1'] = f_pair(4, 11, 11, 0, arms=(4, 2, 3))
    for k, g in f.items():
        save('F', k, g)


F_LOOP = ([('stack', 1500), ('stack-blink', 140), ('stack', 700), ('stack-cursor', 400), ('stack', 400),
           ('stack-cursor', 400), ('stack', 700), ('stack-lr', 700), ('stack-rl', 700), ('stack', 500),
           ('stack-each', 1000), ('stack', 900), ('stack-blink', 140), ('stack', 600),
           ('stack-yawn', 1000), ('slide-1', 150), ('slide-2', 150), ('nap', 700)]
          + [('nap-z1', 700), ('nap-z2', 700)] * 4
          + [('nap', 500), ('wake', 700), ('climb-2', 150), ('climb-1', 150)])


# ---------------------------------------------------------------- 方案 G：抢位置（24×18）
# 两只都从底边探头，顶在 y=6。推的时候两只贴着（中间 1 格缝）一起平移，被推的那只收起手、被挤出画外。
# 试过让推的一只叠在前面、外扩 1 格挖空隔开，18pt 下糊成一团，所以改成始终不重叠。

GW = 24


def g_frame(kx=None, xx=None, k_eyes='open', k_look=(0, 0), x_face='>_', x_look=(0, 0), arms=True):
    g = G(GW)
    if kx is not None:
        a = (4, 4, 3) if arms else None
        clawd(g, kx, 6, eyes=k_eyes, look=k_look, arm_l=a, arm_r=a if arms != 'l' else None)
    if xx is not None:
        codex(g, xx, 6, face=x_face, look=x_look)
    return g


def scheme_g():
    # 两只从不重叠：推的时候中间始终留 1 格缝（Codex.x = Clawd.x + 17），靠一起平移表达“挤”
    f = {}
    f['k-idle'] = g_frame(kx=4)
    f['k-blink'] = g_frame(kx=4, k_eyes='flat')
    # Codex 用肩膀把 Clawd 顶开 3 格、收起右手，露出 6 格宽的半边脑袋（鼓包缺口 + 屏幕边上的 >）
    f['x-peek'] = g_frame(kx=1, xx=18, arms='l', x_look=(-1, 0))
    f['k-notice'] = g_frame(kx=1, xx=18, arms='l', k_look=(1, 0), x_look=(-1, 0))   # Clawd 斜眼看过去
    for i, kx in enumerate((-2, -5, -9, -13), 1):
        f[f'x-push-{i}'] = g_frame(kx=kx, xx=kx + 17, arms=False, k_eyes='squeeze', x_look=(-1, 0))
    f['x-win'] = g_frame(xx=5, x_face='^^')
    f['x-idle'] = g_frame(xx=5)
    f['x-blink'] = g_frame(xx=5, x_face='>')
    f['k-peek'] = g_frame(kx=-13, xx=5, arms=False)                    # Clawd 从左边露出一只眼
    f['x-notice'] = g_frame(kx=-13, xx=5, arms=False, x_look=(-1, 0))
    for i, kx in enumerate((-9, -5, -1, 3), 1):
        f[f'k-push-{i}'] = g_frame(kx=kx, xx=kx + 17, arms=False, k_look=(1, 0), x_face='><')
    f['k-win'] = g_frame(kx=4, k_eyes='closed')
    for k, g in f.items():
        save('G', k, g)


G_LOOP = ([('k-idle', 1500), ('k-blink', 140), ('k-idle', 900),
           ('x-peek', 800), ('k-notice', 700)]
          + [(f'x-push-{i}', 110) for i in range(1, 5)]
          + [('x-win', 900), ('x-idle', 1000), ('x-blink', 450), ('x-idle', 450), ('x-blink', 450), ('x-idle', 900),
             ('k-peek', 800), ('x-notice', 700)]
          + [(f'k-push-{i}', 110) for i in range(1, 5)]
          + [('k-win', 900)])


# ---------------------------------------------------------------- 方案 H：动作联动版（以 E 为底，24×18）
# 6 种简化状态，每种一段 2–4 帧的短动画，最后停在静止帧上。静止帧自己就要分得清：
# 平常 = 睁眼；睡觉 = 闭眼 + 下沉 1 格 + zZ；开心 = ^^ + 音符；生气 = >< + !；干活 = 低头 + 身前键盘；安静 = 闭眼 + 半透明。
# 换班帧也在这里生成：每只每种状态的静止帧整体下移 3/6/9 格、上移 1 格（弹），所以缩下去的那只保持原来的表情。

HW = 24
H_STATES = [('normal', '平常'), ('sleep', '睡觉'), ('happy', '开心'), ('angry', '生气'), ('work', '干活'), ('quiet', '安静')]
H_RANK = {'angry': 5, 'happy': 4, 'work': 3, 'normal': 2, 'sleep': 1, 'quiet': 0}   # 动静大小
H_PETS = [('k', 'Clawd'), ('x', 'Codex')]

EYE['happy'] = lambda l: [(0, 0), (1, 0), (-1, 1), (2, 1)]      # ^ ：中间两格在上，两角在下（和 closed 的 ◡ 反过来）

NOTE = ['.####',   # ♫ 两个音符连杠
        '.#..#',
        '.#..#',
        '##.##',
        '##.##']

def keyboard(g, x0=3, w=18):
    """身前一条键盘（最底下 3 行，中间一排键是镂空），外扩 1 格挖空，和后面的身体分开"""
    mid = ('#' + 'o#' * w)[:w - 1] + '#'
    layer(g, lambda s: s.pat(['#' * w, mid, '#' * w], x0, 15), halo=True)


def typing_arms(g, l_down, r_down, xs=(1, 20), w=3):
    """敲键盘的两只手：按下时手底贴住键盘顶（y=14），抬起时离开 1 格"""
    for x0, down in ((xs[0], l_down), (xs[1], r_down)):
        g.rect(x0, 12 if down else 11, w, 3)


def h_k(x=4, dy=0, eyes='open', look=(0, 0), arm_l=(4, 4, 3), arm_r=(4, 4, 3), extra=None, alpha=1.0, legs=False):
    g = G(HW)
    clawd(g, x, 6 + dy, eyes=eyes, look=look, arm_l=arm_l, arm_r=arm_r)
    if legs:                          # 蹦起来时露出四条小腿
        for lx in (0, 4, 10, 14):
            g.rect(x + lx, 6 + dy + 12, 2, 6)
    if extra:
        extra(g)
    if alpha < 1:
        g.dim(alpha)
    return g


def h_x(x=5, dy=0, face='>_', look=(0, 0), extra=None, alpha=1.0, feet=False):
    g = G(HW)
    codex(g, x, 6 + dy, face=face, look=look)
    if feet:                          # 蹦起来时露出两只小脚
        g.rect(x + 3, 6 + dy + 12, 2, 6)
        g.rect(x + 10, 6 + dy + 12, 2, 6)
    if extra:
        extra(g)
    if alpha < 1:
        g.dim(alpha)
    return g


def shifted(g, dy):
    """整张图上下平移 dy 格（正数往下），出画的部分丢掉"""
    s = G(g.w, g.h)
    for y in range(g.h):
        if 0 <= y - dy < g.h:
            s.px[y] = list(g.px[y - dy])
    return s


def h_frames():
    """返回 {名字: 图}、{宠物: {状态: [(帧, 毫秒), ...]}}（最后一项就是静止帧，毫秒为 0）"""
    f, anim = {}, {'k': {}, 'x': {}}
    note = lambda g: g.pat(NOTE, 1, 0)                          # 音符放左上：z 在右上、! 在正中，三种头顶符号位置也分开
    sleep_arm = (5, 4, 3)
    up_l = lambda g, top: g.rect(1, top - 4, 3, 5)               # 举起来的手（竖着）
    up_r = lambda g, top: g.rect(20, top - 4, 3, 5)

    # ---- Clawd
    k = {}
    k['normal'] = h_k()
    k['normal-blink'] = h_k(eyes='flat')
    k['normal-l'] = h_k(look=(-1, 0))
    k['normal-r'] = h_k(look=(1, 0))
    anim['k']['normal'] = [('normal-l', 420), ('normal-r', 420), ('normal', 260), ('normal-blink', 130), ('normal', 0)]

    k['sleep-1'] = h_k(eyes='flat')
    k['sleep-2'] = h_k(eyes='closed', dy=1, arm_l=sleep_arm, arm_r=sleep_arm, extra=lambda g: zz(g, small=(17, 2)))
    k['sleep'] = h_k(eyes='closed', dy=1, arm_l=sleep_arm, arm_r=sleep_arm,
                     extra=lambda g: zz(g, small=(15, 2), big=(19, 0)))
    anim['k']['sleep'] = [('sleep-1', 300), ('sleep-2', 500), ('sleep', 0)]

    k['happy-1'] = h_k(eyes='happy', dy=1, arm_l=sleep_arm, arm_r=sleep_arm)                  # 蹲一下
    k['happy-2'] = h_k(eyes='happy', dy=-3, arm_l=None, arm_r=None, legs=True,
                       extra=lambda g: (up_l(g, 3), up_r(g, 3)))                            # 蹦起来，两手举过头顶
    k['happy'] = h_k(eyes='happy', extra=note)
    anim['k']['happy'] = [('happy-1', 110), ('happy-2', 200), ('happy-1', 110), ('happy-2', 200), ('happy', 0)]

    k['angry-1'] = h_k(x=3, eyes='squeeze', extra=bang)                                     # 左右直跺
    k['angry-2'] = h_k(x=5, eyes='squeeze', extra=bang)
    k['angry'] = h_k(eyes='squeeze', extra=bang)
    anim['k']['angry'] = [('angry-1', 90), ('angry-2', 90), ('angry-1', 90), ('angry-2', 90), ('angry', 0)]

    def k_work(l_down, r_down):
        def ex(g):
            keyboard(g)
            typing_arms(g, l_down, r_down)
        return h_k(look=(0, 1), arm_l=None, arm_r=None, extra=ex)
    k['work-1'] = k_work(False, True)
    k['work-2'] = k_work(True, False)
    k['work'] = k_work(True, True)
    anim['k']['work'] = [('work-1', 140), ('work-2', 140), ('work-1', 140), ('work-2', 140), ('work', 0)]

    k['quiet-1'] = h_k(eyes='closed', alpha=0.9)
    k['quiet-2'] = h_k(eyes='closed', alpha=0.82)
    k['quiet'] = h_k(eyes='closed', alpha=0.75)
    anim['k']['quiet'] = [('quiet-1', 220), ('quiet-2', 220), ('quiet', 0)]

    # ---- Codex（没有手；干活时两侧冒出两只小手，和脑袋隔 1 格）
    x = {}
    x['normal'] = h_x()
    x['normal-blink'] = h_x(face='>')
    x['normal-l'] = h_x(look=(-1, 0))
    x['normal-r'] = h_x(look=(1, 0))
    anim['x']['normal'] = [('normal-l', 420), ('normal-r', 420), ('normal', 260), ('normal-blink', 130), ('normal', 0)]

    x['sleep-1'] = h_x(face='--')
    x['sleep-2'] = h_x(face='--', dy=1, extra=lambda g: zz(g, small=(17, 2)))
    x['sleep'] = h_x(face='--', dy=1, extra=lambda g: zz(g, small=(15, 2), big=(19, 0)))
    anim['x']['sleep'] = [('sleep-1', 300), ('sleep-2', 500), ('sleep', 0)]

    x['happy-1'] = h_x(face='^^', dy=1)
    x['happy-2'] = h_x(face='^^', dy=-3, feet=True)
    x['happy'] = h_x(face='^^', extra=note)
    anim['x']['happy'] = [('happy-1', 110), ('happy-2', 200), ('happy-1', 110), ('happy-2', 200), ('happy', 0)]

    x['angry-1'] = h_x(x=4, face='><', extra=bang)
    x['angry-2'] = h_x(x=6, face='><', extra=bang)
    x['angry'] = h_x(face='><', extra=bang)
    anim['x']['angry'] = [('angry-1', 90), ('angry-2', 90), ('angry-1', 90), ('angry-2', 90), ('angry', 0)]

    def x_work(l_down, r_down):
        def ex(g):
            keyboard(g, 3, 19)                      # 脑袋中线在 x=12，键盘和手跟着对齐
            typing_arms(g, l_down, r_down, xs=(2, 21), w=2)
        # 脑袋抬高 2 格，屏幕整个露在键盘上面；屏幕太矮，脸不往下挪（一挪 > 就粘到屏幕边上），低头靠手和键盘交代
        return h_x(dy=-2, extra=ex)
    x['work-1'] = x_work(False, True)
    x['work-2'] = x_work(True, False)
    x['work'] = x_work(True, True)
    anim['x']['work'] = [('work-1', 140), ('work-2', 140), ('work-1', 140), ('work-2', 140), ('work', 0)]

    x['quiet-1'] = h_x(face='--', alpha=0.9)
    x['quiet-2'] = h_x(face='--', alpha=0.82)
    x['quiet'] = h_x(face='--', alpha=0.75)
    anim['x']['quiet'] = [('quiet-1', 220), ('quiet-2', 220), ('quiet', 0)]

    for p, d in (('k', k), ('x', x)):
        for name, g in d.items():
            f[f'{p}-{name}'] = g
        for st, _ in H_STATES:                       # 换班用：静止帧整体平移
            for dy in (3, 6, 9):
                f[f'{p}-{st}-dn{dy}'] = shifted(d[st], dy)
            f[f'{p}-{st}-up1'] = shifted(d[st], -1)
    f['empty'] = G(HW)
    anim = {p: {st: [(f'{p}-{n}', ms) for n, ms in seq] for st, seq in a.items()} for p, a in anim.items()}
    return f, anim


H_ANIM = {}

H_DESC = ('以 E 的“轮流值班”为底：格子里平时只站一只，从底边探头。宠物在桌面上做什么，图标就归到 6 种简化状态之一：'
          '平常（睁眼）、睡觉（闭眼、沉下 1 格、zZ）、开心（^^、音符）、生气（&gt;&lt;、!）、干活（低头、身前一条键盘在敲）、'
          '安静（闭眼、整只半透明）。状态一变就播 2–4 帧的短动画，然后停在这个状态的静止帧上，不一直动。')
H_PROS = ('优点：宽 24pt，和 E/A1 一样不用改 variableLength；两只都出场，每次只看一只，辨识度和 A1 一样；'
          '静止帧本身就分得清 6 种状态，不看动画也知道宠物在干嘛；平时不动，不打扰人，也几乎不耗电。')
H_CONS = ('缺点：同一时刻只看到一只，另一只的状态要等它值班才知道；干活的键盘压在身体下半截，原尺寸下 Codex 的脑袋被挤得比较矮；'
          '安静用的半透明在模板图里会画成灰，和系统给“未激活”菜单栏图标的灰相近；Codex 的 ^^ 和 &gt;&lt; 只有 6 个像素，1x 屏上要凑近看。')

H_AUTO = [  # 自动演示：(Clawd 状态, Codex 状态, 停留毫秒, 说明)
    ('normal', 'sleep', 2600, 'Clawd 在闲逛，Codex 在睡觉 → Clawd 值班'),
    ('work', 'sleep', 2600, 'Clawd 去看主人打字 → 干活'),
    ('work', 'angry', 3000, 'Codex 被吵醒发火，比干活动静大 → 换班给 Codex'),
    ('work', 'happy', 2600, 'Codex 气消了，跳舞 → 开心'),
    ('sleep', 'sleep', 2600, '两只都睡了 → 一样大就不换班，Codex 接着值班'),
    ('quiet', 'quiet', 3000, '主人开会 / 锁屏 → 两只一起安静'),
]


def h_html():
    """方案 H 的区块和脚本。帧都已经在 FR 里（data URL）"""
    def btns(group, items):
        return ''.join(f'<button data-g="{group}" data-v="{v}">{t}</button>' for v, t in items)
    def tpl(key, name, scale=1):
        return img('H', name, scale, cls='tpl' + (' zoom' if scale > 1 else ''), anim='') .replace('<img', f'<img data-h="{key}"', 1)
    parts = [f'<section id="H"><h2>方案 H：动作联动版</h2><p class="desc">{H_DESC}</p>']
    # 1. 状态切换演示
    parts.append('<h3>状态切换演示（点按钮：播一次短动画，停在静止帧）</h3>')
    for p, pname in H_PETS:
        parts.append(f'<div class="ctl"><span class="lab">{pname} 的状态</span>{btns(p, H_STATES)}</div>')
    parts.append('<div class="ctl"><span class="lab">值班</span>'
                 + btns('duty', [('auto', '自动（动静大的）'), ('k', 'Clawd'), ('x', 'Codex')]) + '</div>')
    item = f'<span class="item">{tpl("demo", "k-normal")}</span>'
    parts.append('<div class="bars">' + bar('light', item) + bar('dark', item) + '</div>')
    parts.append(f'<div class="zoomrow"><figure>{tpl("demo", "k-normal", 4)}<figcaption>4 倍 · '
                 '<span id="hDemoName">k-normal</span></figcaption></figure></div>')
    parts.append('<p class="hstat" id="hDemoStat"></p>')
    # 2. 自动演示
    parts.append('<h3>自动演示（循环，中间有换班）</h3>')
    item = f'<span class="item">{tpl("auto", "k-normal")}</span>'
    parts.append('<div class="bars">' + bar('light', item) + bar('dark', item) + '</div>')
    parts.append(f'<div class="zoomrow"><figure>{tpl("auto", "k-normal", 4)}<figcaption>4 倍 · '
                 '<span id="hAutoName">k-normal</span></figcaption></figure>'
                 '<p class="hstat" id="hAutoStat" style="align-self:center"></p></div>')
    # 3. 每个状态的 4 倍动画
    parts.append('<h3>每种状态的短动画（4 倍，播完停 1.5 秒再重播，只为方便看；实际只播一次）</h3><div class="hgrid">')
    parts.append('<span></span>' + ''.join(f'<span>{t}</span>' for _, t in H_STATES))
    for p, pname in H_PETS:
        parts.append(f'<span class="rowlab">{pname}</span>')
        for st, _ in H_STATES:
            parts.append(f'<figure>{tpl(f"loop-{p}-{st}", f"{p}-{st}", 4)}</figure>')
    parts.append('</div>')
    # 4. 原尺寸静止帧一览
    parts.append('<h3>静止帧一览（原尺寸，浅 / 深）</h3><div class="hgrid">')
    parts.append('<span></span>' + ''.join(f'<span>{t}</span>' for _, t in H_STATES))
    for p, pname in H_PETS:
        parts.append(f'<span class="rowlab">{pname}</span>')
        for st, _ in H_STATES:
            parts.append(f'<figure class="film"><div><div class="real light">{img("H", f"{p}-{st}", cls="tpl")}</div>'
                         f'<div class="real dark">{img("H", f"{p}-{st}", cls="tpl")}</div></div></figure>')
    parts.append('</div>')
    # 5. 胶片
    for p, pname in H_PETS:
        parts.append(f'<h3>{pname} 全部帧（真实尺寸浅/深 + 4 倍；★ 是静止帧）</h3><div class="film">')
        for st, stn in H_STATES:
            seen = []
            for n, _ in H_ANIM[p][st]:
                if n not in seen:
                    seen.append(n)
            seen.remove(f'{p}-{st}')
            seen.append(f'{p}-{st}')
            for i, n in enumerate(seen):
                star = n == f'{p}-{st}'
                label = f'{stn} ★' if star else f'{stn} {i + 1}'
                parts.append(f'<figure><div class="real light">{img("H", n, cls="tpl")}</div>'
                             f'<div class="real dark">{img("H", n, cls="tpl")}</div>'
                             f'{img("H", n, 4, cls="tpl zoom")}<figcaption>{label}<br><code>H/{n}</code></figcaption></figure>')
        parts.append('</div>')
    parts.append('<h3>换班帧（以 Clawd 睡觉 → Codex 生气为例：缩下去的保持原表情，冒上来的已经是新状态）</h3><div class="film">')
    for n, label in [('k-sleep-dn3', '缩 3 格'), ('k-sleep-dn6', '缩 6 格'), ('k-sleep-dn9', '缩 9 格'), ('empty', '空一拍'),
                     ('x-angry-dn9', '冒 3 格'), ('x-angry-dn6', '冒 6 格'), ('x-angry-dn3', '冒 9 格'),
                     ('x-angry-up1', '多冒 1 格（弹）'), ('x-angry', '站稳')]:
        parts.append(f'<figure><div class="real light">{img("H", n, cls="tpl")}</div>'
                     f'<div class="real dark">{img("H", n, cls="tpl")}</div>'
                     f'{img("H", n, 4, cls="tpl zoom")}<figcaption>{label}<br><code>H/{n}</code></figcaption></figure>')
    parts.append('</div>')
    # 6. 说明
    parts.append('''<h3>规则说明</h3><ol class="rules">
<li><b>宠物的动作怎样归入 6 种状态。</b>图标不跟每个动作走，只看“这只现在大概在干嘛”：
<ul>
<li><b>平常</b>：闲逛 wander、发呆 idle、看鼠标 watchCursor / 追鼠标 chaseCursor、聊天 chat、打招呼 greet、爬墙 climb、坐边 sitEdge、探头 peekOver、东张西望 lookAround、思考 think 等，没有明显情绪的都归这里。</li>
<li><b>睡觉</b>：sleep、一起睡 sleepTogether、打哈欠 yawn 之后睡下、打坐 meditate（闭眼不动）。</li>
<li><b>开心</b>：跳舞 dance / hula / breakdance、弹吉他 guitar、欢呼 cheer / excited、大笑 laugh、撒花 confetti、被喂食 / 喂水 / 洗澡之后、背着 / 叠罗汉 piggyback / stack、使坏得手（踢图标 kickIcon、推下窗口 pushOff、偷吃 stealFood）。</li>
<li><b>生气</b>：打架 fight、出拳 punch、被打中 hurt、生闷气 sulk、抱怨 complain、挑衅 provoke、气鼓鼓 angry、受惊 scared、捂耳朵 coverEars（太吵 loud）。</li>
<li><b>干活</b>：看主人打字 watchTyping、敲笔记本 laptop、敲电脑 desktop、画画 doodle。</li>
<li><b>安静</b>：主人在开会 meeting、锁屏、全屏、屏幕关闭。这是主人那边的状态，不是宠物自己的，所以<b>压过两只各自的状态</b>，两只一起安静。</li>
</ul></li>
<li><b>两只状态不同时，显示动静更大的那只，并让它值班。</b>动静大小：生气 &gt; 开心 &gt; 干活 &gt; 平常 &gt; 睡觉（安静例外，见上一条）。
一样大时不换班，免得来回跳。值班的换人时先播换班（缩下去 → 空一拍 → 新的冒上来、弹一下，约 1 秒），冒上来时已经是新状态的样子。</li>
<li><b>图标平时静止，只在状态变化时动一下。</b>每段短动画 0.4–0.9 秒，播完停在静止帧；状态不变就一帧都不换。
桌面上的动作切得很快（几秒一换），图标不能跟着跳。落地时限频：新状态要持续 10 秒才算数；两次图标变化至少隔 30 秒，期间的变化只记下最后一个；换班最多 2 分钟一次；例外是进入安静（开会、锁屏、全屏）立即生效、不播动画。省电时也不播动画，直接换静止帧。</li>
</ol>''')
    parts.append(f'<p class="pc"><span class="pro">{H_PROS}</span><br><span class="con">{H_CONS}</span></p></section>')

    anim_js = '{' + ','.join(f'"{p}":{{' + ','.join(
        f'"{st}":[' + ','.join(f'["H/{n}",{ms}]' for n, ms in seq) + ']' for st, seq in a.items()) + '}'
        for p, a in H_ANIM.items()) + '}'
    auto_js = '[' + ','.join(f'["{k}","{x}",{ms},"{t}"]' for k, x, ms, t in H_AUTO) + ']'
    names = '{' + ','.join(f'"{v}":"{t}"' for v, t in H_STATES + H_PETS) + '}'
    js = f'''
// ---- 方案 H：播一遍就停（不循环）。每个显示位一个代号，新的播放会作废旧的 setTimeout，连点也不会串帧
const HA = {anim_js};
const HRANK = {json.dumps(H_RANK)};
const HN = {names};
const HAUTO = {auto_js};
const hTok = {{}};
function hSet(key, n) {{
  for (const el of document.querySelectorAll('img[data-h="' + key + '"]')) {{
    el.src = FR[n][0];
    el.srcset = el.classList.contains("zoom") ? "" : FR[n][0] + " 1x, " + FR[n][1] + " 2x";
  }}
  const lab = document.getElementById(key === "demo" ? "hDemoName" : key === "auto" ? "hAutoName" : "");
  if (lab) lab.textContent = n.split("/")[1];
}}
function hPlay(key, seq, done) {{
  const t = hTok[key] = (hTok[key] || 0) + 1;
  let i = 0;
  (function step() {{
    if (hTok[key] !== t) return;
    const [n, ms] = seq[i++];
    hSet(key, n);
    if (i < seq.length) setTimeout(step, ms);
    else if (done) setTimeout(() => {{ if (hTok[key] === t) done(); }}, ms);
  }})();
}}
function hSwap(a, sa, b, sb) {{
  return [["H/" + a + "-" + sa + "-dn3", 90], ["H/" + a + "-" + sa + "-dn6", 90], ["H/" + a + "-" + sa + "-dn9", 90],
          ["H/empty", 260], ["H/" + b + "-" + sb + "-dn9", 90], ["H/" + b + "-" + sb + "-dn6", 90],
          ["H/" + b + "-" + sb + "-dn3", 90], ["H/" + b + "-" + sb + "-up1", 110], ["H/" + b + "-" + sb, 0]];
}}
// 一个显示位的状态机：st = 两只各自的状态，shown = 现在格子里是谁、什么状态
function hMachine(key) {{
  const m = {{ st: {{ k: "normal", x: "normal" }}, duty: "auto", shown: {{ p: "k", s: "normal" }} }};
  m.update = function () {{
    let p;
    if (m.duty !== "auto") p = m.duty;
    else {{
      const other = m.shown.p === "k" ? "x" : "k";
      p = HRANK[m.st[other]] > HRANK[m.st[m.shown.p]] ? other : m.shown.p;   // 一样大不换班
    }}
    const s = m.st[p];
    if (p !== m.shown.p) hPlay(key, hSwap(m.shown.p, m.shown.s, p, s));
    else if (s !== m.shown.s) hPlay(key, HA[p][s]);
    m.shown = {{ p: p, s: s }};
  }};
  return m;
}}
// 状态切换演示
const hDemo = hMachine("demo");
function hRefresh() {{
  for (const b of document.querySelectorAll("#H button[data-g]")) {{
    const g = b.dataset.g;
    b.classList.toggle("on", g === "duty" ? hDemo.duty === b.dataset.v : hDemo.st[g] === b.dataset.v);
  }}
  document.getElementById("hDemoStat").textContent = "Clawd：" + HN[hDemo.st.k] + "　Codex：" + HN[hDemo.st.x] +
    "　→ 现在值班：" + HN[hDemo.shown.p] + "（" + HN[hDemo.shown.s] + "）";
}}
for (const b of document.querySelectorAll("#H button[data-g]")) {{
  b.addEventListener("click", () => {{
    const g = b.dataset.g, v = b.dataset.v;
    if (g === "duty") hDemo.duty = v;
    else if (v === "quiet") {{ hDemo.st.k = "quiet"; hDemo.st.x = "quiet"; }}   // 安静是主人的状态，两只一起
    else {{
      hDemo.st[g] = v;
      if (hDemo.duty !== "auto" && hDemo.duty !== g) hDemo.duty = g;   // 手动值班时点了另一只的状态，就让它上来
    }}
    hDemo.update();
    hRefresh();
  }});
}}
hRefresh();
// 自动演示
const hAuto = hMachine("auto");
let hAi = 0;
(function autoStep() {{
  const [k, x, ms, text] = HAUTO[hAi];
  hAuto.st.k = k; hAuto.st.x = x;
  hAuto.update();
  document.getElementById("hAutoStat").textContent = (hAi + 1) + "/" + HAUTO.length + "　" + text;
  hAi = (hAi + 1) % HAUTO.length;
  setTimeout(autoStep, ms);
}})();
// 每种状态的 4 倍动画：播完停 1.5 秒再重播
for (const p of ["k", "x"]) for (const s of Object.keys(HA[p])) {{
  const key = "loop-" + p + "-" + s;
  const seq = HA[p][s].slice(0, -1).concat([[HA[p][s].at(-1)[0], 1500]]);
  (function again() {{ hPlay(key, seq, again); }})();
}}
'''
    return ''.join(parts), js


def scheme_h():
    f, anim = h_frames()
    H_ANIM.update(anim)
    for k, g in f.items():
        save('H', k, g)
    export_swift(f, anim)


SWIFT_OUT = os.path.join(ROOT, 'Sources', 'Maclings', 'UI', 'MenuBarIconFrames.swift')


def export_swift(f, anim):
    """把 H 的帧导出成 Swift（生成文件，不要手改）。每格一个字符：0 透明，1–9 = 不透明度 ×10 取整（9 视为全黑）"""
    def enc(g):
        return ''.join(''.join('0' if v == 0 else str(min(9, max(1, round(v * 10)))) for v in row) for row in g.px)
    lines = ['// 生成文件，不要手改：python3 scripts/menubar-icon.py（菜单栏图标方案 H）',
             '// 每帧 24×18 格，1 格 = 1pt；每个字符是一格：0 透明，1–9 = 不透明度（9 = 全黑）',
             '',
             'enum MenuBarIconFrames {',
             f'    static let width = {HW}',
             f'    static let height = {H}',
             '    static let frames: [String: String] = [']
    for k in sorted(f):
        lines.append(f'        "{k}": "{enc(f[k])}",')
    lines.append('    ]')
    lines.append('    /// 每只每种状态的短动画：(帧, 停留秒数)，最后一项是静止帧')
    lines.append('    static let anims: [String: [(String, Double)]] = [')
    for p, a in anim.items():
        for st, seq in a.items():
            items = ', '.join(f'("{n}", {ms / 1000:g})' for n, ms in seq)
            lines.append(f'        "{p}-{st}": [{items}],')
    lines.append('    ]')
    lines.append('}')
    with open(SWIFT_OUT, 'w', encoding='utf-8') as fh:
        fh.write('\n'.join(lines) + '\n')
    print('== ' + os.path.relpath(SWIFT_OUT, ROOT))


# ---------------------------------------------------------------- 对比页

SCHEMES = [
    ('A', '探头偷看', 'Clawd 从底边冒出半个方脑袋和两只眼睛，两侧小手扒着。',
     '优点：轮廓最简单，18pt 下两只眼一眼认得出；宽 24pt 以内，和现在 squareLength 的按钮差不多；上方留白正好给 D 放 z 和 !。',
     '缺点：只有 Clawd，Codex 没露面；图在菜单栏里是垂直居中的，碰不到栏底，“从底边冒出”的意思要靠 A2 那条台面线来交代；A3 去掉手以后有点像插座。',
     [('A1-peek', 'A1 探头（带小手）'), ('A2-ledge', 'A2 扒着台面'), ('A3-wide', 'A3 极简·瞪眼瞄旁边'),
      ('A4-full', 'A4 对照：整只站着')]),
    ('B', '两指相触', '左边 Clawd 的方块手、右边 Codex 的圆拳伸食指，中间一个光点，呼应应用图标的《创造亚当》。',
     '优点：和应用图标是一套故事，有“彩蛋感”；两只都出场。',
     '缺点：单色下只能靠形状区分两只手（方 vs 圆），18pt 下读起来更像“⟶✦⟵”的抽象符号，第一眼认不出是宠物；B1 宽 30pt，落地要把 statusItem 改成 variableLength。',
     [('B1-touch', 'B1 横向'), ('B2-diagonal', 'B2 斜向（照应用图标构图）')]),
    ('C', '两只并排', 'Clawd 和 Codex 的头部剪影挨在一起：方块身子 + 云朵脑袋（屏幕挖空，里面是 >_）。',
     '优点：两只都在、身份最明确；Clawd 的方块和 Codex 的鼓包轮廓差别大，单色也分得开。',
     '缺点：太宽（C1 39pt、C2 32pt、C3 28pt），在刘海屏上容易被挤到刘海后面；Codex 的 >_ 在 1x 屏上只剩几个像素，屏幕更像一个“洞”；要改 variableLength。',
     [('C1-side', 'C1 全身并排'), ('C2-heads', 'C2 两个头（Codex ^^ 脸）'), ('C3-overlap', 'C3 叠在一起（最窄）')]),
    ('D', '会动的图标', '以 A1 为底的几帧：醒着、眨眼、左右看、睡着（闭眼、往下沉一格、飘 z）、闹腾（蹦、举手、乱瞄、冒 !）。',
     '优点：最“活”，菜单栏就能看出宠物现在的状态（睡了 / 在闹），和桌面上的行为呼应。',
     '缺点：要按状态定时换图，得接进省电逻辑（省电、全屏、屏幕关闭时停掉）；一直动会打扰人，建议平时静止，只在状态变化时播一小段；同样只有 Clawd。',
     [('awake', '醒着'), ('blink', '眨眼'), ('look-l', '看左'), ('look-r', '看右'), ('sleep-1', '睡着 1'),
      ('sleep-2', '睡着 2'), ('wild-1', '闹腾 1'), ('wild-2', '闹腾 2'), ('wild-3', '闹腾 3'), ('wild-4', '闹腾 4')]),
]

# D 的循环：（帧，毫秒）
D_LOOP = ([('awake', 1600), ('blink', 140), ('awake', 900), ('look-l', 700), ('look-r', 700), ('awake', 600),
           ('blink', 140), ('awake', 800)]
          + [('wild-1', 180), ('wild-2', 180), ('wild-3', 180), ('wild-4', 180)] * 3
          + [('awake', 900), ('blink', 140), ('awake', 500), ('blink', 300)]
          + [('sleep-1', 700), ('sleep-2', 700)] * 4)

# 动态方案：组 -> [(动画 id, 说明, 循环)]；胶片：组 -> [(小标题, [(帧, 标签)])]
ANIMS = {
    'D': [('D', '循环播放', D_LOOP)],
    'E': [('E', '值班循环', E_LOOP), ('Es', '状态联动（Clawd 睡着 → 吵架 → 开会/锁屏，再换 Codex 一遍）', E_STATUS)],
    'F': [('F', '循环播放', F_LOOP)],
    'G': [('G', '循环播放', G_LOOP)],
}
FILMS = {
    'D': [('全部帧', SCHEMES[3][5])],
    'E': [('Clawd 值班', [('k-awake', '醒着'), ('k-blink', '眨眼'), ('k-look-l', '看左'), ('k-look-r', '看右')]),
          ('换班（Clawd 缩回去 → 空一拍 → Codex 冒上来，反过来同理）',
           [('k-dy3', '缩 3 格'), ('k-dy6', '缩 6 格'), ('k-dy9', '缩 9 格'), ('empty', '空一拍'),
            ('x-dy9', '冒 3 格'), ('x-dy6', '冒 6 格'), ('x-dy3', '冒 9 格'), ('x-pop', '多冒 1 格（弹）'),
            ('k-pop', 'Clawd 弹')]),
          ('Codex 值班', [('x-awake', '醒着 >_'), ('x-blink', '光标灭（眨眼）'), ('x-look-l', '看左'),
                         ('x-look-r', '看右')]),
          ('状态联动', [('k-sleep-1', '睡着 1'), ('k-sleep-2', '睡着 2'), ('k-fight-1', '吵架 1（冒 !）'),
                       ('k-fight-2', '吵架 2（蹦、举手）'), ('k-away', '开会/锁屏（半透明）'),
                       ('x-sleep-1', '睡着 1'), ('x-sleep-2', '睡着 2'), ('x-fight-1', '吵架 1（><、冒 !）'),
                       ('x-fight-2', '吵架 2（蹦）'), ('x-away', '开会/锁屏（半透明）')])],
    'F': [('叠着', [('stack', '叠着'), ('stack-blink', 'Clawd 眨眼'), ('stack-cursor', 'Codex 光标灭'),
                    ('stack-lr', '各看一边'), ('stack-rl', '换一边'), ('stack-each', '下面的抬眼，上面的笑'),
                    ('stack-yawn', '困了')]),
          ('睡着', [('slide-1', '滑到肩膀边'), ('slide-2', '落下来'), ('nap', '靠着'), ('nap-z1', '打盹 z'),
                    ('nap-z2', '打盹 zZ'), ('wake', '醒了'), ('climb-2', '爬上去 1'), ('climb-1', '爬上去 2')])],
    'G': [('Codex 抢', [('k-idle', 'Clawd 站着'), ('k-blink', '眨眼'), ('x-peek', 'Codex 探头'),
                        ('k-notice', 'Clawd 斜眼'), ('x-push-1', '挤 1'), ('x-push-2', '挤 2'),
                        ('x-push-3', '挤 3'), ('x-push-4', '挤 4'), ('x-win', 'Codex 得意 ^^')]),
          ('Clawd 抢回来', [('x-idle', 'Codex 站着'), ('x-blink', '光标灭'), ('k-peek', 'Clawd 探头'),
                            ('x-notice', 'Codex 看过去'), ('k-push-1', '挤 1'), ('k-push-2', '挤 2'),
                            ('k-push-3', '挤 3'), ('k-push-4', '挤 4'), ('k-win', 'Clawd 得意')])],
}

SCHEMES += [
    ('E', '轮流值班', '同一个 24pt 格子平时站一只，隔一阵换班：值班的往下缩回去，空一拍，另一只从底下冒上来、弹一下站稳。'
     'Clawd 值班时眨眼、左右看；Codex 值班时光标一闪一闪（等于眨眼）、左右看。下面另附一组状态联动帧。',
     '优点：宽度和 A1/D 一样（24pt），不用改 variableLength；两只都出场，每次只看一只，单只的辨识度和 A1 一样高；'
     '状态联动（睡着/吵架/开会）直接复用 D 的思路，两只都能用。',
     '缺点：同一时刻只有一只，用户要看一阵才知道是“两只”；换班那 0.8 秒图标会短暂变空，'
     '在菜单栏里一闪可能被当成卡顿；开会/锁屏用的半透明在模板图里系统会画成灰，但和系统“未激活”状态的灰难以区分。'),
    ('F', '叠罗汉', 'Codex（缩成 13×10 的小头，两只小脚）站在 Clawd 头顶，Clawd 只露上半截身子和小手；'
     '两只眼睛各自眨、各自张望，偶尔对看。困了以后 Codex 从右边滑下来，靠在 Clawd 身边，两只一起冒 z。',
     '优点：两只同时在场，叠着的轮廓只占中间 20pt，上下分层所以不会糊在一起；叠罗汉本身就有“调皮”的味道。',
     '缺点：画布要按睡着的姿势留到 24pt；Codex 缩到 13×10 后 >_ 只剩 5 个像素，1x 屏上更像个带洞的云；'
     '睡着时 16+13 塞不进 24pt，只好让 Clawd 往左出画 4 格（只剩一只眼）、Codex 叠在它右边靠 1 格挖空分开，'
     '原尺寸下 Clawd 那半边更像一块方砖；滑下来那两帧是过渡，单看比较乱。'),
    ('G', '抢位置', 'Clawd 站在格子里，Codex 从右边挤进半边圆脑袋（Clawd 被顶开 3 格、收起右手），Clawd 斜眼看过去；接着 Codex 贴着它往左挤（4 帧），'
     '把 Clawd 挤出画外，自己占住、得意地 ^^；过一会儿 Clawd 从左边露出一只眼，反过来把 Codex 挤出去。',
     '优点：故事最清楚（“抢”的动作有起承转合）、最调皮；宽度 24pt；挤的时候两只同时在画面里。',
     '缺点：动作最多，适合作为偶尔播放的彩蛋而不是常驻循环；挤的那 4 帧两只中间只有 1 格缝，'
     '原尺寸下读起来像“一块东西往左滑”；探头时 Codex 只露出 6 格宽的半边（鼓包缺口和半个 >），'
     '没看过完整动画的人不一定认得出是谁。'),
]


def img(group, name, scale=1, cls='', id_='', anim=''):
    w = REG[(group, name)]
    a = f' class="{cls}"' if cls else ''
    a += f' id="{id_}"' if id_ else ''
    a += f' data-anim="{anim}"' if anim else ''
    if scale == 1:
        return (f'<img{a} src="{group}/{name}.png" srcset="{group}/{name}.png 1x, {group}/{name}@2x.png 2x" '
                f'width="{w}" height="{H}" alt="{name}">')
    return f'<img{a} src="{group}/{name}.png" width="{w * scale}" height="{H * scale}" alt="{name}">'


SYS_ICONS = '''<span class="sys"><svg width="16" height="16" viewBox="0 0 16 16"><path d="M8 13.2l2-2.4a3 3 0 00-4 0zM3.4 8.1l1.3 1.5a5 5 0 016.6 0l1.3-1.5a7 7 0 00-9.2 0zM1 5.3l1.3 1.5a8.4 8.4 0 0111.4 0L15 5.3a10.4 10.4 0 00-14 0z" fill="currentColor"/></svg></span>
<span class="sys"><svg width="26" height="14" viewBox="0 0 26 14"><rect x=".5" y="1.5" width="21" height="11" rx="3" fill="none" stroke="currentColor" opacity=".55"/><rect x="2.3" y="3.3" width="13" height="7.4" rx="1.6" fill="currentColor"/><rect x="23" y="5" width="1.6" height="4" rx=".8" fill="currentColor" opacity=".55"/></svg></span>
<span class="sys"><svg width="16" height="16" viewBox="0 0 16 16"><circle cx="6.5" cy="6.5" r="4.3" fill="none" stroke="currentColor" stroke-width="1.6"/><path d="M9.7 9.7l4 4" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg></span>
<span class="sys"><svg width="16" height="16" viewBox="0 0 16 16"><rect x="1" y="2.5" width="14" height="4.5" rx="2.25" fill="none" stroke="currentColor" stroke-width="1.3"/><circle cx="12.7" cy="4.75" r="1.4" fill="currentColor"/><rect x="1" y="9" width="14" height="4.5" rx="2.25" fill="none" stroke="currentColor" stroke-width="1.3"/><circle cx="3.3" cy="11.25" r="1.4" fill="currentColor"/></svg></span>
<span class="clock">12月16日 周三 14:32</span>'''


def bar(theme, items_html):
    return (f'<div class="bar {theme}"><span class="apple"></span><b>Finder</b><span>文件</span><span>编辑</span>'
            f'<span>显示</span><span class="spacer"></span>{items_html}{SYS_ICONS}</div>')


def write_html():
    parts = []
    for key, title, desc, pros, cons, *rest in SCHEMES:
        variants = rest[0] if rest else []
        parts.append(f'<section><h2>方案 {key}：{title}</h2><p class="desc">{desc}</p>')
        if key in ANIMS:
            anims = ANIMS[key]
            first = {aid: loop[0][0] for aid, _, loop in anims}
            items = ''.join(f'<span class="item">{img(key, first[aid], cls="tpl", anim=aid)}</span>'
                            for aid, _, _ in anims)
            parts.append('<div class="bars">' + bar('light', items) + bar('dark', items) + '</div>')
            if len(anims) > 1:
                parts.append('<p class="note">菜单栏里从左到右依次是 ' + '、'.join(c for _, c, _ in anims) + '。</p>')
            parts.append('<div class="zoomrow">')
            for aid, cap, loop in anims:
                total = sum(ms for _, ms in loop) / 1000
                parts.append(f'<figure>{img(key, first[aid], 4, cls="tpl zoom", anim=aid)}'
                             f'<figcaption>{cap}（4 倍，{REG[(key, first[aid])]}×{H}pt，一轮约 {total:.1f} 秒）· '
                             f'<span class="aname" data-anim="{aid}">{first[aid]}</span></figcaption></figure>')
            parts.append('</div>')
            for head, frames in FILMS[key]:
                parts.append(f'<h3>{head}（静态胶片，真实尺寸浅/深 + 4 倍）</h3><div class="film">')
                for name, label in frames:
                    parts.append(f'<figure><div class="real light">{img(key, name, cls="tpl")}</div>'
                                 f'<div class="real dark">{img(key, name, cls="tpl")}</div>'
                                 f'{img(key, name, 4, cls="tpl zoom")}<figcaption>{label}<br>'
                                 f'<code>{key}/{name}</code></figcaption></figure>')
                parts.append('</div>')
        else:
            items = ''.join(f'<span class="item">{img(key, n, cls="tpl")}</span>' for n, _ in variants)
            parts.append('<div class="bars">' + bar('light', items) + bar('dark', items) + '</div>')
            parts.append('<p class="note">菜单栏里从左到右依次是 ' + '、'.join(l.split(' ')[0] for _, l in variants) + '。</p>')
            parts.append('<div class="zoomrow">')
            for n, label in variants:
                w = REG[(key, n)]
                parts.append(f'<figure>{img(key, n, 4, cls="tpl zoom")}'
                             f'<figcaption>{label}（{w}×{H}pt）<br><code>{key}/{n}.png · @2x</code></figcaption></figure>')
            parts.append('</div>')
        parts.append(f'<p class="pc"><span class="pro">{pros}</span><br><span class="con">{cons}</span></p></section>')

    loops_js = '{\n' + ',\n'.join(
        f'  "{aid}": [' + ', '.join(f'["{key}/{n}", {ms}]' for n, ms in loop) + ']'
        for key, anims in ANIMS.items() for aid, _, loop in anims) + '\n}'

    def data_url(path):
        with open(os.path.join(OUT, path), 'rb') as f:
            return 'data:image/png;base64,' + base64.b64encode(f.read()).decode()
    used = sorted({f'{key}/{n}' for key, anims in ANIMS.items() for _, _, loop in anims for n, _ in loop}
                  | {f'H/{n}' for (grp, n) in REG if grp == 'H'})
    h_section, h_js = h_html()
    frames_js = '{' + ','.join(f'"{p}":["{data_url(p + ".png")}","{data_url(p + "@2x.png")}"]'
                               for p in used) + '}'
    html = f'''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><title>Maclings 菜单栏图标候选</title>
<style>
body {{ font: 14px/1.6 -apple-system, "PingFang SC", sans-serif; margin: 0; padding: 24px 32px 60px; background: #f2f2f4; color: #222; }}
h1 {{ font-size: 22px; margin: 0 0 4px; }}
h2 {{ font-size: 18px; margin: 0 0 4px; }}
h3 {{ font-size: 14px; margin: 18px 0 6px; color: #555; }}
.lead {{ color: #666; margin: 0 0 20px; }}
section {{ background: #fff; border-radius: 12px; padding: 18px 20px; margin: 0 0 20px; box-shadow: 0 1px 3px rgba(0,0,0,.08); }}
.desc {{ margin: 0 0 12px; }}
.note {{ color: #888; font-size: 12px; margin: 6px 0 0; }}
.bars {{ display: flex; flex-direction: column; gap: 8px; }}
.bar {{ height: 24px; display: flex; align-items: center; gap: 0; padding: 0 10px; font-size: 13px; border-radius: 6px;
        -webkit-font-smoothing: antialiased; overflow: hidden; }}
.bar > span, .bar > b {{ padding: 0 9px; }}
.bar b {{ font-weight: 700; }}
.bar .spacer {{ flex: 1; }}
.bar.light {{ background: linear-gradient(90deg, #e9e4f2cc, #f4efe6cc), linear-gradient(90deg,#b9c6e6,#e8c9b4); color: rgba(0,0,0,.85); }}
.bar.dark {{ background: linear-gradient(90deg, #232530e6, #2a2522e6), linear-gradient(90deg,#20304d,#4b2c22); color: rgba(255,255,255,.92); }}
.apple {{ width: 14px; height: 16px; background: currentColor; padding: 0 !important; margin: 0 9px;
          -webkit-mask: radial-gradient(circle at 50% 62%, #000 6px, transparent 6.5px); }}
.item, .sys {{ display: inline-flex; align-items: center; height: 22px; padding: 0 5px !important; border-radius: 4px; }}
.item {{ padding: 0 4px !important; }}
.item:first-of-type {{ outline: 1px dashed transparent; }}
.clock {{ padding: 0 6px 0 8px !important; font-variant-numeric: tabular-nums; }}
.light .tpl {{ opacity: .85; }}
.dark .tpl {{ filter: invert(1); }}
img {{ display: block; }}
.zoom {{ image-rendering: pixelated; background:
        repeating-conic-gradient(#eee 0 25%, #fff 0 50%) 0 0 / 8px 8px; outline: 1px solid #ddd; }}
.zoomrow {{ display: flex; flex-wrap: wrap; gap: 24px; margin-top: 14px; align-items: flex-end; }}
figure {{ margin: 0; }}
figcaption {{ font-size: 12px; color: #555; margin-top: 4px; }}
code {{ font-size: 11px; color: #888; }}
.pc {{ margin: 14px 0 0; font-size: 13px; }}
.pro {{ color: #1d6b37; }} .con {{ color: #9a3412; }}
.film {{ display: flex; flex-wrap: wrap; gap: 16px; }}
.film .real {{ display: inline-flex; padding: 3px 6px; border-radius: 4px; margin: 0 4px 4px 0; }}
.film .real.light {{ background: #ecebf0; }} .film .real.dark {{ background: #26262c; }}
.film .real.dark img {{ filter: invert(1); }}
.ctl {{ display: flex; align-items: center; gap: 6px; margin: 6px 0; flex-wrap: wrap; }}
.ctl .lab {{ width: 92px; color: #555; font-size: 13px; }}
.ctl button {{ font: inherit; font-size: 13px; padding: 3px 12px; border-radius: 6px; border: 1px solid #ccc; background: #fafafa; cursor: pointer; }}
.ctl button.on {{ background: #2f6fde; border-color: #2f6fde; color: #fff; }}
.hstat {{ font-size: 12px; color: #555; margin: 6px 0 0; }}
.hgrid {{ display: grid; grid-template-columns: 64px repeat(6, auto); gap: 12px 18px; align-items: end; justify-content: start; }}
.hgrid .rowlab {{ align-self: center; font-weight: 600; }}
.rules li {{ margin: 4px 0; }}
</style></head><body>
<h1>Maclings 菜单栏图标候选（样张）</h1>
<p class="lead">单色模板图（黑色 + 透明，系统按深浅色着色），以 1pt 像素格画，高 18pt。菜单栏里是真实尺寸（Retina 屏自动用 @2x），
浅色栏里按系统习惯显示成 85% 黑，深色栏里反成白色。下面是 4 倍放大，每格 = 1pt。文件都在本页同目录下的 A/ … H/。
D–G 是动态方案，帧内嵌在页面里循环播放；H 是动作联动版，只在状态变化时动一下。现在的 App 用的是 SF Symbols 的 pawprint.fill。</p>
{''.join(parts)}
{h_section}
<script>
// 每个动画一条循环：[组/帧, 毫秒]
const LOOPS = {loops_js};
// 帧内嵌成 data URL：有的预览环境（本地文件快照）里，脚本改相对路径的 src 会加载失败
const FR = {frames_js};
function run(id) {{
  const loop = LOOPS[id];
  const els = document.querySelectorAll('img[data-anim="' + id + '"]');
  const name = document.querySelector('.aname[data-anim="' + id + '"]');
  let k = 0;
  (function tick() {{
    const [n, ms] = loop[k];
    for (const el of els) {{
      el.src = FR[n][0];
      el.srcset = el.classList.contains("zoom") ? "" : FR[n][0] + " 1x, " + FR[n][1] + " 2x";
    }}
    if (name) name.textContent = n.split("/")[1];
    k = (k + 1) % loop.length;
    setTimeout(tick, ms);
  }})();
}}
Object.keys(LOOPS).forEach(run);
{h_js}
</script>
</body></html>
'''
    with open(os.path.join(OUT, 'index.html'), 'w', encoding='utf-8') as f:
        f.write(html)
    print('== index.html')


if __name__ == '__main__':
    scheme_a()
    scheme_b()
    scheme_c()
    scheme_d()
    scheme_e()
    scheme_f()
    scheme_g()
    scheme_h()
    write_html()
