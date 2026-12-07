extends Node3D
## A bald eagle or an osprey soaring on thermals over the Umpqua.
##
## Soaring: circles a thermal (radius THERMAL_R, climbing slowly), then glides
## to a new one. Ospreys keep their thermals over deep river water; eagles
## anywhere near the river.
##
## On its wing: fly within WING_RANGE of the bird, heading the same way it is
## (matching its circles). The bird eases off to WING_SPEED so a whoop can
## keep up, and the HUD prompt fills; stay on it for WING_SECONDS for the
## reward (rewards.gd EAGLE_WING_* / OSPREY_WING_*).
##
## Osprey hunt: every HUNT_EVERY seconds it flies to the middle of the river,
## hovers (kiting, flapping, a whistle: the tell), dives feet-first to the
## surface, splashes, and climbs away with a fish. If the drone is within
## CATCH_VIEW of the splash it gets a short slow-motion moment and the
## OSPREY_CATCH reward. An osprey never hunts while you are on its wing, so
## following it can't lead you into the water.
##
## Wingspans: bald eagle ~2.2 m, osprey ~1.65 m.
##
## Airsoft hits (gun-only hitbox, reactions.gd): the first makes the bird
## scream and leave its thermal. The second and it comes for the drone: it
## kites overhead screaming under a red "!" for STOOP_TELL seconds (the
## tell), then stoops at where you are heading. Change course and the talons
## miss; a snatch is a SNATCH_KNOCK m/s jolt up and along its dive (about
## that much power, never a kill). Then it climbs away and forgets.
##
## One MultiMesh instance (creature shader: soaring dihedral, flapping and the
## wing tuck for the dive). No physics body.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const React = preload("res://features/animals/reactions.gd")

const STOOP_TELL := 1.5
const STOOP_SPEED := 17.0
const STOOP_REACH := 0.8
const SNATCH_KNOCK := 6.0

const SPECIES := {
	"eagle": {"scale": 1.0, "speed": 7.5, "alt_min": 18.0, "alt_max": 32.0, "wing_s": 10.0},
	"osprey": {"scale": 0.8, "speed": 7.0, "alt_min": 13.0, "alt_max": 24.0, "wing_s": 8.0},
}
const THERMAL_R := 22.0
const CLIMB := 0.35            # m/s while circling
const WING_RANGE := 12.0
const WING_SPEED := 6.0
const WING_ALIGN := 0.55       # heading dot product
const HUNT_EVERY := Vector2(22.0, 38.0)
const HOVER_ABOVE := 13.0      # hover height above the water
const CATCH_VIEW := 22.0
const FAR := 160.0

var manager = null
var species := "eagle"
var cfg: Dictionary
var center := Vector3.ZERO     # thermal centre (y unused)
var circle_dir := 1.0
var alt := 0.0                 # target altitude (world y)
var vel := Vector3.ZERO
var speed := 7.0
var bank := 0.0
var state := "soar"
var state_t := 0.0
var thermal_t := 50.0
var hunt_t := 15.0
var on_wing := 0.0
var rewarded := false
var caught_view := false
var flap := 0.0
var tuck := 0.0
var ground_h := -46.0
var mmi: MultiMeshInstance3D
var fish: MeshInstance3D
var call_snd: AudioStreamPlayer3D
var splash_snd: AudioStreamPlayer3D
var splash_fx: CPUParticles3D
var _ground_t := 0.0
var _call_t := 8.0
var _skip := 0
var _phase := 0.0
var _flap_t := 0.0
var _fish_t := 0.0
var _dive_from := Vector3.ZERO
var _dive_to := Vector3.ZERO
var _retarget_tries := 0
var shot := 0
var stoops := 0                # for tests
var snatches := 0
var tell: Label3D
var _snatched := false
var _shapes: Array = []


func keep_alive() -> bool:
	return on_wing > 0.0 or state in ["hover", "dive", "splash", "stoop_tell", "stoop"]


## p: a point above the thermal centre (y = the altitude to soar at).
func place(p: Vector3) -> void:
	center = Vector3(p.x, 0, p.z)
	circle_dir = [-1.0, 1.0].pick_random()
	var a := randf() * TAU
	global_position = Vector3(p.x + cos(a) * THERMAL_R, p.y, p.z + sin(a) * THERMAL_R)
	alt = p.y
	vel = Vector3(-sin(a), 0, cos(a)) * circle_dir


