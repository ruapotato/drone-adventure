extends "res://features/dogfight/arena_geo.gd"
## Builds Creaky Manor: a 60 x 40 m haunted house on four floors (cellar,
## ground, first, attic; 16 m in all) for Whoop Club Dogfights. Spooky-fun, not
## scary: dust, candles, cobwebs, portraits whose eyes glow and bedsheet ghosts.
##
## The mood is cheap: a dim blue ambient, two faint directional lights, and the
## candle, hearth and moonlight pools baked at build time into one small 3D
## texture that mesh_kit.gd's matte shader adds on (so there is not one real
## lamp in the house). What moves (ghosts, bats, dust, eyes, the armour's
## heads) is mansion_fx.gd, drawn only.
##
## Arena-local like the gym: origin at the middle of the footprint, x along the
## long side, y = 0 on the cellar floor. Same outputs as arena_geo.gd (body,
## thin_body, obstacles, pads, pickup_spots, labels, lights); there is no moving
## hazard here (hazard stays null).
##
## Laid out on nav.gd's 2 m lattice: walls stand on even x / z, doors, shafts
## and stair wells are centred on odd ones, so every way through that looks
## flyable is flyable for the club pilots too. Collision is boxes only, none
## rotated. A secret passage is simply an opening with no collision: whatever
## hides it (a painting, a row of books, a barrel end, coats in a wardrobe) is
## drawn and nothing more, so the drone, pellets, pilots' rays and routes all
## pass through alike.

const T := 0.4                      # wall thickness
const F0 := 0.0                     # floor heights: cellar, ground, first, attic
const F1 := 4.0
const F2 := 8.8
const F3 := 12.8
const C0 := 3.6                     # ceilings (the slabs between are 0.4 thick)
const C1 := 8.4
const C2 := 12.4
const C3 := 16.0
const MX := 30.0
const MZ := 20.0
## Where nav.gd's layers of cells fly: two in each storey, one in each slab
## (free only in the stair wells and shafts).
const LAYERS := [1.2, 2.6, 3.8, 5.2, 6.8, 8.6, 10.2, 11.4, 12.6, 14.0, 15.0]

const WOOD_D := Color("#4a2f1c")
const WOOD_M := Color("#7a5232")
const WOOD_L := Color("#a07448")
const BRASS := Color("#c9a24a")
const PLASTER := Color("#857a68")
const BONE := Color("#e9e4d6")
const SOOT := Color("#1c1a1a")
const Fx = preload("res://features/dogfight/mansion_fx.gd")
const WARM := Color(1.0, 0.6, 0.27)          # candlelight
const MOONC := Color(0.36, 0.52, 1.0)        # moonlight
const EMBER := Color(1.0, 0.32, 0.08)
const PX := 60                      # the light-pool texture: 1 m texels in plan, 0.4 m in height (floors and ceilings fall between texels)
const PY := 40
const PZ := 40
const FLAME := Color(1.0, 0.72, 0.3)
const MOON := Color(0.42, 0.56, 0.9)

## Wall skins: [colour, surface kind]. One per room, so a room is known by its colour.
const SK := {
	"hall": [Color("#8a7a62"), Kit.K_PAPER],
	"hallway": [Color("#8a6e2c"), Kit.K_PAPER],
	"uphall": [Color("#566230"), Kit.K_PAPER],
	"kitchen": [Color("#5f8270"), Kit.K_PAPER],
	"dining": [Color("#74222c"), Kit.K_PAPER],
	"cons": [Color("#74867a"), Kit.K_STONE],
	"library": [Color("#4e321c"), Kit.K_BOOKS],
	"billiard": [Color("#26406e"), Kit.K_PAPER],
	"ballroom": [Color("#8f4a63"), Kit.K_PAPER],
	"master": [Color("#4d377a"), Kit.K_PAPER],
	"nursery": [Color("#2f7a82"), Kit.K_PAPER],
	"study": [Color("#8f5224"), Kit.K_PAPER],
	"bath": [Color("#6faab6"), Kit.K_TILES],
	"attic": [Color("#5c4028"), Kit.K_WOOD],
	"wine": [Color("#5e4d58"), Kit.K_STONE],
	"boiler": [Color("#7c4632"), Kit.K_BLOCK],
	"vault": [Color("#4c5866"), Kit.K_STONE],
	"crawl": [Color("#6a5c4e"), Kit.K_BLOCK],
	"shaft": [Color("#4a3f3a"), Kit.K_BRICK],
}

# Holes in the floors (x, z, width, depth): stair wells, shafts and the rooms that are two storeys high.
const TOWER_W := Rect2(-30, -10, 4, 4)
const TOWER_E := Rect2(26, -10, 4, 4)
const DUMB := Rect2(-30, -20, 2, 2)          # the dumbwaiter: wine cellar, kitchen, master bedroom
const CHUTE := Rect2(-30, 18, 2, 2)          # the laundry chute: bathroom down to the vaults
const FLUE := Rect2(-30, 0, 2, 2)            # the chimney: library, study, attic
const HATCH := Rect2(-8, 16, 4, 4)           # cellar hatch in the grand hall
const TRAP := Rect2(20, -16, 2, 2)           # trapdoor: conservatory down to the boiler room
const HALL_VOID := Rect2(-6, -4, 12, 22)
const BALL_VOID := Rect2(8, -2, 22, 22)
const CONS_VOID := Rect2(10, -20, 20, 10)
const SKYLIGHT := Rect2(-2, 12, 4, 4)        # attic down into the grand hall
const WARDROBE := Rect2(2, -20, 2, 2)        # nursery wardrobe up into the attic
const BALL_HOLE := Rect2(14, 14, 2, 2)       # attic down into the ballroom
var slab1 := [TOWER_W, TOWER_E, DUMB, CHUTE, HATCH, TRAP]
var slab2 := [TOWER_W, TOWER_E, DUMB, CHUTE, FLUE, HALL_VOID, BALL_VOID, CONS_VOID]
var slab3 := [TOWER_W, TOWER_E, FLUE, SKYLIGHT, WARDROBE, BALL_HOLE]

var rooms: Array = []         # [name, storey, centre] for the report and the tests
var room_boxes: Array = []    # [name, AABB]: a light only reaches the room it is in
var room_fill := {}           # room name -> Vector3: light everywhere in that room (its character)
var pool_lights: Array = []   # [position, colour * strength (Vector3), half-distance, reach]
var fx_eyes: Array = []       # portraits' eyes for mansion_fx.gd: [position, normal, right, up]
var fx_suits: Array = []      # the suits of armour: [helmet node, visor glow node, neck position]
var fx_motes: Array = []      # AABBs of moonlit air to put dust in
var fx_clock := Vector3(-7.3, F1 + 2.0, 6.0)
var stat_bake_ms := 0
var _font: Font


func build(parent: Node3D) -> void:
	root = parent
	hx = MX
	hz = MZ
	h = C3
	fly_top = 15.4
	nav_ys = LAYERS
	mesh_name = "mansion"
	hazard = null
	zone_centre = Vector3(0, 9.6, 12.0)
	perch = Vector3(0, 10.2, 19.0)
	exit_at = Vector3(0, 5.3, 19.2)
	_font = ThemeDB.fallback_font
	ambient_energy = 0.36
	ambient_dark = 0.05
	ambient_color = Color(0.5, 0.56, 0.86)
	kit = Kit.new()
	lamps = Kit.new()
	body = StaticBody3D.new()
	body.name = "mansion_body"
	body.collision_layer = 1 | SOLID_LAYER
	body.collision_mask = 0
	root.add_child(body)
	thin_body = StaticBody3D.new()
	thin_body.name = "mansion_thin"
	thin_body.collision_layer = 1
	thin_body.collision_mask = 0
	root.add_child(thin_body)
	_shell()
	_slabs()
	_rooms()
	_walls()
	_shafts()
	_grand_hall()
	_ballroom()
	_library()
	_billiard()
	_kitchen()
	_dining()
	_conservatory()
	_hallways()
	_bedrooms()
	_attic()
	_cellar()
	_pads()
	_secrets()
	_dressing()
	_mood()
	var mi = kit.instance("mansion")
	root.add_child(mi)
	lamp_mesh = lamps.instance("lamps")
	root.add_child(lamp_mesh)
	stat_tris = 0
	for s in mi.mesh.get_surface_count():
		stat_tris += mi.mesh.surface_get_array_len(s) / 3
	for s in lamp_mesh.mesh.get_surface_count():
		stat_tris += lamp_mesh.mesh.surface_get_array_len(s) / 3
	_lights()
	if DisplayServer.get_name() != "headless":
		# Looks only: nothing below is made when there is no display (the headless trainers and tests).
		_bake_pools()
		var fx = Fx.new()
		fx.name = "mansion_fx"
		root.add_child(fx)
		fx.setup(self)
	# Every one is in play in every format (arena_data.gd: all_spots).
	pickup_spots = [
		Vector3(0, 5.6, 13),          # grand hall, in the open at the foot of the stairs
		Vector3(0, 10.2, 14.5),       # grand hall, in mid air between the balconies
		Vector3(-1, 4.65, -14),       # dining room, under the banquet table
		Vector3(-22, 5.2, 1),         # library, between the stacks
		Vector3(-29, 10.2, 1),        # inside the chimney, at the study's fireplace
		Vector3(-1, 5.2, -19),        # the crawlspace behind the dining room painting
		Vector3(21, 10.5, -15),       # conservatory, high in the tree
		Vector3(17, 6.2, 3),          # ballroom floor, in the open
		Vector3(-19, 5.7, 14),        # billiard room, over the table
		Vector3(-21, 10.6, -17.6),    # master bedroom, under the bed's canopy
		Vector3(-19, 14.0, -1),       # attic, west
		Vector3(13, 14.0, 13),        # attic, east, by the hole down to the ballroom
		Vector3(0, 1.4, -11),         # cellar, inside the great barrel
		Vector3(1, 1.3, 9),           # the vaults, among the pillars
		Vector3(27, 1.3, -3),         # boiler room, the far corner
		Vector3(28, 8.6, -8),         # half way up the east tower
	]


# --- Helpers ------------------------------------------------------------------------

## A rectangle of floor minus holes, as a few rectangles: [x0, x1, z0, z1].
func rects_minus(x0: float, x1: float, z0: float, z1: float, holes: Array) -> Array:
	var xs = [x0, x1]
	for hl in holes:
		for v in [(hl as Rect2).position.x, (hl as Rect2).end.x]:
			if v > x0 + 0.001 and v < x1 - 0.001 and not xs.has(v):
				xs.append(v)
	xs.sort()
	var out = []
	for i in xs.size() - 1:
		var xa: float = xs[i]
		var xb: float = xs[i + 1]
		var xm = (xa + xb) * 0.5
		var cuts = []
		for hl in holes:
			var r: Rect2 = hl
			if r.position.x < xm and r.end.x > xm and r.end.y > z0 and r.position.y < z1:
				cuts.append([maxf(r.position.y, z0), minf(r.end.y, z1)])
		cuts.sort_custom(func(p, q): return p[0] < q[0])
		var cur = z0
		var segs = []
		for c in cuts:
			if c[0] - cur > 0.001:
				segs.append([cur, c[0]])
			cur = maxf(cur, c[1])
		if z1 - cur > 0.001:
			segs.append([cur, z1])
		for s in segs:
			var merged = false
			for o in out:
				if absf(o[1] - xa) < 0.001 and absf(o[2] - s[0]) < 0.001 and absf(o[3] - s[1]) < 0.001:
					o[1] = xb
					merged = true
					break
			if not merged:
				out.append([xa, xb, s[0], s[1]])
	return out


## A flat piece of floor (up = true) or ceiling, with holes cut out.
func area(x0: float, x1: float, z0: float, z1: float, y: float, up: bool, col: Color, knd: float, holes: Array = [], k: Kit = null) -> void:
	var kk: Kit = kit if k == null else k
	kk.kind = knd
	kk.param = y
	for r in rects_minus(x0, x1, z0, z1, holes):
		kk.quad("matte", Vector3(r[0], y, r[2]), Vector3(r[1], y, r[2]), Vector3(r[1], y, r[3]), Vector3(r[0], y, r[3]), Vector3.UP if up else Vector3.DOWN, col)


## The inside face of the outer wall: side "W" (x = -30), "E", "N" (z = -20) or "S".
func liner(side: String, a0: float, a1: float, y0: float, y1: float, fy: float, skin: Array) -> void:
	kit.kind = skin[1]
	kit.param = fy
	var c: Color = skin[0]
	match side:
		"W":
			kit.quad("matte", Vector3(-MX, y0, a0), Vector3(-MX, y0, a1), Vector3(-MX, y1, a1), Vector3(-MX, y1, a0), Vector3(1, 0, 0), c)
		"E":
			kit.quad("matte", Vector3(MX, y0, a0), Vector3(MX, y0, a1), Vector3(MX, y1, a1), Vector3(MX, y1, a0), Vector3(-1, 0, 0), c)
		"N":
			kit.quad("matte", Vector3(a0, y0, -MZ), Vector3(a1, y0, -MZ), Vector3(a1, y1, -MZ), Vector3(a0, y1, -MZ), Vector3(0, 0, 1), c)
		"S":
			kit.quad("matte", Vector3(a0, y0, MZ), Vector3(a1, y0, MZ), Vector3(a1, y1, MZ), Vector3(a0, y1, MZ), Vector3(0, 0, -1), c)


## A room's floor, ceiling and whatever of the outer wall it has.
func room(nm: String, storey: int, x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, skin: Array, fl: Array, ceil_col: Color, fholes: Array = [], choles: Array = [], ceil_kind := Kit.K_COFFER) -> void:
	room_boxes.append([nm, AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0))])
	if nm != "Attic" and nm != "Crawlspace":
		for cx in [[x0 + 0.21, 1.0], [x1 - 0.21, -1.0]]:
			for cz in [[z0 + 0.21, 1.0], [z1 - 0.21, -1.0]]:
				var corner = Vector3(cx[0], y1 - 0.02, cz[0])
				cobweb(corner, corner + Vector3(float(cx[1]) * 1.7, 0, 0), corner + Vector3(0, -1.5, float(cz[1]) * 0.02))
				cobweb(corner, corner + Vector3(0, 0, float(cz[1]) * 1.7), corner + Vector3(float(cx[1]) * 0.02, -1.5, 0))
	area(x0, x1, z0, z1, y0 + 0.012, true, fl[0], fl[1], fholes)
	area(x0, x1, z0, z1, y1 - 0.012, false, ceil_col, ceil_kind, choles)
	if x0 <= -MX + 0.01:
		liner("W", z0, z1, y0, y1, y0, skin)
	if x1 >= MX - 0.01:
		liner("E", z0, z1, y0, y1, y0, skin)
	if z0 <= -MZ + 0.01:
		liner("N", x0, x1, y0, y1, y0, skin)
	if z1 >= MZ - 0.01:
		liner("S", x0, x1, y0, y1, y0, skin)
	if nm != "":
		rooms.append([nm, storey, Vector3((x0 + x1) * 0.5, y0, (z0 + z1) * 0.5)])


## A wall on the line x = at (axis "x", running along z from a0 to a1) or z = at.
## base..top: its height (base may reach down into the floor slab); fy: the floor
## it stands on. sa / sb: the skins of its two faces (the lower-coordinate side
## first). ops: openings [centre, width, height above the floor, sill above the
## floor, frame it (bool), sign on side a, sign on side b].
func wall(axis: String, at: float, a0: float, a1: float, base: float, top: float, fy: float, sa: Array, sb: Array, ops: Array = []) -> void:
	var pieces = []
	var cur = a0
	var sorted = ops.duplicate()
	sorted.sort_custom(func(p, q): return p[0] < q[0])
	for o in sorted:
		var u0 = maxf(float(o[0]) - float(o[1]) * 0.5, a0)
		var u1 = minf(float(o[0]) + float(o[1]) * 0.5, a1)
		var sill = float(o[3]) if o.size() > 3 else 0.0
		var oy0 = fy + sill
		var oy1 = fy + float(o[2])
		if u0 - cur > 0.05:
			pieces.append([cur, u0, base, top])
		if top - oy1 > 0.05:
			pieces.append([u0, u1, oy1, top])
		if sill > 0.05:
			pieces.append([u0, u1, base, oy0])
		cur = u1
		if o.size() <= 4 or bool(o[4]):
			_frame(axis, at, u0, u1, oy0, oy1)
		for side in [-1.0, 1.0]:
			var idx = 5 if side < 0.0 else 6
			if o.size() > idx and str(o[idx]) != "":
				var mid = (u0 + u1) * 0.5
				var y = minf(oy1 + 0.34, top - 0.25)
				if axis == "x":
					plate(str(o[idx]), Vector3(at + side * (T * 0.5 + 0.03), y, mid), PI * 0.5 * side, 1.7, 0.36)
				else:
					plate(str(o[idx]), Vector3(mid, y, at + side * (T * 0.5 + 0.03)), 0.0 if side > 0.0 else PI, 1.7, 0.36)
	if a1 - cur > 0.05:
		pieces.append([cur, a1, base, top])
	for p in pieces:
		var mid = (float(p[0]) + float(p[1])) * 0.5
		var ln = float(p[1]) - float(p[0])
		var ym = (float(p[2]) + float(p[3])) * 0.5
		var yh = float(p[3]) - float(p[2])
		var c = Vector3(at, ym, mid) if axis == "x" else Vector3(mid, ym, at)
		var s = Vector3(T, yh, ln) if axis == "x" else Vector3(ln, yh, T)
		collide(c, s)
		for side in [-1.0, 1.0]:
			var sk: Array = sa if side < 0.0 else sb
			kit.kind = sk[1]
			kit.param = fy
			var off = Vector3(side * T * 0.25, 0, 0) if axis == "x" else Vector3(0, 0, side * T * 0.25)
			var hs = Vector3(T * 0.5, yh, ln) if axis == "x" else Vector3(ln, yh, T * 0.5)
			kit.box("matte", c + off, hs, sk[0], Basis.IDENTITY, 1.0)


