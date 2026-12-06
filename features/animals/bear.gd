extends Node3D
## A black bear foraging along the forest edge. Not dangerous, just startling.
##
## Fly low within NOTICE and it stops, turns to face you, rises onto its hind
## legs, huffs and pops its jaw, with a "!" over it (the tell) for STAND_TIME.
## Back off past RESPECT_DIST while it is up and you get rewards.gd
## BEAR_RESPECT_* (once per bear). Hang around inside SWAT_RANGE while it is
## standing and it winds up (the "!" turns red and pulses, WINDUP s) and bats
## at you: a scripted knock of KNOCK_SPEED m/s, mostly upward and away from
## the bear, straight up if the side push would carry you toward the river or
## into something solid. No power or crystal loss, below drone.gd's damage
## threshold. Then it drops down and ambles off into the trees.
## Gunfire nearby makes it drop and run.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const NOTICE := 16.0
const NOTICE_HEIGHT := 7.0
const STAND_TIME := 3.6
const RISE_TIME := 0.7
const SWAT_RANGE := 3.0
const SWAT_REACH := 3.6
const SWAT_HEIGHT := 3.0
const WINDUP := 0.5
const KNOCK_SPEED := 2.6     # m/s change; drone.gd only hurts above 4
const RESPECT_DIST := 15.0
const REAR := 1.3            # radians when fully up

var manager = null
var mm: MultiMesh
var tell: Label3D
var huff: AudioStreamPlayer3D
var pop: AudioStreamPlayer3D
var state := "forage"
var state_t := 0.0
var cooldown := 2.0
var home := Vector3.ZERO
var dir := Vector3.FORWARD
var speed := 0.0
var yaw := 0.0
var rear := 0.0
var headp := 0.6
var phase := 0.0
var ty := 0.0
var stood := false
var swatted := false
var respected := false
var stands := 0                # for tests
var swats := 0
var last_push := Vector3.ZERO   # direction of the last knock (tests)
var _huffs := 0
var _huff_t := 0.0
var _probe_t := 0.0
var _sleep_t := 0.0
var _t := 0.0


func keep_alive() -> bool:
	return state in ["stand", "windup", "swat"]


func place(p: Vector3) -> void:
	global_position = p
	home = p
	ty = p.y
	yaw = randf() * TAU
	dir = Vector3(-sin(yaw), 0, -cos(yaw))


func _ready() -> void:
	var mat := Kit.creature_material({"leg_top": 0.6, "hip_front_z": -0.42, "hip_back_z": 0.5,
		"stride_angle": 0.45, "neck_pivot": Vector2(0.8, -0.55), "head_angle": 1.2, "rough": 0.8})
	var mmi := Kit.herd(_mesh(), mat, 1)
	add_child(mmi)
	mm = mmi.multimesh
	mm.custom_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 4, 4))
	tell = Kit.marker("!", Color(1, 0.75, 0.2))
	tell.position = Vector3(0, 2.6, 0)
	add_child(tell)
	huff = Kit.player(Audio.stream("huff"), 2.0, 45.0)
	huff.position = Vector3(0, 1.2, -0.6)
	add_child(huff)
	pop = Kit.player(Audio.stream("jaw_pop"), -2.0, 35.0)
	pop.position = Vector3(0, 1.4, -0.6)
	add_child(pop)


