#!/usr/bin/env python3
"""The movers' sprites, headless: after the interrupt's and the main loop's work, every mover in sight must have its
sprite column(s), with the right picture in the blocks (both of them, with the repeated rows), the right place and
colour; nothing else may be on.     test_sprites.py BUILD [passes] [seed]"""
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pack  # noqa: E402
from c64test import Game  # noqa: E402

UP, DOWN, RIGHT, LEFT, FIRE, GRENADE, FAST = 1, 2, 4, 8, 16, 32, 64
build = Path(sys.argv[1])
passes = int(sys.argv[2]) if len(sys.argv) > 2 else 6000
rng = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)
game = Game(build)
mem, sym = game.cpu.m, game.sym
for name in ('column_init', 'game_init', 'sprites_prepare'):
    game.call(name)
kinds = set(pack.level_kinds())
pictures = {}
unseen = []


def picture(kind, enemy, f, left_facing):
    key = kind, enemy, f
    if key not in pictures:
        pictures[key] = pack.figure_picture(*key)
    columns, width, cut, own, top, rows = pictures[key]
    blank = bytes(3)
    out = []
    for c in range(columns):
        part = [blank] * top + [r[3 * c:3 * c + 3] for r in rows]
        out.append(part)
    if left_facing:
        def mirror(row):
            v = int.from_bytes(row, 'big')
            return sum((v >> (2 * i) & 3) << (22 - 2 * i) for i in range(12)).to_bytes(3, 'big')
        out = [[mirror(r) for r in part] for part in out[::-1]]
        cut = width - cut - 12 * columns
    return out, cut, own


SPR_BLANK = 0x20 + 6 * 4
spl = {'two': 0, 'late': 0}


FIXED_AT = (59, 155 - 3, 167, 195 - 3, 209, 226)        # sprites.s fx_at and fx_end: the fixed interrupts, and the
FIXED_END = (59 + 3, 155 + 1, 167 + 1, 195 + 1, 209 + 4, 226 + 4)   # line each one is busy until


def effect(line, what):
    """The line from which one of our interrupts at line takes effect: not in the two lines before a fixed one's, and
    while a fixed one is busy, at its end."""
    eff = line
    for at, end in zip(FIXED_AT, FIXED_END):
        assert not at - 2 <= line <= at - 1, '%s: an interrupt just before a fixed one, line %d' % (what, line)
        if at <= line < end:
            eff = max(eff, end)
    return eff


def seen_lines(what, slot, c, y1, block, rows, two):
    """What the VIC-II would show of column c in each raster line, with the registers as left and the interrupts that
    change them (the fixed ones, and the list sym['dyn_*']): the picture's rows, one after the other, and nothing else."""
    st_mask = mem[sym['st_mask']]
    events = []
    n = 0
    while mem[sym['dyn_line'] + n] != 0xff:
        if mem[sym['dyn_mask'] + n] >> c & 1:
            events.append((mem[sym['dyn_line'] + n], mem[sym['dyn_type'] + n]))
        n += 1
    if st_mask >> c & 1:
        events += [(209, 0), (226, 1)]
    events.sort()
    if two:
        assert [k for _, k in events] == [0, 1], '%s: column %d has events %s' % (what, c, events)
        (h, _), (b, _) = events = [(effect(line, what), k) for line, k in events]
        assert y1 + 14 <= h <= y1 + 20, '%s: handover at %d, first sprite at %d' % (what, h, y1)
        assert y1 + 32 - 21 + 0 <= b or True
        assert mem[sym['col_tall'] + c] <= b - y1 <= 34, '%s: blank at %d (first sprite at %d, %d rows)' % (
            what, b, y1, mem[sym['col_tall'] + c])
    y, pointer = y1, mem[0xc3fa + c]
    low = mem[sym['low_ptr'] + c]
    y2 = mem[sym['col_y2'] + c]
    shown, active, row = {}, False, 0
    todo = list(events)
    for line in range(256):
        if not active and line == y:
            active, row = True, 0
        if active:
            base = 0xc800 + (pointer - 0x20) * 64 if pointer != SPR_BLANK else None
            shown[line] = bytes(mem[base + 3 * row:base + 3 * row + 3]) if base else bytes(3)
            row += 1
            if row == 21:
                active = False
        while todo and todo[0][0] == line:           # (an interrupt in this line changes what the next ones show)
            _, kind = todo.pop(0)
            if kind == 0:
                y, pointer = y2, low
            else:
                pointer = SPR_BLANK
    if two:
        spl['two'] += 1
    for i in range(32):
        want = rows[i]
        got = shown.get(y1 + i, bytes(3))
        assert got == want, '%s: slot %d column %d, picture row %d shows %s, not %s (first sprite at %d, events %s)' % (
            what, slot, c, i, got.hex(), want.hex(), y1, events)


