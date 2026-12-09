extends Node3D
## Creaky Manor's haunting: drifting bedsheet ghosts, bats under the attic
## roof, dust in the moonlight, portraits whose eyes follow the camera, the
## suits of armour turning their heads, the grandfather clock's tick.
##
## Drawn (and heard) only. Nothing here is on a physics layer, reads or
## changes the match, or uses the arena's random numbers: the drone, pellets,
## pilots' rays and routes cannot tell it is there. arena_geo_mansion.gd adds
## it under the venue's root, so it goes when the venue does; it is not made
## at all when the game runs without a display.

const Kit = preload("res://features/dogfight/mesh_kit.gd")

const MOTE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
varying float tw;
void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float id = float(INSTANCE_ID);
	c += vec3(sin(TIME * 0.21 + id * 1.3), sin(TIME * 0.13 + id * 2.1) * 0.5, cos(TIME * 0.17 + id * 0.7)) * 0.7;
	tw = 0.55 + 0.45 * sin(TIME * 0.9 + id * 3.7);
	vec4 v = VIEW_MATRIX * vec4(c, 1.0);
	v.xy += VERTEX.xy;
	POSITION = PROJECTION_MATRIX * v;
}
void fragment() {
	float d = length(UV - 0.5);
	ALBEDO = vec3(0.75, 0.82, 1.0);
	ALPHA = smoothstep(0.5, 0.15, d) * 0.5 * tw;
}
"""

const BAT_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
void vertex() {
	VERTEX.y += abs(VERTEX.x) * sin(TIME * 17.0 + float(INSTANCE_ID) * 2.3) * 0.7;
}
void fragment() {
	ALBEDO = vec3(0.035, 0.02, 0.05);
}
"""

var geo = null
var arena = null
var t := 0.0
var pupils: MultiMesh
var ghosts: MultiMesh
var bats: MultiMesh
var _ghost_paths: Array = []
var _bat_paths: Array = []
var _tick: AudioStreamPlayer3D
var _tick_t := 0.0
var _tock := false


func setup(p_geo) -> void:
	geo = p_geo
	arena = get_parent().get_parent() if get_parent() != null else null
	_make_pupils()
	_make_ghosts()
	_make_bats()
	_make_motes()
	_make_tick()


func _mmi(mm: MultiMesh, box: AABB) -> MultiMeshInstance3D:
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.layers = Kit.LAYER
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = box
	add_child(mmi)
	return mmi


func _make_pupils() -> void:
	var s = SphereMesh.new()
	s.radius = 0.014
	s.height = 0.028
	s.radial_segments = 6
	s.rings = 3
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.02, 0.02, 0.02)
	m.disable_fog = true
	s.material = m
	pupils = MultiMesh.new()
	pupils.transform_format = MultiMesh.TRANSFORM_3D
	pupils.mesh = s
	pupils.instance_count = geo.fx_eyes.size()
	_mmi(pupils, AABB(Vector3(-31, 0, -21), Vector3(62, 17, 42)))


