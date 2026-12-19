#!/usr/bin/env python3
"""Asset generator for ANT FARM (Atari 8-bit + VBXE).

Produces (in ../build/):
  palette.bin   256 x (R,G,B)  VBXE palette 1
  sprites.bin   N x 13x13 bytes (palette indices, 0 = transparent)
  sky.bin       320 x 37 sky + farm-scene strip
  assets.inc    ca65 constants / tables
  preview.png   enlarged sprite sheet for eyeballing
"""
import math, os, random, sys
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'build')
os.makedirs(OUT, exist_ok=True)
random.seed(1975)

# ------------------------------------------------------------------ palette
pal = [(0, 0, 0)] * 256
def setc(i, rgb): pal[i] = rgb

# sky gradient 1..12 (top dark-ish blue -> pale horizon)
for i in range(12):
    t = i / 11
    setc(1 + i, (int(70 + 110 * t), int(130 + 90 * t), int(215 + 30 * t)))
setc(13, (236, 242, 248))   # cloud
setc(14, (205, 218, 236))   # cloud shade
setc(15, (255, 226, 96))    # sun
# frame greens (classic plastic ant-farm green)
setc(16, (18, 92, 40)); setc(17, (34, 140, 62)); setc(18, (90, 190, 105)); setc(19, (10, 58, 26))
# farm silhouettes
setc(24, (255, 206, 40)); setc(25, (190, 130, 20)); setc(26, (230, 40, 60))
setc(20, (52, 110, 70)); setc(21, (78, 136, 92)); setc(22, (40, 92, 58))
# sand
setc(32, (214, 178, 120)); setc(33, (228, 196, 142)); setc(34, (196, 158, 102))
setc(35, (170, 132, 84)); setc(36, (150, 140, 128)); setc(37, (236, 210, 160))
# tunnels
setc(40, (92, 62, 36)); setc(41, (104, 72, 42)); setc(42, (80, 52, 30))
# red ant: legs, body, highlight
setc(48, (96, 22, 10)); setc(49, (184, 44, 20)); setc(50, (236, 104, 56))
# black ant
setc(52, (8, 8, 10)); setc(53, (34, 30, 30)); setc(54, (104, 98, 92))
# brood
setc(60, (250, 250, 244)); setc(61, (240, 230, 196)); setc(62, (214, 196, 150)); setc(63, (176, 160, 124))
# food
setc(64, (206, 160, 52)); setc(65, (140, 96, 30)); setc(66, (84, 170, 60)); setc(67, (44, 112, 36))
setc(68, (210, 40, 40)); setc(69, (250, 236, 190))
# text / ui
setc(70, (255, 255, 255)); setc(71, (255, 220, 80)); setc(72, (255, 90, 70)); setc(73, (170, 170, 170))
setc(74, (26, 20, 16)); setc(75, (120, 90, 50)); setc(76, (60, 44, 30))

C_SAND = [32, 33, 34, 35, 37]

# ------------------------------------------------------------------ ant model
SS = 4          # supersample
SZ = 13
CEN = 6.0

def ell(p, c, rx, ry):
    dx = (p[0] - c[0]) / rx; dy = (p[1] - c[1]) / ry
    return dx * dx + dy * dy <= 1.0

def segd(p, a, b):
    ax, ay = a; bx, by = b; px, py = p
    vx, vy = bx - ax, by - ay
    L = vx * vx + vy * vy
    t = 0 if L == 0 else max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / L))
    qx, qy = ax + vx * t, ay + vy * t
    return math.hypot(px - qx, py - qy)

