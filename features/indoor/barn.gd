extends RefCounted
## "The Big Barn": a 32 x 20 m storage barn / warehouse.
## Local frame: y = 0 is the floor, +z is the front with the big sliding door.
##
## Four rows of 5.4 m pallet racking with crate tunnels, a hay loft, roof
## trusses at 8 m, a skylight, a gable vent and an air duct (60 cm inside)
## hung under the trusses. Two fans guard the duct; the secret is at its bend.

const Breakable = preload("res://features/wanted/breakable.gd")
const RED := Color("#9b2f24")
const RED_D := Color("#7c251c")
const TRIM := Color("#efe9dc")
const STONE := Color("#86837c")
const CONCRETE := Color("#9a9a94")
const WOOD := Color("#a07850")
const WOOD_D := Color("#6b4b30")
const ROOF := Color("#55605a")
const RACK_BLUE := Color("#2f5d9b")
const RACK_ORANGE := Color("#d9822b")
const DECK := Color("#8d8f8a")
const PALLET := Color("#b39566")
const CARDBOARD := Color("#b88b56")
const CARDBOARD_2 := Color("#a8794a")
const HAY := Color("#d8c069")
const LOFT := Color("#8f6a45")  # loft floor boards
const DUCT := Color("#b7bec4")
const STEEL := Color("#6f777e")
const YELLOW := Color("#e2b23a")
const LAMP := Color("#fff1c9")
const LED := Color("#7fe8ff")

const FOOTPRINT := Vector2(33.0, 21.0)
const HEIGHT := 12.2  # roof ridge above the floor (for hoop/gate clearance)
const RACK_X := [-11.5, -7.5, 7.5, 11.5]
const LEVELS := [0.38, 1.7, 3.0, 4.3]
const BAY_Z := [-6.5, -4.0, -1.5, 1.0, 3.5, 6.0]


