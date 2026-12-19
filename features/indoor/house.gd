extends RefCounted
## "The Old House": a two-storey family home at real scale (12 x 10 m).
## Local frame: y = 0 is the ground-floor surface, +z is the front (door) side.
##
## Ground floor: hall with stairs and an under-stair cupboard, kitchen,
## living room with fireplace and a spinning ceiling fan. Upstairs: bedroom,
## bathroom, landing. Above that, a dark attic reached by a 45 cm ceiling
## hatch, a gap in the chimney flue, or a gable vent. The secret is in the attic.

const Breakable = preload("res://features/wanted/breakable.gd")
const EXT := Color("#e6d8bb")
const TRIM := Color("#f4f1ea")
const STONE := Color("#86837c")
const WOOD := Color("#9a6a43")
const WOOD_D := Color("#5b3a29")
const CEIL := Color("#f2efe6")
const ROOF := Color("#8e3b2f")
const BRICK := Color("#8a4a3a")
const SAGE := Color("#c3d3bd")
const BUTTER := Color("#efe0b0")
const SKY := Color("#c4d2e6")
const TILE := Color("#b9bcb5")
const SOFA := Color("#4f6d8f")
const SOFA_D := Color("#3e5876")
const RUG := Color("#a8453c")
const WHITE := Color("#f0efe9")
const STEEL := Color("#7d8790")
const GREY := Color("#6b6b68")
const CARDBOARD := Color("#b88b56")
const BLANKET := Color("#5a7fb0")
const LAMP := Color("#ffe6a8")
const EMBER := Color("#ff7a2a")

const FOOTPRINT := Vector2(13.0, 11.0)  # x, z extents incl. foundation lip
const HEIGHT := 10.0  # chimney top above the floor (for hoop/gate clearance)


