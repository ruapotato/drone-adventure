extends RefCounted
## Builds the gym: a 40 x 24 x 12 m hall dressed for Whoop Club Dogfights.
## Everything is arena-local (origin: centre of the floor, x along the hall).
## The static scenery is three merged surfaces and one StaticBody3D of boxes;
## `obstacles` lists the solid boxes for nav.gd.
##
## Laid out on nav.gd's 2 m lattice (cell centres at odd x / z), so a gap
## that looks flyable is flyable for the club pilots too.

const Kit = preload("res://features/dogfight/mesh_kit.gd")

const SOLID_LAYER := 1 << 12      # what the pilots' and pellets' rays test against
const HX := 20.0
const HZ := 12.0
const H := 12.0

const MAPLE := Color("#d9b47c")
const MAPLE_2 := Color("#cfa66c")
const CREAM := Color("#efe8d6")
const WALL_LOW := Color("#3d5f8f")
const GOLD := Color("#f2c230")
const CEILING := Color("#3a4250")
const STEEL := Color("#5c656e")
const LINE := Color("#f6f6f2")
const RED := Color("#d8402f")
const BLUE := Color("#2f6fd0")
const GREEN := Color("#3fb56a")
const YELLOW := Color("#f5d12e")
const ORANGE := Color("#f08a24")
const PINK := Color("#f25fa8")
const PURPLE := Color("#8a5fd6")
const TEAL := Color("#2fc4c0")
const CARD := Color("#c59a62")
const CARD_2 := Color("#b88850")
const FOAM := [Color("#e0483a"), Color("#3478d6"), Color("#f2c62e"), Color("#3fb56a")]

var root: Node3D
var kit: Kit
var lamps: Kit                # lamp panels and windows: their own surface, so the lights can go out
var body: StaticBody3D
var thin_body: StaticBody3D   # layer 1 only: the pilots' rays (SOLID_LAYER) do not see it
var obstacles: Array = []     # AABB, arena-local
var pads: Array = []          # [position, yaw] launch pads
var pickup_spots: Array = []
var zone_centre := Vector3(0, 5.0, 0)
var perch := Vector3(0, 3.2, 10.8)
var exit_at := Vector3(-16.0, 1.2, -11.3)
var hazard: AnimatableBody3D  # the noodle windmill's arm
var hazard_hub := Vector3(5.0, 3.0, 1.0)
const HAZARD_REACH := 2.6
var score_label: Label3D
var clock_label: Label3D
var lamp_mesh: MeshInstance3D
var lights: Array = []
var stat_shapes := 0
var stat_tris := 0


func build(parent: Node3D) -> void:
	root = parent
	kit = Kit.new()
	lamps = Kit.new()
	body = StaticBody3D.new()
	body.name = "gym_body"
	body.collision_layer = 1 | SOLID_LAYER
	body.collision_mask = 0
	root.add_child(body)
	thin_body = StaticBody3D.new()
	thin_body.name = "gym_thin"
	thin_body.collision_layer = 1
	thin_body.collision_mask = 0
	root.add_child(thin_body)
	_shell()
	_court()
	_hoops_and_boards()
	_bleachers()
	_pillars()
	_mat_wall()
	_box_fort()
	_tunnel()
	_canopy()
	_cages_and_horse()
	_rings()
	_windmill()
	_pads()
	_dressing()
	var mi = kit.instance("gym")
	root.add_child(mi)
	lamp_mesh = lamps.instance("lamps")
	root.add_child(lamp_mesh)
	stat_tris = 0
	for s in mi.mesh.get_surface_count():
		stat_tris += mi.mesh.surface_get_array_len(s) / 3
	_lights()
	# The first four are used in duels, the first six in the bigger matches.
	pickup_spots = [Vector3(-1, 1.1, -9), Vector3(-3, 2.2, 5), Vector3(-13, 5.4, -1), Vector3(13, 5.4, 1),
		Vector3(-7, 9.0, 5), Vector3(7, 9.0, -5), Vector3(-17, 2.0, 1), Vector3(17, 2.0, -1),
		Vector3(1, 8.8, -1), Vector3(9, 2.2, -9)]


# --- Helpers ------------------------------------------------------------------------

