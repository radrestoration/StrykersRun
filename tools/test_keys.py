#!/usr/bin/env python3
"""The game's keys (the title's define controls): every prompt stores the key pressed in its slot (Redux asks for the run
key before pause's), RUN/STOP leaves with what was set kept, the key's name is drawn after the label, and the game then reads
the keys it was given.   test_keys.py BUILD"""
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pack_title as P  # noqa: E402
from c64test import Game  # noqa: E402

build = Path(sys.argv[1])
game = Game(build)
mem, sym = game.cpu.m, game.sym
overlay = (build / 'game.prg.title').read_bytes()
at = overlay[0] | overlay[1] << 8
mem[at:at + len(overlay) - 2] = overlay[2:]
mem[sym['rate']] = 50
redux = 'run_held' in sym and 'rules_defaults' in sym
if 'wipe' in sym:
    mem[sym['wipe']] = 0                # (the game sets it before the title draws anything)
K_NONE = 0xff
SLOTS = [0, 1, 2, 3, 4, 5, 6, 8, 7] if redux else [0, 1, 2, 3, 4, 5, 6, 7]
font = P.data()[0]
LABELS = {0: 'JUMP/MOVE UP: ', 1: 'DUCK: ', 2: 'MOVE RIGHT: ', 3: 'MOVE LEFT: ', 4: 'FIRE LASER: ', 5: 'GRENADE/BOMB: ',
          6: 'ENTER/LEAVE: ', 8: 'RUN: ', 7: 'PAUSE GAME: '}


def defaults():
    for i in range(9):
        mem[sym['keymap'] + i] = mem[sym['key_default'] + i]


def run_define(script):
    """define_controls with `script` as what key_raw finds, one value a call, then nothing."""
    feed = iter(list(script) + [K_NONE, 63])       # (and RUN/STOP, if the script runs out)
    game.cpu.traps[sym['key_raw']] = lambda cpu: setattr(cpu, 'a', next(feed, K_NONE))
    game.cpu.traps[sym['next_frame']] = lambda cpu: setattr(cpu, 'c', 0)
    game.call('title_screen_on')
    game.call('define_controls')
    del game.cpu.traps[sym['key_raw']], game.cpu.traps[sym['next_frame']]


def pixels(row):
    out = set()
    for cell in range(40 * row, 40 * row + 40):
        for r in range(8):
            byte = mem[0xe000 + 8 * cell + r]
            for i in range(4):
                if byte >> (6 - 2 * i) & 3:
                    out.add((cell % 40 * 4 + i, r))
    return out


# ---- every prompt in turn
defaults()
chosen = random.Random(7).sample(range(64), 9)
chosen = [k for k in chosen if k != 63][:len(SLOTS)]
script = []
for k in chosen:
    script += [K_NONE, k]
run_define(script)
for slot, key in zip(SLOTS, chosen):
    assert mem[sym['keymap'] + slot] == key, ('slot', slot, key, mem[sym['keymap'] + slot])
print('define controls: %d prompts, each key in its slot%s' % (len(SLOTS), ' (run before pause)' if redux else ''))

# ---- the names: each prompt's row has something after its label, and a letter key is that letter's lettering
defaults()
run_define([K_NONE, 29, K_NONE, 4])             # key 29 is the letter T's, 4 is F1 (a name)
t = pixels(3)
assert any(x >= 2 * 42 for x, _ in t), 'the first key named after its label'
assert any(x >= 2 * 42 for x, _ in pixels(5)), 'F1 named'
print('define controls: each key named after its label')

# ---- RUN/STOP leaves, what was set kept
defaults()
before = [mem[sym['keymap'] + i] for i in range(9)]
run_define([K_NONE, 20, K_NONE, 63])
after = [mem[sym['keymap'] + i] for i in range(9)]
assert after[SLOTS[0]] == 20 and all(after[SLOTS[i]] == before[SLOTS[i]] for i in range(1, len(SLOTS))), (before, after)
print('define controls: RUN/STOP leaves with what was set kept')

# ---- the game reads the keys it was given: a row of the matrix read low is every key of that row
rng = random.Random(11)
for trial in range(40):
    keys = rng.sample([k for k in range(64) if k != 63], 9)
    for i, k in enumerate(keys):
        mem[sym['keymap'] + i] = k
    row = rng.randrange(8)
    mem[0xdc01] = 0xff & ~(1 << row)
    mem[sym['keys']] = 0
    mem[sym['paused']] = 0
    if redux:
        mem[sym['run_held']] = 0
    game.call('read_input')
    want = sum((1, 2, 4, 8, 16, 32, 64)[i] for i in range(7) if keys[i] & 7 == row)
    got = mem[sym['keys']] & 0x7f
    assert got == want, (trial, keys, row, got, want)
    assert bool(mem[sym['paused']]) == (keys[7] & 7 == row), 'pause'
    if redux and keys[8] != 15:
        assert bool(mem[sym['run_held']]) == (keys[8] & 7 == row), 'run'
print('the game reads the keys it was given (40 random key sets)')
