extends Node
## Best-run ghosts and live splits for timed runs (group "run_ghosts").
##
## While a run is on, the drone's position and rotation are sampled at
## SAMPLE_HZ. When the run finishes faster than the stored one (or there is
## none), the samples become that run's ghost. On later attempts the ghost
## is replayed as a translucent drone, and each gate shows a +/- split
## against it on the HUD (red = behind, green = ahead).
##
## Runs are reported through four calls (anyone may call them, e.g.
## get_tree().call_group("run_ghosts", "run_begin", id, title)):
##   run_begin(run_id, title)    the clock starts
##   run_gate(run_id, index)     gate `index` (0-based, in order) was passed
##   run_finish(run_id, seconds) finished; `seconds` is the run's own time
##   run_cancel(run_id)          failed / abandoned (a no-op after run_finish)
## Hooked up: features/hoops (its signals, ids "hoop_<trail>"), the missions
## race courses ("race_<course>", four one-line hooks in race_course.gd) and
## the Candy City rival races ("candy_<rival>", hooks in candy_races.gd).
##
## Storage: NOT the save's JSON. One compressed binary file per save, next
## to it: "<save file>.ghosts" (user://savegame_N.json.ghosts), written
## through a .tmp file. Per run: time, gate times, positions (3 float32 a
## sample) and rotations (a quaternion in 4 bytes): 160 bytes a second.
## The toggle is drone.inventory["replay"]["ghosts"] (the Valley Completion
## page has the button); recording goes on either way.
##
## Idle cost: none (processing is off unless a run is on).

const SAMPLE_HZ := 10.0
const SAMPLE_DT := 1.0 / SAMPLE_HZ
const MAX_SAMPLES := 6000        # 10 minutes
const FILE_VERSION := 1

var replay: Node = null
var store := {}                  # run id -> {"time", "gates": PackedFloat32Array, "pos": PackedFloat32Array, "rot": PackedByteArray}
var run_id := ""
var run_title := ""
var run_t := 0.0
var ghost := {}                  # the stored run being replayed ({} = none)
var ghost_node: Node3D = null
var last_split = null            # float: the last split shown (tests)
var stat_saved := 0              # ghosts stored this session (tests)
var _acc := 0.0
var _pos := PackedFloat32Array()
var _rot := PackedByteArray()
var _gates := PackedFloat32Array()
var _canvas: CanvasLayer
var _label: Label
var _hide: Timer
var _hook: Timer


func _ready() -> void:
	add_to_group("run_ghosts")
	set_process(false)
	set_physics_process(false)
	_canvas = CanvasLayer.new()
	_canvas.layer = 6
	add_child(_canvas)
	_label = Label.new()
	_label.anchor_left = 0.5
	_label.anchor_right = 0.5
	_label.offset_left = -300
	_label.offset_right = 300
	_label.offset_top = 196
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 34)
	_label.add_theme_constant_override("outline_size", 8)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_label.visible = false
	_canvas.add_child(_label)
	_hide = Timer.new()
	_hide.one_shot = true
	_hide.timeout.connect(func(): _label.visible = false)
	add_child(_hide)
	_hook = Timer.new()
	_hook.wait_time = 1.0
	_hook.timeout.connect(_hook_hoops)
	add_child(_hook)
	_hook.start()
	load_file()


# --- Hoop trails: their own signals ----------------------------------------------

func _hook_hoops() -> void:
	var h = get_tree().get_first_node_in_group("hoops")
	if h == null or not h.has_signal("run_started"):
		return
	_hook.stop()
	h.run_started.connect(func(id, status): run_begin("hoop_" + str(id), str(status.get("name", "Hoop trail"))))
	h.hoop_passed.connect(func(id, hoop, _hoops, _early): run_gate("hoop_" + str(id), int(hoop) - 1))
	h.run_finished.connect(func(id, result): run_finish("hoop_" + str(id), float(result.get("time", 0.0))))
	h.run_failed.connect(func(id, _reason): run_cancel("hoop_" + str(id)))


