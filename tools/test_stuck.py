#!/usr/bin/env python3
"""The port's one deliberate change to the rules: a friend standing in front of an enemy no longer lets the player walk
into the enemy and stick there.     test_stuck.py BUILD"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

RIGHT = 4
game = Game(sys.argv[1])
mem, sym = game.cpu.m, game.sym


def put(slot, kind, x, y=24):
    mem[sym['movers_type'] + slot] = kind
    mem[sym['movers_x_lo'] + slot], mem[sym['movers_x_hi'] + slot] = x & 255, x >> 8
    mem[sym['movers_y'] + slot] = y
    mem[sym['movers_frame'] + slot] = 0


def run(setup, passes=40):
    game.call('movers_reset')
    for slot in range(1, 11):
        mem[sym['movers_x_hi'] + slot] = 0xff
    game.call('player_reset')
    setup()
    x, lost = 100, 0
    for _ in range(passes):
        mem[sym['player_x']], mem[sym['player_x'] + 1] = x & 255, x >> 8
        before = mem[sym['lives']]
        game.cpu.a = RIGHT
        game.call('player_pass')
        x += mem[sym['move_x']] == 1
        mem[sym['player_x']], mem[sym['player_x'] + 1] = x & 255, x >> 8
        game.call('player_after')
        lost += before - mem[sym['lives']]
        mem[sym['view_right']], mem[sym['view_right'] + 1] = (x + 41) & 255, (x + 41) >> 8
        mem[sym['rnd_lo']], mem[sym['rnd_hi']] = 0xff, 0xff     # no one chooses to fire
        mem[sym['view_left']], mem[sym['view_left'] + 1] = (x - 38) & 255, (x - 38) >> 8
        game.call('movers_pass')                # so that the skeleton fades
    return x, lost


def friend_then_enemy():
    put(7, 0x01, 108)           # an ally (a higher slot: found first) ...
    put(2, 0x83, 110)           # ... in front of an enemy


def enemy_on_top():
    put(2, 0x83, 103)           # already overlapping, as one appearing there would be


for name, setup in (('friend in front of an enemy', friend_then_enemy), ('an enemy on top of the player', enemy_on_top)):
    x, lost = run(setup)
    assert lost == 1 and x > 111, (name, x, lost)
    print('%s: it dies, one life lost, and on we go (to column %d)' % (name, x))
