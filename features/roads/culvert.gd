extends Node3D
## Where the valley river meets Sutherlin: the county's box culvert. The
## terrain keeps the river at its full depth right up to a square end at
## Surf.CULVERT (features/terrain/build_umpqua_surface.gd); this is the
## concrete headwall across that end, with three barred box culverts that
## carry the water on under the town, wing walls along the banks and a rail
## along the top. (Playtest: the river used to shoal out into a dry wedge of
## river bed by Marv's alfalfa and "just end".)
##
## Plain meshes and one static body, built once in _ready from the terrain
## numbers (no streaming needed). Added by features/roads/roads.gd.

const Surf = preload("res://features/terrain/build_umpqua_surface.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const HALF_W := 16.0           # headwall half-length across the river (the channel is ~26 m)
const THICK := 1.2
const BOTTOM := -52.0          # below the river bed (-50.8)
const TOP_ABOVE := 0.9         # wall top above the bank
const OPENINGS := [-7.0, 0.0, 7.0]
const OPEN_W := 4.6
const OPEN_TOP := -46.9        # the culverts' soffit: 1.1 m of air over the water (-48.0)
const WING_LEN := 9.0
const WING_ANGLE := 0.55       # radians the wing walls splay out upstream

var _concrete: StandardMaterial3D
var _dark: StandardMaterial3D
var _steel: StandardMaterial3D
var _body: StaticBody3D


func _ready() -> void:
	name = "river_culvert"
	_concrete = _mat(Color(0.62, 0.61, 0.58), 0.0, 0.9)
	_dark = _mat(Color(0.02, 0.025, 0.03), 0.0, 1.0)
	_steel = _mat(Color(0.3, 0.32, 0.34), 0.6, 0.5)
	var c: Vector2 = Surf.CULVERT
	var dn: Vector2 = Surf.CULVERT_DIR.normalized()
	# The bank top at the headwall (the land either side of the channel).
	var across := Vector2(-dn.y, dn.x)
	var bank = -46.3
	if TQ.available():
		var l = TQ.surface_height(c.x + across.x * 18.0, c.y + across.y * 18.0)
		var r = TQ.surface_height(c.x - across.x * 18.0, c.y - across.y * 18.0)
		if not is_nan(l) and not is_nan(r):
			bank = maxf(l, r)
	var top = bank + TOP_ABOVE
	# Local frame: +x across the river, +z downstream (into the wall), origin
	# on the headwall's upstream face at the river's end.
	var o = c + dn * 0.4
	transform = Transform3D(Basis(Vector3.UP, atan2(dn.x, dn.y)), Vector3(o.x, 0.0, o.y))
	_body = StaticBody3D.new()
	_body.name = "body"
	add_child(_body)
	var zc = THICK * 0.5
	# Lintel over the openings, and the sill under them.
	_box(Vector3(0, (OPEN_TOP + top) * 0.5, zc), Vector3(HALF_W * 2.0, top - OPEN_TOP, THICK), _concrete)
	var sill = -50.6
	_box(Vector3(0, (BOTTOM + sill) * 0.5, zc), Vector3(HALF_W * 2.0, sill - BOTTOM, THICK), _concrete)
	# Piers between and beside the openings.
	var edges = [-HALF_W]
	for x in OPENINGS:
		edges.append(x - OPEN_W * 0.5)
		edges.append(x + OPEN_W * 0.5)
	edges.append(HALF_W)
	for i in range(0, edges.size(), 2):
		var a = edges[i]
		var b = edges[i + 1]
		_box(Vector3((a + b) * 0.5, (sill + OPEN_TOP) * 0.5, zc), Vector3(b - a, OPEN_TOP - sill, THICK), _concrete)
	# The culverts: dark barrels behind barred mouths.
	for x in OPENINGS:
		_box(Vector3(x, (sill + OPEN_TOP) * 0.5, THICK - 0.25), Vector3(OPEN_W, OPEN_TOP - sill, 0.1), _dark, false)
		var n = 9
		for k in n:
			var bx = x - OPEN_W * 0.5 + OPEN_W * (k + 0.5) / n
			_box(Vector3(bx, (sill + OPEN_TOP) * 0.5, 0.25), Vector3(0.07, OPEN_TOP - sill, 0.07), _steel, false)
		_box(Vector3(x, -47.3, 0.25), Vector3(OPEN_W, 0.08, 0.1), _steel, false)
		# One box blocks the whole mouth (the bars are too thin to fly through).
		_shape(Vector3(x, (sill + OPEN_TOP) * 0.5, 0.4), Vector3(OPEN_W, OPEN_TOP - sill, 0.3))
	# Wing walls splaying upstream along the banks, stepping down at their ends.
	for s in [-1.0, 1.0]:
		var w = Node3D.new()
		add_child(w)
		w.position = Vector3(s * (HALF_W - 0.6), 0, 0.2)
		w.rotation.y = s * -WING_ANGLE
		_box(Vector3(0, (BOTTOM + top) * 0.5, -WING_LEN * 0.5), Vector3(0.8, top - BOTTOM, WING_LEN), _concrete, true, w)
	# Rail along the top.
	for k in 9:
		var px = -HALF_W + 0.4 + (HALF_W * 2.0 - 0.8) * k / 8.0
		_box(Vector3(px, top + 0.45, 0.35), Vector3(0.08, 0.9, 0.08), _steel, false)
	_box(Vector3(0, top + 0.9, 0.35), Vector3(HALF_W * 2.0 - 0.6, 0.07, 0.07), _steel, false)
	_box(Vector3(0, top + 0.5, 0.35), Vector3(HALF_W * 2.0 - 0.6, 0.05, 0.05), _steel, false)
	# A cast plate on the lintel.
	var l3 = Label3D.new()
	l3.text = "DOUGLAS CO. CULVERT 7  ·  1958"
	l3.font_size = 64
	l3.pixel_size = 0.006
	l3.modulate = Color(0.25, 0.24, 0.22)
	l3.outline_size = 0
	l3.position = Vector3(0, (OPEN_TOP + top) * 0.5, -0.02)
	l3.rotation.y = PI
	add_child(l3)


func _mat(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


func _box(pos: Vector3, size: Vector3, m: Material, solid := true, parent: Node3D = null) -> void:
	var mi = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	(parent if parent != null else self).add_child(mi)
	if solid:
		_shape(pos, size, parent)


func _shape(pos: Vector3, size: Vector3, parent: Node3D = null) -> void:
	var cs = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	_body.add_child(cs)
	# (The body is at the culvert's origin; a wing wall's box is placed in its
	# own turned frame.)
	cs.transform = (parent.transform if parent != null else Transform3D.IDENTITY) * Transform3D(Basis(), pos)