func _mesh() -> ArrayMesh:
	return Kit.creature_mesh("black_bear", func():
		var fur := Color(0.13, 0.11, 0.1)
		var muzzle := Color(0.62, 0.48, 0.34)
		var B := Kit.P_BODY
		var H := Kit.P_HEAD
		var parts := [
			[Kit.sphere(0.4), Kit.xf(Vector3(0, 0.72, 0.05), Vector3.ZERO, Vector3(0.85, 0.85, 1.7)), Kit.pc(fur, B)],
			[Kit.sphere(0.32), Kit.xf(Vector3(0, 0.8, -0.35)), Kit.pc(fur, B)],
			[Kit.sphere(0.33), Kit.xf(Vector3(0, 0.74, 0.45)), Kit.pc(fur, B)],
			[Kit.sphere(0.19), Kit.xf(Vector3(0, 0.84, -0.78), Vector3.ZERO, Vector3(1.0, 0.95, 1.1)), Kit.pc(fur, H)],
			[Kit.box(Vector3(0.13, 0.11, 0.2)), Kit.xf(Vector3(0, 0.78, -0.97)), Kit.pc(muzzle, H)],
			[Kit.sphere(0.035), Kit.xf(Vector3(0, 0.8, -1.07)), Kit.pc(Color(0.02, 0.02, 0.02), H)],
			[Kit.sphere(0.06), Kit.xf(Vector3(0.12, 1.0, -0.72)), Kit.pc(fur, H)],
			[Kit.sphere(0.06), Kit.xf(Vector3(-0.12, 1.0, -0.72)), Kit.pc(fur, H)],
			[Kit.sphere(0.018), Kit.xf(Vector3(0.08, 0.9, -0.92)), Kit.pc(Color(0.3, 0.2, 0.1), H)],
			[Kit.sphere(0.018), Kit.xf(Vector3(-0.08, 0.9, -0.92)), Kit.pc(Color(0.3, 0.2, 0.1), H)],
		]
		for c in [[Kit.P_LEG_FL, 0.18, -0.42], [Kit.P_LEG_FR, -0.18, -0.42],
				[Kit.P_LEG_RL, 0.18, 0.5], [Kit.P_LEG_RR, -0.18, 0.5]]:
			parts.append([Kit.cyl(0.1, 0.12, 0.56), Kit.xf(Vector3(c[1], 0.32, c[2])), Kit.pc(fur, c[0])])
			parts.append([Kit.box(Vector3(0.16, 0.06, 0.22)), Kit.xf(Vector3(c[1], 0.03, c[2] - 0.04)), Kit.pc(Color(0.08, 0.07, 0.06), c[0])])
		return parts)


func hear_noise(from: Vector3) -> void:
	if global_position.distance_to(from) < 30.0:
		var away := global_position - from
		away.y = 0
		dir = away.normalized() if away.length() > 0.1 else dir
		tell.visible = false
		_go("run", 4.0)
		cooldown = 25.0


func _go(s: String, t: float) -> void:
	state = s
	state_t = t


func chest() -> Vector3:
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	return global_position + fwd * (0.55 * (1.0 - rear / REAR) + 0.2) + Vector3(0, 0.8 + rear * 0.6, 0)


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		tell.visible = false
		return
	var dp: Vector3 = manager.drone.global_position
	var to_d := dp - global_position
	var flat := Vector3(to_d.x, 0, to_d.z)
	var hdist := flat.length()
	if hdist > 70.0 and not keep_alive():
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 0.5
		delta = 0.5
	_t += delta
	state_t -= delta
	cooldown -= delta
	var low := to_d.y < NOTICE_HEIGHT
	var want_speed := 0.0
	var want_rear := 0.0
	var want_head := 0.45

	match state:
		"forage":
			want_speed = 0.55
			if state_t <= 0.0:
				state_t = randf_range(3.0, 7.0)
				var tgt := home + Vector3(randf_range(-10, 10), 0, randf_range(-10, 10))
				var d := tgt - global_position
				d.y = 0
				if d.length() > 0.5 and not TQ.near_water(tgt.x, tgt.z, 10.0):
					dir = d.normalized()
			if cooldown <= 0.0 and low and hdist < NOTICE:
				_go("notice", 1.0)
		"notice":
			want_head = -0.2
			_face(flat, delta, 5.0)
			if state_t <= 0.0:
				_go("stand", STAND_TIME + RISE_TIME)
				stood = true
				stands += 1
				_huffs = 0
				_huff_t = RISE_TIME
				manager.intro("bear", "A black bear! It's standing up to get a look at you - give it some space.")
		"stand":
			want_rear = REAR
			want_head = 0.95
			_face(flat, delta, 3.0)
			tell.visible = true
			tell.modulate = Color(1, 0.75, 0.2)
			tell.scale = Vector3.ONE * (1.0 + 0.15 * sin(_t * 8.0))
			_huff_t -= delta
			if _huff_t <= 0.0 and _huffs < 3:
				_huffs += 1
				_huff_t = 0.55
				if _huffs < 3:
					huff.pitch_scale = randf_range(0.9, 1.05)
					huff.play()
				else:
					pop.play()
			var c := chest()
			var ch := Vector2(dp.x - c.x, dp.z - c.z).length()
			if rear > REAR * 0.8 and ch < SWAT_RANGE and dp.y - ty < SWAT_HEIGHT:
				_go("windup", WINDUP)
				huff.play()
			elif state_t <= 0.0:
				_go("drop", 0.8)
		"windup":
			want_rear = REAR * 1.05
			want_head = 0.85
			_face(flat, delta, 6.0)
			tell.visible = true
			tell.modulate = Color(1, 0.2, 0.15)
			tell.scale = Vector3.ONE * (1.25 + 0.3 * sin(_t * 22.0))
			if state_t <= 0.0:
				_go("swat", 0.3)
				_swat(dp)
		"swat":
			want_rear = REAR * 0.8
			if state_t <= 0.0:
				_go("drop", 0.8)
		"drop":
			tell.visible = false
			if state_t <= 0.0:
				var away := global_position - dp
				away.y = 0
				dir = away.normalized() if away.length() > 0.1 else dir
				_go("leave", 9.0)
				cooldown = 30.0
		"leave":
			want_speed = 1.3
			if state_t <= 0.0:
				home = global_position
				_go("forage", 2.0)
		"run":
			want_speed = 5.0
			tell.visible = false
			if state_t <= 0.0:
				home = global_position
				_go("forage", 2.0)

	# Respect: it stood up, and you backed off without getting swatted.
	if stood and not respected and not swatted and hdist > RESPECT_DIST \
			and state in ["stand", "drop", "leave"]:
		respected = true
		manager.guide.complete("bear_respect", "You gave the black bear its space.", false)

	rear = move_toward(rear, want_rear, delta * REAR / (RISE_TIME if want_rear > rear else 0.8))
	headp = move_toward(headp, want_head + (sin(_t * 2.0) * 0.15 if state == "forage" else 0.0), delta * 2.0)
	speed = move_toward(speed, want_speed, delta * 4.0)
	if speed > 0.01:
		_move(delta)
	global_position.y = move_toward(global_position.y, ty, delta * 2.0)
	if dir.length() > 0.1 and speed > 0.05:
		yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), minf(delta * 4.0, 1.0))
	phase = fmod(phase + delta * speed * 0.7, 1.0)
	if hdist < 120.0:
		_upload()