static func build(b, foundation_depth: float, front_drop := 0.0) -> Dictionary:
	var crystals = []
	b.kinds = {
		RED: b.K_SIDING, RED_D: b.K_SIDING, TRIM: b.K_PAINTED_WOOD, STONE: b.K_STONE,
		CONCRETE: b.K_CONCRETE, WOOD: b.K_WOOD, WOOD_D: b.K_WOOD, ROOF: b.K_CORRUGATED,
		RACK_BLUE: b.K_PAINTED_METAL, RACK_ORANGE: b.K_PAINTED_METAL, DECK: b.K_METAL,
		PALLET: b.K_PLANKS, CARDBOARD: b.K_CARDBOARD, CARDBOARD_2: b.K_CARDBOARD,
		HAY: b.K_HAY, DUCT: b.K_METAL, STEEL: b.K_METAL, YELLOW: b.K_PAINTED_METAL,
		LOFT: b.K_PLANKS,
	}
	# --- Shell ------------------------------------------------------------------
	b.cube(-16.3, 16.3, -foundation_depth, -0.1, -10.3, 10.3, STONE)
	b.cube(-15.8, 15.8, -0.1, 0.0, -9.8, 9.8, CONCRETE)
	b.cube(-3.5, 3.5, -foundation_depth, 0.0, 10.0, 12.0, CONCRETE)  # apron
	# Earth ramp down to the ground in front (a "bank barn" on the slope)
	if front_drop > 0.3:
		var slope = tan(deg_to_rad(14.0))
		var run = front_drop / slope
		var z = 12.0
		while z < 12.0 + run:
			var z1 = minf(z + 1.0, 12.0 + run)
			b.cube(-3.3, 3.3, -foundation_depth, -(z1 - 12.0) * slope - 0.05, z, z1, STONE)
			z = z1
		var a = atan2(front_drop, run)
		var length = sqrt(run * run + front_drop * front_drop)
		b.box(Vector3(7.0, 0.2, length), Vector3(0, -front_drop * 0.5 - 0.1 / cos(a), 12.0 + run * 0.5),
			Color("#7d7a5c"), Vector3(rad_to_deg(a), 0, 0))

	var front_holes = [[-3.0, 3.0, 0.0, 5.5], [9.0, 10.0, 0.0, 2.1], [-12.0, -10.0, 5.6, 6.6], [10.0, 12.0, 5.6, 6.6]]
	var back_holes = [[-12.0, -10.0, 5.6, 6.6], [10.0, 12.0, 5.6, 6.6], [12.65, 13.35, 6.25, 6.95]]
	var east_holes = [[2.0, 2.24, 0.3, 2.6], [-6.0, -4.0, 3.0, 4.2]]  # missing plank
	var west_holes = [[4.0, 6.0, 3.0, 4.2], [-1.0, -0.5, 0.0, 0.45]]  # cat door
	b.wall_x(9.9, -16.0, 16.0, 0.0, 8.0, 0.2, front_holes, RED)
	b.wall_x(-9.9, -16.0, 16.0, 0.0, 8.0, 0.2, back_holes, RED)
	b.wall_z(15.9, -9.8, 9.8, 0.0, 8.0, 0.2, east_holes, RED)
	b.wall_z(-15.9, -9.8, 9.8, 0.0, 8.0, 0.2, west_holes, RED)
	b.gable_wall(15.9, 10.0, 8.0, 11.5, 0.2, [], RED)
	b.gable_wall(-15.9, 10.0, 8.0, 11.5, 0.2, [[-0.35, 0.35, 9.6, 10.2]], RED)  # gable vent
	for gx in [-15.75, 15.75]:
		for side in [1.0, -1.0]:
			b.beam(Vector3(gx, 7.95, 9.95 * side), Vector3(gx, 11.35, 0.0), 0.2, WOOD_D)
	# Battens on the long walls, corner boards
	var u = -15.4
	while u < 15.5:
		if not _in_holes(u, front_holes):
			b.cube(u - 0.05, u + 0.05, 0.0, 8.0, 10.0, 10.06, RED_D, false)
		if not _in_holes(u, back_holes):
			b.cube(u - 0.05, u + 0.05, 0.0, 8.0, -10.06, -10.0, RED_D, false)
		u += 1.2
	for cx in [-16.05, 16.05]:
		for cz in [-10.05, 10.05]:
			b.cube(cx - 0.1, cx + 0.1, 0.0, 8.0, cz - 0.1, cz + 0.1, TRIM)
	_muntins_x(b, -9.9, -12.0, -10.0, 5.6, 6.6)
	_muntins_x(b, -9.9, 10.0, 12.0, 5.6, 6.6)
	# Sliding doors on an outside track: one half closed, one slid aside
	b.cube(-6.6, 6.6, 5.6, 5.8, 10.0, 10.2, STEEL)
	for d in [[-3.2, -0.3], [3.3, 6.2]]:
		b.cube(d[0], d[1], 0.05, 5.55, 10.12, 10.24, RED)
		var tz = 10.27
		b.cube(d[0], d[1], 0.05, 0.25, 10.24, tz, TRIM, false)
		b.cube(d[0], d[1], 5.35, 5.55, 10.24, tz, TRIM, false)
		b.cube(d[0], d[0] + 0.2, 0.05, 5.55, 10.24, tz, TRIM, false)
		b.cube(d[1] - 0.2, d[1], 0.05, 5.55, 10.24, tz, TRIM, false)
		b.beam(Vector3(d[0] + 0.15, 0.2, 10.255), Vector3(d[1] - 0.15, 5.4, 10.255), 0.15, TRIM, false)
		b.beam(Vector3(d[1] - 0.15, 0.2, 10.255), Vector3(d[0] + 0.15, 5.4, 10.255), 0.15, TRIM, false)
	var sign_label = b.label("THE BIG BARN", Vector3(0.0, 6.9, 10.12), 0.0, 0.006)
	b.cube(-2.6, 2.6, 6.3, 7.5, 10.0, 10.08, TRIM)

	# --- Roof: skylight hole in the front pane -----------------------------------
	b.gable_roof(-16.0, 16.0, 10.0, 8.0, 11.5, 0.4, 0.6, 0.18, [[-8.0, -7.0, 3.0, 5.0]], ROOF)
	b.cube(-16.4, 16.4, 11.5, 11.68, -0.15, 0.15, STEEL)

	# --- Trusses every 3 m ------------------------------------------------------
	for i in 11:
		var x = -15.0 + i * 3.0
		b.cube(x - 0.08, x + 0.08, 7.75, 8.0, -9.8, 9.8, WOOD)
		b.cube(x - 0.08, x + 0.08, 8.0, 11.3, -0.08, 0.08, WOOD)
		for side in [1.0, -1.0]:
			b.beam(Vector3(x, 8.0, 5.0 * side), Vector3(x, 10.6, 0.15 * side), 0.14, WOOD)
			b.beam(Vector3(x, 8.05, 9.7 * side), Vector3(x, 11.3, 0.1 * side), 0.16, WOOD_D)
	# --- Wall framing inside: posts under every truss, two rows of girts ------
	for i in 11:
		var x = -15.0 + i * 3.0
		if absf(x) < 1.0:
			continue
		var xf = x
		if absf(absf(x) - 3.0) < 0.01:
			xf = signf(x) * 3.08  # door jambs
		if absf(x - 9.0) < 0.01:
			xf = 8.85  # beside the side door
		b.cube(xf - 0.08, xf + 0.08, 0.0, 7.75, 9.64, 9.8, WOOD_D)
		b.cube(x - 0.08, x + 0.08, 0.0, 7.75, -9.8, -9.64, WOOD_D)
	for z in [-7.5, -2.5, 2.5, 7.5]:
		for wx in [-15.72, 15.72]:
			b.cube(wx - 0.08, wx + 0.08, 0.0, 7.95, z - 0.08, z + 0.08, WOOD_D)
	for gy in [2.8, 5.0]:
		b.cube(-15.8, -3.16, gy, gy + 0.16, 9.7, 9.8, WOOD)
		b.cube(3.16, 15.8, gy, gy + 0.16, 9.7, 9.8, WOOD)
		b.cube(-15.8, 15.8, gy, gy + 0.16, -9.8, -9.7, WOOD)
		b.cube(-15.8, -15.7, gy, gy + 0.16, -9.7, 9.7, WOOD)
		b.cube(15.7, 15.8, gy, gy + 0.16, -9.7, 9.7, WOOD)
	crystals.append(["truss_corner", Vector3(-6.0, 8.0, 4.25), 40, 0.33])
	crystals.append(["truss_eave", Vector3(9.0, 8.0, -8.6), 20, 0.4])

	# --- Pallet racking -----------------------------------------------------------
	for r in RACK_X.size():
		_rack(b, r, RACK_X[r])
	# Crate tunnels through two bays, a crawl gap under another
	_tunnel_bay(b, RACK_X[1], 1, 3)
	crystals.append(["rack_tunnel_a", Vector3(RACK_X[1], LEVELS[1], _bay_center(3)), 30, 0.38])
	_tunnel_bay(b, RACK_X[2], 2, 1)
	crystals.append(["rack_tunnel_b", Vector3(RACK_X[2], LEVELS[2], _bay_center(1)), 30, 0.38])
	crystals.append(["under_rack", Vector3(RACK_X[3], 0.0, _bay_center(4)), 35, 0.28])
	crystals.append(["rack_top", Vector3(RACK_X[0], LEVELS[3], _bay_center(0)), 15, 0.5])

	# --- Hay loft at the back ----------------------------------------------------
	b.cube(-5.0, 5.0, 3.35, 3.5, -9.8, -5.5, LOFT)
	for px in [-4.9, -1.6, 1.6, 4.9]:
		b.cube(px - 0.08, px + 0.08, 0.0, 3.35, -5.68, -5.52, WOOD_D)
	b.cube(-5.0, -1.0, 4.4, 4.5, -5.58, -5.5, WOOD_D)
	b.cube(0.0, 5.0, 4.4, 4.5, -5.58, -5.5, WOOD_D)
	for px in [-5.0, -3.0, -1.1, 0.0, 2.5, 4.9]:
		b.cube(px, px + 0.08, 3.5, 4.4, -5.58, -5.5, WOOD_D)
	for side in [-0.95, -0.05]:
		b.beam(Vector3(side, 4.4, -5.45), Vector3(side, 0.0, -3.9), 0.07, WOOD_D)
	for k in 9:
		var t = (k + 0.5) / 9.0
		var p = Vector3(-0.5, 4.4, -5.45).lerp(Vector3(-0.5, 0.0, -3.9), t)
		b.cube(-0.95, -0.05, p.y - 0.025, p.y + 0.025, p.z - 0.025, p.z + 0.025, WOOD_D)
	# Hay bales, with a bale bridging a narrow channel
	for bale in [[-4.8, -3.6, 3.5, -9.7, -9.2], [-4.8, -3.6, 3.95, -9.7, -9.2], [-3.5, -2.3, 3.5, -9.7, -9.2],
			[-4.8, -3.6, 3.5, -8.9, -8.4], [1.0, 2.2, 3.5, -9.7, -9.2], [2.5, 3.7, 3.5, -9.7, -9.2],
			[1.0, 2.2, 3.5, -8.3, -7.8], [2.5, 3.7, 3.5, -8.3, -7.8], [1.0, 3.7, 3.95, -9.7, -7.8]]:
		b.cube(bale[0], bale[1], bale[2], bale[2] + 0.45, bale[3], bale[4], HAY)
	crystals.append(["hay_tunnel", Vector3(2.35, 3.5, -8.75), 25, 0.38])
	# Bales stacked on the floor in the back corner, and spilled straw.
	for bale in [[-15.3, -14.2, 0.0, -9.6, -9.1], [-14.1, -13.0, 0.0, -9.6, -9.1], [-12.9, -11.8, 0.0, -9.6, -9.1],
			[-15.3, -14.2, 0.0, -8.9, -8.4], [-14.1, -13.0, 0.0, -8.9, -8.4], [-14.7, -13.6, 0.47, -9.6, -9.1],
			[-13.5, -12.4, 0.47, -9.6, -9.1], [-14.7, -13.6, 0.47, -8.9, -8.4], [-14.1, -13.0, 0.94, -9.4, -8.9]]:
		b.cube(bale[0], bale[1], bale[2], bale[2] + 0.46, bale[3], bale[4], HAY)
	b.box(Vector3(2.6, 0.05, 1.4), Vector3(-12.6, 0.02, -7.6), HAY, Vector3(0, 12, 0), false)
	b.box(Vector3(2.0, 0.04, 1.1), Vector3(1.6, 0.015, -4.0), HAY, Vector3(0, -20, 0), false)
	# Under the loft: workbench and tool wall
	b.cube(-4.0, 0.0, 0.85, 0.9, -9.8, -9.1, WOOD)
	b.cube(-4.0, -3.9, 0.0, 0.85, -9.8, -9.1, WOOD)
	b.cube(-0.1, 0.0, 0.0, 0.85, -9.8, -9.1, WOOD)
	b.cube(-4.0, 0.0, 1.3, 2.3, -9.8, -9.77, Color("#c9b48a"), false)
	b.glow(-2.4, -1.6, 2.4, 2.5, -9.75, -9.6, LAMP)
	# Breakables on the workbench (features/wanted).
	Breakable.counter(b, Vector3(-3.7, 0.9, -9.4), Vector3(-0.3, 0.9, -9.4), 31, "barn")

	# --- Floor clutter: crate stacks and a forklift --------------------------------
	for stack in [[1.6, 2.8, 1.0, 2.2, 3], [3.0, 4.2, 1.0, 2.2, 2], [1.6, 2.8, -1.4, -0.2, 2]]:
		for lvl in stack[4]:
			var y0 = lvl * 0.92
			b.cube(stack[0], stack[1], y0, y0 + 0.9, stack[2], stack[3], CARDBOARD if lvl % 2 == 0 else CARDBOARD_2)
	crystals.append(["crate_gap", Vector3(2.9, 0.0, 1.6), 12, 0.45])
	_forklift(b, Vector3(-3.0, 0.0, 0.0))
	crystals.append(["forklift_forks", Vector3(-3.0, 2.48, 1.3), 15, 0.45])

	# --- Air duct: 0.6 m square inside, along x at z = -7, y 6.3..6.9 ---------------
	var dz0 = -7.35
	var dz1 = -6.65
	b.slab(6.25, 6.3, -13.0, 13.35, dz0, dz1, [[-3.25, -2.75, -7.25, -6.75]], DUCT)  # floor with a grille hole
	b.slab(6.9, 6.95, -13.0, 13.35, dz0, dz1, [], DUCT)
	b.wall_x(-7.325, -13.0, 13.35, 6.3, 6.9, 0.05, [[12.7, 13.3, 6.3, 6.9]], DUCT)
	b.wall_x(-6.675, -13.0, 13.35, 6.3, 6.9, 0.05, [], DUCT)
	b.cube(13.3, 13.35, 6.3, 6.9, -7.3, -6.7, DUCT)  # end cap at the bend
	# Leg along z through the back wall
	b.cube(12.65, 13.35, 6.25, 6.3, -10.4, dz0, DUCT)
	b.cube(12.65, 13.35, 6.9, 6.95, -10.4, dz0, DUCT)
	b.cube(12.65, 12.7, 6.3, 6.9, -10.4, dz0, DUCT)
	b.cube(13.3, 13.35, 6.3, 6.9, -10.4, dz0, DUCT)
	# Exhaust hood outside, open underneath
	b.cube(12.5, 13.5, 6.95, 7.05, -11.2, -10.0, STEEL)
	b.cube(12.5, 13.5, 6.0, 7.05, -11.2, -11.1, STEEL)
	b.cube(12.5, 12.6, 6.0, 7.05, -11.1, -10.0, STEEL)
	b.cube(13.4, 13.5, 6.0, 7.05, -11.1, -10.0, STEEL)
	# Grille frame, hangers, rim around the open west end
	b.cube(-3.3, -2.7, 6.2, 6.25, -7.3, -7.25, STEEL, false)
	b.cube(-3.3, -2.7, 6.2, 6.25, -6.75, -6.7, STEEL, false)
	b.cube(-13.05, -13.0, 6.2, 7.0, dz0 - 0.05, dz1 + 0.05, STEEL, false)
	for i in 9:
		var x = -12.0 + i * 3.0
		b.cube(x - 0.02, x + 0.02, 6.95, 7.75, dz0 - 0.04, dz0, STEEL)
		b.cube(x - 0.02, x + 0.02, 6.95, 7.75, dz1, dz1 + 0.04, STEEL)
	# LED strips inside so the FPV camera can see where it is going
	for x in [-12.0, -9.0, -6.0, -3.6, -1.0, 1.0, 4.0, 7.0, 10.0, 12.6]:
		b.glow(x - 0.15, x + 0.15, 6.885, 6.9, -7.04, -6.96, LED)
	for zz in [-8.2, -9.6]:
		b.glow(12.96, 13.04, 6.885, 6.9, zz - 0.15, zz + 0.15, LED)
	var fan_a = b.spinner(Vector3(2.0, 6.6, -7.0), Vector3.RIGHT, 3.5)
	_duct_fan(fan_a)
	var fan_b = b.spinner(Vector3(13.0, 6.6, -9.0), Vector3.BACK, 5.0)
	_duct_fan(fan_b)
	for x in [-10.0, -6.0, 6.0, 10.0]:
		crystals.append(["duct_%d" % int(x + 20), Vector3(x, 6.3, -7.0), 10 if x < 0 else 15, 0.3])

	# --- Lamps -----------------------------------------------------------------
	for lp in [Vector3(-9.0, 6.2, 0.0), Vector3(9.0, 6.2, 0.0), Vector3(0.0, 6.2, 3.0)]:
		b.cube(lp.x - 0.015, lp.x + 0.015, lp.y + 0.15, 7.75, lp.z - 0.015, lp.z + 0.015, STEEL, false)
		b.cube(lp.x - 0.25, lp.x + 0.25, lp.y + 0.05, lp.y + 0.15, lp.z - 0.25, lp.z + 0.25, STEEL)
		b.glow(lp.x - 0.2, lp.x + 0.2, lp.y, lp.y + 0.05, lp.z - 0.2, lp.z + 0.2, LAMP)
		b.light(lp + Vector3(0, -0.4, 0), Color(1.0, 0.93, 0.8), 13.0, 1.1)
	b.light(Vector3(0.0, 5.5, -7.8), Color(1.0, 0.85, 0.6), 7.0, 0.8)
	b.light(Vector3(-8.0, 6.6, -7.0), LED, 1.6, 0.5)
	b.light(Vector3(6.0, 6.6, -7.0), LED, 1.6, 0.5)
	b.light(Vector3(13.0, 6.6, -8.4), LED, 1.6, 0.5)

	return {
		"title": "The Big Barn",
		"crystals": crystals,
		"secret": Vector3(13.0, 6.3, -7.0),
		"secret_hint": "Something rattles inside the air duct...",
		"interior": AABB(Vector3(-15.9, 0.0, -11.2), Vector3(31.8, 11.5, 21.1)),
		"probe": AABB(Vector3(-15.85, -0.6, -9.85), Vector3(31.7, 11.9, 19.7)),
		"sign": sign_label,
	}


