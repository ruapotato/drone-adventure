extends RefCounted
## Sutherlin Main Street: a few false-front storefronts along one street on
## the valley floor, a water tower, a grain elevator and a gas station.
## Doors and windows are open (no glass), so you can fly in the front door
## of a shop and out of its back window.
##
## Local frame: the street runs along x, y = 0 is the street surface, the
## north row of shops faces +z, the south row faces -z.

const U = preload("res://features/poi/sites/site_util.gd")
const Kit = preload("res://features/poi/poi_kit.gd")
const Breakable = preload("res://features/wanted/breakable.gd")

const TITLE := "Sutherlin"
const BLURB := "Main Street and the little town behind it: open garages, a ballpark, a steeple."
const BUILD_RANGE := 420.0
const FAR_RANGE := 1500.0
const DISCOVER_RADIUS := 45.0

const F := 7.5           # street half width + sidewalk: shop fronts stand here
const HALF := Vector2(46.0, 27.0)

const ASPHALT := Color("#3b3c3e")
const TRUCK_A := Color("#4f7fa6")
const TRUCK_B := Color("#b5482f")
const TIRE := Color("#1e1e1e")
const POLE := Color("#6a5340")
const WIRE := Color("#222222")
const PAINT := Color("#e9c64a")
const WALK := Color("#a9a59b")
const CONCRETE := Color("#9d9a92")
const TRIM := Color("#efe8d8")
const DOOR := Color("#5b3b28")
const WOOD := Color("#9b7651")
const WOOD_D := Color("#5d4430")
const STEEL := Color("#6c7379")
const SHELF := Color("#8a6644")
const ROOF_TAR := Color("#3f3d3b")
const AWN_R := Color("#b8463c")
const AWN_G := Color("#3f7a5a")
const AWN_B := Color("#3d5f8c")
const LAMP := Color("#fff0c8")
const NEON := Color("#ff5a7a")
const TANK := Color("#c7cdd0")
const LEG := Color("#8a9196")
const ELEV := Color("#b9bcb8")
const ELEV_D := Color("#9a9d99")
const RED := Color("#a63a2c")
const GOODS_A := Color("#c9a05a")
const GOODS_B := Color("#6f8f9c")
const GOODS_C := Color("#b5694a")

## [x0, x1, side (-1 north / +1 south), depth, eave, false-front top, wall colour, kind name, sign, awning]
const SHOPS := [
	[-38.0, -27.0, -1, 11.0, 7.2, 8.9, "#5f7d5b", "clap", "FEED & SEED", AWN_G],
	[-25.5, -16.5, -1, 10.0, 4.3, 5.9, "#9a4a3a", "brick", "CAFE", AWN_R],
	[-15.0, -5.0, -1, 11.0, 4.5, 6.1, "#c9b27a", "clap", "HARDWARE", AWN_B],
	[-3.5, 9.5, -1, 13.0, 6.6, 8.6, "#ddd2b6", "plaster", "THEATER", null],
	[-22.0, -13.0, 1, 10.0, 4.3, 5.8, "#e6dcc2", "plaster", "BAKERY", AWN_R],
	[-11.5, 0.5, 1, 11.0, 7.0, 8.7, "#8a3a2e", "brick", "MERCANTILE", AWN_G],
	[2.0, 11.0, 1, 10.0, 4.5, 5.7, "#9fb3c0", "clap", "POST OFFICE", null],
]
const MERC := 5          # index of the walk-through shop
## Town streets (features/town) leaving the north side: local x of their
## centrelines and their asphalt half width. The north sidewalk is cut and
## paved across each one, with a crosswalk over Main Street beside it.
const SIDE_STREETS := [15.75]
const SIDE_HW := 3.5
const TOWER := Vector3(24.0, 0.0, 17.0)
const ELEV_C := Vector3(27.0, 0.0, -22.0)


## The street in world space, for roads that continue it (features/roads):
## {"a": Vector3 (local -x end), "b": Vector3 (local +x end), at street
## level; "half_width": asphalt half width}.
static func street_line(site: Dictionary) -> Dictionary:
	var o: Vector3 = site.origin
	var ax = Basis(Vector3.UP, float(site.yaw)) * Vector3.RIGHT
	return {"a": o - ax * HALF.x, "b": o + ax * HALF.x, "half_width": 5.0}


