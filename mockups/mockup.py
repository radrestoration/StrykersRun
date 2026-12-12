#!/usr/bin/env python3
"""C64 multicolour character mode mock-ups of Stryker's Run, drawn from ../../strykers-run/src's data bytes.
Drawing rules follow strykers-run's tools/worldmap.py. The ground type per column is a stand-in (the BBC
game takes it from the Master's MOS ROM)."""
import re, collections
from pathlib import Path
from PIL import Image, ImageDraw
HERE = Path(__file__).resolve().parent
SRC = HERE.parent.parent / 'strykers-run' / 'src'
L = {}
for f in sorted(SRC.rglob('*.6502')):
    if f.name.startswith(('hills_dither', 'compiled', 'music')): continue
    cur = []
    for line in f.read_text(errors='replace').splitlines():
        code = line.split('\\')[0].strip()
        m = re.match(r'^\.(\w+)', code)
        if m:
            cur.append(L.setdefault(m[1], [])); code = code[m.end():].strip()
        if code.startswith('EQUB'):
            vals = []
            for v in code[4:].split(','):
                v = v.strip()
                vals.append(int(v[1:], 16) if re.fullmatch(r'&[0-9A-Fa-f]+', v) else int(v) if v.isdigit() else None)
            for c in cur:
                if len(c) < 3000: c.extend(vals)
swap = lambda b: ((b & 0xAA) >> 1) | ((b & 0x55) << 1)
GREEN, WHITE, MASK = (L[n][:64] for n in ('unflipped_green_pixel_table', 'unflipped_white_pixel_table', 'unflipped_mask_table'))
N, ROWS = 7447, 200

def sprite(n):
    d, i, cols = L['scenery_sprite_%02x' % n], 0, []
    while True:
        i += 1; col = []
        while d[i]:
            b = d[i]; i += 1
            if b >> 6 == 0: col += [d[i] & 63] * b; i += 1
            else: col += [b & 63] * {2: 1, 1: 2, 3: 3}[b >> 6]
        i += 1; cols.append(col)
        if d[i] & 0x80: return cols

world = [[0] * ROWS for _ in range(N)]
d1, d2 = L['scenery_data_one'], L['scenery_data_two']
def layer(kind):
    p, act = 0, None
    for c in range(N):
        if act is None:
            if kind == 'mount': act = [sprite(5), 0, 0x17, False]
            elif kind == 'cloud':
                if d1[p] != c & 255: continue
                k = d1[p] & 3; p += 1
                act = [sprite((0x2e, 0x2f)[k & 1]), 0, (0xaa, 0xa7, 0xa3, 0xa1)[k], False]
            else:
                d, size = (d2, 3) if kind == 'two' else (d1, 2)
                if p + 1 >= len(d) or d[p + 1] != c & 255: continue
                s, y = d[p], d[p + 2] if kind == 'two' else 0x17; p += size
                act = [sprite(s & 127), 0, y, bool(s & 128)]
        cols, i, y, fl = act
        for r, idx in enumerate(cols[len(cols) - 1 - i if fl else i]):
            if y + r < ROWS:
                m, v = MASK[idx], GREEN[idx]
                if fl: m, v = swap(m), swap(v)
                world[c][y + r] = world[c][y + r] & m ^ v
        act[1] += 1
        if act[1] >= len(cols): act = None
for k in ('cloud', 'mount', 'two', 'one'): layer(k)

g = L['ground_columns']
for c in range(N):
    col, t = world[c], (c * 37 + (c >> 3) * 11) >> 2 & 3
    if col[9]: continue
    top = 0x13
    if not col[21]:
        col[22] = L['ground_edge_bottom_pixel_values'][t]
        col[23] = col[23] & L['ground_edge_masks'][t] ^ L['ground_edge_top_pixel_values'][t]
        top = 0x15
    for y in range(top + 1): col[y] = g[t * t + y]

names = re.findall(r'LO\((\w+)\)', (SRC / 'sprite_straight.6502').read_text())
ncols = L['sprite_column_count']
first, parts = L['mover_types_first_sprite_animation_offsets'], L['mover_types_parts']
second, third = L['mover_types_second_sprite_offset'], L['mover_types_third_sprite']
anim, yoff = L['animation_table'], L['sprites_y_offset']

def mover_cols(i):
    if i >= len(names) or names[i] == '0': return []
    d, a, out = L[names[i]], 0, []
    for _ in range(ncols[i] & 127):
        fr, cnt = d[a], d[a + 1]
        out.append((fr, d[a + 2:a + 2 + cnt][::-1])); a += 2 + cnt
    return out

def draw_mover(buf, tc, x, y, frame):
    """x is relative to the window; returns the pixels covered as {(px, screen_row)}."""
    t, flipped = tc & 127, bool(frame & 128); frame &= 63
    pal = WHITE if tc & 128 and tc not in (0x85, 0x87) and tc < 0x95 else GREEN
    ps = [(anim[(frame + first[t]) & 255], 0)]
    if parts[t] < 2:
        h = yoff[(frame + second[t]) & 255]
        ps.append((anim[(frame + first[t + 0x1c]) & 255], h))
        if parts[t] == 0: ps.append((third[t], h + 8))
    touched = set()
    for s, up in ps:
        cols = mover_cols(s)
        for c, (fr, idx) in enumerate(cols):
            wx = x + (len(cols) - 1 - c if flipped else c)
            if not 0 <= wx < 80: continue
            for k, i in enumerate(idx):
                r = y + up + fr + k
                if 0 <= r < ROWS:
                    m, v = MASK[i], pal[i]
                    if flipped: m, v = swap(m), swap(v)
                    buf[wx][r] = buf[wx][r] & m ^ v
                    touched |= {(wx * 2, 199 - r), (wx * 2 + 1, 199 - r)}
    return touched

