extends Node3D
## Procedural hoop trails scattered through the endless world.
##
## - Sites: one candidate per HoopRules.CELL metres on a hashed grid (fixed
##   seed, so trails are always in the same places). Each trail (5-12 hoops)
##   is generated on a worker thread straight from the terrain generator
##   (trail_gen.gd), long before the terrain itself streams in.
## - Streaming: trails are spawned within SPAWN_DIST of the drone, one hoop
##   per frame (BUILD_STEPS_PER_FRAME), and freed beyond DESPAWN_DIST.
##   Idle work is a 0.25 s tick; far trails cost nothing per frame.
## - Difficulty d = 0..1 grows with distance from spawn (HoopRules): smaller
##   hoops, longer gaps, sharper turns, tighter segment timers.
## - A run: fly through the glowing first hoop. Each next hoop has its own
##   countdown (HoopRules.segment_budget); running out ends the run. Seconds
##   left over on each segment add up, and pay
##   round(seconds_saved * multiplier(d)) + completion_bonus(d) crystals the
##   first time; later finishes pay only the seconds saved beyond your best
##   (x multiplier) + a small repeat_bonus(d) (HoopRules.run_pay).
## - Saved in drone.inventory["hoop_trails"][trail_id]:
##   {"best": total seconds, "best_saved": seconds early, "best_pay", "runs"}.
##
## For a unified objective tracker: the node is in group "hoops"; read
## get_status() and/or connect to status_changed / run_* signals; set
## show_hud = false to hide this feature's own panel, hint and marker.
##
## Instance once as a child of the "world" node.

signal run_started(trail_id: String, status: Dictionary)
signal hoop_passed(trail_id: String, hoop: int, hoops: int, seconds_early: float)
signal run_finished(trail_id: String, result: Dictionary)
signal run_failed(trail_id: String, reason: String)
signal status_changed(status: Dictionary)

const R = preload("res://features/hoops/hoop_rules.gd")
const Gen = preload("res://features/hoops/trail_gen.gd")
const Trail = preload("res://features/hoops/trail.gd")
const Hud = preload("res://features/hoops/hoop_hud.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const TICK := 0.25
const SCAN_RADIUS := 900.0      # generate cells this close
const FORGET_RADIUS := 1400.0   # drop cell data beyond this
const SPAWN_DIST := 380.0       # trail (nearest edge) closer than this: in the tree
const DESPAWN_DIST := 480.0
const VERIFY_DIST := 200.0      # raycast-check hoops this close (collision exists)
const CLEAR_DIST := 130.0       # clear trees out of hoops this close...
const CLEAR_NEAR := 45.0        # ... and again this close
const CLEAR_EVERY := 0.5
const TREE_INSTANCER := "VoxelLodTerrain/VoxelInstancer"  # its library has the tree scene item
const START_CHECK := 30.0       # test crossing of an idle trail's first hoop within this
const HINT_DIST := 60.0
const ABANDON_DIST := 260.0
const MAX_QUEUED := 2
const BUILD_STEPS_PER_FRAME := 2
const SAVE_KEY := "hoop_trails"

## Show this feature's own HUD (panel, hint, marker). Toasts and sounds stay.
@export var show_hud := true

@onready var hud = $hud

var world: Node = null
var drone: Node3D = null
var terrain: Node3D = null
var generator = null
var spawn_xz := Vector2.ZERO
var env := {}                 # flight envelope (HoopRules.envelope)
var env_full := {}            # same at a full battery (for reports)

var cells := {}               # Vector2i -> trail data Dictionary, or {} (none)
var spawned := {}             # Vector2i -> Trail node
var _pending := {}
var _requests := []
var _results := []
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _thread: Thread = null
var _quit := false
var _jobs := []               # Trail nodes still being built
var _ready_frames := 0
var _tick := 0.0
var _clear_timer := 0.0
var _clear_queue := []        # [trail, hoop index] to clear trees from
var _near_starts := []        # idle trails close enough to test a start crossing
var _last_pos = null
var _suppressed := false      # a missions race is on
var _hint_trail = null
var _status_dirty := true

# The run in progress.
var run_trail = null
var run_next := 0
var run_seg_time := 0.0
var run_total := 0.0
var run_saved := 0.0
var run_budgets := []
var _last_tick_sec := -1

## Stats for tests.
var stat_frames := 0
var stat_total_usec := 0
var stat_max_usec := 0
var stat_gen_usec := 0
var stat_gens := 0
var stat_rays := 0
var stat_spawns := 0
var stat_tree_clears := 0
var stat_prof := {}           # section -> worst microseconds
var stat_slow := {}           # section -> frames over 1 ms


func _prof(key: String, since: int) -> void:
	var us = Time.get_ticks_usec() - since
	if us > stat_prof.get(key, 0):
		stat_prof[key] = us
	if us > 1000:
		stat_slow[key] = stat_slow.get(key, 0) + 1


func _ready() -> void:
	add_to_group("hoops")
	hud.hoops = self
	world = _find_world()
	_thread = Thread.new()
	_thread.start(_worker_loop, Thread.PRIORITY_LOW)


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


func _setup() -> bool:
	if generator != null:
		return true
	if world == null:
		world = _find_world()
		if world == null:
			return false
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary):
		return false
	terrain = world.get_node_or_null("VoxelLodTerrain")
	if terrain == null or terrain.get("generator") == null or not terrain.generator.has_method("raycast_sdf_approx"):
		push_warning("hoops: no VoxelGeneratorGraph on world/VoxelLodTerrain, no hoop trails")
		set_process(false)
		set_physics_process(false)
		return false
	_ready_frames += 1
	if _ready_frames < 3:
		return false
	drone = d
	var spawn = world.get("spawn")
	if spawn != null:
		spawn_xz = Vector2(spawn.global_position.x, spawn.global_position.z)
	else:
		spawn_xz = Vector2(R.AVOID[0].x, R.AVOID[0].y)
	var tuning = R.tuning_from(drone)
	env = R.envelope(tuning)
	env_full = R.envelope(tuning, 1.0)
	if not (drone.inventory.get(SAVE_KEY) is Dictionary):
		drone.inventory[SAVE_KEY] = {}
	# Build the water/terrain query graphs here, on the main thread, before
	# the worker uses them.
	TQ.warm()
	generator = terrain.generator
	return true


