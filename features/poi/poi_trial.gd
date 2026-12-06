extends Node3D
## A short time-trial line through one point of interest (in the style of
## features/missions/race_course.gd, but lighter: every ring of the line is
## one instance of a single MultiMesh, so the whole line is one draw call).
##
## Fly through the green start ring, then each yellow "next" ring in order.
## Pay = difficulty x seconds saved, against your personal best (or against
## the par time on your first finish). Best times are saved by poi.gd in
## drone.inventory["poi"]["trials"][poi_id].
##
## Gate crossing is tested analytically against the plane of the next ring
## only, from the drone's position this physics step and the last one.
## Idle cost: one distance check every 0.25 s.

const GATE_TIMEOUT := 25.0
const ABANDON_DISTANCE := 160.0
const START_CHECK_RANGE := 40.0
const SHOW_RANGE := 170.0

const C_START := Color(0.2, 1.0, 0.35, 1.0)
const C_NEXT := Color(1.0, 0.85, 0.1, 1.0)
const C_AFTER := Color(1.0, 0.45, 0.1, 0.9)
const C_IDLE := Color(1.0, 1.0, 1.0, 0.35)
const C_DONE := Color(1.0, 1.0, 1.0, 0.0)

var manager = null          # poi.gd
var poi_id := ""
var data := {}              # {"name", "difficulty", "par", "gates": [[local pos, radius], ...]}
var centers: Array = []     # world
var normals: Array = []
var radii: Array = []
var mmi: MultiMeshInstance3D
var label: Label3D

var state := "idle"
var next_i := 1
var race_time := 0.0
var since_gate := 0.0
var last_pos = null
var _idle_timer := 0.0
var _near := false
var _blocked_cooldown := 0.0


func setup(owner_manager, id: String, trial: Dictionary) -> void:
	manager = owner_manager
	poi_id = id
	data = trial
	name = "trial"


func _ready() -> void:
	_compute()
	_make_rings()
	_make_label()
	set_physics_process(false)
	_set_idle_look()


## Ring positions from the local layout (again after poi.gd re-snaps the POI).
func _compute() -> void:
	centers.clear()
	radii.clear()
	normals.clear()
	var n = data.gates.size()
	for g in data.gates:
		centers.append(to_global(g[0]))
		radii.append(float(g[1]))
	for i in n:
		var out_dir = Vector3.ZERO
		var in_dir = Vector3.ZERO
		if i + 1 < n:
			out_dir = (centers[i + 1] - centers[i]).normalized()
		if i > 0:
			in_dir = (centers[i] - centers[i - 1]).normalized()
		var dir = out_dir + in_dir
		if data.gates[i].size() > 2:
			dir = global_transform.basis * (data.gates[i][2] as Vector3)
		if dir.length() < 0.01:
			dir = Vector3.FORWARD
		normals.append(dir.normalized())


func refresh() -> void:
	if state == "racing":
		cancel()
	_compute()
	_place_rings()
	label.global_position = centers[0] + Vector3(0, radii[0] + 1.0, 0)


func _make_rings() -> void:
	var torus = TorusMesh.new()
	torus.inner_radius = 1.0
	torus.outer_radius = 1.12
	torus.rings = 40
	torus.ring_segments = 6
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	torus.material = m
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = torus
	mm.instance_count = centers.size()
	mmi = MultiMeshInstance3D.new()
	mmi.name = "rings"
	mmi.multimesh = mm
	mmi.top_level = true
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mmi)
	_place_rings()
	mmi.visible = false


func _place_rings() -> void:
	var mm = mmi.multimesh
	mmi.global_transform = Transform3D.IDENTITY
	for i in centers.size():
		var up = Vector3.UP if absf(normals[i].y) < 0.95 else Vector3.FORWARD
		# Torus axis is Y: point it along the travel direction, then scale to radius.
		var bs = Basis.looking_at(normals[i], up) * Basis(Vector3.RIGHT, PI * 0.5)
		bs = bs.scaled_local(Vector3.ONE * radii[i])
		mm.set_instance_transform(i, Transform3D(bs, centers[i]))


func _make_label() -> void:
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.005
	label.font_size = 56
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0)
	label.visibility_range_end = 60.0
	add_child(label)
	label.global_position = centers[0] + Vector3(0, radii[0] + 1.0, 0)
	update_label()


func update_label() -> void:
	var best = manager.trial_best(poi_id) if manager else null
	var t = "%s\n" % str(data.name).to_upper()
	t += "Difficulty %s   Par %.1f s\n" % ["*".repeat(int(data.difficulty)), float(data.par)]
	if best != null:
		t += "Best %.2f s\n" % float(best)
	t += "Fly through the green ring"
	label.text = t


func _set_color(i: int, c: Color) -> void:
	mmi.multimesh.set_instance_color(i, c)


