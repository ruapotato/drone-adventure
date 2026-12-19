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
##
## About 0.95 m at the shoulder on all fours, 1.5 m standing (SIZE).
##
## Airsoft hits (gun-only hitbox, reactions.gd): the first one makes it run,
## as gunfire does. From the second on it has had enough: it turns, rears up
## and ROARS (red "!", ANGRY_TIME seconds). Stay out of SWAT_RANGE and that is
## all; hang about within reach and each swat is a big one (ANGRY_KNOCK m/s,
## roughly that much power: a knock, never a kill - reactions.gd floors it).
##
## One-off: the fishing bear (`fishing` set before add_child; animals.gd
## places it on the bank by a salmon riffle). It sits at the water's edge and
## swipes at the river; watch from FISH_VIEW m when it lands a salmon for a
## field-guide secret. Come closer and it notices you like any bear.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")

const SIZE := 0.85
const ANGRY_TIME := 8.0
const ANGRY_KNOCK := 9.0
const FISH_VIEW := 32.0
const NOTICE := 16.0
const NOTICE_HEIGHT := 7.0
const STAND_TIME := 3.6
const RISE_TIME := 0.7
const SWAT_RANGE := 2.7
const SWAT_REACH := 3.2
const SWAT_HEIGHT := 2.7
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
var _stuck_t := 0.0
var _sleep_t := 0.0
var _t := 0.0
var shot := 0
var angry := false
var roars := 0                 # for tests
var last_knock := 0.0
var fishing := false           # the fishing bear (one-off)
var catches := 0
var roar: AudioStreamPlayer3D
var fish: MeshInstance3D
var splash_fx: CPUParticles3D
var splash_snd: AudioStreamPlayer3D
var _hit_shape: CollisionShape3D
var _fish_t := 3.0
var _fish_show := 0.0
var _swipe := 0.0
var _fish_seen := false
var _swat_cd := 0.0


var claw := Grapple.new()       # the grabber claw (grapple.gd)
var _claw_home := Vector3.ZERO  # where it stood when grabbed: put back there if a drop goes wrong


func keep_alive() -> bool:
	return state in ["stand", "windup", "swat"] or claw.active()


# --- The grabber claw (features/combat/claw.gd, grapple.gd) ---------------------

func claw_info(_shape: int) -> Dictionary:
	# A leashed bear puts up with it for a couple of seconds, no more.
	return {"name": "Black bear", "mass": 9.0, "hang": 2.0, "breaks_free": 2.5}


func claw_pos(_shape: int) -> Vector3:
	return global_position + Vector3(0, 0.9, 0)


func claw_grabbed(_shape: int, _drone, lifted: bool) -> void:
	if state == "fish":
		fishing = false
		_end_fishing()
	if not claw.active():
		_claw_home = global_position
	claw.grab(0, lifted, global_position)
	tell.visible = false
	_roar()
	if lifted:
		manager.toast("A bear. In a bubble. Roaring. You may want a plan for when you let go.")
	else:
		manager.toast("You have clipped a line to a bear. The bear has noticed.")


