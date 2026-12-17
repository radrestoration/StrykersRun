# Changelog

## v1.0.0

First release: Stryker's Run for the Commodore 64, on one disk image (`strykers.d64`) with the Redux gameplay
variations (shield, lives, timer, game rules, run, jump, fire, armour, HUD, dithered hills), a define-controls screen,
the original's loading picture while the level loads from disk, and the original's music (SID) and sound effects.

- The whole level, scrolling smoothly, loaded in four parts as you go; played through to the headquarters.
- Rules checked pass by pass against the BBC Master game and its Redux builds in simulation (`make test`).
- Works with a Kung Fu Flash cartridge's disk emulation; a failed load flashes the border (see the README).
- Helicopters and aircraft at their full BBC height.
