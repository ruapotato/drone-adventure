extends RefCounted
## Calapooya Hills Vineyard: trellised rows running down a south-facing
## slope (Umpqua is wine country) and a little red tasting room at the
## bottom with barrel racks inside.
##
## Local frame: +z runs downhill (south-ish), rows run along z, y = 0 is the
## ground at the centre of the rows. Every post sits on the sampled ground.
##
## Whoop lines: the 2 m alleys between the rows; the row openings make a
## slalom (pairs of rows open at alternating ends); under the vines between
## the trunks; through the barrel wall inside the tasting room.

const U = preload("res://features/poi/sites/site_util.gd")
const Kit = preload("res://features/poi/poi_kit.gd")

const TITLE := "Calapooya Hills Vineyard"
const BLURB := "Slalom the trellis rows, then visit the tasting room."
const BUILD_RANGE := 380.0
const FAR_RANGE := 1200.0
const DISCOVER_RADIUS := 40.0

const ROWS := 12
const ROW_GAP := 2.6
const POSTS := 9
const POST_GAP := 5.5
const CANOPY_LO := 0.75
const CANOPY_HI := 1.85
const ROOM := Vector3(0.0, 0.0, 32.0)    # tasting room centre (y from the pad)
const ROOM_HALF := Vector2(6.0, 4.0)

const LEAF := Color("#4f7a36")
const LEAF_2 := Color("#5d8a3c")
const LEAF_3 := Color("#46702f")
const GRAPE := Color("#4b2a52")
const TRUNK := Color("#6b5038")
const POST := Color("#8c7556")
const WIRE := Color("#9aa0a4")
const RED := Color("#9b3a2e")
const RED_D := Color("#7d2d24")
const TRIM := Color("#efe7d6")
const ROOF := Color("#4f5552")
const STONE := Color("#8a877f")
const FLOOR := Color("#9a7b57")
const OAK := Color("#8a5a35")
const HOOP := Color("#3c3c3e")
const COUNTER := Color("#6e4a2e")
const LAMP := Color("#fff0c8")
const UMBRELLA := Color("#e8dcc0")


static func row_x(i: int) -> float:
	return -ROW_GAP * (ROWS - 1) * 0.5 + i * ROW_GAP


static func post_z(j: int) -> float:
	return -POST_GAP * (POSTS - 1) * 0.5 + j * POST_GAP


## Segment left open in row i (pairs of rows share it, alternating ends).
static func opening(i: int) -> int:
	return 2 if (i / 2) % 2 == 0 else 5


static func find_site(xz: Vector2, mgr) -> Dictionary:
	var best = {}
	var best_score = INF
	for r in [0.0, 10.0, 20.0, 30.0, 40.0]:
		for k in (1 if r == 0.0 else 8):
			var c = xz + Vector2.from_angle(k * TAU / 8.0) * r
			if not U.clear_of(c, 35.0, mgr.KEEP_OUT):
				continue
			var gx = U.h(c.x + 10, c.y) - U.h(c.x - 10, c.y)
			var gz = U.h(c.x, c.y + 10) - U.h(c.x, c.y - 10)
			var down = Vector2(-gx, -gz)
			var slope = down.length() / 20.0
			if slope < 0.05 or slope > 0.32:
				continue
			down = down.normalized()
			# South-facing: downhill points to +z (Godot: -z is north).
			var south = down.y
			if south < 0.6:
				continue
			var yaw = atan2(down.x, down.y)
			var y0 = U.h(c.x, c.y)
			# Residual from the plane over the rows: smooth slopes only.
			var res = 0.0
			for lx in [-15.0, 0.0, 15.0]:
				for lz in [-22.0, 0.0, 22.0]:
					var p = U.to_world(c, yaw, lx, lz)
					res = maxf(res, absf(U.hv(p) - (y0 - slope * lz)))
			var wd = U.TQ.water_distance(c.x, c.y)
			var score = res + r * 0.02 + (1.0 - south) * 2.0 + (50.0 if wd < 30.0 else 0.0)
			if score < best_score:
				best_score = score
				best = {"c": c, "yaw": yaw, "y": y0}
	if best.is_empty():
		return {}
	var c: Vector2 = best.c
	var yaw: float = best.yaw
	var y0: float = best.y
	var post_h = []
	for i in ROWS:
		var col = []
		for j in POSTS:
			col.append(U.hv(U.to_world(c, yaw, row_x(i), post_z(j))) - y0)
		post_h.append(col)
	var rc = U.to_world(c, yaw, ROOM.x, ROOM.z)
	var rs = U.rect_stats(rc, yaw, ROOM_HALF + Vector2(3.0, 3.0), 4)
	var room_y = lerpf(rs.median, rs.max, 0.7)
	var origin = Vector3(c.x, y0, c.y)
	return {
		"origin": origin, "yaw": yaw, "post_h": post_h, "room_y": room_y - y0, "room_low": rs.min - y0,
		"marker": Vector3(0, 4.0, 8.0),
		"clear": [U.clear_rect(origin, Vector2(18.0, 26.0), yaw, 1.0),
			U.clear_rect(Vector3(rc.x, room_y, rc.y), ROOM_HALF + Vector2(5.0, 5.0), yaw, 2.0)],
	}


