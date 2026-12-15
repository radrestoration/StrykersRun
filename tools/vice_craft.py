#!/usr/bin/env python3
"""A craft in the air, as the emulated machine really draws it (VICE, no window, no sound): is each picture whole, in the
right shape, and nothing else drawn round it?

  tools/vice_craft.py BUILD [--frames N ...] [--y SLOT=ROWS ...]

BUILD is a build made with AUTOKEYS=0 (it starts at once, in the game): `make REDUX= B=build/test/aid AUTOKEYS=0`.
At each frame the screenshot is taken at the bottom interrupt (the picture just drawn). --y puts the enemy helicopter
SLOT at ROWS rows above the ground (in the monitor, once, at the first frame, then the game moves it on its own), to see
it at other heights. The mover's kind and facing are read from the machine; where it is on the screen is found by
searching for the best match with the picture the packer made."""
import argparse
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pack  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
ap = argparse.ArgumentParser()
ap.add_argument('build')
ap.add_argument('--frames', type=int, nargs='*', default=[200, 500])
ap.add_argument('--y', nargs='*', default=[], help='SLOT=ROWS above the ground (in the monitor, at --poke)')
ap.add_argument('--type', nargs='*', default=[], help='SLOT=TYPE (+128 enemy)')
ap.add_argument('--poke', type=int, default=100, help='the frame at which --y and --type are put in')
ap.add_argument('--model', default='ntsc')
a = ap.parse_args()
build = Path(a.build)
sym = {}
for line in (build / 'game.lbl').read_text().splitlines():
    _, addr, name = line.split()
    sym[name[1:]] = int(addr, 16)
out = ROOT / 'build' / 'hw'
out.mkdir(parents=True, exist_ok=True)
for f in out.glob('craft_*'):
    f.unlink()
mon, cp = [], 0
last = len(a.frames) - 1
first, end = sym['movers_type'], sym['movers_frame'] + 33     # (the five arrays lie one after the other)
assert all(sym[k] == first + 34 * j for j, k in enumerate(('movers_type', 'movers_x_lo', 'movers_x_hi', 'movers_y',
                                                           'movers_frame')))
# (a checkpoint's command may hold one quoted name: the picture, then each dump, are at their own place in the frame)
pokes = ''
for spec in a.type:
    slot, t = (int(v) for v in spec.split('='))
    pokes += '>%04x %02x; ' % (sym['movers_type'] + slot, t)
for spec in a.y:
    slot, rows = (int(v) for v in spec.split('='))
    pokes += '>%04x %02x; ' % (sym['movers_y'] + slot, 24 + rows)
if pokes:
    cp += 1
    mon += ['break exec $%04x' % sym['irq_top'], 'ignore %d %d' % (cp, a.poke - 1), 'command %d "%sdelete %d; x"' % (cp, pokes, cp)]
for i, n in enumerate(a.frames):
    poke = ''
    for where, what in (('irq_top', 'save \\"build/hw/craft_%d.m\\" 0 $%04x $%04x' % (n, first, end)),
                        ('irq_zone1', 'save \\"build/hw/craft_%d.v\\" 0 $%04x $%04x' % (n, sym['view'], sym['view'] + 1)),
                        ('irq_bottom', poke + 'screenshot \\"build/hw/craft_%d\\" 2' % n)):
        cp += 1
        tail = 'quit' if (i == last and where == 'irq_bottom') else 'delete %d; x' % cp
        mon += ['break exec $%04x' % sym[where], 'ignore %d %d' % (cp, n - 1 if where != 'irq_bottom' else n), 'command %d "%s; %s"' % (cp, what, tail)]
(out / 'craft_mon.txt').write_text('\n'.join(mon) + '\n')
env = {k: v for k, v in os.environ.items() if k not in ('DISPLAY', 'WAYLAND_DISPLAY')}
subprocess.run(['timeout', '300', 'x64sc', '-default', '-console', '+saveres', '-sounddev', 'dummy', '-warp', '-model', a.model,
                '-limitcycles', '900000000', '-moncommands', str(out / 'craft_mon.txt'), '-virtualdev8', '+drive8truedrive',
                '+autostart-handle-tde', '-autostart', str(build / 'strykers.d64')], env=env, capture_output=True, cwd=ROOT)


def dump(n, name):
    if name == 'view':
        return (out / ('craft_%d.v' % n)).read_bytes()[2:]
    j = ('movers_type', 'movers_x_lo', 'movers_x_hi', 'movers_y', 'movers_frame').index(name)
    return (out / ('craft_%d.m' % n)).read_bytes()[2 + 34 * j:2 + 34 * (j + 1)]


