extends RefCounted
## Yards and streets for Sutherlin:
##  - per lot: driveway and front walk (painted ground), a mailbox at the
##    curb, picket / chain-link / privacy fences, shade trees and a few
##    firs, a car in the driveway, and backyard whoop toys (swing set,
##    trampoline, laundry line, kiddie pool, basketball hoop over the
##    garage, doghouse, shed, picnic table, garden beds);
##  - per street: streetlights (lit at night, a soft pool of light under
##    each), street-name signs and stop signs at the intersections, fire
##    hydrants.
## Repeated props (trees, fence panels, posts, mailboxes, streetlights) are
## MultiMesh instances (unit meshes built once, shared); one-off props go
## into the block's merged house mesh through xb.gd. Everything is plain
## data until town.gd turns it into nodes; built on a worker thread.

const Breakable = preload("res://features/wanted/breakable.gd")
const Builder = preload("res://features/indoor/builder.gd")
const XB = preload("res://features/town/xb.gd")
const Kit = preload("res://features/poi/poi_kit.gd")
const Props = preload("res://features/roads/road_props.gd")
const L = preload("res://features/town/town_layout.gd")

const WHITE := Color("#f4f2ec")
const WOOD := Color("#9a7a55")
const WOOD_D := Color("#5d4430")
const CEDAR := Color("#8a5f3e")
const STEEL := Color("#8a9196")
const STEEL_D := Color("#50575c")
const MAILBOX := Color("#2b2f33")
const RED := Color("#b8322b")
const YELLOW := Color("#e1b52a")
const BLUE := Color("#3b78c2")
const POOL := Color("#4fb0d9")
const WATER := Color("#9fdcef")
const GREEN := Color("#3f7a3a")
const SIGN_G := Color("#1f6b45")
const ORANGE := Color("#e06a1a")
const NET := Color("#e8e8e8")
const NET_D := Color("#2a2c2e")
const MAT := Color("#1d1d1d")
const TARP := Color("#3d6d9a")
const SOIL := Color("#5a4330")
const CONCRETE := Color("#a6a39b")
const CLOTHES := [Color("#d9534f"), Color("#f0ad4e"), Color("#5bc0de"), Color("#ffffff"), Color("#5cb85c"), Color("#9b59b6")]
const CAR_COLORS := [Color("#8c2f2a"), Color("#2f4f73"), Color("#d8d2bf"), Color("#3f5f3a"), Color("#a0a4a8"), Color("#e2e2dc"),
	Color("#1f2226"), Color("#6b4a8a"), Color("#c49a3a")]
const LAMP := Color("#fff1c9")

const STREETLIGHT_SPACING := 34.0


static func kinds(b) -> void:
	var k = {WHITE: b.K_PAINTED_WOOD, WOOD: b.K_PLANKS, WOOD_D: b.K_WOOD, CEDAR: b.K_PLANKS, STEEL: b.K_METAL,
		STEEL_D: b.K_METAL, MAILBOX: b.K_PAINTED_METAL, RED: b.K_PAINTED_METAL, YELLOW: b.K_PAINTED_METAL,
		BLUE: b.K_PAINTED_METAL, POOL: b.K_PLAIN, WATER: b.K_PLAIN, GREEN: b.K_PLAIN, SIGN_G: b.K_PAINTED_METAL,
		ORANGE: b.K_PAINTED_METAL, NET: b.K_FABRIC, NET_D: b.K_FABRIC, MAT: b.K_FABRIC, TARP: b.K_FABRIC, SOIL: b.K_PLAIN, CONCRETE: b.K_CONCRETE}
	for c in CLOTHES:
		k[c] = b.K_FABRIC
	for kk in k:
		b.kinds[kk] = k[kk]
	Props.kinds(b)
	for c in CAR_COLORS:
		b.kinds[c] = b.K_PAINTED_METAL


# =====================================================================================
# Unit meshes (built once, shared by every MultiMesh)
# =====================================================================================

static var _meshes := {}
static var _mutex := Mutex.new()


static func unit_mesh(key: String) -> Mesh:
	_mutex.lock()
	var m = _meshes.get(key)
	if m == null:
		m = _make_tree(key) if key.begins_with("tree_") else _make_unit(key)
		_meshes[key] = m
	_mutex.unlock()
	return m


static func _make_unit(key: String) -> Mesh:
	var tmp = Node3D.new()
	var b = Builder.new(tmp, null, hash(key))
	kinds(b)
	b.jitter = 0.0
	match key:
		"picket":       # 2.4 m along +x, 1 m tall
			for k in 16:
				var x = 0.075 + k * 0.15
				b.cube(x - 0.035, x + 0.035, 0.05, 0.95, -0.012, 0.012, WHITE)
				b.box(Vector3(0.05, 0.05, 0.024), Vector3(x, 0.95, 0.0), WHITE, Vector3(0, 0, 45))
			for y in [0.25, 0.75]:
				b.cube(0.0, 2.4, y - 0.03, y + 0.03, -0.035, -0.012, WHITE)
		"chain":        # 2.4 m chain-link run: top rail, wire courses
			b.cube(0.0, 2.4, 1.17, 1.21, -0.02, 0.02, STEEL)
			for y in [0.08, 0.4, 0.7, 0.98]:
				b.cube(0.0, 2.4, y - 0.006, y + 0.006, -0.006, 0.006, STEEL_D)
			for k in 12:
				var x = 0.1 + k * 0.2
				b.beam(Vector3(x, 0.05, 0), Vector3(x + 0.2, 1.17, 0), 0.008, STEEL_D)
		"privacy":      # 2.4 m cedar board fence, 1.8 m
			b.cube(0.0, 2.4, 0.04, 1.8, -0.012, 0.012, CEDAR)
			for y in [0.3, 1.5]:
				b.cube(0.0, 2.4, y - 0.045, y + 0.045, -0.06, -0.012, WOOD_D)
			for k in 24:
				var x = 0.1 * k
				b.cube(x, x + 0.012, 0.04, 1.8, 0.012, 0.016, WOOD_D)
		"post_white":
			b.cube(-0.05, 0.05, -0.2, 1.05, -0.05, 0.05, WHITE)
			b.cube(-0.065, 0.065, 1.05, 1.1, -0.065, 0.065, WHITE)
		"post_steel":
			b.cube(-0.03, 0.03, -0.2, 1.25, -0.03, 0.03, STEEL)
		"post_wood":
			b.cube(-0.06, 0.06, -0.2, 1.9, -0.06, 0.06, WOOD_D)
		"mailbox":      # faces +z (the street)
			b.cube(-0.05, 0.05, -0.2, 1.05, -0.05, 0.05, WOOD)
			b.cube(-0.12, 0.12, 1.02, 1.25, -0.27, 0.27, MAILBOX)
			b.cube(-0.13, 0.13, 1.25, 1.31, -0.27, 0.27, MAILBOX)
			b.cube(0.12, 0.14, 1.1, 1.38, -0.15, -0.1, RED)
		"streetlight":  # steel pole, arm toward +z, head at 7.2 m
			b.cube(-0.09, 0.09, -0.3, 7.6, -0.09, 0.09, STEEL)
			b.cube(-0.2, 0.2, -0.3, 0.6, -0.2, 0.2, STEEL)
			b.beam(Vector3(0, 7.4, 0), Vector3(0, 7.55, 1.9), 0.07, STEEL)
			b.cube(-0.22, 0.22, 7.25, 7.55, 1.6, 2.4, STEEL_D)
		"streetlight_lens":
			b.cube(-0.17, 0.17, 7.2, 7.25, 1.66, 2.34, LAMP)
		"hydrant":
			b.cube(-0.13, 0.13, 0.0, 0.62, -0.13, 0.13, YELLOW)
			b.cube(-0.1, 0.1, 0.62, 0.72, -0.1, 0.1, YELLOW)
			b.cube(-0.2, 0.2, 0.35, 0.45, -0.06, 0.06, YELLOW)
	b.finish()
	var mesh: Mesh = null
	for c in tmp.get_children():
		if c is MeshInstance3D:
			mesh = c.mesh
	tmp.free()
	return mesh


