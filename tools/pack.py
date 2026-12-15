#!/usr/bin/env python3
"""Pack the BBC game's scenery and mover pictures as C64 data.

  pack.py OUTDIR

writes OUTDIR/world_data.s (the scenery, for src/column.s), OUTDIR/movers.bin and OUTDIR/pack.txt (sizes).

A picture is cut into vertical strips one C64 character wide (4 multicolour pixels, 2 BBC byte columns), a byte a pixel row.
Pixel codes: 0 nothing (sky or hills, $d021), 1 black ($d022), 2 green ($d023), 3 the cell's own colour (colour RAM).
Scenery strips are packed with a byte pair dictionary: a byte value no picture uses stands for two bytes, recursively.
Mirrored placements and odd BBC columns (half a character) are made by table at run time, so a picture is stored once."""
import collections
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcdata as B  # noqa: E402

C64 = [0, 2, 5, 7, 6, 4, 3, 1]          # BBC physical colour -> C64 colour 0-7
NONE = 8                                # a colour cell that needs no colour of its own
GROUND_RED = 2


def raster(cols, y):
    """cols (as B.scenery) with its bottom at BBC row y -> {(pixel x, screen row): C64 colour}."""
    out = {}
    for x, col in enumerate(cols):
        for r, i in enumerate(col):
            if y + r < B.ROWS:
                for k, (l, m) in enumerate(zip(B.logical(B.PIXELS[i]), B.logical(B.MASKS[i]))):
                    if m != 15 and B.PHYSICAL[l] is not None:
                        out[x * 2 + k, 199 - (y + r)] = C64[B.PHYSICAL[l]]
    return out


def code(colour):
    return 0 if colour is None else 1 if colour == 0 else 2 if colour == 5 else 3


def cell_colour(px, cx, cy):
    n = collections.Counter(c for i in range(4) for j in range(8)
                            if (c := px.get((cx * 4 + i, cy * 8 + j))) not in (None, 0, 5))
    return n.most_common(1)[0][0] if n else NONE


# Redux's dithered hills (strykers-run decision 64, in the C64's colours: mockups/hills.py): the hill regions the ridge
# lines close off (not joined to the sky above the snow) are filled, by range, with an ordered 4 x 4 dither: far cyan
# 5/16, mid red 4/16, fore black 3/16. The ranges are the BBC's: by the region's mean screen row (137, 156)
DITHER_HILLS = False
HILL_TIERS = [(3, 5), (2, 4), (0, 3)]
FAR_BELOW, MID_BELOW = 137, 156
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def dither_hills(px, width):
    """px: {(x, screen row): C64 colour} of the mountain picture, `width` pixels wide, drawn end to end."""
    top, bottom = min(r for _, r in px), max(r for _, r in px)
    opaque = lambda x, r: (x % width, r) in px  # noqa: E731
    seen, out = set(), dict(px)
    for x0 in range(3 * width):
        for r0 in range(top, bottom + 1):
            if (x0, r0) in seen or opaque(x0, r0):
                continue
            stack, cells, sky = [(x0, r0)], [], False
            seen.add((x0, r0))
            while stack:
                x, r = stack.pop()
                cells.append((x, r))
                sky |= r == top
                for nx, nr in ((x + 1, r), (x - 1, r), (x, r + 1), (x, r - 1)):
                    if 0 <= nx < 3 * width and top <= nr <= bottom and (nx, nr) not in seen and not opaque(nx, nr):
                        seen.add((nx, nr))
                        stack.append((nx, nr))
            if sky:
                continue
            mean = sum(r for _, r in cells) / len(cells)
            colour, density = HILL_TIERS[0 if mean < FAR_BELOW else 1 if mean < MID_BELOW else 2]
            for x, r in cells:
                if width <= x < 2 * width and BAYER[r % 4][x % 4] < density:
                    out[x - width, r] = colour
    return out


class Picture:
    def __init__(self, sprite, y):
        cols = B.scenery(sprite)
        px = raster(cols, y)
        if DITHER_HILLS and sprite == B.MOUNTAIN:
            px = dither_hills(px, 2 * len(cols))
        self.sprite, self.y, self.width = sprite, y, len(cols)
        self.ncc = (len(cols) + 1) // 2
        self.top = min(r for _, r in px)
        self.height = max(r for _, r in px) - self.top + 1
        self.ctop = self.top // 8
        self.chgt = (self.top + self.height - 1) // 8 - self.ctop + 1
        self.strips, self.colours = [], []
        for cx in range(self.ncc):
            self.strips.append(bytes(
                sum(code(px.get((cx * 4 + i, r))) << (6 - 2 * i) for i in range(4))
                for r in range(self.top, self.top + self.height)))
            self.colours.append(tuple(cell_colour(px, cx, self.ctop + k) for k in range(self.chgt)))


