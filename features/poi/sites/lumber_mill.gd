extends RefCounted
## Umpqua Lumber Co.: a valley-floor sawmill. A log deck with a tunnel
## through one pile, an open-sided saw shed full of machinery (carriage and
## head saw, live rolls, edger, green chain, a catwalk), a conveyor climbing
## to a rusty wigwam (teepee) sawdust burner, with embers glowing inside
## and an open spark screen on top.
##
## Local frame: the shed runs along x, y = 0 is the yard (flattened).

const U = preload("res://features/poi/sites/site_util.gd")
const Kit = preload("res://features/poi/poi_kit.gd")

const TITLE := "Umpqua Lumber Co. Mill"
const BLURB := "Through the log deck, the saw shed, and up the wigwam burner."
const BUILD_RANGE := 430.0
const FAR_RANGE := 1600.0
const DISCOVER_RADIUS := 50.0

const BURNER := Vector3(40.0, 0.0, -6.0)
const B_R0 := 7.0
const B_R1 := 2.6
const B_H := 18.0

const CONCRETE := Color("#9b9890")
const DIRT := Color("#7d6a52")
const POST := Color("#7a5a3c")
const BEAM := Color("#6a4c33")
const ROOF := Color("#8b8a83")
const RUSTY := Color("#8d5a3b")
const RUST_D := Color("#6e4029")
const STEEL := Color("#6e757b")
const YELLOW := Color("#e0a92b")
const GREEN := Color("#4b7a55")
const BARK := Color("#5c4330")
const BARK_2 := Color("#6b4f37")
const SAWN := Color("#d9b77f")
const LUMBER := Color("#d2b07a")
const BELT := Color("#2c2c2c")
const EMBER := Color("#ff6a1a")
const EMBER_2 := Color("#ffb03a")
const RAIL := Color("#555a5e")
const DARK := Color("#272422")
const TIRE := Color("#1f1f1f")


static func find_site(xz: Vector2, mgr) -> Dictionary:
	var half = Vector2(52.0, 22.0)
	var best = {}
	var best_score = INF
	for r in [0.0, 15.0, 30.0, 45.0]:
		for k in (1 if r == 0.0 else 8):
			var c = xz + Vector2.from_angle(k * TAU / 8.0) * r
			if not U.clear_of(c, 50.0, mgr.KEEP_OUT):
				continue
			for yi in 8:
				var yaw = yi * PI / 8.0
				var st = U.rect_stats(c, yaw, half, 6)
				var wd = U.TQ.rect_water_distance(c, half + Vector2(4, 4), yaw, 4)
				var score = (st.max - st.min) + r * 0.02 + (100.0 if wd < 10.0 else 0.0)
				if score < best_score:
					best_score = score
					best = {"c": c, "yaw": yaw, "st": st}
	if best.is_empty():
		return {}
	var c: Vector2 = best.c
	var yaw: float = best.yaw
	var y = lerpf(best.st.median, best.st.max, 0.6) + 0.05
	var w = func(lx, lz):
		var p = U.to_world(c, yaw, lx, lz)
		return Vector3(p.x, y, p.y)
	return {
		"origin": Vector3(c.x, y, c.y), "yaw": yaw, "low": best.st.min - y, "marker": Vector3(0, 10, 0),
		"clear": [
			U.clear_rect(w.call(-4.0, 2.0), Vector2(47.0, 17.0), yaw, 2.0),
			U.clear_rect(w.call(BURNER.x, BURNER.z), Vector2(9.0, 9.0), yaw, 2.0),
		],
	}


static func build_far(b, _site: Dictionary):
	b.cube(-18, 18, 0, 7, -9, 9, ROOF)
	b.gable_roof(-18, 18, 9.0, 7.0, 9.2, 0.5, 0.5, 0.2, [], ROOF)
	Kit.cone(b, BURNER, B_R0, B_R1, 0.0, B_H, 8, 2, 0.2, RUSTY, false)
	b.cube(-42, -30, 0, 3.0, -2, 10, BARK)


