extends SceneTree
## Builds the Umpqua Valley surface terrain as VoxelGraphFunction resources.
##
## Run headless from the project root:
##   ./godot.linuxbsd.editor.x86_64 --headless --script res://features/terrain/build_umpqua_surface.gd
##
## Writes:
##   res://features/terrain/umpqua_surface.tres            VoxelGraphFunction (x, y, z) -> sdf + masks
##   res://features/terrain/umpqua_surface_generator.tres  VoxelGeneratorGraph wrapping it (drop-in / test)
##   res://features/terrain/umpqua_surface_inline_generator.tres  same, graph inlined (no Function node)
##   res://features/terrain/umpqua_vegetation_2d.tres      VoxelGraphFunction (x, z) -> fir/grass/oak/slope/aspect
##   res://features/terrain/umpqua_{fir,oak,grass}_density.tres  single-output (x, z) wrappers
##
## Everything is in metres, world space. See features/terrain/HANDOFF.md for the interface.
##
## Shape of the land (all heights are absolute world Y):
##   * River network = edges of a domain-warped Voronoi diagram (cellular F2-F1), so rivers
##     meander, branch and join, and the distance to the nearest river is known everywhere.
##   * Flat valley floor (FLOOR_Y .. FLOOR_Y+1.6) for 70-150 m either side of a river.
##   * Rolling hills fill the Voronoi cell interiors (45-150 m relief, smooth fBm, rounded).
##   * Tributary valleys (simplex zero-lines) break up the high-relief hill blocks.
##   * Ridge zones (macro noise) add rounded fBm ridges up to +170 m, never within 700 m of spawn.
##   * Creek draws: V-notched gullies along simplex zero-lines cut ~40% into the hills.
##   * River channel carved to RIVER_BED_Y; one global water plane at WATER_Y fills it.
##   * Spawn pad area is flattened to SPAWN_Y.

const OUT_FUNC := "res://features/terrain/umpqua_surface.tres"
const OUT_GEN := "res://features/terrain/umpqua_surface_generator.tres"
const OUT_GEN_INLINE := "res://features/terrain/umpqua_surface_inline_generator.tres"
const OUT_VEG := "res://features/terrain/umpqua_vegetation_2d.tres"

# ---- Tunables -------------------------------------------------------------------------
const OFFSET_X := 2888.0        # world -> terrain-space shift; picks which valley spawn lands in
const OFFSET_Z := -2470.0
const FLOOR_Y := -46.2          # valley floor (pasture) next to rivers
const WATER_Y := -48.0          # global river water level
const RIVER_BED_Y := -50.8      # deepest point of a river channel
const SPAWN_X := -13.4749
const SPAWN_Z := 43.1669
const SPAWN_Y := -45.9          # flattened ground under the spawn pad (pad top is at -45.07)

const RIVER_CELL := 2300.0      # Voronoi cell size of the river network (m)

# ---- Sutherlin basin (features/town, 1:1 OpenStreetMap town) ---------------------------
# A flat, dry valley floor under the whole of real Sutherlin's Central Avenue (Taylor St to
# the east end). The rivers that reach it end at its edge (no water inside). Axis-aligned
# box with soft edges (blend in, full, full, blend out); w == 0 exactly outside, so the
# rest of the map (spawn, the covered bridge, the hive shafts) is unchanged bit for bit.
const BASIN_X := [-1530.0, -1330.0, 1300.0, 1500.0]
const BASIN_Z := [170.0, 250.0, 940.0, 1140.0]
const BASIN_Y := -45.9
# Keep-out discs (x, z, r_zero, r_full): the cave mouth (its hive shaft) and the vineyard.
const BASIN_KEEP := [[-500.0, 250.0, 110.0, 190.0], [384.0, 164.0, 90.0, 160.0]]
# The valley river by spawn runs into the basin's north edge. It used to shoal out there
# into a dry wedge of river bed (playtest: "the river just ends"). Within CULVERT_R
# (full, zero) of CULVERT it keeps its full depth right up to a sharp end square across
# the flow (CULVERT_DIR, downstream) at CULVERT, where features/roads/culvert.gd puts a
# concrete headwall and the pipe that carries it on under town. Everywhere else the basin
# edge is unchanged bit for bit.
const CULVERT := Vector2(-40.0, 190.0)
const CULVERT_DIR := Vector2(0.8, 0.6)
const CULVERT_R := [60.0, 90.0]

