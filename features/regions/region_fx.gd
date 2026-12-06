extends RefCounted
## Shared looks for the regions: materials, particle emitters, procedural
## meshes and looping noise sounds (there is no water or wind sample in the
## project, so the roar of a fall or a rapid is synthesised once at startup).

const WaterfallShader = preload("res://features/regions/waterfall.gdshader")
const FoamShader = preload("res://features/regions/foam.gdshader")
const FogShader = preload("res://features/regions/fog_bank.gdshader")

static var _cache := {}


static func noise_tex(freq: float, octaves := 3, seamless := true, size := 256) -> NoiseTexture2D:
	var key = "nt%.4f_%d_%d" % [freq, octaves, size]
	if _cache.has(key):
		return _cache[key]
	var nt = NoiseTexture2D.new()
	nt.seamless = seamless
	nt.width = size
	nt.height = size
	var fn = FastNoiseLite.new()
	fn.frequency = freq
	fn.fractal_octaves = octaves
	nt.noise = fn
	_cache[key] = nt
	return nt


static func waterfall_mat() -> ShaderMaterial:
	if not _cache.has("wf"):
		var m = ShaderMaterial.new()
		m.shader = WaterfallShader
		m.set_shader_parameter("streaks", noise_tex(0.02, 3))
		m.set_shader_parameter("detail", noise_tex(0.08, 2))
		_cache["wf"] = m
	return _cache["wf"]


static func foam_mat() -> ShaderMaterial:
	if not _cache.has("foam"):
		var m = ShaderMaterial.new()
		m.shader = FoamShader
		m.set_shader_parameter("noise_a", noise_tex(0.03, 3))
		m.set_shader_parameter("noise_b", noise_tex(0.11, 2))
		_cache["foam"] = m
	return _cache["foam"]


static func fog_mat() -> ShaderMaterial:
	if not _cache.has("fog"):
		var m = ShaderMaterial.new()
		m.shader = FogShader
		m.set_shader_parameter("noise_a", noise_tex(0.012, 4))
		m.set_shader_parameter("noise_b", noise_tex(0.04, 3))
		_cache["fog"] = m
	return _cache["fog"]


static func std_mat(c: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var key = "std%s_%.2f_%.2f" % [c.to_html(), rough, metal]
	if not _cache.has(key):
		var m = StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		_cache[key] = m
	return _cache[key]


## Soft round sprite for spray / mist particles.
static func puff_tex() -> Texture2D:
	if not _cache.has("puff"):
		var g = Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.45, Color(1, 1, 1, 0.55))
		var t = GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_cache["puff"] = t
	return _cache["puff"]


static func puff_mat(c: Color) -> StandardMaterial3D:
	var key = "puff" + c.to_html()
	if not _cache.has(key):
		var m = StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_color = c
		m.albedo_texture = puff_tex()
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = 1.5
		m.disable_receive_shadows = true
		_cache[key] = m
	return _cache[key]


## A spray / mist emitter: `box` half extents, particles drift by `vel`
## (random +-spread) and grow from size a to b.
static func spray(amount: int, life: float, box: Vector3, vel: Vector3, spread: float, size_a: float, size_b: float,
		c := Color(1, 1, 1, 0.5), vis := 260.0) -> GPUParticles3D:
	var p = GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.visibility_aabb = AABB(-box - Vector3.ONE * (size_b + vel.length() * life), (box + Vector3.ONE * (size_b + vel.length() * life)) * 2.0)
	var pm = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box
	pm.direction = vel.normalized() if vel.length() > 0.01 else Vector3.UP
	pm.initial_velocity_min = vel.length() * 0.6
	pm.initial_velocity_max = vel.length() * 1.2
	pm.spread = spread
	pm.gravity = Vector3(0, -0.4, 0)
	pm.damping_min = 0.4
	pm.damping_max = 1.0
	var curve = Curve.new()
	curve.add_point(Vector2(0, size_a / size_b))
	curve.add_point(Vector2(1, 1))
	var ct = CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	pm.scale_min = size_b * 0.8
	pm.scale_max = size_b * 1.2
	var g = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.15, Color(1, 1, 1, 1))
	g.add_point(0.6, Color(1, 1, 1, 0.6))
	var gt = GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q = QuadMesh.new()
	q.size = Vector2.ONE
	q.material = puff_mat(c)
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = vis
	return p


## Looping filtered noise (AudioStreamWAV, 16-bit mono). lp: one-pole
## low-pass coefficient (lower = deeper roar); rumble adds a slow swell.
static func noise_loop(lp: float, rumble := 0.3, seconds := 3.0, seed_ := 1) -> AudioStreamWAV:
	var key = "nl%.3f_%.2f_%d" % [lp, rumble, seed_]
	if _cache.has(key):
		return _cache[key]
	var rate = 22050
	var n = int(rate * seconds)
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_
	var samples = PackedFloat32Array()
	samples.resize(n)
	var y1 = 0.0
	var y2 = 0.0
	var peak = 0.0001
	for i in n:
		var w = rng.randf_range(-1.0, 1.0)
		y1 += lp * (w - y1)
		y2 += lp * (y1 - y2)
		var swell = 1.0 + rumble * sin(TAU * i / n * 3.0) * sin(TAU * i / n * 2.0 + 1.3)
		samples[i] = y2 * swell
		peak = maxf(peak, absf(samples[i]))
	# Crossfade the last 10% into the start so the loop is seamless.
	var xf = n / 10
	for i in xf:
		var t = float(i) / xf
		samples[i] = samples[i] * t + samples[n - xf + i] * (1.0 - t)
	var data = PackedByteArray()
	data.resize((n - xf) * 2)
	for i in n - xf:
		data.encode_s16(i * 2, int(clampf(samples[i] / peak * 0.9, -1.0, 1.0) * 32000.0))
	var s = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = n - xf
	_cache[key] = s
	return s


static func sound(parent: Node3D, stream: AudioStream, pos: Vector3, db: float, unit: float, max_d: float, pitch := 1.0) -> AudioStreamPlayer3D:
	var a = AudioStreamPlayer3D.new()
	a.stream = stream
	a.volume_db = db
	a.unit_size = unit
	a.max_distance = max_d
	a.pitch_scale = pitch
	a.autoplay = true
	parent.add_child(a)
	a.global_position = pos
	return a


## Irregular rock: a low-poly sphere with jittered vertices (boulders, stumps' roots).
static func rock_mesh(seed_: int, r := 1.0, squash := 0.7) -> ArrayMesh:
	var key = "rock%d_%.2f_%.2f" % [seed_, r, squash]
	if _cache.has(key):
		return _cache[key]
	var sm = SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 9
	sm.rings = 5
	var arr = sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_
	var jit = {}
	for i in verts.size():
		var k = verts[i].snapped(Vector3.ONE * 0.001)
		if not jit.has(k):
			jit[k] = rng.randf_range(0.75, 1.2)
		var v = verts[i] * jit[k]
		v.y *= squash
		verts[i] = v
	arr[Mesh.ARRAY_VERTEX] = verts
	var m = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_cache[key] = m
	return m


static func sphere_cup() -> Mesh:
	if not _cache.has("cup"):
		var s = SphereMesh.new()
		s.radius = 0.12
		s.height = 0.12
		s.is_hemisphere = true
		s.radial_segments = 8
		s.rings = 3
		_cache["cup"] = s
	return _cache["cup"]