static func build(b, site: Dictionary) -> Dictionary:
	b.kinds = {
		CONCRETE: b.K_CONCRETE, DIRT: b.K_STONE, POST: b.K_WOOD, BEAM: b.K_WOOD, ROOF: b.K_CORRUGATED,
		RUSTY: b.K_RUST, RUST_D: b.K_RUST, STEEL: b.K_METAL, YELLOW: b.K_PAINTED_METAL, GREEN: b.K_PAINTED_METAL,
		BARK: b.K_WOOD, BARK_2: b.K_WOOD, SAWN: b.K_PLANKS, LUMBER: b.K_PLANKS, BELT: b.K_PLAIN, RAIL: b.K_METAL,
		DARK: b.K_RUST, TIRE: b.K_PLAIN,
	}
	var found = 3.0 - float(site.get("low", 0.0))
	var gaps = []
	var crystals = []

	# --- Saw shed ------------------------------------------------------------------
	b.cube(-18.5, 18.5, -found, 0.2, -9.5, 9.5, CONCRETE)
	for k in 7:
		var x = -18.0 + k * 6.0
		for sz in [-1.0, 1.0]:
			b.cube(x - 0.2, x + 0.2, 0.2, 7.0, sz * 9.0 - 0.2, sz * 9.0 + 0.2, POST)
			Kit.member(b, Vector3(x, 5.6, sz * 9.0), Vector3(x, 7.0, sz * 7.6), 0.15, 0.15, BEAM)
		# Truss: bottom chord, king post, rafters, struts
		b.cube(x - 0.12, x + 0.12, 6.8, 7.1, -9.2, 9.2, BEAM)
		b.cube(x - 0.1, x + 0.1, 7.1, 9.0, -0.1, 0.1, BEAM)
		for sz in [-1.0, 1.0]:
			Kit.member(b, Vector3(x, 7.1, sz * 4.6), Vector3(x, 8.6, sz * 0.1), 0.12, 0.12, BEAM)
	for sz in [-1.0, 1.0]:
		b.cube(-18.2, 18.2, 6.8, 7.1, sz * 9.0 - 0.15, sz * 9.0 + 0.15, BEAM)
	b.gable_roof(-18.0, 18.0, 9.0, 7.0, 9.2, 0.6, 0.8, 0.12, [[-14.0, -12.0, -5.0, -3.0]], ROOF)
	b.wall_x(-9.1, -18.0, 18.0, 0.2, 3.4, 0.1, [], ROOF)
	var sl = b.label("UMPQUA LUMBER CO.", Vector3(-18.3, 7.9, 0.0), -90.0, 0.012, Color(0.95, 0.9, 0.75))
	sl.visibility_range_end = 160.0
	b.cube(-18.2, -18.15, 7.25, 8.55, -4.2, 4.2, Color("#3a3028"), false)

	# Carriage rails and carriage with a log
	for rz in [3.9, 5.1]:
		b.cube(-16.5, 2.0, 0.2, 0.32, rz - 0.06, rz + 0.06, RAIL)
	b.cube(-10.2, -6.8, 0.32, 1.25, 3.7, 5.3, GREEN)
	for kx in [-9.6, -8.5, -7.4]:
		b.cube(kx - 0.12, kx + 0.12, 1.25, 2.1, 3.6, 3.9, GREEN)
	Kit.log_xy(b, Vector3(-12.0, 1.75, 4.5), Vector3(-5.0, 1.75, 4.5), 0.48, BARK, true, SAWN)
	b.cube(-10.0, -8.4, 1.25, 2.6, 5.35, 6.1, YELLOW)   # setworks cab
	# Head saw (band mill): frame column, lower base, upper wheel housing, blade
	b.cube(-1.6, -1.0, 0.2, 6.6, 2.4, 3.4, GREEN)
	b.cube(-1.4, 1.4, 0.2, 1.2, 2.5, 3.5, GREEN)
	b.cube(-1.4, 1.4, 3.6, 6.4, 2.6, 3.4, GREEN)
	b.box(Vector3(1.9, 1.9, 0.82), Vector3(0.0, 5.0, 3.0), GREEN, Vector3(0, 0, 45), false)
	b.cube(0.55, 0.62, 1.2, 3.6, 2.9, 3.1, Color("#c9d2d8"))
	b.cube(-1.6, 1.4, 6.6, 6.75, 2.3, 3.5, STEEL)
	gaps.append(Kit.marked_gap(b, "head_saw", "Head Saw", Vector3(-0.22, 2.4, 3.45), 0.7, 1.1, 0.0, 20))
	# Live rolls east of the saw
	b.cube(2.0, 16.5, 0.85, 1.0, 3.9, 5.1, STEEL)
	var x = 2.3
	while x < 16.4:
		b.cube(x - 0.07, x + 0.07, 1.0, 1.1, 3.95, 5.05, RAIL, false)
		x += 0.6
	for lx in [3.0, 7.0, 11.0, 15.0]:
		for lz in [4.0, 5.0]:
			b.cube(lx - 0.06, lx + 0.06, 0.2, 0.85, lz - 0.06, lz + 0.06, STEEL)
	Kit.member(b, Vector3(6.0, 1.33, 4.5), Vector3(11.5, 1.33, 4.5), 0.5, 0.45, SAWN)
	# Edger
	b.cube(7.0, 9.5, 0.2, 2.0, -2.0, 0.2, YELLOW)
	b.cube(7.3, 9.2, 2.0, 2.6, -1.7, -0.1, STEEL)
	b.cube(3.0, 7.0, 0.85, 1.0, -1.4, -0.4, STEEL)
	b.cube(9.5, 13.0, 0.85, 1.0, -1.4, -0.4, STEEL)
	# Green chain: a wide transfer table with chains, and boards on it
	b.cube(12.0, 17.0, 0.9, 1.0, -7.5, 2.5, STEEL)
	for cx in [12.4, 13.6, 14.8, 16.0]:
		b.cube(cx - 0.04, cx + 0.04, 1.0, 1.04, -7.5, 2.5, BELT, false)
	for k in 6:
		var bz = -6.5 + k * 1.5
		b.cube(12.2, 16.8, 1.04, 1.12, bz - 0.15, bz + 0.15, LUMBER)
	for lx in [12.2, 16.8]:
		for lz in [-7.2, -2.5, 2.2]:
			b.cube(lx - 0.07, lx + 0.07, 0.2, 0.9, lz - 0.07, lz + 0.07, STEEL)
	# Catwalk along the shed (fly under it), with stairs at the west end
	b.cube(-16.0, 16.0, 3.45, 3.6, -3.6, -2.4, Color("#7d8388"))
	for lx in range(-16, 17, 4):
		for lz in [-3.55, -2.45]:
			b.cube(lx - 0.06, lx + 0.06, 0.2, 3.45, lz - 0.06, lz + 0.06, STEEL)
			b.cube(lx - 0.03, lx + 0.03, 3.6, 4.6, lz - 0.03, lz + 0.03, STEEL, false)
	for lz in [-3.55, -2.45]:
		b.cube(-16.0, 16.0, 4.55, 4.62, lz - 0.03, lz + 0.03, YELLOW, false)
		b.cube(-16.0, 16.0, 4.05, 4.1, lz - 0.02, lz + 0.02, YELLOW, false)
	for k in 12:
		var sx = -16.3 - k * 0.27
		b.cube(sx - 0.14, sx + 0.14, 3.45 - k * 0.27, 3.55 - k * 0.27, -3.5, -2.5, Color("#7d8388"))
	# Overhead crane rails
	for sz in [-6.0, 6.0]:
		b.cube(-18.0, 18.0, 6.3, 6.6, sz - 0.15, sz + 0.15, STEEL)
	b.cube(-4.2, -3.8, 5.9, 6.3, -6.0, 6.0, YELLOW)
	b.cube(-4.3, -3.7, 4.6, 5.9, -0.3, 0.3, STEEL, false)

	# --- Conveyor up to the burner -------------------------------------------------------
	var c0 = Vector3(18.5, 3.0, -6.0)
	var c1 = Vector3(BURNER.x - 3.3, 14.6, BURNER.z)
	var cd = (c1 - c0)
	var steps = 10
	for sz in [-0.55, 0.55]:
		Kit.member(b, c0 + Vector3(0, 0, sz), c1 + Vector3(0, 0, sz), 0.12, 0.3, STEEL)
		Kit.member(b, c0 + Vector3(0, 1.0, sz), c1 + Vector3(0, 1.0, sz), 0.08, 0.08, STEEL, false)
		for k in steps + 1:
			var p = c0 + cd * (float(k) / steps) + Vector3(0, 0, sz)
			b.cube(p.x - 0.04, p.x + 0.04, p.y, p.y + 1.0, p.z - 0.04, p.z + 0.04, STEEL, false)
	Kit.member(b, c0 + Vector3(0, 0.18, 0), c1 + Vector3(0, 0.18, 0), 0.9, 0.06, BELT)
	for k in [0.3, 0.62]:
		var p = c0 + cd * k
		for sz in [-0.7, 0.7]:
			b.cube(p.x - 0.15, p.x + 0.15, 0.2, p.y, p.z + sz - 0.15, p.z + sz + 0.15, STEEL)
		b.cube(p.x - 0.12, p.x + 0.12, p.y - 0.3, p.y, p.z - 0.8, p.z + 0.8, STEEL)
	# Chute into the burner wall
	b.cube(c1.x - 0.2, c1.x + 1.4, c1.y - 0.4, c1.y + 1.2, c1.z - 0.7, c1.z + 0.7, RUST_D)

	# --- Wigwam burner ---------------------------------------------------------------------
	var bc = BURNER
	b.cube(bc.x - B_R0 - 0.6, bc.x + B_R0 + 0.6, -found, 0.3, bc.z - B_R0 - 0.6, bc.z + B_R0 + 0.6, CONCRETE)
	var door_a = PI * 1.5
	Kit.cone(b, bc + Vector3(0, 0.3, 0), B_R0, B_R1, 0.0, B_H, 16, 6, 0.12, RUSTY, true, [door_a - 0.45, door_a + 0.45, 1])
	# Door frame: the bottom tier is open over two panels (a wide mouth).
	var dx = bc.x - B_R0 * cos(PI / 8.0) + 0.1
	for sz in [-1.0, 1.0]:
		var pz = bc.z + sz * B_R0 * sin(PI / 8.0)
		b.cube(dx - 0.35, dx + 0.05, 0.3, 3.5, pz - 0.18, pz + 0.18, RUST_D)
	b.cube(dx - 0.3, dx + 0.1, 3.2, 3.55, bc.z - 2.9, bc.z + 2.9, RUST_D)
	gaps.append(Kit.marked_gap(b, "burner_door", "Wigwam Door", Vector3(dx - 0.4, 1.75, bc.z), 2.35, 1.35, PI * 0.5, 10))
	# Spark screen on top: ribs to a cap, a ring halfway
	var top = bc + Vector3(0, 0.3 + B_H, 0)
	for k in 8:
		var a = k * TAU / 8.0
		var d = Vector3(sin(a), 0, cos(a))
		var p0 = top + d * B_R1
		var p1 = top + d * (B_R1 * 0.85) + Vector3(0, 1.6, 0)
		var p2 = top + Vector3(0, 2.5, 0)
		Kit.member(b, p0, p1, 0.08, 0.08, DARK)
		Kit.member(b, p1, p2, 0.08, 0.08, DARK)
	for k in 16:
		var a0 = k * TAU / 16.0
		var a1 = (k + 1) * TAU / 16.0
		var r = B_R1 * 0.92
		Kit.member(b, top + Vector3(sin(a0) * r, 0.9, cos(a0) * r), top + Vector3(sin(a1) * r, 0.9, cos(a1) * r), 0.05, 0.05, DARK, false)
		Kit.member(b, top + Vector3(sin(a0) * B_R1, 0.0, cos(a0) * B_R1), top + Vector3(sin(a1) * B_R1, 0.0, cos(a1) * B_R1), 0.18, 0.18, RUST_D)
	b.cube(top.x - 0.5, top.x + 0.5, top.y + 2.4, top.y + 2.6, top.z - 0.5, top.z + 0.5, DARK)
	var up_gap = {"id": "wigwam_top", "name": "Up the Wigwam", "xf": Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), top + Vector3(0, 0.25, 0)),
		"hw": 1.65, "hh": 1.65, "reward": 30}
	gaps.append(up_gap)
	# Embers inside
	var rng = RandomNumberGenerator.new()
	rng.seed = 4242
	for k in 26:
		var a = rng.randf() * TAU
		var r = sqrt(rng.randf()) * (B_R0 - 1.6)
		var hgt = (1.0 - r / B_R0) * 1.3 + rng.randf() * 0.3
		var p = bc + Vector3(sin(a) * r, 0.3, cos(a) * r)
		b.box(Vector3(rng.randf_range(0.5, 1.2), hgt, rng.randf_range(0.5, 1.2)), p + Vector3(0, hgt * 0.5, 0),
			EMBER if k % 3 else EMBER_2, Vector3(0, rng.randf() * 90.0, 0), false, "glow")
	b.light(bc + Vector3(0, 2.0, 0), Color(1.0, 0.5, 0.2), 9.0, 2.2)

	# --- Log deck: three piles, one with a tunnel ---------------------------------------------
	# Solid, and as deep as the foundations: it was a picture of paving laid
	# over ground that dips away, and the whoop sank through it.
	b.cube(-48.0, -24.0, -found, 0.05, -10.0, 16.0, DIRT)
	_pile(b, Vector3(-36.0, 0.05, -4.0), 6, 10.0, false, rng)
	_pile(b, Vector3(-36.0, 0.05, 4.0), 5, 10.0, true, rng)
	_pile(b, Vector3(-36.0, 0.05, 11.0), 4, 9.0, false, rng)
	gaps.append(Kit.marked_gap(b, "log_tunnel", "Log Deck Tunnel", Vector3(-41.3, 0.5, 4.0), 0.38, 0.33, PI * 0.5, 20))
	_loader(b, Vector3(-28.0, 0.05, 13.5))
	# Lumber stacks
	for k in 6:
		var lx = 22.0 + (k % 3) * 4.0
		var lz = 6.0 + (k / 3) * 3.5
		for layer in 5:
			var y = 0.2 + layer * 0.32
			b.cube(lx - 2.4, lx + 2.4, y + 0.06, y + 0.3, lz - 0.6, lz + 0.6, LUMBER)
			b.cube(lx - 2.3, lx + 2.3, y, y + 0.06, lz - 0.55, lz - 0.45, BEAM, false)
			b.cube(lx - 2.3, lx + 2.3, y, y + 0.06, lz + 0.45, lz + 0.55, BEAM, false)
	b.cube(19.5, 34.5, -found, 0.2, 4.5, 13.5, CONCRETE)

	# --- Time trial ---------------------------------------------------------------------------
	var gates = [
		[Vector3(-48.0, 0.9, 4.0), 1.0, Vector3(1, 0, 0)],
		[Vector3(-29.6, 0.8, 4.0), 0.7, Vector3(1, 0, 0)],
		[Vector3(-17.5, 2.0, 0.5), 1.2, Vector3(1, 0, 0)],
		[Vector3(-2.0, 1.75, -3.0), 0.9, Vector3(1, 0, 0)],
		[Vector3(18.0, 1.8, -6.0), 1.0, Vector3(1, 0, 0)],
		[c0.lerp(c1, 0.55) + Vector3(0, -1.6, -2.4), 1.3],
		[Vector3(dx - 2.5, 1.8, bc.z), 1.0, Vector3(1, 0, 0)],
		[top + Vector3(0, -0.8, 0), 1.5, Vector3(0, 1, 0)],
	]
	var path = 0.0
	for i in range(1, gates.size()):
		path += (gates[i][0] as Vector3).distance_to(gates[i - 1][0])
	var trial = {"name": "Green Chain Run", "difficulty": 3, "par": snappedf(path / 3.0 + 6.0, 0.5), "gates": gates}

	# --- Hidden crystals ---------------------------------------------------------------------
	crystals.append(["burner", bc + Vector3(-1.5, 11.5, 2.0), 40, 0.45, "Found it inside the wigwam burner!"])
	crystals.append(["saw_top", Vector3(-0.1, 7.15, 2.9), 20, 0.4, "On top of the head saw."])
	crystals.append(["loader_cab", Vector3(-28.0, 2.6, 15.0), 30, 0.38, "In the log loader's cab!"])
	return {"gaps": gaps, "trial": trial, "crystals": crystals, "updaters": [_smoke(top)]}