# ---- Regions (features/regions) ------------------------------------------------------
# Both live outside REGION_HOME_CLEAR of spawn: every region node sits behind a Select on
# -Z (canyon, north) or -X (coast, west), so the home valley is unchanged bit for bit.
const REGION_HOME_CLEAR := 1250.0
# North Umpqua Canyon: the valley river north of spawn runs through a basalt plateau.
const CANYON_SEL := 1440.0            # Select threshold on -Z (canyon nodes only run north of this)
const CANYON_Z := [1450.0, 1900.0, 3000.0, 3400.0]   # -Z: blend in, full, full, blend out
const CANYON_XC := -80.0
const CANYON_HALF := [650.0, 1050.0]  # |x - XC|: full, out
const CANYON_PLATEAU := 140.0         # plateau height above the valley floor (+-30 noise)
const CANYON_SLOT_Z := [2300.0, 2380.0, 2560.0, 2640.0]   # -Z: The Narrows (slot section)
const COLUMN_PERIOD := 5.0            # basalt column size (cellular cells)
const COLUMN_AMP := 2.6               # how far a column stands proud / recessed (m)
# Coast Range ridges, west.
const COAST_SEL := 1880.0             # Select threshold on -X
const COAST_X := [1900.0, 2500.0, 4200.0, 4700.0]   # -X: blend in, full, full, blend out
const COAST_ZC := 150.0
const COAST_HALF := [1300.0, 1800.0]
const COAST_CREST_X := -3050.0        # main crest line

var F: VoxelGraphFunction
var TYPES := {}
var _gx := 0.0

# ---- Tiny DSL over VoxelGraphFunction -------------------------------------------------
func _t(name: String) -> int:
	return TYPES[name]

func N(tname: String, inputs: Array = [], params: Dictionary = {}) -> Array:
	var id := F.create_node(_t(tname), Vector2(_gx, 0))
	_gx += 160.0
	F.set_node_default_inputs_autoconnect(id, false)
	for k in params:
		F.set_node_param_by_name(id, k, params[k])
	for i in inputs.size():
		var v = inputs[i]
		if v is Array:
			F.add_connection(v[0], v[1], id, i)
		else:
			F.set_node_default_input(id, i, float(v))
	return [id, 0]

func port(n: Array, p: int) -> Array:
	return [n[0], p]

func add(a, b): return N("Add", [a, b])
func sub(a, b): return N("Subtract", [a, b])
func mul(a, b): return N("Multiply", [a, b])
func mn(a, b): return N("Min", [a, b])
func mx(a, b): return N("Max", [a, b])
func absn(a): return N("Abs", [a])
func clampc(a, lo: float, hi: float): return N("ClampC", [a], {"min": lo, "max": hi})
func sstep(a, e0: float, e1: float): return N("Smoothstep", [a], {"edge0": e0, "edge1": e1})
func gremap(a, a0: float, a1: float, b0: float, b1: float):
	return N("Remap", [a], {"min0": a0, "max0": a1, "min1": b0, "max1": b1})
func gmix(a, b, t): return N("Mix", [a, b, t])
func one_minus(a): return sub(1.0, a)
func noise2(x, z, noise: FastNoise2): return N("FastNoise2_2D", [x, z], {"noise": noise})
func out(name: String, v):
	var o = N("CustomOutput", [v])
	F.set_node_name(o[0], name)

## FastNoise2 (SIMD) is ~3-4x cheaper per voxel than ZN_FastNoiseLite in this build, and
## VoxelGeneratorGraph XZ-caching is not effective here, so every node runs per voxel.
func fn2(period: float, seed: int, fractal: int = 0, octaves: int = 1, gain := 0.5) -> FastNoise2:
	var n := FastNoise2.new()
	n.noise_type = FastNoise2.TYPE_OPEN_SIMPLEX_2
	n.period = period
	n.seed = seed
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	n.fractal_gain = gain
	return n

func simplex(period: float, seed: int, octaves: int = 1, gain := 0.5) -> FastNoise2:
	return fn2(period, seed, FastNoise2.FRACTAL_FBM if octaves > 1 else FastNoise2.FRACTAL_NONE, octaves, gain)

## Voronoi edge distance: output = d0 - d1 (<= 0); -v * period ~= metres to the nearest edge.
func cellular_edges(period: float, seed: int) -> FastNoise2:
	var n := FastNoise2.new()
	n.noise_type = FastNoise2.TYPE_CELLULAR
	n.period = period
	n.seed = seed
	n.fractal_type = FastNoise2.FRACTAL_NONE
	n.cellular_distance_function = FastNoise2.CELLULAR_DISTANCE_EUCLIDEAN
	n.cellular_return_type = FastNoise2.CELLULAR_RETURN_INDEX_0_SUB_1
	n.cellular_jitter = 0.72
	return n

## Domain warp from two independent simplex fields: returns [wx, wz].
func warp2(x, z, amplitude: float, period: float, seed: int, octaves: int) -> Array:
	var dx = noise2(x, z, simplex(period, seed, octaves, 0.45))
	var dz = noise2(x, z, simplex(period, seed + 1000, octaves, 0.45))
	return [add(x, mul(dx, amplitude)), add(z, mul(dz, amplitude))]

