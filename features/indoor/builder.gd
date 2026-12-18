extends RefCounted
## Geometry helper for the indoor structures.
##
## Every box added here is baked into ONE ArrayMesh (plus one unshaded "glow"
## mesh for lamps and LEDs), so a whole house costs two draw calls.
## Collision goes onto a single body as plain BoxShape3Ds.
## Coordinates are local to `target` (the structure's root node).
##
## Looks: every building shares one procedural shader
## (indoor_surface.gdshader). Each box carries its base colour (vertex
## colour), a material kind (K_* below, picked from the `kinds` palette map
## the structure script fills in: Color -> kind), a per-box seed, and UVs in
## metres with u running along the grain (wood) or the horizontal (sheets).

const SpinnerScript = preload("res://features/indoor/spinner.gd")
const SurfaceShader = preload("res://features/indoor/indoor_surface.gdshader")
const Offthread = preload("res://features/indoor/offthread.gd")

# Material kinds, keep in sync with indoor_surface.gdshader.
const K_PLAIN = 0
const K_SIDING = 1
const K_WOOD = 2
const K_PLANKS = 3
const K_CONCRETE = 4
const K_STONE = 5
const K_METAL = 6
const K_CORRUGATED = 7
const K_HAY = 8
const K_CARDBOARD = 9
const K_RUST = 10
const K_PAINTED_METAL = 11
const K_BRICK = 12
const K_SHINGLE = 13
const K_PLASTER = 14
const K_CLAPBOARD = 15
const K_TILE = 16
const K_FABRIC = 17
const K_PAINTED_WOOD = 18
## Kinds whose u axis follows the box's longest edge (grain, straw); all
## others take the most horizontal face axis (ribs run down roofs).
const GRAIN_KINDS = [K_WOOD, K_PLANKS, K_HAY, K_CARDBOARD, K_PAINTED_WOOD, K_PAINTED_METAL, K_METAL]

var target: Node3D
var body: CollisionObject3D
var rng := RandomNumberGenerator.new()
var jitter := 0.05
var visibility_end := 320.0
var kinds := {}  # Color -> K_*, set by the structure script
var kind_override := -1  # if >= 0, used for everything added
## Breakable furniture (features/wanted/furniture.gd): every box added while
## `piece` > 0 carries that id (in UV2.y, see indoor_surface.gdshader), so a
## broken piece can be hidden in the merged mesh without a rebuild. Its
## bounds and colours are kept in piece_info. no_pieces: nothing drawn now
## may break (one-off secrets build their own furniture).
var piece := 0
var piece_info := {}     # piece -> {"aabb": AABB or null, "vol": {Color: volume}}
var no_pieces := false

var _surfaces := {}  # name -> _Surf
var _children := []
var spinners := []
var lights := []

static var _materials := {}
static var _materials_mutex := Mutex.new()   # material() is called from several workers


func _init(target_node: Node3D, collision_body: CollisionObject3D, seed_value := 1):
	target = target_node
	body = collision_body
	rng.seed = seed_value


# --- Primitive boxes ----------------------------------------------------------

## Box from its centre, size and Euler rotation in degrees.
func box(size: Vector3, center: Vector3, color: Color, rot_deg := Vector3.ZERO, collide := true, surface := "solid"):
	var xf = Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)), center)
	box_xf(xf, size, color, collide, surface)


## Axis-aligned box from its bounds.
func cube(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, color: Color, collide := true, surface := "solid"):
	box_xf(Transform3D(Basis(), Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)),
		Vector3(absf(x1 - x0), absf(y1 - y0), absf(z1 - z0)), color, collide, surface)


## Glowing (unshaded) box, no collision unless asked.
func glow(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, color: Color, collide := false):
	cube(x0, x1, y0, y1, z0, z1, color, collide, "glow")


## A square beam from p0 to p1.
func beam(p0: Vector3, p1: Vector3, thickness: float, color: Color, collide := true):
	var d = p1 - p0
	var length = d.length()
	if length < 0.001:
		return
	var z_axis = d / length
	var up = Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis = up.cross(z_axis).normalized()
	var y_axis = z_axis.cross(x_axis)
	box_xf(Transform3D(Basis(x_axis, y_axis, z_axis), (p0 + p1) * 0.5), Vector3(thickness, thickness, length), color, collide)


func kind_of(color: Color) -> int:
	if kind_override >= 0:
		return kind_override
	return kinds.get(color, K_PLAIN)


func box_xf(xf: Transform3D, size: Vector3, color: Color, collide := true, surface := "solid"):
	if size.x <= 0.0005 or size.y <= 0.0005 or size.z <= 0.0005:
		return
	_add_box_mesh(xf, size, _tint(color), surface, kind_of(color))
	if collide and body:
		if piece > 0 and piece_info.has(piece) and piece_info[piece].has("item"):
			# (A breakable piece's collision goes with the piece.)
			(piece_info[piece].item.solids as Array).append([xf, size])
			return
		var shape = CollisionShape3D.new()
		var b = BoxShape3D.new()
		b.size = size
		shape.shape = b
		shape.transform = xf
		body.add_child(shape)