def pair_pack(strips):
    """strips: distinct byte strings. -> ({code: (left, right)}, [packed strip])"""
    free = sorted(set(range(256)) - {b for s in strips for b in s})
    seqs, pairs = [list(s) for s in strips], {}
    for token in free:
        count = collections.Counter()
        for s in seqs:
            i = 0
            while i < len(s) - 1:
                count[s[i], s[i + 1]] += 1
                i += 2 if i + 2 < len(s) and s[i] == s[i + 1] == s[i + 2] else 1
        if not count:
            break
        pair, n = count.most_common(1)[0]
        if n < 4:                       # an entry costs 3 bytes and saves one a use
            break
        pairs[token] = pair
        for s in seqs:
            out, i = [], 0
            while i < len(s):
                if i < len(s) - 1 and (s[i], s[i + 1]) == pair:
                    out.append(token)
                    i += 2
                else:
                    out.append(s[i])
                    i += 1
            s[:] = out
    return pairs, [bytes(s) for s in seqs]


def unpack(pairs, data, length):
    out, stack, i = bytearray(), [], 0
    while len(out) < length:
        if stack:
            b = stack.pop()
        else:
            b = data[i]
            i += 1
        while b in pairs:
            stack.append(pairs[b][1])
            b = pairs[b][0]
        out.append(b)
    return bytes(out)


def rle(colours):
    out, i = bytearray(), 0
    while i < len(colours):
        n = 1
        while i + n < len(colours) and colours[i + n] == colours[i] and n < 15:
            n += 1
        out.append(n << 4 | colours[i])
        i += n
    return bytes(out)


def scenery():
    """The pictures and placements: (pictures, {layer: [(origin column, picture, flipped)]}, mountain picture)."""
    pictures, index, layers = [], {}, {0: [], 2: [], 3: []}
    for layer, sprite, flip, column, y in B.placements():
        if layer == 1:
            continue
        if (sprite, y) not in index:
            index[sprite, y] = len(pictures)
            pictures.append(Picture(sprite, y))
        p = pictures[index[sprite, y]]
        # strips cover an even number of BBC columns; mirrored, an odd picture's spare column is on the left
        origin = column - (p.width & 1 if flip else 0)
        assert origin >= 0
        layers[layer].append((origin, index[sprite, y], int(flip)))
    mountain = Picture(B.MOUNTAIN, 0x17)
    assert mountain.ncc == 6
    return pictures, layers, mountain


def ground():
    """Per ground type (0-3), C64 half bytes (in the high nibble) for BBC rows 0-21, and the two edge rows."""
    def half(byte):
        return sum(code(None if B.PHYSICAL[l] is None else C64[B.PHYSICAL[l]]) << (6 - 2 * i)
                   for i, l in enumerate(B.logical(byte)))
    g = B.L['ground_columns']
    texture = [[half(g[t * t + y]) for y in range(22)] for t in range(4)]
    bottom = [half(v) for v in B.L['ground_edge_bottom_pixel_values'][:4]]
    top = [half(v) for v in B.L['ground_edge_top_pixel_values'][:4]]
    keep = [sum((3 if m == 15 else 0) << (6 - 2 * i) for i, m in enumerate(B.logical(v)))
            for v in B.L['ground_edge_masks'][:4]]
    # The BBC takes a column's type from the Master's MOS ROM at &E000 + (column AND 255), which we do not have:
    # a fixed pseudo-random stand-in
    state, types = 0x5a, []
    for _ in range(256):
        state = (state * 109 + 89) & 255
        types.append(state >> 6)
    return texture, bottom, top, keep, types


