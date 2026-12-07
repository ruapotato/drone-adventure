extends RefCounted
## Batching builder for the Candy City. Everything static is drawn as
## MultiMesh instances of a handful of unit primitives (box, sphere,
## cylinder, cone, taper, dome, torus, prism...), each with its own transform
## and colour: an island with a few hundred pieces is ~10 draw calls and
## costs almost nothing to build (no vertex work in script).
##
##   var k = CandyKit.new(island_root)
##   k.cyl(base, radius, height, color)          # far set (seen from the ground)
##   k.sph(centre, Vector3 size, color, true)    # detail set (hidden past DETAIL_RANGE)
##   k.col_cyl(base, radius, height)             # collision, one StaticBody3D
##   k.commit()
## Coordinates are local to the root. Cylinders, cones, tapers and domes are
## placed by the centre of their BASE; boxes, spheres, tori and prisms by
## their centre. Surfaces: "candy" (glossy), "matte" (cookie, gingerbread),
## "glass" (see-through), "glow" (unshaded).

const DETAIL_RANGE := 170.0
const FAR_RANGE := 2600.0

static var _meshes := {}
static var _mats := {}

var root: Node3D
var body: StaticBody3D = null
var _inst := {}     # "mesh|surf|d" -> [[xf...], [color...]]


func _init(target: Node3D) -> void:
	root = target


# --- Primitives ---------------------------------------------------------------------

func add(mesh: String, xf: Transform3D, col: Color, detail := false, surf := "candy") -> void:
	var key = mesh + "|" + surf + ("|d" if detail else "|f")
	var e = _inst.get(key)
	if e == null:
		e = [[], []]
		_inst[key] = e
	e[0].append(xf)
	e[1].append(col)


