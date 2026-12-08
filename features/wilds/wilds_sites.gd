extends RefCounted
## Mini-locations of the Wilds: places bigger than one prop, each holding two
## or three finds (the part keys below match "part" in wilds_data.gd FINDS).
## Every builder is s_<kind>(k, s): k is a wilds_kit.gd, s the SITES entry.
## Local frame: y = 0 is the ground at the anchor, -z is the front.

const Kit = preload("res://features/wilds/wilds_kit.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")


func V(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)


# --- Home valley ------------------------------------------------------------------------

## County road department's spare culverts: three big pipes to thread and a
## junction box a raccoon has moved into.
func s_culvert_yard(k, _s) -> void:
	k.clear_r = 12.0
	var runs = [[V(-8, 1.05, 0), V(-2, 1.05, 0)], [V(0.5, 1.05, -2), V(0.5, 1.05, -8)], [V(3, 1.05, -10), V(9, 1.05, -10)]]
	for i in 3:
		var a: Vector3 = runs[i][0]
		var b: Vector3 = runs[i][1]
		k.tube(a, b, 0.85, 0.12, Kit.ROCK, 8)
		for e in [a, b]:
			k.box(V(0.5, 0.3, 0.5), V(e.x, 0.15, e.z) + (V(0, 0, 0.9) if i != 1 else V(0.9, 0, 0)), Kit.WOOD_D)
			k.box(V(0.5, 0.3, 0.5), V(e.x, 0.15, e.z) - (V(0, 0, 0.9) if i != 1 else V(0.9, 0, 0)), Kit.WOOD_D)
		k.gate("pipes", (a + b) * 0.5, 90.0 if i != 1 else 0.0, 0.7, 0.7)
	# Junction box: three walls and a lid, open to -z.
	var c = V(7, 0, -3)
	k.box(V(2.6, 2.2, 0.2), c + V(0, 1.1, 1.2), Kit.ROCK)
	k.box(V(0.2, 2.2, 2.4), c + V(-1.2, 1.1, 0), Kit.ROCK)
	k.box(V(0.2, 2.2, 2.4), c + V(1.2, 1.1, 0), Kit.ROCK)
	k.box(V(2.6, 0.2, 2.6), c + V(0, 2.3, 0), Kit.ROCK_D)
	k.critter(c + V(0.3, 0, 0.5), 200.0, 0.35, Kit.STEEL)
	for i in 5:
		k.glow(c + V(-0.7 + i * 0.25, 0.12, 0.2 + 0.2 * (i % 2)), [Kit.YEL, Kit.SKY, Kit.WHITE][i % 3], 0.07, 1.5)
	k.box(V(0.5, 0.35, 0.4), c + V(-0.6, 0.18, 0.7), Kit.WOOD)
	k.pt("office", c + V(0, 0.9, 0.2))
	k.board("COUNTY ROAD DEPT\nPIPES: 3\nPLANS FOR PIPES: 0", V(-4, 0, -5), 20.0, 2.0, 1.0, Kit.YEL)


## A barn that mostly fell down: fly in through the gap, up past the owl and
## out of the hay door. The tractor never left.
func s_barn(k, _s) -> void:
	k.clear_r = 13.0
	k.vis = 420.0
	var red = Color("8e2f25")
	k.slab(10.4, 8.4, V(0, 0.05, 0), Kit.DIRT)
	# Back wall with the hay door (1.6 x 1.4 at loft height).
	k.box(V(10, 3.2, 0.2), V(0, 1.6, 4), red)
	k.box(V(4.2, 1.5, 0.2), V(-2.9, 3.95, 4), red)
	k.box(V(4.2, 1.5, 0.2), V(2.9, 3.95, 4), red)
	k.box(V(10, 0.7, 0.2), V(0, 5.05, 4), red)
	k.gate("swallow", V(0, 3.95, 4), 0.0, 0.75, 0.7)
	# Left wall with a great hole in it.
	k.box(V(0.2, 4.4, 3.6), V(-5, 2.2, 2.2), red)
	k.box(V(0.2, 4.4, 1.0), V(-5, 2.2, -3.5), red)
	k.box(V(0.2, 1.8, 3.4), V(-5, 3.5, -1.3), red)
	k.gate("swallow", V(-5, 1.3, -1.3), 90.0, 1.5, 1.2)
	# Roof: the left half holds, the right half came down.
	k.box(V(5.6, 0.14, 8.6), V(-2.55, 5.2, 0), Kit.TIN, V(0, 0, 20))
	k.box(V(7.2, 0.14, 8.6), V(3.3, 2.45, 0), Kit.TIN, V(0, 0, -38))
	for x in [-4.8, 0.0]:
		for z in [-3.8, 3.8]:
			k.post(0.14, 5.9 if x == 0.0 else 4.3, V(x, 0, z), Kit.WOOD_D)
	k.beam(V(0, 5.9, -3.8), V(0, 5.9, 3.8), 0.2, Kit.WOOD_D)
	# Loft over the back half, with a beam and an owl.
	k.box(V(5, 0.15, 3.6), V(-2.4, 3.1, 2.1), Kit.WOOD)
	k.beam(V(-4.8, 4.5, 1.2), V(0, 4.5, 1.2), 0.16, Kit.WOOD_D)
	k.ball(0.22, V(-2.4, 4.78, 1.2), Kit.CREAM, false, V(1, 1.3, 1))
	k.glow(V(-2.48, 4.86, 1.02), Kit.YEL, 0.04)
	k.glow(V(-2.32, 4.86, 1.02), Kit.YEL, 0.04)
	k.pt("owl", V(-2.4, 4.2, 0.2))
	for i in 4:
		k.box(V(1.1, 0.6, 0.7), V(-4.0 + i * 1.15, 3.5, 3.3), Kit.HAY, V(0, i * 9.0, 0))
	# The tractor.
	var t = V(-2.4, 0, -1.6)
	k.box(V(0.9, 0.7, 2.2), t + V(0, 0.9, 0), Kit.GREEN)
	k.box(V(0.7, 0.12, 0.7), t + V(0, 1.24, 0.7), Kit.BLACK)
	k.cyl(0.09, 0.09, 0.9, t + V(0.3, 1.7, -0.7), Kit.RUST)
	for sx in [-1.0, 1.0]:
		k.cyl(0.7, 0.7, 0.3, t + V(sx * 0.65, 0.7, 0.6), Kit.BLACK, V(0, 0, 90), 10)
		k.cyl(0.35, 0.35, 0.22, t + V(sx * 0.55, 0.35, -0.9), Kit.BLACK, V(0, 0, 90), 8)
	k.pt("tractor", t + V(0, 1.36, 0.7))
	k.board("BARN SALE\n(THE BARN IS NOT FOR SALE)\n(THE BARN IS MOSTLY GONE)", V(-7, 0, -5), 15.0, 2.4, 1.1)


## Three platforms round three fat trunks, by kids, for kids.
func s_treehouse(k, _s) -> void:
	k.clear_r = 12.0
	k.vis = 380.0
	var tr = [V(-5, 0, 0), V(5, 0, 1), V(0, 0, -6)]
	var hs = [4.0, 5.5, 9.0]
	for i in 3:
		var b = k.on(tr[i].x, tr[i].z, -0.5)
		k.trunk(b, 0.7, 10.5 if i < 2 else 9.5 - b.y)
		k.tree(b + V(0, 7.0, 0), 7.0)
	for i in 2:
		var c = tr[i] + V(0, hs[i], 0)
		k.box(V(3.8, 0.16, 3.8), c, Kit.WOOD)
		for a in 4:
			var d = Vector3(cos(a * PI * 0.5), 0, sin(a * PI * 0.5))
			k.beam(c + d * 1.85 + V(0, 0.1, 0), c + d * 1.85 + V(0, 0.9, 0), 0.07, Kit.WOOD_D, false)
			k.beam(c + d * 0.6 - V(0, 1.6, 0), c + d * 1.7, 0.09, Kit.WOOD_D, false)
	# A hut on the first platform, a rope bridge to the second, a ladder up.
	k.box(V(1.6, 1.5, 0.08), V(-5, 4.85, 1.7), Kit.WOOD_L)
	k.box(V(0.08, 1.5, 1.4), V(-5.8, 4.85, 1.0), Kit.WOOD_L)
	k.box(V(2.0, 0.08, 1.8), V(-5, 5.7, 1.0), Kit.RED, V(12, 0, 0))
	k.board("NO GROWNUPS\n(DRONES OK)", V(-5, 4.1, -1.95), 180.0, 1.3, 0.6, Kit.WOOD_L, Color(0.5, 0.1, 0.1), 0.0)
	for i in 9:
		var t = (i + 0.5) / 9.0
		k.box(V(0.9, 0.05, 0.6), V(-3.1, 4.05, 0.2).lerp(V(3.1, 5.55, 0.8), t) - V(0, sin(t * PI) * 0.35, 0), Kit.WOOD)
	k.string(V(-3.1, 4.9, -0.3), V(3.1, 6.4, 0.3), 8, [Kit.RED, Kit.YEL, Kit.BLUE], 0.4, 0.0)
	k.ladder(V(-6.9, 0, -1.0), V(-6.9, 4.0, -1.0))
	# Crow's nest on top of the third trunk.
	var top = V(0, 9.0, -6)
	k.cyl(1.1, 1.1, 0.14, top + V(0, 0.07, 0), Kit.WOOD, Vector3.ZERO, 10)
	k.tube(top + V(0, 0.15, 0), top + V(0, 0.6, 0), 1.0, 0.06, Kit.WOOD_D, 10)
	k.post(0.04, 2.2, top + V(0.8, 0, 0.5), Kit.WOOD_D, false)
	k.box(V(0.7, 0.45, 0.03), top + V(1.18, 1.95, 0.5), Kit.BLACK, Vector3.ZERO, false)
	k.pt("crow", top + V(0, 0.2, 0))
	# Dinner bell under the first platform.
	k.cyl(0.1, 0.28, 0.4, V(-3.0, 3.5, -1.6), Kit.YEL, Vector3.ZERO, 8, false, 0.2)
	k.beam(V(-3.0, 3.9, -1.6), V(-3.0, 3.7, -1.6), 0.03, Kit.BLACK, false)
	k.target("bell", V(-3.0, 3.5, -1.6), 0.4)
	# Lunch pail: up from the crate to the second platform.
	k.crate(V(2, 0, 4), 0.6)
	k.board("LUNCH\nGOES UP", V(3.0, 0, 4.2), -20.0, 0.9, 0.5, Kit.WOOD_L, Color(0.1, 0.08, 0.06), 0.7)
	var it = k.mover("lunch", "item", V(2, 0.78, 4), {"dest": V(6.1, 5.78, 1.0), "dr": 1.7, "name": "Lunch pail", "mass": 0.06})
	it.box(V(0.3, 0.24, 0.2), Vector3.ZERO, Kit.RED)
	it.torus(0.1, 0.13, V(0, 0.16, 0), Kit.STEEL, V(90, 0, 0))
	k.box(V(0.6, 0.04, 0.6), V(6.1, 5.62, 1.0), Kit.YEL, Vector3.ZERO, false)