def movers():
    """The moving pictures, not compressed (they are drawn every frame): 2 bits a pixel instead of the BBC's 4.
    Format: sprite count; an offset word each (0: none); then per sprite: BBC columns, and per strip:
    first screen-up row, row count, colour, the bytes bottom up."""
    names = []
    text = (B.SRC / 'sprite_straight.6502').read_text()
    table = text.split('.straight_sprite_lo')[1].split('.straight_sprite_hi')[0]
    for item in table.replace('EQUB', ',').split(','):
        item = item.strip()
        if item.startswith('LO('):
            names.append(None if item == 'LO(0)' else item[3:-1])
    blobs, bbc_size = [], 0
    for n, name in enumerate(names):
        if not name:
            blobs.append(b'')
            continue
        data, a, cols = B.L[name], 0, []
        for _ in range(B.L['sprite_column_count'][n] & 127):
            first, count = data[a], data[a + 1]
            cols.append((first, data[a + 2:a + 2 + count][::-1]))
            a += 2 + count
        bbc_size += a
        blob = bytearray([len(cols)])
        for cx in range((len(cols) + 1) // 2):
            px = {}
            for h, (first, idx) in enumerate(cols[cx * 2:cx * 2 + 2]):
                for k, i in enumerate(idx):
                    for j, (l, m) in enumerate(zip(B.logical(B.PIXELS[i]), B.logical(B.MASKS[i]))):
                        if m != 15 and B.PHYSICAL[l] is not None:
                            px[h * 2 + j, first + k] = C64[B.PHYSICAL[l]]
            if not px:
                blob += bytes([0, 0, NONE])
                continue
            lo, hi = min(r for _, r in px), max(r for _, r in px)
            own = collections.Counter(c for c in px.values() if c not in (0, 5)).most_common(1)
            blob += bytes([lo, hi - lo + 1, own[0][0] if own else NONE])
            blob += bytes(sum(code(px.get((i, r))) << (6 - 2 * i) for i in range(4)) for r in range(lo, hi + 1))
        blobs.append(bytes(blob))
    out, offset = bytearray([len(blobs)]), 1 + 2 * len(blobs)
    for b in blobs:
        out += (offset if b else 0).to_bytes(2, 'little')
        offset += len(b)
    return bytes(out) + b''.join(blobs), bbc_size


ZONES = (0, 13, 18, 25)                 # character rows of the three character sets
# The scenery pictures are on disc in sections of the world, loaded as the view moves into them
SECTION = 2048                          # BBC columns
HYSTERESIS = 64                         # how far past a boundary the view goes before the next is loaded
SECTIONS = (B.COLUMNS + SECTION - 1) // SECTION
SECTION_BUF, SECTION_SIZE = 0x7f00, 0x2900              # ends where the work tables begin
PLAYER_FRAMES = (0, 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13)    # running; firing; jump ready, jump, landing; throwing, crouching


def ground_cell(texture, bottom, top, types, cy):
    """The 8 bytes of ground character row cy (22-24) under BBC columns of types (left, right), nothing else there."""
    out = []
    for row in range(cy * 8, cy * 8 + 8):
        y, v = 199 - row, 0
        for h, t in enumerate(types):
            n = top[t] if y == 23 else bottom[t] if y == 22 else texture[t][y]
            v |= n >> (4 * h)
        out.append(v)
    return bytes(out)


def static_chars(mountain):
    """Per zone, the characters every column without scenery is made of: blank first, then plain mountain and ground.
    They are loaded once and never freed, so only scenery costs anything as the picture scrolls."""
    texture, bottom, top = ground()[:3]
    full = []
    for k in range(6):
        col = bytearray(200)
        col[mountain.top:mountain.top + mountain.height] = mountain.strips[k]
        full.append(col)
    zones = []
    for z in range(len(ZONES) - 1):
        chars = [bytes(8)]
        for cy in range(ZONES[z], ZONES[z + 1]):
            if cy < 22:
                chars += [bytes(col[cy * 8:cy * 8 + 8]) for col in full]
            else:
                chars += [ground_cell(texture, bottom, top, (a, b), cy) for a in range(4) for b in range(4)]
        zones.append(list(dict.fromkeys(chars)))
    return zones


def sprite_names():
    text = (B.SRC / 'sprite_straight.6502').read_text()
    table = text.split('.straight_sprite_lo')[1].split('.straight_sprite_hi')[0]
    return [None if i == 'LO(0)' else i[3:-1]
            for i in (x.strip() for x in table.replace('EQUB', ',').split(',')) if i.startswith('LO(')]


def mover_columns(n):
    """Straight sprite n: per BBC column (first row up from the bottom, [pixel indices bottom up]); and its size."""
    data, a, cols = B.L[sprite_names()[n]], 0, []
    for _ in range(B.L['sprite_column_count'][n] & 127):
        first, count = data[a], data[a + 1]
        cols.append((first, data[a + 2:a + 2 + count][::-1]))
        a += 2 + count
    return cols, a


def player_pixels(frame):
    """The player on foot, frame (see PLAYER_FRAMES), facing right: {(x 0-13, rows up from the feet): C64 colour}."""
    anim, first = B.L['animation_table'], B.L['mover_types_first_sprite_animation_offsets']
    legs = anim[(frame + first[0]) & 255]
    torso = anim[(frame + first[0x1c]) & 255]
    raise_ = B.L['sprites_y_offset'][(frame + B.L['mover_types_second_sprite_offset'][0]) & 255]
    px = {}
    for sprite, up in ((legs, 0), (torso, raise_), (B.L['mover_types_third_sprite'][0], raise_ + 8)):
        for c, (start, idx) in enumerate(mover_columns(sprite)[0]):
            for k, i in enumerate(idx):
                for j, (l, m) in enumerate(zip(B.logical(B.PIXELS[i]), B.logical(B.MASKS[i]))):
                    if m != 15 and B.PHYSICAL[l] is not None:
                        px[c * 2 + j, up + start + k] = C64[B.PHYSICAL[l]]
    return px


PLAYER_ROWS = 28
# multicolour sprite pixel codes: 1 = $d025 (black), 2 = the sprite's own colour, 3 = $d026 (yellow)
PLAYER_CODES = {0: 1, 5: 2, 7: 3, 1: 3, 4: 2, 2: 2, 6: 2, 3: 2}   # green; the purple and red details go green


def player_sprites():
    """2 sprites (top, bottom) x PLAYER_FRAMES x 2 directions, 64 bytes each.
    Facing right the player is in columns 0-11 of the BBC's 14, facing left (mirrored) in columns 2-13."""
    out = bytearray()
    for mirrored in (False, True):
        for frame in PLAYER_FRAMES:
            px = player_pixels(frame)
            if mirrored:
                px = {(13 - x - 2, y): c for (x, y), c in px.items()}
            assert all(0 <= x < 12 and 0 <= y < PLAYER_ROWS for x, y in px), (frame, mirrored)
            rows = []
            for r in range(42):
                bits = 0
                for x in range(12):
                    bits = bits << 2 | PLAYER_CODES.get(px.get((x, PLAYER_ROWS - 1 - r)), 0)
                rows.append(bits.to_bytes(3, 'big'))
            for half in (rows[:21], rows[21:]):
                out += b''.join(half) + b'\0'
    return bytes(out)


def figure_pixels(mover_type, enemy, frame):
    """A ground mover as the BBC composes it, facing right: ({(x, rows up from the feet): C64 colour}, BBC columns)."""
    anim, first = B.L['animation_table'], B.L['mover_types_first_sprite_animation_offsets']
    parts = B.L['mover_types_parts'][mover_type]
    pieces = [(anim[(frame + first[mover_type]) & 255], 0)]
    if parts < 2:
        up = B.L['sprites_y_offset'][(frame + B.L['mover_types_second_sprite_offset'][mover_type]) & 255]
        pieces.append((anim[(frame + first[mover_type + 0x1c]) & 255], up))
        if parts == 0:
            pieces.append((B.L['mover_types_third_sprite'][mover_type], up + 8))
    # get_mover_type_and_colour: white in place of green for most enemies
    tc = mover_type | enemy << 7
    table = B.L['unflipped_white_pixel_table'] if enemy and tc not in (0x85, 0x87) and tc < 0x95 else B.PIXELS
    px, widths = {}, set()
    for sprite, up in pieces:
        cols = mover_columns(sprite)[0]
        widths.add(len(cols))
        for c, (start, idx) in enumerate(cols):
            for k, i in enumerate(idx):
                for j, (l, m) in enumerate(zip(B.logical(table[i]), B.logical(B.MASKS[i]))):
                    if m != 15 and B.PHYSICAL[l] is not None:
                        px[c * 2 + j, up + start + k] = C64[B.PHYSICAL[l]]
    assert len(widths) == 1, (mover_type, frame)    # so that mirroring the whole mirrors each part
    return px, widths.pop()


def sprite_own(mover_type, enemy, px):
    """The colour a picture's sprites have to themselves; black and yellow are shared by all sprites."""
    if mover_type == 14:
        return 2 if 2 in px.values() else 1             # an explosion: red, its last smoke white
    return 1 if enemy or mover_type in (13, 15, 16, 17, 18, 19, 27) else 5  # white (and skeletons, what flies); allies green


def sprite_code(colour, own, enemy):
    if colour is None:
        return 0
    if colour == 0:
        return 1
    if colour == 7:
        return 3
    if colour == own:
        return 2
    return 1 if enemy else 2            # the red and purple details


def figure_picture(mover_type, enemy, frame):
    """A ground mover facing right, as sprite columns: (columns 1 or 2, width of the BBC picture in pixels, pixels cut
    from its left, own colour, first row, rows) - rows 0-31 down to the feet, each 3 bytes a column."""
    px, width = figure_pixels(mover_type, enemy, frame)
    width *= 2
    left, right = min(x for x, _ in px), max(x for x, _ in px)
    columns = 1 if right - left + 1 <= 14 else 2        # a soldier's 13 or 14 loses a pixel or two
    span = 12 * columns
    # the window of that width with the most of the picture
    cut = max(range(min(left, max(right - span + 1, 0)), max(right - span + 1, left) + 1),
              key=lambda c: (sum(c <= x < c + span for x, _ in px), -c))
    own = sprite_own(mover_type, enemy, px)
    if mover_type in (15, 16, 17, 18, 27):              # what flies: red on the C64's brown hills is lost
        px = {k: 7 if c == 2 else c for k, c in px.items()}
    top = 31 - max(y for _, y in px)
    assert top >= 0
    rows = []
    for r in range(top, 32):
        row = b''
        for k in range(columns):
            bits = 0
            for i in range(12):
                bits = bits << 2 | sprite_code(px.get((cut + 12 * k + i, 31 - r)), own, enemy)
            row += bits.to_bytes(3, 'big')
        rows.append(row)
    return columns, width, cut, own, top, rows


SOLDIER_FRAMES = (0, 1, 2, 3, 4, 5, 6, 7, 8, 12)    # walking; firing, crouched firing; gun down; throwing


def level_kinds():
    """(type, enemy) of every mover the level places, and what they become: skeletons, explosions, the bullet."""
    # skeletons and explosions; bullet, grenade, bomb, rocket, shell; the craft to board and the enemy helicopters
    craft = ({(t, 0) for t in B.L['player_helicopters_type'][:10]}
             | {(t & 127, t >> 7) for t in B.L['new_helicopter_types'][:8]})
    return (sorted({(t & 127, t >> 7) for t in B.L['new_movers_type'][:117]} | craft)
            + [(13, 0), (14, 0), (15, 0), (16, 0), (17, 0), (18, 0), (27, 0)])


# the craft: the boardable ones and the enemy helicopters. The tank never leaves the ground
CRAFT_TYPES = (5, 6, 7, 8, 11, 20, 22, 23, 24, 25, 26)
TANK = 20


def picture_mode(mover_type):
    """How a type's frame numbers choose pictures: 0 one picture; 1 a soldier; 2 in order; 3 a craft (two of its
    frames, and the wreck)."""
    return 1 if mover_type < 5 else 3 if mover_type in CRAFT_TYPES else 2 if mover_type in (13, 14) else 0


def figure_frames(mover_type):
    if mover_type < 5:      # the throwing picture only for those with something to throw
        return SOLDIER_FRAMES if B.L['mover_types_new_grenade_bomb_or_rocket_type'][mover_type] else SOLDIER_FRAMES[:-1]
    if mover_type in CRAFT_TYPES:
        n = B.L['mover_types_animation_frame'][mover_type]
        return (0, max(n // 2, 0) if n > 1 else 0, n)          # the wreck is the frame after the last
    return {13: (0, 1, 2, 3), 14: (0, 1, 2, 3, 4)}.get(mover_type, (0,))


def figure_frame(mover_type, frame):
    """The picture used for a mover's frame number."""
    frames = figure_frames(mover_type)
    if picture_mode(mover_type) == 3:
        n = frames[2]
        return n if frame >= n else frames[1] if frame * 2 >= n else 0
    return frame if frame in frames else 0


def figures():
    """The movers' pictures. -> asm lines, bytes used.
    A picture: columns, pixels from the mover's left facing right, the same facing left (both signed), colour,
    first row, then the rows."""
    pictures, first, bodies = [], [255] * 56, []
    for mover_type, enemy in level_kinds():
        first[mover_type * 2 + enemy] = len(pictures)
        made = []
        for frame in figure_frames(mover_type):
            # only what the player rides is ever seen wrecked: an enemy flyer goes straight to an explosion
            if enemy and picture_mode(mover_type) == 3 and frame == figure_frames(mover_type)[2]:
                frame = 0
            made.append(figure_picture(mover_type, enemy, frame))
        # a craft's two rotor pictures differ only in their top rows: the rest (the body) is kept once, and each of the two
        # is its own top rows and the number of the body's picture
        body = None
        if picture_mode(mover_type) == 3 and len(made) == 3:
            (c0, w0, cut0, own0, top0, rows0), (c1, w1, cut1, own1, top1, rows1) = made[0], made[1]
            same = 0
            if (c0, cut0, w0 - cut0, own0, top0) == (c1, cut1, w1 - cut1, own1, top1) and len(rows0) == len(rows1):
                while same < len(rows0) and rows0[-1 - same] == rows1[-1 - same]:
                    same += 1
            if 8 <= same < len(rows0):
                body = bytes([c0, cut0 & 255, (w0 - cut0 - 12 * c0) & 255, own0, 32 - same]) + b''.join(rows0[len(rows0) - same:])
                if body not in bodies:
                    bodies.append(body)
                split = len(rows0) - same
        for k, (columns, width, cut, own, top, rows) in enumerate(made):
            head = bytes([columns, cut & 255, (width - cut - 12 * columns) & 255, own, top])
            if body is not None and (k < 2 or made[k] == made[0]):     # (an enemy's wreck is its first picture)
                pictures.append((bytes([columns | 128]) + head[1:] + bytes([split]), bodies.index(body), b''.join(rows[:split])))
            else:
                pictures.append(head + b''.join(rows))
    ordinary = len(pictures)
    pictures = [p if isinstance(p, bytes) else p[0] + bytes([ordinary + p[1]]) + p[2] for p in pictures] + bodies
    out = asm_bytes('figure_first', bytes(first))
    labels = [pictures.index(p) for p in pictures]      # a picture that comes again is stored once
    out += ['figure_lo: .byte ' + ','.join('<figure%d' % i for i in labels),
            'figure_hi: .byte ' + ','.join('>figure%d' % i for i in labels)]
    # the craft are 28 rows tall, more than a sprite: some of the pictures live in free RAM beside the sprite blocks
    # (XPICS, copied there at the start), the largest first, as many as fit
    unique = sorted(set(labels))
    rooms, where = list(XPICS_SIZES), {}
    for i in sorted(unique, key=lambda i: -len(pictures[i])):
        for r in range(len(rooms)):
            if len(pictures[i]) <= rooms[r]:
                rooms[r] -= len(pictures[i])
                where[i] = r
                break
    for r, seg in enumerate(('XPICS', 'XPICS2')):
        out += ['.segment "%s"' % seg]
        for i in sorted(i for i in where if where[i] == r):
            out += asm_bytes('figure%d' % i, pictures[i])
    out += ['.segment "RODATA"']
    for i in unique:
        if i not in where:
            out += asm_bytes('figure%d' % i, pictures[i])
    return out, 56 + 2 * len(pictures) + sum(len(pictures[i]) for i in unique if i not in where)


XPICS_SIZES = (448, 186)        # $ce40-$cfff, which nothing else uses, and $ff40-$fff9, below the vectors


def asm_bytes(label, data):
    lines = [label + ':'] if label else []
    for i in range(0, len(data), 16):
        lines.append('        .byte ' + ','.join('$%02x' % b for b in data[i:i + 16]))
    return lines


def section_pictures(pictures, layers, k):
    """Which pictures can be seen, or built ahead, while section k is the one in memory."""
    first, last = k * SECTION - HYSTERESIS - 8, (k + 1) * SECTION + HYSTERESIS + 80 + 8
    return sorted({pic for recs in layers.values() for origin, pic, _ in recs
                   if origin + 2 * pictures[pic].ncc > first and origin < last})


def section_blob(pictures, wanted, packed_of):
    """Section file contents, to lie at SECTION_BUF: the pictures' table of strip lists (low bytes, then high), the
    lists, the strips and colour lists they point at. A picture not in the section gets blank strips."""
    n = len(pictures)
    blank_strip, blank_colours = bytes(200), bytes([0xf8, 0xf8])    # 200 literals of nothing; no colours
    data, where = bytearray(), {}
    base = SECTION_BUF + 2 * n
    widest = max(p.ncc for p in pictures)
    lists_size = 4 * (sum(pictures[i].ncc for i in wanted) + widest)
    start = base + lists_size

    def put(blob):
        if blob not in where:
            where[blob] = start + len(data)
            data.extend(blob)
        return where[blob]

    lists, address = bytearray(), {}
    for _ in range(widest):                                         # the list every absent picture shares
        lists += put(blank_strip).to_bytes(2, 'little') + put(blank_colours).to_bytes(2, 'little')
    for i in wanted:
        address[i] = base + len(lists)
        p = pictures[i]
        for s, c in zip(p.strips, p.colours):
            lists += put(packed_of[s]).to_bytes(2, 'little') + put(rle(c)).to_bytes(2, 'little')
    assert len(lists) == lists_size
    table = [address.get(i, base) for i in range(n)]
    return bytes(a & 255 for a in table) + bytes(a >> 8 for a in table) + lists + data


def build():
    pictures, layers, mountain = scenery()
    distinct = list(dict.fromkeys(s for p in pictures for s in p.strips))
    pairs, packed = pair_pack(distinct)
    for s, d in zip(distinct, packed):
        assert unpack(pairs, d, len(s)) == s
    packed_of = dict(zip(distinct, packed))
    sections = [section_blob(pictures, section_pictures(pictures, layers, k), packed_of) for k in range(SECTIONS)]
    for k, blob in enumerate(sections):
        assert len(blob) <= SECTION_SIZE, 'section %d is %d bytes' % (k, len(blob))
    out = ['; made by tools/pack.py - do not edit', 'NPICTURES = %d' % len(pictures), 'NPAIRS = %d' % len(pairs),
           'MTOP = %d' % mountain.top, 'MHEIGHT = %d' % mountain.height, 'MCTOP = %d' % mountain.ctop,
           'MCHGT = %d' % mountain.chgt, 'GROUND_RED = %d' % GROUND_RED,
           'WORLD_CHARS = %d' % (B.COLUMNS // 2), '.segment "RODATA"']
    out += asm_bytes('pair_code', bytes(pairs))
    out += asm_bytes('pair_left', bytes(p[0] for p in pairs.values()))
    out += asm_bytes('pair_right', bytes(p[1] for p in pairs.values()))
    for name, attr in (('pic_ncc', 'ncc'), ('pic_top', 'top'), ('pic_height', 'height'), ('pic_ctop', 'ctop'),
                       ('pic_chgt', 'chgt')):
        out += asm_bytes(name, bytes(getattr(p, attr) for p in pictures))
    # the strips themselves are in the section files, which load here
    out += ['SECTION_BUF = $%04x' % SECTION_BUF, 'SECTION_SIZE = $%04x' % SECTION_SIZE, 'SECTIONS = %d' % SECTIONS,
            'SECTION_COLUMNS = %d' % SECTION, 'HYSTERESIS = %d' % HYSTERESIS,
            'pic_strips_lo = SECTION_BUF', 'pic_strips_hi = SECTION_BUF + NPICTURES']
    for layer, name in ((0, 'place_clouds'), (2, 'place_two'), (3, 'place_one')):
        recs = layers[layer]
        out.append(name + ':')
        out += ['        .word %d\n        .byte %d,%d' % r for r in recs]
        out.append('        .word $fff0\n        .byte 0,0')
    for k in range(6):
        out += asm_bytes('mountain%d' % k, mountain.strips[k])
    out += ['mountain_lo: .byte ' + ','.join('<mountain%d' % k for k in range(6)),
            'mountain_hi: .byte ' + ','.join('>mountain%d' % k for k in range(6))]
    out += asm_bytes('mountain_colour', bytes(mountain.colours[k][j] for k in range(6) for j in range(mountain.chgt)))
    texture, bottom, top, keep, types = ground()
    out += asm_bytes('ground_texture', bytes(texture[t][y] for t in range(4) for y in range(22)))
    out += asm_bytes('ground_bottom', bytes(bottom)) + asm_bytes('ground_top', bytes(top))
    out += asm_bytes('ground_keep', bytes(keep)) + asm_bytes('ground_type', bytes(sum(types[4 * j + k] << 2 * k for k in range(4)) for j in range(64)))      # (2 bits each, by column mod 256)

    statics = static_chars(mountain)
    out += ['ZONE%d = %d' % (i, ZONES[i]) for i in (1, 2)]
    out += asm_bytes('static_count', bytes(len(z) for z in statics))
    for z, chars in enumerate(statics):
        out += asm_bytes('static%d' % z, b''.join(chars))
    out += ['static_lo: .byte <static0, <static1, <static2', 'static_hi: .byte >static0, >static1, >static2']
    figure_lines, figure_size = figures()
    out += figure_lines
    players = player_sprites()
    out += ['PLAYER_BLOCKS = %d' % (len(players) // 64), 'PLAYER_FACING = %d' % (len(PLAYER_FRAMES) * 2)]
    # copied up to the video bank at the start and not wanted again: its space is then reused
    out += ['.segment "ONCE"'] + asm_bytes('player_data', players) + ['.segment "RODATA"']
    # BBC frame number -> its first sprite block, facing right
    out += asm_bytes('frame_block', bytes(2 * PLAYER_FRAMES.index(f) if f in PLAYER_FRAMES else 0 for f in range(16)))

    # the level's movers and its trigger points, as the BBC has them
    out += asm_bytes('new_movers_type', bytes(B.L['new_movers_type'][:117]))
    out += asm_bytes('new_movers_low', bytes(B.L['new_movers_initial_x_low'][:117]))
    out += asm_bytes('new_movers_high', bytes(B.L['new_movers_initial_x_high_and_flags'][:117]))
    # (the low table's 38th byte is the high table's first, as in the original)
    out += asm_bytes('trigger_low', bytes(B.L['trigger_points_x_low_table'][:38]))
    out += asm_bytes('trigger_high', bytes(B.L['trigger_points_x_high_table'][:38]))
    out += asm_bytes('mover_frames', bytes(B.L['mover_types_animation_frame'][:28]))
    out += asm_bytes('type_width', bytes(B.L['mover_types_width_table'][:28]))
    out += asm_bytes('type_height', bytes(B.L['mover_types_height_table'][:28]))
    for name, table in (('bullet_type', 'new_bullet_type'), ('bullet_y_offset', 'new_bullet_y_offset'),
                        ('bullet_y_velocity', 'new_bullet_y_velocity'),
                        ('grenade_type', 'new_grenade_bomb_or_rocket_type'),
                        ('grenade_y_offset', 'new_grenade_bomb_or_rocket_y_offset'),
                        ('grenade_y_velocity', 'new_grenade_bomb_or_rocket_y_velocity'),
                        ('max_cooldown', 'maximum_firing_cooldown')):
        out += asm_bytes(name, bytes(B.L['mover_types_' + table][:28]))
    out += asm_bytes('sprites_y', bytes(B.L['sprites_y_offset'][:16]))
    out += asm_bytes('picture_mode', bytes(picture_mode(t) for t in range(28)))
    # the game's lettering, and its points: hundreds and tens, by type (types 21 on at 11 on)
    # (after the digits and the letters, one more glyph: the infinity sign Redux's lives digit shows for 10, an 8 on its side)
    out += asm_bytes('font', bytes(B.L['font_data'][:168]) + bytes([0x18, 0x24, 0x18, 0x18, 0x24, 0x18]))
    for name, table in (('score_hundreds', 'mover_type_scoring_table'), ('score_tens', 'mover_type_scoring_tens_table')):
        points = B.L[table][:18]
        assert all(v % 6 == 0 and v < 60 for v in points), table
        out += asm_bytes(name, bytes(v // 6 for v in points))
    out += asm_bytes('craft_type', bytes(B.L['player_helicopters_type'][:10]))
    out += asm_bytes('craft_x_low', bytes(B.L['player_helicopters_initial_x_low'][:10]))
    out += asm_bytes('craft_x_high', bytes(B.L['player_helicopters_initial_x_high'][:10]))
    out += asm_bytes('vertical_speed', bytes(B.L['player_helicopter_types_vertical_speed'][:22]))
    out += asm_bytes('helicopter_types', bytes(B.L['new_helicopter_types'][:8]))
    # the BBC takes which helicopters come from the level data's first bytes, as they lie in memory
    out += asm_bytes('helicopter_data', bytes((B.L['enemy_helicopters_initial_x'][:2] + B.L['scenery_data_one'])[:64]))

    mv, mv_bbc = movers()
    nstrips = sum(p.ncc for p in pictures)
    sizes = [
        ('BBC scenery data (its run-length format, all four blocks)', 31263),
        ('C64 strips unpacked', sum(map(len, distinct))),
        ('C64 strips packed', sum(map(len, packed))),
        ('SCENERY IN MEMORY', 0),
        ('section buffer (the largest of %s)' % ', '.join(str(len(s)) for s in sections), SECTION_SIZE),
        ('pair dictionary', 3 * len(pairs)),
        ('picture table (%d pictures)' % len(pictures), 5 * len(pictures)),
        ('placements (%d)' % sum(map(len, layers.values())), 4 * (sum(map(len, layers.values())) + 3)),
        ('mountain, not packed', 6 * (mountain.height + mountain.chgt) + 12),
        ('ground tables', 4 * 22 + 12 + 256),
    ]
    sizes.append(('SCENERY TOTAL IN MEMORY', sum(n for _, n in sizes[3:])))
    sizes += [('fixed characters', 8 * sum(map(len, statics))), ('player sprites (on foot)', len(players)),
              ('ground movers\' pictures', figure_size)]
    sizes += [('BBC mover pictures (straight format)', mv_bbc), ('C64 mover pictures', len(mv))]
    return '\n'.join(out) + '\n', mv, ''.join('%7d  %s\n' % (n, label) for label, n in sizes), sections


if __name__ == '__main__':
    DITHER_HILLS = '--hills' in sys.argv[2:]
    outdir = Path(sys.argv[1])
    outdir.mkdir(parents=True, exist_ok=True)
    asm, mv, report, sections = build()
    for k, blob in enumerate(sections):                             # program files, to load where they belong
        (outdir / ('s%d' % k)).write_bytes(SECTION_BUF.to_bytes(2, 'little') + blob)
    (outdir / 'world_data.s').write_text(asm)
    (outdir / 'movers.bin').write_bytes(mv)
    (outdir / 'pack.txt').write_text(report)
    print(report, end='')
