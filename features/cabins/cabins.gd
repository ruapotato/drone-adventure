extends Node3D
## Log cabins, placed deterministically on a hashed grid (replaces the old
## spawn_city.tscn VoxelInstancer item, its rainbow fog and terrain carving).
##
## - Sites: one candidate cell per CELL metres. Up to CANDIDATES hashed
##   positions per cell are tested against the terrain generator itself
##   (VoxelGeneratorGraph.raycast_sdf_approx, on a worker thread), so sites are
##   known long before terrain or collision exists there. The flattest one
##   under MAX_VARIATION wins. Same SEED -> same cabins every run.
## - Far: every known cabin is one instance of ONE MultiMeshInstance3D with a
##   single-surface impostor mesh (the real cabin merged, ~600 triangles). The
##   impostor shader fades each instance by its own distance.
## - Near: the original portal_home.tscn (physics logs + sky-city portal) is
##   put in the tree when the drone is within NEAR_SPAWN, one step per frame,
##   from a small pool. Its meshes fade in with Godot's visibility range fade
##   while the impostor dithers out.
## - Foundation: each cabin stands on a stone plinth that reaches
##   PLINTH_DEPTH into the ground. No terrain carving.
## - Reward: two crystals per cabin (porch, and inside by the door), once per
##   save (drone.inventory["cabins_looted"]).
##
## Instance once as a child of the "world" node.

const Kit = preload("res://features/cabins/cabin_kit.gd")
const ImpostorShader = preload("res://features/cabins/impostor.gdshader")
const TQ = preload("res://features/terrain/terrain_query.gd")

const SEED := 0x5CAB1
const CELL := 400.0
const CELL_MARGIN := 45.0          # keep candidates this far inside the cell
const KEEP_CHANCE := 0.8           # chance a cell has a cabin at all
const CANDIDATES := 12
const GOOD_VARIATION := 1.4        # stop searching a cell at this flatness (m)
const MAX_VARIATION := 3.0         # ground height spread allowed under the plinth
const SKY_Y := 380.0               # generator rays start here
const HOLE_Y := -99.0              # below this is the underground: not a site

const SCAN_RADIUS := 1100.0        # evaluate cells this close to the drone
const FORGET_RADIUS := 1300.0      # drop impostor instances beyond this
const MM_CAPACITY := 48
const NEAR_SPAWN := 230.0          # full cabin goes into the tree
const NEAR_FREE := 300.0           # ... and out again
const CLEAR_RANGE := 330.0         # keep grass/trees off the plinth
const CLEAR_RADIUS := 10.5
const CLEAR_EVERY := 2.0
const POOL_MAX := 3
const MAX_QUEUED := 2

## Keep cabins away from hand-placed content (x, z, radius).
const AVOID := [
	Vector3(-13, 43, 170),     # spawn pad + features/indoor (house/barn/silo), meadow loop, valley run
	Vector3(143, -28, 70),     # missions: Treeline Slalom on the east slope
	Vector3(215, 20, 25),      # missions: Bramble Hill drop-off
	Vector3(170, -120, 25),    # missions: north ridge hut drop-off
	Vector3(-215, -275, 70),     # exploration: radio tower
	Vector3(375, -125, 70),    # crashed saucer
	Vector3(-500, 250, 60),    # cave mouth
	Vector3(-750, -375, 70),   # elder tree
	Vector3(750, -875, 60),    # lighthouse
	Vector3(75, 20, 25),       # hive: Sinkhole shaft
	Vector3(-300, -80, 25),    # hive: West Rift shaft
	Vector3(42, -151, 45),     # poi: Rochester Covered Bridge
	Vector3(31, 520, 70),      # poi: Sutherlin Main Street
	Vector3(384, 174, 60),     # poi: Calapooya Hills Vineyard
	Vector3(146, -556, 70),    # poi: Umpqua Lumber Co. Mill
	Vector3(-520, 40, 80),     # poi: Cow Creek Trestle
	Vector3(776, -120, 45),    # poi: Illahee Rock Lookout
]

var world: Node = null
var drone: Node3D = null
var terrain: Node3D = null
var generator = null

