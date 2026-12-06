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
## Two MultiMeshes (hens; toms with the fan), creature shader: legs, pecking
## head, folded wings that spread to flap, tail fan.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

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
var st := PackedInt32Array()            # 0 forage, 1 run, 2 fly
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


func keep_alive() -> bool:
	for i in n:
		if st[i] == 2:
			return true
	return false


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
		var p := anchor + Vector3(cos(a), 0, sin(a)) * randf_range(0.5, 5.0)
		pos.append(p)
		vel.append(Vector3.ZERO)
		yaw.append(randf() * TAU)
		st.append(0)
		timer.append(randf_range(0.5, 4.0))
		phase.append(randf())
		head.append(0.0)
		wing.append(0.0)
		ty.append(anchor.y)
		goal.append(p)
		veer.append(0)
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
	hen_mm.custom_aabb = AABB(Vector3(-50, -12, -50), Vector3(100, 30, 100))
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
	if anchor.distance_to(from) < 40.0:
		_scatter(from, false)


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var dp: Vector3 = manager.drone.global_position
	var cdist := anchor.distance_to(dp)
	if cdist > 40.0 and scared <= 0.0 and not keep_alive():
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
	if near_d < SCARE and height < SCARE_HEIGHT and (dspeed > 1.0 or near_d < 5.0):
		manager.intro("turkey", "Wild turkeys! Buzz them and watch them go.")
		if scared <= 0.0:
			_scatter(dp, true)
		scared = maxf(scared, 3.5)
	if st[near_i] != 2 and height < SCARE_HEIGHT and (near_d < BUZZ or (near_d < BUZZ_FAST and dspeed > 5.0)):
		_fly(near_i, dp)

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
	if st[_probe_i] != 2:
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
	if cdist < 180.0:
		_upload()


func _update_bird(i: int, delta: float, dp: Vector3) -> void:
	timer[i] -= delta
	var p := pos[i]
	var tom := i < toms
	match st[i]:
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
	if st[i] != 2:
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
		if st[i] != 2:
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
		if st[b] == 2:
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
	var origin := anchor
	for i in n:
		var tom := i < toms
		var strut := tom and st[i] == 0 and vel[i].length() < 0.4
		var s := (1.1 if tom else 0.9) * (1.08 if strut else 1.0)
		var b := Basis(Vector3.UP, yaw[i]).scaled(Vector3.ONE * s)
		var hv := Vector3(vel[i].x, 0, vel[i].z).length()
		var bob := absf(sin(phase[i] * TAU)) * 0.04 * clampf(hv / RUN, 0.0, 1.0)
		if st[i] == 2:
			b = b * Basis(Vector3.RIGHT, clampf(vel[i].y * 0.08, -0.3, 0.4))
		var t := Transform3D(b, pos[i] - origin + Vector3(0, bob, 0))
		var stride := clampf(hv / 1.5, 0.0, 1.0) if st[i] != 2 else 0.0
		var extra := wing[i] if wing[i] > 0.02 else (-1.0 if strut else 0.0)
		var cd := Color(phase[i], stride, head[i], extra)
		if tom:
			tom_mm.set_instance_transform(i, t)
			tom_mm.set_instance_custom_data(i, cd)
		else:
			hen_mm.set_instance_transform(i - toms, t)
			hen_mm.set_instance_custom_data(i - toms, cd)