def expected(kind, enemy, frame, facing_left):
    """The packer's picture as pixels (x, row): 1 black, 2 its own colour, 3 yellow; 2 screen pixels to each."""
    columns, width, cut, own, top, rows = pack.figure_picture(kind, enemy, frame)
    px = {}
    for r, row in enumerate(rows):
        v = int.from_bytes(row, 'big')
        n = len(row) * 4
        for i in range(n):
            c = v >> (2 * (n - 1 - i)) & 3
            if c:
                px[i, top + r] = c
    w = 12 * columns
    if facing_left:
        px = {(w - 1 - x, y): c for (x, y), c in px.items()}
    return px, w


failed = 0
for n in a.frames:
    shot = out / ('craft_%d.png' % n)
    if not shot.exists():
        print('frame %d: no screenshot' % n)
        failed += 1
        continue
    im = Image.open(shot).convert('RGB')
    W, H = im.size
    typ, xl, xh, ym, fr = (dump(n, k) for k in ('movers_type', 'movers_x_lo', 'movers_x_hi', 'movers_y', 'movers_frame'))
    view = int.from_bytes(dump(n, 'view'), 'little')
    left, top = 32, (23 if a.model == 'ntsc' else 35)
    shown = np.array([[sum(im.getpixel((X, Y))) < 60 for X in range(left, left + 320)] for Y in range(top, top + 200)])
    for slot in (10, 11):
        t = typ[slot]
        if not t or xh[slot] == 0xff:
            continue
        kind, enemy = t & 127, t >> 7
        x = xl[slot] | xh[slot] << 8
        if not -24 <= x - view < 80:
            print('frame %d: helicopter %d is off the screen' % (n, slot))
            continue
        up = ym[slot] - 24
        # the black pixels (code 1: the outline and the details) of the picture, searched for in the black pixels of the
        # screen, over the rows it could be in, with a margin round it that must be free of black: any other black there
        # (a row of the other half, a copy, a cut-off) is a difference
        best = None
        for f in sorted(set(pack.figure_frames(kind)[:2])):
            for facing in (0, 1):
                px, w = expected(kind, enemy, f, facing)
                first = min(y for _, y in px)
                rows = max(y for _, y in px) + 1 - first
                E = np.zeros((rows, 2 * w), bool)
                for (X, Y), c in px.items():
                    if c == 1:
                        E[Y - first, 2 * X:2 * X + 2] = True
                y_lo = max(175 - 31 - up + first - 6, 0)
                y_hi = min(175 - up + 6, 199)
                region = shown[y_lo:y_hi + 1].astype(float)
                h, w2 = E.shape
                if region.shape[0] < h:
                    continue
                ny, nx = region.shape[0] - h + 1, region.shape[1] - w2 + 1
                integral = np.pad(region.cumsum(0).cumsum(1), ((1, 0), (1, 0)))
                box = integral[h:h + ny, w2:w2 + nx] - integral[:ny, w2:w2 + nx] - integral[h:h + ny, :nx] + integral[:ny, :nx]
                fa = np.fft.rfft2(region)
                fb = np.fft.rfft2(E.astype(float)[::-1, ::-1], s=region.shape)
                corr = np.fft.irfft2(fa * fb, s=region.shape)[h - 1:h - 1 + ny, w2 - 1:w2 - 1 + nx]
                diff = box + E.sum() - 2 * corr
                i = np.unravel_index(np.argmin(diff), diff.shape)
                if best is None or diff[i] < best[0]:
                    best = (int(round(diff[i])), f, facing, int(E.sum()), i[1], i[0] + y_lo, rows, w2)
        diff, f, facing, size, bx, by, rows, w2 = best
        # below the picture, over its width: nothing should be drawn (copies of its rows, if the handover is wrong)
        below = int(shown[by + rows:by + rows + 14, bx:bx + w2].sum())
        verdict = 'whole' if diff <= max(6, size // 25) and below <= 6 else 'WRONG'
        print('frame %d: helicopter slot %d type %d%s, %d rows up: picture %d facing %s at %d,%d: %d black pixels expected, '
              'differing %d, %d black pixels in the 14 rows below it: %s' % (n, slot, kind, ' (enemy)' if enemy else '', up, f,
                                                                           'left' if facing else 'right', bx, by, size, diff,
                                                                           below, verdict))
        if verdict != 'whole':
            failed += 1
            im.crop((left + bx - 8, top + by - 6, left + bx + w2 + 8, top + by + rows + 20)).resize(
                ((w2 + 16) * 6, (rows + 26) * 6), Image.NEAREST).save(out / ('craft_%d_slot%d_crop.png' % (n, slot)))
sys.exit(1 if failed else 0)