var sites := {}            # Vector2i cell -> site Dictionary, or null (no cabin)
var _pending := {}         # Vector2i -> true while queued/being evaluated
var _requests := []        # [cell, generator, to_gen] for the worker thread
var _results := []         # filled by the worker thread
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _thread: Thread = null
var _quit := false

var _mmi: MultiMeshInstance3D
var _mm_dirty := false
var _pool := []            # near cabin entries not in the tree
var _jobs := []            # [step, site]
var _pinned = null         # site whose portal was last used
var _tick := 0.0
var _clear_timer := 0.0
var _ready_frames := 0

## Stats for tests.
var stat_spawns := 0
var stat_max_step_usec := 0
var stat_ready_usec := 0
var stat_total_usec := 0
var stat_frames := 0
var stat_prof := {}      # section -> worst microseconds
var stat_eval_usec := 0
var stat_evals := 0


func _ready() -> void:
	var t0 = Time.get_ticks_usec()
	world = _find_world()
	var mat = ShaderMaterial.new()
	mat.shader = ImpostorShader
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = Kit.build_impostor(mat)
	mm.instance_count = MM_CAPACITY
	mm.visible_instance_count = 0
	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "far_cabins"
	_mmi.multimesh = mm
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_mmi.top_level = true
	add_child(_mmi)
	# Two pooled near cabins: enough for the cabin you're at plus the one
	# whose portal you used, so nothing is instantiated in flight.
	_pool.append(Kit.build_near())
	_pool.append(Kit.build_near())
	_thread = Thread.new()
	_thread.start(_worker_loop, Thread.PRIORITY_LOW)
	stat_ready_usec = Time.get_ticks_usec() - t0


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _exit_tree() -> void:
	if _thread != null:
		_mutex.lock()
		_quit = true
		_mutex.unlock()
		_sem.post()
		_thread.wait_to_finish()
		_thread = null
	_pending.clear()
	for e in _pool:
		e.root.free()
	_pool.clear()
	Kit.release_shared()


func _process(delta: float) -> void:
	if not _setup():
		return
	var t0 = Time.get_ticks_usec()
	var dp = drone.global_position
	_collect_results()
	_prof("collect", t0)
	# One near-cabin build step per frame, at most.
	if not _jobs.is_empty():
		var tj = Time.get_ticks_usec()
		var job = _jobs.pop_front()
		_run_job(job)
		_prof("job_" + job[0], tj)
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.2
		var tt = Time.get_ticks_usec()
		_schedule_cells(dp)
		_prof("tick_schedule", tt)
		tt = Time.get_ticks_usec()
		_update_near(dp)
		_prof("tick_near", tt)
		tt = Time.get_ticks_usec()
		_poll_crystals()
		_prof("tick_crystals", tt)
	_clear_timer -= delta
	if _clear_timer <= 0.0:
		_clear_timer = CLEAR_EVERY
		var tc = Time.get_ticks_usec()
		_clear_vegetation(dp)
		_prof("clear", tc)
	if _mm_dirty:
		var tm = Time.get_ticks_usec()
		_rebuild_multimesh(dp)
		_prof("multimesh", tm)
	var us = Time.get_ticks_usec() - t0
	stat_max_step_usec = maxi(stat_max_step_usec, us)
	stat_total_usec += us
	stat_frames += 1


func _prof(key: String, since: int) -> void:
	var us = Time.get_ticks_usec() - since
	if us > stat_prof.get(key, 0):
		stat_prof[key] = us


func _setup() -> bool:
	if generator != null:
		return true
	if world == null:
		world = _find_world()
		if world == null:
			return false
	drone = world.get("drone")
	if drone == null:
		return false
	terrain = world.get_node_or_null("VoxelLodTerrain")
	if terrain == null or terrain.get("generator") == null or not terrain.generator.has_method("raycast_sdf_approx"):
		push_warning("cabins: no VoxelGeneratorGraph on world/VoxelLodTerrain, no cabins")
		set_process(false)
		return false
	# Let the terrain compile its generator first.
	_ready_frames += 1
	if _ready_frames < 3:
		return false
	TQ.warm()  # main thread, before the worker uses the water query
	generator = terrain.generator
	return true


# --- Site search (worker threads) ---------------------------------------------