# --- Per frame -------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _setup():
		return
	var t0 = Time.get_ticks_usec()
	_collect_results()
	_prof("collect", t0)
	var tj = Time.get_ticks_usec()
	for k in BUILD_STEPS_PER_FRAME:
		if _jobs.is_empty():
			break
		var tr = _jobs[0]
		var tb = Time.get_ticks_usec()
		var kind = "build_hoop" if is_instance_valid(tr) and tr.built < tr.centers.size() else "build_beacon"
		var done = not is_instance_valid(tr) or tr.build_step()
		_prof(kind, tb)
		if done:
			_jobs.pop_front()
			if is_instance_valid(tr):
				_refresh_trail_look(tr)
	_prof("build", tj)
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK
		var tt = Time.get_ticks_usec()
		_do_tick()
		_prof("tick", tt)
	_clear_timer -= delta
	if _clear_timer <= 0.0:
		_clear_timer = CLEAR_EVERY
		_clear_vegetation()
	if not _clear_queue.is_empty():
		var tc = Time.get_ticks_usec()
		var c = _clear_queue.pop_back()
		if is_instance_valid(c[0]):
			_clear_hoop(c[0], c[1])
		_prof("clear", tc)
	if run_trail != null:
		var th = Time.get_ticks_usec()
		_update_run_hud()
		_prof("hud", th)
	var us = Time.get_ticks_usec() - t0
	stat_frames += 1
	stat_total_usec += us
	stat_max_usec = maxi(stat_max_usec, us)


func _physics_process(delta: float) -> void:
	if generator == null or drone == null or not is_instance_valid(drone):
		return
	if run_trail == null and _near_starts.is_empty():
		_last_pos = null
		return
	var p = drone.global_position
	if _last_pos != null and p.distance_to(_last_pos) > 6.0:
		_last_pos = null  # teleport / respawn: no crossing this step
		if run_trail != null:
			fail("Run abandoned.")
	if run_trail == null:
		if not _suppressed and _last_pos != null:
			for tr in _near_starts:
				if is_instance_valid(tr) and tr.is_built() and tr.crossed(0, _last_pos, p):
					start_run(tr)
					break
	else:
		run_seg_time += delta
		run_total += delta
		if _last_pos != null and run_trail.crossed(run_next, _last_pos, p):
			pass_hoop()
		elif drone.get("dead"):
			fail("You crashed out of the " + run_trail.data.name + ".")
		elif run_seg_time > run_budgets[run_next - 1]:
			fail("Out of time! " + run_trail.data.name + " failed at hoop %d / %d." % [run_next + 1, run_trail.centers.size()])
		elif p.distance_to(run_trail.centers[run_next]) > ABANDON_DIST:
			fail(run_trail.data.name + " abandoned.")
	_last_pos = p


