#!/usr/bin/env python3
"""The original's loading picture (the title picture the BBC game's SCREEN file draws, MODE 2, 160 x 120) as a C64
multicolour bitmap, packed.     pack_loading.py OUT [PREVIEW.png]    (OUT: the disk file P0, with its load address)

Decoded exactly as the BBC's own code does it (src/title.6502 and title_data.6502 of strykers-run's tag
step1-byte-identical-rebuild, which is the disc's file). The BBC's 8 colours become C64 colours; a 4 x 8 cell can hold
four of them (the shared background and three of its own), so a cell with more has its rarest colours changed to the
nearest of the rest."""
import re
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
UPSTREAM = Path(__import__('os').environ.get('UPSTREAM', ROOT.parent / 'strykers-run'))
TAG = 'step1-byte-identical-rebuild'
# BBC physical colours 0-7 (black red green yellow blue magenta cyan white) as C64 colours
C64_OF = [0, 2, 5, 7, 6, 4, 3, 1]
# approximate RGB of the C64's colours, for choosing the nearest
RGB = {0: (0, 0, 0), 1: (255, 255, 255), 2: (136, 57, 50), 3: (103, 182, 189), 4: (139, 63, 150), 5: (85, 160, 73),
       6: (64, 49, 141), 7: (191, 206, 114)}
BACKGROUND = 3                  # cyan: the sky


def source(name):
    return subprocess.run(['git', '-C', str(UPSTREAM), 'show', '%s:src/%s' % (TAG, name)], check=True,
                          capture_output=True, text=True).stdout


def decode():
    data_src, code_src = source('title_data.6502'), source('title.6502')

    def block(name):
        m = re.search(r'\.' + name + r'\n(.*?)(?=\n\.|\Z)', data_src, re.S)
        return bytes(int(x, 16) for x in re.findall(r'&([0-9A-Fa-f]{2})', m.group(1)))
    mask = bytes(int(x, 16) for x in re.findall(r'&([0-9A-Fa-f]{2})',
                                                  re.search(r'\.mask_table\n(.*?)\n\n', code_src, re.S).group(1)))
    mem = bytearray(0x8000)

    def unpack(data, addr):
        col = scr = addr
        i = 0
        while True:
            b = data[i]
            if b == 0:
                i += 1
                if data[i] & 0x80:
                    return
                i += 1
                col += 8
                scr = col
                continue
            if b & 0x80:
                n, pv = (3 if b & 0x40 else 1), b & 0x3f
            elif b & 0x40:
                n, pv = 2, b & 0x3f
            else:
                n = b
                i += 1
                pv = data[i]
            i += 1
            for _ in range(n):
                mem[scr] = (mem[scr] & mask[pv]) ^ pv
                scr = scr - 1 if scr & 7 else scr - 0x279
    unpack(block('packed_data_zero'), 0x7d87)
    unpack(block('packed_data_one'), 0x7c24)
    logical = [6, 1, 2, 3, 4, 5, 0, 7]          # the picture's palette writes: logical 0 is cyan, 6 black
    px = [[0] * 160 for _ in range(120)]
    for y in range(15):
        for x in range(80):
            for line in range(8):
                b = mem[0x5a80 + y * 640 + x * 8 + line]
                for p in range(2):
                    s = 7 - p
                    c = (b >> s & 1) << 3 | (b >> (s - 2) & 1) << 2 | (b >> (s - 4) & 1) << 1 | (b >> (s - 6) & 1)
                    px[y * 8 + line][x * 2 + p] = C64_OF[logical[c & 7] if c < 8 else logical[c & 7]]
    return px


def dist(a, b):
    return sum((p - q) ** 2 for p, q in zip(RGB[a], RGB[b]))