## A homestead that is now a chimney, a root cellar and a tricycle.
func s_homestead(k, _s) -> void:
	k.clear_r = 12.0
	k.box(V(1.6, 5.0, 1.1), V(0, 2.5, 3), Kit.ROCK)
	k.box(V(1.0, 1.0, 0.3), V(0, 0.6, 2.5), Kit.BLACK, Vector3.ZERO, false)
	k.box(V(0.9, 0.5, 0.9), V(0, 5.25, 3), Kit.ROCK_D)
	for i in 5:
		k.glow(V(sin(i * 1.3) * 0.9, 6.2 + 0.3 * cos(i * 2.1), 3 + cos(i * 1.3) * 0.9), Kit.BLACK, 0.06, 0.0)
	k.pt("swifts", V(0, 6.1, 3))
	for e in [[V(-3.5, 0.2, 0.3), V(0.4, 0.5, 6.5)], [V(3.5, 0.2, 0.3), V(0.4, 0.4, 6.5)], [V(0, 0.2, -3.0), V(7.4, 0.35, 0.4)]]:
		k.box(e[1], e[0], Kit.ROCK_D)
	# Root cellar: an earth-covered box, door to -z.
	var c = V(-8, 0, 1)
	k.tunnel(c, 0.0, 1.7, 1.6, 4.0, Kit.ROCK_D, 0.25)
	k.box(V(2.2, 1.85, 0.25), c + V(0, 0.92, 2.1), Kit.ROCK_D)
	k.dome(3.1, c + V(0, 0.2, 0.3), Kit.MOSS, V(1, 0.75, 1.15))
	k.beam(c + V(-1.0, 0, -2.05), c + V(-1.0, 1.9, -2.05), 0.16, Kit.WOOD_D)
	k.beam(c + V(1.0, 0, -2.05), c + V(1.0, 1.9, -2.05), 0.16, Kit.WOOD_D)
	k.beam(c + V(-1.1, 1.85, -2.05), c + V(1.1, 1.85, -2.05), 0.18, Kit.WOOD_D)
	for i in 6:
		k.glow(c + V(-0.6 + (i % 3) * 0.6, 0.5 + (i / 3) * 0.5, 1.8), [Kit.RED, Kit.ORANGE, Kit.PURPLE][i % 3], 0.09, 0.6)
	k.box(V(1.6, 0.05, 0.3), c + V(0, 0.38, 1.8), Kit.WOOD, Vector3.ZERO, false)
	k.box(V(1.6, 0.05, 0.3), c + V(0, 0.88, 1.8), Kit.WOOD, Vector3.ZERO, false)
	k.pt("cellar", c + V(0, 0.8, 1.0))
	# The tricycle.
	var t = k.mover("trike", "rigid", V(3, 0.45, -5), {"box": V(0.5, 0.5, 0.9), "mass": 0.06, "dist": 2.0})
	t.box(V(0.08, 0.08, 0.8), V(0, 0.05, 0), Kit.RED)
	t.box(V(0.5, 0.06, 0.06), V(0, 0.25, -0.35), Kit.STEEL)
	t.cyl(0.2, 0.2, 0.06, V(0, -0.05, -0.38), Kit.BLACK, V(0, 0, 90))
	t.cyl(0.13, 0.13, 0.06, V(-0.22, -0.12, 0.35), Kit.BLACK, V(0, 0, 90))
	t.cyl(0.13, 0.13, 0.06, V(0.22, -0.12, 0.35), Kit.BLACK, V(0, 0, 90))
	t.box(V(0.2, 0.05, 0.2), V(0, 0.14, 0.2), Kit.WHITE)
	k.pt("trike", V(3, 0.6, -5))


## The Starlite drive-in: a screen, a booth, four speaker posts.
func s_drive_in(k, _s) -> void:
	k.clear_r = 18.0
	k.vis = 600.0
	for x in [-5.5, 5.5]:
		var b = k.on(x, 12.3, -0.4)
		k.post(0.22, 10.2 - b.y, b, Kit.STEEL)
	k.box(V(14, 7, 0.35), V(0, 6.5, 12), Kit.WHITE)
	k.label("INTERMISSION\nsince 1987", V(0, 6.6, 11.8), 180.0, 0.03, Color(0.25, 0.25, 0.3), false, 260.0)
	k.target("screen", V(0, 6.5, 11.6), 3.2)
	var pts = []
	for i in 4:
		var b = k.on(-6.0 + i * 4.0, -1.0 - (i % 2) * 2.0)
		k.post(0.05, 1.3, b, Kit.STEEL)
		k.box(V(0.22, 0.3, 0.14), b + V(0, 1.4, 0), Kit.TIN)
		k.label(str(i + 1), b + V(0, 1.4, -0.08), 180.0, 0.006, Color(0.8, 0.1, 0.1))
		k.label(str(i + 1), b + V(0, 1.4, 0.08), 0.0, 0.006, Color(0.8, 0.1, 0.1))
		pts.append(b + V(0, 1.6, 0))
	k.seq("speakers", pts)
	var c = k.on(0, -10)
	k.shack(c, 3.0, 3.0, 2.4, Kit.CREAM, Kit.RED)
	k.gate("booth", c + V(0, 0.95, -1.5), 0.0, 0.5, 0.9)
	k.gate("booth", c + V(-1.5, 1.5, 0), 90.0, 0.55, 0.5)
	k.box(V(0.5, 0.5, 0.8), c + V(0.5, 1.2, 0.6), Kit.STEEL)
	k.glow(c + V(0.5, 1.2, 1.05), Kit.CREAM, 0.1, 2.0)
	k.board("NOW SHOWING:\nSTATIC (PG)", c + V(3.5, 0, -1.5), 180.0, 2.0, 1.0, Kit.WHITE)


## The swimming hole (root faces the water: -z).
func s_swim_hole(k, _s) -> void:
	k.clear_r = 9.0
	var wl = TQ.WATER_Y - k.origin.y
	for i in 6:
		var z = -1.5 - i * 2.0
		k.box(V(1.6, 0.1, 2.0), V(0, 0.3, z), Kit.WOOD)
		for sx in [-0.7, 0.7]:
			var gy = minf(k.g(sx, z), wl) - 1.0
			k.post(0.08, 0.3 - gy, V(sx, gy, z), Kit.WOOD_D)
	k.box(V(0.5, 0.6, 0.6), V(0, 0.65, -11.6), Kit.STEEL)
	k.box(V(0.5, 0.07, 3.4), V(0, 0.98, -12.9), Kit.SKY)
	k.pt("board", V(0, 1.07, -14.0))
	# Tire swing on an A-frame over the bank.
	var a = k.on(4.5, -4.0)
	k.beam(a + V(-1.6, 0, 0), a + V(0, 5, 0), 0.14, Kit.WOOD_D)
	k.beam(a + V(1.6, 0, 0), a + V(0, 5, 0), 0.14, Kit.WOOD_D)
	k.beam(a + V(0, 5, 0), a + V(0, 5, -3.0), 0.14, Kit.WOOD_D)
	k.beam(a + V(0, 5, -3.0), a + V(0, 2.9, -3.0), 0.03, Kit.CANVAS, false)
	k.torus(0.5, 0.78, a + V(0, 2.2, -3.0), Kit.BLACK, V(90, 0, 0))
	k.gate("tire", a + V(0, 2.2, -3.0), 0.0, 0.45, 0.45)
	# Inner tube on the dock.
	var t = k.mover("tube", "rigid", V(0.2, 0.75, -8.0), {"r": 0.38, "mass": 0.05, "dist": 3.0, "damp": 0.3})
	t.torus(0.2, 0.42, Vector3.ZERO, Kit.PINK)
	k.pt("tube", V(0.2, 0.9, -8.0))
	k.board("NO LIFEGUARD\nNO WATER SLIDE\nNO REFUNDS", V(-2.5, 0, 0.5), 160.0, 1.6, 1.0, Kit.WHITE, Color(0.7, 0.1, 0.1))