# ---- The surface function ---------------------------------------------------------------
## inline_into: build straight into a generator's main function (no Function node, no masks).
func build_surface(inline_into: VoxelGraphFunction = null) -> VoxelGraphFunction:
	F = VoxelGraphFunction.new() if inline_into == null else inline_into
	_gx = 0.0
	var X = N("InputX")
	var Y = N("InputY")
	var Z = N("InputZ")

	# Terrain space (lets us slide the whole map to pick the spawn valley).
	var tx = add(X, OFFSET_X)
	var tz = add(Z, OFFSET_Z)

	# --- Macro fields (km scale). Two noises drive relief amount, valley width, ridge zones,
	# river presence and tributary-valley presence.
	var macro = noise2(tx, tz, simplex(3200.0, 11))
	var macro01c = clampc(gremap(macro, -0.6, 0.6, 0.0, 1.0), 0.0, 1.0)
	var m2 = noise2(tx, tz, simplex(4800.0, 23))
	var ridge_zone = sstep(m2, 0.3, 0.7)
	var river_on = sstep(m2, -0.45, -0.15)          # rivers shrink to creeks where m2 is low
	var trib_on = sstep(macro, -0.15, 0.2)          # side valleys break up high-relief country

	# --- River valleys: edges of a warped Voronoi diagram -> connected, branching network.
	# Large warp bends the network; a small warp makes the channel meander across its floor.
	var wr = warp2(tx, tz, 260.0, 2600.0, 5, 2)
	var wm = warp2(wr[0], wr[1], 38.0, 380.0, 19, 1)
	var cell_r = noise2(wm[0], wm[1], cellular_edges(RIVER_CELL, 7))
	var d_river = mul(cell_r, -RIVER_CELL)     # metres to the river centreline (approx.)
	var d_valley = d_river

	# Floodplain half-width varies 70..150 m (wider where relief is low).
	var vw = gremap(macro01c, 0.0, 1.0, 150.0, 70.0)
	var vt = N("Divide", [sub(d_valley, vw), 330.0])
	var valley_rise = sstep(vt, 0.0, 1.0)          # 0 on the valley floor, 1 on hill country

	# --- Tributary valleys: flat-floored side valleys along curvy zero-lines of simplex noise.
	var trib_n = noise2(wr[0], wr[1], simplex(1100.0, 43))
	var trib_rise = gmix(0.3, 1.0, sstep(absn(trib_n), 0.02, 0.5))
	var valley_all = mul(valley_rise, gmix(1.0, trib_rise, trib_on))

	# --- Rolling hills (cell interiors).
	var hill_n = noise2(tx, tz, simplex(720.0, 3, 3, 0.45))
	var hill_shape = sstep(hill_n, -0.95, 0.55)
	var relief_amp = gremap(macro01c, 0.0, 1.0, 45.0, 150.0)
	var hills = mul(relief_amp, hill_shape)

	# --- Ridges toward the "Cascades / Coast Range" edges of a region: rounded, forested,
	# rougher than the foothills. Kept >= 700 m (fully >= 1.4 km) away from spawn.
	var ridge_n = noise2(tx, tz, simplex(1200.0, 41, 3, 0.5))
	var ridge_shape = sstep(ridge_n, -0.25, 0.7)
	var d_spawn = N("Distance2D", [X, Z, SPAWN_X, SPAWN_Z])
	var spawn_far = sstep(d_spawn, 700.0, 1400.0)
	var ridge_w = mul(ridge_zone, spawn_far)
	var ridges = mul(mul(ridge_shape, 170.0), ridge_w)

	# --- Creek draws: V-notched gullies along curvy zero-lines of simplex noise.
	var creek_n = noise2(wr[0], wr[1], simplex(900.0, 13))
	var creek_keep = sstep(absn(creek_n), 0.03, 0.34)   # 0 in the draw bottom, 1 away from it
	var creek_cut = gmix(0.62, 1.0, creek_keep)

	# Hill-country height above the valley floor.
	var upland = mul(mul(add(hills, ridges), valley_all), creek_cut)

	# --- Small undulation: pasture swales on the floor, lumps on the hills.
	var micro_n = noise2(tx, tz, simplex(70.0, 17))
	var micro_amp = add(0.3, mul(valley_all, 1.4))
	var micro = mul(micro_n, micro_amp)

	# Floor rises very gently away from the river (alluvial benches) 0..1.6 m.
	var bench = mul(sstep(d_valley, 25.0, 140.0), 1.6)

	var relief = add(upland, add(bench, micro))     # metres above FLOOR_Y
	var h_land = add(relief, FLOOR_Y)

	# --- River channel: ~18-26 m wide trough down to RIVER_BED_Y where the river is "on".
	# Where the river is "off" it shrinks to a creek (5 m wide, ~0.3 m of water), so every
	# valley floor keeps a continuous watercourse.
	var ch_river = one_minus(sstep(d_river, 6.0, 16.0))
	var ch_creek = one_minus(sstep(d_river, 1.5, 5.0))
	var ch = gmix(ch_creek, ch_river, river_on)
	var depth = gmix(0.45, 1.0, river_on)
	var river = mul(ch, depth)

	# --- Sutherlin basin: blend the land to a flat floor, drop the river channel inside
	# (gone where w > 1/3), and push d_river far where no water can show (w > 0.2).
	var bw = mul(_band(X, BASIN_X[0], BASIN_X[1], BASIN_X[2], BASIN_X[3]),
		_band(Z, BASIN_Z[0], BASIN_Z[1], BASIN_Z[2], BASIN_Z[3]))
	for kd in BASIN_KEEP:
		bw = mul(bw, sstep(N("Distance2D", [X, Z, kd[0], kd[1]]), kd[2], kd[3]))
	var b_h = add(BASIN_Y, mul(micro_n, 0.3))
	h_land = add(h_land, mul(bw, sub(b_h, h_land)))
	var b_dry = clampc(mul(bw, 3.0), 0.0, 1.0)
	var c_m = one_minus(sstep(N("Distance2D", [X, Z, CULVERT.x, CULVERT.y]), CULVERT_R[0], CULVERT_R[1]))
	var c_along = add(mul(add(X, -CULVERT.x), CULVERT_DIR.x), mul(add(Z, -CULVERT.y), CULVERT_DIR.y))
	b_dry = gmix(b_dry, sstep(c_along, 0.0, 2.5), c_m)
	river = mul(river, one_minus(b_dry))
	ch = mul(ch, one_minus(b_dry))
	d_river = add(d_river, mul(sstep(b_dry, 0.6, 1.0), 3000.0))
	_basin_w = bw

	var h_river = gmix(h_land, RIVER_BED_Y, river)

	# --- Regions beyond the home valley (features/regions). Each is a Select on
	# a plain coordinate, so blocks outside a region's box never evaluate its
	# nodes (range analysis picks one branch per block) and the home valley is
	# bit-for-bit the old terrain. See _canyon_branch / _coast_branch.
	var base = {"X": X, "Y": Y, "Z": Z, "tx": tx, "tz": tz, "d_river": d_river, "relief": relief,
		"h_land": h_land, "river_on": river_on, "ch_creek": ch_creek, "micro": micro, "river": river,
		"ch": ch, "h_river": h_river}
	var cn = _canyon_branch(base)
	var cw = _coast_branch(base)
	h_river = _region_sel(h_river, cn.height, cw.height)
	var ch_sel = _region_sel(ch, cn.ch, ch)

	# --- Spawn pad: flatten a 22 m disc, blend out by 60 m.
	# (Clamp to SPAWN_Y +- k rather than Mix: Mix with t == 1 trips an interval-rounding
	# error in the range analysis.)
	var k = mul(sstep(d_spawn, 22.0, 60.0), 300.0)
	# (The 300 m cap used to clip every peak at y = 254; beyond 200 m it is lifted.
	# Below 60 m the extra term is exactly 0, so the pad blend is unchanged.)
	k = add(k, mul(sstep(d_spawn, 60.0, 200.0), 2000.0))
	var height = N("Clamp", [h_river, sub(SPAWN_Y, k), add(SPAWN_Y, k)])

	var sdf = sub(Y, height)
	# Canyon 3D rock (natural arch, Narrows roof, undercut grotto): Selects by distance.
	sdf = _region_sel(sdf, _canyon_sdf3d(sdf, base, cn), sdf)
	var o_sdf = N("OutputSDF", [sdf])

	# ---- Masks ---------------------------------------------------------------------
	var relief_out = sub(height, FLOOR_Y)
	# Valley floor / farmland: flat ground close to the floor level, not in the water.
	var valley_floor = mul(one_minus(sstep(relief_out, 1.8, 7.0)), one_minus(ch_sel))
	# Riparian strip along rivers (alders, cottonwoods, gravel bars).
	var bank = mul(one_minus(sstep(d_river, 14.0, 45.0)), one_minus(ch))
	bank = mul(bank, gmix(0.4, 1.0, river_on))
	# Creek draw bottoms in hill country (forested gullies, good hive entrances).
	var draw = mul(one_minus(creek_keep), sstep(relief_out, 6.0, 20.0))
	# Douglas-fir potential WITHOUT aspect: rises with height above the valley, ridge zones
	# and draws are forested, plus patchiness. Multiply by a north-facing term from the
	# surface normal (shader) or use umpqua_vegetation_2d.tres which includes aspect.
	var patch = noise2(tx, tz, simplex(260.0, 29, 2))
	var forest = add(mul(sstep(relief_out, 6.0, 55.0), 0.7), mul(ridge_w, 0.35))
	forest = add(forest, mul(draw, 0.45))
	forest = add(forest, mul(patch, 0.3))
	forest = clampc(mul(forest, one_minus(valley_floor)), 0.0, 1.0)
	# Rock: crests of the ridge zones.
	var rock = mul(mul(sstep(ridge_n, 0.45, 0.8), ridge_w), sstep(relief_out, 60.0, 140.0))
	# Hive entrance candidates: draw bottoms on hill flanks, 8..70 m above the floor.
	var entrance = mul(draw, one_minus(sstep(relief_out, 60.0, 80.0)))
	# Regions: gravel canyon floors, rock walls / summits, clear-cut patches.
	bank = _region_sel(bank, mx(bank, cn.bank), bank)
	rock = _region_sel(rock, mx(rock, cn.rock), mx(rock, cw.rock))
	forest = _region_sel(forest, mul(forest, one_minus(cn.bank)), mul(forest, one_minus(cw.clearcut)))
	var clearcut = _region_sel(0.0, 0.0, cw.clearcut)
	var canyon_m = _region_sel(0.0, cn.mask, 0.0)
	var coast_m = _region_sel(0.0, 0.0, cw.mask)

	if inline_into != null:
		return F
	out("height", height)
	out("relief", relief_out)
	out("valley_floor", valley_floor)
	out("river", ch)
	out("bank", bank)
	out("forest", forest)
	out("rock", rock)
	out("draw", draw)
	out("entrance", entrance)
	out("d_river", d_river)
	out("canyon", canyon_m)
	out("coast", coast_m)
	out("clearcut", clearcut)
	out("basin", _basin_w)

	F.input_definitions = [["x", "InputX"], ["y", "InputY"], ["z", "InputZ"]]
	F.output_definitions = [["sdf", "OutputSDF"], ["height", "CustomOutput"], ["relief", "CustomOutput"],
		["valley_floor", "CustomOutput"], ["river", "CustomOutput"], ["bank", "CustomOutput"],
		["forest", "CustomOutput"], ["rock", "CustomOutput"], ["draw", "CustomOutput"],
		["entrance", "CustomOutput"], ["d_river", "CustomOutput"], ["canyon", "CustomOutput"],
		["coast", "CustomOutput"], ["clearcut", "CustomOutput"], ["basin", "CustomOutput"]]
	return F