func _ready() -> void:
	top_level = true
	cfg = SPECIES[species]
	speed = cfg["speed"]
	thermal_t = randf_range(40.0, 70.0)
	hunt_t = randf_range(10.0, 18.0)
	var mesh := _eagle_mesh() if species == "eagle" else _osprey_mesh()
	var mat := Kit.creature_material({"wing_root": 0.09, "wing_y": 0.02, "wing_dihedral": 0.1,
		"flap_rate": 9.0 if species == "eagle" else 11.0, "rough": 0.95})
	mmi = Kit.herd(mesh, mat, 1, false)
	mmi.scale = Vector3.ONE * cfg["scale"]
	add_child(mmi)
	mmi.multimesh.set_instance_transform(0, Transform3D())
	if species == "osprey":
		fish = Kit.instance("raptor_fish", func():
			return [
				[Kit.sphere(0.06), Kit.xf(Vector3.ZERO, Vector3.ZERO, Vector3(0.6, 0.8, 3.0)), Color(0.62, 0.6, 0.6)],
				[Kit.sphere(0.04), Kit.xf(Vector3(0, 0.02, 0), Vector3.ZERO, Vector3(0.6, 0.6, 3.6)), Color(0.22, 0.27, 0.25)],
				[Kit.box(Vector3(0.01, 0.07, 0.06)), Kit.xf(Vector3(0, 0, 0.2)), Color(0.3, 0.3, 0.3)],
			])
		fish.position = Vector3(0, -0.14, 0.05)
		fish.visible = false
		fish.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fish)
		splash_fx = Kit.splash(34, 4.2)
		add_child(splash_fx)
		splash_snd = Kit.player(Audio.stream("splash"), 0.0, 70.0)
		add_child(splash_snd)
	call_snd = Kit.player(Audio.stream("eagle" if species == "eagle" else "osprey"), -2.0, 140.0)
	add_child(call_snd)
	_shapes = React.hitbox(self, 0.7 * float(cfg["scale"]), Vector3.ZERO, _on_hit)[1]
	tell = Kit.marker("!", Color(1, 0.2, 0.15))
	tell.position = Vector3(0, 0.9, 0)
	add_child(tell)


func _eagle_mesh() -> ArrayMesh:
	return Kit.creature_mesh("raptor_eagle", func():
		var brown := Color(0.34, 0.23, 0.14)
		var dark := Color(0.2, 0.14, 0.1)
		var white := Color(0.95, 0.94, 0.9)
		var yellow := Color(0.95, 0.72, 0.1)
		var B := Kit.P_BODY
		var W := Kit.P_WING
		var parts := [
			[Kit.sphere(0.12), Kit.xf(Vector3(0, 0, 0.02), Vector3.ZERO, Vector3(1.0, 0.85, 3.0)), Kit.pc(brown, B)],
			[Kit.sphere(0.08), Kit.xf(Vector3(0, 0.03, -0.38), Vector3.ZERO, Vector3(1.0, 1.0, 1.25)), Kit.pc(white, B)],
			[Kit.box(Vector3(0.05, 0.05, 0.1)), Kit.xf(Vector3(0, 0.0, -0.49), Vector3(20, 0, 0)), Kit.pc(yellow, B)],
			[Kit.box(Vector3(0.2, 0.025, 0.26)), Kit.xf(Vector3(0, 0.0, 0.45)), Kit.pc(white, B)],
			[Kit.box(Vector3(0.06, 0.05, 0.08)), Kit.xf(Vector3(0, -0.1, 0.12)), Kit.pc(yellow, B)],
		]
		for s in [-1.0, 1.0]:
			parts.append([Kit.box(Vector3(0.62, 0.03, 0.36)), Kit.xf(Vector3(s * 0.4, 0.02, 0.02)), Kit.pc(brown, W)])
			parts.append([Kit.box(Vector3(0.32, 0.022, 0.28)), Kit.xf(Vector3(s * 0.86, 0.02, 0.06), Vector3(0, s * -8.0, 0)), Kit.pc(dark, W)])
			for k in 4:
				parts.append([Kit.box(Vector3(0.14, 0.012, 0.04)), Kit.xf(Vector3(s * 1.05, 0.02, -0.04 + k * 0.065), Vector3(0, s * (-12.0 + k * 9.0), 0)), Kit.pc(dark, W)])
		return parts)