static func _make_tree(key: String) -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk = Color("#5a4632")
	match key:
		"tree_shade":     # big-leaf maple / oak: trunk and three crown lobes
			_prim(st, _cyl(0.2, 0.28, 3.4), Transform3D(Basis(), Vector3(0, 1.7, 0)), trunk)
			_prim(st, _cyl(0.07, 0.12, 2.0), Transform3D(Basis.from_euler(Vector3(0.6, 0, 0.3)), Vector3(0.3, 3.6, -0.3)), trunk)
			for lobe in [[Vector3(0, 5.2, 0), 2.5, Color("#4d7a33")], [Vector3(1.4, 4.4, 0.6), 1.9, Color("#5a8a3a")],
					[Vector3(-1.2, 4.6, -0.7), 2.0, Color("#466f30")], [Vector3(0.2, 6.3, 0.4), 1.6, Color("#5f9140")]]:
				_prim(st, _sph(lobe[1]), Transform3D(Basis().scaled(Vector3(1.0, 0.82, 1.0)), lobe[0]), lobe[2])
		"tree_fir":       # Douglas fir: stacked cones
			_prim(st, _cyl(0.16, 0.26, 2.2), Transform3D(Basis(), Vector3(0, 1.1, 0)), trunk)
			var y = 1.4
			var r = 2.3
			for k in 5:
				var hgt = 3.0 - k * 0.25
				_prim(st, _cone(r, hgt), Transform3D(Basis(), Vector3(0, y + hgt * 0.5, 0)), Color("#2f5533").lightened(k * 0.03))
				y += hgt * 0.62
				r *= 0.78
		"tree_small":     # flowering / ornamental tree
			_prim(st, _cyl(0.08, 0.12, 1.8), Transform3D(Basis(), Vector3(0, 0.9, 0)), trunk)
			_prim(st, _sph(1.35), Transform3D(Basis().scaled(Vector3(1.0, 0.85, 1.0)), Vector3(0, 2.6, 0)), Color("#6f9a45"))
	st.generate_normals()
	var mesh = st.commit()
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mesh.surface_set_material(0, mat)
	return mesh


static func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m = CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 7
	m.rings = 1
	return m


static func _cone(r: float, h: float) -> CylinderMesh:
	var m = CylinderMesh.new()
	m.top_radius = 0.0
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 8
	m.rings = 1
	return m


static func _sph(r: float) -> SphereMesh:
	var m = SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 8
	m.rings = 5
	return m


static func _prim(st: SurfaceTool, prim: PrimitiveMesh, xf: Transform3D, col: Color) -> void:
	var arr = prim.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for i in idx:
		st.set_color(col)
		st.add_vertex(xf * verts[i])


# =====================================================================================
# Collections (per block): MultiMesh transforms + collision boxes
# =====================================================================================

static func new_props() -> Dictionary:
	return {"tree_shade": [], "tree_fir": [], "tree_small": [], "picket": [], "chain": [], "privacy": [],
		"post_white": [], "post_steel": [], "post_wood": [], "mailbox": [], "streetlight": [], "hydrant": [],
		"col": [], "spheres": [], "labels": []}


## Places no fence may cross: [point (town frame), radius]. Set by town.gd
## before the build (the radio tower's pad and mast stand in what the lot
## plan takes for a back yard, and a chain-link fence ran straight through).
static var keep_out: Array = []


static func _fence_blocked(p: Vector3) -> bool:
	for k in keep_out:
		var c: Vector3 = k[0]
		if Vector2(p.x - c.x, p.z - c.z).length() < float(k[1]):
			return true
	return false


# =====================================================================================
# The whole town's lots at once: buildings no fence may cross, toy spots
# =====================================================================================

## Every house, porch, garage and wing in town (town frame xz polygons, a
## little grown), in a grid of BCELL m cells. The real lots overlap here and
## there: a yard's back or side fence used to run straight through the
## neighbour's house or garage (133 runs), and through the next yard's
## trampoline or laundry line.
const BCELL := 16.0
const PORCH_D := {"ranch": 2.1, "farm": 3.1, "bungalow": 3.2, "cape": 1.9}
## Toy footprints: half extents along the lot (u) and back from the street (v).
const TOY_HALF := {"trampoline": Vector2(2.0, 2.0), "swing": Vector2(2.0, 1.0), "laundry": Vector2(3.1, 0.75),
	"pool": Vector2(1.65, 0.95), "doghouse": Vector2(1.05, 1.0), "shed": Vector2(1.65, 1.8), "picnic": Vector2(2.05, 0.8),
	"garden": Vector2(2.05, 0.55)}
static var _bgrid := {}
static var _fgrid := {}
## lot id -> [[u, v] or null per toy] (lot frame), from plan_lots().
static var toy_at := {}


static func _cells(r: Rect2) -> Array:
	var out = []
	for cx in range(floori(r.position.x / BCELL), floori(r.end.x / BCELL) + 1):
		for cy in range(floori(r.position.y / BCELL), floori(r.end.y / BCELL) + 1):
			out.append(Vector2i(cx, cy))
	return out


static func _grid_add(grid: Dictionary, item, pts: PackedVector2Array) -> void:
	var r = Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		r = r.expand(q)
	for k in _cells(r):
		if not grid.has(k):
			grid[k] = []
		grid[k].append(item)


## The items in the cells under pts whose box meets theirs (items:
## [Rect2, ...]; an item in two cells can come back twice).
static func _grid_get(grid: Dictionary, pts: PackedVector2Array) -> Array:
	var r = Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		r = r.expand(q)
	var out = []
	for k in _cells(r):
		for it in grid.get(k, []):
			if (it[0] as Rect2).intersects(r, true):
				out.append(it)
	return out


static func _bounds(pts: PackedVector2Array) -> Rect2:
	var r = Rect2(pts[0], Vector2.ZERO)
	for q in pts:
		r = r.expand(q)
	return r


## A lot-frame rectangle (u0..u1, v0..v1) as a town-frame xz polygon.
static func _lot_poly(lx: Transform3D, u0: float, u1: float, v0: float, v1: float) -> PackedVector2Array:
	var out = PackedVector2Array()
	for q in [[u0, v0], [u1, v0], [u1, v1], [u0, v1]]:
		var p = lx * Vector3(q[0], 0, -q[1])
		out.append(Vector2(p.x, p.z))
	return out