## A collision box. nav: 1 = the club pilots route round it (the default),
## 0 = they need not know (the shell). thin = true: only the player's drone
## and real gun rounds touch it (a rope): pilots and pellets pass through.
func collide(centre: Vector3, size: Vector3, basis := Basis.IDENTITY, nav := true, thin := false) -> void:
	var cs = CollisionShape3D.new()
	var b = BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.transform = Transform3D(basis, centre)
	(thin_body if thin else body).add_child(cs)
	stat_shapes += 1
	if nav and not thin:
		var h = size * 0.5
		var e = Vector3(absf(basis.x.x) * h.x + absf(basis.y.x) * h.y + absf(basis.z.x) * h.z,
			absf(basis.x.y) * h.x + absf(basis.y.y) * h.y + absf(basis.z.y) * h.z,
			absf(basis.x.z) * h.x + absf(basis.y.z) * h.y + absf(basis.z.z) * h.z)
		obstacles.append(AABB(centre - e, e * 2.0))


## A solid box: drawn, collided with, and (nav = true) routed around.
func solid(centre: Vector3, size: Vector3, col: Color, nav := true, draw := true) -> void:
	if draw:
		kit.box("matte", centre, size, col)
	collide(centre, size, Basis.IDENTITY, nav)


func label(text: String, at: Vector3, yaw: float, px: float, col: Color, size := 64) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 0
	l.position = at
	l.rotation.y = yaw
	l.layers = Kit.LAYER
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(l)
	return l


## A ring you can fly through: drawn as a torus, collided with as short boxes.
func ring(centre: Vector3, basis: Basis, R: float, r: float, col: Color, key := "matte", col2 = null, a0 := 0.0, arc := TAU, n := 10) -> void:
	kit.torus(key, centre, basis, R, r, col, 24 if arc > 4.0 else 14, 6, a0, arc, col2)
	var seg = arc * R / n
	for i in n:
		var a = a0 + arc * (i + 0.5) / n
		var c = centre + basis * Vector3(cos(a) * R, sin(a) * R, 0.0)
		var bs = basis * Basis(Vector3(0, 0, 1), a)
		collide(c, Vector3(r * 2.0, seg * 1.05, r * 2.0), bs)


# --- The hall -----------------------------------------------------------------------

