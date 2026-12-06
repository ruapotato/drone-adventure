extends Node3D
## Coast Range set dressing: fog banks over the saddles, the logging
## clear-cuts (trees cleared out of the terrain's "clearcut" patches, stumps
## and slash piles in their place), the Spar Tree Landing and the Windy
## Summit weather station.
##
## The patches come from the surface function's "clearcut" output (square
## ownership sections, features/terrain/build_umpqua_surface.gd), sampled on
## a CELL grid once. VoxelInstancer regenerates trees whenever a block
## reloads, so the cells near the drone are cleared again round-robin.

const RD = preload("res://features/regions/region_data.gd")
const Fx = preload("res://features/regions/region_fx.gd")
const Ground = preload("res://features/indoor/ground.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const BOX := Rect2(-4400, -1400, 2600, 3200)
const CELL := 20.0
const CLEAR_RANGE := 900.0
const CLEAR_PER_FRAME := 12
const TILE := 160.0
const PROP_VIS := 380.0

var world: Node = null
var cells := PackedVector3Array()     # x, ground y, z of every clear-cut cell
var _scan_i := 0
var _scan_n := 0
var _scan_done := false
var _order := []                      # cell indices near the drone, nearest first
var _order_at := Vector3(1e9, 0, 1e9)
var _clear_i := 0
var _steps := []
var anemometer: Node3D = null
var windsock: Node3D = null
var fogs := []
var _stump_mesh_c: Mesh = null
var _slash_mesh_c: Mesh = null


func _ready() -> void:
	var nx = int(BOX.size.x / CELL)
	var nz = int(BOX.size.y / CELL)
	_scan_n = nx * nz
	_steps.append(_add_fog_banks)
	_steps.append(_add_spar_landing)
	_steps.append(_add_weather_station)


func build_step() -> bool:
	if not _scan_done:
		_scan(150)
		return false
	if not _steps.is_empty():
		_steps.pop_front().call()
		return false
	return true


func _scan(n: int) -> void:
	var nx = int(BOX.size.x / CELL)
	for k in n:
		if _scan_i >= _scan_n:
			_scan_done = true
			_build_stumps()
			print("[regions] coast: %d clear-cut cells" % cells.size())
			return
		var x = BOX.position.x + (_scan_i % nx + 0.5) * CELL
		var z = BOX.position.y + (_scan_i / nx + 0.5) * CELL
		_scan_i += 1
		if TQ.sample("clearcut", x, z) > 0.5:
			cells.append(Vector3(x, TQ.surface_height(x, z), z))


# --- Clear-cuts -------------------------------------------------------------------

static func _stump_mesh() -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c = CylinderMesh.new()
	c.top_radius = 0.42
	c.bottom_radius = 0.6
	c.height = 0.9
	c.radial_segments = 8
	c.rings = 1
	st.append_from(c, 0, Transform3D(Basis(), Vector3(0, 0.25, 0)))
	return st.commit()


static func _slash_mesh() -> Mesh:
	# A heap of limbs and cull logs: crossed thin cylinders on a low mound.
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng = RandomNumberGenerator.new()
	rng.seed = 77
	st.append_from(Fx.rock_mesh(9, 2.2, 0.35), 0, Transform3D())
	for i in 11:
		var c = CylinderMesh.new()
		c.top_radius = rng.randf_range(0.06, 0.16)
		c.bottom_radius = c.top_radius * 1.3
		c.height = rng.randf_range(2.5, 5.0)
		c.radial_segments = 5
		c.rings = 1
		var b = Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(1.2, 1.5))
		st.append_from(c, 0, Transform3D(b, Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(0.3, 1.0), rng.randf_range(-0.8, 0.8))))
	st.generate_normals()
	return st.commit()


## Groups the cells into TILE squares; each tile becomes one build step
## (stumps and slash piles, every one sat on its own ground height).
func _build_stumps() -> void:
	var tiles = {}
	for c in cells:
		if is_nan(c.y):
			continue
		var key = Vector2i(floori(c.x / TILE), floori(c.z / TILE))
		if not tiles.has(key):
			tiles[key] = []
		tiles[key].append(c)
	for key in tiles:
		_steps.append(_build_tile.bind(tiles[key], hash(key)))