# --- Canyon country ---------------------------------------------------------------------

## A rock pile with a cave in it: a front room, and a back room through a
## gap nobody bigger than a whoop will ever use.
func s_cave(k, _s) -> void:
	k.clear_r = 13.0
	var r = Kit.ROCK_D
	k.slab(8.5, 12.5, V(0, 0.02, 1.5), Kit.DIRT)
	# Front room: inside x -3..3, z -3..3, 3.2 high.
	k.box(V(1.4, 3.6, 7.4), V(-3.7, 1.8, 0), r)
	k.box(V(1.4, 3.6, 7.4), V(3.7, 1.8, 0), r)
	k.box(V(2.0, 3.6, 1.2), V(-2.1, 1.8, -3.6), r)
	k.box(V(2.0, 3.6, 1.2), V(2.1, 1.8, -3.6), r)
	k.box(V(2.4, 1.4, 1.2), V(0, 2.9, -3.6), r)
	k.box(V(8.8, 1.2, 8.6), V(0, 3.8, 0), r)
	# Dividing wall with the squeeze (0.55 x 0.45 at 1 m).
	k.box(V(2.7, 3.2, 1.0), V(-1.65, 1.6, 3.5), r)
	k.box(V(2.7, 3.2, 1.0), V(1.65, 1.6, 3.5), r)
	k.box(V(0.6, 0.78, 1.0), V(0, 0.39, 3.5), r)
	k.box(V(0.6, 1.95, 1.0), V(0, 2.22, 3.5), r)
	k.gate("back", V(0, 1.0, 3.5), 0.0, 0.3, 0.24)
	# Back room: inside x -1.6..1.6, z 4..7, 2.2 high.
	k.box(V(1.0, 2.6, 4.0), V(-2.1, 1.3, 5.6), r)
	k.box(V(1.0, 2.6, 4.0), V(2.1, 1.3, 5.6), r)
	k.box(V(5.2, 2.6, 1.0), V(0, 1.3, 7.5), r)
	k.box(V(5.2, 0.9, 4.6), V(0, 2.65, 5.7), r)
	for i in 14:
		var a = i * TAU / 14.0
		k.rock(k.rng.randf_range(1.2, 2.0), V(cos(a) * 5.2, k.rng.randf_range(0.5, 3.6), 1.8 + sin(a) * 6.6) if absf(cos(a)) > 0.3 or sin(a) > 0 else V(cos(a) * 6.0, 4.4, -2.5), Kit.ROCK, 0.8, false)
	for i in 6:
		k.rock(1.5, V(-3.0 + i * 1.2, 4.6 + 0.3 * sin(i * 2.0), k.rng.randf_range(-2.5, 6.0)), Kit.ROCK, 0.6, false)
	# Bats (asleep by day) and the treasure.
	for i in 7:
		k.box(V(0.08, 0.2, 0.08), V(-2.0 + i * 0.6, 3.08, sin(i * 1.9) * 1.6), Kit.BLACK, Vector3.ZERO, false)
	k.pt("bats", V(0, 1.6, 0))
	k.pt("night", V(0, 1.7, 0.5))
	k.crate(V(0, 0, 6.3), 0.7, Kit.WOOD_D)
	for i in 5:
		k.cyl(0.03, 0.16, 0.42, V(-1.1 + i * 0.5, 0.21, 5.2 + 0.25 * (i % 2)), Kit.ORANGE, Vector3.ZERO, 8, false, 0.3)
	k.glow(V(0, 0.95, 6.3), Kit.YEL, 0.12, 2.5)
	k.fx.append({"kind": "light", "pos": V(0, 1.4, 5.8), "color": Color(1, 0.85, 0.5), "energy": 0.8, "range": 4.0})
	k.board("CAVE\n(FRONT ROOM ONLY, PLEASE)", V(3.4, 0, -5.6), 190.0, 1.7, 0.8)


## An adit that turns a corner, an ore cart, and a canary that wants out.
func s_mine(k, _s) -> void:
	k.clear_r = 13.0
	var c = Kit.ROCK_D
	k.tunnel(V(0, 0, 3), 0.0, 1.8, 1.9, 8.0, c, 0.3)
	# Corner cell (z 7..9) and the cross-cut east.
	k.box(V(0.3, 1.9, 2.0), V(-1.05, 0.95, 8), c)
	k.box(V(2.4, 1.9, 0.3), V(0, 0.95, 9.05), c)
	k.box(V(2.4, 0.3, 2.4), V(0, 2.05, 8), c)
	k.box(V(2.4, 0.1, 2.4), V(0, -0.05, 8), c.darkened(0.25))
	k.tunnel(V(4.5, 0, 8), 90.0, 1.8, 1.9, 7.2, c, 0.3)
	k.box(V(0.3, 2.2, 2.4), V(8.2, 1.1, 8), c)
	k.gate("adit", V(0, 0.95, -0.9), 0.0, 0.8, 0.9)
	k.gate("adit", V(0, 0.95, 5.0), 0.0, 0.8, 0.9)
	k.gate("adit", V(4.5, 0.95, 8), 90.0, 0.8, 0.9)
	for i in 22:
		k.rock(k.rng.randf_range(1.1, 1.6), V(k.rng.randf_range(-2.5, 8.5), k.rng.randf_range(2.95, 3.4), k.rng.randf_range(1.2, 9.8)), Kit.ROCK, 0.5, false)
	k.box(V(3.0, 0.9, 9.0), V(0, 2.65, 3.5), Kit.ROCK_D)
	k.box(V(8.0, 0.9, 3.0), V(4.5, 2.65, 8.0), Kit.ROCK_D)
	for i in 10:
		var a = i * TAU / 10.0
		k.rock(1.6, V(3 + cos(a) * 7.0, 0.7, 5.5 + sin(a) * 6.0) if not (a > 4.2 and a < 5.2) else V(-3.5, 0.7, 0.5), Kit.ROCK, 0.8, false)
	# Portal timbers, rails, lamp.
	for sx in [-1.0, 1.0]:
		k.post(0.13, 2.2, V(sx * 1.05, 0, -1.2), Kit.WOOD_D)
		k.beam(V(sx * 0.35, 0.05, -8.5), V(sx * 0.35, 0.05, 6.5), 0.06, Kit.RUST, false)
	k.beam(V(-1.25, 2.25, -1.2), V(1.25, 2.25, -1.2), 0.2, Kit.WOOD_D)
	k.box(V(0.9, 0.5, 0.25), V(0, 0.25, -8.2), Kit.WOOD_D)
	k.glow(V(0, 1.75, 4.0), Kit.YEL, 0.08, 3.0)
	k.fx.append({"kind": "light", "pos": V(0, 1.6, 6.5), "color": Color(1, 0.8, 0.5), "energy": 0.9, "range": 6.0})
	var cart = k.mover("cart", "rigid", V(0, 0.5, -3.0), {"box": V(0.8, 0.7, 1.1), "mass": 0.12, "goal": V(0, 0.5, -7.2), "gr": 1.3, "lock": true, "damp": 1.2})
	cart.box(V(0.8, 0.5, 1.1), V(0, 0.05, 0), Kit.RUST)
	for sx in [-0.35, 0.35]:
		for sz in [-0.35, 0.35]:
			cart.cyl(0.14, 0.14, 0.08, V(sx, -0.25, sz), Kit.BLACK, V(0, 0, 90))
	cart.ball(0.2, V(0.1, 0.35, 0.1), Kit.YEL, false, V(1, 0.6, 1), 0.3)
	k.pt("cart", V(0, 0.9, -3.0))
	# The canary.
	k.crate(V(7.4, 0, 8), 0.6)
	var cage = k.mover("canary", "item", V(7.4, 0.85, 8), {"dest": V(3.2, 1.75, -4.5), "dr": 1.7, "name": "Canary", "mass": 0.04})
	cage.tube(V(0, -0.2, 0), V(0, 0.2, 0), 0.16, 0.02, Kit.STEEL, 6, false)
	cage.ball(0.08, V(0, -0.05, 0), Kit.YEL, false, Vector3.ONE, 0.8)
	k.post(0.06, 1.6, V(3.2, 0, -4.5), Kit.WOOD_D)
	k.box(V(0.5, 0.05, 0.5), V(3.2, 1.62, -4.5), Kit.WOOD)
	k.board("FRESH AIR\n(CANARIES ONLY)", V(4.2, 0, -4.8), 200.0, 1.2, 0.6)
	k.board("LUCKY STRIKE No. 4\n(1, 2 AND 3 WERE NOT)", V(-3.2, 0, -3.0), 160.0, 1.9, 0.8)


