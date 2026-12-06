extends RefCounted
## Builds the ONE merged terrain generator (a VoxelGeneratorGraph):
##
##   y >= -60     the surface piece (a swappable VoxelGraphFunction: x,y,z ->
##                "sdf", plus optional masks "valley_floor", "forest", "rock",
##                "bank", "river" - features/terrain/umpqua_surface.tres)
##   -60 .. -100  solid crust (only the entrance shafts cross it)
##   y <  -100    solid rock with the hive carved into it (hive_layout.gd):
##                chambers, tunnels, honeycomb wall pockets, a wobble, and
##                glowing crystal veins that stand a little proud of the walls
##
## plus a per-voxel material channel (single texture index, read by
## hive_terrain.gdshader through VoxelMesherTransvoxel TEXTURES_SINGLE_S4):
const TEX_GRASS := 0     # surface: pasture on the valley floors
const TEX_FOREST := 1    # surface: Douglas-fir duff (the shader adds the north-aspect rule)
const TEX_ROCK := 2      # surface: exposed rock
const TEX_RIVER := 3     # surface: river bed / bank gravel
const TEX_CRUST := 4     # deep earth (shaft walls through the crust)
const TEX_HIVE := 5      # hive chitin / flesh
const TEX_VEIN := 6      # emissive crystal vein
const TEX_DRY := 7       # surface: dry oak-savanna grass (everything else on top)
##
## Speed: the graph is split three ways with Select nodes, which the voxel
## module evaluates per block from value ranges, so a block only runs the
## branch it is in: surface blocks never touch the hive maths, hive blocks
## never touch the surface noise, and the hive's chambers/tunnels are split
## further by a small BSP of Selects on X / Z so each block only measures
## distance to the few cavities near it. Blocks entirely inside rock or air
## are skipped by the generator's SDF clipping.
##
## Run features/hive/bake_hive_terrain.gd (headless) to rebuild
## features/hive/hive_terrain_generator.tres after changing the layout or the
## surface piece.

const Layout = preload("res://features/hive/hive_layout.gd")

# Wall detail (metres).
const HONEYCOMB_PERIOD := 3.6      # hex-ish cell size of the wall pockets
const HONEYCOMB_DEPTH := 1.3       # how deep the pockets are carved
const WOBBLE_PERIOD := 22.0
const WOBBLE_AMP := 0.55
# Crystal veins: thin sheets of noise where |n| < VEIN_WIDTH, standing
# VEIN_PROUD metres out of the wall.
const VEIN_PERIOD := 40.0
const VEIN_WIDTH := 0.03
const VEIN_SCALE := 14.0
const VEIN_PROUD := 0.0
# BSP
const BSP_LEAF := 5
const BSP_MARGIN := 8.0

var f: VoxelGraphFunction
var X
var Y
var Z


