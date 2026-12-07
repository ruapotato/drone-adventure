extends RefCounted
## Shared looks for the hive: materials, meshes and one-shot effects. All
## static and cached, so dozens of fungus clusters share a handful of
## resources.

const OrganShader = preload("res://features/hive/hive_organ.gdshader")

static var _cache := {}


static func glow_mat(color: Color, energy := 2.0, unshaded := false) -> StandardMaterial3D:
	var key = "g%s%.2f%s" % [color.to_html(), energy, unshaded]
	if _cache.has(key):
		return _cache[key]
	var m = StandardMaterial3D.new()
	m.albedo_color = color.darkened(0.3)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.4
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
	_cache[key] = m
	return m


static func add_mat(color: Color, energy := 1.0) -> StandardMaterial3D:
	var key = "a%s%.2f" % [color.to_html(), energy]
	if _cache.has(key):
		return _cache[key]
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	m.albedo_color = Color(color.r * energy, color.g * energy, color.b * energy, color.a)
	m.disable_receive_shadows = true
	_cache[key] = m
	return m


static func chitin_mat() -> StandardMaterial3D:
	if _cache.has("chitin"):
		return _cache["chitin"]
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.05, 0.11)
	m.roughness = 0.3
	m.metallic_specular = 0.8
	m.emission_enabled = true
	m.emission = Color(0.35, 0.05, 0.3)
	m.emission_energy_multiplier = 0.25
	_cache["chitin"] = m
	return m


static func organ_mat(glow: Color, energy := 2.0, pulse := 2.2) -> ShaderMaterial:
	var m = ShaderMaterial.new()
	m.shader = OrganShader
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("pulse_speed", pulse)
	return m


static func sphere(r: float, segs := 12, rings := 6) -> SphereMesh:
	var key = "s%.3f_%d_%d" % [r, segs, rings]
	if _cache.has(key):
		return _cache[key]
	var s = SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = segs
	s.rings = rings
	_cache[key] = s
	return s


## A fungus cap: flattened hemisphere on a short stalk, one mesh.
static func fungus_mesh() -> Mesh:
	if _cache.has("fungus"):
		return _cache["fungus"]
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cap = SphereMesh.new()
	cap.radius = 0.22
	cap.height = 0.16
	cap.is_hemisphere = true
	cap.radial_segments = 8
	cap.rings = 2
	st.append_from(cap, 0, Transform3D(Basis(), Vector3(0, 0.12, 0)))
	var stalk = CylinderMesh.new()
	stalk.top_radius = 0.035
	stalk.bottom_radius = 0.05
	stalk.height = 0.14
	stalk.radial_segments = 5
	stalk.rings = 1
	st.append_from(stalk, 0, Transform3D(Basis(), Vector3(0, 0.06, 0)))
	var m = st.commit()
	_cache["fungus"] = m
	return m


## A glowing wall blister (tunnel guide lights): a squashed sphere.
static func blister_mesh() -> Mesh:
	if _cache.has("blister"):
		return _cache["blister"]
	var s = SphereMesh.new()
	s.radius = 0.28
	s.height = 0.3
	s.radial_segments = 8
	s.rings = 4
	_cache["blister"] = s
	return s


## A basis whose Y axis is n (for things growing out of a wall).
static func basis_up(n: Vector3, spin := 0.0) -> Basis:
	n = n.normalized()
	var ref = Vector3.UP if abs(n.y) < 0.95 else Vector3.RIGHT
	var x = ref.cross(n).normalized()
	var z = x.cross(n).normalized()
	return Basis(x, n, z).rotated(n, spin)


## A short omni light that culls itself with distance; never casts shadows.
static func light(color: Color, energy: float, rng: float, fade_at := 60.0) -> OmniLight3D:
	var l = OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 0.9
	l.shadow_enabled = false
	l.light_specular = 0.3
	l.distance_fade_enabled = true
	l.distance_fade_begin = fade_at * preload("res://graphics.gd").detail()   # Low preset: lights cull sooner
	l.distance_fade_length = 20.0
	return l


## One-shot burst of glowing bits (node destroyed, heart hits).
static func burst(parent: Node, pos: Vector3, color: Color, amount := 60, speed := 6.0, life := 1.6) -> void:
	var p = GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.95
	var pm = ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = speed * 0.4
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -3.0, 0)
	pm.damping_min = 1.0
	pm.damping_max = 2.0
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	p.process_material = pm
	var q = QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	var m = add_mat(color, 2.0)
	m = m.duplicate()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = m
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)


static func looping(path: String) -> AudioStream:
	var key = "snd" + path
	if _cache.has(key):
		return _cache[key]
	var s = load(path)
	if s is AudioStreamOggVorbis or s is AudioStreamMP3:
		s = s.duplicate()
		s.loop = true
	elif s is AudioStreamWAV:
		s = s.duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = int(s.get_length() * s.mix_rate)
	_cache[key] = s
	return s


static func sfx(parent: Node, path: String, pos: Vector3, db := 0.0, pitch := 1.0, max_d := 60.0) -> void:
	var a = AudioStreamPlayer3D.new()
	a.stream = load(path)
	a.volume_db = db
	a.pitch_scale = pitch
	a.max_distance = max_d
	a.unit_size = 6.0
	parent.add_child(a)
	a.global_position = pos
	a.play()
	a.finished.connect(a.queue_free)