## A hot spring under a slab of rock. There is an elk in it. There is always an elk in it.
func s_spring_grotto(k, _s) -> void:
	k.clear_r = 11.0
	k.pool(V(0, 0.02, 0), 3.0, Kit.WATER, 0.25)
	k.fx.append({"kind": "steam", "pos": V(0, 0.4, 0), "r": 1.8, "n": 12})
	for i in 12:
		var a = i * TAU / 12.0 + 0.2
		if sin(a) > 0.75 and absf(cos(a)) < 0.5:
			continue
		k.rock(1.0, V(cos(a) * 3.9, 0.3, sin(a) * 3.9), Kit.ROCK if i % 2 else Kit.ROCK_D)
	for x in [-2.6, 2.6, 0.0]:
		var z = 3.6 if x != 0.0 else 6.2
		k.box(V(1.3, 3.2, 1.3), V(x, 1.6, z), Kit.ROCK_D, V(0, 20 + x * 9.0, 0))
	k.box(V(7.6, 0.7, 5.0), V(0, 3.5, 3.6), Kit.ROCK, V(4, 0, 0))
	k.rock(1.6, V(-2.0, 4.1, 4.0), Kit.ROCK, 0.5, false)
	k.rock(1.3, V(1.8, 4.0, 3.0), Kit.ROCK_D, 0.5, false)
	k.gate("drip", V(1.3, 1.5, 4.9), 55.0, 0.8, 1.1)
	k.critter(V(-1.2, -0.2, 0.6), 110.0, 1.1, Kit.FUR, true, true)
	k.pt("elk", V(0.8, 0.9, -0.6))
	k.box(V(1.7, 0.5, 1.3), V(4.6, 0.25, -2.4), Kit.ROCK_D, V(0, 25, 0))
	k.box(V(0.5, 0.03, 0.9), V(4.6, 0.52, -2.4), Kit.WHITE, V(0, 25, 0), false)
	k.pt("rock", V(4.6, 0.56, -2.4))
	k.post(0.04, 1.2, V(5.6, 0, -0.6), Kit.WOOD_D, false)
	k.post(0.04, 1.2, V(5.6, 0, 0.8), Kit.WOOD_D, false)
	k.beam(V(5.6, 1.15, -0.6), V(5.6, 1.15, 0.8), 0.04, Kit.WOOD_D, false)
	k.box(V(0.04, 0.6, 0.5), V(5.6, 0.85, 0.1), Kit.SKY, Vector3.ZERO, false)
	k.board("ELK SOAK 9 TO 5\nYOUR TURN AFTER", V(-4.6, 0, -3.4), 150.0, 1.5, 0.8)


## Camp on the rim: a cot hung from a tripod, a kettle, a bear hang.
func s_ledge_camp(k, _s) -> void:
	k.clear_r = 11.0
	k.tent(k.on(0.5, -5.0), 20.0, Kit.ORANGE)
	k.tent(k.on(-3.5, -3.5), -40.0, Kit.BLUE)
	k.campfire(k.on(-2, -1), true)
	var f = k.on(-2, -1)
	for a in 3:
		k.beam(f + V(cos(a * TAU / 3.0) * 1.0, 0, sin(a * TAU / 3.0) * 1.0), f + V(0, 1.9, 0), 0.05, Kit.WOOD_D, false)
	k.beam(f + V(0, 1.9, 0), f + V(0, 1.25, 0), 0.02, Kit.BLACK, false)
	k.ball(0.17, f + V(0, 1.08, 0), Kit.STEEL, false, V(1, 0.85, 1))
	k.target("kettle", f + V(0, 1.08, 0), 0.32)
	# Portaledge on a tall tripod.
	var p = k.on(4.5, 0.5)
	for a in 3:
		k.beam(p + V(cos(a * TAU / 3.0 + 0.5) * 2.4, 0, sin(a * TAU / 3.0 + 0.5) * 2.4), p + V(0, 5.2, 0), 0.1, Kit.WOOD_D)
	k.box(V(1.9, 0.08, 1.0), p + V(0, 2.3, 0), Kit.RED)
	for sx in [-0.9, 0.9]:
		for sz in [-0.45, 0.45]:
			k.beam(p + V(sx, 2.3, sz), p + V(0, 5.1, 0), 0.02, Kit.CANVAS, false)
	k.box(V(0.5, 0.12, 0.35), p + V(-0.6, 2.4, 0), Kit.WHITE, Vector3.ZERO, false)
	k.pt("cot", p + V(0.2, 2.4, 0))
	# Bear hang.
	var b = k.on(-7, 3)
	k.post(0.1, 6.0, b, Kit.WOOD_D)
	k.beam(b + V(0, 5.8, 0), b + V(1.6, 5.8, 0), 0.08, Kit.WOOD_D, false)
	k.beam(b + V(1.5, 5.8, 0), b + V(1.5, 5.3, 0), 0.02, Kit.BLACK, false)
	var bag = k.mover("bag", "item", k.on(1.0, -3.6, 0.3), {"dest": b + V(1.5, 5.0, 0), "dr": 1.8, "name": "Food bag", "mass": 0.08})
	bag.ball(0.24, Vector3.ZERO, Kit.GREEN, false, V(1, 1.25, 1))
	k.board("BEAR HANG\n(BEARS: THIS IS NOT FOR YOU)", b + V(-0.4, 0, -1.2), 180.0, 1.7, 0.7)
	k.board("CLIFF CAMP\n(CLIFF SOLD SEPARATELY)", k.on(1.5, -8.0), 185.0, 1.7, 0.8)


## A floatplane that landed short (root faces the water: -z).
func s_floatplane(k, _s) -> void:
	k.clear_r = 11.0
	k.vis = 420.0
	var w = Kit.CREAM
	k.tunnel(V(0, 0.7, 0), 0.0, 1.5, 1.5, 7.0, w, 0.1)
	k.gate("cabin", V(0, 1.45, 3.5), 0.0, 0.7, 0.7)
	k.gate("cabin", V(0, 1.45, -3.5), 0.0, 0.7, 0.7)
	k.box(V(1.72, 0.25, 7.0), V(0, 1.5, 0), Kit.RED, Vector3.ZERO, false)
	for sx in [-1.0, 1.0]:
		k.pipe(V(sx * 1.1, 0.3, -3.6), V(sx * 1.1, 0.3, 3.0), 0.32, Kit.TIN)
		k.beam(V(sx * 1.1, 0.5, -1.5), V(sx * 0.7, 0.8, -1.5), 0.07, Kit.STEEL, false)
		k.beam(V(sx * 1.1, 0.5, 1.5), V(sx * 0.7, 0.8, 1.5), 0.07, Kit.STEEL, false)
	k.box(V(5.4, 0.16, 1.7), V(3.5, 2.55, -0.6), w, V(0, 0, 6))
	k.box(V(5.0, 0.16, 1.7), V(-3.6, 0.9, -1.2), w, V(0, 14, -24))
	k.box(V(0.12, 1.5, 1.3), V(0, 3.0, 3.0), Kit.RED)
	k.cyl(0.6, 0.75, 1.1, V(1.2, 0.55, -6.2), Kit.STEEL, V(80, 30, 0), 10)
	k.box(V(0.14, 2.2, 0.06), V(1.2, 0.9, -6.9), Kit.BLACK, V(0, 30, 25), false)
	# The radio.
	k.crate(V(-3.2, 0, 2.0), 0.6)
	k.box(V(0.45, 0.3, 0.3), V(-3.2, 0.75, 2.0), Kit.STEEL)
	k.beam(V(-3.05, 0.9, 2.0), V(-2.8, 1.9, 2.0), 0.02, Kit.STEEL, false)
	k.glow(V(-3.3, 0.78, 1.84), Kit.RED, 0.03, 1.0)
	k.target("radio", V(-3.2, 0.8, 2.0), 1.0)
	# The suitcase.
	var s = k.mover("case", "item", V(3.5, 2.95, -0.6), {"dest": V(-5.5, 0.55, -2.5), "dr": 2.0, "name": "Suitcase", "mass": 0.12})
	s.box(V(0.6, 0.4, 0.2), Vector3.ZERO, Kit.BLUE)
	s.box(V(0.2, 0.06, 0.04), V(0, 0.23, 0), Kit.BLACK)
	var lp = k.on(-5.5, -2.5)
	k.crate(lp + V(0.5, 0, 0.6), 0.5)
	k.box(V(0.5, 0.35, 0.2), lp + V(-0.5, 0.18, 0.5), Kit.RED, V(0, 30, 0))
	k.board("LOST LUGGAGE\n(FOUND LUGGAGE)", lp + V(0, 0, 1.4), 170.0, 1.5, 0.7, Kit.WHITE)