func _build_tile(list: Array, seed_: int) -> void:
	if _stump_mesh_c == null:
		_stump_mesh_c = _stump_mesh()
		_slash_mesh_c = _slash_mesh()
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_
	var xf = [[], []]
	for c in list:
		for i in 3:
			var p = c + Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-9, 9))
			p.y = TQ.surface_height(p.x, p.z)
			if is_nan(p.y):
				continue
			xf[0].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.4)), p))
		if rng.randf() < 0.22:
			var p = c + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
			p.y = TQ.surface_height(p.x, p.z) - 0.3
			if not is_nan(p.y):
				xf[1].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1, rng.randf_range(0.7, 1.2), 1)), p))
	for kind in 2:
		if xf[kind].is_empty():
			continue
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _stump_mesh_c if kind == 0 else _slash_mesh_c
		mm.instance_count = xf[kind].size()
		for i in xf[kind].size():
			mm.set_instance_transform(i, xf[kind][i])
		var mi = MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = Fx.std_mat(Color(0.42, 0.33, 0.24), 0.95) if kind == 0 else Fx.std_mat(Color(0.36, 0.31, 0.25), 1.0)
		mi.visibility_range_end = PROP_VIS if kind == 0 else PROP_VIS * 1.6
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)


## Keeps the clear-cuts clear: a few cells per frame, nearest first.
var _clear_frame := 0
func clear_tick(dp: Vector3) -> void:
	if not _scan_done or world == null:
		return
	_clear_frame += 1
	if _clear_frame % 3 != 0:
		return
	if Vector2(dp.x - _order_at.x, dp.z - _order_at.z).length() > 150.0 or _order.is_empty() and _clear_i == 0:
		_order_at = dp
		var near = []
		for i in cells.size():
			var d = Vector2(cells[i].x - dp.x, cells[i].z - dp.z).length()
			if d < CLEAR_RANGE:
				near.append([d, i])
		near.sort_custom(func(a, b): return a[0] < b[0])
		_order = near.map(func(e): return e[1])
		_clear_i = 0
	if _order.is_empty():
		return
	var insts = []
	for path in ["VoxelLodTerrain/VoxelInstancer"]:
		var inst = world.get_node_or_null(path)
		if inst != null and inst.has_method("remove_instances_in_sphere"):
			insts.append(inst)
	for k in CLEAR_PER_FRAME:
		var c = cells[_order[_clear_i]]
		_clear_i = (_clear_i + 1) % _order.size()
		if is_nan(c.y):
			continue
		for inst in insts:
			inst.remove_instances_in_sphere(c, 15.0)


func in_clearcut(p: Vector3) -> bool:
	return TQ.sample("clearcut", p.x, p.z) > 0.5


# --- Fog banks --------------------------------------------------------------------

func _add_fog_banks() -> void:
	for f in RD.FOG_BANKS:
		var p: Vector3 = f.pos
		var g = TQ.surface_height(p.x, p.z)
		var base = (g if is_nan(p.y) else p.y) - 6.0
		var bank = Node3D.new()
		bank.name = "fog_bank"
		add_child(bank)
		bank.global_position = Vector3(p.x, base, p.z)
		var layers = 7
		for i in layers:
			var t = float(i) / (layers - 1)
			var m = MeshInstance3D.new()
			var pm = PlaneMesh.new()
			pm.size = Vector2(f.size.x, f.size.z) * (1.0 - 0.25 * t)
			m.mesh = pm
			var mat: ShaderMaterial = Fx.fog_mat().duplicate()
			mat.set_shader_parameter("layer", t)
			mat.set_shader_parameter("density", 0.42 * (1.0 - 0.5 * t))
			m.material_override = mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.visibility_range_end = 1600.0
			bank.add_child(m)
			m.position = Vector3(0, t * f.size.y, 0)
		fogs.append({"node": bank, "pos": bank.global_position, "size": f.size})


