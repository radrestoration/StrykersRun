#!/bin/bash
# Build and run in VICE, from the disk image (the game loads its scenery from it as you go).
#   ./run.sh           Redux (the released disk), PAL, with VICE's drive short-cut, so loading is instant
#   ./run.sh original  the original build, kept locally
#   ./run.sh true      a true 1541: the loading pauses are as long as on a real machine
#   ./run.sh ntsc      NTSC machine
#   ./run.sh profile   border timing bars: white a pass, green colour copy, red preparing the next screen
#   ./run.sh warp      no speed limit
# Extra arguments go to x64sc.
cd "$(dirname "$0")" || exit 1
model=c64c; extra=(); dir=build/c64; profile=0; quick=1; version=redux
for a in "$@"; do
  case $a in
    ntsc) model=ntsc ;;
    pal)  model=c64c ;;
    true) quick=0 ;;
    quick) quick=1 ;;
    warp) extra+=(-warp) ;;
    original) version=original ;;
    profile) profile=1; dir=build/c64-profile ;;
    *)    extra+=("$a") ;;
  esac
done
make -s PROFILE=$profile || exit 1
if [ $profile = 0 ] && [ $version = redux ]; then make -s disk || exit 1; dir=build/disk; fi
[ $quick = 1 ] && extra+=(-virtualdev8 +drive8truedrive +autostart-handle-tde)
exec x64sc -model "$model" "${extra[@]}" "$dir/strykers.d64"
