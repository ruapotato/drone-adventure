extends Node
## The laser gun: a continuous hitscan beam while fire is held.
##
## Against the default gun (6 rounds a second, 7.2 damage a second, spread
## that blooms, a kick on every round) the laser is the precision tool: no
## spread, no recoil, no travel time, more damage per second for the same
## power, and it bores a narrow tunnel instead of blasting craters. It pays
## for that with a shorter reach and a beam that needs a moment on target.
##
## Created by gun.gd. Tuning is here; the power cost follows drone.fire_cost
## so perks that cheapen firing (Focusing Lens) apply.

const Bullet = preload("res://bullet.gd")
const HiveDig = preload("res://features/hive/hive_dig.gd")
const ImpactFx = preload("res://features/combat/impact_fx.gd")

const RANGE := 110.0
const DPS := 11.0                  # the gun does 7.2
const POWER_PER_FIRE_COST := 3.0   # power a second = drone.fire_cost * this (9 at the stock cost, as the gun at full auto)
const TICK := 0.2                  # airsoft hits, hit marker, wanted reports
const DIG_TICK := 0.1
const DIG_RADIUS := 0.75
const ASSIST_RADIUS := 0.16        # small targets a hair off the beam still count
const MUZZLE := Vector3(0.0, -0.03, -0.06)

var gun
var drone: RigidBody3D
var camera: Camera3D
var firing := false
var tick_t := 0.0
var dig_t := 0.0
var fx_t := 0.0
var end_point := Vector3.ZERO
var end_hit := false
var beam: MeshInstance3D
var core: MeshInstance3D
var glow: OmniLight3D
var hum: AudioStreamPlayer
var _sphere := SphereShape3D.new()


func setup(g, d) -> void:
	gun = g
	drone = d
	camera = d.camera
	_sphere.radius = ASSIST_RADIUS
	beam = _beam_mesh(Color(1.0, 0.18, 0.3, 0.55), 5.0, 0.018)
	core = _beam_mesh(Color(1.0, 0.85, 0.9, 0.9), 9.0, 0.006)
	glow = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.3, 0.4)
	glow.omni_range = 4.0
	glow.light_energy = 0.0
	glow.shadow_enabled = false
	glow.top_level = true
	add_child(glow)
	hum = AudioStreamPlayer.new()
	hum.stream = _hum_stream()
	hum.bus = &"SFX"
	hum.volume_db = -14.0
	add_child(hum)


func _beam_mesh(c: Color, energy: float, radius: float) -> MeshInstance3D:
	var cyl = CylinderMesh.new()
	cyl.top_radius = radius
	# Tapered to a point at the drone's end: seen end-on from the FPV camera a
	# full-width beam was a blob over the crosshair, hiding what it burned.
	cyl.bottom_radius = radius * 0.12
	cyl.height = 1.0
	cyl.radial_segments = 6
	cyl.rings = 1
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi = MeshInstance3D.new()
	mi.mesh = cyl
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	mi.visible = false
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)
	return mi


## A short seamless loop: a low buzz with a thin whine on top.
static func _hum_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := rate / 2
	var data = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t = float(i) / rate
		var s = 0.45 * (fmod(t * 110.0, 1.0) * 2.0 - 1.0)      # 110 Hz saw: whole cycles in 0.5 s
		s += 0.25 * sin(TAU * 220.0 * t)
		s += 0.18 * sin(TAU * 1760.0 * t) * (0.6 + 0.4 * sin(TAU * 8.0 * t))
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 20000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


func power_per_second() -> float:
	return drone.fire_cost * POWER_PER_FIRE_COST