# ---- Regions ----------------------------------------------------------------------------
## Picks the home value, the canyon value or the coast value by plain coordinates.
## (Select: a when t < threshold.) Outside the canyon box cn == home exactly anyway,
## the Select just means those blocks never run the canyon nodes.
func _region_sel(home, canyon, coast):
	var Z = _region_inputs.Z
	var X = _region_inputs.X
	var nz = mul(Z, -1.0)
	var nx = mul(X, -1.0)
	var v = home
	if not (canyon is float and home is float and canyon == home):
		v = N("Select", [home, canyon, nz], {"threshold": CANYON_SEL})
	if not (coast is float and home is float and coast == home):
		v = N("Select", [v, coast, nx], {"threshold": COAST_SEL})
	return v

var _region_inputs := {}
var _basin_w = 0.0

func _band(v, a: float, b: float, c: float, d: float):
	return mul(sstep(v, a, b), one_minus(sstep(v, c, d)))

## North Umpqua Canyon. Returns {height, ch, bank, rock, mask} (nodes).
func _canyon_branch(b: Dictionary) -> Dictionary:
	_region_inputs = b
	var X = b.X
	var Z = b.Z
	var nz = mul(Z, -1.0)
	var mask = mul(_band(nz, CANYON_Z[0], CANYON_Z[1], CANYON_Z[2], CANYON_Z[3]),
		one_minus(sstep(absn(add(X, -CANYON_XC)), CANYON_HALF[0], CANYON_HALF[1])))
	var slot = mul(_band(nz, CANYON_SLOT_Z[0], CANYON_SLOT_Z[1], CANYON_SLOT_Z[2], CANYON_SLOT_Z[3]), mask)
	# Plateau of stacked basalt flows: noisy height, partly terraced into 12 m steps.
	var pn = noise2(b.tx, b.tz, simplex(700.0, 61, 2))
	var pn01 = clampc(gremap(pn, -0.7, 0.7, 0.0, 1.0), 0.0, 1.0)
	var plat = add(CANYON_PLATEAU - 30.0, mul(pn01, 60.0))
	plat = gmix(plat, N("Stepify", [plat, 12.0]), 0.65)
	# Columnar jointing: each hex-ish cell moves the wall in or out a little,
	# so the cliffs break into vertical columns.
	var colnoise = FastNoise2.new()
	colnoise.noise_type = FastNoise2.TYPE_CELLULAR_VALUE
	colnoise.period = COLUMN_PERIOD
	colnoise.seed = 5150
	colnoise.fractal_type = FastNoise2.FRACTAL_NONE
	colnoise.cellular_distance_function = FastNoise2.CELLULAR_DISTANCE_EUCLIDEAN
	colnoise.cellular_jitter = 0.35
	var colv = noise2(X, Z, colnoise)
	var wn = noise2(b.tx, b.tz, simplex(340.0, 67))
	var wn01 = clampc(gremap(wn, -0.6, 0.6, 0.0, 1.0), 0.0, 1.0)
	var w0 = gmix(add(26.0, mul(wn01, 14.0)), 9.0, slot)              # floor half-width
	var dd = sub(add(b.d_river, mul(colv, COLUMN_AMP)), w0)             # metres from the wall foot
	var bench_rel = mul(plat, gmix(gmix(0.35, 0.55, pn01), 1.0, slot))
	var bench_w = gmix(add(6.0, mul(one_minus(wn01), 22.0)), 0.0, slot)
	var lower = mul(sstep(dd, 0.0, 6.0), bench_rel)
	var upper = mul(sstep(sub(dd, bench_w), 6.0, 14.0), sub(plat, bench_rel))
	var talus = mul(clampc(N("Divide", [sub(dd, 6.0), add(bench_w, 0.5)]), 0.0, 1.0), 3.0)   # scree ramp on the bench
	var c_rel = add(add(0.6, lower), add(upper, mul(talus, sstep(dd, 6.0, 7.0))))
	c_rel = add(c_rel, mul(b.micro, sstep(dd, 10.0, 30.0)))
	var h_c = add(c_rel, FLOOR_Y)
	var h_mix = gmix(b.h_land, h_c, mask)
	# Always a full river in the canyon, narrower in the slot.
	var ron = gmix(b.river_on, 1.0, mask)
	var k = gmix(1.0, 0.45, slot)
	var dk = N("Divide", [b.d_river, k])
	var ch_r = one_minus(sstep(dk, 6.0, 16.0))
	var ch = gmix(b.ch_creek, ch_r, ron)
	var river = mul(ch, gmix(0.45, 1.0, ron))
	var height = gmix(h_mix, RIVER_BED_Y, river)
	var on_floor = mul(one_minus(sstep(dd, 0.0, 1.5)), mask)
	var bank = mul(on_floor, one_minus(ch))
	var rock = mul(mask, mul(sstep(dd, 1.0, 3.0), one_minus(sstep(sub(dd, bench_w), 14.0, 22.0))))
	return {"height": height, "ch": ch, "bank": bank, "rock": rock, "mask": mask, "slot": slot, "dd": dd,
		"plat": plat}

