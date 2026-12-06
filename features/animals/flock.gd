extends Node3D
## A flock of small birds (boids) drawn with one MultiMesh (one draw call).
## Wing flapping happens in the vertex shader, phase per bird from custom data.
## - Buzz the flock (fly through fast) or shoot near it and it scatters.
## - Fly gently alongside it and it starts to follow your heading; keep it up
##   for a few seconds for a reward.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Rewards = preload("res://features/animals/rewards.gd")

const FLAP_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 tint : source_color = vec3(0.13, 0.12, 0.14);
uniform float body_half = 0.018;
varying float wing;
void vertex() {
	float phase = INSTANCE_CUSTOM.r * 6.2832;
	float flap = INSTANCE_CUSTOM.g;
	float w = max(abs(VERTEX.x) - body_half, 0.0);
	if (w > 0.0) {
		float a = sin(TIME * 18.0 + phase) * 0.9 * flap + 0.15;
		float s = sign(VERTEX.x);
		VERTEX.x = s * (body_half + w * cos(a));
		VERTEX.y += w * sin(a);
	}
	wing = w;
}
void fragment() {
	ALBEDO = tint * (1.0 - wing * 2.0);
	ROUGHNESS = 0.9;
}
"""

static var _bird_mesh: ArrayMesh = null
static var _shader: Shader = null

var manager = null
var count := 12
var pos := PackedVector3Array()
var vel := PackedVector3Array()
var phase := PackedFloat32Array()
var mm: MultiMesh
var mmi: MultiMeshInstance3D
var sound: AudioStreamPlayer3D

var home := Vector3.ZERO
var target := Vector3.ZERO
var ground := -45.0
var centroid := Vector3.ZERO
var avg_vel := Vector3.ZERO
var scatter := 0.0
var along := 0.0
var rewarded := false
var _retarget := 0.0
var _ground_t := 0.0
var _far_skip := 0
var _parity := 0
var acc_cache := PackedVector3Array()   # boid steering, refreshed for half the birds per frame

const MAX_SPEED := 7.5
const MIN_SPEED := 3.5
const VIEW := 4.0
const SEP := 1.0


static func bird_mesh() -> ArrayMesh:
	if _bird_mesh == null:
		var c := Color(1, 1, 1)
		_bird_mesh = Kit.merge([
			[Kit.box(Vector3(0.034, 0.03, 0.16)), Transform3D(), c],                       # body
			[Kit.box(Vector3(0.025, 0.025, 0.04)), Kit.xf(Vector3(0, 0.012, -0.09)), c],   # head
			[Kit.box(Vector3(0.05, 0.006, 0.05)), Kit.xf(Vector3(0, 0, 0.09)), c],         # tail
			[Kit.box(Vector3(0.30, 0.006, 0.06)), Kit.xf(Vector3(0, 0.008, -0.01)), c],    # wings
		])
		_bird_mesh.surface_set_material(0, null)
	return _bird_mesh


func _ready() -> void:
	top_level = true
	count = randi_range(9, 14)
	if _shader == null:
		_shader = Shader.new()
		_shader.code = FLAP_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("tint", [Color(0.13, 0.12, 0.14), Color(0.35, 0.25, 0.18), Color(0.2, 0.22, 0.3)].pick_random())
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = bird_mesh()
	mm.instance_count = count
	mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	sound = Kit.player(Kit.chirp("flutter", 300, 140, 0.6, 0.85, 30.0), -4.0, 50.0)
	add_child(sound)
	home = global_position
	ground = home.y - 10.0
	target = home
	centroid = home
	for i in count:
		pos.append(home + Vector3(randf_range(-3, 3), randf_range(-1, 1), randf_range(-3, 3)))
		var a := randf() * TAU
		vel.append(Vector3(cos(a), 0, sin(a)) * MIN_SPEED)
		phase.append(randf())
		acc_cache.append(Vector3.ZERO)
	_pick_target()


func _pick_target() -> void:
	_retarget = randf_range(7.0, 13.0)
	var a := randf() * TAU
	var d := randf_range(10.0, 40.0)
	var p := home + Vector3(cos(a) * d, 0, sin(a) * d)
	var gy: float = manager.ground_y(Vector3(p.x, ground, p.z), 60.0, 60.0) if manager else NAN
	if is_nan(gy):
		gy = ground
	target = Vector3(p.x, gy + randf_range(7.0, 16.0), p.z)


func keep_alive() -> bool:
	return false


func hear_noise(_from: Vector3) -> void:
	_scatter()


func _scatter() -> void:
	if scatter <= 0.5:
		sound.global_position = centroid
		sound.pitch_scale = randf_range(0.9, 1.2)
		sound.play()
	scatter = 2.5
	along = 0.0


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	var drone: Node3D = manager.drone
	var dp: Vector3 = drone.global_position
	var dv: Vector3 = manager.drone_velocity()
	var far := centroid.distance_to(dp) > 90.0
	if far:
		# Far away: tick at 1/4 rate, nobody can see the detail.
		_far_skip = (_far_skip + 1) % 4
		if _far_skip != 0:
			return
		delta *= 4.0

	_ground_t -= delta
	if _ground_t <= 0.0:
		_ground_t = 0.5
		var gy: float = manager.ground_y(Vector3(centroid.x, ground, centroid.z), 40.0, 40.0)
		if not is_nan(gy):
			ground = gy
	_retarget -= delta
	if _retarget <= 0.0 or centroid.distance_to(target) < 6.0:
		_pick_target()
	scatter = maxf(scatter - delta, 0.0)

	# Fly-along check: near the flock, moving with it, not too fast.
	var dist_c := centroid.distance_to(dp)
	var dspeed := dv.length()
	var leading := false
	if scatter <= 0.0 and dist_c < 9.0 and dspeed > 2.5 and avg_vel.length() > 0.5 \
			and dv.normalized().dot(avg_vel.normalized()) > 0.7:
		along = minf(along + delta, 8.0)
	else:
		along = maxf(along - delta * 2.0, 0.0)
	if along > 1.5:
		# They accept you: steer the flock where you are heading.
		leading = true
		target = dp + dv * 2.0
		target.y = maxf(target.y, ground + 3.0)
		_retarget = 3.0
	if along > 6.0 and not rewarded:
		rewarded = true
		manager.say("You're leading the flock! (+%d power)" % int(Rewards.FLOCK_LEAD_POWER), true)
		manager.reward(Rewards.FLOCK_LEAD_POWER, 0, dp)
		if manager.get("guide") != null:
			manager.guide.note("flock_lead")
	if along > 0.5:
		manager.intro("flock_along", "The birds are flying with you - keep going!")

	var n := count
	var sum := Vector3.ZERO
	var sumv := Vector3.ZERO
	# The O(n^2) neighbour pass runs for half the birds each frame (all of
	# them when throttled far away); the rest reuse last frame's result.
	_parity = 1 - _parity
	for i in n:
		var p := pos[i]
		var v := vel[i]
		if far or (i & 1) == _parity:
			var coh := Vector3.ZERO
			var ali := Vector3.ZERO
			var sep := Vector3.ZERO
			var k := 0
			for j in n:
				if j == i:
					continue
				var off := pos[j] - p
				var d2 := off.length_squared()
				if d2 < VIEW * VIEW:
					coh += pos[j]
					ali += vel[j]
					k += 1
					if d2 < SEP * SEP:
						sep -= off / maxf(d2, 0.01)
			var boid := sep * 1.2
			if k > 0:
				boid += (coh / k - p) * 0.8 + (ali / k - v) * 1.2
			acc_cache[i] = boid
		var acc := acc_cache[i]
		acc += (target - p).normalized() * 2.5
		# Keep off the ground and out of the treetops
		var floor_y := ground + 4.0
		if p.y < floor_y:
			acc.y += (floor_y - p.y) * 4.0
		var to_d := p - dp
		var dd := to_d.length()
		var top := MAX_SPEED
		if scatter > 0.0:
			acc += to_d.normalized() * 14.0 + Vector3(0, 5, 0)
			top = 12.0
		else:
			# Being buzzed: drone close and moving fast relative to the bird
			# (flying alongside is fine), or practically touching it.
			if dd < 3.5 and ((dv - v).length() > 5.0 or dd < 0.6):
				_scatter()
			elif dd < 1.5:
				acc += to_d / maxf(dd * dd, 0.1) * 2.0
			if leading:
				acc += (dv - v) * 0.6
				top = maxf(MAX_SPEED, dspeed + 1.0)
		v += acc * delta
		var s := v.length()
		if s > top:
			v = v * (top / s)
		elif s < MIN_SPEED:
			v = (v / maxf(s, 0.001)) * MIN_SPEED
		p += v * delta
		pos[i] = p
		vel[i] = v
		sum += p
		sumv += v

	centroid = sum / n
	avg_vel = sumv / n
	global_position = centroid  # so despawn/noise distances use the real flock position
	if far:
		return
	var origin := centroid
	for i in n:
		var v := vel[i]
		var fwd := v.normalized()
		var b := Basis.looking_at(fwd, Vector3.UP) if absf(fwd.y) < 0.98 else Basis()
		mm.set_instance_transform(i, Transform3D(b, pos[i] - origin))
		var flap := clampf(0.35 + v.y * 0.25 + scatter * 0.4 + (1.0 if leading else 0.0) * 0.2, 0.08, 1.0)
		mm.set_instance_custom_data(i, Color(phase[i], flap, 0, 0))