static func _hash(a: int, b: int, c: int) -> int:
	var h = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return h & 0x7fffffff


func _schedule_cells(dp: Vector3) -> void:
	var r = int(ceil(SCAN_RADIUS / CELL))
	var c0 = Vector2i(floori(dp.x / CELL), floori(dp.z / CELL))
	var best = null
	var best_d = INF
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cell = c0 + Vector2i(dx, dz)
			if sites.has(cell) or _pending.has(cell):
				continue
			var centre = Vector2((cell.x + 0.5) * CELL, (cell.y + 0.5) * CELL)
			var d = centre.distance_to(Vector2(dp.x, dp.z))
			if d < SCAN_RADIUS and d < best_d:
				best_d = d
				best = cell
	if best != null and _pending.size() < MAX_QUEUED:
		# A dedicated thread: WorkerThreadPool.add_task() was seen to block
		# the main thread for up to 9 ms while the voxel threads were busy.
		_pending[best] = true
		_mutex.lock()
		_requests.append([best, generator, terrain.global_transform.affine_inverse()])
		_mutex.unlock()
		_sem.post()


func _collect_results() -> void:
	if _pending.is_empty():
		return
	_mutex.lock()
	var res = _results
	_results = []
	_mutex.unlock()
	for r in res:
		_pending.erase(r.cell)
		stat_eval_usec += r.usec
		stat_evals += 1
		if r.has("pos"):
			r["key"] = "%d,%d" % [r.cell.x, r.cell.y]
			r["xform"] = Transform3D(Basis(Vector3.UP, r.yaw), r.pos)
			r["near"] = null
			r["crystals"] = []
			sites[r.cell] = r
			_mm_dirty = true
		else:
			sites[r.cell] = null


func _worker_loop() -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		var quit = _quit
		var req = _requests.pop_front() if not _requests.is_empty() else null
		_mutex.unlock()
		if quit:
			return
		if req != null:
			_eval_cell(req[0], req[1], req[2])


# Runs on the worker thread: only touches the generator and its arguments.
func _eval_cell(cell: Vector2i, gen, to_gen: Transform3D) -> void:
	var t0 = Time.get_ticks_usec()
	var out = {"cell": cell}
	var rng = RandomNumberGenerator.new()
	rng.seed = _hash(SEED, cell.x, cell.y)
	if rng.randf() < KEEP_CHANCE:
		var best = {}
		for k in CANDIDATES:
			var p = Vector2(cell.x * CELL + rng.randf_range(CELL_MARGIN, CELL - CELL_MARGIN),
					cell.y * CELL + rng.randf_range(CELL_MARGIN, CELL - CELL_MARGIN))
			if _avoided(p):
				continue
			# Never in or beside the river: the whole plinth (and its porch)
			# stays BUILDING_MARGIN from the water.
			if TQ.near_water(p.x, p.y, TQ.BUILDING_MARGIN + Kit.FOOTPRINT_RADIUS):
				continue
			var e = _evaluate(gen, to_gen, p)
			if e.is_empty():
				continue
			if best.is_empty() or e.variation < best.variation:
				best = e
			if e.variation <= GOOD_VARIATION:
				break
		if not best.is_empty():
			out.merge(best)
	out["usec"] = Time.get_ticks_usec() - t0
	_mutex.lock()
	_results.append(out)
	_mutex.unlock()


## Sutherlin (features/town) on the terrain's flat basin (build_umpqua_surface.gd BASIN_X/Z).
const AVOID_RECT := Rect2(-1560, 150, 3090, 1020)


static func _avoided(p: Vector2) -> bool:
	if AVOID_RECT.has_point(p):
		return true
	for a in AVOID:
		if p.distance_to(Vector2(a.x, a.y)) < a.z:
			return true
	return false


## Ground height at (x, z) by generator ray, or NAN.
static func _ground(gen, to_gen: Transform3D, x: float, z: float, top: float, bottom: float, stride: float) -> float:
	var from = to_gen * Vector3(x, top, z)
	var to = to_gen * Vector3(x, bottom, z)
	var d = gen.raycast_sdf_approx(from, to, stride)
	if d < 0.0:
		return NAN
	return top - d


