#!/usr/bin/env python3
"""Redux's HUD row, headless: the shield's bar (six cells, 4 pixels each, filled from the left, flashing white two passes
on and two off), the score, the time and the progress, as cells in both screens' first row.   test_hud.py BUILD"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

game = Game(sys.argv[1])
mem, sym = game.cpu.m, game.sym
game.call('column_init')
mem[sym['rnd_lo']] = 0
game.call('rules_defaults')
game.call('game_init')                  # (draws the view, and with it the HUD's glyphs and an empty row)
G_BAR = sym['G_BAR'] if 'G_BAR' in sym else 14
glyph_of = {mem[sym['hud_code'] + g]: g for g in range(20)}


def row(columns):
    a, b = [mem[0xc000 + c] for c in columns], [mem[0xc400 + c] for c in columns]
    assert a == b, 'both screens show the same HUD'
    return [glyph_of[v] for v in a]


def bar(shield, flash):
    mem[sym['shield']], mem[sym['shield_flash']] = shield, flash
    game.call('hud_update')
    return row(range(3, 9))


for shield, filled in ((50, 24), (49, 24), (25, 12), (10, 5), (1, 0), (0, 0)):
    cells = bar(shield, 0)
    assert all(G_BAR <= g <= G_BAR + 4 for g in cells), cells
    assert sum(g - G_BAR for g in cells) == filled, (shield, cells)
    assert cells == sorted(cells, reverse=True), 'filled from the left'
for flash in range(0, 12):
    cells = bar(30, flash)
    assert (cells == [G_BAR + 5] * 6) == bool(flash & 2), (flash, cells)
mem[sym['shield']], mem[sym['shield_flash']] = 50, 0
for i, d in enumerate((0, 1, 2, 3, 4, 5)):
    mem[sym['score'] + i] = d
mem[sym['timer_mode']], mem[sym['timer_hi']], mem[sym['timer_lo']], mem[sym['timer_frac']] = 1, 0x01, 0x23, 10
game.call('hud_update')
assert row(range(10, 16)) == [0, 1, 2, 3, 4, 5], 'the score'
t = row(range(17, 24))
assert t[:2] == [0, 2] and t[2] == 12 and t[3:5] == [0, 3] and t[5] == 13 and t[6] == 4, ('02:03.4 expected', t)
print('HUD: the bar fills from the left to its level and keeps its length, flashes white two passes on and two off; '
      'score and time (123 s = 02:03.4) as cells')
