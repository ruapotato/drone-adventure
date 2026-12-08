extends Node3D
## Hand-crafted points of interest around the Umpqua valley, each built
## around tight whoop flying: a red covered bridge, a small-town main
## street, a hillside vineyard, a lumber mill with a wigwam burner, a
## railroad trestle with a train, and a fire lookout on the highest summit.
##
## Instance features/poi/poi.tscn once as a child of the "world" node.
##
## Every POI script (features/poi/sites/*.gd) is static, like the indoor
## structures: it finds its own site on the terrain (deterministic samples of
## the surface function through features/terrain/terrain_query.gd, so it
## works before any terrain has streamed in), then builds its geometry into
## features/indoor/builder.gd (one baked mesh + one glow mesh, plain box
## collision) and returns a spec: gaps, a time-trial line, hidden crystals,
## landing spots, moving parts.
##
## Streaming: a cheap far proxy (a handful of boxes, one draw call) is made
## as soon as the site is known; the full POI is built when the drone first
## comes within its build range (one POI per frame), then added to / removed
## from the tree by distance. Terrain edits (flattening a pad, a railway cut)
## run once per session through a VoxelViewer at the site (data only) while
## the drone is still far away, so the player never sees the ground move.
## The copy and paste are on the main thread, the rewrite on a worker.
##
## Challenges, per POI:
##   gaps         marked openings: "GAP!" toast, a small crystal reward the
##                first time, a bonus for each new personal-best speed
##   time trial   a short ring line (poi_trial.gd); pay = difficulty x
##                seconds saved against your best (par on the first finish)
##   collectibles hidden crystals (world.add_crystal_to_world), once per save
##   landings     (lookout) land on the catwalk for a one-time reward
##
## Saved in drone.inventory["poi"] (then drone.save_game()):
##   "discovered": [poi ids]
##   "gaps":       {"<poi>/<gap>": best speed through it in km/h}
##   "trials":     {"<poi>": best time in seconds}
##   "found":      ["<poi>/<crystal id>", "<poi>/landing/<id>", ...]
##
## HUD contract (for features/ui): this node is in group "poi" and offers
##   get_status() -> Dictionary
##     "discovered": int            POIs discovered in this save
##     "total": int                 POIs in the world
##     "nearest_id": String         nearest undiscovered POI ("" = none left)
##     "nearest_title": String      e.g. "Rochester Covered Bridge"
##     "nearest_position": Vector3  its marker (world); null if none left
##     "nearest_distance": float    metres from the drone (INF if none)
##     "here": String               id of the POI the drone is at ("" = none)
##     "trial": Dictionary          {} or {"poi", "name", "ring", "rings",
##                                  "time", "target": Vector3} while racing
##     "list": Array                every POI: {"id", "title", "position",
##                                  "discovered", "distance"}
## and talks to the unified HUD (group "ui_hud"): banner() on discovery,
## toast() for gaps / trials / pickups, set_activity("poi_trial", ...) while a
## time trial runs. Without the HUD it falls back to world.message().

