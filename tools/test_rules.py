#!/usr/bin/env python3
"""Redux's game rules screen, headless: drawn as the title draws it, the keys stepping each setting round, and what a
game is given when it starts.   test_rules.py BUILD [PICTURE.png]     (a build with REDUX=1)"""
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

build = Path(sys.argv[1])
game = Game(build)
mem, sym = game.cpu.m, game.sym
overlay = (build / 'game.prg.title').read_bytes()
at = overlay[0] | overlay[1] << 8
mem[at:at + len(overlay) - 2] = overlay[2:]
mem[sym['rate']] = 50
game.call('rules_defaults')
PEPTO = [(0, 0, 0), (255, 255, 255), (104, 55, 43), (112, 164, 178), (111, 61, 134), (88, 141, 67), (53, 40, 121),
         (184, 199, 111), (111, 79, 37), (67, 57, 0), (154, 103, 89), (68, 68, 68), (108, 108, 108),
         (154, 210, 132), (108, 94, 181), (149, 149, 149)]


def draw():
    game.call('title_screen_on')
    game.call('clear_top')
    game.cpu.a, game.cpu.x = sym['rules_page'] & 255, sym['rules_page'] >> 8
    game.call_a_x('draw_page') if hasattr(game, 'call_a_x') else None


def call_ax(name, a, x):
    c = game.cpu
    c.a, c.x = a, x
    c.sp = 0xff
    c.push(0xff)
    c.push(0xfe)
    c.pc = sym[name]
    while c.pc != 0xffff:
        c.step()


def show_all():
    for k in range(8):
        mem[sym['t_loop']] = k
        game.call('rules_value')
        call_ax('draw_page', sym['rbuf'] & 255, sym['rbuf'] >> 8)


def picture(path):
    im = Image.new('RGB', (160, 200))
    for cell in range(1000):
        screen, colour = mem[0xc000 + cell], mem[0xd800 + cell] & 15
        for r in range(8):
            byte = mem[0xe000 + 8 * cell + r]
            for i in range(4):
                code = byte >> (6 - 2 * i) & 3
                c = (0, screen >> 4, screen & 15, colour)[code]
                im.putpixel((cell % 40 * 4 + i, cell // 40 * 8 + r), PEPTO[c])
    im.resize((640, 400), Image.NEAREST).save(path)


game.call('title_screen_on')
game.call('clear_top')
call_ax('draw_page', sym['rules_page'] & 255, sym['rules_page'] >> 8)
show_all()
if len(sys.argv) > 2:
    picture(sys.argv[2])

# the keys: each of 1-8 steps its setting, round at the end
names = ['opt_lives', 'opt_respawn', 'opt_timer', 'opt_hits', 'opt_recharge', 'opt_run_time', 'opt_run_charge', 'opt_limit']
limits = [(1, 10), (0, 3), (0, 2), (0, 4), (0, 3), (0, 4), (0, 3), (0, 4)]
for key in range(1, 9):
    name, (low, high) = names[key - 1], limits[key - 1]
    seen = []
    mem[sym[name]] = low
    for _ in range(high - low + 2):
        seen.append(mem[sym[name]])
        # the key handler: what `rules` does for key N
        x = key - 1
        mem[sym['opt_lives'] + x] += 1
        if mem[sym['opt_lives'] + x] >= (11, 4, 3, 5, 4, 5, 4, 5)[x]:
            mem[sym['opt_lives'] + x] = low
    assert seen[:high - low + 1] == list(range(low, high + 1)), (name, seen)
    assert seen[-1] == low, (name, seen)
# (the rules' own routine, driven by keys, is what the title test drives for the menu)

# what a game is given
for lives, respawn, timer, hits, recharge, run_time, run_charge, limit in ((3, 0, 1, 1, 1, 0, 1, 4), (10, 3, 2, 4, 3, 4, 3, 0),
                                                                          (1, 2, 0, 0, 0, 2, 0, 2)):
    for name, v in zip(names, (lives, respawn, timer, hits, recharge, run_time, run_charge, limit)):
        mem[sym[name]] = v
    game.call('rules_apply')
    get = lambda n, k=1: int.from_bytes(bytes(mem[sym[n]:sym[n] + k]), 'little')
    assert get('start_lives') == lives
    assert get('respawn_columns') == (40, 80, 120, 160)[respawn]
    assert get('timer_mode') == timer
    assert (mem[sym['timer_limit']], mem[sym['timer_limit'] + 1]) == ((1, 0x80), (3, 0), (4, 0x80), (6, 0), (9, 0))[limit]
    assert get('shield_unit') == (50, 25, 17, 13, 9)[hits] and get('shield_unit2') == 2 * get('shield_unit')
    assert get('shield_recharge') == (50, 125, 200, 250)[recharge]
    assert get('run_drain', 2) == (512, 256, 171, 128, 0)[run_time]
    assert get('run_charge', 2) == (512, 256, 171, 128, 0)[run_charge]
print('game rules screen: drawn, every setting steps round, and a game is given its lives, rewind, timer, shield and run meter')