## A footbridge over the gorge (root in mid-river; local x runs bank to bank).
func s_footbridge(k, _s) -> void:
	k.clear_r = 0.0
	k.vis = 500.0
	var wl = TQ.WATER_Y - k.origin.y
	var ends = []
	for side in [-1.0, 1.0]:
		var d = 12.0
		while d < 34.0 and k.g(side * d, 0) < wl + 1.3:
			d += 2.0
		ends.append(V(side * (d + 1.5), k.g(side * (d + 1.5), 0), 0))
	# The deck hangs a little above the lower bank; where the other bank is a
	# cliff the far end simply lands on a ledge cut into it.
	var deck = maxf(minf(ends[0].y, ends[1].y) + 0.4, wl + 3.6)
	var x0: float = ends[0].x
	var x1: float = ends[1].x
	var n = int((x1 - x0) / 2.0)
	for i in n:
		var t = (i + 0.5) / n
		var sag = sin(t * PI) * 0.7
		k.box(V((x1 - x0) / n + 0.02, 0.1, 1.4), V(lerpf(x0, x1, t), deck - sag, 0), Kit.WOOD)
	for e in ends:
		var base = minf(e.y, deck) - 0.6
		for sz in [-0.9, 0.9]:
			k.post(0.14, deck + 2.6 - base, V(e.x, base, sz), Kit.WOOD_D)
		k.beam(V(e.x, deck + 2.0, -0.9), V(e.x, deck + 2.0, 0.9), 0.14, Kit.WOOD_D)
		if e.y > deck + 0.5:
			k.box(V(2.4, 0.3, 2.4), V(e.x + signf(e.x) * 1.0, deck - 0.15, 0), Kit.ROCK_D)
	for sz in [-0.72, 0.72]:
		k.string(V(x0, deck + 1.9, sz), V(x1, deck + 1.9, sz), 12, [Kit.CANVAS], 1.7, 0.0)
	k.gate("under", V((x0 + x1) * 0.5, (wl + deck - 0.7) * 0.5 + 0.2, 0), 0.0, (x1 - x0) * 0.4, maxf((deck - 0.7 - wl) * 0.5 - 0.3, 0.8))
	k.pt("span", V((x0 + x1) * 0.5, deck - 0.6, 0))
	# The troll's toll booth, on the lower bank.
	var low: Vector3 = ends[0] if ends[0].y <= ends[1].y else ends[1]
	var b = k.on(low.x + signf(low.x) * 3.5, 2.4)
	k.shack(b, 1.5, 1.5, 2.0, Kit.GREEN, Kit.WOOD_D, 0.9, false)
	k.board("TOLL: 1 GOAT\nOR EXACT CHANGE", b + V(0, 0, -1.6), 180.0, 1.5, 0.7, Kit.YEL)
	k.glow(b + V(-0.2, 1.3, 0.3), Kit.YEL, 0.05)
	k.glow(b + V(0.2, 1.3, 0.3), Kit.YEL, 0.05)
	k.pt("troll", b + V(0, 1.2, -1.8))


## A Bigfoot blind: camo, patience, and forty blurry photographs.
func s_bigfoot_blind(k, _s) -> void:
	k.clear_r = 8.0
	k.shack(Vector3.ZERO, 3.2, 2.6, 2.1, Kit.CAMO, Kit.CAMO.darkened(0.2), 1.1)
	k.gate("blind", V(-1.6, 1.31, 0), 90.0, 0.45, 0.42)
	k.gate("blind", V(0, 0.95, -1.3), 0.0, 0.45, 0.9)
	for i in 10:
		k.box(V(0.3, 0.24, 0.02), V(-1.2 + (i % 5) * 0.6, 1.1 + (i / 5) * 0.45, 1.22), [Kit.WOOD_D, Kit.BARK, Kit.LEAF.darkened(0.3)][i % 3], Vector3.ZERO, false)
	k.label("ALL OF THESE ARE HIM\n(PROBABLY)", V(0, 0.7, 1.2), 180.0, 0.004, Color(0.9, 0.9, 0.8))
	for i in 5:
		k.rock(0.5, V(-2.2 + i * 1.1, 2.4, k.rng.randf_range(-0.8, 0.8)), Kit.LEAF, 0.6, false)
	# Trail camera.
	var c = k.on(4.0, -4.0)
	k.post(0.07, 1.3, c, Kit.BARK)
	k.box(V(0.2, 0.28, 0.14), c + V(0, 1.25, -0.1), Kit.CAMO)
	k.fx.append({"kind": "blink", "pos": c + V(0, 1.3, -0.19), "r": 0.03, "vis": 40.0})
	k.pt("cam", c + V(0, 1.2, -1.6))
	# Cast table.
	var t = k.on(-4.5, -3.0)
	k.box(V(1.8, 0.08, 0.9), t + V(0, 0.8, 0), Kit.WOOD)
	for sx in [-0.8, 0.8]:
		for sz in [-0.35, 0.35]:
			k.post(0.04, 0.8, t + V(sx, 0, sz), Kit.WOOD_D, false)
	for i in 6:
		k.ball(0.16, t + V(-0.7 + (i % 3) * 0.7, 0.88, -0.2 + (i / 3) * 0.4), Kit.WHITE, false, V(0.8, 0.3, 1.5))
	k.barrel(t + V(1.5, 0, 0.2), Kit.WHITE, 0.25, 0.5)
	k.pt("casts", t + V(0, 1.3, 0))
	k.board("RESEARCH IN PROGRESS\nPLEASE WALK NATURALLY", V(2.6, 0, -2.6), 200.0, 1.9, 0.8)


## The ranger station. Ranger Dale is out.
func s_ranger_station(k, _s) -> void:
	k.clear_r = 12.0
	k.vis = 420.0
	k.slab(5.4, 6.2, V(0, 0.08, -0.6), Kit.ROCK_D)
	k.shack(V(0, 0.08, 0), 5.0, 4.0, 2.5, Kit.WOOD_D, Kit.GREEN)
	k.gate("desk", V(-2.5, 1.64, 0), 90.0, 0.7, 0.5)
	k.gate("desk", V(0, 1.03, -2.0), 0.0, 0.5, 0.9)
	k.box(V(5.4, 0.08, 1.8), V(0, 2.75, -2.9), Kit.GREEN, V(-8, 0, 0))
	for sx in [-2.4, 2.4]:
		k.post(0.08, 2.5, V(sx, 0.08, -3.6), Kit.WOOD_D)
	k.beam(V(-2.4, 1.0, -3.6), V(-0.8, 1.0, -3.6), 0.07, Kit.WOOD_D)
	for i in 7:
		k.box(V(0.14, 0.2 + 0.06 * (i % 3), 0.26), V(-2.3 + i * 0.24, 1.14, -3.6), [Kit.WOOD_D, Kit.RED, Kit.BLACK, Kit.YEL, Kit.BLUE][i % 5], V(0, i * 23.0, 0), false)
	k.pt("boots", V(-1.6, 1.5, -4.2))
	k.box(V(1.4, 0.75, 0.7), V(1.4, 0.45, 1.3), Kit.WOOD)
	k.glow(V(1.8, 1.0, 1.3), Kit.YEL, 0.08, 2.0)
	k.fx.append({"kind": "light", "pos": V(0.8, 1.6, 0.8), "color": Color(1, 0.85, 0.6), "energy": 0.7, "range": 5.0})
	var f = k.on(5.5, -4.5)
	k.post(0.07, 9.0, f, Kit.WHITE)
	k.box(V(1.5, 0.9, 0.04), f + V(0.8, 8.4, 0), Kit.GREEN, Vector3.ZERO, false)
	k.ball(0.12, f + V(0, 9.05, 0), Kit.YEL, false)
	k.pt("flag", f + V(0, 9.5, 0))
	k.board("RANGER DALE IS OUT\nLEAVE COMPLAINTS\nIN THE CREEK", V(-4.5, 0, -4.0), 170.0, 2.0, 1.1, Kit.WOOD_D, Color(0.95, 0.9, 0.6))


## Fridgehenge.
func s_henge(k, _s) -> void:
	k.clear_r = 12.0
	k.vis = 420.0
	for i in 12:
		var a = i * TAU / 12.0
		var b = k.on(cos(a) * 7.0, sin(a) * 7.0, -0.1)
		k.box(V(0.8, 1.9, 0.72), b + V(0, 0.95, 0), Kit.WHITE if i % 4 != 1 else Kit.CREAM, V(0, -rad_to_deg(a) + 90.0, 0))
		k.box(V(0.04, 0.5, 0.04), b + V(0, 1.3, 0) + Vector3(cos(a), 0, sin(a)) * -0.38, Kit.STEEL, V(0, -rad_to_deg(a) + 90.0, 0), false)
	for j in 3:
		# A lintel fridge across each pair i = 4j, 4j + 1; the arch is between them.
		var a0 = (j * 4) * TAU / 12.0
		var a1 = (j * 4 + 1) * TAU / 12.0
		var mid = (a0 + a1) * 0.5
		var c = k.on(cos(mid) * 7.0, sin(mid) * 7.0)
		var top = maxf(k.g(cos(a0) * 7.0, sin(a0) * 7.0), k.g(cos(a1) * 7.0, sin(a1) * 7.0)) + 1.8
		k.box(V(4.3, 0.72, 0.8), V(c.x, top + 0.36, c.z), Kit.WHITE, V(0, -rad_to_deg(mid) + 90.0, 0))
		k.gate("arches", V(c.x, (c.y + top) * 0.5, c.z), -rad_to_deg(mid) + 90.0, 0.9, maxf((top - c.y) * 0.5 - 0.1, 0.6))
	k.box(V(2.1, 0.45, 0.95), V(0, 0.23, 0), Kit.PURPLE)
	k.box(V(2.1, 0.6, 0.25), V(0, 0.7, 0.45), Kit.PURPLE)
	k.box(V(0.25, 0.3, 0.95), V(-1.0, 0.6, 0), Kit.PURPLE)
	k.box(V(0.25, 0.3, 0.95), V(1.0, 0.6, 0), Kit.PURPLE)
	k.pt("couch", V(0, 0.5, -0.1))
	k.pt("hum", V(0, 1.8, -2.5))
	k.board("FRIDGEHENGE\nPURPOSE UNKNOWN\nWARRANTY EXPIRED", k.on(0, -9.5), 180.0, 2.0, 1.1)