const Builder = preload("res://features/indoor/builder.gd")
const Ground = preload("res://features/indoor/ground.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const TrialScript = preload("res://features/poi/poi_trial.gd")
const Edit = preload("res://features/poi/poi_edit.gd")

const SITES := [
	{"id": "covered_bridge", "script": "res://features/poi/sites/covered_bridge.gd", "xz": Vector2(46, -158)},
	{"id": "main_street", "script": "res://features/poi/sites/main_street.gd", "xz": Vector2(31, 520)},
	{"id": "vineyard", "script": "res://features/poi/sites/vineyard.gd", "xz": Vector2(384, 164)},
	{"id": "lumber_mill", "script": "res://features/poi/sites/lumber_mill.gd", "xz": Vector2(146, -556)},
	{"id": "trestle", "script": "res://features/poi/sites/trestle.gd", "xz": Vector2(-520, 40)},
	{"id": "lookout", "script": "res://features/poi/sites/lookout.gd", "xz": Vector2(776, -120)},
]

const SAVE_KEY := "poi"
const TICK := 0.25
const DEFAULT_BUILD_RANGE := 420.0
const UNLOAD_EXTRA := 120.0         # removed from the tree this far beyond the build range
## Terrain edits are tried inside this range; they happen once the voxel
## data there is loaded (editable), which is only near the drone. (Adding a
## second VoxelViewer to load it earlier breaks the LOD terrain around the
## drone in this voxel build, so don't.)
const EDIT_RANGE := 260.0
const NEAR_RANGE := 160.0           # gaps, crystals, vegetation clearing
const CRYSTAL_RANGE := 140.0
const SNAP_RANGE := 120.0
const CLEAR_EVERY := 30.0             # on arrival, then again now and then (instances only return on block reloads)
const CLEAR_SPHERE := 6.0
const CLEAR_PER_TICK := 2
const GAP_COOLDOWN := 1.2
const GAP_BEST_BONUS := 3           # crystals for a new personal-best speed through a gap
const DISCOVER_BONUS := 10
const KEEP_OUT := [                 # (x, z, radius): other features' sites
	Vector3(-13.5, 43.2, 150.0),    # spawn pad + farm buildings
	Vector3(75, 20, 40), Vector3(-300, -80, 40),   # hive shafts
	Vector3(-215, -275, 80), Vector3(375, -125, 80), Vector3(-500, 250, 70),
	Vector3(-750, -375, 80), Vector3(750, -875, 70), # exploration landmarks
]

var world: Node = null
var drone: Node3D = null
var ui: Node = null
var states: Array = []              # one Dictionary per SITES entry
var active_trial = null

var _setup_done := false
var _resolve_i := 0
var _build_queue: Array = []
## Site finding and building run on a WorkerThreadPool task (everything is
## made off-tree, which is thread-safe), one job at a time; the main thread
## only attaches the result. Set false to do it inline (tests, debugging).
var threaded := true
var _job_id := -1
var _job_kind := ""
var _job_state = null
var _job_result = null
var _edit_queue: Array = []         # [state, prepared edit job]
var _tick := 0.0
var _players := {}
var _streams := {}

## Stats for tests / the frame-cost report.
var stat_build_usec := {}           # id -> microseconds to build
var stat_resolve_usec := {}
var stat_attach_usec := {}
var stat_paid := 0                  # crystals paid by POIs this session
var stat_edit_usec := 0             # worst main-thread paste
var stat_edits: Array = []          # [id, buffer size, paste usec, changed]
var stat_prof := {}                 # section -> worst microseconds          # id -> main-thread microseconds to attach a built POI
var stat_max_frame_usec := 0
var stat_total_usec := 0
var stat_frames := 0


func _ready() -> void:
	add_to_group("poi")
	# Shared materials are created here, so worker-thread builds only read the cache.
	Builder.material("solid")
	Builder.material("glow")
	for def in SITES:
		if not ResourceLoader.exists(def.script):
			push_warning("poi: missing " + def.script)
			continue
		def = def.duplicate()
		def.script = load(def.script)
		states.append({
			"id": def.id, "def": def, "script": def.script, "site": {}, "resolved": false,
			"root": null, "in_tree": false, "far": null, "spec": {}, "gaps": [], "trial": null,
			"crystals_spawned": false, "edits_done": false,
			"clear_in": 0.0, "snapped": false, "dist": INF, "near": false, "updaters": [],
			"gap_cool": {}, "landing_t": {}, "edits_left": [], "edit_busy": false, "edits_started": false,
		})
	for s in states:
		var c = s.script.get_script_constant_map()
		s.build_range = float(c.get("BUILD_RANGE", DEFAULT_BUILD_RANGE))
		s.far_range = float(c.get("FAR_RANGE", 1400.0))
		s.discover_radius = float(c.get("DISCOVER_RADIUS", 45.0))
		s.title = str(c.get("TITLE", s.id))
		s.blurb = str(c.get("BLURB", ""))


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _exit_tree() -> void:
	if _job_id >= 0:
		preload("res://features/indoor/offthread.gd").wait_task(_job_id)   # (not wait_for_task_completion alone: see offthread.gd)
		_job_id = -1
	for s in states:
		if s.root != null and not s.in_tree and is_instance_valid(s.root):
			s.root.free()
		s.root = null


func _setup() -> bool:
	if _setup_done:
		return true
	if world == null:
		world = _find_world()
		if world == null:
			return false
	drone = world.get("drone")
	if drone == null or not (drone.get("inventory") is Dictionary):
		return false
	_inv()
	TQ.warm()
	_setup_done = true
	return true


# --- Saved state ------------------------------------------------------------------

func _inv() -> Dictionary:
	var inv: Dictionary = drone.inventory
	var p = inv.get(SAVE_KEY)
	if not (p is Dictionary):
		p = {}
		inv[SAVE_KEY] = p
	for k in ["discovered", "found"]:
		if not (p.get(k) is Array):
			p[k] = []
	for k in ["gaps", "trials"]:
		if not (p.get(k) is Dictionary):
			p[k] = {}
	return p


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


func is_discovered(id: String) -> bool:
	return drone != null and id in _inv().discovered


func trial_best(id: String):
	if drone == null:
		return null
	var v = _inv().trials.get(id)
	return float(v) if v != null else null


func _pay(amount: int) -> void:
	if amount <= 0 or drone == null:
		return
	stat_paid += amount
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + amount


# --- HUD / sound ---------------------------------------------------------------------

func _hud():
	if ui == null or not is_instance_valid(ui):
		ui = get_tree().get_first_node_in_group("ui_hud")
	return ui


func toast(text: String, seconds := 0.0) -> void:
	var h = _hud()
	if h:
		h.toast(text, seconds)
	elif world and world.has_method("message"):
		world.message(text)


func banner(title: String, sub := "") -> void:
	var h = _hud()
	if h:
		h.banner(title, sub)
	elif world and world.has_method("message"):
		world.message(title + ("  " + sub if sub != "" else ""))


func sound(kind: String) -> void:
	if not _streams.has(kind):
		_streams[kind] = _make_stream(kind)
	var p: AudioStreamPlayer = _players.get(kind)
	if p == null:
		p = AudioStreamPlayer.new()
		p.name = "cue_" + kind
		p.stream = _streams[kind]
		p.volume_db = -6.0
		if AudioServer.get_bus_index(&"UI") >= 0:
			p.bus = &"UI"
		add_child(p)
		_players[kind] = p
	p.play()


static func _make_stream(kind: String) -> AudioStreamWAV:
	var rate = 22050
	var notes = {"gate": [[1046.0, 0.07]], "start": [[523.0, 0.12], [784.0, 0.18]],
		"finish": [[784.0, 0.1], [988.0, 0.1], [1318.0, 0.25]], "fail": [[330.0, 0.15], [247.0, 0.3]],
		"gap": [[880.0, 0.06], [1318.0, 0.06], [1760.0, 0.14]], "pickup": [[1568.0, 0.08], [2093.0, 0.12]]}.get(kind, [[880.0, 0.1]])
	var bytes = PackedByteArray()
	var total = 0
	for nt in notes:
		total += int(nt[1] * rate)
	bytes.resize(total * 2)
	var k = 0
	for nt in notes:
		var n = int(nt[1] * rate)
		for i in n:
			var t = float(i) / rate
			var env = minf(1.0, t * 300.0) * exp(-t * 4.0 / nt[1])
			var s = sin(TAU * nt[0] * t) * 0.8 + sin(TAU * nt[0] * 2.0 * t) * 0.2
			bytes.encode_s16(k * 2, int(s * env * 0.4 * 32000.0))
			k += 1
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = bytes
	return w


# --- Main loop -----------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _setup():
		return
	var t0 = Time.get_ticks_usec()
	_run_jobs()
	_prof("jobs", t0)
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK
		var t1 = Time.get_ticks_usec()
		_tick_all()
		_prof("tick", t1)
	_update_landings(delta)
	var us = Time.get_ticks_usec() - t0
	stat_max_frame_usec = maxi(stat_max_frame_usec, us)
	stat_total_usec += us
	stat_frames += 1


func _prof(key: String, since: int) -> void:
	var us = Time.get_ticks_usec() - since
	if us > int(stat_prof.get(key, 0)):
		stat_prof[key] = us


func _physics_process(_delta: float) -> void:
	if not _setup_done or not is_instance_valid(drone):
		return
	var p: Vector3 = drone.global_position
	for s in states:
		if s.near and s.in_tree:
			_check_gaps(s, p)
	_last_pos = p


var _last_pos = null


func _run_jobs() -> void:
	if _job_id >= 0:
		if not WorkerThreadPool.is_task_completed(_job_id):
			return
		WorkerThreadPool.wait_for_task_completion(_job_id)
		_job_id = -1
		_finish_job()
		return
	if not _edit_queue.is_empty():
		var item = _edit_queue.pop_front()
		_start_job("edit", item[0], _job_edit.bind(item[1]))
	elif _resolve_i < states.size():
		var s = states[_resolve_i]
		_resolve_i += 1
		_start_job("resolve", s, _job_resolve.bind(s.script, s.def.xz, s.id, s.far_range, s.build_range))
	elif not _build_queue.is_empty():
		var s = _build_queue.pop_front()
		_start_job("build", s, _job_build.bind(s.script, s.site.duplicate(true), s.id, s.build_range))


func _start_job(kind: String, s: Dictionary, job: Callable) -> void:
	_job_kind = kind
	_job_state = s
	_job_result = null
	if threaded:
		_job_id = WorkerThreadPool.add_task(job, false, "poi " + kind + " " + s.id)
	else:
		job.call()
		_finish_job()


func _finish_job() -> void:
	var s = _job_state
	var r = _job_result
	_job_state = null
	_job_result = null
	if r == null:
		return
	if _job_kind == "resolve":
		_finish_resolve(s, r)
	elif _job_kind == "edit":
		var t0 = Time.get_ticks_usec()
		Edit.apply(world, r.job)
		var us = Time.get_ticks_usec() - t0
		stat_edit_usec = maxi(stat_edit_usec, us)
		stat_edits.append([s.id, r.job.size, us, r.job.changed])
		s.edit_busy = false
		if not s.edits_left.is_empty():
			s.edits_left.pop_front()
	else:
		_finish_build(s, r)


## Worker thread: rewrite a copied terrain buffer.
func _job_edit(job: Dictionary) -> void:
	Edit.compute(job)
	_job_result = {"job": job}


## Worker thread: find the site and make the far proxy (off-tree).
func _job_resolve(script, xz: Vector2, id: String, far_range: float, build_range: float) -> void:
	var t0 = Time.get_ticks_usec()
	var site: Dictionary = script.find_site(xz, self)
	var far = null
	if not site.is_empty() and script.has_method("build_far"):
		far = Node3D.new()
		far.name = id + "_far"
		var b = Builder.new(far, null, hash(id) + 7)
		b.jitter = 0.0
		b.visibility_end = far_range
		script.build_far(b, site)
		b.finish()
		for c in far.get_children():
			if c is GeometryInstance3D:
				c.visibility_range_begin = maxf(0.0, build_range - 60.0)
				c.visibility_range_begin_margin = 30.0
				c.visibility_range_end_margin = 50.0
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_job_result = {"site": site, "far": far, "usec": Time.get_ticks_usec() - t0}


func _finish_resolve(s: Dictionary, r: Dictionary) -> void:
	stat_resolve_usec[s.id] = r.usec
	var site: Dictionary = r.site
	if site.is_empty():
		push_warning("poi: no site found for " + s.id)
		return
	s.site = site
	s.resolved = true
	s.xform = Transform3D(Basis(Vector3.UP, float(site.get("yaw", 0.0))), site.origin)
	s.marker = s.xform * (site.get("marker", Vector3(0, 6, 0)) as Vector3)
	if r.far != null:
		add_child(r.far)
		r.far.global_transform = s.xform
		s.far = r.far


## Worker thread: build the whole POI off-tree.
func _job_build(script, site: Dictionary, id: String, build_range: float) -> void:
	var t0 = Time.get_ticks_usec()
	var root = Node3D.new()
	root.name = id
	var body = StaticBody3D.new()
	body.name = "collision"
	root.add_child(body)
	var b = Builder.new(root, body, hash(id))
	b.visibility_end = build_range + 60.0
	var spec: Dictionary = script.build(b, site)
	b.finish()
	_job_result = {"root": root, "spec": spec, "usec": Time.get_ticks_usec() - t0}


func _finish_build(s: Dictionary, r: Dictionary) -> void:
	var t0 = Time.get_ticks_usec()
	var root: Node3D = r.root
	var spec: Dictionary = r.spec
	if spec.has("probe"):
		_add_probe(root, spec)
	s.spec = spec
	s.root = root
	root.transform = global_transform.affine_inverse() * s.xform
	add_child(root)
	s.in_tree = true
	if spec.has("trial"):
		var tr = TrialScript.new()
		tr.setup(self, s.id, spec.trial)
		root.add_child(tr)
		s.trial = tr
	s.updaters = spec.get("updaters", [])
	for u in s.updaters:
		if u.get_parent() == null:
			root.add_child(u)
		if u.has_method("setup_poi"):
			u.setup_poi(self, s)
	_compute_gaps(s)
	stat_build_usec[s.id] = r.usec
	stat_attach_usec[s.id] = Time.get_ticks_usec() - t0


func _add_probe(root: Node3D, spec: Dictionary) -> void:
	for box in (spec.probe if spec.probe is Array else [spec.probe]):
		var probe = ReflectionProbe.new()
		probe.size = box.size
		probe.position = box.get_center()
		probe.interior = true
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		probe.ambient_color = spec.get("ambient", Color(1.0, 0.9, 0.78))
		probe.ambient_color_energy = spec.get("ambient_energy", 0.6)
		probe.blend_distance = 0.3
		probe.intensity = 0.5
		probe.max_distance = box.size.length()
		root.add_child(probe)


func _compute_gaps(s: Dictionary) -> void:
	s.gaps = []
	var rx: Transform3D = s.root.global_transform
	for g in s.spec.get("gaps", []):
		var xf: Transform3D = rx * g.xf
		s.gaps.append({"id": s.id + "/" + g.id, "name": g.name, "xf": xf, "inv": xf.affine_inverse(),
			"hw": g.hw, "hh": g.hh, "reward": int(g.get("reward", 15))})


func _tick_all() -> void:
	if not is_instance_valid(drone):
		return
	var dp: Vector3 = drone.global_position
	for s in states:
		if not s.resolved:
			continue
		var o: Vector3 = s.xform.origin
		var d = Vector2(dp.x - o.x, dp.z - o.z).length()
		s.dist = d
		# Stream the full POI in and out.
		if s.root == null:
			# Not while its build job is already running, or it got built twice
			# (duplicate Main Street with doubled draw cost and twin glass).
			if d < s.build_range and not (s in _build_queue) and _job_state != s:
				_build_queue.append(s)
		elif s.in_tree and d > s.build_range + UNLOAD_EXTRA and (active_trial == null or active_trial != s.trial):
			remove_child(s.root)
			s.in_tree = false
		elif not s.in_tree and d < s.build_range + 20.0:
			add_child(s.root)
			s.in_tree = true
		var te = Time.get_ticks_usec()
		_tick_edits(s, d)
		_prof("edits_tick", te)
		s.near = s.in_tree and d < NEAR_RANGE
		if not s.in_tree:
			continue
		var tu = Time.get_ticks_usec()
		if s.trial:
			s.trial.tick(dp)
		for u in s.updaters:
			if is_instance_valid(u):
				u.poi_tick(dp, d)
		_prof("updaters", tu)
		if d < NEAR_RANGE:
			s.clear_in -= TICK
			if s.clear_in <= 0.0:
				s.clear_in = CLEAR_EVERY
				_clear_vegetation(s)
			var tc = Time.get_ticks_usec()
			_clear_step(s)
			_prof("clear", tc)
		if not s.crystals_spawned and d < CRYSTAL_RANGE:
			var tk = Time.get_ticks_usec()
			_spawn_crystals(s)
			_prof("crystals", tk)
		if not s.snapped and d < SNAP_RANGE:
			var ts = Time.get_ticks_usec()
			_try_snap(s)
			_prof("snap", ts)
		if not is_discovered(s.id):
			var dm = dp.distance_to(s.marker)
			if dm < s.discover_radius or (d < s.discover_radius * 0.8 and dp.y < s.marker.y + 25.0):
				var tdc = Time.get_ticks_usec()
				discover(s)
				_prof("discover", tdc)


# --- Terrain edits / vegetation --------------------------------------------------------

func _tick_edits(s: Dictionary, d: float) -> void:
	if s.edits_done:
		return
	var edits: Array = s.site.get("edits", [])
	if edits.is_empty():
		s.edits_done = true
		return
	if d > EDIT_RANGE or has_meta("noedit") or world.get("dirt_vt") == null:
		return
	if not s.edits_started:
		s.edits_started = true
		s.edits_left = edits.duplicate()
	# One edit at a time: copy here once the terrain data there is loaded
	# (editable), rewrite on a worker, paste when done.
	if not s.edits_left.is_empty() and not s.edit_busy:
		var job = Edit.prepare(world, s.edits_left[0])
		if not job.is_empty():
			s.edit_busy = true
			_edit_queue.append([s, job])
	if s.edits_left.is_empty() and not s.edit_busy:
		s.edits_done = true


## Generated grass/trees come back whenever their voxel block reloads, so
## the footprints are cleared again every CLEAR_EVERY seconds while the
## drone is around. VoxelInstancer only removes spheres, and each call is
## costly, so the spheres covering the footprints are queued and done a few
## per tick.
func _clear_vegetation(s: Dictionary) -> void:
	if not s.get("clear_q", []).is_empty():
		return
	var q = []
	for c in s.site.get("clear", []):
		var half: Vector2 = (c.half as Vector2) + Vector2.ONE * float(c.get("yard", 2.0))
		var bs = Basis(Vector3.UP, float(c.get("yaw", 0.0)))
		var step = CLEAR_SPHERE * 1.38
		var nx = maxi(1, int(ceil(half.x * 2.0 / step)))
		var nz = maxi(1, int(ceil(half.y * 2.0 / step)))
		for i in nx:
			for j in nz:
				var l = Vector3(-half.x + (i + 0.5) * half.x * 2.0 / nx, 0, -half.y + (j + 0.5) * half.y * 2.0 / nz)
				q.append((c.center as Vector3) + bs * l)
	s.clear_q = q


func _clear_step(s: Dictionary) -> void:
	var q: Array = s.get("clear_q", [])
	if q.is_empty():
		return
	var inst = world.get_node_or_null("VoxelLodTerrain/VoxelInstancer")
	if inst == null or not inst.has_method("remove_instances_in_sphere"):
		q.clear()
		return
	for k in mini(CLEAR_PER_TICK, q.size()):
		inst.remove_instances_in_sphere(q.pop_back(), CLEAR_SPHERE)


## Once the drone is near, compare the real terrain collision under the
## POI's snap points with where the generator put them, and move the POI
## by the median difference (sites without snap points sit on deep
## foundations, or on ground flattened to their floor, and skip this).
func _try_snap(s: Dictionary) -> void:
	var pts: Array = s.spec.get("snap_points", [])
	if pts.is_empty():
		s.snapped = true
		return
	var space = get_world_3d().direct_space_state
	var diffs = []
	for lp in pts:
		var wp: Vector3 = s.root.global_transform * (lp as Vector3)
		var y = Ground.ray_terrain(space, wp.x, wp.z, wp.y + 30.0, wp.y - 30.0)
		if not is_nan(y):
			diffs.append(y - wp.y)
	if diffs.size() * 2 < pts.size():
		return
	s.snapped = true
	diffs.sort()
	var dy = diffs[diffs.size() / 2]
	if absf(dy) < 0.25 or absf(dy) > 3.0:
		return
	s.root.global_position.y += dy
	s.xform.origin.y += dy
	s.marker.y += dy
	_compute_gaps(s)
	if s.trial:
		s.trial.refresh()


# --- Discovery ------------------------------------------------------------------------

func discover(s: Dictionary) -> void:
	var inv = _inv()
	if s.id in inv.discovered:
		return
	inv.discovered.append(s.id)
	_pay(DISCOVER_BONUS)
	_save()
	var n = inv.discovered.size()
	banner("Discovered: " + s.title, "%s   (+%d crystals, %d/%d places)" % [s.blurb, DISCOVER_BONUS, n, states.size()])


# --- Gaps -----------------------------------------------------------------------------

func _check_gaps(s: Dictionary, p: Vector3) -> void:
	if _last_pos == null or p.distance_to(_last_pos) > 4.0:
		return
	var now = Time.get_ticks_msec() / 1000.0
	for g in s.gaps:
		var a: Vector3 = g.inv * _last_pos
		var c: Vector3 = g.inv * p
		if (a.z < 0.0) == (c.z < 0.0):
			continue
		var t = a.z / (a.z - c.z)
		var q = a.lerp(c, t)
		if absf(q.x) > g.hw or absf(q.y) > g.hh:
			continue
		if now - float(s.gap_cool.get(g.id, -100.0)) < GAP_COOLDOWN:
			continue
		s.gap_cool[g.id] = now
		_on_gap(g, drone.linear_velocity.length() * 3.6)


func _on_gap(g: Dictionary, kmh: float) -> void:
	if drone.get("dead"):
		return
	var inv = _inv()
	var best = inv.gaps.get(g.id)
	var text = "GAP!  %s   %d km/h" % [g.name, roundi(kmh)]
	var pay = 0
	if best == null:
		pay = int(g.reward)
		text += "\nFirst time: +%d crystals" % pay
	elif kmh > float(best) + 0.5:
		pay = GAP_BEST_BONUS
		text += "\nNew best (was %d km/h): +%d" % [roundi(float(best)), pay]
	else:
		text += "   (best %d)" % roundi(float(best))
	if best == null or kmh > float(best):
		inv.gaps[g.id] = snappedf(kmh, 0.1)
	_pay(pay)
	if pay > 0:
		_save()
	sound("gap")
	toast(text, 2.6)


# --- Crystals ---------------------------------------------------------------------------

func _spawn_crystals(s: Dictionary) -> void:
	s.crystals_spawned = true
	if not world.has_method("add_crystal_to_world"):
		return
	var found: Array = _inv().found
	for c in s.spec.get("crystals", []):
		var cid = s.id + "/" + str(c[0])
		if cid in found:
			continue
		world.add_crystal_to_world(int(c[2]), s.root.to_global(c[1]))
		var crystal = world.get_child(world.get_child_count() - 1)
		if crystal is Area3D and "value" in crystal:
			crystal.scale = Vector3.ONE * float(c[3] if c.size() > 3 else 0.45)
			var shatter = crystal.get_node_or_null("shatter_sound")
			if shatter:
				shatter.stop()
			crystal.body_entered.connect(_on_crystal_body.bind(s, cid, crystal, str(c[4]) if c.size() > 4 else ""))


func _on_crystal_body(body, s: Dictionary, cid: String, crystal: Node, note: String) -> void:
	if body != drone:
		return
	var found: Array = _inv().found
	if cid in found:
		return
	found.append(cid)
	_save()
	if note != "":
		toast(note, 3.5)
	var left = crystals_left(s)
	if left == 0 and not s.spec.get("crystals", []).is_empty():
		toast("%s: every hidden crystal found!" % s.title, 3.0)
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(crystal):
			crystal.queue_free())