func _set_idle_look() -> void:
	for i in centers.size():
		_set_color(i, C_START if i == 0 else C_IDLE)
	label.visible = true


func _set_race_look() -> void:
	label.visible = false
	for i in centers.size():
		var c = C_DONE
		if i == next_i:
			c = C_NEXT
		elif i == next_i + 1:
			c = C_AFTER
		elif i > next_i:
			c = C_IDLE
		_set_color(i, c)


## Called by poi.gd every 0.25 s while the POI is streamed in.
func tick(drone_pos: Vector3) -> void:
	var d = drone_pos.distance_to(centers[0])
	mmi.visible = state == "racing" or d < SHOW_RANGE
	_near = d < START_CHECK_RANGE
	set_physics_process(state == "racing" or _near)
	if not _near and state == "idle":
		last_pos = null


func crossed(i: int, p0: Vector3, p1: Vector3) -> bool:
	var c: Vector3 = centers[i]
	var n: Vector3 = normals[i]
	var d0 = (p0 - c).dot(n)
	var d1 = (p1 - c).dot(n)
	if (d0 < 0.0) == (d1 < 0.0):
		return false
	var t = d0 / (d0 - d1)
	return p0.lerp(p1, t).distance_to(c) <= radii[i] + 0.1


func _physics_process(delta: float) -> void:
	var drone = manager.drone if manager else null
	if drone == null or not is_instance_valid(drone):
		return
	if _blocked_cooldown > 0.0:
		_blocked_cooldown -= delta
	var p: Vector3 = drone.global_position
	if last_pos != null and p.distance_to(last_pos) > 4.0:
		last_pos = null  # teleported / respawned
	if state == "idle":
		if last_pos != null and crossed(0, last_pos, p):
			try_start()
	elif state == "racing":
		race_time += delta
		since_gate += delta
		if last_pos != null and crossed(next_i, last_pos, p):
			pass_gate()
		elif drone.get("dead"):
			abort("Crashed out of %s." % data.name)
		elif since_gate > GATE_TIMEOUT:
			abort("Too slow to the next ring: %s cancelled." % data.name)
		elif p.distance_to(centers[next_i]) > ABANDON_DISTANCE:
			abort("%s abandoned." % data.name)
		if state == "racing":
			_update_hud()
	last_pos = p


func try_start() -> void:
	if manager and not manager.can_start_trial(self):
		if _blocked_cooldown <= 0.0:
			manager.toast("Finish what you're doing before starting %s." % data.name, 3.0)
			_blocked_cooldown = 4.0
		return
	state = "racing"
	next_i = 1
	race_time = 0.0
	since_gate = 0.0
	manager.trial_started(self)
	manager.sound("start")
	manager.toast("%s - GO!" % data.name, 1.6)
	_set_race_look()
	_update_hud()


func pass_gate() -> void:
	since_gate = 0.0
	next_i += 1
	if next_i >= centers.size():
		finish()
		return
	manager.sound("gate")
	_set_race_look()


func _update_hud() -> void:
	var best = manager.trial_best(poi_id)
	var info = "Ring %d / %d" % [next_i, centers.size() - 1]
	info += ("    Best %.2f s" % float(best)) if best != null else ("    Par %.1f s" % float(data.par))
	manager.trial_hud(self, "%.2f" % race_time, info, centers[next_i], "Ring %d" % next_i)


func finish() -> void:
	var t = snappedf(race_time, 0.01)
	var best = manager.trial_best(poi_id)
	var reference = float(best) if best != null else float(data.par)
	var saved = maxf(0.0, reference - t)
	var pay = int(ceil(saved * float(data.difficulty))) if saved > 0.0 else 0
	var lines = ["%s: %.2f s" % [data.name, t]]
	if best == null:
		if saved > 0.0:
			lines.append("%.2f s under par x difficulty %d" % [saved, int(data.difficulty)])
		else:
			lines.append("Par is %.1f s: beat it to get paid" % float(data.par))
	elif t < float(best):
		lines.append("New best! %.2f s faster x difficulty %d" % [saved, int(data.difficulty)])
	else:
		lines.append("Best is %.2f s: beat it to get paid" % float(best))
	if pay > 0:
		lines.append("+%d crystals" % pay)
	manager.trial_finished(self, t, pay)
	manager.sound("finish")
	manager.toast("\n".join(lines), 6.0)
	_end()


func abort(reason: String) -> void:
	manager.sound("fail")
	manager.toast(reason, 3.5)
	_end()


func _end() -> void:
	state = "idle"
	last_pos = null
	_set_idle_look()
	update_label()
	manager.trial_ended(self)


## For tests / the integrator: cancel without a message.
func cancel() -> void:
	if state == "racing":
		_end()
