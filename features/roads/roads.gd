extends Node3D
## The Umpqua road network: Rochester Road (paved, two lanes) from Sutherlin
## Main Street along the west bank, through the Rochester Covered Bridge, past
## the Henderson farm, the hobby shop and the spawn pad, and on east; gravel
## roads to the farm buildings, the fairground, the vineyard, the lumber mill
## (on north toward the canyon), switchbacks up to the Illahee Rock lookout,
## toward the Coast Range, and driveways to the cabins near a road. Power
## lines, fences, signs, mailboxes, parked pickups and a little traffic.
##
## Instance features/roads/roads.tscn once as a child of the "world" node.
##
## Pipeline (no load hitch):
##  1. wait until features/indoor and the hobby shop have placed their
##     buildings (or 12 s);
##  2. worker thread: POI sites (their own find_site(), deterministic),
##     cabin sites (features/cabins' own rules), then the plan: the baked
##     one (road_plan.res) if its signature matches the terrain and sites
##     and the live buildings / relay towers are clear of it, else plan
##     afresh (road_planner.gd, ~3 s on the worker); then meshes, props and
##     collision shapes, all off-tree;
##  3. main thread: attach one chunk at a time (sub-millisecond);
##  4. per tick: chunk collision only near the drone, lazy vegetation
##     clearing along the roads near the drone, traffic.
##
## Queries for other features (also wrapped by features/terrain/terrain_query.gd):
##   road_distance(xz) -> metres to the nearest road's travelled way (0 on it;
##     INF before the network exists / far from any road)
##   road_info(xz)     -> {"d", "edge", "road", "p", "y", "id", "kind", "name"}
##   road_footprints() -> rectangles in TerrainQuery.building_footprints() format
##   is_ready()