## Before any yard is built (town.gd, on the worker): register the
## buildings, then find each yard's toys a spot clear of every building,
## every (possible) fence and the other toys, as near the old spot as can
## be. plans: town_layout.house_plan()s (with "lx").
static func plan_lots(plans: Array) -> void:
	_bgrid = {}
	_fgrid = {}
	toy_at = {}
	for h in plans:
		var lx: Transform3D = h.lx
		var w = float(h.w)
		var d = float(h.d)
		var rects = [[h.u - w * 0.5, h.u + w * 0.5, h.v - d * 0.5 - float(PORCH_D.get(h.kit, 2.0)), h.v + d * 0.5]]
		var g: Dictionary = h.garage
		if g.kind != "none":
			rects.append([g.u - g.w * 0.5, g.u + g.w * 0.5, g.v - g.d * 0.5, g.v + g.d * 0.5])
		for wg in h.get("wings", []):
			rects.append([float(wg[0]), float(wg[1]), float(wg[2]), float(wg[3])])
		for r in rects:
			var poly = _lot_poly(lx, r[0] - 0.25, r[1] + 0.25, r[2] - 0.25, r[3] + 0.25)
			_grid_add(_bgrid, [_bounds(poly), poly], poly)
		for seg in _fence_lines(h):
			_grid_add(_fgrid, [_bounds(seg), seg, h.lot], seg)
	var placed := {}
	for h in plans:
		var toys: Array = TOYS.get(h.lot, [])
		if toys.is_empty():
			continue
		var spots = []
		for i in toys.size():
			spots.append(_toy_spot(h, i, toys[i], placed))
		toy_at[h.lot] = spots


## The fence runs a lot may have (back, two sides), town frame.
static func _fence_lines(h: Dictionary) -> Array:
	var yd: Array = h.yard
	var u0 = float(yd[0])
	var u1 = float(yd[1])
	var back_v = float(yd[3]) if str(h.facing) == "s" else float(yd[2])
	var sgn = float(h.sgn)
	var hbv = float(h.v) + sgn * float(h.d) * 0.5
	var bv = back_v - sgn * 0.35
	var lx: Transform3D = h.lx
	var P = func(u: float, v: float) -> Vector2:
		var p = lx * Vector3(u, 0, -v)
		return Vector2(p.x, p.z)
	return [PackedVector2Array([P.call(u0 + 0.3, bv), P.call(u1 - 0.3, bv)]),
		PackedVector2Array([P.call(u0 + 0.3, hbv + sgn * 1.0), P.call(u0 + 0.3, bv)]),
		PackedVector2Array([P.call(u1 - 0.3, hbv + sgn * 1.0), P.call(u1 - 0.3, bv)])]


## The toy's old spot (two slots across the yard, halfway back; the garden
## along the back fence), or the nearest one clear of everything. null for
## the hoop (on the garage). If nothing is clear it keeps the old spot and
## the fences give way round it (keep_out).
static func _toy_spot(h: Dictionary, i: int, toy: String, placed: Dictionary):
	if toy == "hoop":
		return null
	var yd: Array = h.yard
	var u0 = float(yd[0])
	var u1 = float(yd[1])
	var sgn = float(h.sgn)
	var back_v = float(yd[3]) if str(h.facing) == "s" else float(yd[2])
	var hbv = float(h.v) + sgn * float(h.d) * 0.5
	var su = lerpf(u0, u1, [0.28, 0.72][i % 2])
	var sv = hbv + sgn * clampf(absf(back_v - hbv) * 0.5, 2.2, 6.0)
	if toy == "garden":
		sv = back_v - sgn * 1.3
	var half: Vector2 = TOY_HALF[toy]
	var lx: Transform3D = h.lx
	var cands = []
	for du in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4, 3.2, -3.2, 4.0, -4.0]:
		for dv in ([0.0, -0.5] if toy == "garden" else [0.0, 1.0, -1.0, 2.0, -2.0, 3.0]):
			cands.append([absf(du) + absf(dv) * 1.2, su + du, sv + sgn * dv])
	cands.sort_custom(func(a, b): return a[0] < b[0])
	for c in cands:
		var cu = float(c[1])
		var cv = float(c[2])
		if cu - half.x < u0 + 0.35 or cu + half.x > u1 - 0.35:
			continue
		if toy != "garden" and ((cv - sgn * half.y - hbv) * sgn < 0.6 or (back_v - (cv + sgn * half.y)) * sgn < 0.5):
			continue
		var poly = _lot_poly(lx, cu - half.x - 0.15, cu + half.x + 0.15, cv - half.y - 0.15, cv + half.y + 0.15)
		if _toy_clear(poly, h.lot, toy, placed):
			placed[poly] = _bounds(poly)
			return [cu, cv]
	var p0 = lx * Vector3(su, 0, -sv)
	keep_out.append([p0, maxf(half.x, half.y) + 0.3])
	return [su, sv]


static func _toy_clear(poly: PackedVector2Array, lot: String, toy: String, placed: Dictionary) -> bool:
	for b in _grid_get(_bgrid, poly):
		if not Geometry2D.intersect_polygons(poly, b[1]).is_empty():
			return false
	for f in _grid_get(_fgrid, poly):
		# (The garden lines its own back fence: that one it may touch.)
		if toy == "garden" and f[2] == lot:
			continue
		if not Geometry2D.intersect_polyline_with_polygon(f[1], poly).is_empty():
			return false
	var rb = _bounds(poly)
	for q in placed:
		if (placed[q] as Rect2).intersects(rb) and not Geometry2D.intersect_polygons(poly, q).is_empty():
			return false
	return true


## Does the fence panel a..b (town frame) cross a building?
static func _fence_in_building(a: Vector3, b: Vector3) -> bool:
	var seg = PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, b.z)])
	for it in _grid_get(_bgrid, seg):
		if not Geometry2D.intersect_polyline_with_polygon(seg, it[1]).is_empty():
			return true
	return false


## A fence run from a to b (town frame, y on the ground), split into
## panels of about 2.4 m that follow the ground. Panels inside a keep_out
## circle are left out, and the run's collision stops and starts with them.
static func fence(props: Dictionary, kind: String, a: Vector3, b: Vector3, ground: Callable) -> void:
	var flat = Vector3(b.x - a.x, 0, b.z - a.z)
	var len = flat.length()
	if len < 0.6:
		return
	var n = maxi(1, roundi(len / 2.4))
	var post = {"picket": "post_white", "chain": "post_steel", "privacy": "post_wood"}[kind]
	var hgt = {"picket": 1.0, "chain": 1.2, "privacy": 1.8}[kind]
	var yaw = atan2(-(b.z - a.z), b.x - a.x)
	var prev = Vector3(a.x, ground.call(a), a.z)
	var run_from = prev          # start of the unbroken stretch being built
	var run_on = false
	for k in n:
		var q = a.lerp(b, float(k + 1) / n)
		var cur = Vector3(q.x, ground.call(q), q.z)
		if _fence_blocked((prev + cur) * 0.5) or _fence_in_building(prev, cur):
			if run_on:
				_fence_col(props, run_from, prev, hgt, yaw)
			run_on = false
		else:
			if not run_on:
				run_on = true
				run_from = prev
				props[post].append(Transform3D(Basis(), prev))
			var d = cur - prev
			var side = Vector3(d.x, 0, d.z).normalized().cross(Vector3.UP)
			props[kind].append(Transform3D(Basis(d / 2.4, Vector3.UP, side), prev))
			props[post].append(Transform3D(Basis(), cur))
		prev = cur
	if run_on:
		_fence_col(props, run_from, prev, hgt, yaw)