# --- Tick: streaming, hints, checks ------------------------------------------------

func _do_tick() -> void:
	var dp = drone.global_position
	var t0 = Time.get_ticks_usec()
	_check_missions()
	_schedule_cells(dp)
	_prof("tick_schedule", t0)
	t0 = Time.get_ticks_usec()
	_stream(dp)
	_prof("tick_stream", t0)
	t0 = Time.get_ticks_usec()
	var space = get_world_3d().direct_space_state
	var exclude = [drone.get_rid()]
	_near_starts.clear()
	var hint = null
	var hint_d = INF
	for cell in spawned:
		var tr = spawned[cell]
		if not tr.is_built():
			continue
		var ds = dp.distance_to(tr.centers[0])
		# One raycast clearance check per trail per tick, for hoops whose
		# terrain collision exists. During a run only hoops still well ahead
		# (long trails reach past VERIFY_DIST from the start).
		if ds < VERIFY_DIST + 600.0:
			for i in tr.centers.size():
				if tr == run_trail and (i < run_next or (i == run_next and dp.distance_to(tr.centers[i]) < 40.0)):
					continue
				if not tr.verified[i] and dp.distance_to(tr.centers[i]) < VERIFY_DIST:
					tr.verify_hoop(i, space, exclude)
					break
		if tr == run_trail:
			continue
		if ds < START_CHECK:
			_near_starts.append(tr)
		if ds < HINT_DIST and ds < hint_d:
			hint = tr
			hint_d = ds
	_prof("tick_verify", t0)
	if run_trail != null or _suppressed:
		hint = null
	if hint != _hint_trail:
		_hint_trail = hint
		_status_dirty = true
	if show_hud and hint != null:
		hud.set_hint("Hoop trail ahead – %s  %s  (%d hoops, ×%.1f)" % [hint.data.name, R.stars_text(hint.d), hint.centers.size(), R.multiplier(hint.d)])
	else:
		hud.set_hint("")
	if _status_dirty:
		_status_dirty = false
		status_changed.emit(get_status())


func _check_missions() -> void:
	var s = false
	var missions = world.get_node_or_null("missions")
	if missions != null:
		var act = missions.get("activity")
		if act != null and is_instance_valid(act) and "sequence" in act:
			s = true  # a race course is running
	if s == _suppressed:
		return
	_suppressed = s
	_status_dirty = true
	if s and run_trail != null:
		fail("Hoop run cancelled for the race.", true)
	for cell in spawned:
		_refresh_trail_look(spawned[cell])


func _refresh_trail_look(tr) -> void:
	if not tr.is_built() or tr == run_trail:
		return
	if _suppressed:
		tr.set_suppressed_look()
	else:
		tr.set_idle_look()
		tr.set_label_text(_label_text(tr))


func _label_text(tr) -> String:
	var text = "%s\n%s   %d hoops   ×%.1f\n" % [tr.data.name.to_upper(), R.stars_text(tr.d), tr.centers.size(), R.multiplier(tr.d)]
	var r = results(tr.id, false)
	if r.has("best"):
		text += "Best %s  (%.1fs early, +%d)\n" % [Hud.format_time(r.best), r.get("best_saved", 0.0), int(r.get("best_pay", 0))]
	text += "Fly through the green hoop"
	return text


# --- Cells (worker thread) ---------------------------------------------------------

func _schedule_cells(dp: Vector3) -> void:
	if _pending.size() >= MAX_QUEUED:
		return
	var r = int(ceil(SCAN_RADIUS / R.CELL))
	var c0 = Vector2i(floori(dp.x / R.CELL), floori(dp.z / R.CELL))
	var best = null
	var best_d = INF
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var cell = c0 + Vector2i(dx, dz)
			if cells.has(cell) or _pending.has(cell):
				continue
			var d = _cell_centre(cell).distance_to(dp)
			if d < SCAN_RADIUS and d < best_d:
				best_d = d
				best = cell
	if best != null:
		_queue_cell(best)


