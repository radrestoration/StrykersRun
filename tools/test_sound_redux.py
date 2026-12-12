#!/usr/bin/env python3
"""Redux's sound effects on the SID: where each starts, how it moves and how long it lasts.   test_sound_redux.py BUILD
(a build with GP=SHIELD)"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

game = Game(sys.argv[1])
mem, sym = game.cpu.m, game.sym
mem[sym['sound_off']] = 0          # (the game clears it at start)
game.call('sound_reset')


def freq(voice):
    return mem[0xd400 + 7 * voice] | mem[0xd401 + 7 * voice] << 8


def hz(reg):
    return reg * 985248 / 16777216


# (the simulator calls routines with A as it left it: set A through a tiny trampoline)
def request(effect, shield=0):
    mem[sym['shield']] = shield
    game.cpu.a = effect
    c = game.cpu
    c.sp = 0xff
    c.push(0xff)
    c.push(0xfe)
    c.pc = sym['sound_redux']
    while c.pc != 0xffff:
        c.step()


def frames(voice, n):
    out = []
    for _ in range(n):
        game.call('sound_frame')
        out.append(freq(voice))
    return out


request(9)
f = [freq(1)] + frames(1, 8)
print('shield hit: %.0f Hz falling to %.0f Hz in 8 frames' % (hz(f[0]), hz(f[-1])))
assert 3100 < hz(f[0]) < 3150 and hz(f[-1]) < hz(f[0]) / 2
assert mem[sym['voice_left'] + 1] == 0 and not mem[0xd404 + 7] & 1, 'ends after 8 frames'

for shield in (0, 20, 49):
    game.call('sound_reset')
    request(10, shield)
    n = mem[sym['voice_left'] + 1]
    assert n == 2 * (50 - shield), (shield, n)
    f = [freq(1)] + frames(1, n)
    print('refill from shield %2d: %.0f Hz up to %.0f Hz over %d frames' % (shield, hz(f[0]), hz(f[-2]), n))
    assert abs(hz(f[0]) - (208.0 + 417.0 * shield / 50)) < 8
    assert abs(hz(f[-2]) - 625) < 10
    assert mem[sym['voice_left'] + 1] == 0

game.call('sound_reset')
request(11)
f = [freq(2)] + frames(2, 8)
print('run spent: %.0f Hz falling to %.0f Hz' % (hz(f[0]), hz(f[-1])))
assert abs(hz(f[0]) - 347) < 5 and 190 < hz(f[-1]) < 240
game.call('sound_reset')
request(12)
f = [freq(2)] + frames(2, 9)
print('run ready: %.0f Hz rising to %.0f Hz' % (hz(f[0]), hz(f[-1])))
assert abs(hz(f[0]) - 391) < 6 and 900 < hz(f[-1]) < 1100
print('Redux sounds: tink, refill (three starting levels), run spent and ready as designed')
