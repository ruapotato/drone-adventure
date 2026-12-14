extends "res://features/bosses/boss_base.gd"
## SKY HOG ONE: the sheriff's helicopter, taken off its pad by an alien probe
## clamped to the searchlight. NOBODY IS ABOARD (owner: no human in a machine
## the player shoots at): Deputy "Skids" Malloy watches from the ground and is
## on the radio throughout, on the pilot's side. The story sends the pilot to
## investigate the report.
## Nobody shoots a helicopter down in this valley. You take away the three
## things it needs to catch you, one at a time:
##   1 SEARCHLIGHT   It hunts you with the beam; hold you in it and the beam
##                   flashes red, then a net drops. Shoot the lamp out (paint
##                   on the windscreen blinds it, a shock pulse blacks it out).
##   2 NET LAUNCHER  Blind, it closes in and fires on a rhythm. The belly
##                   hatch stays open for a few seconds after every shot:
##                   dodge sideways, then shoot the launcher.
##   3 FUEL          No light, no nets: it tries to sit on you with its
##                   downwash. Keep moving (a chopper at full throttle drinks
##                   fuel) and shoot the fuel cap on the tail to make it leak.
## Out of fuel it flies itself back to the sheriff's office, sets down and
## stays there (chopper/parked.gd), and the probe's core drops out of it: a
## glowing green pickup on the ground. Flying into it is what wins the fight
## and unlocks the Shock Pulse (owner: "it should be a pickup"). The model is features/wanted/helicopter.gd's, with
## its own brain switched off.

const WantedHeli = preload("res://features/wanted/helicopter.gd")

const LAMP_HP := 32.0
const LAUNCHER_HP := 44.0
const CAP_HP := 12.0
const FUEL := 100.0
const BEAM_HALF := 9.0             # degrees
const SPOT_TIME := 2.6             # seconds in the beam before the tell
const TELL := 1.4
const NET_SPEED := 12.0
const NET_COST := 11.0
const HATCH_OPEN := 5.5
const VOLLEY_GAP := 7.0
const WASH_COST := 4.0             # power per second under the rotor
## Playtest: "unable to do any damage whatsoever". Every hit on the machine
## now counts: full on the glowing weak point, a share anywhere else, and a
## share on the launcher while its hatch is shut.
const HULL_SHARE := 1.0            # owner: "the helicopter should be able to take damage anywhere"
const SHUT_SHARE := 1.0
const CELL_EVERY := 16.0           # a power cell drifts in this often, all fight long

const BARKS := {
	"start": "Skids: It has you on the lamp, little buddy. Nothing personal. I'm not even in it.",
	"net": "Skids: Net away! That wasn't me! Dodge!",
	"lamp": "Skids: You shot it off my LAMP! Do you know what a bulb costs the county? Worth it!",
	"paint": "Skids: Somebody painted my windscreen! Good. Now it can't see.",
	"shock": "Skids: Whoa! It just went dark. And now my radio's playing polka.",
	"launcher": "Skids: The launcher's jammed. Now it's angry. It's going to try to sit on you!",
	"cap": "Skids: It's leaking fuel! Keep doing that!",
	"low": "Skids: Dispatch, it is on fumes. Repeat, FUMES. I have never been so happy.",
	"core": "Skids: Something green just fell out of my helicopter. Finders keepers, pilot.",
}

var heli: Node3D
var lamp: StaticBody3D
var launcher: StaticBody3D
var cap: StaticBody3D
var screen: StaticBody3D
var launcher_mat: StandardMaterial3D
var vel := Vector3.ZERO
var orbit := 0.0
var aim := Vector3.ZERO
var in_beam := 0.0
var tell := 0.0
var blind := 0.0
var hatch := 0.0
var volley := 2.5
var fuel := FUEL
var leaking := false
var outro := 9.0
var _low_said := false
var _land_y := 0.0
var _paint: MeshInstance3D
var _ground := 0.0
var nets_fired := 0
var _cell_t := 10.0
var _armour_said := 0.0
var _from_hull := false
var _core: Node3D = null           # the probe core pickup (after the fuel runs out)
var _core_rest := 0.0
var _core_t := 0.0
var _park := Vector3.ZERO
const CORE_REACH := 2.6
const PARK_YAW := 0.6              # as chopper/parked.gd stands it


