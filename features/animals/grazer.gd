extends Node3D
## Ground animal (brush rabbit or Columbian black-tailed deer): grazes, wanders, notices the drone, flees.
## How close you can get depends on how fast you are flying: creep in slowly
## and they let you near; race in and they bolt early. Gunfire scares them.
## No physics body: it follows the ground with short downward raycasts.
##
## Sizes (BASE_SCALE): a black-tailed deer stands ~0.9 m at the shoulder, a
## brush rabbit is ~0.3 m long.
##
## Hit by an airsoft round (gun-only hitbox, reactions.gd): a rabbit thumps
## and does a startled straight-up jump before it bolts; a deer stamps and
## snorts at you (STAMP_TIME, the tell), then bolts. A buck may instead make
## a short bluff charge: it runs at you with a "!" and veers off at the last
## moment (a harmless bump if you sit still low in its path - climb or move).
##
## One-off: the white stag (set `white` before add_child). Calm, lets you
## close; hover slowly within ADMIRE_DIST for ADMIRE_TIME for a field-guide
## secret.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const BASE_SCALE := {"rabbit": 1.0, "deer": 0.78}
const STAMP_TIME := 0.9
const BLUFF_TIME := 1.8
const BLUFF_BUMP := 3.0       # m/s, harmless
const ADMIRE_DIST := 12.0
const ADMIRE_TIME := 4.0