func box(c: Vector3, size: Vector3, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	add("box", Transform3D(bs.scaled_local(size), c), col, detail, surf)


func sph(c: Vector3, size, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	var s: Vector3 = size if size is Vector3 else Vector3.ONE * float(size) * 2.0
	add("sph", Transform3D(bs.scaled_local(s), c), col, detail, surf)


func _based(mesh: String, base: Vector3, r: float, h: float, col: Color, detail: bool, surf: String, bs: Basis) -> void:
	add(mesh, Transform3D(bs.scaled_local(Vector3(r * 2.0, h, r * 2.0)), base + bs.y * (h * 0.5)), col, detail, surf)


func cyl(base: Vector3, r: float, h: float, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	_based("cyl", base, r, h, col, detail, surf, bs)


## A smooth, many-sided cylinder (island decks, cake tiers).
func disc(base: Vector3, r: float, h: float, col: Color, detail := false, surf := "candy") -> void:
	_based("disc", base, r, h, col, detail, surf, Basis())


func cone(base: Vector3, r: float, h: float, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	_based("cone", base, r, h, col, detail, surf, bs)


## Top radius = 0.6 x the base radius.
func taper(base: Vector3, r: float, h: float, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	_based("taper", base, r, h, col, detail, surf, bs)


func dome(base: Vector3, r: float, h: float, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	add("dome", Transform3D(bs.scaled_local(Vector3(r * 2.0, h * 2.0, r * 2.0)), base), col, detail, surf)


## Ring in the plane across bs.y (default: lying flat). `fat` = donut.
func torus(c: Vector3, r: float, col: Color, detail := false, surf := "candy", bs := Basis(), fat := false, thick := 1.0) -> void:
	add("donut" if fat else "torus", Transform3D(bs.scaled_local(Vector3(r * 2.0, r * 2.0 * thick, r * 2.0)), c), col, detail, surf)


func prism(c: Vector3, size: Vector3, col: Color, detail := false, surf := "candy", bs := Basis()) -> void:
	add("prism", Transform3D(bs.scaled_local(size), c), col, detail, surf)


## Cylinder from p0 to p1.
func tube(p0: Vector3, p1: Vector3, r: float, col: Color, detail := false, surf := "candy") -> void:
	var d = p1 - p0
	var l = d.length()
	if l < 0.001:
		return
	_based("cyl", p0, r, l, col, detail, surf, up_basis(d / l))


## Candy-cane striped tube: alternating colours along its length.
func cane(p0: Vector3, p1: Vector3, r: float, stripe := 0.5, detail := false, a := Color(0.95, 0.12, 0.2), b := Color(1, 1, 1)) -> void:
	var l = p0.distance_to(p1)
	var n = maxi(1, int(round(l / stripe)))
	for i in n:
		tube(p0.lerp(p1, float(i) / n), p0.lerp(p1, float(i + 1) / n), r, a if i % 2 == 0 else b, detail)


## Basis whose Y axis is `dir`.
static func up_basis(dir: Vector3) -> Basis:
	var y = dir.normalized()
	var ref = Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var z = ref.cross(y).normalized()
	var x = y.cross(z)
	return Basis(x, y, z)


static func yaw(a: float) -> Basis:
	return Basis(Vector3.UP, a)


# --- Collision ----------------------------------------------------------------------

func _body() -> StaticBody3D:
	if body == null:
		body = StaticBody3D.new()
		body.name = "solid"
		root.add_child(body)
	return body


func _shape(s: Shape3D, xf: Transform3D) -> void:
	var cs = CollisionShape3D.new()
	cs.shape = s
	cs.transform = xf
	_body().add_child(cs)


func col_box(c: Vector3, size: Vector3, bs := Basis()) -> void:
	var s = BoxShape3D.new()
	s.size = size
	_shape(s, Transform3D(bs, c))


func col_cyl(base: Vector3, r: float, h: float, bs := Basis()) -> void:
	var s = CylinderShape3D.new()
	s.radius = r
	s.height = h
	_shape(s, Transform3D(bs, base + bs.y * (h * 0.5)))


func col_sph(c: Vector3, r: float) -> void:
	var s = SphereShape3D.new()
	s.radius = r
	_shape(s, Transform3D(Basis(), c))


func col_tube(p0: Vector3, p1: Vector3, r: float) -> void:
	var d = p1 - p0
	if d.length() > 0.001:
		col_cyl(p0, r, d.length(), up_basis(d.normalized()))


# --- Commit -------------------------------------------------------------------------

func commit() -> void:
	for key in _inst:
		var bits = key.split("|")
		var e = _inst[key]
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh(bits[0])
		mm.instance_count = e[0].size()
		for i in e[0].size():
			mm.set_instance_transform(i, e[0][i])
			mm.set_instance_color(i, e[1][i])
		var mi = MultiMeshInstance3D.new()
		mi.name = key.replace("|", "_")
		mi.multimesh = mm
		mi.material_override = material(bits[1])
		var detail = bits[2] == "d"
		mi.visibility_range_end = DETAIL_RANGE * preload("res://graphics.gd").detail() if detail else FAR_RANGE
		mi.visibility_range_end_margin = 10.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if detail or bits[1] in ["glass", "glow"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
	_inst.clear()


static func material(surf: String) -> Material:
	if _mats.has(surf):
		return _mats[surf]
	# Textured surfaces: one procedural shader, three looks.
	var modes = {"candy": 0, "matte": 1, "frost": 2}
	if modes.has(surf):
		var sm = ShaderMaterial.new()
		sm.shader = load("res://features/candy_city/candy_surface.gdshader")
		sm.set_shader_parameter("mode", modes[surf])
		_mats[surf] = sm
		return sm
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	match surf:
		"matte":
			m.roughness = 0.9
		"glass":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.05
			m.metallic = 0.3
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"glow":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_:
			m.roughness = 0.28
			m.metallic_specular = 0.7
			m.rim_enabled = true
			m.rim = 0.2
			m.rim_tint = 0.6
	_mats[surf] = m
	return m


static func mesh(key: String) -> Mesh:
	if _meshes.has(key):
		return _meshes[key]
	var m: Mesh
	match key:
		"box":
			m = BoxMesh.new()
		"sph":
			var s = SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 12
			s.rings = 6
			m = s
		"dome":
			var s = SphereMesh.new()
			s.radius = 0.5
			s.height = 0.5
			s.is_hemisphere = true
			s.radial_segments = 12
			s.rings = 4
			m = s
		"cyl", "disc", "cone", "taper":
			var c = CylinderMesh.new()
			c.bottom_radius = 0.5
			c.top_radius = 0.5 if key in ["cyl", "disc"] else (0.0 if key == "cone" else 0.3)
			c.height = 1.0
			c.radial_segments = 40 if key == "disc" else 10
			c.rings = 0
			m = c
		"torus", "donut":
			var t = TorusMesh.new()
			t.outer_radius = 0.5
			t.inner_radius = 0.4 if key == "torus" else 0.2
			t.rings = 24
			t.ring_segments = 6 if key == "torus" else 8
			m = t
		"prism":
			m = PrismMesh.new()
		_:
			m = BoxMesh.new()
	_meshes[key] = m
	return m