# --- The run ---------------------------------------------------------------------

func enabled() -> bool:
	return bool(replay.state().get("ghosts", true))


func run_begin(id: String, title := "") -> void:
	if replay == null or replay.drone == null or not is_instance_valid(replay.drone):
		return
	if run_id != "":
		_end()
	run_id = id
	run_title = title
	run_t = 0.0
	_acc = 0.0
	_pos = PackedFloat32Array()
	_rot = PackedByteArray()
	_gates = PackedFloat32Array()
	last_split = null
	_sample()
	set_physics_process(true)
	ghost = {}
	if enabled() and store.has(id):
		ghost = store[id]
		_show_ghost()
		set_process(true)
		_flash("Ghost: your best, %s" % fmt(float(ghost.time)), Color(0.6, 0.95, 1.0))


func run_gate(id: String, index: int) -> void:
	if id != run_id or index < 0:
		return
	while _gates.size() <= index:
		_gates.append(run_t)
	_gates[index] = run_t
	if ghost.is_empty():
		return
	var g: PackedFloat32Array = ghost.gates
	if index < g.size():
		_split(run_t - g[index])


func run_finish(id: String, seconds := 0.0) -> void:
	if id != run_id:
		return
	if seconds <= 0.0:
		seconds = run_t
	_sample()
	var old = store.get(id)
	if old != null and not ghost.is_empty():
		_split(seconds - float(old.time))
	if old == null or seconds < float(old.time) - 0.001:
		store[id] = {"time": seconds, "title": run_title, "gates": _gates, "pos": _pos, "rot": _rot}
		stat_saved += 1
		save_file()
		if old != null:
			_flash("New best: %s (%+.2f s). Ghost updated." % [fmt(seconds), seconds - float(old.time)], Color(0.45, 1.0, 0.55))
	_end()


func run_cancel(id: String) -> void:
	if id == run_id:
		_end()


func _end() -> void:
	run_id = ""
	ghost = {}
	set_physics_process(false)
	set_process(false)
	if ghost_node != null and is_instance_valid(ghost_node):
		ghost_node.visible = false


func _physics_process(delta: float) -> void:
	run_t += delta
	_acc += delta
	if _acc >= SAMPLE_DT:
		_acc -= SAMPLE_DT
		_sample()


func _sample() -> void:
	if _pos.size() >= MAX_SAMPLES * 3:
		return
	var d: Node3D = replay.drone
	var p: Vector3 = d.global_position
	var q: Quaternion = d.global_transform.basis.orthonormalized().get_rotation_quaternion()
	_pos.append(p.x)
	_pos.append(p.y)
	_pos.append(p.z)
	for v in [q.x, q.y, q.z, q.w]:
		_rot.append(clampi(int(round(v * 127.0)) + 128, 1, 255))


# --- Replay ----------------------------------------------------------------------

## The ghost's pose `t` seconds into its run: [position, rotation], or [] past its end.
static func pose_at(g: Dictionary, t: float) -> Array:
	var pos: PackedFloat32Array = g.pos
	var rot: PackedByteArray = g.rot
	var n = pos.size() / 3
	if n == 0:
		return []
	var f = maxf(t, 0.0) * SAMPLE_HZ
	var i = int(floor(f))
	if i >= n - 1:
		if f > n + 10.0:
			return []
		return [_p(pos, n - 1), _q(rot, n - 1)]
	var k = f - i
	return [_p(pos, i).lerp(_p(pos, i + 1), k), _q(rot, i).slerp(_q(rot, i + 1), k)]


static func _p(pos: PackedFloat32Array, i: int) -> Vector3:
	return Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2])