## A pyramid of logs along x. With `tunnel`, the middle bottom log is left
## out and the next layer rests on skids, leaving a crawl-through.
static func _pile(b, c: Vector3, base: int, length: float, tunnel: bool, rng: RandomNumberGenerator):
	var r = 0.45
	var pitch = r * 2.0 + 0.04
	for layer in base:
		var n = base - layer
		for k in n:
			var z = c.z + (k - (n - 1) * 0.5) * pitch
			var y = c.y + r + layer * pitch * 0.87
			if tunnel and layer == 0 and k == n / 2:
				continue
			var off = rng.randf_range(-0.6, 0.6)
			var rr = r * rng.randf_range(0.85, 1.1)
			Kit.log_xy(b, Vector3(c.x - length * 0.5 + off, y, z), Vector3(c.x + length * 0.5 + off, y, z), rr,
				BARK if (k + layer) % 2 == 0 else BARK_2, true, SAWN)
	for sx in [-0.35, 0.35]:
		b.cube(c.x + sx * length - 0.15, c.x + sx * length + 0.15, c.y, c.y + 0.2, c.z - base * 0.5, c.z + base * 0.5, BEAM)


static func _loader(b, p: Vector3):
	b.cube(p.x - 1.4, p.x + 1.4, p.y + 0.9, p.y + 2.2, p.z - 1.0, p.z + 3.5, YELLOW)
	b.cube(p.x - 1.0, p.x + 1.0, p.y + 2.2, p.y + 2.5, p.z + 2.0, p.z + 3.5, YELLOW)
	# Cab (open window frame)
	var cz = p.z + 0.8
	b.wall_x(cz - 0.75, p.x - 0.9, p.x + 0.9, p.y + 2.2, p.y + 3.8, 0.08, [[p.x - 0.7, p.x + 0.7, p.y + 2.9, p.y + 3.6]], YELLOW)
	b.wall_x(cz + 0.75, p.x - 0.9, p.x + 0.9, p.y + 2.2, p.y + 3.8, 0.08, [[p.x - 0.7, p.x + 0.7, p.y + 2.9, p.y + 3.6]], YELLOW)
	b.wall_z(p.x - 0.9, cz - 0.75, cz + 0.75, p.y + 2.2, p.y + 3.8, 0.08, [[cz - 0.55, cz + 0.55, p.y + 2.9, p.y + 3.6]], YELLOW)
	b.wall_z(p.x + 0.9, cz - 0.75, cz + 0.75, p.y + 2.2, p.y + 3.8, 0.08, [], YELLOW)
	b.cube(p.x - 1.0, p.x + 1.0, p.y + 3.8, p.y + 3.95, cz - 0.85, cz + 0.85, YELLOW)
	for wx in [-1.6, 1.6]:
		for wz in [-0.3, 2.8]:
			b.cube(p.x + wx - 0.35, p.x + wx + 0.35, p.y, p.y + 1.5, p.z + wz - 0.7, p.z + wz + 0.7, TIRE)
	# Boom and grapple reaching toward the piles
	var b0 = p + Vector3(0, 2.0, -0.8)
	var b1 = p + Vector3(0, 4.2, -4.5)
	for sx in [-0.5, 0.5]:
		Kit.member(b, b0 + Vector3(sx, 0, 0), b1 + Vector3(sx, 0, 0), 0.25, 0.35, YELLOW)
	b.cube(b1.x - 1.6, b1.x + 1.6, b1.y - 0.3, b1.y + 0.1, b1.z - 0.25, b1.z + 0.25, STEEL)
	for sx in [-1.3, -0.4, 0.4, 1.3]:
		Kit.member(b, b1 + Vector3(sx, -0.2, 0), b1 + Vector3(sx, -1.6, -0.9), 0.12, 0.12, STEEL)
		Kit.member(b, b1 + Vector3(sx, -0.2, 0), b1 + Vector3(sx, -1.6, 0.9), 0.12, 0.12, STEEL)


