extends Node3D
## The sheriff's helicopter (5 stars). Hovers HOVER m over the ground near
## where you were last seen, circling slowly, with:
##  - a searchlight (SpotLight3D + a soft visible cone, dramatic at night:
##    world.daylight) that sweeps the last known position; being inside the
##    beam with line of sight keeps the heat up, and after SPOT_CALL seconds
##    in it the beam flashes red (the tell) and a net drops from the belly;
##  - rotor downwash: wash_accel(p) pushes a drone below the rotor down and
##    round, applied by the wanted manager as a force. It never pushes down
##    near the ground or over / near water, and never sideways toward water
##    or into a wall;
##  - loud positional rotor audio (SFX bus).
## Kinematic, cheap meshes, no collision except its airsoft hitbox (plinks).

const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const HOVER := 26.0
const SPEED := 13.0
const ORBIT_R := 16.0
const SIGHT := 110.0
const BEAM_ANGLE := 11.0          # degrees, half angle
const BEAM_RANGE := 75.0
## The beam is a heavy, hand-steered lamp: it chases with lag and a capped
## slew, so a drone flying flat out sideways (angle-mode top speed ~10 m/s)
## outruns it in a second or two. Losing line of sight drops the lock.
const BEAM_TRACK := 7.0           # m/s: max speed of the aim point on the ground
const BEAM_TURN := 16.0           # deg/s: max angular slew of the lamp
const BEAM_ACCEL := 9.0           # m/s^2: how fast the aim point can change speed
const BEAM_LOS_DT := 0.1          # s between beam line-of-sight checks
const PILOT_SIGHT := 14.0         # m: the crew sees you without the beam only this close
const SPOT_CALL := 1.5
const TELL := 0.8
const WASH_R := 14.0
const WASH_H := 34.0
const WASH_DOWN := 6.5            # m/s^2 at the centre, right under the rotor
const WASH_SWIRL := 2.5
const WASH_OUT := 2.0
const WATER_Y := -48.0

## Script cost (tests / cost report): total usec spent in this class.
static var stat_usec := 0
var mgr = null
var vel := Vector3.ZERO
var orbit := 0.0
var rotor: Node3D
var tail_rotor: Node3D
var spot: SpotLight3D
var cone: MeshInstance3D
var cone_mat: StandardMaterial3D
var audio: AudioStreamPlayer3D
var aim := Vector3.ZERO           # world point the beam looks at
var in_beam := 0.0
var tell := 0.0
var state := "fly"                # fly / leave
var _ground_t := 0.0
var _ground_y := 0.0
var _beam_t := 0.0
var _beam_len := BEAM_RANGE
var _sweep := 0.0
var leave_t := 0.0
var spotted := false
var aim_vel := Vector3.ZERO       # m/s, the aim point's slew velocity
var _los_t := 0.0
var _los_ok := false
var cone_shader_mat: ShaderMaterial


