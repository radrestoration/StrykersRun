#!/usr/bin/env python3
"""How fast the game really runs, from VICE (no window, no sound): a build with keys held runs 1500 passes, then the
emulator's monitor saves its counters.   tools/vice_speed.py"""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNS = (('walking right', 4), ('walking right, shooting', 4 | 128), ('walking right, jumping', 4 | 32),
        ('jumping speed all the way', 4 | 16),
        ('walking, 16.7 a second', 4 | 64))
MACHINES = (('PAL', 'c64c', 50.12), ('NTSC', 'ntsc', 59.83))
env = {k: v for k, v in os.environ.items() if k not in ('DISPLAY', 'WAYLAND_DISPLAY')}

for machine, model, hz in MACHINES:
  for name, keys in RUNS:
    out = ROOT / 'build' / ('speed-%d' % keys)
    subprocess.run(['make', '-s', 'REDUX=', 'B=%s' % out, 'AUTOKEYS=%d' % keys], cwd=ROOT, check=True, capture_output=True)
    sym = {line.split()[2][1:]: int(line.split()[1], 16) for line in (out / 'game.lbl').read_text().splitlines()}
    dump = out / 'counters.bin'
    dump.unlink(missing_ok=True)
    start = sym['t_passes']
    (out / 'mon.txt').write_text('break exec $%04x\ncommand 1 "save \\"%s\\" 0 $%04x $%04x; quit"\n'
                                 % (sym['test_done'], dump, start, start + 7))
    subprocess.run(['timeout', '300', 'x64sc', '-default', '-console', '+saveres', '-sounddev', 'dummy', '-warp',
                    '-autostartprgmode', '1', '-model', model, '-limitcycles', '200000000',
                    '-moncommands', str(out / 'mon.txt'), '-8', str(out / 'strykers.d64'), str(out / 'game.prg')], env=env, capture_output=True)
    if not dump.exists():
        sys.exit('%s: no counters from VICE' % name)
    d = dump.read_bytes()[2:]
    passes, stalls, frames, missed = (d[i] | d[i + 1] << 8 for i in (0, 2, 4, 6))
    print('%-5s %-28s %5.1f passes a second shown (%d of %d held, %.1f%%); passes that took more than a frame: %d'
          % (machine, name, (passes - stalls) / (frames / hz), stalls, passes, 100 * stalls / passes, missed))
