extends Node3D
## A Glonk: a sugar-dusted gumdrop person about 1.1 m tall, with eye
## stalks, a little mouth, stubby arms and a lab coat collar. Stands in for
## features/people's Person in the Candy City (same small API: preset, seed,
## look_range, greet_range, talk_for(), wave(), cheer(), duck()).

const COLORS := [Color(1.0, 0.36, 0.55), Color(0.4, 0.85, 0.55), Color(1.0, 0.8, 0.25),
	Color(0.45, 0.65, 1.0), Color(0.75, 0.5, 1.0), Color(1.0, 0.55, 0.3), Color(0.35, 0.85, 0.85)]

var preset := "alien"
var seed := 0
var look_range := 16.0
var greet_range := 8.0
var auto_greet := true
var look_at_camera := true
## How far away it is drawn (the ones indoors: much nearer).
var see := 120.0
## One of a crowd (a choir, a queue, a class): the whole body is one mesh
## (4 draw calls instead of about 15). The eyes do not follow the drone.
var simple := false
var _animating := true

func set_animating(on: bool) -> void:
	_animating = on
	set_process(on)

var _body: Node3D
var _mouth: MeshInstance3D
var _arms: Array = []
var _eyes: Array = []
var _drone: Node3D
var _t := 0.0
var _talk := 0.0
var _wave := 0.0
var _hop := 0.0
var _duck := 0.0
var _greeted := false
var _yaw0 := 0.0
static var _sugar: ShaderMaterial = null


func _ready() -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(seed) + 77
	_t = rng.randf() * 10.0
	var col: Color = COLORS[rng.randi() % COLORS.size()]
	var h = rng.randf_range(0.95, 1.2)
	var w = rng.randf_range(0.75, 0.95)
	_body = Node3D.new()
	add_child(_body)
	if simple:
		_build_simple(col, h, w)
		return
	# Gumdrop: a tapered cylinder with a domed top.
	var jelly = StandardMaterial3D.new()
	jelly.albedo_color = Color(col.r, col.g, col.b, 0.93)
	jelly.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	jelly.roughness = 0.35
	jelly.rim_enabled = true
	jelly.rim = 0.6
	jelly.rim_tint = 0.4
	jelly.emission_enabled = true
	jelly.emission = col * 0.18
	var base = CylinderMesh.new()
	base.bottom_radius = w * 0.5
	base.top_radius = w * 0.36
	base.height = h * 0.7
	base.radial_segments = 14
	_add(_body, base, Vector3(0, h * 0.35, 0), jelly)
	var top = SphereMesh.new()
	top.radius = w * 0.36
	top.height = w * 0.5
	top.is_hemisphere = true
	top.radial_segments = 14
	top.rings = 5
	_add(_body, top, Vector3(0, h * 0.7, 0), jelly)
	# Sugar dusting: little white grains around the body.
	var sugar = StandardMaterial3D.new()
	sugar.albedo_color = Color(1, 1, 1)
	sugar.roughness = 0.2
	var grain = BoxMesh.new()
	grain.size = Vector3.ONE * 0.03
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = grain
	mm.instance_count = 70
	for i in 70:
		var a = rng.randf() * TAU
		var y = rng.randf() * h * 0.92
		var r = lerpf(w * 0.5, w * 0.36, clampf(y / (h * 0.7), 0.0, 1.0))
		if y > h * 0.7:
			r = w * 0.36 * sqrt(maxf(1.0 - pow((y - h * 0.7) / (w * 0.25), 2.0), 0.0))
		var b = Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, 0))
		mm.set_instance_transform(i, Transform3D(b, Vector3(cos(a) * r, y, sin(a) * r)))
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = sugar
	mmi.visibility_range_end = minf(see, 60.0)
	_body.add_child(mmi)
	# Eye stalks.
	var dark = StandardMaterial3D.new()
	dark.albedo_color = Color(0.08, 0.06, 0.1)
	var white = StandardMaterial3D.new()
	white.albedo_color = Color(1, 1, 1)
	white.roughness = 0.15
	for s in [-1.0, 1.0]:
		var stalk = Node3D.new()
		stalk.position = Vector3(s * w * 0.14, h * 0.9, w * 0.1)
		_body.add_child(stalk)
		var st = CylinderMesh.new()
		st.top_radius = 0.018
		st.bottom_radius = 0.025
		st.height = 0.22
		_add(stalk, st, Vector3(0, 0.11, 0), jelly)
		var eye = SphereMesh.new()
		eye.radius = 0.075
		eye.height = 0.15
		eye.radial_segments = 10
		eye.rings = 6
		_add(stalk, eye, Vector3(0, 0.26, 0), white)
		var pupil = SphereMesh.new()
		pupil.radius = 0.035
		pupil.height = 0.07
		pupil.radial_segments = 8
		pupil.rings = 4
		_add(stalk, pupil, Vector3(0, 0.26, 0.055), dark)
		_eyes.append(stalk)
	# Mouth.
	var mo = SphereMesh.new()
	mo.radius = 0.07
	mo.height = 0.07
	mo.radial_segments = 10
	mo.rings = 4
	_mouth = _add(_body, mo, Vector3(0, h * 0.58, w * 0.4), dark)
	_mouth.scale = Vector3(1.4, 0.35, 0.5)
	# Stubby arms.
	for s in [-1.0, 1.0]:
		var arm = Node3D.new()
		arm.position = Vector3(s * w * 0.43, h * 0.5, 0.05)
		_body.add_child(arm)
		var am = CapsuleMesh.new()
		am.radius = 0.055
		am.height = 0.3
		var mi = _add(arm, am, Vector3(s * 0.12, -0.05, 0), jelly)
		mi.rotation.z = s * 1.1
		_arms.append(arm)
	# Lab-coat collar and a pocket pen: they are researchers.
	var collar = TorusMesh.new()
	collar.outer_radius = w * 0.42
	collar.inner_radius = w * 0.34
	collar.rings = 14
	collar.ring_segments = 5
	var cm = _add(_body, collar, Vector3(0, h * 0.66, 0), white)
	cm.scale.y = 0.6
	if rng.randf() < 0.6:
		var glasses = TorusMesh.new()
		glasses.outer_radius = 0.1
		glasses.inner_radius = 0.085
		glasses.rings = 10
		glasses.ring_segments = 4
		for e in _eyes:
			var g = _add(e, glasses, Vector3(0, 0.26, 0.05), dark)
			g.rotation.x = PI / 2.0
	_yaw0 = rotation.y