## Coast Range ridges. Returns {height, rock, clearcut, mask}.
func _coast_branch(b: Dictionary) -> Dictionary:
	var X = b.X
	var Z = b.Z
	var nx = mul(X, -1.0)
	var mask = mul(_band(nx, COAST_X[0], COAST_X[1], COAST_X[2], COAST_X[3]),
		one_minus(sstep(absn(add(Z, -COAST_ZC)), COAST_HALF[0], COAST_HALF[1])))
	# Ridges run roughly north-south: sample the noise with z squashed. The crest
	# is rounded (1 - sqrt(n^2 + 0.12^2), not a knife edge) and the flanks stay under ~35 degrees
	# on average, so the slopes keep their Douglas fir (the fir items stop at 38).
	var zs = mul(b.tz, 0.42)
	var n_r = noise2(b.tx, zs, simplex(1450.0, 71, 3, 0.42))
	var ridge = one_minus(N("Sqrt", [add(mul(n_r, n_r), 0.0144)]))   # ~1 - |n|, rounded over the crest
	var r2 = mul(ridge, ridge)
	var crest_env = one_minus(sstep(absn(add(X, -COAST_CREST_X)), 250.0, 1400.0))
	# Saddles: low gaps along the crest (vary slowly along it).
	var sad = sstep(noise2(mul(b.tx, 0.3), b.tz, simplex(800.0, 73)), -0.05, 0.85)
	var main = mul(add(150.0, mul(r2, 230.0)), one_minus(mul(sad, 0.36)))
	var shoulders = add(45.0, mul(r2, 120.0))
	var mtn = gmix(shoulders, main, crest_env)
	# Rib lines and gullies on the flanks.
	var rib = one_minus(absn(noise2(b.tx, b.tz, simplex(300.0, 79))))
	mtn = add(mtn, mul(mul(rib, rib), 10.0))
	# Rivers keep their valleys through the range.
	mtn = mul(mtn, sstep(b.d_river, 45.0, 380.0))
	var rel_w = mx(b.relief, add(mtn, b.micro))
	var h_w = gmix(b.h_land, add(rel_w, FLOOR_Y), mask)
	var height = gmix(h_w, RIVER_BED_Y, b.river)
	# Clear-cuts: square ownership sections (cellular value, no jitter = a grid).
	var cc = FastNoise2.new()
	cc.noise_type = FastNoise2.TYPE_CELLULAR_VALUE
	cc.period = 260.0
	cc.seed = 8181
	cc.fractal_type = FastNoise2.FRACTAL_NONE
	cc.cellular_distance_function = FastNoise2.CELLULAR_DISTANCE_EUCLIDEAN
	cc.cellular_jitter = 0.0
	var cv = noise2(X, Z, cc)
	var rel_m = mul(rel_w, mask)
	var clearcut = mul(mul(sstep(cv, 0.3, 0.36), mask), _band(rel_m, 45.0, 70.0, 330.0, 370.0))
	var rock = mul(mask, sstep(rel_m, 330.0, 385.0))
	return {"height": height, "rock": rock, "clearcut": clearcut, "mask": mask}

