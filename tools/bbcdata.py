"""The BBC game's data, read from the source of kieranhj/strykers-run (UPSTREAM, default ../strykers-run).
Formats as that repository's docs/level-format.md and tools/worldmap.py describe them."""
import os
import re
from pathlib import Path

UPSTREAM = Path(os.environ.get('UPSTREAM') or Path(__file__).resolve().parents[2] / 'strykers-run')
SRC = UPSTREAM / 'src'
COLUMNS = 7447          # BBC byte columns (two MODE 2 pixels each) the game can show
ROWS = 200              # row 0 is the bottom of the screen
MOUNTAIN, CLOUDS, CLOUD_Y = 0x05, (0x2e, 0x2f), (0xaa, 0xa7, 0xa3, 0xa1)


def labels():
    out = {}
    for f in sorted(SRC.rglob('*.6502')):
        if f.name.startswith(('hills_dither', 'compiled', 'music')):
            continue
        cur = []
        for line in f.read_text(errors='replace').splitlines():
            code = line.split('\\')[0].strip()
            m = re.match(r'^\.(\w+)', code)
            if m:
                cur.append(out.setdefault(m[1], []))
                code = code[m.end():].strip()
            if code.startswith('EQUB'):
                vals = []
                for v in code[4:].split(','):
                    v = v.strip()
                    vals.append(int(v[1:], 16) if re.fullmatch(r'&[0-9A-Fa-f]+', v) else int(v) if v.isdigit() else None)
                for c in cur:
                    if len(c) < 3000:
                        c.extend(vals)
    return out


L = labels()
PIXELS, MASKS = L['unflipped_green_pixel_table'][:64], L['unflipped_mask_table'][:64]


def logical(byte):
    """The two logical colours of a MODE 2 byte, left then right."""
    for v in (byte, byte << 1 & 255):
        yield (v >> 4 & 8) | (v >> 3 & 4) | (v >> 2 & 2) | (v >> 1 & 1)


# logical colour -> BBC physical colour in play; None: nothing drawn (the sky, or the far hills)
PHYSICAL = [None, 1, 2, 3, 4, 5, 0, 7, 7, 0, 2, 3, 4, 5, 6, 0]


def scenery(n):
    """Scenery sprite n: its columns left to right, each a list of pixel table indices bottom up."""
    d, i, cols = L['scenery_sprite_%02x' % n], 0, []
    while True:
        i += 1
        col = []
        while d[i]:
            b = d[i]
            i += 1
            if b >> 6 == 0:
                col += [d[i] & 63] * b
                i += 1
            else:
                col += [b & 63] * {2: 1, 1: 2, 3: 3}[b >> 6]
        i += 1
        cols.append(col)
        if d[i] & 0x80:
            return cols


def placements():
    """Every scenery piece in the world as (layer, sprite, flipped, column, y), by the game's own walk.
    Layers in drawing order: 0 clouds, 1 mountains, 2 scenery two, 3 scenery one."""
    d1, d2, out = L['scenery_data_one'], L['scenery_data_two'], []
    widths = L['scenery_sprite_width_table']
    for layer in range(4):
        p, busy = 0, 0
        for c in range(COLUMNS):
            if c < busy:
                continue
            flip = False
            if layer == 1:
                s, y = MOUNTAIN, 0x17
            elif layer == 0:
                if d1[p] != c & 255:
                    continue
                k = d1[p] & 3
                p += 1
                s, y = CLOUDS[k & 1], CLOUD_Y[k]
            else:
                d, size = (d2, 3) if layer == 2 else (d1, 2)
                if p + 1 >= len(d) or d[p + 1] != c & 255:
                    continue
                s, flip, y = d[p] & 127, bool(d[p] & 128), d[p + 2] if layer == 2 else 0x17
                p += size
            busy = c + widths[s] + 1
            out.append((layer, s, flip, c, y))
    return out
