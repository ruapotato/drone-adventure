extends RefCounted
## Batched low-poly building kit for the hive city, its districts, the
## finds and the captives: primitives merged into one ArrayMesh with per-part
## vertex colours. Colour alpha is the glow amount (hive_kit.gdshader), so
## chitin, neon trim and glowing windows all share ONE material and a whole
## district draws in a couple of calls.
##
##   var k = Kit.new()
##   k.add(Kit.box(Vector3(1, 2, 1)), Kit.at(Vector3(0, 1, 0)), Kit.CHITIN)
##   var mi = k.instance(120.0)   # MeshInstance3D, visibility range 120 m
##
## Collision: k.box_shape(...) / k.cyl_shape(...) collect shapes for one
## StaticBody3D (k.body()).

const KIT_SHADER = preload("res://features/hive/hive_kit.gdshader")

# Palette (alpha = glow).
const CHITIN := Color(0.16, 0.07, 0.15, 0.0)
const CHITIN_LT := Color(0.32, 0.16, 0.30, 0.0)
const BONE := Color(0.78, 0.72, 0.62, 0.0)
const TEAL := Color(0.15, 0.95, 0.75, 1.0)
const VIOLET := Color(0.55, 0.35, 1.0, 1.0)
const PINK := Color(1.0, 0.3, 0.8, 1.0)
const AMBER := Color(1.0, 0.65, 0.2, 1.0)
const LIME := Color(0.5, 1.0, 0.3, 1.0)
const GOLD := Color(1.0, 0.8, 0.25, 0.35)
const WHITE := Color(0.9, 0.9, 0.9, 0.0)
const RED := Color(0.85, 0.1, 0.1, 0.0)

static var _mat: ShaderMaterial = null
static var _arrays := {}

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
var shapes := []     # [Shape3D, Transform3D]


static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = KIT_SHADER
	return _mat


# --- Primitives (cached) ----------------------------------------------------------

static func box(size: Vector3) -> Array:
	return _prim("b%s" % size, func():
		var m = BoxMesh.new()
		m.size = size
		return m)

static func cyl(top: float, bottom: float, h: float, segs := 8) -> Array:
	return _prim("c%.2f_%.2f_%.2f_%d" % [top, bottom, h, segs], func():
		var m = CylinderMesh.new()
		m.top_radius = top
		m.bottom_radius = bottom
		m.height = h
		m.radial_segments = segs
		m.rings = 1
		return m)

static func sphere(r: float, segs := 10, rings := 5, h := -1.0) -> Array:
	return _prim("s%.2f_%d_%d_%.2f" % [r, segs, rings, h], func():
		var m = SphereMesh.new()
		m.radius = r
		m.height = r * 2.0 if h < 0.0 else h
		m.radial_segments = segs
		m.rings = rings
		return m)

static func torus(inner: float, outer: float, segs := 16) -> Array:
	return _prim("t%.2f_%.2f_%d" % [inner, outer, segs], func():
		var m = TorusMesh.new()
		m.inner_radius = inner
		m.outer_radius = outer
		m.rings = segs
		m.ring_segments = 6
		return m)

static func prism(size: Vector3) -> Array:
	return _prim("p%s" % size, func():
		var m = PrismMesh.new()
		m.size = size
		return m)

static func _prim(key: String, make: Callable) -> Array:
	if not _arrays.has(key):
		_arrays[key] = make.call().get_mesh_arrays()
	return _arrays[key]


static func at(pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	return Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)).scaled(scl), pos)


## Transform for a primitive whose Y axis runs from a to b (cylinders, struts).
static func between(a: Vector3, b: Vector3) -> Transform3D:
	var up = (b - a).normalized()
	var ref = Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT
	var x = ref.cross(up).normalized()
	var z = x.cross(up).normalized()
	return Transform3D(Basis(x, up, z), (a + b) * 0.5)


# --- Building ------------------------------------------------------------------------

func add(arr: Array, t: Transform3D, c: Color) -> void:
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


## A strut / cylinder of radius r from a to b.
func strut(a: Vector3, b: Vector3, r: float, c: Color, r2 := -1.0, segs := 6) -> void:
	var h = a.distance_to(b)
	if h < 0.01:
		return
	add(cyl(r if r2 < 0.0 else r2, r, h, segs), between(a, b), c)


func box_shape(size: Vector3, t: Transform3D) -> void:
	var s = BoxShape3D.new()
	s.size = size
	shapes.append([s, t])


func cyl_shape(r: float, h: float, t: Transform3D) -> void:
	var s = CylinderShape3D.new()
	s.radius = r
	s.height = h
	shapes.append([s, t])


## A cylinder shape whose axis runs from a to b (struts, ribs, chains).
func strut_shape(a: Vector3, b: Vector3, r: float) -> void:
	var h = a.distance_to(b)
	if h < 0.05:
		return
	cyl_shape(r, h, between(a, b))


func sphere_shape(r: float, t: Transform3D) -> void:
	var s = SphereShape3D.new()
	s.radius = r
	shapes.append([s, t])


func is_empty() -> bool:
	return verts.is_empty()


func mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, material())
	return m


func instance(vis_range := 160.0) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = vis_range
	mi.visibility_range_end_margin = 10.0
	return mi


## One StaticBody3D (layer 1) holding every collected shape, or null.
func body(body_name := "hive_city_body") -> StaticBody3D:
	if shapes.is_empty():
		return null
	var b = StaticBody3D.new()
	b.name = body_name
	for s in shapes:
		var cs = CollisionShape3D.new()
		cs.shape = s[0]
		cs.transform = s[1]
		b.add_child(cs)
	return b