func _queue_cell(cell: Vector2i) -> void:
	_pending[cell] = true
	var cabins = _cabin_sites()
	_mutex.lock()
	_requests.append([cell, generator, terrain.global_transform.affine_inverse(), spawn_xz, cabins,
			TQ.building_footprints(world)])
	_mutex.unlock()
	_sem.post()


func _cell_centre(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * R.CELL, drone.global_position.y, (cell.y + 0.5) * R.CELL)


func _cabin_sites() -> Array:
	var c = world.get_node_or_null("cabins")
	if c != null and c.has_method("get_site_positions"):
		return c.get_site_positions()
	return []


func _collect_results() -> void:
	if _pending.is_empty():
		return
	_mutex.lock()
	var res = _results
	_results = []
	_mutex.unlock()
	for r in res:
		_pending.erase(r.cell)
		stat_gen_usec += r.usec
		stat_gens += 1
		stat_rays += r.get("rays", 0)
		var t = r.trail
		if not t.is_empty():
			t["cabins_known"] = r.cabins_known
			var pmin = t.points[0]
			var pmax = t.points[0]
			for p in t.points:
				pmin = pmin.min(p)
				pmax = pmax.max(p)
			t["centre"] = (pmin + pmax) * 0.5
			t["extent"] = (pmax - pmin).length() * 0.5
		cells[r.cell] = t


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
			var t0 = Time.get_ticks_usec()
			var trail = Gen.generate(req[0], req[1], req[2], req[3], req[4], req[5])
			var out = {"cell": req[0], "trail": trail, "usec": Time.get_ticks_usec() - t0,
				"rays": trail.get("rays", 0), "cabins_known": req[4].size()}
			_mutex.lock()
			_results.append(out)
			_mutex.unlock()


# --- Streaming -------------------------------------------------------------------

func _stream(dp: Vector3) -> void:
	# Forget far cells (endless world: keep memory bounded).
	for cell in cells.keys():
		if _cell_centre(cell).distance_to(dp) > FORGET_RADIUS and not spawned.has(cell):
			cells.erase(cell)
	# Despawn far trails.
	for cell in spawned.keys():
		var tr = spawned[cell]
		if tr == run_trail:
			continue
		var t = cells.get(cell, {})
		if t.is_empty() or Vector3(t.centre).distance_to(dp) - t.extent > DESPAWN_DIST:
			_despawn(cell)
	# Spawn the nearest unspawned trail in range (one per tick).
	var best = null
	var best_d = INF
	for cell in cells:
		var t = cells[cell]
		if t.is_empty() or spawned.has(cell) or _pending.has(cell):
			continue
		var d = Vector3(t.centre).distance_to(dp) - t.extent
		if d < SPAWN_DIST and d < best_d:
			best_d = d
			best = cell
	if best != null:
		var t = cells[best]
		# Cabins are found by their own thread; if one turned up on this
		# trail since it was generated, regenerate it with the cabin known.
		if _hits_cabin(t):
			if _cabin_sites().size() > int(t.get("cabins_known", 0)):
				cells.erase(best)
				_queue_cell(best)
			else:
				cells[best] = {}
			return
		var tr = Trail.new()
		tr.setup(t)
		add_child(tr)
		spawned[best] = tr
		_jobs.append(tr)
		stat_spawns += 1


func _hits_cabin(t: Dictionary) -> bool:
	for c in _cabin_sites():
		for p in t.points:
			if Vector2(p.x, p.z).distance_to(Vector2(c.x, c.z)) < R.CABIN_CLEAR:
				return true
	return false


func _despawn(cell: Vector2i) -> void:
	var tr = spawned[cell]
	spawned.erase(cell)
	_jobs.erase(tr)
	_near_starts.erase(tr)
	if _hint_trail == tr:
		_hint_trail = null
	tr.queue_free()