func crystals_left(s: Dictionary) -> int:
	var found: Array = _inv().found
	var n = 0
	for c in s.spec.get("crystals", []):
		if not (s.id + "/" + str(c[0])) in found:
			n += 1
	return n


# --- Landings ---------------------------------------------------------------------------

func _update_landings(delta: float) -> void:
	if not is_instance_valid(drone):
		return
	for s in states:
		if not s.near:
			continue
		for l in s.spec.get("landings", []):
			var lid = s.id + "/landing/" + str(l.id)
			if lid in _inv().found:
				continue
			var lp = s.root.to_local(drone.global_position)
			var resting = (l.aabb as AABB).has_point(lp) and drone.linear_velocity.length() < 0.5
			var t = float(s.landing_t.get(lid, 0.0))
			t = t + delta if resting else 0.0
			s.landing_t[lid] = t
			if t > 1.0:
				_inv().found.append(lid)
				_pay(int(l.reward))
				_save()
				sound("finish")
				banner(str(l.title), "%s  +%d crystals" % [str(l.get("sub", "")), int(l.reward)])


# --- Time trials --------------------------------------------------------------------------

func can_start_trial(trial) -> bool:
	if active_trial != null and active_trial != trial:
		return false
	var missions = world.get_node_or_null("missions") if world else null
	if missions != null and missions.get("activity") != null:
		return false
	return true