func begin() -> void:
	phases = 3
	leash = 200.0
	bar_label = "SKY HOG ONE"
	_ground = ground_y(origin.x, origin.z, origin.y - 24.0)
	heli = Node3D.new()
	heli.set_script(WantedHeli)
	add_child(heli)
	heli.set_physics_process(false)        # we fly it
	heli.top_level = true
	var cam = get_viewport().get_camera_3d()
	var away = Vector3(90, 30, 0)
	if cam:
		away = cam.global_transform.basis.z * 110.0 + Vector3(0, 30, 0)
	heli.global_position = origin + away
	var old = heli.get_node_or_null("airsoft_hitbox")
	if old:
		old.collision_layer = 0
	Hit.make(self, heli, box_shape(Vector3(2.0, 2.2, 5.0)), Transform3D.IDENTITY, "hull")
	# Weak points are big and bright: they are shot at from below, on the
	# move, with a gun that blooms.
	lamp = Hit.make(self, heli, sphere_shape(1.5), Transform3D(Basis(), Vector3(0, -1.9, -1.6)), "lamp", LAMP_HP)
	lamp.shockable()
	ball(lamp, 0.75, Vector3.ZERO, mat(Color(1.0, 0.95, 0.7), 5.0))
	# What is flying the helicopter: an alien probe clamped round the lamp
	# (a glowing green collar and three claws). It goes when the lamp does.
	var probe_mat = mat(Color(0.3, 1.0, 0.45), 4.0)
	torus(lamp, 0.78, 1.02, Vector3(0, 0.15, 0), probe_mat)
	for k in 3:
		var ang = TAU * k / 3.0
		box(lamp, Vector3(0.16, 0.9, 0.16), Vector3(cos(ang) * 0.9, 0.55, sin(ang) * 0.9), probe_mat, Vector3(sin(ang) * 25.0, 0, -cos(ang) * 25.0))
	ball(lamp, 0.3, Vector3(0, 1.0, 0), probe_mat)
	launcher = Hit.make(self, heli, sphere_shape(1.5), Transform3D(Basis(), Vector3(0, -2.0, 0.9)), "launcher", LAUNCHER_HP)
	launcher_mat = mat(Color(0.25, 0.25, 0.28))
	cyl(launcher, 0.7, 0.85, 0.9, Vector3.ZERO, launcher_mat)
	cap = Hit.make(self, heli, sphere_shape(1.3), Transform3D(Basis(), Vector3(0, 0.35, 4.2)), "cap", CAP_HP)
	ball(cap, 0.6, Vector3.ZERO, mat(Color(0.95, 0.75, 0.1), 2.5))
	sign3d(cap, "FUEL", Vector3(0, 0.6, 0), 0.006, Color(1.0, 0.85, 0.2), true)
	screen = Hit.make(self, heli, sphere_shape(0.9), Transform3D(Basis(), Vector3(0, 0.15, -1.75)), "screen")
	_paint = ball(screen, 0.88, Vector3.ZERO, mat(Color(1.0, 0.3, 0.7), 0.3))
	_paint.visible = false
	aim = dpos()
	hint = "The probe on its searchlight is doing the flying. Stay out of the beam and shoot it anywhere: the lamp under its nose takes double. A roof is cover."
	get_tree().call_group("wanted", "clear_heat", "")


func target() -> Vector3:
	if not is_instance_valid(heli):
		return origin
	if _core != null and is_instance_valid(_core):
		return _core.global_position
	match phase:
		1:
			return lamp.global_position
		2:
			return launcher.global_position
	return cap.global_position


func _src() -> Vector3:
	return heli.global_transform * Vector3(0, -1.6, -1.6)