func claw_hold(_shape: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(_shape: int, velocity: Vector3) -> void:
	claw.release(velocity)
	home = global_position
	# In character: up on its hind legs, roaring, and it will swat if you linger.
	shot = maxi(shot, 1)
	_on_hit(global_position, global_position)


func _claw_update(delta: float) -> void:
	var air := claw.lifted or claw.falling == 0
	global_position = claw.step(self, 0, global_position, delta, 1.3, _claw_home)
	ty = global_position.y
	_t += delta
	if claw.moving:
		yaw = lerp_angle(yaw, claw.heading, minf(delta * 4.0, 1.0))
		dir = Vector3(-sin(yaw), 0, -cos(yaw))
	speed = 1.3 if (claw.moving or air) else 0.0
	phase = fmod(phase + delta * speed * (1.8 if air else 0.7), 1.0)
	rear = move_toward(rear, 0.45 if air else 0.0, delta * 2.0)
	headp = move_toward(headp, -0.2, delta * 2.0)
	_upload()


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
	tell.position = Vector3(0, 2.6 * SIZE, 0)
	add_child(tell)
	_hit_shape = React.hitbox(self, 0.6, Vector3(0, 0.65, 0), _on_hit)[1][0]
	if fishing:
		_setup_fishing()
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


## An airsoft round landed. First: run (as for gunfire). After that: rear
## up, roar, and swat for real if the drone stays within reach.
func _on_hit(_point: Vector3, from: Vector3, _shape := 0) -> void:
	shot += 1
	if state == "fish":
		fishing = false
		_end_fishing()
		_go("forage", 2.0)
	if shot < 2:
		if not angry:
			hear_noise(global_position + (from - global_position).limit_length(10.0))
		return
	if not angry:
		manager.toast("The bear has had enough. It rears up and ROARS - keep your distance!")
	angry = true
	stood = true
	speed = 0.0
	_roar()
	if not (state in ["windup", "swat"]):
		_go("stand", ANGRY_TIME)


func _roar() -> void:
	roars += 1
	if roar == null:
		roar = Kit.player(Audio.stream("roar"), 5.0, 110.0)
		roar.unit_size = 8.0
		roar.position = Vector3(0, 1.4, -0.4)
		add_child(roar)
	roar.pitch_scale = randf_range(0.9, 1.05)
	roar.play()


func hear_noise(from: Vector3) -> void:
	if angry:
		return
	if global_position.distance_to(from) < 30.0:
		if state == "fish":
			fishing = false
			_end_fishing()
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
	return global_position + (fwd * (0.55 * (1.0 - rear / REAR) + 0.2) + Vector3(0, 0.8 + rear * 0.6, 0)) * SIZE


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		tell.visible = false
		return
	if claw.active():
		if claw.perch >= 0:
			claw.perch_step(delta, global_position, home)
		if claw.owns(0):
			_claw_update(delta)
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
		"fish":
			want_rear = 0.35
			want_head = 0.75
			_fish_update(delta, hdist)
			if not fishing:
				_end_fishing()
				_go("forage", 2.0)
			elif cooldown <= 0.0 and low and hdist < NOTICE:
				fishing = false
				_end_fishing()
				_go("notice", 1.0)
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
			tell.modulate = Color(1, 0.2, 0.15) if angry else Color(1, 0.75, 0.2)
			tell.scale = Vector3.ONE * (1.0 + 0.15 * sin(_t * 8.0))
			_huff_t -= delta
			if angry:
				_huffs = 3     # roaring, not huffing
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
			_swat_cd -= delta
			if rear > REAR * 0.8 and ch < SWAT_RANGE and dp.y - ty < SWAT_HEIGHT and _swat_cd <= 0.0:
				_go("windup", WINDUP)
				huff.play()
			elif state_t <= 0.0:
				angry = false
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
				if angry:
					_go("stand", 4.0)   # still up, still cross
				else:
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
	if stood and not respected and not swatted and shot == 0 and hdist > RESPECT_DIST \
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
	var t := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * SIZE), Vector3.ZERO) * local
	if state == "windup":
		t = t * Transform3D(Basis(Vector3.FORWARD, 0.12), Vector3.ZERO)
	if _swipe > 0.0:
		t = t * Transform3D(Basis(Vector3.RIGHT, -0.25 * sin(_swipe * PI / 0.5)), Vector3.ZERO)
	mm.set_instance_transform(0, t)
	_hit_shape.position.y = 0.65 + rear * 0.35
	if manager != null:
		React.clear_of_drone([_hit_shape], manager.drone)
	mm.set_instance_custom_data(0, Color(phase, clampf(speed / 1.3, 0.0, 1.3), headp, 0.0))


func _swat(dp: Vector3) -> void:
	tell.visible = false
	if chest().distance_to(dp) > SWAT_REACH:
		return
	swatted = true
	swats += 1
	get_tree().call_group("achievements", "event", "bear_swat")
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
	_swat_cd = 1.5      # time to get clear before it winds up again
	last_knock = React.knock(drone, push, ANGRY_KNOCK if angry else KNOCK_SPEED)
	if last_knock <= 0.0:
		return      # just spawned: left alone
	if angry:
		_roar()
		manager.toast("WHAP. The bear swatted you clean across the clearing. (You did shoot it.)")
	else:
		huff.play()
		manager.toast("The bear batted you away! (no harm done)")