static func find_site(xz: Vector2, mgr) -> Dictionary:
	var best = {}
	var best_score = INF
	for r in [0.0, 12.0, 24.0, 36.0]:
		for k in (1 if r == 0.0 else 8):
			var c = xz + Vector2.from_angle(k * TAU / 8.0) * r
			if not U.clear_of(c, HALF.length() * 0.7, mgr.KEEP_OUT):
				continue
			for yi in 8:
				var yaw = yi * PI / 8.0
				var st = U.rect_stats(c, yaw, HALF, 6)
				var wd = U.TQ.rect_water_distance(c, HALF + Vector2(6, 6), yaw, 4)
				var score = (st.max - st.min) + r * 0.02 + (100.0 if wd < 12.0 else 0.0)
				if score < best_score:
					best_score = score
					best = {"c": c, "yaw": yaw, "st": st}
	if best.is_empty():
		return {}
	var c: Vector2 = best.c
	var yaw: float = best.yaw
	var y = lerpf(best.st.median, best.st.max, 0.6) + 0.05
	var origin = Vector3(c.x, y, c.y)
	var edits = []
	var clears = []
	for i in 2:
		var lx = -HALF.x + HALF.x * (2 * i + 1) / 2.0
		var p = U.to_world(c, yaw, lx, 0.0)
		edits.append(U.flatten_job(Vector3(p.x, y, p.y), Vector2(HALF.x / 2.0, HALF.y), yaw, 5.0, 0.05, 6))
	for i in 3:
		var lx = -HALF.x + HALF.x * (2 * i + 1) / 3.0
		var p = U.to_world(c, yaw, lx, 0.0)
		clears.append(U.clear_rect(Vector3(p.x, y, p.y), Vector2(HALF.x / 3.0 + 2.0, HALF.y + 2.0), yaw, 2.0))
	return {"origin": origin, "yaw": yaw, "low": best.st.min - y, "marker": Vector3(0, 9, 0), "clear": clears}


static func build_far(b, site: Dictionary):
	for s in SHOPS:
		var z0 = s[2] * F
		var z1 = s[2] * (F + s[3])
		b.cube(s[0], s[1], 0, s[5], minf(z0, z1), maxf(z0, z1), Color(s[6]))
	b.cube(ELEV_C.x - 5, ELEV_C.x + 5, 0, 20, ELEV_C.z - 5, ELEV_C.z + 5, ELEV)
	b.cube(ELEV_C.x - 3, ELEV_C.x + 3, 20, 25, ELEV_C.z - 3, ELEV_C.z + 3, ELEV)
	b.cube(TOWER.x - 3.4, TOWER.x + 3.4, 15, 20.5, TOWER.z - 3.4, TOWER.z + 3.4, TANK)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			b.cube(TOWER.x + sx * 3.0 - 0.2, TOWER.x + sx * 3.0 + 0.2, 0, 15, TOWER.z + sz * 3.0 - 0.2, TOWER.z + sz * 3.0 + 0.2, LEG)


# --- Mapping for the two rows of shops (w = depth behind the shop front) ----------

static func _z(sgn: int, w: float) -> float:
	return sgn * (F + w)


static func _cube(b, sgn: int, x0: float, x1: float, y0: float, y1: float, w0: float, w1: float, col: Color, collide := true):
	var za = _z(sgn, w0)
	var zb = _z(sgn, w1)
	b.cube(x0, x1, y0, y1, minf(za, zb), maxf(za, zb), col, collide)


static func _side_wall(b, sgn: int, x: float, w0: float, w1: float, y0: float, y1: float, holes: Array, col: Color):
	var hz = []
	for h in holes:
		hz.append([minf(_z(sgn, h[0]), _z(sgn, h[1])), maxf(_z(sgn, h[0]), _z(sgn, h[1])), h[2], h[3]])
	b.wall_z(x, minf(_z(sgn, w0), _z(sgn, w1)), maxf(_z(sgn, w0), _z(sgn, w1)), y0, y1, 0.2, hz, col)


