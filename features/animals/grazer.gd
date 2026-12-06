extends Node3D
## Ground animal (brush rabbit or Columbian black-tailed deer): grazes, wanders, notices the drone, flees.
## How close you can get depends on how fast you are flying: creep in slowly
## and they let you near; race in and they bolt early. Gunfire scares them.
## No physics body: it follows the ground with short downward raycasts.

const Kit = preload("res://features/animals/animal_mesh.gd")

const SPECIES := {
	"rabbit": {"walk": 0.5, "run": 6.0, "notice": 7.0, "flee": 4.0, "hop": 0.12, "stride": 2.2,
			"graze_head": -0.55, "eye": 0.15, "zigzag": true},
	"deer": {"walk": 0.8, "run": 9.0, "notice": 20.0, "flee": 11.0, "hop": 0.35, "stride": 0.9,
			"graze_head": -1.0, "eye": 1.3, "zigzag": false},
}

var manager = null
var species := "rabbit"
var cfg: Dictionary
var state := "graze"
var state_t := 0.0
var home := Vector3.ZERO
var dir := Vector3.FORWARD
var speed := 0.0
var target_y := 0.0
var model: Node3D
var head: Node3D
var _probe_t := 0.0
var _block_t := 0.0
var _zig_t := 0.0
var _zig := 0.0
var _phase := 0.0
var _sleep_t := 0.0
var _half := false


func place(p: Vector3) -> void:
	global_position = p
	target_y = p.y
	home = p
	rotation.y = randf() * TAU
	state_t = randf_range(1.0, 5.0)


func keep_alive() -> bool:
	return false


func _ready() -> void:
	cfg = SPECIES[species]
	model = Node3D.new()
	add_child(model)
	if species == "rabbit":
		_build_rabbit()
	else:
		_build_deer()
	var s := randf_range(0.85, 1.15)
	model.scale = Vector3.ONE * s


func _build_rabbit() -> void:
	var fur := [Color(0.45, 0.36, 0.26), Color(0.55, 0.5, 0.45), Color(0.35, 0.28, 0.2)].pick_random() as Color
	var key := "rabbit_%s" % fur.to_html()
	model.add_child(Kit.instance(key, func():
		return [
			[Kit.sphere(0.075), Kit.xf(Vector3(0, 0.1, 0.01), Vector3.ZERO, Vector3(0.9, 0.95, 1.5)), fur],
			[Kit.sphere(0.03), Kit.xf(Vector3(0, 0.12, 0.12)), Color(0.95, 0.95, 0.95)],
			[Kit.box(Vector3(0.03, 0.04, 0.09)), Kit.xf(Vector3(0.05, 0.03, 0.04)), fur],
			[Kit.box(Vector3(0.03, 0.04, 0.09)), Kit.xf(Vector3(-0.05, 0.03, 0.04)), fur],
		]))
	head = Node3D.new()
	head.position = Vector3(0, 0.15, -0.08)
	model.add_child(head)
	head.add_child(Kit.instance(key + "_head", func():
		return [
			[Kit.sphere(0.045), Kit.xf(Vector3(0, 0.0, -0.03), Vector3.ZERO, Vector3(0.9, 0.9, 1.2)), fur],
			[Kit.box(Vector3(0.022, 0.1, 0.035)), Kit.xf(Vector3(0.022, 0.07, 0.0), Vector3(0, 0, -10)), fur],
			[Kit.box(Vector3(0.022, 0.1, 0.035)), Kit.xf(Vector3(-0.022, 0.07, 0.0), Vector3(0, 0, 10)), fur],
			[Kit.sphere(0.008), Kit.xf(Vector3(0.03, 0.01, -0.06)), Color(0.05, 0.05, 0.05)],
			[Kit.sphere(0.008), Kit.xf(Vector3(-0.03, 0.01, -0.06)), Color(0.05, 0.05, 0.05)],
		]))