func _make_ghosts() -> void:
	var k = Kit.new()
	var sheet = Color(0.9, 0.95, 1.0, 0.26)
	k.cyl("clear", Vector3.ZERO, Vector3(0, 1.15, 0), 0.5, Color(0.8, 0.9, 1.0, 0.06), 12, false, 0.3, sheet)
	k.sphere("clear", Vector3(0, 1.15, 0), 0.3, sheet, 10, 5, Vector3.ONE, true)
	for sx in [-1.0, 1.0]:
		k.sphere("clear", Vector3(sx * 0.11, 1.2, 0.26), 0.055, Color(0.02, 0.02, 0.05, 0.9), 6, 3, Vector3(1, 1.5, 1))
	k.sphere("clear", Vector3(0, 1.02, 0.3), 0.05, Color(0.02, 0.02, 0.05, 0.9), 6, 3, Vector3(1.2, 1.6, 1))
	# [kind, centre, radius x, radius z, height bob, speed, phase]: slow loops, each in one room.
	_ghost_paths = [
		["loop", Vector3(0, 9.4, 8), 4.2, 7.0, 0.5, 0.11, 0.0],          # round the grand hall's chandelier
		["line", Vector3(0, 6.9, -8), 22.0, 0.5, 0.2, 0.05, 1.0],        # up and down the long gallery, above head height
		["loop", Vector3(19, 4.5, 9), 3.2, 3.2, 0.2, 0.33, 2.0],         # still waltzing in the ballroom
		["loop", Vector3(18, 4.5, 9.6), 3.2, 3.2, 0.2, 0.33, 2.0 + PI],
		["eight", Vector3(0, 13.6, 0), 21.0, 12.0, 0.4, 0.045, 0.5],     # the attic
		["line", Vector3(2, 2.1, 17.5), 22.0, 0.8, 0.15, 0.04, 2.5],     # the vaults, along the far wall
		["loop", Vector3(20, 8.0, -15), 5.0, 2.6, 1.2, 0.09, 4.0],       # round the conservatory tree
	]
	ghosts = MultiMesh.new()
	ghosts.transform_format = MultiMesh.TRANSFORM_3D
	ghosts.mesh = k.build()
	ghosts.instance_count = _ghost_paths.size()
	_mmi(ghosts, AABB(Vector3(-31, 0, -21), Vector3(62, 17, 42)))


func _make_bats() -> void:
	var v = PackedVector3Array()
	for sx in [-1.0, 1.0]:
		v.append_array([Vector3(0, 0, -0.07), Vector3(sx * 0.3, 0, -0.02), Vector3(0, 0, 0.09)])
		v.append_array([Vector3(sx * 0.3, 0, -0.02), Vector3(sx * 0.17, 0, 0.1), Vector3(0, 0, 0.09)])
	v.append_array([Vector3(-0.035, 0.01, -0.1), Vector3(0.035, 0.01, -0.1), Vector3(0, 0.01, 0.12)])
	var arr = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sh = Shader.new()
	sh.code = BAT_SHADER
	var m = ShaderMaterial.new()
	m.shader = sh
	mesh.surface_set_material(0, m)
	var rng = RandomNumberGenerator.new()
	rng.seed = 1887
	for i in 14:
		# [centre, radius, speed (rad/s, signed), phase]: circles under the attic roof, between the tie beams.
		_bat_paths.append([Vector3(rng.randf_range(-24, 24), rng.randf_range(15.55, 15.8), rng.randf_range(-14, 14)), rng.randf_range(1.5, 4.5), rng.randf_range(0.7, 1.5) * (1.0 if i % 2 == 0 else -1.0), rng.randf() * TAU])
	bats = MultiMesh.new()
	bats.transform_format = MultiMesh.TRANSFORM_3D
	bats.mesh = mesh
	bats.instance_count = _bat_paths.size()
	_mmi(bats, AABB(Vector3(-31, 12, -21), Vector3(62, 5, 42)))


func _make_motes() -> void:
	if geo.fx_motes.is_empty():
		return
	var q = QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var sh = Shader.new()
	sh.code = MOTE_SHADER
	var m = ShaderMaterial.new()
	m.shader = sh
	q.material = m
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	var per = 14
	mm.instance_count = geo.fx_motes.size() * per
	var rng = RandomNumberGenerator.new()
	rng.seed = 31
	var i = 0
	for b in geo.fx_motes:
		var box: AABB = b
		for j in per:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, box.position + Vector3(rng.randf() * box.size.x, rng.randf() * box.size.y, rng.randf() * box.size.z)))
			i += 1
	_mmi(mm, AABB(Vector3(-31, 0, -21), Vector3(62, 17, 42)))


## The grandfather clock: a soft tick and tock, made here (no sound files).
func _make_tick() -> void:
	var n = 1400
	var data = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var x = float(i) / n
		var s = (sin(i * 0.9) * 0.6 + sin(i * 0.37) * 0.4) * exp(-x * 9.0) * 0.5
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = data
	_tick = AudioStreamPlayer3D.new()
	_tick.stream = w
	_tick.bus = &"SFX"
	_tick.volume_db = -14.0
	_tick.max_distance = 22.0
	_tick.unit_size = 4.0
	_tick.position = geo.fx_clock
	add_child(_tick)