func _osprey_mesh() -> ArrayMesh:
	return Kit.creature_mesh("raptor_osprey", func():
		var brown := Color(0.33, 0.25, 0.18)
		var white := Color(0.93, 0.93, 0.9)
		var dark := Color(0.16, 0.13, 0.11)
		var B := Kit.P_BODY
		var W := Kit.P_WING
		var parts := [
			[Kit.sphere(0.11), Kit.xf(Vector3(0, 0, 0.02), Vector3.ZERO, Vector3(1.0, 0.85, 3.0)), Kit.pc(brown, B)],
			[Kit.sphere(0.1), Kit.xf(Vector3(0, -0.025, -0.02), Vector3.ZERO, Vector3(0.95, 0.7, 2.6)), Kit.pc(white, B)],
			[Kit.sphere(0.072), Kit.xf(Vector3(0, 0.03, -0.36), Vector3.ZERO, Vector3(1.0, 1.0, 1.2)), Kit.pc(white, B)],
			[Kit.box(Vector3(0.15, 0.03, 0.08)), Kit.xf(Vector3(0, 0.04, -0.36)), Kit.pc(dark, B)],
			[Kit.box(Vector3(0.04, 0.045, 0.08)), Kit.xf(Vector3(0, 0.0, -0.46), Vector3(25, 0, 0)), Kit.pc(dark, B)],
			[Kit.box(Vector3(0.16, 0.022, 0.26)), Kit.xf(Vector3(0, 0.0, 0.43)), Kit.pc(brown, B)],
		]
		for s in [-1.0, 1.0]:
			# The osprey's crooked "M": inner wing forward, hand swept back.
			parts.append([Kit.box(Vector3(0.5, 0.028, 0.26)), Kit.xf(Vector3(s * 0.34, 0.02, -0.03), Vector3(0, s * 10.0, 0)), Kit.pc(brown, W)])
			parts.append([Kit.box(Vector3(0.48, 0.008, 0.24)), Kit.xf(Vector3(s * 0.34, 0.0, -0.03), Vector3(0, s * 10.0, 0)), Kit.pc(white, W)])
			parts.append([Kit.box(Vector3(0.46, 0.022, 0.22)), Kit.xf(Vector3(s * 0.78, 0.02, 0.05), Vector3(0, s * -22.0, 0)), Kit.pc(dark, W)])
			parts.append([Kit.box(Vector3(0.08, 0.026, 0.1)), Kit.xf(Vector3(s * 0.56, 0.021, -0.04)), Kit.pc(dark, W)])
		return parts)


func hear_noise(_from: Vector3) -> void:
	if state == "soar":
		thermal_t = minf(thermal_t, 0.5)


