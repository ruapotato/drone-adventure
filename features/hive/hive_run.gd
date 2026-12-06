extends Node3D
## A tunnel hoop run: ring gates down the centre line of one hive tunnel,
## with the race-course look and timing from features/missions/race_course.gd
## (copied, not shared: green start gate, yellow next, orange after; a gate
## counts when the drone's path crosses its disc).
##
## Pay = difficulty x seconds saved against par, the same rule as the surface
## hoop trails (features/hoops), but paid once: the first finish pays every
## second under par, later finishes pay only the seconds you beat your best by
## (against par, so it never pays twice for the same second) plus REPEAT_PAY,
## like the race courses' small repeat base. Par is the sum of per-gate budgets computed
## like hoop_rules.gd's segment_budget(): a base allowance, the leg length at
## a reference speed capped to 80% of what the drone can fly on that slope,
## and an allowance per radian of turn.

const Fx = preload("res://features/hive/hive_fx.gd")
const Layout = preload("res://features/hive/hive_layout.gd")

const GATE_TIMEOUT := 25.0
## Crystals per difficulty point for finishing a run you have finished before
## (Mouth Drop 4, Rift Dive 6, Corkscrew 9). Full pay only for a new best.
const REPEAT_PAY := 2.0
const ABANDON_DISTANCE := 60.0
const START_CHECK_RANGE := 25.0

var hive = null
var run_id := ""
var data := {}
var centers := []
var normals := []
var radius := 1.3
var par := 0.0
var legs := []            # per-gate budget (s)
var gates := []
var meshes := []
var label: Label3D
var state := "idle"
var next_i := 1
var race_time := 0.0
var since_gate := 0.0
var last_pos = null
var idle_timer := 0.0
var near_start := false
var active := false

var mat_start: StandardMaterial3D
var mat_idle: StandardMaterial3D
var mat_next: StandardMaterial3D
var mat_after: StandardMaterial3D


func setup(owner_hive, id: String, d: Dictionary) -> void:
	hive = owner_hive
	run_id = id
	data = d
	name = id
	radius = d.gate_r
	var pts: Array = Layout.TUNNELS[d.tunnel].pts.duplicate()
	if d.get("reverse", false):
		pts.reverse()
	centers = _resample(pts, d.spacing)
	var n = centers.size()
	for i in n:
		var a = centers[max(i - 1, 0)]
		var b = centers[min(i + 1, n - 1)]
		normals.append((b - a).normalized())
	var diff = difficulty01()
	par = 0.0
	legs = [0.0]
	for i in range(1, n):
		var leg = segment_budget(diff, centers[i - 1], centers[i], centers[i - 2] if i >= 2 else null)
		legs.append(leg)
		par += leg
	par = snappedf(par, 0.1)


static func _resample(pts: Array, spacing: float) -> Array:
	var out = [pts[0]]
	var carry = 0.0
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var L = a.distance_to(b)
		var d = spacing - carry
		while d < L - 0.5:
			out.append(a.lerp(b, d / L))
			d += spacing
		carry = L - (d - spacing)
	if out[-1].distance_to(pts[-1]) > spacing * 0.4:
		out.append(pts[-1])
	else:
		out[-1] = pts[-1]
	return out


func difficulty01() -> float:
	# hoops: multiplier = lerp(1, 5, d)
	return clamp((float(data.difficulty) - 1.0) / 4.0, 0.0, 1.0)


# --- Par (after features/hoops/hoop_rules.gd) -------------------------------------

static func segment_budget(d: float, a: Vector3, b: Vector3, prev) -> float:
	var delta = b - a
	var horiz = Vector2(delta.x, delta.z).length()
	var grade = delta.y / max(horiz, 0.5)
	var v_use = min(lerp(4.0, 7.5, d), 0.8 * max_speed_on_grade(grade))
	var turn = 0.0
	if prev != null:
		turn = acos(clamp((a - prev).normalized().dot(delta.normalized()), -1.0, 1.0))
	return lerp(2.0, 0.9, d) + delta.length() / v_use + lerp(1.0, 0.5, d) * turn


