# Releasing Drone Adventure

How to turn the repo into the Linux and Windows builds that go to Steam, and what to check before
pressing upload. The version shown on the title screen and in the credits is
`application/config/version` in `project.godot` (read at run time).

## 1. What you need

| Thing | Where | State |
|---|---|---|
| Editor, custom build (Godot 4.7.2 + Zylann voxel module) | `./godot.linuxbsd.editor.x86_64`, `./godot.windows.editor.x86_64.exe` (git-ignored) | present |
| Export templates built from the same engine source | `./godot.linuxbsd.template_release.x86_64`, `./godot.windows.template_release.x86_64.exe` (git-ignored), installed to `~/.local/share/godot/export_templates/4.7.2.stable/` | present |
| Export presets | `export_presets.cfg` (`Linux/X11`, `Windows Desktop`) | ready |

The editor binary can pack the game (`--export-pack`) but it cannot produce a release executable:
that needs a `template_release` build of the *same* engine (same Godot commit, same voxel module),
because the stock Godot templates have no `VoxelLodTerrain`.

The templates in `export/` (and the old `Linux.x86_64` / `Windows.exe` in the repo root) are
**Godot 4.2.2** builds from the 2024 release. They cannot run this project. Do not ship them.

### Building the templates

From the engine source tree the editor was built from (Godot `4.7.2-stable`, engine commit
`ed1daf0bf`, with `godot_voxel` checked out as `modules/voxel`):

    # Linux
    scons platform=linuxbsd target=template_release arch=x86_64 production=yes
    # Windows (cross-compiled with MinGW from Linux, or run on Windows with MSVC)
    scons platform=windows target=template_release arch=x86_64 production=yes

`production=yes` turns on LTO; drop it for a quicker first try. Then install them under the names
the editor looks for (it reports exactly these paths when they are missing):

    T=~/.local/share/godot/export_templates/4.7.2.stable
    mkdir -p $T
    cp bin/godot.linuxbsd.template_release.x86_64      $T/linux_release.x86_64
    cp bin/godot.linuxbsd.template_release.x86_64      $T/linux_debug.x86_64
    cp bin/godot.windows.template_release.x86_64.exe   $T/windows_release_x86_64.exe
    cp bin/godot.windows.template_release.x86_64.exe   $T/windows_debug_x86_64.exe

(The release template doubles as the debug one so the export dialog stops complaining. Build
`target=template_debug` as well if you want a debug build with the console and error traces.)
Alternatively keep them anywhere and put their absolute paths in `custom_template/release` and
`custom_template/debug` in `export_presets.cfg`; those two fields are empty in the repo on purpose.

Check: `strings $T/linux_release.x86_64 | grep -m1 '^4\.7\.2'` should print the 4.7.2 version.

## 2. Build

    ./godot.linuxbsd.editor.x86_64 --headless --path . --import          # once after a pull
    ./godot.linuxbsd.editor.x86_64 --headless --path . --export-release "Linux/X11"        build/linux/Linux.x86_64
    ./godot.linuxbsd.editor.x86_64 --headless --path . --export-release "Windows Desktop"  build/windows/Windows.exe

* The `.pck` is embedded in the executable (`binary_format/embed_pck=true`), so each platform is
  one file. The names `Linux.x86_64` and `Windows.exe` match the existing Steam depot, so the
  launch options on Steamworks stay as they are. `build/` is git-ignored.
* Copy `LICENSE`, `ref.txt` and `docs/CREDITS.md` next to the executables (GPL v3 and the CC BY /
  ODbL / MIT attributions travel with the binaries).
* The game is GPL v3: the matching source has to be public for the version you ship. Push the
  release commit and tag it.

### What goes in the pack

`export_filter="all_resources"`, minus `exclude_filter`:

| Excluded | Why |
|---|---|
| `tools/*` | voice generation scripts and reference voices |
| `docs/*`, `*.md` | documentation |
| `src/*`, `blends/*`, `export/*`, `build/*` | asset sources, old templates, build output |
| `features/town/osm/raw/*`, `osm/*.json`, `osm/*.py` | raw OpenStreetMap extract and its converter (the game uses the generated `sutherlin_osm.gd`) |
| `features/terrain/preview/*` | terrain preview images |
| `features/achievements/export_steam_docs.gd`, `features/hive/bake_hive_terrain.gd` | editor-time tools that write into `res://` |
| `world_old.tscn`, `endless_world.tscn` | dead scenes (`endless_world.tscn` points at a missing `music.tscn`) |
| `import/CC BY Mystery Mammal/*`, `import/CC BY Kirk Osamayo/*` | unused music that is not in `ref.txt` or the credits |

Shipped and checked in a test pack: every `features/**` script, the terrain generators
(`features/terrain/*.tres`), the baked road plan, `features/town/osm/sutherlin_osm.gd`, the
voice lines (`voice/**/*.ogg`) and the soundtrack. Nothing at run time lists `res://`
directories or opens raw files under `res://`; saves and settings live in `user://`.