func _ready() -> void:
	var white = StandardMaterial3D.new()
	white.albedo_color = Color(0.93, 0.93, 0.9)
	white.roughness = 0.4
	var green = StandardMaterial3D.new()
	green.albedo_color = Color("#2f5a3d")
	var dark = StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.12, 0.13)
	var glass = StandardMaterial3D.new()
	glass.albedo_color = Color(0.2, 0.3, 0.38)
	glass.metallic = 0.6
	glass.roughness = 0.1
	var body = Node3D.new()
	body.name = "body"
	add_child(body)
	var add_mesh = func(m: Mesh, mat: Material, xf: Transform3D, parent: Node3D = body) -> MeshInstance3D:
		var mi = MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.transform = xf
		parent.add_child(mi)
		return mi
	var cap = CapsuleMesh.new()
	cap.radius = 1.0
	cap.height = 4.2
	add_mesh.call(cap, white, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(1.0, 1.0, 0.85)), Vector3(0, 0, 0)))
	var stripe = BoxMesh.new()
	stripe.size = Vector3(1.75, 0.3, 3.0)
	add_mesh.call(stripe, green, Transform3D(Basis(), Vector3(0, -0.15, 0.2)))
	var bubble = SphereMesh.new()
	bubble.radius = 0.85
	bubble.height = 1.5
	add_mesh.call(bubble, glass, Transform3D(Basis(), Vector3(0, 0.15, -1.45)))
	var boom = BoxMesh.new()
	boom.size = Vector3(0.35, 0.35, 4.2)
	add_mesh.call(boom, white, Transform3D(Basis(), Vector3(0, 0.3, 3.6)))
	var fin = BoxMesh.new()
	fin.size = Vector3(0.12, 1.2, 0.7)
	add_mesh.call(fin, green, Transform3D(Basis(), Vector3(0, 0.8, 5.5)))
	for sx in [-0.8, 0.8]:
		var skid = BoxMesh.new()
		skid.size = Vector3(0.1, 0.1, 3.2)
		add_mesh.call(skid, dark, Transform3D(Basis(), Vector3(sx, -1.25, 0)))
		for sz in [-0.8, 0.8]:
			var strut = BoxMesh.new()
			strut.size = Vector3(0.08, 0.5, 0.08)
			add_mesh.call(strut, dark, Transform3D(Basis(), Vector3(sx, -1.0, sz)))
	var mast = CylinderMesh.new()
	mast.top_radius = 0.12
	mast.bottom_radius = 0.18
	mast.height = 0.6
	add_mesh.call(mast, dark, Transform3D(Basis(), Vector3(0, 1.05, 0)))
	rotor = Node3D.new()
	rotor.position = Vector3(0, 1.35, 0)
	body.add_child(rotor)
	for k in 4:
		var blade = BoxMesh.new()
		blade.size = Vector3(0.3, 0.05, 5.0)
		add_mesh.call(blade, dark, Transform3D(Basis(Vector3.UP, k * PI * 0.5), Vector3(0, 0, 0)).translated_local(Vector3(0, 0, 2.5)), rotor)
	var blur = CylinderMesh.new()
	blur.top_radius = 5.0
	blur.bottom_radius = 5.0
	blur.height = 0.02
	blur.radial_segments = 24
	var bm = StandardMaterial3D.new()
	bm.albedo_color = Color(0.2, 0.2, 0.22, 0.18)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	add_mesh.call(blur, bm, Transform3D(Basis(), Vector3(0, 1.35, 0)))
	tail_rotor = Node3D.new()
	tail_rotor.position = Vector3(0.25, 0.8, 5.5)
	body.add_child(tail_rotor)
	for k in 2:
		var tb = BoxMesh.new()
		tb.size = Vector3(0.04, 1.3, 0.12)
		add_mesh.call(tb, dark, Transform3D(Basis(Vector3.RIGHT, k * PI * 0.5), Vector3.ZERO), tail_rotor)
	var lab = Label3D.new()
	lab.text = "SHERIFF"
	lab.font_size = 96
	lab.pixel_size = 0.008
	lab.outline_size = 12
	lab.modulate = Color("#2f5a3d")
	lab.position = Vector3(0.88, 0.3, 0.6)
	lab.rotation.y = PI * 0.5
	body.add_child(lab)
	var lab2 = lab.duplicate()
	lab2.position.x = -0.88
	lab2.rotation.y = -PI * 0.5
	body.add_child(lab2)
	# Searchlight under the nose.
	spot = SpotLight3D.new()
	spot.spot_range = BEAM_RANGE
	spot.spot_angle = BEAM_ANGLE
	spot.spot_attenuation = 0.6
	spot.light_color = Color(1.0, 0.97, 0.88)
	spot.shadow_enabled = false
	spot.top_level = true
	add_child(spot)
	cone = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = 0.006          # scaled by the beam length: ~0.4 m at the lamp
	cm.bottom_radius = tan(deg_to_rad(BEAM_ANGLE)) * 1.0
	cm.height = 1.0
	cm.radial_segments = 16
	cm.rings = 0
	cm.cap_top = false
	cm.cap_bottom = false
	cone.mesh = cm
	cone_mat = StandardMaterial3D.new()      # kept for status / tests (colour)
	cone_mat.albedo_color = Color(1.0, 0.95, 0.8, 0.08)
	cone_shader_mat = ShaderMaterial.new()
	cone_shader_mat.shader = _cone_shader()
	cone_shader_mat.set_shader_parameter("tint", Color(1.0, 0.95, 0.8, 0.05))
	cone.material_override = cone_shader_mat
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cone.top_level = true
	add_child(cone)
	var box = BoxShape3D.new()
	box.size = Vector3(2.0, 2.2, 5.0)
	AirsoftBody.make(self, box, Transform3D.IDENTITY, func(p, f, _s): _plink(p, f), "helicopter")
	audio = AudioStreamPlayer3D.new()
	audio.stream = Sfx.stream("rotor")
	audio.bus = &"SFX"
	audio.volume_db = 1.0  # was 6: a bit too loud in play
	audio.unit_size = 30.0
	audio.max_distance = 350.0
	add_child(audio)
	audio.play()
	_ground_y = global_position.y - HOVER
	aim = global_position + Vector3(0, -HOVER, 0)