def model(kind, frame, carry):
    """Return (bodyparts, highlight-parts, lines, carryblob) in local coords
    heading +x, feet +y."""
    if kind == 'queen':
        s = 1.0
        body = [((-3.6, 0.1), 2.8, 2.0), ((-0.4, 0.3), 0.6, 0.6),
                ((1.0, -0.1), 1.6, 1.0), ((3.5, -0.4), 1.35, 1.2), ((4.8, 0.1), 0.5, 0.4)]
        hi = [0, 3]
        ant = [((3.8, -1.4), (4.4, -3.0)), ((4.4, -3.0), (5.8, -2.6))]
        hips = [(0.2, 0.6), (1.0, 0.7), (1.7, 0.6)]
    else:
        body = [((-3.0, 0.2), 2.25, 1.65), ((-0.6, 0.35), 0.55, 0.55),
                ((0.7, -0.05), 1.45, 0.9), ((3.0, -0.45), 1.25, 1.15), ((4.2, 0.05), 0.5, 0.4)]
        hi = [0, 3]
        ant = [((3.3, -1.4), (3.9, -3.0)), ((3.9, -3.0), (5.3, -2.5))]
        hips = [(0.0, 0.5), (0.7, 0.6), (1.4, 0.5)]
    if frame == 0:
        knees = [(-1.2, 1.7), (0.6, 2.0), (2.4, 1.6)]
        feet = [(-2.3, 3.0), (0.4, 3.0), (3.1, 3.0)]
    else:
        knees = [(-0.6, 1.8), (1.2, 1.9), (1.9, 1.7)]
        feet = [(-1.5, 3.0), (1.5, 3.0), (2.3, 3.0)]
    if kind == 'dead':          # legs curled up
        knees = [(-0.8, 1.4), (0.6, 1.6), (1.8, 1.4)]
        feet = [(-0.2, 2.2), (1.4, 2.4), (2.6, 2.0)]
    if kind == 'stand':         # front legs waving
        if frame == 0:
            knees[2] = (2.6, -0.4); feet[2] = (3.4, -2.2)
        else:
            knees[2] = (2.8, 0.6); feet[2] = (4.0, -0.4)
    lines = ant[:]
    for h, k, f in zip(hips, knees, feet):
        lines += [(h, k), (k, f)]
    cb = None
    if carry:
        cb = ((5.4, 0.2) if kind != 'queen' else (6.0, 0.2), 0.95, 0.85)
    return body, hi, lines, cb

def render_ant(kind, colour, heading_deg, mirror, frame, carry, extra_rot=0.0, shift=(0, 0)):
    legc, bodyc, hic = (48, 49, 50) if colour == 0 else (52, 53, 54)
    carryc = {0: None, 1: 34, 2: 64, 3: 60}[carry]
    body, hi, lines, cb = model(kind, frame, carry)
    th = math.radians(heading_deg + extra_rot)
    ct, st = math.cos(th), math.sin(th)
    img = [[0] * SZ for _ in range(SZ)]
    for py in range(SZ):
        for px in range(SZ):
            cov_b = cov_l = cov_h = cov_c = 0
            for sy in range(SS):
                for sx in range(SS):
                    X = px + (sx + 0.5) / SS - 0.5 - CEN - shift[0]
                    Y = py + (sy + 0.5) / SS - 0.5 - CEN - shift[1]
                    lx = X * ct + Y * st
                    ly = -X * st + Y * ct
                    if mirror: ly = -ly
                    p = (lx, ly)
                    inb = False
                    for i, (c, rx, ry) in enumerate(body):
                        if ell(p, c, rx, ry):
                            inb = True
                            if i in hi and not ell((lx, ly - 0.95), c, rx, ry):
                                cov_h += 1
                            break
                    if inb: cov_b += 1
                    elif cb and ell(p, cb[0], cb[1], cb[2]): cov_c += 1
                    else:
                        for a, b in lines:
                            if segd(p, a, b) < 0.42:
                                cov_l += 1; break
            n = SS * SS
            if cov_b >= n * 0.42:
                img[py][px] = hic if cov_h >= n * 0.30 else bodyc
            elif cov_c >= n * 0.40:
                img[py][px] = carryc
            elif cov_l >= n * 0.22:
                img[py][px] = legc
    # carried brood/egg gets a darker outline pixel feel: none needed
    return img

