extends Node3D
## The mischievous cat. It sits around until a drone flies low nearby, then
## crouches and stalks it. Before every pounce there is a clear tell:
## butt wiggle, fast tail swish, a red "!" and a "mrrrow" (WINDUP seconds).
## The pounce is aimed where you were heading at launch - change direction or
## climb above ~2.5 m and it misses. A hit bats the drone a little (no power
## loss) and knocks some carried crystals loose onto the ground, where you can
## pick them up again. Shoot near it to scare it off. After two hits it gets
## bored and wanders away.
##
## About 0.25 m at the shoulder (SIZE scales the model).
##
## Hover right next to it (SWIPE_RANGE, low) while it is sitting about and it
## swipes: ears-back "!" for SWIPE_TELL, then a harmless bat. Hit it with an
## airsoft round and it arches its back, puffs its tail and hisses ("Hsss!"),
## then runs off as before.
##
## One-off: the roof cat (`roof` set before add_child, placed on a roof by
## animals.gd). It never stalks; it sits and watches the bird flocks,
## chattering. Hover slowly within BLINK_DIST for BLINK_TIME and it
## slow-blinks at you (field-guide secret).

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const SIZE := 0.87
const SWIPE_RANGE := 1.1
const SWIPE_HEIGHT := 0.9
const SWIPE_TELL := 0.4
const SWIPE_KNOCK := 2.2     # m/s, harmless
const BLINK_DIST := 3.5
const BLINK_TIME := 2.5

const DETECT := 14.0
const MAX_HEIGHT := 3.0      # drone higher than this above the cat: just watch
const POUNCE_RANGE := 3.8
const POUNCE_HEIGHT := 2.2
const WINDUP := 1.1
const LEAP_TIME := 0.42
const REACH := 5.0
const MAX_LEAP_Y := 2.5
const HIT_RADIUS := 0.4
const KNOCK_SPEED := 2.5     # m/s change; drone.gd only hurts above 4

var manager = null
var state := "idle"
var state_t := 0.0
var cooldown := 3.0
var hits := 0
var target_y := 0.0
var dir := Vector3.FORWARD
var speed := 0.0
var model: Node3D
var head: Node3D
var tail: Node3D
var tell: Label3D
var meow: AudioStreamPlayer3D
var _leap_from := Vector3.ZERO
var _leap_to := Vector3.ZERO
var _fall_v := Vector3.ZERO
var _hit_done := false
var _probe_t := 0.0
var _sleep_t := 0.0
var _t := 0.0
var roof := false              # the roof cat (one-off)
var shot := 0
var swipes := 0                # for tests
var hisses := 0
var hiss: AudioStreamPlayer3D
var _swipe_cd := 1.0
var _blink_t := 0.0
var _blinked := false
var _chatter_t := 3.0
var _flee_from := Vector3.ZERO
var _shapes: Array = []


func place(p: Vector3) -> void:
	global_position = p
	target_y = p.y
	rotation.y = randf() * TAU


var claw := Grapple.new()       # the grabber claw (grapple.gd)
var _claw_home := Vector3.ZERO


func keep_alive() -> bool:
	return state == "pounce" or state == "fall" or claw.active()


# --- The grabber claw (features/combat/claw.gd, grapple.gd) ---------------------

func claw_info(_shape: int) -> Dictionary:
	return {"name": "Cat", "mass": 0.35, "hang": 0.5}


func claw_pos(_shape: int) -> Vector3:
	return global_position + Vector3(0, 0.2, 0)


func claw_grabbed(_shape: int, _drone, lifted: bool) -> void:
	if not claw.owns(0):
		_claw_home = global_position     # (not when caught again in mid-fall)
	claw.grab(0, lifted, global_position)
	tell.visible = false
	speed = 0.0
	meow.pitch_scale = 1.6
	meow.play()
	manager.toast("The cat goes limp, like a cat. The look it gives you is not limp at all.")


