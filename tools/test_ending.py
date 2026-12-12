#!/usr/bin/env python3
"""The lives digit and the end of a game, headless: each digit's sprite and every line of the two end screens, pixel for
pixel against the original's lettering at its places; and what sets them off.     test_ending.py BUILD"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pack  # noqa: E402
from c64test import Game  # noqa: E402

build = Path(sys.argv[1])
game = Game(build)
mem, sym = game.cpu.m, game.sym
for name in ('column_init', 'game_init', 'lives_init'):
    game.call(name)
font = pack.B.L['font_data'][:168]
LETTERS = dict(zip('ACDEIKLMNOPRSTUY G', range(0, 108, 6)))
LETTERS['V'] = LETTERS['U']
LETTERS.update({str(d): 0x6c + 6 * d for d in range(10)})


def glyph(ch):
    """{(x 0-5, y 0-7)} lit: a byte a column, bit 0 the top row."""
    at = LETTERS[ch]
    return {(x, y) for x in range(6) for y in range(8) if font[at + x] >> y & 1}


for lives in list(range(9, -1, -1)) + [0xff]:
    mem[sym['lives']] = lives
    game.call('lives_picture')
    block = 0xd000 + 48 * 64
    got = {(i // 2, y) for y in range(21) for i in range(24)
           if int.from_bytes(bytes(mem[block + 3 * y:block + 3 * y + 3]), 'big') >> (23 - i) & 1}
    codes = {int.from_bytes(bytes(mem[block + 3 * y:block + 3 * y + 3]), 'big') >> (22 - 2 * x) & 3
             for y in range(21) for x in range(12)}
    assert codes <= {0, 2}, codes                       # the sprite's own colour only
    # in the sprite's last rows, so that it is finished with before the sprite is the player's again
    assert got == {(x, y + 13) for x, y in glyph(str(0 if lives == 0xff else lives))}, 'digit %d' % lives
print('lives digit: 0 to 9 exact, and 0 once the game is over')


def screen():
    """The hires character screen as the set of lit pixels."""
    lit = set()
    for cell in range(1000):
        code = mem[0xc000 + cell]
        for r in range(8):
            row = mem[0xe000 + 8 * code + r]
            lit |= {(cell % 40 * 8 + i, cell // 40 * 8 + r) for i in range(8) if row >> (7 - i) & 1}
    return lit


def written(lines):
    """The same for lines of (BBC byte column, character row, text): a letter is 12 pixels."""
    return {(4 * column + 12 * k + 2 * x + i, 8 * row + y) for column, row, text in lines
            for k, ch in enumerate(text) for x, y in glyph(ch) for i in (0, 1)}


def put(label, extra=0):
    game.cpu.a, game.cpu.x, game.cpu.y = sym[label] & 255, sym[label] >> 8, extra
    game.call('put_line')


# the places are the BBC's screen addresses in its end screen texts (&4000 the top left, 640 bytes a row, 8 a column)
def place(address):
    return (address - 0x4000) % 640 // 8, (address - 0x4000) // 640


game.call('text_clear')
put('mission_line')
put('code_line')
assert screen() == written([place(0x4578) + ('MISSION COMPLETED',), place(0x5738) + ('CODE VICTORY',)])
for score in ((0, 0, 0, 0, 0, 0), (1, 2, 3, 4, 5, 0), (9, 8, 7, 6, 9, 0)):
    for i, d in enumerate(score):
        mem[sym['score'] + i] = d
    game.call('text_clear')
    put('over_line')
    put('score_line', 6)
    assert screen() == written([place(0x4ad8) + ('GAME OVER',),
                                place(0x63b8) + ('SCORE ' + ''.join(map(str, score)),)]), score
print('end screens: MISSION COMPLETED, CODE VICTORY, GAME OVER and SCORE exact, at the original\'s places')

# the last life: the wait, then game over
for name in ('game_init', 'movers_reset', 'player_reset'):
    game.call(name)
mem[sym['pass_rate']], mem[sym['rate3']] = 75, 150
mem[sym['lives']], mem[sym['over_timer']] = 0xff, 0x50
frames = 0
while not mem[sym['ending']]:
    game.call('tick')
    frames += 1
    assert frames < 200
assert mem[sym['ending']] == 1 and frames == 0x51, (mem[sym['ending']], frames)
print('after the last life: %d frames more, then game over' % (frames - 1))

# the headquarters: arriving there completes the mission
for name in ('game_init', 'movers_reset', 'player_reset'):
    game.call(name)
last = 7405 - 38                # the view when the player is at the headquarters
mem[sym['view']], mem[sym['view'] + 1] = (last - 4) & 255, (last - 4) >> 8
game.call('redraw')                     # (which loads that part of the level)
mem[sym['run_fast']] = 1
for n in range(60):
    mem[sym['keys']], mem[sym['lives']] = 4, 9
    game.call('update')
    if mem[sym['want']]:
        game.call('show')
    game.call('get_ready')
    if mem[sym['ending']]:
        break
view = mem[sym['view']] | mem[sym['view'] + 1] << 8
assert mem[sym['ending']] == 2 and view + 38 == 7405, (mem[sym['ending']], view + 38)
print('arriving at column 7405 completes the mission')

# going on from the end screens, run as the main loop would run it: a key already held does not count, nor one in the
# first second; then a press moves on, and a new game is ready
for name in ('game_init', 'movers_reset', 'player_reset'):
    game.call(name)
mem[sym['rate']] = 50
titles = []
game.cpu.traps[sym['show_title']] = lambda cpu: titles.append(mem[sym['score'] + 3])    # (test_title.py has it)
for ending in (1, 2):
    mem[sym['ending']], mem[sym['lives']], mem[sym['score'] + 3] = ending, 0xff, 7
    screens = 2 if ending == 2 else 1
    # per screen: held from the start for 80 frames, let go for 5, pressed
    script = ([16] * 80 + [0] * 5 + [16]) * screens
    reads = []

    def keys(cpu):
        cpu.m[sym['keys']] = script[len(reads)]
        reads.append(1)

    game.cpu.traps[sym['read_input']] = keys
    c = game.cpu
    c.sp = 0xff
    c.push(0xff)
    c.push(0xfe)
    c.pc = sym['end_game']
    steps = 0
    while c.pc != 0xffff:
        c.step()
        steps += 1
        if steps % 8 == 0:
            mem[0xd012] = (mem[0xd012] + 1) & 255       # the raster goes round
        assert steps < 20_000_000, 'end_game did not return'
    assert len(reads) == len(script), 'went on after %d frames of %d' % (len(reads), len(script))
    assert mem[sym['lives']] == 9 and mem[sym['ending']] == 0 and mem[sym['busy']] == 0
    assert mem[sym['view']] == mem[sym['view'] + 1] == 0 and not any(mem[sym['score'] + i] for i in range(6))
    assert titles[-1] == 7, 'the title screen must get the score of the game just ended'
print('fire or RETURN goes on (not one held over, nor in the first second): to the title with the score, then a new game')