## An airsoft round landed: scream and leave; the second time, stoop.
func _on_hit(_point: Vector3, _from: Vector3, _shape := 0) -> void:
	if state in ["stoop_tell", "stoop", "dive", "splash"]:
		return
	shot += 1
	call_snd.pitch_scale = 1.2
	call_snd.play()
	on_wing = 0.0
	var bird := "eagle" if species == "eagle" else "osprey"
	if shot < 2:
		hear_noise(global_position)
		manager.toast("The %s screams and wheels away. It got a good look at you." % bird)
		return
	shot = 0
	stoops += 1
	_snatched = false
	tell.visible = true
	_go("stoop_tell", STOOP_TELL)
	manager.toast("The %s has had enough - it's coming for you! Change course!" % bird)


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var dp: Vector3 = manager.drone.global_position
	var p := global_position
	var dist := p.distance_to(dp)
	if dist > FAR and on_wing <= 0.0 and state in ["soar", "glide"]:
		_skip = (_skip + 1) % 4
		if _skip != 0:
			return
		delta *= 4.0
	_ground_t -= delta
	if _ground_t <= 0.0:
		_ground_t = 0.6
		var h := TQ.surface_height(p.x + vel.x * 4.0, p.z + vel.z * 4.0)
		if not is_nan(h):
			ground_h = h
	state_t -= delta
	_flap_t -= delta
	_fish_t -= delta
	if fish and fish.visible and _fish_t <= 0.0:
		fish.visible = false

	var dv: Vector3 = manager.drone_velocity()
	if dist < 6.0:
		React.clear_of_drone(_shapes, manager.drone)
	_update_wing(delta, p, dp, dv, dist)

	var want_flap := 0.0
	var want_tuck := 0.0
	var want_speed: float = cfg["speed"]
	var desired := Vector3.ZERO      # horizontal steering direction
	var vy := 0.0
	match state:
		"soar":
			desired = _circle_dir(p, THERMAL_R)
			alt = clampf(alt + CLIMB * delta, ground_h + cfg["alt_min"], ground_h + cfg["alt_max"])
			vy = clampf((alt - p.y) * 0.5, -2.0, 1.5)
			thermal_t -= delta
			if on_wing <= 0.0:
				if thermal_t <= 0.0:
					_new_thermal(p)
				elif species == "osprey":
					hunt_t -= delta * (1.0 if dist < 150.0 else 0.4)
					if hunt_t <= 0.0:
						_go("to_hover", 20.0)
			if on_wing > 0.5:
				want_speed = WING_SPEED
			# A few lazy flaps now and then.
			if _flap_t < -6.0 and randf() < delta * 0.3:
				_flap_t = 1.2
			if _flap_t > 0.0:
				want_flap = 0.45
		"glide":
			var to := Vector3(center.x - p.x, 0, center.z - p.z)
			desired = to.normalized()
			vy = clampf((alt - p.y) * 0.4, -1.2, 0.6)
			want_speed = cfg["speed"] * 1.2
			if to.length() < THERMAL_R * 1.1 or state_t <= 0.0:
				_go("soar", 0.0)
		"to_hover":
			var hp := Vector3(center.x, TQ.WATER_Y + HOVER_ABOVE, center.z)
			var to := Vector3(hp.x - p.x, 0, hp.z - p.z)
			desired = to.normalized()
			vy = clampf((hp.y - p.y) * 0.6, -2.5, 1.5)
			want_speed = clampf(to.length() * 0.6, 1.5, cfg["speed"])
			want_flap = 0.3 if to.length() < 15.0 else 0.0
			if on_wing > 0.0:
				_go("soar", 0.0)
				hunt_t = randf_range(HUNT_EVERY.x, HUNT_EVERY.y)
			elif to.length() < 2.5 or state_t <= 0.0:
				_go("hover", 2.6)
				call_snd.pitch_scale = randf_range(0.95, 1.1)
				call_snd.play()
				if dist < 90.0:
					manager.intro("osprey_hover", "An osprey is hovering over the river - it's about to dive! Get close (not too low) to watch.")
		"hover":
			# Kiting: almost stationary, wings beating, facing into the "wind".
			want_speed = 0.4
			desired = vel.normalized() if vel.length() > 0.05 else Vector3.FORWARD
			vy = clampf((TQ.WATER_Y + HOVER_ABOVE - p.y) * 1.5, -1.0, 1.0)
			want_flap = 0.95
			if state_t <= 0.0:
				_dive_from = p
				_dive_to = Vector3(p.x + vel.x * 2.0, TQ.WATER_Y + 0.05, p.z + vel.z * 2.0)
				if not TQ.is_wet(_dive_to.x, _dive_to.z):
					_dive_to = Vector3(center.x, TQ.WATER_Y + 0.05, center.z)
				_go("dive", 0.95)
		"dive":
			var u := clampf(1.0 - state_t / 0.95, 0.0, 1.0)
			var e := u * u
			global_position = _dive_from.lerp(_dive_to, e)
			vel = (_dive_to - _dive_from).normalized() * 14.0
			want_tuck = 1.0 if u < 0.8 else 0.2
			want_flap = 0.0 if u < 0.8 else 0.6
			if u >= 1.0:
				_splash()
		"splash":
			global_position = Vector3(_dive_to.x, TQ.WATER_Y - 0.02 + (0.6 - state_t) * 0.25, _dive_to.z)
			want_flap = 1.0
			vel = vel.normalized() * 0.3
			if state_t <= 0.0:
				var tang := _circle_dir(p, THERMAL_R)
				vel = Vector3(tang.x, 0.3, tang.z).normalized() * 2.0
				_go("climb", 6.0)
		"stoop_tell":
			# Kiting over the drone, screaming: the warning.
			var over := Vector3(dp.x - p.x, 0, dp.z - p.z)
			desired = over.normalized()
			want_speed = clampf(over.length() * 0.8, 0.5, cfg["speed"])
			vy = clampf((dp.y + 9.0 - p.y) * 1.2, -4.0, 3.0)
			want_flap = 0.95
			tell.scale = Vector3.ONE * (1.2 + 0.3 * sin(state_t * 22.0))
			if state_t <= 0.0:
				tell.visible = false
				_dive_from = p
				_dive_to = dp + dv * 0.3
				_dive_to.y = maxf(_dive_to.y, TQ.WATER_Y + 1.5)
				call_snd.play()
				_go("stoop", clampf(p.distance_to(_dive_to) / STOOP_SPEED, 0.45, 4.0))
				_stoop_time = state_t
		"stoop":
			var u := clampf(1.0 - state_t / _stoop_time, 0.0, 1.0)
			global_position = _dive_from.lerp(_dive_to, u)
			vel = (_dive_to - _dive_from).normalized() * STOOP_SPEED
			want_tuck = 1.0 if u < 0.75 else 0.1
			if not _snatched and global_position.distance_to(dp) < STOOP_REACH:
				_snatched = true
				snatches += 1
				React.knock(manager.drone, Vector3(vel.x, 0, vel.z).normalized() * 0.5 + Vector3.UP, SNATCH_KNOCK)
				manager.toast("Snatched at by an %s! You are, it turns out, not a fish." % ("eagle" if species == "eagle" else "osprey"))
			if u >= 1.0:
				if not _snatched:
					manager.toast("Talons whistle past. It missed - this time.")
				vel = Vector3(vel.x, 0.3, vel.z).normalized() * 4.0
				_go("climb", 6.0)
		"climb":
			desired = Vector3(vel.x, 0, vel.z).normalized()
			vy = 2.6
			want_flap = 1.0
			want_speed = 5.0
			if state_t <= 0.0 or p.y > ground_h + cfg["alt_min"]:
				alt = ground_h + cfg["alt_min"]
				hunt_t = randf_range(HUNT_EVERY.x, HUNT_EVERY.y)
				_go("soar", 0.0)

	if state != "dive" and state != "splash" and state != "stoop":
		speed = move_toward(speed, want_speed, delta * 2.5)
		var hv := Vector3(vel.x, 0, vel.z)
		var heading := hv.normalized() if hv.length() > 0.01 else Vector3.FORWARD
		var turn := 0.0
		if desired.length() > 0.01:
			var max_turn := maxf(speed, 3.0) / 14.0 * delta
			var ang := heading.signed_angle_to(desired, Vector3.UP)
			turn = clampf(ang, -max_turn, max_turn)
			heading = heading.rotated(Vector3.UP, turn)
		# Never sink into a hillside.
		if p.y < ground_h + 8.0 and state in ["soar", "glide"]:
			vy = maxf(vy, 1.5)
		vel = heading * speed + Vector3(0, vy, 0)
		global_position = p + vel * delta
		bank = lerpf(bank, clampf(-turn / maxf(delta, 0.001) * 0.9, -0.6, 0.6), minf(delta * 2.0, 1.0))
	flap = move_toward(flap, want_flap, delta * 2.0)
	tuck = move_toward(tuck, want_tuck, delta * 4.0)

	# Calls now and then (the eagle's thin chitter carries far).
	_call_t -= delta
	if _call_t <= 0.0:
		_call_t = randf_range(14.0, 30.0)
		if dist < 140.0:
			call_snd.pitch_scale = randf_range(0.95, 1.08)
			call_snd.play()

	if dist > FAR * 1.5:
		return
	# Pose
	var fwd := vel.normalized() if vel.length() > 0.05 else -global_transform.basis.z
	var flat := Vector3(fwd.x, 0, fwd.z)
	if flat.length() < 0.3:
		fwd = (flat.normalized() * 0.3 + Vector3(0, signf(fwd.y), 0)).normalized()
	var b := Basis.looking_at(fwd, Vector3.UP)
	b = b * Basis(Vector3(0, 0, 1), bank)
	if state == "hover":
		b = b * Basis(Vector3(1, 0, 0), 0.5)   # body tilted up, kiting
	global_transform.basis = b
	_phase = fmod(_phase + delta * 0.1, 1.0)
	mmi.multimesh.set_instance_custom_data(0, Color(_phase, 0.0, tuck, flap))


