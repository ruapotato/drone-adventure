extends Node3D
## A few Hereford cattle in an open pasture: red-brown, white faces, about
## 1.4 m at the shoulder and 2.45 m long (LENGTH squeezes the mesh). One of them is Duchess (the heifer
## with the bell; Hank's pride).
##
## Cows are unimpressed by drones. They graze, amble, moo now and then, and
## look up to stare at you if you come close. They never run.
##
## Airsoft hits (one gun-only hitbox, a sphere per cow, reactions.gd): a moo,
## a few tail flicks and a long flat look. That is all.
##
## The kick (rare): loiter right behind a cow (within BEHIND m of her rump
## for BEHIND_TIME s) and now and then (KICK_CHANCE per loiter) she warns you
## - a snort, the tail lashing under a red "!" for KICK_TELL s - and then
## kicks: KICK m/s back and up (about that much power, never a kill). Move
## out from behind her during the tell and nothing happens.
##
## One-off: hover slowly right at Duchess's nose (LICK_DIST m for LICK_TIME s)
## and she licks the drone (field-guide secret).
##
## Two MultiMeshes (Duchess; the rest), creature shader: legs, grazing head,
## flicking tail. No physics bodies.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")

const WALK := 0.5
const LENGTH := 0.88
const STARE := 12.0
const BEHIND := 0.9
const BEHIND_TIME := 0.8
const KICK_CHANCE := 0.3
const KICK_TELL := 0.7
const KICK_REACH := 1.25
const KICK := 7.0
const LICK_DIST := 0.8
const LICK_TIME := 2.0
const LINES := ["The cow is unimpressed.", "Moo. (She has been shot at by better.)",
	"She chews. She judges.", "A long, flat look. Then back to the grass."]

var manager = null
var n := 4
var pos := PackedVector3Array()
var yaw := PackedFloat32Array()
var spd := PackedFloat32Array()
var phase := PackedFloat32Array()
var head := PackedFloat32Array()
var head_t := PackedFloat32Array()
var head_want := PackedFloat32Array()
var ty := PackedFloat32Array()
var goal := PackedVector3Array()
var goal_t := PackedFloat32Array()
var flick := PackedFloat32Array()       # seconds of tail flicking left
var look := PackedFloat32Array()        # seconds of staring at the drone left
var behind_t := PackedFloat32Array()
var duchess_mm: MultiMesh
var herd_mm: MultiMesh
var moo: AudioStreamPlayer3D
var snort: AudioStreamPlayer3D
var tell: Label3D
var anchor := Vector3.ZERO
var hits := 0                   # for tests
var moos := 0
var kicks := 0
var kick_i := -1
var kick_state := 0             # 0 no, 1 the tell, 2 kicking
var kick_t := 0.0
var licked := false
var _lick_t := 0.0
var _moo_t := 6.0
var _probe_i := 0
var _skip := 0
var _shapes: Array = []
var _t := 0.0
var claw := Grapple.new()       # the grabber claw on one of the cows (grapple.gd)


func keep_alive() -> bool:
	return kick_state > 0 or claw.active() or _stray_near()


## One of them was carried off and set down far from the rest: the manager
## measures the distance to the herd's own spot, and would take the whole
## herd away (the one at the pilot's feet with it) the moment the claw let
## go. Keep them while the pilot is still near any one of them.
const DRAW_BOX := AABB(Vector3(-30, -8, -30), Vector3(60, 20, 60))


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

func claw_info(_shape: int) -> Dictionary:
	return {"name": "Duchess" if _shape == 0 else "Cow", "mass": 8.0, "hang": 2.6}


func claw_pos(shape: int) -> Vector3:
	return pos[clampi(shape, 0, n - 1)] + Vector3(0, 1.4, 0)


func claw_grabbed(shape: int, _drone, lifted: bool) -> void:
	var i := clampi(shape, 0, n - 1)
	claw.grab(i, lifted, pos[i])
	look[i] = 3.0
	if lifted:
		_moo(i, 1.45)
		manager.toast("The cow is airborne. She looks suitably surprised.")
	else:
		_moo(i, 0.95)
		manager.toast("Cow on a lead. She will come along - at her own pace.")


