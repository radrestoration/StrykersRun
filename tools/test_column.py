#!/usr/bin/env python3
"""build_column for every world column, forwards, then backwards and jumping about, against the BBC composition.
Pixel codes (nothing / black / green / coloured) must match exactly. Colours can differ where a character cell wants
more than one of its own; that is counted."""
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcworld  # noqa: E402
import pack  # noqa: E402
from c64test import Game  # noqa: E402

game = Game(sys.argv[1])
game.call('column_init')
world = bbcworld.world()
total = 3723
cache, cycles, wrong, coloured = {}, [], 0, 0


def check(x, count=False):
    global wrong, coloured
    game.section_for(x)
    game.poke16('colx', x)
    cycles_taken = game.call('build_column')
    got = game.peek('pixbuf', 200)
    colours = game.peek('colbuf', 25)
    if x not in cache:
        cache[x] = bbcworld.pixels(world, x)
    want = cache[x]
    for row in range(200):
        codes = [pack.code(p) for p in want[row]]
        have = [got[row] >> (6 - 2 * i) & 3 for i in range(4)]
        assert have == codes, 'column %d row %d: %s, the BBC has %s' % (x, row, have, codes)
        if count:
            for p, c in zip(want[row], codes):
                if c == 3:
                    coloured += 1
                    wrong += colours[row // 8] != p
    return cycles_taken


for x in range(total):
    cycles.append(check(x, True))
print('forwards: %d columns exact' % total)
for x in range(total - 2, -1, -7):
    check(x)
rng = random.Random(1)
for _ in range(400):
    check(rng.randrange(total))
print('backwards and random order: exact')
cycles.sort()
print('cycles a column: median %d, 95%% %d, worst %d' % (cycles[len(cycles) // 2], cycles[len(cycles) * 95 // 100], cycles[-1]))
print('coloured pixels shown in another colour: %d of %d (%.2f%% of the screen)'
      % (wrong, coloured, 100 * wrong / (total * 800)))
