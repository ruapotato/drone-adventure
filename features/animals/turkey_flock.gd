extends Node3D
## A flock of wild turkeys in the oak savanna: hens pecking about, a tom or
## two strutting with the tail fanned, gobbling.
##
## Fly in low and they run, zigzagging and putting (alarm calls) while the
## toms gobble. Buzz one (within BUZZ, or fast within BUZZ_FAST) and it and a
## couple of neighbours flutter-fly: a short, heavy, flapping hop that
## glides down 15-30 m away (never onto the river). The first flight you
## cause per flock pays rewards.gd TURKEY_FLIGHT_*.
##
## Airsoft hits (one gun-only hitbox with a sphere per bird, reactions.gd):
## the flock scatters as usual, and the bird you hit puffs up and gobbles
## furiously. HITS_TO_MOB hits (they fade one per HIT_FORGET s) and the flock
## has had it: RALLY_TIME of fanned tails and a gobble chorus (the tell),
## then all of them mob the drone for MOB_TIME: running at you, flutter-
## jumping up to MOB_JUMP m and pecking (PECK_POWER power and a small bump
## each, at most one every PECK_EVERY s, never below reactions.gd MIN_LEFT).
## Climb out of reach or outrun them (give-up at MOB_GIVE_UP m); afterwards
## they calm down and forget.
##
## One-off: hover slowly FRIEND_MIN..SCARE m from an unbothered flock for
## FRIEND_TIME and one hen adopts you: she trots after the drone (within
## FRIEND_LEASH m of the flock) for a while. Field-guide secret.
##
## Two MultiMeshes (hens; toms with the fan), creature shader: legs, pecking
## head, folded wings that spread to flap, tail fan.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")

const HITS_TO_MOB := 3
const HIT_FORGET := 45.0
const RALLY_TIME := 1.6
const MOB_TIME := 15.0
const MOB_RUN := 7.0
const MOB_JUMP := 3.2
const MOB_GIVE_UP := 45.0
const PECK_POWER := 2.0
const PECK_EVERY := 0.8
const PECK_REACH := 0.55
const FRIEND_MIN := 5.0
const FRIEND_TIME := 8.0
const FRIEND_LEASH := 45.0
const FRIEND_FOR := 120.0
const SCARE := 11.0
const SCARE_HEIGHT := 8.0
const BUZZ := 4.5
const BUZZ_FAST := 8.0
const WALK := 0.45
const RUN := 4.6
const G := 9.8

var manager = null
var n := 8
var toms := 1
var pos := PackedVector3Array()
var vel := PackedVector3Array()
var yaw := PackedFloat32Array()
var st := PackedInt32Array()            # 0 forage, 1 run, 2 fly, 3 mob, 4 mob jump, 5 following you
var timer := PackedFloat32Array()
var phase := PackedFloat32Array()
var head := PackedFloat32Array()
var wing := PackedFloat32Array()
var ty := PackedFloat32Array()
var goal := PackedVector3Array()
var veer := PackedByteArray()          # 1 = this runner is heading for water: turn away
var hen_mm: MultiMesh
var tom_mm: MultiMesh
var gobble: AudioStreamPlayer3D
var putt: AudioStreamPlayer3D
var flutter: AudioStreamPlayer3D
var anchor := Vector3.ZERO
var scared := 0.0
var flown := false
var flights := 0              # for tests
var scatters := 0
var _gobble_t := 4.0
var _putt_t := 0.0
var _probe_i := 0
var _skip := 0
var _t := 0.0
var hits := 0
var mob_t := 0.0
var rally_t := 0.0
var mobs := 0                 # for tests
var pecks := 0
var puff := PackedFloat32Array()
var friend := -1
var friend_done := false
var _friend_t := 0.0
var _friend_left := 0.0
var _forget_t := 0.0
var _peck_cd := 0.0
var _shapes: Array = []


var claw := Grapple.new()       # the grabber claw on one of the birds (grapple.gd)