static func _fence_col(props: Dictionary, a: Vector3, b: Vector3, hgt: float, yaw: float) -> void:
	var len = Vector2(b.x - a.x, b.z - a.z).length()
	if len < 0.1:
		return
	props.col.append([Transform3D(Basis(Vector3.UP, yaw), (a + b) * 0.5 + Vector3(0, hgt * 0.5, 0)), Vector3(len, hgt, 0.06)])


static func tree(props: Dictionary, kind: String, p: Vector3, rng: RandomNumberGenerator) -> void:
	var s = rng.randf_range(0.8, 1.2)
	if kind == "tree_fir":
		s = rng.randf_range(0.9, 1.45)
	var xf = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.1), s)), p)
	props[kind].append(xf)
	var trunk_h = {"tree_shade": 3.4, "tree_fir": 2.2, "tree_small": 1.8}[kind] * s
	props.col.append([Transform3D(Basis(), p + Vector3(0, trunk_h * 0.5, 0)), Vector3(0.45, trunk_h, 0.45) * s])
	var crown = {"tree_shade": [5.0, 2.3], "tree_fir": [4.5, 1.7], "tree_small": [2.6, 1.15]}[kind]
	props.spheres.append([p + Vector3(0, crown[0] * s, 0), crown[1] * s])


# =====================================================================================
# A lot's yard
# =====================================================================================

## Toys per lot id (deterministic, so the gaps and crystals are always in the same yards).
const TOYS := {
	"a1": ["trampoline", "garden"], "a2": ["doghouse", "picnic"], "a3": ["swing", "shed"], "a4": ["pool", "laundry"],
	"b1": ["picnic", "garden"], "b2": ["swing", "laundry"], "b3": ["laundry", "shed"], "b4": ["hoop", "trampoline"],
	"c1": ["pool"], "c2": ["shed", "garden"], "c3": ["picnic", "swing"], "c4": ["trampoline"],
	"d1": ["laundry", "garden"], "d2": ["shed", "picnic"], "d3": ["doghouse", "pool"], "d4": ["swing", "trampoline"],
	"e1": ["shed", "hoop"], "e2": ["trampoline", "laundry"], "e3": ["picnic"],
	"g1": ["laundry", "shed", "garden"], "g2": ["swing", "hoop"], "g3": ["trampoline", "picnic"], "g4": ["doghouse", "garden"],
	"s1": ["pool"], "s2": ["picnic"], "s3": ["shed", "hoop"],
}
## Which toy in which yard is a marked gap / hides a crystal.
const GAP_TOYS := {"b2/swing": ["swing_set", "Through the Swing Set", 15], "c4/trampoline": ["trampoline", "Under the Trampoline", 25],
	"b4/hoop": ["driveway_hoop", "Driveway Hoop", 30]}
const CRYSTAL_TOYS := {"a4/pool": ["kiddie_pool", 15, "Floating in the kiddie pool."], "d3/doghouse": ["doghouse", 15, "On the doghouse roof."]}


## ctx: {"paint", "props", "ground" (town Vector3 -> town y), "xb" (group
## builder XB, town frame shifted by the group's y), "group_y", "out" (spec
## dict: gaps, crystals, people), "house_xf" (town frame), "garage_xf"}.
## The lot (and h) are in the lot's own frame (town_layout.gd: u' along the
## street, v' back from the sidewalk); h.lx takes it into the town frame.
static func lot_yard(ctx: Dictionary, h: Dictionary, lot: Array) -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = int(h.rng_seed) + 991
	var u0: float = lot[2]
	var u1: float = lot[3]
	var v0: float = lot[4]
	var v1: float = lot[5]
	var facing: String = h.facing
	var sgn: float = h.sgn
	var front_v: float = h.front_v
	var back_v = v1 if facing == "s" else v0
	var paint = ctx.paint
	var props: Dictionary = ctx.props
	var ground: Callable = ctx.ground
	var lx: Transform3D = h.get("lx", Transform3D.IDENTITY)
	var T = func(u: float, v: float) -> Vector3: return lx * Vector3(u, 0, -v)
	var lot_rot = L.facing_angle(facing) + float(h.get("la", 0.0))
	var g: Dictionary = h.garage
	var has_garage = g.kind != "none"
	# --- Driveway and front walk -------------------------------------------------------
	var dw = 5.4 if g.kind == "garage2" else 3.0
	var dr_v0 = front_v
	var dr_v1 = float(g.v) - sgn * float(g.d) * 0.5
	if has_garage:
		var dmid = T.call(float(g.u), (dr_v0 + dr_v1) * 0.5)
		paint.rect(Transform3D(Basis(Vector3.UP, lot_rot), dmid), Vector2(dw * 0.5, absf(dr_v1 - dr_v0) * 0.5 + 0.1), CONCRETE, 0.045)
	# The front walk runs from the sidewalk to the foot of the porch steps
	# (it used to run to where a townsperson stands on the porch: on most
	# houses that was a metre or more to the side of the steps).
	var porch_l: Vector3 = lx.affine_inverse() * (ctx.get("steps_town", ctx.porch_town) as Vector3)
	var walk_u = porch_l.x
	var pv = -porch_l.z
	paint.rect(Transform3D(Basis(Vector3.UP, lot_rot), T.call(walk_u, (front_v + pv) * 0.5)), Vector2(0.6, absf(pv - front_v) * 0.5), CONCRETE, 0.05)
	# The porch (lot frame u range, and how far toward the street it reaches).
	var porch_u = [walk_u, walk_u]
	var porch_v = pv
	if ctx.has("porch_corners"):
		porch_u = [INF, -INF]
		for c in ctx.porch_corners:
			var q: Vector3 = lx.affine_inverse() * (c as Vector3)
			porch_u = [minf(porch_u[0], q.x), maxf(porch_u[1], q.x)]
			porch_v = minf(porch_v, -q.z) if sgn > 0.0 else maxf(porch_v, -q.z)
	# --- Mailbox at the curb beside the driveway ------------------------------------------
	var mb_u = float(g.u) + (dw * 0.5 + 0.8) * (1.0 if float(g.u) < walk_u else -1.0)
	if not has_garage:
		mb_u = walk_u + 1.6
	var mb = T.call(mb_u, front_v - sgn * (float(h.get("walk", L.WALK)) + 0.35))
	mb.y = ground.call(mb)
	props.mailbox.append(Transform3D(Basis(Vector3.UP, lot_rot), mb))
	props.col.append([Transform3D(Basis(Vector3.UP, lot_rot), mb + Vector3(0, 0.65, 0)), Vector3(0.26, 1.3, 0.56)])
	var name_i = absi(hash(h.lot)) % L.NAMES.size()
	props.labels.append({"text": L.NAMES[name_i], "pos": mb + Vector3(0, 1.17, 0), "rot": lot_rot + PI * 0.5, "side": 0.125})
	# --- Fences -----------------------------------------------------------------------
	var fr = rng.randf()
	if fr < 0.4:
		# Picket fence along the front, gaps for the walk and the driveway.
		var fv = front_v + sgn * 0.4
		var cuts = [[walk_u - 0.8, walk_u + 0.8], [float(g.u) - dw * 0.5 - 0.3, float(g.u) + dw * 0.5 + 0.3]]
		# (A porch that comes out to the fence line: no fence through it.)
		if (porch_v - fv) * sgn < 0.6:
			cuts.append([porch_u[0] - 0.4, porch_u[1] + 0.4])
		cuts.sort_custom(func(a, b): return a[0] < b[0])
		var x = u0 + 0.3
		for cu in cuts:
			if cu[0] > x + 0.5:
				fence(props, "picket", T.call(x, fv), T.call(cu[0], fv), ground)
			x = maxf(x, cu[1])
		if u1 - 0.3 > x + 0.5:
			fence(props, "picket", T.call(x, fv), T.call(u1 - 0.3, fv), ground)
	var back_kind = ["chain", "privacy", "chain", "", "privacy"][rng.randi() % 5]
	var house_back_v = float(h.v) + sgn * float(h.d) * 0.5
	if back_kind != "":
		var bv = back_v - sgn * 0.35
		fence(props, back_kind, T.call(u0 + 0.3, bv), T.call(u1 - 0.3, bv), ground)
		for su in [u0 + 0.3, u1 - 0.3]:
			fence(props, back_kind, T.call(su, house_back_v + sgn * 1.0), T.call(su, bv), ground)
	# --- Trees ------------------------------------------------------------------------
	var front_mid_v = front_v + sgn * float(h.setback) * 0.45
	var tu = walk_u + (rng.randf_range(2.5, 4.0) * (-1.0 if float(g.u) > walk_u else 1.0))
	if tu > u0 + 1.5 and tu < u1 - 1.5 and rng.randf() < 0.85:
		var p = T.call(tu, front_mid_v)
		p.y = ground.call(p) - 0.1
		tree(props, "tree_shade" if rng.randf() < 0.75 else "tree_small", p, rng)
	var nb = 1 + int(rng.randf() < 0.5)
	for k in nb:
		var bu = lerpf(u0 + 2.5, u1 - 2.5, rng.randf())
		var bv = back_v - sgn * rng.randf_range(1.8, 2.8)
		if absf(bv - house_back_v) < 3.0:
			continue
		var p = T.call(bu, bv)
		p.y = ground.call(p) - 0.1
		tree(props, "tree_fir" if rng.randf() < 0.35 else "tree_shade", p, rng)
	# --- Car in the driveway --------------------------------------------------------------
	if rng.randf() < 0.65 and str(h.enter) != "garage" and has_garage and float(h.get("setback", 7.0)) > 6.4:
		var cv = front_v + sgn * 3.2
		var cp = T.call(float(g.u), cv)
		cp.y = ground.call(cp)
		var t = Transform3D(Basis(Vector3.UP, lot_rot + PI * 0.5 * (1.0 if sgn > 0.0 else -1.0)), cp - Vector3(0, ctx.group_y, 0))
		var col = CAR_COLORS[rng.randi() % CAR_COLORS.size()]
		var is_pickup = rng.randf() < 0.3
		var wagon = rng.randf() < 0.3
		# Its own node (features/roads/parked_vehicle.gd) so it settles onto
		# the live ground near the drone, with its shootable hitbox (dent,
		# sparks, car alarm: features/wanted) riding along.
		Props.parked(ctx.xb.b.target, ctx.xb.base * t, "pickup" if is_pickup else ("wagon" if wagon else "sedan"), col,
			int(h.seed) + 7, Vector3(2.7, 0.9, 1.0) if is_pickup else Vector3(2.3, 0.8, 0.95))
	# --- Backyard toys --------------------------------------------------------------------
	var toys: Array = TOYS.get(h.lot, [])
	var slots = [0.28, 0.72]
	var depth_back = absf(back_v - house_back_v)
	for i in toys.size():
		var toy: String = toys[i]
		if toy == "hoop":
			_hoop(ctx, h, lot)
			continue
		var su = lerpf(u0, u1, slots[i % 2])
		var sv = house_back_v + sgn * clampf(depth_back * 0.5, 2.2, 6.0)
		if toy == "garden":
			sv = back_v - sgn * 1.3
		# (Moved clear of fences, buildings and the next yard's toys: plan_lots.)
		var spot: Array = toy_at.get(h.lot, [])
		if i < spot.size() and spot[i] != null:
			su = float(spot[i][0])
			sv = float(spot[i][1])
		var p = T.call(su, sv)
		p.y = ground.call(p)
		var key = h.lot + "/" + toy
		var x = XB.new(ctx.xb.b, Transform3D(Basis(Vector3.UP, lot_rot), p - Vector3(0, ctx.group_y, 0)))
		x.collide_default = true
		match toy:
			"swing":
				_swing(x, ctx, GAP_TOYS.get(key))
			"trampoline":
				_trampoline(x, ctx, GAP_TOYS.get(key))
			"laundry":
				_laundry(x, rng)
			"pool":
				_pool(x, ctx, CRYSTAL_TOYS.get(key))
			"doghouse":
				_doghouse(x, ctx, CRYSTAL_TOYS.get(key), h)
			"shed":
				_shed(x)
			"picnic":
				_picnic(x)
			"garden":
				_garden(x)


