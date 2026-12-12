#!/usr/bin/env python3
"""Look for foreign colours below the feet line in VICE pictures: under screen row 177 there is only ground (two
colours), unless a bridge is there.   tools/vice_check.py PNG..."""
import sys
from collections import Counter

from PIL import Image

LEFT, TOP = 32, 35                      # the 320 x 200 window in VICE's PAL picture
for f in sys.argv[1:]:
    im = Image.open(f).convert('RGB')
    band = [(x, y, im.getpixel((LEFT + x, TOP + y))) for y in range(177, 200) for x in range(8, 312)]
    common = [c for c, _ in Counter(c for _, _, c in band).most_common(2)]
    odd = [(x, y) for x, y, c in band if c not in common]
    if odd:
        xs, ys = [p[0] for p in odd], [p[1] for p in odd]
        print('%s: %d pixels, x %d-%d, rows %d-%d' % (f.split('/')[-1], len(odd), min(xs), max(xs), min(ys), max(ys)))