static var _simple_mat: StandardMaterial3D = null

func _build_simple(col: Color, h: float, w: float) -> void:
	var bits = preload("res://features/candy_city/candy_breakables.gd").MeshBits.new()
	var white = Color(1, 1, 1)
	var dark = Color(0.08, 0.06, 0.1)
	bits.cyl(Vector3.ZERO, w * 0.5, h * 0.7, col, "taper")
	bits.p("dome", Transform3D(Basis.from_scale(Vector3(w * 0.62, w * 0.5, w * 0.62)), Vector3(0, h * 0.7, 0)), col)
	bits.p("torus", Transform3D(Basis.from_scale(Vector3(w * 0.84, w * 0.5, w * 0.84)), Vector3(0, h * 0.66, 0)), white)
	for s in [-1.0, 1.0]:
		var foot = Vector3(s * w * 0.14, h * 0.9, w * 0.1)
		bits.cyl(foot, 0.022, 0.22, col)
		bits.sph(foot + Vector3(0, 0.26, 0), Vector3.ONE * 0.15, white)
		bits.sph(foot + Vector3(0, 0.26, 0.055), Vector3.ONE * 0.07, dark)
	if _simple_mat == null:
		_simple_mat = StandardMaterial3D.new()
		_simple_mat.vertex_color_use_as_albedo = true
		_simple_mat.roughness = 0.35
		_simple_mat.rim_enabled = true
		_simple_mat.rim = 0.6
		_simple_mat.rim_tint = 0.4
	_add(_body, bits.commit(), Vector3.ZERO, _simple_mat)
	var dm = StandardMaterial3D.new()
	dm.albedo_color = dark
	var mo = SphereMesh.new()
	mo.radius = 0.07
	mo.height = 0.07
	mo.radial_segments = 8
	mo.rings = 3
	_mouth = _add(_body, mo, Vector3(0, h * 0.58, w * 0.4), dm)
	_mouth.scale = Vector3(1.4, 0.35, 0.5)
	var jm = StandardMaterial3D.new()
	jm.albedo_color = col
	jm.roughness = 0.35
	for s in [-1.0, 1.0]:
		var arm = Node3D.new()
		arm.position = Vector3(s * w * 0.43, h * 0.5, 0.05)
		_body.add_child(arm)
		var am = CapsuleMesh.new()
		am.radius = 0.055
		am.height = 0.3
		am.radial_segments = 6
		am.rings = 2
		var mi = _add(arm, am, Vector3(s * 0.12, -0.05, 0), jm)
		mi.rotation.z = s * 1.1
		_arms.append(arm)
	_yaw0 = rotation.y


