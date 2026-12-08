extends RefCounted
## A tiny mesh builder: boxes, tubes, rings and balls with a colour per
## vertex, collected into a few surfaces ("matte", "glow", "clear") so a
## whole gym is three draw calls. build() returns one ArrayMesh.

const LAYER := 1 << 11            # render layer 12: only the arena's own lights reach it

var _v := {}
var _n := {}
var _c := {}

static var _mats := {}


## Shared materials. matte: lit, colour from the vertices. glow: unshaded and
## emissive (neon, lamps, LEDs). clear: see-through (bubbles, nets).
static func material(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	if key == "glow" or key == "glow_dim" or key == "lamp":
		var sh = Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded, fog_disabled;\nuniform float energy = 2.2;\nvoid fragment() {\n\tALBEDO = pow(COLOR.rgb, vec3(2.2)) * energy;\n}\n"
		var sm = ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("energy", 2.2 if key == "glow" else (1.6 if key == "lamp" else 1.0))
		_mats[key] = sm
		return sm
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.disable_fog = true
	if key == "matte2":
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.9
	elif key == "clear":
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	else:
		m.roughness = 0.85
		m.metallic = 0.0
		m.metallic_specular = 0.25
	_mats[key] = m
	return m


func _tri(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	if not _v.has(key):
		_v[key] = PackedVector3Array()
		_n[key] = PackedVector3Array()
		_c[key] = PackedColorArray()
	# Godot's front face winds clockwise: flip if this one does not.
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		_v[key].append(a); _v[key].append(c); _v[key].append(b)
		_n[key].append(na); _n[key].append(nc); _n[key].append(nb)
		_c[key].append(ca); _c[key].append(cc); _c[key].append(cb)
	else:
		_v[key].append(a); _v[key].append(b); _v[key].append(c)
		_n[key].append(na); _n[key].append(nb); _n[key].append(nc)
		_c[key].append(ca); _c[key].append(cb); _c[key].append(cc)


## A flat four-cornered face (corners in order round the edge).
func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ca: Color, cb = null, cc = null, cd = null) -> void:
	var c2: Color = ca if cb == null else cb
	var c3: Color = ca if cc == null else cc
	var c4: Color = ca if cd == null else cd
	_tri(key, a, b, c, n, n, n, ca, c2, c3)
	_tri(key, a, c, d, n, n, n, ca, c3, c4)


## A box. `shade` darkens the bottom edge a little (a cheap grounded look).
## inside = true: faces point inward (a room).
func box(key: String, centre: Vector3, size: Vector3, col: Color, basis := Basis.IDENTITY, shade := 0.8, inside := false) -> void:
	var h = size * 0.5
	var lo = Color(col.r * shade, col.g * shade, col.b * shade, col.a)
	for axis in 3:
		for s in [-1.0, 1.0]:
			var n = Vector3.ZERO
			n[axis] = s
			var u = Vector3.ZERO
			var w = Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			w[(axis + 2) % 3] = 1.0
			var pts = []
			var cols = []
			for k in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
				var p = n * h + u * h * k[0] + w * h * k[1]
				pts.append(centre + basis * p)
				cols.append(lo if p.y < 0.0 else col)
			var wn = (basis * n) * (-1.0 if inside else 1.0)
			if axis == 1:
				cols = [col, col, col, col] if s > 0.0 else [lo, lo, lo, lo]
			quad(key, pts[0], pts[1], pts[2], pts[3], wn, cols[0], cols[1], cols[2], cols[3])


## A tube from a to b (r2 < 0: same radius at both ends).
func cyl(key: String, a: Vector3, b: Vector3, r: float, col: Color, segs := 10, caps := true, r2 := -1.0, col2 = null) -> void:
	if r2 < 0.0:
		r2 = r
	var cb: Color = col if col2 == null else col2
	var axis = (b - a)
	if axis.length() < 0.0001:
		return
	axis = axis.normalized()
	var side = axis.cross(Vector3.UP)
	if side.length() < 0.01:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var fwd = side.cross(axis).normalized()
	for i in segs:
		var a0 = i * TAU / segs
		var a1 = (i + 1) * TAU / segs
		var d0 = side * cos(a0) + fwd * sin(a0)
		var d1 = side * cos(a1) + fwd * sin(a1)
		_tri(key, a + d0 * r, a + d1 * r, b + d1 * r2, d0, d1, d1, col, col, cb)
		_tri(key, a + d0 * r, b + d1 * r2, b + d0 * r2, d0, d1, d0, col, cb, cb)
		if caps:
			_tri(key, a, a + d0 * r, a + d1 * r, -axis, -axis, -axis, col, col, col)
			_tri(key, b, b + d0 * r2, b + d1 * r2, axis, axis, axis, cb, cb, cb)


## A ring of radius R (tube radius r) in the basis' XY plane (its axis is
## basis.z). arc < TAU from angle a0: an arch.
func torus(key: String, centre: Vector3, basis: Basis, R: float, r: float, col: Color, segs := 20, tube := 6, a0 := 0.0, arc := TAU, col2 = null) -> void:
	var cb: Color = col if col2 == null else col2
	for i in segs:
		var t0 = a0 + arc * i / segs
		var t1 = a0 + arc * (i + 1) / segs
		var c0 = basis * Vector3(cos(t0), sin(t0), 0.0)
		var c1 = basis * Vector3(cos(t1), sin(t1), 0.0)
		var cc: Color = col if i % 2 == 0 else cb
		for j in tube:
			var p0 = j * TAU / tube
			var p1 = (j + 1) * TAU / tube
			var n00 = c0 * cos(p0) + basis.z * sin(p0)
			var n01 = c0 * cos(p1) + basis.z * sin(p1)
			var n10 = c1 * cos(p0) + basis.z * sin(p0)
			var n11 = c1 * cos(p1) + basis.z * sin(p1)
			var v00 = centre + c0 * R + n00 * r
			var v01 = centre + c0 * R + n01 * r
			var v10 = centre + c1 * R + n10 * r
			var v11 = centre + c1 * R + n11 * r
			_tri(key, v00, v10, v11, n00, n10, n11, cc, cc, cc)
			_tri(key, v00, v11, v01, n00, n11, n01, cc, cc, cc)


## A ball (or, with `scale`, an egg). top_only: a dome.
func sphere(key: String, centre: Vector3, r: float, col: Color, segs := 10, rings := 6, scale := Vector3.ONE, top_only := false, col2 = null, inside := false) -> void:
	var cb: Color = col if col2 == null else col2
	var lat0 = 0.0 if top_only else -PI * 0.5
	for i in rings:
		var la0 = lerpf(lat0, PI * 0.5, float(i) / rings)
		var la1 = lerpf(lat0, PI * 0.5, float(i + 1) / rings)
		for j in segs:
			var lo0 = j * TAU / segs
			var lo1 = (j + 1) * TAU / segs
			var n00 = Vector3(cos(la0) * cos(lo0), sin(la0), cos(la0) * sin(lo0))
			var n01 = Vector3(cos(la0) * cos(lo1), sin(la0), cos(la0) * sin(lo1))
			var n10 = Vector3(cos(la1) * cos(lo0), sin(la1), cos(la1) * sin(lo0))
			var n11 = Vector3(cos(la1) * cos(lo1), sin(la1), cos(la1) * sin(lo1))
			var cc: Color = col if j % 2 == 0 else cb
			var k = -1.0 if inside else 1.0
			_tri(key, centre + n00 * r * scale, centre + n10 * r * scale, centre + n11 * r * scale, n00 * k, n10 * k, n11 * k, cc, cc, cc)
			if i > 0 or top_only:
				_tri(key, centre + n00 * r * scale, centre + n11 * r * scale, centre + n01 * r * scale, n00 * k, n11 * k, n01 * k, cc, cc, cc)


func build() -> ArrayMesh:
	var mesh = ArrayMesh.new()
	for key in _v:
		if _v[key].is_empty():
			continue
		var arr = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = _v[key]
		arr[Mesh.ARRAY_NORMAL] = _n[key]
		arr[Mesh.ARRAY_COLOR] = _c[key]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(key))
	return mesh


## Drops the shared materials (when the arena is torn down).
static func clear_cache() -> void:
	_mats.clear()


## The mesh as a node on the arena's render layer, no shadows.
func instance(node_name := "mesh") -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = build()
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mi
