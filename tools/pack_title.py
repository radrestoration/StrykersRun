#!/usr/bin/env python3
"""The title overlay's data, from the 1986 original as strykers-run keeps it (its tag step1-byte-identical-rebuild:
later versions there changed the title screen).     pack_title.py OUT.s"""
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcdata as B  # noqa: E402
import soundmap  # noqa: E402

TAG = 'step1-byte-identical-rebuild'
# BBC physical colour -> C64
C64 = {0: 0, 1: 2, 2: 5, 3: 7, 4: 6, 5: 4, 6: 3, 7: 1}
WHITE, CYAN = 1, 3


def source():
    return subprocess.run(['git', '-C', str(B.UPSTREAM), 'show', TAG + ':src/bank5.6502'], check=True,
                          capture_output=True, text=True, errors='replace').stdout


def labels(text):
    out, cur = {}, []
    for line in text.splitlines():
        code = line.split('\\')[0].strip()
        m = re.match(r'^\.(\w+)', code)
        if m:
            cur.append(out.setdefault(m[1], []))
            code = code[m.end():].strip()
        if code.startswith('EQUB'):
            values = [int(v.strip()[1:], 16) if v.strip().startswith('&') else int(v) if v.strip().isdigit() else None
                      for v in code[4:].split(',')]
            for c in cur:
                if len(c) < 4000:
                    c.extend(values)
    return out


def logical(byte):
    for v in (byte, byte << 1 & 255):
        yield (v >> 4 & 8) | (v >> 3 & 4) | (v >> 2 & 2) | (v >> 1 & 1)


def style(colour):
    """The BBC's colour byte (a colour for the left and one for the right of each pair of pixels) ->
    (pixel codes left * 4 + right, the cell colour). White is always pixel code 1 and cyan 2."""
    codes, cell = [], 0
    for c in (C64[v & 7] for v in logical(colour)):
        if c == WHITE:
            codes.append(1)
        elif c == CYAN:
            codes.append(2)
        else:
            assert cell in (0, c)
            codes.append(3)
            cell = c
    return codes[0] << 2 | codes[1], cell