## Dark wood trim round a doorway.
func _frame(axis: String, at: float, u0: float, u1: float, y0: float, y1: float) -> void:
	kit.kind = Kit.K_WOOD
	kit.param = 0.0
	var d = T + 0.12
	for u in [u0, u1]:
		var c = Vector3(at, (y0 + y1) * 0.5, u) if axis == "x" else Vector3(u, (y0 + y1) * 0.5, at)
		kit.box("matte", c, Vector3(d, y1 - y0, 0.14) if axis == "x" else Vector3(0.14, y1 - y0, d), WOOD_D, Basis.IDENTITY, 0.9)
	var ct = Vector3(at, y1 + 0.07, (u0 + u1) * 0.5) if axis == "x" else Vector3((u0 + u1) * 0.5, y1 + 0.07, at)
	kit.box("matte", ct, Vector3(d, 0.14, u1 - u0 + 0.28) if axis == "x" else Vector3(u1 - u0 + 0.28, 0.14, d), WOOD_D, Basis.IDENTITY, 1.0)


## A solid piece of furniture from its bounds: drawn, collided with, routed round.
func fb(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, col: Color, knd := Kit.K_WOOD, nav := true, shade := 0.8) -> void:
	kit.kind = knd
	kit.param = y0
	var c = Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
	var s = Vector3(x1 - x0, y1 - y0, z1 - z0)
	kit.box("matte", c, s, col, Basis.IDENTITY, shade)
	collide(c, s, Basis.IDENTITY, nav)


## Collided with and routed round, drawn by something else (the same arithmetic as fb()).
func fbc(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, nav := true) -> void:
	var c = Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
	var s = Vector3(x1 - x0, y1 - y0, z1 - z0)
	collide(c, s, Basis.IDENTITY, nav)


## Drawn only.
func vb(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, col: Color, knd := Kit.K_PAINT, key := "matte", shade := 0.9) -> void:
	kit.kind = knd
	kit.param = y0
	kit.box(key, Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, y1 - y0, z1 - z0), col, Basis.IDENTITY, shade)


## A brass plate with a name on it; the text is sized to fit the plate.
func plate(text: String, at: Vector3, yaw: float, w: float, hgt: float, col := Color(1.0, 0.9, 0.6), plate := Color("#2a1c12"), far := 26.0) -> Label3D:
	var b = Basis(Vector3.UP, yaw)
	kit.kind = Kit.K_PAINT
	kit.box("matte", at - b.z * 0.015, Vector3(w + 0.1, hgt + 0.1, 0.02), BRASS, b, 1.0)
	kit.box("matte", at - b.z * 0.008, Vector3(w, hgt, 0.02), plate, b, 1.0)
	var sz = _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 64)
	var px = minf(w * 0.86 / maxf(sz.x, 1.0), hgt * 0.74 / maxf(sz.y, 1.0))
	var l = label(text, at + b.z * 0.012, yaw, px, col, 64)
	l.font = _font
	l.double_sided = false
	l.visibility_range_end = far
	return l


## A light for the baked pools (drawn nowhere itself): where it is, its colour, its
## strength at the source, the distance at which that has halved, and how far it reaches.
func glow(at: Vector3, col: Color, k: float, r0: float, reach: float) -> void:
	pool_lights.append([at, Vector3(col.r, col.g, col.b) * k, r0, reach])


## A candle on a wall bracket (yaw: which way the wall faces).
func sconce(at: Vector3, yaw: float) -> void:
	var b = Basis(Vector3.UP, yaw)
	kit.kind = Kit.K_STEEL
	kit.box("matte", at + b.z * 0.09, Vector3(0.08, 0.06, 0.2), BRASS.darkened(0.2), b, 1.0)
	kit.cyl("matte", at + b.z * 0.18, at + b.z * 0.18 + Vector3(0, 0.05, 0), 0.07, BRASS, 8)
	kit.kind = Kit.K_PAINT
	kit.cyl("matte", at + b.z * 0.18 + Vector3(0, 0.05, 0), at + b.z * 0.18 + Vector3(0, 0.3, 0), 0.03, BONE, 6)
	lamps.sphere("flame", at + b.z * 0.18 + Vector3(0, 0.39, 0), 0.07, FLAME, 6, 4, Vector3(0.75, 1.5, 0.75))
	# A polished plate behind the flame.
	var flat = Vector3(absf(b.z.x) * 0.1 + absf(b.z.z), 1.5, absf(b.z.z) * 0.1 + absf(b.z.x))
	kit.kind = Kit.K_STEEL
	kit.sphere("matte", at + b.z * 0.02 + Vector3(0, 0.36, 0), 0.17, BRASS.lightened(0.2), 8, 4, flat)
	glow(at + b.z * 0.4 + Vector3(0, 0.4, 0), WARM, 1.15, 1.5, 5.5)


## A portrait whose eyes glow, and follow you (yaw: which way the wall faces;
## tilt: hanging crooked, radians; crack: the canvas has split).
func portrait(at: Vector3, yaw: float, w: float, hgt: float, tint: Color, shirt: Color, tilt := 0.0, crack := false) -> void:
	var b = Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, 1), tilt)
	kit.kind = Kit.K_PAINT
	kit.box("matte", at + b.z * 0.03, Vector3(w + 0.24, hgt + 0.24, 0.06), BRASS.darkened(0.15), b, 0.9)
	kit.kind = Kit.K_FABRIC
	kit.box("matte", at + b.z * 0.05, Vector3(w, hgt, 0.05), tint, b, 0.7)
	var flat = Vector3(absf(b.z.x) * 0.12 + absf(b.z.z), 1.25, absf(b.z.z) * 0.12 + absf(b.z.x))
	kit.kind = Kit.K_PAINT
	kit.sphere("matte", at + b.z * 0.08 + b.y * hgt * 0.12, w * 0.2, Color("#d9c2a0"), 10, 5, flat)
	kit.box("matte", at + b.z * 0.075 - b.y * hgt * 0.3, Vector3(w * 0.62, hgt * 0.32, 0.03), shirt, b, 0.8)
	if crack:
		kit.box("matte", at + b.z * 0.079 + b.x * w * 0.1, Vector3(hgt * 0.8, 0.014, 0.004), SOOT, b * Basis(Vector3(0, 0, 1), 1.05), 1.0)
		kit.box("matte", at + b.z * 0.079 + b.x * w * 0.22 + b.y * hgt * 0.12, Vector3(hgt * 0.3, 0.01, 0.004), SOOT, b * Basis(Vector3(0, 0, 1), 0.3), 1.0)
	for sx in [-1.0, 1.0]:
		var pe = at + b.z * 0.1 + b.x * sx * w * 0.075 + b.y * hgt * 0.15
		kit.sphere("glow_dim", pe, 0.032, Color(0.9, 1.0, 0.5), 6, 3)
		fx_eyes.append([pe, b.z, b.x, b.y])


## A window on the outer wall with the moon behind it (side: "W", "E", "N", "S";
## u: where along the wall). shaft > 0: a beam of moonlight slants that far down into the dusty room.
func window(side: String, u: float, y: float, w: float, hgt: float, shaft := 0.0) -> void:
	var p: Vector3
	var yaw = 0.0
	match side:
		"W":
			p = Vector3(-MX, y, u)
			yaw = PI * 0.5
		"E":
			p = Vector3(MX, y, u)
			yaw = -PI * 0.5
		"N":
			p = Vector3(u, y, -MZ)
		_:
			p = Vector3(u, y, MZ)
			yaw = PI
	var b = Basis(Vector3.UP, yaw)
	var r = b.x * w * 0.5
	var up = Vector3(0, hgt * 0.5, 0)
	var o = b.z * 0.02
	lamps.quad("glow_dim", p - r - up + o, p + r - up + o, p + r + up + o, p - r + up + o, b.z, Color(0.34, 0.44, 0.74), null, Color(0.62, 0.76, 1.0), Color(0.62, 0.76, 1.0))
	kit.kind = Kit.K_WOOD
	kit.box("matte", p + b.z * 0.04, Vector3(0.08, hgt, 0.06), WOOD_D, b, 1.0)
	for k in [-0.5, 0.0, 0.5]:
		kit.box("matte", p + b.z * 0.04 + Vector3(0, hgt * k, 0), Vector3(w, 0.08, 0.06), WOOD_D, b, 1.0)
	for sx in [-1.0, 1.0]:
		kit.box("matte", p + b.z * 0.04 + r * sx, Vector3(0.1, hgt + 0.1, 0.08), WOOD_D, b, 1.0)
	kit.box("matte", p + b.z * 0.1 - up - Vector3(0, 0.05, 0), Vector3(w + 0.3, 0.08, 0.2), WOOD_M, b, 1.0)
	glow(p + b.z * 1.3 - Vector3(0, hgt * 0.2, 0), MOONC, 0.75 + 0.1 * hgt, 1.4 + hgt * 0.4, 5.5 + hgt * 0.7)
	if shaft > 0.0:
		var far = b.z * shaft * 1.1 - Vector3(0, shaft, 0)
		var c0 = Color(0.45, 0.6, 1.0, 0.06)
		var c1 = Color(0.45, 0.6, 1.0, 0.0)
		for sx in [-1.0, 0.0, 1.0]:
			lamps.quad("shaft", p + r * sx + up + o, p + r * sx - up + o, p + r * sx * 1.25 - up + far, p + r * sx * 1.25 + up + far, b.x, c0, c0, c1, c1)
		lamps.quad("shaft", p - r + up + o, p + r + up + o, p + r * 1.25 + up + far, p - r * 1.25 + up + far, Vector3.UP, c0, c0, c1, c1)
		var lo = p - r - up + far * 0.75
		var hi = p + r + up + b.z * 0.4
		fx_motes.append(AABB(Vector3(minf(lo.x, hi.x), minf(lo.y, hi.y), minf(lo.z, hi.z)), Vector3(absf(hi.x - lo.x), absf(hi.y - lo.y), absf(hi.z - lo.z))))


## A bedsheet ghost (decoration only).
func ghost(at: Vector3, yaw: float, s := 1.0, col := BONE) -> void:
	var b = Basis(Vector3.UP, yaw)
	kit.kind = Kit.K_FABRIC
	kit.cyl("matte2", at, at + Vector3(0, 1.15 * s, 0), 0.5 * s, col.darkened(0.12), 10, false, 0.3 * s, col)
	kit.sphere("matte", at + Vector3(0, 1.15 * s, 0), 0.3 * s, col, 10, 5, Vector3.ONE, true)
	kit.kind = Kit.K_PAINT
	for sx in [-1.0, 1.0]:
		kit.sphere("matte", at + Vector3(0, 1.2 * s, 0) + b.z * 0.26 * s + b.x * sx * 0.11 * s, 0.055 * s, SOOT, 6, 3, Vector3(1, 1.5, 1))
	kit.sphere("matte", at + Vector3(0, 1.02 * s, 0) + b.z * 0.3 * s, 0.05 * s, SOOT, 6, 3, Vector3(1.2, 1.6, 1))


## A cobweb across a corner: `at` is the corner, a and b the two threads' ends.
func cobweb(at: Vector3, a: Vector3, b: Vector3) -> void:
	kit.kind = Kit.K_NET
	var n = (a - at).cross(b - at).normalized()
	kit._tri("net", at, a, b, n, n, n, Color(0.92, 0.92, 0.95), Color(0.92, 0.92, 0.95), Color(0.92, 0.92, 0.95))


## A ring of candles hung on chains.
func chandelier(c: Vector3, R: float, top: float, solid_it := true) -> void:
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	kit.kind = Kit.K_STEEL
	kit.torus("matte", c, flat, R, 0.07, BRASS, 20, 5)
	kit.torus("matte", c + Vector3(0, 0.55, 0), flat, R * 0.55, 0.05, BRASS, 16, 5)
	kit.cyl("matte", c + Vector3(0, -0.3, 0), c + Vector3(0, 0.9, 0), 0.09, BRASS.darkened(0.2), 8)
	kit.sphere("matte", c + Vector3(0, -0.35, 0), 0.18, BRASS, 8, 4)
	for i in 4:
		var a = i * TAU / 4.0 + 0.4
		kit.cyl("matte", c + Vector3(cos(a) * R, 0, sin(a) * R), c + Vector3(0, 0.9, 0), 0.02, BRASS.darkened(0.3), 4, false)
	kit.cyl("matte", c + Vector3(0, 0.9, 0), Vector3(c.x, top, c.z), 0.03, BRASS.darkened(0.3), 5, false)
	for ring in [[R, 10, 0.0], [R * 0.55, 6, 0.55]]:
		for i in int(ring[1]):
			var a = i * TAU / float(ring[1])
			var p = c + Vector3(cos(a) * float(ring[0]), float(ring[2]) + 0.07, sin(a) * float(ring[0]))
			kit.kind = Kit.K_PAINT
			kit.cyl("matte", p, p + Vector3(0, 0.22, 0), 0.028, BONE, 5)
			lamps.sphere("flame", p + Vector3(0, 0.3, 0), 0.06, FLAME, 6, 3, Vector3(0.75, 1.5, 0.75))
	glow(c + Vector3(0, -0.4, 0), WARM, 1.35, 3.6, 13.0)
	for i in 3:
		var a = i * TAU / 3.0 + 1.1
		cobweb(c + Vector3(0, 0.9, 0), c + Vector3(cos(a) * R, 0.05, sin(a) * R), c + Vector3(cos(a + 0.9) * R, 0.05, sin(a + 0.9) * R))
	if solid_it:
		collide(c + Vector3(0, 0.3, 0), Vector3(R * 2.0 + 0.2, 1.4, R * 2.0 + 0.2))
		collide(Vector3(c.x, (c.y + 0.9 + top) * 0.5, c.z), Vector3(0.1, top - c.y - 0.9, 0.1), Basis.IDENTITY, false, true)


## A rug on the floor.
func rug(x0: float, x1: float, z0: float, z1: float, y: float, col: Color) -> void:
	kit.kind = Kit.K_RUG
	kit.quad("matte", Vector3(x0, y + 0.02, z0), Vector3(x1, y + 0.02, z0), Vector3(x1, y + 0.02, z1), Vector3(x0, y + 0.02, z1), Vector3.UP, col)
	kit.kind = Kit.K_FABRIC
	for e in [[x0, x0 + 0.12, z0, z1], [x1 - 0.12, x1, z0, z1], [x0, x1, z0, z0 + 0.12], [x0, x1, z1 - 0.12, z1]]:
		kit.quad("matte", Vector3(e[0], y + 0.024, e[2]), Vector3(e[1], y + 0.024, e[2]), Vector3(e[1], y + 0.024, e[3]), Vector3(e[0], y + 0.024, e[3]), Vector3.UP, BRASS.darkened(0.25))


## A carved pumpkin with a candle inside.
func pumpkin(at: Vector3, r: float, yaw: float) -> void:
	var b = Basis(Vector3.UP, yaw)
	kit.kind = Kit.K_PAINT
	kit.sphere("matte", at + Vector3(0, r * 0.8, 0), r, Color("#e07a1f"), 10, 5, Vector3(1.0, 0.8, 1.0), false, Color("#c9661a"))
	kit.cyl("matte", at + Vector3(0, r * 1.55, 0), at + Vector3(0.03, r * 1.85, 0), r * 0.1, Color("#4f6b2a"), 5)
	for sx in [-1.0, 1.0]:
		lamps.sphere("flame", at + Vector3(0, r * 0.95, 0) + b.z * r * 0.9 + b.x * sx * r * 0.35, r * 0.14, FLAME, 4, 2)
	lamps.box("flame", at + Vector3(0, r * 0.55, 0) + b.z * r * 0.93, Vector3(r * 0.7, r * 0.12, 0.03), FLAME, b, 1.0)
	glow(at + Vector3(0, r, 0) + b.z * r * 1.6, Color(1.0, 0.5, 0.1), 0.9, 0.7, 3.2)


