extends RefCounted
## Cow Creek Trestle: a timber railroad trestle across a forested creek
## draw, between two tunnel portals (the Cow Creek line south of Roseburg is
## all trestles and tunnels). A log train comes through every minute or so:
## you hear its horn from inside the tunnel before it rolls out. It won't
## kill you, but it will knock you aside (features/poi/train.gd).
##
## Local frame: x along the track, y = 0 is the top of the ties, the origin
## is over the bottom of the draw.

const U = preload("res://features/poi/sites/site_util.gd")
const Kit = preload("res://features/poi/poi_kit.gd")
const TrainScript = preload("res://features/poi/train.gd")

const TITLE := "Cow Creek Trestle"
const BLURB := "Weave the timber bents. Listen for the train horn."
const BUILD_RANGE := 450.0
const FAR_RANGE := 1700.0
const DISCOVER_RADIUS := 55.0

const BENT := 5.0
const CAP_Y := -0.95
const TIER := 6.0
const TUNNEL := 16.0

const TIMBER := Color("#6e5236")
const TIMBER_D := Color("#54402c")
const CREOSOTE := Color("#3f3125")
const RAIL := Color("#5b5550")
const BALLAST := Color("#7b7468")
const CONCRETE := Color("#a3a097")
const DARK := Color("#1b1a19")
const PLANK := Color("#8a7151")
const STEEL := Color("#5c6266")
const BARREL := Color("#6d4b2e")


static func find_site(xz: Vector2, mgr) -> Dictionary:
	var best = {}
	var best_score = -INF
	for r in [0.0, 12.0, 24.0, 36.0, 48.0, 60.0]:
		for k in (1 if r == 0.0 else maxi(8, int(r / 4.0))):
			var c = xz + Vector2.from_angle(k * TAU / maxi(8, int(r / 4.0))) * r
			if not U.clear_of(c, 70.0, mgr.KEEP_OUT):
				continue
			var hb = U.hv(c)
			if hb < U.WATER_Y + 0.5:
				continue
			for ai in 12:
				var dir = Vector2.from_angle(ai * PI / 12.0)
				for half in [40.0, 50.0, 60.0]:
					var ha = U.hv(c + dir * half)
					var hc = U.hv(c - dir * half)
					var depth = minf(ha, hc) - hb
					if depth < 13.0 or depth > 32.0 or absf(ha - hc) > 3.5:
						continue
					var ha2 = U.hv(c + dir * (half + 25.0))
					var hc2 = U.hv(c - dir * (half + 25.0))
					if ha2 < ha + 4.0 or hc2 < hc + 4.0:
						continue
					var score = depth - absf(ha - hc) * 1.5 - r * 0.05
					if score > best_score:
						best_score = score
						best = {"c": c, "dir": dir, "half": half, "rim": maxf(ha, hc)}
	if best.is_empty():
		return {}
	var c: Vector2 = best.c
	var dir: Vector2 = best.dir
	var deck_y = best.rim + 0.6
	# Where the trestle meets the ground, and where the portals go (ground
	# well above the tunnel crown and still rising).
	var ends = []
	var portals = []
	for s in [1.0, -1.0]:
		var t = 4.0
		while t < 150.0 and U.hv(c + dir * s * t) < deck_y - 1.0:
			t += 1.0
		ends.append(t)
		var p = t + 6.0
		while p < 160.0:
			if U.hv(c + dir * s * p) > deck_y + 8.0 and U.hv(c + dir * s * (p + 10.0)) > deck_y + 9.5:
				break
			p += 1.0
		portals.append(p)
	var yaw = U.yaw_for_x(dir)
	var origin = Vector3(c.x, deck_y, c.y)
	# Ground profile for the bents (lowest of three samples across the track).
	var bents = []
	var x = -floorf((ends[1] - 1.0) / BENT) * BENT
	while x <= ends[0] - 1.0:
		var g = INF
		for z in [-2.5, 0.0, 2.5]:
			g = minf(g, U.hv(U.to_world(c, yaw, x, z)))
		if g < deck_y - 2.2:
			bents.append(Vector2(x, g - deck_y))
		x += BENT
	var approach = []
	for s in [1.0, -1.0]:
		var pts = []
		var e = ends[0] if s > 0 else ends[1]
		var p = portals[0] if s > 0 else portals[1]
		var t = e - 3.0
		while t < p + 1.0:
			pts.append(Vector2(s * t, U.hv(U.to_world(c, yaw, s * t, 0.0)) - deck_y))
			t += 4.0
		approach.append(pts)
	var edits = []
	for s in [1.0, -1.0]:
		var e = ends[0] if s > 0 else ends[1]
		var p = portals[0] if s > 0 else portals[1]
		var a = U.to_world(c, yaw, s * (e - 4.0), 0.0)
		var bb = U.to_world(c, yaw, s * (p + 0.3), 0.0)
		edits.append({"type": "cut", "a": Vector3(a.x, deck_y - 0.8, a.y), "b": Vector3(bb.x, deck_y - 0.8, bb.y),
			"half_w": 3.2, "slope": 1.1, "max_depth": 16.0})
	var mid_off = (ends[0] - ends[1]) * 0.5
	var mc = U.to_world(c, yaw, mid_off, 0.0)
	var clears = [U.clear_rect(Vector3(mc.x, deck_y, mc.y), Vector2((ends[0] + ends[1]) * 0.5 + 4.0, 12.0), yaw, 1.0)]
	for s in [1.0, -1.0]:
		var e = ends[0] if s > 0 else ends[1]
		var p = portals[0] if s > 0 else portals[1]
		var m = U.to_world(c, yaw, s * (e + p) * 0.5, 0.0)
		clears.append(U.clear_rect(Vector3(m.x, deck_y, m.y), Vector2((p - e) * 0.5 + 3.0, 6.0), yaw, 1.0))
	return {
		"origin": origin, "yaw": yaw, "end_a": ends[0], "end_b": ends[1], "portal_a": portals[0], "portal_b": portals[1],
		"bents": bents, "approach": approach, "bottom": U.hv(c) - deck_y,
		"marker": Vector3(0, 3.0, 0), "edits": edits, "clear": clears,
	}