## A flat quad; points are counter-clockwise as seen from the visible side.
func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color, surface := "solid"):
	if not _surfaces.has(surface):
		_surfaces[surface] = _Surf.new()
	var surf: _Surf = _surfaces[surface]
	var nw = (p1 - p0).cross(p3 - p0).normalized()
	var col = _tint(color)
	var k = kind_of(color)
	var seed = _piece_seed(rng.randf())
	if piece > 0:
		_track(Transform3D.IDENTITY, Vector3.ZERO, color, [p0, p1, p2, p3])
	# u along the most horizontal edge, v along the other.
	var e1 = p1 - p0
	var e3 = p3 - p0
	var ua = (e1 if absf(e1.normalized().y) < absf(e3.normalized().y) else e3).normalized()
	var va = nw.cross(ua).normalized()
	surf.v.append_array([p0, p2, p1, p0, p3, p2])
	for p in [p0, p2, p1, p0, p3, p2]:
		surf.n.append(nw)
		surf.c.append(col)
		surf.uv.append(Vector2((p - p0).dot(ua), (p - p0).dot(va)))
		surf.uv2.append(Vector2(k, seed))
		surf.t.append_array([ua.x, ua.y, ua.z, 1.0])


# --- Panels with rectangular holes ---------------------------------------------

## A flat panel in the local XY plane of `xf` (u along basis.x, v along
## basis.y, thickness along basis.z), minus rectangular holes [u0,u1,v0,v1].
func panel(xf: Transform3D, u0: float, u1: float, v0: float, v1: float, thickness: float, holes: Array, color: Color, collide := true):
	for r in subtract_rects(u0, u1, v0, v1, holes):
		var center = xf * Vector3((r[0] + r[1]) * 0.5, (r[2] + r[3]) * 0.5, 0.0)
		box_xf(Transform3D(xf.basis, center), Vector3(r[1] - r[0], r[3] - r[2], thickness), color, collide)


## Wall running along X, centred on plane z. Holes are [x0, x1, y0, y1].
func wall_x(z: float, x0: float, x1: float, y0: float, y1: float, t: float, holes: Array, color: Color):
	panel(Transform3D(Basis(), Vector3(0, 0, z)), x0, x1, y0, y1, t, holes, color)


## Wall running along Z, centred on plane x. Holes are [z0, z1, y0, y1].
func wall_z(x: float, z0: float, z1: float, y0: float, y1: float, t: float, holes: Array, color: Color):
	panel(Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(x, 0, 0)), z0, z1, y0, y1, t, holes, color)


