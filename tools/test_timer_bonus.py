#!/usr/bin/env python3
"""The timer's bonus at the headquarters, the port against the BBC game's own routine: the same score for the same time,
counting up (under and over the par) and down.   BBC_ORACLE=... test_timer_bonus.py BUILD MODE"""
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcref  # noqa: E402
from c64test import Game  # noqa: E402

build, mode = sys.argv[1], int(sys.argv[2])
bbc, c64 = bbcref.Game(), Game(build)
c64.call('column_init')
mem, sym = c64.cpu.m, c64.sym
mem[sym['timer_limit']], mem[sym['timer_limit'] + 1] = 0x09, 0x00       # (set at a game's start: 15 minutes)
rng = random.Random(5)
checked = 0
for trial in range(60):
    hi, lo = rng.choice([0, 1, 2, 5, 8, 9]), rng.randrange(100)
    lo = (lo // 10) << 4 | lo % 10
    score = [rng.randrange(10) for _ in range(6)]
    if trial % 7 == 0:
        score = [0, 9, 9, 9, 9, 0]            # (carries all the way up)
    bbc.set('timer_mode', mode)
    bbc.set('timer_hi', hi)
    bbc.set('timer_lo', lo)
    for i, d in enumerate(score):
        bbc.set('game_over_text', 0x6c + 6 * d, 20 + i)
    mem[sym['timer_mode']], mem[sym['timer_hi']], mem[sym['timer_lo']] = mode, hi, lo
    for i, d in enumerate(score):
        mem[sym['score'] + i] = d
    bbc.cpu.bank = 7
    bbc.call('timer_bonus')
    bbc.cpu.bank = 4
    c64.call('timer_bonus')
    want = [(bbc.get('game_over_text', 20 + i) - 0x6c) // 6 for i in range(6)]
    got = [mem[sym['score'] + i] for i in range(6)]
    assert want == got, (trial, hi, lo, score, want, got)
    checked += 1
print('time bonus, mode %d: %d trials, the same score and the same timer left' % (mode, checked))