static func _in_holes(u: float, holes: Array) -> bool:
	for h in holes:
		if u > h[0] - 0.1 and u < h[1] + 0.1:
			return true
	return false


static func _muntins_x(b, z: float, x0: float, x1: float, y0: float, y1: float):
	var ym = (y0 + y1) * 0.5
	for x in [x0 + (x1 - x0) / 3.0, x0 + 2.0 * (x1 - x0) / 3.0]:
		b.cube(x - 0.025, x + 0.025, y0, y1, z - 0.04, z + 0.04, TRIM)
	b.cube(x0, x1, ym - 0.025, ym + 0.025, z - 0.04, z + 0.04, TRIM)


static func _bay_center(bay: int) -> float:
	return (BAY_Z[bay] + BAY_Z[bay + 1]) * 0.5


static func _rack(b, r: int, xc: float):
	var z0 = BAY_Z[0]
	var z1 = BAY_Z[BAY_Z.size() - 1]
	for z in BAY_Z:
		for sx in [-0.5, 0.5]:
			b.cube(xc + sx - 0.045, xc + sx + 0.045, 0.0, 5.4, z - 0.045, z + 0.045, RACK_BLUE)
	for y in LEVELS:
		for sx in [-0.5, 0.5]:
			b.cube(xc + sx - 0.03, xc + sx + 0.03, y - 0.12, y, z0, z1, RACK_ORANGE)
		b.cube(xc - 0.47, xc + 0.47, y - 0.03, y, z0, z1, DECK)
	# X-bracing at both ends of the row
	for z in [z0, z1]:
		for k in 3:
			var ya = 0.2 + k * 1.7
			b.beam(Vector3(xc - 0.5, ya, z), Vector3(xc + 0.5, ya + 1.6, z), 0.04, RACK_BLUE)
			b.beam(Vector3(xc + 0.5, ya, z), Vector3(xc - 0.5, ya + 1.6, z), 0.04, RACK_BLUE)
	# Stock: pallets and boxes, a few empty slots
	for bay in BAY_Z.size() - 1:
		for lvl in LEVELS.size():
			if (r == 1 and lvl == 1 and bay == 3) or (r == 2 and lvl == 2 and bay == 1):
				continue
			if r == 0 and lvl == 3 and bay == 0:
				continue
			if b.rng.randf() < 0.22:
				continue
			var y = LEVELS[lvl]
			var za = BAY_Z[bay] + 0.12
			var zb = BAY_Z[bay + 1] - 0.12
			var zm = (za + zb) * 0.5
			for half in [[za, zm - 0.04], [zm + 0.04, zb]]:
				b.cube(xc - 0.45, xc + 0.45, y, y + 0.12, half[0], half[1], PALLET)
				var h = b.rng.randf_range(0.45, 1.0)
				b.cube(xc - 0.42, xc + 0.42, y + 0.12, y + 0.12 + h, half[0] + 0.03, half[1] - 0.03,
					CARDBOARD if b.rng.randf() < 0.6 else CARDBOARD_2)


