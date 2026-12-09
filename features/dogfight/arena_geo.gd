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

## What the rest of the arena reads (another venue's builder extends this
## script, fills the same fields its own way and overrides build()).
var hx := HX                  # half the floor, metres
var hz := HZ
var h := H                    # floor to ceiling
var fly_top := 9.2            # club pilots keep below this (the gym: under the rafters and lamps)
var nav_ys: Array = []        # heights of nav.gd's layers of cells (empty: the gym's own five)
var mesh_name := "gym"
# The look of the place: the ambient light dogfight.gd gives the hall (and what is left of it with the lights out),
# and, for a venue that bakes them, its light pools (mesh_kit.gd set_pools).
var ambient_energy := 0.68
var ambient_dark := 0.06
var ambient_color := Color(0.74, 0.76, 0.82)
var blacklight := 0.0             # > 0: the hall is under UV tubes and coloured things fluoresce (mesh_kit.gd set_blacklight)
var pool_tex: Texture3D = null
var pool_org := Vector3.ZERO      # arena-local corner of the box the texture covers
var pool_size := Vector3.ONE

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
	kit.kind = Kit.K_FLOOR
	for i in 12:
		var z0 = -HZ + i * 2.0
		kit.quad("matte", Vector3(-HX, 0, z0), Vector3(HX, 0, z0), Vector3(HX, 0, z0 + 2.0), Vector3(-HX, 0, z0 + 2.0), Vector3.UP, MAPLE if i % 2 == 0 else MAPLE_2)
	kit.kind = Kit.K_TILE
	kit.quad("matte", Vector3(-HX, H, -HZ), Vector3(HX, H, -HZ), Vector3(HX, H, HZ), Vector3(-HX, H, HZ), Vector3.DOWN, Color("#8b929c"))
	kit.kind = Kit.K_BLOCK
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
	# Rafters, purlins and the lamps hung under them.
	kit.kind = Kit.K_STEEL
	for pz in [-9.0, -4.5, 4.5, 9.0]:
		kit.box("matte", Vector3(0, 11.45, pz), Vector3(HX * 2, 0.14, 0.14), STEEL.darkened(0.15), Basis.IDENTITY, 0.8)
	for i in 7:
		var x = -15.0 + i * 5.0
		kit.box("matte", Vector3(x, 10.9, 0), Vector3(0.3, 0.5, HZ * 2), STEEL, Basis.IDENTITY, 0.7)
		collide(Vector3(x, 10.9, 0), Vector3(0.3, 0.5, HZ * 2), Basis.IDENTITY, false)
		for z in [-7.0, 0.0, 7.0]:
			lamps.box("lamp", Vector3(x, 10.55, z), Vector3(0.7, 0.1, 1.6), Color(1.0, 0.97, 0.88), Basis.IDENTITY, 1.0)
			kit.box("matte", Vector3(x, 10.64, z), Vector3(0.86, 0.1, 1.76), Color("#2c3036"), Basis.IDENTITY, 1.0)       # the fitting
			for sz2 in [-0.6, 0.6]:
				kit.cyl("matte", Vector3(x + 0.3, 10.66, z + sz2), Vector3(x + 0.3, 11.4, z + sz2), 0.012, Color("#2c3036"), 4, false)
	kit.box("matte", Vector3(0, 11.3, 0), Vector3(HX * 2, 0.25, 0.3), STEEL, Basis.IDENTITY, 0.7)
	# High windows along both long walls: evening light.
	for i in 6:
		var x = -16.25 + i * 6.5
		for sz in [-1.0, 1.0]:
			var z = sz * (HZ - 0.02)
			lamps.quad("lamp", Vector3(x - 2.0, 8.4, z), Vector3(x + 2.0, 8.4, z), Vector3(x + 2.0, 10.0, z), Vector3(x - 2.0, 10.0, z), Vector3(0, 0, -sz), Color(0.55, 0.68, 0.95), null, Color(0.95, 0.75, 0.6), Color(0.95, 0.75, 0.6))
			kit.kind = Kit.K_PAINT
			kit.box("matte", Vector3(x, 9.2, sz * (HZ - 0.03)), Vector3(0.08, 1.6, 0.06), CREAM.darkened(0.3))
			kit.box("matte", Vector3(x, 8.36, sz * (HZ - 0.05)), Vector3(4.2, 0.1, 0.1), CREAM.darkened(0.3))