## A small quarry: rubble walls, a crane, a shed, a pond.
func s_quarry(k, _s) -> void:
	k.clear_r = 15.0
	k.vis = 420.0
	for i in 8:
		var a = deg_to_rad(-20.0 + i * 31.0)
		var p = k.on(cos(a) * 11.0, sin(a) * 11.0 + 1.0, -0.3)
		k.rubble(p, V(6.0, 3.5 + (i % 3) * 0.9, 3.0), 7, Kit.ROCK if i % 2 else Kit.ROCK_D)
	k.pool(k.on(0, 4, 0.02), 3.2, Kit.WATER)
	var c = k.on(-5, 1)
	k.post(0.2, 7.5, c, Kit.YEL)
	k.beam(c + V(0, 7.2, 0), c + V(6.5, 7.6, 0), 0.22, Kit.YEL)
	k.beam(c + V(0, 5.0, 0), c + V(4.0, 7.4, 0), 0.1, Kit.YEL, false)
	k.beam(c + V(6.2, 7.5, 0), c + V(6.2, 3.6, 0), 0.03, Kit.BLACK, false)
	k.torus(0.12, 0.2, c + V(6.2, 3.4, 0), Kit.STEEL, V(90, 0, 0))
	k.pt("hook", c + V(6.2, 2.9, 0))
	var s = k.on(7, -5)
	k.shack(s, 2.4, 2.4, 2.2, Kit.RED, Kit.TIN, 1.0, false)
	k.board("EMPTY.\nWE CHECKED.\nTWICE.", s + V(0, 0.6, 1.1), 180.0, 1.2, 0.8, Kit.WHITE, Color(0.1, 0.08, 0.06), 0.0)
	k.board("DANGER\nDYNAMITE", s + V(-1.9, 0, -1.4), 180.0, 1.1, 0.7, Kit.YEL, Color(0.7, 0.1, 0.1))
	k.pt("shed", s + V(0, 1.0, 0.2))
	var b = k.mover("boulder", "rigid", k.on(-2.5, -5.5, 0.75), {"r": 0.7, "mass": 0.15, "goal": k.on(0, 4, 0.5), "gr": 2.8, "damp": 0.25, "adamp": 0.3})
	b.ball(0.7, Vector3.ZERO, Kit.ROCK, false, V(1, 0.95, 1.05))
	k.pt("boulder", k.on(-2.5, -5.5, 1.6))


## The hermit's place: a shack, a dish, gnomes, and a mailbox well down the path.
func s_hermit(k, _s) -> void:
	k.clear_r = 9.0
	k.vis = 380.0
	k.slab(4.4, 3.8, V(0, 0.06, 0), Kit.ROCK_D)
	k.shack(V(0, 0.06, 0), 4.0, 3.4, 2.3, Kit.WOOD, Kit.RUST, 1.0)
	k.box(V(0.5, 1.6, 0.5), V(1.3, 3.1, 0.8), Kit.ROCK_D)
	k.box(V(1.0, 0.1, 0.6), V(0, 0.11, -2.2), Kit.WOOD)
	k.board("GONE FISHING\nSINCE 2009", V(1.5, 0.9, -1.78), 180.0, 0.9, 0.5, Kit.WOOD_L, Color(0.1, 0.08, 0.06), 0.0)
	var d = k.on(4.0, 1.0)
	k.post(0.08, 3.0, d, Kit.STEEL)
	k.cyl(1.0, 0.12, 0.4, d + V(0, 3.1, -0.15), Kit.WHITE, V(-60, 0, 0), 12)
	k.beam(d + V(0, 3.1, -0.15), d + V(0, 3.55, -0.95), 0.03, Kit.STEEL, false)
	k.pt("dish", d + V(0, 3.7, -1.3))
	var gp = k.on(-4.5, -2.0)
	for i in 14:
		var p = k.on(-4.5 - 1.4 + (i % 5) * 0.7, -2.0 - 0.6 + (i / 5) * 0.6)
		k.cyl(0.1, 0.13, 0.28, p + V(0, 0.14, 0), [Kit.BLUE, Kit.GREEN, Kit.WHITE][i % 3], Vector3.ZERO, 6, false)
		k.cyl(0.0, 0.12, 0.26, p + V(0, 0.42, 0), Kit.RED, Vector3.ZERO, 6, false)
	k.pt("gnomes", gp + V(0, 0.9, 0))
	var mb = k.on(0.5, -27.0)
	k.post(0.06, 1.1, mb, Kit.WOOD_D)
	k.box(V(0.28, 0.24, 0.5), mb + V(0, 1.2, 0), Kit.TIN)
	k.board("HERMIT\nNO JUNK MAIL\nNO MAIL", mb + V(0.9, 0, 0), 180.0, 1.1, 0.8)
	var parcel = k.mover("mail", "item", mb + V(0, 1.5, 0), {"dest": V(0, 0.4, -2.2), "dr": 2.2, "name": "Parcel", "mass": 0.07})
	parcel.box(V(0.34, 0.24, 0.3), Vector3.ZERO, Kit.WOOD_L)
	parcel.box(V(0.36, 0.05, 0.05), V(0, 0.1, 0), Kit.RED)


# --- Coast Range ------------------------------------------------------------------------

func s_logging_camp(k, _s) -> void:
	k.clear_r = 14.0
	k.vis = 420.0
	var b = k.on(-5, 2)
	k.slab(6.4, 4.0, b + V(0, 0.06, 0), Kit.ROCK_D)
	k.shack(b + V(0, 0.06, 0), 6.0, 3.6, 2.4, Kit.WOOD_D, Kit.TIN)
	k.gate("bunk", b + V(0, 1.0, -1.8), 0.0, 0.5, 0.9)
	k.gate("bunk", b + V(-3.0, 1.56, 0), 90.0, 0.6, 0.5)
	for i in 3:
		k.box(V(0.8, 0.3, 1.8), b + V(-1.6 + i * 1.7, 0.5, 0.8), Kit.CANVAS)
	var c = k.on(4, 3)
	for sx in [-1.8, 1.8]:
		for sz in [-1.4, 1.4]:
			k.post(0.1, 2.4, c + V(sx, 0, sz), Kit.WOOD_D)
	k.box(V(4.4, 0.08, 3.6), c + V(0, 2.5, 0), Kit.TIN, V(6, 0, 0))
	k.box(V(3.0, 0.08, 0.9), c + V(0, 0.8, 0), Kit.WOOD)
	k.box(V(3.0, 0.06, 0.3), c + V(0, 0.45, 0.8), Kit.WOOD)
	k.torus(0.16, 0.2, c + V(0, 1.95, -1.6), Kit.STEEL, V(90, 0, 0))
	k.target("triangle", c + V(0, 1.95, -1.6), 0.35)
	# Steam donkey on its sled.
	var d = k.on(1.5, -5.5)
	k.pipe(d + V(-0.8, 0.2, -2.0), d + V(-0.8, 0.2, 2.0), 0.2, Kit.BARK)
	k.pipe(d + V(0.8, 0.2, -2.0), d + V(0.8, 0.2, 2.0), 0.2, Kit.BARK)
	k.cyl(0.8, 0.8, 2.6, d + V(0, 1.7, 0.8), Kit.RUST, Vector3.ZERO, 10)
	k.cyl(0.5, 0.5, 1.4, d + V(0, 0.9, -1.0), Kit.STEEL, V(0, 0, 90), 10)
	k.pt("donkey", d + V(0, 3.06, 0.8))
	k.board("CAMP 9\nDAYS SINCE LAST\nFLAPJACK INCIDENT: 0", k.on(0, -9.0), 180.0, 2.2, 1.1)


## A small fire lookout on stilts (root faces downhill: -z).
func s_fire_lookout(k, _s) -> void:
	k.clear_r = 10.0
	k.vis = 700.0
	var H = 6.0
	for sx in [-1.9, 1.9]:
		for sz in [-1.9, 1.9]:
			var gy = k.g(sx * 1.3, sz * 1.3) - 0.5
			k.beam(V(sx * 1.3, gy, sz * 1.3), V(sx, H, sz), 0.2, Kit.WOOD_D)
	k.beam(V(-2.3, 2.5, -2.3), V(2.3, 2.5, -2.3), 0.1, Kit.WOOD_D, false)
	k.beam(V(-2.3, 2.5, 2.3), V(2.3, 2.5, 2.3), 0.1, Kit.WOOD_D, false)
	k.box(V(4.8, 0.14, 4.8), V(0, H, 0), Kit.WOOD)
	for a in 4:
		var d = Vector3(cos(a * PI * 0.5), 0, sin(a * PI * 0.5))
		var side = Vector3(-d.z, 0, d.x)
		k.beam(V(0, H + 0.9, 0) + d * 2.35 - side * 2.35, V(0, H + 0.9, 0) + d * 2.35 + side * 2.35, 0.06, Kit.WOOD_D, false)
	# Cab 3.2 square; the front (-z) shutter is propped open.
	var y = H + 0.07
	k.box(V(3.2, 2.2, 0.1), V(0, y + 1.1, 1.6), Kit.CREAM)
	k.box(V(0.1, 2.2, 3.2), V(-1.6, y + 1.1, 0), Kit.CREAM)
	k.box(V(0.1, 2.2, 3.2), V(1.6, y + 1.1, 0), Kit.CREAM)
	k.box(V(3.2, 0.9, 0.1), V(0, y + 0.45, -1.6), Kit.CREAM)
	k.box(V(3.2, 0.3, 0.1), V(0, y + 2.05, -1.6), Kit.CREAM)
	k.box(V(0.7, 1.0, 0.1), V(-1.25, y + 1.4, -1.6), Kit.CREAM)
	k.box(V(0.7, 1.0, 0.1), V(1.25, y + 1.4, -1.6), Kit.CREAM)
	k.box(V(1.8, 0.06, 1.0), V(0, y + 2.2, -2.1), Kit.GREEN, V(-25, 0, 0), false)
	k.cyl(0.0, 2.9, 1.1, V(0, y + 2.75, 0), Kit.GREEN, V(0, 45, 0), 4, false)
	k.box(V(3.6, 0.1, 3.6), V(0, y + 2.22, 0), Kit.GREEN)
	k.box(V(0.9, 0.7, 0.6), V(0.9, y + 0.35, 0.9), Kit.WOOD)
	k.box(V(0.26, 0.1, 0.2), V(0.9, y + 0.76, 0.9), Kit.SKY, Vector3.ZERO, false)
	k.ball(0.06, V(1.15, y + 0.78, 0.8), Kit.RED, false)
	k.pt("lunch", V(0.3, y + 1.2, 0.3))
	k.pt("catwalk", V(0, H + 0.12, -2.0))
	k.post(0.03, 2.0, V(0, y + 3.2, 0), Kit.STEEL, false)
	k.pt("rod", V(0, y + 5.5, 0))
	k.ladder(V(2.2, k.g(2.2, 3.4), 3.4), V(2.2, H, 2.45))
	k.board("LOOKOUT CLOSED\nFOR LUNCH\n(SINCE 1996)", k.on(-3.5, -4.5), 180.0, 1.8, 1.0)


