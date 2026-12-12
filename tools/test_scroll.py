#!/usr/bin/env python3
"""The scrolling engine, headless: drive `update`, `show` (the interrupt's part) and `get_ready` (the idle part) as the
main loop does, and read the shown screen back through the character sets.

  test_scroll.py BUILD [world | reverse]

world: fire held from the start of the world to its end (a column every pass), every 7th screen checked.
reverse: random running and turning, every screen checked, and the character use counts against the screen.
The screen is also checked after get_ready, which makes characters while that screen is still showing."""
import random
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcworld  # noqa: E402
import pack  # noqa: E402
from c64test import Game  # noqa: E402

PALETTE = [(0, 0, 0), (255, 255, 255), (129, 51, 56), (117, 206, 200), (142, 60, 151), (86, 172, 77), (46, 44, 155),
           (237, 241, 113), (142, 80, 41), (85, 56, 0), (196, 108, 113), (74, 74, 74), (123, 123, 123),
           (169, 255, 159), (112, 109, 235), (178, 178, 178)]
K_UP, K_DOWN, K_RIGHT, K_LEFT, K_FAST = 1, 2, 4, 8, 16

build = Path(sys.argv[1])
mode = sys.argv[2]
game = Game(build)
ref = Game(build)                     # builds single columns for the expected colours
game.call('column_init')
ref.call('column_init')
game.call('game_init')
mem, sym = game.cpu.m, game.sym
world = bbcworld.world()
columns = {}


def expected(x):
    if x not in columns:
        px = bbcworld.pixels(world, x)
        ref.section_for(x)
        pixels = bytes(sum(pack.code(p) << (6 - 2 * i) for i, p in enumerate(row)) for row in px)
        ref.poke16('colx', x)
        ref.call('build_column')
        assert ref.peek('pixbuf', 200) == pixels, x
        columns[x] = pixels, bytes(c | 8 for c in ref.peek('colbuf', 25))
    return columns[x]


def zone(cy):
    return 0 if cy < 13 else 1 if cy < 18 else 2


def screen():
    return 0xc000 + 0x400 * mem[sym['show_screen']]


def check(what):
    left = mem[sym['view']] | mem[sym['view'] + 1] << 8
    x0, base = left // 2, screen()
    assert mem[sym['d016_now']] == (0x14 if not left & 1 else 0x10), (what, left)
    for cx in range(40):
        pixels, colours = expected(x0 + cx)
        for cy in range(25):
            c = mem[base + cy * 40 + cx]
            a = 0xe000 + 0x800 * zone(cy) + 8 * c
            assert bytes(mem[a:a + 8]) == pixels[cy * 8:cy * 8 + 8], \
                '%s: view %d, wrong character at %d,%d' % (what, left, cx, cy)
            assert mem[0xd800 + cy * 40 + cx] == colours[cy], '%s: view %d, colour at %d,%d' % (what, left, cx, cy)
    assert not mem[sym['overflow']], 'a character set ran out at view %d' % left


def check_counts():
    """With nothing prepared or waiting to be let go, a character's count is the shown cells using it."""
    if mem[sym['prepared']] or mem[sym['stale']] or mem[sym['pend_dir']]:
        return False
    base = screen()
    for z, rows in enumerate((range(0, 13), range(13, 18), range(18, 25))):
        fixed = mem[sym['static_count'] + z]
        have = [0] * 256
        for cy in rows:
            for cx in range(40):
                have[mem[base + cy * 40 + cx]] += 1
        for c in range(fixed, 256):
            count = mem[sym['refl'] + 256 * z + c] | (mem[sym['refh'] + 256 * z + c] & 0x7f) << 8
            assert count == have[c], 'zone %d character %d: count %d, used %d' % (z, c, count, have[c])
    return True


stats = {'update': [], 'ready': [], 'show': []}
# cycles the main loop gets in one pass: two PAL frames, less the VIC-II's own, the splits' waiting and the sprites
PASS = 2 * (19656 - 1000 - 200 - 700)


def press(keys):
    """K_FAST is not a key: it is the test aid, and 16 is now fire. The movers are cleared away: this is about the
    scenery, and in the game one in the way can stop the player for good (as in the BBC's)."""
    mem[sym['keys']] = keys & 15
    mem[sym['run_fast']] = keys >> 4 & 1
    mem[sym['lives']] = 9
    for slot in range(1, 11):
        mem[sym['movers_x_hi'] + slot] = 0xff