# --- The house ------------------------------------------------------------------------

func _shell() -> void:
	collide(Vector3(0, -0.5, 0), Vector3(MX * 2 + 2, 1, MZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(0, C3 + 0.5, 0), Vector3(MX * 2 + 2, 1, MZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(-MX - 0.5, C3 * 0.5, 0), Vector3(1, C3, MZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(MX + 0.5, C3 * 0.5, 0), Vector3(1, C3, MZ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(0, C3 * 0.5, -MZ - 0.5), Vector3(MX * 2 + 2, C3, 1), Basis.IDENTITY, false)
	collide(Vector3(0, C3 * 0.5, MZ + 0.5), Vector3(MX * 2 + 2, C3, 1), Basis.IDENTITY, false)


func _slabs() -> void:
	kit.kind = Kit.K_WOOD
	kit.param = 0.0
	for sl in [[C0, F1, slab1], [C1, F2, slab2], [C2, F3, slab3]]:
		var y0: float = sl[0]
		var y1: float = sl[1]
		for r in rects_minus(-MX, MX, -MZ, MZ, sl[2]):
			var c = Vector3((r[0] + r[1]) * 0.5, (y0 + y1) * 0.5, (r[2] + r[3]) * 0.5)
			var s = Vector3(r[1] - r[0], y1 - y0, r[3] - r[2])
			collide(c, s)
			kit.box("matte", c, s - Vector3(0, 0.04, 0), WOOD_D, Basis.IDENTITY, 1.0)


func _rooms() -> void:
	var boards = [Color("#6b4a30"), Kit.K_BOARDS]
	var chequer = [Color("#d9d2c0"), Kit.K_TILES]
	var flag = [Color("#6f6c68"), Kit.K_STONE]
	var ceil = PLASTER
	# Cellar.
	room("Wine cellar", 0, -30, 0, -20, 0, F0, C0, SK.wine, flag, Color("#5a5458"), [], slab1, Kit.K_STONE)
	room("Boiler room", 0, 0, 30, -20, 0, F0, C0, SK.boiler, [Color("#5c5550"), Kit.K_STONE], Color("#59463c"), [], slab1, Kit.K_STONE)
	room("The vaults", 0, -30, 30, 0, 20, F0, C0, SK.vault, [Color("#59606a"), Kit.K_STONE], Color("#4c5560"), [], slab1, Kit.K_STONE)
	# Ground floor.
	room("Kitchen", 1, -30, -12, -20, -10, F1, C1, SK.kitchen, [Color("#e6dfc8"), Kit.K_TILES], ceil, slab1, slab2)
	room("Dining room", 1, -12, 10, -18, -10, F1, C1, SK.dining, boards, ceil, slab1, slab2)
	room("Crawlspace", 1, -12, 10, -20, -18, F1, C1, SK.crawl, [Color("#4a4038"), Kit.K_BOARDS], Color("#3c342e"), slab1, slab2)
	room("Conservatory", 1, 10, 30, -20, -10, F1, C2, SK.cons, [Color("#b56f47"), Kit.K_TILES], Color("#2a3a3e"), slab1, slab3, Kit.K_STEEL)
	room("Long gallery", 1, -30, 30, -10, -6, F1, C1, SK.hallway, boards, ceil, slab1, slab2)
	room("Library", 1, -30, -8, -6, 8, F1, C1, SK.library, [Color("#5a3d28"), Kit.K_BOARDS], ceil, slab1, slab2)
	room("Billiard room", 1, -30, -8, 8, 20, F1, C1, SK.billiard, boards, ceil, slab1, slab2)
	room("Grand hall", 1, -8, 8, -6, 20, F1, C2, SK.hall, chequer, ceil, slab1, slab3)
	room("Ballroom", 1, 8, 30, -6, 20, F1, C2, SK.ballroom, [Color("#c59a58"), Kit.K_BOARDS], ceil, slab1, slab3)
	# First floor.
	room("Master bedroom", 2, -30, -12, -20, -10, F2, C2, SK.master, boards, ceil, slab2, slab3)
	room("Nursery", 2, -12, 10, -20, -10, F2, C2, SK.nursery, [Color("#8a6a48"), Kit.K_BOARDS], ceil, slab2, slab3)
	room("Upper gallery", 2, -30, 30, -10, -6, F2, C2, SK.uphall, boards, ceil, slab2, slab3)
	room("Study", 2, -30, -8, -6, 8, F2, C2, SK.study, boards, ceil, slab2, slab3)
	room("Bathroom", 2, -30, -8, 8, 20, F2, C2, SK.bath, [Color("#cfe4e6"), Kit.K_TILES], ceil, slab2, slab3)
	# The balconies round the grand hall and across the end of the ballroom (floor and underside).
	area(-8, 8, -6, 20, F2 + 0.012, true, boards[0], boards[1], slab2)
	area(-8, 8, -6, 20, C1 - 0.012, false, ceil, Kit.K_COFFER, slab2)
	area(8, 30, -6, 20, F2 + 0.012, true, boards[0], boards[1], slab2)
	area(8, 30, -6, 20, C1 - 0.012, false, ceil, Kit.K_COFFER, slab2)
	rooms.append(["Hall balcony", 2, Vector3(0, F2, 7)])
	rooms.append(["Minstrels' balcony", 2, Vector3(19, F2, -4)])
	# Attic: bare boards under the roof.
	room("Attic", 3, -30, 30, -20, 20, F3, C3, SK.attic, [Color("#7a6248"), Kit.K_BOARDS], Color("#3f2c1e"), slab3, [], Kit.K_WOOD)


func _walls() -> void:
	var D = 3.0       # door height
	var A = 3.4       # arch height
	# --- Cellar.
	wall("z", 0.0, -30, 0, F0, C0, F0, SK.wine, SK.vault, [[-21, 2, 2.8, 0, true, "THE VAULTS", "WINE CELLAR"], [-7, 2, 2.8, 0, true, "THE VAULTS", "WINE CELLAR"]])
	wall("z", 0.0, 0, 30, F0, C0, F0, SK.boiler, SK.vault, [[13, 2, 2.8, 0, true, "THE VAULTS", "BOILER ROOM"], [23, 2, 2.8, 0, true, "THE VAULTS", "BOILER ROOM"]])
	wall("x", 0.0, -20, 0, F0, C0, F0, SK.wine, SK.boiler, [[-11, 2, 2.4, 0.4, false], [-3, 2, 2.8, 0, true, "BOILER ROOM", "WINE CELLAR"]])
	# --- Ground floor (walls reach down into the slab so nothing shows under them).
	var b1 = C0
	wall("z", -10.0, -30, -12, b1, C1, F1, SK.kitchen, SK.hallway, [[-19, 2, D, 0, true, "LONG GALLERY", "KITCHEN"]])
	wall("z", -10.0, -12, 10, b1, C1, F1, SK.dining, SK.hallway, [[-7, 2, D, 0, true, "LONG GALLERY", "DINING ROOM"], [5, 2, D, 0, true, "LONG GALLERY", "DINING ROOM"]])
	wall("z", -10.0, 10, 30, b1, C1, F1, SK.cons, SK.hallway, [[19, 3, A, 0, true, "LONG GALLERY", "CONSERVATORY"]])
	wall("z", -6.0, -30, -8, b1, C1, F1, SK.hallway, SK.library, [[-19, 2, D, 0, true, "LIBRARY", "LONG GALLERY"]])
	wall("z", -6.0, -8, 8, b1, C1, F1, SK.hallway, SK.hall, [[-5, 3, A, 0, true, "GRAND HALL", "LONG GALLERY"], [5, 3, A, 0, true, "GRAND HALL", "LONG GALLERY"]])
	wall("z", -6.0, 8, 30, b1, C1, F1, SK.hallway, SK.ballroom, [[19, 3, A, 0, true, "BALLROOM", "LONG GALLERY"]])
	wall("x", -8.0, -6, 8, b1, C1, F1, SK.library, SK.hall, [[1, 2, D, 0, true, "GRAND HALL", "LIBRARY"]])
	wall("x", -8.0, 8, 20, b1, C1, F1, SK.billiard, SK.hall, [[13, 2, D, 0, true, "GRAND HALL", "BILLIARD ROOM"]])
	wall("x", 8.0, -6, 20, b1, C1, F1, SK.hall, SK.ballroom, [[1, 3, A, 0, true, "BALLROOM", "GRAND HALL"], [13, 3, A, 0, true, "BALLROOM", "GRAND HALL"]])
	wall("z", 8.0, -30, -8, b1, C1, F1, SK.library, SK.billiard, [[-25, 2, D, 0, false], [-13, 2, D, 0, true, "BILLIARD ROOM", "LIBRARY"]])
	wall("x", -12.0, -20, -10, b1, C1, F1, SK.kitchen, SK.dining, [[-19, 2, 2.6, 0, false], [-13, 2, D, 0, true, "DINING ROOM", "KITCHEN"]])
	wall("x", 10.0, -20, -10, b1, C1, F1, SK.dining, SK.cons, [[-19, 2, 2.6, 0, false], [-13, 2, D, 0, true, "CONSERVATORY", "DINING ROOM"]])
	wall("z", -18.0, -12, 10, b1, C1, F1, SK.crawl, SK.dining, [[-1, 2, 2.6, 0.6, false]])
	# --- First floor.
	var b2 = C1
	wall("z", -10.0, -30, -12, b2, C2, F2, SK.master, SK.uphall, [[-19, 2, D, 0, true, "UPPER GALLERY", "MASTER BEDROOM"]])
	wall("z", -10.0, -12, 10, b2, C2, F2, SK.nursery, SK.uphall, [[-1, 2, D, 0, true, "UPPER GALLERY", "NURSERY"]])
	wall("z", -10.0, 10, 30, b2, C2, F2, SK.cons, SK.uphall, [[19, 3, 2.6, 0, true, "", "CONSERVATORY"]])
	wall("z", -6.0, -30, -8, b2, C2, F2, SK.uphall, SK.study, [[-19, 2, D, 0, true, "STUDY", "UPPER GALLERY"]])
	wall("z", -6.0, -8, 8, b2, C2, F2, SK.uphall, SK.hall, [[-5, 3, D, 0, true, "GRAND HALL", "UPPER GALLERY"], [5, 3, D, 0, true, "GRAND HALL", "UPPER GALLERY"]])
	wall("z", -6.0, 8, 30, b2, C2, F2, SK.uphall, SK.ballroom, [[19, 3, D, 0, true, "BALLROOM", "UPPER GALLERY"]])
	wall("x", -8.0, -6, 8, b2, C2, F2, SK.study, SK.hall, [[1, 2, D, 0, true, "GRAND HALL", "STUDY"]])
	wall("x", -8.0, 8, 20, b2, C2, F2, SK.bath, SK.hall, [[13, 2, D, 0, true, "GRAND HALL", "BATHROOM"]])
	wall("x", 8.0, -6, 20, b2, C2, F2, SK.hall, SK.ballroom, [[1, 3, 2.6, 0, true], [13, 3, 2.6, 0, true]])
	wall("z", 8.0, -30, -8, b2, C2, F2, SK.study, SK.bath, [[-19, 2, D, 0, true, "BATHROOM", "STUDY"]])
	wall("x", -12.0, -20, -10, b2, C2, F2, SK.master, SK.nursery, [[-15, 2, D, 0, true, "NURSERY", "MASTER BEDROOM"]])
	wall("x", 10.0, -20, -10, b2, C2, F2, SK.nursery, SK.cons, [[-15, 2, 2.8, 0.8, false]])
	# --- Attic: two board partitions, each with two wide gaps.
	for x in [-10.0, 10.0]:
		wall("x", x, -20, 20, C2, C3, F3, SK.attic, SK.attic, [[-10, 4, 3.2, 0, false], [10, 4, 3.2, 0, false]])


## The three shafts: thin brick walls round a 2 m well, with an opening on each floor they serve.
func _shafts() -> void:
	var sc: Color = SK.shaft[0]
	var bk = Kit.K_BRICK
	# Dumbwaiter (north-west corner): hatches in the wine cellar, the kitchen and the master bedroom.
	fb(-28.1, -27.9, F0, C2, -20, -18, sc, bk)
	for seg in [[F0, 0.6], [2.0, F1 + 0.6], [F1 + 2.0, F2 + 0.6], [F2 + 2.0, C2]]:
		fb(-30, -27.9, seg[0], seg[1], -18.1, -17.9, sc, bk)
	# Laundry chute (south-west corner): a hatch in the bathroom, and out at the bottom in the vaults.
	fb(-28.1, -27.9, F0, C2, 18, 20, sc, bk)
	for seg in [[F0, 0.6], [2.0, F2 + 0.6], [F2 + 2.0, C2]]:
		fb(-30, -27.9, seg[0], seg[1], 17.9, 18.1, sc, bk)
	# The chimney (west wall): fireplaces in the library, the study and the attic.
	var st = Color("#77706a")
	fb(-30, -28, F1, C3, -0.1, 0.1, st, Kit.K_STONE)
	fb(-30, -28, F1, C3, 1.9, 2.1, st, Kit.K_STONE)
	for seg in [[F1 + 2.0, F2], [F2 + 2.0, F3], [F3 + 2.0, C3]]:
		fb(-28.1, -27.9, seg[0], seg[1], -0.1, 2.1, st, Kit.K_STONE)
	# Soot inside, a mantel shelf and a glow of embers at each fireplace.
	kit.kind = Kit.K_PAINT
	for fy in [F1, F2, F3]:
		vb(-27.9, -27.55, fy + 2.0, fy + 2.16, -0.4, 2.4, WOOD_D, Kit.K_WOOD)
		lamps.box("flame", Vector3(-29.0, fy + 0.06, 1.0), Vector3(1.2, 0.1, 1.2), Color(0.9, 0.3, 0.08), Basis.IDENTITY, 1.0)
		for i in 3:
			kit.kind = Kit.K_WOOD
			kit.cyl("matte", Vector3(-29.5, fy + 0.16, 0.5 + i * 0.5), Vector3(-28.5, fy + 0.2, 0.6 + i * 0.4), 0.09, SOOT.lightened(0.1), 6)
	kit.kind = Kit.K_BRICK
	kit.quad("matte", Vector3(-MX + 0.01, F1, 0.1), Vector3(-MX + 0.01, F1, 1.9), Vector3(-MX + 0.01, C3, 1.9), Vector3(-MX + 0.01, C3, 0.1), Vector3(1, 0, 0), SOOT.lightened(0.08))
	# Ladders up the two towers (drawn only: the wells are clear from cellar to attic).
	kit.kind = Kit.K_WOOD
	for sx in [-1.0, 1.0]:
		var x = sx * (MX - 0.08)
		for sz in [-8.4, -7.6]:
			kit.box("matte", Vector3(x, C3 * 0.5, sz), Vector3(0.07, C3, 0.07), WOOD_M, Basis.IDENTITY, 1.0)
		for i in 38:
			kit.box("matte", Vector3(x, 0.4 + i * 0.41, -8.0), Vector3(0.05, 0.05, 0.8), WOOD_L, Basis.IDENTITY, 1.0)
		plate("WEST TOWER" if sx < 0.0 else "EAST TOWER", Vector3(sx * (MX - 0.03), F1 + 3.4, -8.0), -PI * 0.5 * sx, 2.4, 0.4)
		plate("WEST TOWER" if sx < 0.0 else "EAST TOWER", Vector3(sx * (MX - 0.03), F2 + 3.0, -8.0), -PI * 0.5 * sx, 2.4, 0.4)
		for y in [F1 + 2.4, F2 + 2.2, F3 + 1.9]:
			window("W" if sx < 0.0 else "E", -8.0, y, 1.2, 1.4)


func _grand_hall() -> void:
	# The staircase: five great steps up to the north balcony, red carpet down the middle.
	for i in 5:
		var top = F1 + 0.96 * (i + 1)
		fb(-2, 2, F1, top, 4.0 - 2.0 * i, 6.0 - 2.0 * i, WOOD_M, Kit.K_WOOD)
		kit.kind = Kit.K_RUG
		kit.quad("matte", Vector3(-1.2, top + 0.015, 4.0 - 2.0 * i), Vector3(1.2, top + 0.015, 4.0 - 2.0 * i), Vector3(1.2, top + 0.015, 6.0 - 2.0 * i), Vector3(-1.2, top + 0.015, 6.0 - 2.0 * i), Vector3.UP, Color("#8f1f2a"))
		kit.kind = Kit.K_FABRIC
		kit.quad("matte", Vector3(-1.2, top - 0.96, 6.0 - 2.0 * i + 0.012), Vector3(1.2, top - 0.96, 6.0 - 2.0 * i + 0.012), Vector3(1.2, top, 6.0 - 2.0 * i + 0.012), Vector3(-1.2, top, 6.0 - 2.0 * i + 0.012), Vector3(0, 0, 1), Color("#7a1a24"))
		kit.kind = Kit.K_STEEL
		kit.box("matte", Vector3(0, top - 0.02, 6.0 - 2.0 * i + 0.03), Vector3(4.04, 0.05, 0.06), BRASS, Basis.IDENTITY, 1.0)
	# A suit of armour on a plinth each side of the foot of the stairs (the solid box is the plinth and the suit together).
	for sx in [-1.0, 1.0]:
		fbc(sx * 2.5 - 0.5, sx * 2.5 + 0.5, F1, F1 + 2.4, 6.0, 7.0)
		_armour(Vector3(sx * 2.5, F1, 6.5), sx, Color("#9c1f28") if sx < 0.0 else Color("#24408a"))
	# Balcony parapets: solid, a little under a metre.
	var pc = WOOD_D.lightened(0.08)
	fb(-6.1, -5.9, F2, F2 + 0.9, -4, 18, pc)
	fb(5.9, 6.1, F2, F2 + 0.9, -4, 18, pc)
	fb(-6.1, 6.1, F2, F2 + 0.9, 17.9, 18.1, pc)
	fb(-6.1, -2, F2, F2 + 0.9, -4.1, -3.9, pc)
	fb(2, 6.1, F2, F2 + 0.9, -4.1, -3.9, pc)
	kit.kind = Kit.K_STEEL
	for r in [[-6.0, -6.0, -4.0, 18.0], [6.0, 6.0, -4.0, 18.0], [-6.0, 6.0, 18.0, 18.0]]:
		kit.box("matte", Vector3((r[0] + r[1]) * 0.5, F2 + 0.93, (r[2] + r[3]) * 0.5), Vector3(maxf(r[1] - r[0], 0.0) + 0.3, 0.07, maxf(r[3] - r[2], 0.0) + 0.3), BRASS, Basis.IDENTITY, 1.0)
	# The grandfather clock against the west wall (stopped at midnight, of course).
	fb(-7.8, -6.8, F1, F1 + 3.6, 5.4, 6.6, WOOD_D.lightened(0.05))
	kit.kind = Kit.K_PAINT
	kit.cyl("matte", Vector3(-6.8, F1 + 3.0, 6.0), Vector3(-6.76, F1 + 3.0, 6.0), 0.42, BONE, 18)
	kit.box("matte", Vector3(-6.75, F1 + 3.16, 6.0), Vector3(0.012, 0.32, 0.03), SOOT, Basis.IDENTITY, 1.0)
	kit.box("matte", Vector3(-6.745, F1 + 3.12, 6.0), Vector3(0.012, 0.24, 0.045), SOOT, Basis.IDENTITY, 1.0)
	lamps.cyl("glow_dim", Vector3(-6.79, F1 + 1.5, 6.0), Vector3(-6.78, F1 + 1.5, 6.0), 0.2, BRASS, 12)
	kit.cyl("matte", Vector3(-6.79, F1 + 1.6, 6.0), Vector3(-6.79, F1 + 2.5, 6.0), 0.015, BRASS, 4, false)
	chandelier(Vector3(0, 10.3, 9), 1.2, C2)
	rug(-3, 3, 8, 17, F1, Color("#8f1f2a"))
	# The front door (the way out) with the club's scoreboard chalked up above it.
	var e = Vector3(0, F1, MZ)
	vb(-1.3, 1.3, F1, F1 + 3.0, MZ - 0.1, MZ, Color("#3a2416"), Kit.K_WOOD)
	vb(-0.03, 0.03, F1, F1 + 3.0, MZ - 0.13, MZ - 0.1, SOOT, Kit.K_PAINT)
	for sx in [-1.0, 1.0]:
		vb(sx * 1.45 - 0.14, sx * 1.45 + 0.14, F1, F1 + 3.2, MZ - 0.18, MZ, WOOD_D, Kit.K_WOOD)
		kit.sphere("matte", e + Vector3(sx * 0.2, 1.4, -0.16), 0.07, BRASS, 6, 3)
	vb(-1.6, 1.6, F1 + 3.06, F1 + 3.3, MZ - 0.18, MZ, WOOD_D, Kit.K_WOOD)
	lamps.box("glow_dim", e + Vector3(0, 3.6, -0.07), Vector3(1.0, 0.36, 0.06), Color(0.2, 0.9, 0.4), Basis.IDENTITY, 1.0)
	var ex = label("EXIT", e + Vector3(0, 3.6, -0.11), PI, 0.0045, Color(0.02, 0.15, 0.05), 64)
	ex.double_sided = false
	kit.kind = Kit.K_WOOD
	kit.box("matte", Vector3(0, 10.6, MZ - 0.06), Vector3(7.6, 2.8, 0.12), WOOD_D, Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_PAINT
	kit.box("matte", Vector3(0, 10.6, MZ - 0.13), Vector3(7.2, 2.4, 0.02), Color("#1d2622"), Basis.IDENTITY, 1.0)
	var ttl = label("WHOOP CLUB DOGFIGHTS", Vector3(0, 11.35, MZ - 0.15), PI, 0.008, Color(1.0, 0.85, 0.35), 48)
	ttl.double_sided = false
	score_label = label("", Vector3(0, 10.55, MZ - 0.15), PI, 0.011, Color(0.95, 0.95, 0.9), 64)
	clock_label = label("", Vector3(0, 9.8, MZ - 0.15), PI, 0.008, Color(0.6, 1.0, 0.7), 48)
	plate("CREAKY MANOR", Vector3(0, C2 - 0.75, -5.78), 0.0, 5.0, 0.8, Color(1.0, 0.9, 0.6), Color("#2a1c12"), 40.0)
	# The cellar hatch in the south-west corner: a brass-bound rim.
	kit.kind = Kit.K_STEEL
	for r in [[-8.0, -4.0, 16.0, 16.0], [-4.0, -4.0, 16.0, 20.0]]:
		kit.box("matte", Vector3((r[0] + r[1]) * 0.5, F1 + 0.03, (r[2] + r[3]) * 0.5), Vector3(maxf(r[1] - r[0], 0.0) + 0.12, 0.06, maxf(r[3] - r[2], 0.0) + 0.12), BRASS.darkened(0.2), Basis.IDENTITY, 1.0)
	plate("CELLAR", Vector3(-7.78, F1 + 1.6, 18.0), PI * 0.5, 1.4, 0.36)
	# Family portraits up the walls, and ghosts looking over the parapet.
	portrait(Vector3(-7.78, F1 + 2.4, 9.5), PI * 0.5, 1.3, 1.7, Color("#3d2a2a"), Color("#6a2030"), 0.07)
	portrait(Vector3(7.78, F1 + 2.4, 7.0), -PI * 0.5, 1.3, 1.7, Color("#2a3340"), Color("#2c4a7a"), -0.05, true)
	portrait(Vector3(-7.78, F2 + 2.0, 7.0), PI * 0.5, 1.5, 1.9, Color("#33302a"), Color("#4a6a2a"))
	portrait(Vector3(7.78, F2 + 2.0, 7.0), -PI * 0.5, 1.5, 1.9, Color("#3a2a3a"), Color("#7a5a20"), 0.11)
	ghost(Vector3(-7.0, F2, 16.5), PI * 0.5, 1.1)
	ghost(Vector3(7.0, F2, -2.5), -PI * 0.5, 1.0)
	for z in [3.5, 10.5, 16.0]:
		for sx in [-1.0, 1.0]:
			sconce(Vector3(sx * 7.78, F1 + 2.5, z), -PI * 0.5 * sx)
			sconce(Vector3(sx * 7.78, F2 + 2.2, z), -PI * 0.5 * sx)
	window("S", -5.0, F1 + 2.6, 1.6, 2.6)
	window("S", 5.0, F1 + 2.6, 1.6, 2.6)
	window("S", -5.0, F2 + 2.0, 1.6, 2.2, 4.0)
	window("S", 5.0, F2 + 2.0, 1.6, 2.2, 4.0)


func _ballroom() -> void:
	var marble = Color("#d8d0c4")
	for p in [[14.0, 2.0], [14.0, 12.0], [24.0, 2.0], [24.0, 12.0]]:
		fb(p[0] - 0.4, p[0] + 0.4, F1, C2, p[1] - 0.4, p[1] + 0.4, marble, Kit.K_STONE)
		vb(p[0] - 0.55, p[0] + 0.55, F1, F1 + 0.3, p[1] - 0.55, p[1] + 0.55, marble.darkened(0.15), Kit.K_STONE)
		vb(p[0] - 0.55, p[0] + 0.55, C2 - 0.3, C2, p[1] - 0.55, p[1] + 0.55, marble.darkened(0.15), Kit.K_STONE)
	# The minstrels' balcony across the north end.
	fb(8.2, 30, F2, F2 + 0.9, -2.1, -1.9, WOOD_D.lightened(0.08))
	kit.kind = Kit.K_STEEL
	kit.box("matte", Vector3(19.1, F2 + 0.93, -2.0), Vector3(21.8, 0.07, 0.3), BRASS, Basis.IDENTITY, 1.0)
	chandelier(Vector3(19, 10.3, 9), 1.2, C2)
	# The band's stage, a grand piano, and tables under dust sheets.
	fb(26, 30, F1, F1 + 0.8, -1.8, 6, WOOD_M)
	fb(25, 28.5, F1, F1 + 1.3, 15, 18, Color("#17171a"), Kit.K_VINYL)
	vb(24.9, 28.6, F1 + 1.3, F1 + 1.38, 14.9, 18.1, Color("#101013"), Kit.K_VINYL)
	vb(25.0, 25.3, F1 + 1.0, F1 + 1.1, 15.3, 17.7, BONE, Kit.K_PAINT)
	for t in [[17.0, 18.0], [21.0, 0.0], [28.9, 9.0]]:
		fb(t[0] - 0.8, t[0] + 0.8, F1, F1 + 1.1, t[1] - 0.8, t[1] + 0.8, BONE.darkened(0.08), Kit.K_FABRIC)
		kit.kind = Kit.K_STEEL
		kit.cyl("matte", Vector3(t[0], F1 + 1.1, t[1]), Vector3(t[0], F1 + 1.45, t[1]), 0.05, BRASS, 6)
		lamps.sphere("flame", Vector3(t[0], F1 + 1.55, t[1]), 0.06, FLAME, 6, 3, Vector3(0.75, 1.5, 0.75))
	# Ghosts caught mid-waltz, and tall mirrors along the east wall.
	ghost(Vector3(18.0, F1, 6.0), 0.6, 1.2)
	ghost(Vector3(19.4, F1, 7.0), 3.7, 1.2)
	ghost(Vector3(27.5, F1 + 0.8, 2.0), -PI * 0.5, 1.0)
	for z in [0.0, 6.5, 12.0]:
		kit.kind = Kit.K_STEEL
		kit.box("matte", Vector3(MX - 0.04, F1 + 2.6, z), Vector3(0.06, 3.6, 2.2), BRASS, Basis.IDENTITY, 1.0)
		kit.kind = Kit.K_VINYL
		kit.box("matte", Vector3(MX - 0.08, F1 + 2.6, z), Vector3(0.04, 3.3, 1.9), Color("#8fa6b3"), Basis.IDENTITY, 0.7)
	for x in [11.0, 16.5, 21.5, 27.0]:
		window("S", x, F1 + 2.8, 1.8, 3.2)
		window("S", x, F2 + 2.0, 1.8, 2.2, 5.0)
	for z in [3.0, 9.5, 17.0]:
		sconce(Vector3(MX - 0.02, F2 + 2.0, z), -PI * 0.5)
		sconce(Vector3(8.22, F1 + 2.5, z + 4.0), PI * 0.5)
	rug(15.5, 22.5, 3.5, 11.0, F1, Color("#7a3050"))


func _library() -> void:
	var c: Color = SK.library[0]
	for x in [-24.0, -20.0, -16.0]:
		fb(x - 0.4, x + 0.4, F1, F1 + 3.4, -3, 5, c, Kit.K_BOOKS)
		vb(x - 0.48, x + 0.48, F1 + 3.4, F1 + 3.5, -3.08, 5.08, WOOD_D, Kit.K_WOOD)
	fb(-13.0, -10.6, F1, F1 + 1.0, 3.4, 4.8, WOOD_M)
	for z in [-2.0, 4.0]:
		fb(-27.0, -25.8, F1, F1 + 1.1, z - 0.6, z + 0.6, Color("#5a1f24"), Kit.K_VINYL)
		vb(-27.0, -26.7, F1 + 1.1, F1 + 1.7, z - 0.6, z + 0.6, Color("#5a1f24"), Kit.K_VINYL)
	# A reading lamp, a globe, and books left lying about.
	kit.kind = Kit.K_STEEL
	kit.cyl("matte", Vector3(-11.8, F1 + 1.0, 4.1), Vector3(-11.8, F1 + 1.5, 4.1), 0.03, BRASS, 5)
	lamps.sphere("flame", Vector3(-11.8, F1 + 1.6, 4.1), 0.16, Color(0.6, 1.0, 0.5), 8, 4, Vector3(1.3, 0.7, 1.3))
	kit.kind = Kit.K_PAINT
	kit.sphere("matte", Vector3(-9.4, F1 + 1.3, -4.6), 0.5, Color("#3f7f8f"), 12, 6, Vector3.ONE, false, Color("#7fa05a"))
	kit.cyl("matte", Vector3(-9.4, F1, -4.6), Vector3(-9.4, F1 + 0.8, -4.6), 0.06, WOOD_D, 6)
	for i in 5:
		kit.box("matte", Vector3(-12.6 + i * 0.3, F1 + 1.05 + (i % 2) * 0.06, 3.8 + (i % 3) * 0.3), Vector3(0.26, 0.07, 0.36), [Color("#7a2030"), Color("#2c4a7a"), Color("#3a6a3a")][i % 3], Basis(Vector3.UP, i * 0.5), 1.0)
	rug(-14.5, -9.0, -1.5, 6.5, F1, Color("#3f5f46"))
	ghost(Vector3(-22.0, F1, 6.6), 0.0, 0.9)
	sconce(Vector3(-27.88, F1 + 2.9, -1.2), PI * 0.5)
	sconce(Vector3(-27.88, F1 + 2.9, 3.2), PI * 0.5)
	plate("A - F", Vector3(-24.0, F1 + 3.1, -3.02), PI, 0.7, 0.3)
	plate("G - P", Vector3(-20.0, F1 + 3.1, -3.02), PI, 0.7, 0.3)
	plate("Q - Z", Vector3(-16.0, F1 + 3.1, -3.02), PI, 0.7, 0.3)
	window("W", -4.0, F1 + 2.6, 1.4, 2.6, 2.4)
	window("W", 5.5, F1 + 2.6, 1.4, 2.6)


func _billiard() -> void:
	fb(-21.5, -16.5, F1, F1 + 1.0, 12.6, 15.4, WOOD_D.lightened(0.05))
	kit.kind = Kit.K_FABRIC
	kit.box("matte", Vector3(-19.0, F1 + 1.02, 14.0), Vector3(4.6, 0.04, 2.4), Color("#1f7a45"), Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_VINYL
	var balls = [Color("#f2f2ea"), Color("#d8402f"), Color("#f5d12e"), Color("#2f6fd0"), Color("#17171a"), Color("#8a5fd6")]
	for i in balls.size():
		kit.sphere("matte", Vector3(-20.6 + i * 0.55, F1 + 1.1, 13.4 + (i * 7 % 5) * 0.3), 0.07, balls[i], 8, 4)
	fb(-29.99, -28.8, F1, F1 + 1.2, 9.4, 15.0, WOOD_M)
	for i in 5:
		kit.kind = Kit.K_VINYL
		kit.cyl("matte", Vector3(-29.4, F1 + 1.2, 10.0 + i * 1.1), Vector3(-29.4, F1 + 1.6, 10.0 + i * 1.1), 0.08, [Color("#3f6f3a"), Color("#7a3020"), Color("#c9a24a")][i % 3], 6, true, 0.03)
	fb(-14, -10, F1, F1 + 3.0, 19.2, 19.99, WOOD_D)
	kit.kind = Kit.K_STEEL
	for i in 4:
		kit.cyl("matte", Vector3(-13.4 + i * 0.95, F1 + 3.0, 19.6), Vector3(-13.4 + i * 0.95, F1 + 3.4, 19.6), 0.16, BRASS, 8, true, 0.07)
	fb(-27, -23, F1, F1 + 0.9, 16.6, 17.8, Color("#4a2f6a"), Kit.K_VINYL)
	vb(-27, -23, F1 + 0.9, F1 + 1.5, 17.5, 17.8, Color("#4a2f6a"), Kit.K_VINYL)
	rug(-23, -15, 11.2, 16.8, F1, Color("#1f4f3a"))
	# A moose that is rather surprised to be here.
	kit.kind = Kit.K_PAINT
	kit.sphere("matte", Vector3(-8.5, F1 + 2.9, 17.0), 0.4, Color("#6b4a30"), 8, 5, Vector3(1.5, 1.0, 0.9))
	for sz in [-1.0, 1.0]:
		kit.cyl("matte", Vector3(-8.6, F1 + 3.2, 17.0 + sz * 0.25), Vector3(-8.7, F1 + 3.9, 17.0 + sz * 0.9), 0.05, BONE, 5)
		kit.sphere("matte", Vector3(-8.95, F1 + 3.0, 17.0 + sz * 0.16), 0.05, Color(1, 1, 1), 6, 3)
	window("S", -24.0, F1 + 2.6, 1.6, 2.6)
	window("S", -17.0, F1 + 2.6, 1.6, 2.6)
	window("W", 16.0, F1 + 2.6, 1.4, 2.6)
	sconce(Vector3(-8.22, F1 + 2.6, 10.0), -PI * 0.5)
	sconce(Vector3(-20.0, F1 + 2.6, 8.22), 0.0)


func _kitchen() -> void:
	var steel = Color("#8f979c")
	fb(-22, -16, F1, F1 + 1.1, -16, -14, Color("#d9d2c0"), Kit.K_BLOCK)
	vb(-22.1, -15.9, F1 + 1.1, F1 + 1.18, -16.1, -13.9, WOOD_L, Kit.K_WOOD)
	fb(-20, -16, F1, F1 + 1.2, -19.99, -19.0, Color("#2a2a2e"), Kit.K_STEEL)
	fb(-20, -16, F1 + 2.6, C1, -19.99, -18.8, steel, Kit.K_STEEL)
	fb(-29.99, -29.0, F1, F1 + 1.1, -15.6, -10.6, Color("#d9d2c0"), Kit.K_BLOCK)
	fb(-13.4, -12.2, F1, F1 + 3.2, -17.6, -15.0, WOOD_M)
	# Pots on the range (one bubbling green), pans on a rail, a pumpkin on the island.
	kit.kind = Kit.K_STEEL
	for i in 3:
		kit.cyl("matte", Vector3(-19.2 + i * 1.2, F1 + 1.2, -19.5), Vector3(-19.2 + i * 1.2, F1 + 1.55, -19.5), 0.3, Color("#3a3d42"), 10)
	lamps.cyl("flame", Vector3(-18.0, F1 + 1.55, -19.5), Vector3(-18.0, F1 + 1.57, -19.5), 0.27, Color(0.4, 1.0, 0.3), 10)
	kit.cyl("matte", Vector3(-22, F1 + 3.2, -15), Vector3(-16, F1 + 3.2, -15), 0.03, steel, 5)
	for i in 6:
		kit.cyl("matte", Vector3(-21.5 + i, F1 + 3.2, -15), Vector3(-21.5 + i, F1 + 2.8, -15), 0.012, steel, 4, false)
		kit.cyl("matte", Vector3(-21.5 + i, F1 + 2.55, -15.02), Vector3(-21.5 + i, F1 + 2.55, -14.98), 0.24, Color("#b87333"), 10)
	pumpkin(Vector3(-17.0, F1 + 1.18, -15.0), 0.32, 2.2)
	plate("DUMBWAITER", Vector3(-29.0, F1 + 2.25, -17.87), 0.0, 1.5, 0.3)
	window("N", -24.5, F1 + 2.7, 1.6, 2.2)
	window("N", -14.5, F1 + 2.7, 1.6, 2.2)
	window("W", -13.0, F1 + 2.9, 1.4, 1.8)
	sconce(Vector3(-22.0, F1 + 2.6, -10.22), PI)
	sconce(Vector3(-12.22, F1 + 2.6, -11.3), -PI * 0.5)


func _dining() -> void:
	# The banquet table: a long top on two trestles, with room to fly underneath.
	fb(-7, 5, F1 + 1.2, F1 + 1.4, -15.2, -12.8, WOOD_M)
	fb(-6.6, -6.2, F1, F1 + 1.2, -15.0, -13.0, WOOD_D)
	fb(4.2, 4.6, F1, F1 + 1.2, -15.0, -13.0, WOOD_D)
	kit.kind = Kit.K_FABRIC
	kit.box("matte", Vector3(-1, F1 + 1.41, -14), Vector3(11.0, 0.02, 1.0), Color("#e9e4d6"), Basis.IDENTITY, 1.0)
	for i in 5:
		var x = -5.5 + i * 2.25
		kit.kind = Kit.K_STEEL
		kit.cyl("matte", Vector3(x, F1 + 1.42, -14), Vector3(x, F1 + 1.8, -14), 0.04, BRASS, 6, true, 0.02)
		for a in [-0.18, 0.0, 0.18]:
			kit.kind = Kit.K_PAINT
			kit.cyl("matte", Vector3(x + a, F1 + 1.8, -14), Vector3(x + a, F1 + 2.0, -14), 0.02, BONE, 5)
			lamps.sphere("flame", Vector3(x + a, F1 + 2.07, -14), 0.045, FLAME, 5, 3, Vector3(0.75, 1.5, 0.75))
		kit.kind = Kit.K_VINYL
		for sz in [-0.75, 0.75]:
			kit.cyl("matte", Vector3(x + 1.1, F1 + 1.4, -14 + sz), Vector3(x + 1.1, F1 + 1.43, -14 + sz), 0.2, BONE, 10)
	fb(-9.2, -8.0, F1, F1 + 2.2, -14.6, -13.4, Color("#5a1f24"), Kit.K_VINYL)
	fb(6.0, 7.2, F1, F1 + 2.2, -14.6, -13.4, Color("#5a1f24"), Kit.K_VINYL)
	fb(-11.8, -11.0, F1, F1 + 1.2, -17.0, -15.0, WOOD_D)
	fb(8.6, 9.8, F1, F1 + 3.0, -17.6, -15.0, WOOD_D)
	ghost(Vector3(-8.6, F1 + 1.0, -14.0), -PI * 0.5, 0.9)
	rug(-8, 6, -17.0, -11.0, F1, Color("#6a1f2a"))
	portrait(Vector3(-7.0, F1 + 2.6, -17.78), 0.0, 1.2, 1.5, Color("#33302a"), Color("#7a5a20"))
	portrait(Vector3(5.0, F1 + 2.6, -17.78), 0.0, 1.2, 1.5, Color("#2a3340"), Color("#6a2030"), -0.09, true)
	sconce(Vector3(-4.0, F1 + 2.6, -17.78), 0.0)
	sconce(Vector3(2.0, F1 + 2.6, -17.78), 0.0)
	sconce(Vector3(-1.0, F1 + 2.6, -10.22), PI)


func _conservatory() -> void:
	# A tree that has had the place to itself for years.
	var bark = Color("#5a4030")
	fb(14.5, 15.5, F1, F1 + 6.0, -15.5, -14.5, bark, Kit.K_WOOD)
	kit.kind = Kit.K_WOOD
	var top = Vector3(15, F1 + 6.0, -15)
	for br in [Vector3(3.2, 1.4, 1.0), Vector3(-2.2, 1.8, -2.0), Vector3(1.0, 2.0, -3.0), Vector3(2.4, 1.0, 3.2)]:
		kit.cyl("matte", top - Vector3(0, 1.0, 0), top + br, 0.22, bark, 6, true, 0.07)
		kit.kind = Kit.K_FOAM
		kit.sphere("matte", top + br, 1.25, Color("#3f7a3a"), 8, 5, Vector3(1.2, 0.8, 1.2), false, Color("#356a35"))
		kit.kind = Kit.K_WOOD
	kit.kind = Kit.K_FOAM
	kit.sphere("matte", top + Vector3(0, 1.2, 0), 1.5, Color("#47853f"), 8, 5, Vector3(1.2, 0.8, 1.2), false, Color("#3a7038"))
	# Planting beds and a dry fountain.
	fb(16, 24, F1, F1 + 1.0, -19.99, -19.0, Color("#8a7a6a"), Kit.K_STONE)
	fb(26, 29.99, F1, F1 + 1.0, -13, -11, Color("#8a7a6a"), Kit.K_STONE)
	for i in 7:
		kit.kind = Kit.K_FOAM
		kit.sphere("matte", Vector3(16.6 + i * 1.15, F1 + 1.35, -19.5), 0.5, [Color("#3f7a3a"), Color("#5a8f3a"), Color("#2f6a4a")][i % 3], 7, 4, Vector3(1, 1.2, 1))
		if i % 2 == 0:
			kit.kind = Kit.K_PAINT
			kit.sphere("matte", Vector3(16.6 + i * 1.15, F1 + 1.95, -19.4), 0.16, [Color("#d85fa8"), Color("#f5d12e"), Color("#b060e0")][(i / 2) % 3], 6, 3)
	pumpkin(Vector3(27.0, F1 + 1.0, -12.0), 0.4, -2.0)
	pumpkin(Vector3(28.4, F1 + 1.0, -12.2), 0.28, -2.4)
	fb(24.2, 25.8, F1, F1 + 1.2, -15.8, -14.2, Color("#9a958a"), Kit.K_STONE)
	kit.kind = Kit.K_STONE
	kit.cyl("matte", Vector3(25, F1 + 1.2, -15), Vector3(25, F1 + 2.2, -15), 0.16, Color("#9a958a"), 8)
	kit.sphere("matte", Vector3(25, F1 + 2.4, -15), 0.3, Color("#9a958a"), 8, 4)
	# The glass: tall panes with the moon behind them, and the roof lights.
	for x in [12.5, 16.0, 19.5, 23.0, 26.5]:
		window("N", x, F1 + 4.6, 2.6, 6.4, 3.0 if int(x) % 2 == 0 else 0.0)
	window("E", -17.5, F1 + 4.6, 2.6, 6.4)
	window("E", -13.0, F1 + 4.6, 2.6, 6.4)
	for x in [15.0, 20.0, 25.0]:
		lamps.quad("glow_dim", Vector3(x - 1.6, C2 - 0.03, -18.5), Vector3(x + 1.6, C2 - 0.03, -18.5), Vector3(x + 1.6, C2 - 0.03, -11.5), Vector3(x - 1.6, C2 - 0.03, -11.5), Vector3.DOWN, Color(0.18, 0.24, 0.46))
	# The trapdoor down to the boiler room.
	kit.kind = Kit.K_STEEL
	for r in [[20.0, 22.0, -16.0, -16.0], [20.0, 22.0, -14.0, -14.0], [20.0, 20.0, -16.0, -14.0], [22.0, 22.0, -16.0, -14.0]]:
		kit.box("matte", Vector3((r[0] + r[1]) * 0.5, F1 + 0.03, (r[2] + r[3]) * 0.5), Vector3(maxf(r[1] - r[0], 0.0) + 0.1, 0.06, maxf(r[3] - r[2], 0.0) + 0.1), BRASS.darkened(0.2), Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_WOOD
	kit.box("matte", Vector3(22.9, F1 + 0.75, -15.0), Vector3(0.1, 2.0, 2.0), WOOD_M, Basis(Vector3(0, 0, 1), -0.5), 1.0)
	ghost(Vector3(12.0, F1, -11.6), 2.4, 1.0)


func _hallways() -> void:
	var stone = Color("#9a958a")
	# Long gallery (ground): busts on pedestals to duck behind, down a 52 m sight line.
	for x in [-13.0, -1.0, 11.0]:
		fb(x - 0.4, x + 0.4, F1, F1 + 1.9, -9.8, -9.0, stone, Kit.K_STONE)
		kit.kind = Kit.K_STONE
		kit.sphere("matte", Vector3(x, F1 + 2.25, -9.4), 0.33, BONE.darkened(0.1), 8, 5, Vector3(1, 1.2, 1))
	for x in [-23.0, 1.0, 23.0]:
		fb(x - 0.4, x + 0.4, F1, F1 + 1.9, -7.0, -6.2, stone, Kit.K_STONE)
		kit.kind = Kit.K_STONE
		kit.sphere("matte", Vector3(x, F1 + 2.25, -6.6), 0.33, BONE.darkened(0.1), 8, 5, Vector3(1, 1.2, 1))
	fb(13, 16, F1, F1 + 2.6, -6.9, -6.2, WOOD_D)
	rug(-25, 25, -8.9, -7.1, F1, Color("#8f1f2a"))
	for x in [-16.0, -10.0, 8.0, 14.0, 24.0]:
		sconce(Vector3(x, F1 + 2.7, -9.78), 0.0)
	for x in [-22.0, -12.0, 0.0, 12.0, 22.0]:
		sconce(Vector3(x, F1 + 2.7, -6.22), PI)
	portrait(Vector3(-3.0, F1 + 2.4, -9.78), 0.0, 1.0, 1.3, Color("#3d2a2a"), Color("#2c4a7a"))
	portrait(Vector3(1.0, F1 + 2.4, -9.78), 0.0, 1.0, 1.3, Color("#2a3340"), Color("#4a6a2a"), 0.13)
	portrait(Vector3(-15.0, F1 + 2.4, -6.22), PI, 1.0, 1.3, Color("#33302a"), Color("#6a2030"))
	ghost(Vector3(18.5, F1, -6.8), PI, 1.0)
	# Upper gallery.
	fb(-15, -13, F2, F2 + 1.0, -9.8, -8.8, WOOD_M)
	fb(9, 11, F2, F2 + 1.0, -7.2, -6.2, WOOD_M)
	fb(-1.4, -0.6, F2, F2 + 2.1, -7.0, -6.2, stone, Kit.K_STONE)
	fb(22.6, 23.4, F2, F2 + 2.1, -9.8, -9.0, stone, Kit.K_STONE)
	fb(-23.4, -22.6, F2, F2 + 2.1, -7.0, -6.2, stone, Kit.K_STONE)
	rug(-25, 25, -8.9, -7.1, F2, Color("#3f5f46"))
	for x in [-24.0, -8.0, 6.0, 14.0, 24.0]:
		sconce(Vector3(x, F2 + 2.2, -9.78), 0.0)
	for x in [-14.0, 0.5, 13.0]:
		sconce(Vector3(x, F2 + 2.2, -6.22), PI)
	portrait(Vector3(-6.0, F2 + 2.0, -9.78), 0.0, 1.0, 1.3, Color("#3a2a3a"), Color("#7a5a20"), -0.06, true)
	ghost(Vector3(-14.0, F2 + 1.0, -9.3), 0.3, 0.8)


func _bedrooms() -> void:
	# --- Master bedroom: a four-poster with a canopy you can fly under.
	fb(-23, -19, F2, F2 + 0.9, -19.8, -15.5, Color("#4a2f6a"), Kit.K_VINYL)
	fb(-23, -19, F2 + 2.8, F2 + 3.0, -19.8, -15.5, Color("#3a2452"), Kit.K_FABRIC)
	kit.kind = Kit.K_WOOD
	for px in [-22.9, -19.1]:
		for pz in [-19.7, -15.6]:
			kit.cyl("matte", Vector3(px, F2, pz), Vector3(px, F2 + 2.8, pz), 0.08, WOOD_D, 6)
	kit.kind = Kit.K_FABRIC
	for i in 2:
		kit.sphere("matte", Vector3(-22.0 + i * 2.0, F2 + 1.0, -19.2), 0.5, BONE, 8, 4, Vector3(1.3, 0.4, 0.8))
	fb(-29.8, -28.6, F2, F2 + 3.0, -15, -11.5, WOOD_D)
	fb(-14.6, -12.2, F2, F2 + 1.1, -19.8, -18.8, WOOD_M)
	kit.kind = Kit.K_VINYL
	kit.box("matte", Vector3(-13.4, F2 + 1.9, -19.9), Vector3(1.4, 1.4, 0.04), Color("#8fa6b3"), Basis.IDENTITY, 0.7)
	rug(-26, -16, -15, -11, F2, Color("#3a2452"))
	plate("DUMBWAITER", Vector3(-29.0, F2 + 2.25, -17.87), 0.0, 1.5, 0.3)
	window("N", -26.0, F2 + 2.0, 1.6, 2.0)
	window("N", -16.0, F2 + 2.0, 1.6, 2.0)
	sconce(Vector3(-12.22, F2 + 2.2, -12.0), -PI * 0.5)
	sconce(Vector3(-24.0, F2 + 2.2, -10.22), PI)
	ghost(Vector3(-26.5, F2, -12.5), 2.0, 1.0)
	# --- Nursery: a toy castle, alphabet blocks, a cot.
	fb(-8, -5, F2, F2 + 1.8, -19.8, -17.4, Color("#c9506a"), Kit.K_FOAM)
	kit.kind = Kit.K_FOAM
	for cx in [-7.7, -5.3]:
		kit.cyl("matte", Vector3(cx, F2 + 1.8, -18.6), Vector3(cx, F2 + 2.8, -18.6), 0.3, Color("#3478d6"), 8, true, 0.0, Color("#f2c62e"))
	var cols = [Color("#e0483a"), Color("#3478d6"), Color("#f2c62e"), Color("#3fb56a")]
	fb(-10.8, -9.6, F2, F2 + 1.2, -13.0, -11.8, cols[0], Kit.K_FOAM)
	vb(-10.5, -9.9, F2 + 1.2, F2 + 1.8, -12.7, -12.1, cols[2], Kit.K_FOAM)
	fb(6.0, 8.5, F2, F2 + 1.0, -19.8, -18.4, BONE, Kit.K_WOOD)
	fb(7.6, 9.8, F2, F2 + 0.8, -11.6, -10.2, cols[1], Kit.K_WOOD)
	# Stars on the ceiling and a mobile of little ghosts.
	for i in 14:
		lamps.sphere("flame", Vector3(-10.0 + (i * 37 % 19) * 1.0, C2 - 0.05, -18.5 + (i * 53 % 8) * 1.0), 0.07, Color(1.0, 0.95, 0.6), 4, 2)
	for i in 3:
		var a = i * TAU / 3.0
		ghost(Vector3(-2.0 + cos(a) * 0.8, C2 - 1.5, -14.0 + sin(a) * 0.8), a, 0.4)
		kit.cyl("matte", Vector3(-2.0 + cos(a) * 0.8, C2 - 0.9, -14.0 + sin(a) * 0.8), Vector3(-2.0, C2, -14.0), 0.008, BONE, 3, false)
	rug(-6, 2, -16.5, -11.5, F2, Color("#2f6f8f"))
	window("N", -10.0, F2 + 2.0, 1.6, 2.0)
	window("N", -2.0, F2 + 2.0, 1.6, 2.0)
	window("N", 7.2, F2 + 2.0, 1.6, 2.0)
	sconce(Vector3(4.0, F2 + 2.2, -10.22), PI)
	sconce(Vector3(-11.78, F2 + 2.2, -18.0), PI * 0.5)
	# --- Study: a desk, a telescope at the window, two walls of shelves.
	fb(-20, -16, F2, F2 + 1.0, 0, 2, WOOD_D)
	fb(-12.4, -11.6, F2, F2 + 3.0, -3, 5, SK.library[0], Kit.K_BOOKS)
	fb(-24.4, -23.6, F2, F2 + 3.0, -5.8, -1, SK.library[0], Kit.K_BOOKS)
	fb(-27.0, -25.8, F2, F2 + 1.1, 3.4, 4.6, Color("#2f4f3a"), Kit.K_VINYL)
	kit.kind = Kit.K_STEEL
	kit.cyl("matte", Vector3(-29.0, F2 + 1.4, 6.0), Vector3(-29.8, F2 + 2.0, 6.2), 0.1, BRASS, 8, true, 0.07)
	for i in 3:
		kit.cyl("matte", Vector3(-29.0, F2 + 1.3, 6.0), Vector3(-29.0 + cos(i * 2.1) * 0.5, F2, 6.0 + sin(i * 2.1) * 0.5), 0.02, WOOD_D, 4)
	lamps.sphere("flame", Vector3(-18.0, F2 + 1.3, 1.0), 0.14, Color(0.6, 1.0, 0.5), 8, 4, Vector3(1.3, 0.7, 1.3))
	kit.kind = Kit.K_PAINT
	kit.box("matte", Vector3(-17.0, F2 + 1.02, 0.8), Vector3(0.9, 0.02, 0.6), BONE, Basis(Vector3.UP, 0.2), 1.0)
	rug(-22, -14, -2, 4, F2, Color("#7a3a1a"))
	window("W", -3.5, F2 + 2.0, 1.4, 2.0)
	window("W", 5.5, F2 + 2.0, 1.4, 2.0)
	sconce(Vector3(-27.88, F2 + 2.6, -1.0), PI * 0.5)
	sconce(Vector3(-8.22, F2 + 2.2, -3.0), -PI * 0.5)
	portrait(Vector3(-16.0, F2 + 2.0, 7.78), PI, 1.0, 1.3, Color("#33302a"), Color("#2c4a7a"))
	# --- Bathroom: a claw-foot tub, a folding screen, far too many towels.
	fb(-16, -12.8, F2, F2 + 1.0, 15, 16.8, BONE, Kit.K_VINYL)
	kit.kind = Kit.K_FOAM
	for i in 6:
		kit.sphere("matte", Vector3(-15.5 + i * 0.5, F2 + 1.05, 15.6 + (i % 2) * 0.6), 0.28, Color(1, 1, 1), 6, 3)
	kit.kind = Kit.K_PAINT
	kit.sphere("matte", Vector3(-14.4, F2 + 1.3, 15.9), 0.14, Color("#f5d12e"), 8, 4)
	kit.cyl("matte", Vector3(-14.4, F2 + 1.3, 15.9), Vector3(-14.2, F2 + 1.28, 15.9), 0.04, Color("#f08a24"), 5, true, 0.02)
	fb(-18.1, -17.9, F2, F2 + 2.2, 12, 17, Color("#c9506a"), Kit.K_FABRIC)
	fb(-29.8, -29.0, F2, F2 + 2.0, 10, 14, BONE, Kit.K_WOOD)
	fb(-12, -8.4, F2, F2 + 1.6, 19.2, 19.99, BONE, Kit.K_WOOD)
	kit.kind = Kit.K_FABRIC
	for i in 6:
		kit.box("matte", Vector3(-11.6 + i * 0.55, F2 + 1.7 + (i % 2) * 0.08, 19.6), Vector3(0.5, 0.18, 0.6), [Color("#d85fa8"), Color("#8fd0dc"), Color("#f5d12e")][i % 3], Basis.IDENTITY, 0.9)
	plate("LAUNDRY CHUTE", Vector3(-29.0, F2 + 2.25, 17.87), PI, 1.6, 0.3)
	window("S", -24.0, F2 + 2.0, 1.6, 2.0)
	window("S", -15.0, F2 + 2.0, 1.6, 2.0)
	window("W", 13.0, F2 + 2.2, 1.4, 1.6)
	sconce(Vector3(-8.22, F2 + 2.2, 16.5), -PI * 0.5)
	sconce(Vector3(-22.0, F2 + 2.2, 8.22), 0.0)


func _attic() -> void:
	# Tie beams across the roof space, and rafters above them.
	for x in [-20.0, 0.0, 20.0]:
		fb(x - 0.15, x + 0.15, 15.2, 15.5, -20, 20, WOOD_D)
	kit.kind = Kit.K_WOOD
	for i in 14:
		var x = -28.0 + i * 4.3
		kit.box("matte", Vector3(x, 15.82, 0), Vector3(0.14, 0.24, 40.0), WOOD_M.darkened(0.2), Basis.IDENTITY, 1.0)
	# Brick stacks, trunks, tea chests, a water tank.
	fb(-1, 1, F3, C3, -2, 0, Color("#7a4a3a"), Kit.K_BRICK)
	fb(19, 21, F3, C3, -6, -4, Color("#7a4a3a"), Kit.K_BRICK)
	var trunks = [[-24, -22, 1.0, 10, 11.4], [-17, -15, 1.4, 14, 16], [-6, -4, 1.1, -8, -6.6], [4, 7, 1.6, 4, 5.2], [13, 15, 1.0, -12, -10.6],
		[22, 25, 1.4, 8, 9.2], [-27, -25, 1.2, -17, -15], [16, 18, 0.8, 17, 19], [-15, -13, 1.5, -14, -12.6], [5, 7, 1.2, 15, 17],
		[-22, -19, 2.2, 3.4, 4.6], [-16, -14.6, 1.8, -5, -2], [-25, -21, 1.6, -10.6, -9.4], [-7, -3, 2.0, 5.4, 6.6], [3.4, 4.6, 2.4, -14, -10],
		[-4.6, -3.4, 1.7, 17, 19.6], [12.4, 13.6, 2.2, 0, 4], [24, 28, 1.8, 15.4, 16.6], [15, 18, 2.0, -17.6, -16.4], [26.4, 27.6, 1.5, -2, 1], [-8.6, -7.4, 1.3, -17, -14]]
	for i in trunks.size():
		var t = trunks[i]
		var col = [Color("#6a4a2a"), Color("#3f5f46"), Color("#7a2a30"), Color("#b08f5a")][i % 4]
		fb(t[0], t[1], F3, F3 + t[2], t[3], t[4], col, Kit.K_CARD if i % 4 == 3 else Kit.K_WOOD)
		kit.kind = Kit.K_STEEL
		for bx in [0.25, 0.75]:
			var xx = lerpf(float(t[0]), float(t[1]), bx)
			kit.box("matte", Vector3(xx, F3 + float(t[2]) * 0.5, (float(t[3]) + float(t[4])) * 0.5), Vector3(0.08, float(t[2]) + 0.02, float(t[4]) - float(t[3]) + 0.02), BRASS.darkened(0.3), Basis.IDENTITY, 1.0)
	fb(24, 27, F3, F3 + 2.0, -17, -14, Color("#5c656e"), Kit.K_STEEL)
	# Things under dust sheets, which may or may not be ghosts.
	for g in [[-22.0, -6.0, 0.5, 1.3], [-12.5, 6.0, 2.0, 1.1], [-3.0, 9.0, 4.0, 1.2], [6.0, -14.0, 1.0, 1.4], [14.0, 4.0, 5.0, 1.0], [26.0, 14.0, 3.5, 1.3], [-27.0, 14.0, 1.2, 1.0], [2.0, -8.0, 2.8, 0.9]]:
		ghost(Vector3(g[0], F3, g[1]), g[2], g[3])
	for p in [[-8.0, 17.0, 0.4], [9.0, -17.5, 2.0], [23.5, 8.6, 1.0]]:
		pumpkin(Vector3(p[0], F3 + (1.4 if p[0] > 20.0 else 0.0), p[1]), 0.3, p[2])
	# Cobwebs in every corner and off the beams.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			cobweb(Vector3(sx * MX, C3, sz * MZ), Vector3(sx * (MX - 3.0), C3, sz * MZ), Vector3(sx * MX, C3 - 2.4, sz * (MZ - 2.4)))
			cobweb(Vector3(sx * MX, C3, sz * MZ), Vector3(sx * MX, C3, sz * (MZ - 3.0)), Vector3(sx * (MX - 2.4), C3 - 2.4, sz * MZ))
	for x in [-20.0, 0.0, 20.0]:
		for z in [-13.0, 3.0, 14.0]:
			cobweb(Vector3(x, 15.2, z), Vector3(x, 15.2, z + 1.8), Vector3(x + 0.02, 14.0, z + 0.5))
	# The rims of the holes down, each with its name.
	kit.kind = Kit.K_WOOD
	for hl in [SKYLIGHT, BALL_HOLE, WARDROBE]:
		var r: Rect2 = hl
		for e in [[r.position.x, r.end.x, r.position.y, r.position.y], [r.position.x, r.end.x, r.end.y, r.end.y], [r.position.x, r.position.x, r.position.y, r.end.y], [r.end.x, r.end.x, r.position.y, r.end.y]]:
			kit.box("matte", Vector3((e[0] + e[1]) * 0.5, F3 + 0.05, (e[2] + e[3]) * 0.5), Vector3(maxf(e[1] - e[0], 0.0) + 0.14, 0.1, maxf(e[3] - e[2], 0.0) + 0.14), WOOD_D, Basis.IDENTITY, 1.0)
	var fl = Basis(Vector3(1, 0, 0), -PI * 0.5)
	for s in [["GRAND HALL\nbelow", Vector3(0, F3 + 0.02, 17.0)], ["BALLROOM\nbelow", Vector3(15, F3 + 0.02, 17.0)], ["NURSERY\nbelow", Vector3(3, F3 + 0.02, -17.2)]]:
		var l = label(str(s[0]), s[1], 0.0, 0.006, Color(0.95, 0.9, 0.75), 64)
		l.basis = fl
		l.visibility_range_end = 20.0
	for x in [-24.0, -8.0, 8.0, 24.0]:
		window("N", x, F3 + 1.7, 1.2, 1.4, 2.2)
		window("S", x, F3 + 1.7, 1.2, 1.4, 2.2)
	for z in [-14.0, 6.0, 14.0]:
		sconce(Vector3(-9.78, F3 + 2.0, z), PI * 0.5)
		sconce(Vector3(9.78, F3 + 2.0, z), -PI * 0.5)
		sconce(Vector3(-10.22, F3 + 2.0, z), -PI * 0.5)
		sconce(Vector3(10.22, F3 + 2.0, z), PI * 0.5)


func _cellar() -> void:
	# --- Wine cellar: three rows of barrels on racks.
	var oak = Color("#7a5a38")
	for row in [[-22.0, -8.0, -14.0], [-22.0, -8.0, -8.0], [-24.0, -10.0, -4.0]]:
		fb(row[0], row[1], F0, 2.2, row[2] - 0.5, row[2] + 0.5, WOOD_D)
		kit.kind = Kit.K_WOOD
		var n = int((row[1] - row[0]) / 1.4)
		for i in n:
			for lvl in 2:
				var c = Vector3(row[0] + 0.7 + i * 1.4, 0.56 + lvl * 1.08, row[2])
				kit.cyl("matte", c - Vector3(0, 0, 0.58), c + Vector3(0, 0, 0.58), 0.5, oak, 10)
				kit.kind = Kit.K_STEEL
				for o in [-0.35, 0.35]:
					kit.cyl("matte", c + Vector3(0, 0, o - 0.03), c + Vector3(0, 0, o + 0.03), 0.52, Color("#3a3d42"), 10, false)
				kit.kind = Kit.K_WOOD
	plate("DUMBWAITER", Vector3(-29.0, 2.3, -17.87), 0.0, 1.5, 0.3)
	for x in [-26.0, -14.0, -4.0]:
		sconce(Vector3(x, 2.2, -19.98), 0.0)
		sconce(Vector3(x - 1.0, 2.2, -0.22), PI)
	cobweb(Vector3(-MX, C0, -MZ), Vector3(-MX + 2.4, C0, -MZ), Vector3(-MX, C0 - 2.0, -MZ + 0.01))
	cobweb(Vector3(-0.2, C0, -MZ), Vector3(-2.6, C0, -MZ), Vector3(-0.2, C0 - 2.0, -MZ + 0.01))
	# --- Boiler room: the boiler, its coal, a workbench, crates.
	fb(18, 23, F0, 3.0, -19.8, -16, Color("#8a4a35"), Kit.K_STEEL)
	kit.kind = Kit.K_STEEL
	kit.cyl("matte", Vector3(19.0, 3.0, -18.0), Vector3(19.0, C0, -18.0), 0.3, Color("#5c656e"), 8, false)
	kit.cyl("matte", Vector3(22.0, 2.4, -16.0), Vector3(22.0, 2.4, -6.0), 0.14, Color("#b87333"), 6)
	kit.cyl("matte", Vector3(22.0, 2.4, -6.0), Vector3(29.9, 2.4, -6.0), 0.14, Color("#b87333"), 6)
	lamps.box("flame", Vector3(20.5, 0.9, -15.97), Vector3(1.4, 0.7, 0.05), Color(1.0, 0.45, 0.12), Basis.IDENTITY, 1.0)
	for i in 4:
		kit.box("matte", Vector3(19.9 + i * 0.4, 0.9, -15.94), Vector3(0.06, 0.8, 0.06), SOOT, Basis.IDENTITY, 1.0)
	kit.cyl("matte", Vector3(21.9, 2.2, -15.96), Vector3(21.9, 2.2, -15.9), 0.25, BONE, 10)
	fb(26, 29.99, F0, 1.6, -19.99, -16, SOOT.lightened(0.05), Kit.K_FOAM)
	fb(3, 7, F0, 1.0, -19.8, -18.8, WOOD_M)
	fb(8, 10, F0, 1.2, -5, -3, Color("#b08f5a"), Kit.K_CARD)
	fb(16, 17.6, F0, 1.6, -8, -6.4, Color("#b08f5a"), Kit.K_CARD)
	for x in [4.0, 12.0, 25.0]:
		sconce(Vector3(x, 2.2, -0.22), PI)
	sconce(Vector3(12.0, 2.2, -19.98), 0.0)
	sconce(Vector3(0.22, 2.2, -16.0), PI * 0.5)
	# --- The vaults: two rows of pillars, stone chests, pumpkins for the season.
	var stone = Color("#6a7480")
	for x in [-24.0, -12.0, 0.0, 12.0, 24.0]:
		for z in [6.0, 14.0]:
			fb(x - 0.4, x + 0.4, F0, C0, z - 0.4, z + 0.4, stone, Kit.K_STONE)
			vb(x - 0.6, x + 0.6, C0 - 0.4, C0, z - 0.6, z + 0.6, stone.darkened(0.1), Kit.K_STONE)
	for ch in [[-19.0, -17.0, 9.4, 10.6], [5.0, 7.0, 17.0, 18.2], [17.0, 19.0, 9.4, 10.6], [-7.0, -5.0, 3.0, 4.2]]:
		fb(ch[0], ch[1], F0, 1.1, ch[2], ch[3], stone.lightened(0.1), Kit.K_STONE)
		vb(ch[0] - 0.08, ch[1] + 0.08, 1.1, 1.24, ch[2] - 0.08, ch[3] + 0.08, stone.lightened(0.18), Kit.K_STONE)
	# Stub walls between the pillars: alcoves to hide in.
	for st in [[-10.0, -6.0, 9.6, 10.4], [2.0, 6.0, 9.6, 10.4], [20.0, 23.0, 9.6, 10.4], [-18.4, -17.6, 13.0, 17.0], [17.6, 18.4, 13.0, 17.0], [-26.0, -22.0, 9.6, 10.4]]:
		fb(st[0], st[1], F0, C0, st[2], st[3], stone.darkened(0.08), Kit.K_STONE)
	pumpkin(Vector3(-18.0, 1.24, 10.0), 0.36, 0.5)
	pumpkin(Vector3(18.0, 1.24, 10.0), 0.3, 2.6)
	pumpkin(Vector3(6.0, 1.24, 17.6), 0.26, 3.6)
	pumpkin(Vector3(24.0, 0.0, 16.5), 0.45, 3.9)
	pumpkin(Vector3(-25.0, 0.0, 3.0), 0.4, 1.0)
	ghost(Vector3(10.0, 0.0, 18.0), 3.4, 1.2)
	ghost(Vector3(-14.0, 0.0, 16.0), 2.6, 1.0)
	plate("LAUNDRY CHUTE", Vector3(-29.0, 2.3, 17.87), PI, 1.6, 0.3)
	plate("UP TO THE GRAND HALL", Vector3(-6.0, 2.6, 19.97), PI, 2.6, 0.36)
	for x in [-20.0, -4.0, 8.0, 20.0]:
		sconce(Vector3(x, 2.2, 19.98), PI)
		sconce(Vector3(x + 2.0, 2.2, 0.22), 0.0)
	for sx in [-1.0, 1.0]:
		cobweb(Vector3(sx * MX, C0, MZ), Vector3(sx * (MX - 2.4), C0, MZ), Vector3(sx * MX, C0 - 2.0, MZ - 0.01))


func _pads() -> void:
	kit.kind = Kit.K_PAINT
	var cols = [GOLD, RED, TEAL, PURPLE, GREEN, ORANGE]
	# Kitchen, ballroom, bathroom, nursery, boiler room, attic: six rooms on four floors.
	var at = [Vector3(-25, F1, -13), Vector3(23, F1, 13), Vector3(-23, F2, 13), Vector3(5, F2, -13), Vector3(11, F0, -13), Vector3(21, F3, 3)]
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for i in at.size():
		var p: Vector3 = at[i]
		kit.kind = Kit.K_PAINT
		solid(p + Vector3(0, 0.2, 0), Vector3(1.3, 0.4, 1.3), Color(0.18, 0.19, 0.22), false)
		kit.torus("glow_dim", p + Vector3(0, 0.41, 0), flat, 0.5, 0.03, cols[i], 16, 4)
		kit.cyl("matte", p + Vector3(0, 0.4, 0), p + Vector3(0, 0.405, 0), 0.47, cols[i].darkened(0.35), 16)
		pads.append([p + Vector3(0, 1.5, 0), atan2(p.x, p.z)])


## What hides the secret ways. Everything here is drawn only.
func _secrets() -> void:
	# The dining room's biggest painting (a stormy sea) hangs over the hole into the crawlspace.
	kit.kind = Kit.K_PAINT
	kit.box("matte", Vector3(-1, F1 + 1.6, -17.76), Vector3(2.5, 2.5, 0.06), BRASS, Basis.IDENTITY, 0.9)
	kit.kind = Kit.K_FABRIC
	kit.quad("matte2", Vector3(-2.1, F1 + 0.5, -17.72), Vector3(0.1, F1 + 0.5, -17.72), Vector3(0.1, F1 + 2.7, -17.72), Vector3(-2.1, F1 + 2.7, -17.72), Vector3(0, 0, 1), Color("#1f3a4a"), null, Color("#5a6a7a"), Color("#5a6a7a"))
	kit.sphere("matte", Vector3(-1.4, F1 + 2.1, -17.7), 0.22, BONE, 8, 4, Vector3(1, 1, 0.1))
	lamps.sphere("flame", Vector3(-1, F1 + 2.95, -17.7), 0.05, BRASS, 5, 3)
	cobweb(Vector3(-2, F1 + 2.6, -18.22), Vector3(0, F1 + 2.6, -18.22), Vector3(-2, F1 + 0.9, -18.22))
	for i in 6:
		cobweb(Vector3(-11.0 + i * 4.0, C1, -20.0), Vector3(-11.0 + i * 4.0, C1, -18.2), Vector3(-10.0 + i * 4.0, C1 - 1.4, -19.9))
	# Its two ends: a shelf of jars in the kitchen, ivy in the conservatory.
	for i in 4:
		vb(-12.3, -12.21, F1 + 0.5 + i * 0.6, F1 + 0.55 + i * 0.6, -19.95, -18.05, WOOD_M, Kit.K_WOOD)
		for j in 4:
			kit.kind = Kit.K_VINYL
			kit.cyl("matte", Vector3(-12.3, F1 + 0.55 + i * 0.6, -19.7 + j * 0.45), Vector3(-12.3, F1 + 0.9 + i * 0.6, -19.7 + j * 0.45), 0.13, [Color("#c9a24a"), Color("#7a2030"), Color("#3f7a3a"), Color("#d9d2c0")][(i + j) % 4], 6)
	kit.kind = Kit.K_FOAM
	for i in 9:
		kit.sphere("matte2", Vector3(10.24, F1 + 0.3 + (i % 5) * 0.55, -19.8 + (i * 7 % 9) * 0.21), 0.3, Color("#356a35") if i % 2 == 0 else Color("#47853f"), 6, 3, Vector3(0.25, 1.0, 1.0))
	# Library: one section of the shelves on the billiard-room wall is only a row of spines.
	kit.kind = Kit.K_BOOKS
	kit.param = F1
	kit.quad("matte2", Vector3(-26, F1, 7.79), Vector3(-24, F1, 7.79), Vector3(-24, F1 + 3.0, 7.79), Vector3(-26, F1 + 3.0, 7.79), Vector3(0, 0, -1), (SK.library[0] as Color).lightened(0.12))
	lamps.sphere("flame", Vector3(-25, F1 + 3.12, 7.76), 0.05, BRASS, 5, 3)
	# ...and from the billiard room it is a tapestry.
	kit.kind = Kit.K_FABRIC
	kit.quad("matte2", Vector3(-26.1, F1, 8.22), Vector3(-23.9, F1, 8.22), Vector3(-23.9, F1 + 3.1, 8.22), Vector3(-26.1, F1 + 3.1, 8.22), Vector3(0, 0, 1), Color("#7a2a30"), null, Color("#b08f3e"), Color("#b08f3e"))
	kit.kind = Kit.K_WOOD
	kit.box("matte", Vector3(-25, F1 + 3.16, 8.24), Vector3(2.5, 0.08, 0.08), WOOD_D, Basis.IDENTITY, 1.0)
	# The great barrel in the wall between the wine cellar and the boiler room.
	kit.kind = Kit.K_WOOD
	kit.cyl("matte2", Vector3(-1.7, 1.4, -11), Vector3(1.7, 1.4, -11), 1.5, Color("#7a5a38"), 16, false)
	kit.kind = Kit.K_STEEL
	for x in [-1.6, -0.6, 0.6, 1.6]:
		kit.torus("matte", Vector3(x, 1.4, -11), Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)), 1.52, 0.05, Color("#3a3d42"), 18, 4)
	for sx in [-1.0, 1.0]:
		kit.cyl("clear", Vector3(sx * 1.68, 1.4, -11), Vector3(sx * 1.7, 1.4, -11), 1.45, Color(0.05, 0.03, 0.02, 0.72), 16)
		plate("1887", Vector3(sx * 1.72, 2.35, -11), PI * 0.5 * sx, 0.7, 0.3)
	# The nursery wardrobe: nothing behind the coats but a way up to the attic.
	vb(1.9, 4.1, F2 + 3.0, F2 + 3.12, -18.4, -17.95, WOOD_D, Kit.K_WOOD)
	kit.kind = Kit.K_FABRIC
	for i in 5:
		kit.quad("matte2", Vector3(2.2 + i * 0.36, F2 + 0.5, -18.05 - (i % 2) * 0.08), Vector3(2.5 + i * 0.36, F2 + 0.5, -18.05 - (i % 2) * 0.08), Vector3(2.5 + i * 0.36, F2 + 2.7, -18.05 - (i % 2) * 0.08), Vector3(2.2 + i * 0.36, F2 + 2.7, -18.05 - (i % 2) * 0.08), Vector3(0, 0, 1), [Color("#7a2030"), Color("#2c4a7a"), Color("#3a6a3a"), Color("#b08f3e"), Color("#63459a")][i])
	kit.kind = Kit.K_WOOD
	kit.cyl("matte", Vector3(2.1, F2 + 2.75, -18.08), Vector3(3.9, F2 + 2.75, -18.08), 0.03, BRASS, 5)
	# The nursery's painting of the garden is a window into the conservatory, and the other way about.
	for side in [-1.0, 1.0]:
		var x = 10.0 + side * 0.23
		kit.kind = Kit.K_PAINT
		kit.box("matte", Vector3(x - side * 0.02, F2 + 1.8, -15), Vector3(0.05, 2.5, 2.5), Color("#3f7a3a") if side < 0.0 else BRASS, Basis.IDENTITY, 0.9)
		kit.kind = Kit.K_FABRIC
		kit.quad("matte2", Vector3(x + side * 0.02, F2 + 0.7, -16.1), Vector3(x + side * 0.02, F2 + 0.7, -13.9), Vector3(x + side * 0.02, F2 + 2.9, -13.9), Vector3(x + side * 0.02, F2 + 2.9, -16.1), Vector3(side, 0, 0), Color("#356a35") if side < 0.0 else Color("#2f6f8f"), null, Color("#8fb5d0") if side < 0.0 else Color("#e9d9a0"), Color("#8fb5d0") if side < 0.0 else Color("#e9d9a0"))
		lamps.sphere("flame", Vector3(x + side * 0.03, F2 + 3.12, -15), 0.05, BRASS, 5, 3)


func _dressing() -> void:
	# What the club left in the grand hall: a pilots' table by the front door.
	var t = Vector3(5.2, F1, 18.6)
	kit.kind = Kit.K_PAINT
	kit.box("matte", t + Vector3(0, 0.74, 0), Vector3(1.8, 0.05, 0.8), Color("#d7d2c8"))
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			kit.cyl("matte", t + Vector3(sx * 0.8, 0, sz * 0.33), t + Vector3(sx * 0.8, 0.72, sz * 0.33), 0.02, STEEL, 4)
	for i in 3:
		var c = t + Vector3(-0.6 + i * 0.3, 0.8, -0.1)
		kit.box("matte", c, Vector3(0.2, 0.06, 0.16), Color(0.1, 0.1, 0.12))
		kit.box("glow", c + Vector3(0.06, 0.035, 0.05), Vector3(0.02, 0.012, 0.02), Color(0.2, 1.0, 0.3) if i != 1 else Color(1.0, 0.25, 0.2), Basis.IDENTITY, 1.0)
	kit.box("matte", t + Vector3(0.5, 0.86, 0.05), Vector3(0.3, 0.2, 0.2), RED.darkened(0.1))
	collide(t + Vector3(0, 0.4, 0), Vector3(1.8, 0.8, 0.8))
	plate("WHOOP CLUB\nNIGHT FLYING", Vector3(5.2, F1 + 1.9, MZ - 0.03), PI, 1.6, 0.7, Color(0.15, 0.2, 0.5), Color("#f6f1d8"))
	# Cobwebs in the corners of the grand rooms.
	for c in [[-8.0, -6.0, 1.0, 1.0], [8.0, -6.0, -1.0, 1.0], [-8.0, 20.0, 1.0, -1.0], [8.0, 20.0, -1.0, -1.0], [8.0, 20.0, 1.0, -1.0], [30.0, 20.0, -1.0, -1.0], [30.0, -6.0, -1.0, 1.0]]:
		var corner = Vector3(c[0] + c[2] * 0.21, C2, c[1] + c[3] * 0.21)
		cobweb(corner, corner + Vector3(c[2] * 2.6, 0, 0), corner + Vector3(0, -2.2, c[3] * 0.01))
		cobweb(corner, corner + Vector3(0, 0, c[3] * 2.6), corner + Vector3(c[2] * 0.01, -2.2, 0))


## The lighting that is not baked: dogfight.gd's ambient (the fields set in build()), a faint moon and a fainter
## warm fill, both shadowless, so nothing is ever in the pitch dark. Lights Out turns these down as it does the gym's.
func _lights() -> void:
	for d in [[Vector3(-52, -150, 0), 0.26, Color(0.56, 0.68, 1.0)], [Vector3(-60, 30, 0), 0.12, Color(1.0, 0.8, 0.6)]]:
		var l = DirectionalLight3D.new()
		l.rotation_degrees = d[0]
		l.light_energy = d[1]
		l.light_color = d[2]
		l.shadow_enabled = false
		l.light_cull_mask = Kit.LAYER
		l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		root.add_child(l)
		lights.append([l, float(d[1])])


## The pools of light that are not a sconce, a chandelier, a window or a pumpkin; each room's own
## tint; and the dust sheets. Drawn (or baked) only.
func _mood() -> void:
	# Hearths, the furnace, candles on tables, and a few things that glow green or purple for no good reason.
	for fy in [F1, F2, F3]:
		glow(Vector3(-27.2, fy + 0.7, 1.0), EMBER, 1.3, 1.6, 6.5)
	glow(Vector3(20.5, 1.0, -14.6), EMBER, 2.0, 3.0, 12.0)                  # the furnace door
	glow(Vector3(27.0, 1.4, -17.0), EMBER, 0.5, 2.0, 6.0)
	for i in 5:
		glow(Vector3(-5.5 + i * 2.25, F1 + 2.2, -14), WARM, 0.75, 1.5, 5.0)  # the banquet's candelabra
	for t in [[17.0, 18.0], [21.0, 0.0], [28.9, 9.0]]:
		glow(Vector3(t[0], F1 + 1.7, t[1]), WARM, 0.7, 1.3, 4.5)
	var green = Color(0.35, 1.0, 0.4)
	var purple = Color(0.62, 0.3, 1.0)
	glow(Vector3(-11.8, F1 + 1.7, 4.1), green, 1.0, 1.3, 5.0)               # the library's reading lamp
	glow(Vector3(-18.0, F2 + 1.4, 1.0), green, 0.9, 1.2, 4.5)               # the study's
	glow(Vector3(-18.0, F1 + 2.0, -19.0), green, 1.0, 1.2, 4.5)             # whatever is in that pot
	glow(Vector3(0, 1.4, -11), purple, 0.9, 1.6, 5.0)                       # inside the great barrel
	glow(Vector3(-1, F1 + 1.6, -19), purple, 0.6, 2.0, 7.0)                 # the crawlspace
	glow(Vector3(-29, F2 + 1.2, -19), purple, 0.8, 1.5, 5.0)                # the dumbwaiter
	glow(Vector3(-29, 1.2, 19), purple, 0.8, 1.5, 5.0)                      # the bottom of the laundry chute
	for x in [-21.0, 0.0, 21.0]:
		glow(Vector3(x, 2.2, 12.0), purple, 0.55, 2.4, 8.0)                 # the vaults
	glow(Vector3(3, F2 + 1.5, -19), purple, 0.7, 1.2, 4.0)                  # the back of the wardrobe
	glow(Vector3(-2.0, C2 - 0.8, -14.0), Color(0.6, 0.65, 1.0), 0.5, 2.5, 7.0)   # the nursery's stars
	glow(Vector3(0, F1 + 3.6, MZ - 0.6), green, 0.6, 1.0, 3.5)              # EXIT
	glow(Vector3(0, 10.6, MZ - 1.2), WARM, 0.8, 2.5, 6.0)                   # the scoreboard
	for x in [15.0, 20.0, 25.0]:
		glow(Vector3(x, C2 - 1.5, -15), Color(0.3, 0.7, 0.75), 1.0, 4.0, 11.0)   # the conservatory's roof lights
	for sx in [-1.0, 1.0]:
		for y in [2.0, F1 + 2.0, F2 + 1.8, F3 + 1.6]:
			glow(Vector3(sx * 28.0, y, -8.0), MOONC, 0.5, 2.0, 6.0)         # the towers
	# Each room's own air.
	room_fill = {"Conservatory": Vector3(0.03, 0.1, 0.08), "Boiler room": Vector3(0.09, 0.025, 0.0), "Wine cellar": Vector3(0.03, 0.01, 0.05),
		"The vaults": Vector3(0.02, 0.02, 0.07), "Attic": Vector3(0.03, 0.05, 0.11), "Ballroom": Vector3(0.05, 0.03, 0.06), "Grand hall": Vector3(0.05, 0.04, 0.03),
		"Crawlspace": Vector3(0.04, 0.02, 0.07), "Bathroom": Vector3(0.02, 0.05, 0.07), "Nursery": Vector3(0.02, 0.04, 0.08)}
	# Dust sheets over what nobody has sat on for years.
	var sheet = BONE.darkened(0.12)
	vb(-27.06, -25.74, F1, F1 + 1.76, 3.34, 4.66, sheet, Kit.K_FABRIC)
	vb(-27.06, -22.94, F1, F1 + 1.56, 16.54, 17.86, sheet, Kit.K_FABRIC)
	vb(24.94, 28.56, F1 + 0.5, F1 + 1.44, 14.94, 16.4, sheet, Kit.K_FABRIC)
	vb(-27.06, -25.74, F2, F2 + 1.16, 3.34, 4.66, sheet, Kit.K_FABRIC)
	vb(-17.06, -14.94, F3, F3 + 1.46, 13.94, 16.06, sheet, Kit.K_FABRIC)
	vb(21.94, 25.06, F3, F3 + 1.46, 7.94, 9.26, sheet, Kit.K_FABRIC)
	vb(12.34, 13.66, F3, F3 + 2.26, -0.06, 4.06, sheet, Kit.K_FABRIC)


## A suit of plate armour on a stone plinth, about 1 x 2.4 x 1 m with the plinth (its collision box, made by the
## caller). `at`: the middle of the plinth's foot. m: +1 / -1, which hand has the halberd. It faces +z.
## The helmet is its own node, so mansion_fx.gd can turn it.
func _armour(at: Vector3, m: float, tint: Color) -> void:
	var steel = Color("#8e99a6")
	var dull = Color("#687573")           # tarnish: greener and darker, low down and in the joints
	var dark = Color("#3c4248")
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	kit.kind = Kit.K_STONE
	kit.param = 0.0
	kit.box("matte", at + Vector3(0, 0.21, 0), Vector3(1.0, 0.42, 1.0), Color("#77726a"), Basis.IDENTITY, 0.8)
	kit.box("matte", at + Vector3(0, 0.445, 0), Vector3(1.06, 0.05, 1.06), Color("#8a857c"), Basis.IDENTITY, 1.0)
	var f = at + Vector3(0, 0.47, -0.05)      # the soles
	kit.kind = Kit.K_STEEL
	for sx in [-1.0, 1.0]:
		var lx = sx * 0.14
		# Sabaton, greave, knee cop with its fan, cuisse.
		kit.box("matte", f + Vector3(lx, 0.045, 0.06), Vector3(0.14, 0.09, 0.26), dull, Basis.IDENTITY, 0.85)
		kit.sphere("matte", f + Vector3(lx, 0.05, 0.2), 0.07, dull, 8, 4, Vector3(1.0, 0.7, 1.5))
		kit.cyl("matte", f + Vector3(lx, 0.08, 0), f + Vector3(lx, 0.5, 0), 0.07, dull, 8, false, 0.088, steel)
		kit.sphere("matte", f + Vector3(lx, 0.53, 0.02), 0.098, steel, 8, 5)
		kit.sphere("matte", f + Vector3(lx + sx * 0.085, 0.53, 0.0), 0.06, dull, 6, 4, Vector3(0.4, 1.2, 1.2))
		kit.cyl("matte", f + Vector3(lx, 0.56, 0), f + Vector3(lx * 0.95, 0.9, 0), 0.092, steel, 8, false, 0.118, steel)
		# Tassets hanging from the fauld.
		kit.box("matte", f + Vector3(sx * 0.125, 0.78, 0.17), Vector3(0.19, 0.24, 0.035), steel, Basis(Vector3(1, 0, 0), -0.22), 0.85)
		kit.box("matte", f + Vector3(sx * 0.125, 0.885, 0.2), Vector3(0.15, 0.02, 0.04), BRASS.darkened(0.2), Basis.IDENTITY, 1.0)
		# Pauldron (two lames) and a besagew.
		kit.sphere("matte", f + Vector3(sx * 0.33, 1.5, 0.0), 0.155, steel, 10, 5, Vector3(1.15, 0.85, 1.15))
		kit.sphere("matte", f + Vector3(sx * 0.385, 1.4, 0.0), 0.12, dull, 8, 4, Vector3(1.0, 0.9, 1.1))
		kit.cyl("matte", f + Vector3(sx * 0.25, 1.42, 0.17), f + Vector3(sx * 0.25, 1.42, 0.185), 0.07, BRASS.darkened(0.15), 10)
	# Fauld (the skirt of hoops), belt, breastplate with its ridge, backplate, gorget.
	kit.cyl("matte", f + Vector3(0, 0.84, 0), f + Vector3(0, 0.94, 0), 0.275, dull, 12, false, 0.25, steel)
	kit.cyl("matte", f + Vector3(0, 0.94, 0), f + Vector3(0, 1.05, 0), 0.25, steel, 12, false, 0.215, steel)
	kit.torus("matte", f + Vector3(0, 1.05, 0), flat, 0.218, 0.026, BRASS.darkened(0.15), 14, 5)
	kit.sphere("matte", f + Vector3(0, 1.3, 0.03), 0.265, steel, 12, 7, Vector3(1.0, 1.18, 0.82))
	kit.sphere("matte", f + Vector3(0, 1.3, -0.04), 0.25, dull, 10, 6, Vector3(1.0, 1.15, 0.7))
	kit.box("matte", f + Vector3(0, 1.3, 0.238), Vector3(0.022, 0.46, 0.03), steel.lightened(0.15), Basis(Vector3(1, 0, 0), 0.06), 1.0)
	kit.cyl("matte", f + Vector3(0, 1.53, 0), f + Vector3(0, 1.62, 0), 0.16, steel, 10, false, 0.125, dull)
	kit.torus("matte", f + Vector3(0, 1.53, 0), flat, 0.16, 0.018, BRASS.darkened(0.15), 12, 4)
	# The weapon arm: rerebrace, couter, vambrace, gauntlet, gripping a halberd that stands on the plinth.
	var hx_ = m * 0.42
	var sh = f + Vector3(m * 0.36, 1.42, 0.0)
	var el = f + Vector3(m * 0.42, 1.12, 0.03)
	var hand = f + Vector3(hx_, 0.98, 0.27)
	kit.cyl("matte", sh, el, 0.068, steel, 8, false, 0.062, steel)
	kit.sphere("matte", el, 0.082, dull, 8, 4)
	kit.cyl("matte", el, hand, 0.06, steel, 8, false, 0.052, steel)
	kit.cyl("matte", hand - (hand - el).normalized() * 0.12, hand - (hand - el).normalized() * 0.02, 0.062, dull, 8, false, 0.085, steel)
	kit.sphere("matte", hand, 0.08, steel, 8, 4, Vector3(1.0, 1.1, 1.0))
	kit.kind = Kit.K_WOOD
	var foot = Vector3(hand.x, at.y + 0.47, hand.z)
	kit.cyl("matte", foot, foot + Vector3(0, 2.02, 0), 0.022, WOOD_M, 6)
	kit.kind = Kit.K_STEEL
	var hd = foot + Vector3(0, 1.84, 0)
	kit.cyl("matte", foot + Vector3(0, 2.0, 0), foot + Vector3(0, 2.36, 0), 0.032, steel, 6, true, 0.0, steel.lightened(0.2))          # the spike
	kit.box("matte", hd + Vector3(0, 0, 0.13), Vector3(0.016, 0.3, 0.2), steel, Basis.IDENTITY, 0.8)                                   # the axe blade
	kit.cyl("matte", hd + Vector3(0, 0.15, 0.22), hd + Vector3(0, 0.26, 0.3), 0.01, steel, 4, true, 0.0)
	kit.cyl("matte", hd + Vector3(0, -0.15, 0.22), hd + Vector3(0, -0.26, 0.3), 0.01, steel, 4, true, 0.0)
	kit.cyl("matte", hd + Vector3(0, 0.02, -0.02), hd + Vector3(0, -0.04, -0.2), 0.028, dull, 5, true, 0.0)                            # the beak behind
	kit.cyl("matte", hd + Vector3(0, -0.2, 0), hd + Vector3(0, 0.18, 0), 0.03, dull, 6)
	kit.kind = Kit.K_FABRIC
	kit.cyl("matte", hd + Vector3(0, -0.22, 0), hd + Vector3(0, -0.42, 0.02), 0.05, tint, 6, true, 0.012)                               # a tassel
	# The shield arm.
	kit.kind = Kit.K_STEEL
	var sh2 = f + Vector3(-m * 0.36, 1.42, 0.0)
	var el2 = f + Vector3(-m * 0.43, 1.14, 0.06)
	var hand2 = f + Vector3(-m * 0.34, 1.12, 0.27)
	kit.cyl("matte", sh2, el2, 0.068, steel, 8, false, 0.062, steel)
	kit.sphere("matte", el2, 0.082, dull, 8, 4)
	kit.cyl("matte", el2, hand2, 0.06, steel, 8, false, 0.055, steel)
	kit.sphere("matte", hand2, 0.075, steel, 8, 4)
	var sc = f + Vector3(-m * 0.33, 1.1, 0.34)
	kit.kind = Kit.K_PAINT
	kit.box("matte", sc + Vector3(0, 0.1, 0), Vector3(0.46, 0.42, 0.035), tint, Basis.IDENTITY, 0.8)
	kit.box("matte", sc + Vector3(0, -0.17, 0), Vector3(0.325, 0.325, 0.035), tint.darkened(0.12), Basis(Vector3(0, 0, 1), PI * 0.25), 0.9)
	kit.box("matte", sc + Vector3(0, 0.1, 0.02), Vector3(0.06, 0.4, 0.012), BONE, Basis.IDENTITY, 1.0)
	kit.box("matte", sc + Vector3(0, 0.14, 0.02), Vector3(0.44, 0.06, 0.012), BONE, Basis.IDENTITY, 1.0)
	kit.kind = Kit.K_STEEL
	kit.sphere("matte", sc + Vector3(0, 0.14, 0.03), 0.05, BRASS, 8, 4, Vector3(1, 1, 0.6))
	kit.box("matte", sc + Vector3(0, 0.325, 0), Vector3(0.48, 0.03, 0.045), BRASS.darkened(0.2), Basis.IDENTITY, 1.0)
	# The helmet: a pointed visor with an eye slit and breaths, a comb, a plume.
	var k = Kit.new()
	k.kind = Kit.K_STEEL
	k.cyl("matte", Vector3(0, -0.02, 0), Vector3(0, 0.1, 0), 0.125, dull, 10, false, 0.15, steel)
	k.sphere("matte", Vector3(0, 0.22, 0), 0.172, steel, 12, 7, Vector3(1.0, 1.14, 1.1))
	k.cyl("matte", Vector3(0, 0.17, 0.07), Vector3(0, 0.13, 0.3), 0.135, steel, 10, true, 0.025, steel.lightened(0.1))
	k.box("matte", Vector3(0, 0.39, -0.02), Vector3(0.028, 0.07, 0.3), dull, Basis.IDENTITY, 1.0)
	for sx in [-1.0, 1.0]:
		k.cyl("matte", Vector3(sx * 0.165, 0.2, 0.02), Vector3(sx * 0.185, 0.2, 0.02), 0.035, BRASS.darkened(0.15), 8)       # the visor's pivots
	k.kind = Kit.K_PAINT
	k.box("matte", Vector3(0, 0.262, 0.15), Vector3(0.24, 0.026, 0.07), Color(0.01, 0.01, 0.012), Basis(Vector3(1, 0, 0), -0.15), 1.0)
	for i in 3:
		for sx in [-1.0, 1.0]:
			k.sphere("matte", Vector3(sx * (0.085 - i * 0.02), 0.145, 0.15 + i * 0.04), 0.011, Color(0.01, 0.01, 0.012), 4, 2)
	k.kind = Kit.K_FABRIC
	var pl = [[0.47, -0.06, 0.07], [0.56, -0.11, 0.07], [0.62, -0.2, 0.062], [0.62, -0.3, 0.05], [0.57, -0.38, 0.038]]
	for q in pl:
		k.sphere("matte", Vector3(0, q[0], q[1]), q[2], tint, 7, 4, Vector3(0.7, 1.0, 1.0), false, tint.lightened(0.15))
	var head = k.instance("helmet")
	head.position = f + Vector3(0, 1.62, 0)
	root.add_child(head)
	var kg = Kit.new()
	kg.box("glow", Vector3(0, 0.262, 0.172), Vector3(0.2, 0.014, 0.03), Color(0.45, 1.0, 0.35), Basis(Vector3(1, 0, 0), -0.15), 1.0)
	var eyes = kg.instance("visor_glow")
	eyes.visible = false
	head.add_child(eyes)
	fx_suits.append([head, eyes, head.position])
	glow(at + Vector3(0, 2.0, 1.2), WARM, 0.5, 1.2, 3.5)


## Adds every light in pool_lights (kept to its own room) and every room's fill into the 3D texture
## mesh_kit.gd's matte shader looks up (Kit.set_pools; arena.gd hands it over).
func _bake_pools() -> void:
	var t0 = Time.get_ticks_msec()
	var data = PackedFloat32Array()
	data.resize(PX * PY * PZ * 4)
	var sy = C3 / PY
	for rb in room_boxes:
		var fill: Vector3 = room_fill.get(rb[0], Vector3.ZERO)
		if fill == Vector3.ZERO:
			continue
		var bx: AABB = rb[1]
		for iz in range(int(bx.position.z + MZ), int(bx.end.z + MZ)):
			for iy in range(int(ceil(bx.position.y / sy - 0.5)), int(floor(bx.end.y / sy - 0.5)) + 1):
				var row = ((iz * PY + iy) * PX) * 4
				for ix in range(int(bx.position.x + MX), int(bx.end.x + MX)):
					var i = row + ix * 4
					data[i] += fill.x
					data[i + 1] += fill.y
					data[i + 2] += fill.z
	for l in pool_lights:
		var at: Vector3 = l[0]
		var col: Vector3 = l[1]
		var r0: float = l[2]
		var reach: float = l[3]
		var lo = at - Vector3.ONE * reach
		var hi = at + Vector3.ONE * reach
		var best = INF
		for rb in room_boxes:
			var bx: AABB = rb[1]
			if bx.has_point(at) and bx.get_volume() < best:
				best = bx.get_volume()
				lo = Vector3(maxf(at.x - reach, bx.position.x), maxf(at.y - reach, bx.position.y), maxf(at.z - reach, bx.position.z))
				hi = Vector3(minf(at.x + reach, bx.end.x), minf(at.y + reach, bx.end.y), minf(at.z + reach, bx.end.z))
		var ix0 = clampi(int(floor(lo.x + MX)), 0, PX - 1)
		var ix1 = clampi(int(ceil(hi.x + MX)) - 1, 0, PX - 1)
		var iy0 = clampi(int(ceil(lo.y / sy - 0.5)), 0, PY - 1)
		var iy1 = clampi(int(floor(hi.y / sy - 0.5)), 0, PY - 1)
		var iz0 = clampi(int(floor(lo.z + MZ)), 0, PZ - 1)
		var iz1 = clampi(int(ceil(hi.z + MZ)) - 1, 0, PZ - 1)
		var rr = reach * reach
		var k0 = 1.0 / (r0 * r0)
		for iz in range(iz0, iz1 + 1):
			var dz = iz + 0.5 - MZ - at.z
			for iy in range(iy0, iy1 + 1):
				var dy = (iy + 0.5) * sy - at.y
				var d0 = dz * dz + dy * dy
				if d0 >= rr:
					continue
				var row = ((iz * PY + iy) * PX) * 4
				for ix in range(ix0, ix1 + 1):
					var dx = ix + 0.5 - MX - at.x
					var d2 = d0 + dx * dx
					if d2 >= rr:
						continue
					var w = 1.0 - d2 / rr
					var g = w * w / (1.0 + d2 * k0)
					var i = row + ix * 4
					data[i] += col.x * g
					data[i + 1] += col.y * g
					data[i + 2] += col.z * g
	var bytes = data.to_byte_array()
	var images: Array[Image] = []
	var n = PX * PY * 16
	for iz in PZ:
		images.append(Image.create_from_data(PX, PY, false, Image.FORMAT_RGBAF, bytes.slice(iz * n, (iz + 1) * n)))
	var tex = ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBAF, PX, PY, PZ, false, images)
	pool_tex = tex
	pool_org = Vector3(-MX, 0, -MZ)
	pool_size = Vector3(MX * 2.0, C3, MZ * 2.0)
	stat_bake_ms = Time.get_ticks_msec() - t0