func tick(delta: float) -> void:
	var dp = dpos()
	if _core != null:
		_core_tick(delta, dp)
		return
	_cell_t -= delta
	if _cell_t <= 0.0:
		_cell_t = CELL_EVERY
		drop_cell(dp + Vector3(randf_range(-5.0, 5.0), 3.0, randf_range(-5.0, 5.0)))
	blind = maxf(blind - delta, 0.0)
	_paint.visible = blind > 0.0 and _paint.visible
	# --- Flying.
	orbit += delta * (0.22 if phase < 3 else 0.0)
	var want: Vector3
	match phase:
		1:
			want = Vector3(dp.x, 0, dp.z) + Vector3(cos(orbit), 0, sin(orbit)) * 15.0
			want.y = maxf(_ground + 12.0, dp.y + 6.0)
		2:
			want = Vector3(dp.x, 0, dp.z) + Vector3(cos(orbit * 1.3), 0, sin(orbit * 1.3)) * 12.0
			want.y = maxf(_ground + 10.0, dp.y + 5.0)
		_:
			want = Vector3(dp.x, maxf(_ground + 10.0, dp.y + 7.0), dp.z)       # right on top of you
	if blind > 0.0:
		want = heli.global_position
	var speed = 9.0 if phase < 3 else 8.0
	vel = vel.move_toward((want - heli.global_position).limit_length(speed), 7.0 * delta)
	heli.global_position += vel * delta
	var fwd = Vector3(vel.x, 0, vel.z)
	if fwd.length() > 1.0:
		var b = Basis.looking_at(fwd.normalized(), Vector3.UP)
		heli.global_basis = heli.global_basis.slerp(b, 1.0 - exp(-delta * 2.0)).orthonormalized()
	call = ""
	match phase:
		1:
			_searchlight(delta, dp)
		2:
			_volleys(delta, dp)
		3:
			_fuel(delta, dp)
	_beam_visual()
	var done = 0.0
	match phase:
		1:
			done = 0.3 * (1.0 - lamp.hp / LAMP_HP)
		2:
			done = 0.3 + 0.35 * (1.0 - launcher.hp / LAUNCHER_HP)
		3:
			done = 0.65 + 0.35 * (1.0 - fuel / FUEL)
	progress = 1.0 - done


# --- Phase 1 ------------------------------------------------------------------------

func _searchlight(delta: float, dp: Vector3) -> void:
	var src = _src()
	var goal = dp
	if blind > 0.0:
		goal = origin + Vector3(sin(time * 1.3) * 14.0, -20.0, cos(time * 0.9) * 14.0)
	aim = aim.move_toward(goal, (8.0 if blind <= 0.0 else 14.0) * delta)
	var ang = rad_to_deg((dp - src).angle_to(aim - src))
	var spotted = blind <= 0.0 and ang < BEAM_HALF and src.distance_to(dp) < 80.0 and sees_drone(src)
	if tell > 0.0:
		tell -= delta
		call = "RED BEAM: NET DROP! Break sideways!"
		if tell <= 0.0:
			# Still in the light when the flash ends: it drops on you. Slipped
			# out of the beam: it drops where the beam is pointing.
			_fire_net(src, dp + drone.linear_velocity * 0.3 if spotted else aim)
			in_beam = 0.0
		return
	in_beam = in_beam + delta if spotted else maxf(in_beam - delta * 2.0, 0.0)
	if spotted:
		call = "In the beam! Get out of the light."
	if in_beam > SPOT_TIME:
		tell = TELL
		Sfx.play3d(self, "beep", src, 0.0, 0.9, 120.0)


func _fire_net(from: Vector3, at: Vector3) -> void:
	nets_fired += 1
	var n = Node3D.new()
	var m = mat(Color(0.95, 0.95, 0.85), 0.4, 0.0, 0.55)
	torus(n, 0.9, 1.1, Vector3.ZERO, m)
	box(n, Vector3(2.0, 0.03, 0.03), Vector3.ZERO, m)
	box(n, Vector3(0.03, 0.03, 2.0), Vector3.ZERO, m)
	var dir = (at - from).normalized()
	Sfx.play3d(self, "net", from, 0.0, 1.0, 100.0)
	var p = throw(n, from, dir * NET_SPEED, 0.0, 1.5, 6.0, func(_at):
		hurt_drone(NET_COST, Vector3(0, -3.0, 0), "Netted! Your props chew through it, but that cost power."))
	p.floor = _ground + 0.3
	if nets_fired == 1:
		mgr.toast(BARKS.net, 3.0)


# --- Phase 2 ------------------------------------------------------------------------