## Canyon 3D rock on top of the heightfield (positions in features/regions/region_data.gd):
## the Rock Bridge arch, the Narrows roof slab and the grotto behind the lower fall. Each sits
## behind a Select on the x/z distance to it, so only blocks near it pay for it.
func _canyon_sdf3d(sdf, b: Dictionary, _cn: Dictionary):
	var RD = load("res://features/regions/region_data.gd")
	var X = b.X
	var Y = b.Y
	var Z = b.Z
	# Arch: torus around the z axis, cut below ARCH_CUT_Y.
	var ac: Vector3 = RD.ARCH_C
	var px = add(X, -ac.x)
	var py = add(Y, -ac.y)
	var pz = mul(add(Z, -ac.z), 1.0 / RD.ARCH_ZSTRETCH)
	var ring = add(N("Distance2D", [px, py, 0.0, 0.0]), -RD.ARCH_R)
	var torus = add(N("Distance2D", [ring, pz, 0.0, 0.0]), -RD.ARCH_T)
	var arch = mx(torus, sub(RD.ARCH_CUT_Y, Y))
	var d_arch = N("Distance2D", [X, Z, ac.x, ac.z])
	sdf = N("Select", [mn(sdf, arch), sdf, d_arch], {"threshold": RD.ARCH_R + RD.ARCH_T * RD.ARCH_ZSTRETCH + 12.0})
	# Roof slab over the slot.
	var rc: Vector3 = RD.ROOF_C
	var rh: Vector3 = RD.ROOF_HALF
	var roof = mx(mx(add(absn(add(X, -rc.x)), -rh.x), add(absn(add(Z, -rc.z)), -rh.z)), add(absn(add(Y, -rc.y)), -rh.y))
	var d_roof = N("Distance2D", [X, Z, rc.x, rc.z])
	sdf = N("Select", [mn(sdf, roof), sdf, d_roof], {"threshold": Vector2(rh.x, rh.z).length() + 10.0})
	# Grotto.
	var gc: Vector3 = RD.GROTTO_C
	var gr: Vector3 = RD.GROTTO_R
	var q = N("Distance3D", [mul(add(X, -gc.x), 1.0 / gr.x), mul(add(Y, -gc.y), 1.0 / gr.y), mul(add(Z, -gc.z), 1.0 / gr.z), 0.0, 0.0, 0.0])
	var ell = mul(add(q, -1.0), min(gr.x, min(gr.y, gr.z)))
	var cav = mx(ell, sub(RD.GROTTO_FLOOR_Y, Y))
	var d_g = N("Distance2D", [X, Z, gc.x, gc.z])
	sdf = N("Select", [mx(sdf, mul(cav, -1.0)), sdf, d_g], {"threshold": max(gr.x, gr.z) + 10.0})
	return sdf