## Boxes filling a bay except a 40 x 42 cm tunnel straight through it.
static func _tunnel_bay(b, xc: float, lvl: int, bay: int):
	var y = LEVELS[lvl] + 0.0
	var za = BAY_Z[bay] + 0.08
	var zb = BAY_Z[bay + 1] - 0.08
	var zm = (za + zb) * 0.5
	b.cube(xc - 0.45, xc + 0.45, y, y + 1.0, za, zm - 0.2, CARDBOARD)
	b.cube(xc - 0.45, xc + 0.45, y, y + 1.0, zm + 0.2, zb, CARDBOARD_2)
	b.cube(xc - 0.45, xc + 0.45, y + 0.45, y + 1.0, zm - 0.2, zm + 0.2, CARDBOARD)


static func _duct_fan(f):
	f.cube(-0.04, 0.04, -0.06, 0.06, -0.06, 0.06, STEEL)
	for k in 3:
		var a = k * TAU / 3.0
		# Blades radiate in the plane perpendicular to the spin axis (local x or z).
		f.box(Vector3(0.03, 0.24, 0.11), Vector3(0, 0.15, 0).rotated(Vector3.RIGHT, a), YELLOW, Vector3(rad_to_deg(a), 0, 0))
	if f.target.axis.is_equal_approx(Vector3.BACK):
		f.target.rotation_degrees.y = 90.0
		f.target.axis = Vector3.RIGHT


