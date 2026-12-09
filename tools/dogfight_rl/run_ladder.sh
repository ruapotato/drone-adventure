#!/bin/bash
# [SEAT=expert N=5 DIFF=1 LEVELS=.. CLASSIC=1 EXH=1 NET=..] ./run_ladder.sh tag [timeout]   (throw-away XDG_DATA_HOME under $SCRATCH)
HERE="$(cd "$(dirname "$0")" && pwd)"; PROJ="$(cd "$HERE/../.." && pwd)"; SCRATCH="${SCRATCH:-/tmp/dogfight_rl}"; TAG="${1:-ladder}"
mkdir -p "$SCRATCH/xdg_$TAG"; cd "$PROJ" || exit 1
XDG_DATA_HOME="$SCRATCH/xdg_$TAG" timeout "${2:-1500}" ./godot.linuxbsd.editor.x86_64 --headless --script "$HERE/godot/ladder.gd" > "$SCRATCH/$TAG.log" 2>&1
echo "exit $?" >> "$SCRATCH/$TAG.log"
grep -a "SCRIPT ERROR\|^ERROR\|   at:\|^LEVEL\|^FLAGS\|^exit" "$SCRATCH/$TAG.log" | sort | uniq -c | sort -k2,2 -k3,3n | cut -c1-230 | head -40
