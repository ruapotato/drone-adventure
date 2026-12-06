extends Node3D
## The sheriff's interceptor: a 5-inch quad (huge next to a Tiny Whoop) that
## dogfights you at 4 stars. Kinematic, cheap meshes.
##
## Cycle: chase to ~6 m (top speed just under yours, so a straight run gets
## away), then a TELL: its LEDs strobe white, it beeps faster for WINDUP
## seconds and hangs still, then either a dash through where you were (a bump:
## knocked aside, a little battery, no crash damage) or, every other time, a
## net shot. Shoot it HP times to bring it down: it tumbles, lands, and drops
## a crystal reward. The heat stays.

const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const HP := 10
const TOP_SPEED := 9.0
const ACCEL := 9.0
const KEEP := 6.0
const WINDUP := 0.8
const DASH_SPEED := 15.0
const DASH_TIME := 0.7
const RECOVER := 1.6
const BUMP_RADIUS := 0.6
const BUMP_COST := 5.0
const SIGHT := 75.0
const REWARD := 30

## Script cost (tests / cost report): total usec spent in this class.
static var stat_usec := 0
var mgr = null
var hp := HP
var state := "chase"            # chase / windup / dash / recover / down / leave
var vel := Vector3.ZERO
var t := 0.0
var attacks := 0
var dash_dir := Vector3.ZERO
var _ground_t := 0.0
var _ground_y := -1e9
var leds: Array = []
var _led_mat_r: StandardMaterial3D
var _led_mat_b: StandardMaterial3D
var _led_mat_w: StandardMaterial3D
var props: Array = []
var whine: AudioStreamPlayer3D
var _beep_t := 0.0
var _age := 0.0
var landed := false


func _ready() -> void:
	var dark = StandardMaterial3D.new()
	dark.albedo_color = Color(0.13, 0.14, 0.16)
	dark.roughness = 0.5
	var green = StandardMaterial3D.new()
	green.albedo_color = Color("#2f5a3d")
	var body = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = Vector3(0.22, 0.09, 0.42)
	body.mesh = bm
	body.material_override = green
	add_child(body)
	for k in 4:
		var a = PI * 0.25 + k * PI * 0.5
		var arm = MeshInstance3D.new()
		var am = BoxMesh.new()
		am.size = Vector3(0.05, 0.025, 0.36)
		arm.mesh = am
		arm.material_override = dark
		arm.position = Vector3(sin(a), 0, cos(a)) * 0.17
		arm.rotation.y = a
		add_child(arm)
		var disc = MeshInstance3D.new()
		var dm = CylinderMesh.new()
		dm.top_radius = 0.13
		dm.bottom_radius = 0.13
		dm.height = 0.006
		dm.radial_segments = 12
		disc.mesh = dm
		var pm = StandardMaterial3D.new()
		pm.albedo_color = Color(0.7, 0.75, 0.8, 0.35)
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		disc.material_override = pm
		disc.position = Vector3(sin(a), 0.05, cos(a)) * 0.34 + Vector3(0, 0.05, 0)
		add_child(disc)
		props.append(disc)
	_led_mat_r = _lamp(Color(1, 0.1, 0.1))
	_led_mat_b = _lamp(Color(0.2, 0.4, 1))
	_led_mat_w = _lamp(Color(1, 1, 1))
	for k in 2:
		var l = MeshInstance3D.new()
		var lm = BoxMesh.new()
		lm.size = Vector3(0.09, 0.03, 0.05)
		l.mesh = lm
		l.position = Vector3(-0.06 + k * 0.12, 0.06, 0.2)
		l.material_override = _led_mat_r if k == 0 else _led_mat_b
		add_child(l)
		leds.append(l)
	var lab = Label3D.new()
	lab.text = "SHERIFF"
	lab.pixel_size = 0.0015
	lab.font_size = 48
	lab.position = Vector3(0, 0.047, 0)
	lab.rotation = Vector3(-PI * 0.5, 0, 0)
	add_child(lab)
	var box = BoxShape3D.new()
	box.size = Vector3(0.75, 0.25, 0.75)
	AirsoftBody.make(self, box, Transform3D.IDENTITY, func(p, f, _s): _on_hit(p, f), "interceptor")
	whine = AudioStreamPlayer3D.new()
	whine.stream = Sfx.stream("whine")
	whine.bus = &"SFX"
	whine.volume_db = -6.0
	whine.max_distance = 90.0
	whine.unit_size = 8.0
	add_child(whine)
	whine.play()