func _ghost_at(p: Array, time: float) -> Transform3D:
	var c: Vector3 = p[1]
	var a = time * float(p[5]) * TAU + float(p[6])
	var pos = c
	var ahead = c
	var da = 0.02
	match str(p[0]):
		"loop":
			pos = c + Vector3(cos(a) * float(p[2]), 0, sin(a) * float(p[3]))
			ahead = c + Vector3(cos(a + da) * float(p[2]), 0, sin(a + da) * float(p[3]))
		"line":
			pos = c + Vector3(sin(a) * float(p[2]), 0, sin(a * 2.0) * float(p[3]))
			ahead = c + Vector3(sin(a + da) * float(p[2]), 0, sin((a + da) * 2.0) * float(p[3]))
		_:
			pos = c + Vector3(sin(a) * float(p[2]), 0, sin(a * 2.0) * float(p[3]))
			ahead = c + Vector3(sin(a + da) * float(p[2]), 0, sin((a + da) * 2.0) * float(p[3]))
	pos.y += sin(time * 0.9 + float(p[6])) * float(p[4])
	var dir = ahead - pos
	dir.y = 0.0
	var yaw = atan2(dir.x, dir.z) if dir.length() > 0.00001 else 0.0
	return Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3(1, 0, 0), 0.12), pos)


func _process(delta: float) -> void:
	if geo == null:
		return
	t += delta
	var cam: Camera3D = get_viewport().get_camera_3d()
	var here = global_position
	# Portraits: the pupils slide toward whoever is looking.
	if cam != null:
		var cl = cam.global_position - here
		for i in geo.fx_eyes.size():
			var e: Array = geo.fx_eyes[i]       # [position, normal, right, up]
			var to: Vector3 = cl - e[0]
			var depth = maxf(to.dot(e[1]), 0.6)
			var off = (Vector2(to.dot(e[2]), to.dot(e[3])) / depth).limit_length(1.0) * 0.016
			pupils.set_instance_transform(i, Transform3D(Basis.IDENTITY, e[0] + e[2] * off.x + e[3] * off.y + e[1] * 0.024))
	for i in _ghost_paths.size():
		ghosts.set_instance_transform(i, _ghost_at(_ghost_paths[i], t))
	for i in _bat_paths.size():
		var b: Array = _bat_paths[i]
		var a = t * float(b[2]) + float(b[3])
		var r: float = b[1]
		var pos = (b[0] as Vector3) + Vector3(cos(a) * r, sin(a * 3.0) * 0.08, sin(a) * r * 0.7)
		var yaw = atan2(-sin(a) * signf(b[2]), cos(a) * 0.7 * signf(b[2]))
		bats.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw + PI), pos))
	# The suits of armour: the helmet turns to watch the nearest whoop; now and then something lights up behind the visor.
	for i in geo.fx_suits.size():
		var s: Array = geo.fx_suits[i]          # [helmet node, visor glow node, neck position]
		var head: Node3D = s[0]
		if not is_instance_valid(head):
			continue
		var neck: Vector3 = s[2]
		var best = INF
		var look = Vector3.INF
		if arena != null and is_instance_valid(arena):
			for f in arena.fighters:
				if is_instance_valid(f) and f.alive:
					var p: Vector3 = f.pos() - here
					var d = p.distance_to(neck)
					if d < best:
						best = d
						look = p
		if look == Vector3.INF and cam != null:
			look = cam.global_position - here
			best = look.distance_to(neck)
		var want = 0.0
		if look != Vector3.INF and best < 30.0:
			want = clampf(atan2(look.x - neck.x, look.z - neck.z), -1.9, 1.9)
		head.rotation.y = move_toward(head.rotation.y, want, delta * 1.1)
		head.rotation.x = sin(t * 0.31 + i * 2.0) * 0.03
		var glow: Node3D = s[1]
		glow.visible = best < 5.0 or sin(t * 0.37 + i * 2.6) > 0.72
	# Tick... tock.
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = 1.0
		_tock = not _tock
		if _tick != null and arena != null and is_instance_valid(arena) and not arena.mute and arena.state != "board":
			_tick.pitch_scale = 0.85 if _tock else 1.0
			_tick.play()
