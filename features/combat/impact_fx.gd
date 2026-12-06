extends Node3D
## Short-lived impact effect for a gun round: sparks, a puff, a flash of light,
## a scorch decal (on surfaces that weren't dug away) and a sound.
## kind: "target" (hit something shootable), "dig" (terrain, crater dug),
## "solid" (anything else), "add" (land-making gun blob).

const SND_TARGET = [preload("res://import/Audio/impactMetal_000.ogg"), preload("res://import/Audio/impactMetal_002.ogg"), preload("res://import/Audio/impactMetal_003.ogg")]
const SND_DIG = preload("res://import/NenadSimic - Muffled Distant Explosion.wav")
const SND_SOLID = [preload("res://import/Audio/impactMetal_001.ogg"), preload("res://import/Audio/impactMetal_004.ogg")]
const SND_ADD = preload("res://import/Audio/slime_000.ogg")

const LIFE := 1.2
const MAX_DECALS := 32
static var _decals: Array = []
static var _scorch: Texture2D
static var _spark_mat: StandardMaterial3D
static var _puff_mats := {}
static var _spark_mesh: Mesh
static var _puff_mesh: Mesh

var age := 0.0
var light: OmniLight3D

static func spawn(parent: Node, pos: Vector3, normal: Vector3, kind: String, dir: Vector3) -> Node3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var fx = new()
	parent.add_child(fx)
	fx.global_position = pos + normal * 0.02
	fx._build(normal, kind, dir)
	return fx

static func _shared():
	if _spark_mat:
		return
	_spark_mat = StandardMaterial3D.new()
	_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_mat.vertex_color_use_as_albedo = true
	_spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	var q = QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	_spark_mesh = q
	var p = QuadMesh.new()
	p.size = Vector2(0.35, 0.35)
	_puff_mesh = p
	# Soft round scorch mark.
	var img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d = Vector2(x - 31.5, y - 31.5).length() / 32.0
			var n = 0.85 + 0.15 * sin(x * 1.7 + y * 0.9) * cos(y * 1.3 - x * 0.4)
			var a = clamp((1.0 - d) * 1.6, 0.0, 1.0) * n
			img.set_pixel(x, y, Color(0.05, 0.04, 0.03, a * 0.85))
	_scorch = ImageTexture.create_from_image(img)

static func _puff_mat(c: Color) -> StandardMaterial3D:
	var key = c.to_html()
	if key in _puff_mats:
		return _puff_mats[key]
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = c
	m.albedo_texture = _scorch_soft()
	_puff_mats[key] = m
	return m

static var _soft: Texture2D
static func _scorch_soft() -> Texture2D:
	if _soft:
		return _soft
	var img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d = Vector2(x - 15.5, y - 15.5).length() / 16.0
			img.set_pixel(x, y, Color(1, 1, 1, clamp(1.0 - d, 0.0, 1.0)))
	_soft = ImageTexture.create_from_image(img)
	return _soft