static func _swing(x, ctx: Dictionary, gap) -> void:
	var top = 2.25
	x.member(Vector3(-1.9, top, 0), Vector3(1.9, top, 0), 0.1, 0.1, Color("#4e7f3a"), true)
	for sx in [-1.8, 1.8]:
		for sz in [-0.9, 0.9]:
			x.member(Vector3(sx, -0.1, sz), Vector3(sx, top, 0), 0.07, 0.07, Color("#4e7f3a"), true)
	for k in 2:
		var cx = -0.75 + k * 1.5
		for c in [-0.22, 0.22]:
			x.member(Vector3(cx + c, top, 0), Vector3(cx + c, 0.5, 0), 0.012, 0.012, STEEL, false)
		x.cube(cx - 0.24, cx + 0.24, 0.44, 0.5, -0.12, 0.12, YELLOW if k == 0 else RED, false)
	if gap != null:
		var xf = Transform3D(Basis(), Vector3(0, 1.4, 0))
		var g = {"id": gap[0], "name": gap[1], "xf": x.base * xf, "hw": 1.65, "hh": 0.8, "reward": gap[2], "group": true}
		ctx.out.gaps.append(g)
		Kit.gap_marker(x.b, g.xf, g.hw, g.hh)


## A round backyard trampoline: black jumping mat, blue spring pad round
## it on a steel frame ring, four W legs, and on about half of them the
## safety net (padded poles, a top rope, a few courses of netting). (It used
## to be two crossed black squares with twelve blue boxes standing out from
## the rim like spokes: a dark star, not a trampoline.)
static func _trampoline(x, ctx: Dictionary, gap) -> void:
	var r = 1.8               # frame ring
	var y = 0.85              # frame height
	var n = 16
	var step = TAU / n
	# Frame ring (steel), padding over the springs (blue), mat (black).
	for k in n:
		var a0 = k * step
		var a1 = (k + 1) * step
		x.member(Vector3(sin(a0) * r, y - 0.04, cos(a0) * r), Vector3(sin(a1) * r, y - 0.04, cos(a1) * r), 0.05, 0.05, STEEL, false)
		var am = (k + 0.5) * step
		var rp = r - 0.17
		var seg = 2.0 * (rp + 0.22) * tan(step * 0.5) * 1.02
		x.box(Vector3(seg, 0.07, 0.44), Vector3(sin(am) * rp, y + 0.02, cos(am) * rp), BLUE, Vector3(0, rad_to_deg(am), 0), false)
	var rm = r - 0.36
	var c = Vector3(0, y + 0.005, 0)
	for k in n / 2:
		var p = []
		for j in 3:
			var a = (k * 2 + j) * step
			p.append(Vector3(sin(a) * rm, y + 0.005, cos(a) * rm))
		# Top face counter-clockwise from above, and the underside (seen from
		# below when you fly under it).
		x.b.quad(x.base * c, x.base * p[0], x.base * p[1], x.base * p[2], MAT)
		x.b.quad(x.base * (c - Vector3(0, 0.01, 0)), x.base * (p[2] - Vector3(0, 0.01, 0)), x.base * (p[1] - Vector3(0, 0.01, 0)),
			x.base * (p[0] - Vector3(0, 0.01, 0)), MAT)
	# Collision: the mat and pad as one octagon (two crossed boxes).
	for rot in [0.0, 45.0]:
		_col(x, Vector3(0, y, 0), Vector3(r * 1.66, 0.12, r * 1.66), rot)
	# Four W legs (two uprights and a ground bar each), off the axes so the
	# way under stays open.
	for k in 4:
		var am = PI * 0.25 + k * PI * 0.5
		var pts = []
		for da in [-0.2, 0.2]:
			var a = am + da
			var top = Vector3(sin(a) * r, y - 0.06, cos(a) * r)
			var foot = Vector3(sin(a) * r, 0.03, cos(a) * r)
			x.member(foot, top, 0.045, 0.045, STEEL, false)
			pts.append(foot)
		x.member(pts[0], pts[1], 0.045, 0.045, STEEL, false)
		_col(x, (pts[0] + pts[1]) * 0.5 + Vector3(0, y * 0.5, 0), Vector3(0.1, y, (pts[0] - pts[1]).length() + 0.1), rad_to_deg(am) + 90.0)
	# The safety net on about half of them.
	if int(absf(x.base.origin.x * 3.7 + x.base.origin.z * 5.3)) % 2 == 0:
		var poles = 8
		var top_y = y + 1.75
		var rn = r - 0.05
		var tops = []
		for k in poles:
			var a = (k + 0.5) * TAU / poles
			var b = Vector3(sin(a) * rn, y, cos(a) * rn)
			x.member(b, b + Vector3(0, top_y - y, 0), 0.07, 0.07, BLUE, false)
			_col(x, b + Vector3(0, (top_y - y) * 0.5, 0), Vector3(0.08, top_y - y, 0.08), 0.0)
			tops.append(b)
		for k in poles:
			var p0: Vector3 = tops[k]
			var p1: Vector3 = tops[(k + 1) % poles]
			x.member(p0 + Vector3(0, top_y - y, 0), p1 + Vector3(0, top_y - y - 0.08, 0), 0.03, 0.03, NET_D, false)
			for hy in [0.45, 0.9, 1.3]:
				x.member(p0 + Vector3(0, hy, 0), p1 + Vector3(0, hy, 0), 0.012, 0.012, NET_D, false)
			for t in [0.25, 0.5, 0.75]:
				var q = p0.lerp(p1, t)
				x.member(q + Vector3(0, 0.08, 0), q + Vector3(0, top_y - y - 0.06, 0), 0.012, 0.012, NET_D, false)
	if gap != null:
		var xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0.38, 0))
		var g = {"id": gap[0], "name": gap[1], "xf": x.base * xf, "hw": 1.3, "hh": 0.33, "reward": gap[2], "group": true}
		ctx.out.gaps.append(g)
		Kit.gap_marker(x.b, g.xf, g.hw, g.hh)


