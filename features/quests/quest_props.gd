extends RefCounted
## Low-poly builders for the side stories' props: set pieces (oak, trailer,
## crop circle, fairground, hay-bale gap, target bale, tripod), step props
## (rings, pads, beams, tokens, carried items, boxes) and actor bodies (corgi,
## elk, glider, probe). Primitive meshes only, vertex-free, cached materials.
## Every builder returns a Node3D whose origin sits on the ground.

static var _mats := {}


static func mat(c: Color, emit := 0.0, unshaded := false, alpha := 1.0) -> StandardMaterial3D:
	var key = "%s|%.2f|%s|%.2f" % [c.to_html(), emit, unshaded, alpha]
	if _mats.has(key):
		return _mats[key]
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	m.roughness = 0.85
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


static func _add(parent: Node3D, mesh: Mesh, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot
	mi.material_override = m
	parent.add_child(mi)
	return mi


static func box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, rot := Vector3.ZERO, emit := 0.0) -> MeshInstance3D:
	var b = BoxMesh.new()
	b.size = size
	return _add(parent, b, pos, mat(c, emit), rot)


static func cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, c: Color, rot := Vector3.ZERO, seg := 10, emit := 0.0) -> MeshInstance3D:
	var cm = CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	return _add(parent, cm, pos, mat(c, emit), rot)


static func ball(parent: Node3D, r: float, pos: Vector3, c: Color, squash := 1.0, emit := 0.0) -> MeshInstance3D:
	var s = SphereMesh.new()
	s.radius = r
	s.height = r * 2.0 * squash
	s.radial_segments = 10
	s.rings = 6
	return _add(parent, s, pos, mat(c, emit))