var _stoop_time := 1.0


func _go(s: String, t: float) -> void:
	state = s
	state_t = t


## Heading that keeps the bird on its thermal circle.
func _circle_dir(p: Vector3, r: float) -> Vector3:
	var to_c := Vector3(center.x - p.x, 0, center.z - p.z)
	var d := maxf(to_c.length(), 0.01)
	var inward := to_c / d
	var tangent := inward.cross(Vector3.UP) * circle_dir
	return (tangent + inward * clampf((d - r) / r * 1.5, -1.0, 1.0)).normalized()


func _update_wing(delta: float, p: Vector3, dp: Vector3, dv: Vector3, dist: float) -> void:
	if not (state in ["soar", "glide"]):
		on_wing = maxf(on_wing - delta * 2.0, 0.0)
		return
	var bh := Vector3(vel.x, 0, vel.z)
	var dh := Vector3(dv.x, 0, dv.z)
	var aligned := bh.length() > 0.5 and dh.length() > 2.0 and bh.normalized().dot(dh.normalized()) > WING_ALIGN
	if dist < WING_RANGE and aligned:
		on_wing = minf(on_wing + delta, cfg["wing_s"] + 1.0)
	else:
		on_wing = maxf(on_wing - delta * 1.5, 0.0)
	var id := "eagle_wing" if species == "eagle" else "osprey_wing"
	var bird := "bald eagle" if species == "eagle" else "osprey"
	if on_wing > 0.3 and not rewarded:
		manager.activity(id, "On the %s's wing - match its circles" % bird, on_wing / cfg["wing_s"], self)
		manager.intro(id, "You're riding the %s's thermal! Stay close and turn with it." % bird)
	elif on_wing <= 0.0:
		manager.end_activity(id, self)
	if on_wing >= cfg["wing_s"] and not rewarded:
		rewarded = true
		manager.end_activity(id, self)
		var title := "Wingmate of a bald eagle!" if species == "eagle" else "Wingmate of an osprey!"
		manager.guide.complete(id, title, true)
		call_snd.play()