## Max steady speed along a slope at half battery, from drone.gd's tuning
## (thrust_to_weight 1.5, drag 0.25 + 0.082 v, tilt 50 deg, fall drag 0.25).
static func max_speed_on_grade(grade: float) -> float:
	var g = 9.8
	var tw = 1.5 * (1.0 - 0.5 * 0.2)
	var tmax = tw * g
	var tan_tilt = tan(deg_to_rad(50.0))
	var gam = atan(grade)
	var lo = 0.0
	var hi = 60.0
	for i in 30:
		var v = (lo + hi) * 0.5
		var drag = (0.25 + 0.082 * v) * v
		var dx = drag * cos(gam)
		var dy = drag * sin(gam)
		if dy < 0.0:
			dy *= 0.25
		var ty = g + dy
		if ty > 0.0 and dx * dx + ty * ty <= tmax * tmax and dx / ty <= tan_tilt:
			lo = v
		else:
			hi = v
	return lo


func payout(t: float) -> int:
	return roundi(max(par - t, 0.0) * float(data.difficulty))


## Pay for a finish in t seconds given the previous best (null = first finish):
## seconds under par not already paid for, x difficulty, plus REPEAT_PAY x
## difficulty on repeats. Returns [seconds paid for, crystals].
func run_pay(t: float, old_best) -> Array:
	if old_best == null:
		return [max(par - t, 0.0), payout(t)]
	var paid_to = min(float(old_best), par)
	var gain = max(paid_to - t, 0.0)
	return [gain, roundi(gain * float(data.difficulty) + REPEAT_PAY * float(data.difficulty))]


# --- Build -----------------------------------------------------------------------

func _ready() -> void:
	mat_start = _mat(Color(0.2, 1.0, 0.35), 1.0, 2.5)
	mat_idle = _mat(Color(1, 1, 1), 0.28, 0.5)
	mat_next = _mat(Color(1.0, 0.85, 0.1), 1.0, 3.0)
	mat_after = _mat(Color(1.0, 0.45, 0.1), 0.55, 1.0)
	for i in centers.size():
		var gate = Node3D.new()
		gate.name = "gate_%d" % i
		add_child(gate)
		var mesh = MeshInstance3D.new()
		var torus = TorusMesh.new()
		torus.inner_radius = radius
		torus.outer_radius = radius + 0.12
		torus.rings = 40
		torus.ring_segments = 6
		mesh.mesh = torus
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.visibility_range_end = 90.0
		mesh.rotation_degrees.x = 90.0
		gate.add_child(mesh)
		var up = Vector3.UP if abs(normals[i].y) < 0.95 else Vector3.FORWARD
		gate.global_transform = Transform3D(Basis.looking_at(normals[i], up), centers[i])
		gates.append(gate)
		meshes.append(mesh)
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.005
	label.font_size = 56
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0)
	label.visibility_range_end = 40.0
	add_child(label)
	label.global_position = centers[0] + Vector3(0, radius + 1.0, 0)
	_update_label()
	_idle_look()
	set_active(false)


func _mat(color: Color, alpha: float, energy: float) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Streamed by hive.gd: only runs near the drone process / draw.
func set_active(on: bool) -> void:
	if not on and state == "racing":
		return
	active = on
	visible = on
	set_physics_process(on)
	if not on:
		last_pos = null


# --- Saved results -------------------------------------------------------------------

func results() -> Dictionary:
	var inv = hive.drone.inventory
	if not (inv.get("hive_runs") is Dictionary):
		inv["hive_runs"] = {}
	if not inv["hive_runs"].has(run_id):
		inv["hive_runs"][run_id] = {"best": null, "runs": 0}
	return inv["hive_runs"][run_id]


func _update_label() -> void:
	var text = "%s\n%s x%.1f   Par %s\n" % [String(data.name).to_upper(), "TUNNEL RUN", float(data.difficulty), _fmt(par)]
	if hive and hive.drone and hive.drone.inventory is Dictionary:
		var best = results().get("best")
		if best != null:
			text += "Best %s\n" % _fmt(best)
	text += "Fly through the green gate"
	label.text = text


static func _fmt(t) -> String:
	if t == null:
		return "--"
	return "%d:%05.2f" % [int(t) / 60, fmod(t, 60.0)]


# --- Looks -------------------------------------------------------------------------------

