#!/usr/bin/env python3
"""Mock-ups of the BBC Redux's dithered hills (strykers-run decision 64) on the C64: the hill regions closed off by the
ridge lines are filled by range (far, mid, fore) with a Bayer 4x4 ordered dither. Three recipes and the plain hills, on
the real scenery of three places in the world; the C64's four colours a cell are applied (how many cells lose one)."""
import collections
import contextlib
import io
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
with contextlib.redirect_stdout(io.StringIO()):
    import mockup as M          # builds the world and the scenes (and its own pictures)
from PIL import Image, ImageDraw

BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
# BBC physical colours: 0 black 1 red 2 green 3 yellow 4 blue 5 magenta 6 cyan 7 white
RECIPES = {
    "the BBC's: far blue 4/16, mid red 6/16, fore red 2/16": [(4, 4), (1, 6), (1, 2)],
    "haze: far cyan 5/16, mid red 4/16, fore black 3/16": [(6, 5), (1, 4), (0, 3)],
    "black only, darker the nearer: 2/16, 4/16, 6/16": [(0, 2), (0, 4), (0, 6)],
}


def regions(full):
    """Enclosed transparent areas (not joined to the sky at the top), as lists of (x, y)."""
    H, W = len(full), len(full[0])
    seen = [[False] * W for _ in range(H)]
    out = []
    for y0 in range(H):
        for x0 in range(W):
            if full[y0][x0] is not None or seen[y0][x0]:
                continue
            stack, comp, sky = [(x0, y0)], [], False
            seen[y0][x0] = True
            while stack:
                x, y = stack.pop()
                comp.append((x, y))
                if y == 0:
                    sky = True
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < W and 0 <= ny < H and not seen[ny][nx] and full[ny][nx] is None:
                        seen[ny][nx] = True
                        stack.append((nx, ny))
            if not sky and len(comp) >= 10:
                out.append(comp)
    return out


def dither(full, left, recipe):
    out = [row[:] for row in full]
    comps = [c for c in regions(full) if M.SPLIT - 6 <= sum(y for _, y in c) / len(c) <= 176]
    if not comps:
        return out, 0
    means = sorted(sum(y for _, y in c) / len(c) for c in comps)
    far, mid = means[len(means) // 3], means[2 * len(means) // 3]
    for comp in comps:
        mean = sum(y for _, y in comp) / len(comp)
        colour, density = recipe[0 if mean < far else 1 if mean < mid else 2]
        for x, y in comp:
            if BAYER[y % 4][(x + 2 * left) % 4] < density:
                out[y][x] = colour
    return out, len(comps)


big = M.big
rows = []
for name in ('middle', 'late'):
    left = M.scenes[name]
    back, full, player = M.scene(left, [M.HELI])
    items = []
    im, bad = M.render_c64(full, player, 14, 8)
    items.append(('%s, the hills as they are: %d of 1000 cells lose a colour' % (name, bad), im))
    for label, recipe in RECIPES.items():
        d, n = dither(full, left, recipe)
        im, bad = M.render_c64(d, player, 14, 8)
        items.append(('%s, %s: %d cells lose a colour' % (name, label, bad), im))
    rows.append(items)
sheet = Image.new('RGB', (970 * 2 - 10, 624 * 4), (40, 40, 40))
draw = ImageDraw.Draw(sheet)
for r, items in enumerate(rows):
    for i, (label, im) in enumerate(items):
        x, y = (i % 2) * 970, (r * 2 + i // 2) * 624
        draw.text((x + 6, y + 6), label, fill=(255, 255, 255), font_size=16)
        sheet.paste(big(im), (x, y + 24))
sheet.save(HERE / 'hills.png')
for items in rows:
    for label, im in items:
        print(label)
