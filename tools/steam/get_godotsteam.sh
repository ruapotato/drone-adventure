#!/bin/bash
# Fetches the GodotSteam GDExtension (MIT, https://godotsteam.com) and installs the
# Linux and Windows 64-bit parts into addons/godotsteam/. The game runs without it:
# with it (and Steam running) you get Steam achievements, friend invites and quick
# matches in the dogfight arena. The version and checksum are pinned.
set -euo pipefail
VER=4.24
SHA=d4358888959a03f4df0c71aafbcdca8f34b8cb9d4522aa5c8454f0e9e3debbf7
URL="https://codeberg.org/godotsteam/godotsteam/releases/download/v${VER}-gde/godotsteam-${VER}-gdextension-plugin-4.4.zip"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
curl -fsSL -o "$TMP/gs.zip" "$URL"
echo "$SHA  $TMP/gs.zip" | sha256sum -c -
unzip -q "$TMP/gs.zip" -d "$TMP/x"
SRC="$TMP/x/addons/godotsteam"
DST="$ROOT/addons/godotsteam"
rm -rf "$DST"
mkdir -p "$DST"
cp -r "$SRC/linux64" "$SRC/win64" "$SRC/license.md" "$SRC/readme.md" "$DST/"
# Only the platforms the game ships on (the full add-on also lists macOS, Android, 32-bit and ARM).
cat > "$DST/godotsteam.gdextension" <<'EOT'
[configuration]
entry_symbol = "godotsteam_init"
compatibility_minimum = "4.4"

[libraries]
linux.debug.x86_64 = "res://addons/godotsteam/linux64/libgodotsteam.linux.template_debug.x86_64.so"
linux.release.x86_64 = "res://addons/godotsteam/linux64/libgodotsteam.linux.template_release.x86_64.so"
windows.debug.x86_64 = "res://addons/godotsteam/win64/libgodotsteam.windows.template_debug.x86_64.dll"
windows.release.x86_64 = "res://addons/godotsteam/win64/libgodotsteam.windows.template_release.x86_64.dll"

[dependencies]
linux.x86_64 = { "res://addons/godotsteam/linux64/libsteam_api.so": "" }
windows.x86_64 = { "res://addons/godotsteam/win64/steam_api64.dll": "" }
EOT
mkdir -p "$ROOT/.godot"
LIST="$ROOT/.godot/extension_list.cfg"
grep -qxF "res://addons/godotsteam/godotsteam.gdextension" "$LIST" 2>/dev/null || echo "res://addons/godotsteam/godotsteam.gdextension" >> "$LIST"
echo "GodotSteam $VER installed in addons/godotsteam/"