const OUTPUT_NAMES := ["sdf", "height", "relief", "valley_floor", "river", "bank", "forest", "rock",
	"draw", "entrance", "d_river", "canyon", "coast", "clearcut", "basin"]

# ---- Vegetation helper: (x, z) -> slope, aspect, forest/grass densities ---------------
# Calls the surface function at 3 points (finite differences, 4 m) for slope and aspect.
# Intended for VoxelInstanceGenerator.noise_graph (2D) and for CPU-side queries.
func build_vegetation(surface: VoxelGraphFunction) -> VoxelGraphFunction:
	F = VoxelGraphFunction.new()
	_gx = 0.0
	var X = N("InputX")
	var Z = N("InputZ")
	var H := 4.0
	var s0 = _call_surface(surface, X, Z)
	var s1 = _call_surface(surface, add(X, H), Z)
	var s2 = _call_surface(surface, X, add(Z, H))
	var h0 = port(s0, OUTPUT_NAMES.find("height"))
	var dhdx = N("Divide", [sub(port(s1, OUTPUT_NAMES.find("height")), h0), H])
	var dhdz = N("Divide", [sub(port(s2, OUTPUT_NAMES.find("height")), h0), H])
	var grad = N("Sqrt", [add(mul(dhdx, dhdx), mul(dhdz, dhdz))])   # tan(slope)
	# Godot: -Z is north. Ground facing north rises toward +Z, i.e. dh/dz > 0.
	# north = cos(aspect from north) in [-1, 1] (1 = faces due north, -1 = due south).
	var north = N("Divide", [dhdz, add(grad, 0.0001)])
	# Steepness weight: aspect only matters on real slopes (> ~4 degrees).
	var sloped = sstep(grad, 0.05, 0.25)
	var north_w = mul(north, sloped)                       # -1..1
	var forest_base = port(s0, OUTPUT_NAMES.find("forest"))
	var valley = port(s0, OUTPUT_NAMES.find("valley_floor"))
	var river = port(s0, OUTPUT_NAMES.find("river"))
	var relief = port(s0, OUTPUT_NAMES.find("relief"))
	# Douglas fir: north slopes and ridgetops (high relief), plus the aspect-free base mask.
	var ridgetop = sstep(relief, 70.0, 130.0)
	var fir = add(forest_base, add(mul(north_w, 0.55), mul(ridgetop, 0.3)))
	fir = clampc(sub(fir, 0.15), 0.0, 1.0)
	fir = mul(fir, one_minus(sstep(grad, 1.0, 1.6)))      # bare on > ~50 degree faces
	# Oak savanna / grass: south-facing slopes and valley floors, where fir is not.
	var south = clampc(mul(north_w, -1.0), 0.0, 1.0)
	var grass = clampc(add(mul(one_minus(fir), 0.7), add(mul(south, 0.3), mul(valley, 0.3))), 0.0, 1.0)
	grass = mul(grass, one_minus(river))
	# Oaks: scattered on grassy south slopes and the edges of the valley floor.
	var oak = mul(mul(south, 0.8), one_minus(fir))
	oak = clampc(add(oak, mul(port(s0, OUTPUT_NAMES.find("bank")), 0.5)), 0.0, 1.0)
	var o_fir = N("CustomOutput", [fir]); F.set_node_name(o_fir[0], "fir")
	var o_grass = N("CustomOutput", [grass]); F.set_node_name(o_grass[0], "grass")
	var o_oak = N("CustomOutput", [oak]); F.set_node_name(o_oak[0], "oak")
	var o_slope = N("CustomOutput", [grad]); F.set_node_name(o_slope[0], "slope_tan")
	var o_north = N("CustomOutput", [north]); F.set_node_name(o_north[0], "north")
	var o_h = N("CustomOutput", [h0]); F.set_node_name(o_h[0], "height")
	F.input_definitions = [["x", "InputX"], ["z", "InputZ"]]
	F.output_definitions = [["fir", "CustomOutput"], ["grass", "CustomOutput"], ["oak", "CustomOutput"],
		["slope_tan", "CustomOutput"], ["north", "CustomOutput"], ["height", "CustomOutput"]]
	return F