func _shell() -> void:
	# Floor: maple strips.
	for i in 12:
		var z0 = -HZ + i * 2.0
		kit.quad("matte", Vector3(-HX, 0, z0), Vector3(HX, 0, z0), Vector3(HX, 0, z0 + 2.0), Vector3(-HX, 0, z0 + 2.0), Vector3.UP, MAPLE if i % 2 == 0 else MAPLE_2)
	kit.quad("matte", Vector3(-HX, H, -HZ), Vector3(HX, H, -HZ), Vector3(HX, H, HZ), Vector3(-HX, H, HZ), Vector3.DOWN, CEILING)
	# Walls: a blue dado, a gold stripe, cream above.
	var bands = [[0.0, 2.6, WALL_LOW, WALL_LOW.lightened(0.08)], [2.6, 2.85, GOLD, GOLD], [2.85, H, CREAM, CREAM.darkened(0.12)]]
	for b in bands:
		var y0: float = b[0]
		var y1: float = b[1]
		var c0: Color = b[2]
		var c1: Color = b[3]
		kit.quad("matte", Vector3(-HX, y0, -HZ), Vector3(HX, y0, -HZ), Vector3(HX, y1, -HZ), Vector3(-HX, y1, -HZ), Vector3(0, 0, 1), c0, c0, c1, c1)
		kit.quad("matte", Vector3(-HX, y0, HZ), Vector3(HX, y0, HZ), Vector3(HX, y1, HZ), Vector3(-HX, y1, HZ), Vector3(0, 0, -1), c0, c0, c1, c1)
		kit.quad("matte", Vector3(-HX, y0, -HZ), Vector3(-HX, y0, HZ), Vector3(-HX, y1, HZ), Vector3(-HX, y1, -HZ), Vector3(1, 0, 0), c0, c0, c1, c1)
		kit.quad("matte", Vector3(HX, y0, -HZ), Vector3(HX, y0, HZ), Vector3(HX, y1, HZ), Vector3(HX, y1, -HZ), Vector3(-1, 0, 0), c0, c0, c1, c1)
	collide(Vector3(0, -0.5, 0), Vector3(HX * 2 + 2, 1, HZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(0, H + 0.5, 0), Vector3(HX * 2 + 2, 1, HZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(-HX - 0.5, H * 0.5, 0), Vector3(1, H, HZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(HX + 0.5, H * 0.5, 0), Vector3(1, H, HZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(0, H * 0.5, -HZ - 0.5), Vector3(HX * 2 + 2, H, 1), Basis.IDENTITY, false)
	collide(Vector3(0, H * 0.5, HZ + 0.5), Vector3(HX * 2 + 2, H, 1), Basis.IDENTITY, false)
	# Rafters and the lamps under them.
	for i in 7:
		var x = -15.0 + i * 5.0
		kit.box("matte", Vector3(x, 10.9, 0), Vector3(0.3, 0.5, HZ * 2), STEEL, Basis.IDENTITY, 0.7)
		collide(Vector3(x, 10.9, 0), Vector3(0.3, 0.5, HZ * 2), Basis.IDENTITY, false)
		for z in [-7.0, 0.0, 7.0]:
			lamps.box("lamp", Vector3(x, 10.55, z), Vector3(0.7, 0.1, 1.6), Color(1.0, 0.97, 0.88), Basis.IDENTITY, 1.0)
	kit.box("matte", Vector3(0, 11.3, 0), Vector3(HX * 2, 0.25, 0.3), STEEL, Basis.IDENTITY, 0.7)
	# High windows along both long walls: evening light.
	for i in 6:
		var x = -16.25 + i * 6.5
		for sz in [-1.0, 1.0]:
			var z = sz * (HZ - 0.02)
			lamps.quad("lamp", Vector3(x - 2.0, 8.4, z), Vector3(x + 2.0, 8.4, z), Vector3(x + 2.0, 10.0, z), Vector3(x - 2.0, 10.0, z), Vector3(0, 0, -sz), Color(0.55, 0.68, 0.95), null, Color(0.95, 0.75, 0.6), Color(0.95, 0.75, 0.6))
			kit.box("matte", Vector3(x, 9.2, sz * (HZ - 0.03)), Vector3(0.08, 1.6, 0.06), CREAM.darkened(0.3))
			kit.box("matte", Vector3(x, 8.36, sz * (HZ - 0.05)), Vector3(4.2, 0.1, 0.1), CREAM.darkened(0.3))


func _court() -> void:
	var y = 0.006
	var t = 0.05
	for sz in [-1.0, 1.0]:
		kit.box("matte", Vector3(0, y, sz * 7.5), Vector3(28.0, 0.004, t * 2), LINE, Basis.IDENTITY, 1.0)
	for sx in [-1.0, 0.0, 1.0]:
		kit.box("matte", Vector3(sx * 14.0, y, 0), Vector3(t * 2, 0.004, 15.0), LINE, Basis.IDENTITY, 1.0)
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	kit.torus("matte", Vector3(0, 0.0, 0), flat, 1.8, 0.05, LINE, 32, 4)
	for sx in [-1.0, 1.0]:
		kit.box("matte", Vector3(sx * 11.1, 0.004, 0), Vector3(5.8, 0.004, 4.9), RED.lerp(MAPLE, 0.35), Basis.IDENTITY, 1.0)
		kit.torus("matte", Vector3(sx * 8.2, 0.0, 0), flat, 1.8, 0.05, LINE, 24, 4)
	# The club's mark in the centre circle.
	kit.cyl("matte", Vector3(0, 0.002, 0), Vector3(0, 0.008, 0), 1.7, BLUE.lerp(MAPLE, 0.25), 24)
	kit.cyl("matte", Vector3(0, 0.008, 0), Vector3(0, 0.012, 0), 0.9, GOLD, 24)


func _hoops_and_boards() -> void:
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for sx in [-1.0, 1.0]:
		var xb = sx * 18.6
		kit.box("matte", Vector3(sx * 19.3, 3.6, 0), Vector3(1.4, 0.12, 0.12), STEEL)
		kit.box("matte", Vector3(xb, 3.45, 0), Vector3(0.08, 1.05, 1.8), Color(0.96, 0.96, 0.96), Basis.IDENTITY, 0.95)
		kit.box("matte", Vector3(xb - sx * 0.045, 3.3, 0), Vector3(0.01, 0.45, 0.6), RED, Basis.IDENTITY, 1.0)
		collide(Vector3(xb, 3.45, 0), Vector3(0.1, 1.05, 1.8))
		var rim = Vector3(xb - sx * 0.42, 3.05, 0)
		kit.torus("matte", rim, flat, 0.23, 0.02, ORANGE, 14, 4)
		for k in 8:
			var a = k * TAU / 8.0
			kit.cyl("matte", rim + Vector3(cos(a) * 0.23, 0, sin(a) * 0.23), rim + Vector3(cos(a) * 0.14, -0.42, sin(a) * 0.14), 0.008, LINE, 3, false)
		# Crash mats on the end walls behind the hoops.
		for k in 4:
			var z = -3.0 + k * 2.0
			kit.box("matte", Vector3(sx * (HX - 0.08), 1.1, z), Vector3(0.16, 2.0, 1.9), BLUE if k % 2 == 0 else RED)
	# The scoreboard on the -x end wall.
	kit.box("matte", Vector3(-HX + 0.15, 8.4, 0), Vector3(0.3, 2.6, 7.4), Color(0.06, 0.06, 0.07), Basis.IDENTITY, 1.0)
	kit.box("glow_dim", Vector3(-HX + 0.31, 9.5, 0), Vector3(0.02, 0.06, 7.0), GOLD, Basis.IDENTITY, 1.0)
	label("WHOOP CLUB DOGFIGHTS", Vector3(-HX + 0.33, 9.15, 0), PI * 0.5, 0.008, Color(1.0, 0.85, 0.35), 48)
	score_label = label("", Vector3(-HX + 0.33, 8.3, 0), PI * 0.5, 0.011, Color(1.0, 0.45, 0.3), 64)
	clock_label = label("", Vector3(-HX + 0.33, 7.55, 0), PI * 0.5, 0.008, Color(0.6, 1.0, 0.7), 48)


func _bleachers() -> void:
	for k in 4:
		var z0 = HZ - 0.9 * (4 - k)
		var h = 0.55 * (k + 1)
		solid(Vector3(0, h * 0.5, (z0 + HZ) * 0.5), Vector3(24.0, h, HZ - z0), Color("#c9ced2") if k % 2 == 0 else Color("#a9764a"), true)
	# The crowd: a dozen neighbours, sitting still and enjoying it.
	var shirts = [RED, BLUE, GREEN, YELLOW, PINK, PURPLE, TEAL, ORANGE, Color(0.9, 0.9, 0.9)]
	var skins = [Color("#f1c9a5"), Color("#c68e63"), Color("#8d5a3b"), Color("#e8b48c")]
	var seats = [[-10.2, 0], [-8.6, 2], [-7.9, 1], [-5.0, 3], [-3.3, 0], [-2.2, 2], [2.4, 1], [4.1, 3], [5.0, 0], [7.7, 2], [9.4, 1], [10.6, 3]]
	for i in seats.size():
		var x: float = seats[i][0]
		var row: int = seats[i][1]
		var z = HZ - 0.9 * (4 - row) + 0.45
		var y = 0.55 * (row + 1)
		kit.box("matte", Vector3(x, y + 0.3, z), Vector3(0.42, 0.6, 0.3), shirts[i % shirts.size()])
		kit.box("matte", Vector3(x, y + 0.08, z - 0.25), Vector3(0.4, 0.16, 0.4), Color(0.25, 0.3, 0.45))
		kit.sphere("matte", Vector3(x, y + 0.78, z), 0.16, skins[i % skins.size()], 8, 4)
		if i % 3 == 0:    # a little pennant
			kit.cyl("matte", Vector3(x + 0.3, y + 0.4, z - 0.1), Vector3(x + 0.34, y + 1.1, z - 0.1), 0.012, Color(0.9, 0.9, 0.9), 4)
			kit._tri("matte2", Vector3(x + 0.34, y + 1.1, z - 0.1), Vector3(x + 0.34, y + 0.85, z - 0.1), Vector3(x + 0.74, y + 0.97, z - 0.1), Vector3(0, 0, -1), Vector3(0, 0, -1), Vector3(0, 0, -1), GOLD, GOLD, GOLD)


func _pillars() -> void:
	var k = 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for j in 4:
				kit.box("matte", Vector3(sx * 7.0, 1.0 + j * 2.0, sz * 5.0), Vector3(1.6, 1.98, 1.6), FOAM[(j + k) % 4], Basis.IDENTITY, 0.85)
			solid(Vector3(sx * 7.0, 4.0, sz * 5.0), Vector3(1.6, 8.0, 1.6), Color.WHITE, true, false)
			k += 1


func _mat_wall() -> void:
	# Folding mats stacked into a wall with a crawl-through at floor level.
	var segs = [[-4.0, 0.0, 0.0, 4.0], [2.0, 4.0, 0.0, 4.0], [0.0, 2.0, 2.0, 4.0]]
	for s in segs:
		var z0: float = s[0]
		var z1: float = s[1]
		var y0: float = s[2]
		var y1: float = s[3]
		var n = int(round((y1 - y0) / 0.5))
		for j in n:
			var layer = int(round(y0 / 0.5)) + j
			kit.box("matte", Vector3(-13.0 + (0.06 if layer % 2 == 0 else -0.06), y0 + 0.25 + j * 0.5, (z0 + z1) * 0.5), Vector3(1.9, 0.48, z1 - z0 - 0.04), BLUE if layer % 2 == 0 else RED, Basis.IDENTITY, 0.85)
		solid(Vector3(-13.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(2.0, y1 - y0, z1 - z0), Color.WHITE, true, false)


func _box_fort() -> void:
	# Cardboard boxes: two towers, a low wall between them and a plank on top.
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	var parts = [[-6.0, -4.0, 4.0], [4.0, 6.0, 4.0], [-2.0, 2.0, 2.0]]
	for part in parts:
		var z0: float = part[0]
		var z1: float = part[1]
		var top: float = part[2]
		for iy in int(top):
			for iz in int(z1 - z0):
				for ix in 2:
					var c = Vector3(12.5 + ix, iy + 0.5, z0 + iz + 0.5)
					var bs = Basis(Vector3.UP, rng.randf_range(-0.06, 0.06))
					var col = CARD if (ix + iy + iz) % 2 == 0 else CARD_2
					kit.box("matte", c, Vector3(0.97, 0.97, 0.97), col, bs, 0.85)
					kit.box("matte", c + Vector3(0, 0.487, 0), Vector3(0.12, 0.005, 0.99), Color(0.85, 0.78, 0.6), bs, 1.0)   # packing tape
		solid(Vector3(13.0, top * 0.5, (z0 + z1) * 0.5), Vector3(2.0, top, z1 - z0), Color.WHITE, true, false)
	solid(Vector3(13.0, 4.12, 0.0), Vector3(1.4, 0.2, 8.4), Color("#b98a52"))
	label("FORT\nKNOCKS", Vector3(11.98, 1.0, 0.0), -PI * 0.5, 0.006, Color(0.25, 0.2, 0.15), 64)


func _tunnel() -> void:
	# A play tunnel: striped fabric hoops, flyable end to end.
	var cols = [RED, YELLOW, BLUE, GREEN, ORANGE, PURPLE, TEAL, PINK]
	for i in 8:
		var x0 = -4.0 + i
		kit.cyl("matte2", Vector3(x0, 1.0, -9.0), Vector3(x0 + 1.0, 1.0, -9.0), 0.98, cols[i], 14, false)
		kit.torus("matte", Vector3(x0, 1.0, -9.0), Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), 0.98, 0.035, Color(0.95, 0.95, 0.95), 14, 4)
	kit.torus("matte", Vector3(4.0, 1.0, -9.0), Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), 0.98, 0.035, Color(0.95, 0.95, 0.95), 14, 4)
	solid(Vector3(0, 1.93, -9.0), Vector3(8.0, 0.1, 1.9), Color.WHITE, true, false)
	solid(Vector3(0, 1.0, -9.93), Vector3(8.0, 1.9, 0.1), Color.WHITE, true, false)
	solid(Vector3(0, 1.0, -8.07), Vector3(8.0, 1.9, 0.1), Color.WHITE, true, false)


func _canopy() -> void:
	# The play parachute, hung from the rafters like a circus top.
	var c = Vector3(-2.0, 8.3, 5.0)
	var cols = [RED, YELLOW, BLUE, GREEN, ORANGE, PURPLE]
	var segs = 12
	var R = 3.0
	for j in segs:
		var a0 = j * TAU / segs
		var a1 = (j + 1) * TAU / segs
		var col: Color = cols[j % cols.size()]
		var prev0 = c + Vector3(0, 1.3, 0)
		var prev1 = prev0
		for i in range(1, 5):
			var t = i / 4.0
			var r = R * sin(t * PI * 0.5)
			var y = 1.3 * cos(t * PI * 0.5)
			var p0 = c + Vector3(cos(a0) * r, y, sin(a0) * r)
			var p1 = c + Vector3(cos(a1) * r, y, sin(a1) * r)
			var n = Vector3(cos((a0 + a1) * 0.5) * t, 1.0 - t * 0.6, sin((a0 + a1) * 0.5) * t).normalized()
			kit.quad("matte2", prev0, prev1, p1, p0, n, col.lightened(0.1), null, col.darkened(0.08), col.darkened(0.08))
			prev0 = p0
			prev1 = p1
	for j in 4:
		var a = j * TAU / 4.0 + 0.4
		kit.cyl("matte", c + Vector3(cos(a) * R * 0.7, 0.9, sin(a) * R * 0.7), Vector3(c.x + cos(a) * R * 0.9, 10.7, c.z + sin(a) * R * 0.9), 0.015, Color(0.9, 0.9, 0.85), 4, false)
	solid(c + Vector3(0, 0.6, 0), Vector3(4.2, 1.1, 4.2), Color.WHITE, true, false)


func _cage(c: Vector3) -> void:
	var s = Vector3(1.8, 1.4, 1.2)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("matte", c + Vector3(sx * s.x * 0.5, 0, sz * s.z * 0.5), Vector3(0.05, s.y, 0.05), STEEL)
	for sy in [-1.0, 0.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("matte", c + Vector3(0, sy * s.y * 0.5, sz * s.z * 0.5), Vector3(s.x, 0.04, 0.04), STEEL)
		for sx in [-1.0, 1.0]:
			kit.box("matte", c + Vector3(sx * s.x * 0.5, sy * s.y * 0.5, 0), Vector3(0.04, 0.04, s.z), STEEL)
	var balls = [ORANGE, RED, BLUE, YELLOW, ORANGE, GREEN, ORANGE, PURPLE, RED, ORANGE]
	for i in balls.size():
		var p = c + Vector3(-0.6 + (i % 4) * 0.4, -0.42 + (i / 4) * 0.38, -0.3 + (i % 3) * 0.3)
		kit.sphere("matte", p, 0.21, balls[i], 8, 4)
	solid(c, s, Color.WHITE, true, false)


func _cages_and_horse() -> void:
	_cage(Vector3(3.0, 0.75, 7.0))
	_cage(Vector3(-9.0, 0.75, -11.4))
	# The vaulting horse.
	var h = Vector3(9.0, 0.0, -1.0)
	kit.box("matte", h + Vector3(0, 1.15, 0), Vector3(0.5, 0.42, 1.6), Color("#8a5a3a"), Basis.IDENTITY, 0.8)
	kit.box("matte", h + Vector3(0, 1.37, 0), Vector3(0.52, 0.04, 1.62), Color("#6b4128"))
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			kit.cyl("matte", h + Vector3(sx * 0.28, 0, sz * 0.6), h + Vector3(sx * 0.18, 0.95, sz * 0.55), 0.035, STEEL, 6)
	solid(h + Vector3(0, 0.7, 0), Vector3(0.6, 1.4, 1.7), Color.WHITE, true, false)
	# The climbing rope.
	kit.cyl("matte", Vector3(-10, 0.7, -6), Vector3(-10, H, -6), 0.035, Color("#c9a66b"), 6, false)
	kit.sphere("matte", Vector3(-10, 0.7, -6), 0.08, Color("#c9a66b"), 6, 3)
	collide(Vector3(-10, 6.35, -6), Vector3(0.1, 11.3, 0.1), Basis.IDENTITY, false, true)


func _rings() -> void:
	var along_x = Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))    # the ring's hole faces along x
	# The big hoop in the middle of the hall (King of the Hoop is played here).
	ring(zone_centre, along_x, 1.7, 0.1, GOLD, "glow_dim", Color(1.0, 0.95, 0.7))
	for sz in [-1.0, 1.0]:
		kit.cyl("matte", zone_centre + Vector3(0, 1.2, sz * 1.2), Vector3(0, 10.7, sz * 1.2), 0.012, Color(0.9, 0.9, 0.85), 4, false)
	# Two hula hoops hung high.
	ring(Vector3(-9.0, 6.8, 7.0), Basis.IDENTITY, 1.1, 0.05, PINK, "matte", TEAL, 0.0, TAU, 8)
	kit.cyl("matte", Vector3(-9.0, 7.9, 7.0), Vector3(-9.0, 10.7, 7.0), 0.01, Color(0.9, 0.9, 0.85), 4, false)
	ring(Vector3(9.0, 7.2, -3.0), along_x, 1.1, 0.05, GREEN, "matte", YELLOW, 0.0, TAU, 8)
	kit.cyl("matte", Vector3(9.0, 8.3, -3.0), Vector3(9.0, 10.7, -3.0), 0.01, Color(0.9, 0.9, 0.85), 4, false)
	# Two LED race gates on the floor.
	for g in [[Vector3(-17.0, 1.15, 6.0), TEAL], [Vector3(17.0, 1.15, -6.0), PINK]]:
		var c: Vector3 = g[0]
		var col: Color = g[1]
		for sz in [-1.0, 1.0]:
			kit.box("glow_dim", c + Vector3(0, 0, sz * 0.9), Vector3(0.1, 1.9, 0.1), col, Basis.IDENTITY, 1.0)
			collide(c + Vector3(0, 0, sz * 0.9), Vector3(0.12, 1.9, 0.12))
			kit.box("matte", c + Vector3(0, -1.1, sz * 0.9), Vector3(0.7, 0.08, 0.3), STEEL)
		kit.box("glow_dim", c + Vector3(0, 0.95, 0), Vector3(0.1, 0.1, 1.9), col, Basis.IDENTITY, 1.0)
		collide(c + Vector3(0, 0.95, 0), Vector3(0.12, 0.12, 1.9))
	# A slalom of pool-noodle arches.
	var cols = [PINK, GREEN, ORANGE]
	for i in 3:
		ring(Vector3(-3.0 + i * 3.0, 0.0, -5.0), along_x, 1.15, 0.07, cols[i], "matte", cols[i].lightened(0.25), 0.0, PI, 6)


func _windmill() -> void:
	# The noodle windmill: a post with a long padded arm that keeps turning.
	kit.cyl("matte", Vector3(hazard_hub.x, 0, hazard_hub.z), hazard_hub, 0.1, STEEL, 8)
	kit.cyl("matte", Vector3(hazard_hub.x, 0, hazard_hub.z), Vector3(hazard_hub.x, 0.12, hazard_hub.z), 0.55, Color(0.2, 0.2, 0.22), 12)
	collide(Vector3(hazard_hub.x, 1.5, hazard_hub.z), Vector3(0.2, 3.0, 0.2), Basis.IDENTITY, false)
	hazard = AnimatableBody3D.new()
	hazard.name = "windmill"
	hazard.collision_layer = 1 | SOLID_LAYER
	hazard.collision_mask = 0
	hazard.sync_to_physics = false
	hazard.position = hazard_hub
	var k = Kit.new()
	var cols = [PINK, YELLOW, TEAL, ORANGE]
	for i in 4:
		var x0 = -HAZARD_REACH + i * HAZARD_REACH * 0.5
		k.cyl("matte", Vector3(x0, 0, 0), Vector3(x0 + HAZARD_REACH * 0.5, 0, 0), 0.11, cols[i], 8)
	k.sphere("matte", Vector3.ZERO, 0.2, STEEL, 8, 4)
	for sx in [-1.0, 1.0]:
		k._tri("matte2", Vector3(sx * HAZARD_REACH, 0.1, 0), Vector3(sx * HAZARD_REACH, 0.6, 0), Vector3(sx * (HAZARD_REACH - 0.5), 0.35, 0), Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1), RED, RED, RED)
	hazard.add_child(k.instance("arm"))
	var cs = CollisionShape3D.new()
	var b = BoxShape3D.new()
	b.size = Vector3(HAZARD_REACH * 2.0, 0.22, 0.22)
	cs.shape = b
	hazard.add_child(cs)
	root.add_child(hazard)
	obstacles.append(AABB(hazard_hub - Vector3(HAZARD_REACH, 0.45, HAZARD_REACH), Vector3(HAZARD_REACH * 2, 0.9, HAZARD_REACH * 2)))
	obstacles.append(AABB(Vector3(hazard_hub.x - 0.2, 0, hazard_hub.z - 0.2), Vector3(0.4, 3.0, 0.4)))


func _pads() -> void:
	var cols = [GOLD, RED, TEAL, PURPLE]
	var at = [Vector3(-17, 0, -9), Vector3(17, 0, 9), Vector3(17, 0, -9), Vector3(-17, 0, 9)]
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for i in 4:
		var p: Vector3 = at[i]
		solid(p + Vector3(0, 0.2, 0), Vector3(1.3, 0.4, 1.3), Color(0.18, 0.19, 0.22), false)
		kit.torus("glow_dim", p + Vector3(0, 0.41, 0), flat, 0.5, 0.03, cols[i], 16, 4)
		kit.cyl("matte", p + Vector3(0, 0.4, 0), p + Vector3(0, 0.405, 0), 0.47, cols[i].darkened(0.35), 16)
		pads.append([p + Vector3(0, 1.5, 0), atan2(p.x, p.z)])


func _dressing() -> void:
	# Banners on the long wall opposite the bleachers.
	var banners = [[-11.0, "SUTHERLIN\nWHOOP CLUB", BLUE, GOLD], [0.0, "WHOOP CLUB\nDOGFIGHTS", RED, Color(1, 1, 1)], [11.0, "FLY NICE.\nSHOOT STRAIGHT.", GREEN, Color(1, 1, 1)]]
	for b in banners:
		var x: float = b[0]
		kit.box("matte", Vector3(x, 6.0, -HZ + 0.04), Vector3(5.6, 2.2, 0.05), b[2], Basis.IDENTITY, 0.85)
		kit.box("matte", Vector3(x, 7.15, -HZ + 0.06), Vector3(5.8, 0.1, 0.08), Color("#8a6a3a"))
		label(str(b[1]), Vector3(x, 6.0, -HZ + 0.08), 0.0, 0.0105, b[3], 64)
	label("GO BULLDOGS", Vector3(0, 6.2, HZ - 0.05), PI, 0.02, Color(0.24, 0.37, 0.56), 64)
	label("HOME OF THE 9 CM AIR FORCE", Vector3(0, 4.9, HZ - 0.05), PI, 0.008, Color(0.24, 0.37, 0.56), 48)
	# Bunting across the hall.
	var cols = [RED, YELLOW, BLUE, GREEN, ORANGE, PINK, TEAL, PURPLE]
	for line in [[-6.0, 0], [6.0, 3]]:
		var z: float = line[0]
		var n = 40
		for i in n:
			var x0 = -HX + (i + 0.1) * (HX * 2 / n)
			var x1 = x0 + 0.8 * (HX * 2 / n)
			var sag = 10.4 - 0.9 * sin(PI * (i + 0.5) / n)
			var col: Color = cols[(i + int(line[1])) % cols.size()]
			kit._tri("matte2", Vector3(x0, sag, z), Vector3(x1, sag, z), Vector3((x0 + x1) * 0.5, sag - 0.55, z), Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1), col, col, col.darkened(0.15))
	# The way out, with its green sign.
	var e = Vector3(exit_at.x, 0, -HZ)
	kit.box("matte", e + Vector3(0, 1.15, 0.05), Vector3(1.7, 2.3, 0.1), Color(0.16, 0.2, 0.26))
	for sx in [-1.0, 1.0]:
		kit.box("matte", e + Vector3(sx * 0.9, 1.2, 0.08), Vector3(0.12, 2.4, 0.16), STEEL)
	kit.box("matte", e + Vector3(0, 2.42, 0.08), Vector3(1.92, 0.12, 0.16), STEEL)
	kit.box("glow_dim", e + Vector3(0, 2.75, 0.07), Vector3(0.9, 0.34, 0.06), Color(0.2, 0.9, 0.4), Basis.IDENTITY, 1.0)
	label("EXIT", e + Vector3(0, 2.75, 0.11), 0.0, 0.0045, Color(0.02, 0.15, 0.05), 64)
	# A pilots' table by the door: goggles, batteries, a thermos.
	var t = Vector3(-18.6, 0, -6.0)
	kit.box("matte", t + Vector3(0, 0.74, 0), Vector3(0.8, 0.05, 1.8), Color("#d7d2c8"))
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			kit.cyl("matte", t + Vector3(sx * 0.33, 0, sz * 0.8), t + Vector3(sx * 0.33, 0.72, sz * 0.8), 0.02, STEEL, 4)
	kit.box("matte", t + Vector3(0, 0.83, -0.5), Vector3(0.2, 0.1, 0.16), Color(0.1, 0.1, 0.12))
	kit.box("matte", t + Vector3(0.05, 0.83, 0.1), Vector3(0.22, 0.1, 0.18), Color(0.85, 0.2, 0.2))
	kit.cyl("matte", t + Vector3(-0.1, 0.77, 0.6), t + Vector3(-0.1, 1.05, 0.6), 0.05, GREEN, 8)
	for i in 5:
		kit.box("matte", t + Vector3(0.2, 0.79, -0.2 + i * 0.07), Vector3(0.06, 0.03, 0.03), YELLOW if i % 2 == 0 else BLUE)
	collide(t + Vector3(0, 0.4, 0), Vector3(0.8, 0.8, 1.8))


func _lights() -> void:
	for d in [[Vector3(-62, 28, 0), 0.8, Color(1.0, 0.96, 0.88)], [Vector3(-38, -150, 0), 0.32, Color(0.8, 0.88, 1.0)]]:
		var l = DirectionalLight3D.new()
		l.rotation_degrees = d[0]
		l.light_energy = d[1]
		l.light_color = d[2]
		l.shadow_enabled = false
		l.light_cull_mask = Kit.LAYER
		l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		root.add_child(l)
		lights.append([l, float(d[1])])