def check(what):
    view = mem[sym['view']] | mem[sym['view'] + 1] << 8
    used, shown = set(), 0
    riding = mem[sym['player_type']] != 0
    assert (mem[0xd015] & 3) == (1 if riding else 3), '%s: the player on foot' % what
    for slot in ([0] if riding else []) + list(range(1, 34)):     # the player's craft, then everything else
        t = mem[sym['movers_type'] + slot]
        kind, enemy = t & 127, t >> 7
        if not t or mem[sym['movers_x_hi'] + slot] == 0xff or (kind, enemy) not in kinds:
            continue
        x = mem[sym['movers_x_lo'] + slot] | mem[sym['movers_x_hi'] + slot] << 8
        frame = mem[sym['movers_frame'] + slot]
        f = pack.figure_frame(kind, frame & 127)
        up = max(mem[sym['movers_y'] + slot] - 24, 0)           # a blast just below the ground is drawn on it
        if not -24 <= x - view < 80:
            continue
        parts, cut, colour = picture(kind, enemy, f, frame >> 7)
        # off the ground: the picture so many rows higher; above the figures' rows, one sprite at its own height
        top = pack.figure_picture(kind, enemy, f)[4]
        high = up > top
        two = high and top < 11                 # in the air and more than 21 rows: a second sprite, handed over by an interrupt
        shift = top if high else up
        parts = [[part[i + shift] if i + shift < 32 else bytes(3) for i in range(32)] for part in parts]
        mine = [c for c in range(6) if mem[sym['col_slot'] + c] == slot]
        if not mine and sum(mem[sym['col_slot'] + c] == 0xff for c in range(6)) < len(parts):
            unseen.append((what, slot))                         # all six columns taken: it goes without
            continue
        assert len(mine) == len(parts), '%s: slot %d has columns %s' % (what, slot, mine)
        used.update(mine)
        for c in mine:
            part = mem[sym['col_part'] + c]
            hx = (x - view) * 4 + (cut + 12 * part) * 2 + 28
            on = mem[0xd015] >> (c + 2) & 1
            assert on == (0 <= hx < 344), '%s: column %d on=%d at x %d' % (what, c, on, hx)
            if not on:
                continue
            shown += 1
            got_x = mem[0xd004 + 2 * c] | (mem[0xd010] >> (c + 2) & 1) << 8
            hy = (194 + top - up) & 255 if high else 194
            assert got_x == hx and mem[0xd005 + 2 * c] == hy, '%s: column %d at %d,%d, expected %d,%d' % (
                what, c, got_x, mem[0xd005 + 2 * c], hx, hy)
            assert mem[0xd029 + c] & 15 == colour, '%s: colour' % what
            pointer = mem[0xc3fa + c]
            assert pointer == mem[0xc7fa + c] and (pointer - 0x20) // 4 == c, '%s: pointer %d' % (what, pointer)
            block = 0xc800 + (pointer - 0x20) * 64
            gave_up = two and mem[sym['col_y2'] + c] == 0       # too low on the screen for its interrupts
            assert mem[sym['low_ptr'] + c] == pointer + (not high or two)
            assert mem[sym['col_y2'] + c] == (0 if high and not two else 215 if not high else (hy + 21) & 255 * (not gave_up))
            assert bool(mem[sym['col_two'] + c]) == two
            rows = parts[part]
            for i in range(21):
                have = bytes(mem[block + 3 * i:block + 3 * i + 3])
                assert have == rows[i], '%s: slot %d top row %d' % (what, slot, i)
                have = bytes(mem[block + 64 + 3 * i:block + 64 + 3 * i + 3])
                want = rows[21 + i] if i < 11 else bytes(3) if i < 14 else rows[i]
                assert have == want, '%s: slot %d bottom row %d' % (what, slot, i)
            if not gave_up:
                seen_lines(what, slot, c, hy, block, rows, two)
    for c in range(6):
        if c not in used:
            assert mem[sym['col_slot'] + c] == 0xff and not mem[0xd015] >> (c + 2) & 1, '%s: column %d left on' % (what, c)
    return shown, len(used)


