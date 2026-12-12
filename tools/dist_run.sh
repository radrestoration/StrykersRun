#!/bin/bash
# Run Stryker's Run (C64) in VICE, from the disk image.
#   ./run.sh           PAL, a true 1541
#   ./run.sh quick     loading short-cut
#   ./run.sh ntsc      NTSC machine
# Extra arguments go to VICE. Set VICE to use another emulator binary (default x64sc).
cd "$(dirname "$0")" || exit 1
vice=${VICE:-x64sc}
model=c64c; extra=()
for a in "$@"; do
  case $a in
    ntsc) model=ntsc ;;
    pal)  model=c64c ;;
    quick) extra+=(-virtualdev8 +drive8truedrive +autostart-handle-tde) ;;
    *)    extra+=("$a") ;;
  esac
done
exec "$vice" -model "$model" "${extra[@]}" strykers.d64
