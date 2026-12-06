extends RefCounted
## Rochester Covered Bridge: a red Douglas County covered bridge across the
## river north of the farm, in the style of the 1933 Rochester bridge over
## Calapooya Creek (arched side windows, Howe trusses, a shingle-grey roof).
##
## Local frame: x along the span, z across it (the river flows along z),
## y = 0 is the top of the deck. The origin sits over the river channel.
##
## Whoop lines: straight through the portals; in one side window and out the
## other; around the truss timbers and tie beams; under the deck, a couple
## of metres above the (deadly) water; out through the gable vent.

const U = preload("res://features/poi/sites/site_util.gd")
const Kit = preload("res://features/poi/poi_kit.gd")

const TITLE := "Rochester Covered Bridge"
const BLURB := "Thread the windows, the trusses and the gap under the deck."
const BUILD_RANGE := 400.0
const FAR_RANGE := 1300.0
const DISCOVER_RADIUS := 38.0

const RED := Color("#a3352a")
const RED_D := Color("#842a21")
const TRIM := Color("#f1ece0")
const TIMBER := Color("#8a6a4a")
const TIMBER_D := Color("#5e4631")
const DECK := Color("#8f7a5c")
const RUNNER := Color("#a8916c")
const ROOF := Color("#6a706c")
const STONE := Color("#8c8a82")
const CONCRETE := Color("#a19e95")
const GRAVEL := Color("#8d8473")
const IRON := Color("#3b3b3d")
const SIGN := Color("#2e2a26")

const PANEL := 3.0
const WI := 2.5          # inside half-width (truss inner face)
const EY := 4.6          # eave height above the deck
const RY := 6.7          # ridge
const TIE_Y := 4.3

## Set by features/roads when the road network brings its own approaches:
## the gravel ramps and the stub roads below are then left out.
static var external_roads := false


## Deck ends in world space, for roads lining up with the deck:
## {"west": Vector3, "east": Vector3 (local -x / +x portal, at deck top),
##  "axis": Vector2 (xz, west -> east), "width": portal opening}.
static func deck_ends(site: Dictionary) -> Dictionary:
	var o: Vector3 = site.origin
	var ax = Basis(Vector3.UP, float(site.yaw)) * Vector3.RIGHT
	var hl = float(site.length) * 0.5
	return {"west": o - ax * hl, "east": o + ax * hl, "axis": Vector2(ax.x, ax.z), "width": 4.3}


static func find_site(xz: Vector2, _mgr) -> Dictionary:
	var c = U.nearest_channel(xz, 90.0)
	if c == null:
		return {}
	var flow = U.channel_dir(c, 14.0)
	var axis = Vector2(-flow.y, flow.x)
	# Water edges along the bridge axis; centre the span between them.
	var e1 = U.walk_to_dry(c, axis, 50.0)
	var e2 = U.walk_to_dry(c, -axis, 50.0)
	c += axis * (e1 - e2) * 0.5
	var water_half = (e1 + e2) * 0.5
	var panels = int(ceil((water_half * 2.0 + 9.0) / PANEL))
	if panels % 2 == 1:
		panels += 1
	var length = panels * PANEL
	var yaw = U.yaw_for_x(axis)
	# Deck just above the higher bank where the abutments sit.
	var bank = -INF
	for s in [-1.0, 1.0]:
		for t in [0.5, 1.0, 1.25]:
			bank = maxf(bank, U.hv(c + axis * s * length * 0.5 * t))
	var deck_y = maxf(bank + 0.3, U.WATER_Y + 2.75)
	var origin = Vector3(c.x, deck_y, c.y)
	var grounds = []
	var road = []
	for s in [-1.0, 1.0]:
		grounds.append(U.hv(c + axis * s * (length * 0.5 + 6.0)) - deck_y)
		var pts = []
		for k in 6:
			var t = length * 0.5 + 8.0 + k * 7.0
			pts.append(Vector3(s * t, U.hv(c + axis * s * t) - deck_y, 0.0))
		road.append(pts)
	return {
		"origin": origin, "yaw": yaw, "length": length, "panels": panels, "water_half": water_half,
		"ground_l": grounds[0], "ground_r": grounds[1], "road": road, "water_local": U.WATER_Y - deck_y,
		"marker": Vector3(0, RY + 1.0, 0),
		"clear": [U.clear_rect(origin, Vector2(length * 0.5 + 9.0, WI + 6.0), yaw, 1.0)],
	}


