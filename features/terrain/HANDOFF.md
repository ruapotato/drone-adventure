# Surface terrain handoff (terrain agent to hive agent)

The Umpqua Valley surface is a reusable **`VoxelGraphFunction`**: `res://features/terrain/umpqua_surface.tres`.
It takes world `x, y, z` and returns the surface SDF plus mask outputs. I tested Function nodes,
nested functions and CustomOutputs in this build (`ClassDB.class_exists("VoxelGraphFunction") == true`).

Source of truth: `build_umpqua_surface.gd`. Change the constants at the top, then rebuild:

    ./godot.linuxbsd.editor.x86_64 --headless --script res://features/terrain/build_umpqua_surface.gd

Don't hand-edit the `.tres` files. They are regenerated each time.

## Files (all in `features/terrain/`)

| File | What |
|---|---|
| `umpqua_surface.tres` | **The deliverable.** VoxelGraphFunction, inputs (x, y, z), outputs listed below |
| `umpqua_surface_generator.tres` | VoxelGeneratorGraph: InputX/Y/Z -> Function -> OutputSDF. Surface-only drop-in or test |
| `umpqua_surface_inline_generator.tres` | The same graph inlined, no Function node, about 5% faster. Fallback if Function nodes give trouble |
| `umpqua_vegetation_2d.tres` | VoxelGraphFunction (x, z) -> fir, grass, oak, slope_tan, north, height. Calls the surface 3 times (finite differences) to get slope and aspect |
| `umpqua_fir_density.tres`, `umpqua_oak_density.tres`, `umpqua_grass_density.tres` | Single-output (x, z) wrappers for `VoxelInstanceGenerator.noise_graph` (2D) |
| `build_umpqua_surface.gd` | Builder: tunables, node-by-node construction, comments |
| `preview/` | Heightmap, mask and in-game screenshots (`.gdignore`, so Godot doesn't import them) |

## Function interface: `umpqua_surface.tres`

Inputs: port 0 `x`, port 1 `y`, port 2 `z` (InputX, InputY, InputZ). Wire your InputX/Y/Z straight in.

| Port | Name | Range | Meaning |
|---|---|---|---|
| 0 | `sdf` | metres | `y - height`. Negative means solid. Solid all the way down |
| 1 | `height` | about -50.8 to +260 | Surface Y at this (x, z) |
| 2 | `relief` | about -4.6 to +300 | Height above the valley floor (`height - (-46.2)`). Use it for elevation bands |
| 3 | `valley_floor` | 0 to 1 | Flat farmland or pasture next to rivers. Not set in the water |
| 4 | `river` | 0 to 1 | Wet channel (river or creek bed). 1 means below the water plane |
| 5 | `bank` | 0 to 1 | Riparian strip 0 to 45 m from the channel (alder, cottonwood, gravel) |
| 6 | `forest` | 0 to 1 | Douglas-fir potential **without aspect**: rises with relief, ridge zones and draws, plus patchiness |
| 7 | `rock` | 0 to 1 | Exposed crests in the ridge zones (rare, never near spawn) |
| 8 | `draw` | 0 to 1 | Creek-draw bottoms in hill country (forested gullies) |
| 9 | `entrance` | 0 to 1 | Suggested hive-entrance sites: draw bottoms on hill flanks, 6 to 70 m above the floor |
| 10 | `d_river` | metres | Approximate distance to the river or creek centreline |

All outputs depend only on (x, z), except `sdf`.

**Slope and aspect** come from the mesh normal in the shader. In Godot, -Z is north, so a slope
faces north when `normal.z < 0`. A good shader rule is
`fir = forest_mask * smoothstep(-0.1, 0.35, -N.z) + ridgetop`, and grass otherwise. The CPU or instancer
version of exactly this rule is in `umpqua_vegetation_2d.tres` (mean fir is 0.75 on north-facing
slopes and 0.18 on south-facing slopes). I didn't put the finite-difference aspect into the
per-voxel surface function, because it would triple the cost.

### Embedding it in your final generator

```gdscript
var surf := load("res://features/terrain/umpqua_surface.tres")
var m := final_gen.get_main_function()
var fn := m.create_function_node(surf, Vector2(0, 0))
m.set_node_default_inputs_autoconnect(fn, false)
m.add_connection(input_x, 0, fn, 0)
m.add_connection(input_y, 0, fn, 1)
m.add_connection(input_z, 0, fn, 2)
# fn port 0 = surface sdf, port 1 = height, port 3 = valley_floor ... (table above)
# e.g. final_sdf = max(surface_sdf, -hive_cavity_sdf)   (carving)
```

In GDScript, `m.get_node_output_index(fn, "forest")` also works by name.

**Material channel suggestion** (your shader, your call): river bed or bank -> gravel or sand,
valley_floor -> pasture, `forest > 0.5` -> fir duff (shader adds the aspect term), rock -> rock,
everything else -> dry oak-savanna grass. Below about -52, everything is your hive.

## Guarantees for the hive

- **The crust is solid everywhere below y = -50.8.** The lowest surface point is a river bed at
  -50.8. All dry land is at least -46.5. So y -60 to -99 is solid rock unless you carve it.
- I don't carve any entrances. `entrance` (port 9) marks good spots: creek-draw bottoms in the hills,
  away from the valley floors and the water.
- No GDScript, no 3D noise: everything is 2D noise in x and z.

## Water plan

- **One global water plane at y = -48.0** (the `WATER_Y` constant). Every channel is carved below it,
  and all other ground is above -46.5, so water only appears in the channels.
  - Rivers are 18 to 26 m wide, with beds at -50.8 (2.8 m deep). They meander across the floodplain.
  - Where a river is "off" (macro noise), it narrows to a creek about 5 m wide with its bed at
    about -48.3 (0.3 m of water). Every valley keeps a continuous watercourse.
  - Water covers about 1.4% of the land.
- Implementation: a large PlaneMesh (for example 4 km x 4 km) with `native/water.gdshader`. Keep it
  at y = -48 and snap its x, z to the camera every frame.
- **Caveat for tunnels:** any shaft from the surface to the hive crosses y = -48, and an
  always-visible plane would show as a sheet across the tunnel. Fix: hide the plane while the
  drone is below the local surface. Do this when `drone.y < height(x, z) - 2`, or just reuse your
  "in hive" state. Also start entrance tunnels in hill flanks (the `entrance` mask), not on the
  valley floor.

## Spawn

Keep the spawn node where it is: **(-13.47, -44.20, 43.17)**. Nothing in `world.tscn` needs to move.
- The ground under the pad is flattened to **y = -45.90** (pad top is -45.07). Height range is
  0.00 m within a 20 m radius and 2.4 m within 40 m.
- The setting is a valley floor beside a meandering river. The river channel is 52 to 60 m west
  and north-west. Hills rise from 180 m east (to +140 m) and from about 330 m west.
- Big ridge zones are suppressed within 700 m of spawn and fully allowed beyond 1.4 km.
- The world offset (`OFFSET_X/Z` in the builder) chooses which valley spawn lands in. The spawn
  flatten and ridge suppression use world coordinates.

## Performance

Measured with headless `generate_block()` on a 32^3 VoxelBuffer: 600 random blocks within
±1.3 km, best of 3. Other agents were loading the machine, so treat absolute numbers loosely and
compare the ratios.

| Generator | all-y blocks (-192..288), lod0 | surface band (-96..64), lod0 | surface band, lod2 |
|---|---|---|---|
| current `VoxelGeneratorGraph_rspfa` | 6.99 ms | 7.21 ms | 8.01 ms |
| `umpqua_surface_generator.tres` | 2.75 ms | 3.76 ms | 2.34 ms |
| `umpqua_surface_inline_generator.tres` | 2.49 ms | 3.62 ms | 2.49 ms |

So the surface costs about **0.4 to 0.5x** the current graph. You have about 1x of budget left for the hive.

Two findings that matter for you:
1. **XZ caching does not take effect in this build.** Even `y - noise2d(x, z)` scales linearly with
   voxel count (32x1x32 costs 1/32 of 32x32x32). Every node, 2D ones included, runs per voxel.
2. **FastNoise2 nodes (`FastNoise2_2D/3D`, AVX2) are about 3 to 4x cheaper per voxel than
   `FastNoise2D` with `ZN_FastNoiseLite`.** Measured: fbm3 584 vs 1806 us/block, cellular 417 vs
   1640 us/block. The surface uses only FastNoise2. Domain warps use pairs of FN2 noises instead of
   `FastNoiseGradient2D`. Use FastNoise2 for the hive's 3D noise too. Also structure the hive with
   min/max or clamps, so range analysis can skip 16^3 sub-blocks above the crust.

## Integration notes for the owner (not done; I didn't edit world.tscn)

Surface-only interim test: set `VoxelLodTerrain.generator` to
`res://features/terrain/umpqua_surface_generator.tres`. Then:
- Instancer items in `VoxelInstanceLibrary_tvas7` still use old absolute heights. The tree item has
  `min_height = -20`, so trees only appear on hills 26 m or more above the floor. The black_light
  item spans -56.8 to -49 (now inside solid rock or river beds). Set heights relative to -46 (the
  floor), or use `umpqua_fir_density.tres` / `umpqua_oak_density.tres` as `noise_graph`
  (Dimension 2D). I didn't test those in a running instancer, so check that the instancer accepts a
  function with inputs (x, z) and one CustomOutput.
- For the 300 m views I used `view_distance = 3000` and `lod_count = 7`, so the far hills show.
