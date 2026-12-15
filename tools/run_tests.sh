#!/bin/bash
# The headless checks (no emulator, no display). Run from the top directory:  make test
# The game is Redux; the checks that compare with the 1986 game or test the original rules build that variant (REDUX= empty)
# under build/test, which is not a release.
set -eo pipefail
cd "$(dirname "$0")/.."
P="python3 -I"
B=build/test/original      # the original rules, for the 1986 comparison
make -s REDUX= B="$B" >/dev/null
R=build        # Redux: what make builds
make -s >/dev/null
echo "== every world column built by the 6502 code, against the BBC game's own drawing"
$P tools/test_column.py "$B"
echo "== the player's rules"
$P tools/test_player.py "$B"
echo "== the player against the original BBC game"
# against a build that keeps the original's rules where the port deliberately changes them
make -s REDUX= B="$B/original-rules" ORIGINAL=1 LAYER5=0 >/dev/null
$P tools/test_vs_bbc.py "$B/original-rules" 3000 1
echo "== where the port differs: no getting stuck"
$P tools/test_stuck.py "$B"
echo "== the movers' sprites"
$P tools/test_sprites.py "$B" 6000 1
echo "== the lives digit and the end of a game"
$P tools/test_ending.py "$B"
echo "== sound effects"
$P tools/test_sound.py "$B"
echo "== title screen, tunes and high scores"
$P tools/test_title.py "$B"
echo "== the game's keys: define controls, and the game reading what was set"
$P tools/test_keys.py "$B"
echo "== scrolling: running, turning and jumping"
$P tools/test_scroll.py "$B" reverse
echo "== scrolling: the whole world"
$P tools/test_scroll.py "$B" world
echo "== the loading picture"
$P tools/test_loading.py "$B"
echo "== Redux: the game rules screen and the shield and run sounds"
$P tools/test_rules.py $R
$P tools/test_credit.py $R
$P tools/test_hud.py $R
$P tools/test_keys.py $R
$P tools/test_sound_redux.py $R
echo "== Redux against builds of the BBC game with the same features switched on, pass by pass"
# (the BBC builds are made by tools/redux_oracle.py from strykers-run; skipped without it)
redux_vs_bbc() {    # FEATURES (as the BBC's flags) BBC_GP-list build-name passes seed
  oracle=$($P tools/redux_oracle.py "$1") || return 0
  make -s REDUX= B="build/test/$4" ORIGINAL=1 $2 >/dev/null
  BBC_GP="$3" BBC_ORACLE="${oracle#BBC_ORACLE=}" RIGHTNESS=20 $P tools/test_vs_bbc.py "build/test/$4" 3000 1 | head -1 | cut -c1-110
}
redux_vs_bbc JUMP,FIRE GP=JUMP,FIRE "" jf
redux_vs_bbc SHIELD GP=SHIELD SHIELD sh
redux_vs_bbc SHIELD,ARMOUR GP=SHIELD,ARMOUR SHIELD sa
redux_vs_bbc SHIELD,RUN GP=SHIELD,RUN SHIELD,RUN sr
redux_vs_bbc SHIELD,LIVES GP=SHIELD,LIVES SHIELD,LIVES sl
redux_vs_bbc SHIELD,TIMER GP=SHIELD,TIMER SHIELD,TIMER st
redux_vs_bbc ALL REDUX=1 SHIELD,LIVES,TIMER,RUN,OPTIONS all
oracle=$($P tools/redux_oracle.py SHIELD,TIMER) && BBC_ORACLE="${oracle#BBC_ORACLE=}" $P tools/test_timer_bonus.py build/test/st 1