def logical(b):
    for v in (b, b << 1 & 255):
        yield (v >> 4 & 8) | (v >> 3 & 4) | (v >> 2 & 2) | (v >> 1 & 1)
PHYS = [None, 1, 2, 3, 4, 5, 0, 7, 7, 0, 2, 3, 4, 5, 6, 0]   # None = see-through (sky/hills)

def screen(buf):
    out = [[None] * 160 for _ in range(200)]
    for x in range(80):
        for r in range(200):
            for h, l in enumerate(logical(buf[x][r])):
                out[199 - r][x * 2 + h] = PHYS[l]
    return out

movers = []
for t, xl, xh in zip(L['new_movers_type'][:117], L['new_movers_initial_x_low'][:117], L['new_movers_initial_x_high_and_flags'][:117]):
    movers.append((t, (xh & 63) << 8 | xl))

def scene(left, extra=()):
    buf = [col[:] for col in world[left:left + 80]]
    seen = [(t, x - left, 0x18, 0x80) for t, x in movers if -4 < x - left < 78] + list(extra)
    for t, x, y, f in seen: draw_mover(buf, t, x, y, f)
    back = screen(buf)
    before = [c[:] for c in buf]
    player = draw_mover(buf, 0x00, 0x26, 0x18, 0)
    return back, screen(buf), player

COLODORE = [(0,0,0),(255,255,255),(129,51,56),(117,206,200),(142,60,151),(86,172,77),(46,44,155),(237,241,113),
            (142,80,41),(85,56,0),(196,108,113),(74,74,74),(123,123,123),(169,255,159),(112,109,235),(178,178,178)]
BBC = [(0,0,0),(255,0,0),(0,255,0),(255,255,0),(0,0,255),(255,0,255),(0,255,255),(255,255,255)]
TO_C64 = [0, 2, 5, 7, 6, 4, 3, 1]       # BBC physical colour -> C64 colour 0-7
SPLIT = 111

def render_bbc(full):
    im = Image.new('RGB', (160, 200))
    for y in range(200):
        for x in range(160):
            p = full[y][x]
            im.putpixel((x, y), BBC[(6 if y < SPLIT else 5) if p is None else p])
    return im

def dist(a, b):
    p, q = COLODORE[a], COLODORE[b]
    return 2 * (p[0]-q[0])**2 + 4 * (p[1]-q[1])**2 + 3 * (p[2]-q[2])**2

def render_c64(full, player, sky, hills, shared=(0, 5)):
    im = Image.new('RGB', (160, 200)); bad = 0
    pick = lambda x, y: (sky if y < SPLIT else hills) if full[y][x] is None else TO_C64[full[y][x]]
    for cy in range(25):
        for cx in range(40):
            pts = [(cx*4+i, cy*8+j) for j in range(8) for i in range(4)]
            chars = [p for p in pts if p not in player]
            fixed = {shared[0], shared[1]}
            rest = collections.Counter(pick(x, y) for x, y in chars if full[y][x] is not None and pick(x, y) not in fixed)
            own = max((c for c in rest if c < 8), key=rest.get, default=0)
            lost = False
            for x, y in pts:
                c = pick(x, y)
                if (x, y) not in player and full[y][x] is not None:
                    allowed = fixed | {own, sky if y < SPLIT else hills}
                    if c not in allowed: c = min(allowed, key=lambda a: dist(a, c)); lost = True
                im.putpixel((x, y), COLODORE[c])
            bad += lost
    return im, bad

big = lambda im: im.resize((960, 600), Image.NEAREST)
def sheet(items, path):
    out = Image.new('RGB', (970 * 2 - 10, 624 * ((len(items) + 1) // 2)), (40, 40, 40))
    d = ImageDraw.Draw(out)
    for i, (label, im) in enumerate(items):
        x, y = (i % 2) * 970, (i // 2) * 624
        d.text((x + 6, y + 6), label, fill=(255, 255, 255), font_size=16)
        out.paste(big(im), (x, y + 24))
    out.save(path)

HELI = (0x86, 52, 0x80, 0x80)           # an enemy helicopter, placed in the sky
def near(want):
    # a window with movers ahead of the player and the most scenery
    best = None
    for t, x in movers:
        left = x - 62
        if not want[0] <= left < want[1]: continue
        score = sum(sum(1 for v in world[c][24:150] if v) for c in range(left, left + 80, 4)) + 400 * sum(0 <= m - left < 78 for _, m in movers)
        if best is None or score > best[0]: best = (score, left)
    return best[1]
scenes = {'town': near((100, 1500)), 'middle': near((2000, 4500)), 'late': near((5000, 7200))}
VARIANTS = {'A-faithful': (3, 4), 'B-day': (14, 8), 'C-dusk': (6, 11)}
for name, left in scenes.items():
    back, full, player = scene(left, [HELI])
    items = [('BBC Master (reference)', render_bbc(full))]
    for v, (sky, hills) in VARIANTS.items():
        im, bad = render_c64(full, player, sky, hills)
        items.append((f'C64 {v}: {bad} of 1000 cells lose a colour', im))
        big(im).save(HERE / f'{name}-{v}.png')
    sheet(items, HERE / f'{name}.png')
    print(name, 'column', left, [i[0] for i in items[1:]])
