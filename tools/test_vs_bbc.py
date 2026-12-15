#!/usr/bin/env python3
"""The C64 port against the original BBC game, pass by pass, on the same keys: the player on foot or in a craft (and the
fuel, wreck and boarding state), the lives, all the ground movers, enemy helicopters, projectiles and craft. Nothing
in the original is switched off. The two random bytes are the same on both sides.

  test_vs_bbc.py BUILD [passes] [seed] [die]

The score is compared too. Lives are topped up, unless `die` is given: then after that many passes the next death is the
last, and the run goes on through the skeleton's fall to the end of the game.

Needs strykers-run's original build: `make original` there (it needs Baron; see that repository's README)."""
import os
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bbcref  # noqa: E402
from c64test import Game  # noqa: E402

UP, DOWN, RIGHT, LEFT, FIRE, GRENADE, ENTER = 1, 2, 4, 8, 16, 32, 64
SLOTS = range(1, 10)
HELICOPTERS = range(10, 12)
PROJECTILES = range(12, 24)
CRAFT = range(24, 34)

if not (bbcref.BUILD / (bbcref.STEM + '.ssd')).exists():
    print('skipped: no original BBC build at %s' % bbcref.BUILD)
    sys.exit(0)

passes = int(sys.argv[2]) if len(sys.argv) > 2 else 3000
rng = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)
GP = set(f for f in os.environ.get('BBC_GP', '').upper().split(',') if f)       # Redux features both sides have
bbc = bbcref.Game()
c64 = Game(sys.argv[1])
mem, sym = c64.cpu.m, c64.sym
if os.environ.get('BBC_ZERO'):        # (what the game leaves to chance: the variables' start values)
    mem[sym['__BSS_RUN__']:0x7e00] = bytes(0x7e00 - sym['__BSS_RUN__'])
c64.call('column_init')
if 'rules_defaults' in sym:        # (the game rules' defaults, which the game sets at its start)
    c64.call('rules_defaults')
mem[sym['rnd_lo']] = 0           # (a variable the game leaves to chance: here, where the one-time data was)
c64.call('game_init')
mem[sym['show_colour']] = 1
c64.call('ask_show')
c64.call('show')


if 'LIVES' in GP:
    def rewind_column(cpu):
        # the scroll and the redraw of a rewound column: only what the logic can see, the view a column back
        for edge in ('left', 'right'):
            low = bbc.get('viewport_%s_low' % edge) - 1
            bbc.set('viewport_%s_low' % edge, low)
            if low < 0:
                bbc.set('viewport_%s_high' % edge, bbc.get('viewport_%s_high' % edge) - 1)
        lo, hi = cpu.m[0x100 + ((cpu.sp + 1) & 255)], cpu.m[0x100 + ((cpu.sp + 2) & 255)]
        cpu.sp = (cpu.sp + 2) & 255
        cpu.pc = ((lo | hi << 8) + 1) & 0xffff
    bbc.cpu.hooks[bbc.sym['rewind_column']] = rewind_column


def returns(carry):
    return lambda cpu: setattr(cpu, 'c', carry)


def own_picture(cpu):
    # one rare path of the original reads a byte its drawing last used where it means the mover's own facing; the port
    # uses the facing (an off-screen mover in the pass after it fired)
    bbc.set('frame_and_flip', bbc.get('movers_frame_and_flip', bbc.get('mover_to_update')))


bbc.cpu.hooks[bbc.sym['consider_mover_firing_grenade']] = own_picture
bbc.set('firing_frame', 0)
for digit in range(6):
    bbc.set('game_over_text', 0x6c, 20 + digit)
die = int(sys.argv[4]) if len(sys.argv) > 4 else None
# every sound each side asks for, in order (the original's: calls of play_sound)
sounds_bbc, sounds_c64, heard = [], [], [0] * 8
redux_heard = {}
bbc.cpu.hooks[bbc.sym['play_sound']] = lambda cpu: sounds_bbc.append(cpu.a)
def heard_c64(base):
    # (the sound, the slot in X and the caller: a retried pass repeats a sound with all three the same, while two
    # different sources of the same sound differ in the slot)
    def trap(cpu):
        ret = cpu.m[0x100 + ((cpu.sp + 1) & 255)] | cpu.m[0x100 + ((cpu.sp + 2) & 255)] << 8
        sounds_c64.append((base + cpu.a, cpu.x, ret))
    return trap
