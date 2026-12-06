extends RefCounted
## Builds cheap low-poly animal meshes out of primitives, merged into one
## ArrayMesh per part (one draw call) with per-part vertex colours.
## Meshes are cached per name so every rabbit shares the same mesh.

static var _cache := {}
static var _material: StandardMaterial3D = null
static var _sounds := {}


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.9
	return _material


static func sphere(r: float, h: float = -1.0) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0 if h < 0.0 else h
	m.radial_segments = 8
	m.rings = 4
	return m


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 6
	m.rings = 1
	return m


static func xf(pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(rot_deg * (PI / 180.0)).scaled(scl)
	return Transform3D(b, pos)


## parts: Array of [PrimitiveMesh, Transform3D, Color]
static func merge(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for part in parts:
		var arr: Array = (part[0] as PrimitiveMesh).get_mesh_arrays()
		var t: Transform3D = part[1]
		var c: Color = part[2]
		var nb: Basis = t.basis.inverse().transposed()
		var base := verts.size()
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in pv.size():
			verts.append(t * pv[i])
			normals.append((nb * pn[i]).normalized())
			colors.append(c)
		var pi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in pi:
			indices.append(base + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material())
	return mesh


static func instance(mesh_name: String, parts_fn: Callable) -> MeshInstance3D:
	if not _cache.has(mesh_name):
		_cache[mesh_name] = merge(parts_fn.call())
	var mi := MeshInstance3D.new()
	mi.mesh = _cache[mesh_name]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mi


## A floating, always-readable marker ("!" over a cat, "?" over a duckling).
static func marker(text: String, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0)
	# Matches the unified HUD (features/ui): smaller, so a field of ducklings
	# doesn't turn into a wall of "?" over the FPV view.
	l.outline_size = 10
	l.font_size = 48
	l.pixel_size = 0.0009
	l.fixed_size = true
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.visible = false
	return l


## Tiny synthesized sounds so we don't depend on new audio assets.
## f0 -> f1 Hz sweep, with optional noise mix (0..1) and tremolo (Hz).
static func chirp(key: String, f0: float, f1: float, dur: float, noise := 0.0, trem := 0.0) -> AudioStreamWAV:
	if _sounds.has(key):
		return _sounds[key]
	var rate := 22050
	var n := int(dur * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var sum := 0.0
	for i in n:
		var t := float(i) / n
		var f: float = lerp(f0, f1, t)
		phase += TAU * f / rate
		var env := minf(t * 12.0, 1.0) * pow(1.0 - t, 1.5)
		var s := sin(phase) * (1.0 - noise) + randf_range(-1.0, 1.0) * noise
		if trem > 0.0:
			s *= 0.6 + 0.4 * sin(TAU * trem * t * dur)
		var v := int(clampf(s * env * 0.6, -1.0, 1.0) * 32767.0)
		sum += (v / 32767.0) * (v / 32767.0)
		data.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	# Loudness normalisation: these chirps measure -14.5 (peep) to -21.9
	# (quack) dBFS RMS. player() adds this so every chirp starts from -20 dBFS
	# and the caller's db is a relative level.
	w.set_meta("norm_db", -20.0 - linear_to_db(sqrt(sum / maxf(n, 1))))
	_sounds[key] = w
	return w


static func player(stream: AudioStream, db := -6.0, max_dist := 40.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db + float(stream.get_meta("norm_db", 0.0))
	p.max_distance = max_dist
	p.unit_size = 4.0
	p.bus = &"Ambience"
	return p
