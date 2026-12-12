#!/usr/bin/env python3
"""The sound driver, headless: each effect on its SID voice - gate on, which way the pitch goes, gate off after its
time - and what happens when they meet. (How they sound is for ears.)     test_sound.py BUILD"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64test import Game  # noqa: E402

game = Game(sys.argv[1])
mem, sym = game.cpu.m, game.sym
mem[sym['sound_off']] = 0
SID = 0xd400


def ask(*numbers):
    for n in numbers:
        game.cpu.a, game.cpu.x, game.cpu.y = n, 0x5a, 0xa5
        game.call('sound')
        assert (game.cpu.x, game.cpu.y) == (0x5a, 0xa5), 'sound must keep X and Y'


def play(voice, frames=120):
    """-> [(gate, frequency)] a frame, until the gate goes off."""
    out = []
    for _ in range(frames):
        game.call('sound_frame')
        at = SID + 7 * voice
        out.append((mem[at + 4] & 1, mem[at] | mem[at + 1] << 8))
        if not out[-1][0]:
            return out
    raise AssertionError('voice %d never stopped' % (voice + 1))


# name, the numbers the game gives together, voice, waveform, frames, pitch: -1 falls, 0 steady, 1 rises
EFFECTS = (('a thing blows up', (0x00, 0x08), 0, 0x80, 18, -1), ('a soldier dies', (0x00, 0x10), 0, 0x80, 18, 1),
           ('a bullet bursts', (0x38,), 0, 0x80, 8, 0), ('grenade thrown', (0x18,), 2, 0x40, 75, -1),
           ('shot', (0x20,), 1, 0x40, 25, -1), ('landing', (0x28,), 1, 0x40, 13, 1), ('jump', (0x30,), 2, 0x40, 13, -1))
for name, numbers, voice, wave, frames, way in EFFECTS:
    game.call('sound_reset')
    assert mem[SID + 24] == 15
    ask(*numbers)
    trace = play(voice)
    assert mem[SID + 7 * voice + 4] == wave, name
    assert len(trace) == frames, '%s: %d frames' % (name, len(trace))
    f = [x for _, x in trace[:-1]]
    steps = [b - a for a, b in zip(f, f[1:])]
    assert all((s > 0) - (s < 0) == way for s in steps), '%s: %s' % (name, steps[:5])
    others = [v for v in range(3) if v != voice]
    assert not any(mem[SID + 7 * v + 4] for v in others), name
    print('  %-18s voice %d, %2d frames, %4d -> %4d' % (name, voice + 1, len(trace) - 1, f[0], f[-1]))
# a bang and a little burst at once: the bang has the voice. A new sound takes its channel over
game.call('sound_reset')
ask(0x38, 0x00, 0x08)
assert len(play(0)) == 18
game.call('sound_reset')
ask(0x20)
for _ in range(10):
    game.call('sound_frame')
ask(0x28)
assert len(play(1)) == 13
mem[sym['sound_off']] = 1                           # turned off on the title screen
game.call('sound_reset')
ask(0x20)
game.call('sound_frame')
assert not any(mem[SID + 7 * v + 4] & 1 for v in range(3))
print('sound effects: each on its voice with its length and sweep; a later one takes the voice')