## An invisible collision box (yaw in degrees about its centre).
static func _col(x, center: Vector3, size: Vector3, yaw_deg: float) -> void:
	if x.b.body == null:
		return
	var cs = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.transform = x.base * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), center)
	x.b.body.add_child(cs)


static func _laundry(x, rng: RandomNumberGenerator) -> void:
	for sx in [-3.0, 3.0]:
		x.cube(sx - 0.05, sx + 0.05, -0.2, 2.0, -0.05, 0.05, STEEL, true)
		x.cube(sx - 0.04, sx + 0.04, 1.9, 1.96, -0.7, 0.7, STEEL, false)
	for lz in [-0.5, 0.0, 0.5]:
		x.cube(-3.0, 3.0, 1.93, 1.94, lz - 0.005, lz + 0.005, NET, false)
		var px = -2.6
		while px < 2.4:
			if rng.randf() < 0.55:
				var w = rng.randf_range(0.35, 0.8)
				var hh = rng.randf_range(0.4, 0.75)
				x.cube(px, px + w, 1.93 - hh, 1.93, lz - 0.01, lz + 0.01, CLOTHES[rng.randi() % CLOTHES.size()], false)
				px += w + 0.15
			else:
				px += 0.5


static func _pool(x, ctx: Dictionary, cr) -> void:
	Kit.ring(x, Vector3.ZERO, 0.9, 0.0, 0.3, 12, 0.08, POOL, true)
	x.cube(-0.85, 0.85, 0.0, 0.2, -0.85, 0.85, WATER, false)
	x.box(Vector3(1.2, 0.2, 1.2), Vector3(0, 0.1, 0), WATER, Vector3(0, 45, 0), false)
	x.cube(1.3, 1.6, 0.0, 0.18, -0.2, 0.2, YELLOW, false)
	if cr != null:
		ctx.out.crystals.append([cr[0], x.to_parent(Vector3(0, 0.45, 0)), cr[1], 0.35, cr[2]])


static func _doghouse(x, ctx: Dictionary, cr, h: Dictionary) -> void:
	x.cube(-0.6, 0.6, 0.0, 0.08, -0.5, 0.5, WOOD, true)
	x.wall_x(0.48, -0.6, 0.6, 0.08, 0.8, 0.05, [[-0.18, 0.18, 0.08, 0.55]], RED)
	x.wall_x(-0.48, -0.6, 0.6, 0.08, 0.8, 0.05, [], RED)
	x.wall_z(-0.58, -0.45, 0.45, 0.08, 0.8, 0.05, [], RED)
	x.wall_z(0.58, -0.45, 0.45, 0.08, 0.8, 0.05, [], RED)
	x.gable_x(-0.6, 0.6, 0.0, 0.5, 0.8, 1.15, 0.1, 0.12, 0.05, Color("#3d3f42"), true)
	x.gable_end_x(-0.58, 0.0, 0.5, 0.8, 1.15, 0.05, RED, true)
	x.gable_end_x(0.58, 0.0, 0.5, 0.8, 1.15, 0.05, RED, true)
	var l = x.label("BISCUIT" if str(h.enter) == "doggy" else "REX", Vector3(0, 0.66, 0.51), 0.0, 0.0022, Color(1, 1, 0.9))
	l.outline_size = 0
	l.visibility_range_end = 10.0
	x.cube(0.8, 1.0, 0.0, 0.08, 0.3, 0.5, STEEL, false)
	if cr != null:
		ctx.out.crystals.append([cr[0], x.to_parent(Vector3(0, 1.38, 0)), cr[1], 0.33, cr[2]])
	ctx.out.dogs.append(x.to_parent(Vector3(0.0, 0.0, 0.95)) + Vector3(0, ctx.group_y, 0))