def blocks(data):
    """A screen's lines: (row, BBC byte column, colour byte, characters)."""
    i, out = 0, []
    while True:
        address, colour = data[i] | data[i + 1] << 8, data[i + 2]
        i += 3
        chars = []
        while data[i] < 0xfe:
            chars.append(data[i])
            i += 1
        out.append(((address - 0x4000) // 640, (address - 0x4000) % 640 // 8, colour, chars))
        if data[i] == 0xff:
            return out
        i += 1


def packed(lines):
    out = []
    for row, column, colour, chars in lines:
        assert row < 25 and column + 3 * len(chars) <= 80, (row, column, chars)
        out += [row, column, *style(colour), *chars, 0xfe]
    return bytes(out[:-1] + [0xff])


def text_of(chars):
    glyphs = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ= c.-^\\@[_;:],/'
    return ''.join(glyphs[c] for c in chars)


def data():
    L = labels(source())
    font = bytes(L['title_screen_font_data'][:306])
    title = blocks(L['title_screen_text'])
    music = next(line for line in title if 'MUSIC' in text_of(line[3]))
    sound = next(line for line in title if 'SOUND' in text_of(line[3]))
    states = {name: (line[0], line[1] + 3 * text_of(line[3]).index('OFF'), line[2])
              for name, line in (('music', music), ('sound', sound))}
    scroll = L['scrolltext_text']
    scroll = bytes(scroll[:scroll.index(0xff)])
    tune = bytes(L['title_screen_music_data'][:0xe00])
    high = bytes(L['high_score_music_data'][:384])
    scores = bytes(L['high_scores'][:48])
    names = bytes(L['high_score_names'][:144])
    pages = {'title_page': packed(title), 'well_done_page': packed(blocks(L['well_done_text'])),
             'help_page1': packed(blocks(L['instructions_text_one'])),
             'help_page2': packed(blocks(L['instructions_text_two'])),
             'help_page3': packed(blocks(L['instructions_text_three']))}
    return font, pages, states, scroll, tune, high, scores, names


def pitch_table():
    """SID frequencies (PAL) for the BBC's pitches 192-239, its highest whole octave: 48 steps an octave, 53 middle C."""
    return [soundmap.sid_reg(soundmap.bbc_pitch_hz(p), soundmap.CLOCK_PAL) for p in range(192, 240)]      # (rad-tools common/soundmap.py)


def asm(label, values):
    return [label + ':'] + ['        .byte ' + ','.join('$%02x' % b for b in values[i:i + 16])
                            for i in range(0, len(values), 16)]


GLYPHS = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ= c.-^\\@[_;:],/'


def txt(text):
    return [GLYPHS.index(c) if c != ' ' else 0x25 for c in text]


# the C64's keys with no letter of their own, by key number (column * 8 + row): shown by name
KEY_NAMES = {0: 'DELETE', 1: 'RETURN', 2: 'CURSOR RIGHT', 3: 'F7', 4: 'F1', 5: 'F3', 6: 'F5', 7: 'CURSOR DOWN',
             15: 'SHIFT', 40: 'PLUS', 48: 'POUND', 49: 'STAR', 51: 'HOME', 52: 'SHIFT', 57: 'LEFT ARROW', 58: 'CTRL',
             60: 'SPACE', 61: 'COMMODORE', 63: 'RUN STOP'}


def controls_data():
    """Define controls (the BBC's define_controls, decision 58's layout): a prompt for each key in turn, its label right-aligned
    to a colon at character 14 (42 byte columns), the chosen key's name after it. Redux has the run key's prompt before
    pause's."""
    prompts = [(0, 0x0f, 'JUMP/MOVE UP: '), (1, 0x0c, 'DUCK: '), (2, 0x33, 'MOVE RIGHT: '), (3, 0x03, 'MOVE LEFT: '),
               (4, 0x3f, 'FIRE LASER: '), (5, 0x03, 'GRENADE/BOMB: '), (6, 0x0c, 'ENTER/LEAVE: '),
               (8, 0x0f, 'RUN: '), (7, 0x3e, 'PAUSE GAME: ')]

    def block(chosen):
        lines = []
        for n, (slot, colour, text) in enumerate(chosen):
            lines += asm('dc_label%d' % n, packed([(3 + 2 * n, 42 - 3 * len(text), colour, txt(text))]))
        lines += asm('dc_slot', [q[0] for q in chosen])
        lines += asm('dc_codes', [style(q[1])[0] for q in chosen]) + asm('dc_cells', [style(q[1])[1] for q in chosen])
        lines += ['dc_lo: .byte ' + ','.join('<dc_label%d' % n for n in range(len(chosen))),
                  'dc_hi: .byte ' + ','.join('>dc_label%d' % n for n in range(len(chosen))),
                  'DC_COUNT = %d' % len(chosen)]
        return lines
    lines = asm('dc_head', packed([(1, 17, 0x03, txt('DEFINE CONTROLS'))]))
    lines += ['.if GP_RUN'] + block(prompts) + ['.else'] + block([q for q in prompts if q[0] != 8]) + ['.endif']
    blob, at = [], []
    for k, name in KEY_NAMES.items():
        at.append(len(blob))
        blob += txt(name) + [0xff]
    lines += asm('key_name_keys', list(KEY_NAMES)) + asm('key_name_at', at) + asm('key_names', blob)
    lines += ['KEY_NAMED = %d' % len(KEY_NAMES)]
    return lines


def rules_data():
    """Redux's game rules screen (strykers-run's options.6502 and options_data.6502, decisions 46, 50, 52, 55): the page of
    labels, the colours of each value, and the values' texts; for the C64's title overlay when it has GP_OPTIONS."""
    # a setting's line: its row, its colour byte as the BBC has it (the 640-byte rows, 3 byte columns a character)
    settings = [(3, 0x03, '1 LIVES'), (5, 0x33, '2 RESPAWN'), (7, 0x3c, '3 TIMER'), (9, 0x0f, '4 SHIELD'),
              (11, 0x3f, '5 RECHARGE'), (13, 0x33, '6 RUN TIME'), (15, 0x3c, '7 RUN CHARGE'), (17, 0x0f, '8 TIME LIMIT')]
    page = [(1, 25, 0x3e, txt('GAME RULES'))] + [(row, 12, colour, txt(text)) for row, colour, text in settings]
    page += [(19, 13, 0x0c, txt('RUN STOP TO RETURN'))]
    values = ['  40', '  80', ' 120', ' 160', ' OFF', '  UP', 'DOWN', '  2S', '  5S', '  8S', ' 10S', '  5S', ' 10S', ' 15S',
              ' 20S', ' OFF', '  3M', '  5M', '  8M', ' 10M', ' 15M', ' INF']
    # where each setting's choices start, in fours (lives and the shield's hits are made in the code)
    first = {1: 0, 2: 4, 4: 7, 5: 11, 6: 11, 7: 16}
    assert [values[4 * 0 + i] for i in range(4)] == ['  40', '  80', ' 120', ' 160']
    lines = ['.if GP_OPTIONS']
    lines += asm('rules_page', packed(page))
    redux_title = [l for l in blocks(labels(source())['title_screen_text'])
                   if not text_of(l[3]).startswith('OPTIONS')]       # (decision 58: no "OPTIONS" heading)
    lines += asm('title_page_redux', packed(redux_title))
    lines += asm('menu_rules', packed([(16, 21, 0x0f, txt('6 GAME RULES'))]))
    # the credit line (row 24) takes turns: the copyright, and who made Redux (decision 60; here swapped, not wiped glyph by glyph)
    copyright_line = [l for l in blocks(labels(source())['title_screen_text']) if l[0] == 24]
    lines += asm('credit_one', packed(copyright_line))
    lines += asm('credit_two', packed([(24, 2, copyright_line[0][2], txt('REDUX BY BITSHIFTERS 2026'))]))
    # the third: 27 letters and spaces would be 81 of the 80 byte columns, so its words are set closer (two columns between)
    words, column = 'C64 PORT BY RAD RESTORATION'.split(), 1
    placed = []
    for word in words:
        placed.append((24, column, copyright_line[0][2], txt(word)))
        column += 3 * len(word) + 2
    assert column - 2 <= 80, column
    lines += asm('credit_three', packed(placed))
    lines += asm('rules_codes', [style(c)[0] for _, c, _ in settings])
    lines += asm('rules_cells', [style(c)[1] for _, c, _ in settings])
    lines += asm('rules_text', [b for v in values for b in txt(v)])
    lines += asm('rules_first', [first.get(i, 0) for i in range(8)])
    lines += asm('rules_min', [1, 0, 0, 0, 0, 0, 0, 0])
    lines += asm('rules_limit', [11, 4, 3, 5, 4, 5, 4, 5])       # one past the largest
    lines += asm('hits_digit', [1, 2, 3, 4, 6])
    lines += asm('hits_unit', [50, 25, 17, 13, 9])
    lines += asm('recharge_passes', [50, 125, 200, 250])
    lines += asm('respawn_cols', [40, 80, 120, 160])
    lines += asm('limit_hi', [0x01, 0x03, 0x04, 0x06, 0x09]) + asm('limit_lo', [0x80, 0x00, 0x80, 0x00, 0x00])
    lines += asm('drain_lo', [512 & 255, 256 & 255, (2560 + 7) // 15 & 255, 128, 0])
    lines += asm('drain_hi', [512 >> 8, 256 >> 8, (2560 + 7) // 15 >> 8, 0, 0])
    lines += ['.endif']
    return lines


def main(out):
    font, pages, states, scroll, tune, high, scores, names = data()
    lines = ['; made by tools/pack_title.py', '.segment "TITLEDATA"']
    for name, (row, column, colour) in states.items():
        lines += ['%s_row = %d' % (name, row), '%s_column = %d' % (name, column),
                  '%s_style = $%02x' % (name, style(colour)[0]), '%s_cell = %d' % (name, style(colour)[1])]
    lines += asm('title_font', font)
    for name, blob in pages.items():
        if name == 'title_page':        # (Redux has its own, without the OPTIONS heading)
            lines += ['.if GP_OPTIONS = 0'] + asm(name, blob) + ['.endif']
        else:
            lines += asm(name, blob)
    lines += rules_data() + controls_data()
    lines += asm('scroll_text', scroll) + ['scroll_end:']
    lines += asm('default_scores', scores) + asm('default_names', names)
    pitches = pitch_table()
    assert max(pitches) < 65536
    lines += asm('pitch_lo', [p & 255 for p in pitches]) + asm('pitch_hi', [p >> 8 for p in pitches])
    lines += ['.align 256'] + asm('title_tune', tune) + asm('score_tune', high)
    Path(out).write_text('\n'.join(lines) + '\n')
    print('title: %d bytes of pictures, words and tunes'
          % (len(font) + sum(map(len, pages.values())) + len(scroll) + 192 + 96 + len(tune) + len(high)))


if __name__ == '__main__':
    main(sys.argv[1])
