extends RefCounted
## Water-aware terrain queries for everything that gets placed on the Umpqua
## surface (buildings, NPCs, pads, gates, hoops, cabins, landmarks, towers,
## animals).
##
## The answers come straight from the surface function
## (features/terrain/umpqua_surface.tres): one tiny VoxelGeneratorGraph per
## output, each wiring InputX/Y/Z -> Function -> that output into OutputSDF,
## evaluated with generate_block() on a 1x1x1 float buffer (generate_single()
## hangs in this build; generate_block is what features/exploration uses).
## About 10 us a sample, no terrain streaming needed, works anywhere at any
## time, and it is safe on worker threads once warm() has run.
##
## The water is one global plane at WATER_Y (features/hive/hive_water.gd).
## Every channel is carved below it and all dry ground is above DRY_MIN_Y, so
## "wet" = surface height below the water plane, and the distance to the water's edge is the
## distance to the channel centreline (d_river) minus the widest wet
## half-width (a full river has water out to d_river ~ 11.5 m; creeks only to
## ~2 m, so creeks get extra margin for free).

const SURFACE := "res://features/terrain/umpqua_surface.tres"
const WATER_Y := -48.0
const DRY_MIN_Y := -46.5        # all dry ground is above this; below = a channel
const WET_HALF_WIDTH := 12.0    # d_river at which water can start

## Margins used by the placement code (metres from the water's edge).
const BUILDING_MARGIN := 12.0
const PROP_MARGIN := 8.0        # NPCs, pads, pines, towers, landmarks, caches
const HOOP_WATER_CLEAR := 1.5   # hoop circle / path stays this far above the water

static var _gens := {}
static var _surface: VoxelGraphFunction = null
static var _mutex := Mutex.new()
static var _failed := false


## Builds the graphs. Call once from the main thread before any worker uses
## the query (cheap; later calls do nothing).
static func warm() -> bool:
	for o in ["d_river", "river", "height"]:
		if _gen(o) == null:
			return false
	return true


static func available() -> bool:
	return warm()


static func _gen(output: String) -> VoxelGeneratorGraph:
	var g = _gens.get(output)
	if g != null or _failed:
		return g
	_mutex.lock()
	g = _gens.get(output)
	if g == null and not _failed:
		g = _build(output)
		if g == null:
			_failed = true
		else:
			_gens[output] = g
	_mutex.unlock()
	return g


static func _build(output: String) -> VoxelGeneratorGraph:
	if _surface == null:
		if not ResourceLoader.exists(SURFACE):
			return null
		_surface = load(SURFACE)
		if _surface == null:
			return null
	var g = VoxelGeneratorGraph.new()
	# The output is not a real SDF: never let range analysis clip it.
	g.sdf_clip_threshold = 1.0e9
	g.use_subdivision = false
	g.use_optimized_execution_map = false
	var f = g.get_main_function()
	var x = f.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2())
	var y = f.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2())
	var z = f.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2())
	var fn = f.create_function_node(_surface, Vector2())
	f.set_node_default_inputs_autoconnect(fn, false)
	f.add_connection(x, 0, fn, 0)
	f.add_connection(y, 0, fn, 1)
	f.add_connection(z, 0, fn, 2)
	var port = f.get_node_output_index(fn, output)
	if port < 0:
		return null
	var o = f.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2())
	f.add_connection(fn, port, o, 0)
	var r = g.compile()
	if not r.get("success", false):
		push_warning("terrain_query: could not compile '%s': %s" % [output, r])
		return null
	return g


## Raw surface-function output at (x, z). NAN if unavailable.
static func sample(output: String, x: float, z: float) -> float:
	var g = _gen(output)
	if g == null:
		return NAN
	var b = VoxelBuffer.new()
	b.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	b.create(1, 1, 1)
	g.generate_block(b, Vector3i(roundi(x), 0, roundi(z)), 0)
	return b.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


