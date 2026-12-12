"""The whole world composed the BBC's way, in BBC bytes (as strykers-run's tools/worldmap.py does it): the tests'
reference, independent of the packed C64 data."""
import bbcdata as B
import pack


def swap(b):
    return ((b & 0xaa) >> 1) | ((b & 0x55) << 1)


def world():
    w = [[0] * B.ROWS for _ in range(B.COLUMNS + 64)]
    cache = {}
    for layer in range(4):
        for lay, sprite, flip, column, y in B.placements():
            if lay != layer:
                continue
            if sprite not in cache:
                cache[sprite] = B.scenery(sprite)
            cols = cache[sprite][::-1] if flip else cache[sprite]
            for x, col in enumerate(cols):
                for r, i in enumerate(col):
                    if y + r < B.ROWS:
                        m, v = B.MASKS[i], B.PIXELS[i]
                        if flip:
                            m, v = swap(m), swap(v)
                        w[column + x][y + r] = w[column + x][y + r] & m ^ v
    types = pack.ground()[4]
    g = B.L['ground_columns']
    for c, col in enumerate(w):
        t = types[c & 255]
        if col[9]:
            continue
        top = 20
        if not col[21]:
            col[22] = B.L['ground_edge_bottom_pixel_values'][t]
            col[23] = col[23] & B.L['ground_edge_masks'][t] ^ B.L['ground_edge_top_pixel_values'][t]
            top = 22
        for y in range(top):
            col[y] = g[t * t + y]
    return w


def pixels(w, charcol):
    """The 4 x 200 pixels of world character column charcol, top down: C64 colour or None."""
    out = [[None] * 4 for _ in range(200)]
    for h in range(2):
        col = w[charcol * 2 + h]
        for row in range(200):
            for k, l in enumerate(B.logical(col[199 - row])):
                p = B.PHYSICAL[l]
                out[row][h * 2 + k] = None if p is None else pack.C64[p]
    return out