static func build_far(b, site: Dictionary):
	var ph: Array = site.post_h
	for i in ROWS:
		var p0 = Vector3(row_x(i), ph[i][0] + 1.3, post_z(0))
		var p1 = Vector3(row_x(i), ph[i][POSTS - 1] + 1.3, post_z(POSTS - 1))
		Kit.member(b, p0, p1, 0.6, 1.1, LEAF, false)
	var ry: float = site.room_y
	b.cube(-6, 6, ry, ry + 3.6, ROOM.z - 4, ROOM.z + 4, RED)
	Kit.gable_roof_at(b, -6, 6, ROOM.z, 4.0, ry + 3.6, ry + 5.4, 0.3, 0.4, 0.15, ROOF)


static func ground(site: Dictionary, i: int, z: float) -> float:
	var ph: Array = site.post_h[i]
	var f = clampf((z - post_z(0)) / POST_GAP, 0.0, POSTS - 1.001)
	var j = int(f)
	return lerpf(ph[j], ph[j + 1], f - j)


static func build(b, site: Dictionary) -> Dictionary:
	b.kinds = {
		LEAF: b.K_HAY, LEAF_2: b.K_HAY, LEAF_3: b.K_HAY, TRUNK: b.K_WOOD, POST: b.K_WOOD, WIRE: b.K_METAL,
		RED: b.K_SIDING, RED_D: b.K_SIDING, TRIM: b.K_PAINTED_WOOD, ROOF: b.K_CORRUGATED, STONE: b.K_STONE,
		FLOOR: b.K_PLANKS, OAK: b.K_WOOD, HOOP: b.K_METAL, COUNTER: b.K_WOOD, UMBRELLA: b.K_FABRIC,
	}
	var ph: Array = site.post_h
	var gaps = []
	var crystals = []
	var under_row = 6
	var under_seg = 6
	# --- Trellis rows ---------------------------------------------------------------
	for i in ROWS:
		var x = row_x(i)
		for j in POSTS:
			var z = post_z(j)
			var g: float = ph[i][j]
			var end = j == 0 or j == POSTS - 1
			var w = 0.14 if end else 0.09
			b.cube(x - w, x + w, g - 0.6, g + 2.0, z - w, z + w, POST)
			if end:
				var out = -1.0 if j == 0 else 1.0
				Kit.member(b, Vector3(x, g + 1.9, z), Vector3(x, g - 0.1, z + out * 1.6), 0.03, 0.03, WIRE, false)
		for j in POSTS - 1:
			if j == opening(i):
				continue
			var za = post_z(j) + 0.12
			var zb = post_z(j + 1) - 0.12
			var ga = ground(site, i, za)
			var gb = ground(site, i, zb)
			var mid = (CANOPY_LO + CANOPY_HI) * 0.5
			var leaf = [LEAF, LEAF_2, LEAF_3][(i * 7 + j * 3) % 3]
			Kit.member(b, Vector3(x, ga + mid, za), Vector3(x, gb + mid, zb), 0.55, CANOPY_HI - CANOPY_LO, leaf)
			# A shaggier top, offset a little.
			Kit.member(b, Vector3(x + 0.04, ga + CANOPY_HI + 0.08, za + 0.4), Vector3(x + 0.04, gb + CANOPY_HI + 0.08, zb - 0.4), 0.38, 0.2, leaf, false)
			# Trunks and grape clusters
			var n = 5
			for k in n:
				var t = (k + 0.5) / n
				var z = lerpf(za, zb, t)
				var gz = lerpf(ga, gb, t)
				var skip = i == under_row and j == under_seg and (k == 2)
				if not skip:
					b.cube(x - 0.04, x + 0.04, gz - 0.3, gz + CANOPY_LO + 0.05, z - 0.04, z + 0.04, TRUNK, false)
				if k % 2 == 0:
					var sx = 0.3 if (k + i + j) % 4 < 2 else -0.3
					b.cube(x + sx - 0.07, x + sx + 0.07, gz + CANOPY_LO - 0.04, gz + CANOPY_LO + 0.2, z - 0.07, z + 0.07, GRAPE, false)
			# Wire along the fruit zone
			Kit.member(b, Vector3(x, ga + CANOPY_LO, za - 0.1), Vector3(x, gb + CANOPY_LO, zb + 0.1), 0.012, 0.012, WIRE, false)
	# "Under the vines": between two trunks under one row's canopy.
	var uz = lerpf(post_z(under_seg) + 0.12, post_z(under_seg + 1) - 0.12, 0.5)
	var ug = ground(site, under_row, uz)
	gaps.append(Kit.marked_gap(b, "under_vines", "Under the Vines", Vector3(row_x(under_row), ug + 0.42, uz), 0.42, 0.24, PI * 0.5, 25))

	# --- Tasting room ------------------------------------------------------------------
	var ry: float = site.room_y
	var rz = ROOM.z
	var found = ry - float(site.room_low) + 2.0
	var x0 = -ROOM_HALF.x
	var x1 = ROOM_HALF.x
	var z0 = rz - ROOM_HALF.y
	var z1 = rz + ROOM_HALF.y
	b.cube(x0 - 0.3, x1 + 0.3, ry - found, ry + 0.2, z0 - 0.3, z1 + 0.3, STONE)
	b.cube(x0, x1, ry + 0.2, ry + 0.3, z0, z1, FLOOR)
	var door = [-1.5, 1.5, ry + 0.3, ry + 3.0]
	b.wall_x(z0, x0, x1, ry + 0.3, ry + 3.6, 0.2, [door, [x0 + 1.0, x0 + 2.4, ry + 1.2, ry + 2.4], [x1 - 2.4, x1 - 1.0, ry + 1.2, ry + 2.4]], RED)
	b.wall_x(z1, x0, x1, ry + 0.3, ry + 3.6, 0.2, [door, [x0 + 1.0, x0 + 2.4, ry + 1.2, ry + 2.4], [x1 - 2.4, x1 - 1.0, ry + 1.2, ry + 2.4]], RED)
	b.wall_z(x0, z0, z1, ry + 0.3, ry + 3.6, 0.2, [[rz - 0.6, rz + 0.6, ry + 1.3, ry + 2.3]], RED)
	b.wall_z(x1, z0, z1, ry + 0.3, ry + 3.6, 0.2, [], RED)
	Kit.gable_wall_at(b, x0, rz, ROOM_HALF.y, ry + 3.6, ry + 5.4, 0.2, [], RED)
	Kit.gable_wall_at(b, x1, rz, ROOM_HALF.y, ry + 3.6, ry + 5.4, 0.2, [[rz - 0.4, rz + 0.4, ry + 4.0, ry + 4.6]], RED)
	Kit.gable_roof_at(b, x0, x1, rz, ROOM_HALF.y, ry + 3.6, ry + 5.4, 0.4, 0.5, 0.15, ROOF)
	for zz in [z0, z1]:
		var u = x0 + 0.5
		while u < x1:
			if absf(u) > 1.7:
				b.cube(u - 0.04, u + 0.04, ry + 0.3, ry + 3.5, zz - 0.14 if zz < rz else zz + 0.1, zz - 0.1 if zz < rz else zz + 0.14, RED_D, false)
			u += 0.9
	# Door trim and open door leaves
	for zz in [z0, z1]:
		var o = -0.12 if zz < rz else 0.12
		b.cube(-1.62, 1.62, ry + 3.0, ry + 3.15, zz + o - 0.03, zz + o + 0.03, TRIM, false)
		for sx in [-1.0, 1.0]:
			b.cube(sx * 1.5 - 0.06, sx * 1.5 + 0.06, ry + 0.3, ry + 3.0, zz + o - 0.03, zz + o + 0.03, TRIM, false)
			b.box(Vector3(0.08, 2.65, 1.5), Vector3(sx * 2.2, ry + 1.65, zz + o * 7.0), RED_D, Vector3(0, sx * 15.0, 0))
	var sign_l = b.label("CALAPOOYA HILLS\nTASTING ROOM", Vector3(0, ry + 4.3, z1 + 0.13), 0.0, 0.006, Color(0.98, 0.94, 0.85))
	sign_l.visibility_range_end = 70.0
	# Barrel racks along the end walls, and a barrel wall across the middle with a gap.
	for sx in [-1.0, 1.0]:
		for row in 2:
			for k in 6:
				var bz = z0 + 0.8 + k * 1.05
				_barrel(b, Vector3(sx * (ROOM_HALF.x - 0.7), ry + 0.66 + row * 0.7, bz))
	for row in 3:
		for k in 6:
			var bz = z0 + 1.0 + k * 1.0
			if row == 1 and (k == 2 or k == 3):
				continue
			_barrel(b, Vector3(-2.4, ry + 0.66 + row * 0.7, bz), true)
	b.cube(-2.8, -2.0, ry + 1.72, ry + 1.77, z0 + 1.6, z0 + 4.4, OAK)
	gaps.append(Kit.marked_gap(b, "barrels", "Barrel Tunnel", Vector3(-2.4, ry + 1.36, rz - 0.5), 0.75, 0.27, PI * 0.5, 20))
	b.cube(1.0, 4.0, ry + 0.3, ry + 1.35, rz + 1.6, rz + 2.3, COUNTER)
	b.cube(0.9, 4.1, ry + 1.35, ry + 1.42, rz + 1.5, rz + 2.4, OAK)
	for lx in [-3.5, 2.5]:
		b.cube(lx - 0.02, lx + 0.02, ry + 3.0, ry + 5.0, rz - 0.02, rz + 0.02, HOOP, false)
		b.glow(lx - 0.2, lx + 0.2, ry + 2.9, ry + 3.0, rz - 0.2, rz + 0.2, LAMP)
	# Covered deck on the downhill side, with tables and umbrellas.
	b.cube(x0, x1, ry - 0.5, ry + 0.25, z1, z1 + 3.5, STONE)
	b.cube(x0, x1, ry + 0.25, ry + 0.32, z1, z1 + 3.5, FLOOR)
	for tx in [-3.5, 0.0, 3.5]:
		b.cube(tx - 0.45, tx + 0.45, ry + 1.05, ry + 1.1, z1 + 1.3, z1 + 2.2, OAK)
		b.cube(tx - 0.04, tx + 0.04, ry + 0.32, ry + 2.4, z1 + 1.71, z1 + 1.79, HOOP, false)
		Kit.cone(b, Vector3(tx, ry + 2.25, z1 + 1.75), 1.2, 0.08, 0.0, 0.45, 8, 1, 0.04, UMBRELLA, false)
	# Entrance arch at the bottom of the rows.
	var az = post_z(POSTS - 1) + 3.0
	var ag = ground(site, ROWS / 2, az)
	for sx in [-1.0, 1.0]:
		b.cube(sx * 1.6 - 0.12, sx * 1.6 + 0.12, ag - 0.5, ag + 3.2, az - 0.12, az + 0.12, POST)
	b.cube(-2.1, 2.1, ag + 3.0, ag + 3.25, az - 0.15, az + 0.15, POST)
	b.cube(-1.5, 1.5, ag + 2.45, ag + 2.95, az - 0.05, az + 0.05, Color("#3d2e22"), false)
	var al = b.label("CALAPOOYA HILLS VINEYARD", Vector3(0, ag + 2.7, az + 0.07), 0.0, 0.0034, Color(0.95, 0.88, 0.6))
	al.visibility_range_end = 50.0
	var al2 = b.label("CALAPOOYA HILLS VINEYARD", Vector3(0, ag + 2.7, az - 0.07), 180.0, 0.0034, Color(0.95, 0.88, 0.6))
	al2.visibility_range_end = 50.0
	gaps.append(Kit.marked_gap(b, "arch", "Vineyard Arch", Vector3(0, ag + 1.2, az), 1.4, 1.15, 0.0, 10))

	# --- Time trial: the slalom ------------------------------------------------------------
	var gates = []
	var seg_mid = func(j): return (post_z(j) + post_z(j + 1)) * 0.5
	var z_start = seg_mid.call(opening(0))
	gates.append([Vector3(row_x(0) - 3.2, ground(site, 0, z_start) + 1.4, z_start), 1.0, Vector3(1, 0, 0)])
	for p in ROWS / 2:
		var i = p * 2
		var zm = seg_mid.call(opening(i))
		var xm = (row_x(i) + row_x(i + 1)) * 0.5
		gates.append([Vector3(xm, ground(site, i, zm) + 1.3, zm), 0.8, Vector3(1, 0, 0)])
	var z_end = seg_mid.call(opening(ROWS - 1))
	gates.append([Vector3(row_x(ROWS - 1) + 3.2, ground(site, ROWS - 1, z_end) + 1.4, z_end), 1.0, Vector3(1, 0, 0)])
	var path = 0.0
	for i in range(1, gates.size()):
		var a: Vector3 = gates[i - 1][0]
		var c: Vector3 = gates[i][0]
		path += absf(c.x - a.x) + absf(c.z - a.z)
	var trial = {"name": "Pinot Slalom", "difficulty": 2, "par": snappedf(path / 3.0 + 4.0, 0.5), "gates": gates}

	# --- Hidden crystals ---------------------------------------------------------------------
	crystals.append(["barrel_rack", Vector3(ROOM_HALF.x - 0.7, ry + 2.25, z0 + 0.8 + 5 * 1.05), 30, 0.4, "Hidden on top of the barrel rack!"])
	crystals.append(["top_post", Vector3(row_x(ROWS - 1), ph[ROWS - 1][0] + 2.35, post_z(0)), 20, 0.4, "On the very top post of the vineyard."])
	crystals.append(["under_canopy", Vector3(row_x(2) + 1.3, ground(site, 2, post_z(7) + 2.75) + 0.35, post_z(7) + 2.75), 25, 0.35, "Low between the rows. Nice!"])
	return {
		"gaps": gaps, "trial": trial, "crystals": crystals,
		"probe": AABB(Vector3(x0, ry, z0), Vector3(x1 - x0, 5.4, z1 - z0)),
		"ambient": Color(1.0, 0.88, 0.72), "ambient_energy": 0.55,
	}


## An oak wine barrel lying along z (or along x with `across`).
static func _barrel(b, c: Vector3, across := false):
	var d = Vector3(0.45, 0, 0) if across else Vector3(0, 0, 0.45)
	Kit.log_xy(b, c - d, c + d, 0.33, OAK, true)
	for t in [-0.6, 0.6]:
		var hc = c + d * t
		var hd = d.normalized() * 0.03
		Kit.log_xy(b, hc - hd, hc + hd, 0.345, HOOP, false)
