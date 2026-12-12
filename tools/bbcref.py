"""The original BBC game, for comparison: strykers-run's byte-identical build (`make original` there) run routine by
routine in the 6502 interpreter, with a Master's sideways banks. The operating system and the screen waits are stubbed:
this checks the game's rules, not its picture or timing."""
import json
from pathlib import Path

import bbcdata as B
import sim6502

import os
# the original's build; or, with BBC_ORACLE=DIR[:STEM], another build of strykers-run (the Redux one: `make redux-oracle`)
_oracle = os.environ.get('BBC_ORACLE')
if _oracle:
    _dir, _, STEM = _oracle.partition(':')
    BUILD = Path(_dir)
    STEM = STEM or 'strykers'
else:
    BUILD = B.UPSTREAM / 'build' / 'original' / 'build'
    STEM = 'strykers'


class CMOS(sim6502.CPU):
    """The interpreter plus the 65C12 instructions the game uses, and the sideways banks at &8000."""

    def __init__(self):
        super().__init__()
        self.banks = [bytearray(0x4000) for _ in range(16)]
        self.hooks = {}                 # address -> fn(cpu), run before the instruction there
        self.bank = 4

    def rd(self, a):
        a &= 0xffff
        if 0x8000 <= a < 0xc000:
            return self.banks[self.bank][a - 0x8000]
        return self.m[a]

    def wr(self, a, v):
        a &= 0xffff
        if 0x8000 <= a < 0xc000:
            self.banks[self.bank][a - 0x8000] = v & 0xff
            return
        if a == 0xfe30:
            self.bank = v & 15
        self.m[a] = v & 0xff

    def fetch(self):
        v = self.rd(self.pc)
        self.pc = (self.pc + 1) & 0xffff
        return v

    def fetch16(self):
        lo = self.fetch()
        return lo | self.fetch() << 8

    def zp16(self, z):
        return self.rd(z & 0xff) | self.rd((z + 1) & 0xff) << 8

    def step(self):
        if self.pc in self.hooks:
            self.hooks[self.pc](self)
        if self.pc in self.traps:
            return super().step()
        op = self.rd(self.pc)
        if op not in EXTRA:
            return super().step()
        self.pc += 1
        name, mode = EXTRA[op]
        a = None
        if mode == 'zp':
            a = self.fetch()
        elif mode == 'zpx':
            a = (self.fetch() + self.x) & 0xff
        elif mode == 'abs':
            a = self.fetch16()
        elif mode == 'abx':
            a = (self.fetch16() + self.x) & 0xffff
        elif mode == 'izp':
            a = self.zp16(self.fetch())
        self.cycles += 4
        if name == 'STZ':
            self.wr(a, 0)
        elif name == 'BRA':
            d = self.fetch()
            self.pc = (self.pc + d - (256 if d > 127 else 0)) & 0xffff
        elif name == 'PHX':
            self.push(self.x)
        elif name == 'PHY':
            self.push(self.y)
        elif name == 'PLX':
            self.x = self.nz(self.pull())
        elif name == 'PLY':
            self.y = self.nz(self.pull())
        elif name == 'INA':
            self.a = self.nz((self.a + 1) & 0xff)
        elif name == 'DEA':
            self.a = self.nz((self.a - 1) & 0xff)
        elif name in ('TSB', 'TRB'):
            v = self.rd(a)
            self.z = 0 if v & self.a else 1
            self.wr(a, v | self.a if name == 'TSB' else v & ~self.a)
        elif name == 'BITI':
            self.z = 0 if self.fetch() & self.a else 1
        elif name == 'BIT':
            v = self.rd(a)
            self.z, self.n, self.v = int(not v & self.a), v >> 7, v >> 6 & 1
        elif name == 'JMPX':
            p = (self.fetch16() + self.x) & 0xffff
            self.pc = self.rd(p) | self.rd(p + 1) << 8
        else:                           # the (zp) forms of the usual operations
            getattr(self, 'op_' + name)(a, 'izy')


EXTRA = {0x64: ('STZ', 'zp'), 0x74: ('STZ', 'zpx'), 0x9c: ('STZ', 'abs'), 0x9e: ('STZ', 'abx'),
         0x80: ('BRA', 'rel'), 0xda: ('PHX', 'imp'), 0x5a: ('PHY', 'imp'), 0xfa: ('PLX', 'imp'), 0x7a: ('PLY', 'imp'),
         0x1a: ('INA', 'imp'), 0x3a: ('DEA', 'imp'), 0x04: ('TSB', 'zp'), 0x0c: ('TSB', 'abs'),
         0x14: ('TRB', 'zp'), 0x1c: ('TRB', 'abs'), 0x89: ('BITI', 'imm'), 0x34: ('BIT', 'zpx'), 0x3c: ('BIT', 'abx'),
         0x7c: ('JMPX', 'absx'), 0x12: ('ORA', 'izp'), 0x32: ('AND', 'izp'), 0x52: ('EOR', 'izp'),
         0x72: ('ADC', 'izp'), 0x92: ('STA', 'izp'), 0xb2: ('LDA', 'izp'), 0xd2: ('CMP', 'izp'), 0xf2: ('SBC', 'izp')}