func s_ufo_debris(k, _s) -> void:
	k.clear_r = 13.0
	var hull = Color("8f8fa8")
	for i in 9:
		var p = k.on(k.rng.randf_range(-8, 8), k.rng.randf_range(-7, 7), 0.3)
		if p.distance_to(V(-5, 0, 0)) < 3.5:
			continue
		k.box(V(k.rng.randf_range(1.0, 2.4), 0.08, k.rng.randf_range(0.8, 1.8)), p, hull, V(k.rng.randf_range(-35, 35), k.rng.randf() * 360.0, k.rng.randf_range(-35, 35)), false)
	k.cyl(2.2, 3.0, 0.5, k.on(4, 4, 0.1), hull, V(18, 0, 10), 12)
	k.dome(1.3, k.on(4, 4, 0.3), Color(0.5, 0.9, 0.8, 0.5), Vector3.ONE, 0.6)
	# Hazmat tent: open at both ends.
	k.tunnel(V(-5, 0, 0), 90.0, 2.2, 2.0, 4.0, Kit.YEL, 0.08)
	k.gate("tent", V(-7.0, 1.0, 0), 90.0, 0.9, 0.9)
	k.gate("tent", V(-3.0, 1.0, 0), 90.0, 0.9, 0.9)
	k.box(V(1.6, 0.06, 0.7), V(-5, 0.8, 0.7), Kit.STEEL)
	# The humming core.
	var c = k.on(3, -3)
	k.torus(0.9, 1.3, c + V(0, 0.05, 0), Kit.DIRT)
	k.ball(0.5, c + V(0, 0.35, 0), Kit.PURPLE, true, Vector3.ONE, 2.2)
	k.fx.append({"kind": "light", "pos": c + V(0, 1.0, 0), "color": Color(0.7, 0.4, 1.0), "energy": 1.2, "range": 6.0})
	k.target("core", c + V(0, 0.4, 0), 1.0)
	# The shard and the cooler it belongs in.
	var sh = k.mover("shard", "item", k.on(0.5, -6.0, 0.3), {"dest": V(-5, 0.75, -2.6), "dr": 1.7, "name": "Glowing shard", "mass": 0.05})
	sh.box(V(0.12, 0.4, 0.1), Vector3.ZERO, Color("7dffb0"), V(0, 0, 25), false, 2.5)
	k.box(V(0.7, 0.5, 0.5), V(-5, 0.25, -2.6), Kit.BLUE)
	k.box(V(0.74, 0.08, 0.54), V(-5, 0.54, -2.75), Kit.WHITE, V(-40, 0, 0), false)
	k.board("SAMPLES\n(NOT LUNCH)", V(-3.8, 0, -3.0), 180.0, 1.0, 0.6, Kit.WHITE)
	for i in 6:
		var a = i * TAU / 6.0
		k.post(0.04, 1.0, k.on(cos(a) * 10.5, sin(a) * 10.5), Kit.YEL, false)
	k.board("WEATHER BALLOON.\nOFFICIALLY.\nPLEASE STOP ASKING.", k.on(0, -11.0), 180.0, 2.2, 1.1, Kit.WHITE)


## A school bus that has been here long enough to have a lawn.
func s_bus(k, _s) -> void:
	k.clear_r = 9.0
	k.vis = 420.0
	k.tunnel(V(0, 0.6, 0), 0.0, 2.0, 1.8, 8.0, Kit.YEL, 0.1)
	k.box(V(2.2, 0.85, 1.5), V(0, 1.02, -4.75), Kit.YEL)
	k.box(V(2.2, 0.8, 0.1), V(0, 1.0, -4.0), Kit.YEL)
	k.gate("through", V(0, 1.5, 4.0), 0.0, 0.9, 0.85)
	k.gate("through", V(0, 1.9, -4.0), 0.0, 0.9, 0.45)
	for sx in [-1.12, 1.12]:
		k.box(V(0.02, 0.55, 6.6), V(sx, 1.85, 0.3), Kit.BLACK, Vector3.ZERO, false)
		for sz in [-3.3, 2.6]:
			k.cyl(0.5, 0.5, 0.3, V(sx * 0.9, 0.4, sz), Kit.BLACK, V(0, 0, 90), 10)
	for i in 5:
		k.box(V(0.8, 0.5, 0.1), V(-0.55 if i % 2 else 0.55, 1.0, -2.5 + i * 1.3), Kit.GREEN.darkened(0.3))
	for i in 9:
		k.dome(k.rng.randf_range(0.4, 0.8), V(k.rng.randf_range(-0.8, 0.8), 2.55, k.rng.randf_range(-3.6, 3.6)), Kit.MOSS, V(1, 0.3, 1))
	k.box(V(0.6, 0.05, 0.5), V(0.2, 2.9, 1.2), Kit.SKY)
	k.box(V(0.6, 0.5, 0.05), V(0.2, 3.1, 1.5), Kit.SKY, V(-15, 0, 0))
	k.pt("roof", V(0.2, 2.75, 0.2))
	k.ball(0.14, V(0, 1.1, -5.55), Kit.STEEL, false, Vector3.ONE, 0.0)
	k.target("horn", V(0, 1.1, -5.6), 0.4)
	k.label("SUTHERLIN SCHOOL DIST.\nFIELD TRIP (ONGOING)", V(1.13, 1.2, 0), 90.0, 0.007, Color(0.1, 0.1, 0.1))
	k.label("SUTHERLIN SCHOOL DIST.\nFIELD TRIP (ONGOING)", V(-1.13, 1.2, 0), -90.0, 0.007, Color(0.1, 0.1, 0.1))


## KUMP 88.1, broadcasting from a trailer to nobody.
func s_radio(k, _s) -> void:
	k.clear_r = 11.0
	k.vis = 600.0
	k.slab(5.4, 2.8, V(0, 0.3, 0), Kit.ROCK_D)
	k.shack(V(0, 0.3, 0), 5.0, 2.4, 2.2, Kit.TIN, Kit.WHITE, 0.9)
	k.box(V(1.6, 0.75, 0.7), V(1.2, 0.68, 0.7), Kit.WOOD)
	k.glow(V(1.2, 1.15, 0.7), Kit.RED, 0.06, 2.0)
	k.pt("booth", V(0.2, 1.3, 0.1))
	k.cyl(0.6, 0.08, 0.25, V(-1.2, 2.85, 0), Kit.WHITE, V(-40, 0, 0), 10)
	k.target("on_air", V(-1.2, 2.8, 0), 1.0)
	var mb = k.on(6, 2)
	for a in 3:
		var d = Vector3(cos(a * TAU / 3.0), 0, sin(a * TAU / 3.0)) * 0.5
		k.beam(mb + d, mb + d * 0.3 + V(0, 16, 0), 0.08, Kit.RED)
	for i in 7:
		var y = 2.0 + i * 2.2
		for a in 3:
			var d0 = Vector3(cos(a * TAU / 3.0), 0, sin(a * TAU / 3.0)) * 0.45
			var d1 = Vector3(cos((a + 1) * TAU / 3.0), 0, sin((a + 1) * TAU / 3.0)) * 0.45
			k.beam(mb + d0 + V(0, y, 0), mb + d1 + V(0, y + 1.0, 0), 0.03, Kit.WHITE, false)
	k.fx.append({"kind": "blink", "pos": mb + V(0, 16.3, 0), "r": 0.2, "vis": 500.0})
	var hs = [5.0, 9.0, 13.0]
	for i in 3:
		var sx = 1.9 if i % 2 == 0 else -1.9
		var c = mb + V(sx, hs[i], 0)
		k.beam(mb + V(0, hs[i], 0), c - V(signf(sx) * 1.05, 0, 0), 0.06, Kit.STEEL, false)
		k.torus(0.92, 1.05, c, Kit.YEL, V(90, 0, 0), 0.3)
		k.gate("loops", c, 0.0, 0.85, 0.85)
	k.board("KUMP 88.1\nALL ELK, ALL THE TIME", k.on(0, -4.5), 180.0, 2.2, 0.9, Kit.WHITE, Color(0.7, 0.1, 0.1))