static func _shed(x) -> void:
	var c = Color("#b9b19a")
	x.cube(-1.6, 1.6, -0.2, 0.08, -1.3, 1.3, Color("#8d8a82"), true)
	x.wall_x(1.25, -1.5, 1.5, 0.08, 2.1, 0.08, [[-0.55, 0.55, 0.08, 1.9]], c)
	x.wall_x(-1.25, -1.5, 1.5, 0.08, 2.1, 0.08, [[-0.3, 0.3, 1.1, 1.6]], c)
	x.wall_z(-1.46, -1.2, 1.2, 0.08, 2.1, 0.08, [], c)
	x.wall_z(1.46, -1.2, 1.2, 0.08, 2.1, 0.08, [], c)
	x.gable_x(-1.5, 1.5, 0.0, 1.25, 2.1, 2.75, 0.15, 0.2, 0.08, Color("#4a5a46"), true)
	x.gable_end_x(-1.46, 0.0, 1.25, 2.1, 2.75, 0.08, c, true)
	x.gable_end_x(1.46, 0.0, 1.25, 2.1, 2.75, 0.08, c, true)
	x.box(Vector3(1.05, 1.8, 0.05), Vector3(-0.55 - 0.45, 1.0, 1.25 + 0.5), Color("#6b4a2e"), Vector3(0, -80, 0), true)
	x.cube(-0.4, 0.4, 0.08, 0.5, -0.9, -0.3, RED, false)


static func _picnic(x) -> void:
	x.cube(-0.9, 0.9, 0.72, 0.78, -0.38, 0.38, WOOD, true)
	for sz in [-0.72, 0.72]:
		x.cube(-0.9, 0.9, 0.42, 0.46, sz - 0.14, sz + 0.14, WOOD, true)
	for lx in [-0.75, 0.75]:
		x.cube(lx - 0.04, lx + 0.04, 0.0, 0.72, -0.6, 0.6, WOOD_D, false)
	x.cube(1.6, 1.85, 0.0, 0.8, -0.12, 0.12, STEEL_D, true)
	x.cube(1.45, 2.0, 0.8, 1.05, -0.25, 0.25, Color("#1f1f1f"), true)


static func _garden(x) -> void:
	for k in 2:
		var gx = -1.1 + k * 2.2
		x.cube(gx - 0.9, gx + 0.9, -0.1, 0.32, -0.5, 0.5, WOOD, true)
		x.cube(gx - 0.82, gx + 0.82, 0.32, 0.34, -0.42, 0.42, SOIL, false)
		for j in 4:
			x.box(Vector3(0.28, 0.3, 0.28), Vector3(gx - 0.6 + j * 0.4, 0.48, 0.0), GREEN, Vector3(0, j * 20, 0), false)


## A basketball hoop on the garage's front gable, over the driveway.
static func _hoop(ctx: Dictionary, h: Dictionary, lot: Array) -> void:
	var g: Dictionary = h.garage
	if g.kind == "carport" or g.kind == "none":
		return
	var gxf: Transform3D = ctx.garage_xf
	var x = XB.new(ctx.xb.b, Transform3D(gxf.basis, gxf.origin - Vector3(0, ctx.group_y, 0)))
	x.collide_default = true
	var zf = float(g.d) * 0.5 + 0.1
	x.cube(-0.9, 0.9, 2.7, 3.75, zf + 0.25, zf + 0.29, WHITE, true)
	x.cube(-0.3, 0.3, 2.95, 3.4, zf + 0.29, zf + 0.3, RED, false)
	x.cube(-0.08, 0.08, 2.9, 3.1, zf, zf + 0.25, STEEL_D, false)
	var rim = Vector3(0, 3.05, zf + 0.29 + 0.25)
	Kit.ring(x, rim, 0.23, -0.02, 0.02, 10, 0.02, ORANGE, false)
	for k in 10:
		var a = (k + 0.5) * TAU / 10.0
		x.member(rim + Vector3(sin(a) * 0.23, -0.02, cos(a) * 0.23), rim + Vector3(sin(a) * 0.15, -0.42, cos(a) * 0.15), 0.012, 0.012, NET, false)
	var key = h.lot + "/hoop"
	var gap = GAP_TOYS.get(key)
	if gap != null:
		var gx = {"id": gap[0], "name": gap[1], "xf": x.base * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), rim), "hw": 0.19, "hh": 0.19,
			"reward": gap[2], "group": true}
		ctx.out.gaps.append(gx)
		Kit.gap_marker(x.b, gx.xf, gx.hw, gx.hh)


# =====================================================================================
# Streets: lights, signs, hydrants
# =====================================================================================

## Street furniture along the town streets (town frame). ctx: {"props",
## "xb" (street builder XB, town frame), "ground", "labels" (array)}.
## Streets are the real ones (any direction): streetlights alternate sides
## every STREETLIGHT_SPACING m, clear of junctions; each junction has a
## corner post with the street-name blades and a stop sign on every
## approach that ends there.
## ctx: {"ground": Callable, "at": Callable(uv: Vector2) -> {"props", "xb",
## "labels"}}: each prop goes into the town tile it stands in.
static func streets(ctx: Dictionary) -> void:
	var ground: Callable = ctx.ground
	var at: Callable = ctx.at
	var T = func(u: float, v: float) -> Vector3: return Vector3(u, 0, -v)
	var crossings = []
	for st in L.STOPS:
		crossings.append(Vector2(st[0], st[1]))
	for s in L.STREETS:
		if s.a.get("main", false):
			crossings.append(Vector2(s.pts[0][0], s.pts[0][1]))
	var by_id = {}
	for s in L.STREETS:
		by_id[s.id] = s
	var k = 0
	for s in L.STREETS:
		var off = float(s.hw) + float(s.walk) + 0.35
		if s.class in ["primary", "secondary"] and float(s.walk) > 2.2:
			off = float(s.hw) + float(s.walk) - 0.6       # downtown: lamps at the curb side of the wide sidewalk
		var pts: Array = s.pts
		var acc = 0.0
		var next_at = 10.0
		for i in pts.size() - 1:
			var a = Vector2(pts[i][0], pts[i][1])
			var b = Vector2(pts[i + 1][0], pts[i + 1][1])
			var d = b - a
			var len = d.length()
			if len < 0.01:
				continue
			var dir = d / len
			var nm = Vector2(-dir.y, dir.x)
			while next_at <= acc + len:
				var q = a + dir * (next_at - acc)
				var near_x = false
				for c in crossings:
					if q.distance_to(c) < 11.0:
						near_x = true
				if near_x:
					next_at += 3.0
					continue
				if L.in_town_local(q):
					var side = 1.0 if k % 2 == 0 else -1.0
					var p2 = q + nm * side * off
					var p = T.call(p2.x, p2.y)
					p.y = ground.call(p)
					var arm = -Vector3(nm.x, 0, -nm.y) * side      # toward the street
					var lc: Dictionary = at.call(p2)
					lc.lights.append(Transform3D(Basis(Vector3.UP, atan2(arm.x, arm.z)), p))
					lc.props.col.append([Transform3D(Basis(), p + Vector3(0, 3.8, 0)), Vector3(0.2, 7.6, 0.2)])
					k += 1
				next_at += STREETLIGHT_SPACING
			acc += len
	# Intersections: street-name blades and stop signs.
	for st in L.STOPS:
		var c = Vector2(st[0], st[1])
		var through = _street_at(c, by_id, st[2])
		var t_dir = Vector2.RIGHT
		var t_edge = L.EDGE
		if not through.is_empty():
			t_dir = _dir_at(through, c)
			t_edge = float(through.hw) + float(through.walk)
		# Corner post: behind the sidewalk on the corner between the through
		# street and the first approach that stops.
		var a_dir = Vector2(-t_dir.y, t_dir.x)
		var a_edge = L.EDGE
		if not st[2].is_empty() and by_id.has(st[2][0]):
			var ap = by_id[st[2][0]]
			a_dir = _away(ap, c)
			a_edge = float(ap.hw) + float(ap.walk)
		var cp = c + t_dir * (a_edge + 0.4) + a_dir * (t_edge + 0.4)
		var p = T.call(cp.x, cp.y)
		p.y = ground.call(p)
		var blades = []
		for n in st[3]:
			var sd = t_dir
			for sid in st[2]:
				if by_id.has(sid) and by_id[sid].name == n:
					sd = _away(by_id[sid], c)
			blades.append([n, sd])
		var pc: Dictionary = at.call(cp)
		_name_post(pc.xb, pc, p, blades)
		# Stop signs for the approaches that stop: on the right of the approach.
		for sid in st[2]:
			if not by_id.has(sid):
				continue
			var s = by_id[sid]
			var into = -_away(s, c)                          # direction of travel toward the crossing
			var fwd3 = Vector3(into.x, 0, -into.y)
			var right3 = fwd3.cross(Vector3.UP)
			var sp = Vector3(c.x, 0, -c.y) - fwd3 * (t_edge + 1.0) + right3 * (float(s.hw) + float(s.walk) * 0.5)
			sp.y = ground.call(sp)
			var sc: Dictionary = at.call(Vector2(sp.x, -sp.z))
			_stop_sign(sc.xb, sc, sp, -fwd3)
	# Hydrants at a few corners.
	var hk = 0
	for st in L.STOPS:
		hk += 1
		if hk % 2 == 0:
			continue
		var c = Vector2(st[0], st[1])
		var through = _street_at(c, by_id, st[2])
		if through.is_empty():
			continue
		var t_dir = _dir_at(through, c)
		var e = float(through.hw) + float(through.walk) * 0.5
		var hp = c - t_dir * (L.EDGE + 2.0) + Vector2(-t_dir.y, t_dir.x) * e
		var hp3 = T.call(hp.x, hp.y)
		hp3.y = ground.call(hp3)
		at.call(hp).props.hydrant.append(Transform3D(Basis(), hp3))


