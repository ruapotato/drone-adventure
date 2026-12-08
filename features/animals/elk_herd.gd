extends Node3D
## A herd of Roosevelt elk grazing a meadow by the forest edge: one bull
## (antlers, bugles), several cows, and calves that keep to their mothers.
## The bull stands ~1.6 m at the shoulder and is ~2.7 m nose to tail, cows
## ~1.45 m, calves ~0.9 m (SCALE).
##
## Airsoft hits (one gun-only hitbox, a sphere per elk, reactions.gd): any
## hit stampedes the herd as gunfire does. Hit the bull BULL_HITS times (or
## the herd HERD_HITS times) and he turns on you: CHARGE_TELL seconds of
## lowered antlers, pawing and an angry bugle under a red "!", then a charge
## (CHARGE_SPEED m/s, wide turns, up to CHARGE_TIME s). Antlers that connect
## toss the drone (TOSS m/s, about that much power; never a kill). Climb
## above CHARGE_SAFE_H or sidestep; he never follows onto the river bank.
##
## Don't spook them. Nerves build when the drone is within NOTICE and flying
## faster than CALM_SPEED, or closer than PERSONAL at any speed; gunfire
## spooks them outright. At NERVES_ALERT the heads come up, they turn to
## watch you and the cows bark (the tell: back off or slow down); at 1.0 the
## herd stampedes toward the trees (never toward the river) and settles
## further away.
##
## Photo: hover (slower than PHOTO_SPEED) PHOTO_MIN..PHOTO_MAX m from the
## nearest elk while they are calm, for PHOTO_SECONDS. HUD prompt with
## progress, a shutter and a flash, rewards.gd ELK_PHOTO_*. Once per herd.
##
## The bull bugles every BUGLE_EVERY seconds (more often in the
## September-October rut): a generated rising whistle and grunts.
##
## Drawn with two MultiMeshes (bull; cows and calves), legs, head and gait all
## in the creature shader. No physics bodies.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Guide = preload("res://features/animals/field_guide.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")

const SCALE := [1.0, 0.9, 0.56]      # bull, cow, calf
const BULL_HITS := 2
const HERD_HITS := 4
const CHARGE_TELL := 1.6
const CHARGE_TIME := 5.0
const CHARGE_SPEED := 11.0
const CHARGE_TURN := 1.8             # rad/s: sidestep and he runs past
const CHARGE_SAFE_H := 3.0
const TOSS := 8.0

const NOTICE := 38.0
const PERSONAL := 8.0
const CALM_SPEED := 2.2
const NERVES_ALERT := 0.35
const PHOTO_MIN := 10.0
const PHOTO_MAX := 25.0
const PHOTO_SPEED := 1.5
const PHOTO_SECONDS := 3.0
const BUGLE_EVERY := Vector2(22.0, 45.0)
const WALK := 0.9
const RUN := 7.0
const WATER_KEEP := 14.0

var manager = null
var n := 5
var pos := PackedVector3Array()
var yaw := PackedFloat32Array()
var spd := PackedFloat32Array()
var phase := PackedFloat32Array()
var head := PackedFloat32Array()
var head_t := PackedFloat32Array()     # time until the next head-up / head-down
var head_want := PackedFloat32Array()
var ty := PackedFloat32Array()
var offset := PackedVector3Array()
var role := PackedInt32Array()          # 0 bull, 1 cow, 2 calf
var mother := PackedInt32Array()
var bull_mm: MultiMesh
var herd_mm: MultiMesh
var bugle: AudioStreamPlayer3D
var bark: AudioStreamPlayer3D
var mew: AudioStreamPlayer3D

var anchor := Vector3.ZERO
var goal := Vector3.ZERO
var state := "graze"
var state_t := 0.0
var nerves := 0.0
var photo_t := 0.0
var photographed := false
var bugled_near := false
var bugle_t := 6.0
var bugle_left := 0.0
var spooks := 0                 # for tests
var _probe_i := 0
var _skip := 0
var _goal_t := 10.0
var _bark_t := 0.0
var _mew_t := 8.0
var bull_hits := 0
var herd_hits := 0
var charge := 0                 # 0 no, 1 the tell, 2 charging
var charge_t := 0.0
var charges := 0                # for tests
var tosses := 0
var tell: Label3D
var _charge_cd := 0.0
var _shapes: Array = []
var _bolt := false