def one_pass(keys, verify):
    press(keys)
    t = game.call('update')
    stats['update'].append(t)
    if mem[sym['want']]:
        t += game.call('show')
        stats['show'].append(t)
    if verify:
        check('after update')
    r = game.call('get_ready')
    if r > 5000:
        stats['ready'].append(r)
    if verify:
        check('after get_ready')
    return t, r


mem[sym['show_colour']] = 1
game.call('ask_show')
game.call('show')
check('start')
if mode == 'world':
    last = (3723 - 40) * 2
    n = 0
    while (mem[sym['view']] | mem[sym['view'] + 1] << 8) < last:
        one_pass(K_RIGHT | K_FAST, n % 7 == 0)
        n += 1
        assert n <= 2 * last             # (running into an enemy stops the player for that pass)
    check('end')
    print('world: %d passes to the last column, screens exact, no character set ran out, %d sections loaded on the way'
          % (n, game.loads))
    assert game.loads == 3, game.loads
    # and back over a boundary: no reload until well past it, either way
    def jump(column):
        mem[sym['view']], mem[sym['view'] + 1] = column & 255, column >> 8
        game.call('redraw')
    jump(2048 + 20)
    before = game.loads
    for target in (2048 - 20, 2048 + 20, 2048 - 20):
        jump(target)
        check('about the boundary')
    assert game.loads == before, 'reloaded just by crossing back and forth'
    print('  crossing back and forth at a boundary loads nothing')
    # the same run with preparation taking its real time: while it runs, the screen is not there to take
    for speed, keys in (('on foot', K_RIGHT), ('jumping / vehicle speed', K_RIGHT | K_FAST)):
        mem[sym['front']] = 0
        game.call('game_init')
        mem[sym['show_colour']] = 1
        game.call('ask_show')
        game.call('show')
        owed, held, stalled, passes = 0, 0, 0, 0
        while (mem[sym['view']] | mem[sym['view'] + 1] << 8) < last:
            press(keys)
            mem[sym['stalls']] = 0
            used = game.call('update')
            if mem[sym['want']]:
                used += game.call('show')
            stalled += mem[sym['stalls']]
            passes += 1
            owed -= max(PASS - used, 0)
            if owed <= 0:
                if held:
                    mem[sym['prepared']], held = held, 0
                else:
                    owed = max(owed, -PASS) + game.call('get_ready')
                    if owed > 0:
                        held, mem[sym['prepared']] = mem[sym['prepared']], 0
            assert passes < 3 * last
        print('  %-24s passes where the view had to wait: %d of %d (%.1f%%)'
              % (speed, stalled, passes, 100 * stalled / passes))
else:
    rng = random.Random(3)
    counted = 0
    for z in range(40):                      # get into scenery
        one_pass(K_RIGHT | K_FAST, False)
    keys = K_RIGHT | K_FAST
    for n in range(700):
        if rng.random() < 0.08:
            keys = rng.choice([K_RIGHT, K_LEFT, 0, K_RIGHT | K_FAST, K_LEFT | K_FAST, K_RIGHT | K_FAST,
                               K_RIGHT | K_UP, K_LEFT | K_UP, K_UP, K_DOWN, K_RIGHT, K_LEFT])
        one_pass(keys, True)
        # between a discard and the next preparation the counts must balance
        if rng.random() < 0.2:
            game.call('release_stale')
            game.cpu.a, mem[sym['prepared']] = mem[sym['prepared']], 0
            game.call('discard')
            counted += check_counts()
    print('reverse: 700 passes exact, counts balanced %d times' % counted)
    image = Image.new('RGB', (160, 200))
    for cx in range(40):
        for cy in range(25):
            c, colour = mem[screen() + cy * 40 + cx], mem[0xd800 + cy * 40 + cx] & 7
            for j in range(8):
                byte = mem[0xe000 + 0x800 * zone(cy) + 8 * c + j]
                for i in range(4):
                    sky = 14 if cy * 8 + j < 116 else 8
                    image.putpixel((cx * 4 + i, cy * 8 + j), PALETTE[(sky, 0, 5, colour)[byte >> (6 - 2 * i) & 3]])
    image.resize((960, 600), Image.NEAREST).save(build / 'scroll.png')
for name, label in (('ready', 'preparing the next screen'), ('show', 'the interrupt\'s pass')):
    v = sorted(stats[name])
    if v:
        print('  %-28s cycles: median %6d, 95%% %6d, worst %6d' % (label, v[len(v) // 2], v[len(v) * 95 // 100], v[-1]))