## Called by gun.gd every physics tick; `want` = laser selected and fire held.
func step(delta: float, want: bool) -> void:
	var on = want and "laser_gun" in drone.inventory and not drone.dead and not drone.is_paused()
	if on and not gun.has_power(power_per_second() * 0.25):
		on = false
		gun._dry()
	if not on:
		_stop()
		return
	if not firing:
		firing = true
		tick_t = 0.0        # the first tick lands at once
		dig_t = 0.0
		fx_t = 0.0
		hum.pitch_scale = 1.0
		hum.play()
		gun.shots_fired += 1
	drone.draw_power(power_per_second() * delta)
	var from = camera.global_position
	var dir = -camera.global_transform.basis.orthonormalized().z
	var to = from + dir * RANGE
	var hit = _cast(from, to)
	end_hit = not hit.is_empty()
	end_point = hit.position if end_hit else to
	tick_t -= delta
	dig_t -= delta
	fx_t -= delta
	if not end_hit:
		return
	var body = hit.collider
	if body == null or not is_instance_valid(body):
		return
	var world = drone.world
	var target = Bullet.is_target(body)
	var killed = false
	var tutorial = drone.tutorial_mode
	if body.has_method("airsoft_hit"):
		if tick_t <= 0.0:
			body.airsoft_hit(end_point, from, int(hit.get("shape", 0)))
	elif world.has_method("hurt") and target:
		world.hurt(body, DPS * delta)
		killed = Bullet._is_dead(body)
	if Bullet.is_terrain(body) and not tutorial and dig_t <= 0.0 and "dirt_vt" in world:
		dig_t = DIG_TICK
		HiveDig.dig(world, end_point + dir * 0.2, DIG_RADIUS)
	if fx_t <= 0.0:
		fx_t = 0.07
		var normal: Vector3 = hit.get("normal", -dir)
		ImpactFx.spawn(world, end_point, normal if normal.length() > 0.5 else -dir, "target" if target else "solid", dir)
	if tick_t <= 0.0 or killed:
		tick_t = TICK
		get_tree().call_group("wanted", "on_round_impact", body, end_point, drone)
		if target:
			gun._on_round_hit(body, end_point, true, killed)


func _cast(from: Vector3, to: Vector3) -> Dictionary:
	var space = drone.get_world_3d().direct_space_state
	var q = PhysicsRayQueryParameters3D.create(from, to, Bullet.RAY_MASK, gun.exclude)
	q.collide_with_areas = false
	var hit = space.intersect_ray(q)
	# A thin sweep that only counts targets, as the gun's rounds have.
	var sq = PhysicsShapeQueryParameters3D.new()
	sq.shape = _sphere
	sq.collision_mask = Bullet.RAY_MASK
	sq.collide_with_areas = false
	var reach = from.distance_to(hit.position) if not hit.is_empty() else RANGE
	sq.motion = (to - from).normalized() * reach
	var ex: Array[RID] = gun.exclude.duplicate()
	for attempt in 3:
		sq.exclude = ex
		sq.transform = Transform3D(Basis.IDENTITY, from)
		var frac = space.cast_motion(sq)
		if frac.is_empty() or frac[1] >= 1.0:
			break
		sq.transform = Transform3D(Basis.IDENTITY, from + sq.motion * frac[1])
		var info = space.get_rest_info(sq)
		if info.is_empty():
			break
		var body = instance_from_id(info.collider_id)
		if body and Bullet.is_target(body):
			return {"position": info.point, "normal": info.normal, "collider": body, "shape": info.shape}
		ex.append(info.rid)
	return hit


func _stop() -> void:
	if not firing:
		return
	firing = false
	hum.stop()
	beam.visible = false
	core.visible = false
	glow.light_energy = 0.0


## The beam is drawn every rendered frame from the camera as it is now, so it
## stays glued to the crosshair between physics ticks.
func _process(_delta: float) -> void:
	if not firing or not is_instance_valid(camera):
		return
	var cb = camera.global_transform.basis.orthonormalized()
	# (Clear of the lens in FPV; from the drone itself in third person.)
	var a = camera.global_position + cb * MUZZLE - cb.z * (0.03 if drone.view != null and drone.view.active() else 0.25)
	var b = end_point
	if not end_hit:
		b = camera.global_position - cb.z * RANGE
	var d = b - a
	var length = d.length()
	if length < 0.05:
		beam.visible = false
		core.visible = false
		return
	var up = d / length
	var side = up.cross(Vector3.UP)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	var fwd = side.cross(up).normalized()
	var flick = 1.0 + 0.25 * sin(Time.get_ticks_msec() * 0.06)
	# Wider with distance so the far end does not thin to nothing.
	var w = clampf(length / 14.0, 1.0, 6.0)
	var xf = Transform3D(Basis(side * w * flick, up * length, fwd * w * flick), a + d * 0.5)
	beam.global_transform = xf
	core.global_transform = Transform3D(Basis(side * w, up * length, fwd * w), a + d * 0.5)
	beam.visible = true
	core.visible = true
	glow.global_position = b - up * 0.15
	glow.light_energy = 2.5 * flick if end_hit else 0.0
	hum.pitch_scale = 1.08 if end_hit else 1.0