func _face(flat: Vector3, delta: float, rate: float) -> void:
	if flat.length() > 0.1:
		yaw = lerp_angle(yaw, atan2(-flat.x, -flat.z), minf(delta * rate, 1.0))


func _upload() -> void:
	# Rearing pivots about the hind feet.
	var pivot := Vector3(0, 0, 0.5)
	var r := Transform3D(Basis(Vector3.RIGHT, rear), Vector3.ZERO)
	var local := Transform3D(Basis(), pivot) * r * Transform3D(Basis(), -pivot)
	var t := Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO) * local
	if state == "windup":
		t = t * Transform3D(Basis(Vector3.FORWARD, 0.12), Vector3.ZERO)
	mm.set_instance_transform(0, t)
	mm.set_instance_custom_data(0, Color(phase, clampf(speed / 1.3, 0.0, 1.3), headp, 0.0))


func _swat(dp: Vector3) -> void:
	tell.visible = false
	if chest().distance_to(dp) > SWAT_REACH:
		return
	swatted = true
	swats += 1
	var drone = manager.drone
	var side := Vector3(dp.x - global_position.x, 0, dp.z - global_position.z)
	side = side.normalized() if side.length() > 0.1 else Vector3.ZERO
	var push := (side * 0.45 + Vector3.UP).normalized()
	# Never toward the water or into something solid: straight up instead.
	var land := dp + side * 3.0
	if TQ.near_water(land.x, land.z, 4.0) or TQ.near_water(dp.x, dp.z, 4.0) \
			or manager.blocked(dp, dp + side * 2.5):
		push = Vector3.UP
	last_push = push
	if drone is RigidBody3D:
		drone.apply_central_impulse(push * drone.mass * KNOCK_SPEED)
	if "shake" in drone:
		drone.shake = 0.4
	huff.play()
	manager.toast("The bear batted you away! (no harm done)")


func _move(delta: float) -> void:
	_probe_t -= delta
	if _probe_t <= 0.0:
		_probe_t = 0.2
		var probe := global_position + dir * 0.8
		if TQ.near_water(probe.x, probe.z, 6.0):
			dir = -dir
			return
		var gy: float = manager.ground_y(probe, 1.5, 3.0)
		if is_nan(gy):
			dir = dir.rotated(Vector3.UP, 1.5)
			return
		ty = gy
		if manager.blocked(global_position + Vector3(0, 0.6, 0), global_position + Vector3(0, 0.6, 0) + dir * 1.2):
			dir = dir.rotated(Vector3.UP, [-1.6, 1.6].pick_random())
	global_position += dir * speed * delta