static func _lamp(c: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 5.0
	return m


func eye() -> Vector3:
	return global_position


func can_see(target: Vector3) -> bool:
	return state != "down" and global_position.distance_to(target) < SIGHT and mgr.los(global_position, target)


func _physics_process(delta: float) -> void:
	var _t0 = Time.get_ticks_usec()
	_inner_tick(delta)
	stat_usec += Time.get_ticks_usec() - _t0


func _inner_tick(delta: float) -> void:
	_age += delta
	t += delta
	for k in props.size():
		props[k].rotate_y(delta * 60.0 * (1 if k % 2 == 0 else -1))
	if state == "down":
		_fall(delta)
		return
	if mgr == null or not is_instance_valid(mgr.drone):
		return
	var dp: Vector3 = mgr.drone.global_position
	var to = dp - global_position
	var dist = to.length()
	var flash = fmod(t * (16.0 if state == "windup" else 3.0), 1.0) < 0.5
	leds[0].material_override = _led_mat_w if state == "windup" and flash else _led_mat_r
	leds[1].material_override = _led_mat_w if state == "windup" and not flash else _led_mat_b
	leds[0].visible = state == "windup" or flash
	leds[1].visible = state == "windup" or not flash
	match state:
		"leave":
			vel = vel.lerp(Vector3(0, 8, 0) - to.normalized() * 6.0, 1.0 - exp(-delta * 2.0))
			if _age > 600.0 or t > 6.0:
				queue_free()
		"chase":
			var want = dp - to.normalized() * KEEP + Vector3(0, 1.0, 0)
			var dv = (want - global_position)
			var desired = dv.limit_length(TOP_SPEED) if dv.length() > 0.5 else Vector3.ZERO
			vel = vel.move_toward(desired, ACCEL * delta)
			if dist < KEEP + 2.5 and t > 1.2 and mgr.los(global_position, dp) and mgr.can_capture():
				state = "windup"
				t = 0.0
				_beep_t = 0.0
				mgr.warn_net(global_position, "INTERCEPTOR!")
		"windup":
			vel = vel.move_toward(Vector3.ZERO, ACCEL * 2.0 * delta)
			_beep_t -= delta
			if _beep_t <= 0.0:
				_beep_t = lerpf(0.25, 0.08, t / WINDUP)
				Sfx.play3d(self, "beep", global_position, -4.0, 1.3, 50.0)
			if t >= WINDUP:
				attacks += 1
				t = 0.0
				if attacks % 2 == 0:
					mgr.fire_net(global_position, dp, self)
					state = "recover"
				else:
					dash_dir = to.normalized()
					state = "dash"
		"dash":
			vel = dash_dir * DASH_SPEED
			if dist < BUMP_RADIUS:
				mgr.bump_drone(dash_dir, BUMP_COST, "Bumped by the interceptor!")
				state = "recover"
				t = 0.0
			elif t > DASH_TIME:
				state = "recover"
				t = 0.0
		"recover":
			vel = vel.move_toward(Vector3.ZERO, ACCEL * delta)
			if t > RECOVER:
				state = "chase"
				t = 0.0
	_avoid(delta)
	global_position += vel * delta
	if vel.length() > 0.3:
		var f = Vector3(vel.x, 0, vel.z)
		var face = to if f.length() < 0.5 or state == "windup" else f
		face.y = 0.0
		if face.length() > 0.1:
			var tilt = clampf(vel.length() / 12.0, 0.0, 0.5)
			var b = Basis.looking_at(-face.normalized(), Vector3.UP)
			global_basis = b.rotated(b.x, -tilt)


# Stay above the ground and out of walls (one ray down every 0.3 s, one ahead).
func _avoid(delta: float) -> void:
	_ground_t -= delta
	var space = get_world_3d().direct_space_state
	if _ground_t <= 0.0:
		_ground_t = 0.3
		var q = PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 2, 0), global_position - Vector3(0, 60, 0), 1)
		if is_instance_valid(mgr.drone):
			q.exclude = [mgr.drone.get_rid()]
		var hit = space.intersect_ray(q)
		_ground_y = hit.position.y if not hit.is_empty() else -1e9
	if global_position.y < _ground_y + 1.2:
		global_position.y = lerpf(global_position.y, _ground_y + 1.2, 1.0 - exp(-delta * 8.0))
		vel.y = maxf(vel.y, 0.0)
	if vel.length() > 1.0:
		var q2 = PhysicsRayQueryParameters3D.create(global_position, global_position + vel.normalized() * maxf(vel.length() * 0.4, 1.0), 1)
		if is_instance_valid(mgr.drone):
			q2.exclude = [mgr.drone.get_rid()]
		if not space.intersect_ray(q2).is_empty():
			vel = vel.slide(Vector3.UP) * 0.3 + Vector3(0, 4.0, 0)
			if state == "dash":
				state = "recover"
				t = 0.0


func _on_hit(point: Vector3, from_pos: Vector3) -> void:
	if state == "down":
		return
	hp -= 1
	Sfx.play3d(self, "tonk", point, -4.0, 1.5, 60.0)
	if mgr:
		mgr.report_mischief("interceptor_hit", point, {"from": from_pos})
	if hp <= 0:
		state = "down"
		t = 0.0
		vel = Vector3(randf_range(-1, 1), 1.5, randf_range(-1, 1))
		whine.stop()
		Sfx.play3d(self, "spark", global_position, 2.0, 0.8, 80.0)
		if mgr:
			mgr.on_interceptor_down(self)


func _fall(delta: float) -> void:
	vel.y -= 9.8 * delta
	var to = global_position + vel * delta
	var q = PhysicsRayQueryParameters3D.create(global_position, to - Vector3(0, 0.15, 0), 1)
	if is_instance_valid(mgr.drone):
		q.exclude = [mgr.drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q) if t < 8.0 else {}
	if not hit.is_empty() or t >= 8.0:
		if not landed:
			landed = true
			if not hit.is_empty():
				global_position = hit.position + Vector3(0, 0.12, 0)
			if mgr and mgr.world and mgr.world.has_method("add_crystal_to_world"):
				mgr.world.add_crystal_to_world(REWARD, global_position + Vector3(0, 0.8, 0))
			Sfx.play3d(self, "tonk", global_position, 0.0, 0.7, 60.0)
		vel = Vector3.ZERO
		if t > 6.0:
			queue_free()
		return
	global_position = to
	rotate_object_local(Vector3(1, 0.3, 0.2).normalized(), delta * 9.0)


func leave() -> void:
	if state != "down":
		state = "leave"
		t = 0.0


func status() -> Dictionary:
	return {"kind": "interceptor", "state": state, "position": global_position, "hp": hp}