c64.cpu.traps[sym['sound']] = heard_c64(0)
if 'SHIELD' in GP:      # Redux's own sound requests: told apart from the original's by being 100 + the effect
    bbc.cpu.hooks[bbc.sym['shield_sound']] = lambda cpu: sounds_bbc.append(100 + cpu.a)
    c64.cpu.traps[sym['sound_redux']] = heard_c64(100)
    if 'RUN' in GP:
        bbc.cpu.hooks[bbc.sym['run_sound']] = lambda cpu: sounds_bbc.append(100 + cpu.a)
def c64_pass(keys):
    """One pass; a pass the port holds back for its next screen is tried again, as the main loop would catch up. What a
    held try did before it was taken back (a bullet fired and its sound) stays done; the sounds of the tries are kept,
    but a sound a retry only repeats from the player's rolled-back state is not counted twice."""
    first = None
    for attempt in range(3):
        del sounds_c64[:]
        mem[sym['keys']] = keys
        mem[sym['stalls']] = 0
        mem[0xd012], mem[0xdc04] = timer, timer * 37 & 255
        c64.call('update')
        if mem[sym['want']]:
            c64.call('show')
        c64.call('get_ready')
        if first is None:
            first = list(sounds_c64)
        else:
            left = list(first)
            for s in sounds_c64:
                if s in left:
                    left.remove(s)              # a replay
                else:
                    first.append(s)
        if not mem[sym['stalls']]:
            sounds_c64[:] = [t[0] for t in first]
            return attempt
    raise AssertionError('the port stayed stuck')


def bbc_pass(keys, low, high, previous_low):
    if 'RUN' in GP:
        bbc.set('run_held', run_held)
    bbc.set('keys_pressed_bitmap', keys)
    bbc.cpu.m[0xfe68] = previous_low        # what the port had when a scroll brought new helicopters
    if bbc.get('lives') < 128:              # as main_game_loop: after the last life the world goes on without the player
        if 'SHIELD' in GP:
            bbc.call('shield_tick')
        if 'RUN' in GP:
            bbc.cpu.bank = 7                # (run_tick is in bank 7; the game pages it for the call)
            bbc.call('run_tick')
            bbc.cpu.bank = 4
        if 'TIMER' in GP:
            bbc.cpu.bank = 6
            bbc.call('timer_tick')
            bbc.cpu.bank = 4
        if 'LIVES' in GP:
            # the player's turn, or a column of the respawn's rewind, after which the pass is over
            if bbc.call('player_or_rewind', stop='main_game_loop'):
                return
        else:
            bbc.call('update_player')
    if bbc.get('lives') < 128 and bbc.get('movers_x_low') == 0xed and bbc.get('movers_x_high') == 0x1c:
        return                              # the headquarters: main_game_loop goes to the completion screen here
    bbc.call('update_projectiles')
    bbc.cpu.m[0xfe68], bbc.cpu.m[0xfe69] = low, high        # the User VIA timer the original takes for chance
    bbc.call('update_movers')


def thing(kind, x, y, frame):
    return None if x >> 8 == 0xff else (kind, x, y, frame)