func _build_deer() -> void:
	var stag := randf() < 0.35
	var fur := Color(0.5, 0.38, 0.27)   # black-tails run greyer than mule deer
	var belly := Color(0.85, 0.75, 0.6)
	var hoof := Color(0.15, 0.12, 0.1)
	model.add_child(Kit.instance("deer_body_blacktail", func():
		var legs := []
		for x in [-0.12, 0.12]:
			for z in [-0.38, 0.38]:
				legs.append([Kit.cyl(0.035, 0.025, 0.8), Kit.xf(Vector3(x, 0.4, z)), fur])
				legs.append([Kit.cyl(0.03, 0.03, 0.06), Kit.xf(Vector3(x, 0.03, z)), hoof])
		return legs + [
			[Kit.sphere(0.25), Kit.xf(Vector3(0, 0.98, 0), Vector3.ZERO, Vector3(0.75, 0.85, 2.1)), fur],
			[Kit.sphere(0.2), Kit.xf(Vector3(0, 0.9, 0), Vector3.ZERO, Vector3(0.7, 0.6, 1.8)), belly],
			# The black-tail's tail: white underneath, black on top.
			[Kit.box(Vector3(0.09, 0.16, 0.04)), Kit.xf(Vector3(0, 1.06, 0.52), Vector3(-30, 0, 0)), belly],
			[Kit.box(Vector3(0.1, 0.17, 0.03)), Kit.xf(Vector3(0, 1.08, 0.545), Vector3(-30, 0, 0)), Color(0.06, 0.05, 0.05)],
			[Kit.sphere(0.13), Kit.xf(Vector3(0, 1.0, 0.42), Vector3.ZERO, Vector3(0.9, 0.9, 0.5)), Color(0.8, 0.72, 0.6)],
		]))
	head = Node3D.new()
	head.position = Vector3(0, 1.1, -0.42)
	model.add_child(head)
	head.add_child(Kit.instance("deer_head_stag" if stag else "deer_head", func():
		var parts := [
			[Kit.cyl(0.07, 0.1, 0.5), Kit.xf(Vector3(0, 0.2, -0.08), Vector3(-25, 0, 0)), fur],
			[Kit.box(Vector3(0.14, 0.15, 0.3)), Kit.xf(Vector3(0, 0.45, -0.25), Vector3(15, 0, 0)), fur],
			[Kit.box(Vector3(0.07, 0.07, 0.04)), Kit.xf(Vector3(0, 0.41, -0.41)), hoof],
			[Kit.box(Vector3(0.14, 0.05, 0.02)), Kit.xf(Vector3(0.12, 0.55, -0.18), Vector3(0, 0, -30)), fur],
			[Kit.box(Vector3(0.14, 0.05, 0.02)), Kit.xf(Vector3(-0.12, 0.55, -0.18), Vector3(0, 0, 30)), fur],
		]
		if stag:
			var horn := Color(0.8, 0.72, 0.58)
			for sx in [-1.0, 1.0]:
				parts.append([Kit.cyl(0.012, 0.02, 0.35), Kit.xf(Vector3(0.07 * sx, 0.7, -0.15), Vector3(-15, 0, -25 * sx)), horn])
				parts.append([Kit.cyl(0.01, 0.015, 0.18), Kit.xf(Vector3(0.12 * sx, 0.8, -0.24), Vector3(-60, 0, -10 * sx)), horn])
		return parts))


func hear_noise(_from: Vector3) -> void:
	_set_state("flee", randf_range(3.0, 5.0))