static func _evaluate(gen, to_gen: Transform3D, p: Vector2) -> Dictionary:
	var y = _ground(gen, to_gen, p.x, p.y, SKY_Y, HOLE_Y - 10.0, 1.0)
	if is_nan(y) or y < HOLE_Y:
		return {}
	var yf = _ground(gen, to_gen, p.x, p.y, y + 1.5, y - 1.5, 0.05)
	if not is_nan(yf):
		y = yf
	var lo = y
	var hi = y
	var hi_dir = Vector2(0, -1)
	var hi_ring = -INF
	# 8 points on the footprint edge, 4 half-way in.
	for k in 12:
		var r = Kit.FOOTPRINT_RADIUS if k < 8 else Kit.FOOTPRINT_RADIUS * 0.5
		var a = k * TAU / 8.0 if k < 8 else (k - 8) * TAU / 4.0 + TAU / 8.0
		var o = Vector2(cos(a), sin(a)) * r
		var h = _ground(gen, to_gen, p.x + o.x, p.y + o.y, y + MAX_VARIATION + 1.0, y - MAX_VARIATION - 1.0, 0.1)
		if is_nan(h):
			return {}   # a cliff or a hole
		lo = minf(lo, h)
		hi = maxf(hi, h)
		if hi - lo > MAX_VARIATION:
			return {}
		if k < 8 and h > hi_ring:
			hi_ring = h
			hi_dir = o.normalized()
	# Door (local -Z) faces uphill, so the porch meets the ground.
	var yaw = atan2(-hi_dir.x, -hi_dir.y)
	return {"pos": Vector3(p.x, hi + 0.12, p.y), "yaw": yaw, "variation": hi - lo, "ground_lo": lo}


# --- Far impostors -----------------------------------------------------------------

func _rebuild_multimesh(dp: Vector3) -> void:
	# Fixed-capacity buffer, uploaded in one call; only visible_instance_count
	# changes (re-allocating the MultiMesh on every new site stalled).
	_mm_dirty = false
	var list = []
	for cell in sites:
		var s = sites[cell]
		if s != null and Vector2(s.pos.x, s.pos.z).distance_to(Vector2(dp.x, dp.z)) < FORGET_RADIUS:
			list.append(s)
	var mm = _mmi.multimesh
	var n = mini(list.size(), MM_CAPACITY)
	if list.size() > MM_CAPACITY:
		# Keep the nearest ones.
		list.sort_custom(func(a, b): return a.pos.distance_squared_to(dp) < b.pos.distance_squared_to(dp))
	var buf = PackedFloat32Array()
	buf.resize(MM_CAPACITY * 16)
	for k in n:
		var xf: Transform3D = list[k].xform
		var o = k * 16
		buf[o + 0] = xf.basis.x.x; buf[o + 1] = xf.basis.y.x; buf[o + 2] = xf.basis.z.x; buf[o + 3] = xf.origin.x
		buf[o + 4] = xf.basis.x.y; buf[o + 5] = xf.basis.y.y; buf[o + 6] = xf.basis.z.y; buf[o + 7] = xf.origin.y
		buf[o + 8] = xf.basis.x.z; buf[o + 9] = xf.basis.y.z; buf[o + 10] = xf.basis.z.z; buf[o + 11] = xf.origin.z
		buf[o + 12] = xf.origin.x; buf[o + 13] = xf.origin.y; buf[o + 14] = xf.origin.z; buf[o + 15] = 0.0
	mm.buffer = buf
	mm.visible_instance_count = n
	# The MultiMesh AABB follows the buffer, but be explicit: it spans every site.
	var aabb = AABB()
	for k in n:
		var p = list[k].pos
		var box = AABB(p - Vector3(9, 6, 9), Vector3(18, 14, 18))
		aabb = box if k == 0 else aabb.merge(box)
	_mmi.custom_aabb = aabb


# --- Near cabins -----------------------------------------------------------------