def blob(cells):
    img = [[0] * SZ for _ in range(SZ)]
    for (x, y, c) in cells:
        img[y][x] = c
    return img

def from_rows(rows, ox, oy, cmap):
    img = [[0] * SZ for _ in range(SZ)]
    for j, r in enumerate(rows):
        for i, ch in enumerate(r):
            if ch != '.':
                img[oy + j][ox + i] = cmap[ch]
    return img

sprites = []
names = {}
def add(name, img):
    names[name] = len(sprites); sprites.append(img)

DIRS = [0, 45, 90, 135, 180, 225, 270, 315]   # R DR D DL L UL U UR (screen, y down)
MIRROR = [False, False, False, True, True, True, False, False]

# workers: id = col*64 + carry*16 + dir*2 + frame
for col in range(2):
    for carry in range(4):
        for d in range(8):
            for fr in range(2):
                add(f'w{col}{carry}{d}{fr}', render_ant('worker', col, DIRS[d], MIRROR[d], fr, carry))
def crown(img, heading, mirror):
    """little upright gold crown sitting on the queen's head (on the side
    away from her feet)"""
    th = math.radians(heading)
    lx, ly = 3.5, -2.3                 # just above the head, local coords
    if mirror: ly = -ly
    sx = lx * math.cos(th) - ly * math.sin(th) + CEN
    sy = lx * math.sin(th) + ly * math.cos(th) + CEN
    cx, cy = int(round(sx)), int(round(sy))
    cx = max(2, min(SZ - 3, cx)); cy = max(1, min(SZ - 1, cy))
    pat = [(-2, -1, 24), (0, -1, 24), (2, -1, 24),
           (-2, 0, 25), (-1, 0, 24), (0, 0, 26), (1, 0, 24), (2, 0, 25)]
    for dx, dy, c in pat:
        img[cy + dy][cx + dx] = c
    return img

# queens: 128 + col*16 + dir*2 + frame
for col in range(2):
    for d in range(8):
        for fr in range(2):
            add(f'q{col}{d}{fr}', crown(render_ant('queen', col, DIRS[d], MIRROR[d], fr, 0), DIRS[d], MIRROR[d]))
# standing (celebrating): 160 + col*2 + frame  (reared up, head up-right)
for col in range(2):
    for fr in range(2):
        add(f'stand{col}{fr}', render_ant('stand', col, 0, False, fr, 0, extra_rot=-62, shift=(0, 0.5)))
# dead: 164 + col  (upside down)
for col in range(2):
    add(f'dead{col}', render_ant('dead', col, 0, True, 0, 0, extra_rot=0, shift=(0, 1)))
# brood (centre 6,6 ; items rest with bottom at row 7)
add('egg', from_rows(['.66.', '6666', '.77.'], 4, 5, {'6': 60, '7': 61}))
add('larva', from_rows(['.777.', '7..77', '77777'], 4, 5, {'7': 61, '6': 60}))
add('pupa', from_rows(['.8888.', '888888', '.9898.'], 4, 5, {'8': 62, '9': 63}))
# food crumbs
add('seed', from_rows(['.AA.', 'AAAB', '.BB.'], 5, 5, {'A': 64, 'B': 65}))
add('leaf', from_rows(['.CC', 'CCD', 'DD.'], 5, 5, {'C': 66, 'D': 67}))
add('apple', from_rows(['EE.', 'EFF', '.FF'], 5, 5, {'E': 68, 'F': 69}))
# dig brushes: circle r~3.3 centred at 6,6 (the stamp blit uses the 7x7 at 3,3)
for b in range(2):
    img = [[0] * SZ for _ in range(SZ)]
    for y in range(SZ):
        for x in range(SZ):
            if (x - 6) ** 2 + (y - 6) ** 2 <= 10.5:
                r = random.random()
                img[y][x] = 41 if r < 0.25 else (42 if r < 0.35 else 40)
    add(f'brush{b}', img)