static func _forklift(b, o: Vector3):
	b.cube(o.x - 0.6, o.x + 0.6, 0.15, 1.1, o.z - 1.0, o.z + 0.6, YELLOW)
	b.cube(o.x - 0.55, o.x + 0.55, 1.1, 1.25, o.z - 1.0, o.z - 0.4, Color("#333333"))
	for wx in [-0.62, 0.48]:
		for wz in [-0.8, 0.3]:
			b.cube(o.x + wx, o.x + wx + 0.14, 0.0, 0.4, o.z + wz, o.z + wz + 0.4, Color("#222222"))
	for cx in [-0.55, 0.5]:
		b.cube(o.x + cx, o.x + cx + 0.05, 1.1, 2.2, o.z - 0.95, o.z - 0.9, STEEL)
		b.cube(o.x + cx, o.x + cx + 0.05, 1.1, 2.2, o.z + 0.0, o.z + 0.05, STEEL)
	b.cube(o.x - 0.6, o.x + 0.6, 2.2, 2.26, o.z - 0.95, o.z + 0.05, STEEL)
	for mx in [-0.4, 0.33]:
		b.cube(o.x + mx, o.x + mx + 0.07, 0.0, 3.2, o.z + 0.62, o.z + 0.7, STEEL)
	b.cube(o.x - 0.4, o.x + 0.4, 2.3, 2.4, o.z + 0.7, o.z + 0.76, STEEL)
	for fx in [-0.3, 0.22]:
		b.cube(o.x + fx, o.x + fx + 0.08, 2.4, 2.48, o.z + 0.76, o.z + 1.9, STEEL)
