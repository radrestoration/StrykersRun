#!/bin/bash
# Pictures of the emulated screen from VICE, with no window and no sound. The display variables are removed, so it
# can neither open a window nor see the desktop.
#   tools/vice_shots.sh NAME "AUTOKEYS" CYCLES...      (keys held for ever: 4 right, 8 left, 5 jump right, 0 none)
cd "$(dirname "$0")/.." || exit 1
name=$1; keys=$2; shift 2
model=${MODEL:-c64c}
dir=build/vice-$name
mkdir -p "$dir"
make -s REDUX= B="$dir" AUTOKEYS="$keys" >/dev/null || exit 1
for c in "$@"; do
  env -u DISPLAY -u WAYLAND_DISPLAY timeout 300 x64sc -default -console +saveres -sounddev dummy -warp -seed 1 +autostart-delay-random \
      -autostartprgmode 1 -model "$model" -limitcycles "$c" -exitscreenshot "$PWD/$dir/$c.png" -8 "$dir/strykers.d64" "$dir/game.prg" \
      > "$dir/log.txt" 2>&1
done
exit 0   # VICE returns 1 when it stops at the cycle limit
