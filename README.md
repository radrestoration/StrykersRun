# Stryker's Run Redux for the Commodore 64

A Commodore 64 port of **Stryker's Run** (Superior Software, 1986, by Chris Roberts and Philip Meller, graphics
Nick Elms, music Martin Galway) for the BBC Micro.

**The game is playable from title screen to either ending**, with Martin Galway's music and the sound effects: running,
jumping, crouching, your rifle and grenades, enemy and allied fire, enemy flyers, the helicopters, aircraft and tank
you can climb into, your lives and score, high scores, game over and the headquarters.

The data and the rules come from [kieranhj/strykers-run](https://github.com/kieranhj/strykers-run), Kieran
Connell's "Redux" enhanced BBC Master version, itself made from Level 7's annotated disassembly
([level7.org.uk](https://www.level7.org.uk)).

This is an AI port using Claude by Rad Restoration - contact@radrestoration.com.

The sequel [Codename Droid: Strkyer's Run](https://radrestoration.com/CodenameDroid/) is also ported to C64. 

<p align="center">
  <img src="screenshots/play1.png" alt="Game play: the Redux HUD, shield and soldiers" width="30%">
  <img src="screenshots/play2.png" alt="Game play: a helicopter to climb into" width="30%">
  <img src="screenshots/title.png" alt="The title screen" width="30%">
</p>

## Copyright and Ownership

Like many BBC Micro games, this software is considered abandonware, and the copyright status is unclear.

This work was based upon the BBC Master source here:

(https://github.com/kieranhj/strykers-run)

and Level 7's disassembly of the original:

(https://www.level7.org.uk)

## Download

`make zip` builds the release zip (see Building). Published releases are available on
[GitHub Releases](https://github.com/radrestoration/StrykersRun/releases).

## Running

`./run.sh` (PAL, instant loading), `./run.sh true` (a true 1541, real loading times), `./run.sh ntsc`, `./run.sh warp`. On a real
machine: `LOAD"STRYKERS",8,1` and `RUN`, with the disk left in the drive.

**The game is Redux**, strykers-run's gameplay variations (see *Redux* below), and `build/strykers.d64` is the only
disk image. (`make test` also builds the original game's rules, to compare them with the 1986 game; that build is for
the tests and is not a release.)

**If a load fails** the border flashes: red for the loading picture's file, yellow for the one after it, then white once for each
unit of the KERNAL's error number (4: file not found, 5: device not present), and it tries again.

**The game loads from disk as you go.** The title screen is one file and the level's scenery is in four parts. While one
loads, the screen shows the original's loading picture (the soldier, STRYKERS RUN, Superior Software), as the BBC disc
does; the loading uses the system's own disk routines: **about 25 seconds** for a part of the level on a 1541 in VICE,
and the picture itself (a 3 KB file, loaded first) adds about 7 more. A full run loads the title, each of the four parts,
and the title again at the end.

## The original, and Redux

**The original** (built only by `make test`, never released) is the 1986 game's rules, with two sets of changes to them: the BBC rebuild's own fixes of the original's
faults (explosions and skeletons are harmless to the player, a projectile you run into is spent; strykers-run's
BUGS.md #13), and one of mine (the stuck-inside-an-enemy bug). It runs at 25 passes a second, the speed the game was
designed for.

**Redux**, what the disk holds, is strykers-run's gameplay variations (its decisions 43 to 69), each checked against a build of the BBC game
with only that variation switched on, pass by pass over tens of thousands of passes (`tools/test_vs_bbc.py`, with
`tools/redux_oracle.py` making the BBC builds):

- a **shield** of two units in place of lives as hit points: a bullet or running into an enemy takes one, an explosive
  two; after five seconds without damage it refills; a hit at 0 takes a life
- **lives that respawn**: a death plays the skeleton, and with lives left the view goes back 40 columns, the player is
  back with a full shield and two seconds nothing hurts; three lives to start
- a **game timer**, counting up (a bonus of 10 points a second under the 15 minute par at the headquarters) or down
- a **run key** (SHIFT) with a meter: five seconds of running, ten to refill
- the jump on the press of UP, firing on the move, and a vehicle that takes three hits before it is wrecked
- a projectile hits the thing it hit, never the player through it
- a **game rules** screen, `6` on the title: lives (1 to 9 or infinite), how far a death rewinds, the timer, the shield's
  hits and recharge, the run meter, the time limit (keys 1 to 8; RUN/STOP or RETURN to leave)
- a **HUD row** at the top: the lives digit, the shield's bar (it flashes after a hit), the score, the time as
  MM:SS.t and the progress through the world as a percent
- their sounds for the shield's hit and refill and the run meter, on the SID
- any key leaves the high score table for the menu, and the credit line under the menu takes turns between
  the copyright, "REDUX BY BITSHIFTERS 2026" and "C64 PORT BY RAD RESTORATION": five seconds each, the old line wiped out
  to the left inside its letters and the new one wiped in

- the **dithered hills**: the hill regions between the ridges are shaded by range with an ordered dither, in the C64's
  colours (far cyan, mid red, fore black; the BBC's were blue and red); the shading is in the mountain pictures, so it
  costs nothing at run time (`mockups/hills.py` shows the choices)

Not in the C64's Redux: the BBC's CRTC trick that makes its HUD row and its sky-drawn helicopters (both BBC display
techniques: the HUD here has its own form and the helicopters are sprites). Redux has no test-aid keys (the `:` and `/` column
jumps and SPACE running), which the test-only original build keeps.

Each variation is its own flag, as in the BBC build; the tests build them one at a time (`make REDUX= GP=SHIELD,TIMER`
into their own directories) to compare each with the BBC build that has the same features on. `make` has them all on.

## The title screen

| key | |
|---|---|
| 1, RETURN or fire | start |
| 2 | define controls: a prompt for each key in turn (jump, duck, right, left, fire, grenade, enter or leave a craft, run in Redux, pause); RUN/STOP leaves |
| 3 | instructions (any key turns the page) |
| 4 | music off / on |
| 5 | sound effects off / on |
| 6 | game rules (Redux): keys 1 to 8 change a setting, RUN/STOP or RETURN to go back |

The menu and the high score table take turns. A score good enough for the table asks for your name (letters, figures,
DEL, then RETURN or fire; a joystick alone can only leave it blank). The table starts as the original's and lasts until
the machine is switched off: it is not saved to disk. 

## In the game

| | keyboard (as it comes; the title's `2` changes it) | joystick (port 2) |
|---|---|---|
| run | Z / X | left / right |
| jump (when you let go, as on the BBC) | K | up |
| crouch | M | down |
| shoot | L | fire |
| throw a grenade (drop a bomb, when flying) | W | |
| get into or out of a helicopter, aircraft or tank | RETURN | |
| pause (any of the keys above goes on) | P | |
| a column every pass on foot (a test aid, not in the BBC game) | SPACE | |
| 200 columns back / on (the screen blanks) | `:` / `/` | |
| colours: faithful, day, dusk | 1 2 3 | |
| 16.7 updates a second (about what the 1986 game managed) / 25 (the start) | 4 / 5 | |

To board, stand beside the craft on the ground and press RETURN. Up climbs and down descends. The engine's fuel runs
out in time; as in the original there is no gauge.

As in the original, the screen shows only your lives (top left); the score is told when the game ends. After the last
life, or on reaching the headquarters, press fire or RETURN to go on to the title screen (the original goes there by
itself after a moment). `/` jumps ahead 200 columns, so pressing it repeatedly is a quick way to see
the headquarters ending.

A red border means a character set ran out. It should not happen.

## Building

`make test` also compares the game with the original BBC one, pass by pass, if `make original` has been run in the
BBC source (it needs [Baron](https://github.com/waitingforvsync/baron) 0.5.3, see that repository's README). The
player on foot and aboard, the ground movers, enemy flyers, craft, projectiles, collisions and lives agree pass by
pass, with nothing in the original switched off, score and every sound call included, over runs of up to 30,000 passes with random keys,
one of them from the start to the headquarters.

You need cc65 (`ca65`, `ld65`), Python 3 (Pillow for the tests), [rad-tools](https://github.com/radrestoration/rad-tools)
(it writes the disk image), and the BBC source checked
out beside this directory:

    git clone https://github.com/kieranhj/strykers-run ../strykers-run

Copy `tools.cfg.tmpl` to `tools.cfg` if cc65 is not on your path.

    make          build/strykers.d64: the game (Redux), the one disk image
    make test     the headless checks (no emulator)
    make zip      build/strykers-run-c64.zip: the disk image, run.sh and this file
    ./run.sh      build it and run it in VICE
    make help

`make SKY=3 HILLS=4` starts with other colours. `make release` and `make publish` work as in the Codename Droid port
(committed Git tree and `gh` needed).

## The data

`tools/pack.py` turns the BBC pictures into C64 ones at build time.

- A picture is cut into strips one character wide, a byte a pixel row. Pixel codes: nothing (sky or hills), black,
  green, and the cell's own colour.
- The strips are packed with a byte pair dictionary, which unpacks with a few table look-ups a byte.
- Each picture is stored once. Mirroring, and placements on a half character, are done by table as it is drawn.
- Mover pictures are stored as sprite rows. A craft has two pictures of its turning and, if you can ride it, a wreck.

| | BBC | C64 |
|---|---|---|
| scenery, with the C64's index tables and placements | 31,263 bytes | 23,134 bytes |

`src/column.s` builds any character column of the world (all layers and the ground) into 200 bytes of pixels and 25
colours. It touches no hardware. In the simulator, over all 3,723 columns: median 7,300 cycles, 95% under 17,700,
worst 33,400.

## The display

- Multicolour character mode, 38 columns. A BBC byte column is 4 hires pixels: the screen holds whole characters and
  the odd column is the fine scroll.
- Three character sets by screen row (0-12, 13-17, 18-24). Plain sky, mountain and ground cells are fixed characters;
  scenery cells are made as they scroll in, counted, and reused when nothing shows them.
- Two screens. The one not shown is moved along and given its new column ahead of time.
- The new picture is put up below the screen. The game's next pass starts mid-screen, lets the splits interrupt it,
  and is normally done by the bottom of the same frame.
- The game's passes run in the raster interrupt and never wait. The main loop only gets the
  next screen ready, and builds the next column (its characters, interned) while it waits for the shown screen to be free;
  if the screen is late, the view holds for that pass.
- The player on foot is sprites 0 and 1. Everything else, including the craft the player is riding, is in sprites 2-7:
  six columns, each used twice down the screen,
  since a figure is up to 32 rows tall (`hal/c64/sprites.s` explains how the second use has no critical moment).
  A craft or projectile above that band is one sprite at its own height. Craft are two columns wide.
  Black and yellow are shared by all sprites; each has one colour of its own (green or white).
- The player's rules (`src/player.s`) are the BBC's `update_player`: on the ground one pass in two, a jump 21 rows high
  over 13 passes.
- The ground movers, enemy flyers, craft, projectiles and collisions (`src/movers.s`): the BBC's trigger points,
  three movers updated a pass, patrols, gun lifting, who they fire at and when, its one collision test and what
  comes of a hit. As on the BBC you have 9 lives, points for what your own shots and grenades hit, and a last life
  that ends with your skeleton falling.
- The lives digit and the end screens (`hal/c64/ending.s`) use the original's lettering at its places. The digit shares
  sprite 0 with the player: the digit at the top of the screen, the player below.
- The title screen (`hal/c64/title.s`) is an overlay, loaded into the scenery's buffer between games: the original's
  pages and lettering on a multicolour bitmap, its scrolling credits, and its two tunes played from its own data
  (`hal/c64/music.s`, `tools/pack_title.py`). The BBC's four channels are the SID's three voices: the drums share the
  voice of the quickest part, as noise for the first two frames of a note.
- Sound effects (`hal/c64/sound.s`): the game asks for each of the original's eight sounds at the same moments. The BBC's
  noise channel and two tone channels are the SID's three voices; pitches, lengths and sweeps follow the original's,
  with the nearest SID envelopes. They are tuned for PAL.
- The sky becomes the hills at a raster line inside the solid part of the mountains, so its timing cannot show.

## Speed

The game runs 25 passes a second, what it was designed for (the 1986 game managed 15 to 17; key 4 gives 16.7). When
the next screen is not ready the view holds for a pass. Measured in VICE over 1,500 passes (`tools/vice_speed.py`):

| passes where the view held, at 25 a second | PAL | NTSC |
|---|---|---|
| walking | 0.2% | 0.5% |
| walking and shooting | 0.8% | 0.3% |
| walking and jumping | 14% | 10% |
| at jumping speed all the way (a test aid) | 28% | 23% |

(Each is the mean of four runs started at different moments; they agree within a point or two.) At 16.7 a second
walking never holds. Flying moves at jumping speed, so it still holds sometimes; the processor is nearly all in use
there. Further speed-ups are possible (the sprites' positions are worked out every frame, not every pass).

`tools/vice_shots.sh` takes pictures of the emulated screen with keys held. `tools/vice_frames.py` captures hundreds
of frames and compares each, outside the rows where figures stand, with what the world data says should be there
(`--model ntsc` for NTSC). All run VICE with no window and no sound, and with the display variables removed.

## Known differences from the BBC

- The music has the original's notes and timing, with the nearest SID envelopes; drums take two frames from the note
  they share a voice with. On NTSC it is about half a semitone sharp.
- On the title screen of the original, a game can be started from the high score table too, not only the menu (in Redux any key leaves the table for the menu).
- The sound effects are SID approximations of the BBC chip's, set from its numbers and not compared by ear. On NTSC
  they run a little faster and higher.
- About 0.4% of the screen's pixels take another colour, where a character cell wanted two of its own.
- The ground's speckle is a stand-in pattern: the BBC takes it from the Master's operating system ROM.
- The player's and the allies' red and purple details are green; the enemies' are black (their boots, notably).
- Some walking frames of the soldiers are wider than a sprite and lose a few pixels, at most 10.
- Movers, craft and projectiles share six sprite columns. In busy places there are not enough, and something is not
  seen for a while (it still acts and hits): 0.75% to 2% of the moments checked in simulation with random play.
- Helicopters and aircraft show two stages of their turning rather than all. They are full height: in the air a second
  sprite is handed over to by a raster interrupt of its own (`hal/c64/sprites.s`).
- Bullets and grenades are yellow and white, not red, to show against the hills.
- Kept from the original, oddities and all: an enemy walking left on screen turns back early.
- Changed: a projectile you run into is spent (on the BBC it flew on and hit you again).
- One change to the rules: on the BBC a friendly soldier standing in front of an enemy let you walk into the enemy,
  and you both stayed stuck while your lives went. Here you meet the enemy, and one life settles it.
- The mountains are the one picture an emulator shows; on a real Master they depend on what is left in memory.

## Source layout

`src/` is machine-independent code, `hal/c64/` the C64's (the program root is `hal/c64/game.s`), `tools/` the packer
and tests, `mockups/` the first colour mock-ups (`python3 -I mockups/mockup.py`).