func _court() -> void:
	kit.kind = Kit.K_GLOSS
	var y = 0.006
	var t = 0.05
	for sz in [-1.0, 1.0]:
		kit.box("matte", Vector3(0, y, sz * 7.5), Vector3(28.0, 0.004, t * 2), LINE, Basis.IDENTITY, 1.0)
	for sx in [-1.0, 0.0, 1.0]:
		kit.box("matte", Vector3(sx * 14.0, y, 0), Vector3(t * 2, 0.004, 15.0), LINE, Basis.IDENTITY, 1.0)
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for sx in [-1.0, 1.0]:
		kit.box("matte", Vector3(sx * 11.1, 0.004, 0), Vector3(5.8, 0.004, 4.9), RED.lerp(MAPLE, 0.45), Basis.IDENTITY, 1.0)
		kit.torus("matte", Vector3(sx * 8.2, 0.0, 0), flat, 1.8, 0.05, LINE, 24, 4)
		# Three-point arcs.
		kit.torus("matte", Vector3(sx * 12.4, 0.0, 0), flat, 6.2, 0.05, LINE, 28, 4, PI * 0.5 if sx > 0.0 else -PI * 0.5, PI)
	# The club's mark at centre court: a whoop seen from above, in a ring.
	var navy = Color("#27477a")
	kit.cyl("matte", Vector3(0, 0.002, 0), Vector3(0, 0.008, 0), 2.1, navy.lerp(MAPLE, 0.15), 32)
	kit.torus("matte", Vector3(0, 0.004, 0), flat, 2.1, 0.06, LINE, 36, 4)
	kit.torus("matte", Vector3(0, 0.006, 0), flat, 1.55, 0.03, GOLD, 32, 4)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.torus("matte", Vector3(sx * 0.42, 0.008, sz * 0.42), flat, 0.3, 0.06, GOLD, 18, 4)
			kit.cyl("matte", Vector3(sx * 0.42, 0.008, sz * 0.42), Vector3(sx * 0.42, 0.011, sz * 0.42), 0.07, LINE, 8)
	for a in [PI * 0.25, -PI * 0.25]:
		kit.box("matte", Vector3(0, 0.011, 0), Vector3(1.25, 0.004, 0.13), GOLD, Basis(Vector3.UP, a), 1.0)
	kit.cyl("matte", Vector3(0, 0.011, 0), Vector3(0, 0.015, 0), 0.24, LINE, 14)
	for l in [["SUTHERLIN", 1.18], ["WHOOP CLUB", -1.18]]:
		var lb = label(str(l[0]), Vector3(0, 0.02, -float(l[1])), 0.0, 0.0085, Color(0.96, 0.95, 0.9), 64)
		lb.rotation.x = -PI * 0.5
	# Whoop-club race line: chequered tape laid in a slalom between the pillars.
	kit.kind = Kit.K_CHECK
	var prev = Vector3(-11.0, 0.004, 6.0)
	for i in range(1, 23):
		var px = -11.0 + i * 1.0
		var p = Vector3(px, 0.004, 6.0 * cos(i * 0.42))
		var mid = (prev + p) * 0.5
		var dir = p - prev
		kit.box("matte", mid, Vector3(dir.length() * 0.8, 0.003, 0.1), YELLOW, Basis(Vector3.UP, atan2(-dir.z, dir.x)), 1.0)
		prev = p
	# Chalk marks and scuffs where people have launched and landed.
	kit.kind = Kit.K_PAINT
	var chalk = MAPLE.lightened(0.45)
	var marks = [[-16.2, -7.6, 0.4], [-15.4, 8.2, -0.5], [15.8, 7.7, 0.9], [16.4, -8.1, 0.2], [-2.5, -3.2, 1.1], [3.5, 5.6, -0.3], [8.2, -8.4, 0.6]]
	for mk in marks:
		for a2 in [0.0, PI * 0.5]:
			kit.box("matte", Vector3(mk[0], 0.003, mk[1]), Vector3(0.5, 0.002, 0.035), chalk, Basis(Vector3.UP, float(mk[2]) + a2), 1.0)
	for sc in [[-6.0, 2.0, 0.3, 1.4], [4.0, -2.5, 1.2, 1.1], [10.5, 4.0, -0.4, 1.7], [-12.0, -5.0, 0.8, 0.9], [1.0, 8.0, 0.1, 1.3]]:
		kit.box("matte", Vector3(sc[0], 0.0025, sc[1]), Vector3(float(sc[3]), 0.002, 0.04), MAPLE.darkened(0.35), Basis(Vector3.UP, float(sc[2])), 1.0)


