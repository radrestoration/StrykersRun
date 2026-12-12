#!/usr/bin/env python3
"""The player's rules (src/player.s) against what the BBC listing says happens (worked out by hand from update_player,
move_mover and the gravity code; not compared with a running BBC)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

UP, DOWN, RIGHT, LEFT = 1, 2, 4, 8
game = Game(sys.argv[1])
mem, sym = game.cpu.m, game.sym


def reset():
    game.call('movers_reset')
    for slot in range(1, 11):                   # nothing in the way
        mem[sym['movers_x_hi'] + slot] = 0xff
    game.call('player_reset')
    mem[sym['player_x']], mem[sym['player_x'] + 1] = 100, 0


def run(keys, passes):
    """-> [(movers_y, frame and flip, move_x) a pass]"""
    out = []
    for _ in range(passes):
        game.cpu.a = keys
        game.call('player_pass')
        game.call('player_after')
        out.append((mem[sym['player_y']], mem[sym['frame_flip']], mem[sym['move_x']]))
    return out


ARC = [30, 35, 39, 42, 44, 45, 45, 44, 42, 39, 35, 30, 24]

# walking: a column every other pass, six frames round
reset()
walk = run(RIGHT, 24)
assert [m for _, _, m in walk] == [1, 0] * 12
assert [f for _, f, m in walk if m] == [1, 2, 3, 4, 5, 0] * 2
reset()
assert [m for _, f, m in run(LEFT, 6)] == [0xff, 0] * 3 and mem[sym['frame_flip']] & 0x80

# up crouches, releasing it jumps: straight up when standing
reset()
assert run(UP, 6) == [(24, 9, 0)] * 6
arc = run(0, 13)                                # six passes of UP: this one is a ground pass again
assert [y for y, _, _ in arc] == ARC, arc
assert [f for _, f, _ in arc] == [10] * 12 + [11] and all(m == 0 for _, _, m in arc)

# a running jump keeps its direction whatever is held in the air, a column every pass
reset()
run(RIGHT, 2)
run(RIGHT | UP, 2)
air = run(RIGHT, 1)
assert air[0] == (30, 10, 1), air
air += run(LEFT, 12)
assert [y for y, _, _ in air] == ARC and [m for _, _, m in air] == [1] * 13, air

# crouching
reset()
assert run(DOWN, 4) == [(24, 13, 0)] * 4
assert run(0, 2)[-1] == (24, 0, 0)

# the left edge of the world
reset()
mem[sym['at_left_edge']] = 1
assert all(m == 0 for _, _, m in run(LEFT, 8))
print('walking, jumping (apex %d rows up, 13 passes), crouching and the left edge: as the listing' % (max(ARC) - 24))