## 0..1: how deep in a fog bank p is (for the HUD / journal and the wind).
func fog_at(p: Vector3) -> float:
	var best = 0.0
	for f in fogs:
		var l = p - f.pos
		var s: Vector3 = f.size
		var k = maxf(absf(l.x) / (s.x * 0.5), absf(l.z) / (s.z * 0.5))
		if k < 1.0 and l.y > -4.0 and l.y < s.y:
			best = maxf(best, 1.0 - k)
	return best


# --- Spar Tree Landing ------------------------------------------------------------

func _add_spar_landing() -> void:
	var lm = _landmark("spar_landing")
	var c: Vector3 = lm.pos
	var g = TQ.surface_height(c.x, c.z)
	c.y = g
	var root = Node3D.new()
	root.name = "spar_landing"
	add_child(root)
	root.global_position = c
	var wood = Fx.std_mat(Color(0.35, 0.27, 0.2), 0.9)
	var steel = Fx.std_mat(Color(0.25, 0.25, 0.26), 0.5, 0.7)
	var rust = Fx.std_mat(Color(0.55, 0.3, 0.16), 0.8, 0.3)
	# The spar: a 30 m topped fir with a bull block at the top.
	var spar_h = 30.0
	_cyl(root, Vector3(0, spar_h * 0.5, 0), Vector3.UP, spar_h, 0.5, 0.32, wood, true)
	_box(root, Vector3(0, spar_h - 0.6, 0.5), Vector3(0.6, 0.9, 0.5), steel, false)
	# Guy lines to four anchor stumps, and the mainline down the slope.
	var top = Vector3(0, spar_h - 1.0, 0)
	for k in 4:
		var a = TAU * k / 4.0 + 0.4
		var anchor = Vector3(cos(a) * 26.0, 0, sin(a) * 26.0)
		anchor.y = TQ.surface_height(c.x + anchor.x, c.z + anchor.z) - c.y + 0.6
		_cable(root, top, anchor, steel)
		_cyl(root, anchor + Vector3(0, -0.2, 0), Vector3.UP, 1.2, 0.55, 0.6, wood, true)
	# Mainline to a tail-hold 140 m down the slope (sagging, in 8 pieces).
	var down = Vector3.ZERO
	var best = INF
	for k in 12:
		var a = TAU * k / 12.0
		var h = TQ.surface_height(c.x + cos(a) * 140.0, c.z + sin(a) * 140.0)
		if h < best:
			best = h
			down = Vector3(cos(a) * 140.0, h - c.y + 3.0, sin(a) * 140.0)
	var prev = top + Vector3(0, -1.5, 0)
	for i in 8:
		var t = float(i + 1) / 8.0
		var p = (top + Vector3(0, -1.5, 0)).lerp(down, t) + Vector3(0, -sin(t * PI) * 9.0, 0)
		_cable(root, prev, p, steel)
		prev = p
	# Log deck.
	var rng = RandomNumberGenerator.new()
	rng.seed = 2976
	for row in 3:
		for i in 6 - row:
			var y = 0.45 + row * 0.8
			var off = Vector3(9.0, y, -4.0 + (i + row * 0.5) * 0.85)
			_cyl(root, off, Vector3.RIGHT, rng.randf_range(9.0, 11.0), 0.42, 0.38, wood, true)
	# A rusty yarder.
	_box(root, Vector3(-8, 1.4, 3), Vector3(5.0, 2.4, 2.6), rust, true)
	_box(root, Vector3(-9.5, 3.4, 3), Vector3(1.8, 1.6, 2.2), rust, true)
	_cyl(root, Vector3(-6.5, 3.0, 3), Vector3.FORWARD, 2.0, 0.6, 0.6, steel, false)
	Ground.clear_instances_rect(world, c, Vector2(30, 30), 0.0, 6.0, 0.0)