static func build(b, foundation_depth: float, front_drop := 0.0) -> Dictionary:
	var crystals = []
	b.kinds = {
		EXT: b.K_CLAPBOARD, TRIM: b.K_PAINTED_WOOD, STONE: b.K_STONE, WOOD: b.K_PLANKS,
		WOOD_D: b.K_WOOD, CEIL: b.K_PLASTER, ROOF: b.K_SHINGLE, BRICK: b.K_BRICK,
		SAGE: b.K_PLASTER, BUTTER: b.K_PLASTER, SKY: b.K_PLASTER, TILE: b.K_TILE,
		SOFA: b.K_FABRIC, SOFA_D: b.K_FABRIC, RUG: b.K_FABRIC, BLANKET: b.K_FABRIC,
		STEEL: b.K_METAL, GREY: b.K_PAINTED_METAL, CARDBOARD: b.K_CARDBOARD,
		WHITE: b.K_PLAIN,
	}
	# --- Foundation, floors -------------------------------------------------
	b.cube(-6.3, 6.3, -foundation_depth, -0.1, -5.3, 5.3, STONE)
	b.cube(-5.8, 5.8, -0.1, 0.0, -4.8, 4.8, WOOD)
	b.cube(-5.8, -0.06, 0.0, 0.012, -4.8, -0.06, TILE, false)  # kitchen tiles
	# Porch deck under the front door
	b.cube(-4.6, -1.4, -foundation_depth, -0.05, 5.3, 6.8, STONE)
	b.cube(-4.5, -1.5, -0.05, 0.0, 5.0, 6.7, WOOD_D)
	var steps = int(ceil((front_drop - 0.1) / 0.2))
	for k in steps:
		var z0 = 6.8 + k * 0.32
		b.cube(-4.4, -1.6, -foundation_depth, -0.2 * (k + 1), z0, z0 + 0.32, STONE)

	var chimney_hole = [4.85, 5.8, -0.45, 0.45]
	var stairwell = [-5.8, -4.7, 0.6, 4.8]
	var hatch = [-3.3, -2.85, 2.0, 2.45]
	b.slab(2.7, 2.9, -5.8, 5.8, -4.8, 4.8, [stairwell, chimney_hole], WOOD)
	b.slab(2.685, 2.7, -5.8, 5.8, -4.8, 4.8, [stairwell, chimney_hole], CEIL, false)
	b.slab(5.6, 5.8, -5.8, 5.8, -4.8, 4.8, [hatch, chimney_hole], WOOD)
	b.slab(5.585, 5.6, -5.8, 5.8, -4.8, 4.8, [hatch, chimney_hole], CEIL, false)

	# --- Exterior walls (0..5.8) ---------------------------------------------
	var front_holes = [[-3.5, -2.5, 0.0, 2.1], [1.6, 3.4, 0.9, 2.0], [-4.6, -3.4, 3.8, 4.9], [2.0, 3.4, 3.8, 4.9]]
	var back_holes = [[-4.0, -2.0, 1.1, 2.0], [2.4, 3.8, 0.9, 2.0], [-3.1, -2.4, 4.3, 4.9], [2.6, 3.8, 3.8, 4.9]]
	var left_holes = [[-3.4, -2.4, 1.0, 2.0], [2.2, 3.4, 3.8, 4.9]]
	var right_holes = [[2.4, 3.8, 0.9, 2.0], [-3.8, -2.4, 0.9, 2.0], [-3.6, -2.2, 3.8, 4.9], [2.4, 3.6, 3.8, 4.9]]
	b.wall_x(4.9, -6.0, 6.0, 0.0, 5.8, 0.2, front_holes, EXT)
	b.wall_x(-4.9, -6.0, 6.0, 0.0, 5.8, 0.2, back_holes, EXT)
	b.wall_z(-5.9, -4.8, 4.8, 0.0, 5.8, 0.2, left_holes, EXT)
	b.wall_z(5.9, -4.8, 4.8, 0.0, 5.8, 0.2, right_holes, EXT)
	# Corner boards, a band between storeys
	for cx in [-6.05, 6.05]:
		for cz in [-5.05, 5.05]:
			b.cube(cx - 0.08, cx + 0.08, 0.0, 5.8, cz - 0.08, cz + 0.08, TRIM)
	b.cube(-6.05, 6.05, 2.75, 2.9, 5.0, 5.06, TRIM, false)
	b.cube(-6.05, 6.05, 2.75, 2.9, -5.06, -5.0, TRIM, false)
	# Window muntins (cross bars split each window into four flyable panes)
	_muntins_x(b, 4.9, 1.6, 3.4, 0.9, 2.0)
	_muntins_x(b, -4.9, -4.0, -2.0, 1.1, 2.0)
	_muntins_x(b, -4.9, 2.6, 3.8, 3.8, 4.9)
	_muntins_z(b, -5.9, -3.4, -2.4, 1.0, 2.0)
	_muntins_z(b, 5.9, -3.8, -2.4, 0.9, 2.0)
	_muntins_z(b, 5.9, 2.4, 3.6, 3.8, 4.9)
	# Sills
	for h in front_holes.slice(1):
		b.cube(h[0] - 0.08, h[1] + 0.08, h[2] - 0.06, h[2], 4.75, 5.12, TRIM)
	for h in back_holes:
		b.cube(h[0] - 0.08, h[1] + 0.08, h[2] - 0.06, h[2], -5.12, -4.75, TRIM)
	# Glass (features/wanted breakable panes: solid until shot or rammed).
	# The kitchen window and the front bedroom's are pushed half open (lower
	# sash up): ways in besides the front door.
	var open_wins = [back_holes[0], front_holes[3]]
	for h in front_holes.slice(1):
		_glass(b, h, Vector3(0, 0, 4.9), 0.0, h in open_wins)
	for h in back_holes:
		_glass(b, h, Vector3(0, 0, -4.9), PI, h in open_wins)
	for h in left_holes:
		_glass(b, h, Vector3(-5.9, 0, 0), -PI * 0.5, false)
	for h in right_holes:
		_glass(b, h, Vector3(5.9, 0, 0), PI * 0.5, false)
	# Flower box under the living-room window
	b.cube(1.5, 3.5, 0.6, 0.85, 5.0, 5.3, WOOD_D)
	b.cube(1.55, 3.45, 0.85, 0.95, 5.05, 5.25, Color("#4f8a3a"), false)
	# Front door, swung open into the hall
	var hinge = Vector3(-3.5, 0.0, 4.8)
	var ang = deg_to_rad(80.0)
	var dir = Vector3(cos(ang), 0, -sin(ang))
	b.box(Vector3(0.95, 2.05, 0.05), hinge + dir * 0.5 + Vector3(0, 1.03, 0), Color("#3f6b4f"), Vector3(0, 80, 0))

	# --- Roof, gables, attic -------------------------------------------------
	b.gable_roof(-6.0, 6.0, 5.0, 5.8, 8.6, 0.35, 0.5, 0.15, [[4.85, 5.8, -0.45, 0.45]], ROOF)
	b.cube(-6.35, 4.8, 8.6, 8.75, -0.12, 0.12, WOOD_D)  # ridge cap (stops at chimney)
	b.gable_wall(-5.9, 5.0, 5.8, 8.6, 0.2, [[-0.25, 0.25, 6.6, 7.0]], EXT)  # west gable vent
	b.gable_wall(5.9, 5.0, 5.8, 8.6, 0.2, [], EXT)
	for gx in [-5.75, 5.75]:  # rake boards hide the stepped gable edge
		for side in [1.0, -1.0]:
			b.beam(Vector3(gx, 5.75, 5.0 * side), Vector3(gx, 8.45, 0.0), 0.16, WOOD_D)
	# Rafters visible in the attic
	for x in [-4.5, -1.5, 1.5, 4.0]:
		for side in [1.0, -1.0]:
			b.beam(Vector3(x, 5.85, 4.75 * side), Vector3(x, 8.4, 0.0), 0.1, WOOD_D)
	b.cube(-5.8, 4.8, 8.3, 8.42, -0.06, 0.06, WOOD_D)  # ridge beam

	# --- Chimney (flue 0.5 x 0.5 from the fireplace to above the ridge) -------
	b.wall_z(4.95, -0.45, 0.45, 0.0, 9.6, 0.2, [[-0.4, 0.4, 0.0, 0.7], [-0.2, 0.2, 6.1, 6.5]], BRICK)
	b.cube(5.55, 5.8, 0.0, 9.6, -0.45, 0.45, BRICK)
	b.cube(5.05, 5.55, 0.0, 9.6, 0.25, 0.45, BRICK)
	b.cube(5.05, 5.55, 0.0, 9.6, -0.45, -0.25, BRICK)
	b.cube(4.8, 5.85, 9.6, 9.7, -0.5, -0.25, GREY)  # cap lip, leaves the flue open
	b.cube(4.8, 5.85, 9.6, 9.7, 0.25, 0.5, GREY)
	b.cube(4.4, 4.85, 0.0, 0.08, -0.8, 0.8, STONE)  # hearth
	b.cube(4.62, 4.85, 1.15, 1.25, -0.85, 0.85, WOOD_D)  # mantel
	b.glow(5.1, 5.5, 0.0, 0.04, -0.2, 0.2, EMBER)
	crystals.append(["fireplace", Vector3(5.3, 0.04, 0.12), 15, 0.35])
	crystals.append(["flue", Vector3(5.3, 4.3, 0.0), 30, 0.3])
	crystals.append(["mantel", Vector3(4.73, 1.25, -0.6), 8, 0.4])

	# --- Ground floor interior walls -----------------------------------------
	b.wall_z(0.0, -4.8, 4.8, 0.0, 2.7, 0.12, [[1.2, 2.2, 0.0, 2.1], [-3.0, -1.8, 1.0, 1.6]], SAGE)
	b.wall_x(0.0, -5.8, -0.06, 0.0, 2.7, 0.12, [[-3.0, -2.1, 0.0, 2.1]], BUTTER)

	# Stairs: 14 closed steps up the west wall, rising towards -z
	var rise = 2.9 / 14.0
	var run = 0.28
	for i in 14:
		var z_hi = 4.6 - i * run
		var top = (i + 1) * rise
		b.cube(-5.8, -4.8, top - 0.05, top, z_hi - run - 0.02, z_hi, WOOD)
		b.cube(-5.8, -4.8, i * rise, top - 0.05, z_hi - 0.03, z_hi, TRIM)
		# Side panel closing off the cupboard under the stairs (cat flap at steps 9-10)
		var panel_bottom = 0.0
		if i == 9 or i == 10:
			panel_bottom = 0.6
		b.cube(-4.84, -4.76, panel_bottom, top - 0.05, z_hi - run, z_hi, TRIM)
	b.cube(-4.84, -4.76, 0.0, 2.7, 0.06, 0.68, TRIM)
	b.beam(Vector3(-4.72, 1.1, 4.7), Vector3(-4.72, 3.85, 0.7), 0.06, WOOD_D)  # banister
	b.cube(-4.76, -4.66, 0.0, 1.15, 4.6, 4.7, WOOD_D)  # newel post
	crystals.append(["under_stairs", Vector3(-5.35, 0.0, 1.5), 35, 0.45])
	# Landing railing around the stairwell; balusters 25 cm apart
	b.cube(-4.74, -4.66, 3.75, 3.82, 0.6, 4.8, WOOD_D)
	var z = 0.65
	while z < 4.75:
		b.cube(-4.72, -4.68, 2.9, 3.75, z, z + 0.04, WHITE)
		z += 0.25

	# Living room ----------------------------------------------------------------
	b.cube(1.7, 3.6, 0.0, 0.012, -1.6, 1.6, RUG, false)
	b.cube(0.5, 1.4, 0.0, 0.42, -1.4, 1.4, SOFA)
	b.cube(0.3, 0.55, 0.0, 0.95, -1.4, 1.4, SOFA_D)
	b.cube(0.3, 1.4, 0.0, 0.62, -1.62, -1.4, SOFA_D)
	b.cube(0.3, 1.4, 0.0, 0.62, 1.4, 1.62, SOFA_D)
	_table(b, 2.0, 2.9, -0.6, 0.6, 0.0, 0.44, WOOD_D)  # coffee table (38 cm clearance)
	crystals.append(["coffee_table", Vector3(2.45, 0.0, 0.0), 25, 0.33])
	# Bookshelf on the back wall, one empty cubby holds a crystal
	b.cube(1.0, 1.04, 0.0, 2.2, -4.8, -4.45, WOOD)
	b.cube(2.96, 3.0, 0.0, 2.2, -4.8, -4.45, WOOD)
	b.cube(1.98, 2.02, 0.0, 2.2, -4.8, -4.45, WOOD)
	for y in [0.0, 0.45, 0.9, 1.35, 1.8, 2.17]:
		b.cube(1.0, 3.0, y, y + 0.03, -4.8, -4.45, WOOD)
	for shelf_y in [0.03, 0.48, 0.93, 1.83]:
		_books(b, 1.06, 1.96, shelf_y)
		_books(b, 2.04, 2.94, shelf_y)
	_books(b, 1.06, 1.96, 1.38)
	crystals.append(["bookshelf", Vector3(2.5, 1.38, -4.62), 20, 0.42])
	# Floor lamp
	b.cube(4.2, 4.4, 0.0, 0.03, -4.4, -4.2, GREY)
	b.cube(4.28, 4.32, 0.03, 1.5, -4.32, -4.28, GREY)
	b.glow(4.12, 4.48, 1.5, 1.75, -4.48, -4.12, LAMP)
	# TV corner
	b.cube(3.4, 4.6, 0.0, 0.5, 4.3, 4.75, WOOD_D)
	b.cube(3.5, 4.5, 0.5, 1.15, 4.6, 4.66, Color("#202226"))
	# Ceiling fan: 1.3 m blades at 2 rev/s, 40 cm under the ceiling
	b.cube(2.37, 2.43, 2.32, 2.7, -0.03, 0.03, STEEL)
	var fan = b.spinner(Vector3(2.4, 2.3, 0.0), Vector3.UP, 12.5)
	fan.cube(-0.12, 0.12, -0.04, 0.08, -0.12, 0.12, STEEL)
	fan.glow(-0.09, 0.09, -0.1, -0.04, -0.09, 0.09, LAMP, true)
	for k in 4:
		var a = k * 90.0
		var r = Vector3(0.45, 0.0, 0.0).rotated(Vector3.UP, deg_to_rad(a))
		fan.box(Vector3(0.64, 0.04, 0.15), r, WOOD_D, Vector3(10, a, 0))
	crystals.append(["above_fan", Vector3(2.85, 2.37, 0.0), 60, 0.32])

	# Kitchen ----------------------------------------------------------------------
	b.cube(-5.8, -1.3, 0.0, 0.86, -4.8, -4.2, WHITE)
	b.cube(-5.8, -1.3, 0.86, 0.9, -4.8, -4.15, GREY)
	b.cube(-3.6, -2.9, 0.88, 0.91, -4.7, -4.3, STEEL, false)  # sink
	b.glow(-1.95, -1.45, 0.2, 0.6, -4.2, -4.18, Color("#ff9a40"))  # oven window
	b.cube(-5.8, -4.1, 1.5, 2.2, -4.8, -4.45, WHITE)
	b.cube(-1.9, -1.3, 1.5, 2.2, -4.8, -4.45, WHITE)
	b.cube(-1.15, -0.1, 0.0, 1.85, -4.8, -4.1, Color("#e4e8ea"))  # fridge
	b.cube(-1.15, -0.1, 2.15, 2.68, -4.8, -4.3, WHITE)  # cabinet over the fridge (30 cm gap)
	crystals.append(["fridge_top", Vector3(-0.62, 1.85, -4.56), 45, 0.28])
	_table(b, -4.3, -2.5, -2.8, -1.6, 0.0, 0.77, WOOD)
	for cz in [-3.15, -1.25]:
		for cx in [-3.8, -3.0]:
			_chair(b, cx, cz, 1.0 if cz < -2.0 else -1.0)
	crystals.append(["kitchen_table", Vector3(-3.4, 0.012, -2.2), 12, 0.5])
	# Breakables (features/wanted): kitchen, living room, flower box, upstairs.
	Breakable.table_setting(b, Vector3(-3.4, 0.77, -2.2), Vector2(1.8, 1.2), 21)
	Breakable.counter(b, Vector3(-5.5, 0.9, -4.45), Vector3(-3.8, 0.9, -4.45), 22)
	Breakable.counter(b, Vector3(-2.75, 0.9, -4.45), Vector3(-2.05, 0.9, -4.45), 23)
	Breakable.add(b, "mug", Transform3D(Basis(), Vector3(2.3, 0.44, 0.25)), {"color": Color("#e5b84a")})
	Breakable.add(b, "vase", Transform3D(Basis(), Vector3(2.55, 0.44, -0.3)), {"color": Color("#3d6fb0")})
	Breakable.picture(b, Vector3(5.8, 1.6, 0.0), -PI * 0.5, 0)
	Breakable.picture(b, Vector3(5.8, 1.6, -1.0), -PI * 0.5, 1)
	Breakable.picture(b, Vector3(0.4, 1.6, -4.8), 0.0, 2)
	for px in [1.9, 2.5, 3.1]:
		Breakable.add(b, "pot", Transform3D(Basis(Vector3.UP, px), Vector3(px, 0.95, 5.15)), {"ctx": "outdoor"})
	Breakable.add(b, "mug", Transform3D(Basis(), Vector3(3.9, 3.66, 4.45)), {"color": Color("#5f9a6a")})
	Breakable.add(b, "bottle", Transform3D(Basis(), Vector3(4.1, 3.66, 4.6)))
	Breakable.add(b, "vase", Transform3D(Basis(), Vector3(-1.8, 3.7, 4.52)), {"color": Color("#c0453a")})
	# Hall ------------------------------------------------------------------------
	b.cube(-2.2, -0.4, 0.0, 0.45, 4.35, 4.8, WOOD)  # shoe bench
	b.cube(-0.5, -0.1, 0.0, 1.8, 4.5, 4.75, WOOD_D)  # coat stand
	b.cube(-1.6, -0.9, 1.25, 1.95, 4.79, 4.8, Color("#a9c4d6"), false)  # mirror

	# --- Upstairs -----------------------------------------------------------
	b.wall_z(0.0, -4.8, 4.8, 2.9, 5.6, 0.12, [[0.9, 1.8, 2.9, 4.95]], SKY)
	b.wall_x(-1.0, -5.8, -0.06, 2.9, 5.6, 0.12, [[-2.0, -1.2, 2.9, 4.95]], WHITE)
	# Bedroom: bed with 30 cm clearance underneath
	for lx in [1.52, 3.0]:
		for lz in [-4.72, -2.7]:
			b.cube(lx, lx + 0.08, 2.9, 3.22, lz, lz + 0.08, WOOD_D)
	b.cube(1.5, 3.1, 3.22, 3.42, -4.75, -2.6, WOOD)
	b.cube(1.55, 3.05, 3.42, 3.58, -4.7, -2.65, WHITE)
	b.cube(1.53, 3.07, 3.5, 3.63, -3.9, -2.62, BLANKET)
	b.cube(1.75, 2.85, 3.58, 3.7, -4.65, -4.3, WHITE)
	b.cube(1.5, 3.1, 2.9, 4.0, -4.8, -4.7, WOOD)
	crystals.append(["under_bed", Vector3(2.3, 2.9, -3.6), 50, 0.28])
	# Wardrobe, one door left ajar (a 25 cm slit)
	b.cube(0.06, 0.1, 2.9, 4.9, 2.4, 4.6, WOOD)
	b.cube(0.1, 0.7, 2.9, 4.9, 2.4, 2.44, WOOD)
	b.cube(0.1, 0.7, 2.9, 4.9, 4.56, 4.6, WOOD)
	b.cube(0.1, 0.7, 4.86, 4.9, 2.44, 4.56, WOOD)
	b.cube(0.1, 0.7, 2.9, 2.95, 2.44, 4.56, WOOD)
	b.cube(0.66, 0.7, 2.95, 4.86, 2.44, 3.5, WOOD_D)
	b.cube(0.66, 0.7, 2.95, 4.86, 3.75, 4.56, WOOD_D)
	crystals.append(["wardrobe", Vector3(0.38, 2.95, 4.15), 40, 0.45])
	b.cube(1.2, 3.6, 2.9, 2.912, -2.4, 0.6, Color("#6f8fb5"), false)  # rug
	b.cube(3.7, 4.8, 2.9, 3.85, -4.8, -4.3, WOOD)  # dresser
	for dy in [3.15, 3.45, 3.75]:
		b.cube(3.75, 4.75, dy - 0.01, dy + 0.01, -4.3, -4.29, WOOD_D, false)
	b.cube(3.9, 4.1, 3.85, 4.05, -4.65, -4.45, Color("#d8a03a"))  # toy duck
	b.cube(0.9, 1.5, 2.9, 3.3, -0.6, 0.3, Color("#c25b3a"))  # toy chest
	# Desk under the front window
	_table(b, 3.6, 4.8, 4.2, 4.75, 2.9, 3.66, WOOD)
	b.glow(4.4, 4.6, 3.66, 3.9, 4.45, 4.65, LAMP)
	# Bathroom: tub, toilet, sink
	b.cube(-5.8, -4.1, 2.9, 3.0, -4.8, -4.05, WHITE)
	b.cube(-5.8, -4.1, 3.0, 3.45, -4.13, -4.05, WHITE)
	b.cube(-4.18, -4.1, 3.0, 3.45, -4.8, -4.05, WHITE)
	b.cube(-5.8, -5.72, 3.0, 3.45, -4.8, -4.05, WHITE)
	crystals.append(["bathtub", Vector3(-4.95, 3.0, -4.42), 10, 0.4])
	b.cube(-1.0, -0.6, 2.9, 3.3, -4.8, -4.3, WHITE)
	b.cube(-1.0, -0.6, 3.3, 3.7, -4.8, -4.62, WHITE)
	b.cube(-2.0, -1.4, 3.7, 3.8, -4.8, -4.4, WHITE)
	b.cube(-1.76, -1.64, 2.9, 3.7, -4.7, -4.58, WHITE)
	b.cube(-2.0, -1.4, 4.0, 4.6, -4.8, -4.785, Color("#a9c4d6"), false)
	# Landing: small table and a dangling hatch cord
	_table(b, -2.4, -1.2, 4.3, 4.75, 2.9, 3.7, WOOD_D)
	b.cube(-3.09, -3.07, 4.9, 5.6, 2.21, 2.23, WHITE, false)

	# --- Attic ------------------------------------------------------------------
	b.cube(-2.0, -1.2, 5.8, 6.3, -2.5, -1.8, CARDBOARD)
	b.cube(-1.9, -1.3, 6.3, 6.7, -2.4, -1.9, CARDBOARD)
	b.cube(1.0, 2.2, 5.8, 6.35, 1.2, 1.9, WOOD_D)  # old trunk
	b.cube(-4.3, -3.6, 5.8, 6.5, -3.4, -1.6, CARDBOARD)  # boxes screening the secret
	b.cube(-4.3, -3.6, 6.5, 6.8, -3.1, -1.9, CARDBOARD)
	b.cube(-5.8, -4.3, 5.8, 6.2, -1.6, -1.4, CARDBOARD)
	b.glow(-0.05, 0.05, 7.4, 7.55, -0.05, 0.05, LAMP)
	b.cube(-0.01, 0.01, 7.55, 8.3, -0.01, 0.01, GREY, false)
	crystals.append(["attic_trunk", Vector3(1.6, 6.35, 1.55), 20, 0.4])

	# --- Lights ---------------------------------------------------------------
	b.light(Vector3(3.6, 2.2, -3.0), Color(1.0, 0.92, 0.78), 6.0, 0.9)
	b.light(Vector3(-3.0, 2.3, -2.5), Color(1.0, 0.95, 0.85), 5.0, 0.8)
	b.light(Vector3(-2.5, 2.3, 2.6), Color(1.0, 0.92, 0.8), 4.5, 0.7)
	b.light(Vector3(2.5, 5.2, -1.0), Color(0.95, 0.95, 1.0), 5.5, 0.8)
	b.light(Vector3(-3.0, 5.2, -2.9), Color(0.9, 0.97, 1.0), 3.5, 0.7)
	b.light(Vector3(-2.5, 5.2, 2.0), Color(1.0, 0.92, 0.8), 4.0, 0.6)
	b.light(Vector3(0.0, 7.3, 0.0), Color(1.0, 0.8, 0.55), 5.5, 0.45)

	b.cube(-2.0, -0.4, 1.6, 2.2, 5.0, 5.05, WOOD_D)
	var sign_label = b.label("THE OLD HOUSE", Vector3(-1.2, 1.9, 5.07), 0.0, 0.0025)

	return {
		"title": "The Old House",
		"crystals": crystals,
		"secret": Vector3(-4.9, 5.8, -2.6),
		"secret_hint": "They say grandpa hid his golden whoop somewhere up high.",
		"interior": AABB(Vector3(-5.9, 0.0, -4.9), Vector3(11.8, 8.6, 9.8)),
		"probe": AABB(Vector3(-5.85, -0.6, -4.85), Vector3(11.7, 9.3, 9.7)),
		"sign": sign_label,
	}