## Horizontal slab between y0 and y1. Holes are [x0, x1, z0, z1].
func slab(y0: float, y1: float, x0: float, x1: float, z0: float, z1: float, holes: Array, color: Color, collide := true):
	panel(Transform3D(Basis(Vector3.RIGHT, Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3(0, (y0 + y1) * 0.5, 0)),
		x0, x1, z0, z1, absf(y1 - y0), holes, color, collide)


## Rectangle minus holes, as a list of [u0,u1,v0,v1] pieces (row-merged).
static func subtract_rects(u0: float, u1: float, v0: float, v1: float, holes: Array) -> Array:
	var us = [u0, u1]
	var vs = [v0, v1]
	var clipped = []
	for h in holes:
		var c = [clampf(h[0], u0, u1), clampf(h[1], u0, u1), clampf(h[2], v0, v1), clampf(h[3], v0, v1)]
		if c[1] - c[0] < 0.001 or c[3] - c[2] < 0.001:
			continue
		clipped.append(c)
		us.append_array([c[0], c[1]])
		vs.append_array([c[2], c[3]])
	if clipped.is_empty():
		return [[u0, u1, v0, v1]]
	us = _unique_sorted(us)
	vs = _unique_sorted(vs)
	var out = []
	for j in range(vs.size() - 1):
		var vm = (vs[j] + vs[j + 1]) * 0.5
		var run_start = null
		for i in range(us.size() - 1):
			var um = (us[i] + us[i + 1]) * 0.5
			var solid = true
			for c in clipped:
				if um > c[0] and um < c[1] and vm > c[2] and vm < c[3]:
					solid = false
					break
			if solid and run_start == null:
				run_start = us[i]
			elif not solid and run_start != null:
				out.append([run_start, us[i], vs[j], vs[j + 1]])
				run_start = null
		if run_start != null:
			out.append([run_start, us[us.size() - 1], vs[j], vs[j + 1]])
	return out


static func _unique_sorted(values: Array) -> Array:
	values.sort()
	var out = []
	for v in values:
		if out.is_empty() or v - out[out.size() - 1] > 0.0005:
			out.append(v)
	return out


# --- Roofs ----------------------------------------------------------------------

## Gable roof, ridge along X at z = 0. `holes` are [x0, x1, z0, z1] in plan
## (both panes are cut where they overlap the hole).
func gable_roof(x0: float, x1: float, z_half: float, eave_y: float, ridge_y: float, overhang_x: float, overhang_z: float, t: float, holes: Array, color: Color):
	var rise = ridge_y - eave_y
	var a = atan2(rise, z_half)
	var s = sin(a)
	var c = cos(a)
	for side in [1.0, -1.0]:
		var x_axis = Vector3.RIGHT
		var y_axis = Vector3(0, -s, c * side)  # down the slope
		var z_axis = x_axis.cross(y_axis)
		var outward = Vector3(0, c, s * side)
		var origin = Vector3(0, ridge_y, 0) + outward * (t * 0.5)
		var pane_holes = []
		for h in holes:
			var hz0 = h[2] * side
			var hz1 = h[3] * side
			var lo = minf(hz0, hz1)
			var hi = maxf(hz0, hz1)
			if hi <= 0.0:
				continue
			pane_holes.append([h[0], h[1], maxf(lo, 0.0) / c - 0.06, hi / c + 0.06])
		panel(Transform3D(Basis(x_axis, y_axis, z_axis), origin), x0 - overhang_x, x1 + overhang_x,
			-t * 0.5, (z_half + overhang_z) / c, t, pane_holes, color)


## Triangular gable end wall at plane x, built from thin horizontal strips so
## it can have holes. Holes are [z0, z1, y0, y1].
func gable_wall(x: float, z_half: float, eave_y: float, ridge_y: float, t: float, holes: Array, color: Color, strip := 0.15):
	var y = eave_y
	while y < ridge_y - 0.02:
		var yt = minf(y + strip, ridge_y)
		var w = z_half * (ridge_y - yt) / (ridge_y - eave_y)
		if w > 0.04:
			wall_z(x, -w, w, y, yt, t, holes, color)
		y = yt


# --- Moving parts, lights, labels -------------------------------------------------

## Creates a spinning AnimatableBody3D at `pivot`; returns a child builder
## whose coordinates are relative to the pivot.
func spinner(pivot: Vector3, axis: Vector3, speed: float):
	var node = AnimatableBody3D.new()
	node.set_script(SpinnerScript)
	node.axis = axis.normalized()
	node.speed = speed
	node.position = pivot
	target.add_child(node)
	var child = get_script().new(node, node, rng.randi())
	child.visibility_end = visibility_end
	child.kinds = kinds
	_children.append(child)
	spinners.append(node)
	return child


func light(pos: Vector3, color: Color, light_range: float, energy := 1.0):
	var l = OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.omni_range = light_range
	l.light_energy = energy
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 45.0
	l.distance_fade_length = 15.0
	target.add_child(l)
	lights.append(l)
	return l


func label(text: String, pos: Vector3, yaw_deg := 0.0, pixel := 0.01, color := Color(1, 1, 1)):
	var l = Offthread.label()   # (off the main thread: see offthread.gd)
	l.text = text
	l.position = pos
	l.rotation_degrees.y = yaw_deg
	l.pixel_size = pixel
	l.font_size = 64
	l.outline_size = 12
	l.modulate = color
	l.outline_modulate = Color(0.1, 0.07, 0.05)
	l.visibility_range_end = 60.0
	l.double_sided = false
	target.add_child(l)
	return l


# --- Commit ---------------------------------------------------------------------

func finish():
	for key in _surfaces:
		var surf: _Surf = _surfaces[key]
		if surf.v.is_empty():
			continue
		var arrays = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = surf.v
		arrays[Mesh.ARRAY_NORMAL] = surf.n
		arrays[Mesh.ARRAY_COLOR] = surf.c
		if surf.uv.size() == surf.v.size():
			arrays[Mesh.ARRAY_TEX_UV] = surf.uv
			arrays[Mesh.ARRAY_TEX_UV2] = surf.uv2
			arrays[Mesh.ARRAY_TANGENT] = surf.t
		var mesh = Offthread.array_mesh()   # (finish() runs on workers: see offthread.gd)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material(key))
		var mi = MeshInstance3D.new()
		mi.name = "mesh_" + key
		mi.mesh = mesh
		mi.visibility_range_end = visibility_end
		mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if key == "glow":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		target.add_child(mi)
	_surfaces.clear()
	for child in _children:
		child.finish()


## The shared material of a surface name. Called from every worker that
## builds with this helper, so the cache is locked (two threads filling a
## Dictionary at once corrupt it).
static func material(key: String) -> Material:
	_materials_mutex.lock()
	var m: Material = _materials.get(key)
	_materials_mutex.unlock()
	if m != null:
		return m
	if key == "glow":
		var sm = StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m = sm
	else:
		var shm = ShaderMaterial.new()
		shm.shader = SurfaceShader
		m = shm
	# Its renderer id is made on the main thread (headless: offthread.gd);
	# not under the lock, the main thread may be asking for a material too.
	Offthread.warm(m)
	_materials_mutex.lock()
	if _materials.has(key):
		m = _materials[key]   # another thread was first
	else:
		_materials[key] = m
	_materials_mutex.unlock()
	return m


func _tint(color: Color) -> Color:
	if jitter <= 0.0:
		return color
	var k = 1.0 + rng.randf_range(-jitter, jitter)
	return Color(clampf(color.r * k, 0, 1), clampf(color.g * k, 0, 1), clampf(color.b * k, 0, 1), color.a)


const _FACES = [
	# normal, axis a, axis b  (a x b == normal)
	[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)],
]