func _new_thermal(p: Vector3) -> void:
	thermal_t = randf_range(40.0, 70.0)
	var c = manager.raptor_center(species, Vector2(center.x, center.z), 70.0, 150.0)
	if c == null:
		_retarget_tries += 1
		thermal_t = 8.0 if _retarget_tries < 6 else thermal_t
		return
	_retarget_tries = 0
	center = Vector3(c.x, 0, c.y)
	var h := TQ.surface_height(c.x, c.y)
	alt = (h if not is_nan(h) else ground_h) + randf_range(cfg["alt_min"], cfg["alt_max"] - 4.0)
	circle_dir = [-1.0, 1.0].pick_random()
	_go("glide", 40.0)


func _splash() -> void:
	_go("splash", 0.6)
	if splash_fx:
		splash_fx.global_position = Vector3(_dive_to.x, TQ.WATER_Y + 0.05, _dive_to.z)
		splash_fx.restart()
		splash_snd.global_position = splash_fx.global_position
		splash_snd.play()
	if fish:
		fish.visible = true
		_fish_t = 25.0
	if manager.drone_ok() and not caught_view:
		var d: float = manager.drone.global_position.distance_to(_dive_to)
		if d < CATCH_VIEW:
			caught_view = true
			manager.slow_mo(1.8, 0.35)
			manager.guide.complete("osprey_catch", "Osprey catch! Right in front of you.", true)