static func _shop(b, s: Array, idx: int, found: float) -> Dictionary:
	var x0: float = s[0]
	var x1: float = s[1]
	var sgn: int = s[2]
	var depth: float = s[3]
	var eave: float = s[4]
	var ff: float = s[5]
	var wall := Color(s[6])
	var xm = (x0 + x1) * 0.5
	var width = x1 - x0
	var fl = 0.15
	# Floor and foundation
	_cube(b, sgn, x0, x1, -found, fl, 0.0, depth, CONCRETE)
	# Front: door in the middle, a display window either side, upstairs windows.
	var door = [xm - 0.7, xm + 0.7, fl, fl + 2.45]
	var holes = [door]
	var ww = (width - 1.4) * 0.5 - 1.1
	if ww > 0.8:
		holes.append([x0 + 0.6, x0 + 0.6 + ww, 0.85, 2.7])
		holes.append([x1 - 0.6 - ww, x1 - 0.6, 0.85, 2.7])
	var two = eave > 6.0
	if two:
		for k in 3:
			var cx = x0 + width * (k + 0.5) / 3.0
			holes.append([cx - 0.6, cx + 0.6, 4.2, 5.7])
	b.wall_x(_z(sgn, 0.1), x0, x1, fl, ff, 0.2, holes, wall)
	# Trim: cornice at the false-front top, window and door frames.
	_cube(b, sgn, x0 - 0.15, x1 + 0.15, ff - 0.35, ff, -0.25, 0.25, TRIM, false)
	_cube(b, sgn, x0 - 0.1, x1 + 0.1, eave - 0.9, eave - 0.7, -0.15, 0.2, TRIM, false)
	for hole in holes:
		_cube(b, sgn, hole[0] - 0.1, hole[1] + 0.1, hole[3], hole[3] + 0.12, -0.06, 0.0, TRIM, false)
		_cube(b, sgn, hole[0] - 0.1, hole[0], hole[2], hole[3], -0.06, 0.0, TRIM, false)
		_cube(b, sgn, hole[1], hole[1] + 0.1, hole[2], hole[3], -0.06, 0.0, TRIM, false)
	var sills = holes.slice(1, 3) if ww > 0.8 else []
	# Display-window and upstairs glass (features/wanted): solid until shot
	# out (or flown through fast), then a jagged hole you can fly through.
	for hole in holes.slice(1):
		var hc = Vector3((hole[0] + hole[1]) * 0.5, (hole[2] + hole[3]) * 0.5, _z(sgn, 0.1))
		Breakable.add(b, "window", Transform3D(Basis() if sgn < 0 else Basis(Vector3.UP, PI), hc),
			{"ctx": "window", "half": Vector3((hole[1] - hole[0]) * 0.5, (hole[3] - hole[2]) * 0.5, 0.06), "visual": true, "solid": true})
	for hole in sills:
		_cube(b, sgn, hole[0] - 0.1, hole[1] + 0.1, hole[2] - 0.1, hole[2], -0.12, 0.0, TRIM, false)
	# Door leaf swung open inside.
	_cube(b, sgn, xm - 0.7, xm - 0.62, fl, fl + 2.4, 0.2, 1.4, DOOR)
	# Side walls (party walls between shops are fine: each shop has its own).
	_side_wall(b, sgn, x0 + 0.1, 0.0, depth, fl, eave, [], wall)
	_side_wall(b, sgn, x1 - 0.1, 0.0, depth, fl, eave, [], wall)
	# Back wall with the small back window (the walk-through exit).
	var back = [xm - 0.55, xm + 0.55, 1.1, 2.0]
	b.wall_x(_z(sgn, depth - 0.1), x0, x1, fl, eave, 0.2, [back, [x0 + 1.0, x0 + 2.0, fl, fl + 2.2]], wall)
	_cube(b, sgn, x0 + 1.0, x0 + 2.0, fl, fl + 2.2, depth - 0.12, depth - 0.06, DOOR)
	# Roof (flat, tar) behind the false front.
	_cube(b, sgn, x0, x1, eave, eave + 0.25, 0.1, depth, ROOF_TAR)
	_cube(b, sgn, x0, x1, eave + 0.25, eave + 0.7, depth - 0.2, depth, wall)
	# Upstairs floor for two-storey shops, with a stair hole at the back.
	if two:
		var za = _z(sgn, 0.3)
		var zb = _z(sgn, depth - 0.3)
		var zh0 = _z(sgn, depth - 3.5)
		var zh1 = _z(sgn, depth - 0.3)
		b.slab(3.6, 3.8, x0 + 0.2, x1 - 0.2, minf(za, zb), maxf(za, zb), [[x1 - 2.4, x1 - 0.3, minf(zh0, zh1), maxf(zh0, zh1)]], WOOD)
		for k in 8:
			var y = fl + k * 0.45
			_cube(b, sgn, x1 - 2.2, x1 - 0.4, y, y + 0.12, depth - 0.6 - k * 0.38, depth - 0.25 - k * 0.38, WOOD_D)
	# Interior: a counter along one side, shelves along the other, a lamp.
	_cube(b, sgn, x0 + 0.5, x0 + 1.2, fl, fl + 0.95, 2.0, depth - 2.5, WOOD)
	_cube(b, sgn, x0 + 0.45, x0 + 1.25, fl + 0.95, fl + 1.0, 1.95, depth - 2.45, WOOD_D)
	for k in 4:
		var y = fl + 0.4 + k * 0.6
		_cube(b, sgn, x1 - 0.75, x1 - 0.25, y, y + 0.05, 1.5, depth - 1.5, SHELF)
		var w = 1.6
		while w < depth - 1.8:
			var g = [GOODS_A, GOODS_B, GOODS_C][(k + int(w * 1.7) + idx) % 3]
			var hgt = 0.2 + fmod(w * 7.3 + k, 0.3)
			_cube(b, sgn, x1 - 0.7, x1 - 0.3, y + 0.05, y + 0.05 + hgt, w, w + 0.45, g, false)
			w += 0.6
	# Breakables on the counter (features/wanted).
	Breakable.counter(b, Vector3(x0 + 0.85, fl + 1.0, _z(sgn, 2.4)), Vector3(x0 + 0.85, fl + 1.0, _z(sgn, depth - 2.9)), idx * 31 + 5, "shop")
	_cube(b, sgn, x1 - 0.8, x1 - 0.2, fl, fl + 2.85, 1.45, 1.5, SHELF)
	_cube(b, sgn, x1 - 0.8, x1 - 0.2, fl, fl + 2.85, depth - 1.5, depth - 1.45, SHELF)
	var lamp_y = minf(eave, 3.6) - 0.5
	_cube(b, sgn, xm - 0.02, xm + 0.02, lamp_y + 0.1, minf(eave, 3.6), depth * 0.5 - 0.02, depth * 0.5 + 0.02, STEEL, false)
	b.cube(xm - 0.25, xm + 0.25, lamp_y - 0.02, lamp_y + 0.1, minf(_z(sgn, depth * 0.5 - 0.25), _z(sgn, depth * 0.5 + 0.25)), maxf(_z(sgn, depth * 0.5 - 0.25), _z(sgn, depth * 0.5 + 0.25)), LAMP, false, "glow")
	# Awning over the sidewalk, on two thin posts.
	if s[9] is Color:
		var awn: Color = s[9]
		var za = _z(sgn, 0.0)
		var zb = _z(sgn, -2.1)
		var a = rad_to_deg(atan2(0.5, 2.1)) * -sgn
		b.box(Vector3(width - 0.4, 0.06, 2.2), Vector3(xm, 3.05, (za + zb) * 0.5), awn, Vector3(a, 0, 0), true)
		for k in int(width / 0.8):
			var sx = x0 + 0.3 + k * 0.8
			if k % 2 == 0:
				b.box(Vector3(0.4, 0.02, 2.2), Vector3(sx + 0.2, 3.09, (za + zb) * 0.5), TRIM, Vector3(a, 0, 0), false)
		b.box(Vector3(width - 0.4, 0.25, 0.04), Vector3(xm, 2.72, zb), awn, Vector3.ZERO, false)
	# Sign on the false front
	var sign_z = _z(sgn, -0.05)
	var lab = b.label(s[8], Vector3(xm, (eave + ff) * 0.5 + 0.1, sign_z), 0.0 if sgn < 0 else 180.0, 0.011, Color(0.98, 0.95, 0.85))
	lab.visibility_range_end = 120.0
	return {"door": door, "back": back}