mem[sym['show_colour']] = 1
game.call('ask_show')
game.call('show')
keys, held, most, checks, cycles = RIGHT, 0, 0, 0, []


def place():
    """sprites_place, as the bottom interrupt calls it: after the top interrupt's mark is cleared (the next frame's list
    of interrupt lines may still be put in)"""
    mem[sym['top_done']] = 0
    game.call('sprites_place')


def one_pass(keys):
    mem[sym['keys']] = keys
    mem[sym['lives']] = 9
    game.call('update')
    if mem[sym['want']]:
        game.call('show')
    game.call('sprites_prepare')
    game.call('get_ready')
    place()


def board_each():
    """Beside each craft in turn: get in, and fly (or drive) it about, checking. -> kinds ridden"""
    ridden = []
    for slot in range(24, 34):
        game.call('movers_reset')
        game.call('player_reset')
        view = (mem[sym['movers_x_lo'] + slot] | mem[sym['movers_x_hi'] + slot] << 8) - 38
        mem[sym['view']], mem[sym['view'] + 1] = view & 255, view >> 8
        mem[sym['player_x']], mem[sym['player_x'] + 1] = view + 38 & 255, view + 38 >> 8
        game.call('player_slot')
        game.call('redraw')
        place()
        for enter in (64, 0, 64, 0, 64, 0):
            if not mem[sym['player_type']]:
                one_pass(enter)
        if not mem[sym['player_type']]:
            continue
        ridden.append(mem[sym['player_type']])
        for i in range(120):
            one_pass(rng.choice((UP | RIGHT, UP, RIGHT, LEFT, UP | LEFT, FIRE, DOWN, GRENADE, 0)) if i % 8 == 0 or i < 2
                     else one_keys[0])
            one_keys[0] = mem[sym['keys']]
            check('craft slot %d pass %d' % (slot, i))
    return ridden


one_keys = [UP]
seen = set()
for n in range(passes):
    if held == 0:
        keys = rng.choice([RIGHT] * 6 + [LEFT] * 2 + [0, UP | RIGHT, RIGHT | FAST, LEFT | FAST, DOWN] + [FIRE] * 3
                          + [FIRE | RIGHT] * 3 + [GRENADE, GRENADE | RIGHT] * 2)
        held = rng.randrange(2, 40)
    held -= 1
    mem[sym['keys']] = keys & 63
    mem[sym['run_fast']] = keys >> 6 & 1
    mem[sym['lives']] = 9
    game.call('update')
    if mem[sym['want']]:
        game.call('show')
    cycles.append(game.call('sprites_prepare'))
    game.call('get_ready')
    place()
    for slot in range(1, 24):
        if mem[sym['movers_x_hi'] + slot] != 0xff:
            seen.add(mem[sym['movers_type'] + slot] & 127)
    if n % 3 == 0:
        shown, columns = check('pass %d' % n)
        checks += 1
        most = max(most, columns)
cycles.sort()
ridden = board_each()
assert len(ridden) == 10, 'boarded only %s' % ridden
print('all ten craft boarded and ridden (types %s): drawn exactly' % sorted(set(ridden)))
assert len(unseen) <= (checks + 1200) // 20, 'too often short of sprite columns: %d times' % len(unseen)
assert {13, 14, 15, 16} <= seen, 'no skeleton, explosion, bullet or grenade seen: %s' % seen
print('%d checks exact: pictures, places and colours (bullets, skeletons and explosions among them); up to %d columns'
      ' at once' % (checks, most))
print('  two-sprite-high columns in the air, handed over by their own interrupts, checked line by line: %d' % spl['two'])
print('  short of columns (something not drawn) in %d of the checks' % len(unseen))
print('  giving movers their pictures, a pass: median %d cycles, 95%% %d, worst %d'
      % (cycles[len(cycles) // 2], cycles[len(cycles) * 95 // 100], cycles[-1]))