## (x, z) -> one density, for VoxelInstanceGenerator.noise_graph (Dimension 2D).
func build_single_output(veg: VoxelGraphFunction, out_index: int, name: String) -> VoxelGraphFunction:
	F = VoxelGraphFunction.new()
	_gx = 0.0
	var X = N("InputX")
	var Z = N("InputZ")
	var id := F.create_function_node(veg, Vector2(300, 0))
	F.set_node_default_inputs_autoconnect(id, false)
	F.add_connection(X[0], 0, id, 0)
	F.add_connection(Z[0], 0, id, 1)
	var o = N("CustomOutput", [[id, out_index]])
	F.set_node_name(o[0], name)
	F.input_definitions = [["x", "InputX"], ["z", "InputZ"]]
	F.output_definitions = [[name, "CustomOutput"]]
	return F

func _call_surface(surface: VoxelGraphFunction, x, z) -> Array:
	var id := F.create_function_node(surface, Vector2(_gx, 300))
	_gx += 160.0
	F.set_node_default_inputs_autoconnect(id, false)
	F.add_connection(x[0], x[1], id, 0)
	F.set_node_default_input(id, 1, 0.0)
	F.add_connection(z[0], z[1], id, 2)
	return [id, 0]

# ---- Standalone generator (InputX/Y/Z -> surface -> OutputSDF) -------------------------
static func make_generator(surface: VoxelGraphFunction, output_name: String = "sdf") -> VoxelGeneratorGraph:
	var g := VoxelGeneratorGraph.new()
	var m := g.get_main_function()
	var fn := m.create_function_node(surface, Vector2(200, 0))
	m.set_node_default_inputs_autoconnect(fn, false)
	var ix := m.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2(0, 0))
	var iy := m.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2(0, 80))
	var iz := m.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2(0, 160))
	m.add_connection(ix, 0, fn, 0)
	m.add_connection(iy, 0, fn, 1)
	m.add_connection(iz, 0, fn, 2)
	var o := m.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2(500, 0))
	m.add_connection(fn, OUTPUT_NAMES.find(output_name), o, 0)
	g.use_xz_caching = true
	return g

func _init():
	var tmp := VoxelGraphFunction.new()
	for i in tmp.get_node_type_count():
		TYPES[tmp.get_node_type_info(i).name] = i
	var surface := build_surface()
	var err := ResourceSaver.save(surface, OUT_FUNC)
	print("save surface: ", error_string(err))
	surface = load(OUT_FUNC)
	var gen := make_generator(surface)
	var res: Dictionary = gen.compile()
	print("compile generator: ", res)
	err = ResourceSaver.save(gen, OUT_GEN)
	print("save generator: ", error_string(err))
	var gi := VoxelGeneratorGraph.new()
	build_surface(gi.get_main_function())
	gi.use_xz_caching = true
	print("compile inline generator: ", gi.compile())
	err = ResourceSaver.save(gi, OUT_GEN_INLINE)
	print("save inline generator: ", error_string(err))
	var veg := build_vegetation(surface)
	err = ResourceSaver.save(veg, OUT_VEG)
	print("save vegetation: ", error_string(err))
	veg = load(OUT_VEG)
	for i in 3:
		var nm: String = ["fir", "oak", "grass"][i]
		var w := build_single_output(veg, i, nm)
		err = ResourceSaver.save(w, "res://features/terrain/umpqua_%s_density.tres" % nm)
		print("save %s density: " % nm, error_string(err))
	quit()