# --- The grabber claw (features/combat/claw.gd, grapple.gd) ---------------------

func claw_info(shape: int) -> Dictionary:
	var tom := clampi(shape, 0, n - 1) < toms
	return {"name": "Tom turkey" if tom else "Turkey", "mass": 0.55 if tom else 0.45, "hang": 0.75}


func claw_pos(shape: int) -> Vector3:
	return pos[clampi(shape, 0, n - 1)] + Vector3(0, 0.55, 0)


func claw_grabbed(shape: int, _drone, lifted: bool) -> void:
	var i := clampi(shape, 0, n - 1)
	if friend == i:
		_unfriend()
	claw.grab(i, lifted, pos[i])
	puff[i] = 4.0
	gobble.global_position = pos[i] + Vector3(0, 0.8, 0)
	gobble.pitch_scale = randf_range(1.0, 1.2)
	gobble.play()
	if i < toms and mob_t <= 0.0 and rally_t <= 0.0:
		# Nobody picks up the tom. The flock sees to that.
		hits = HITS_TO_MOB
		rally_t = RALLY_TIME
		scared = RALLY_TIME + MOB_TIME
		_gobble_t = 0.3
		manager.toast("You picked up the TOM. The flock takes this personally - here they come!")
	else:
		manager.toast("One turkey, flapping and gobbling about the indignity of it all.")