static func build_far(b, site: Dictionary):
	var hl = site.length * 0.5
	b.cube(-hl, hl, -0.6, EY, -WI - 0.4, WI + 0.4, RED)
	b.gable_roof(-hl, hl, WI + 0.4, EY, RY, 0.9, 0.5, 0.2, [], ROOF)


static func build(b, site: Dictionary) -> Dictionary:
	b.kinds = {
		RED: b.K_SIDING, RED_D: b.K_SIDING, TRIM: b.K_PAINTED_WOOD, TIMBER: b.K_WOOD, TIMBER_D: b.K_WOOD,
		DECK: b.K_PLANKS, RUNNER: b.K_PLANKS, ROOF: b.K_CORRUGATED, STONE: b.K_STONE, CONCRETE: b.K_CONCRETE,
		GRAVEL: b.K_STONE, IRON: b.K_METAL, SIGN: b.K_PAINTED_WOOD,
	}
	var L: float = site.length
	var hl = L * 0.5
	var n: int = site.panels
	var wl: float = site.water_local
	var zo = WI + 0.35      # outer face of the siding
	var gaps = []
	var crystals = []
	# Panels with windows: the two in the middle and one near each quarter.
	var win_panels = [n / 2 - 1, n / 2, n / 4, n - 1 - n / 4]
	var pc = func(k): return -hl + PANEL * 0.5 + k * PANEL

	# --- Deck, floor beams, lower chords --------------------------------------
	b.cube(-hl, hl, -0.12, 0.0, -zo, zo, DECK)
	for s in [-0.8, 0.8]:
		b.cube(-hl, hl, 0.0, 0.03, s - 0.3, s + 0.3, RUNNER, false)
	var x = -hl + 0.75
	while x < hl:
		b.cube(x - 0.14, x + 0.14, -0.55, -0.12, -zo - 0.15, zo + 0.15, TIMBER_D)
		x += 1.5
	for s in [-1.0, 1.0]:
		b.cube(-hl, hl, -0.7, 0.0, s * (WI + 0.02) - 0.15, s * (WI + 0.02) + 0.15, TIMBER)
		b.cube(-hl, hl, -0.4, -0.12, s * 1.2 - 0.12, s * 1.2 + 0.12, TIMBER_D)  # stringers

	# --- Trusses (Howe): chords, iron rods, X timbers ---------------------------
	for s in [-1.0, 1.0]:
		var zc = s * (WI + 0.15)
		b.cube(-hl, hl, TIE_Y - 0.35, TIE_Y, zc - 0.15, zc + 0.15, TIMBER)
		for k in n + 1:
			var px = -hl + k * PANEL
			b.cube(px - 0.12, px + 0.12, 0.0, TIE_Y - 0.35, zc - 0.13, zc + 0.13, TIMBER)
			for dz in [-0.17, 0.17]:
				b.cube(px - 0.02, px + 0.02, -0.7, TIE_Y, zc + dz - 0.02, zc + dz + 0.02, IRON, false)
		for k in n:
			var x0 = -hl + k * PANEL
			if k in win_panels:
				# Window panel: girts above and below the opening instead of an X.
				b.cube(x0, x0 + PANEL, 1.25, 1.4, zc - 0.11, zc + 0.11, TIMBER_D)
				b.cube(x0, x0 + PANEL, 2.6, 2.75, zc - 0.11, zc + 0.11, TIMBER_D)
				continue
			Kit.member(b, Vector3(x0 + 0.1, 0.05, zc), Vector3(x0 + PANEL - 0.1, TIE_Y - 0.4, zc), 0.2, 0.24, TIMBER_D)
			Kit.member(b, Vector3(x0 + PANEL - 0.1, 0.05, zc), Vector3(x0 + 0.1, TIE_Y - 0.4, zc), 0.16, 0.2, TIMBER_D)

	# --- Siding with arched windows -------------------------------------------------
	for s in [-1.0, 1.0]:
		var zw = s * (WI + 0.33)
		var holes = []
		for k in win_panels:
			var c = pc.call(k)
			# Arched top, stepped.
			holes.append([c - 0.7, c + 0.7, 1.45, 2.3])
			holes.append([c - 0.6, c + 0.6, 2.3, 2.45])
			holes.append([c - 0.42, c + 0.42, 2.45, 2.55])
		b.wall_x(zw, -hl, hl, -0.7, EY, 0.06, holes, RED)
		for k in win_panels:
			var c = pc.call(k)
			var zt = s * (WI + 0.38)
			b.cube(c - 0.82, c + 0.82, 1.33, 1.45, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c - 0.82, c - 0.7, 1.45, 2.3, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c + 0.7, c + 0.82, 1.45, 2.3, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c - 0.72, c - 0.6, 2.3, 2.45, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c + 0.6, c + 0.72, 2.3, 2.45, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c - 0.6, c - 0.42, 2.45, 2.57, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c + 0.42, c + 0.6, 2.45, 2.57, zt - 0.03, zt + 0.03, TRIM, false)
			b.cube(c - 0.42, c + 0.42, 2.55, 2.67, zt - 0.03, zt + 0.03, TRIM, false)
		# Battens every 1.2 m outside, between the windows.
		var u = -hl + 0.6
		while u < hl - 0.3:
			var in_win = false
			for k in win_panels:
				if absf(u - pc.call(k)) < 0.95:
					in_win = true
			if not in_win:
				b.cube(u - 0.04, u + 0.04, -0.7, EY - 0.05, s * (WI + 0.37) - 0.02, s * (WI + 0.37) + 0.02, RED_D, false)
			u += 1.2
		b.cube(-hl, hl, EY - 0.2, EY, s * (WI + 0.38) - 0.03, s * (WI + 0.38) + 0.03, TRIM, false)

	# --- Overhead: tie beams, knee braces, lateral X bracing ------------------------
	for k in n + 1:
		var px = -hl + k * PANEL
		b.cube(px - 0.12, px + 0.12, TIE_Y, TIE_Y + 0.28, -WI - 0.3, WI + 0.3, TIMBER)
		for s in [-1.0, 1.0]:
			if k == 0 or k == n:
				continue
			Kit.member(b, Vector3(px, TIE_Y - 1.05, s * (WI - 0.05)), Vector3(px, TIE_Y + 0.05, s * (WI - 0.95)), 0.14, 0.14, TIMBER_D)
	for k in n:
		var x0 = -hl + k * PANEL
		Kit.member(b, Vector3(x0 + 0.15, TIE_Y + 0.33, -WI + 0.1), Vector3(x0 + PANEL - 0.15, TIE_Y + 0.33, WI - 0.1), 0.1, 0.1, TIMBER_D)
		Kit.member(b, Vector3(x0 + 0.15, TIE_Y + 0.43, WI - 0.1), Vector3(x0 + PANEL - 0.15, TIE_Y + 0.43, -WI + 0.1), 0.1, 0.1, TIMBER_D)
	# Rafters under the roof (every other panel point) and a ridge beam.
	var rise = RY - EY
	for k in range(0, n + 1, 2):
		var px = -hl + k * PANEL
		for s in [-1.0, 1.0]:
			Kit.member(b, Vector3(px, EY - 0.1, s * (WI + 0.3)), Vector3(px, RY - 0.25, 0.0), 0.12, 0.16, TIMBER_D)
	b.cube(-hl, hl, RY - 0.42, RY - 0.22, -0.1, 0.1, TIMBER_D)

	# --- Roof and portals -----------------------------------------------------------------
	b.gable_roof(-hl, hl, WI + 0.4, EY, RY, 0.9, 0.55, 0.16, [], ROOF)
	for s in [-1.0, 1.0]:
		var xp = s * (hl + 0.05)
		var vent = [-0.55, 0.55, EY + 0.35, EY + 1.05]
		b.wall_z(xp, -zo, zo, -0.7, EY, 0.1, [[-2.15, 2.15, 0.0, 4.05]], RED)
		b.gable_wall(xp, WI + 0.4, EY, RY - 0.05, 0.1, [vent], RED)
		# Rounded portal corners and white trim.
		var xt = s * (hl + 0.12)
		for sz in [-1.0, 1.0]:
			for k in 3:
				var w = [0.55, 0.32, 0.14][k]
				b.cube(xt - 0.05, xt + 0.05, 4.05 - 0.12 * (k + 1), 4.05 - 0.12 * k, sz * 2.15 - sz * w - 0.001, sz * 2.15, RED, false)
			b.cube(xt - 0.04, xt + 0.04, 0.0, 4.15, sz * 2.25 - 0.1, sz * 2.25 + 0.1, TRIM, false)
		b.cube(xt - 0.04, xt + 0.04, 4.05, 4.25, -2.35, 2.35, TRIM, false)
		b.cube(xt - 0.04, xt + 0.04, vent[2] - 0.08, vent[2], vent[0] - 0.08, vent[1] + 0.08, TRIM, false)
		b.cube(xt - 0.04, xt + 0.04, vent[3], vent[3] + 0.08, vent[0] - 0.08, vent[1] + 0.08, TRIM, false)
		# Name board over the portal.
		b.cube(xt - 0.03, xt + 0.06 * s, 4.32, 4.58, -1.7, 1.7, SIGN, false)
		var lab = b.label("ROCHESTER BRIDGE", Vector3(s * (hl + 0.2), 4.45, 0), 90.0 * s, 0.0042, Color(1, 0.95, 0.85))
		lab.visibility_range_end = 70.0
		b.label("BUILT 1933", Vector3(s * (hl + 0.2), EY + 1.32, 0), 90.0 * s, 0.0026, Color(1, 0.95, 0.85))

	# --- Abutments, wing walls, approach ramps ----------------------------------------------
	var foot = wl - 3.0
	var own_road = not external_roads
	for s in [-1.0, 1.0]:
		var xa = s * hl
		b.cube(minf(xa - s * 3.5, xa + s * 1.0), maxf(xa - s * 3.5, xa + s * 1.0), foot, -0.7, -zo - 0.5, zo + 0.5, STONE)
		b.cube(minf(xa - s * 3.6, xa + s * 1.1), maxf(xa - s * 3.6, xa + s * 1.1), -0.78, -0.7, -zo - 0.6, zo + 0.6, CONCRETE)
		for sz in [-1.0, 1.0]:
			b.cube(minf(xa + s * 1.0, xa + s * 6.0), maxf(xa + s * 1.0, xa + s * 6.0), foot, -0.2,
				sz * (zo + 0.5) - 0.4, sz * (zo + 0.5) + 0.4, STONE)
		if not own_road:
			continue
		var g: float = site.ground_l if s < 0.0 else site.ground_r
		var drop = clampf(-g, 0.0, 2.5)
		var run = 6.0
		var a = rad_to_deg(atan2(drop, run))
		b.box(Vector3(run + 0.4, 0.5, 4.6), Vector3(xa + s * (run * 0.5 + 0.2), -drop * 0.5 - 0.25, 0.0), GRAVEL, Vector3(0, 0, -a * s))
		b.box(Vector3(2.0, 0.6, 4.6), Vector3(xa + s * (run + 1.0), -drop - 0.3, 0.0), GRAVEL, Vector3.ZERO)

	# Gravel road running off into the fields on both sides.
	for pts in (site.road if own_road else []):
		for k in range(pts.size() - 1):
			var p0: Vector3 = pts[k]
			var p1: Vector3 = pts[k + 1]
			var mid = (p0 + p1) * 0.5 + Vector3(0, 0.02, 0)
			var a = rad_to_deg(atan2(p1.y - p0.y, absf(p1.x - p0.x))) * signf(p1.x - p0.x)
			b.box(Vector3(absf(p1.x - p0.x) + 0.6, 0.3, 3.8), mid, GRAVEL, Vector3(0, 0, a), false)
		var last: Vector3 = pts[0]
		var sx = signf(last.x)
		# A mailbox-style sign post by the road.
		b.cube(last.x - 0.06, last.x + 0.06, last.y - 0.4, last.y + 1.9, 2.6, 2.72, TIMBER_D)
		b.box(Vector3(0.05, 0.5, 1.3), Vector3(last.x + 0.07 * sx, last.y + 1.6, 2.66), TRIM, Vector3.ZERO, false)

	# --- Gaps ------------------------------------------------------------------------------
	var under_top = -0.62
	var under_bot = wl + 0.12
	gaps.append(Kit.marked_gap(b, "under_deck", "Under the Deck", Vector3(-PANEL, (under_top + under_bot) * 0.5, zo + 0.25),
		PANEL * 0.9, (under_top - under_bot) * 0.5, 0.0, 25))
	var gw = pc.call(win_panels[2])
	gaps.append(Kit.marked_gap(b, "window", "Window Threader", Vector3(gw, 2.0, -(WI + 0.4)), 0.68, 0.53, 0.0, 15))
	gaps.append(Kit.marked_gap(b, "vent", "Gable Vent", Vector3(hl + 0.15, EY + 0.7, 0.0), 0.53, 0.33, PI * 0.5, 30))

	# --- Time trial: through, under, window to window, over the roof ------------------------
	var wx = pc.call(win_panels[1])
	var gates = [
		[Vector3(hl + 10.0, 2.0, 0.0), 1.4, Vector3(-1, 0, 0)],
		[Vector3(-hl * 0.5, 2.0, 0.0), 1.25, Vector3(-1, 0, 0)],
		[Vector3(-hl - 3.0, 2.2, 7.0), 1.4],
		[Vector3(-PANEL * 1.5, wl + 1.25, 0.0), 0.75, Vector3(0, 0, -1)],
		[Vector3(wx, 2.0, -(WI + 4.5)), 1.1, Vector3(0, 0, 1)],
		[Vector3(wx, 2.0, WI + 4.5), 1.1, Vector3(0, 0, 1)],
		[Vector3(wx - 6.0, RY + 2.6, 0.0), 1.5, Vector3(0, 0, -1)],
	]
	var path = 0.0
	for i in range(1, gates.size()):
		path += (gates[i][0] as Vector3).distance_to(gates[i - 1][0])
	var trial = {"name": "Calapooya Crossing", "difficulty": 2, "par": snappedf(path / 3.2 + 4.0, 0.5), "gates": gates}

	# --- Hidden crystals ---------------------------------------------------------------------
	crystals.append(["rafters", Vector3(pc.call(win_panels[3]) + PANEL * 0.5, RY - 0.95, 0.0), 40, 0.42, "Crystal in the rafters!"])
	crystals.append(["under_beam", Vector3(hl - 5.0, -1.05, -1.2), 25, 0.38, "Under the deck: nice and low!"])
	crystals.append(["abutment", Vector3(-float(site.water_half) + 1.0, wl + 0.95, -(zo + 1.0)), 20, 0.38, "Skimmed the water for that one!"])

	return {
		"gaps": gaps, "trial": trial, "crystals": crystals,
		"probe": AABB(Vector3(-hl, -0.7, -WI - 0.3), Vector3(L, RY + 0.7, 2.0 * WI + 0.6)),
		"ambient": Color(1.0, 0.86, 0.7), "ambient_energy": 0.5,
	}