func _idle_look() -> void:
	for i in meshes.size():
		meshes[i].visible = true
		meshes[i].material_override = mat_start if i == 0 else mat_idle
	label.visible = true


func _race_look() -> void:
	label.visible = false
	for i in meshes.size():
		if i < next_i:
			meshes[i].visible = false
		elif i == next_i:
			meshes[i].visible = true
			meshes[i].material_override = mat_next
		elif i == next_i + 1:
			meshes[i].visible = true
			meshes[i].material_override = mat_after
		else:
			meshes[i].visible = true
			meshes[i].material_override = mat_idle


# --- Logic ---------------------------------------------------------------------------------

func crossed(i: int, p0: Vector3, p1: Vector3) -> bool:
	var c = centers[i]
	var n = normals[i]
	var d0 = (p0 - c).dot(n)
	var d1 = (p1 - c).dot(n)
	if (d0 < 0.0) == (d1 < 0.0):
		return false
	var t = d0 / (d0 - d1)
	return p0.lerp(p1, t).distance_to(c) <= radius + 0.08


func _physics_process(delta: float) -> void:
	var drone = hive.drone
	if drone == null:
		return
	var p = drone.global_position
	if last_pos != null and p.distance_to(last_pos) > 4.0:
		last_pos = null
	if state == "idle":
		idle_timer -= delta
		if idle_timer <= 0.0:
			idle_timer = 0.25
			near_start = p.distance_to(centers[0]) < START_CHECK_RANGE
		if near_start and last_pos != null and crossed(0, last_pos, p):
			_start()
	elif state == "racing":
		race_time += delta
		since_gate += delta
		if last_pos != null and crossed(next_i, last_pos, p):
			_pass_gate()
		elif drone.get("dead"):
			_abort("You crashed out of %s." % data.name)
		elif since_gate > GATE_TIMEOUT:
			_abort("Too slow - %s cancelled." % data.name)
		elif p.distance_to(centers[next_i]) > ABANDON_DISTANCE:
			_abort("%s abandoned." % data.name)
	last_pos = p


func _start() -> void:
	if hive.current_run != null and hive.current_run != self:
		return
	state = "racing"
	next_i = 1
	race_time = 0.0
	since_gate = 0.0
	hive.current_run = self
	hive.run_sound("start")
	hive.toast("%s - GO!  Par %s" % [data.name, _fmt(par)])
	_race_look()


func _pass_gate() -> void:
	since_gate = 0.0
	next_i += 1
	if next_i >= centers.size():
		_finish()
		return
	hive.run_sound("gate")
	_race_look()


func _finish() -> void:
	var t = race_time
	var r = results()
	var lines = ["%s: %s  (par %s)" % [data.name, _fmt(t), _fmt(par)]]
	var old = r.get("best")
	if old == null or t < float(old):
		r["best"] = snappedf(t, 0.01)
		if old != null:
			lines.append("New best! (was %s)" % _fmt(old))
	r["runs"] = int(r.get("runs", 0)) + 1
	var rp = run_pay(t, old)
	var pay: int = rp[1]
	if old == null and pay > 0:
		lines.append("%.1f s under par x%.1f = +%d crystals" % [par - t, float(data.difficulty), pay])
	elif old == null:
		lines.append("Beat par to earn crystals.")
	elif float(rp[0]) > 0.0:
		lines.append("%.1f s off your paid time x%.1f + repeat = +%d crystals" % [float(rp[0]), float(data.difficulty), pay])
	else:
		lines.append("Repeat run +%d. Beat %s for full pay." % [pay, _fmt(min(float(old), par))])
	hive.pay(pay)
	hive.run_sound("finish")
	hive.toast("\n".join(lines))
	_end()


func _abort(reason: String) -> void:
	hive.run_sound("fail")
	hive.toast(reason)
	_end()


func _end() -> void:
	state = "idle"
	near_start = false
	if hive.current_run == self:
		hive.current_run = null
	_idle_look()
	_update_label()


func cancel() -> void:
	if state == "racing":
		_end()


func status() -> Dictionary:
	return {"id": run_id, "name": data.name, "time": race_time, "par": par,
		"gate": next_i, "gates": centers.size() - 1, "difficulty": data.difficulty,
		"next_gate_pos": centers[min(next_i, centers.size() - 1)]}