var claw := Grapple.new()       # the grabber claw on one of the elk (grapple.gd)


func keep_alive() -> bool:
	return photo_t > 0.0 or charge > 0 or claw.active() or _stray_near()


## One of them was carried off and set down far from the rest: the manager
## measures the distance to the herd's own spot, and would take the whole
## herd away (the one at the pilot's feet with it) the moment the claw let
## go. Keep them while the pilot is still near any one of them.
const DRAW_BOX := AABB(Vector3(-60, -15, -60), Vector3(120, 35, 120))


## The ground under one of the herd when it is placed (the herd's own spot
## is at one height: on a slope the others stood in the air or in the turf
## until their probes came round).
func _own_ground(p: Vector3) -> Vector3:
	if manager != null and is_inside_tree():
		var gy: float = manager.surface_y(p + Vector3(0, 3.0, 0))
		if not is_nan(gy) and absf(gy - p.y) < 8.0:
			p.y = gy
	return p


func _stray_near() -> bool:
	if manager == null or not manager.drone_ok():
		return false
	var dp: Vector3 = manager.drone.global_position
	if anchor.distance_squared_to(dp) < 150.0 * 150.0:
		return false
	for i in n:
		if pos[i].distance_squared_to(dp) < 90.0 * 90.0:
			return true
	return false


## A carried (or carried-off) animal can be far outside the herd's fixed
## drawing box, which is centred on the herd's own spot: looking away from
## the herd then culled the whole MultiMesh, the animal in the claw with it.
## Grow the box to reach the farthest one, and shrink it back afterwards.
var _aabb_r := 0.0
func _fit_aabb(mms: Array, base: AABB) -> void:
	var far := 0.0
	for i in n:
		far = maxf(far, (pos[i] - anchor).length_squared())
	far = sqrt(far) + 6.0
	var r := far if far > base.size.x * 0.5 else 0.0
	if absf(r - _aabb_r) < 4.0 and not (r == 0.0 and _aabb_r != 0.0):
		return
	_aabb_r = r
	var box := base if r == 0.0 else AABB(Vector3(-r, -r, -r), Vector3(r, r, r) * 2.0)
	for mm in mms:
		(mm as MultiMesh).custom_aabb = box


# --- The grabber claw (features/combat/claw.gd, grapple.gd) ---------------------

func claw_info(shape: int) -> Dictionary:
	var r := role[clampi(shape, 0, n - 1)]
	var d := {"name": ["Bull elk", "Elk", "Elk calf"][r], "mass": [7.0, 5.0, 2.0][r], "hang": 2.3 * SCALE[r]}
	if r == 0:
		d["breaks_free"] = 2.5    # the bull does not do leashes
	return d


func claw_pos(shape: int) -> Vector3:
	var i := clampi(shape, 0, n - 1)
	return pos[i] + Vector3(0, 1.5 * SCALE[role[i]], 0)


func claw_grabbed(shape: int, _drone, lifted: bool) -> void:
	var i := clampi(shape, 0, n - 1)
	claw.grab(i, lifted, pos[i])
	bark.global_position = pos[i] + Vector3(0, 1.6, 0)
	bark.pitch_scale = 1.4 if lifted else 1.0
	bark.play()
	if state == "graze":
		state = "alert"
		nerves = maxf(nerves, NERVES_ALERT)
	if lifted:
		manager.toast("An elk, in the air, legs going. The herd cannot believe it either.")
	elif role[i] == 0:
		charge = 0
		tell.visible = false
		manager.toast("The bull digs in. He is not being led anywhere by a toy.")
	else:
		manager.toast("An elk on a lead. Go gently and it follows.")


