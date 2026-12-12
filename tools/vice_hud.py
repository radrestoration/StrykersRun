#!/usr/bin/env python3
"""Does the HUD row hold still? Consecutive frames from a Redux build (VICE, no window, no sound): the shield bar's ends
and the score's pixels must be at the same columns in every frame.   tools/vice_hud.py [--keys N] [--first N] [--count N]"""
import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
ap = argparse.ArgumentParser()
ap.add_argument('--keys', type=int, default=4)
ap.add_argument('--first', type=int, default=400)
ap.add_argument('--count', type=int, default=40)
ap.add_argument('--model', default='c64c')
a = ap.parse_args()
out = ROOT / 'build' / ('hud-%d-%s' % (a.keys, a.model))
shutil.rmtree(out, ignore_errors=True)
out.mkdir(parents=True)
build = out / 'prg'
subprocess.run(['make', '-s', 'REDUX=1', 'B=%s' % build, 'AUTOKEYS=%d' % a.keys], cwd=ROOT, check=True, capture_output=True)
game = Game(build)
mon = []
for i in range(a.count):
    mon += ['break exec $%04x' % game.sym['irq_bottom'], 'ignore %d %d' % (i + 1, a.first + i - 1),
            'command %d "screenshot \\"%s/f%04d\\" 2; delete %d; x"' % (i + 1, out, i, i + 1)]
mon[-1] = mon[-1].replace('; x"', '; quit"')
(out / 'mon.txt').write_text('\n'.join(mon) + '\n')
env = {k: v for k, v in os.environ.items() if k not in ('DISPLAY', 'WAYLAND_DISPLAY')}
subprocess.run(['timeout', '600', 'x64sc', '-default', '-console', '+saveres', '-sounddev', 'dummy', '-warp', '-seed', '1',
                '+autostart-delay-random', '-autostartprgmode', '1', '-model', a.model, '-limitcycles', '900000000',
                '-moncommands', str(out / 'mon.txt'), '-8', str(build / 'strykers.d64'), str(build / 'game.prg')], env=env,
               capture_output=True)
frames = sorted(out.glob('f*.png'))
assert frames, 'no frames from VICE'
LEFT, TOP = 32, 35 if a.model != 'ntsc' else 23
GREEN = None
shapes = []
for f in frames:
    im = Image.open(f).convert('RGB')
    row = lambda y: [im.getpixel((LEFT + x, TOP + y)) for x in range(320)]      # noqa: E731
    sky = row(0)[200]
    # the whole bar, whatever its state (green filled, black empty, white flashing): what is not sky in its rows; the score and
    # the time: dark pixels in rows 2-6
    bar = sorted({x for y in (3, 4) for x, p in enumerate(row(y)) if 24 <= x < 96 and p != sky})
    dark = sorted({x for y in range(2, 7) for x, p in enumerate(row(y)) if sum(p) < 90 and x > 100})
    shapes.append((bar[0] if bar else None, bar[-1] if bar else None, tuple(x for x in dark if 150 <= x < 250)))
bars = {(s[0], s[1]) for s in shapes}
score = {s[2] for s in shapes}
print('%d frames: the whole bar spans %s; the score area has %d distinct looks' % (len(frames), sorted(bars, key=str), len(score)))
assert len(bars) == 1, 'the bar moved or changed length'
assert len(score) == 1, 'the score moved'
print('HUD holds still')
