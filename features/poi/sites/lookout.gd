extends RefCounted
## Illahee Rock Lookout: a Forest Service fire lookout on the highest summit
## east of the valley. A 12 m timber tower with zig-zag stairs inside, an
## L-4 style cab with windows all round, a catwalk, a fire finder on its
## pedestal, a lightning rod. A long climb for an underpowered whoop, and a
## reward for landing on the catwalk. Visible from the whole valley.
##
## Local frame: y = 0 is the (flattened) summit, the cab door faces -z.

const U = preload("res://features/poi/sites/site_util.gd")
const Kit = preload("res://features/poi/poi_kit.gd")

const TITLE := "Illahee Rock Lookout"
const BLURB := "A long climb. Land on the catwalk and take in the view."
const BUILD_RANGE := 420.0
const FAR_RANGE := 2600.0
const DISCOVER_RADIUS := 40.0

const TOP := 12.0          # cab floor
const LEG_TOP := 2.4
const LEG_BOT := 3.6
const CAB := 2.3           # cab half width
const WALK := 3.5          # catwalk half width
const WIN_Y0 := 13.25
const WIN_Y1 := 14.65
const EAVE := 14.95

const TIMBER := Color("#7a6248")
const TIMBER_D := Color("#5a4632")
const CAB_C := Color("#d9d2bf")
const TRIM := Color("#3f5f4a")
const ROOF := Color("#55605a")
const PLANK := Color("#8f7656")
const CONCRETE := Color("#9b988f")
const STEEL := Color("#5f666b")
const GLASS_G := Color("#9fe0b0")
const BRASS := Color("#c9a24a")
const BLANKET := Color("#7b3b33")
const LAMP := Color("#ffe2a0")
const SIGN := Color("#6b4a2b")


static func find_site(xz: Vector2, mgr) -> Dictionary:
	var best = xz
	var best_h = -INF
	var r = 0.0
	while r <= 80.0:
		var n = 1 if r == 0.0 else maxi(8, int(TAU * r / 8.0))
		for k in n:
			var p = xz + Vector2.from_angle(k * TAU / n) * r
			if not U.clear_of(p, 20.0, mgr.KEEP_OUT):
				continue
			var hgt = U.hv(p)
			if hgt > best_h:
				best_h = hgt
				best = p
		r += 8.0
	var st = U.rect_stats(best, 0.0, Vector2(5.0, 5.0), 4)
	var y = st.median + 0.05
	# Face the cab door toward the spawn pad / the valley.
	var to_home = Vector2(-13.5, 43.2) - best
	var yaw = atan2(-to_home.x, -to_home.y)
	var origin = Vector3(best.x, y, best.y)
	return {
		"origin": origin, "yaw": yaw, "low": st.min - y, "marker": Vector3(0, TOP + 3.0, 0),
		"clear": [U.clear_rect(origin, Vector2(8.0, 8.0), yaw, 3.0)],
	}


static func build_far(b, _site: Dictionary):
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Kit.member(b, Vector3(sx * LEG_BOT, 0, sz * LEG_BOT), Vector3(sx * LEG_TOP, TOP, sz * LEG_TOP), 0.5, 0.5, TIMBER_D, false)
	b.cube(-WALK, WALK, TOP - 0.3, TOP, -WALK, WALK, TIMBER_D)
	b.cube(-CAB, CAB, TOP, EAVE, -CAB, CAB, CAB_C)
	Kit.cone(b, Vector3(0, EAVE, 0), CAB + 0.7, 0.2, 0.0, 1.7, 4, 1, 0.2, ROOF, false, [], -PI * 0.25)