## Trees out of the hoops: VoxelInstancer.remove_instances_in_sphere on each
## hoop, once when it comes within CLEAR_DIST and again within CLEAR_NEAR
## (instances come back when their voxel block reloads at a finer LOD).
## A call costs ~0.5-2 ms, so _process makes at most one per frame.
func _clear_vegetation() -> void:
	if drone == null:
		return
	var dp = drone.global_position
	for cell in spawned:
		var tr = spawned[cell]
		if not tr.is_built() or Vector3(cells.get(cell, {}).get("centre", tr.centers[0])).distance_to(dp) > CLEAR_DIST + 120.0:
			continue
		for i in tr.centers.size():
			var dist = tr.centers[i].distance_to(dp)
			var stage = 2 if dist < CLEAR_NEAR else (1 if dist < CLEAR_DIST else 0)
			if stage > tr.cleared[i]:
				tr.cleared[i] = stage
				_clear_queue.append([tr, i])


func _clear_hoop(tr, i: int) -> void:
	var inst = world.get_node_or_null(TREE_INSTANCER)
	if inst != null and inst.has_method("remove_instances_in_sphere"):
		inst.remove_instances_in_sphere(tr.centers[i], tr.radius + 1.5)
		stat_tree_clears += 1


# --- Runs ------------------------------------------------------------------------

func start_run(tr) -> void:
	run_trail = tr
	run_next = 1
	run_seg_time = 0.0
	run_total = 0.0
	run_saved = 0.0
	_last_tick_sec = -1
	run_budgets = budgets_for(tr)
	_calm(true)
	_near_starts.erase(tr)
	tr.set_run_look(1)
	hud.play("start")
	hud.toast("%s  %s - GO!" % [tr.data.name, R.stars_text(tr.d)], 2.0)
	_status_dirty = true
	run_started.emit(tr.id, get_status())


## Seconds allowed for each segment (hoop i -> i+1) of a trail.
func budgets_for(tr) -> Array:
	var out = []
	for i in range(tr.centers.size() - 1):
		var prev = tr.centers[i - 1] if i > 0 else null
		out.append(R.segment_budget(tr.d, tr.centers[i], tr.centers[i + 1], prev, env))
	return out


func pass_hoop() -> void:
	var early = maxf(run_budgets[run_next - 1] - run_seg_time, 0.0)
	run_saved += early
	run_seg_time = 0.0
	_last_tick_sec = -1
	run_next += 1
	hoop_passed.emit(run_trail.id, run_next - 1, run_trail.centers.size(), early)
	_status_dirty = true
	if run_next >= run_trail.centers.size():
		finish()
		return
	hud.play("hoop")
	run_trail.set_run_look(run_next)


func finish() -> void:
	var tr = run_trail
	var d = tr.d
	var mult = R.multiplier(d)
	var r = results(tr.id, true)
	# Full pay once; repeats pay only seconds beyond your best (HoopRules.run_pay).
	var first = not r.has("best_saved")
	var rp = R.run_pay(run_saved, d, -1.0 if first else float(r.best_saved))
	var earned: int = rp[1]
	var bonus: int = rp[2]
	var pay = earned + bonus
	var lines = ["%s complete in %s!" % [tr.data.name, Hud.format_time(run_total)]]
	if first:
		lines.append("+%d crystals (%.1fs early × %.1f) + %d finish bonus" % [pay, run_saved, mult, bonus])
	elif earned > 0:
		lines.append("+%d crystals (%.1fs better than your best × %.1f) + %d" % [pay, float(rp[0]), mult, bonus])
	else:
		lines.append("+%d crystals. Beat your best (%.1fs early) to earn more." % [pay, float(r.best_saved)])
	var new_best = not r.has("best") or run_total < float(r.best)
	if new_best:
		if r.has("best"):
			lines.append("New personal best! (was %s)" % Hud.format_time(r.best))
		r["best"] = snappedf(run_total, 0.01)
	if run_saved > float(r.get("best_saved", -1.0)):
		r["best_saved"] = snappedf(run_saved, 0.01)
	r["best_pay"] = maxi(int(r.get("best_pay", 0)), pay)
	r["runs"] = int(r.get("runs", 0)) + 1
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + pay
	if drone.has_method("save_game"):
		drone.save_game()
	hud.play("finish")
	hud.toast("\n".join(lines), 7.0)
	var result = {"trail": tr.id, "name": tr.data.name, "difficulty": d, "time": run_total,
		"seconds_saved": run_saved, "multiplier": mult, "earned": earned, "bonus": bonus,
		"crystals": pay, "new_best": new_best}
	_end_run()
	run_finished.emit(tr.id, result)