func claw_hold(_shape: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(shape: int, velocity: Vector3) -> void:
	var i := clampi(shape, 0, n - 1)
	var broke := not claw.lifted and role[i] == 0
	claw.release(velocity)
	if broke and charge == 0 and _charge_cd <= 0.0:
		# In character: he shakes the line off and comes for you.
		_on_hit(pos[0], pos[0], 0)
		bull_hits = BULL_HITS
		_on_hit(pos[0], pos[0], 0)


func place(p: Vector3) -> void:
	anchor = p
	if is_inside_tree():
		global_position = p
	goal = p


func _ready() -> void:
	top_level = true
	global_position = anchor
	n = randi_range(5, 7)
	var calves := 1 if n < 6 else 2
	for i in n:
		var r := 0 if i == 0 else (2 if i >= n - calves else 1)
		role.append(r)
		mother.append(1 + (i % maxi(n - calves - 1, 1)) if r == 2 else -1)
		var a := randf() * TAU
		var d := randf_range(2.5, 8.0) if r != 2 else 1.5
		offset.append(Vector3(cos(a) * d, 0, sin(a) * d))
		pos.append(_own_ground(anchor + offset[i]))
		yaw.append(randf() * TAU)
		spd.append(0.0)
		phase.append(randf())
		head.append(1.0)
		head_t.append(randf_range(1.0, 6.0))
		head_want.append(1.0)
		ty.append(pos[i].y)
	var mat := Kit.creature_material({"leg_top": 0.95, "hip_front_z": -0.55, "hip_back_z": 0.62,
		"stride_angle": 0.5, "neck_pivot": Vector2(1.35, -0.62), "head_angle": 1.5, "rough": 0.95})
	var bm := Kit.herd(_mesh(true), mat, 1)
	add_child(bm)
	bull_mm = bm.multimesh
	var hm := Kit.herd(_mesh(false), mat, n - 1)
	add_child(hm)
	herd_mm = hm.multimesh
	bull_mm.custom_aabb = DRAW_BOX
	herd_mm.custom_aabb = bull_mm.custom_aabb
	bugle = Kit.player(Audio.stream("bugle"), 4.0, 260.0)
	bugle.unit_size = 14.0
	add_child(bugle)
	bark = Kit.player(Audio.stream("elk_bark"), -1.0, 80.0)
	add_child(bark)
	mew = Kit.player(Audio.stream("calf_mew"), -6.0, 50.0)
	add_child(mew)
	bugle_t = randf_range(4.0, 12.0)
	_shapes = React.hitbox(self, 0.62, Vector3(0, 1.1, 0), _on_hit, n)[1]
	tell = Kit.marker("!", Color(1, 0.2, 0.15))
	add_child(tell)
	_upload(true)


static func _seg(a: Vector3, b: Vector3, r0: float, r1: float, c: Color) -> Array:
	var d := b - a
	var q := Quaternion(Vector3.UP, d.normalized())
	return [Kit.cyl(r1, r0, d.length()), Transform3D(Basis(q), (a + b) * 0.5), c]


func _mesh(bull: bool) -> ArrayMesh:
	return Kit.creature_mesh("elk_bull" if bull else "elk_cow", func():
		var body := Color(0.58, 0.43, 0.28) if not bull else Color(0.62, 0.48, 0.32)
		var dark := Color(0.28, 0.18, 0.11)
		var leg := Color(0.22, 0.16, 0.11)
		var rump := Color(0.86, 0.77, 0.58)
		var hoof := Color(0.08, 0.07, 0.06)
		var B := Kit.P_BODY
		var H := Kit.P_HEAD
		var parts := [
			[Kit.sphere(0.4), Kit.xf(Vector3(0, 1.2, 0.05), Vector3.ZERO, Vector3(0.85, 0.95, 2.2)), Kit.pc(body, B)],
			[Kit.sphere(0.38), Kit.xf(Vector3(0, 1.25, 0.84), Vector3.ZERO, Vector3(0.78, 0.85, 0.4)), Kit.pc(rump, B)],
			[Kit.box(Vector3(0.08, 0.14, 0.06)), Kit.xf(Vector3(0, 1.3, 1.02), Vector3(-20, 0, 0)), Kit.pc(dark, B)],
			[Kit.sphere(0.3), Kit.xf(Vector3(0, 1.3, -0.62), Vector3.ZERO, Vector3(0.9, 1.0, 1.0)), Kit.pc(dark, B)],
			# neck (dark mane) and head
			[Kit.cyl(0.14, 0.22, 0.85), Kit.xf(Vector3(0, 1.52, -0.86), Vector3(-45, 0, 0)), Kit.pc(dark, H)],
			[Kit.box(Vector3(0.22, 0.27, 0.56)), Kit.xf(Vector3(0, 1.76, -1.33), Vector3(-30, 0, 0)), Kit.pc(dark.lightened(0.15), H)],
			[Kit.box(Vector3(0.14, 0.13, 0.12)), Kit.xf(Vector3(0, 1.6, -1.59), Vector3(-30, 0, 0)), Kit.pc(hoof, H)],
			[Kit.box(Vector3(0.18, 0.07, 0.04)), Kit.xf(Vector3(0.14, 1.95, -1.15), Vector3(0, 0, -30)), Kit.pc(body, H)],
			[Kit.box(Vector3(0.18, 0.07, 0.04)), Kit.xf(Vector3(-0.14, 1.95, -1.15), Vector3(0, 0, 30)), Kit.pc(body, H)],
		]
		var codes := [[Kit.P_LEG_FL, 0.17, -0.55], [Kit.P_LEG_FR, -0.17, -0.55],
				[Kit.P_LEG_RL, 0.17, 0.62], [Kit.P_LEG_RR, -0.17, 0.62]]
		for c in codes:
			parts.append([Kit.cyl(0.075, 0.1, 0.45), Kit.xf(Vector3(c[1], 0.78, c[2])), Kit.pc(body.darkened(0.15), c[0])])
			parts.append([Kit.cyl(0.05, 0.04, 0.6), Kit.xf(Vector3(c[1], 0.3, c[2])), Kit.pc(leg, c[0])])
			parts.append([Kit.cyl(0.045, 0.05, 0.06), Kit.xf(Vector3(c[1], 0.03, c[2])), Kit.pc(hoof, c[0])])
		if bull:
			var horn := Color(0.76, 0.68, 0.52)
			var tip := Color(0.93, 0.9, 0.82)
			for s in [-1.0, 1.0]:
				var p0 := Vector3(0.08 * s, 1.94, -1.18)
				var p1 := Vector3(0.3 * s, 2.32, -1.0)
				var p2 := Vector3(0.46 * s, 2.68, -0.76)
				var p3 := Vector3(0.43 * s, 2.98, -0.52)
				parts.append(_seg(p0, p1, 0.045, 0.036, Kit.pc(horn, H)))
				parts.append(_seg(p1, p2, 0.036, 0.028, Kit.pc(horn, H)))
				parts.append(_seg(p2, p3, 0.028, 0.012, Kit.pc(tip, H)))
				parts.append(_seg(p0 + Vector3(0.03 * s, 0.08, 0), Vector3(0.2 * s, 2.12, -1.5), 0.03, 0.01, Kit.pc(tip, H)))
				parts.append(_seg(p1, Vector3(0.4 * s, 2.58, -1.26), 0.028, 0.01, Kit.pc(tip, H)))
				parts.append(_seg(p2, Vector3(0.6 * s, 2.92, -0.92), 0.024, 0.008, Kit.pc(tip, H)))
		return parts)


func hear_noise(_from: Vector3) -> void:
	if global_position.distance_to(_from) < 70.0:
		nerves = 1.0
		_bolt = true


## An airsoft round landed on an elk: the herd bolts; the bull keeps count.
func _on_hit(point: Vector3, _from: Vector3, _shape := 0) -> void:
	var i := React.nearest(pos, point)
	herd_hits += 1
	if role[i] == 0:
		bull_hits += 1
	nerves = 1.0
	_bolt = true
	bark.global_position = pos[i] + Vector3(0, 1.6, 0)
	bark.pitch_scale = randf_range(1.1, 1.3)
	bark.play()
	if charge == 0 and _charge_cd <= 0.0 and (bull_hits >= BULL_HITS or herd_hits >= HERD_HITS):
		charge = 1
		charge_t = CHARGE_TELL
		charges += 1
		tell.visible = true
		tell.position = pos[0] - anchor + Vector3(0, 3.3, 0)
		bugle_left = CHARGE_TELL
		bugle.global_position = pos[0] + Vector3(0, 2.0, 0)
		bugle.pitch_scale = 0.78
		bugle.play()
		manager.toast("The bull has had enough. Antlers down - he's going to charge!")
	elif charge == 0:
		manager.toast("The elk flinch and bolt." if role[i] != 0 else "The bull shakes his antlers at you. Once more and he means it.")


## The bull's charge: he leaves the herd's formation until it is over.
## Returns his speed limit; sets his heading in yaw[0].
func _charge_update(delta: float, dp: Vector3) -> float:
	charge_t -= delta
	var p := pos[0]
	var to := Vector3(dp.x - p.x, 0, dp.z - p.z)
	var want_yaw := atan2(-to.x, -to.z)
	tell.visible = true
	tell.position = p - anchor + Vector3(0, 3.3, 0)
	if charge == 1:
		yaw[0] = lerp_angle(yaw[0], want_yaw, minf(delta * 4.0, 1.0))
		tell.scale = Vector3.ONE * (1.2 + 0.3 * sin(charge_t * 22.0))
		if charge_t <= 0.0:
			charge = 2
			charge_t = CHARGE_TIME
		return 0.0
	yaw[0] += clampf(angle_difference(yaw[0], want_yaw), -CHARGE_TURN * delta, CHARGE_TURN * delta)
	var fwd := Vector3(-sin(yaw[0]), 0, -cos(yaw[0]))
	var antlers := p + fwd * 1.5 + Vector3(0, 1.4, 0)
	var done := charge_t <= 0.0 or to.length() > 70.0
	if TQ.near_water(p.x + fwd.x * 4.0, p.z + fwd.z * 4.0, 3.0):
		done = true
	if antlers.distance_to(dp) < 1.3:
		tosses += 1
		React.knock(manager.drone, fwd * 0.5 + Vector3.UP, TOSS)
		manager.toast("Tossed by a bull elk! He looks very pleased with himself.")
		done = true
	if done:
		charge = 0
		_charge_cd = 25.0
		bull_hits = 0
		herd_hits = 0
		tell.visible = false
	return CHARGE_SPEED


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var dp: Vector3 = manager.drone.global_position
	var cdist := anchor.distance_to(dp)
	var far := cdist > 130.0
	_charge_cd -= delta
	if cdist > 35.0 and photo_t <= 0.0 and state != "flee" and charge == 0 and not claw.active() and not _stray_near():
		var k := 4 if far else 2
		_skip = (_skip + 1) % k
		if _skip != 0:
			return
		delta *= k
	var dv: Vector3 = manager.drone_velocity()
	var dspeed := dv.length()
	state_t -= delta

	# Nearest elk to the drone (photo distance and nerves).
	var near_d := INF
	for i in n:
		near_d = minf(near_d, pos[i].distance_to(dp))

	# --- nerves -----------------------------------------------------------
	var threat := 0.0
	if near_d < NOTICE and state != "flee":
		if dspeed > CALM_SPEED:
			threat += (dspeed - CALM_SPEED) / 3.0 * (NOTICE - near_d) / (NOTICE - PERSONAL)
		if near_d < PERSONAL:
			threat += (PERSONAL - near_d) / 3.0 + 0.2
	if threat > 0.0:
		nerves = minf(nerves + threat * delta * 1.2, 1.0)
	else:
		nerves = maxf(nerves - delta * 0.12, 0.0)
	if _bolt:
		# Gunfire or a hit: no calming down on the way to the stampede.
		_bolt = false
		nerves = 1.0
	if nerves > NERVES_ALERT * 0.6 and near_d < NOTICE + 10.0:
		manager.intro("elk_alert", "The elk have their heads up - slow down or back off before they bolt.")

	match state:
		"graze":
			if nerves >= 1.0:
				_flee(dp)
			elif nerves >= NERVES_ALERT:
				state = "alert"
				_bark_t = 0.0
			else:
				_goal_t -= delta
				if _goal_t <= 0.0:
					_new_goal()
		"alert":
			_bark_t -= delta
			if _bark_t <= 0.0:
				_bark_t = randf_range(1.2, 2.5)
				var c := 1 + randi() % maxi(n - 1, 1)
				bark.global_position = pos[c] + Vector3(0, 1.6, 0)
				bark.pitch_scale = randf_range(0.9, 1.1)
				bark.play()
			if nerves >= 1.0:
				_flee(dp)
			elif nerves < NERVES_ALERT * 0.5:
				state = "graze"
		"flee":
			if anchor.distance_to(goal) < 3.0 or state_t <= 0.0:
				state = "graze"
				nerves = 0.25
				_goal_t = randf_range(8.0, 15.0)

	# Herd anchor drifts toward its goal.
	var to_goal := goal - anchor
	to_goal.y = 0
	var drift := 0.25 if state == "graze" else (RUN if state == "flee" else 0.0)
	if to_goal.length() > 0.5 and drift > 0.0:
		anchor += to_goal.normalized() * minf(drift * delta, to_goal.length())

	_bugle_update(delta, dp)
	_photo_update(delta, dp, dspeed, near_d)

	# --- each elk ---------------------------------------------------------
	_probe_i = (_probe_i + 1) % n
	var pi := _probe_i
	var gy: float = manager.surface_y(pos[pi] + Vector3(0, 3, 0))
	if not is_nan(gy):
		ty[pi] = gy
	var watch := state == "alert"
	var to_drone := Vector3(dp.x, 0, dp.z)
	var charge_max := _charge_update(delta, dp) if charge > 0 else -1.0
	if claw.perch >= 0:
		claw.perch_step(delta, pos[claw.perch], anchor)
	for i in n:
		if claw.owns(i):
			# On the claw's line, or dropping after it let go.
			var air := claw.lifted or claw.falling == i
			var np := claw.step(self, i, pos[i], delta, WALK * 1.6, anchor + offset[i])
			pos[i] = np
			ty[i] = np.y
			spd[i] = 1.0 if (claw.moving or air) else 0.0
			if claw.moving:
				yaw[i] = lerp_angle(yaw[i], claw.heading, minf(delta * 3.0, 1.0))
			phase[i] = fmod(phase[i] + delta * (1.5 if air else 0.6) * spd[i], 1.0)
			head[i] = move_toward(head[i], -0.15, delta * 2.0)
			continue
		if i == 0 and charge_max >= 0.0:
			# Charging (or pawing the ground before it).
			spd[0] = move_toward(spd[0], charge_max, delta * 9.0)
			var cf := Vector3(-sin(yaw[0]), 0, -cos(yaw[0]))
			var cp := pos[0] + cf * spd[0] * delta
			cp.y = move_toward(cp.y, ty[0], delta * maxf(1.5, spd[0]))
			pos[0] = cp
			phase[0] = fmod(phase[0] + delta * (1.6 if charge_max <= 0.0 else spd[0] * 0.32), 1.0)
			head[0] = move_toward(head[0], 0.55, delta * 3.0)
			continue
		var target: Vector3
		if role[i] == 2 and mother[i] >= 0:
			var m := mother[i]
			var back := Vector3(sin(yaw[m]), 0, cos(yaw[m]))
			target = pos[m] + back * 1.4 + back.cross(Vector3.UP) * 0.7
		else:
			target = anchor + offset[i] * (0.6 if state == "flee" else 1.0)
		var to := target - pos[i]
		to.y = 0
		var dist := to.length()
		var max_s := RUN * (1.05 if role[i] == 2 else 1.0) if state == "flee" else WALK * (1.6 if role[i] == 2 else 1.0)
		if dist > 15.0:
			max_s = maxf(max_s, RUN * 0.7)     # a straggler (the bull after a charge) trots back
		var want := 0.0
		if dist > 0.7:
			want = minf(dist * (0.6 if state != "flee" else 2.0), max_s)
		if watch:
			want = 0.0
		spd[i] = move_toward(spd[i], want, delta * (6.0 if state == "flee" else 1.5))
		var face := yaw[i]
		if watch:
			var w := to_drone - Vector3(pos[i].x, 0, pos[i].z)
			if w.length() > 0.1:
				face = atan2(-w.x, -w.z)
		elif dist > 0.7 and spd[i] > 0.05:
			face = atan2(-to.x, -to.z)
		yaw[i] = lerp_angle(yaw[i], face, minf(delta * (4.0 if state == "flee" else 1.5), 1.0))
		var fwd := Vector3(-sin(yaw[i]), 0, -cos(yaw[i]))
		var p := pos[i] + fwd * spd[i] * delta
		p.y = move_toward(p.y, ty[i], delta * maxf(1.5, spd[i]))
		pos[i] = p
		# Calves keep their own ground probe cheap: share the mother's height.
		# (Only beside her, and never while she is in the claw: a calf led off
		# down the slope hung in the air at her height, and one whose mother
		# was lifted rose after her.)
		if role[i] == 2 and mother[i] >= 0 and absf(ty[i] - ty[mother[i]]) > 1.5 and not claw.owns(mother[i]) \
				and Vector2(pos[i].x - pos[mother[i]].x, pos[i].z - pos[mother[i]].z).length_squared() < 36.0:
			ty[i] = ty[mother[i]]
		phase[i] = fmod(phase[i] + delta * spd[i] * (0.55 if spd[i] < 2.0 else 0.32), 1.0)
		# Head: graze (down) with look-ups; up when alert or running.
		head_t[i] -= delta
		if head_t[i] <= 0.0:
			head_t[i] = randf_range(2.0, 7.0)
			head_want[i] = 1.0 if head_want[i] < 0.5 else 0.05
		var hw := head_want[i]
		if state != "graze" or spd[i] > 0.6:
			hw = -0.15 if state != "flee" else 0.0
		if i == 0 and bugle_left > 0.0:
			hw = -0.75
		head[i] = move_toward(head[i], hw, delta * 1.6)
	global_position = anchor
	if cdist < 220.0 or claw.active() or _stray_near():
		_upload(false)


func _upload(_force: bool) -> void:
	_fit_aabb([bull_mm, herd_mm], DRAW_BOX)
	var origin := anchor
	if manager != null:
		React.clear_of_drone(_shapes, manager.drone)
	for i in n:
		var stride := clampf(spd[i] / 1.0, 0.0, 1.0) if spd[i] < 2.0 else 1.25
		if i == 0 and charge == 1:
			stride = 0.5      # pawing the ground
		var s: float = SCALE[role[i]]
		(_shapes[i] as CollisionShape3D).position = pos[i] - origin + Vector3(0, 1.15 * s, 0)
		var bob := absf(sin(phase[i] * TAU)) * 0.12 * clampf(spd[i] / RUN, 0.0, 1.0)
		var b := Basis(Vector3.UP, yaw[i]).scaled(Vector3.ONE * s)
		if spd[i] > 3.0:
			b = b * Basis(Vector3.RIGHT, sin(phase[i] * TAU) * 0.08)
		var t := Transform3D(b, pos[i] - origin + Vector3(0, bob, 0))
		var cd := Color(phase[i], stride, head[i], 0.0)
		if i == 0:
			bull_mm.set_instance_transform(0, t)
			bull_mm.set_instance_custom_data(0, cd)
		else:
			herd_mm.set_instance_transform(i - 1, t)
			herd_mm.set_instance_custom_data(i - 1, cd)


func _new_goal() -> void:
	_goal_t = randf_range(12.0, 25.0)
	var a := randf() * TAU
	var c := anchor + Vector3(cos(a), 0, sin(a)) * randf_range(6.0, 18.0)
	if TQ.near_water(c.x, c.z, WATER_KEEP):
		return
	var f := TQ.sample("forest", c.x, c.z)
	if not is_nan(f) and f > 0.7:
		return   # stay on the meadow side of the edge
	goal = c


func _flee(dp: Vector3) -> void:
	state = "flee"
	state_t = 12.0
	spooks += 1
	photo_t = 0.0
	manager.end_activity("elk_photo", self)
	# Away from the drone, bent toward the trees; never toward the river.
	var away := anchor - dp
	away.y = 0
	away = away.normalized() if away.length() > 0.1 else Vector3.FORWARD
	var fx := TQ.sample("forest", anchor.x + 25.0, anchor.z) - TQ.sample("forest", anchor.x - 25.0, anchor.z)
	var fz := TQ.sample("forest", anchor.x, anchor.z + 25.0) - TQ.sample("forest", anchor.x, anchor.z - 25.0)
	var to_forest := Vector3(fx, 0, fz)
	if to_forest.length() > 0.01 and not is_nan(to_forest.x):
		away = (away + to_forest.normalized() * 0.6).normalized()
	var dist := randf_range(45.0, 70.0)
	for k in 7:
		var dir := away.rotated(Vector3.UP, [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9][k])
		var c := anchor + dir * dist
		var fc := TQ.sample("forest", c.x, c.z)
		if not is_nan(fc) and fc > 0.65:
			c = anchor + dir * dist * 0.5   # to the edge, not deep among the trunks
		if not TQ.near_water(c.x, c.z, WATER_KEEP) and not TQ.near_water(anchor.x + dir.x * dist * 0.5, anchor.z + dir.z * dist * 0.5, WATER_KEEP * 0.5):
			goal = c
			break
	if goal.distance_to(anchor) < 5.0:
		goal = anchor   # boxed in by water: just mill about
	bark.global_position = pos[mini(1, n - 1)] + Vector3(0, 1.6, 0)
	bark.play()
	manager.toast("The elk bolted! Approach slower next time.")


func _bugle_update(delta: float, dp: Vector3) -> void:
	bugle_left -= delta
	bugle_t -= delta
	if bugle_t > 0.0 or state == "flee":
		return
	var every := BUGLE_EVERY * (0.5 if Guide.in_rut() else 1.0)
	bugle_t = randf_range(every.x, every.y)
	if pos[0].distance_to(dp) > 240.0:
		return
	bugle_left = 2.3
	bugle.global_position = pos[0] + Vector3(0, 2.0, -1.0)
	bugle.pitch_scale = randf_range(0.94, 1.06)
	bugle.play()
	if pos[0].distance_to(dp) < 40.0 and not bugled_near:
		bugled_near = true
		manager.guide.complete("elk_bugle", "The bull bugled right next to you!", false)


func _photo_update(delta: float, dp: Vector3, dspeed: float, near_d: float) -> void:
	if photographed:
		return
	if state == "flee":
		photo_t = 0.0
		return
	if near_d > PHOTO_MAX + 15.0:
		if photo_t > 0.0 or manager.activity_owner("elk_photo") == self:
			photo_t = 0.0
			manager.end_activity("elk_photo", self)
		return
	manager.intro("elk", "Roosevelt elk! Approach slowly and hover 10-25 m away for a photo.")
	var title := ""
	if near_d < PHOTO_MIN:
		title = "Too close for a photo - back off"
		photo_t = maxf(photo_t - delta * 2.0, 0.0)
	elif near_d > PHOTO_MAX:
		title = "Elk: come within 25 m for a photo"
		photo_t = maxf(photo_t - delta, 0.0)
	elif dspeed > PHOTO_SPEED:
		title = "Elk photo: hold steady"
		photo_t = maxf(photo_t - delta, 0.0)
	elif state == "alert":
		title = "Wait for the elk to relax"
		photo_t = maxf(photo_t - delta * 0.5, 0.0)
	else:
		title = "Elk photo: hold steady..."
		photo_t += delta
	manager.activity("elk_photo", title, photo_t / PHOTO_SECONDS, self)
	if photo_t >= PHOTO_SECONDS:
		photographed = true
		photo_t = 0.0
		manager.end_activity("elk_photo", self)
		manager.shutter(dp)
		manager.guide.complete("elk_photo", "Photo: a Roosevelt elk herd!", true)
		_mew_t = 0.5


func _process(delta: float) -> void:
	# A calf's mew now and then (cheap; only when close).
	_mew_t -= delta
	if _mew_t <= 0.0:
		_mew_t = randf_range(10.0, 20.0)
		if manager != null and manager.drone_ok() and anchor.distance_to(manager.drone.global_position) < 50.0:
			for i in n:
				if role[i] == 2:
					mew.global_position = pos[i] + Vector3(0, 1.0, 0)
					mew.play()
					break