## An old pickup parked at the kerb (faces +x, or -x with `back`).
static func _pickup(b, p: Vector3, col: Color, back: bool):
	var s = -1.0 if back else 1.0
	b.cube(p.x - 2.6, p.x + 2.6, p.y + 0.45, p.y + 1.15, p.z - 0.95, p.z + 0.95, col)
	b.cube(p.x + s * 0.1 - 0.9, p.x + s * 0.1 + 0.9, p.y + 1.15, p.y + 1.95, p.z - 0.9, p.z + 0.9, col)
	b.cube(p.x + s * 0.1 - 0.85, p.x + s * 0.1 + 0.85, p.y + 1.3, p.y + 1.85, p.z - 0.92, p.z + 0.92, Color("#25303a"), false)
	b.cube(p.x + s * 2.6 - 0.05, p.x + s * 2.6 + 0.05, p.y + 0.55, p.y + 0.95, p.z - 0.8, p.z + 0.8, Color("#c8c8c8"), false)
	for wx in [-1.7, 1.7]:
		for wz in [-0.95, 0.95]:
			b.cube(p.x + wx - 0.38, p.x + wx + 0.38, p.y, p.y + 0.76, p.z + wz - 0.15, p.z + wz + 0.15, TIRE, false)
	# Bed with a couple of crates (behind the cab)
	b.cube(p.x - s * 2.55 - 0.05, p.x - s * 2.55 + 0.05, p.y + 1.15, p.y + 1.5, p.z - 0.95, p.z + 0.95, col, false)
	b.cube(p.x - s * 1.6 - 0.35, p.x - s * 1.6 + 0.35, p.y + 1.15, p.y + 1.6, p.z - 0.35, p.z + 0.35, GOODS_A, false)
	Breakable.add(b, "car", Transform3D(Basis(), p + Vector3(0, 1.0, 0)), {"ctx": "car", "half": Vector3(2.6, 1.0, 0.95)})


