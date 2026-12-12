#!/usr/bin/env python3
"""The loading picture: file P0 unpacked by the 6502 code into the video bank, byte for byte what tools/pack_loading.py
converted, with black round it.     test_loading.py BUILD"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

build = Path(sys.argv[1])
src = (Path(__file__).resolve().parent / 'pack_loading.py').read_text().replace('\nmain()\n', '\n')
ns = {'__file__': str(Path(__file__).resolve().parent / 'pack_loading.py')}
exec(compile(src, 'pack_loading', 'exec'), ns)
bitmap, screen, colour, _ = ns['convert'](ns['decode']())

p0 = (build / 'gen' / 'p0').read_bytes()
assert p0[0] | p0[1] << 8 == ns['BUFFER']
game = Game(build)
mem = game.cpu.m
mem[ns['BUFFER']:ns['BUFFER'] + len(p0) - 2] = p0[2:]
mem[0xdd00] = 3
cycles = game.call('draw_picture')
row0 = ns['ROW0']
at = lambda a, n: bytes(mem[a:a + n])
assert at(0xe000 + row0 * 320, 4800) == bitmap, 'bitmap'
assert at(0xc000 + row0 * 40, 600) == screen, 'screen RAM'
assert at(0xd800 + row0 * 40, 600) == colour, 'colour RAM'
assert at(0xe000, row0 * 320) == b'\x55' * (row0 * 320), 'black above'
assert at(0xe000 + (row0 + 15) * 320, (10 - row0) * 320) == b'\x55' * ((10 - row0) * 320), 'black below'
assert at(0xc000, row0 * 40) == bytes(row0 * 40) and at(0xc000 + (row0 + 15) * 40, (10 - row0) * 40) == bytes((10 - row0) * 40)
assert (mem[0xd018], mem[0xd011], mem[0xd016], mem[0xd021]) == (0x08, 0x3b, 0x18, 3), 'the video registers'
assert mem[0xdd00] & 3 == 0, 'video bank 3'
print('loading picture: %d bytes packed, unpacked and drawn in %d cycles; bitmap, screen and colours exact, black round it'
      % (len(p0) - 2, cycles))
