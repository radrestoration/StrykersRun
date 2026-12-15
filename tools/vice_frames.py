#!/usr/bin/env python3
"""Consecutive frames from one VICE run (no window, no sound), and each compared with what the world data says should
be there. Rows with sprites in (the figures, the player) are left out; the ground below them is checked.

  tools/vice_frames.py [--keys N] [--model c64c|ntsc] [--first PASSFRAME] [--count N] [--step N]

Frames are taken at the bottom interrupt (the picture just drawn), through the monitor."""
import argparse
import os
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcworld  # noqa: E402
import pack  # noqa: E402
from c64test import Game  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
ap = argparse.ArgumentParser()
ap.add_argument('--keys', type=int, default=4)
ap.add_argument('--model', default='c64c')
ap.add_argument('--first', type=int, default=200)
ap.add_argument('--count', type=int, default=300)
ap.add_argument('--step', type=int, default=1)
a = ap.parse_args()
out = ROOT / 'build' / ('frames-%d-%s' % (a.keys, a.model))
shutil.rmtree(out, ignore_errors=True)
out.mkdir(parents=True)
build = out / 'prg'
subprocess.run(['make', '-s', 'REDUX=', 'B=%s' % build, 'AUTOKEYS=%d' % a.keys], cwd=ROOT, check=True, capture_output=True)
game = Game(build)
mon = []
for i in range(a.count):
    mon += ['break exec $%04x' % game.sym['irq_bottom'], 'ignore %d %d' % (i + 1, a.first + i * a.step - 1),
            'command %d "screenshot \\"%s/f%04d\\" 2; delete %d; x"' % (i + 1, out, i, i + 1)]
mon[-1] = mon[-1].replace('; x"', '; quit"')
(out / 'mon.txt').write_text('\n'.join(mon) + '\n')
env = {k: v for k, v in os.environ.items() if k not in ('DISPLAY', 'WAYLAND_DISPLAY')}
subprocess.run(['timeout', '600', 'x64sc', '-default', '-console', '+saveres', '-sounddev', 'dummy', '-warp', '-seed', '1',
                '+autostart-delay-random', '-autostartprgmode', '1', '-model', a.model, '-limitcycles', '900000000',
                '-moncommands', str(out / 'mon.txt'), '-8', str(build / 'strykers.d64'), str(build / 'game.prg')], env=env, capture_output=True)
frames = sorted(out.glob('f*.png'))
if not frames:
    sys.exit('no frames from VICE')

# ---- what should be there
game.call('column_init')
world = bbcworld.world()
cache = {}


def column(x):
    if x not in cache:
        px = bbcworld.pixels(world, x)
        game.section_for(x)
        game.poke16('colx', x)
        game.call('build_column')
        colours = game.peek('colbuf', 25)
        cache[x] = [[(14 if y < 116 else 8) if pack.code(p) == 0 else (None, 0, 5, colours[y // 8])[pack.code(p)]
                     for p in px[y]] for y in range(200)]
    return cache[x]


def expect(view, x, y):
    """The C64 colour at hires (x, y) of the window for view (BBC column)."""
    p = (x - 4) // 2 + 2 * view         # world multicolour pixel
    return column(p // 4)[y][p % 4]


first = Image.open(frames[0]).convert('RGB')
W, H = first.size
LEFT, TOP = 32, 35 if a.model != 'ntsc' else 23
PEPTO = [(0, 0, 0), (255, 255, 255), (104, 55, 43), (112, 164, 178), (111, 61, 134), (88, 141, 67), (53, 40, 121),
         (184, 199, 111), (111, 79, 37), (67, 57, 0), (154, 103, 89), (68, 68, 68), (108, 108, 108),
         (154, 210, 132), (108, 94, 181), (149, 149, 149)]
palette = {}


def index(rgb):
    if rgb not in palette:
        palette[rgb] = min(range(16), key=lambda i: sum((p - q) ** 2 for p, q in zip(PEPTO[i], rgb)))
    return palette[rgb]


def mismatches(im, view, rows, step=1):
    bad = []
    for y in rows:
        for x in range(9, 311, step):
            if index(im.getpixel((LEFT + x, TOP + y))) != expect(view, x, y):
                bad.append((x, y))
    return bad


# VICE's own colours for each C64 colour: learnt from the first frame once it is lined up
# the whole level, on rows that differ from place to place (the mountains alone repeat); both parities of the view
view = min(range(0, 7367), key=lambda v: len(mismatches(first, v, (24, 61, 90, 135, 160 - 16, 183), 23)))
view = min(range(max(view - 20, 0), view + 20), key=lambda v: len(mismatches(first, v, (24, 61, 90, 101, 135, 190), 5)))
vote = {}
for y in range(0, 140, 2):
    for x in range(9, 311, 3):
        vote.setdefault(first.getpixel((LEFT + x, TOP + y)), Counter())[expect(view, x, y)] += 1
for y in range(180, 200):
    for x in range(9, 311, 3):
        vote.setdefault(first.getpixel((LEFT + x, TOP + y)), Counter())[expect(view, x, y)] += 1
palette.update({rgb: c.most_common(1)[0][0] for rgb, c in vote.items()})
learnt = set(vote)                      # colours not in this frame are learnt when they first appear

print('  first frame is at view column', view)
CHECK = list(range(0, 144)) + list(range(177, 199))       # (row 199 is still being drawn when the picture is taken)
bad_frames = 0
blank = 0
for n, f in enumerate(frames):
    im = Image.open(f).convert('RGB')
    if len(im.crop((LEFT, TOP, LEFT + 320, TOP + 200)).getcolors(4096)) == 1:
        blank += 1                              # loading: the screen is off
        continue
    # the captures are not evenly spaced: look near the last place first, then wider
    for reach in (12, 60, 200, 700, 7400):
        view = min(range(max(view - 6, 0), min(view + reach, 7367)), key=lambda v: len(mismatches(im, v, (20, 33, 90, 101, 109, 131, 181, 196), 5)))
        new = {}
        for y in CHECK[::2]:
            for x in range(9, 311, 3):
                rgb = im.getpixel((LEFT + x, TOP + y))
                if rgb not in learnt:
                    new.setdefault(rgb, Counter())[expect(view, x, y)] += 1
        for rgb, c in new.items():
            if sum(c.values()) > 8:
                palette[rgb] = c.most_common(1)[0][0]
                learnt.add(rgb)
        bad = mismatches(im, view, CHECK)
        if len(bad) < 500:
            break
    bad = [(x, y) for x, y in bad if not (y < 8 and 8 <= x < 20)]      # the lives digit
    if a.keys & 32 or a.keys & 1:               # a jumping player is allowed for
        bad = [(x, y) for x, y in bad if not 150 <= x < 190]
    if bad:
        bad_frames += 1
        pairs = Counter((index(im.getpixel((LEFT + x, TOP + y))), expect(view, x, y)) for x, y in bad).most_common(4)
        xs, ys = [p[0] for p in bad], [p[1] for p in bad]
        if bad_frames <= 14:
            print('  %s view %d: %d pixels wrong, x %d-%d, rows %d-%d' % (f.name, view, len(bad), min(xs), max(xs),
                                                                    min(ys), max(ys)), '(shown, expected):', pairs)
print('%d frames checked up to view column %d: %d with something wrong (%d blank, loading)'
      % (len(frames) - blank, view, bad_frames, blank))