## One pane in a wall hole [u0, u1, v0, v1]. wall: a point on the wall's
## centre plane; yaw turns +Z to face out. Panes sit 5 cm out from the
## centre, clear of the muntins. half_open: only the upper half is glazed
## (the lower sash pushed up behind it), with a rail along its bottom.
static func _glass(b, h: Array, wall: Vector3, yaw: float, half_open: bool):
	var basis = Basis(Vector3.UP, yaw)
	var out = basis * Vector3.BACK
	var along = basis * Vector3.RIGHT
	var u = (h[0] + h[1]) * 0.5
	var v0: float = h[2]
	if half_open:
		v0 = (h[2] + h[3]) * 0.5
	var c = Vector3(wall.x, (v0 + h[3]) * 0.5, wall.z) + out * 0.05
	if absf(out.z) > 0.5:
		c.x = u
	else:
		c.z = u
	var half = Vector3((h[1] - h[0]) * 0.5, (h[3] - v0) * 0.5, 0.06)
	Breakable.add(b, "window", Transform3D(basis, c), {"ctx": "window", "half": half, "visual": true, "solid": true})
	if half_open:
		var p = c - Vector3(0, half.y, 0) - out * 0.02
		var e = along.abs() * half.x + out.abs() * 0.035
		b.cube(p.x - e.x, p.x + e.x, p.y - 0.035, p.y + 0.035, p.z - e.z, p.z + e.z, TRIM)


