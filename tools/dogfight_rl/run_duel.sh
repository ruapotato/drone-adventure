#!/bin/bash
# Headless duels of The Net against club pilots in the real game.
#   [FOES=.. N=.. DIFF=.. OUT=.. PARITY=.. TRAJ=.. NET=..] ./run_duel.sh tag [timeout_seconds]
# Uses a throw-away XDG_DATA_HOME under SCRATCH (default /tmp/dogfight_rl), never the player's saves.
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../.." && pwd)"
SCRATCH="${SCRATCH:-/tmp/dogfight_rl}"
TAG="${1:-duel}"
mkdir -p "$SCRATCH/xdg_$TAG"
cd "$PROJ" || exit 1
XDG_DATA_HOME="$SCRATCH/xdg_$TAG" timeout "${2:-900}" ./godot.linuxbsd.editor.x86_64 --headless --script "$HERE/godot/duel.gd" > "$SCRATCH/$TAG.log" 2>&1
echo "exit $?" >> "$SCRATCH/$TAG.log"
grep -a "SCRIPT ERROR\|^ERROR\|   at:\|^FOE\|^FLAGS\|^PARITY\|^exit" "$SCRATCH/$TAG.log" | head -${HEADN:-60}