func _hoops_and_boards() -> void:
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for sx in [-1.0, 1.0]:
		var xb = sx * 18.6
		kit.kind = Kit.K_STEEL
		kit.box("matte", Vector3(sx * 19.3, 3.6, 0), Vector3(1.4, 0.12, 0.12), STEEL)
		kit.kind = Kit.K_PAINT
		kit.box("matte", Vector3(xb, 3.45, 0), Vector3(0.08, 1.05, 1.8), Color(0.96, 0.96, 0.96), Basis.IDENTITY, 0.95)
		kit.box("matte", Vector3(xb - sx * 0.045, 3.3, 0), Vector3(0.01, 0.45, 0.6), RED, Basis.IDENTITY, 1.0)
		collide(Vector3(xb, 3.45, 0), Vector3(0.1, 1.05, 1.8))
		var rim = Vector3(xb - sx * 0.42, 3.05, 0)
		kit.torus("matte", rim, flat, 0.23, 0.02, ORANGE, 14, 4)
		kit.kind = Kit.K_NET
		kit.cyl("net", rim, rim + Vector3(0, -0.42, 0), 0.23, LINE, 12, false, 0.14)
		kit.kind = Kit.K_VINYL
		# Crash mats on the end walls behind the hoops.
		for k in 4:
			var z = -3.0 + k * 2.0
			kit.box("matte", Vector3(sx * (HX - 0.08), 1.1, z), Vector3(0.16, 2.0, 1.9), BLUE if k % 2 == 0 else RED)
	# The scoreboard on the -x end wall: a dot-matrix face in a steel case.
	kit.kind = Kit.K_STEEL
	kit.box("matte", Vector3(-HX + 0.13, 8.4, 0), Vector3(0.26, 2.8, 7.6), Color(0.16, 0.17, 0.19), Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_LED
	kit.box("matte", Vector3(-HX + 0.15, 8.4, 0), Vector3(0.3, 2.6, 7.4), Color(0.06, 0.06, 0.07), Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_PAINT
	kit.box("glow_dim", Vector3(-HX + 0.31, 9.5, 0), Vector3(0.02, 0.06, 7.0), GOLD, Basis.IDENTITY, 1.0)
	label("WHOOP CLUB DOGFIGHTS", Vector3(-HX + 0.33, 9.15, 0), PI * 0.5, 0.008, Color(1.0, 0.85, 0.35), 48)
	score_label = label("", Vector3(-HX + 0.33, 8.3, 0), PI * 0.5, 0.011, Color(1.0, 0.45, 0.3), 64)
	clock_label = label("", Vector3(-HX + 0.33, 7.55, 0), PI * 0.5, 0.008, Color(0.6, 1.0, 0.7), 48)


func _bleachers() -> void:
	for k in 4:
		var z0 = HZ - 0.9 * (4 - k)
		var h = 0.55 * (k + 1)
		kit.kind = Kit.K_STEEL if k % 2 == 0 else Kit.K_WOOD
		solid(Vector3(0, h * 0.5, (z0 + HZ) * 0.5), Vector3(24.0, h, HZ - z0), Color("#c9ced2") if k % 2 == 0 else Color("#a9764a"), true)
	# Wood plank seats on every step, and the steel frame ends.
	for k in 4:
		var zs = HZ - 0.9 * (4 - k) + 0.3
		kit.kind = Kit.K_WOOD
		kit.box("matte", Vector3(0, 0.55 * (k + 1) + 0.03, zs), Vector3(23.6, 0.06, 0.5), Color("#b98552"), Basis.IDENTITY, 0.9)
	kit.kind = Kit.K_STEEL
	for sx in [-1.0, 1.0]:
		kit.box("matte", Vector3(sx * 12.03, 1.1, HZ - 1.8), Vector3(0.06, 2.2, 3.6), STEEL.darkened(0.2))
	kit.kind = Kit.K_PAINT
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
			kit.kind = Kit.K_FOAM
			for j in 4:
				kit.box("matte", Vector3(sx * 7.0, 1.0 + j * 2.0, sz * 5.0), Vector3(1.6, 1.98, 1.6), FOAM[(j + k) % 4].lerp(Color(0.8, 0.8, 0.8), 0.12), Basis.IDENTITY, 0.85)
			kit.kind = Kit.K_CHECK
			kit.box("matte", Vector3(sx * 7.0, 1.2, sz * 5.0), Vector3(1.63, 0.12, 1.63), YELLOW, Basis.IDENTITY, 1.0)
			kit.box("matte", Vector3(sx * 7.0, 5.0, sz * 5.0), Vector3(1.63, 0.12, 1.63), Color(0.95, 0.95, 0.95), Basis.IDENTITY, 1.0)
			solid(Vector3(sx * 7.0, 4.0, sz * 5.0), Vector3(1.6, 8.0, 1.6), Color.WHITE, true, false)
			k += 1


func _mat_wall() -> void:
	# Folding mats stacked into a wall with a crawl-through at floor level.
	kit.kind = Kit.K_VINYL
	var segs = [[-4.0, 0.0, 0.0, 4.0], [2.0, 4.0, 0.0, 4.0], [0.0, 2.0, 2.0, 4.0]]
	for s in segs:
		var z0: float = s[0]
		var z1: float = s[1]
		var y0: float = s[2]
		var y1: float = s[3]
		var n = int(round((y1 - y0) / 0.5))
		for j in n:
			var layer = int(round(y0 / 0.5)) + j
			var mx = -13.0 + (0.06 if layer % 2 == 0 else -0.06)
			kit.box("matte", Vector3(mx, y0 + 0.25 + j * 0.5, (z0 + z1) * 0.5), Vector3(1.9, 0.48, z1 - z0 - 0.04), (BLUE if layer % 2 == 0 else RED).lerp(Color(0.5, 0.5, 0.5), 0.12), Basis.IDENTITY, 0.85)
			# Velcro strips on the ends, a carry handle on the side.
			for se in [-1.0, 1.0]:
				kit.box("matte", Vector3(mx, y0 + 0.25 + j * 0.5, (z0 + z1) * 0.5 + se * (z1 - z0 - 0.04) * 0.5), Vector3(1.7, 0.1, 0.012), Color(0.12, 0.12, 0.13), Basis.IDENTITY, 1.0)
		solid(Vector3(-13.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(2.0, y1 - y0, z1 - z0), Color.WHITE, true, false)


func _box_fort() -> void:
	# Cardboard boxes: two towers, a low wall between them and a plank on top.
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	kit.kind = Kit.K_CARD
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
					kit.kind = Kit.K_CARD
					kit.box("matte", c, Vector3(0.97, 0.97, 0.97), col, bs, 0.85)
					kit.kind = Kit.K_PAINT
					kit.box("matte", c + Vector3(0, 0.487, 0), Vector3(0.12, 0.005, 0.99), Color(0.85, 0.78, 0.6), bs, 1.0)   # packing tape
					kit.box("matte", c + Vector3(0, 0.25, 0), Vector3(0.975, 0.12, 0.12), Color(0.85, 0.78, 0.6), bs, 1.0)
					if (ix + iy * 3 + iz * 5) % 4 == 0 and absf(c.z) > 2.2:      # a printed panel: this way up
						var fx = -0.488 if ix == 0 else 0.488
						kit.box("matte", c + Vector3(fx, -0.15, 0.2), Vector3(0.004, 0.3, 0.26), Color(0.2, 0.16, 0.12), bs, 1.0)
						kit.box("matte", c + Vector3(fx * 1.002, -0.15, 0.2), Vector3(0.004, 0.22, 0.05), col, bs, 1.0)
						kit.box("matte", c + Vector3(fx, -0.2, -0.22), Vector3(0.004, 0.06, 0.3), Color(0.2, 0.16, 0.12), bs, 1.0)
		solid(Vector3(13.0, top * 0.5, (z0 + z1) * 0.5), Vector3(2.0, top, z1 - z0), Color.WHITE, true, false)
	kit.kind = Kit.K_WOOD
	solid(Vector3(13.0, 4.12, 0.0), Vector3(1.4, 0.2, 8.4), Color("#b98a52"))
	kit.kind = Kit.K_PAINT
	label("FORT\nKNOCKS", Vector3(11.98, 1.0, 0.0), -PI * 0.5, 0.006, Color(0.25, 0.2, 0.15), 64)


func _tunnel() -> void:
	# A play tunnel: striped fabric hoops, flyable end to end.
	var cols = [RED, YELLOW, BLUE, GREEN, ORANGE, PURPLE, TEAL, PINK]
	kit.kind = Kit.K_FABRIC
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
	kit.kind = Kit.K_FABRIC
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
	kit.kind = Kit.K_NET
	kit.box("net", c, s - Vector3(0.02, 0.02, 0.02), Color(0.86, 0.88, 0.9), Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_STEEL
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("matte", c + Vector3(sx * s.x * 0.5, 0, sz * s.z * 0.5), Vector3(0.05, s.y, 0.05), STEEL)
	for sy in [-1.0, 0.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.box("matte", c + Vector3(0, sy * s.y * 0.5, sz * s.z * 0.5), Vector3(s.x, 0.04, 0.04), STEEL)
		for sx in [-1.0, 1.0]:
			kit.box("matte", c + Vector3(sx * s.x * 0.5, sy * s.y * 0.5, 0), Vector3(0.04, 0.04, s.z), STEEL)
	kit.kind = Kit.K_PAINT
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
	kit.kind = Kit.K_VINYL
	kit.box("matte", h + Vector3(0, 1.15, 0), Vector3(0.5, 0.42, 1.6), Color("#8a5a3a"), Basis.IDENTITY, 0.8)
	kit.box("matte", h + Vector3(0, 1.37, 0), Vector3(0.52, 0.04, 1.62), Color("#6b4128"))
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			kit.cyl("matte", h + Vector3(sx * 0.28, 0, sz * 0.6), h + Vector3(sx * 0.18, 0.95, sz * 0.55), 0.035, STEEL, 6)
	solid(h + Vector3(0, 0.7, 0), Vector3(0.6, 1.4, 1.7), Color.WHITE, true, false)
	# The climbing rope.
	kit.kind = Kit.K_FABRIC
	kit.cyl("matte", Vector3(-10, 0.7, -6), Vector3(-10, H, -6), 0.035, Color("#c9a66b"), 6, false)
	kit.sphere("matte", Vector3(-10, 0.7, -6), 0.08, Color("#c9a66b"), 6, 3)
	collide(Vector3(-10, 6.35, -6), Vector3(0.1, 11.3, 0.1), Basis.IDENTITY, false, true)


func _rings() -> void:
	var along_x = Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))    # the ring's hole faces along x
	kit.kind = Kit.K_PAINT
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
	kit.kind = Kit.K_FOAM
	var cols = [PINK, GREEN, ORANGE]
	for i in 3:
		ring(Vector3(-3.0 + i * 3.0, 0.0, -5.0), along_x, 1.15, 0.07, cols[i], "matte", cols[i].lightened(0.25), 0.0, PI, 6)


func _windmill() -> void:
	# The noodle windmill: a post with a long padded arm that keeps turning.
	kit.kind = Kit.K_STEEL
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
	k.kind = Kit.K_FOAM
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
	kit.kind = Kit.K_PAINT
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
		kit.kind = Kit.K_FABRIC
		kit.box("matte", Vector3(x, 6.0, -HZ + 0.04), Vector3(5.6, 2.2, 0.05), (b[2] as Color).lerp(Color(0.5, 0.5, 0.5), 0.15), Basis.IDENTITY, 0.85)
		for hy in [5.0, 6.98]:       # stitched hems
			kit.box("matte", Vector3(x, hy, -HZ + 0.07), Vector3(5.5, 0.03, 0.01), (b[2] as Color).darkened(0.3), Basis.IDENTITY, 1.0)
		kit.kind = Kit.K_WOOD
		kit.box("matte", Vector3(x, 7.15, -HZ + 0.06), Vector3(5.8, 0.1, 0.08), Color("#8a6a3a"))
		label(str(b[1]), Vector3(x, 6.0, -HZ + 0.08), 0.0, 0.0105, b[3], 64)
	label("GO BULLDOGS", Vector3(0, 6.2, HZ - 0.05), PI, 0.02, Color(0.24, 0.37, 0.56), 64)
	label("HOME OF THE 9 CM AIR FORCE", Vector3(0, 4.9, HZ - 0.05), PI, 0.008, Color(0.24, 0.37, 0.56), 48)
	# Bunting across the hall.
	kit.kind = Kit.K_FABRIC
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
	kit.kind = Kit.K_STEEL
	var e = Vector3(exit_at.x, 0, -HZ)
	kit.box("matte", e + Vector3(0, 1.15, 0.05), Vector3(1.7, 2.3, 0.1), Color(0.16, 0.2, 0.26))
	for sx in [-1.0, 1.0]:
		kit.box("matte", e + Vector3(sx * 0.9, 1.2, 0.08), Vector3(0.12, 2.4, 0.16), STEEL)
	kit.box("matte", e + Vector3(0, 2.42, 0.08), Vector3(1.92, 0.12, 0.16), STEEL)
	kit.box("glow_dim", e + Vector3(0, 2.75, 0.07), Vector3(0.9, 0.34, 0.06), Color(0.2, 0.9, 0.4), Basis.IDENTITY, 1.0)
	label("EXIT", e + Vector3(0, 2.75, 0.11), 0.0, 0.0045, Color(0.02, 0.15, 0.05), 64)
	# A pilots' table by the door: goggles, batteries, a thermos.
	var t = Vector3(-18.6, 0, -6.0)
	kit.kind = Kit.K_PAINT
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
	_club_corner(t)


## What a drone club leaves round a borrowed gym. All against the walls,
## out of the flying lanes.
func _club_corner(t: Vector3) -> void:
	var dark = Color(0.1, 0.1, 0.12)
	# Chargers on the table (little green and red lights), a power strip, a toolbox.
	for i in 3:
		var c = t + Vector3(-0.12, 0.8, -0.75 + i * 0.26)
		kit.box("matte", c, Vector3(0.16, 0.06, 0.2), dark)
		kit.box("glow", c + Vector3(0.05, 0.035, 0.06), Vector3(0.02, 0.012, 0.02), Color(0.2, 1.0, 0.3) if i != 1 else Color(1.0, 0.25, 0.2), Basis.IDENTITY, 1.0)
	kit.box("matte", t + Vector3(0.22, 0.79, 0.45), Vector3(0.07, 0.04, 0.5), Color(0.9, 0.9, 0.88))
	kit.box("matte", t + Vector3(-0.05, 0.86, 0.62), Vector3(0.3, 0.2, 0.2), RED.darkened(0.1))
	kit.box("matte", t + Vector3(-0.05, 0.98, 0.62), Vector3(0.2, 0.03, 0.03), dark)
	# A cooler under it, a folding chair, a kit bag.
	kit.kind = Kit.K_PAINT
	kit.box("matte", t + Vector3(0.05, 0.2, 1.5), Vector3(0.5, 0.36, 0.36), BLUE)
	kit.box("matte", t + Vector3(0.05, 0.41, 1.5), Vector3(0.52, 0.07, 0.38), Color(0.95, 0.95, 0.95))
	collide(t + Vector3(0.05, 0.22, 1.5), Vector3(0.52, 0.45, 0.38))
	kit.kind = Kit.K_FABRIC
	kit.sphere("matte", t + Vector3(0.1, 0.18, -1.5), 0.26, Color(0.2, 0.22, 0.26), 8, 4, Vector3(1.6, 0.7, 0.9))
	# A rack of basketballs by the far end wall.
	var r = Vector3(18.9, 0, 8.3)
	kit.kind = Kit.K_STEEL
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			kit.cyl("matte", r + Vector3(sx * 0.25, 0, sz * 0.75), r + Vector3(sx * 0.25, 1.25, sz * 0.75), 0.02, STEEL, 5)
	for sy in [0.35, 0.85]:
		for sx in [-1.0, 1.0]:
			kit.cyl("matte", r + Vector3(sx * 0.2, sy, -0.75), r + Vector3(sx * 0.2, sy, 0.75), 0.015, STEEL, 4)
	kit.kind = Kit.K_PAINT
	for i in 8:
		kit.sphere("matte", r + Vector3(0, 0.5 + (i / 4) * 0.5, -0.56 + (i % 4) * 0.37), 0.17, ORANGE.darkened(0.08), 8, 4)
	collide(r + Vector3(0, 0.65, 0), Vector3(0.6, 1.3, 1.6))
	# Wall bars on the end wall, a rope ladder beside them.
	kit.kind = Kit.K_WOOD
	for sz in [-1.0, 1.0]:
		kit.box("matte", Vector3(-HX + 0.07, 1.6, 8.6 + sz * 0.55), Vector3(0.08, 3.0, 0.07), Color("#b98552"))
	for i in 11:
		kit.cyl("matte", Vector3(-HX + 0.1, 0.3 + i * 0.27, 8.05), Vector3(-HX + 0.1, 0.3 + i * 0.27, 9.15), 0.018, Color("#caa06a"), 5)
	kit.kind = Kit.K_FABRIC
	for sz in [-1.0, 1.0]:
		kit.cyl("matte", Vector3(-HX + 0.12, 0.4, 10.4 + sz * 0.2), Vector3(-HX + 0.12, 6.0, 10.4 + sz * 0.2), 0.012, Color("#c9a66b"), 4, false)
	kit.kind = Kit.K_WOOD
	for i in 14:
		kit.cyl("matte", Vector3(-HX + 0.12, 0.6 + i * 0.4, 10.18), Vector3(-HX + 0.12, 0.6 + i * 0.4, 10.62), 0.014, Color("#caa06a"), 4)
	# A wall clock (stopped at ten to six) and a second fire-exit sign.
	kit.kind = Kit.K_PAINT
	var cl = Vector3(HX - 0.04, 6.4, -6.0)
	kit.cyl("matte", cl, cl + Vector3(-0.04, 0, 0), 0.42, Color(0.15, 0.15, 0.17), 20)
	kit.cyl("matte", cl + Vector3(-0.04, 0, 0), cl + Vector3(-0.05, 0, 0), 0.37, Color(0.96, 0.96, 0.93), 20)
	kit.box("matte", cl + Vector3(-0.055, 0.1, 0.06), Vector3(0.006, 0.26, 0.03), dark, Basis(Vector3(1, 0, 0), 0.5), 1.0)
	kit.box("matte", cl + Vector3(-0.055, -0.02, -0.14), Vector3(0.006, 0.32, 0.022), dark, Basis(Vector3(1, 0, 0), -1.3), 1.0)
	var ex = Vector3(HX - 0.06, 2.9, 9.6)
	kit.box("glow_dim", ex, Vector3(0.06, 0.32, 0.9), Color(0.2, 0.9, 0.4), Basis.IDENTITY, 1.0)
	label("EXIT", ex + Vector3(-0.04, 0, 0), -PI * 0.5, 0.0045, Color(0.02, 0.15, 0.05), 64)
	# Hand-drawn posters taped to the wall under the banners.
	var posters = [[-15.2, "BATTERY\nSWAP TABLE\n<---", Color("#f6f1d8"), Color(0.75, 0.15, 0.1), 0.05],
		[-5.5, "NEW PILOTS\nWELCOME!\nask anyone", Color("#dff0e0"), Color(0.1, 0.35, 0.2), -0.04],
		[5.6, "LOST:\none pink canopy\n(see Skeeter)", Color("#f6e3ee"), Color(0.5, 0.1, 0.4), 0.03],
		[15.6, "NO FLYING\nOVER THE\nSNACK TABLE", Color("#fdf3c4"), Color(0.15, 0.2, 0.5), -0.06]]
	for po in posters:
		var px: float = po[0]
		var tilt = Basis(Vector3(0, 0, 1), float(po[4]))
		kit.kind = Kit.K_PAINT
		kit.box("matte", Vector3(px, 3.75, -HZ + 0.03), Vector3(1.1, 1.4, 0.02), po[2], tilt, 0.95)
		for cx in [-1.0, 1.0]:
			kit.box("matte", Vector3(px, 3.75, -HZ + 0.045) + tilt * Vector3(cx * 0.5, 0.64, 0), Vector3(0.14, 0.05, 0.004), Color(0.85, 0.8, 0.6), tilt, 1.0)
		var pl = label(str(po[1]), Vector3(px, 3.75, -HZ + 0.05), 0.0, 0.0034, po[3], 64)
		pl.rotation.z = float(po[4])
		pl.visibility_range_end = 26.0
	label("FRAGILE", Vector3(11.98, 3.3, -4.9), -PI * 0.5, 0.0035, Color(0.5, 0.12, 0.1), 64).visibility_range_end = 26.0
	label("PROPS + PACKS", Vector3(11.98, 2.4, 4.8), -PI * 0.5, 0.003, Color(0.2, 0.16, 0.12), 64).visibility_range_end = 26.0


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