static func _muntins_x(b, z: float, x0: float, x1: float, y0: float, y1: float):
	var xm = (x0 + x1) * 0.5
	var ym = (y0 + y1) * 0.5
	b.cube(xm - 0.02, xm + 0.02, y0, y1, z - 0.03, z + 0.03, TRIM)
	b.cube(x0, x1, ym - 0.02, ym + 0.02, z - 0.03, z + 0.03, TRIM)


static func _muntins_z(b, x: float, z0: float, z1: float, y0: float, y1: float):
	var zm = (z0 + z1) * 0.5
	var ym = (y0 + y1) * 0.5
	b.cube(x - 0.03, x + 0.03, y0, y1, zm - 0.02, zm + 0.02, TRIM)
	b.cube(x - 0.03, x + 0.03, ym - 0.02, ym + 0.02, z0, z1, TRIM)


static func _table(b, x0: float, x1: float, z0: float, z1: float, floor_y: float, top_y: float, color: Color):
	b.cube(x0, x1, top_y - 0.05, top_y, z0, z1, color)
	for lx in [x0 + 0.03, x1 - 0.09]:
		for lz in [z0 + 0.03, z1 - 0.09]:
			b.cube(lx, lx + 0.06, floor_y, top_y - 0.05, lz, lz + 0.06, color)