func claw_hold(_shape: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(_shape: int, velocity: Vector3) -> void:
	claw.release(velocity)
	roof = false                 # wherever it lands is where it lives now
	_go("startled", 2.5)


func _claw_update(delta: float) -> void:
	var air := claw.lifted or claw.falling == 0
	global_position = claw.step(self, 0, global_position, delta, 1.5, _claw_home)
	target_y = global_position.y
	_t += delta
	model.position.y = 0.0
	model.rotation.x = move_toward(model.rotation.x, 0.5 if air else 0.0, delta * 3.0)   # dangling
	tail.rotation.z = sin(_t * 12.0) * 0.6
	if claw.moving:
		rotation.y = lerp_angle(rotation.y, claw.heading, minf(delta * 6.0, 1.0))


func _ready() -> void:
	var fur := [Color(0.85, 0.5, 0.2), Color(0.12, 0.12, 0.13), Color(0.5, 0.5, 0.52)].pick_random() as Color
	var key := "cat_" + fur.to_html()
	var white := Color(0.95, 0.95, 0.92)
	model = Node3D.new()
	model.scale = Vector3.ONE * SIZE
	add_child(model)
	_shapes = React.hitbox(self, 0.22, Vector3(0, 0.17, 0), _on_hit)[1]
	if roof:
		state = "roof"
	model.add_child(Kit.instance(key, func():
		var parts := [
			[Kit.sphere(0.11), Kit.xf(Vector3(0, 0.2, 0), Vector3.ZERO, Vector3(0.75, 0.8, 2.1)), fur],
			[Kit.sphere(0.07), Kit.xf(Vector3(0, 0.17, -0.12), Vector3.ZERO, Vector3(0.8, 0.8, 1.0)), white],
		]
		for x in [-0.045, 0.045]:
			for z in [-0.14, 0.14]:
				parts.append([Kit.cyl(0.022, 0.02, 0.18), Kit.xf(Vector3(x, 0.09, z)), fur])
				parts.append([Kit.sphere(0.024), Kit.xf(Vector3(x, 0.012, z - 0.01)), white])
		return parts))
	head = Node3D.new()
	head.position = Vector3(0, 0.29, -0.2)
	model.add_child(head)
	head.add_child(Kit.instance(key + "_head", func():
		return [
			[Kit.sphere(0.07), Kit.xf(Vector3.ZERO, Vector3.ZERO, Vector3(1.1, 0.95, 1.0)), fur],
			[Kit.cyl(0.0, 0.03, 0.06), Kit.xf(Vector3(0.04, 0.07, 0.0), Vector3(0, 0, -15)), fur],
			[Kit.cyl(0.0, 0.03, 0.06), Kit.xf(Vector3(-0.04, 0.07, 0.0), Vector3(0, 0, 15)), fur],
			[Kit.sphere(0.013), Kit.xf(Vector3(0.028, 0.01, -0.062)), Color(0.75, 0.9, 0.2)],
			[Kit.sphere(0.013), Kit.xf(Vector3(-0.028, 0.01, -0.062)), Color(0.75, 0.9, 0.2)],
			[Kit.sphere(0.01), Kit.xf(Vector3(0, -0.015, -0.07)), Color(0.9, 0.5, 0.55)],
		]))
	tail = Node3D.new()
	tail.position = Vector3(0, 0.24, 0.21)
	model.add_child(tail)
	tail.add_child(Kit.instance(key + "_tail", func():
		return [[Kit.cyl(0.012, 0.02, 0.3), Kit.xf(Vector3(0, 0.12, 0.08), Vector3(35, 0, 0)), fur]]))
	tell = Kit.marker("!", Color(1, 0.2, 0.15))
	tell.position = Vector3(0, 0.6, 0)
	add_child(tell)
	meow = Kit.player(Kit.chirp("mrrrow", 520, 330, 0.5, 0.05, 14.0), -2.0, 30.0)
	meow.position = Vector3(0, 0.3, 0)
	add_child(meow)


## An airsoft round landed: arch, puff and hiss, then run (reactions.gd).
func _on_hit(_point: Vector3, from: Vector3, _shape := 0) -> void:
	if state == "pounce" or state == "fall":
		return
	shot += 1
	hisses += 1
	_flee_from = from
	if hiss == null:
		hiss = Kit.player(Audio.stream("hiss"), -2.0, 30.0)
		hiss.position = Vector3(0, 0.25, 0)
		add_child(hiss)
	hiss.pitch_scale = randf_range(0.9, 1.1)
	hiss.play()
	tell.text = "Hsss!"
	tell.visible = true
	model.position.x = 0.0
	_go("hiss", 1.3)
	cooldown = 10.0
	manager.toast("The cat arches its back and hisses at you. Rude." if shot == 1 else "The cat hisses again. It is keeping a list.")


func hear_noise(from: Vector3) -> void:
	if state in ["pounce", "fall", "hiss", "roof"]:
		return
	if global_position.distance_to(from) < 10.0:
		var away := global_position - from
		away.y = 0
		if away.length() > 0.1:
			dir = away.normalized()
		tell.visible = false
		_go("startled", 2.5)
		cooldown = 8.0


func _go(s: String, t: float) -> bool:
	state = s
	state_t = t
	return true


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		tell.visible = false
		return
	if claw.active():
		if claw.perch >= 0:
			claw.perch = -1          # a cat on a roof is where a cat belongs
		if claw.owns(0):
			_claw_update(delta)
			return
	var drone: Node3D = manager.drone
	var dp: Vector3 = drone.global_position
	var to_d := dp - global_position
	var flat := Vector3(to_d.x, 0, to_d.z)
	var hdist := flat.length()
	if hdist > 60.0 and state != "pounce" and state != "fall":
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 0.5
		state = "roof" if roof else "idle"
		return
	_t += delta
	state_t -= delta
	cooldown -= delta
	if hdist < 4.0:
		React.clear_of_drone(_shapes, drone)
	var height := to_d.y
	var low := height < MAX_HEIGHT and height > -1.0
	var want_speed := 0.0
	var crouch := 1.0
	_swipe_cd -= delta
	var arch := 0.0

	match state:
		"roof":
			crouch = 0.85
			_roof(delta, dp, hdist, height)
			_try_swipe(hdist, height)
		"hiss":
			crouch = 1.28
			arch = 1.0
			_face(flat, delta, 8.0)
			tell.scale = Vector3.ONE * (1.0 + 0.2 * sin(_t * 26.0))
			if state_t <= 0.0:
				tell.visible = false
				tell.text = "!"
				if roof:
					_go("roof", 0.0)
				else:
					var away := global_position - _flee_from
					away.y = 0
					if away.length() > 0.1:
						dir = away.normalized()
					_go("startled", 2.5)
		"swipe":
			crouch = 0.9
			_face(flat, delta, 8.0)
			tell.scale = Vector3.ONE * (1.0 + 0.25 * sin(_t * 24.0))
			if state_t <= 0.0:
				tell.visible = false
				_swipe(dp, hdist, height)
				_go("roof" if roof else "recover", 1.0)
		"idle":
			if _try_swipe(hdist, height):
				pass
			elif hits < 2 and cooldown <= 0.0 and low and hdist < DETECT:
				_go("stalk", 12.0)
			elif hits >= 2 and state_t <= 0.0:
				# bored: wander off
				dir = dir.rotated(Vector3.UP, randf_range(-1, 1))
				_go("idle", randf_range(2, 4))
			if hits >= 2:
				want_speed = 0.6
			_face(flat, delta, 2.0)
		"stalk":
			crouch = 0.72
			if not low or hdist > DETECT * 1.4 or state_t <= 0.0:
				_go("idle", 2.0)
				cooldown = 2.0
			elif hdist < POUNCE_RANGE and height < POUNCE_HEIGHT:
				_go("windup", WINDUP)
				tell.visible = true
				meow.pitch_scale = randf_range(0.9, 1.15)
				meow.play()
				manager.intro("cat", "A cat is wiggling at you - it's about to pounce! Climb or dodge!")
			else:
				want_speed = 1.3 if hdist > 6.0 else 0.6
				_face(flat, delta, 4.0)
		"windup":
			crouch = 0.62
			_face(flat, delta, 6.0)
			tell.scale = Vector3.ONE * (1.0 + 0.25 * sin(_t * 20.0))
			model.position.x = sin(_t * 32.0) * 0.012
			if state_t <= 0.0:
				tell.visible = false
				model.position.x = 0.0
				_launch(dp + manager.drone_velocity() * 0.2)
		"pounce":
			var u := clampf(1.0 - state_t / LEAP_TIME, 0.0, 1.0)
			global_position = _leap_from.lerp(_leap_to, u) + Vector3(0, sin(u * PI) * 0.35, 0)
			model.rotation.x = lerp(0.6, -0.4, u)
			_check_hit(dp)
			if u >= 1.0:
				_fall_v = (_leap_to - _leap_from) / LEAP_TIME * 0.3
				_fall_v.y = 0.0
				_go("fall", 3.0)
		"fall":
			_fall_v.y -= 9.8 * delta
			global_position += _fall_v * delta
			_check_hit(dp)
			var gy: float = manager.ground_y(global_position, 0.5, 3.0)
			if not is_nan(gy) and global_position.y <= gy + 0.02:
				global_position.y = gy
				target_y = gy
				model.rotation.x = 0.0
				_go("recover", 2.5)
			elif state_t <= 0.0:
				# never found ground (unloaded terrain) - give up gracefully
				_go("recover", 2.5)
		"recover":
			crouch = 0.9
			if _try_swipe(hdist, height):
				pass
			elif state_t <= 0.0:
				_go("idle", 3.0)
				cooldown = 4.0
		"startled":
			want_speed = 4.0
			if state_t <= 0.0:
				_go("idle", 3.0)

	if state != "pounce" and state != "fall":
		speed = move_toward(speed, want_speed, delta * 8.0)
		if speed > 0.01:
			_move(delta)
		global_position.y = move_toward(global_position.y, target_y, delta * 2.0)
		model.rotation.x = move_toward(model.rotation.x, 0.0, delta * 2.0)
		if dir.length() > 0.1:
			rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), minf(delta * 6.0, 1.0))
	model.scale.y = move_toward(model.scale.y, crouch * SIZE, delta * (5.0 if arch > 0.0 else 2.0))
	model.position.y = absf(sin(_t * 9.0)) * 0.02 if speed > 2.0 else 0.0
	# tail: lazy wave, fast swish in windup; straight up and puffed when hissing
	var swish := 14.0 if state == "windup" else 2.0
	tail.rotation.z = sin(_t * swish) * (0.6 if state == "windup" else 0.3) * (1.0 - arch)
	tail.rotation.x = move_toward(tail.rotation.x, -0.7 * arch, delta * 6.0)
	tail.scale = tail.scale.move_toward(Vector3(1.0 + arch, 1.0, 1.0 + arch), delta * 6.0)
	# head tracks the drone when it is near (the roof cat watches the birds)
	if state == "roof":
		pass
	elif hdist < DETECT * 1.5:
		var up_ang := atan2(height - 0.3, maxf(hdist, 0.1))
		head.rotation.x = lerp(head.rotation.x, clampf(up_ang, -0.4, 1.0), minf(delta * 5.0, 1.0))