func _build(normal: Vector3, kind: String, dir: Vector3):
	_shared()
	# Bounce the sparks off the surface: reflect the incoming direction.
	var out = dir.bounce(normal).normalized() if dir.length() > 0.1 else normal
	out = (out + normal).normalized()

	var spark_col = Color(1.0, 0.75, 0.3)
	var puff_col = Color(0.45, 0.36, 0.25, 0.75)
	var n_sparks = 16
	var light_col = Color(1.0, 0.6, 0.25)
	var light_energy = 2.0
	match kind:
		"target":
			spark_col = Color(1.0, 0.9, 0.5)
			puff_col = Color(0.3, 0.3, 0.32, 0.6)
			n_sparks = 26
			light_energy = 4.0
		"dig":
			puff_col = Color(0.42, 0.33, 0.22, 0.85)
			n_sparks = 10
		"add":
			spark_col = Color(0.4, 1.0, 0.4)
			puff_col = Color(0.3, 0.7, 0.3, 0.6)
			light_col = Color(0.3, 1.0, 0.4)

	var sparks = CPUParticles3D.new()
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = n_sparks
	sparks.lifetime = 0.35
	sparks.mesh = _spark_mesh
	sparks.material_override = _spark_mat
	sparks.direction = out
	sparks.spread = 55.0
	sparks.initial_velocity_min = 2.0
	sparks.initial_velocity_max = 7.0
	sparks.gravity = Vector3(0, -9.8, 0)
	sparks.scale_amount_min = 0.6
	sparks.scale_amount_max = 1.4
	var ramp = Gradient.new()
	ramp.set_color(0, spark_col * 3.0)
	ramp.set_color(1, Color(spark_col.r, spark_col.g * 0.4, 0.0, 0.0))
	sparks.color_ramp = ramp
	sparks.local_coords = false
	add_child(sparks)
	sparks.emitting = true

	var puff = CPUParticles3D.new()
	puff.one_shot = true
	puff.explosiveness = 0.9
	puff.amount = 8 if kind == "dig" else 4
	puff.lifetime = 0.9
	puff.mesh = _puff_mesh
	puff.material_override = _puff_mat(puff_col)
	puff.direction = normal
	puff.spread = 35.0
	puff.initial_velocity_min = 0.3
	puff.initial_velocity_max = 1.6 if kind == "dig" else 0.8
	puff.gravity = Vector3(0, 0.3, 0)
	puff.damping_min = 1.5
	puff.damping_max = 2.5
	var sc = Curve.new()
	sc.add_point(Vector2(0, 0.4))
	sc.add_point(Vector2(1, 2.2 if kind == "dig" else 1.3))
	puff.scale_amount_curve = sc
	var pr = Gradient.new()
	pr.set_color(0, Color(1, 1, 1, 1))
	pr.set_color(1, Color(1, 1, 1, 0))
	puff.color_ramp = pr
	puff.local_coords = false
	add_child(puff)
	puff.emitting = true

	light = OmniLight3D.new()
	light.light_color = light_col
	light.light_energy = light_energy
	light.omni_range = 1.5
	light.position = normal * 0.15
	add_child(light)

	# Targets move, and dug terrain is gone, so scorch only static surfaces.
	if kind == "solid":
		_add_decal(normal)

	var snd = AudioStreamPlayer3D.new()
	match kind:
		"target":
			snd.stream = SND_TARGET.pick_random()
			snd.volume_db = -4.0
			snd.pitch_scale = randf_range(0.9, 1.15)
		"dig":
			snd.stream = SND_DIG
			snd.volume_db = -8.0
			snd.pitch_scale = randf_range(1.2, 1.5)
		"add":
			snd.stream = SND_ADD
			snd.volume_db = -6.0
		_:
			snd.stream = SND_SOLID.pick_random()
			snd.volume_db = -10.0
			snd.pitch_scale = randf_range(1.2, 1.5)
	snd.max_distance = 80.0
	snd.unit_size = 4.0
	snd.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	snd.bus = &"SFX"
	add_child(snd)
	snd.play()

func _add_decal(normal: Vector3):
	var d = Decal.new()
	d.texture_albedo = _scorch
	d.size = Vector3(0.3, 0.3, 0.3) * randf_range(0.8, 1.3)
	d.upper_fade = 0.5
	d.lower_fade = 0.5
	d.cull_mask = 1
	# Decals project along their local -Y: line it up with the surface normal.
	get_parent().add_child(d)
	var y = normal.normalized()
	var x = y.cross(Vector3.FORWARD if abs(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z = x.cross(y)
	d.global_transform = Transform3D(Basis(x, y, z).rotated(y, randf() * TAU), global_position)
	_decals.append(d)
	while _decals.size() > MAX_DECALS:
		var old = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func _process(delta):
	age += delta
	if light:
		light.light_energy = max(light.light_energy - delta * 30.0, 0.0)
	if age > LIFE:
		queue_free()