func claw_hold(_shape: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(shape: int, velocity: Vector3) -> void:
	var i := clampi(shape, 0, n - 1)
	claw.release(velocity)
	st[i] = 1
	timer[i] = 1.5
	vel[i] = Vector3.ZERO


func keep_alive() -> bool:
	if mob_t > 0.0 or rally_t > 0.0 or friend >= 0 or claw.active():
		return true
	for i in n:
		if st[i] == 2:
			return true
	return _stray_near()


## One of them was carried off and set down far from the rest: the manager
## measures the distance to the herd's own spot, and would take the whole
## herd away (the one at the pilot's feet with it) the moment the claw let
## go. Keep them while the pilot is still near any one of them.
const DRAW_BOX := AABB(Vector3(-50, -12, -50), Vector3(100, 30, 100))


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


func place(p: Vector3) -> void:
	anchor = p
	if is_inside_tree():
		global_position = p


func _ready() -> void:
	top_level = true
	global_position = anchor
	n = randi_range(6, 11)
	toms = 1 if n < 9 else 2
	for i in n:
		var a := randf() * TAU
		var p := _own_ground(anchor + Vector3(cos(a), 0, sin(a)) * randf_range(0.5, 5.0))
		pos.append(p)
		vel.append(Vector3.ZERO)
		yaw.append(randf() * TAU)
		st.append(0)
		timer.append(randf_range(0.5, 4.0))
		phase.append(randf())
		head.append(0.0)
		wing.append(0.0)
		ty.append(p.y)
		goal.append(p)
		veer.append(0)
		puff.append(0.0)
	_shapes = React.hitbox(self, 0.32, Vector3(0, 0.5, 0), _on_hit, n)[1]
	var mat := Kit.creature_material({"leg_top": 0.34, "hip_front_z": 0.02, "hip_back_z": 0.02,
		"stride_angle": 0.6, "neck_pivot": Vector2(0.45, -0.1), "head_angle": 1.5,
		"wing_root": 0.13, "wing_y": 0.6, "wing_fold": -1.5, "wing_dihedral": 0.1,
		"spread_mode": 1.0, "flap_rate": 22.0, "tail_pivot": Vector2(0.52, 0.2), "rough": 0.9})
	var hm := Kit.herd(_mesh(false), mat, n - toms, false)
	add_child(hm)
	hen_mm = hm.multimesh
	var tm := Kit.herd(_mesh(true), mat, toms, false)
	add_child(tm)
	tom_mm = tm.multimesh
	hen_mm.custom_aabb = DRAW_BOX
	tom_mm.custom_aabb = hen_mm.custom_aabb
	gobble = Kit.player(Audio.stream("gobble"), 0.0, 90.0)
	add_child(gobble)
	putt = Kit.player(Audio.stream("putt"), -4.0, 45.0)
	add_child(putt)
	flutter = Kit.player(Audio.stream("wingbeats"), -2.0, 45.0)
	add_child(flutter)


func _mesh(tom: bool) -> ArrayMesh:
	return Kit.creature_mesh("turkey_tom" if tom else "turkey_hen", func():
		var bronze := Color(0.3, 0.21, 0.14) if tom else Color(0.42, 0.32, 0.22)
		var breast := Color(0.16, 0.11, 0.08) if tom else Color(0.36, 0.27, 0.18)
		var wingc := Color(0.36, 0.28, 0.2) if tom else Color(0.46, 0.37, 0.27)
		var legc := Color(0.78, 0.55, 0.5)
		var red := Color(0.85, 0.15, 0.12)
		var headc := Color(0.82, 0.3, 0.26) if tom else Color(0.55, 0.55, 0.6)
		var crown := Color(0.75, 0.82, 0.95)
		var B := Kit.P_BODY
		var H := Kit.P_HEAD
		var W := Kit.P_WING
		var T := Kit.P_TAIL
		var parts := [
			[Kit.sphere(0.2), Kit.xf(Vector3(0, 0.5, 0.03), Vector3.ZERO, Vector3(0.85, 0.9, 1.35)), Kit.pc(bronze, B)],
			[Kit.sphere(0.15), Kit.xf(Vector3(0, 0.47, -0.12)), Kit.pc(breast, B)],
			[Kit.cyl(0.015, 0.02, 0.34), Kit.xf(Vector3(0.06, 0.17, 0.02)), Kit.pc(legc, Kit.P_LEG_FL)],
			[Kit.cyl(0.015, 0.02, 0.34), Kit.xf(Vector3(-0.06, 0.17, 0.02)), Kit.pc(legc, Kit.P_LEG_RL)],
			[Kit.box(Vector3(0.06, 0.01, 0.1)), Kit.xf(Vector3(0.06, 0.005, -0.02)), Kit.pc(legc, Kit.P_LEG_FL)],
			[Kit.box(Vector3(0.06, 0.01, 0.1)), Kit.xf(Vector3(-0.06, 0.005, -0.02)), Kit.pc(legc, Kit.P_LEG_RL)],
			[Kit.cyl(0.03, 0.05, 0.34), Kit.xf(Vector3(0, 0.68, -0.2), Vector3(-18, 0, 0)), Kit.pc(headc if tom else bronze, H)],
			[Kit.sphere(0.05), Kit.xf(Vector3(0, 0.85, -0.25)), Kit.pc(headc, H)],
			[Kit.box(Vector3(0.03, 0.025, 0.05)), Kit.xf(Vector3(0, 0.84, -0.31)), Kit.pc(Color(0.75, 0.68, 0.5), H)],
			[Kit.sphere(0.03), Kit.xf(Vector3(0, 0.78, -0.27), Vector3.ZERO, Vector3(0.8, 1.6, 0.8)), Kit.pc(red, H)],
		]
		# Folded wings lie along the flanks (the shader spreads them to fly).
		for s in [-1.0, 1.0]:
			parts.append([Kit.box(Vector3(0.24, 0.025, 0.24)), Kit.xf(Vector3(s * 0.25, 0.6, 0.05)), Kit.pc(wingc, W)])
			parts.append([Kit.box(Vector3(0.09, 0.027, 0.22)), Kit.xf(Vector3(s * 0.33, 0.6, 0.07)), Kit.pc(wingc.darkened(0.25), W)])
		if tom:
			parts.append([Kit.sphere(0.03), Kit.xf(Vector3(0, 0.9, -0.24)), Kit.pc(crown, H)])
			parts.append([Kit.box(Vector3(0.015, 0.02, 0.09)), Kit.xf(Vector3(0, 0.87, -0.3), Vector3(-60, 0, 0)), Kit.pc(red, H)])
			parts.append([Kit.cyl(0.006, 0.012, 0.16), Kit.xf(Vector3(0, 0.42, -0.27)), Kit.pc(Color(0.08, 0.06, 0.05), B)])
			# The fan: feathers radiating from the tail base (raised by the shader).
			for k in 9:
				var a := deg_to_rad(-64.0 + k * 16.0)
				var dir := Vector3(sin(a), 0, cos(a))
				var base := Vector3(0, 0.52, 0.2)
				var basis := Basis(Vector3.UP, a)
				parts.append([Kit.box(Vector3(0.075, 0.015, 0.34)), Transform3D(basis, base + dir * 0.19), Kit.pc(bronze.darkened(0.1), T)])
				parts.append([Kit.box(Vector3(0.08, 0.017, 0.05)), Transform3D(basis, base + dir * 0.35), Kit.pc(Color(0.82, 0.72, 0.55), T)])
		else:
			parts.append([Kit.box(Vector3(0.22, 0.02, 0.22)), Kit.xf(Vector3(0, 0.48, 0.3), Vector3(20, 0, 0)), Kit.pc(bronze, B)])
		return parts)


func hear_noise(from: Vector3) -> void:
	if mob_t > 0.0 or rally_t > 0.0:
		return
	if anchor.distance_to(from) < 40.0:
		_scatter(from, false)


## An airsoft round landed on a bird.
func _on_hit(point: Vector3, from: Vector3, _shape := 0) -> void:
	var i := React.nearest(pos, point)
	puff[i] = 3.0
	for t in toms:
		puff[t] = 3.0
	gobble.global_position = pos[i] + Vector3(0, 0.8, 0)
	gobble.pitch_scale = randf_range(0.7, 0.8)
	gobble.play()
	if mob_t > 0.0 or rally_t > 0.0:
		return
	hits += 1
	_forget_t = HIT_FORGET
	_unfriend()
	if hits >= HITS_TO_MOB:
		rally_t = RALLY_TIME
		scared = RALLY_TIME + MOB_TIME
		_gobble_t = 0.3
		manager.toast("That does it. The turkeys have HAD it with you - here they come!")
	else:
		_scatter(from, true)
		manager.toast("The turkey puffs up and gobbles furiously. (%d/%d)" % [hits, HITS_TO_MOB])


func _start_mob() -> void:
	mobs += 1
	get_tree().call_group("achievements", "event", "turkey_mob")
	mob_t = MOB_TIME
	for i in n:
		if st[i] != 2:
			st[i] = 3
			timer[i] = randf_range(0.0, 0.8)


func _end_mob() -> void:
	mob_t = 0.0
	hits = 0
	scared = 0.0
	for i in n:
		if st[i] == 3:
			st[i] = 0
			timer[i] = randf_range(1.0, 3.0)
			goal[i] = pos[i]
		elif st[i] == 4:
			st[i] = 1
			timer[i] = 1.0
	manager.toast("The turkeys strut off, honour satisfied.")


func _unfriend() -> void:
	if friend >= 0:
		if st[friend] == 5:
			st[friend] = 0
			timer[friend] = 1.0
		friend = -1


## Hovering quietly near a calm flock: after a while a hen adopts the drone.
func _friend_update(delta: float, dp: Vector3, near_d: float, height: float, dspeed: float) -> void:
	if friend >= 0:
		_friend_left -= delta
		var far: bool = pos[friend].distance_to(anchor) > FRIEND_LEASH or pos[friend].distance_to(dp) > 60.0
		if _friend_left <= 0.0 or far:
			_unfriend()
			manager.toast("Your turkey waddles back to her flock.")
		return
	if friend_done or hits > 0 or scared > 0.0 or n - toms < 1:
		return
	if near_d > FRIEND_MIN and near_d < SCARE and height < SCARE_HEIGHT and dspeed < 1.0:
		_friend_t += delta
		if _friend_t >= FRIEND_TIME:
			friend_done = true
			var best := toms
			for i in range(toms, n):
				if pos[i].distance_squared_to(dp) < pos[best].distance_squared_to(dp):
					best = i
			friend = best
			st[best] = 5
			_friend_left = FRIEND_FOR
			manager.guide.complete("turkey_friend", "A turkey hen has decided you are her friend. She's following you!", true)
	else:
		_friend_t = maxf(_friend_t - delta * 0.5, 0.0)


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var dp: Vector3 = manager.drone.global_position
	var cdist := anchor.distance_to(dp)
	if cdist > 40.0 and scared <= 0.0 and not keep_alive():
		_friend_t = 0.0
		var k := 4 if cdist > 110.0 else 2
		_skip = (_skip + 1) % k
		if _skip != 0:
			return
		delta *= k
	_t += delta
	var dv: Vector3 = manager.drone_velocity()
	var dspeed := dv.length()
	scared = maxf(scared - delta, 0.0)

	# Threat checks against the nearest bird.
	var near_i := 0
	var near_d := INF
	for i in n:
		var d := pos[i].distance_to(dp)
		if d < near_d:
			near_d = d
			near_i = i
	var height := dp.y - ty[near_i]
	var cross := mob_t > 0.0 or rally_t > 0.0
	if cross:
		_mob_update(delta, dp, cdist)
	elif near_i == friend and near_d < SCARE:
		pass     # she is not afraid of you
	else:
		if near_d < SCARE and height < SCARE_HEIGHT and (dspeed > 1.0 or near_d < 5.0):
			manager.intro("turkey", "Wild turkeys! Buzz them and watch them go.")
			if scared <= 0.0:
				_scatter(dp, true)
			scared = maxf(scared, 3.5)
		if st[near_i] != 2 and height < SCARE_HEIGHT and (near_d < BUZZ or (near_d < BUZZ_FAST and dspeed > 5.0)):
			_fly(near_i, dp)
	if not cross:
		_friend_update(delta, dp, near_d, height, dspeed)
	if hits > 0 and not cross:
		_forget_t -= delta
		if _forget_t <= 0.0:
			hits -= 1
			_forget_t = HIT_FORGET

	# Gobbles: toms answer anything (comedy is the point).
	_gobble_t -= delta
	if _gobble_t <= 0.0:
		_gobble_t = randf_range(6.0, 14.0) if scared <= 0.0 else randf_range(0.8, 1.6)
		if cdist < 90.0:
			var t := randi() % toms
			gobble.global_position = pos[t] + Vector3(0, 0.8, 0)
			gobble.pitch_scale = randf_range(0.9, 1.15)
			gobble.play()
			head[t] = -0.6
	if scared > 0.0:
		_putt_t -= delta
		if _putt_t <= 0.0:
			_putt_t = randf_range(0.25, 0.6)
			putt.global_position = pos[randi() % n] + Vector3(0, 0.6, 0)
			putt.pitch_scale = randf_range(0.9, 1.2)
			putt.play()

	_probe_i = (_probe_i + 1) % n
	if st[_probe_i] != 2 and st[_probe_i] != 4:
		var gy: float = manager.surface_y(pos[_probe_i] + Vector3(0, 2, 0))
		if not is_nan(gy):
			ty[_probe_i] = gy

	var sum := Vector3.ZERO
	for i in n:
		_update_bird(i, delta, dp)
		sum += pos[i]
	if scared <= 0.0:
		var c := sum / n
		anchor = anchor.lerp(Vector3(c.x, anchor.y, c.z), minf(delta * 0.2, 1.0))
	global_position = anchor
	# (Also while one of them is in the claw or was set down far away: past
	# 180 m from the flock a carried bird used to stop being drawn where it was.)
	if cdist < 180.0 or claw.active() or _stray_near():
		_upload()


## Rally (the tell), then the mob; pecks land here.
func _mob_update(delta: float, dp: Vector3, cdist: float) -> void:
	_peck_cd -= delta
	if rally_t > 0.0:
		rally_t -= delta
		for i in n:
			puff[i] = maxf(puff[i], 0.3)
		if rally_t <= 0.0:
			_start_mob()
		return
	mob_t -= delta
	if cdist > MOB_GIVE_UP:
		mob_t = minf(mob_t, 1.0)     # you got away
	if mob_t <= 0.0:
		_end_mob()
		return
	scared = maxf(scared, 1.0)
	if _peck_cd > 0.0:
		return
	for i in n:
		if st[i] != 3 and st[i] != 4:
			continue
		if (pos[i] + Vector3(0, 0.7, 0)).distance_to(dp) < PECK_REACH:
			_peck_cd = PECK_EVERY
			pecks += 1
			var away := Vector3(dp.x - pos[i].x, 0, dp.z - pos[i].z).normalized()
			React.nip(manager.drone, PECK_POWER)
			React.knock(manager.drone, away + Vector3(0, 0.6, 0), 1.8)
			putt.global_position = pos[i] + Vector3(0, 0.7, 0)
			putt.pitch_scale = 0.7
			putt.play()
			manager.intro("turkey_peck", "Pecked! Climb out of reach or outrun them - they'll calm down.")
			break


func _update_bird(i: int, delta: float, dp: Vector3) -> void:
	timer[i] -= delta
	puff[i] = maxf(puff[i] - delta, 0.0)
	var p := pos[i]
	var tom := i < toms
	if claw.owns(i):
		# In the claw (flapping), or fluttering down after it let go.
		p = claw.step(self, i, p, delta, 1.5, anchor)
		pos[i] = p
		ty[i] = p.y
		vel[i] = Vector3.ZERO
		wing[i] = move_toward(wing[i], 1.0, delta * 8.0)
		head[i] = move_toward(head[i], -0.35, delta * 4.0)
		phase[i] = fmod(phase[i] + delta * 2.0, 1.0)
		if claw.moving:
			yaw[i] = lerp_angle(yaw[i], claw.heading, minf(delta * 5.0, 1.0))
		return
	if claw.perch == i:
		claw.perch_step(delta, p, anchor)
	if rally_t > 0.0 and st[i] != 2:
		# The tell: everyone stops, turns on you, tails up.
		vel[i] = vel[i].lerp(Vector3.ZERO, minf(delta * 6.0, 1.0))
		yaw[i] = lerp_angle(yaw[i], atan2(-(dp.x - p.x), -(dp.z - p.z)), minf(delta * 6.0, 1.0))
		head[i] = move_toward(head[i], -0.5, delta * 4.0)
		p.y = move_toward(p.y, ty[i], delta * 3.0)
		pos[i] = p
		return
	match st[i]:
		3, 4:
			var to := Vector3(dp.x - p.x, 0, dp.z - p.z)
			var hd := to.length()
			var h := dp.y - ty[i]
			var ring := Vector3(cos(phase[i] * TAU + i), 0, sin(phase[i] * TAU + i)) * 0.3
			var want := (to + ring).normalized() * (MOB_RUN if hd > 0.6 else 1.0)
			var v := vel[i]
			if st[i] == 3:
				v = v.lerp(want, minf(delta * 5.0, 1.0))
				v.y = 0.0
				if hd < 2.4 and h > 0.5 and h < MOB_JUMP and timer[i] <= 0.0:
					st[i] = 4
					v.y = minf(sqrt(2.0 * G * (h + 0.15)), 8.2)
					timer[i] = randf_range(1.3, 2.2)
				wing[i] = move_toward(wing[i], 0.0, delta * 4.0)
			else:
				v.x = lerpf(v.x, want.x * 0.6, minf(delta * 3.0, 1.0))
				v.z = lerpf(v.z, want.z * 0.6, minf(delta * 3.0, 1.0))
				v.y -= G * delta
				wing[i] = move_toward(wing[i], 1.0, delta * 8.0)
				if p.y + v.y * delta <= ty[i] and v.y < 0.0:
					p.y = ty[i]
					v.y = 0.0
					st[i] = 3
			vel[i] = v
			head[i] = move_toward(head[i], -0.35, delta * 4.0)
		5:
			var to := Vector3(dp.x - p.x, 0, dp.z - p.z)
			var hd := to.length()
			var sp := clampf((hd - 1.3) * 2.0, 0.0, 6.5)
			vel[i] = vel[i].lerp(to.normalized() * sp, minf(delta * 4.0, 1.0))
			head[i] = move_toward(head[i], -0.3 if sp < 0.3 else -0.1, delta * 4.0)
			wing[i] = move_toward(wing[i], 0.0, delta * 3.0)
		0:
			if timer[i] <= 0.0:
				timer[i] = randf_range(2.0, 6.0)
				var a := randf() * TAU
				var g := anchor + Vector3(cos(a), 0, sin(a)) * randf_range(0.5, 6.0)
				goal[i] = g if not TQ.near_water(g.x, g.z, 6.0) else anchor
			var to := goal[i] - p
			to.y = 0
			var sp := WALK * (0.5 if tom else 1.0)
			var v := to.normalized() * sp if to.length() > 0.3 else Vector3.ZERO
			vel[i] = vel[i].lerp(v, minf(delta * 3.0, 1.0))
			# Pecking: quick head dips while standing; toms keep the head up.
			var peck := 0.0
			if not tom and vel[i].length() < 0.15:
				peck = 1.0 if fmod(_t * 1.3 + phase[i] * 7.0, 2.0) < 0.5 else 0.2
			head[i] = move_toward(head[i], peck, delta * 6.0)
			wing[i] = move_toward(wing[i], 0.0, delta * 3.0)
		1:
			var away := Vector3(p.x - dp.x, 0, p.z - dp.z)
			away = away.normalized() if away.length() > 0.1 else Vector3.FORWARD
			away = away.rotated(Vector3.UP, sin(_t * 3.0 + phase[i] * 10.0) * 0.6)
			# Water check staggered: one bird per frame.
			if i == _probe_i and TQ.near_water(p.x + away.x * 4.0, p.z + away.z * 4.0, 2.0):
				veer[i] = 1
			if veer[i] == 1:
				away = away.rotated(Vector3.UP, PI * 0.6)
			vel[i] = vel[i].lerp(away * RUN, minf(delta * 4.0, 1.0))
			head[i] = move_toward(head[i], -0.2, delta * 4.0)
			if timer[i] <= 0.0:
				st[i] = 0
				veer[i] = 0
				timer[i] = randf_range(1.0, 3.0)
				goal[i] = p
		2:
			var v := vel[i]
			var air := p.y - ty[i]
			# Heavy flapping lift for a moment, then a glide down.
			var lift := 6.5 if timer[i] > 0.0 else 7.8
			v.y -= (G - lift) * delta
			v.y = maxf(v.y, -2.5)
			vel[i] = v
			wing[i] = move_toward(wing[i], 1.0, delta * 6.0)
			head[i] = move_toward(head[i], -0.2, delta * 4.0)
			if v.y < 0.0:
				var h := TQ.surface_height(p.x, p.z)
				if not is_nan(h):
					ty[i] = h
			if air <= 0.02 and v.y < 0.0:
				p.y = ty[i]
				st[i] = 1
				timer[i] = randf_range(0.6, 1.2)
				vel[i] = Vector3(v.x, 0, v.z) * 0.4
	p += vel[i] * delta
	if st[i] != 2 and st[i] != 4:
		p.y = move_toward(p.y, ty[i], delta * 3.0)
	pos[i] = p
	var hv := Vector3(vel[i].x, 0, vel[i].z)
	if hv.length() > 0.08:
		yaw[i] = lerp_angle(yaw[i], atan2(-hv.x, -hv.z), minf(delta * 8.0, 1.0))
	if st[i] != 2:
		phase[i] = fmod(phase[i] + delta * hv.length() * 1.6, 1.0)


func _scatter(from: Vector3, by_drone: bool) -> void:
	scatters += 1
	scared = 4.0
	for i in n:
		if st[i] != 2 and i != friend:
			st[i] = 1
			timer[i] = randf_range(2.5, 4.5)
	_gobble_t = 0.1
	if not by_drone:
		var d: float = manager.drone.global_position.distance_to(anchor) if manager.drone_ok() else 999.0
		for i in n:
			if randf() < 0.35 and d < 40.0:
				_fly(i, from)


## A short flutter-flight away from `from`, plus up to two neighbours.
func _fly(i: int, from: Vector3) -> void:
	var group := [i]
	var best := []
	for j in n:
		if j != i and st[j] != 2:
			best.append([pos[j].distance_squared_to(pos[i]), j])
	best.sort()
	for k in mini(2, best.size()):
		if best[k][0] < 16.0:
			group.append(best[k][1])
	for b in group:
		if st[b] == 2 or b == friend:
			continue
		var p := pos[b]
		var away := Vector3(p.x - from.x, 0, p.z - from.z)
		away = away.normalized() if away.length() > 0.1 else Vector3.FORWARD
		away = away.rotated(Vector3.UP, randf_range(-0.5, 0.5))
		# Never glide down onto the river: try other headings.
		for k in 6:
			var land := p + away * 22.0
			if not TQ.near_water(land.x, land.z, 4.0) and not TQ.near_water(p.x + away.x * 11.0, p.z + away.z * 11.0, 1.0):
				break
			away = away.rotated(Vector3.UP, [1.0, -2.0, 3.0, -4.0, 5.0, -6.0][k] * 0.5)
		st[b] = 2
		timer[b] = randf_range(0.9, 1.4)   # flapping climb
		vel[b] = away * randf_range(5.5, 7.0) + Vector3(0, randf_range(3.6, 4.6), 0)
	flights += 1
	flutter.global_position = pos[i] + Vector3(0, 0.6, 0)
	flutter.pitch_scale = randf_range(0.8, 1.0)
	flutter.play()
	scared = maxf(scared, 3.5)
	if not flown and manager.drone_ok() and pos[i].distance_to(manager.drone.global_position) < 20.0:
		flown = true
		manager.guide.complete("turkey_flight", "GOBBLE GOBBLE! You flushed the turkeys into the air.", false)


func _upload() -> void:
	_fit_aabb([hen_mm, tom_mm], DRAW_BOX)
	var origin := anchor
	if manager != null:
		React.clear_of_drone(_shapes, manager.drone)
	for i in n:
		var tom := i < toms
		var strut := (tom and st[i] == 0 and vel[i].length() < 0.4) or (tom and puff[i] > 0.0)
		var s := (1.1 if tom else 0.9) * (1.08 if strut else 1.0) * (1.0 + 0.16 * minf(puff[i], 1.0))
		var b := Basis(Vector3.UP, yaw[i]).scaled(Vector3.ONE * s)
		var hv := Vector3(vel[i].x, 0, vel[i].z).length()
		var bob := absf(sin(phase[i] * TAU)) * 0.04 * clampf(hv / RUN, 0.0, 1.0)
		if st[i] == 2 or st[i] == 4:
			b = b * Basis(Vector3.RIGHT, clampf(vel[i].y * 0.08, -0.3, 0.4))
		var t := Transform3D(b, pos[i] - origin + Vector3(0, bob, 0))
		(_shapes[i] as CollisionShape3D).position = pos[i] - origin + Vector3(0, 0.5, 0)
		var stride := clampf(hv / 1.5, 0.0, 1.0) if st[i] != 2 and st[i] != 4 else 0.0
		var extra := wing[i] if wing[i] > 0.02 else (-1.0 if strut else 0.0)
		var cd := Color(phase[i], stride, head[i], extra)
		if tom:
			tom_mm.set_instance_transform(i, t)
			tom_mm.set_instance_custom_data(i, cd)
		else:
			hen_mm.set_instance_transform(i - toms, t)
			hen_mm.set_instance_custom_data(i - toms, cd)
