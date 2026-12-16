#!/usr/bin/env python3
"""A craft in the air, as the emulated machine really draws it (VICE, no window, no sound): is each picture whole, in the
right shape, and nothing else drawn round it?

  tools/vice_craft.py BUILD [--frames N ...] [--y SLOT=ROWS ...]

BUILD is a build made with AUTOKEYS=0 (it starts at once, in the game): `make REDUX= B=build/test/aid AUTOKEYS=0`.
At each frame the screenshot is taken at the bottom interrupt (the picture just drawn). --y puts the enemy helicopter
SLOT at ROWS rows above the ground (in the monitor, once, at the first frame, then the game moves it on its own), to see
it at other heights. The mover's kind and facing are read from the machine; where it is on the screen is found by
searching for the best match with the picture the packer made.

The machine is run twice, the same way, but in the second run the helicopters' own sprite columns are moved into the
left border at the top of each frame that is shot: the pixels that differ between the two screenshots are the helicopters' and nothing
else, so the scenery behind a craft (black outlines of hills and buildings) and the soldiers below are never taken for
part of it."""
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
ap.add_argument('--again', action='store_true', help='look at the screenshots of the last run again, without running')
ap.add_argument('--out', default='build/hw', help='where the screenshots and dumps go (one folder to a run at a time)')
a = ap.parse_args()
build = Path(a.build)
sym = {}
for line in (build / 'game.lbl').read_text().splitlines():
    _, addr, name = line.split()
    sym[name[1:]] = int(addr, 16)
out = ROOT / a.out
rel = out.relative_to(ROOT).as_posix()
out.mkdir(parents=True, exist_ok=True)
for f in out.glob('craft_*'):
    if not a.again:
        f.unlink()
first, end = sym['movers_type'], sym['movers_frame'] + 33     # (the five arrays lie one after the other)
assert all(sym[k] == first + 34 * j for j, k in enumerate(('movers_type', 'movers_x_lo', 'movers_x_hi', 'movers_y',
                                                           'movers_frame')))
last = len(a.frames) - 1


SLOTS = (10, 11)     # the helicopters' slots


def run_vice(off=None):
    """One run. off: for the second run, each shot frame's pokes that move the helicopters' own columns off the screen
    (from the first run's dumps), put in at the top of that frame, so that the pixels that differ between the two
    runs' screenshots are the helicopters' and nothing else's (not the scenery behind, not the soldiers below). Each
    frame's checkpoints hang on its top interrupt, whose checkpoint switches the others on: so they are all in the one
    frame (counted by the top interrupt alone)."""
    mon, cmds, cp = [], [], 0

    def add(addr, ignore=0, cmd='', on=True):
        nonlocal cp
        cp += 1
        mon.append('break exec $%04x' % addr)
        if ignore:
            mon.append('ignore %d %d' % (cp, ignore))
        cmds.append((cp, cmd, on))
        return cp
    pokes = ''
    for spec in a.type:
        slot, t = (int(v) for v in spec.split('='))
        pokes += '>%04x %02x; ' % (sym['movers_type'] + slot, t)
    for spec in a.y:
        slot, rows = (int(v) for v in spec.split('='))
        pokes += '>%04x %02x; ' % (sym['movers_y'] + slot, 24 + rows)
    tag = '' if off is None else '_ref'
    # The frames are counted by one checkpoint at the top interrupt at a time: each step's own. Its frame's bottom
    # checkpoint switches on the next step's, with the count of frames to it. (With several at one address VICE's counts
    # drift apart, and one switched on while its address is being hit is hit at once.)
    assert a.frames == sorted(set(a.frames)) and (not pokes or a.poke < a.frames[0])
    steps = ([(a.poke, None)] if pokes else []) + [(n, n) for n in a.frames]
    tops = [add(sym['irq_top'], on=False) for _ in steps]
    for i, ((f, n), top) in enumerate(zip(steps, tops)):
        if i + 1 < len(steps):
            gap = steps[i + 1][0] - f - 1
            nxt = ('ignore %d %d; ' % (tops[i + 1], gap) if gap else '') + 'enable %d; x' % tops[i + 1]
        else:
            nxt = 'quit'
        later = []
        if n is not None and off is None:
            # (a checkpoint's command may hold one quoted name: so one save each)
            later.append(add(sym['irq_zone1'], on=False))
            cmds[-1] = (later[-1], 'save \\"%s/craft_%d.v\\" 0 $%04x $%04x; delete %d; x'
                        % (rel, n, sym['view'], sym['col_slot'] + 5, later[-1]), False)
            later.append(add(sym['irq_hills'], on=False))
            cmds[-1] = (later[-1], 'bank io; save \\"%s/craft_%d.d\\" 0 $d000 $d015; bank cpu; delete %d; x'
                        % (rel, n, later[-1]), False)
        later.append(add(sym['irq_bottom'], on=False))
        shot = '' if n is None else 'screenshot \\"%s/craft_%d%s\\" 2; ' % (rel, n, tag)
        cmds[-1] = (later[-1], '%sdelete %d; %s' % (shot, later[-1], nxt), False)
        en = ''.join('enable %d; ' % k for k in later)
        if n is None:
            c = '%s%sdelete %d; x' % (pokes, en, top)
        elif off is None:
            c = 'save \\"%s/craft_%d.m\\" 0 $%04x $%04x; %sdelete %d; x' % (rel, n, first, end, en, top)
        else:
            c = 'bank io; %sbank cpu; %sdelete %d; x' % (off.get(n, ''), en, top)
        cmds[top - 1] = (top, c, False)
    for k, c, on in cmds:
        mon.append('command %d "%s"' % (k, c))
        if not on:
            mon.append('disable %d' % k)
    if steps[0][0] > 1:
        mon.append('ignore %d %d' % (tops[0], steps[0][0] - 1))
    mon.append('enable %d' % tops[0])
    (out / ('craft_mon%s.txt' % tag)).write_text('\n'.join(mon) + '\n')
    env = {k: v for k, v in os.environ.items() if k not in ('DISPLAY', 'WAYLAND_DISPLAY')}
    subprocess.run(['timeout', '300', 'x64sc', '-default', '-console', '+saveres', '-sounddev', 'dummy', '-warp', '-refreshonbreak', '-model', a.model,
                    '-limitcycles', '900000000', '-moncommands', str(out / ('craft_mon%s.txt' % tag)), '-virtualdev8', '+drive8truedrive',
                    '+autostart-handle-tde', '-autostart', str(build / 'strykers.d64')], env=env, capture_output=True, cwd=ROOT)