const SPECIES := {
	"rabbit": {"walk": 0.5, "run": 6.0, "notice": 7.0, "flee": 4.0, "hop": 0.12, "stride": 2.2,
			"graze_head": -0.55, "eye": 0.15, "zigzag": true},
	"deer": {"walk": 0.8, "run": 9.0, "notice": 20.0, "flee": 11.0, "hop": 0.35, "stride": 0.9,
			"graze_head": -1.0, "eye": 1.0, "zigzag": false},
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
var stag := false
var white := false             # the white stag (one-off)
var hits := 0
var size := 1.0
var bluffs := 0                # for tests
var bumped := false
var _charge := false
var _admire_t := 0.0
var _admired := false
var _snd: AudioStreamPlayer3D
var _tell: Label3D
var _shapes: Array = []


func place(p: Vector3) -> void:
	global_position = p
	target_y = p.y
	home = p
	rotation.y = randf() * TAU
	state_t = randf_range(1.0, 5.0)


var claw := Grapple.new()       # the grabber claw (grapple.gd)
var _claw_home := Vector3.ZERO  # where it stood when grabbed: put back there if a drop goes wrong


func keep_alive() -> bool:
	return claw.active()


# --- The grabber claw (features/combat/claw.gd, grapple.gd) ---------------------

func claw_info(_shape: int) -> Dictionary:
	if species == "rabbit":
		return {"name": "Rabbit", "mass": 0.15, "hang": 0.42}
	var d := {"name": "White stag" if white else ("Buck" if stag else "Deer"), "mass": 4.0 if stag else 3.0, "hang": 1.9 * size}
	if stag and not white:
		d["breaks_free"] = 4.0
	return d


func claw_pos(_shape: int) -> Vector3:
	return global_position + Vector3(0, (0.12 if species == "rabbit" else 1.05 * size), 0)


func claw_grabbed(_shape: int, _drone, lifted: bool) -> void:
	if not claw.active():
		_claw_home = global_position     # on the ground (not caught again in mid-fall or off a roof)
	claw.grab(0, lifted, global_position)
	speed = 0.0
	if manager == null:
		return
	if species == "rabbit":
		manager.toast("One rabbit, collected. Its legs have not stopped running.")
	elif lifted:
		manager.toast("The deer rises, stiff-legged and deeply offended.")
	else:
		manager.toast("A deer on a lead. Slow and steady, or it digs its hooves in.")


func claw_hold(_shape: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(_shape: int, velocity: Vector3) -> void:
	var broke := not claw.lifted and stag and not white
	claw.release(velocity)
	home = global_position
	if broke:
		_on_hit(global_position, global_position)     # stamps, snorts, may bluff-charge
	else:
		_set_state("flee", randf_range(2.0, 3.5))


func _claw_update(delta: float) -> void:
	var air := claw.lifted or claw.falling == 0
	# "Home" for a drop that ends in the river, on a roof or out of the world
	# is the ground it was taken from (the release point is up in the air).
	global_position = claw.step(self, 0, global_position, delta, float(cfg["walk"]) * 1.6, _claw_home)
	target_y = global_position.y
	if not claw.owns(0) and claw.perch < 0:
		home = global_position      # landed: this is home now
	if claw.moving:
		rotation.y = lerp_angle(rotation.y, claw.heading, minf(delta * 5.0, 1.0))
		dir = Vector3(-sin(rotation.y), 0, -cos(rotation.y))
	_phase += delta * (14.0 if air else 6.0)
	if air:
		model.position.y = 0.0
		model.rotation.x = sin(_phase) * 0.22      # legs going in the air
	elif claw.moving:
		model.position.y = absf(sin(_phase)) * float(cfg["hop"]) * 0.5
		model.rotation.x = 0.0
	else:
		model.position.y = move_toward(model.position.y, 0.0, delta)
		model.rotation.x = move_toward(model.rotation.x, 0.0, delta)
	head.rotation.x = lerp(head.rotation.x, 0.3, minf(delta * 6.0, 1.0))


func _ready() -> void:
	cfg = SPECIES[species]
	model = Node3D.new()
	add_child(model)
	if species == "rabbit":
		_build_rabbit()
	else:
		_build_deer()
	size = float(BASE_SCALE[species]) * randf_range(0.93, 1.07) * (1.08 if stag else 1.0)
	model.scale = Vector3.ONE * size
	if species == "deer":
		_shapes = React.hitbox(self, 0.5 * size, Vector3(0, 0.95 * size, 0), _on_hit)[1]
	else:
		_shapes = React.hitbox(self, 0.16, Vector3(0, 0.1, 0), _on_hit)[1]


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
	stag = white or randf() < 0.35
	var fur := Color(0.31, 0.21, 0.13)   # darker brown (read too light in game)
	var belly := Color(0.6, 0.5, 0.38)
	var hoof := Color(0.15, 0.12, 0.1)
	if white:
		fur = Color(0.93, 0.92, 0.88)
		belly = Color(0.98, 0.97, 0.94)
	var tag := "_white" if white else ""
	model.add_child(Kit.instance("deer_body_blacktail" + tag, func():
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
	head.add_child(Kit.instance(("deer_head_stag" if stag else "deer_head") + tag, func():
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
	if state in ["stamp", "bluff", "thump"]:
		return
	_set_state("flee", randf_range(3.0, 5.0))


## An airsoft round landed (reactions.gd hitbox).
func _on_hit(_point: Vector3, _from: Vector3, _shape := 0) -> void:
	hits += 1
	if state in ["stamp", "bluff", "thump"]:
		return
	if _snd == null:
		_snd = Kit.player(Audio.stream("snort"), 0.0, 40.0)
		_snd.position = Vector3(0, 0.8 * size, 0)
		add_child(_snd)
	_snd.pitch_scale = randf_range(0.9, 1.1) * (1.7 if species == "rabbit" else 1.0)
	_snd.play()
	if species == "rabbit":
		_set_state("thump", 0.55)
		return
	_charge = stag and not white and (hits >= 2 or randf() < 0.5)
	_set_state("stamp", STAMP_TIME)
	if manager != null:
		manager.toast("The buck stamps and snorts. He looks cross." if _charge else "The deer stamps a hoof and snorts at you.")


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
	if claw.active():
		if claw.perch >= 0:
			claw.perch_step(delta, global_position, home)
		if claw.owns(0):
			_claw_update(delta)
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
	if dist > 30.0 and not (state in ["flee", "stamp", "bluff", "thump"]):
		_half = not _half
		if _half:
			return
		delta *= 2.0

	if dist < 4.0:
		React.clear_of_drone(_shapes, manager.drone)
	var dspeed: float = manager.drone_velocity().length()
	var wary := clampf(dspeed / 3.0, 0.4, 1.5)
	var notice: float = cfg["notice"] * wary * (0.4 if white else 1.0)
	var flee_r: float = cfg["flee"] * wary * (0.4 if white else 1.0)
	if white and not _admired:
		_admire(delta, dist, dspeed)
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
		"thump":
			if state_t <= 0.0:
				_set_state("flee", randf_range(3.0, 5.0))
		"stamp":
			if state_t <= 0.0:
				if _charge and dist < 30.0 and to_d.y < 3.5:
					bluffs += 1
					bumped = false
					_set_state("bluff", BLUFF_TIME)
				else:
					_set_state("flee", randf_range(3.0, 5.0))
		"bluff":
			var hd := Vector2(to_d.x, to_d.z).length()
			if not bumped and hd < 1.2 and to_d.y > -0.5 and to_d.y < 1.7 * size:
				bumped = true
				React.knock(manager.drone, Vector3(dir.x, 0.5, dir.z), BLUFF_BUMP)
				manager.toast("The buck bluff-charged right through you!")
			if state_t <= 0.0 or hd < 2.2:
				_charge = false
				_set_state("flee", randf_range(3.0, 5.0))
	if _tell != null or state == "bluff":
		_show_tell(state == "bluff")

	var want_speed := 0.0
	var head_x := 0.0
	match state:
		"graze":
			head_x = cfg["graze_head"] + sin(Time.get_ticks_msec() * 0.008) * 0.05
		"wander":
			want_speed = cfg["walk"]
		"alert", "stamp":
			head_x = 0.25 if state == "alert" else 0.4
			var flat := Vector3(to_d.x, 0, to_d.z)
			if flat.length() > 0.1:
				dir = dir.slerp(flat.normalized(), minf(delta * 4.0, 1.0)).normalized()
		"bluff":
			want_speed = cfg["run"]
			head_x = -0.5     # head and antlers down
			var at := Vector3(to_d.x, 0, to_d.z)
			if at.length() > 0.1:
				dir = dir.slerp(at.normalized(), minf(delta * 2.5, 1.0)).normalized()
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
	elif state == "thump":
		# The startled straight-up jump.
		model.position.y = sin(clampf(1.0 - state_t / 0.55, 0.0, 1.0) * PI) * 0.45
	elif state == "stamp":
		model.position.y = 0.0
		model.rotation.x = -absf(sin(state_t * 14.0)) * 0.07
	else:
		model.position.y = move_toward(model.position.y, 0.0, delta)
		model.rotation.x = move_toward(model.rotation.x, 0.0, delta)
	head.rotation.x = lerp(head.rotation.x, head_x, minf(delta * 6.0, 1.0))


func _show_tell(on: bool) -> void:
	if _tell == null:
		_tell = Kit.marker("!", Color(1, 0.2, 0.15))
		_tell.position = Vector3(0, 2.1 * size, 0)
		add_child(_tell)
	_tell.visible = on


## The white stag: hold still nearby and it looks right at you.
func _admire(delta: float, dist: float, dspeed: float) -> void:
	if dist < ADMIRE_DIST and dspeed < 1.5 and state != "flee" and hits == 0:
		_admire_t += delta
		if _admire_t >= ADMIRE_TIME:
			_admired = true
			manager.guide.complete("white_stag", "The white stag of the Umpqua looked right at you.", true)
	else:
		_admire_t = maxf(_admire_t - delta, 0.0)


var _shore_t := 0.0
var _shore_dir := Vector3.ZERO


func _move(delta: float) -> void:
	if _shore_t > 0.0:
		_shore_t -= delta
		dir = _shore_dir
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
		# Not into the river (as bear.gd): a deer fleeing along the bank ran
		# in and stood on the river bed, under water. One already at the
		# water may always walk away from it.
		var ahead := global_position + dir * maxf(speed * 0.4, 1.2)
		var here_d := TQ.sample("d_river", global_position.x, global_position.z)
		if TQ.near_water(ahead.x, ahead.z, 2.0) and TQ.sample("d_river", ahead.x, ahead.z) < here_d:
			# Run along the bank and a little away from it for a moment (the
			# flee steering would turn it straight back at the water).
			var px := global_position.x
			var pz := global_position.z
			var g := Vector3(TQ.sample("d_river", px + 2.0, pz) - TQ.sample("d_river", px - 2.0, pz), 0,
				TQ.sample("d_river", px, pz + 2.0) - TQ.sample("d_river", px, pz - 2.0))
			if g.length() > 0.001:
				g = g.normalized()
				var along := Vector3(-g.z, 0, g.x)
				if along.dot(dir) < 0.0:
					along = -along
				_shore_dir = (along + g * 0.7).normalized()
			else:
				_shore_dir = -dir
			_shore_t = 0.8
			dir = _shore_dir
			return
		var gy: float = manager.ground_y(probe, 1.5, 3.0)
		if is_nan(gy):
			# Cliff, water hole or terrain not loaded: turn back.
			dir = -dir
			return
		target_y = gy
	global_position += step
	if global_position.distance_to(home) > 40.0 and state != "flee":
		home = global_position
