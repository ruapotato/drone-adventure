extends Node
## Game session host. The title menu (main_menu.gd) makes one of these the
## current scene with begin_game(slot) or begin_tutorial(). It:
##  1. shows the loading screen (features/frontend/loading_screen.gd),
##  2. loads world.tscn (or tutorial_mode.tscn), a few pieces a frame,
##  3. adds it as its child with world.game_index = slot (drone.gd reads the
##     save from user://savegame_<slot>.json),
##  4. keeps the loading screen up, with the drone frozen on its pad, until
##     the ground around the pad has streamed in (wait_for_ground), so the
##     first seconds of play don't stutter,
##  5. reset_game(): back to the title (pause menu "Quit to title").
##
## The node stays named "startup_screen": world.get_parent() is this node.

const LoadingScreen = preload("res://features/frontend/loading_screen.gd")
const SaveSlots = preload("res://features/frontend/save_slots.gd")
const PcStation = preload("res://features/pc/pc_station.gd")

const WORLD_SCENE := "res://world.tscn"
const TUTORIAL_SCENE := "res://tutorial_mode.tscn"
const TRAINING_SCENE := "res://features/training/training.tscn"
## Ground readiness: VoxelEngine work below this many tasks for QUIET_TIME s,
## terrain under the probe points, then SETTLE_TIME s more. Never longer than
## MAX_WAIT s, never shorter than MIN_SHOW s.
const LOAD_SLICE_MS := 25
const QUIET_TASKS := 6
const QUIET_TIME := 1.0
const SETTLE_TIME := 1.2
const MAX_WAIT := 80.0
const MIN_SHOW := 2.5
const PROBE_OFFSETS := [Vector3(16, 0, 0), Vector3(-16, 0, 0), Vector3(0, 0, 16), Vector3(0, 0, -16)]

var game_index = null          # kept for old callers
var slot := -1
var tutorial := false
## "replay": features/training restarts its course once the world is up
## (title screen "Replay Training").
var training_request := ""
var new_game = null            # the world node (old name)
var loading
var _phase := "idle"           # loading -> instancing -> ground -> playing
var _scene_path := ""
var _parts: Array = []        # every file to load, in order
var _seen := {}
var _at := 0
var _held: Array = []
var _t := 0.0
var _quiet_t := 0.0
var _settle_t := 0.0
var _ground_t := 0.0
var _peak_tasks := 1
var _frozen_drone = null
var _frames := 0
## For tests/diagnostics: seconds spent in each phase.
var timings := {}


func begin_game(p_slot: int) -> void:
	slot = p_slot
	game_index = p_slot
	tutorial = false
	_scene_path = WORLD_SCENE


func begin_tutorial() -> void:
	tutorial = true
	_scene_path = TUTORIAL_SCENE


func _ready() -> void:
	name = "startup_screen"
	process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.time_scale = 1.0
	get_tree().paused = false
	if _scene_path == "":
		# Opened directly (old flow / editor): fall back to the title.
		get_tree().change_scene_to_file.call_deferred("res://main_menu.tscn")
		return
	loading = LoadingScreen.new()
	loading.name = "loading_screen"
	add_child(loading)
	if tutorial:
		loading.set_title("FLIGHT SCHOOL")
	else:
		var s = SaveSlots.summary(slot)
		loading.set_title(str(s.get("name", "Tiny Drone")).to_upper())
	loading.set_status("Loading the valley", 0.02)
	_phase = "wait_frames"
	_t = 0.0


## Loads the scene and everything it is made of here, on the main thread, a few
## pieces a frame so the loading screen stays alive. (It used to be one
## load_threaded_request(). On a slow first run that could stop for good: a
## second engine thread compiling a script waited for a file the loader had,
## while the loader waited for the script lock. One thread cannot do that, and
## it is quicker as well.)
func _start_load() -> void:
	print("startup_screen: loading ", _scene_path)
	_parts = []
	_seen = {}
	_plan(_scene_path)
	if not tutorial:
		for p in [TRAINING_SCENE] + PcStation.WARM:
			_plan(p)
	_at = 0
	_phase = "loading"
	_t = 0.0


## Everything `path` needs, then itself, into _parts (each once). Scripts bring
## their own preloads along.
func _plan(path: String) -> void:
	if _seen.has(path) or not ResourceLoader.exists(path):
		return
	_seen[path] = true
	if not path.get_extension() in ["gd", "gdshader"]:
		for d in ResourceLoader.get_dependencies(path):
			# "path", or "uid://...::type::path"
			var bits = d.split("::")
			var q = bits[0]
			if q.begins_with("uid://"):
				var id = ResourceUID.text_to_id(q)
				q = ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else bits[bits.size() - 1]
			_plan(q)
	_parts.append(path)


## True once everything is in memory (_held keeps it there until the world is built).
func _load_some() -> bool:
	var t0 = Time.get_ticks_msec()
	while _at < _parts.size() and Time.get_ticks_msec() - t0 < LOAD_SLICE_MS:
		_held.append(load(_parts[_at]))
		_at += 1
	return _at >= _parts.size()