static func build(b, site: Dictionary) -> Dictionary:
	b.kinds = {
		TIMBER: b.K_WOOD, TIMBER_D: b.K_WOOD, CAB_C: b.K_CLAPBOARD, TRIM: b.K_PAINTED_WOOD, ROOF: b.K_CORRUGATED,
		PLANK: b.K_PLANKS, CONCRETE: b.K_CONCRETE, STEEL: b.K_METAL, BRASS: b.K_METAL, BLANKET: b.K_FABRIC,
		SIGN: b.K_PAINTED_WOOD,
	}
	var found = 2.0 - float(site.get("low", 0.0))
	var gaps = []
	var crystals = []

	# --- Tower: four battered legs on concrete piers, girts and X braces -----------------
	var corners = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var bot = Vector3(sx * LEG_BOT, 0.0, sz * LEG_BOT)
			var top = Vector3(sx * LEG_TOP, TOP, sz * LEG_TOP)
			Kit.member(b, bot - (top - bot).normalized() * 0.6, top, 0.32, 0.32, TIMBER_D)
			b.cube(bot.x - 0.45, bot.x + 0.45, -found, 0.35, bot.z - 0.45, bot.z + 0.45, CONCRETE)
			corners.append([bot, top])
	var faces = [[0, 1], [1, 3], [3, 2], [2, 0]]   # x-, z+, x+, z-
	var levels = [0.4, 2.0, 4.0, 8.0, TOP - 0.3]
	for li in levels.size():
		var f = levels[li] / TOP
		for fi in faces.size():
			var e = faces[fi]
			var pa = corners[e[0]][0].lerp(corners[e[0]][1], f)
			var pb = corners[e[1]][0].lerp(corners[e[1]][1], f)
			# The 2 m girt only on the downhill/front face (it frames the low gap).
			if li == 1 and fi != 3:
				continue
			Kit.member(b, pa, pb, 0.16, 0.2, TIMBER)
	for ti in [[2.0, 4.0], [4.0, 8.0], [8.0, TOP - 0.3], [0.4, 4.0]]:
		for fi in faces.size():
			if ti == [2.0, 4.0] and fi != 3:
				continue
			if ti == [0.4, 4.0] and fi == 3:
				continue
			if ti == [2.0, 4.0]:
				continue  # the open bay between the 2 m and 4 m girts (a gap)
			var e = faces[fi]
			var f0 = ti[0] / TOP
			var f1 = ti[1] / TOP
			var a0 = corners[e[0]][0].lerp(corners[e[0]][1], f0)
			var b0 = corners[e[1]][0].lerp(corners[e[1]][1], f0)
			var a1 = corners[e[0]][0].lerp(corners[e[0]][1], f1)
			var b1 = corners[e[1]][0].lerp(corners[e[1]][1], f1)
			Kit.member(b, a0, b1, 0.1, 0.12, TIMBER)
			Kit.member(b, b0, a1, 0.1, 0.12, TIMBER)
	var fz = -(LEG_BOT - (LEG_BOT - LEG_TOP) * 3.0 / TOP)
	gaps.append(Kit.marked_gap(b, "low_bay", "Tower Bay", Vector3(0, 3.0, fz - 0.05), 2.7, 0.75, 0.0, 10))

	# --- Stairs: six flights zig-zagging up the core, landings, the trapdoor ---------------
	var flights = 6
	var rise = TOP / flights
	for k in flights:
		var y0 = k * rise
		var y1 = y0 + rise
		var zc = -0.9 if k % 2 == 0 else 0.3
		var xa = -1.5 if k % 2 == 0 else 1.5
		var xb = -xa
		var p0 = Vector3(xa, y0, zc)
		var p1 = Vector3(xb, y1, zc)
		for sz in [-0.42, 0.42]:
			Kit.member(b, p0 + Vector3(0, -0.15, sz), p1 + Vector3(0, -0.15, sz), 0.06, 0.25, TIMBER_D)
		for s in 9:
			var p = p0.lerp(p1, (s + 0.5) / 9.0)
			b.cube(p.x - 0.13, p.x + 0.13, p.y - 0.04, p.y, zc - 0.4, zc + 0.4, PLANK)
		if k + 1 < flights:
			var lx = xb
			b.cube(minf(lx, lx + signf(lx) * 0.9), maxf(lx, lx + signf(lx) * 0.9), y1 - 0.08, y1, -1.4, 0.8, PLANK)
			b.cube(lx + signf(lx) * 0.85, lx + signf(lx) * 0.95, y1, y1 + 1.0, -1.4, 0.8, TIMBER_D, false)
	# Floor framing under the cab
	for k in 5:
		var x = -WALK + 0.2 + k * (WALK * 2.0 - 0.4) / 4.0
		b.cube(x - 0.1, x + 0.1, TOP - 0.45, TOP - 0.15, -WALK, WALK, TIMBER)

	# --- Platform, catwalk, railing ---------------------------------------------------------
	var hatch = [0.55, 1.55, -0.1, 0.7]   # x0, x1, z0, z1 (where the top flight arrives)
	b.slab(TOP - 0.15, TOP, -WALK, WALK, -WALK, WALK, [hatch], PLANK)
	b.cube(hatch[0] - 0.05, hatch[0] + 0.05, TOP, TOP + 0.85, hatch[2], hatch[3], PLANK, false)  # trapdoor leaf, open
	gaps.append({"id": "trapdoor", "name": "Trapdoor", "xf": Transform3D(Basis(Vector3.RIGHT, -PI * 0.5),
		Vector3((hatch[0] + hatch[1]) * 0.5, TOP - 0.05, (hatch[2] + hatch[3]) * 0.5)), "hw": 0.45, "hh": 0.36, "reward": 25})
	Kit.gap_marker(b, gaps[-1].xf, 0.45, 0.36)
	var p = -WALK + 0.06
	while p <= WALK:
		for s in [-1.0, 1.0]:
			b.cube(p - 0.05, p + 0.05, TOP, TOP + 1.05, s * WALK - 0.12, s * WALK, TIMBER_D)
			b.cube(s * WALK - 0.12 if s > 0 else -WALK, s * WALK if s > 0 else -WALK + 0.12, TOP, TOP + 1.05, p - 0.05, p + 0.05, TIMBER_D)
		p += 1.4
	for s in [-1.0, 1.0]:
		for ry in [TOP + 0.55, TOP + 1.05]:
			b.cube(-WALK, WALK, ry - 0.04, ry + 0.04, s * WALK - 0.1, s * WALK - 0.02, TIMBER, ry > TOP + 1.0)
			b.cube(s * WALK - 0.1, s * WALK - 0.02, ry - 0.04, ry + 0.04, -WALK, WALK, TIMBER, ry > TOP + 1.0)

	# --- Cab: windows all round (open), door on the -z side ----------------------------------
	var win_holes_x = []
	var win_holes_z = []
	for k in 4:
		var u0 = -CAB + 0.15 + k * (CAB * 2.0 - 0.3) / 4.0 + 0.06
		var u1 = u0 + (CAB * 2.0 - 0.3) / 4.0 - 0.12
		win_holes_x.append([u0, u1, WIN_Y0, WIN_Y1])
		win_holes_z.append([u0, u1, WIN_Y0, WIN_Y1])
	var door = [-1.4, -0.6, TOP, TOP + 2.05]
	b.wall_x(-CAB, -CAB, CAB, TOP, EAVE, 0.12, win_holes_x + [door], CAB_C)
	b.wall_x(CAB, -CAB, CAB, TOP, EAVE, 0.12, win_holes_x, CAB_C)
	b.wall_z(-CAB, -CAB, CAB, TOP, EAVE, 0.12, win_holes_z, CAB_C)
	b.wall_z(CAB, -CAB, CAB, TOP, EAVE, 0.12, win_holes_z, CAB_C)
	for s in [-1.0, 1.0]:
		b.cube(-CAB - 0.05, CAB + 0.05, WIN_Y0 - 0.1, WIN_Y0, s * CAB - 0.1, s * CAB + 0.1, TRIM, false)
		b.cube(s * CAB - 0.1, s * CAB + 0.1, WIN_Y0 - 0.1, WIN_Y0, -CAB - 0.05, CAB + 0.05, TRIM, false)
		b.cube(-CAB - 0.05, CAB + 0.05, WIN_Y1, WIN_Y1 + 0.1, s * CAB - 0.1, s * CAB + 0.1, TRIM, false)
		b.cube(s * CAB - 0.1, s * CAB + 0.1, WIN_Y1, WIN_Y1 + 0.1, -CAB - 0.05, CAB + 0.05, TRIM, false)
	for cx in [-CAB, CAB]:
		for cz in [-CAB, CAB]:
			b.cube(cx - 0.09, cx + 0.09, TOP, EAVE, cz - 0.09, cz + 0.09, TRIM)
	b.cube(-CAB, CAB, EAVE - 0.05, EAVE + 0.05, -CAB, CAB, PLANK)
	Kit.cone(b, Vector3(0, EAVE, 0), CAB + 0.8, 0.15, 0.0, 1.7, 4, 1, 0.12, ROOF, true, [], -PI * 0.25)
	b.cube(-0.04, 0.04, EAVE + 1.6, EAVE + 2.9, -0.04, 0.04, STEEL, false)
	b.cube(-0.09, 0.09, EAVE + 2.85, EAVE + 3.0, -0.09, 0.09, BRASS, false)
	var wg = win_holes_x[2]
	gaps.append(Kit.marked_gap(b, "window", "Cab Window", Vector3((wg[0] + wg[1]) * 0.5, (WIN_Y0 + WIN_Y1) * 0.5, CAB + 0.1),
		(wg[1] - wg[0]) * 0.5 - 0.02, (WIN_Y1 - WIN_Y0) * 0.5 - 0.02, 0.0, 20))
	# Inside: fire finder on its pedestal, a cot, the lightning stool
	b.cube(-0.2, 0.2, TOP, TOP + 1.0, -0.2, 0.2, TIMBER_D)
	b.box(Vector3(0.75, 0.06, 0.75), Vector3(0, TOP + 1.03, 0), BRASS, Vector3(0, 0, 0))
	b.box(Vector3(0.75, 0.065, 0.75), Vector3(0, TOP + 1.03, 0), BRASS, Vector3(0, 45, 0), false)
	b.cube(-0.32, -0.28, TOP + 1.06, TOP + 1.25, -0.02, 0.02, BRASS, false)
	b.cube(0.28, 0.32, TOP + 1.06, TOP + 1.25, -0.02, 0.02, BRASS, false)
	b.cube(1.2, 2.15, TOP + 0.4, TOP + 0.55, -2.1, -0.2, BLANKET)
	for lx in [1.25, 2.1]:
		for lz in [-2.05, -0.25]:
			b.cube(lx - 0.03, lx + 0.03, TOP, TOP + 0.4, lz - 0.03, lz + 0.03, STEEL, false)
	b.cube(-1.8, -1.2, TOP + 0.6, TOP + 0.65, 1.2, 1.8, TIMBER)
	for lx in [-1.75, -1.25]:
		for lz in [1.25, 1.75]:
			b.cube(lx - 0.03, lx + 0.03, TOP + 0.12, TOP + 0.6, lz - 0.03, lz + 0.03, TIMBER, false)
			b.glow(lx - 0.05, lx + 0.05, TOP, TOP + 0.12, lz - 0.05, lz + 0.05, GLASS_G)
	b.glow(-0.12, 0.12, EAVE - 0.35, EAVE - 0.15, -0.12, 0.12, LAMP)
	# Sign at the foot of the tower
	b.cube(-4.6, -4.5, 0.0, 1.6, -5.2, -5.1, TIMBER_D)
	b.cube(-2.4, -2.3, 0.0, 1.6, -5.2, -5.1, TIMBER_D)
	b.cube(-4.7, -2.2, 1.0, 1.7, -5.18, -5.12, SIGN)
	var sl = b.label("ILLAHEE ROCK\nLOOKOUT", Vector3(-3.45, 1.35, -5.22), 180.0, 0.004, Color(0.98, 0.92, 0.75))
	sl.visibility_range_end = 40.0

	# --- Time trial: spiral up around the tower, finish over the roof ------------------------
	var gates = []
	var heights = [2.0, 4.0, 6.0, 8.0, 10.0, 12.5]
	for k in heights.size():
		var a = -PI * 0.5 + k * PI * 0.5
		var pos = Vector3(cos(a) * 8.0, heights[k], sin(a) * 8.0)
		var tangent = Vector3(-sin(a), 0.0, cos(a))
		gates.append([pos, 1.3, tangent])
	gates.append([Vector3(0, EAVE + 4.2, 0), 1.6, Vector3.UP])
	var path = 0.0
	for i in range(1, gates.size()):
		path += (gates[i][0] as Vector3).distance_to(gates[i - 1][0])
	var trial = {"name": "Summit Spiral", "difficulty": 2, "par": snappedf(path / 2.8 + 4.0, 0.5), "gates": gates}

	crystals.append(["fire_finder", Vector3(0, TOP + 1.45, 0), 50, 0.42, "On the Osborne fire finder! Fly in a window to get it."])
	crystals.append(["rod", Vector3(0, EAVE + 3.4, 0), 25, 0.38, "Top of the lightning rod."])
	crystals.append(["under_stairs", Vector3(-1.0, 0.45, 0.3), 20, 0.36, "Hiding under the stairs."])
	var landings = [{"id": "catwalk", "title": "Landed at " + TITLE + "!",
		"sub": "What a view of the Umpqua.", "reward": 100,
		"aabb": AABB(Vector3(-WALK, TOP - 0.1, -WALK), Vector3(WALK * 2.0, 0.9, WALK * 2.0))}]
	return {
		"gaps": gaps, "trial": trial, "crystals": crystals, "landings": landings,
		"probe": AABB(Vector3(-CAB, TOP, -CAB), Vector3(CAB * 2.0, EAVE - TOP + 0.2, CAB * 2.0)),
		"ambient": Color(1.0, 0.93, 0.82), "ambient_energy": 0.6,
	}