## The street running through junction `c` (not one of the approaches).
static func _street_at(c: Vector2, by_id: Dictionary, approaches: Array) -> Dictionary:
	var best = {}
	var bd = 1.5
	for id in by_id:
		if id in approaches:
			continue
		var s = by_id[id]
		var pts: Array = s.pts
		for i in pts.size() - 1:
			var q = Geometry2D.get_closest_point_to_segment(c, Vector2(pts[i][0], pts[i][1]), Vector2(pts[i + 1][0], pts[i + 1][1]))
			if q.distance_to(c) < bd:
				bd = q.distance_to(c)
				best = s
	return best


## Unit direction of a street at (near) point c.
static func _dir_at(s: Dictionary, c: Vector2) -> Vector2:
	var pts: Array = s.pts
	var best = Vector2.RIGHT
	var bd = INF
	for i in pts.size() - 1:
		var a = Vector2(pts[i][0], pts[i][1])
		var b = Vector2(pts[i + 1][0], pts[i + 1][1])
		var q = Geometry2D.get_closest_point_to_segment(c, a, b)
		if q.distance_to(c) < bd and a.distance_to(b) > 0.01:
			bd = q.distance_to(c)
			best = (b - a).normalized()
	return best


## Unit direction from junction c along street s, away from the junction (s ends there).
static func _away(s: Dictionary, c: Vector2) -> Vector2:
	var pts: Array = s.pts
	var a = Vector2(pts[0][0], pts[0][1])
	var b = Vector2(pts[pts.size() - 1][0], pts[pts.size() - 1][1])
	var at_a = a.distance_to(c) < b.distance_to(c)
	var e = a if at_a else b
	var n = pts.size()
	for k in range(1, n):
		var q = Vector2(pts[k][0], pts[k][1]) if at_a else Vector2(pts[n - 1 - k][0], pts[n - 1 - k][1])
		if q.distance_to(e) > 4.0 or k == n - 1:
			return (q - e).normalized()
	return Vector2.RIGHT


## A corner post with up to two street-name blades: [[name, street direction (u, v)]...].
## A street-name post: every name on the corner gets its own blade (a green
## board sized to its text, a white rim) on the post, both faces labelled.
static func _name_post(x, ctx: Dictionary, p: Vector3, blades: Array) -> void:
	var nb = mini(blades.size(), 4)
	var top = p.y + 2.62 + nb * 0.24
	x.cube(p.x - 0.04, p.x + 0.04, p.y - 0.2, top + 0.08, p.z - 0.04, p.z + 0.04, STEEL, false)
	ctx.props.col.append([Transform3D(Basis(), Vector3(p.x, (p.y - 0.2 + top + 0.08) * 0.5, p.z)), Vector3(0.08, top + 0.28 - p.y, 0.08)])
	x.cube(p.x - 0.05, p.x + 0.05, top + 0.08, top + 0.14, p.z - 0.05, p.z + 0.05, STEEL, false)
	for i in nb:
		var y = p.y + 2.75 + i * 0.24
		var d: Vector2 = blades[i][1]
		var yaw_b = atan2(d.y, d.x)          # blade's long side along the street
		var text = str(blades[i][0]).to_upper()
		var bw = clampf(text.length() * 0.068 + 0.3, 0.8, 1.9)
		x.box(Vector3(bw, 0.18, 0.03), Vector3(p.x, y, p.z), SIGN_G, Vector3(0, rad_to_deg(yaw_b), 0), false)
		x.box(Vector3(bw + 0.03, 0.205, 0.022), Vector3(p.x, y, p.z), Color("#e8e8e2"), Vector3(0, rad_to_deg(yaw_b), 0), false)
		# A bracket from the post to the blade.
		x.box(Vector3(0.12, 0.05, 0.05), Vector3(p.x, y + 0.1, p.z), STEEL, Vector3(0, rad_to_deg(yaw_b), 0), false)
		var px_size = minf(0.0026, (bw - 0.14) / (text.length() * 40.0 * 0.6))
		for flip in [0.0, PI]:
			var rot = yaw_b + flip
			var n = Basis(Vector3.UP, rot) * Vector3(0, 0, 0.018)
			ctx.labels.append({"text": text, "pos": Vector3(p.x, y, p.z) + n, "rot": rot, "pixel": px_size, "range": 34.0})


static func _stop_sign(x, ctx: Dictionary, p: Vector3, face: Vector3) -> void:
	var yaw = atan2(face.x, face.z)
	var w = x.at(Transform3D(Basis(Vector3.UP, yaw), p))
	w.collide_default = false
	w.cube(-0.04, 0.04, -0.2, 2.2, -0.08, -0.02, STEEL, false)
	ctx.props.col.append([Transform3D(Basis(Vector3.UP, yaw), w.to_parent(Vector3(0, 1.0, -0.05))), Vector3(0.08, 2.4, 0.06)])
	w.box(Vector3(0.62, 0.26, 0.03), Vector3(0, 2.15, 0), RED, Vector3.ZERO, false)
	w.box(Vector3(0.26, 0.62, 0.03), Vector3(0, 2.15, 0), RED, Vector3.ZERO, false)
	w.box(Vector3(0.45, 0.45, 0.03), Vector3(0, 2.15, 0), RED, Vector3(0, 0, 45), false)
	ctx.labels.append({"text": "STOP", "pos": w.to_parent(Vector3(0, 2.15, 0.02)), "rot": yaw, "pixel": 0.0042, "range": 40.0})
