#!/usr/bin/env python3
"""Redux's credit line: row 24 takes turns between the copyright and who made Redux, each wiped out to the left inside its
letters' cells and the other wiped in.   test_credit.py BUILD [PICTURE.png]     (a build with REDUX=1)"""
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


def lit():
    """Row 24's multicolour pixels that are not background, as {(x, y)}."""
    out = set()
    for cell in range(960, 1000):
        for r in range(8):
            byte = mem[0xe000 + 8 * cell + r]
            for i in range(4):
                if byte >> (6 - 2 * i) & 3:
                    out.add(((cell - 960) * 4 + i, r))
    return out


def draw(line, wipe):
    game.call('credit_clear')
    mem[sym['wipe']] = wipe
    c = game.cpu
    c.a, c.x = sym[line] & 255, sym[line] >> 8
    c.sp = 0xff
    c.push(0xff)
    c.push(0xfe)
    c.pc = sym['draw_page']
    while c.pc != 0xffff:
        c.step()
    mem[sym['wipe']] = 0


game.call('title_screen_on')
sizes = []
rows = []
for line in ('credit_one', 'credit_two'):
    for wipe in range(7):
        draw(line, wipe)
        sizes.append(len(lit()))
        rows.append(lit())
    assert sizes[-7] > 100 and sizes[-1] == 0, 'a whole line, and nothing at the sixth wipe'
    assert all(a >= b for a, b in zip(sizes[-7:], sizes[-6:])), 'each step wipes more away'
    # every pixel of a wipe is one of the whole line's, a column or more further right
    whole = rows[-7]
    for k in range(1, 6):
        assert rows[-7 + k] <= {(x - k, y) for x, y in whole}, k
print('credit line: whole, wiped one to six columns, and gone; the pixels left are the line\'s own, wiped to the left')

# the timing: a line holds 124 steps of two frames, wipes out in six and the other in in six, then they swap
game.call('credit_reset')
draw('credit_one', 0)
mem[sym['credit_seen']] = 0
frames_run = 0
states = []
for f in range(1, 2 * 140 + 2):
    mem[sym['frames']] = f & 255
    game.call('credit_tick')
    states.append((mem[sym['credit_state']], mem[sym['credit_phase']]))
    if mem[sym['credit_state']] == 1:
        break
flip_at = len(states)
assert 2 * 136 <= flip_at <= 2 * 136 + 2, flip_at
assert lit() == rows[7], 'the other line stands whole after the swap'
print('credit line timing: a swap after %d frames (5 s of reading, then about half a second of wiping)' % flip_at)
# the third line, who made the port: it fits the screen (160 pixels), and the cycle runs round all three
draw('credit_three', 0)
three = lit()
assert three and max(x for x, _ in three) < 160 and min(x for x, _ in three) >= 0, 'the third line is on the screen'
game.call('credit_reset')
draw('credit_one', 0)
seen = []
for f in range(1, 3 * 280):
    mem[sym['frames']] = f & 255
    game.call('credit_tick')
    state = mem[sym['credit_state']]
    if not seen or seen[-1][0] != state:
        seen.append((state, f))
        assert lit() == {0: rows[0], 1: rows[7], 2: three}[state], 'line %d stands whole after its swap' % state
    if len(seen) == 4:
        break
assert [s[0] for s in seen] == [0, 1, 2, 0] or [s[0] for s in seen] == [1, 2, 0], seen
print('credit line: three lines in turn (the copyright, Redux, the port), each whole after its swap; the third fits the screen')
if len(sys.argv) > 2:
    im = Image.new('RGB', (160, 8 * 14), (0, 0, 0))
    for n, shown in enumerate(rows):
        for x, y in shown:
            im.putpixel((x, n * 8 + y), (255, 255, 255))
    im.resize((640, 8 * 14 * 4), Image.NEAREST).save(sys.argv[2])
