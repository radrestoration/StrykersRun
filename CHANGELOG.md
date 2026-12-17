# Changelog

## Unreleased

- Craft at their full BBC height (28 rows, not squashed to a sprite's 21): parked, they use the soldiers' two-sprite
  stacking; in the air, a second sprite is handed over by a raster interrupt at a line of the craft's own (sprites.s,
  made each frame and avoiding the character-set splits). A rotor's two pictures share one stored body; some
  pictures live in free RAM beside the sprite blocks (copied there at the start).
- A column keeps the picture it had two passes ago in its other pair of blocks, so a rotor turning back and forth costs a
  change-over, not a redraw: two helicopters in view took 18,000 cycles a pass, now 5,500 (the judder and the bombs not
  drawn when helicopters flew with you came from the main loop running out of time).
- Fixed: helicopters and the air bike vanishing for a frame each time the view moved on (their sprites were set up
  after the colour copy, too late), and whole frames with the sky in the hills' colour while a craft flew low (a lost
  raster interrupt, and a game pass holding up a colour copy past the next picture's set-up).
- One build: `make` gives build/strykers.d64 (Redux), `make zip` the zip, `./run.sh` runs it. The `redux`, `disk` and `sizes`
  targets and the `./run.sh original` and `profile` options are gone; the original's rules are built only by `make test`,
  under build/test, for the comparison with the 1986 game.
- Loading: a cartridge's disk routines (the Kung Fu Flash's) are kept, not replaced by the standard ones; a failed load
  flashes the border (red: the picture's file, yellow: the other) and then the KERNAL's error number in white; the
  loading picture stays up for at least three seconds.
- Project set up: build, disk image, headless tests, zip and release targets.
- Scenery and mover pictures converted and packed for the C64.
- Column builder for the whole world, and a viewer of it.
- Smooth scrolling through the whole world with the player running; replaces the viewer.
- Jumping and crouching, by the BBC's rules.
- The ground movers' triggers, patrols and gun lifting (not yet drawn).
- Comparison with the original BBC game, pass by pass.
- Ground troops and guns drawn. About 7.5 KB of memory recovered first.
- Runs at 16.7 passes a second, as the original did; 25 on a key.
- Ground movers redrawn as sprites (in place of characters): 25 passes a second again. The player is now two sprites.
- VICE tools: screenshots and a speed measurement, with no window.
- Fixed: a row of pixels flickering under figures' feet; on NTSC, frames losing the screen splits.
- Shooting, collisions, deaths and lives, checked against the original game.
- Work tables moved into spare video memory: about 2.5 KB more room.
- Fixed the original's getting stuck inside an enemy.
- The scenery loads from disk in four parts, freeing about 9 KB.
- Enemy and allied fire, grenades, bombs, rockets, and your grenade; matches complete play-throughs of the original.
- Mines, the tank and heavy guns now act as the original has them.
- ./run.sh loads instantly by default; ./run.sh true for real drive timing.
- Enemy flyers, and the helicopters, aircraft and tank to ride (RETURN), by the original's rules and drawn.
- Fixed: a blast where a grenade landed just below ground level was not drawn.
- Lives shown on screen, score, the last life, game over and the headquarters ending, as in the original.
- Sound effects, asked for at the same moments as the original.
- Title screen with Martin Galway's two tunes, scrolling credits, instructions, music and sound switches, high score
  table and name entry.
- Pause (P).
- Slightly faster: sprite pictures are only reworked after the game has moved, and off-screen movers are passed over
  sooner.
- Speed: collision and target searches skip far-off slots with one test; the sprite pictures are built by patched,
  unrolled loops (heavy passes about half the cycles); the next column is built and interned while the main loop would
  wait. Held passes (PAL): walking 1.7% to 0.2%, jumping 17% to 14%, jumping speed all the way 30% to 28%
  (NTSC 13% to 10%, 26% to 23%). Smaller than the first measurements said: see the notes there.
- Loading picture: the original's title picture (the BBC disc's SCREEN: the soldier, STRYKERS RUN, Superior Software)
  is shown while a file loads, in place of the blank screen. File P0 (3 KB) loads first, so on a real drive each load
  takes about 7 seconds longer.
- Loading picture: the original's title picture (the BBC disc's SCREEN: the soldier, STRYKERS RUN, Superior Software)
  is shown while a file loads, in place of the blank screen. File P0 (3 KB) loads first, so on a real drive each load
  takes about 7 seconds longer. (Resident code and data gave up 420 bytes for the room: the block clearing is one
  loop, the picture drawing table driven.)
- The rules now match the BBC build's current game (its layer 5 fixes of the original's faults: explosions and
  skeletons walked through and animated while the player is on them, a projectile run into is spent), checked over
  three 30,000-pass runs; LAYER5=0 keeps the 1986 game's rules for the comparison with its disc. A dead soldier in
  mid-air keeps its frame (as the BBC's animation skips skeletons).
- Redux, the BBC game's gameplay variations (strykers-run decisions 43 to 69), as the released disk (the original stays a
  local build): shield, respawning lives, timer, run key and meter, jump on press, firing on the move, vehicle
  armour, the projectile fix, the game rules screen, the HUD row, the shield and run sounds, any key leaving the score
  table and the cycling credit line. Each rule is checked pass by pass against a BBC build with only it switched on
  (`tools/redux_oracle.py`, `BBC_GP=... tools/test_vs_bbc.py`).
- The BBC game's own build is fixed for GCC 15 (its zx02 compressor needed `-D_POSIX_C_SOURCE=200809L`; one line in
  its Makefile).


- Redux's credit line wipes between its two lines as the BBC's does (a letter's columns peeled off to the left, six steps
  out and six in, five seconds between); tools/test_credit.py.
- Memory: the ground's type table packed four to a byte, the joystick table computed, an unused table removed: the Redux
  program has 360 bytes free (was about 150).
\n
- Redux's dithered hills, in the C64's colours (far cyan 5/16, mid red 4/16, fore black 3/16 of an ordered 4 x 4 pattern;
  the ranges are the BBC's), made when the mountain picture is converted (`tools/pack.py --hills`); 24 bytes more of
  fixed characters. mockups/hills.py has the mock-ups.
- Fixed: Redux's HUD row shifted by a couple of pixels on frames that put up no new picture (its fixed scroll value was
  only written with a new picture); it is written every frame now. The shield bar's flash is the BBC's: the whole bar
  white, two passes on and two off, the bar keeping its length (it had blinked empty every pass).
- The credit line has a third string, "C64 PORT BY RAD RESTORATION" (its words set closer: 27 characters would not fit).
  tools/test_hud.py, tools/vice_hud.py (frames from VICE: the HUD holds still).
- Define controls (the title's `2`, as the BBC game's): each of the keys the game uses can be chosen from the keyboard
  (jump, duck, right, left, fire, grenade, enter or leave, pause, and in Redux run), with the key's name shown after
  its label, RUN/STOP to leave. The game reads its keys from a table; the joystick is unchanged. tools/test_keys.py.

