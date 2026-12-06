# World vegetation (Douglas fir forests, oak savanna)

Files
- `vegetation_builder.gd`: builds every mesh here. Run it with
  `./godot.linuxbsd.editor.x86_64 --headless -s res://features/vegetation/vegetation_builder.gd`
- `fir_{a,b,c}_lod{0..3}.res`: procedural Douglas fir, 26 m, 32 m and 40 m tall
  (the instancer scales them by 0.7 to 1.25). The tris per LOD are about 1.4-1.9k, 330-430, 120-150 and 14.
- `fir.gdshader` / `fir_material.tres`: one alpha-scissor material for the whole tree.
  It remaps the pine atlas to dark blue-green needles and reddish-brown bark. Directional
  shadow passes draw only 45% of the needle cards (`shadow_card_fraction`).
- `oak_lod{0,1}.res`, `oak_*_material.tres`: Oregon white oak, made from `import/tree.res`
  stretched to be broad and low, with a grey trunk and olive crown.
- `fir_{a,b,c}_item.tres`, `oak_item.tres`: `VoxelInstanceLibraryMultiMeshItem`s
  (lod_index 3, trunk collision within 80 m, snap-to-generator-SDF grounding).

Density note: with `emit_mode = FacesFast`, `density` counts per unit of face area
in the LOD's own voxel units, so the real world density is `density / 4^lod_index`.
At lod 3 a fir density of 0.45 is 0.007 trees per m² before the forest mask.

## Distribution now (generator filters only; checked on the Umpqua terrain)
- Firs: all three variants share one forest mask, the same `FastNoiseLite` (seed 1907,
  frequency 0.0028, threshold 0.15, falloff 0.3). They also use max slope 38°,
  `min_height` -42 with a falloff of 8, and `noise_on_scale` 0.25. The `min_height` is
  set against the terrain's FLOOR_Y of -46.2 and keeps the valley-floor pasture and the
  water open. Above about -34, firs reach full density.
- Oaks: an independent, broader noise (seed 733, threshold -0.15) at a low density,
  with `min_height` -47.6 (out of the water) and max slope 28°. The oaks end up scattered
  across the valley floor and the open hillsides.
- Grass (near and far): `min_height` -47.6 (the water plane is at -48; all dry land is
  -46.5 or higher). Max slope 38°.
- In this build of the voxel module, a higher `noise_threshold` gives MORE instances
  (fir totals: -0.25 gave 2.6k, -0.05 gave 10k, 0.15 gave 23k). Use `vegetation_items_builder.gd -- firth=... oakth=...`.
- Not possible with these filters: aspect (north-facing firs versus south-facing oaks),
  creek draws, or lines of trees along creeks.

## Terrain masks (features/terrain/umpqua_*_density.tres): NOT working yet
I tested `VoxelInstanceGenerator.noise_graph` in a live instancer and it had no effect.
- `umpqua_fir_density.tres` at thresholds 0.35, 0.9 and 2.0 gave identical counts.
- A test graph whose output was `x + 13.47` (split at the spawn x, threshold 0, falloff
  0.01) left instances on both sides. I tried it with inputs (X, Z) and (X, Y), with a
  CustomOutput and an OutputSDF, and with 2D and 3D noise.
- The masks themselves evaluate correctly through a VoxelGeneratorGraph: fir is 0..1
  with a median of 0.15.
So either this module build ignores `noise_graph`, or it needs a setup I didn't find.
If it gets fixed, set `noise = null` and `noise_graph = umpqua_fir_density.tres` (and the
oak equivalent) in `vegetation_items_builder.gd`. Pick the threshold by measuring,
because the direction is inverted (see above). Then drop the fir `min_height`.
Another option: a GDScript pass that removes instances through
`VoxelInstancer.remove_instances_in_sphere`. That would be costly and is not recommended.
