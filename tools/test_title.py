#!/usr/bin/env python3
"""The title screen, headless: both tunes note by note against the original's data, the pages' lettering against its
words at its places, the high score table and name entry, and the menu's keys. (How it sounds is for ears.)
    test_title.py BUILD"""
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
assert at == 0x7f00 and at + len(overlay) - 2 <= 0xa800, 'the overlay must lie in the section buffer'
mem[at:at + len(overlay) - 2] = overlay[2:]
mem[sym['rate']] = 50
font, pages, states, scroll_text, tune, high, scores, names = P.data()
L = P.labels(P.source())


def freq(pitch):
    return round(261.626 * 2 ** ((pitch - 53) / 48) * 16777216 / 985248)


def near(got, pitch):
    return abs(got - freq(pitch)) <= max(2, freq(pitch) // 500)


def voice(v):
    base = 0xd400 + 7 * v
    return mem[base] | mem[base + 1] << 8, mem[base + 4]


# ---- the title tune: 5 frames a step on PAL, round from its third page
mem[sym['music_off']] = 0
game.call('music_title')
steps = 896 + 80
notes = drums = 0
slid = 0
for s in range(steps):
    offset = 4 * s if s < 896 else 512 + 4 * (s - 896)
    c0, c2, c3, c1 = tune[offset:offset + 4]
    game.call('music_frame')                    # the step happens on this frame
    for v, pitch in ((0, c1), (1, c2)):
        f, ctrl = voice(v)
        if pitch == 0xff:
            assert not ctrl & 1, 'step %d: voice %d should be off' % (s, v + 1)
        elif pitch:
            want = pitch - 1 if v == 1 else pitch      # envelope 3 starts a quarter semitone down
            assert ctrl == 0x41 and near(f, want), (s, v, pitch, f, freq(want), ctrl)
            notes += 1
    f, ctrl = voice(2)
    if c0:
        assert ctrl == 0x81, ('drum', s)
        drums += 1
    elif c3 and c3 != 0xff:
        assert ctrl == 0x41 and near(f, c3), (s, c3, f, ctrl)
        notes += 1
    for frame in range(4):
        game.call('music_frame')
        if c0 and frame == 1 and c3 and c3 != 0xff:     # after two frames of noise, the note
            f, ctrl = voice(2)
            assert ctrl == 0x41 and near(f, c3), ('after drum', s, c3, f, ctrl)
        if frame == 3 and c2 and c2 != 0xff:
            assert near(voice(1)[0], c2), ('vibrato back', s)
print('title tune: %d steps, %d notes at the original\'s pitches, %d drums; loops to its third page' % (steps, notes, drums))

# ---- the high score tune: 8 frames a step, 192 steps round
game.call('music_scores')
for s in range(200):
    a, b = high[2 * (s % 192):2 * (s % 192) + 2]
    game.call('music_frame')
    for v, pitch in ((0, a), (1, a + 48 if a else 0), (2, b)):
        f, ctrl = voice(v)
        if pitch:
            assert ctrl == 0x41 and near(f, pitch), (s, v, pitch, f)
        else:
            assert not ctrl & 1, (s, v)
    for _ in range(7):
        game.call('music_frame')
print('high score tune: 192 steps at the original\'s pitches, then round again')
mem[sym['music_off']] = 1
game.call('music_title')
assert not mem[sym['music_playing']] and not any(mem[0xd404 + 7 * v] for v in range(3))
mem[sym['music_off']] = 0


# ---- the pages
def pixels():
    """The bitmap as {(x in multicolour pixels, y): C64 colour}, black left out."""
    out = {}
    for cell in range(1000):
        screen, colour = mem[0xc000 + cell], mem[0xd800 + cell] & 15
        for r in range(8):
            byte = mem[0xe000 + 8 * cell + r]
            for i in range(4):
                code = byte >> (6 - 2 * i) & 3
                if code:
                    out[cell % 40 * 4 + i, cell // 40 * 8 + r] = (screen >> 4, screen & 15, colour)[code - 1]
    return out


def written(lines):
    out = {}
    for row, column, colour, chars in lines:
        left, right = (P.C64[v & 7] for v in P.logical(colour))
        for k, ch in enumerate(chars):
            for x in range(6):
                for y in range(8):
                    if font[6 * ch + x] >> y & 1:
                        out[2 * column + 6 * k + x, 8 * row + y] = right if x & 1 else left
    return out


def top(shown):
    """Rows 0-19: what changes from page to page (the copyright line under it stays)."""
    return {at: c for at, c in shown.items() if at[1] < 160}


def run(name, keys=(), limit=4000):
    """Call a routine that waits for frames and keys: keys are given as (frames from the start, key)."""
    c = game.cpu
    frame = [0]

    def key_down(cpu):
        now = 0xff
        for start, key in keys:
            if start <= frame[0] < start + 3:
                now = key
        cpu.a = now

    c.traps[sym['key_down']] = key_down
    c.sp = 0xff
    c.push(0xff)
    c.push(0xfe)
    c.pc = sym[name]
    steps = 0
    while c.pc != 0xffff:
        if c.pc == sym['next_frame'] + 3:       # waiting for a frame: here it is
            mem[sym['frames']] = (mem[sym['frames']] + 1) & 255
            frame[0] += 1
            if frame[0] > limit:
                return None
        c.step()
        steps += 1
        assert steps < 60_000_000, 'stuck in ' + name
    return frame[0]


mem[sym['music_off']] = mem[sym['sound_off']] = 0       # (the game clears them at start)
game.call('title_screen_on')
title = P.blocks(L['title_screen_text'])
game.call('draw_menu')
assert pixels() == written(title), 'the menu'
mem[sym['music_off']] = mem[sym['sound_off']] = 1
game.call('draw_menu')
on = []
for row, column, colour, chars in title:
    text = P.text_of(chars)
    if 'MUSIC' in text or 'SOUND' in text:
        chars = chars[:text.index('OFF')] + [0x18, 0x17, 0x25]
    on.append((row, column, colour, chars))
assert pixels() == written(on), 'the menu with both off'
mem[sym['music_off']] = mem[sym['sound_off']] = 0
for page, source in (('help_page1', 'instructions_text_one'), ('help_page2', 'instructions_text_two'),
                     ('help_page3', 'instructions_text_three'), ('well_done_page', 'well_done_text')):
    game.call('clear_top')
    game.cpu.a, game.cpu.x = sym[page] & 255, sym[page] >> 8
    game.call('draw_page')
    assert top(pixels()) == written(P.blocks(L[source])), page
mem[sym['hs_ready']] = 0
for i in range(6):
    mem[sym['score'] + i] = 0                                   # as the game starts: no score yet
assert run('title_main', keys=[(20, 0xfe)]) is not None      # RETURN: straight to a game
assert list(mem[sym['hs_scores']:sym['hs_scores'] + 48]) == list(scores)
assert list(mem[sym['hs_names']:sym['hs_names'] + 144]) == list(names)


def table():
    return [(''.join(str(mem[sym['hs_scores'] + 6 * r + i]) for i in range(6)),
             P.text_of(mem[sym['hs_names'] + 18 * r:sym['hs_names'] + 18 * r + 18])) for r in range(8)]


def table_pixels(rows):
    lines = []
    for r, (score, name) in enumerate(rows):
        figures = [int(d) for d in score] + [0x27, 0x27]
        letters = ['0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ= c.'.index(ch) for ch in name]
        lines += [(1 + 2 * r, 2, 0x3c, figures), (1 + 2 * r, 2 + 24, 0x03, letters)]
    return written(lines)


game.call('title_screen_on')
game.call('draw_table')
assert top(pixels()) == table_pixels(table()), 'the table'
print('pages: menu, instructions, name entry and the table lettered exactly as the original\'s, at its places')

# ---- a score for the table: rank, name typed (with a correction), RETURN
for points, expected in (((0, 0, 2, 9, 9, 0), None), ((0, 0, 3, 0, 0, 0), None), ((0, 0, 3, 0, 1, 0), 7),
                         ((0, 2, 0, 0, 0, 0), 0), ((0, 0, 7, 5, 0, 0), None)):
    mem[sym['hs_ready']] = 0
    assert run('title_main', keys=[(20, 0xfe)]) is not None
    before = table()
    for i, d in enumerate(points):
        mem[sym['score'] + i] = d
    value = ''.join(map(str, points))
    rank = next((r for r, (s, _) in enumerate(before) if s < value), None)
    if expected is not None:
        assert rank == expected
    if rank is None:
        assert run('title_main', keys=[(20, 0xfe)]) is not None and table() == before
        continue
    # J, X, delete, O, space, 1, then RETURN; then RETURN again to start from the table
    typed = [19, 33, 0xfd, 24, 0x25, 1, 0xfe]
    keys = [(60 + 10 * i, k) for i, k in enumerate(typed)] + [(200, 0xfe)]
    assert run('title_main', keys=keys) is not None, 'entry did not finish'
    want = before[:rank] + [(value, 'JO 1'.ljust(18))] + before[rank:7]
    assert table() == want, (rank, table(), want)
    assert not any(mem[sym['score'] + i] for i in range(6))
print('high scores: placed in order (a tie goes below), the rest moved down, name typed with a correction')

# ---- the menu: 4 and 5 turn music and sound off and on; 1 starts; without a key the pages take turns
mem[sym['music_off']] = mem[sym['sound_off']] = 0
assert run('title_main', keys=[(20, 4), (40, 5), (60, 1)]) is not None
assert mem[sym['music_off']] == 1 and mem[sym['sound_off']] == 1
assert run('title_main', keys=[(20, 4), (40, 5), (60, 1)]) is not None
assert mem[sym['music_off']] == 0 and mem[sym['sound_off']] == 0
assert run('title_main', keys=[(20, 3), (40, 0x25), (60, 0x25), (80, 0x25), (100, 1)]) is not None
seen = []
for stop in (400, 700, 1000):
    assert run('title_main', limit=stop) is None
    seen.append(mem[sym['page']])
assert seen == [0, 1, 0], seen
print('menu: music and sound toggle, instructions, start; menu and table take turns')

# ---- the keyboard itself, against the C64's matrix ($dc00 selects columns, $dc01 reads rows, 0 = down), and fire
MATRIX = (('DEL', 'RETURN', 'RIGHT', 'F7', 'F1', 'F3', 'F5', 'DOWN'),
          ('3', 'W', 'A', '4', 'Z', 'S', 'E', 'LSHIFT'), ('5', 'R', 'D', '6', 'C', 'F', 'T', 'X'),
          ('7', 'Y', 'G', '8', 'B', 'H', 'U', 'V'), ('9', 'I', 'J', '0', 'M', 'K', 'O', 'N'),
          ('+', 'P', 'L', '-', '.', ':', '@', ','), ('POUND', '*', ';', 'HOME', 'RSHIFT', '=', 'UPARROW', '/'),
          ('1', 'LEFTARROW', 'CTRL', '2', ' ', 'CBM', 'Q', 'STOP'))
GLYPHS = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ= c.-^\\@[_;:],/'
del game.cpu.traps[sym['key_down']]
down = {'key': None, 'fire': False}
real_rd = game.cpu.rd


def cia(a):
    if a == 0xdc01:
        select, rows = mem[0xdc00], 0xff
        for c in range(8):
            for r in range(8):
                if MATRIX[c][r] == down['key'] and not select >> c & 1:
                    rows &= ~(1 << r) & 255
        return rows
    if a == 0xdc00 and not mem[0xdc02]:
        return 0xef if down['fire'] else 0xff
    return real_rd(a)


game.cpu.rd = cia
typed = 0
for column in MATRIX:
    for name in column + (None,):
        down['key'] = name
        game.call('key_down')
        want = {'RETURN': 0xfe, 'DEL': 0xfd, 'UPARROW': GLYPHS.index('^')}.get(name)
        if want is None:
            want = GLYPHS.index(name) if name and len(name) == 1 and name in GLYPHS else 0xff
        assert game.cpu.a == want, (name, game.cpu.a, want)
        typed += want < 0xfd
down['key'], down['fire'] = None, True
game.call('key_down')
assert game.cpu.a == 0xfe and mem[0xdc02] == 0xff
print('keyboard: all 64 keys read as their letters (%d can be typed), and fire as RETURN' % typed)