assert names['q000'] == 128 and names['stand00'] == 160 and names['dead0'] == 164
assert names['egg'] == 166 and names['seed'] == 169 and names['brush0'] == 172

with open(os.path.join(OUT, 'sprites.bin'), 'wb') as f:
    for s in sprites:
        for row in s:
            f.write(bytes(row))
with open(os.path.join(OUT, 'palette.bin'), 'wb') as f:
    for r, g, b in pal:
        f.write(bytes((r, g, b)))

# preview
sc = 6
cols = 16
rows_n = (len(sprites) + cols - 1) // cols
pv = Image.new('RGB', (cols * (SZ + 1) * sc, rows_n * (SZ + 1) * sc), (214, 178, 120))
for i, s in enumerate(sprites):
    ox = (i % cols) * (SZ + 1) * sc; oy = (i // cols) * (SZ + 1) * sc
    for y in range(SZ):
        for x in range(SZ):
            if s[y][x]:
                pv.paste(pal[s[y][x]], (ox + x * sc, oy + y * sc, ox + x * sc + sc, oy + y * sc + sc))
pv.save(os.path.join(OUT, 'preview.png'))

# ------------------------------------------------------------------ sky strip 320x37
SW, SH = 320, 37
sky = Image.new('P', (SW, SH), 1)
d = ImageDraw.Draw(sky)
for y in range(SH):
    idx = 1 + min(11, int(y * 12 / SH))
    d.line([(0, y), (SW - 1, y)], fill=idx)
# sun
d.ellipse([286, 4, 298, 16], fill=15)
# clouds
for cx, cy, w in [(60, 7, 26), (150, 5, 34), (215, 10, 22)]:
    d.ellipse([cx, cy, cx + w, cy + 7], fill=13)
    d.ellipse([cx + w // 4, cy - 3, cx + w // 4 + w // 2, cy + 5], fill=13)
    d.line([(cx + 2, cy + 7), (cx + w - 2, cy + 7)], fill=14)
G = SH - 1   # ground row in strip (sand starts right below)
SIL, SIL2, SIL3 = 20, 21, 22
# barn
bx = 18
d.polygon([(bx, G), (bx, G - 14), (bx + 6, G - 21), (bx + 22, G - 21), (bx + 28, G - 14), (bx + 28, G)], fill=SIL)
d.rectangle([bx + 10, G - 9, bx + 18, G], fill=SIL3)
d.line([(bx + 10, G - 9), (bx + 18, G)], fill=SIL2); d.line([(bx + 18, G - 9), (bx + 10, G)], fill=SIL2)
d.rectangle([bx + 12, G - 17, bx + 16, G - 13], fill=SIL3)
# silo
sx = 50
d.rectangle([sx, G - 26, sx + 9, G], fill=SIL2)
d.ellipse([sx, G - 31, sx + 9, G - 22], fill=SIL2)
for yy in range(G - 22, G, 5):
    d.line([(sx, yy), (sx + 9, yy)], fill=SIL)
# trees
for tx, h in [(78, 18), (96, 14), (196, 16)]:
    d.rectangle([tx + 4, G - 5, tx + 5, G], fill=SIL3)
    d.ellipse([tx, G - h, tx + 10, G - 4], fill=SIL)
    d.ellipse([tx + 2, G - h + 1, tx + 7, G - h + 6], fill=SIL2)
# farmhouse
hx = 120
d.rectangle([hx, G - 12, hx + 24, G], fill=SIL2)
d.polygon([(hx - 2, G - 12), (hx + 12, G - 21), (hx + 26, G - 12)], fill=SIL)
d.rectangle([hx + 18, G - 21, hx + 20, G - 15], fill=SIL)
d.rectangle([hx + 4, G - 9, hx + 8, G - 5], fill=SIL3); d.rectangle([hx + 15, G - 7, hx + 19, G], fill=SIL3)
# windmill
wx = 250
d.polygon([(wx + 2, G), (wx + 5, G - 22), (wx + 7, G - 22), (wx + 10, G)], fill=SIL)
cxw, cyw = wx + 6, G - 23
for a in range(0, 360, 45):
    r = math.radians(a)
    d.line([(cxw, cyw), (cxw + 9 * math.cos(r), cyw + 9 * math.sin(r))], fill=SIL2)
d.polygon([(wx + 12, G - 23), (wx + 20, G - 26), (wx + 20, G - 20)], fill=SIL)
# fence along the ground
for fx in range(160, 320, 6):
    d.line([(fx, G - 6), (fx, G)], fill=SIL3)
d.line([(160, G - 5), (319, G - 5)], fill=SIL3); d.line([(160, G - 2), (319, G - 2)], fill=SIL3)
skyb = sky.tobytes()
with open(os.path.join(OUT, 'sky.bin'), 'wb') as f:
    f.write(skyb)

# ------------------------------------------------------------------ chamber tables
RX, RY, BR = 15, 7, 3.2
need = set()
for y in range(-RY, RY + 1):
    for x in range(-RX, RX + 1):
        if (x / (RX + .5)) ** 2 + (y / (RY + .5)) ** 2 <= 1.0:
            need.add((x, y))
cands = [(x, y) for y in range(-RY + 3, RY - 2) for x in range(-RX + 3, RX - 2)
         if (x / (RX - 2.5)) ** 2 + (y / (RY - 2.5)) ** 2 <= 1.0]
covered = set(); stamps = []
def cov(c):
    return {(c[0] + i, c[1] + j) for i in range(-3, 4) for j in range(-3, 4) if i * i + j * j <= 10.5}
while True:
    rem = need - covered
    if not rem: break
    best = max(cands, key=lambda c: (len(cov(c) & rem), -abs(c[0]) - abs(c[1]) * 2))
    if len(cov(best) & rem) == 0: break
    stamps.append(best); covered |= cov(best)
stamps.sort(key=lambda c: (abs(c[0]) + abs(c[1]) * 2, c[0]))
slots = []
for x in [-9, 9, -4, 4, 0, -13, 13]:
    fy = int(RY * math.sqrt(max(0, 1 - (x / (RX + .5)) ** 2)))
    slots.append((x, fy - 1))

def sb(v): return v & 0xFF
with open(os.path.join(OUT, 'assets.inc'), 'w') as f:
    f.write('; generated by gen_assets.py - do not edit\n')
    f.write(f'NUM_SPRITES = {len(sprites)}\n')
    for k in ['q000', 'stand00', 'dead0', 'egg', 'larva', 'pupa', 'seed', 'leaf', 'apple', 'brush0', 'brush1']:
        f.write(f'SPR_{k.upper()} = {names[k]}\n')
    f.write(f'CH_NSTAMPS = {len(stamps)}\n')
    f.write('ch_sdx: .byte ' + ','.join(str(sb(x)) for x, y in stamps) + '\n')
    f.write('ch_sdy: .byte ' + ','.join(str(sb(y)) for x, y in stamps) + '\n')
    f.write(f'CH_NSLOTS = {len(slots)}\n')
    f.write('ch_slx: .byte ' + ','.join(str(sb(x)) for x, y in slots) + '\n')
    f.write('ch_sly: .byte ' + ','.join(str(sb(y)) for x, y in slots) + '\n')
    f.write('pal_r: .byte ' + ','.join(str(p[0]) for p in pal[:80]) + '\n')
    f.write('pal_g: .byte ' + ','.join(str(p[1]) for p in pal[:80]) + '\n')
    f.write('pal_b: .byte ' + ','.join(str(p[2]) for p in pal[:80]) + '\n')
print('sprites', len(sprites), 'bytes', len(sprites) * 169, 'chamber stamps', len(stamps), 'slots', slots)