const Planner = preload("res://features/roads/road_planner.gd")
const Design = preload("res://features/roads/road_design.gd")
const Mesher = preload("res://features/roads/road_mesher.gd")
const Props = preload("res://features/roads/road_props.gd")
const RoadIndex = preload("res://features/roads/road_index.gd")
const Traffic = preload("res://features/roads/road_traffic.gd")
const CoveredBridge = preload("res://features/poi/sites/covered_bridge.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const RoadShader = preload("res://features/roads/road.gdshader")
const TownLayout = preload("res://features/town/town_layout.gd")

const BAKED := "res://features/roads/road_plan.res"
const PLAN_VERSION := 10
const PLACE_WAIT := 12.0
const TICK := 0.25
const BODY_IN := 200.0            # chunk collision attached inside this (from the chunk centre)
const BODY_OUT := 250.0
const CLEAR_RANGE := 150.0        # vegetation cleared along roads this close to the drone
const CLEAR_EVERY := 30.0         # ... and again this often (instances return on block reloads)
## Grass no longer needs clearing: the grass shader drops every clump on a
## road (features/grass/road_mask.gd, at every distance, no instancer churn).
## These spheres are for the trees; near ones are re-cleared a little more
## often because instances come back when their voxel block reloads.
const CLEAR_NEAR := 70.0
const CLEAR_NEAR_EVERY := 20.0
const CLEAR_SCAN_PER_TICK := 8    # chunks scanned for due spheres per tick (round robin)
const CLEAR_BUDGET_USEC := 250    # average per-frame budget for vegetation clearing
const ATTACH_BUDGET_USEC := 1500
const WIRE_TUNNEL := 0.055        # m from a wire's axis: inside the capsule + drone half height
const CABIN_CELLS := Rect2i(-3, -3, 6, 5)   # cabin cells (400 m) inside the road grid

## Set false to skip the bake (always plan at runtime).
@export var use_baked := true
@export var traffic_enabled := true
## Worker on (normal) or inline (tests).
var threaded := true

var world: Node = null
var drone: Node3D = null
var plan: Dictionary = {}
var index: RoadIndex = null
var planner = null
var props_plan: Dictionary = {}    # planned roadside props (tests / tools)
var chunks := {}                  # Vector2i -> chunk state
var traffic: Node3D = null
var material: ShaderMaterial = null

var _state := "wait"
var _wait := 0.0
var _task := -1
var _job: Dictionary = {}
var _attach: Array = []
var _tick := 0.0
var _clear_q: Array = []
var _scan_i := 0
var _clear_skip := 0
var _last_dp := Vector3.ZERO
var _wire_chunks: Array = []

# Stats (tests / cost report)
var stats := {}
var stat_attach_max_usec := 0
var stat_frame_max_usec := 0
var stat_frame_total_usec := 0
var stat_frames := 0
var stat_clear_calls := 0
var stat_clear_max_usec := 0
var stat_clear_total_usec := 0
var stat_body_max_usec := 0
var stat_finish_usec := 0
var stat_tick_max_usec := 0
var stat_phys_max_usec := 0


func _ready() -> void:
	add_to_group("roads")
	# Where the valley river runs in under Sutherlin (culvert.gd).
	add_child(preload("res://features/roads/culvert.gd").new())
	# The covered bridge leaves out its own gravel stubs: our road meets its deck.
	CoveredBridge.external_roads = true
	material = ShaderMaterial.new()
	material.shader = RoadShader
	# (Headless: its renderer id is made here, not by the worker's first use.)
	preload("res://features/indoor/offthread.gd").warm(material)


func _exit_tree() -> void:
	CoveredBridge.external_roads = false
	if _task >= 0:
		preload("res://features/indoor/offthread.gd").wait_task(_task)   # (not wait_for_task_completion alone: see offthread.gd)
		_task = -1
	for k in chunks:
		var c = chunks[k]
		if c.body != null and not c.body_in and is_instance_valid(c.body):
			c.body.free()
	for c in _attach:
		if is_instance_valid(c.node):
			c.node.free()
		if c.body != null and is_instance_valid(c.body):
			c.body.free()
	_attach.clear()


func is_ready() -> bool:
	return _state == "ready"


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


# =====================================================================================
# Main loop
# =====================================================================================

func _process(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	match _state:
		"wait":
			_wait += delta
			if _ready_to_plan():
				_start_plan()
		"plan":
			if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
				WorkerThreadPool.wait_for_task_completion(_task)
				_task = -1
				_finish_plan()
		"attach", "ready":
			_attach_some()
			_tick -= delta
			if _tick <= 0.0:
				_tick = TICK
				var tt = Time.get_ticks_usec()
				_update_chunks()
				stat_tick_max_usec = maxi(stat_tick_max_usec, Time.get_ticks_usec() - tt)
			_clear_some()
	if _state == "ready" or _state == "attach":
		var us = Time.get_ticks_usec() - t0
		stat_frame_max_usec = maxi(stat_frame_max_usec, us)
		stat_frame_total_usec += us
		stat_frames += 1


func _ready_to_plan() -> bool:
	if world == null:
		world = _find_world()
		if world == null:
			return false
	if drone == null:
		drone = world.get("drone")
		if drone == null:
			return false
	var terrain = world.get_node_or_null("VoxelLodTerrain")
	if terrain == null or terrain.get("generator") == null:
		return false
	if _wait > PLACE_WAIT:
		return true
	var indoor = world.get_node_or_null("indoor")
	if indoor != null:
		var p = indoor.get("_pending")
		var b = indoor.get("_to_build")
		if (p != null and not p.is_empty()) or (b != null and not b.is_empty()):
			return false
	var shop = world.get_node_or_null("hobby_shop")
	if shop != null and shop.is_processing() and not shop.get("placed"):
		return false
	var town = world.get_node_or_null("town")
	if town != null and town.has_method("is_layout_ready") and not town.is_layout_ready():
		return false
	return true


func _start_plan() -> void:
	TQ.warm()
	var spawn = world.get("spawn")
	var spawn_xz = Vector2(-13.47, 43.17)
	if spawn is Node3D:
		spawn_xz = Vector2(spawn.global_position.x, spawn.global_position.z)
	var fps = []
	for f in TQ.building_footprints(world):
		if not str(f.id).begins_with("cabin_"):
			fps.append(f)
	var towers = _towers()
	var terrain = world.get_node("VoxelLodTerrain")
	_job = {"spawn": spawn_xz, "footprints": fps, "towers": towers, "gen": terrain.generator,
		"to_gen": terrain.global_transform.affine_inverse(), "use_baked": use_baked, "result": null}
	_state = "plan"
	if threaded:
		_task = WorkerThreadPool.add_task(_worker.bind(_job), false, "roads plan")
	else:
		_worker(_job)
		_finish_plan()


func _towers() -> Array:
	var out = []
	var camp = world.get_node_or_null("campaign")
	if camp == null or not ("towers" in camp):
		return out
	for id in camp.towers:
		var r = camp.towers[id]
		if r.get("kind", "ground") != "ground" and r.get("kind", "") != "":
			continue
		var b = r.get("base")
		if b is Vector3:
			out.append([Vector2(b.x, b.z), bool(r.get("placed", false))])
	return out


# =====================================================================================
# Worker
# =====================================================================================

func _worker(job: Dictionary) -> void:
	var t0 = Time.get_ticks_usec()
	var st = {}
	# POI sites (static, deterministic: the same calls features/poi makes).
	var poi_script = load("res://features/poi/poi.gd")
	var pois = {}
	for def in poi_script.SITES:
		var s = load(def.script)
		var site = s.find_site(def.xz, poi_script)
		if not site.is_empty():
			pois[def.id] = site
	st["poi_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	var t1 = Time.get_ticks_usec()
	var cabins = cabin_sites(job.gen, job.to_gen)
	st["cabin_ms"] = (Time.get_ticks_usec() - t1) / 1000.0
	var ctx = Design.context(pois, job.footprints, cabins, job.towers, job.spawn)
	var sig = signature(pois, cabins)
	var P = Planner.new()
	var pl = {}
	var t2 = Time.get_ticks_usec()
	if job.use_baked and ResourceLoader.exists(BAKED):
		var res = load(BAKED)
		if res != null and res.has_meta("plan") and str(res.get_meta("signature", "")) == sig:
			P.prepare(ctx)
			pl = res.get_meta("plan")
			if not _plan_clear(pl, job.footprints, job.towers):
				pl = {}
				st["baked"] = "rejected (buildings / towers on a road)"
			else:
				st["baked"] = "used"
		else:
			st["baked"] = "stale signature"
	if pl.is_empty():
		pl = P.plan(ctx)
		st["planned"] = true
	st["plan_ms"] = (Time.get_ticks_usec() - t2) / 1000.0
	pl["signature"] = sig
	pl["main_street"] = pois.get("main_street", {})
	pl["covered_bridge"] = pois.get("covered_bridge", {})
	# Meshes, props, collision: off-tree.
	var t3 = Time.get_ticks_usec()
	var idx = RoadIndex.new()
	idx.build(pl.roads)
	var surf = Mesher.build(pl, P)
	st["mesh_ms"] = (Time.get_ticks_usec() - t3) / 1000.0
	var t4 = Time.get_ticks_usec()
	var props = Props.plan_props(pl, P, idx)
	var by_chunk = Props.by_chunk(props)
	st["props_plan_ms"] = (Time.get_ticks_usec() - t4) / 1000.0
	var t5 = Time.get_ticks_usec()
	var built = []
	var keys = surf.keys()
	for k in by_chunk:
		if not k in keys:
			keys.append(k)
	var counts = {"tris": 0, "far_tris": 0, "col_tris": 0, "poles": props.poles.size(), "wires": props.wires.size(),
		"posts": props.posts.size(), "signs": props.signs.size(), "mailboxes": props.mailboxes.size(),
		"pickups": props.pickups.size(), "bridges": props.bridges.size(), "labels": 0, "chunks": keys.size()}
	for k in keys:
		built.append(_build_chunk(k, surf.get(k), by_chunk.get(k), P, counts))
	st["build_ms"] = (Time.get_ticks_usec() - t5) / 1000.0
	st["traffic_routes"] = 0
	var routes = _traffic_routes(pl, P)
	st["traffic_routes"] = routes.size()
	st["total_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	st["counts"] = counts
	st["plan_stats"] = pl.get("stats", {})
	job.result = {"plan": pl, "planner": P, "index": idx, "chunks": built, "stats": st, "routes": routes,
		"ctx": ctx, "props": props}


func _build_chunk(key: Vector2i, s, items, P, counts: Dictionary) -> Dictionary:
	var node = Node3D.new()
	node.name = "chunk_%d_%d" % [key.x, key.y]
	var body = StaticBody3D.new()
	body.name = "body_%d_%d" % [key.x, key.y]
	var clear = []
	var centre = Vector3((key.x + 0.5) * Mesher.CHUNK, 0, (key.y + 0.5) * Mesher.CHUNK)
	var has_wires = false
	if s != null:
		var near = Mesher.to_mesh(s.near, material)
		if near != null:
			var mi = MeshInstance3D.new()
			mi.name = "road"
			mi.mesh = near
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = Mesher.NEAR_END
			mi.visibility_range_end_margin = 40.0
			node.add_child(mi)
			counts.tris += s.near.i.size() / 3
			var aabb = near.get_aabb()
			centre.y = aabb.get_center().y
		var far = Mesher.to_mesh(s.far, material)
		if far != null:
			var mf = MeshInstance3D.new()
			mf.name = "road_far"
			mf.mesh = far
			mf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mf.visibility_range_begin = Mesher.FAR_BEGIN
			mf.visibility_range_begin_margin = 40.0
			mf.visibility_range_end = Mesher.FAR_END
			mf.visibility_range_end_margin = 100.0
			node.add_child(mf)
			counts.far_tris += s.far.i.size() / 3
		if s.col.size() >= 3:
			var shape = ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(s.col)
			var cs = CollisionShape3D.new()
			cs.name = "road_col"
			cs.shape = shape
			body.add_child(cs)
			counts.col_tris += s.col.size() / 3
		clear = s.clear
	if items != null:
		var pr = Props.build_chunk(key, items, P)
		node.add_child(pr.node)
		counts.labels += pr.labels
		# Move the props' collision into the chunk body.
		var pb: StaticBody3D = pr.body
		for c in pb.get_children():
			pb.remove_child(c)
			body.add_child(c)
			if c.name.begins_with("wire"):
				has_wires = true
		pb.free()
	if body.get_child_count() == 0:
		body.free()
		body = null
	var wire_pts = []
	var wire_box = AABB()
	if items != null:
		for w in items.wires:
			var pts = Props.wire_points(w[0], w[1], w[2])
			var box = AABB(pts[0], Vector3.ZERO)
			for q in pts:
				box = box.expand(q)
			box = box.grow(0.1)
			wire_box = box if wire_pts.is_empty() else wire_box.merge(box)
			wire_pts.append([pts, box])
	return {"key": key, "node": node, "body": body, "body_in": false, "clear": clear, "clear_t": 0.0,
		"centre": centre, "wire_pts": wire_pts, "wire_box": wire_box, "has_wires": has_wires}


## Cabin sites exactly as features/cabins picks them (its own static rules),
## for every cabin cell inside the road grid.
static func cabin_sites(gen, to_gen: Transform3D) -> Array:
	var C = load("res://features/cabins/cabins.gd")
	var Kit = load("res://features/cabins/cabin_kit.gd")
	var out = []
	if gen == null:
		return out
	for cz in range(CABIN_CELLS.position.y, CABIN_CELLS.end.y):
		for cx in range(CABIN_CELLS.position.x, CABIN_CELLS.end.x):
			var rng = RandomNumberGenerator.new()
			rng.seed = C._hash(C.SEED, cx, cz)
			if rng.randf() >= C.KEEP_CHANCE:
				continue
			var best = {}
			for k in C.CANDIDATES:
				var p = Vector2(cx * C.CELL + rng.randf_range(C.CELL_MARGIN, C.CELL - C.CELL_MARGIN),
						cz * C.CELL + rng.randf_range(C.CELL_MARGIN, C.CELL - C.CELL_MARGIN))
				if C._avoided(p):
					continue
				if TQ.near_water(p.x, p.y, TQ.BUILDING_MARGIN + Kit.FOOTPRINT_RADIUS):
					continue
				var e = C._evaluate(gen, to_gen, p)
				if e.is_empty():
					continue
				if best.is_empty() or e.variation < best.variation:
					best = e
				if e.variation <= C.GOOD_VARIATION:
					break
			if not best.is_empty():
				out.append({"pos": best.pos, "yaw": best.yaw, "cell": Vector2i(cx, cz)})
	return out


## Everything the plan depends on that is deterministic: plan version,
## terrain probes, POI sites, cabins.
static func signature(pois: Dictionary, cabins: Array) -> String:
	var parts = ["v%d" % PLAN_VERSION, "town%d" % TownLayout.VERSION]
	for p in [Vector2(0, 0), Vector2(-120, 260), Vector2(42, -151), Vector2(400, 200), Vector2(776, -120),
			Vector2(146, -556), Vector2(-500, 0), Vector2(300, -800), Vector2(-800, 400)]:
		parts.append("%.2f" % TQ.surface_height(p.x, p.y))
	var ids = pois.keys()
	ids.sort()
	for id in ids:
		var o: Vector3 = pois[id].origin
		parts.append("%s:%.1f,%.1f,%.1f,%.2f" % [id, o.x, o.y, o.z, float(pois[id].get("yaw", 0.0))])
	for c in cabins:
		parts.append("c%.1f,%.1f,%.1f" % [c.pos.x, c.pos.y, c.pos.z])
	return str("|".join(parts).hash())


## A baked plan is only used if the live buildings and relay towers are clear of it.
func _plan_clear(pl: Dictionary, fps: Array, towers: Array) -> bool:
	var idx = RoadIndex.new()
	idx.build(pl.roads)
	for f in fps:
		var basis = Basis(Vector3.UP, f.yaw)
		for i in 5:
			for j in 5:
				var l = Vector3((i / 4.0 * 2.0 - 1.0) * f.half.x, 0, (j / 4.0 * 2.0 - 1.0) * f.half.y)
				var p = basis * l
				if idx.distance(Vector2(f.xz.x + p.x, f.xz.y + p.z), 16.0) < 1.0:
					return false
	for t in towers:
		if t[1] and idx.distance(t[0], 16.0) < 3.0:
			return false
	return true


## Saves the current plan as the bake (run from a test / tool script).
func save_baked(path := BAKED) -> int:
	if plan.is_empty():
		return ERR_UNCONFIGURED
	var res = Resource.new()
	var keep = {}
	for k in ["roads", "bridges", "junctions", "stats", "log", "main_street", "covered_bridge"]:
		if plan.has(k):
			keep[k] = plan[k]
	res.set_meta("plan", keep)
	res.set_meta("signature", plan.get("signature", ""))
	return ResourceSaver.save(res, path, ResourceSaver.FLAG_COMPRESS)


# --- Traffic routes (worker) -----------------------------------------------------------

func _traffic_routes(pl: Dictionary, P) -> Array:
	var by_id = {}
	for r in pl.roads:
		by_id[r.id] = r
	var routes = []
	var ms: Dictionary = pl.get("main_street", {})
	# Paved: Roseburg -> the road to Roseburg (reversed) -> through Sutherlin on
	# its real streets (Umpqua St, Central Ave, Main Street, N State St; see
	# town_layout TRAFFIC) -> Rochester Road -> covered bridge -> county east.
	var chain = []
	if by_id.has("south_road"):
		chain.append([by_id.south_road, true])
	if not ms.is_empty():
		chain.append_array(_town_chain(TownLayout.OSM.TRAFFIC.south, by_id, ms))
		chain.append_array(_town_chain(TownLayout.OSM.TRAFFIC.north, by_id, ms))
	if by_id.has("county_west"):
		chain.append([by_id.county_west, false])
	if by_id.has("county_east"):
		chain.append([by_id.county_east, false])
	if chain.size() >= 2:
		var lane = _lane(chain, P, 1.65, 13.0)
		if not lane.is_empty():
			routes.append(lane.merged({"kind": "pickup", "color": Props.TRUCK_COLORS[1], "start": 0.15}))
			routes.append(lane.merged({"kind": "pickup", "color": Props.TRUCK_COLORS[2], "start": 0.7}))
	# Sutherlin: a car along 1st Ave (Calapooia St to Umpqua St), one up
	# Calapooia St, and town traffic on Central Ave (the busy one) and the
	# bigger residential streets.
	if not ms.is_empty():
		var colors = [Color("#8c2f2a"), Color("#5b7f9e"), Color("#d8d4c8"), Color("#2f3a2f"), Color("#b08a3a")]
		var k = 0
		var town_routes = TownLayout.OSM.TRAFFIC.cars + _more_town_routes()
		for c in town_routes:
			var ch = _town_chain(c, by_id, ms)
			if ch.size() == c.size():
				var lane = _lane(ch, P, 1.65, 9.5 if k < 2 else 11.0)
				if not lane.is_empty():
					var n_on = 2 if ch[0][0].id in ["t_central_ave", "t_e_central_ave"] else 1
					for m in n_on:
						var kind = ["car", "car", "wagon", "pickup"][(k + m) % 4]
						routes.append(lane.merged({"kind": kind, "color": colors[(k + m * 2) % colors.size()],
							"start": fmod(0.3 + 0.37 * k + 0.5 * m, 1.0)}))
			k += 1
	# Log truck: Sutherlin -> county west to the mill junction -> mill road.
	if by_id.has("mill") and by_id.has("county_west"):
		var mill = by_id.mill
		var parent = pl.roads[mill.parent]
		if parent.id == "county_west":
			var lane = _lane([[parent, false, 0.0, mill.parent_s], [mill, true]], P, 1.65, 11.0)
			if not lane.is_empty():
				routes.append(lane.merged({"kind": "log", "color": Props.TRUCK_COLORS[0], "start": 0.4}))
	return routes


## Extra town car routes (town_layout street ids, town-frame points):
## Central Ave west to State St and up N State St to the edge of town; E
## Central Ave to Waite St and south; S Calapooia St onto Central Ave west;
## Taylor St, Central Ave, N State St; E Everett Ave; E 2nd Ave.
func _more_town_routes() -> Array:
	var S = func(id: String) -> Dictionary: return TownLayout.street(id)
	var out = []
	var cen = S.call("t_central_ave")
	var nst = S.call("t_n_state_st")
	var ecen = S.call("t_e_central_ave")
	var waite = S.call("t_waite_st")
	var scal = S.call("t_s_calapooia_st")
	var tay = S.call("t_taylor_st")
	if cen.is_empty() or nst.is_empty():
		return out
	var first = func(st: Dictionary) -> Array: return st.pts[0]
	var last = func(st: Dictionary) -> Array: return st.pts[st.pts.size() - 1]
	var x_state = first.call(nst)
	out.append([["t_central_ave", last.call(cen), x_state], ["t_n_state_st", x_state, last.call(nst)]])
	if not ecen.is_empty() and not waite.is_empty():
		var xw = last.call(waite)
		out.append([["t_e_central_ave", last.call(ecen), xw], ["t_waite_st", xw, first.call(waite)]])
	if not scal.is_empty():
		var xc = last.call(scal)
		out.append([["t_s_calapooia_st", first.call(scal), xc], ["t_central_ave", xc, last.call(cen)]])
	if not tay.is_empty():
		var xt = first.call(tay)
		out.append([["t_taylor_st", last.call(tay), xt], ["t_central_ave", xt, x_state], ["t_n_state_st", x_state, last.call(nst)]])
	for id in ["t_e_everett_ave", "t_e_2nd_ave_2"]:
		var st = S.call(id)
		if not st.is_empty():
			out.append([[id, first.call(st), last.call(st)]])
	return out


## Town streets as lane chain items: [[street id, from (u, v), to (u, v)]...]
## -> [[road, reversed, s0, s1]...] (town frame points projected onto each road).
func _town_chain(items: Array, by_id: Dictionary, ms: Dictionary) -> Array:
	var out = []
	for it in items:
		if not by_id.has(it[0]):
			return []
		var r = by_id[it[0]]
		var sa = _s_near(r, TownLayout.w2(ms, it[1][0], it[1][1]))
		var sb = _s_near(r, TownLayout.w2(ms, it[2][0], it[2][1]))
		out.append([r, sa > sb, minf(sa, sb), maxf(sa, sb)])
	return out


func _s_near(r: Dictionary, q: Vector2) -> float:
	var best = INF
	var bs = 0.0
	for i in r.pts.size():
		var d = (r.pts[i] as Vector2).distance_squared_to(q)
		if d < best:
			best = d
			bs = r.s[i]
	return bs


## Lane polylines (both directions) along a chain of [road, reversed, s0?, s1?].
## The chain's centreline is resampled every metre and smoothed (a moving
## average a few metres wide, ends kept), so a turn from one street into
## another is a curve, not a corner; the lane offset (wider on Central Ave's
## travel lanes) is smoothed the same way.
func _lane(chain: Array, P, off: float, vmax: float) -> Dictionary:
	var c2 = PackedVector2Array()
	var y = PackedFloat32Array()
	var w = PackedFloat32Array()
	for item in chain:
		var r = item[0]
		var rev: bool = item[1]
		var s0 = float(item[2]) if item.size() > 2 else 0.0
		var s1 = float(item[3]) if item.size() > 3 else r.length
		var idxs = []
		for i in r.pts.size():
			if r.s[i] >= s0 - 0.01 and r.s[i] <= s1 + 0.01:
				idxs.append(i)
		if rev:
			idxs.reverse()
		for i in idxs:
			if c2.size() > 0 and c2[c2.size() - 1].distance_to(r.pts[i]) < 0.5:
				continue
			c2.append(r.pts[i])
			y.append(r.y[i])
			w.append(r.w[i])
	if c2.size() < 4:
		return {}
	# Resample to 1 m.
	var rp = PackedVector2Array([c2[0]])
	var ry = PackedFloat32Array([y[0]])
	var rw = PackedFloat32Array([w[0]])
	var carry = 0.0
	for i in range(1, c2.size()):
		var a = c2[i - 1]
		var b = c2[i]
		var L = a.distance_to(b)
		var t = 1.0 - carry
		while t <= L:
			var f = t / L
			rp.append(a.lerp(b, f))
			ry.append(lerpf(y[i - 1], y[i], f))
			rw.append(lerpf(w[i - 1], w[i], f))
			t += 1.0
		carry = L - (t - 1.0)
	rp.append(c2[c2.size() - 1])
	ry.append(y[y.size() - 1])
	rw.append(w[w.size() - 1])
	var n = rp.size()
	if n < 4:
		return {}
	# Moving average (two passes, +-5 m), ends pinned.
	for _p in 2:
		var sm = PackedVector2Array()
		sm.resize(n)
		for i in n:
			var k = mini(5, mini(i, n - 1 - i))
			var acc = Vector2.ZERO
			for j in range(i - k, i + k + 1):
				acc += rp[j]
			sm[i] = acc / (2 * k + 1)
		rp = sm
	var offs = PackedFloat32Array()
	offs.resize(n)
	for i in n:
		offs[i] = 3.45 if rw[i] >= 12.0 else clampf(rw[i] * 0.5 - 1.15, 0.0, off)
	for _p in 2:
		var so = PackedFloat32Array()
		so.resize(n)
		for i in n:
			var k = mini(8, mini(i, n - 1 - i))
			var acc = 0.0
			for j in range(i - k, i + k + 1):
				acc += offs[j]
			so[i] = acc / (2 * k + 1)
		offs = so
	var fwd = PackedVector3Array()
	var back = PackedVector3Array()
	var s = PackedFloat32Array()
	var speed = PackedFloat32Array()
	var acc_s = 0.0
	for i in n:
		if i > 0:
			acc_s += rp[i].distance_to(rp[i - 1])
		s.append(acc_s)
		var tg = (rp[mini(i + 2, n - 1)] - rp[maxi(i - 2, 0)]).normalized()
		var nm = Vector2(-tg.y, tg.x)
		for side in [1.0, -1.0]:
			var q = rp[i] + nm * side * offs[i]
			var hy = maxf(ry[i], P.height_at(q.x, q.y)) + 0.08
			(fwd if side > 0.0 else back).append(Vector3(q.x, hy, q.y))
		# Slow on narrow (bridge) sections and curves.
		var curv = 0.0
		if i > 5 and i < n - 6:
			var a = (rp[i] - rp[i - 6]).normalized()
			var b = (rp[i + 6] - rp[i]).normalized()
			curv = 1.0 - a.dot(b)
		speed.append(clampf(vmax * (1.0 - curv * 4.0), 4.0, vmax) * (0.55 if rw[i] < 5.0 else 1.0))
	# Ease the speed changes too (no snapping between targets).
	for _p in 2:
		var ss = PackedFloat32Array()
		ss.resize(n)
		for i in n:
			var k = mini(6, mini(i, n - 1 - i))
			var acc = 0.0
			for j in range(i - k, i + k + 1):
				acc += speed[j]
			ss[i] = acc / (2 * k + 1)
		speed = ss
	return {"pts": fwd, "back": back, "s": s, "speed": speed}


# =====================================================================================
# Main thread: attach, collision, clearing
# =====================================================================================

func _finish_plan() -> void:
	var tf = Time.get_ticks_usec()
	_finish_plan_inner()
	stat_finish_usec = Time.get_ticks_usec() - tf


func _finish_plan_inner() -> void:
	var r = _job.get("result")
	if r == null:
		push_warning("roads: planning failed")
		_state = "failed"
		return
	plan = r.plan
	planner = r.planner
	props_plan = r.props
	index = r.index
	stats = r.stats
	_attach = r.chunks
	_state = "attach"
	if traffic_enabled and not r.routes.is_empty():
		traffic = Traffic.new()
		traffic.name = "traffic"
		add_child(traffic)
		traffic.setup(self, r.routes)
	if stats.get("planned", false):
		for l in plan.get("log", []):
			if l.begins_with("route") or l.begins_with("spur") and l.find("skipped") < 0:
				print("[roads] ", l)
	print("[roads] network ready: %d roads, %.0f m; worker %.0f ms (%s)" % [plan.roads.size(), total_length(),
		stats.get("total_ms", 0.0), stats.get("baked", "planned")])


func total_length() -> float:
	var t = 0.0
	for rd in plan.get("roads", []):
		t += rd.length
	return t


func _attach_some() -> void:
	if _attach.is_empty():
		if _state == "attach":
			_state = "ready"
		return
	var t0 = Time.get_ticks_usec()
	while not _attach.is_empty() and Time.get_ticks_usec() - t0 < ATTACH_BUDGET_USEC:
		var c = _attach.pop_front()
		var t1 = Time.get_ticks_usec()
		add_child(c.node)
		chunks[c.key] = c
		if c.has_wires:
			_wire_chunks.append(c)
		stat_attach_max_usec = maxi(stat_attach_max_usec, Time.get_ticks_usec() - t1)
		break   # one chunk per frame


func _update_chunks() -> void:
	if not is_instance_valid(drone):
		return
	var dp = drone.global_position
	var now = Time.get_ticks_msec() / 1000.0
	var attach = null
	for k in chunks:
		var c = chunks[k]
		var d = Vector2(c.centre.x - dp.x, c.centre.z - dp.z).length() - Mesher.CHUNK * 0.7
		if c.body != null:
			if not c.body_in and d < BODY_IN:
				# One collision body per tick (each costs up to ~0.7 ms), nearest first.
				if attach == null or d < attach.dist:
					attach = c
			elif c.body_in and d > BODY_OUT:
				remove_child(c.body)
				c.body_in = false
		c["dist"] = d
	if attach != null:
		var tb = Time.get_ticks_usec()
		add_child(attach.body)
		attach.body_in = true
		stat_body_max_usec = maxi(stat_body_max_usec, Time.get_ticks_usec() - tb)
	# Due clearing spheres: a few chunks per tick (round robin), nearest first.
	var keys = chunks.keys()
	var n = keys.size()
	var scanned = 0
	var tries = 0
	while scanned < CLEAR_SCAN_PER_TICK and tries < n:
		_scan_i = (_scan_i + 1) % n
		tries += 1
		var c = chunks[keys[_scan_i]]
		if c.dist < CLEAR_RANGE and not c.clear.is_empty():
			_queue_clear(c, dp, now)
			scanned += 1
	if scanned > 0:
		_clear_q.sort_custom(func(a, b): return a[0] < b[0])


## Queues a chunk's clearing spheres that are due: every CLEAR_NEAR_EVERY s
## within CLEAR_NEAR (trees come back whenever their voxel block reloads),
## every CLEAR_EVERY s out to CLEAR_RANGE. (Grass is masked in its shader.)
func _queue_clear(c: Dictionary, dp: Vector3, now: float) -> void:
	if not c.has("clear_ts"):
		var ts = PackedFloat32Array()
		ts.resize(c.clear.size())
		ts.fill(-1000.0)
		c["clear_ts"] = ts
		c["clear_qd"] = PackedByteArray()
		c.clear_qd.resize(c.clear.size())
	var ts: PackedFloat32Array = c.clear_ts
	var qd: PackedByteArray = c.clear_qd
	for k in c.clear.size():
		if qd[k]:
			continue
		var sph: Vector4 = c.clear[k]
		var d = Vector2(sph.x - dp.x, sph.z - dp.z).length()
		if d > CLEAR_RANGE:
			continue
		var every = CLEAR_NEAR_EVERY if d < CLEAR_NEAR else CLEAR_EVERY
		if now - ts[k] < every:
			continue
		qd[k] = 1
		_clear_q.append([d, c, k])


## Removes generated grass / trees along the roads, nearest first, within a
## per-frame budget (VoxelInstancer only clears spheres; each call costs).
func _clear_some() -> void:
	if _clear_q.is_empty():
		return
	var insts = []
	for path in ["VoxelLodTerrain/VoxelInstancer", "VoxelLodTerrain2/VoxelInstancer"]:
		var inst = world.get_node_or_null(path)
		if inst != null and inst.has_method("remove_instances_in_sphere"):
			insts.append(inst)
	if insts.is_empty():
		_clear_q.clear()
		return
	# One call at most per frame; after an expensive one (the instancer
	# rebuilds every block the sphere touches) skip a few frames.
	if _clear_skip > 0:
		_clear_skip -= 1
		return
	var now = Time.get_ticks_msec() / 1000.0
	var t0 = Time.get_ticks_usec()
	var i = 0
	while i < mini(1, _clear_q.size()):
		var e = _clear_q[i]
		i += 1
		var c: Dictionary = e[1]
		var k: int = e[2]
		var s: Vector4 = c.clear[k]
		var t1 = Time.get_ticks_usec()
		for inst in insts:
			inst.remove_instances_in_sphere(Vector3(s.x, s.y, s.z), s.w)
		c.clear_ts[k] = now
		c.clear_qd[k] = 0
		var us = Time.get_ticks_usec() - t1
		stat_clear_calls += 1
		stat_clear_total_usec += us
		stat_clear_max_usec = maxi(stat_clear_max_usec, us)
		_clear_skip = clampi(us / CLEAR_BUDGET_USEC, 0, 12)
	_clear_q = _clear_q.slice(i)


# --- Power-line hits: thin capsules can be tunnelled through at speed, so a
# swept test catches a whoop crossing a wire between two physics ticks. ------

var _prev_dp = null


func _physics_process(_delta: float) -> void:
	if _state != "ready" and _state != "attach":
		return
	if not is_instance_valid(drone) or drone.get("dead"):
		_prev_dp = null
		return
	var p: Vector3 = drone.global_position
	if _prev_dp == null or _prev_dp.distance_to(p) < 0.15 or _prev_dp.distance_to(p) > 3.0:
		_prev_dp = p
		return
	var a: Vector3 = _prev_dp
	_prev_dp = p
	var seg_box = AABB(a, Vector3.ZERO).expand(p).grow(Props.WIRE_R + 0.1)
	for c in _wire_chunks:
		if not (c.wire_box as AABB).intersects(seg_box):
			continue
		for w in c.wire_pts:
			if not (w[1] as AABB).intersects(seg_box):
				continue
			var pts: PackedVector3Array = w[0]
			for k in pts.size() - 1:
				var cp = Geometry3D.get_closest_points_between_segments(a, p, pts[k], pts[k + 1])
				# Closer than the drone could get while touching the capsule:
				# physics missed it (tunnelled) this tick.
				if cp[0].distance_to(cp[1]) < WIRE_TUNNEL:
					_wire_hit(a, p, pts[k + 1] - pts[k])
					return


func _wire_hit(a: Vector3, p: Vector3, wire_dir: Vector3) -> void:
	# The physics step jumped over the wire: put the drone back on the near
	# side and bounce it off, like a real snag (the drone's own impact logic
	# sees the velocity change).
	var v: Vector3 = drone.linear_velocity
	var n = wire_dir.cross(Vector3.UP).normalized()
	if n.dot(p - a) > 0.0:
		n = -n
	drone.global_position = a
	drone.linear_velocity = v.bounce(n) * 0.35
	stats["wire_hits"] = int(stats.get("wire_hits", 0)) + 1


## Lets another feature (features/town) put its own vegetation-clearing
## spheres (Vector4 x, y, z, r) on the roads' lazy, budgeted clearing queue.
func add_clear(spheres: Array) -> void:
	for sph in spheres:
		var key = Mesher.chunk_key(sph.x, sph.z)
		var c = chunks.get(key)
		if c == null:
			# No road chunk there: the nearest one takes it (distance is per sphere).
			var best = INF
			for k in chunks:
				var d = Vector2(k.x - key.x, k.y - key.y).length()
				if d < best:
					best = d
					c = chunks[k]
		if c == null:
			continue
		c.clear.append(sph)
		if c.has("clear_ts"):
			c.clear_ts.append(-1000.0)
			c.clear_qd.append(0)


func toast(text: String) -> void:
	var h = get_tree().get_first_node_in_group("ui_hud")
	if h and h.has_method("toast"):
		h.toast(text, 2.5)
	elif world and world.has_method("message"):
		world.message(text)


# =====================================================================================
# Queries
# =====================================================================================

## Metres from xz to the nearest road's travelled way (0 on a road). INF if
## the network isn't ready or no road is within `radius`.
func road_distance(xz: Vector2, radius := 64.0) -> float:
	if index == null:
		return INF
	return index.distance(xz, radius)


func road_info(xz: Vector2, radius := 64.0) -> Dictionary:
	if index == null:
		return {}
	var n = index.nearest(xz, radius)
	if n.road >= 0:
		var r = plan.roads[n.road]
		n["id"] = r.id
		n["kind"] = r.kind
		n["name"] = r.name
	return n


## Road rectangles (TerrainQuery.building_footprints() format, top = road
## surface + 0.5 m), for placers that test footprints.
func road_footprints() -> Array:
	if index == null:
		return []
	if not has_meta("fp_cache"):
		set_meta("fp_cache", index.footprints())
	return get_meta("fp_cache")