func _update_near(dp: Vector3) -> void:
	var queued = {}
	for j in _jobs:
		queued[j[1]] = true
	var forget = []
	for cell in sites:
		var centre = Vector2((cell.x + 0.5) * CELL, (cell.y + 0.5) * CELL)
		var s = sites[cell]
		if s == null:
			if centre.distance_to(Vector2(dp.x, dp.z)) > FORGET_RADIUS:
				forget.append(cell)
			continue
		var d = s.pos.distance_to(dp)
		if s.near == null and d < NEAR_SPAWN and not queued.has(s):
			_jobs.append(["build", s])
		elif s.near != null and d > NEAR_FREE and s != _pinned:
			_despawn(s)
		if s.near != null and s.near.cube != null:
			s.near.cube.process_mode = Node.PROCESS_MODE_INHERIT if d < Kit.PORTAL_ANIM_RANGE else Node.PROCESS_MODE_DISABLED
		if d > FORGET_RADIUS and s.near == null and not queued.has(s):
			forget.append(cell)
	# Far behind us: forget (it is re-found, identically, if we come back).
	for cell in forget:
		if sites[cell] != null:
			_mm_dirty = true
		sites.erase(cell)


func _run_job(job: Array) -> void:
	var s = job[1]
	var t0 = Time.get_ticks_usec()
	match job[0]:
		"build":
			if s.near != null:
				return
			var e = _pool.pop_back() if not _pool.is_empty() else null
			if e == null:
				e = Kit.build_near()          # ~0.7 ms, only when the pool is dry
				e["fresh"] = true
			else:
				Kit.reset_near(e)
			s.near = e
			_jobs.push_front(["add", s])
		"add":
			var e = s.near
			if e == null or e.root.is_inside_tree():
				return
			e.root.transform = s.xform
			add_child(e.root)
			if not e.get("connected", false):
				e["connected"] = true
				if e.tp3:
					e.tp3.body_entered.connect(_on_portal_used.bind(e))
				if e.tp4:
					e.tp4.body_entered.connect(_on_portal_return.bind(e))
			_update_portals()
			stat_spawns += 1
			_jobs.push_front(["crystal", s, 0])
		"crystal":
			# One crystal per frame.
			var k: int = job[2]
			if s.near != null and k < Kit.CRYSTAL_SPOTS.size():
				_spawn_crystal(s, k)
				_jobs.push_front(["crystal", s, k + 1])


func _despawn(s: Dictionary) -> void:
	var e = s.near
	s.near = null
	for c in s.crystals:
		if is_instance_valid(c.node) and not c.node.collected:
			c.node.queue_free()
	s.crystals = []
	if e.root.is_inside_tree():
		remove_child(e.root)
	if _pool.size() < POOL_MAX:
		_pool.append(e)
	else:
		e.root.queue_free()
	_update_portals()


func _on_portal_used(body: Node, e: Dictionary) -> void:
	if body != drone:
		return
	for cell in sites:
		var s = sites[cell]
		if s != null and s.near == e:
			_pinned = s
	_update_portals.call_deferred()


## tp_city.gd drops the returning drone at TP3 + (TP4 - drone), which is
## 0-2.7 m below the cabin floor, i.e. inside the plinth. Move it onto the
## porch instead, facing out.
func _on_portal_return(body: Node, e: Dictionary) -> void:
	if body != drone or not e.tp4.monitoring:
		return
	_land_on_porch.call_deferred(e)


func _land_on_porch(e: Dictionary) -> void:
	if not e.root.is_inside_tree():
		return
	var xf: Transform3D = e.root.global_transform
	drone.global_position = xf * Kit.RETURN_SPOT
	drone.global_rotation = Vector3(0, xf.basis.get_euler().y, 0)   # door faces local -Z, so does the drone
	if drone is RigidBody3D:
		drone.linear_velocity = Vector3.ZERO
		drone.angular_velocity = Vector3.ZERO
	if drone.has_method("reset_physics_interpolation"):
		drone.reset_physics_interpolation()