func _set_state(s: String, t: float) -> void:
	state = s
	state_t = t
	if s == "wander":
		var a := randf() * TAU
		var tgt := home + Vector3(cos(a), 0, sin(a)) * randf_range(1.0, 7.0)
		var d := tgt - global_position
		d.y = 0
		if d.length() > 0.1:
			dir = d.normalized()


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var dp: Vector3 = manager.drone.global_position
	var to_d := dp - global_position
	var dist := to_d.length()
	# Nobody is watching: think twice a second, don't move.
	if dist > 70.0:
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 0.5
		speed = 0.0
		return
	# Mid range: half rate (nobody sees a rabbit's hop at 30 Hz from 30 m).
	if dist > 30.0 and state != "flee":
		_half = not _half
		if _half:
			return
		delta *= 2.0

	var dspeed: float = manager.drone_velocity().length()
	var wary := clampf(dspeed / 3.0, 0.4, 1.5)
	var notice: float = cfg["notice"] * wary
	var flee_r: float = cfg["flee"] * wary
	var overhead: bool = to_d.y > cfg["notice"]  # far above: not a threat
	state_t -= delta

	match state:
		"graze", "wander":
			if not overhead and dist < notice:
				_set_state("alert", randf_range(0.8, 1.4))
			elif state_t <= 0.0:
				if state == "graze":
					_set_state("wander", randf_range(1.5, 4.0))
				else:
					_set_state("graze", randf_range(2.0, 6.0))
		"alert":
			if not overhead and dist < flee_r:
				_set_state("flee", randf_range(3.0, 5.0))
			elif state_t <= 0.0:
				if dist > notice or overhead:
					_set_state("graze", randf_range(1.0, 3.0))
				else:
					state_t = 0.5  # keep watching
		"flee":
			if state_t <= 0.0 and dist > cfg["notice"] * 1.8:
				home = global_position
				_set_state("alert", 1.0)

	var want_speed := 0.0
	var head_x := 0.0
	match state:
		"graze":
			head_x = cfg["graze_head"] + sin(Time.get_ticks_msec() * 0.008) * 0.05
		"wander":
			want_speed = cfg["walk"]
		"alert":
			head_x = 0.25
			var flat := Vector3(to_d.x, 0, to_d.z)
			if flat.length() > 0.1:
				dir = dir.slerp(flat.normalized(), minf(delta * 4.0, 1.0)).normalized()
		"flee":
			want_speed = cfg["run"]
			var away := Vector3(-to_d.x, 0, -to_d.z)
			if away.length() > 0.1:
				away = away.normalized()
				if cfg["zigzag"]:
					_zig_t -= delta
					if _zig_t <= 0.0:
						_zig_t = randf_range(0.3, 0.7)
						_zig = randf_range(-0.9, 0.9)
					away = away.rotated(Vector3.UP, _zig)
				dir = dir.slerp(away, minf(delta * 5.0, 1.0)).normalized()
	speed = move_toward(speed, want_speed, delta * 12.0)

	if speed > 0.01:
		_move(delta)
	global_position.y = move_toward(global_position.y, target_y, delta * maxf(2.0, speed * 2.0))
	if dir.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), minf(delta * 8.0, 1.0))

	# Animation: hop/bound while moving, head down to graze, up when alert.
	if speed > 0.05:
		_phase += delta * speed * cfg["stride"]
		var amp: float = cfg["hop"] * clampf(speed / cfg["run"] + 0.3, 0.3, 1.0)
		model.position.y = absf(sin(_phase)) * amp
		model.rotation.x = cos(_phase) * 0.12 * (speed / cfg["run"])
	else:
		model.position.y = move_toward(model.position.y, 0.0, delta)
		model.rotation.x = move_toward(model.rotation.x, 0.0, delta)
	head.rotation.x = lerp(head.rotation.x, head_x, minf(delta * 6.0, 1.0))


func _move(delta: float) -> void:
	var eye: float = cfg["eye"]
	_block_t -= delta
	if _block_t <= 0.0:
		_block_t = 0.25
		var from := global_position + Vector3(0, eye * 0.6, 0)
		if manager.blocked(from, from + dir * maxf(eye, 0.6)):
			dir = dir.rotated(Vector3.UP, [-1.8, 1.8].pick_random())
	var step := dir * speed * delta
	_probe_t -= delta
	if _probe_t <= 0.0:
		_probe_t = 0.1
		var probe := global_position + dir * maxf(speed * 0.15, 0.2)
		var gy: float = manager.ground_y(probe, 1.5, 3.0)
		if is_nan(gy):
			# Cliff, water hole or terrain not loaded: turn back.
			dir = -dir
			return
		target_y = gy
	global_position += step
	if global_position.distance_to(home) > 40.0 and state != "flee":
		home = global_position