func _move(delta: float) -> void:
	_probe_t -= delta
	_stuck_t -= delta
	if _stuck_t > 0.0:
		return            # boxed in: stand a moment rather than jitter
	if _probe_t <= 0.0:
		_probe_t = 0.2
		# Keep the current heading if it is clear; else the clear heading
		# nearest to it. (It used to flip or turn ±90° per probe, and with
		# water or a wall both ways the bear wiggled on the spot. Playtest.)
		var picked := false
		for a in [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, PI]:
			var d := dir.rotated(Vector3.UP, a)
			var gy := _step_ok(d)
			if not is_nan(gy):
				dir = d
				ty = gy
				picked = true
				break
		if not picked:
			_stuck_t = 2.5
			home = global_position
			state_t = minf(state_t, 0.1)    # forage picks a fresh target
			return
	global_position += dir * speed * delta


## Ground height a step along d, or NAN if that way is water, a drop or a wall.
func _step_ok(d: Vector3) -> float:
	var probe := global_position + d * 0.8
	if TQ.near_water(probe.x, probe.z, 6.0) \
			and TQ.water_distance(probe.x, probe.z) <= TQ.water_distance(global_position.x, global_position.z):
		return NAN
	var gy: float = manager.ground_y(probe, 1.5, 3.0)
	if is_nan(gy):
		return NAN
	if manager.blocked(global_position + Vector3(0, 0.6, 0), global_position + Vector3(0, 0.6, 0) + d * 1.2):
		return NAN
	return gy


# --- The fishing bear (one-off) ---------------------------------------------

func _setup_fishing() -> void:
	state = "fish"
	cooldown = 0.0
	fish = Kit.instance("bear_fish", func():
		return [
			[Kit.sphere(0.07), Kit.xf(Vector3.ZERO, Vector3.ZERO, Vector3(0.6, 0.85, 3.6)), Color(0.78, 0.45, 0.4)],
			[Kit.sphere(0.05), Kit.xf(Vector3(0, 0.025, 0), Vector3.ZERO, Vector3(0.6, 0.6, 4.2)), Color(0.3, 0.34, 0.3)],
			[Kit.box(Vector3(0.012, 0.1, 0.08)), Kit.xf(Vector3(0, 0, 0.27)), Color(0.3, 0.3, 0.3)],
		])
	fish.visible = false
	add_child(fish)
	splash_fx = Kit.splash(26, 3.4)
	splash_fx.top_level = true
	add_child(splash_fx)
	splash_snd = Kit.player(Audio.stream("splash"), -2.0, 60.0)
	add_child(splash_snd)


## Face the river along `to_water` (set by animals.gd after place()).
func face(to_water: Vector3) -> void:
	dir = Vector3(to_water.x, 0, to_water.z).normalized()
	yaw = atan2(-dir.x, -dir.z)


func _end_fishing() -> void:
	if fish != null:
		fish.visible = false
	dir = -dir        # away from the water


func _fish_update(delta: float, hdist: float) -> void:
	_swipe = maxf(_swipe - delta, 0.0)
	_fish_show -= delta
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	if fish.visible:
		# Held crosswise in the jaws.
		fish.position = (fwd * 0.95 + Vector3(0, 0.62, 0)) * SIZE
		fish.rotation = Vector3(0, yaw + PI * 0.5, sin(_t * 18.0) * 0.25)
		if _fish_show <= 0.0:
			fish.visible = false
	_fish_t -= delta
	if _fish_t > 0.0 or hdist > 110.0:
		return
	_fish_t = randf_range(3.0, 6.0)
	_swipe = 0.5
	var at := global_position + fwd * 1.3 * SIZE
	splash_fx.global_position = Vector3(at.x, TQ.WATER_Y + 0.05, at.z)
	splash_fx.restart()
	splash_snd.global_position = splash_fx.global_position
	splash_snd.pitch_scale = randf_range(1.0, 1.3)
	splash_snd.play()
	if not fish.visible and randf() < 0.4:
		catches += 1
		fish.visible = true
		_fish_show = 5.0
		_fish_t = 7.0
		if not _fish_seen and hdist < FISH_VIEW:
			_fish_seen = true
			manager.guide.complete("bear_fishing", "The bear caught a salmon! It did not offer to share.", true)