static func build_far(b, site: Dictionary):
	var ea: float = site.end_a
	var eb: float = site.end_b
	b.cube(-eb, ea, -1.0, 0.2, -1.6, 1.6, TIMBER_D)
	for bent in site.bents:
		b.cube(bent.x - 0.3, bent.x + 0.3, bent.y, CAP_Y, -2.0, 2.0, TIMBER)


static func build(b, site: Dictionary) -> Dictionary:
	b.kinds = {
		TIMBER: b.K_WOOD, TIMBER_D: b.K_WOOD, CREOSOTE: b.K_WOOD, RAIL: b.K_METAL, BALLAST: b.K_STONE,
		CONCRETE: b.K_CONCRETE, DARK: b.K_CONCRETE, PLANK: b.K_PLANKS, STEEL: b.K_METAL, BARREL: b.K_WOOD,
	}
	var ea: float = site.end_a
	var eb: float = site.end_b
	var pa: float = site.portal_a
	var pb: float = site.portal_b
	var gaps = []
	var crystals = []
	var bents: Array = site.bents

	# --- Bents ----------------------------------------------------------------------
	var tallest = Vector2(0, 0)
	for bent in bents:
		var x = bent.x
		var g = bent.y
		var hgt = CAP_Y - g
		if g < tallest.y:
			tallest = bent
		var batter = 0.12
		var out_bot = 1.6 + hgt * batter
		b.cube(x - 0.18, x + 0.18, CAP_Y - 0.35, CAP_Y, -2.2, 2.2, TIMBER)
		for sz in [-1.0, 1.0]:
			b.cube(x - 0.15, x + 0.15, g - 0.5, CAP_Y - 0.35, sz * 0.75 - 0.15, sz * 0.75 + 0.15, TIMBER_D)
			Kit.member(b, Vector3(x, CAP_Y - 0.35, sz * 1.6), Vector3(x, g - 0.5, sz * (out_bot + 0.06)), 0.3, 0.3, TIMBER_D)
		b.cube(x - 0.2, x + 0.2, g - 0.3, g + 0.1, -out_bot - 0.5, out_bot + 0.5, CREOSOTE)
		# Tiers: girts every TIER metres down from the cap, X sway braces between.
		var levels = [CAP_Y - 0.35]
		var y = CAP_Y - TIER
		while y > g + 2.0:
			levels.append(y)
			y -= TIER
		levels.append(g + 0.1)
		for li in levels.size():
			var ly: float = levels[li]
			var w = 1.6 + (CAP_Y - 0.35 - ly) * batter
			if li > 0 and li < levels.size() - 1:
				b.cube(x - 0.11, x + 0.11, ly - 0.15, ly + 0.15, -w - 0.3, w + 0.3, TIMBER)
			if li + 1 < levels.size():
				var ly2: float = levels[li + 1]
				var w2 = 1.6 + (CAP_Y - 0.35 - ly2) * batter
				Kit.member(b, Vector3(x + 0.2, ly - 0.1, -w), Vector3(x + 0.2, ly2 + 0.1, w2), 0.12, 0.2, TIMBER)
				Kit.member(b, Vector3(x - 0.2, ly - 0.1, w), Vector3(x - 0.2, ly2 + 0.1, -w2), 0.12, 0.2, TIMBER)
	# Longitudinal struts between neighbouring bents at the tier levels.
	for i in range(bents.size() - 1):
		var a: Vector2 = bents[i]
		var c: Vector2 = bents[i + 1]
		var y = CAP_Y - TIER
		while y > maxf(a.y, c.y) + 2.0:
			var w = 1.6 + (CAP_Y - 0.35 - y) * 0.12
			for sz in [-1.0, 1.0]:
				b.cube(a.x + 0.2, c.x - 0.2, y + 0.15, y + 0.4, sz * w - 0.1, sz * w + 0.1, TIMBER)
			y -= TIER

	# --- Deck: stringers, ties, rails, guard timbers, walkway ------------------------
	var x0 = -eb + 1.0
	var x1 = ea - 1.0
	for z in [-1.1, -0.45, 0.45, 1.1]:
		b.cube(x0, x1, CAP_Y, -0.25, z - 0.13, z + 0.13, TIMBER)
	var x = -pb + 0.4
	while x < pa - 0.4:
		b.cube(x - 0.12, x + 0.12, -0.25, 0.0, -1.4, 1.4, CREOSOTE, x > -eb and x < ea)
		x += 0.75
	for sz in [-1.0, 1.0]:
		b.cube(-pb - TUNNEL, pa + TUNNEL, 0.0, 0.17, sz * 0.72 - 0.04, sz * 0.72 + 0.04, RAIL)
		b.cube(x0, x1, 0.0, 0.2, sz * 1.38 - 0.1, sz * 1.38 + 0.1, TIMBER_D)
	b.cube(x0, x1, -0.12, -0.05, 1.5, 2.3, PLANK)
	var hx = x0
	while hx <= x1:
		b.cube(hx - 0.05, hx + 0.05, -0.25, 1.05, 2.22, 2.32, TIMBER_D)
		Kit.member(b, Vector3(hx, -0.2, 1.45), Vector3(hx, CAP_Y - 0.1, 0.9), 0.1, 0.1, TIMBER_D, false)
		hx += 2.5
	b.cube(x0, x1, 1.0, 1.08, 2.22, 2.32, TIMBER_D)
	# Fire barrel platform mid-span
	b.cube(-1.2, 1.2, -0.15, -0.05, 2.3, 3.4, PLANK)
	Kit.log_xy(b, Vector3(0, -0.05, 2.85), Vector3(0, 0.95, 2.85), 0.33, BARREL)
	for sx in [-1.15, 1.15]:
		Kit.member(b, Vector3(sx, -0.15, 3.35), Vector3(sx, CAP_Y - 0.2, 1.5), 0.1, 0.1, TIMBER_D, false)
	# Abutment cribs where the deck meets the ground
	for s in [1.0, -1.0]:
		var e = ea if s > 0 else eb
		var xa = s * (e - 1.0)
		for k in 4:
			var y = CAP_Y - 0.4 * (k + 1)
			b.cube(minf(xa, xa + s * 3.0), maxf(xa, xa + s * 3.0), y, y + 0.38, -2.0, 2.0, CREOSOTE if k % 2 else TIMBER_D)
		b.cube(minf(xa, xa + s * 3.0), maxf(xa, xa + s * 3.0), -4.5, CAP_Y - 1.6, -1.9, 1.9, BALLAST)

	# --- Approaches in the cuts: ballast, then the portals and tunnels -------------------
	for pts in site.approach:
		for k in range(pts.size() - 1):
			var p0: Vector2 = pts[k]
			var p1: Vector2 = pts[k + 1]
			var lo = minf(minf(p0.y, p1.y) - 0.5, -0.9)
			b.cube(minf(p0.x, p1.x), maxf(p0.x, p1.x), lo, -0.22, -1.9, 1.9, BALLAST)
	for s in [1.0, -1.0]:
		var p = pa if s > 0 else pb
		var xp = s * p
		var arch = [[-2.6, 2.6, -0.8, 5.2], [-2.2, 2.2, 5.2, 5.8], [-1.5, 1.5, 5.8, 6.2]]
		b.wall_z(xp, -5.0, 5.0, -1.2, 8.6, 0.9, arch, CONCRETE)
		b.cube(xp - 0.55, xp + 0.55, 8.6, 9.0, -5.3, 5.3, CONCRETE)
		for sz in [-1.0, 1.0]:
			Kit.member(b, Vector3(xp, 3.5, sz * 5.2), Vector3(xp - s * 4.0, 1.0, sz * 6.6), 0.7, 5.0, CONCRETE)
		var lab = b.label("1916", Vector3(xp - s * 0.47, 7.4, 0.0), 90.0 * s, 0.012, Color(0.25, 0.25, 0.24))
		lab.outline_size = 0
		lab.visibility_range_end = 90.0
		# Lining (dark), and the darkness at the end that hides the train.
		var xa = minf(xp, xp + s * TUNNEL)
		var xb = maxf(xp, xp + s * TUNNEL)
		for sz in [-1.0, 1.0]:
			b.cube(xa, xb, -1.0, 5.6, minf(sz * 2.6, sz * 2.9), maxf(sz * 2.6, sz * 2.9), DARK)
		b.cube(xa, xb, 5.6, 6.4, -2.9, 2.9, DARK)
		b.cube(xa, xb, -1.0, -0.25, -2.9, 2.9, BALLAST)
		var xe = xp + s * TUNNEL
		b.cube(xe - 0.2, xe + 0.2, -1.0, 6.4, -2.9, 2.9, Color(0, 0, 0), false, "glow")
		gaps.append(Kit.marked_gap(b, "portal_" + ("a" if s > 0 else "b"), "Tunnel Dare", Vector3(xp - s * 0.6, 2.3, 0.0), 2.0, 2.3, PI * 0.5, 15))
		if s < 0:
			gaps.pop_back()  # only one portal counts

	# --- Gaps: a low bay by the creek, and a slot under the ties --------------------------
	var deep_i = 0
	for i in bents.size():
		if bents[i].y < bents[deep_i].y:
			deep_i = i
	var bi = clampi(deep_i, 0, maxi(0, bents.size() - 2))
	if bents.size() >= 2:
		var ba: Vector2 = bents[bi]
		var bc: Vector2 = bents[bi + 1]
		var gy = maxf(ba.y, bc.y)
		var top = CAP_Y - TIER if CAP_Y - TIER > gy + 2.0 else CAP_Y - 0.4
		var hh = clampf((top - gy - 0.8) * 0.5, 0.6, 1.8)
		gaps.append(Kit.marked_gap(b, "low_bay", "Bent Threader", Vector3((ba.x + bc.x) * 0.5, gy + 0.6 + hh, 3.4), 2.15, hh, 0.0, 15))
		# Slot: a strut 1 m under the stringers in the next bay over.
		var sa: Vector2 = bents[maxi(0, bi - 1)]
		var sb: Vector2 = bents[bi]
		if sa != sb:
			b.cube(sa.x + 0.2, sb.x - 0.2, CAP_Y - 1.35, CAP_Y - 1.1, -2.0, 2.0, TIMBER)
			gaps.append(Kit.marked_gap(b, "slot", "Tie Skimmer", Vector3((sa.x + sb.x) * 0.5, CAP_Y - 0.6, 2.5), 2.1, 0.42, 0.0, 25))

	# --- Time trial: slalom through consecutive bays, finish over the deck -----------------
	var gates = []
	var tall = []
	for i in range(bents.size() - 1):
		if bents[i].y < CAP_Y - 9.0 and bents[i + 1].y < CAP_Y - 9.0:
			tall.append(i)
	var start_k = maxi(0, tall.size() / 2 - 3)
	var bays = tall.slice(start_k, start_k + 6)
	for k in bays.size():
		var i: int = bays[k]
		var bx = (bents[i].x + bents[i + 1].x) * 0.5
		gates.append([Vector3(bx, CAP_Y - 3.6, 0.0), 1.4, Vector3(0, 0, 1 if k % 2 == 0 else -1)])
	if gates.size() >= 2:
		var last_x = (gates[gates.size() - 1][0] as Vector3).x
		gates.append([Vector3(last_x + 12.0, 2.2, 0.0), 1.5, Vector3(1, 0, 0)])
	var trial = {}
	if gates.size() >= 3:
		var path = 0.0
		for i in range(1, gates.size()):
			path += (gates[i][0] as Vector3).distance_to(gates[i - 1][0]) + 4.0
		trial = {"name": "Cow Creek Slalom", "difficulty": 3, "par": snappedf(path / 3.0 + 5.0, 0.5), "gates": gates}

	# --- Hidden crystals ----------------------------------------------------------------------
	var mid_x = bents[bents.size() / 2].x if not bents.is_empty() else 0.0
	crystals.append(["cap_beam", Vector3(mid_x, CAP_Y + 0.25, 1.85), 30, 0.38, "Tucked on a cap beam under the deck."])
	crystals.append(["creek_bottom", Vector3(tallest.x + 2.5, tallest.y + 0.8, 0.0), 25, 0.4, "Down by the creek, under the tallest bent."])
	crystals.append(["tunnel", Vector3(pa + 8.0, 2.4, 0.0), 35, 0.4, "Grabbed it from the tunnel! Watch for trains..."])

	var train = TrainScript.new()
	train.name = "train"
	train.setup_track(-pb - TUNNEL + 1.0, pa + TUNNEL - 1.0)
	train.build_geometry()
	var spec = {"gaps": gaps, "crystals": crystals, "updaters": [train]}
	if not trial.is_empty():
		spec.trial = trial
	return spec