func _process(delta: float) -> void:
	_t += delta
	match _phase:
		"wait_frames":
			_frames += 1
			if _frames >= 3:
				_start_load()
		"loading":
			if not _load_some():
				loading.set_status("Loading the valley", 0.05 + 0.45 * float(_at) / _parts.size())
			elif load(_scene_path) is PackedScene:
				timings["load"] = _t
				print("startup_screen: %d files loaded in %.1f s" % [_parts.size(), _t])
				loading.set_status("Building the world", 0.5)
				_phase = "instancing"
				_t = 0.0
			else:
				push_error("startup_screen: failed to load " + _scene_path)
				_phase = "failed"
				get_tree().change_scene_to_file("res://main_menu.tscn")
		"instancing":
			# One frame later so "Building the world" gets drawn first.
			_instance_world()
		"ground":
			_wait_for_ground(delta)


func _instance_world() -> void:
	var packed: PackedScene = load(_scene_path)
	new_game = packed.instantiate()
	if not tutorial:
		new_game.game_index = slot
	# This host node processes always (loading screen, menus); the game world
	# must NOT inherit that, or pausing never stops it (sun, weather, boss...).
	new_game.process_mode = Node.PROCESS_MODE_PAUSABLE
	# Flight training (features/training) for new saves, unless world.tscn
	# already instances it.
	if not tutorial and new_game.get_node_or_null("training") == null and ResourceLoader.exists(TRAINING_SCENE):
		new_game.add_child(load(TRAINING_SCENE).instantiate())
	add_child(new_game)
	_held.clear()
	timings["instance"] = _t
	_t = 0.0
	var d = new_game.get_node_or_null("drone")
	if d is RigidBody3D:
		d.freeze = true
		_frozen_drone = d
	_phase = "ground"
	loading.set_status("Streaming terrain", 0.55)


func _total_tasks() -> int:
	var st = VoxelEngine.get_stats()
	var t = st.get("tasks", {})
	return int(t.get("streaming", 0)) + int(t.get("generation", 0)) + int(t.get("meshing", 0)) + int(t.get("main_thread", 0))


func _ground_under_pad() -> bool:
	var d = _frozen_drone
	if d == null or not is_instance_valid(d):
		return true
	var space = d.get_world_3d().direct_space_state
	var hits = 0
	for off in PROBE_OFFSETS:
		var from = d.global_position + off + Vector3(0, 30, 0)
		var q = PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -90, 0))
		q.exclude = [d.get_rid()]
		if not space.intersect_ray(q).is_empty():
			hits += 1
	return hits >= PROBE_OFFSETS.size() - 1


func _builders_ready() -> bool:
	for g in ["roads", "town", "townlife"]:
		for n in get_tree().get_nodes_in_group(g):
			if n.has_method("is_ready") and not n.is_ready():
				return false
	return true


func _wait_for_ground(delta: float) -> void:
	if tutorial:
		# The tutorial is a small static level: nothing to stream.
		_ground_t += delta
		if _ground_t > 0.6 and _t > MIN_SHOW * 0.5:
			_reveal()
		return
	var tasks = _total_tasks()
	_peak_tasks = maxi(_peak_tasks, tasks)
	var ground = _ground_under_pad()
	# The roads, the town and its people are built on worker threads and
	# attached in bursts: wait for them here, behind the loading screen, or
	# those bursts land as a frame drop on the first lift-off.
	var built = _builders_ready()
	if tasks <= QUIET_TASKS and ground and built:
		_quiet_t += delta
	else:
		_quiet_t = 0.0
	var stream_frac = 1.0 - clampf(float(tasks) / float(_peak_tasks), 0.0, 1.0)
	if _quiet_t >= QUIET_TIME:
		_settle_t += delta
		# Let the drone drop onto its pad and come to rest now, out of sight.
		if _frozen_drone and is_instance_valid(_frozen_drone) and _frozen_drone.freeze:
			_frozen_drone.freeze = false
			_frozen_drone.linear_velocity = Vector3.ZERO
			_frozen_drone.angular_velocity = Vector3.ZERO
		loading.set_status("Getting ready", 0.9 + 0.1 * clampf(_settle_t / SETTLE_TIME, 0.0, 1.0))
	else:
		loading.set_status("Streaming terrain" if not (tasks <= QUIET_TASKS and ground) else "Building Sutherlin", 0.55 + 0.35 * stream_frac * (1.0 if ground else 0.6))
	# Nothing that happens before the game is shown counts as a crash.
	if _frozen_drone and is_instance_valid(_frozen_drone) and "spawn_grace" in _frozen_drone:
		_frozen_drone.spawn_grace = 2.0
	if (_settle_t >= SETTLE_TIME and _t + timings.get("load", 0.0) >= MIN_SHOW) or _t >= MAX_WAIT:
		timings["ground"] = _t
		timings["ground_timed_out"] = _t >= MAX_WAIT
		_reveal()


func _reveal() -> void:
	_phase = "playing"
	if _frozen_drone and is_instance_valid(_frozen_drone):
		if _frozen_drone.freeze:        # timed out before it could settle
			_frozen_drone.freeze = false
			_frozen_drone.linear_velocity = Vector3.ZERO
			_frozen_drone.angular_velocity = Vector3.ZERO
		if "spawn_grace" in _frozen_drone:
			_frozen_drone.spawn_grace = 2.0
		_frozen_drone.reset_physics_interpolation()
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx("start")
	loading.close()
	print("startup_screen: ready ", timings)


func is_ready() -> bool:
	return _phase == "playing"


## Back to the title screen (pause menu "Quit to title").
func reset_game() -> void:
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.save_now()
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().change_scene_to_file("res://main_menu.tscn")