def disc_loads(path):
    """An Acorn DFS single sided disc: {name: load address}."""
    d = Path(path).read_bytes()
    out = {}
    for i in range(d[0x105] // 8):
        e = 8 + i * 8
        info = d[0x100 + e:0x100 + e + 8]
        out[d[e:e + 7].decode('latin1').rstrip()] = (info[0] | info[1] << 8 | (info[6] >> 2 & 3) << 16) & 0xffff
    return out


def disc_files(path):
    """An Acorn DFS single sided disc: {name: bytes}."""
    d = Path(path).read_bytes()
    out = {}
    for i in range(d[0x105] // 8):
        e = 8 + i * 8
        name = d[e:e + 7].decode('latin1').rstrip()
        info = d[0x100 + e:0x100 + e + 8]
        length = info[4] | info[5] << 8 | (info[6] >> 4 & 3) << 16
        start = info[7] | (info[6] & 3) << 8
        out[name] = d[start * 256:start * 256 + length]
    return out


class Game:
    def __init__(self):
        symbols = json.loads((BUILD / (STEM + '.symbols.json')).read_text())
        self.sym = {}
        for section in symbols['assemblies'][0]['sections']:
            for name, v in list((section.get('labels') or {}).items()) + list((section.get('assignments') or {}).items()):
                if isinstance(v.get('value'), int):
                    self.sym.setdefault(name, v['value'])
        files = disc_files(BUILD / (STEM + '.ssd'))
        c = self.cpu = CMOS()
        c.m[0x0e00:0x0e00 + len(files['MGAME'])] = files['MGAME']
        loads = disc_loads(BUILD / (STEM + '.ssd'))
        for bank, name in ((4, 'DATA1'), (5, 'DATA2'), (6, 'DATA3'), (7, 'DATA4')):
            org = loads[name] - 0x1900          # the loader copies each to its bank from &8000 + this
            c.banks[bank][org:org + len(files[name])] = files[name]
        # no operating system: calls return with X = 0 (no key down)
        for a in (0xffee, 0xffe3, 0xfff1, 0xfff4, 0xfff7, 0xffce, 0xffd4):
            c.traps[a] = lambda cpu: setattr(cpu, 'x', 0)
        for name, a in self.sym.items():
            if name.startswith(('wait_for_vsync', 'wait_for_timer', 'check_if_raster')):
                c.traps[a] = lambda cpu: setattr(cpu, 'c', 0)        # (the raster is never in the way)
        c.sp = 0xff
        self.run_from('entry_point', stop='initialisation')       # the blocks it copies down
        self.replace_random()
        c.bank = 5                      # (start_game runs with bank 5 paged; the Redux front end's code is there)
        self.call('start_game', stop='main_game_loop')

    def replace_random(self):
        """Later builds of the BBC game (step 2, decision 17) have their own random generator where the original read
        User VIA timer 2: each call site takes the byte the original's would have read, from &FE68 (its low byte) or
        &FE69 (its high), which the caller of this class sets."""
        if 'random' not in self.sym:
            return
        lst = (BUILD / (STEM + '.lst')).read_text().splitlines()
        sites = []
        for l in lst:
            if l.rstrip().endswith('JSR random'):
                sites.append(int(l.split()[0], 16))
        src = (BUILD.parent / 'src' / 'game.6502').read_text().splitlines()
        kinds = ['H' if 'MSB' in l else 'L' for l in src if 'JSR random' in l and 'was User VIA' in l]
        assert len(kinds) == len(sites), (kinds, sites)
        which = {site + 2: kind for site, kind in zip(sites, kinds)}      # what JSR pushes: its last byte
        c = self.cpu

        def hook(cpu):
            lo, hi = cpu.m[0x100 + ((cpu.sp + 1) & 255)], cpu.m[0x100 + ((cpu.sp + 2) & 255)]
            pushed = lo | hi << 8
            cpu.a = cpu.m[0xfe69 if which[pushed] == 'H' else 0xfe68]
            cpu.sp = (cpu.sp + 2) & 255
            cpu.pc = (pushed + 1) & 0xffff
        c.hooks[self.sym['random']] = hook

    def run_from(self, name, stop):
        c = self.cpu
        c.pc = self.sym[name]
        target = self.sym[stop]
        for _ in range(50_000_000):
            if c.pc == target:
                return
            c.step()
        raise RuntimeError('%s never reached %s (at &%04X)' % (name, stop, c.pc))

    def call(self, name, stop=None):
        c = self.cpu
        c.sp = 0xff
        c.push(0xff)
        c.push(0xfe)
        c.pc = self.sym[name]
        target = self.sym[stop] if stop else None
        for _ in range(50_000_000):
            if c.pc == 0xffff or c.pc == target:
                return c.pc == target
            c.step()
        raise RuntimeError('runaway in %s (at &%04X)' % (name, c.pc))

    def get(self, name, off=0):
        return self.cpu.m[self.sym[name] + off]

    def set(self, name, value, off=0):
        self.cpu.m[self.sym[name] + off] = value & 0xff