## Ideal surface height (no hive shafts, no runtime edits). NAN if unknown.
static func surface_height(x: float, z: float) -> float:
	return sample("height", x, z)


## True if (x, z) is in a river or creek channel (water above the ground).
static func is_wet(x: float, z: float) -> bool:
	var h = surface_height(x, z)
	if is_nan(h):
		return false
	return h < WATER_Y + 0.05


## Approximate metres from (x, z) to the nearest water's edge (0 = wet).
## INF if unknown (no surface function: treat as dry).
static func water_distance(x: float, z: float) -> float:
	var d = sample("d_river", x, z)
	if is_nan(d):
		return INF
	if d < WET_HALF_WIDTH and is_wet(x, z):
		return 0.0
	return maxf(d - WET_HALF_WIDTH, 0.0)


static func near_water(x: float, z: float, margin: float) -> bool:
	return water_distance(x, z) < margin


## Smallest water distance over a rotated rectangle (n x n samples incl.
## edges) centred on xz: whole-footprint check for buildings.
static func rect_water_distance(xz: Vector2, half: Vector2, yaw: float, n := 4) -> float:
	var basis = Basis(Vector3.UP, yaw)
	var best = INF
	for i in n:
		for j in n:
			var l = Vector3((i / float(n - 1) * 2.0 - 1.0) * half.x, 0, (j / float(n - 1) * 2.0 - 1.0) * half.y)
			var p = basis * l
			best = minf(best, water_distance(xz.x + p.x, xz.y + p.z))
	return best


## Nearest point to xz (within max_radius) whose water distance is at least
## `margin` (+ `extent`, e.g. a footprint's half diagonal). Rings of 16.
## Returns xz itself if it is already fine, or null if nothing qualifies.
static func dry_spot(xz: Vector2, margin: float, max_radius := 300.0, extent := 0.0, step := 6.0):
	if water_distance(xz.x, xz.y) >= margin + extent:
		return xz
	var r = step
	while r <= max_radius + 0.01:
		var n = maxi(8, int(TAU * r / step))
		var best = null
		var best_d = -1.0
		for k in n:
			var c = xz + Vector2.from_angle(k * TAU / n) * r
			var wd = water_distance(c.x, c.y)
			if wd >= margin + extent and wd > best_d:
				best_d = wd
				best = c
		if best != null:
			return best
		r += step
	return null


