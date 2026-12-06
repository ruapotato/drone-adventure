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
	var h_river = gmix(h_land, RIVER_BED_Y, river)

	# --- Spawn pad: flatten a 22 m disc, blend out by 60 m.
	# (Clamp to SPAWN_Y +- k rather than Mix: Mix with t == 1 trips an interval-rounding
	# error in the range analysis.)
	var k = mul(sstep(d_spawn, 22.0, 60.0), 300.0)
	var height = N("Clamp", [h_river, sub(SPAWN_Y, k), add(SPAWN_Y, k)])

	var sdf = sub(Y, height)
	var o_sdf = N("OutputSDF", [sdf])

	# ---- Masks ---------------------------------------------------------------------
	var relief_out = sub(height, FLOOR_Y)
	# Valley floor / farmland: flat ground close to the floor level, not in the water.
	var valley_floor = mul(one_minus(sstep(relief_out, 1.8, 7.0)), one_minus(ch))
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

	F.input_definitions = [["x", "InputX"], ["y", "InputY"], ["z", "InputZ"]]
	F.output_definitions = [["sdf", "OutputSDF"], ["height", "CustomOutput"], ["relief", "CustomOutput"],
		["valley_floor", "CustomOutput"], ["river", "CustomOutput"], ["bank", "CustomOutput"],
		["forest", "CustomOutput"], ["rock", "CustomOutput"], ["draw", "CustomOutput"],
		["entrance", "CustomOutput"], ["d_river", "CustomOutput"]]
	return F

const OUTPUT_NAMES := ["sdf", "height", "relief", "valley_floor", "river", "bank", "forest", "rock",
	"draw", "entrance", "d_river"]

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