## The 9th Annual Scarecrow Convention.
func s_scarecrows(k, _s) -> void:
	k.clear_r = 12.0
	var cols = [Kit.RED, Kit.BLUE, Kit.GREEN, Kit.ORANGE, Kit.PURPLE, Kit.YEL, Kit.PINK, Kit.SKY]
	var n = 0
	for row in 3:
		for i in 3:
			var p = k.on(-2.6 + i * 2.6, -1.0 + row * 2.4)
			k.box(V(1.2, 0.5, 0.7), p + V(0, 0.25, 0.5), Kit.HAY)
			if row == 2 and i == 2:
				k.scarecrow(p, 0.0 if k.night else 180.0, Kit.WHITE, Kit.WHITE)
				k.target("blank", p + V(0, 1.3, 0), 0.7)
			else:
				k.scarecrow(p, 0.0 if k.night else 180.0, cols[n % cols.size()])
			n += 1
	var pd = k.on(0, -6)
	k.box(V(0.9, 1.1, 0.6), pd + V(0, 0.55, 0), Kit.WOOD_D)
	k.pt("podium", pd + V(0, 1.16, 0))
	k.scarecrow(pd + V(0, 0, -1.0), 0.0, Kit.BLACK, Kit.BLACK)
	k.pt("night", k.on(0, 1.5, 1.6))
	for sx in [-5.0, 5.0]:
		k.post(0.08, 3.6, k.on(sx, -7.5), Kit.WOOD_D)
	k.box(V(10.0, 1.1, 0.05), k.on(0, -7.5, 3.1), Kit.WHITE, Vector3.ZERO, false)
	k.label("9th ANNUAL SCARECROW CONVENTION\nKEYNOTE: 'CROWS: STILL A PROBLEM?'", k.on(0, -7.47, 3.1), 0.0, 0.007, Color(0.5, 0.1, 0.1), true, 110.0)


## A beaver dam with paperwork (root faces the creek: -z).
func s_beaver_dam(k, _s) -> void:
	k.clear_r = 9.0
	var wl = TQ.WATER_Y - k.origin.y
	for i in 26:
		var x = k.rng.randf_range(-8.0, 8.0)
		var z = -10.0 + k.rng.randf_range(-1.2, 1.2)
		var y = maxf(k.g(x, z), wl - 0.6) + k.rng.randf_range(0.1, 0.9)
		k.pipe(V(x - k.rng.randf_range(0.8, 1.6), y, z + k.rng.randf_range(-0.8, 0.8)), V(x + k.rng.randf_range(0.8, 1.6), y + k.rng.randf_range(-0.3, 0.3), z + k.rng.randf_range(-0.8, 0.8)), k.rng.randf_range(0.1, 0.2), Kit.BARK if i % 2 else Kit.WOOD_D)
	# Lodge: a stick-covered room, door to -x.
	var c = V(3.5, 0, -2.5)
	k.tunnel(c, 90.0, 1.7, 1.4, 3.4, Kit.WOOD_D, 0.2)
	k.box(V(0.2, 1.6, 2.1), c + V(1.8, 0.8, 0), Kit.WOOD_D)
	for i in 18:
		var a = k.rng.randf() * TAU
		k.pipe(c + V(cos(a) * 2.4, 0.1, sin(a) * 1.9), c + V(cos(a) * 0.9, 1.5, sin(a) * 1.0), 0.08, Kit.BARK, false)
	k.box(V(0.9, 0.05, 0.6), c + V(0.9, 0.6, 0), Kit.SKY, V(0, 0, 12), false)
	k.box(V(0.05, 0.6, 0.05), c + V(0.9, 0.3, 0), Kit.WOOD, Vector3.ZERO, false)
	k.pt("blueprint", c + V(0.4, 0.8, 0))
	for i in 3:
		k.dome(0.14, c + V(-0.6 + i * 0.5, 1.6, 0.3), Kit.YEL)
	k.pt("hardhat", c + V(0.3, 1.66, -0.2))
	# Sluice control.
	var s = k.on(-6.0, -6.5)
	k.box(V(0.8, 0.9, 0.5), s + V(0, 0.45, 0), Kit.STEEL)
	k.label("FLOW:\nMORE / LESS / CHAOS", s + V(0, 0.55, -0.26), 180.0, 0.0035, Color(1, 1, 1))
	var lv = k.mover("lever", "rigid", s + V(0, 1.45, 0), {"box": V(0.14, 1.0, 0.14), "mass": 0.03, "dist": 1.0})
	lv.box(V(0.1, 1.0, 0.1), Vector3.ZERO, Kit.RED)
	lv.ball(0.12, V(0, 0.5, 0), Kit.BLACK, false)
	k.pt("lever", s + V(0, 1.6, 0))
	k.board("DAM PERMIT No. 0001\nAPPLICANT: B. EAVER, P.E.", V(-1.5, 0, 1.5), 170.0, 2.0, 0.8, Kit.WHITE)


## Last gas for a very long time.
func s_gas(k, _s) -> void:
	k.clear_r = 13.0
	k.vis = 480.0
	for sx in [-3.0, 3.0]:
		k.post(0.15, 3.4, k.on(sx, -4.0, -0.3), Kit.WHITE)
	k.box(V(8.0, 0.3, 5.0), V(0, 3.35, -4.0), Kit.WHITE)
	k.box(V(8.05, 0.1, 5.05), V(0, 3.3, -4.0), Kit.RED, Vector3.ZERO, false)
	k.slab(4.0, 1.2, V(0, 0.15, -4.0), Kit.ROCK)
	for sx in [-1.2, 1.2]:
		k.box(V(0.6, 1.5, 0.4), V(sx, 0.9, -4.0), Kit.RED)
		k.box(V(0.5, 0.35, 0.42), V(sx, 1.3, -4.0), Kit.WHITE, Vector3.ZERO, false)
		k.ball(0.22, V(sx, 1.85, -4.0), Kit.WHITE, false, Vector3.ONE, 0.4)
	var o = V(0, 0.1, 2.5)
	k.slab(5.4, 3.9, o, Kit.ROCK_D)
	k.shack(o, 5.0, 3.5, 2.5, Kit.CREAM, Kit.RED)
	k.gate("office", o + V(0, 0.95, -1.75), 0.0, 0.5, 0.9)
	k.gate("office", o + V(-2.5, 1.56, 0), 90.0, 0.6, 0.5)
	k.box(V(2.0, 0.9, 0.5), o + V(1.0, 0.45, 0.8), Kit.WOOD)
	var bp = k.on(3.4, -1.2)
	k.post(0.04, 1.0, bp, Kit.STEEL)
	k.dome(0.16, bp + V(0, 1.0, 0), Kit.YEL)
	k.target("bell", bp + V(0, 1.08, 0), 0.38)
	var sp = k.on(-6.5, -7.0)
	k.post(0.12, 5.0, sp, Kit.WHITE)
	k.board("REGULAR  31c\nPREMIUM  34c\nDRONE FUEL  ASK", sp + V(0, 2.6, -0.14), 180.0, 2.4, 1.6, Kit.WHITE, Color(0.7, 0.1, 0.1), 0.0)
	k.pt("price", sp + V(0, 3.4, -3.0))


## A fishing boat on a ridge, sixty kilometres from the sea.
func s_boat(k, _s) -> void:
	k.clear_r = 11.0
	k.vis = 600.0
	var roll = V(0, 0, 9)
	k.box(V(3.0, 1.6, 7.0), V(0, 0.9, 0.5), Kit.BLUE, roll)
	k.cyl(0.05, 1.5, 3.0, V(0, 0.9, -4.4), Kit.BLUE, V(-90, 0, 9), 4)
	k.box(V(3.1, 0.12, 7.1), V(-0.12, 1.72, 0.5), Kit.WOOD, roll)
	k.tunnel(V(-0.2, 1.8, 1.8), 0.0, 1.8, 1.8, 2.4, Kit.WHITE, 0.1)
	k.gate("wheel", V(-0.2, 2.7, 0.6), 0.0, 0.8, 0.8)
	k.gate("wheel", V(-0.2, 2.7, 3.0), 0.0, 0.8, 0.8)
	k.torus(0.25, 0.32, V(-0.2, 2.7, 1.2), Kit.WOOD_D, V(90, 0, 0))
	k.post(0.07, 4.2, V(-0.2, 1.8, -1.6), Kit.WOOD_D)
	k.cyl(0.08, 0.22, 0.3, V(-0.2, 3.1, -2.0), Kit.YEL, Vector3.ZERO, 8, false, 0.2)
	k.beam(V(-0.2, 3.5, -1.6), V(-0.2, 3.3, -2.0), 0.03, Kit.BLACK, false)
	k.target("bell", V(-0.2, 3.1, -2.0), 0.38)
	k.label("SS NOWHERE NEAR", V(1.52, 1.1, -1.0), 90.0, 0.01, Color(1, 1, 1))
	k.label("SS NOWHERE NEAR", V(-1.55, 1.1, -1.0), -90.0, 0.01, Color(1, 1, 1))
	var a = k.on(3.2, -6.5)
	k.string(V(0.6, 1.6, -4.6), a + V(0, 0.2, 0), 10, [Kit.STEEL], 0.5, 0.07)
	k.beam(a + V(0, 0, 0), a + V(0, 1.0, 0), 0.1, Kit.STEEL)
	k.beam(a + V(-0.5, 0.25, 0), a + V(0.5, 0.25, 0), 0.1, Kit.STEEL)
	k.pt("anchor", a + V(0, 1.2, 0))
	for sx in [-2.2, 2.2]:
		k.beam(k.on(sx * 1.4, 0.5), V(sx * 0.65, 1.2, 0.5), 0.14, Kit.WOOD_D)
