extends RefCounted
## Builds one merged ArrayMesh (one surface per material) out of primitive
## pieces, so a whole landmark is a single MeshInstance3D / few draw calls.
## Optionally adds a matching collision shape to a StaticBody3D per piece.

## Used on worker threads too (features/wilds): the meshes come from
## offthread.gd (plain X.new() except in headless runs).

const Offthread = preload("res://features/indoor/offthread.gd")

var _tools := {}   # Material -> SurfaceTool
var _order := []   # Materials in first-use order
var body: StaticBody3D = null

static var _mat_cache := {}


static func mat(color: Color, emission := 0.0, roughness := 0.85, metallic := 0.0) -> StandardMaterial3D:
	var key = "%s|%s|%s|%s" % [color.to_html(), emission, roughness, metallic]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	_mat_cache[key] = m
	return m


static func glass(color: Color, emission := 1.5) -> StandardMaterial3D:
	var key = "glass|%s|%s" % [color.to_html(), emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = Color(color.r, color.g, color.b)
	m.emission_energy_multiplier = emission
	m.roughness = 0.1
	_mat_cache[key] = m
	return m


func add(mesh: Mesh, xform: Transform3D, material: Material) -> void:
	var st: SurfaceTool = _tools.get(material)
	if st == null:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[material] = st
		_order.append(material)
	st.append_from(mesh, 0, xform)


func commit() -> ArrayMesh:
	var am = Offthread.array_mesh()
	for m in _order:
		var st: SurfaceTool = _tools[m]
		st.commit(am)
		am.surface_set_material(am.get_surface_count() - 1, m)
	return am


# Physics shapes must not be scaled, so the scale is baked into the shape
# size and stripped from the collider transform.
func _collide(shape: Shape3D, xform: Transform3D) -> void:
	if body == null:
		return
	var sc = xform.basis.get_scale()
	if shape is BoxShape3D:
		shape.size *= sc
	elif shape is CylinderShape3D:
		shape.radius *= min(sc.x, sc.z)
		shape.height *= sc.y
	elif shape is SphereShape3D:
		shape.radius *= min(sc.x, min(sc.y, sc.z))
	var cs = CollisionShape3D.new()
	cs.shape = shape
	cs.transform = Transform3D(xform.basis.orthonormalized(), xform.origin)
	body.add_child(cs)


# --- Primitive helpers (all positions in the landmark's local space) --------

func box(size: Vector3, xform: Transform3D, material: Material, collide := true) -> void:
	var m: BoxMesh = Offthread.make(&"BoxMesh")
	m.size = size
	add(m, xform, material)
	if collide:
		var s = BoxShape3D.new()
		s.size = size
		_collide(s, xform)


func cyl(top_r: float, bottom_r: float, height: float, xform: Transform3D, material: Material, segments := 8, collide := true) -> void:
	var m: CylinderMesh = Offthread.make(&"CylinderMesh")
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	add(m, xform, material)
	if collide:
		if min(top_r, bottom_r) < max(top_r, bottom_r) * 0.7:
			# Tapered: a convex hull of the mesh, so cones aren't fat walls.
			var pts = PackedVector3Array()
			var sc = xform.basis.get_scale()
			for v in m.get_faces():
				pts.append(v * sc)
			var cs = ConvexPolygonShape3D.new()
			cs.points = pts
			_collide(cs, Transform3D(xform.basis.orthonormalized(), xform.origin))
		else:
			var s = CylinderShape3D.new()
			s.height = height
			s.radius = max(top_r, bottom_r) * 0.92
			_collide(s, xform)


func sphere(radius: float, xform: Transform3D, material: Material, segments := 7, collide := true, hemisphere := false) -> void:
	var m: SphereMesh = Offthread.make(&"SphereMesh")
	m.radius = radius
	m.height = radius * (1.0 if hemisphere else 2.0)
	m.is_hemisphere = hemisphere
	m.radial_segments = segments
	m.rings = max(2, segments / 2)
	add(m, xform, material)
	if collide and not hemisphere:
		var s = SphereShape3D.new()
		s.radius = radius * 0.95
		_collide(s, xform)


func torus(inner_r: float, outer_r: float, xform: Transform3D, material: Material, segments := 16) -> void:
	var m: TorusMesh = Offthread.make(&"TorusMesh")
	m.inner_radius = inner_r
	m.outer_radius = outer_r
	m.rings = segments
	m.ring_segments = 6
	add(m, xform, material)


## A square beam from a to b (thickness t), e.g. tower legs and braces.
func beam(a: Vector3, b: Vector3, t: float, material: Material, collide := true) -> void:
	var d = b - a
	var length = d.length()
	if length < 0.001:
		return
	var y = d / length
	var x = y.cross(Vector3.FORWARD if abs(y.dot(Vector3.UP)) > 0.9 else Vector3.UP).normalized()
	var z = x.cross(y).normalized()
	var xf = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	box(Vector3(t, length, t), xf, material, collide)


static func at(pos: Vector3, rot_deg := Vector3.ZERO, scale := Vector3.ONE) -> Transform3D:
	var b = Basis.from_euler(rot_deg * (PI / 180.0)) * Basis.from_scale(scale)
	return Transform3D(b, pos)