def dump(n, name):
    if name in ('view', 'col_slot'):
        v = (out / ('craft_%d.v' % n)).read_bytes()[2:]
        return v[:2] if name == 'view' else v[sym['col_slot'] - sym['view']:]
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


if not a.again:
    run_vice()
off = {}
for n in a.frames:
    try:
        vic = (out / ('craft_%d.d' % n)).read_bytes()[2:]
        cols = dump(n, 'col_slot')
    except (OSError, IndexError):
        continue
    # (moved to x 0, in the left border, rather than switched off: the sprites' fetches, and so the game's timing, stay
    # the same)
    mine = [c for c, s in enumerate(cols) if s in SLOTS]
    off[n] = ''.join('>%04x 00; ' % (0xd004 + 2 * c) for c in mine) + '>d010 %02x; ' % (
        vic[0x10] & ~sum(4 << c for c in mine) & 0xff)
if off and not a.again:
    run_vice(off)

failed = 0
for n in a.frames:
    shot = out / ('craft_%d.png' % n)
    if not shot.exists():
        print('frame %d: no screenshot' % n)
        failed += 1
        continue
    im = Image.open(shot).convert('RGB')
    W, H = im.size
    ref_shot = out / ('craft_%d_ref.png' % n)
    ref = Image.open(ref_shot).convert('RGB') if ref_shot.exists() else None
    if ref is None:
        print('frame %d: no screenshot without the helicopters' % n)
        failed += 1
        continue
    typ, xl, xh, ym, fr = (dump(n, k) for k in ('movers_type', 'movers_x_lo', 'movers_x_hi', 'movers_y', 'movers_frame'))
    view = int.from_bytes(dump(n, 'view'), 'little')
    left, top = 32, (23 if a.model == 'ntsc' else 35)
    # the movers' black pixels: black here, and not the same in the run without them
    a_px = np.asarray(im)[top:top + 200, left:left + 320].astype(int)
    b_px = np.asarray(ref)[top:top + 200, left:left + 320].astype(int)
    changed = np.abs(a_px - b_px).sum(2) > 0
    # the columns the border covers (38 columns, while scrolling): every row the border's colour, in both
    border = np.asarray(ref)[0, 0].astype(int)
    shown = ~((np.abs(a_px - border).sum(2) == 0).all(0) & (np.abs(b_px - border).sum(2) == 0).all(0))
    # the player's sprites (0 and 1) are in front of the movers': what they cover is not looked at
    vic = (out / ('craft_%d.d' % n)).read_bytes()[2:]
    front = np.zeros(changed.shape, bool)
    for sp in (0, 1):
        if vic[0x15] >> sp & 1:
            sx = vic[2 * sp] | (vic[0x10] >> sp & 1) << 8
            sy = vic[2 * sp + 1]
            front[max(sy - 50, 0):max(sy - 50 + 21, 0), max(sx - 24, 0):max(sx, 0)] = True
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
        # where it is: the picture's shape (every pixel it draws, any colour) searched for among the pixels the movers
        # changed, over the rows it could be in. (Where the scenery behind has a pixel's colour, that pixel is not changed,
        # but it is few: the best match is still the place.)
        best = None
        for f in sorted(set(pack.figure_frames(kind)[:2])):
            for facing in (0, 1):
                px, w = expected(kind, enemy, f, facing)
                first = min(y for _, y in px)
                rows = max(y for _, y in px) + 1 - first
                C = np.zeros((rows, 2 * w), int)          # each screen pixel's colour code, 0 nothing
                for (X, Y), c in px.items():
                    C[Y - first, 2 * X:2 * X + 2] = c
                F = C > 0
                y_lo = max(175 - 31 - up + first - 6, 0)
                y_hi = min(175 - up + 6, 199)
                # (padded by the picture's width each side: at the screen's edges the picture is partly off it, and only
                # the part on it counts)
                h, w2 = F.shape
                region = np.pad(changed[y_lo:y_hi + 1].astype(float), ((0, 0), (w2, w2)))
                M = np.pad(np.tile(shown.astype(float), (y_hi + 1 - y_lo, 1)), ((0, 0), (w2, w2)))
                if region.shape[0] < h:
                    continue
                ny, nx = region.shape[0] - h + 1, region.shape[1] - w2 + 1
                integral = np.pad(region.cumsum(0).cumsum(1), ((1, 0), (1, 0)))
                box = integral[h:h + ny, w2:w2 + nx] - integral[:ny, w2:w2 + nx] - integral[h:h + ny, :nx] + integral[:ny, :nx]
                fb = np.fft.rfft2(F.astype(float)[::-1, ::-1], s=region.shape)

                def corr(img):
                    return np.fft.irfft2(np.fft.rfft2(img) * fb, s=region.shape)[h - 1:h - 1 + ny, w2 - 1:w2 - 1 + nx]
                on = corr(M)
                diff = box + on - 2 * corr(region)
                diff[on < F.sum() / 2] = np.inf       # (half of it or more off the screen: not looked for there)
                i = np.unravel_index(np.argmin(diff), diff.shape)
                if region.sum() < F.sum() / 2:      # (the pixels it changed: half of it or more off the screen)
                    continue
                if np.isfinite(diff[i]) and (best is None or diff[i] < best[0]):
                    best = (diff[i], f, facing, i[1] - w2, i[0] + y_lo, rows, w2, C)
        if best is None:
            print('frame %d: helicopter %d is (mostly) off the screen' % (n, slot))
            continue
        _, f, facing, bx, by, rows, w2, C = best
        # there, exactly: the sprite is in front, so each of its pixels shows its colour (black for code 1; for codes 2 and
        # 3 the one colour the pixels it changed show); and round it, 6 rows above to 8 below, the movers changed nothing
        # else (a row of the other half, a copy, a cut-off). Only the part on the screen.
        H, W2 = changed.shape
        cx = max(-bx, 0)
        C = C[:H - by, cx:W2 - bx]
        bx += cx
        shot = a_px[by:by + C.shape[0], bx:bx + C.shape[1]]
        moved = changed[by:by + C.shape[0], bx:bx + C.shape[1]]
        hidden = front[by:by + C.shape[0], bx:bx + C.shape[1]] | ~shown[bx:bx + C.shape[1]]
        wrong = (C == 1) & (shot.sum(2) >= 60)
        for code in (2, 3):
            at = C == code
            if not at.any():
                continue
            pick = shot[at & moved] if (at & moved).any() else shot[at]
            colours, counts = np.unique(pick.reshape(-1, 3), axis=0, return_counts=True)
            colour = colours[np.argmax(counts)]
            wrong |= at & (np.abs(shot - colour).sum(2) > 0)
        wrong &= ~hidden
        size = int(((C > 0) & ~hidden).sum())
        diff = int(wrong.sum())
        if diff:        # which of the picture's rows (counted from its first) are not as they should be
            print('  rows not as the picture: %s' % sorted(set(int(r) for r in np.nonzero(wrong)[0])))
        y0, x0 = max(by - 6, 0), max(bx - 8, 0)
        y1, x1 = min(by + rows + 8, H), min(bx + C.shape[1] + 8, W2)
        around = changed[y0:y1, x0:x1].copy()
        fy, fx = by - y0, bx - x0
        around[fy:fy + C.shape[0], fx:fx + C.shape[1]] &= C == 0
        around &= ~front[y0:y1, x0:x1]
        below = int(around.sum())
        verdict = 'whole' if diff == 0 and below <= 6 else 'WRONG'
        print('frame %d: helicopter slot %d type %d%s, %d rows up: picture %d facing %s at %d,%d: %d pixels, %d not as the '
              'picture, %d changed round it%s: %s' % (n, slot, kind, ' (enemy)' if enemy else '', up, f,
                                                    'left' if facing else 'right', bx, by, size, diff, below,
                                                    ' (%d behind the player or the border)' % int((hidden & (C > 0)).sum())
                                                    if (hidden & (C > 0)).any() else '', verdict))
        if verdict != 'whole':
            failed += 1
            im.crop((left + bx - 8, top + by - 6, left + bx + w2 + 8, top + by + rows + 20)).resize(
                ((w2 + 16) * 6, (rows + 26) * 6), Image.NEAREST).save(out / ('craft_%d_slot%d_crop.png' % (n, slot)))
sys.exit(1 if failed else 0)
