extends Node3D
## A riffle on the Umpqua where salmon (or steelhead, by month: field_guide
## RUNS) leap. White water marks the spot; fish jump upstream out of it every
## few seconds with a splash on the way out and back in.
##
## "Salmon run!": fly low (below RUN_HEIGHT above the water) within RUN_NEAR
## of a fish while it is in the air (rewards.gd SALMON_RUN_*). Fly low along
## the riffle and the fish jump near you, so it is about skimming carefully,
## not waiting - the water itself still kills a whoop.
##
## Spawned only on deep river water (animals.gd river search through
## terrain_query.gd); every leap starts and lands on a wet spot.
## Fish: one MultiMesh (creature shader body flex), splashes: a small pool of
## CPU particles, plus a looping babble while the drone is near.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Audio = preload("res://features/animals/wild_audio.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Guide = preload("res://features/animals/field_guide.gd")

const RUN_NEAR := 3.5
const RUN_HEIGHT := 4.5
const WAKE := 90.0            # animate only within this
const G := 9.8

const FOAM_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform float speed = 0.9;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 uv = UV - 0.5;
	float edge = smoothstep(0.5, 0.15, abs(uv.x)) * smoothstep(0.5, 0.2, abs(uv.y));
	// Streaks long along the current (UV.y), narrow across it.
	vec2 p = vec2(UV.x * 16.0, UV.y * 5.0 + TIME * speed * 1.6);
	float n = vnoise(p) * 0.5 + vnoise(p * vec2(2.1, 1.7) + 7.0) * 0.3 + vnoise(p * vec2(4.3, 3.1) + 3.0) * 0.2;
	float streak = smoothstep(0.5, 0.72, n);
	ALBEDO = vec3(0.86, 0.9, 0.92);
	ALPHA = streak * edge * 0.55;
}
"""
static var _foam_shader: Shader = null

var manager = null
var flow := Vector3.FORWARD    # upstream direction the fish leap toward
var count := 6
var intensity := 0.8
var spots := PackedVector3Array()      # wet leap starts
var f_state := PackedInt32Array()      # 0 under water, 1 in the air
var f_timer := PackedFloat32Array()
var f_pos := PackedVector3Array()
var f_vel := PackedVector3Array()
var f_phase := PackedFloat32Array()
var mm: MultiMesh
var mmi: MultiMeshInstance3D
var splashes: Array = []
var splash_snd: AudioStreamPlayer3D
var babble: AudioStreamPlayer3D
var _next_splash := 0
var _sleep_t := 0.0
var _spot_tries := 0
var fish_scale := 1.0          # chinook ~0.95 m; coho and steelhead ~0.75 m
var leaps := 0                 # for tests
var runs := 0
var _run_cd := 0.0


func keep_alive() -> bool:
	return false


var _at := Vector3.ZERO


func place(p: Vector3, upstream: Vector3) -> void:
	_at = Vector3(p.x, TQ.WATER_Y, p.z)
	if is_inside_tree():
		global_position = _at
	flow = Vector3(upstream.x, 0, upstream.z).normalized()
	if flow.length() < 0.5:
		flow = Vector3.FORWARD


func _ready() -> void:
	top_level = true
	global_position = _at
	intensity = float(Guide.run_info()[1])
	count = 4 + int(round(intensity * 4.0))
	var coho: bool = "Coho" in str(Guide.run_info()[0])
	var steel: bool = "steelhead" in str(Guide.run_info()[0])
	fish_scale = 0.8 if (coho or steel) else 1.0
	var side := Color(0.78, 0.4, 0.36) if coho else (Color(0.86, 0.79, 0.8) if steel else Color(0.83, 0.79, 0.75))
	var back := Color(0.4, 0.46, 0.42) if not coho else Color(0.42, 0.38, 0.32)
	var key := "salmon_" + side.to_html()
	var mesh := Kit.creature_mesh(key, func():
		var F := Kit.P_FLEX
		return [
			[Kit.sphere(0.1), Kit.xf(Vector3(0, 0, 0), Vector3.ZERO, Vector3(0.55, 0.95, 4.4)), Kit.pc(side, F)],
			[Kit.sphere(0.08), Kit.xf(Vector3(0, 0.04, 0.02), Vector3.ZERO, Vector3(0.5, 0.6, 4.6)), Kit.pc(back, F)],
			[Kit.sphere(0.07), Kit.xf(Vector3(0, -0.035, 0.0), Vector3.ZERO, Vector3(0.5, 0.5, 3.8)), Kit.pc(Color(0.95, 0.94, 0.92), F)],
			[Kit.box(Vector3(0.015, 0.2, 0.12)), Kit.xf(Vector3(0, 0, 0.47)), Kit.pc(back, F)],
			[Kit.box(Vector3(0.012, 0.08, 0.12)), Kit.xf(Vector3(0, 0.1, -0.02), Vector3(-20, 0, 0)), Kit.pc(back, F)],
			[Kit.sphere(0.016), Kit.xf(Vector3(0.04, 0.02, -0.34)), Kit.pc(Color(0.08, 0.08, 0.08), F)],
			[Kit.sphere(0.016), Kit.xf(Vector3(-0.04, 0.02, -0.34)), Kit.pc(Color(0.08, 0.08, 0.08), F)],
		])
	var mat := Kit.creature_material({"fish_len": 0.95, "rough": 0.45})
	mmi = Kit.herd(mesh, mat, count, false)
	add_child(mmi)
	mm = mmi.multimesh
	mm.custom_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 4, 16))
	for i in count:
		f_state.append(0)
		f_timer.append(randf_range(0.5, 6.0))
		f_pos.append(global_position)
		f_vel.append(Vector3.ZERO)
		f_phase.append(randf())
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -2, 0)))
	for i in 3:
		var s := Kit.splash(18, 2.8)
		add_child(s)
		splashes.append(s)
	splash_snd = Kit.player(Audio.stream("splash"), -6.0, 40.0)
	add_child(splash_snd)
	babble = Kit.player(Audio.stream("riffle"), -14.0, 30.0)
	add_child(babble)
	_build_foam()


func _build_foam() -> void:
	if _foam_shader == null:
		_foam_shader = Shader.new()
		_foam_shader.code = FOAM_SHADER
	var pm := PlaneMesh.new()
	pm.size = Vector2(5.0, 11.0)
	var m := ShaderMaterial.new()
	m.shader = _foam_shader
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Plane's +Z (UV.y) runs downstream so the streaks drift with the current.
	mi.global_transform = Transform3D(Basis.looking_at(flow, Vector3.UP), global_position + Vector3(0, 0.04, 0))


## Finds wet leap spots around the riffle, a few samples per frame.
func _find_spots() -> void:
	_spot_tries += 1
	var side := flow.cross(Vector3.UP)
	for k in 3:
		var c := global_position + flow * randf_range(-4.5, 4.5) + side * randf_range(-2.2, 2.2)
		# Wet here and where it lands (up to ~2.5 m upstream), with real depth.
		var land := c + flow * 2.5
		var h := TQ.surface_height(c.x, c.z)
		if not is_nan(h) and h < TQ.WATER_Y - 0.6 and TQ.is_wet(land.x, land.z):
			spots.append(Vector3(c.x, TQ.WATER_Y, c.z))
	if spots.is_empty() and _spot_tries > 30:
		spots.append(global_position)


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	if spots.size() < 10 and _spot_tries < 40:
		_find_spots()
		if spots.is_empty():
			return
	var dp: Vector3 = manager.drone.global_position
	var dist := global_position.distance_to(dp)
	if dist > WAKE:
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 0.5
		if babble.playing:
			babble.stop()
		return
	if not babble.playing and dist < 45.0:
		babble.play()
	elif babble.playing and dist > 55.0:
		babble.stop()
	_run_cd -= delta
	var dv: Vector3 = manager.drone_velocity()
	var low := dp.y < TQ.WATER_Y + RUN_HEIGHT
	var close := low and Vector2(dp.x - global_position.x, dp.z - global_position.z).length() < 14.0
	if close:
		manager.intro("salmon", "Salmon are leaping! Skim low past one for a Salmon run - but don't touch the water.")
	var origin := global_position
	for i in count:
		f_timer[i] -= delta
		if f_state[i] == 0:
			# Someone skimming the riffle: the next fish jumps right by them.
			if close and f_timer[i] > 0.6 and randf() < delta * 0.5:
				f_timer[i] = randf_range(0.15, 0.5)
			if f_timer[i] <= 0.0:
				_leap(i, dp + dv * 0.6 if close else Vector3.INF)
			continue
		var v := f_vel[i]
		v.y -= G * delta
		var p := f_pos[i] + v * delta
		f_vel[i] = v
		f_pos[i] = p
		if low and p.distance_to(dp) < RUN_NEAR:
			_run(p)
		if p.y < TQ.WATER_Y - 0.3 and v.y < 0.0:
			f_state[i] = 0
			f_timer[i] = randf_range(2.5, 8.0) / maxf(intensity, 0.3)
			_splash(Vector3(p.x, TQ.WATER_Y, p.z), 0.8)
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -2, 0)))
			continue
		var fwd := v.normalized()
		var b := Basis.looking_at(fwd, Vector3.UP) if absf(fwd.y) < 0.97 else Basis.looking_at(fwd, flow)
		mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * fish_scale), p - origin))
		mm.set_instance_custom_data(i, Color(f_phase[i], 1.0, 0, 0))


func _leap(i: int, near: Vector3) -> void:
	var start := spots[randi() % spots.size()]
	if near != Vector3.INF:
		var best := INF
		for s in spots:
			var d := Vector2(s.x - near.x, s.z - near.z).length()
			if d < best:
				best = d
				start = s
	var h := randf_range(0.55, 1.25)
	var vy := sqrt(2.0 * G * h)
	var t := 2.0 * vy / G
	var run := randf_range(1.2, 2.4)
	f_state[i] = 1
	f_pos[i] = start + Vector3(0, -0.25, 0)
	f_vel[i] = flow * (run / t) + Vector3(0, vy, 0)
	f_phase[i] = randf()
	leaps += 1
	_splash(start, 1.0)


func _splash(p: Vector3, size: float) -> void:
	var s: CPUParticles3D = splashes[_next_splash]
	_next_splash = (_next_splash + 1) % splashes.size()
	s.global_position = p
	s.initial_velocity_max = 2.8 * size
	s.restart()
	if manager.drone.global_position.distance_to(p) < 40.0:
		splash_snd.global_position = p
		splash_snd.pitch_scale = randf_range(0.85, 1.25)
		splash_snd.play()


func _run(_p: Vector3) -> void:
	if _run_cd > 0.0:
		return
	_run_cd = 30.0
	runs += 1
	var name: String = manager.guide.species_name("salmon")
	manager.guide.complete("salmon_run", "Salmon run! A %s leapt right past you." % name.to_lower(), false)