## A thin smoke plume from the burner top (one draw call, local to the POI).
static func _smoke(top: Vector3) -> Node3D:
	var p = GPUParticles3D.new()
	p.name = "smoke"
	p.position = top + Vector3(0, 2.8, 0)
	p.amount = 12
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.visibility_aabb = AABB(Vector3(-12, -2, -12), Vector3(24, 30, 24))
	p.visibility_range_end = 700.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm = ParticleProcessMaterial.new()
	pm.direction = Vector3(0.25, 1, 0)
	pm.spread = 12.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.0
	pm.gravity = Vector3(0.25, 0.25, 0)
	pm.scale_min = 1.5
	pm.scale_max = 2.5
	var curve = Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 2.4))
	var ct = CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var grad = Gradient.new()
	grad.set_color(0, Color(0.55, 0.53, 0.5, 0.0))
	grad.add_point(0.15, Color(0.6, 0.58, 0.55, 0.32))
	grad.set_color(grad.get_point_count() - 1, Color(0.7, 0.7, 0.7, 0.0))
	var gt = GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q = QuadMesh.new()
	q.size = Vector2(2, 2)
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	var tex = GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var tg = Gradient.new()
	tg.set_color(0, Color(1, 1, 1, 1))
	tg.set_color(1, Color(1, 1, 1, 0))
	tex.gradient = tg
	tex.width = 64
	tex.height = 64
	m.albedo_texture = tex
	q.material = m
	p.draw_pass_1 = q
	p.set_script(preload("res://features/poi/poi_particles.gd"))
	return p