func _add_box_mesh(xf: Transform3D, size: Vector3, color: Color, surface: String, kind := K_PLAIN):
	if not _surfaces.has(surface):
		_surfaces[surface] = _Surf.new()
	var surf: _Surf = _surfaces[surface]
	var h = size * 0.5
	var seed = rng.randf()
	if piece > 0:
		_track(xf, size, color)
	var grain = kind in GRAIN_KINDS
	# The box's longest local axis (grain direction).
	var long_axis = Vector3.RIGHT
	if size.y >= size.x and size.y >= size.z:
		long_axis = Vector3.UP
	elif size.z >= size.x and size.z >= size.y:
		long_axis = Vector3.BACK
	var uv_off = Vector2(seed * 7.3, seed * 3.1)
	for f in _FACES:
		var nl: Vector3 = f[0]
		var a: Vector3 = f[1] * h
		var b: Vector3 = f[2] * h
		var ctr: Vector3 = nl * h
		var p0 = xf * (ctr - a - b)
		var p1 = xf * (ctr + a - b)
		var p2 = xf * (ctr + a + b)
		var p3 = xf * (ctr - a + b)
		var nw = (xf.basis * nl).normalized()
		# Pick the face's u axis (local), then express corners in metres.
		var fa: Vector3 = f[1]
		var fb: Vector3 = f[2]
		var use_a: bool
		if grain:
			if absf(fa.dot(long_axis)) > 0.5:
				use_a = true
			elif absf(fb.dot(long_axis)) > 0.5:
				use_a = false
			else:
				use_a = absf(a.length()) >= absf(b.length())
		else:
			var wa = absf((xf.basis * fa).normalized().y)
			var wb = absf((xf.basis * fb).normalized().y)
			use_a = wa < wb - 0.01 or (absf(wa - wb) <= 0.01 and a.length() >= b.length())
		var ua_l: Vector3 = fa if use_a else fb
		var va_l: Vector3 = fb if use_a else fa
		var tw = (xf.basis * ua_l).normalized()
		var corners = [ctr - a - b, ctr + a + b, ctr + a - b, ctr - a - b, ctr - a + b, ctr + a + b]
		# Godot treats clockwise triangles as front faces.
		surf.v.append_array([p0, p2, p1, p0, p3, p2])
		for c in corners:
			surf.n.append(nw)
			surf.c.append(color)
			surf.uv.append(Vector2(c.dot(ua_l), c.dot(va_l)) + uv_off)
			surf.uv2.append(Vector2(kind, _piece_seed(seed)))
			surf.t.append_array([tw.x, tw.y, tw.z, 1.0])


## A box's per-box seed (0..1) with the current furniture piece folded in:
## piece * 2 + 1 + seed * 0.98 (3 and up; plain boxes stay at or below 1).
func _piece_seed(seed: float) -> float:
	if piece <= 0:
		return seed
	return float(piece) * 2.0 + 1.0 + seed * 0.98


func _track(xf: Transform3D, size: Vector3, color: Color, pts := []) -> void:
	var inf: Dictionary = piece_info.get(piece, {})
	if inf.is_empty():
		inf = {"aabb": null, "vol": {}}
		piece_info[piece] = inf
	if pts.is_empty():
		var h = size * 0.5
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					pts.append(xf * Vector3(h.x * sx, h.y * sy, h.z * sz))
	for p in pts:
		inf.aabb = AABB(p, Vector3.ZERO) if inf.aabb == null else (inf.aabb as AABB).expand(p)
	var v = maxf(size.x * size.y * size.z, 0.0005)
	inf.vol[color] = float(inf.vol.get(color, 0.0)) + v


class _Surf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var t := PackedFloat32Array()
