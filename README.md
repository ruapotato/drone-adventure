# Drone Adventure
[Watch the trailer](https://youtu.be/-NpS3xAcqVE?si=u0UnMaHycXfuNKYM)

Download [Free](https://hackersgame.itch.io/drone-adventure) or buy it today on [Steam](https://store.steampowered.com/app/2976630/Drone_Adventure/), to show your support!

Drone Adventure is an open-world drone game with guns. Pilot a small drone in a massive world to explore. If you like freestyle in any other drone game, this is a sandbox for you to scratch your droning itch.
   * Collect crystals for upgrades.
   * Explore three distinct interconnected areas within the game.
   * Fend off hoards of UFOs.
   * Modify procedurally generated terrain by blowing it up. Love this game and want to add to it? Drone Adventure is fully open-source, and those who want to are encouraged to add to it! 

Enjoy!

## Usage
 * Clone this repo.
 * The project needs a **Godot 4.7 build with the [voxel tools](https://github.com/Zylann/godot_voxel) module** compiled in. The editor binaries (`godot.linuxbsd.editor.x86_64`, `godot.windows.editor.x86_64.exe`) are too large for GitHub, so they are not in the repo; put them in the project root (they are git-ignored).
 * `./godot.linuxbsd.editor.x86_64 -e` opens the editor (do this once to import assets).
 * `./godot.linuxbsd.editor.x86_64` runs the game.
 * Release builds (export templates, Steam, checklist): [docs/RELEASE.md](docs/RELEASE.md). Credits and licences: [docs/CREDITS.md](docs/CREDITS.md).
 * The old Godot 4.2 binaries from the 2024 release (`Linux.x86_64`, `Windows.exe`, `export/`) can't run the current project and are no longer tracked.

## Multiplayer
The dogfight arena (the Whoop Club gym) has a **Multiplayer** page: a free-for-all for up to four players, with club pilots to fill empty seats.
 * **Same network:** one player picks *Host a game*, the others pick *Join a game* and see it listed. No setup.
 * **Over the internet without Steam:** the host forwards UDP port 24870 and the others type the host's address on the *Join a game* page.
 * **Steam:** *Play with friends* opens a lobby you can invite Steam friends to; *Quick match* joins anyone who is waiting. This uses the GodotSteam add-on in `addons/godotsteam/` and needs Steam running; without either the game plays the same, minus the Steam features. The add-on's licence note is in [docs/CREDITS.md](docs/CREDITS.md).

Everyone flies their own drone on their own computer; the host's computer keeps the score. How it is put together: the header of `features/dogfight/netplay/session.gd`.

Feel free to use this directly, fork it, or publish on other platforms. Just make sure to note that it's GPL-licensed and link back to this repository.

For development work on assets, you'll need this as well: [Drone Adventure Assets](https://github.com/ruapotato/drone-adventure-assets)

---

Created by David Hamner