## Sitting about with a drone hovering in its face: wind up a swipe.
func _try_swipe(hdist: float, height: float) -> bool:
	if _swipe_cd > 0.0 or hdist > SWIPE_RANGE or height < -0.2 or height > SWIPE_HEIGHT:
		return false
	_swipe_cd = 3.0
	tell.text = "!"
	tell.visible = true
	meow.pitch_scale = 1.35
	meow.play()
	_go("swipe", SWIPE_TELL)
	return true


func _swipe(dp: Vector3, hdist: float, height: float) -> void:
	swipes += 1
	model.rotation.x = 0.35     # reared paw; eases back down
	if hdist > SWIPE_RANGE * 1.3 or height > SWIPE_HEIGHT + 0.3:
		return
	var push := dp - global_position
	push.y = 0.0
	if React.knock(manager.drone, push.normalized() + Vector3(0, 0.5, 0), SWIPE_KNOCK) > 0.0:
		manager.toast("Swipe! The cat does not care for hovering.")


## The roof cat: watch the nearest flock, chatter at it, slow-blink at a
## patient drone.
func _roof(delta: float, dp: Vector3, hdist: float, height: float) -> void:
	var look := dp
	var birds := false
	for f in manager.live.get("flock", []):
		if is_instance_valid(f) and f.global_position.distance_to(global_position) < 70.0:
			look = f.global_position
			birds = true
			break
	var to := look - global_position
	var fl := Vector3(to.x, 0, to.z)
	_face(fl, delta, 1.5)
	head.rotation.x = lerp(head.rotation.x, clampf(atan2(to.y - 0.3, maxf(fl.length(), 0.1)), -0.4, 1.0), minf(delta * 3.0, 1.0))
	_chatter_t -= delta
	if _chatter_t <= 0.0:
		_chatter_t = randf_range(4.0, 9.0)
		if birds and hdist < 35.0:
			meow.pitch_scale = randf_range(1.9, 2.2)   # "ek-ek-ek"
			meow.play()
	if _blinked:
		return
	if hdist < BLINK_DIST and absf(height) < 2.5 and manager.drone_velocity().length() < 1.0 and shot == 0:
		_blink_t += delta
		if _blink_t >= BLINK_TIME:
			_blinked = true
			manager.guide.complete("roof_cat", "A cat on a roof, watching the birds. It slow-blinked at you.", true)
	else:
		_blink_t = maxf(_blink_t - delta, 0.0)