static func build(b, site: Dictionary) -> Dictionary:
	b.kinds = {
		ASPHALT: b.K_PLAIN, WALK: b.K_CONCRETE, CONCRETE: b.K_CONCRETE, TRIM: b.K_PAINTED_WOOD, DOOR: b.K_PAINTED_WOOD,
		WOOD: b.K_PLANKS, WOOD_D: b.K_WOOD, STEEL: b.K_METAL, SHELF: b.K_WOOD, ROOF_TAR: b.K_PLAIN, TRUCK_A: b.K_PAINTED_METAL, TRUCK_B: b.K_PAINTED_METAL, TIRE: b.K_PLAIN, POLE: b.K_WOOD,
		AWN_R: b.K_FABRIC, AWN_G: b.K_FABRIC, AWN_B: b.K_FABRIC, TANK: b.K_PAINTED_METAL, LEG: b.K_PAINTED_METAL,
		ELEV: b.K_CORRUGATED, ELEV_D: b.K_CORRUGATED, RED: b.K_PAINTED_METAL, GOODS_A: b.K_CARDBOARD,
		GOODS_B: b.K_PAINTED_METAL, GOODS_C: b.K_CARDBOARD,
	}
	for s in SHOPS:
		var kind = {"clap": b.K_CLAPBOARD, "brick": b.K_BRICK, "plaster": b.K_PLASTER}[s[7]]
		b.kinds[Color(s[6])] = kind
	var found = 3.0 - float(site.get("low", 0.0))
	var gaps = []
	var crystals = []
	# --- Street, sidewalks, curbs, centre line ------------------------------------
	b.cube(-HALF.x, HALF.x, -found, 0.0, -5.0, 5.0, ASPHALT)
	var x = -HALF.x + 1.0
	while x < HALF.x - 2.0:
		b.cube(x, x + 2.5, 0.0, 0.012, -0.08, 0.08, PAINT, false)
		x += 5.0
	for sgn in [-1, 1]:
		var runs = [[-HALF.x, HALF.x]]
		if sgn < 0:
			runs = []
			var x0 = -HALF.x
			for sx in SIDE_STREETS:
				runs.append([x0, sx - SIDE_HW - 0.3])
				x0 = sx + SIDE_HW + 0.3
				# The side street's mouth: asphalt to the back of the sidewalk.
				b.cube(sx - SIDE_HW - 0.3, sx + SIDE_HW + 0.3, -found, 0.0, -F, -5.0, ASPHALT)
				# Crosswalk over Main Street just east of the corner.
				var z = -4.6
				while z < 4.7:
					b.cube(sx + SIDE_HW + 1.2, sx + SIDE_HW + 4.0, 0.0, 0.012, z - 0.25, z + 0.25, TRIM, false)
					z += 1.0
				b.cube(sx - SIDE_HW, sx - 0.2, 0.0, 0.012, -5.6, -5.3, TRIM, false)   # stop line
			runs.append([x0, HALF.x])
		for rn in runs:
			b.cube(rn[0], rn[1], -found, 0.15, minf(sgn * 5.0, sgn * F), maxf(sgn * 5.0, sgn * F), WALK)
			b.cube(rn[0], rn[1], 0.0, 0.17, minf(sgn * 5.0, sgn * 5.2), maxf(sgn * 5.0, sgn * 5.2), CONCRETE, false)
		# Street lamps
		for lx in [-30.0, -10.0, 10.0, 30.0]:
			var lz = sgn * 5.6
			b.cube(lx - 0.08, lx + 0.08, 0.15, 4.6, lz - 0.08, lz + 0.08, STEEL)
			b.cube(lx - 0.05, lx + 0.05, 4.4, 4.5, minf(lz, lz - sgn * 1.2), maxf(lz, lz - sgn * 1.2), STEEL, false)
			b.cube(lx - 0.22, lx + 0.22, 4.15, 4.4, lz - sgn * 1.2 - 0.22, lz - sgn * 1.2 + 0.22, STEEL, false)
			b.glow(lx - 0.18, lx + 0.18, 4.1, 4.15, lz - sgn * 1.2 - 0.18, lz - sgn * 1.2 + 0.18, LAMP)
	# Benches
	for bx in [-20.0, 26.0]:
		b.cube(bx - 0.9, bx + 0.9, 0.55, 0.62, -6.9, -6.4, WOOD)
		b.cube(bx - 0.9, bx + 0.9, 0.62, 1.0, -6.95, -6.88, WOOD)
		for lx in [-0.8, 0.8]:
			b.cube(bx + lx - 0.04, bx + lx + 0.04, 0.15, 0.55, -6.85, -6.45, STEEL, false)

	# Parked pickups and telephone poles with sagging wires.
	_pickup(b, Vector3(-21.0, 0.0, 3.6), TRUCK_A, false)
	_pickup(b, Vector3(4.5, 0.0, -3.6), TRUCK_B, true)
	_pickup(b, Vector3(26.0, 0.0, 3.6), Color("#d8cfb0"), false)
	var poles = [-44.0, -22.0, 0.0, 22.0, 44.0]
	for px in poles:
		b.cube(px - 0.13, px + 0.13, -0.5, 8.6, 6.6, 6.86, POLE)
		b.cube(px - 0.08, px + 0.08, 7.9, 8.05, 5.9, 7.6, POLE)
		for wz in [6.0, 7.45]:
			b.cube(px - 0.05, px + 0.05, 8.05, 8.2, wz - 0.05, wz + 0.05, Color("#9fc3d0"), false)
	for k in poles.size() - 1:
		for wz in [6.0, 7.45]:
			var a = Vector3(poles[k], 8.15, wz)
			var c = Vector3(poles[k + 1], 8.15, wz)
			var m = (a + c) * 0.5 - Vector3(0, 0.6, 0)
			Kit.member(b, a, m, 0.025, 0.025, WIRE, false)
			Kit.member(b, m, c, 0.025, 0.025, WIRE, false)

	# --- Shops -----------------------------------------------------------------------
	var shop_info = []
	for i in SHOPS.size():
		shop_info.append(_shop(b, SHOPS[i], i, found))
	# Theater marquee: a lit box over the sidewalk.
	var th = SHOPS[3]
	var thx = (th[0] + th[1]) * 0.5
	b.cube(thx - 3.5, thx + 3.5, 3.2, 4.2, -F + 0.1, -F + 2.4, Color("#2f2b3a"))
	b.glow(thx - 3.4, thx + 3.4, 3.15, 3.2, -F + 0.2, -F + 2.3, LAMP)
	b.glow(thx - 3.45, thx + 3.45, 3.3, 4.1, -F + 2.4, -F + 2.42, Color("#ffe7a1"))
	var mq = b.label("NOW SHOWING\nTHE GREAT WHOOP", Vector3(thx, 3.7, -F + 2.45), 0.0, 0.006, Color(0.15, 0.1, 0.1))
	mq.outline_size = 0
	b.glow(thx - 0.3, thx + 0.3, 4.4, 8.2, -F - 0.5, -F - 0.3, NEON)

	# --- Gas station -------------------------------------------------------------------
	var gx0 = -38.0
	var gx1 = -26.5
	b.cube(gx0, gx1, -found, 0.12, F, F + 16.0, CONCRETE)
	b.cube(gx0 + 0.5, gx1 - 0.5, 4.4, 4.85, F + 1.0, F + 8.0, TRIM)
	b.cube(gx0 + 0.45, gx1 - 0.45, 4.6, 4.85, F + 0.95, F + 8.05, RED, false)
	for px in [gx0 + 1.5, gx1 - 1.5]:
		for pz in [F + 2.0, F + 7.0]:
			b.cube(px - 0.15, px + 0.15, 0.12, 4.4, pz - 0.15, pz + 0.15, TRIM)
	for px in [gx0 + 4.0, gx1 - 4.0]:
		b.cube(px - 0.9, px + 0.9, 0.12, 0.3, F + 3.8, F + 5.2, CONCRETE)
		for pz in [F + 4.1, F + 4.9]:
			b.cube(px - 0.3, px + 0.3, 0.3, 1.75, pz - 0.2, pz + 0.2, RED)
			b.glow(px - 0.2, px + 0.2, 1.3, 1.6, pz - 0.21, pz + 0.21, Color("#fff6d0"))
	b.glow(gx0 + 2.0, gx1 - 2.0, 4.35, 4.4, F + 3.0, F + 6.0, LAMP)
	# Kiosk
	b.wall_x(F + 10.0, gx0 + 1.0, gx1 - 3.0, 0.12, 3.4, 0.2, [[gx0 + 3.0, gx0 + 4.2, 0.12, 2.3], [gx0 + 5.0, gx1 - 3.6, 1.0, 2.4]], TRIM)
	b.wall_x(F + 15.0, gx0 + 1.0, gx1 - 3.0, 0.12, 3.4, 0.2, [[gx0 + 4.0, gx0 + 5.0, 1.2, 2.1]], TRIM)
	b.wall_z(gx0 + 1.0, F + 10.0, F + 15.0, 0.12, 3.4, 0.2, [], TRIM)
	b.wall_z(gx1 - 3.0, F + 10.0, F + 15.0, 0.12, 3.4, 0.2, [], TRIM)
	b.cube(gx0 + 0.7, gx1 - 2.7, 3.4, 3.65, F + 9.7, F + 15.3, RED)
	var gl = b.label("UMPQUA OIL", Vector3((gx0 + gx1 - 2.0) * 0.5, 3.53, F + 9.68), 180.0, 0.006, Color(1, 1, 1))
	gl.visibility_range_end = 90.0
	# Tall price sign
	b.cube(gx1 - 0.15, gx1 + 0.15, 0.12, 7.0, F + 0.6, F + 0.9, STEEL)
	b.cube(gx1 - 1.3, gx1 + 1.3, 6.0, 7.6, F + 0.65, F + 0.85, RED)
	var gs = b.label("GAS", Vector3(gx1, 6.8, F + 0.6), 180.0, 0.02, Color(1, 0.95, 0.8))
	gs.visibility_range_end = 150.0

	# --- Water tower --------------------------------------------------------------------
	var t = TOWER
	var leg_top = 15.0
	var corners = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var bot = t + Vector3(sx * 3.6, 0.0, sz * 3.6)
			var top = t + Vector3(sx * 2.6, leg_top, sz * 2.6)
			Kit.member(b, bot + Vector3(0, -1.0, 0), top, 0.3, 0.3, LEG)
			b.cube(bot.x - 0.5, bot.x + 0.5, -1.5, 0.3, bot.z - 0.5, bot.z + 0.5, CONCRETE)
			corners.append([bot, top])
	var tiers = [0.0, 5.0, 10.0, 14.2]
	var face = [[0, 1], [1, 3], [3, 2], [2, 0]]
	for k in tiers.size():
		var y = tiers[k]
		var f = y / leg_top
		for e in face:
			var pa = corners[e[0]][0].lerp(corners[e[0]][1], f)
			var pb = corners[e[1]][0].lerp(corners[e[1]][1], f)
			if k > 0:
				Kit.member(b, pa, pb, 0.18, 0.18, LEG)
			if k + 1 < tiers.size():
				var f2 = tiers[k + 1] / leg_top
				var pa2 = corners[e[0]][0].lerp(corners[e[0]][1], f2)
				var pb2 = corners[e[1]][0].lerp(corners[e[1]][1], f2)
				# Leave the street face of the bottom tier open (the walk-under).
				if k == 0 and (e == [2, 0] or e == [1, 3]):
					continue
				Kit.member(b, pa + Vector3(0, 0.2, 0), pb2 - Vector3(0, 0.2, 0), 0.06, 0.06, STEEL)
				Kit.member(b, pb + Vector3(0, 0.2, 0), pa2 - Vector3(0, 0.2, 0), 0.06, 0.06, STEEL)
	Kit.ring(b, t + Vector3(0, leg_top, 0), 3.4, 0.0, 5.5, 16, 0.12, TANK)
	b.cube(t.x - 3.3, t.x + 3.3, leg_top - 0.1, leg_top + 0.15, t.z - 3.3, t.z + 3.3, TANK)
	b.box(Vector3(4.6, 0.25, 4.6), t + Vector3(0, leg_top, 0), TANK, Vector3(0, 45, 0))
	Kit.cone(b, t + Vector3(0, leg_top + 5.5, 0), 3.65, 0.35, 0.0, 2.2, 16, 2, 0.1, TANK)
	b.cube(t.x - 0.25, t.x + 0.25, leg_top + 7.6, leg_top + 8.3, t.z - 0.25, t.z + 0.25, TANK)
	for k in 16:
		var a = (k + 0.5) * TAU / 16.0
		var d = Vector3(sin(a), 0, cos(a))
		b.box(Vector3(1.4, 0.06, 0.8), t + Vector3(0, leg_top + 0.2, 0) + d * 3.9, WOOD, Vector3(0, rad_to_deg(a), 0))
		b.box(Vector3(0.04, 1.0, 0.04), t + Vector3(0, leg_top + 0.7, 0) + d * 4.25, STEEL, Vector3.ZERO, false)
		b.box(Vector3(1.75, 0.05, 0.05), t + Vector3(0, leg_top + 1.2, 0) + d * 4.25, STEEL, Vector3(0, rad_to_deg(a), 0), false)
	var tl = b.label("SUTHERLIN", t + Vector3(0, leg_top + 3.0, -3.56), 180.0, 0.02, Color(0.15, 0.25, 0.4))
	tl.outline_size = 0
	tl.visibility_range_end = 250.0
	# Ladder up one leg
	var lb: Vector3 = corners[3][0]
	var lt: Vector3 = corners[3][1]
	Kit.member(b, lb + Vector3(0.35, 0, 0.35), lt + Vector3(0.35, 0, 0.35), 0.05, 0.05, STEEL, false)
	gaps.append(Kit.marked_gap(b, "tank", "Under the Tank", t + Vector3(0, (14.2 + 0.18 + leg_top - 0.1) * 0.5, -2.62),
		2.35, (leg_top - 0.1 - 14.2 - 0.18) * 0.5 - 0.05, 0.0, 20))

	# --- Grain elevator -----------------------------------------------------------------
	var e = ELEV_C
	var ex0 = e.x - 5.0
	var ex1 = e.x + 5.0
	var ez0 = e.z - 5.0
	var ez1 = e.z + 5.0
	b.cube(ex0 - 0.3, ex1 + 0.3, -found, 0.12, ez0 - 0.3, ez1 + 0.3, CONCRETE)
	var bay = [e.x - 2.0, e.x + 2.0, 0.12, 4.6]
	b.wall_x(ez1, ex0, ex1, 0.12, 20.0, 0.25, [bay], ELEV)
	b.wall_x(ez0, ex0, ex1, 0.12, 20.0, 0.25, [bay], ELEV)
	b.wall_z(ex0, ez0, ez1, 0.12, 20.0, 0.25, [], ELEV_D)
	b.wall_z(ex1, ez0, ez1, 0.12, 20.0, 0.25, [[e.z - 0.6, e.z + 0.6, 17.5, 18.7]], ELEV_D)
	# Drive-through bay: inner walls and ceiling
	b.wall_z(e.x - 2.1, ez0, ez1, 0.12, 4.6, 0.2, [], CONCRETE)
	b.wall_z(e.x + 2.1, ez0, ez1, 0.12, 4.6, 0.2, [], CONCRETE)
	b.cube(e.x - 2.2, e.x + 2.2, 4.6, 4.9, ez0, ez1, CONCRETE)
	b.cube(e.x - 0.6, e.x + 0.6, 0.1, 0.13, e.z - 1.5, e.z + 1.5, STEEL, false)  # grate
	b.cube(ex0 - 0.3, ex1 + 0.3, 20.0, 20.3, ez0 - 0.3, ez1 + 0.3, ELEV_D)
	# Headhouse on top
	var hh = [e.x - 2.5, e.x + 2.5, e.z - 3.0, e.z + 3.0]
	b.wall_x(hh[3], hh[0], hh[1], 20.3, 25.0, 0.2, [[e.x - 0.6, e.x + 0.6, 22.0, 23.2]], ELEV)
	b.wall_x(hh[2], hh[0], hh[1], 20.3, 25.0, 0.2, [[e.x - 0.6, e.x + 0.6, 22.0, 23.2]], ELEV)
	b.wall_z(hh[0], hh[2], hh[3], 20.3, 25.0, 0.2, [], ELEV_D)
	b.wall_z(hh[1], hh[2], hh[3], 20.3, 25.0, 0.2, [], ELEV_D)
	b.cube(hh[0] - 0.2, hh[1] + 0.2, 25.0, 25.25, hh[2] - 0.2, hh[3] + 0.2, ELEV_D)
	var el = b.label("UMPQUA GRAIN CO-OP", Vector3(e.x, 18.5, ez1 + 0.15), 0.0, 0.016, Color(0.6, 0.12, 0.1))
	el.outline_size = 0
	el.visibility_range_end = 220.0
	# Spout pipe from the headhouse down to a truck hopper, and a man-lift leg.
	Kit.log_xy(b, Vector3(e.x + 2.5, 23.0, e.z), Vector3(e.x + 11.0, 4.0, e.z + 2.0), 0.22, STEEL)
	b.cube(e.x + 10.2, e.x + 12.4, 0.12, 3.6, e.z + 0.8, e.z + 3.2, ELEV_D)
	b.cube(ex1 + 0.3, ex1 + 1.3, 0.12, 25.5, e.z - 3.5, e.z - 2.5, ELEV_D)
	gaps.append(Kit.marked_gap(b, "elevator", "Elevator Drive-Through", Vector3(e.x, 2.35, ez1 + 0.2), 1.95, 2.2, 0.0, 10))

	# --- Gaps, trial, crystals -----------------------------------------------------------
	var m = SHOPS[MERC]
	var mx = (m[0] + m[1]) * 0.5
	var mback = F + m[3] - 0.1
	gaps.append(Kit.marked_gap(b, "merc_window", "Mercantile Back Window", Vector3(mx, 1.55, mback + 0.15), 0.53, 0.43, 0.0, 20))
	var gates = [
		[Vector3(-HALF.x - 2.0, 2.4, 0.0), 1.5, Vector3(1, 0, 0)],
		[Vector3((gx0 + gx1) * 0.5, 2.3, F + 4.5), 1.3, Vector3(1, 0, 0)],
		[Vector3(-17.0, 2.4, 0.0), 1.4],
		[Vector3(mx, 1.45, F + 4.0), 0.85, Vector3(0, 0, 1)],
		[Vector3(mx, 1.55, F + m[3] + 2.5), 0.9, Vector3(0, 0, 1)],
		[TOWER + Vector3(0, 2.6, 0), 1.4, Vector3(0, 0, 1)],
		[ELEV_C + Vector3(0, 2.3, 0), 1.5, Vector3(0, 0, -1)],
	]
	var path = 0.0
	for i in range(1, gates.size()):
		path += (gates[i][0] as Vector3).distance_to(gates[i - 1][0])
	var trial = {"name": "Main Street Dash", "difficulty": 2, "par": snappedf(path / 3.4 + 4.0, 0.5), "gates": gates}
	crystals.append(["theater_booth", Vector3(thx, 5.4, -F - th[3] + 1.2), 30, 0.42, "Found it in the projection booth!"])
	crystals.append(["elevator_top", Vector3(e.x, 25.9, e.z), 35, 0.45, "On top of the grain elevator!"])
	crystals.append(["tank_catwalk", t + Vector3(-3.9, leg_top + 0.75, 0.0), 25, 0.4, "Up on the water tower catwalk."])
	crystals.append(["bakery", Vector3(-17.5, 0.55, F + 7.5), 15, 0.35, "Fresh from the bakery."])
	var probes = []
	for s in [SHOPS[3], SHOPS[MERC], SHOPS[0]]:
		var za = _z(s[2], 0.0)
		var zb = _z(s[2], s[3])
		probes.append(AABB(Vector3(s[0], 0.0, minf(za, zb)), Vector3(s[1] - s[0], s[4], absf(zb - za))))
	return {"gaps": gaps, "trial": trial, "crystals": crystals, "probe": probes,
		"ambient": Color(1.0, 0.9, 0.75), "ambient_energy": 0.55}