def convert(px):
    """-> bitmap (15 rows of 40 cells of 8 bytes), screen RAM (600), colour RAM (600), and the result's pixels."""
    bitmap, screen, colour = bytearray(), bytearray(), bytearray()
    out = [row[:] for row in px]
    for cy in range(15):
        for cx in range(40):
            cell = [px[cy * 8 + y][cx * 4 + x] for y in range(8) for x in range(4)]
            counts = {}
            for c in cell:
                if c != BACKGROUND:
                    counts[c] = counts.get(c, 0) + 1
            keep = sorted(counts, key=lambda c: -counts[c])[:3]
            palette = [BACKGROUND] + keep
            while len(palette) < 4:
                palette.append(palette[-1])
            # codes: 0 background, 1 screen high nibble, 2 screen low nibble, 3 colour RAM
            hi, lo, col = (palette[1], palette[2], palette[3])
            for y in range(8):
                byte = 0
                for x in range(4):
                    c = cell[y * 4 + x]
                    code = min(range(4), key=lambda k: dist(c, palette[k]))
                    byte = byte << 2 | code
                    out[cy * 8 + y][cx * 4 + x] = palette[code]
                bitmap.append(byte)
            screen.append(hi << 4 | lo)
            colour.append(col)
    return bytes(bitmap), bytes(screen), bytes(colour), out


ROW0 = 5                        # the picture's first cell row on the 25-row screen (120 lines of 200: centred)
BUFFER = 0x7f00                 # where P0 loads: the section buffer, which the next file then overwrites
BITMAP_AT = 0xe000 + ROW0 * 320 # the unpacked 6000 bytes: the bitmap, then the screen RAM, then the colour RAM


def lz(data):
    """LZSS: a flag byte for each 8 tokens (bit 0 first; 1 = a literal byte), a match is two bytes: the distance's low
    byte, then its top 4 bits and the length - 3 (3-18) in the low 4. The unpacker stops at the known length."""
    tokens, i = [], 0
    heads = {}
    while i < len(data):
        best = (0, 0)
        key = bytes(data[i:i + 3])
        for j in reversed(heads.get(key, [])):
            if i - j > 4095:
                break
            n = 0
            while n < 18 and i + n < len(data) and data[j + n] == data[i + n]:
                n += 1
            if n > best[0]:
                best = (n, i - j)
                if n == 18:
                    break
        step = best[0] if best[0] >= 3 else 1
        tokens.append(('m', best) if best[0] >= 3 else ('l', data[i]))
        for k in range(i, i + step):
            heads.setdefault(bytes(data[k:k + 3]), []).append(k)
        i += step
    out = bytearray()
    for k in range(0, len(tokens), 8):
        group = tokens[k:k + 8]
        out.append(sum(1 << b for b, t in enumerate(group) if t[0] == 'l'))
        for t in group:
            if t[0] == 'l':
                out.append(t[1])
            else:
                n, d = t[1]
                out += bytes([d & 255, d >> 8 << 4 | n - 3])
    return bytes(out)


def unlz(packed, size):
    out, i, flags, left = bytearray(), 0, 0, 0
    while len(out) < size:
        if left == 0:
            flags, i, left = packed[i], i + 1, 8
        bit, flags, left = flags & 1, flags >> 1, left - 1
        if bit:
            out.append(packed[i])
            i += 1
        else:
            d, n = packed[i] | packed[i + 1] >> 4 << 8, (packed[i + 1] & 15) + 3
            i += 2
            for _ in range(n):
                out.append(out[-d])
    return bytes(out)


def main():
    px = decode()
    bitmap, screen, colour, out = convert(px)
    if len(sys.argv) > 2:
        im = Image.new('RGB', (160, 120))
        for y in range(120):
            for x in range(160):
                im.putpixel((x, y), RGB[out[y][x]])
        im.resize((640, 480), Image.NEAREST).save(sys.argv[2])
    raw = bitmap + screen + colour
    packed = lz(raw)
    assert unlz(packed, len(raw)) == raw
    if len(sys.argv) > 1 and sys.argv[1] != '/dev/null':
        Path(sys.argv[1]).write_bytes(bytes([BUFFER & 255, BUFFER >> 8]) + packed)
    print('loading picture: %d bytes packed (of %d)' % (len(packed), len(raw)))


main()