## Lowest clearance above the water along a point (radius r around it) if
## any part of it is over a channel; INF when it is over dry ground only.
static func water_clearance(p: Vector3, r := 0.0) -> float:
	var best = INF
	for o in [Vector2.ZERO, Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		if water_distance(p.x + o.x, p.z + o.y) <= 0.0:
			best = minf(best, p.y - r - WATER_Y)
	return best


## Lowest clearance above the water along the straight line a -> b (sampled
## every `step` m); a hoop/gate of radius r rides on it. INF if never over water.
static func segment_water_clearance(a: Vector3, b: Vector3, r := 0.0, step := 3.0) -> float:
	var n = maxi(1, int(ceil(a.distance_to(b) / step)))
	var best = INF
	for s in n + 1:
		var p = a.lerp(b, float(s) / n)
		if water_distance(p.x, p.z) <= 0.0:
			best = minf(best, p.y - r - WATER_Y)
	return best


# --- Building footprints ---------------------------------------------------------

## Every building footprint known in `world`: features/indoor structures
## (built ones exactly; pending ones as their nominal site), cabins, the
## hobby shop and Sutherlin's town buildings (features/town).
## Each: {"xz": Vector2, "half": Vector2, "yaw": float, "top": float (world y
## of the roof, INF if unknown), "id": String}.
static func building_footprints(world: Node) -> Array:
	var out = []
	if world == null:
		return out
	var indoor = world.get_node_or_null("indoor")
	if indoor != null and "SITES" in indoor:
		for site in indoor.SITES:
			var st = indoor.structures.get(site.id) if "structures" in indoor else null
			var half: Vector2 = (site.script.FOOTPRINT as Vector2) * 0.5
			var consts: Dictionary = site.script.get_script_constant_map()
			var height = float(consts.get("HEIGHT", 18.0))
			if st != null and is_instance_valid(st.node):
				var n: Node3D = st.node
				out.append({"id": site.id, "xz": Vector2(n.global_position.x, n.global_position.z), "half": half,
					"yaw": n.global_transform.basis.get_euler().y, "top": n.global_position.y + height,
					"floor": n.global_position.y,
					# The yard features/indoor levels with Ground.flatten (roads re-create it).
					"flat": {"center": n.global_position, "half": half, "yaw": n.global_transform.basis.get_euler().y,
						"margin": float(indoor.get("BLEND_MARGIN")) if "BLEND_MARGIN" in indoor else 7.0,
						"front": float(indoor.get("FRONT_APRON")) if "FRONT_APRON" in indoor else 4.0}})
			else:
				var r = half.length() + float(site.get("search", 0.0))
				out.append({"id": site.id, "xz": site.xz, "half": Vector2(r, r), "yaw": 0.0, "top": INF})
	var cabins = world.get_node_or_null("cabins")
	if cabins != null and cabins.has_method("footprints"):
		out.append_array(cabins.footprints())
	# Sutherlin's houses and civic buildings (features/town), once its layout is known.
	var town = world.get_node_or_null("town")
	if town != null and town.has_method("footprints"):
		out.append_array(town.footprints())
	var shop = world.get_node_or_null("hobby_shop")
	if shop != null and shop.has_method("footprint"):
		var fp = shop.footprint()
		if fp is Dictionary and not fp.is_empty():
			out.append(fp)
	return out


## True if point p (with clearance `pad`) is inside a footprint's box
## (below its roof + pad).
static func point_in_building(p: Vector3, fps: Array, pad := 1.0) -> bool:
	for f in fps:
		var l = Basis(Vector3.UP, f.yaw).inverse() * Vector3(p.x - f.xz.x, 0, p.z - f.xz.y)
		if absf(l.x) < f.half.x + pad and absf(l.z) < f.half.y + pad and p.y < f.top + pad:
			return true
	return false


## True if the segment a -> b (a hoop of radius r riding it) passes through
## any footprint.
static func segment_hits_building(a: Vector3, b: Vector3, fps: Array, r := 0.0, step := 1.0) -> bool:
	if fps.is_empty():
		return false
	var n = maxi(1, int(ceil(a.distance_to(b) / step)))
	for s in n + 1:
		if point_in_building(a.lerp(b, float(s) / n), fps, r + 1.0):
			return true
	return false


# --- Roads (features/roads) --------------------------------------------------------

## The road network node under `world` (features/roads/roads.tscn), or null.
static func _roads(world: Node) -> Node:
	if world == null:
		return null
	var r = world.get_node_or_null("roads")
	if r == null and world.is_inside_tree():
		r = world.get_tree().get_first_node_in_group("roads")
	return r if r != null and r.has_method("road_distance") else null


## Metres from (x, z) to the nearest road's travelled way (0 on a road).
## INF if there is no road network (yet) or no road within `radius`.
static func road_distance(world: Node, x: float, z: float, radius := 64.0) -> float:
	var r = _roads(world)
	return r.road_distance(Vector2(x, z), radius) if r != null else INF


## True if (x, z) is within `margin` metres of a road's travelled way.
static func near_road(world: Node, x: float, z: float, margin: float) -> bool:
	return road_distance(world, x, z, maxf(margin + 16.0, 32.0)) < margin


## Road rectangles in building_footprints() format ("top" = road surface
## + 0.5 m), so point_in_building() / segment_hits_building() work on them.
## Empty until the network exists.
static func road_footprints(world: Node) -> Array:
	var r = _roads(world)
	return r.road_footprints() if r != null else []