The pack is about 390 MB, of which `import/drone_loop.wav` is 122 MB (an uncompressed 117 MB
WAV). Re-importing it as QOA or converting it to Ogg Vorbis would cut roughly 100 MB from the
download. Left alone because it is the drone's motor loop and needs a listen after the change.

### Testing a pack without templates

    ./godot.linuxbsd.editor.x86_64 --headless --path . --export-pack "Linux/X11" /tmp/da/test.pck
    cd /tmp/da && /path/to/godot.linuxbsd.editor.x86_64 --main-pack test.pck

This runs the exported pack (compiled scripts, remapped resources, the exclude filters) on the
editor binary. It proves the pack is complete; it does not prove the release template works.

## 3. Steam

1. Copy **everything** in `build/linux/` and `build/windows/` into the ContentBuilder `content/`
   folder, **replacing its old contents** (the 2024 depot holds the whole project folder, none of
   which is needed any more). Each platform is the executable plus two Steam libraries that must
   sit beside it (`libgodotsteam.*` and `libsteam_api.so` / `steam_api64.dll`), plus `LICENSE`,
   `ref.txt`, `CREDITS.md` and `GODOTSTEAM_LICENSE.md`. Without the two libraries the game still
   runs, but with no Steam achievements, invites or Steam multiplayer.
2. Upload to a private branch first. In Steamworks: SteamPipe > Builds > "Create new app branch",
   name it `alpha` and give it a password. Upload with SteamCMD as usual, then set that build live
   on `alpha` only. Testers open the game's Properties > Betas in Steam, type the password and pick
   `alpha`; nobody else sees the branch and the default branch is untouched. Keep the login and the
   `.vdf` build scripts outside the repo (they are git-ignored here in any case).
3. Achievements: `docs/STEAM_ACHIEVEMENTS.md` lists the 106 achievements to create in Steamworks.
   The Steam bridge (`features/achievements/steam_bridge.gd`) is optional at run time; without a
   Steam API extension in the build, achievements are tracked locally only.
4. Old saves: `user://savegame_N.json` from the 2024 release still load. Settings are migrated
   once from the most recent save into `user://settings.cfg`.

## 4. Checklist

Build
- [ ] Templates rebuilt from the same engine commit as the editor (section 1)
- [ ] `application/config/version` bumped; title screen footer shows it
- [ ] `--import` runs clean; both exports finish without errors
- [ ] Voice lines regenerated and imported (`voice/**/*.ogg` count matches `tools/voice/lines.json`)

Smoke test on the exported build, on Linux and on Windows
- [ ] First run with no `user://` folder: title screen, New Game, training starts
- [ ] Load a 2024 save
- [ ] Gamepad: fly, shoot, pause, rebind a button, restart, binding kept
- [ ] Keyboard and mouse: hands off hovers, W climbs, S sinks, S twice cuts the motors, A/D strafe,
      mouse turns and tilts, right click levels (hold: aim), left click fire; prompts say
      `[Space]` on keyboard and `(A)` on a pad and switch when you touch the other device
- [ ] Alt-tab while flying: the game pauses and the mouse is free
- [ ] Unplug the gamepad while flying: the game pauses
- [ ] Quit from the pause menu and with the window's close button: progress is saved
- [ ] Settings: Low / Medium / High / Ultra, window mode, VSync, frame limit, volumes, subtitles
- [ ] Low preset on integrated graphics or a Steam Deck: playable in town
- [ ] Credits (title screen) scroll through, including OpenStreetMap and the voices
- [ ] Reach Candy City, the hive and the sky city once each (content streamed from the pack)

Store
- [ ] Depot contains only the new files; old `Linux.x86_64` / `Windows.exe` replaced
- [ ] Beta branch tested from a clean Steam install before setting the default branch live
- [ ] Source pushed and tagged (GPL v3)

## 5. Robustness notes

* Saves are written to `<file>.tmp`, flushed, then renamed over the save; the previous save is
  kept as `<file>.bak`. A corrupt or missing save falls back to the `.bak`, and saving over a
  corrupt file keeps the good `.bak`. A crash or a kill mid-save cannot lose both.
* The game autosaves every 2 minutes, when the window is closed, on Quit, and on return to title.
* `features/frontend/prompts.gd` (node `/root/InputWatch`) pauses the game when the window loses
  focus or the gamepad in use disconnects, and releases the captured mouse. To turn the focus
  pause off, set `pause_on_focus_loss=false` under `[display]` in `user://settings.cfg`.
* Backspace saves a debug snapshot (`features/debug/snapshot.gd`): the frame as a PNG and a JSON
  with the drone's position and angle, the hour, the weather and the graphics preset, in
  `user://snapshots/`. For reporting things that look wrong at a particular place and time.
* Background builders (town, townlife, roads, POIs, cabins, hoops) are joined in `_exit_tree`.
  The town builder also stops early when the game quits mid-build.