func fail(reason: String, quiet := false) -> void:
	var tr = run_trail
	if tr == null:
		return
	if not quiet:
		hud.play("fail")
	hud.toast(reason, 4.0)
	var r = results(tr.id, true)
	r["runs"] = int(r.get("runs", 0)) + 1
	_end_run()
	run_failed.emit(tr.id, reason)


func _end_run() -> void:
	_calm(false)
	var tr = run_trail
	run_trail = null
	run_budgets = []
	hud.hide_run()
	hud.clear_marker()
	if is_instance_valid(tr):
		_refresh_trail_look(tr)
	_status_dirty = true


## Cancel the current run without a message (tests / other features).
func cancel() -> void:
	if run_trail != null:
		var id = run_trail.id
		_end_run()
		run_failed.emit(id, "cancelled")


func _update_run_hud() -> void:
	var tr = run_trail
	var left = run_budgets[run_next - 1] - run_seg_time
	var sec = int(ceil(left))
	if sec <= 3 and sec != _last_tick_sec and sec > 0:
		hud.play("tick")
	_last_tick_sec = sec
	if not show_hud:
		hud.hide_run()
		hud.clear_marker()
		return
	var missions = world.get_node_or_null("missions")
	var top = 14.0
	if missions != null and missions.get("activity") != null:
		top = 200.0  # a delivery's panel is at the top
	hud.show_run("%s  %s" % [tr.data.name.to_upper(), R.stars_text(tr.d)], "%.1f" % maxf(left, 0.0),
		"Hoop %d / %d    %.1fs early ×%.1f" % [run_next + 1, tr.centers.size(), run_saved, R.multiplier(tr.d)],
		left < 2.0, top)
	hud.set_marker(tr.centers[run_next], "Hoop %d" % (run_next + 1))


# --- Saved results ---------------------------------------------------------------

func results(trail_id: String, create: bool) -> Dictionary:
	if drone == null or not (drone.inventory is Dictionary):
		return {}
	var all = drone.inventory.get(SAVE_KEY)
	if not (all is Dictionary):
		if not create:
			return {}
		all = {}
		drone.inventory[SAVE_KEY] = all
	if not all.has(trail_id):
		if not create:
			return {}
		all[trail_id] = {}
	return all[trail_id]


# --- State for other features (objective tracker) ----------------------------------

## state: "idle" (no run; "nearby" may name a trail within HINT_DIST),
## "running", or "suppressed" (a missions race is on).
func get_status() -> Dictionary:
	var s = {"state": "idle", "show_hud": show_hud}
	if _suppressed:
		s.state = "suppressed"
	if run_trail != null:
		var tr = run_trail
		s.state = "running"
		s["trail_id"] = tr.id
		s["name"] = tr.data.name
		s["difficulty"] = tr.d
		s["stars"] = R.stars(tr.d)
		s["hoop"] = run_next + 1            # 1-based number of the hoop to reach
		s["hoops"] = tr.centers.size()
		s["time_left"] = maxf(run_budgets[run_next - 1] - run_seg_time, 0.0)
		s["segment_budget"] = run_budgets[run_next - 1]
		s["elapsed"] = run_total
		s["seconds_saved"] = run_saved
		s["multiplier"] = R.multiplier(tr.d)
		s["target"] = tr.centers[run_next]
	elif _hint_trail != null and is_instance_valid(_hint_trail):
		var tr = _hint_trail
		s["nearby"] = {"trail_id": tr.id, "name": tr.data.name, "difficulty": tr.d,
			"stars": R.stars(tr.d), "hoops": tr.centers.size(), "multiplier": R.multiplier(tr.d),
			"start": tr.centers[0], "best": results(tr.id, false).get("best")}
	return s


## Every trail known so far (generated, not necessarily spawned).
func get_known_trails() -> Array:
	var out = []
	for cell in cells:
		var t = cells[cell]
		if not t.is_empty():
			out.append({"trail_id": t.id, "name": t.name, "difficulty": t.d,
				"start": t.points[0], "hoops": t.points.size()})
	return out


## features/weather: fair weather while racing.
func _calm(on: bool) -> void:
	var wx = get_tree().get_first_node_in_group("weather") if is_inside_tree() else null
	if wx != null and wx.has_method("hold_calm"):
		wx.hold_calm("hoops", on)