func _add_weather_station() -> void:
	var lm = _landmark("windy_summit")
	var c: Vector3 = lm.pos
	c = c + Vector3(9, 0, -6)
	c.y = TQ.surface_height(c.x, c.z)
	var root = Node3D.new()
	root.name = "weather_station"
	add_child(root)
	root.global_position = c
	var steel = Fx.std_mat(Color(0.7, 0.72, 0.74), 0.4, 0.8)
	var white = Fx.std_mat(Color(0.9, 0.9, 0.88), 0.7)
	var orange = Fx.std_mat(Color(1.0, 0.45, 0.1), 0.8)
	_box(root, Vector3(0, 1.1, 0), Vector3(2.4, 2.2, 2.0), white, true)
	_cyl(root, Vector3(2.0, 4.0, 0), Vector3.UP, 8.0, 0.08, 0.08, steel, true)
	anemometer = Node3D.new()
	root.add_child(anemometer)
	anemometer.position = Vector3(2.0, 8.1, 0)
	for k in 3:
		var a = TAU * k / 3.0
		var arm = Vector3(cos(a), 0, sin(a))
		_cyl(anemometer, arm * 0.3, arm, 0.6, 0.02, 0.02, steel, false)
		var cup = MeshInstance3D.new()
		cup.mesh = Fx.sphere_cup()
		cup.material_override = steel
		anemometer.add_child(cup)
		cup.position = arm * 0.6
	windsock = Node3D.new()
	root.add_child(windsock)
	windsock.position = Vector3(-1.5, 5.2, 1.2)
	_cyl(root, Vector3(-1.5, 2.6, 1.2), Vector3.UP, 5.2, 0.05, 0.05, steel, false)
	var sock = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = 0.32
	cm.bottom_radius = 0.12
	cm.height = 1.8
	cm.radial_segments = 10
	sock.mesh = cm
	sock.material_override = orange
	windsock.add_child(sock)
	sock.position = Vector3(0, 0, 0.9)
	sock.rotation.x = PI / 2


## Spins the anemometer and points the windsock along `wind` (world m/s).
func animate(delta: float, wind: Vector3) -> void:
	var w = wind.length()
	if anemometer:
		anemometer.rotate_y(delta * (0.6 + w * 1.4))
	if windsock and w > 0.2:
		var target = windsock.global_position + wind.normalized()
		target.y = windsock.global_position.y - 0.6 * maxf(0.0, 1.0 - w / 8.0)
		windsock.look_at(target, Vector3.UP)
		windsock.rotate_object_local(Vector3.UP, PI)


func _landmark(id: String) -> Dictionary:
	for l in RD.LANDMARKS:
		if l.id == id:
			return l
	return {}


# --- Little mesh helpers ----------------------------------------------------------

func _cyl(parent: Node3D, pos: Vector3, axis: Vector3, length: float, r_top: float, r_bot: float, mat: Material, solid: bool) -> void:
	var m = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = length
	c.radial_segments = 8
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	m.visibility_range_end = 700.0
	parent.add_child(m)
	m.position = pos
	m.basis = _basis_along(axis)
	if solid:
		var b = StaticBody3D.new()
		var cs = CollisionShape3D.new()
		var sh = CylinderShape3D.new()
		sh.radius = maxf(r_top, r_bot)
		sh.height = length
		cs.shape = sh
		b.add_child(cs)
		m.add_child(b)


func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, solid: bool) -> void:
	var m = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = mat
	m.visibility_range_end = 700.0
	parent.add_child(m)
	m.position = pos
	if solid:
		var b = StaticBody3D.new()
		var cs = CollisionShape3D.new()
		var sh = BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		b.add_child(cs)
		m.add_child(b)


## A steel cable from a to b (local), with a thin capsule collider: hit it
## and you crash.
func _cable(parent: Node3D, a: Vector3, b: Vector3, mat: Material) -> void:
	var m = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = 0.035
	c.bottom_radius = 0.035
	c.height = a.distance_to(b)
	c.radial_segments = 4
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	m.visibility_range_end = 450.0
	parent.add_child(m)
	m.position = (a + b) * 0.5
	m.basis = _basis_along(b - a)
	var body = StaticBody3D.new()
	var cs = CollisionShape3D.new()
	var sh = CapsuleShape3D.new()
	sh.radius = 0.06
	sh.height = a.distance_to(b)
	cs.shape = sh
	body.add_child(cs)
	m.add_child(body)


static func _basis_along(axis: Vector3) -> Basis:
	var y = axis.normalized()
	var x = y.cross(Vector3.FORWARD) if absf(y.dot(Vector3.FORWARD)) < 0.9 else y.cross(Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, y, x.cross(y).normalized()).orthonormalized()