func trial_started(trial) -> void:
	active_trial = trial


func trial_hud(trial, timer: String, info: String, target: Vector3, label: String) -> void:
	var h = _hud()
	if h and h.has_method("set_activity"):
		h.set_activity("poi_trial", {"head": "TIME TRIAL", "title": trial.data.name, "detail": info,
			"timer": timer, "timer_sub": info, "target": target, "label": label})


func trial_finished(trial, t: float, pay: int) -> void:
	var trials: Dictionary = _inv().trials
	var best = trials.get(trial.poi_id)
	if best == null or t < float(best):
		trials[trial.poi_id] = t
	_pay(pay)
	_save()


func trial_ended(trial) -> void:
	if active_trial == trial:
		active_trial = null
	var h = _hud()
	if h and h.has_method("clear_activity"):
		h.clear_activity("poi_trial")


# --- Status for the HUD ---------------------------------------------------------------------

func get_status() -> Dictionary:
	var out = {"discovered": 0, "total": states.size(), "nearest_id": "", "nearest_title": "",
		"nearest_position": null, "nearest_distance": INF, "here": "", "trial": {}, "list": []}
	if not _setup_done or not is_instance_valid(drone):
		return out
	var dp: Vector3 = drone.global_position
	for s in states:
		var disc = is_discovered(s.id)
		if disc:
			out.discovered += 1
		var pos = s.marker if s.resolved else _nominal(s)
		var d = dp.distance_to(pos)
		out.list.append({"id": s.id, "title": s.title, "position": pos, "discovered": disc, "distance": d})
		if not disc and d < out.nearest_distance:
			out.nearest_distance = d
			out.nearest_id = s.id
			out.nearest_title = s.title
			out.nearest_position = pos
		if s.resolved and s.dist < s.discover_radius * 1.5:
			out.here = s.id
	if active_trial != null and is_instance_valid(active_trial):
		var tr = active_trial
		out.trial = {"poi": tr.poi_id, "name": tr.data.name, "ring": tr.next_i, "rings": tr.centers.size() - 1,
			"time": tr.race_time, "target": tr.centers[mini(tr.next_i, tr.centers.size() - 1)]}
	return out


func _nominal(s: Dictionary) -> Vector3:
	var xz: Vector2 = s.def.xz
	var h = TQ.surface_height(xz.x, xz.y)
	return Vector3(xz.x, (h if not is_nan(h) else -46.0) + 6.0, xz.y)


## For tests: the state dict of one POI.
func state_of(id: String) -> Dictionary:
	for s in states:
		if s.id == id:
			return s
	return {}
