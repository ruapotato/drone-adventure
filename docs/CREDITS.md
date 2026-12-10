# Drone Adventure: credits and licences

The in-game credits (title screen > Credits, `credit.gd`) carry the same list. `ref.txt` is the
original asset list from the 2024 release. Keep the three in step.

## The game

Drone Adventure is free software under the **GNU General Public License v3** (`LICENSE`).
Original game, design, code and art by David Hamner; published by Finn's Studio. Assets made for
the game are GPL v3. Third-party work keeps its own licence, listed below.

## Engine and libraries

| Component | Authors | Licence |
|---|---|---|
| [Godot Engine](https://godotengine.org) 4.7 | Juan Linietsky, Ariel Manzur and the Godot contributors | MIT |
| [Voxel Tools for Godot](https://github.com/Zylann/godot_voxel) (engine module) | Marc Gilleron (Zylann) and contributors | MIT |
| [Jolt Physics](https://github.com/jrouwe/JoltPhysics) (Godot's 3D physics engine here) | Jorrit Rouwe and contributors | MIT |
| [Godot Simple Portal System](https://github.com/Donitzo/godot-simple-portal-system) (`addons/`) | Donitzo | CC0 1.0 |
| AMD FidelityFX Super Resolution 2 (inside Godot) | Advanced Micro Devices | MIT |
| [GodotSteam](https://godotsteam.com) GDExtension 4.24 (`addons/godotsteam/`) | GP Garcia, Chris Ridenour and contributors | MIT |
| Steamworks SDK libraries (`addons/godotsteam/*/libsteam_api.so`, `steam_api64.dll`) | Valve Corporation | Proprietary: see the note below |

**Steam add-on.** `addons/godotsteam/` is optional at run time: without it, or without Steam
running, the game plays the same minus Steam achievements, friend invites and quick matches.
GodotSteam itself is MIT (`addons/godotsteam/license.md`). The two Steamworks libraries beside
it are Valve's, are **not** covered by this project's GPL, and are redistributed unmodified under
the Steamworks SDK terms; a fork that does not want them can delete the folder.

Godot bundles further third-party code (FreeType, zlib, zstd, mbed TLS, libogg / libvorbis and
others). The MIT licence asks that its copyright notice ship with binaries: the complete text
for the engine and everything it bundles is the engine's `COPYRIGHT.txt` (also available at run
time from `Engine.get_license_text()` and `Engine.get_copyright_info()`). Ship that file, or this
page plus the in-game credits, next to the executables.

## Map data

Sutherlin's streets, building footprints and place names
(`features/town/osm/sutherlin_osm.gd`, generated from an OpenStreetMap extract) are
**© OpenStreetMap contributors**, available under the
[Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/).
See <https://www.openstreetmap.org/copyright>. This attribution is required and is shown in the
in-game credits under "Map data". The game's town is a derived, reshaped layout: under the ODbL
the derived database (the generated `.gd` file and the converter `osm_convert.py`) is in the
public source repository.

## Music

| Track(s) | Author | Licence |
|---|---|---|
| Title, Brookhold, Burnt Hollow, Combat, Dungeon, Hearthold, Mirelake, Sigilkeep, Sourceplain, Stoneroost, Wyrdkin Glade, Wyrdwood, Boss (`audio/music/tux/`), from The Legend of Tux | David Hamner | the author's own work; see "To confirm" |
| [Field Orchestra](https://opengameart.org/content/field-orchestra) | migfus20 | CC BY 4.0 |
| [Field 2](https://opengameart.org/content/field-2) | Spring Spring | CC BY |
| [Desolate](https://opengameart.org/content/desolate) | Matthew Pablo | CC BY 3.0 |
| [The Three Princesses of Lilac Meadow](https://opengameart.org/content/mml-the-three-princesses-of-lilac-meadow) | Varon Kein | CC BY 3.0 |
| [Menu Music](https://opengameart.org/content/menu-music) | mrpoly | CC0 |
| [The Creep](https://opengameart.org/content/the-creep) | ruskerdax | CC0 |
| [Inevitable Doom](https://opengameart.org/content/inevitable-doom) | celestialghost8 | CC0 |

## Voices

Spoken lines were generated offline with [Zonos v0.1](https://github.com/Zyphra/Zonos) by Zyphra
(Apache License 2.0), run locally (`tools/voice/`). The narrator and the flight coach use David
Hamner's own voice as the reference. Every other character uses an invented synthetic voice
(Zonos sampled with no speaker reference): no other real person's voice was cloned. Casting and
the origin of every reference file: `tools/voice/refs/README.md`. The reference recordings are
not shipped in the game.

## Sound effects

| Sound | Author | Licence |
|---|---|---|
| [Sci-fi drone loop](https://opengameart.org/content/sci-fi-drone-loop) | jdagenet | CC BY 3.0 |
| [Whistle](https://opengameart.org/content/whistle) | KLY | CC BY 3.0 |
| [Breaking bottle](https://opengameart.org/content/breaking-bottle) | spookymodem | CC BY 3.0 |
| [Sci-fi sounds](https://opengameart.org/content/sci-fi-sounds) (`import/Audio/`) | Kenney | CC0 |
| [Muffled distant explosion](https://opengameart.org/content/muffled-distant-explosion) | NenadSimic | CC0 |
| [Vehicles](https://opengameart.org/content/vehicles-0) | RayB2 | CC0 |
| [Level up, power up, coin get](https://opengameart.org/content/level-up-power-up-coin-get-13-sounds) | wobbleboxx | CC0 |

## Models and textures

| Asset | Author | Licence |
|---|---|---|
| [Wooden logs asset pack](https://sketchfab.com/3d-models/wooden-logs-asset-pack-441fb13a0bf24f9aa8c4a219e5ab9be3) | Sketchfab author (see page) | CC Attribution |
| [Stylized pine tree pack](https://sketchfab.com/3d-models/stylized-pine-tree-pack-46ac3c1a4c3645b1984a97568db54c5d) | Sketchfab author (see page) | CC Attribution |
| [Realistic grass 03](https://sketchfab.com/3d-models/realistics-grass-03-2589c4f89dac4bbfab7f66be615f262e) | Sketchfab author (see page) | CC Attribution |
| [Grass low poly](https://sketchfab.com/3d-models/grass-low-poly-08c126cdc4a54334b8d67d258bc38f53) | Sketchfab author (see page) | CC Attribution |
| [Blend 22331](https://www.blendswap.com/blend/22331) | munro98 | CC BY |
| [Blend 7340](https://blendswap.com/blend/7340) | Nodelete | CC0 |
| [Blue](https://opengameart.org/content/blue) | Karmabub | CC0 |
| [Mars Ingenuity Helicopter 3D model](https://mars.nasa.gov/resources/25043/mars-ingenuity-helicopter-3d-model/) | NASA / JPL-Caltech | NASA media usage guidelines |

May still be in the game files (cut content): [Blend 29727](https://www.blendswap.com/blend/29727)
by Gorgious (CC0), [Family house collection](https://opengameart.org/content/family-house-collection)
by drummyfish (CC0), [City building set 1](https://sketchfab.com/3d-models/ccity-building-set-1-a2d5c7bfcc2148fb8994864c43dfcc97)
(CC Attribution), [Comic drone](https://sketchfab.com/3d-models/comic-drone-f2489a3e66ee4aeb86b8d02568ffe750)
(CC Attribution), [Low polygon pine tree](https://opengameart.org/content/low-polygon-pine-tree) (CC0),
[UFO](https://opengameart.org/content/ufo-2) (CC0).

## To confirm before release

These are the entries whose licence or attribution is not fully pinned down in the repo.

1. **The Legend of Tux tracks** (`audio/music/tux/`). Credited as "Music by David Hamner". The
   repo has no note on how they were made or under what licence they are released here. If they
   were composed with a tool or service that has its own terms, record that; otherwise state the
   licence (GPL v3 like the rest, or CC BY) in `ref.txt`.
2. **`import/CC BY Mystery Mammal/` (Boss Battle) and `import/CC BY Kirk Osamayo/` (Unsettling
   Ambience)**. Not referenced by any script or scene, and not in `ref.txt` or the credits. They
   are now excluded from the export. Delete them, or add a source link and credit if they return.
3. **Sketchfab models**: the credits name the site, not the artists, and "CC Attribution" without
   a version. CC BY requires the author's name: look up each page and add the names.
4. **"Field 2" by Spring Spring and Blend 22331 by munro98**: "CC BY" with no version number.
5. **NASA Ingenuity model**: NASA media is generally free to use but not under a CC licence, and
   NASA's guidelines forbid implying endorsement. Fine as used; keep the credit.
6. **`import/drone_loop.wav`, `dog.wav`, `on_hit.wav`, `shoot.wav`, `Sci-Fi Drone.wav`**: no
   licence in the file name. `Sci-Fi Drone.wav` matches the jdagenet credit; confirm the others
   are the author's own recordings.
7. **Zonos model weights**: Apache 2.0 at the time of writing, which allows commercial use of the
   output. Worth re-checking the model card on release day.
8. **Copyright year** in the in-game credits still reads 2024.