func _volleys(delta: float, dp: Vector3) -> void:
	hatch = maxf(hatch - delta, 0.0)
	launcher_mat.albedo_color = Color(1.0, 0.5, 0.1) if hatch > 0.0 else Color(0.25, 0.25, 0.28)
	launcher_mat.emission_enabled = hatch > 0.0
	launcher_mat.emission = Color(1.0, 0.5, 0.1)
	launcher_mat.emission_energy_multiplier = 3.0
	if hatch > 0.0:
		call = "Hatch open: shoot the launcher!  %.1f" % hatch
	if tell > 0.0:
		tell -= delta
		call = "NET INCOMING! Break sideways!"
		if tell <= 0.0:
			_fire_net(launcher.global_position, dp + drone.linear_velocity * 0.25)
			hatch = HATCH_OPEN
		return
	volley -= delta
	if volley <= 0.0 and blind <= 0.0:
		volley = VOLLEY_GAP
		tell = TELL + 0.1
		Sfx.play3d(self, "beep", launcher.global_position, 0.0, 0.9, 120.0)


# --- Phase 3 ------------------------------------------------------------------------

func _fuel(delta: float, dp: Vector3) -> void:
	var chasing = vel.length() > 5.0
	fuel -= delta * (0.7 + (1.7 if chasing else 0.0) + (1.2 if leaking else 0.0))
	var rel = dp - heli.global_position
	var flat = Vector2(rel.x, rel.z).length()
	if flat < 6.0 and rel.y < -0.5 and rel.y > -22.0 and sees_drone(heli.global_position + Vector3(0, -2.5, 0)):
		call = "DOWNWASH! Get out from under it!"
		drone.apply_central_force(Vector3(0, -1.6, 0) * (1.0 - flat / 6.0))
		drone.draw_power(WASH_COST * delta * (1.0 - flat / 6.0))
	elif chasing:
		call = "It is burning fuel chasing you. Keep moving!"
	hint = "Fuel %d%%. Keep it chasing you and keep shooting: the yellow fuel cap on its tail drains it fastest." % int(maxf(fuel, 0.0))
	if fuel < 30.0 and not _low_said:
		_low_said = true
		mgr.toast(BARKS.low, 3.0)
	if fuel <= 0.0:
		_land()


## Out of fuel. The helicopter takes itself home and the probe's core drops
## out of it; the fight is won when the pilot flies into the core.
func _land() -> void:
	_park = Vector3(origin.x + 8.0, 0.0, origin.z + 10.0)
	_land_y = ground_y(_park.x, _park.z, _ground) + 1.4
	heli.get("spot").visible = false
	heli.get("cone").visible = false
	for part in [lamp, launcher, cap, screen]:
		if is_instance_valid(part):
			part.set_on(false)
	call = ""
	progress = 0.0
	leash = 400.0
	_drop_core()