def state_bbc():
    def at(s):
        return thing(bbc.get('movers_type_and_colour', s),
                     bbc.get('movers_x_low', s) | bbc.get('movers_x_high', s) << 8,
                     bbc.get('movers_y', s), bbc.get('movers_frame_and_flip', s))
    return {'y': bbc.get('movers_y'), 'frame': bbc.get('movers_frame_and_flip'),
            'velocity': bbc.get('player_y_velocity'), 'lives': bbc.get('lives'),
            'x': bbc.get('movers_x_low') | (bbc.get('respawn_x_hi') if 'LIVES' in GP and bbc.get('respawn_left')
                                            else bbc.get('movers_x_high')) << 8,
            'movers': [at(s) for s in SLOTS], 'helicopters': [at(s) for s in HELICOPTERS],
            'projectiles': [at(s) for s in PROJECTILES], 'craft': [at(s) for s in CRAFT],
            'reload': [bbc.get('movers_firing_cooldown', s - 1) for s in range(1, 12)],
            'type': bbc.get('movers_type_and_colour'), 'aboard': bbc.get('player_helicopter'),
            'fuel': (bbc.get('helicopter_fuel_high'), bbc.get('helicopter_fuel_low')),
            'blast': bbc.get('player_helicopter_explosion') != 0,
            'score': [(bbc.get('game_over_text', 20 + i) - 0x6c) // 6 for i in range(6)],
            **({'shield': (bbc.get('shield'), bbc.get('shield_wait'), bbc.get('shield_flash'))} if 'SHIELD' in GP else {}),
            **({'respawn': (bbc.get('respawn_left'), bbc.get('invulnerable'))} if 'LIVES' in GP else {}),
            **({'timer': (bbc.get('timer_hi'), bbc.get('timer_lo'), bbc.get('timer_frac'), bbc.get('time_up'))} if 'TIMER' in GP else {}),
            **({'run': (bbc.get('run_meter') | bbc.get('run_meter', 1) << 8, bbc.get('run_state'))} if 'RUN' in GP else {})}


def state_c64():
    def at(s):
        return thing(mem[sym['movers_type'] + s], mem[sym['movers_x_lo'] + s] | mem[sym['movers_x_hi'] + s] << 8,
                     mem[sym['movers_y'] + s], mem[sym['movers_frame'] + s])
    return {'y': mem[sym['player_y']], 'frame': mem[sym['frame_flip']], 'velocity': mem[sym['y_velocity']],
            'lives': mem[sym['lives']], 'x': (mem[sym['view']] | mem[sym['view'] + 1] << 8) + 38,
            'movers': [at(s) for s in SLOTS], 'helicopters': [at(s) for s in HELICOPTERS],
            'projectiles': [at(s) for s in PROJECTILES], 'craft': [at(s) for s in CRAFT],
            'reload': [mem[sym['movers_cool'] + s] for s in range(1, 12)],
            'type': mem[sym['player_type']], 'aboard': mem[sym['craft']],
            'fuel': (mem[sym['fuel_hi']], mem[sym['fuel_lo']]), 'blast': mem[sym['exploding']] != 0,
            'score': [mem[sym['score'] + i] for i in range(6)],
            **({'shield': (mem[sym['shield']], mem[sym['shield_wait']], mem[sym['shield_flash']])} if 'SHIELD' in GP else {}),
            **({'respawn': (mem[sym['respawn_left']], mem[sym['invulnerable']])} if 'LIVES' in GP else {}),
            **({'timer': (mem[sym['timer_hi']], mem[sym['timer_lo']], mem[sym['timer_frac']], mem[sym['time_up']])} if 'TIMER' in GP else {}),
            **({'run': (mem[sym['run_meter']] | mem[sym['run_meter'] + 1] << 8, mem[sym['run_state']])} if 'RUN' in GP else {})}


def zero(*names):
    for name in names:
        bbc.set(name, 0)
        mem[sym[name]] = 0


# (set up by each one's first pass: what they hold before is leftover)
if 'SHIELD' in GP:
    zero('shield', 'shield_wait', 'shield_flash', 'shield_ready')
    if 'LIVES' in GP:
        zero('respawn_left', 'invulnerable')
if 'TIMER' in GP:
    zero('timer_ready', 'timer_hi', 'timer_lo', 'timer_frac', 'time_up')
if 'RUN' in GP:        # (the BBC's start_game sets these up through the front end, which is not run here)
    bbc.set('run_meter', 0)
    bbc.set('run_meter', 250, 1)
    bbc.set('run_state', 0x80)
    bbc.set('run_drain', 512 & 255)
    bbc.set('run_drain', 512 >> 8, 1)
    bbc.set('run_charge', 256 & 255)
    bbc.set('run_charge', 256 >> 8, 1)
assert state_bbc() == state_c64(), ('start', state_bbc(), state_c64())
keys, held, jumps, far, airborne = RIGHT, 0, 0, 0, False
count = dict.fromkeys(('shots', 'grenades thrown', 'enemy bullets', 'ally bullets', 'enemy grenades', 'movers killed',
                       'helicopters downed', 'boardings', 'passes aboard', 'craft blown up', 'lives lost'), 0)
bbc.set('helicopter_fuel_low', 0)
bbc.set('helicopter_fuel_high', 0)
before = state_c64()
ended = None
run_key_down = False
for n in range(passes):
    if held == 0:
        if before['aboard']:                    # flying (or driving): up and about, sometimes down and out
            keys = rng.choice([UP | RIGHT] * 6 + [RIGHT] * 4 + [UP] * 3 + [0, DOWN, LEFT, UP | LEFT, FIRE, FIRE | RIGHT,
                              FIRE | UP, GRENADE, GRENADE | RIGHT, GRENADE | UP, ENTER, FIRE | UP | RIGHT])
        else:
            keys = rng.choice([RIGHT] * int(os.environ.get("RIGHTNESS", "10")) + [LEFT] * 3 + [0, UP, UP | RIGHT,
                              UP | RIGHT, UP | LEFT, DOWN, DOWN | RIGHT, LEFT | RIGHT, UP | DOWN] + [FIRE] * 4
                              + [FIRE | RIGHT] * 4 + [FIRE | LEFT, FIRE | DOWN, GRENADE, GRENADE | RIGHT,
                                                      GRENADE | RIGHT, GRENADE | FIRE, ENTER])
        held = rng.randrange(1, 4) if keys & (UP | DOWN | ENTER) and not before['aboard'] else rng.randrange(2, 60)
    held -= 1
    # alongside a craft: try to board it
    if not before['aboard'] and before['y'] == 24 and rng.random() < 0.3:
        if any(c and abs(c[1] - before['x']) < 6 for c in before['craft']):
            keys, held = ENTER, 0
    timer = rng.randrange(256)
    if die is not None and n == die and not before['aboard']:
        bbc.set('lives', 1)
        mem[sym['lives']] = 1
    elif (die is None or n < die) and before['lives'] < (2 if 'LIVES' in GP else 4):      # keep both games going
        top = 3 if 'LIVES' in GP else 9
        bbc.set('lives', top)
        mem[sym['lives']] = top
    if 'RUN' in GP and rng.random() < 0.02:      # (the key held for a good while, so that the meter runs dry)
        run_key_down = not run_key_down
    run_held = 0x80 if run_key_down else 0
    if 'RUN' in GP:
        mem[sym['run_held']] = run_held
    previous = mem[sym['rnd_lo']]
    del sounds_bbc[:]
    if os.environ.get('BBC_TRACE') == str(n):       # a trace of the port's pass: the routines it enters, and the carry
        watch = {sym[x]: x for x in ('add_player_bullet', 'sound', 'kill_mover_y', 'kill_mover', 'kill_run_into', 'act', 'shield_hit', 'respawn', 'kill_craft', 'player_dead', 'collide', 'update_projectile', 'update_helicopter', 'update_mover', 'may_act', 'fire_bullet', 'player_collides') if x in sym}
        original = c64.cpu.step

        def traced():
            pc = c64.cpu.pc
            if pc == sym.get('player_collides') and os.environ.get('BBC_TRACE'):
                y = c64.cpu.y
                print('  C64 player_collides: player x %d y %d type %d frame %d | mover %d x %d y %d type %d frame %d' % (
                    mem[sym['movers_x_lo']] | mem[sym['movers_x_hi']] << 8, mem[sym['movers_y']], mem[sym['movers_type']],
                    mem[sym['movers_frame']], y, mem[sym['movers_x_lo'] + y] | mem[sym['movers_x_hi'] + y] << 8,
                    mem[sym['movers_y'] + y], mem[sym['movers_type'] + y], mem[sym['movers_frame'] + y]))
            if pc in watch:
                print('  C64 %-18s A=%02x X=%02x Y=%02x keys=%d craft=%d' % (watch[pc], c64.cpu.a, c64.cpu.x, c64.cpu.y, keys,
                                                                            mem[sym['craft']]))
            return original()
        c64.cpu.step = traced
    c64_pass(keys)
    if os.environ.get('BBC_TRACE') == str(n):
        c64.cpu.step = original
    if os.environ.get('BBC_TRACE') == str(n):
        bbc_watch = ('update_mover', 'check_for_player_collision_with_mover_Y', 'consider_mover_firing_bullet', 'update_enemy_helicopter',
                     'kill_mover_Y', 'check_for_hostile_collision', 'animate_explosion_or_skeleton')
        for name in bbc_watch:
            if name in bbc.sym:
                bbc.cpu.hooks[bbc.sym[name]] = (lambda nm: lambda cpu: print('  BBC %-42s A=%02x X=%02x Y=%02x updating=%d' % (
                    nm, cpu.a, cpu.x, cpu.y, bbc.get('mover_to_update'))))(name)
        def bbc_boxes(cpu):
            y = cpu.y
            print('  BBC check_for_player_collision: player x %d y %d type %d frame %d | mover %d x %d y %d type %d frame %d' % (
                bbc.get('movers_x_low') | bbc.get('movers_x_high') << 8, bbc.get('movers_y'), bbc.get('movers_type_and_colour'),
                bbc.get('movers_frame_and_flip'), y, bbc.get('movers_x_low', y) | bbc.get('movers_x_high', y) << 8,
                bbc.get('movers_y', y), bbc.get('movers_type_and_colour', y), bbc.get('movers_frame_and_flip', y)))
        prior = bbc.cpu.hooks[bbc.sym['check_for_player_collision_with_mover_Y']]
        bbc.cpu.hooks[bbc.sym['check_for_player_collision_with_mover_Y']] = lambda cpu: (prior(cpu), bbc_boxes(cpu))
    # give the BBC the bytes the port took
    bbc_pass(keys, mem[sym['rnd_lo']], mem[sym['rnd_hi']], previous)
    a, b = state_bbc(), state_c64()
    if a != b:
        differ = {k: (a[k], b[k]) for k in a if a[k] != b[k]}
        extra = ''
        if 'SHIELD' in GP:
            extra = '\n what hit (BBC: hit_type %s hostile %s updating %s; C64: hit_type %s hostile %s)' % (
                bbc.get('hit_type'), bbc.get('hostile_mover'), bbc.get('mover_to_update'), mem[sym['hit_type']],
                mem[sym['hostile_mover']])
        extra += '\n now (BBC) %s\n now (C64) %s' % ({k: a[k] for k in ('y', 'frame', 'lives', 'type', 'x', 'aboard') + tuple(k for k in ('shield', 'respawn', 'timer') if k in a)}, {k: b[k] for k in ('y', 'frame', 'lives', 'type', 'x', 'aboard') + tuple(k for k in ('shield', 'respawn', 'timer') if k in b)})
        raise AssertionError('pass %d, keys %d\n was %s\n (BBC, C64) %s%s' % (n, keys, before, differ, extra))
    if sounds_bbc != sounds_c64:
        raise AssertionError('pass %d, keys %d, sounds (BBC, C64): %s %s; fire wait (BBC, C64) %s %s, bullet slot x_hi %s %s; was %s'
                             % (n, keys, sounds_bbc, sounds_c64, bbc.get('player_firing_cooldown'), mem[sym['fire_wait']],
                                bbc.get('movers_x_high', 17), mem[sym['movers_x_hi'] + 17], before))
    for s in sounds_c64:
        if s < 100:
            heard[s >> 3] += 1
        else:
            redux_heard[s] = redux_heard.get(s, 0) + 1
    jumps += b['y'] > 24 and not airborne and not b['aboard']
    airborne = b['y'] > 24
    far = max(far, b['x'])
    new = [i + 12 for i, (o, p) in enumerate(zip(before['projectiles'], b['projectiles'])) if p and not o]
    count['shots'] += 17 in new
    count['grenades thrown'] += 12 in new
    count['enemy grenades'] += sum(13 <= s <= 16 for s in new)
    count['enemy bullets'] += sum(18 <= s <= 20 for s in new)
    count['ally bullets'] += sum(21 <= s <= 23 for s in new)
    count['lives lost'] += max(before['lives'] - b['lives'], 0)
    for old, now in zip(before['movers'], b['movers']):
        count['movers killed'] += bool(old and now and old[0] & 127 < 0x0d and now[0] in (0x0d, 0x0e))
    for old, now in zip(before['helicopters'], b['helicopters']):
        count['helicopters downed'] += bool(old and now and old[0] != 0x0e and now[0] == 0x0e)
    count['boardings'] += bool(b['aboard'] and not before['aboard'])
    count['passes aboard'] += bool(b['aboard'])
    count['craft blown up'] += b['blast'] and not before['blast']
    if b['lives'] == 0xff and before['lives'] != 0xff:
        assert mem[sym['over_timer']] == bbc.get('game_over_cooldown') == 0x50, 'the wait at the end'
        ended = n
    if ended is not None and n >= ended + 40:
        passes = n + 1
        break
    before = b
    if b['x'] >= 7405:                          # headquarters: the original's game ends here
        if 'TIMER' in GP:                       # and its time bonus: the same points
            bbc.cpu.bank = 7
            bbc.call('timer_bonus')
            bbc.cpu.bank = 4
            c64.call('timer_bonus')
            assert state_bbc()['score'] == state_c64()['score'], ('the time bonus', state_bbc()['score'], state_c64()['score'])
        passes = n + 1
        break
print('%d passes the same as the original, as far as column %d, %d jumps; %s'
      % (passes, far, jumps, ', '.join('%d %s' % (v, k) for k, v in count.items())))
print('  score %s' % ''.join(map(str, before['score'])))
print('  sounds the same, in order: %s' % ', '.join('$%02x x %d' % (i * 8, n) for i, n in enumerate(heard)))
if redux_heard:
    print('  Redux sound requests the same: %s' % ', '.join('effect %d x %d' % (k - 100, n) for k, n in sorted(redux_heard.items())))
if die is not None:
    assert ended is not None, 'the game did not end'
    print('  the last life lost, the game over at pass %d' % ended)