func _add(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	mi.visibility_range_end = see
	parent.add_child(mi)
	return mi


func talk_for(seconds: float) -> void:
	_talk = maxf(_talk, seconds)

func wave() -> void:
	_wave = 1.6

func cheer() -> void:
	_hop = 1.8
	_wave = 1.8

func duck() -> void:
	_duck = 0.8


func _process(delta: float) -> void:
	if _drone == null or not is_instance_valid(_drone):
		_drone = get_tree().root.find_child("drone", true, false) if is_inside_tree() else null
		if _drone == null:
			return
	var to = _drone.global_position - global_position
	var dist = to.length()
	if dist > 60.0:
		return
	_t += delta
	_talk = maxf(_talk - delta, 0.0)
	_wave = maxf(_wave - delta, 0.0)
	_hop = maxf(_hop - delta, 0.0)
	_duck = maxf(_duck - delta, 0.0)
	# Turn to watch the drone; greet it once when it comes close.
	if dist < look_range and look_at_camera:
		var want = atan2(to.x, to.z) - (get_parent().global_rotation.y if get_parent() is Node3D else 0.0)
		rotation.y = lerp_angle(rotation.y, want, 1.0 - exp(-delta * 4.0))
		for e in _eyes:
			e.rotation.x = lerpf(e.rotation.x, clampf(-atan2(to.y - 1.0, maxf(Vector2(to.x, to.z).length(), 0.5)), -0.7, 0.5), 1.0 - exp(-delta * 6.0))
		if dist < greet_range and not _greeted and auto_greet:
			_greeted = true
			wave()
	else:
		rotation.y = lerp_angle(rotation.y, _yaw0, 1.0 - exp(-delta * 2.0))
		if dist > greet_range * 2.5:
			_greeted = false
	# Jelly wobble: idle breathing, bigger when talking; hop when cheering.
	var wob = sin(_t * 2.2) * 0.03 + (sin(_t * 13.0) * 0.06 if _talk > 0.0 else 0.0)
	var squash = 1.0 + wob - (0.35 if _duck > 0.0 else 0.0)
	var hop = absf(sin(_hop * 7.0)) * 0.35 if _hop > 0.0 else 0.0
	_body.scale = _body.scale.lerp(Vector3(2.0 - squash, squash, 2.0 - squash), 1.0 - exp(-delta * 14.0))
	_body.position.y = hop
	_mouth.scale.y = 0.35 + (absf(sin(_t * 11.0)) * 0.9 if _talk > 0.0 else 0.0)
	for i in _arms.size():
		var s = -1.0 if i == 0 else 1.0
		var up = (1.9 + sin(_t * 12.0) * 0.5) if (_wave > 0.0 and (i == 1 or _hop > 0.0)) else sin(_t * 1.7 + i) * 0.12
		_arms[i].rotation.z = lerpf(_arms[i].rotation.z, s * up, 1.0 - exp(-delta * 10.0))
	for e in _eyes:
		e.rotation.z = sin(_t * 1.3 + e.position.x * 9.0) * 0.08