## surface: a VoxelGraphFunction with inputs x, y, z and output "sdf" (and
## optional masks). Returns the generator graph, compiled.
func build(surface: VoxelGraphFunction) -> VoxelGeneratorGraph:
	var g = VoxelGeneratorGraph.new()
	g.texture_mode = VoxelGeneratorGraph.TEXTURE_MODE_SINGLE
	f = g.get_main_function()
	X = [f.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2()), 0]
	Y = [f.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2()), 0]
	Z = [f.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2()), 0]

	# --- Upper: surface + crust + shafts ----------------------------------------
	var sf = f.create_function_node(surface, Vector2())
	f.set_node_default_inputs_autoconnect(sf, false)
	f.add_connection(X[0], 0, sf, f.get_node_input_index(sf, "x"))
	f.add_connection(Y[0], 0, sf, f.get_node_input_index(sf, "y"))
	f.add_connection(Z[0], 0, sf, f.get_node_input_index(sf, "z"))
	var s_sdf = [sf, f.get_node_output_index(sf, "sdf")]
	var crust = add(Y, -Layout.CRUST_TOP)                 # y + 60: solid below -60
	var upper = sel(crust, mn(s_sdf, crust), Y, Layout.CRUST_TOP)
	var shaft_cav = null
	for k in Layout.SHAFTS:
		var s = Layout.SHAFTS[k]
		var d = add(n(VoxelGraphFunction.NODE_DISTANCE_2D, [X, Z, s.x, s.z]), -s.r)
		shaft_cav = d if shaft_cav == null else mn(shaft_cav, d)
	if shaft_cav != null:
		upper = mx(upper, neg(shaft_cav))

	# --- Hive -------------------------------------------------------------------------
	var prims = _primitives()
	var cav = _bsp(prims, 0)
	# FastNoise2 (SIMD): 3-4x cheaper per voxel than ZN_FastNoiseLite here.
	var hc_noise = FastNoise2.new()
	hc_noise.noise_type = FastNoise2.TYPE_CELLULAR
	hc_noise.cellular_return_type = FastNoise2.CELLULAR_RETURN_INDEX_0_SUB_1
	hc_noise.cellular_distance_function = FastNoise2.CELLULAR_DISTANCE_EUCLIDEAN
	hc_noise.cellular_jitter = 0.45
	hc_noise.fractal_type = FastNoise2.FRACTAL_NONE
	hc_noise.period = HONEYCOMB_PERIOD
	hc_noise.seed = 4404
	var wob_noise = FastNoise2.new()
	wob_noise.noise_type = FastNoise2.TYPE_OPEN_SIMPLEX_2
	wob_noise.fractal_type = FastNoise2.FRACTAL_NONE
	wob_noise.period = WOBBLE_PERIOD
	wob_noise.seed = 77
	var vein_noise = FastNoise2.new()
	vein_noise.noise_type = FastNoise2.TYPE_OPEN_SIMPLEX_2
	vein_noise.fractal_type = FastNoise2.FRACTAL_NONE
	vein_noise.period = VEIN_PERIOD
	vein_noise.seed = 1312
	# Cellular F1-F2 is ~0 on the cell borders and goes to about -0.8 inside
	# a cell: map it to 0..1 and carve the cell interiors -> honeycomb
	# pockets with ridges between them.
	var hc = clampv(mul(noise3(hc_noise), -2.2), 0.0, 1.0)
	cav = add(add(cav, mul(hc, -HONEYCOMB_DEPTH)), mul(noise3(wob_noise), WOBBLE_AMP))
	var rock = neg(cav)
	var sheet = mul(add(n(VoxelGraphFunction.NODE_ABS, [noise3(vein_noise)]), -VEIN_WIDTH), VEIN_SCALE)
	var vein = mx(add(rock, -VEIN_PROUD), sheet)
	var hive = mn(rock, vein)

	var sdf = sel(hive, upper, Y, Layout.HIVE_TOP)
	var out = f.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2())
	f.add_connection(sdf[0], sdf[1], out, 0)

	# --- Material channel ----------------------------------------------------------
	# Later entries win: dry grass < pasture < fir < gravel < rock.
	var out_names = surface.output_definitions.map(func(d): return String(d[0]))
	var surf_tex = float(TEX_DRY) if "valley_floor" in out_names else float(TEX_GRASS)
	# (clearcut: the Coast Range logging patches, features/regions - bare soil and slash.)
	for m in [["valley_floor", TEX_GRASS], ["forest", TEX_FOREST], ["clearcut", TEX_RIVER], ["bank", TEX_RIVER], ["river", TEX_RIVER], ["rock", TEX_ROCK]]:
		if m[0] in out_names:
			surf_tex = sel(surf_tex, float(m[1]), [sf, f.get_node_output_index(sf, m[0])], 0.5)
	var upper_tex = sel(float(TEX_CRUST), surf_tex, Y, Layout.CRUST_TOP + 2.0)
	var hive_tex = sel(float(TEX_VEIN), float(TEX_HIVE), sheet, 0.0)
	var tex = sel(hive_tex, upper_tex, Y, Layout.HIVE_TOP)
	var tout = f.create_node(VoxelGraphFunction.NODE_OUTPUT_SINGLE_TEXTURE, Vector2())
	if tex is Array:
		f.add_connection(tex[0], tex[1], tout, 0)
	else:
		f.set_node_default_input(tout, 0, tex)

	var r = g.compile()
	if not r.get("success", false):
		push_error("hive generator failed to compile: " + str(r))
	return g


# --- Primitives -----------------------------------------------------------------------
# Each: {"aabb": AABB, "make": Callable -> node ref}

func _primitives() -> Array:
	var out = []
	for k in Layout.CHAMBERS:
		var ch = Layout.CHAMBERS[k]
		out.append({"aabb": AABB(ch.c - ch.r, ch.r * 2.0), "make": _chamber.bind(ch)})
	for k in Layout.TUNNELS:
		var t = Layout.TUNNELS[k]
		for i in t.pts.size() - 1:
			var a: Vector3 = t.pts[i]
			var b: Vector3 = t.pts[i + 1]
			var lo = Vector3(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)) - Vector3.ONE * t.r
			var hi = Vector3(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)) + Vector3.ONE * t.r
			out.append({"aabb": AABB(lo, hi - lo), "make": _capsule.bind(a, b, t.r)})
	for k in Layout.SHAFTS:
		var s = Layout.SHAFTS[k]
		var a = Vector3(s.x, Layout.HIVE_TOP + 6.0, s.z)
		var b = Vector3(s.x, s.bottom, s.z)
		out.append({"aabb": AABB(Vector3(s.x - s.r, s.bottom - s.r, s.z - s.r), Vector3(s.r * 2, a.y - b.y + s.r * 2, s.r * 2)),
			"make": _capsule.bind(a, b, s.r)})
	return out