func claw_hold(_shape: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(shape: int, velocity: Vector3) -> void:
	var i := clampi(shape, 0, n - 1)
	var was_lifted := claw.lifted
	claw.release(velocity)
	# She grazes where you left her for a while before ambling back.
	goal[i] = pos[i]
	goal_t[i] = randf_range(40.0, 70.0)
	_moo(i, 0.9 if was_lifted else 1.0)


func place(p: Vector3) -> void:
	anchor = p
	if is_inside_tree():
		global_position = p


func _ready() -> void:
	top_level = true
	global_position = anchor
	n = randi_range(3, 5)
	for i in n:
		var a := randf() * TAU
		var p := _own_ground(anchor + Vector3(cos(a), 0, sin(a)) * randf_range(2.0, 9.0))
		pos.append(p)
		yaw.append(randf() * TAU)
		spd.append(0.0)
		phase.append(randf())
		head.append(1.0)
		head_t.append(randf_range(2.0, 9.0))
		head_want.append(1.0)
		ty.append(p.y)
		goal.append(p)
		goal_t.append(randf_range(5.0, 20.0))
		flick.append(0.0)
		look.append(0.0)
		behind_t.append(0.0)
	var mat := Kit.creature_material({"leg_top": 0.78, "hip_front_z": -0.6, "hip_back_z": 0.72,
		"stride_angle": 0.4, "neck_pivot": Vector2(1.1, -0.8), "head_angle": 1.15,
		"tail_pivot": Vector2(1.3, 0.98), "rough": 0.95})
	var dm := Kit.herd(_mesh(true), mat, 1)
	add_child(dm)
	duchess_mm = dm.multimesh
	var hm := Kit.herd(_mesh(false), mat, n - 1)
	add_child(hm)
	herd_mm = hm.multimesh
	duchess_mm.custom_aabb = DRAW_BOX
	herd_mm.custom_aabb = duchess_mm.custom_aabb
	moo = Kit.player(Audio.stream("moo"), 0.0, 90.0)
	moo.unit_size = 7.0
	add_child(moo)
	snort = Kit.player(Audio.stream("snort"), 2.0, 40.0)
	add_child(snort)
	tell = Kit.marker("!", Color(1, 0.2, 0.15))
	add_child(tell)
	_shapes = React.hitbox(self, 0.62, Vector3(0, 0.95, 0), _on_hit, n)[1]
	_upload()


func _mesh(duchess: bool) -> ArrayMesh:
	return Kit.creature_mesh("cow_duchess" if duchess else "cow_hereford", func():
		var red := Color(0.5, 0.22, 0.12) if not duchess else Color(0.56, 0.27, 0.15)
		var white := Color(0.93, 0.91, 0.86)
		var pink := Color(0.86, 0.62, 0.6)
		var hoof := Color(0.12, 0.1, 0.09)
		var B := Kit.P_BODY
		var H := Kit.P_HEAD
		var T := Kit.P_TAIL
		var parts := [
			[Kit.sphere(0.45), Kit.xf(Vector3(0, 0.98, 0.05), Vector3.ZERO, Vector3(0.85, 0.9, 2.0)), Kit.pc(red, B)],
			[Kit.sphere(0.36), Kit.xf(Vector3(0, 1.04, -0.6), Vector3.ZERO, Vector3(0.9, 1.0, 1.0)), Kit.pc(red, B)],
			[Kit.sphere(0.38), Kit.xf(Vector3(0, 1.0, 0.7), Vector3.ZERO, Vector3(0.9, 0.95, 0.8)), Kit.pc(red, B)],
			[Kit.sphere(0.38), Kit.xf(Vector3(0, 0.8, 0.05), Vector3.ZERO, Vector3(0.8, 0.6, 1.8)), Kit.pc(white, B)],
			[Kit.sphere(0.3), Kit.xf(Vector3(0, 0.9, -0.72), Vector3.ZERO, Vector3(0.8, 0.9, 0.7)), Kit.pc(white, B)],
			[Kit.sphere(0.13), Kit.xf(Vector3(0, 0.6, 0.5)), Kit.pc(pink, B)],
			# neck and head
			[Kit.cyl(0.17, 0.24, 0.62), Kit.xf(Vector3(0, 1.12, -1.0), Vector3(-65, 0, 0)), Kit.pc(red, H)],
			[Kit.box(Vector3(0.27, 0.3, 0.5)), Kit.xf(Vector3(0, 1.14, -1.4), Vector3(-20, 0, 0)), Kit.pc(white, H)],
			[Kit.box(Vector3(0.2, 0.16, 0.14)), Kit.xf(Vector3(0, 1.01, -1.66), Vector3(-20, 0, 0)), Kit.pc(pink, H)],
			[Kit.box(Vector3(0.2, 0.09, 0.04)), Kit.xf(Vector3(0.22, 1.3, -1.24), Vector3(0, 0, 12)), Kit.pc(red, H)],
			[Kit.box(Vector3(0.2, 0.09, 0.04)), Kit.xf(Vector3(-0.22, 1.3, -1.24), Vector3(0, 0, -12)), Kit.pc(red, H)],
			[Kit.cyl(0.012, 0.03, 0.16), Kit.xf(Vector3(0.13, 1.4, -1.3), Vector3(0, 0, -35)), Kit.pc(white.darkened(0.15), H)],
			[Kit.cyl(0.012, 0.03, 0.16), Kit.xf(Vector3(-0.13, 1.4, -1.3), Vector3(0, 0, 35)), Kit.pc(white.darkened(0.15), H)],
			[Kit.sphere(0.028), Kit.xf(Vector3(0.14, 1.2, -1.5)), Kit.pc(Color(0.05, 0.04, 0.04), H)],
			[Kit.sphere(0.028), Kit.xf(Vector3(-0.14, 1.2, -1.5)), Kit.pc(Color(0.05, 0.04, 0.04), H)],
			# tail and its tuft
			[Kit.cyl(0.028, 0.02, 0.75), Kit.xf(Vector3(0, 0.93, 0.99)), Kit.pc(red, T)],
			[Kit.sphere(0.06), Kit.xf(Vector3(0, 0.53, 0.99), Vector3.ZERO, Vector3(1.0, 1.6, 1.0)), Kit.pc(white, T)],
		]
		for c in [[Kit.P_LEG_FL, 0.2, -0.6], [Kit.P_LEG_FR, -0.2, -0.6],
				[Kit.P_LEG_RL, 0.2, 0.72], [Kit.P_LEG_RR, -0.2, 0.72]]:
			parts.append([Kit.cyl(0.09, 0.07, 0.5), Kit.xf(Vector3(c[1], 0.56, c[2])), Kit.pc(red, c[0])])
			parts.append([Kit.cyl(0.065, 0.06, 0.3), Kit.xf(Vector3(c[1], 0.19, c[2])), Kit.pc(white, c[0])])
			parts.append([Kit.cyl(0.065, 0.07, 0.07), Kit.xf(Vector3(c[1], 0.035, c[2])), Kit.pc(hoof, c[0])])
		if duchess:
			parts.append([Kit.cyl(0.2, 0.22, 0.06), Kit.xf(Vector3(0, 1.02, -0.93), Vector3(-65, 0, 0)), Kit.pc(Color(0.75, 0.12, 0.12), H)])
			parts.append([Kit.sphere(0.075), Kit.xf(Vector3(0, 0.8, -1.02), Vector3.ZERO, Vector3(1.0, 1.15, 1.0)), Kit.pc(Color(0.95, 0.75, 0.2), H)])
		return parts)


## An airsoft round landed on a cow. She does not care.
func _on_hit(point: Vector3, _from: Vector3, _shape := 0) -> void:
	var i := React.nearest(pos, point)
	hits += 1
	flick[i] = 1.4
	look[i] = 4.0
	_moo(i, randf_range(0.85, 1.0))
	manager.toast(LINES[(hits - 1) % LINES.size()])


func _moo(i: int, pitch: float) -> void:
	moos += 1
	moo.global_position = pos[i] + Vector3(0, 1.2, 0)
	moo.pitch_scale = pitch * (1.15 if i == 0 else 1.0)
	moo.play()
	look[i] = maxf(look[i], 1.5)


func _back(i: int) -> Vector3:
	return Vector3(sin(yaw[i]), 0, cos(yaw[i]))


## Where a cow's hooves land if you sit behind her.
func rump(i: int) -> Vector3:
	return pos[i] + _back(i) * 1.3 * LENGTH + Vector3(0, 0.8, 0)


func nose(i: int) -> Vector3:
	return pos[i] - _back(i) * 1.75 * LENGTH + Vector3(0, 1.0 - clampf(head[i], 0.0, 1.0) * 0.75, 0)


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var dp: Vector3 = manager.drone.global_position
	var cdist := anchor.distance_to(dp)
	if cdist > 40.0 and kick_state == 0 and not claw.active() and not _stray_near():
		var k := 4 if cdist > 110.0 else 2
		_skip = (_skip + 1) % k
		if _skip != 0:
			return
		delta *= k
	_t += delta
	var dspeed: float = manager.drone_velocity().length()

	_moo_t -= delta
	if _moo_t <= 0.0:
		_moo_t = randf_range(14.0, 30.0)
		if cdist < 70.0:
			_moo(randi() % n, randf_range(0.9, 1.1))
	if cdist < 45.0:
		manager.intro("cow", "Cattle. They have seen drones before. They were not impressed then either.")

	_probe_i = (_probe_i + 1) % n
	var gy: float = manager.surface_y(pos[_probe_i] + Vector3(0, 3, 0))
	if not is_nan(gy):
		ty[_probe_i] = gy

	if kick_state > 0:
		_kick_update(delta, dp)
	if cdist < 30.0 and not licked:
		_lick_update(delta, dp, dspeed)

	if claw.perch >= 0:
		var pi := claw.perch
		if claw.perch_step(delta, pos[pi], anchor):
			_moo(pi, 1.2)
	for i in n:
		var p := pos[i]
		var d := p.distance_to(dp)
		flick[i] = maxf(flick[i] - delta, 0.0)
		look[i] = maxf(look[i] - delta, 0.0)
		if claw.owns(i):
			# On the claw's line, or dropping after it let go: no grazing.
			var air := claw.lifted or claw.falling == i
			p = claw.step(self, i, p, delta, 1.3, anchor)
			pos[i] = p
			ty[i] = p.y
			spd[i] = WALK if (claw.moving or air) else 0.0
			if claw.moving:
				yaw[i] = lerp_angle(yaw[i], claw.heading, minf(delta * 3.0, 1.0))
			phase[i] = fmod(phase[i] + delta * (1.6 if air else 0.9) * spd[i] / WALK, 1.0)
			head[i] = move_toward(head[i], 0.0, delta * 2.0)
			if air:
				flick[i] = 0.3
			continue
		# Wander slowly between spots near the anchor.
		goal_t[i] -= delta
		if goal_t[i] <= 0.0:
			goal_t[i] = randf_range(10.0, 30.0)
			var a := randf() * TAU
			var g := anchor + Vector3(cos(a), 0, sin(a)) * randf_range(2.0, 10.0)
			if not TQ.near_water(g.x, g.z, 10.0):
				goal[i] = g
		var to := goal[i] - p
		to.y = 0
		var staring := d < STARE or look[i] > 0.0
		var want := WALK if to.length() > 0.8 and not staring and not (kick_state > 0 and kick_i == i) else 0.0
		spd[i] = move_toward(spd[i], want, delta * 1.0)
		if spd[i] > 0.05:
			yaw[i] = lerp_angle(yaw[i], atan2(-to.x, -to.z), minf(delta * 1.2, 1.0))
		p += Vector3(-sin(yaw[i]), 0, -cos(yaw[i])) * spd[i] * delta
		p.y = move_toward(p.y, ty[i], delta * 1.5)
		pos[i] = p
		phase[i] = fmod(phase[i] + delta * spd[i] * 0.6, 1.0)
		# Head: grazing with look-ups; up for a stare.
		head_t[i] -= delta
		if head_t[i] <= 0.0:
			head_t[i] = randf_range(3.0, 10.0)
			head_want[i] = 1.0 if head_want[i] < 0.5 else 0.1
		var hw := 0.0 if staring or spd[i] > 0.2 else head_want[i]
		head[i] = move_toward(head[i], hw, delta * 1.2)
		# A drone close by earns the odd tail flick.
		if d < 7.0 and flick[i] <= 0.0 and randf() < delta * 0.5:
			flick[i] = 0.45
		# Right behind her? Now and then that ends badly.
		if kick_state == 0:
			if rump(i).distance_to(dp) < BEHIND:
				behind_t[i] += delta
				if behind_t[i] >= BEHIND_TIME:
					behind_t[i] = -5.0
					if randf() < KICK_CHANCE:
						_kick_tell(i)
			elif behind_t[i] > 0.0:
				behind_t[i] = 0.0
			elif behind_t[i] < 0.0:
				behind_t[i] = minf(behind_t[i] + delta, 0.0)
	global_position = anchor
	if cdist < 200.0 or claw.active() or _stray_near():
		_upload()


func _kick_tell(i: int) -> void:
	kick_i = i
	kick_state = 1
	kick_t = KICK_TELL
	flick[i] = KICK_TELL + 0.3
	tell.visible = true
	snort.global_position = pos[i] + Vector3(0, 1.0, 0)
	snort.pitch_scale = 0.8
	snort.play()


func _kick_update(delta: float, dp: Vector3) -> void:
	kick_t -= delta
	tell.position = rump(kick_i) - anchor + Vector3(0, 1.1, 0)
	tell.scale = Vector3.ONE * (1.2 + 0.3 * sin(_t * 22.0))
	if kick_t > 0.0:
		return
	if kick_state == 1:
		kick_state = 2
		kick_t = 0.35
		tell.visible = false
		if rump(kick_i).distance_to(dp) < KICK_REACH:
			kicks += 1
			React.knock(manager.drone, _back(kick_i) + Vector3(0, 0.6, 0), KICK)
			_moo(kick_i, 0.8)
			manager.toast("Kicked by a cow! In fairness, you were hovering right behind her.")
	else:
		kick_state = 0
		kick_i = -1


## Duchess (cow 0) licks a drone that hovers politely at her nose.
func _lick_update(delta: float, dp: Vector3, dspeed: float) -> void:
	var d := nose(0).distance_to(dp)
	if d < 3.0:
		look[0] = maxf(look[0], 0.5)     # head up: hello
	if d < LICK_DIST and dspeed < 1.0 and hits == 0:
		_lick_t += delta
		if _lick_t >= LICK_TIME:
			licked = true
			React.knock(manager.drone, -_back(0) + Vector3(0, 0.3, 0), 1.0)
			manager.guide.complete("duchess_lick", "Duchess licked your drone. It is now slightly sticky.", true)
	else:
		_lick_t = maxf(_lick_t - delta, 0.0)


func _upload() -> void:
	_fit_aabb([duchess_mm, herd_mm], DRAW_BOX)
	var origin := anchor
	if manager != null:
		React.clear_of_drone(_shapes, manager.drone)
	for i in n:
		var b := Basis(Vector3.UP, yaw[i]) * Basis.from_scale(Vector3(1.0, 1.0, LENGTH))
		if kick_state == 2 and kick_i == i:
			b = b * Basis(Vector3.RIGHT, -0.3 * sin(clampf(kick_t / 0.35, 0.0, 1.0) * PI))
		var t := Transform3D(b, pos[i] - origin)
		var f := -absf(sin(_t * 11.0 + i)) if flick[i] > 0.0 else 0.0
		var cd := Color(phase[i], clampf(spd[i] / WALK, 0.0, 1.0), head[i], f)
		(_shapes[i] as CollisionShape3D).position = pos[i] - origin + Vector3(0, 0.95, 0)
		if i == 0:
			duchess_mm.set_instance_transform(0, t)
			duchess_mm.set_instance_custom_data(0, cd)
		else:
			herd_mm.set_instance_transform(i - 1, t)
			herd_mm.set_instance_custom_data(i - 1, cd)
