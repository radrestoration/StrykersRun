"""Load a build into the 6502 interpreter and call its routines (no emulator)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sim6502  # noqa: E402


class Game:
    def __init__(self, build):
        build = Path(build)
        prg = (build / 'game.prg').read_bytes()
        self.cpu = sim6502.CPU()
        self.cpu.m[0x0801:0x0801 + len(prg) - 2] = prg[2:]
        self.cpu.m[1] = 0x35
        self.sym = {}
        for line in (build / 'game.lbl').read_text().splitlines():
            _, addr, name = line.split()
            self.sym[name[1:]] = int(addr, 16)
        # the disc: the section files, and a stand-in for the routine that loads them
        self.sections = [f.read_bytes() for f in sorted((build / 'gen').glob('s[0-9]'))]
        self.loads = 0
        self.load_section(0)
        if 'load_section' in self.sym:
            self.cpu.traps[self.sym['load_section']] = lambda cpu: self.load_section(cpu.a, count=True)
        if 'copy_sprites' in self.sym:      # (the player's sprites and the pictures kept in free RAM, as the start does)
            self.call('copy_sprites')

    def load_section(self, k, count=False):
        data = self.sections[k]
        at = data[0] | data[1] << 8
        self.cpu.m[at:at + len(data) - 2] = data[2:]
        if 'section' in self.sym:
            self.cpu.m[self.sym['section']] = k
        self.loads += count

    def section_for(self, column):
        """Load what the world character column needs (for tests that build single columns)."""
        k = min(column * 2 // 2048, len(self.sections) - 1)
        if getattr(self, 'loaded_for', None) != k:
            self.load_section(k)
            self.loaded_for = k

    def call(self, name):
        """JSR name; returns the cycles taken."""
        c = self.cpu
        c.sp = 0xff
        c.push(0xff)
        c.push(0xfe)                     # returns to $ffff
        c.pc = self.sym[name]
        before = c.cycles
        steps = 0
        while c.pc != 0xffff:
            c.step()
            steps += 1
            assert steps < 20_000_000, 'runaway in ' + name
        return c.cycles - before

    def poke16(self, name, value):
        self.cpu.m[self.sym[name]:self.sym[name] + 2] = value.to_bytes(2, 'little')

    def peek(self, name, n=1, off=0):
        a = self.sym[name] + off
        return bytes(self.cpu.m[a:a + n])