func _face(flat: Vector3, delta: float, rate: float) -> void:
	if flat.length() > 0.1:
		dir = dir.slerp(flat.normalized(), minf(delta * rate, 1.0)).normalized()


func _launch(aim: Vector3) -> void:
	_leap_from = global_position
	var off := aim - _leap_from
	var h := Vector3(off.x, 0, off.z)
	if h.length() > REACH:
		h = h.normalized() * REACH
	var y := clampf(off.y - 0.2, 0.0, MAX_LEAP_Y)
	# Aim the body so the paws (front, ~0.2 m up) meet the target.
	_leap_to = _leap_from + h + Vector3(0, y, 0)
	_hit_done = false
	_go("pounce", LEAP_TIME)


func _check_hit(dp: Vector3) -> void:
	if _hit_done:
		return
	var paws := global_position + Vector3(0, 0.22, 0) - global_transform.basis.z * 0.2
	if paws.distance_to(dp) > HIT_RADIUS:
		return
	_hit_done = true
	hits += 1
	var drone = manager.drone
	var push := (dp - global_position)
	push.y = 0
	push = (push.normalized() + Vector3(0, 0.6, 0)).normalized()
	if drone is RigidBody3D:
		drone.apply_central_impulse(push * drone.mass * KNOCK_SPEED)
	if "shake" in drone:
		drone.shake = 0.4
	var lost := 0
	var inv = drone.get("inventory")
	if inv is Dictionary and int(inv.get("crystals", 0)) > 0:
		var c := int(inv["crystals"])
		lost = clampi(int(c * 0.15), 1, 40)
		inv["crystals"] = c - lost
		var drop := global_position + Vector3(randf_range(-0.6, 0.6), 0.4, randf_range(-0.6, 0.6))
		manager.reward(0.0, lost, drop)
	if lost > 0:
		manager.say("The cat batted you! %d crystals knocked loose - grab them back!" % lost, true)
	else:
		manager.say("The cat batted you out of the air!", true)


func _move(delta: float) -> void:
	_probe_t -= delta
	if _probe_t <= 0.0:
		_probe_t = 0.1
		# Not into the river (as bear.gd); one already at the water may walk away from it.
		var ahead := global_position + dir * 1.0
		if TQ.near_water(ahead.x, ahead.z, 1.0) \
				and TQ.sample("d_river", ahead.x, ahead.z) < TQ.sample("d_river", global_position.x, global_position.z):
			dir = dir.rotated(Vector3.UP, [-1.9, 1.9].pick_random())
			return
		var gy: float = manager.ground_y(global_position + dir * 0.3, 1.0, 2.5)
		if is_nan(gy):
			dir = -dir
			return
		target_y = gy
	global_position += dir * speed * delta