static func solid_box(parent: Node3D, size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> StaticBody3D:
	var body = StaticBody3D.new()
	body.name = "q_solid"
	var cs = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	body.position = pos
	body.rotation_degrees = rot
	parent.add_child(body)
	return body


static func solid_cyl(parent: Node3D, r: float, h: float, pos: Vector3) -> StaticBody3D:
	var body = StaticBody3D.new()
	body.name = "q_solid"
	var cs = CollisionShape3D.new()
	var s = CylinderShape3D.new()
	s.radius = r
	s.height = h
	cs.shape = s
	body.add_child(cs)
	body.position = pos
	parent.add_child(body)
	return body


static func sign_label(parent: Node3D, text: String, pos: Vector3, size := 64, c := Color(1, 0.95, 0.8), range_end := 60.0) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 10
	l.pixel_size = 0.01
	l.modulate = c
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	l.visibility_range_end = range_end
	parent.add_child(l)
	return l


# --- Set pieces ----------------------------------------------------------------------

static func build(kind: String) -> Node3D:
	match kind:
		"oak": return oak()
		"trailer": return trailer()
		"crop_circle": return crop_circle()
		"fairground": return fairground()
		"hay_gap": return hay_gap()
		"target_bale": return target_bale()
		"tripod": return tripod()
		"pylon": return pylon()
	return Node3D.new()


const BARK := Color(0.36, 0.25, 0.16)
const LEAF := Color(0.24, 0.42, 0.16)
const LEAF2 := Color(0.32, 0.5, 0.2)
const HAY := Color(0.86, 0.72, 0.36)


static func oak() -> Node3D:
	var n = Node3D.new()
	cyl(n, 0.45, 0.7, 6.0, Vector3(0, 3.0, 0), BARK)
	solid_cyl(n, 0.6, 6.0, Vector3(0, 3.0, 0))
	# Big limbs, then a lumpy crown. The whole tree is solid (you used to be
	# able to fly straight through it).
	cyl(n, 0.18, 0.3, 4.0, Vector3(1.3, 6.4, 0.3), BARK, Vector3(0, 0, -50))
	cyl(n, 0.16, 0.28, 3.6, Vector3(-1.2, 6.6, -0.4), BARK, Vector3(10, 0, 48))
	cyl(n, 0.15, 0.25, 3.2, Vector3(0.2, 6.8, -1.3), BARK, Vector3(-45, 0, 0))
	# A long bare branch reaching out past the crown: Milo's plane hangs off
	# its outer end (quest_data.gd PLANE_POS), out in the open where you can reach it.
	cyl(n, 0.07, 0.14, 4.0, Vector3(4.2, 6.35, 0.75), BARK, Vector3(0, -5, -82))
	_solid_rot_box(n, Vector3(0.18, 4.0, 0.18), Vector3(4.2, 6.35, 0.75), Vector3(0, -5, -82))
	var lumps = [[0, 9.0, 0, 3.6], [2.8, 8.0, 0.8, 2.8], [-2.7, 8.2, -0.6, 2.9], [0.4, 8.0, 2.8, 2.6],
		[-0.6, 8.1, -2.8, 2.7], [1.8, 10.0, -1.2, 2.2], [-1.6, 10.2, 1.4, 2.2]]
	for i in lumps.size():
		var l = lumps[i]
		ball(n, l[3], Vector3(l[0], l[1], l[2]), LEAF if i % 2 == 0 else LEAF2, 0.75)
		_solid_ball(n, l[3] * 0.85, Vector3(l[0], l[1], l[2]))
	for limb in [[Vector3(1.3, 6.4, 0.3), Vector3(0, 0, -50), 4.0], [Vector3(-1.2, 6.6, -0.4), Vector3(10, 0, 48), 3.6], [Vector3(0.2, 6.8, -1.3), Vector3(-45, 0, 0), 3.2]]:
		_solid_rot_box(n, Vector3(0.45, limb[2], 0.45), limb[0], limb[1])
	return n


static func _solid_ball(parent: Node3D, r: float, pos: Vector3) -> void:
	var body = StaticBody3D.new()
	body.name = "q_solid"
	var cs = CollisionShape3D.new()
	var s = SphereShape3D.new()
	s.radius = r
	cs.shape = s
	body.add_child(cs)
	body.position = pos
	parent.add_child(body)


static func _solid_rot_box(parent: Node3D, size: Vector3, pos: Vector3, rot_deg: Vector3) -> void:
	var body = StaticBody3D.new()
	body.name = "q_solid"
	var cs = CollisionShape3D.new()
	var s = BoxShape3D.new()
	s.size = size
	cs.shape = s
	body.add_child(cs)
	body.position = pos
	body.rotation_degrees = rot_deg
	parent.add_child(body)


static func rc_plane(color := Color(0.95, 0.25, 0.2)) -> Node3D:
	var n = Node3D.new()
	box(n, Vector3(0.12, 0.1, 0.9), Vector3.ZERO, Color(0.95, 0.95, 0.95))
	box(n, Vector3(1.1, 0.03, 0.22), Vector3(0, 0.04, 0.08), color)
	box(n, Vector3(0.42, 0.03, 0.12), Vector3(0, 0.04, -0.4), color)
	box(n, Vector3(0.03, 0.18, 0.12), Vector3(0, 0.12, -0.4), color)
	box(n, Vector3(0.3, 0.02, 0.03), Vector3(0, 0, 0.47), Color(0.2, 0.2, 0.2))
	return n


static func trailer() -> Node3D:
	var n = Node3D.new()
	var body_c = Color(0.86, 0.88, 0.84)
	var stripe = Color(0.2, 0.55, 0.55)
	box(n, Vector3(3.0, 2.6, 8.0), Vector3(0, 1.75, 0), body_c)
	solid_box(n, Vector3(3.0, 2.6, 8.0), Vector3(0, 1.75, 0))
	box(n, Vector3(3.04, 0.4, 8.04), Vector3(0, 1.4, 0), stripe)
	box(n, Vector3(3.06, 0.7, 1.2), Vector3(0, 2.1, 2.2), Color(0.2, 0.25, 0.3), Vector3.ZERO, 0.4)
	box(n, Vector3(3.06, 0.7, 1.2), Vector3(0, 2.1, -1.8), Color(0.2, 0.25, 0.3), Vector3.ZERO, 0.4)
	box(n, Vector3(0.06, 1.9, 0.9), Vector3(1.52, 1.4, -3.0), Color(0.5, 0.35, 0.25))
	for z in [-2.5, 2.5]:
		cyl(n, 0.4, 0.4, 0.3, Vector3(1.4, 0.4, z), Color(0.1, 0.1, 0.1), Vector3(0, 0, 90))
		cyl(n, 0.4, 0.4, 0.3, Vector3(-1.4, 0.4, z), Color(0.1, 0.1, 0.1), Vector3(0, 0, 90))
	# The satellite dish (wrapped in foil, obviously) on a pole by the door.
	var dish = Node3D.new()
	dish.position = Vector3(2.6, 0, -0.5)
	n.add_child(dish)
	cyl(dish, 0.06, 0.06, 3.2, Vector3(0, 1.6, 0), Color(0.5, 0.5, 0.5))
	cyl(dish, 0.9, 0.08, 0.35, Vector3(0, 3.3, 0.1), Color(0.88, 0.9, 0.95), Vector3(-55, 0, 0), 14, 0.15)
	cyl(dish, 0.02, 0.02, 0.8, Vector3(0, 3.55, 0.45), Color(0.3, 0.3, 0.3), Vector3(-55, 0, 0))
	# Lawn chair and a hand-painted sign.
	box(n, Vector3(0.6, 0.06, 0.6), Vector3(3.0, 0.45, 2.4), Color(0.9, 0.3, 0.3))
	box(n, Vector3(0.6, 0.7, 0.06), Vector3(3.0, 0.8, 2.12), Color(0.9, 0.3, 0.3), Vector3(-12, 0, 0))
	cyl(n, 0.04, 0.04, 1.4, Vector3(4.2, 0.7, 3.6), BARK)
	box(n, Vector3(1.4, 0.7, 0.06), Vector3(4.2, 1.5, 3.6), Color(0.95, 0.92, 0.8))
	var l = Label3D.new()
	l.text = "THEY ARE\nWATCHING"
	l.font_size = 40
	l.pixel_size = 0.006
	l.modulate = Color(0.7, 0.1, 0.1)
	l.position = Vector3(4.2, 1.5, 3.64)
	l.visibility_range_end = 30.0
	n.add_child(l)
	return n


static func crop_circle() -> Node3D:
	var n = Node3D.new()
	var dark = mat(Color(0.55, 0.45, 0.18), 0.12)
	var rings = [[13.0, 12.0], [10.0, 9.2], [7.2, 6.6], [4.6, 0.0]]
	for r in rings:
		var t = TorusMesh.new()
		t.outer_radius = r[0]
		t.inner_radius = max(r[1], 0.01)
		t.rings = 48
		t.ring_segments = 4
		if r[1] <= 0.0:
			var c = CylinderMesh.new()
			c.top_radius = r[0]
			c.bottom_radius = r[0]
			c.height = 0.08
			c.radial_segments = 32
			_add(n, c, Vector3(0, 0.12, 0), dark)
		else:
			var mi = _add(n, t, Vector3(0, 0.12, 0), dark)
			mi.scale = Vector3(1, 0.02, 1)
	# Seven small satellite circles. Seven!
	for k in 7:
		var a = k * TAU / 7.0
		var c2 = CylinderMesh.new()
		c2.top_radius = 1.6
		c2.bottom_radius = 1.6
		c2.height = 0.08
		c2.radial_segments = 16
		_add(n, c2, Vector3(cos(a) * 17.0, 0.12, sin(a) * 17.0), dark)
	return n


static func fairground() -> Node3D:
	var n = Node3D.new()
	var cols = [Color(0.9, 0.2, 0.2), Color(1.0, 0.85, 0.2), Color(0.2, 0.45, 0.95), Color(0.95, 0.95, 0.95)]
	# Grandstand: three steps of benches.
	for i in 3:
		box(n, Vector3(10.0, 0.5, 1.2), Vector3(-3.0, 0.25 + i * 0.5, -22.0 - i * 1.2), Color(0.55, 0.4, 0.25))
	solid_box(n, Vector3(10.0, 1.5, 3.6), Vector3(-3.0, 0.75, -23.2))
	# Bunting poles in a ring with flags.
	var poles = []
	for k in 10:
		var a = k * TAU / 10.0
		var p = Vector3(cos(a) * 30.0, 0, sin(a) * 26.0)
		poles.append(p)
		cyl(n, 0.08, 0.1, 6.0, p + Vector3(0, 3.0, 0), Color(0.9, 0.9, 0.9))
	for k in poles.size():
		var a = poles[k] + Vector3(0, 5.8, 0)
		var b = poles[(k + 1) % poles.size()] + Vector3(0, 5.8, 0)
		for f in 6:
			var t = (f + 0.5) / 6.0
			var p = a.lerp(b, t) - Vector3(0, sin(t * PI) * 0.8, 0)
			box(n, Vector3(0.35, 0.4, 0.03), p, cols[(k + f) % cols.size()], Vector3(0, rad_to_deg(atan2(b.x - a.x, b.z - a.z)) + 90.0, 0))
	# A banner over the start, and a striped tent.
	cyl(n, 0.1, 0.1, 5.0, Vector3(-4.0, 2.5, -16.0), Color(0.9, 0.9, 0.9))
	cyl(n, 0.1, 0.1, 5.0, Vector3(4.0, 2.5, -16.0), Color(0.9, 0.9, 0.9))
	box(n, Vector3(8.0, 1.0, 0.06), Vector3(0, 4.6, -16.0), Color(0.2, 0.35, 0.8))
	var l = Label3D.new()
	l.text = "DOUGLAS COUNTY FAIR"
	l.font_size = 64
	l.outline_size = 8
	l.pixel_size = 0.009
	l.position = Vector3(0, 4.6, -15.95)
	l.visibility_range_end = 120.0
	n.add_child(l)
	var l2 = l.duplicate()
	l2.rotation_degrees = Vector3(0, 180, 0)
	l2.position = Vector3(0, 4.6, -16.05)
	n.add_child(l2)
	for k in 8:
		var a = k * TAU / 8.0
		var c = cols[0] if k % 2 == 0 else cols[3]
		box(n, Vector3(2.4, 2.4, 0.05), Vector3(cos(a) * 2.6 + 20.0, 1.2, sin(a) * 2.6 + 18.0), c, Vector3(0, -rad_to_deg(a) + 90.0, 0))
	cyl(n, 0.1, 3.8, 2.0, Vector3(20.0, 3.4, 18.0), cols[0], Vector3.ZERO, 8)
	solid_cyl(n, 3.6, 2.4, Vector3(20.0, 1.2, 18.0))
	return n


static func hay_bale(parent: Node3D, pos: Vector3, rot_y := 0.0, solid := true) -> void:
	box(parent, Vector3(1.2, 0.5, 0.6), pos, HAY, Vector3(0, rot_y, 0))
	box(parent, Vector3(1.22, 0.06, 0.62), pos + Vector3(0, 0.1, 0), Color(0.6, 0.45, 0.2), Vector3(0, rot_y, 0))
	if solid:
		solid_box(parent, Vector3(1.2, 0.5, 0.6), pos, Vector3(0, rot_y, 0))


## Two stacks of bales 1.3 m apart with a plank across at 1.5 m: a gap you
## fly through along the node's z axis.
static func hay_gap() -> Node3D:
	var n = Node3D.new()
	for side in [-1.0, 1.0]:
		for i in 3:
			hay_bale(n, Vector3(side * 0.95, 0.25 + i * 0.5, 0), 90.0)
	box(n, Vector3(3.0, 0.12, 0.25), Vector3(0, 1.56, 0), Color(0.5, 0.33, 0.2))
	solid_box(n, Vector3(3.0, 0.12, 0.25), Vector3(0, 1.56, 0))
	var flag = sign_label(n, "GAP", Vector3(0, 2.1, 0), 48, Color(1, 0.9, 0.3), 40.0)
	flag.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	return n


static func target_bale() -> Node3D:
	var n = Node3D.new()
	box(n, Vector3(1.4, 0.8, 1.4), Vector3(0, 0.4, 0), HAY)
	solid_box(n, Vector3(1.4, 0.8, 1.4), Vector3(0, 0.4, 0))
	var c1 = CylinderMesh.new()
	c1.top_radius = 0.55
	c1.bottom_radius = 0.55
	c1.height = 0.02
	_add(n, c1, Vector3(0, 0.81, 0), mat(Color(0.95, 0.95, 0.95), 0.3))
	var c2 = CylinderMesh.new()
	c2.top_radius = 0.35
	c2.bottom_radius = 0.35
	c2.height = 0.02
	_add(n, c2, Vector3(0, 0.815, 0), mat(Color(0.9, 0.15, 0.15), 0.3))
	var c3 = CylinderMesh.new()
	c3.top_radius = 0.15
	c3.bottom_radius = 0.15
	c3.height = 0.02
	_add(n, c3, Vector3(0, 0.82, 0), mat(Color(0.95, 0.95, 0.95), 0.3))
	return n


static func pylon() -> Node3D:
	var n = Node3D.new()
	cyl(n, 0.08, 0.12, 8.0, Vector3(0, 4.0, 0), Color(0.95, 0.95, 0.95))
	solid_cyl(n, 0.15, 8.0, Vector3(0, 4.0, 0))
	for i in 4:
		cyl(n, 0.125, 0.125, 0.5, Vector3(0, 1.0 + i * 1.8, 0), Color(0.95, 0.35, 0.1))
	box(n, Vector3(0.04, 0.9, 1.4), Vector3(0, 7.4, 0.72), Color(0.2, 0.45, 1.0))
	return n


static func tripod() -> Node3D:
	var n = Node3D.new()
	for k in 3:
		var a = k * TAU / 3.0
		cyl(n, 0.02, 0.03, 1.5, Vector3(cos(a) * 0.25, 0.7, sin(a) * 0.25), Color(0.15, 0.15, 0.15), Vector3(sin(a) * 10.0, 0, -cos(a) * 10.0))
	box(n, Vector3(0.22, 0.16, 0.12), Vector3(0, 1.48, 0), Color(0.1, 0.1, 0.1))
	cyl(n, 0.05, 0.05, 0.14, Vector3(0, 1.48, 0.12), Color(0.2, 0.2, 0.25), Vector3(90, 0, 0))
	return n


# --- Step props ----------------------------------------------------------------------------

static func ring(radius: float, c: Color) -> Node3D:
	var n = Node3D.new()
	var t = TorusMesh.new()
	t.inner_radius = radius - 0.09
	t.outer_radius = radius + 0.09
	t.rings = 32
	t.ring_segments = 6
	var mi = _add(n, t, Vector3.ZERO, mat(c, 2.0, true), Vector3(90, 0, 0))
	mi.name = "torus"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n


static func set_ring_color(r: Node3D, c: Color, alpha := 1.0) -> void:
	var mi = r.get_node_or_null("torus")
	if mi:
		mi.material_override = mat(c, 2.0, true, alpha)


static func beam(c: Color, height := 120.0) -> MeshInstance3D:
	var cm = CylinderMesh.new()
	cm.top_radius = 0.3
	cm.bottom_radius = 0.3
	cm.height = height
	cm.radial_segments = 8
	cm.rings = 1
	var mi = MeshInstance3D.new()
	mi.mesh = cm
	var m = mat(c, 2.0, true, 0.28).duplicate()
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = height * 0.5 - 2.0
	return mi


static func pad(radius: float, c: Color) -> Node3D:
	var n = Node3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.06
	cm.radial_segments = 24
	_add(n, cm, Vector3(0, 0.03, 0), mat(c, 1.2, true, 0.85))
	return n


static func box_zone(radius: float, c: Color) -> Node3D:
	var n = Node3D.new()
	var b = BoxMesh.new()
	b.size = Vector3.ONE * radius * 2.0
	var mi = _add(n, b, Vector3.ZERO, mat(c, 0.6, true, 0.18))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Edges, so it reads as a box from inside too.
	var e = radius
	for a in [Vector3(1, 1, 0), Vector3(1, -1, 0), Vector3(-1, 1, 0), Vector3(-1, -1, 0)]:
		box(n, Vector3(0.04, 0.04, e * 2.0), Vector3(a.x * e, a.y * e, 0), c, Vector3.ZERO, 2.0)
		box(n, Vector3(e * 2.0, 0.04, 0.04), Vector3(0, a.x * e, a.y * e), c, Vector3.ZERO, 2.0)
		box(n, Vector3(0.04, e * 2.0, 0.04), Vector3(a.x * e, 0, a.y * e), c, Vector3.ZERO, 2.0)
	return n


static func token(kind: String) -> Node3D:
	var n = Node3D.new()
	match kind:
		"motor":
			cyl(n, 0.14, 0.14, 0.16, Vector3.ZERO, Color(0.55, 0.55, 0.6), Vector3.ZERO, 10, 0.3)
			cyl(n, 0.03, 0.03, 0.2, Vector3(0, 0.15, 0), Color(0.8, 0.6, 0.2), Vector3.ZERO, 6, 0.6)
		"shard":
			var p = PrismMesh.new()
			p.size = Vector3(0.18, 0.4, 0.18)
			_add(n, p, Vector3.ZERO, mat(Color(0.35, 1.0, 0.4), 3.0))
		"part":
			box(n, Vector3(0.4, 0.05, 0.14), Vector3.ZERO, Color(0.95, 0.25, 0.2), Vector3.ZERO, 0.5)
			box(n, Vector3(0.12, 0.08, 0.3), Vector3(0, 0.05, 0), Color(0.95, 0.95, 0.95), Vector3.ZERO, 0.5)
		_:
			ball(n, 0.15, Vector3.ZERO, Color(1, 0.85, 0.3), 1.0, 2.0)
	var light = OmniLight3D.new()
	light.light_color = Color(0.6, 1.0, 0.7) if kind == "shard" else Color(1.0, 0.85, 0.5)
	light.omni_range = 2.5
	light.light_energy = 0.8
	light.shadow_enabled = false
	n.add_child(light)
	var halo = ring(0.45, Color(1.0, 0.85, 0.3))
	halo.name = "halo"
	halo.rotation_degrees = Vector3(90, 0, 0)
	n.add_child(halo)
	return n


## The thing hanging under the drone (and waiting at the pickup).
static func carried(kind: String) -> Node3D:
	var n = Node3D.new()
	match kind:
		"cake":
			cyl(n, 0.11, 0.11, 0.07, Vector3(0, 0.035, 0), Color(0.98, 0.95, 0.88))
			cyl(n, 0.08, 0.08, 0.06, Vector3(0, 0.1, 0), Color(0.98, 0.85, 0.9))
			cyl(n, 0.05, 0.05, 0.05, Vector3(0, 0.155, 0), Color(0.98, 0.95, 0.88))
			ball(n, 0.015, Vector3(0, 0.19, 0), Color(0.9, 0.1, 0.15), 1.0, 0.5)
		"meds":
			box(n, Vector3(0.11, 0.08, 0.08), Vector3(0, 0.04, 0), Color(0.95, 0.95, 1.0))
			box(n, Vector3(0.04, 0.081, 0.012), Vector3(0, 0.04, 0.041), Color(0.9, 0.1, 0.1))
			box(n, Vector3(0.012, 0.081, 0.04), Vector3(0, 0.04, 0.041), Color(0.9, 0.1, 0.1))
		"spool":
			cyl(n, 0.06, 0.06, 0.1, Vector3(0, 0.05, 0), Color(0.85, 0.45, 0.2), Vector3(0, 0, 90), 12, 0.4)
			cyl(n, 0.08, 0.08, 0.015, Vector3(0.05, 0.05, 0), Color(0.2, 0.2, 0.2), Vector3(0, 0, 90))
			cyl(n, 0.08, 0.08, 0.015, Vector3(-0.05, 0.05, 0), Color(0.2, 0.2, 0.2), Vector3(0, 0, 90))
		"license":
			box(n, Vector3(0.12, 0.012, 0.08), Vector3(0, 0.01, 0), Color(0.95, 0.9, 0.6))
			box(n, Vector3(0.04, 0.014, 0.03), Vector3(-0.03, 0.012, 0), Color(0.3, 0.55, 0.85))
		_:
			box(n, Vector3(0.13, 0.1, 0.13), Vector3(0, 0.05, 0), Color(0.85, 0.6, 0.3))
			box(n, Vector3(0.132, 0.102, 0.03), Vector3(0, 0.05, 0), Color(0.3, 0.2, 0.1))
	return n


# --- Actors -------------------------------------------------------------------------------

static func corgi() -> Node3D:
	var n = Node3D.new()
	var fur = Color(0.85, 0.5, 0.2)
	var white = Color(0.97, 0.95, 0.9)
	var body = Node3D.new()
	body.name = "body"
	n.add_child(body)
	box(body, Vector3(0.28, 0.22, 0.62), Vector3(0, 0.3, 0), fur)
	box(body, Vector3(0.22, 0.1, 0.5), Vector3(0, 0.22, 0.02), white)
	box(body, Vector3(0.22, 0.2, 0.22), Vector3(0, 0.44, 0.36), fur)
	box(body, Vector3(0.12, 0.09, 0.14), Vector3(0, 0.39, 0.5), white)
	box(body, Vector3(0.05, 0.04, 0.03), Vector3(0, 0.42, 0.58), Color(0.1, 0.08, 0.08))
	for s in [-1.0, 1.0]:
		var ear = PrismMesh.new()
		ear.size = Vector3(0.08, 0.14, 0.04)
		_add(body, ear, Vector3(s * 0.07, 0.6, 0.34), mat(fur))
		ball(body, 0.018, Vector3(s * 0.06, 0.48, 0.47), Color(0.05, 0.05, 0.05))
	var lp = [Vector3(0.09, 0.09, 0.22), Vector3(-0.09, 0.09, 0.22), Vector3(0.09, 0.09, -0.22), Vector3(-0.09, 0.09, -0.22)]
	for i in lp.size():
		var leg = box(n, Vector3(0.07, 0.18, 0.07), lp[i], white)
		leg.name = "leg%d" % i
	box(body, Vector3(0.06, 0.06, 0.08), Vector3(0, 0.36, -0.33), white)
	return n


static func elk() -> Node3D:
	var n = Node3D.new()
	var hide = Color(0.55, 0.38, 0.22)
	var dark = Color(0.3, 0.2, 0.12)
	var rump = Color(0.88, 0.8, 0.62)
	var body = Node3D.new()
	body.name = "body"
	n.add_child(body)
	box(body, Vector3(0.7, 0.8, 1.9), Vector3(0, 1.45, 0), hide)
	box(body, Vector3(0.6, 0.6, 0.3), Vector3(0, 1.5, -0.95), rump)
	box(body, Vector3(0.4, 0.7, 0.45), Vector3(0, 1.85, 1.0), dark, Vector3(-35, 0, 0))
	box(body, Vector3(0.3, 0.32, 0.6), Vector3(0, 2.25, 1.35), hide, Vector3(15, 0, 0))
	box(body, Vector3(0.2, 0.2, 0.22), Vector3(0, 2.14, 1.7), dark)
	for s in [-1.0, 1.0]:
		box(body, Vector3(0.06, 0.2, 0.1), Vector3(s * 0.18, 2.48, 1.2), hide, Vector3(0, 0, s * 25.0))
		ball(body, 0.03, Vector3(s * 0.15, 2.32, 1.5), Color(0.05, 0.05, 0.05))
	var legs = [Vector3(0.22, 0.55, 0.7), Vector3(-0.22, 0.55, 0.7), Vector3(0.22, 0.55, -0.7), Vector3(-0.22, 0.55, -0.7)]
	for i in legs.size():
		var leg = box(n, Vector3(0.13, 1.1, 0.13), legs[i], dark)
		leg.name = "leg%d" % i
	# The sore leg (front left) wears a bright bandage... well, a swollen hock.
	ball(n, 0.1, Vector3(0.22, 0.45, 0.7), Color(0.75, 0.45, 0.35))
	return n


static func glider() -> Node3D:
	var n = Node3D.new()
	var p = rc_plane(Color(0.2, 0.55, 0.95))
	n.add_child(p)
	return n


static func probe() -> Node3D:
	var n = Node3D.new()
	cyl(n, 0.15, 0.6, 0.18, Vector3.ZERO, Color(0.6, 0.65, 0.7), Vector3.ZERO, 16, 0.1)
	cyl(n, 0.6, 0.35, 0.12, Vector3(0, -0.15, 0), Color(0.4, 0.45, 0.5), Vector3.ZERO, 16)
	ball(n, 0.22, Vector3(0, 0.15, 0), Color(0.35, 1.0, 0.45), 0.7, 2.5)
	for k in 6:
		var a = k * TAU / 6.0
		var b = ball(n, 0.05, Vector3(cos(a) * 0.55, -0.05, sin(a) * 0.55), Color(1.0, 0.3, 0.3), 1.0, 3.0)
		b.name = "blink%d" % k
	var light = OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.5)
	light.omni_range = 6.0
	light.light_energy = 1.5
	n.add_child(light)
	return n


static func foil_hat() -> Node3D:
	var n = Node3D.new()
	cyl(n, 0.0, 0.17, 0.32, Vector3(0, 0.16, 0), Color(0.85, 0.88, 0.95), Vector3.ZERO, 7, 0.35)
	cyl(n, 0.2, 0.2, 0.02, Vector3(0, 0.0, 0), Color(0.8, 0.82, 0.9), Vector3.ZERO, 7, 0.3)
	return n