## The Candy City's return arch (features/candy_city/candy_city.gd
## return_home): puts the drone on the porch of the cabin it went up from;
## failing that (a reload in the city, the cabin long forgotten) the known
## cabin nearest the landing pad, loaded on the spot. False if no cabin is
## known at all.
func return_from_city() -> bool:
	if drone == null:
		return false
	var s = _pinned
	if s == null:
		var from: Vector3 = world.spawn.global_position if world.get("spawn") is Node3D else Vector3.ZERO
		var best = INF
		for cell in sites:
			var c = sites[cell]
			if c != null and Vector2(c.pos.x - from.x, c.pos.z - from.z).length() < best:
				best = Vector2(c.pos.x - from.x, c.pos.z - from.z).length()
				s = c
	if s == null:
		return false
	if s.near == null:
		_run_job(["build", s])
	if s.near == null:
		return false
	if not s.near.root.is_inside_tree():
		_run_job(["add", s])
	_pinned = s
	_update_portals()
	_land_on_porch(s.near)
	return true


## Only one cabin's city-side portal (TP4) listens, so the way back from the
## sky city always leads to the cabin you came from (or the newest one).
func _update_portals() -> void:
	var active = null
	if _pinned != null and _pinned.near != null:
		active = _pinned.near
	else:
		for cell in sites:
			var s = sites[cell]
			if s != null and s.near != null:
				active = s.near
	for cell in sites:
		var s = sites[cell]
		if s != null and s.near != null and s.near.tp4 != null:
			s.near.tp4.set_deferred("monitoring", s.near == active)


# --- Crystals -------------------------------------------------------------------------

func _looted() -> Array:
	if drone == null or not (drone.get("inventory") is Dictionary):
		return []
	if not (drone.inventory.get("cabins_looted") is Array):
		drone.inventory["cabins_looted"] = []
	return drone.inventory["cabins_looted"]


func _spawn_crystal(s: Dictionary, k: int) -> void:
	if not world.has_method("add_crystal_to_world"):
		return
	var id = "%s#%d" % [s.key, k]
	if _looted().has(id):
		return
	var rng = RandomNumberGenerator.new()
	rng.seed = _hash(SEED + 1 + k, s.cell.x, s.cell.y)
	# Porch crystal: small. Inside, by the door: worth flying in for.
	var value = rng.randi_range(25, 60) if k == 0 else rng.randi_range(80, 160)
	var before = world.get_child_count()
	world.add_crystal_to_world(value, s.xform * Kit.CRYSTAL_SPOTS[k])
	if world.get_child_count() > before:
		s.crystals.append({"id": id, "node": world.get_child(world.get_child_count() - 1)})


func _poll_crystals() -> void:
	for cell in sites:
		var s = sites[cell]
		if s == null or s.crystals.is_empty():
			continue
		for c in s.crystals.duplicate():
			if not is_instance_valid(c.node) or c.node.collected:
				if is_instance_valid(c.node) and c.node.collected:
					var looted = _looted()
					if not looted.has(c.id):
						looted.append(c.id)
						if drone.has_method("save_game"):
							drone.save_game()
				s.crystals.erase(c)


# --- Vegetation -------------------------------------------------------------------------

func _clear_vegetation(dp: Vector3) -> void:
	var instancers = []
	for path in ["VoxelLodTerrain/VoxelInstancer", "VoxelLodTerrain2/VoxelInstancer"]:
		var inst = world.get_node_or_null(path)
		if inst != null and inst.has_method("remove_instances_in_sphere"):
			instancers.append(inst)
	for cell in sites:
		var s = sites[cell]
		if s == null or s.pos.distance_to(dp) > CLEAR_RANGE:
			continue
		# Instances come back when their voxel block reloads, so repeat.
		for inst in instancers:
			inst.remove_instances_in_sphere(s.xform * Vector3(0, 0, -1.0), CLEAR_RADIUS)


## For tests and other features: cabin sites known so far (world positions).
## Cabin footprints for TerrainQuery.building_footprints() (hoop trails
## keep their lines out of them).
func footprints() -> Array:
	var out = []
	for cell in sites:
		var st = sites[cell]
		if st != null:
			out.append({"id": "cabin_" + st.key, "xz": Vector2(st.pos.x, st.pos.z),
				"half": Vector2(Kit.FOOTPRINT_RADIUS, Kit.FOOTPRINT_RADIUS), "yaw": st.yaw, "top": st.pos.y + 7.0})
	return out


func get_site_positions() -> Array:
	var out = []
	for cell in sites:
		if sites[cell] != null:
			out.append(sites[cell].pos)
	return out