func _drop_core() -> void:
	var from: Vector3 = heli.global_position + Vector3(0, -2.5, 0)
	# Where it comes to rest: whatever is under the helicopter (a roof counts).
	_core_rest = ground_y(from.x, from.z, _ground) + 0.9
	var q = PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -120.0, 0), 1)
	q.exclude = [drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		_core_rest = maxf(_core_rest, hit.position.y + 0.9)
	_core = Node3D.new()
	add_child(_core)
	_core.top_level = true
	_core.global_position = from
	var glow = mat(Color(0.3, 1.0, 0.45), 5.0)
	ball(_core, 0.34, Vector3.ZERO, glow)
	torus(_core, 0.42, 0.56, Vector3.ZERO, glow)
	# A thin column of light over it, so it is found from across the street.
	var beam = mat(Color(0.3, 1.0, 0.45), 2.0, 0.0, 0.3)
	beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.cull_mode = BaseMaterial3D.CULL_DISABLED
	cyl(_core, 0.07, 0.16, 26.0, Vector3(0, 13.4, 0), beam)
	var l = OmniLight3D.new()
	l.light_color = Color(0.3, 1.0, 0.45)
	l.light_energy = 3.0
	l.omni_range = 9.0
	_core.add_child(l)
	sign3d(_core, "PROBE CORE\n(your shock bolts)", Vector3(0, 1.0, 0), 0.006, Color(0.6, 1.0, 0.7), true)
	hint = "The probe's core fell out of the helicopter and is glowing green just below. That core IS the shock bolts: fly into it to take it."
	mgr.banner("SKY HOG ONE IS OUT OF FUEL", "The probe's core dropped out - that is where your shock bolts come from. Fly into the green glow.")
	mgr.toast(BARKS.core, 3.5)
	Sfx.play3d(self, "beep", from, 0.0, 1.4, 120.0)


func _core_tick(delta: float, dp: Vector3) -> void:
	_core_t += delta
	var p = _core.global_position
	p.y = maxf(p.y - 9.0 * delta, _core_rest + sin(_core_t * 2.2) * 0.12)
	_core.global_position = p
	_core.rotation.y += delta * 2.4
	call = "GRAB THE PROBE CORE"
	progress = 0.0
	# Only once it has come to rest: the helicopter is right over the pilot
	# when it runs dry, and a core that fell through the drone on its way
	# down was taken before anybody saw it.
	if p.y <= _core_rest + 0.3 and dp.distance_to(p) < CORE_REACH:
		_take_core()


func _take_core() -> void:
	burst(_core.global_position, Color(0.4, 1.0, 0.5), 14, 5.0)
	mgr.toast("You have the probe core. Gus can wire it into shock bolts - in fact he already has.", 4.0)
	_core.queue_free()
	_core = null
	# Stay around until the helicopter is down, so it is never seen to vanish
	# out of the air and reappear parked.
	var hp = heli.global_position
	# Flies level home at 14 m/s, holding 16 m over the pad, then comes down at
	# 4 m/s: the climb and the settling turn are the + 7.
	outro = clampf(Vector2(hp.x - _park.x, hp.z - _park.z).length() / 14.0 + (absf(hp.y - _land_y) + 16.0) / 4.0 + 7.0, 10.0, 40.0)
	win()


## Shot down or flown off with the core still lying there: the helicopter is
## beaten all the same and the core is handed over (no second fight for it),
## but the pilot is told where it came from rather than finding the shock
## bolts in their loadout with no idea who left them.
func fail(reason: String) -> void:
	if _core != null:
		burst(_core.global_position, Color(0.4, 1.0, 0.5), 14, 5.0)
		_core.queue_free()
		_core = null
		outro = 0.5
		mgr.toast("The probe core was lying in the street, so you took it with you. That is your shock bolts.", 4.5)
		win()
		return
	super.fail(reason)


## Once the fuel is gone it flies level back to the office, turns the way it
## will stand, and comes straight down: no sliding through the roofs.
func _process(delta: float) -> void:
	if not is_instance_valid(heli) or _land_y == 0.0:
		return
	var p = heli.global_position
	var flat = Vector2(_park.x - p.x, _park.z - p.z)
	if flat.length() > 0.3:
		var step = flat.limit_length(14.0 * delta)
		p.x += step.x
		p.z += step.y
		p.y = move_toward(p.y, maxf(p.y, _land_y + 16.0), 5.0 * delta)
		if flat.length() > 6.0:
			var b = Basis.looking_at(Vector3(flat.x, 0, flat.y).normalized(), Vector3.UP)
			heli.global_basis = heli.global_basis.slerp(b, 1.0 - exp(-delta * 3.0)).orthonormalized()
	else:
		p.x = _park.x
		p.z = _park.z
		p.y = move_toward(p.y, _land_y, 4.0 * delta)
		heli.global_basis = heli.global_basis.orthonormalized().slerp(Basis(Vector3.UP, PARK_YAW), 1.0 - exp(-delta * 2.0)).orthonormalized()
	heli.global_position = p
	if absf(p.y - _land_y) < 0.05 and flat.length() <= 0.3:
		heli.set_process(false)       # rotors stop
		var a = heli.get("audio")
		if a:
			a.stop()


func _beam_visual() -> void:
	var spot: SpotLight3D = heli.get("spot")
	var cone: MeshInstance3D = heli.get("cone")
	var on = phase == 1 and lamp.hp > 0.0
	spot.visible = on
	cone.visible = on
	if not on:
		return
	var src = _src()
	var dir = (aim - src).normalized()
	if dir.length() < 0.5:
		dir = Vector3.DOWN
	var red = tell > 0.0 and fmod(tell, 0.2) < 0.1
	var up = Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	spot.global_transform = Transform3D(Basis.looking_at(dir, up), src)
	spot.spot_angle = BEAM_HALF
	spot.light_color = Color(1.0, 0.3, 0.25) if red else Color(1.0, 0.97, 0.88)
	var cc = Color(1.0, 0.3, 0.25, 0.07) if red else Color(1.0, 0.95, 0.8, 0.05)
	heli.get("cone_shader_mat").set_shader_parameter("tint", cc)
	var blen = 60.0
	var x = dir.cross(Vector3.UP)
	x = x.normalized() if x.length() > 0.01 else Vector3.RIGHT
	var z = x.cross(dir).normalized()
	cone.global_transform = Transform3D(Basis(x * blen, -dir * blen, z * blen), src + dir * blen * 0.5)


# --- Getting hit --------------------------------------------------------------------

func on_part_hit(part, amount: float) -> void:
	if over:
		return
	# Anywhere on the machine counts in full; the glowing weak point of the
	# phase counts double.
	var kind: String = part.part_kind
	if not _from_hull and kind in ["lamp", "launcher", "cap"]:
		# A weak point that is not this phase's (the launcher hangs under the
		# belly and soaks up half of what is shot from below in phase 1) is
		# just more hull: the hit still counts.
		if kind != ["lamp", "launcher", "cap"][clampi(phase, 1, 3) - 1]:
			kind = "hull"
		else:
			amount *= 2.0
	match kind:
		"lamp":
			if phase != 1:
				return
			part.hp -= amount
			burst(part.global_position, Color(1.0, 0.95, 0.6), 8, 4.0)
			if part.hp <= 0.0:
				part.hp = 0.0
				part.visible = false
				part.set_on(false)
				mgr.toast(BARKS.lamp, 3.5)
				drop_cell(dpos() + Vector3(0, 2.0, 0))
				tell = 0.0
				set_phase(2, "Probe off, lamp out! But the autopilot is still its: it fires nets blind. The hatch stays open after each shot.")
				hint = "Dodge the net (break sideways on the beep) and keep shooting: the launcher under its belly takes double."
		"launcher":
			if phase != 2:
				return
			if hatch <= 0.0:
				amount *= SHUT_SHARE       # hatch shut: it still counts, just less
				Sfx.play3d(self, "tonk", part.global_position, -6.0, 1.8, 80.0)
			part.hp -= amount
			burst(part.global_position, Color(1.0, 0.6, 0.2), 8, 4.0)
			if part.hp <= 0.0:
				part.hp = 0.0
				part.set_on(false)
				hatch = 0.0
				mgr.toast(BARKS.launcher, 3.5)
				drop_cell(dpos() + Vector3(0, 2.0, 0))
				set_phase(3, "No lamp, no nets. It will try to sit on you. Make it burn its fuel!")
		"cap":
			if phase != 3:
				Sfx.play3d(self, "tonk", part.global_position, -6.0, 1.8, 80.0)
				return
			fuel -= amount * 2.0
			part.hp -= amount
			burst(part.global_position, Color(1.0, 0.85, 0.2), 6, 3.0)
			if part.hp <= 0.0 and not leaking:
				leaking = true
				mgr.toast(BARKS.cap, 3.0)
		_:
			# Anywhere else on the machine: a share goes to whatever this
			# phase is about, so no hit is ever wasted.
			Sfx.play3d(self, "tonk", part.global_position, -6.0, 1.8, 80.0)
			var weak = lamp if phase == 1 else (launcher if phase == 2 else cap)
			if weak != null and is_instance_valid(weak) and part != weak:
				_armour_said -= 1.0
				if _armour_said <= 0.0:
					_armour_said = 14.0
					mgr.toast("Good hit! The glowing %s takes double." % ["lamp under its nose", "launcher under its belly", "fuel cap on its tail"][phase - 1], 3.0)
				_from_hull = true
				on_part_hit(weak, amount * HULL_SHARE)
				_from_hull = false


func on_part_paint(_part, _point: Vector3, color: Color) -> void:
	# Anywhere on the machine: a lobbed paintball that lands on the launcher
	# or the lamp (both hang under the hull) used to do nothing at all.
	if over:
		return
	blind = 8.0
	_paint.visible = true
	_paint.material_override = mat(color, 0.3)
	in_beam = 0.0
	tell = 0.0
	hatch = maxf(hatch, 5.0) if phase == 2 else hatch
	mgr.toast(BARKS.paint, 3.0)


func on_part_shock(_part, _strength: float) -> void:
	if over:
		return
	blind = maxf(blind, 5.0)
	in_beam = 0.0
	tell = 0.0
	if phase == 2:
		hatch = 5.0
	mgr.toast(BARKS.shock, 3.0)