static func _chair(b, x: float, z: float, facing: float):
	var c = WOOD_D
	b.cube(x - 0.22, x + 0.22, 0.43, 0.47, z - 0.22, z + 0.22, c)
	for lx in [x - 0.2, x + 0.16]:
		for lz in [z - 0.2, z + 0.16]:
			b.cube(lx, lx + 0.04, 0.0, 0.43, lz, lz + 0.04, c)
	var bz = z - 0.2 * facing
	for sx in [x - 0.2, x - 0.02, x + 0.16]:
		b.cube(sx, sx + 0.04, 0.47, 0.95, bz - 0.02, bz + 0.02, c)
	b.cube(x - 0.22, x + 0.22, 0.88, 0.95, bz - 0.025, bz + 0.025, c)


static func _books(b, x0: float, x1: float, shelf_y: float):
	var x = x0
	var palette = [Color("#7a2e2e"), Color("#2e4f7a"), Color("#3f6b3a"), Color("#c49a3a"), Color("#5a3f6b"), Color("#d8d0bc")]
	while x < x1 - 0.05:
		var w = b.rng.randf_range(0.03, 0.07)
		var h = b.rng.randf_range(0.25, 0.38)
		if b.rng.randf() < 0.12:
			x += 0.08
			continue
		b.cube(x, minf(x + w, x1), shelf_y, shelf_y + h, -4.78, b.rng.randf_range(-4.55, -4.5), palette[b.rng.randi() % palette.size()], false)
		x += w + 0.004