func eye() -> Vector3:
	return spot.global_position if spot else global_position


func can_see(target: Vector3) -> bool:
	# The crew sees what the beam sees, or the pilot, very close. (It used to
	# be 35 m: the chopper hovers ~30 m from the last sighting, so the pilot
	# "saw" you all the time, last_known followed you everywhere and the beam
	# could never lose you.)
	return spotted or (global_position.distance_to(target) < PILOT_SIGHT and mgr.los(global_position + Vector3(0, -1.5, 0), target))


static func _cone_shader() -> Shader:
	# A soft additive beam: fades at the silhouette edges, along its length,
	# and right next to the camera, so flying inside it is a gentle haze
	# instead of a white-out.
	var sh = Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.95, 0.8, 0.05);
uniform float inside = 0.0;   // 1 when the camera is inside the beam
varying float vdist;
void vertex() {
	vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}
void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5);
	float along = mix(1.0, 0.25, clamp(UV.y, 0.0, 1.0));
	float d = length(VERTEX);
	float near = smoothstep(2.0, 20.0, d);
	float a = tint.a * edge * along * near * mix(1.0, 0.3, inside);
	ALBEDO = tint.rgb * a;
	ALPHA = 1.0;
}
"""
	return sh


func _process(delta: float) -> void:
	rotor.rotate_y(delta * 26.0)
	tail_rotor.rotate_x(delta * 50.0)


func _physics_process(delta: float) -> void:
	var _t0 = Time.get_ticks_usec()
	_inner_tick(delta)
	stat_usec += Time.get_ticks_usec() - _t0


func _inner_tick(delta: float) -> void:
	if mgr == null or not is_instance_valid(mgr.drone):
		return
	var dp: Vector3 = mgr.drone.global_position
	_ground_t -= delta
	if _ground_t <= 0.0:
		_ground_t = 0.5
		var g = TQ.surface_height(global_position.x, global_position.z)
		if not is_nan(g):
			_ground_y = maxf(g, WATER_Y)
	var target: Vector3
	if state == "leave":
		leave_t += delta
		target = global_position + Vector3(30, 25, 30)
		if leave_t > 10.0:
			queue_free()
			return
	else:
		orbit += delta * 0.25
		var lk: Vector3 = mgr.last_known
		target = lk + Vector3(cos(orbit), 0, sin(orbit)) * ORBIT_R
		target.y = maxf(_ground_y + HOVER, lk.y + 14.0)
	var dv = target - global_position
	vel = vel.move_toward(dv.limit_length(SPEED), 6.0 * delta)
	global_position += vel * delta
	global_position.y = maxf(global_position.y, _ground_y + 12.0)
	var fwd = Vector3(vel.x, 0, vel.z)
	if fwd.length() > 1.0:
		var b = Basis.looking_at(fwd.normalized(), Vector3.UP)
		global_basis = global_basis.slerp(b.rotated(b.x, -clampf(fwd.length() / SPEED, 0.0, 1.0) * 0.18), 1.0 - exp(-delta * 2.0))
	_update_beam(delta, dp)


func _update_beam(delta: float, dp: Vector3) -> void:
	var src = global_position + global_basis * Vector3(0, -1.0, -1.6)
	_sweep += delta
	var lk: Vector3 = mgr.last_known
	var sweep_pt = lk + Vector3(sin(_sweep * 0.9) * 9.0, 0, sin(_sweep * 1.3 + 1.0) * 9.0)
	sweep_pt.y = lk.y - 1.0
	# In the beam? Strictly inside the cone, in range, with a clear line of
	# sight from the lamp (checked every BEAM_LOS_DT) and not tucked under
	# forest canopy.
	var to_d = dp - src
	var ang = rad_to_deg(to_d.angle_to(aim - src)) if (aim - src).length() > 0.1 else 180.0
	var in_cone = state != "leave" and ang < BEAM_ANGLE and to_d.length() < BEAM_RANGE
	_los_t -= delta
	if in_cone and _los_t <= 0.0:
		_los_t = BEAM_LOS_DT
		_los_ok = mgr.los(src, dp)
	elif not in_cone:
		_los_t = 0.0
		_los_ok = false
	var canopy = mgr.get("_forest") == true and src.distance_to(dp) > 12.0
	spotted = in_cone and _los_ok and not canopy
	var goal: Vector3
	if spotted:
		in_beam += delta
		goal = dp
	else:
		in_beam = maxf(0.0, in_beam - delta * 2.0)
		goal = sweep_pt
	_slew_aim(delta, src, goal, spotted)
	if tell > 0.0:
		tell -= delta
		if tell <= 0.0:
			# Slipped out of the beam during the red flash: the net drops
			# where the beam is pointing, not on you.
			mgr.fire_net(src, dp if spotted else aim, self)
			in_beam = 0.0
	elif in_beam > SPOT_CALL and mgr.can_capture():
		tell = TELL
		mgr.warn_net(src, "SPOTLIGHT! NET DROP!")
		Sfx.play3d(self, "beep", src, 0.0, 0.9, 120.0)
	var dir = (aim - src).normalized()
	if dir.length() < 0.5:
		dir = Vector3.DOWN
	_beam_t -= delta
	if _beam_t <= 0.0:
		_beam_t = 0.25
		var q = PhysicsRayQueryParameters3D.create(src, src + dir * BEAM_RANGE, 1)
		var hit = get_world_3d().direct_space_state.intersect_ray(q)
		_beam_len = src.distance_to(hit.position) if not hit.is_empty() else BEAM_RANGE
	var night = 1.0 - float(mgr.world.get("daylight")) if mgr.world and mgr.world.get("daylight") != null else 0.0
	var red = tell > 0.0 and fmod(tell, 0.2) < 0.1
	spot.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD), src)
	# Glare control: the lamp is bright on the ground but backs off when the
	# FPV camera is inside the beam, and the cone haze fades near the camera.
	var cam = get_viewport().get_camera_3d() if is_inside_tree() else null
	var cam_in = 0.0
	if cam:
		var tc = cam.global_position - src
		if tc.length() < _beam_len + 2.0 and tc.length() > 0.5:
			cam_in = 1.0 - smoothstep(BEAM_ANGLE * 0.8, BEAM_ANGLE * 1.6, rad_to_deg(tc.angle_to(dir)))
	spot.light_energy = lerpf(2.0, 7.0, night) * lerpf(1.0, 0.45, cam_in)
	spot.light_color = Color(1.0, 0.3, 0.25) if red else Color(1.0, 0.97, 0.88)
	var cc = Color(1.0, 0.3, 0.25) if red else Color(1.0, 0.95, 0.8)
	cc.a = lerpf(0.02, 0.07, night)
	cone_mat.albedo_color = cc
	cone_shader_mat.set_shader_parameter("tint", cc)
	cone_shader_mat.set_shader_parameter("inside", cam_in)
	# Cone: local +y is the cylinder axis; tip (top) at the light.
	var y = -dir * _beam_len
	var x = dir.cross(Vector3.UP)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	var z = x.cross(dir).normalized()
	cone.global_transform = Transform3D(Basis(x * _beam_len, y, z * _beam_len), src + dir * _beam_len * 0.5)


## Moves the aim point toward goal like a hand-steered lamp: inertia
## (BEAM_ACCEL), a ground-speed cap (BEAM_TRACK) and an angular slew cap
## (BEAM_TURN) at the lamp. Searching sweeps a bit slower than tracking.
func _slew_aim(delta: float, src: Vector3, goal: Vector3, tracking: bool) -> void:
	var dist = maxf(src.distance_to(aim), 1.0)
	var cap = minf(BEAM_TRACK, deg_to_rad(BEAM_TURN) * dist)
	if not tracking:
		# Searching: sweep a little slower, but swing fast across a big gap
		# (just arrived, or the sighting jumped far away).
		var gap = aim.distance_to(goal)
		cap = minf(maxf(cap * 0.8, gap * 0.6), deg_to_rad(40.0) * dist)
	var want = (goal - aim) * 1.8
	want = want.limit_length(cap)
	aim_vel = aim_vel.move_toward(want, BEAM_ACCEL * delta)
	aim += aim_vel * delta


## Downwash acceleration (m/s^2) on a drone at p. Safe by construction: no
## downward push within 3 m of the ground or near water, never sideways
## toward water, never into a wall.
var _wash_p := Vector3(INF, 0, 0)
var _wash_ms := 0
var _wash_v := Vector3.ZERO

func wash_accel(p: Vector3) -> Vector3:
	if state == "leave":
		return Vector3.ZERO
	# Terrain / water samples cost tens of microseconds: reuse for 0.12 s.
	var now = Time.get_ticks_msec()
	if p.distance_to(_wash_p) < 0.8 and now - _wash_ms < 120:
		return _wash_v
	_wash_p = p
	_wash_ms = now
	_wash_v = _wash_compute(p)
	return _wash_v


func _wash_compute(p: Vector3) -> Vector3:
	var rel = p - global_position
	var hd = Vector2(rel.x, rel.z).length()
	var below = -rel.y
	if hd > WASH_R or below < 0.5 or below > WASH_H:
		return Vector3.ZERO
	var k = (1.0 - hd / WASH_R) * (1.0 - below / WASH_H)
	var out = Vector3(rel.x, 0, rel.z)
	out = out.normalized() if out.length() > 0.05 else Vector3(1, 0, 0)
	var swirl = Vector3(-out.z, 0, out.x)
	var g = TQ.surface_height(p.x, p.z)
	var ground = maxf(g, WATER_Y) if not is_nan(g) else WATER_Y
	var wet_d = TQ.water_distance(p.x, p.z)
	var down = WASH_DOWN * k
	var low = p.y - ground
	if low < 3.0 or wet_d < 12.0 or p.y < WATER_Y + 8.0:
		down = -1.0 * k        # near the ground or water: a gentle lift instead
	elif low < 6.0:
		down *= (low - 3.0) / 3.0
	var side = out * WASH_OUT + swirl * WASH_SWIRL
	side *= k
	# Never sideways toward water: compare water distance a few metres along.
	if side.length() > 0.01:
		var sd = side.normalized()
		var ahead = p + sd * 6.0
		if TQ.water_distance(ahead.x, ahead.z) < maxf(wet_d, 12.0) or TQ.is_wet(ahead.x, ahead.z):
			side = Vector3.ZERO
		elif is_inside_tree():
			var q = PhysicsRayQueryParameters3D.create(p, p + sd * 2.5, 1)
			if is_instance_valid(mgr.drone):
				q.exclude = [mgr.drone.get_rid()]
			if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				side = Vector3.ZERO
	return side + Vector3(0, -down, 0)


func _plink(point: Vector3, from_pos: Vector3) -> void:
	Sfx.play3d(self, "tonk", point, -6.0, 1.8, 80.0)
	if mgr:
		mgr.report_mischief("helicopter_hit", point, {"from": from_pos})


func leave() -> void:
	state = "leave"
	leave_t = 0.0


func status() -> Dictionary:
	return {"kind": "helicopter", "state": state, "position": global_position, "spotted": spotted, "in_beam": in_beam, "aim": aim}
