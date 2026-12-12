#!/usr/bin/env python3
"""A reference build of the BBC game with chosen Redux (gameplay) features, for tools/test_vs_bbc.py:

  redux_oracle.py JUMP,FIRE        -> build/redux-oracle/build/gp-jump-fire.ssd (+ .symbols.json); print BBC_ORACLE=...
  redux_oracle.py ALL

Made as the BBC Makefile does it but not packed (the interpreter wants the raw files), from strykers-run's current
commit, in build/redux-oracle (a copy, so that repository is untouched). Needs its bin/baron."""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UPSTREAM = Path(__import__('os').environ.get('UPSTREAM', ROOT.parent / 'strykers-run'))
DIR = ROOT / 'build' / 'redux-oracle'
ALL = ['SHIELD', 'LIVES', 'TIMER', 'OPTIONS', 'RUN', 'JUMP', 'FIRE', 'ARMOUR']
OTHER = {'SKY_HELI': 1, 'DITHER_HILLS': 0, 'HUD_RUPTURE': 0}


def main(spec):
    chosen = ALL if spec == 'ALL' else [f for f in spec.upper().split(',') if f and f != 'NONE']
    timer_mode = 2 if 'TIMER2' in chosen else 1     # TIMER2: the timer counts down
    chosen = ['TIMER' if f == 'TIMER2' else f for f in chosen]
    for f in chosen:
        assert f in ALL, f
    if not (DIR / 'src').exists():
        DIR.mkdir(parents=True, exist_ok=True)
        archive = subprocess.run(['git', '-C', str(UPSTREAM), 'archive', 'HEAD'], check=True, capture_output=True).stdout
        subprocess.run(['tar', 'x', '-C', str(DIR)], input=archive, check=True)
        (DIR / 'bin').mkdir(exist_ok=True)
        subprocess.run(['cp', str(UPSTREAM / 'bin' / 'baron'), str(DIR / 'bin' / 'baron')], check=True)
    (DIR / 'build').mkdir(exist_ok=True)
    stem = 'gp-' + '-'.join(f.lower() for f in chosen) if chosen else 'gp-none'
    if timer_mode == 2:
        stem += '2'
    defs = [('RELEASE', 0), ('SHIFT', 0), ('SHIFT_END', 0), ('DEBUG_LIVES', 0), ('DEBUG_FULLREDRAW', 0)]
    defs += [('GAMEPLAY_' + f, (timer_mode if f == 'TIMER' else 1) if f in chosen else 0) for f in ALL]
    defs += list(OTHER.items()) + [('NMOS', 0), ('MODEL_B', 0), ('SWR_LOW', 0)]
    args = [str(DIR / 'bin' / 'baron'), '--warn', '2', '-o', 'build/%s.ssd' % stem, '--title', 'STRYKERS RUN', '--opt', '2']
    for k, v in defs:
        args += ['-D', '%s=%d' % (k, v)]
    args += ['--symbols', 'build/%s.symbols.json' % stem, '-v', 'src/main.6502']
    if not (DIR / 'build' / (stem + '.ssd')).exists():
        # (the build stamp's generated sources, as the Makefile makes them)
        subprocess.run(['python3', 'tools/build_stamp.py', 'build', stem + '.config'] + ['%s=%d' % kv for kv in defs],
                       cwd=DIR, check=False, capture_output=True)
        subprocess.run(['python3', 'tools/scrolltext.py', 'src/scrolltext.txt', 'build/scrolltext.6502'], cwd=DIR, check=True,
                       capture_output=True)
        with open(DIR / 'build' / (stem + '.lst'), 'w') as lst:
            r = subprocess.run(args, cwd=DIR, stdout=lst, stderr=subprocess.PIPE, text=True)
        if r.returncode:
            sys.exit('baron failed:\n' + r.stderr[-2000:])
    print('BBC_ORACLE=%s:%s' % (DIR / 'build', stem))


main(sys.argv[1])