func _chamber(ch: Dictionary):
	var qx = mul(add(X, -ch.c.x), 1.0 / ch.r.x)
	var qy = mul(add(Y, -ch.c.y), 1.0 / ch.r.y)
	var qz = mul(add(Z, -ch.c.z), 1.0 / ch.r.z)
	var d = n(VoxelGraphFunction.NODE_DISTANCE_3D, [qx, qy, qz, 0.0, 0.0, 0.0])
	var rmin = min(ch.r.x, min(ch.r.y, ch.r.z))
	var e = mul(add(d, -1.0), rmin)
	return mx(e, sub(ch.floor, Y))


func _capsule(a: Vector3, b: Vector3, r: float):
	var ba = b - a
	var inv = 1.0 / ba.dot(ba)
	var px = add(X, -a.x)
	var py = add(Y, -a.y)
	var pz = add(Z, -a.z)
	var dot = add(add(mul(px, ba.x * inv), mul(py, ba.y * inv)), mul(pz, ba.z * inv))
	var h = clampv(dot, 0.0, 1.0)
	var d = n(VoxelGraphFunction.NODE_DISTANCE_3D, [px, py, pz, mul(h, ba.x), mul(h, ba.y), mul(h, ba.z)])
	return add(d, -r)


## Splits the primitives with Select nodes on X or Z so a block only
## evaluates the cavities near it.
func _bsp(prims: Array, depth: int):
	if prims.size() <= BSP_LEAF or depth > 6:
		return _min_tree(prims.map(func(p): return p.make.call()))
	var box: AABB = prims[0].aabb
	for p in prims:
		box = box.merge(p.aabb)
	var axis = 0 if box.size.x >= box.size.z else 2
	var centers = prims.map(func(p): return p.aabb.get_center()[axis])
	centers.sort()
	var split = centers[centers.size() / 2]
	var left = []
	var right = []
	for p in prims:
		if p.aabb.position[axis] < split + BSP_MARGIN:
			left.append(p)
		if p.aabb.end[axis] > split - BSP_MARGIN:
			right.append(p)
	if left.size() == prims.size() or right.size() == prims.size():
		return _min_tree(prims.map(func(p): return p.make.call()))
	var t = X if axis == 0 else Z
	return sel(_bsp(left, depth + 1), _bsp(right, depth + 1), t, split)


func _min_tree(refs: Array):
	while refs.size() > 1:
		var next = []
		for i in range(0, refs.size(), 2):
			if i + 1 < refs.size():
				next.append(mn(refs[i], refs[i + 1]))
			else:
				next.append(refs[i])
		refs = next
	return refs[0]


# --- Tiny graph DSL: refs are [node_id, output_port]; floats are constants -------------

func n(type: int, ins: Array, params := {}):
	var id = f.create_node(type, Vector2())
	# Unconnected inputs of some nodes (Distance*, noises) otherwise wire
	# themselves to InputX/Y/Z instead of using the constant.
	f.set_node_default_inputs_autoconnect(id, false)
	for i in ins.size():
		var v = ins[i]
		if v is Array:
			f.add_connection(v[0], v[1], id, i)
		else:
			f.set_node_default_input(id, i, float(v))
	for k in params:
		f.set_node_param_by_name(id, k, params[k])
	return [id, 0]

func add(a, b): return n(VoxelGraphFunction.NODE_ADD, [a, b])
func sub(a, b): return n(VoxelGraphFunction.NODE_SUBTRACT, [a, b])
func mul(a, b): return n(VoxelGraphFunction.NODE_MULTIPLY, [a, b])
func mn(a, b): return n(VoxelGraphFunction.NODE_MIN, [a, b])
func mx(a, b): return n(VoxelGraphFunction.NODE_MAX, [a, b])
func neg(a): return mul(a, -1.0)
func clampv(x, lo, hi): return n(VoxelGraphFunction.NODE_CLAMP, [x, lo, hi])
## a when t < threshold, else b.
func sel(a, b, t, threshold: float): return n(VoxelGraphFunction.NODE_SELECT, [a, b, t], {"threshold": threshold})
func noise3(noise: FastNoise2):
	return n(VoxelGraphFunction.NODE_FAST_NOISE_2_3D, [X, Y, Z], {"noise": noise})
