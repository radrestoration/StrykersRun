#!/bin/bash
# Build the game and run it in VICE, from the disk image (build/strykers.d64).
#   ./run.sh           PAL, with VICE's drive short-cut, so loading is instant
#   ./run.sh true      a true 1541: the loading pauses are as long as on a real machine
#   ./run.sh ntsc      NTSC machine
#   ./run.sh warp      no speed limit
# Extra arguments go to x64sc.
cd "$(dirname "$0")" || exit 1
model=c64c; extra=(); quick=1
for a in "$@"; do
  case $a in
    ntsc) model=ntsc ;;
    pal)  model=c64c ;;
    true) quick=0 ;;
    warp) extra+=(-warp) ;;
    *)    extra+=("$a") ;;
  esac
done
make -s || exit 1
[ $quick = 1 ] && extra+=(-virtualdev8 +drive8truedrive +autostart-handle-tde)
exec x64sc -model "$model" "${extra[@]}" build/strykers.d64