static func _q(rot: PackedByteArray, i: int) -> Quaternion:
	var q = Quaternion((rot[i * 4] - 128) / 127.0, (rot[i * 4 + 1] - 128) / 127.0, (rot[i * 4 + 2] - 128) / 127.0, (rot[i * 4 + 3] - 128) / 127.0)
	return q.normalized() if q.length_squared() > 0.0001 else Quaternion.IDENTITY


func _process(_delta: float) -> void:
	if ghost.is_empty() or ghost_node == null:
		return
	var pose = pose_at(ghost, run_t)
	if pose.is_empty():
		ghost_node.visible = false
		set_process(false)
		return
	ghost_node.global_transform = Transform3D(Basis(pose[1]), pose[0])


func _show_ghost() -> void:
	if ghost_node == null or not is_instance_valid(ghost_node):
		ghost_node = build_ghost()
		replay.holder.add_child(ghost_node)
	var pose = pose_at(ghost, 0.0)
	if pose.is_empty():
		return
	ghost_node.global_transform = Transform3D(Basis(pose[1]), pose[0])
	ghost_node.visible = true


## A translucent whoop: four ducts and a canopy, no shadow, no collision.
static func build_ghost() -> Node3D:
	var root = Node3D.new()
	root.name = "run_ghost"
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.45, 0.95, 1.0, 0.42)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var duct = TorusMesh.new()
	duct.inner_radius = 0.016
	duct.outer_radius = 0.022
	duct.rings = 10
	duct.ring_segments = 5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var mi = MeshInstance3D.new()
			mi.mesh = duct
			mi.position = Vector3(sx * 0.031, 0, sz * 0.031)
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
	var body = BoxMesh.new()
	body.size = Vector3(0.03, 0.02, 0.045)
	var b = MeshInstance3D.new()
	b.mesh = body
	b.position.y = 0.008
	b.material_override = mat
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(b)
	# A soft halo so a 9 cm ghost can be seen from across a field.
	var halo = SphereMesh.new()
	halo.radius = 0.12
	halo.height = 0.24
	halo.radial_segments = 10
	halo.rings = 5
	var hm = StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.albedo_color = Color(0.45, 0.95, 1.0, 0.12)
	var h = MeshInstance3D.new()
	h.mesh = halo
	h.material_override = hm
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(h)
	return root


# --- HUD -------------------------------------------------------------------------

static func fmt(seconds: float) -> String:
	return "%d:%05.2f" % [int(seconds) / 60, fmod(seconds, 60.0)]


func _split(d: float) -> void:
	last_split = d
	_flash("%+.2f s" % d, Color(1.0, 0.4, 0.35) if d > 0.0 else Color(0.45, 1.0, 0.55))


func _flash(text: String, color: Color) -> void:
	_label.text = text
	_label.add_theme_color_override("font_color", color)
	_label.visible = true
	_hide.start(2.5)


# --- File ------------------------------------------------------------------------

func file_path() -> String:
	var f = replay.drone.get("save_file") if replay != null and replay.drone != null else null
	return str(f) + ".ghosts" if f is String and f != "" else ""


func load_file() -> void:
	store = {}
	var p = file_path()
	if p == "" or not FileAccess.file_exists(p):
		return
	var f = FileAccess.open_compressed(p, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return
	var d = f.get_var()
	f.close()
	if not (d is Dictionary) or int(d.get("version", 0)) != FILE_VERSION or not (d.get("runs") is Dictionary):
		return
	for id in d.runs:
		var r = d.runs[id]
		if r is Dictionary and r.get("pos") is PackedFloat32Array and r.get("rot") is PackedByteArray and r.get("gates") is PackedFloat32Array:
			store[str(id)] = r


func save_file() -> bool:
	var p = file_path()
	if p == "":
		return false
	var f = FileAccess.open_compressed(p + ".tmp", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("ghosts: can't write %s" % p)
		return false
	f.store_var({"version": FILE_VERSION, "hz": SAMPLE_HZ, "runs": store})
	f.close()
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	return DirAccess.rename_absolute(p + ".tmp", p) == OK
