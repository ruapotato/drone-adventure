extends RefCounted
## Single-prop finds of the Wilds. Every builder is b_<kind>(k, f): k is a
## wilds_kit.gd, f the FINDS entry. Local frame: y = 0 is the ground at the
## anchor, -z is the front. The find's part key is "".

const Kit = preload("res://features/wilds/wilds_kit.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")


func V(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)


# --- Sets -------------------------------------------------------------------------------

## One board of a roadside rhyme (faces +z: the way you come from).
func b_board(k, f) -> void:
	k.vis = 420.0
	k.clear_r = 9.0
	k.board(str(f.line), k.on(0, 0, -0.2), 0.0, 4.6, 1.5, Kit.RED, Color(1, 1, 1), 2.6)
	k.pt("", V(0, 3.4, 2.5))


## A trail register: a lectern box with a flat lid to land on.
func b_register(k, f) -> void:
	k.clear_r = 6.0
	k.post(0.12, 1.0, V(0, -0.3, 0), Kit.WOOD_D)
	k.box(V(1.0, 0.3, 0.8), V(0, 0.85, 0), Kit.WOOD)
	k.box(V(1.1, 0.06, 0.9), V(0, 1.03, 0), Kit.GREEN)
	k.box(V(0.06, 0.4, 0.06), V(0.62, 1.2, 0), Kit.YEL, Vector3.ZERO, false)
	k.board("TRAIL REGISTER\nLAND TO SIGN\nlast entry:\n" + str(f.entry), V(1.6, 0, 0.3), 180.0, 1.9, 1.2, Kit.WOOD_L, Color(0.1, 0.08, 0.06), 0.7)
	k.rock(0.5, V(-0.9, 0.1, 0.4), Kit.ROCK, 0.7, false)
	k.rock(0.3, V(-0.8, 0.5, 0.4), Kit.ROCK_D, 0.7, false)
	k.rock(0.18, V(-0.8, 0.8, 0.4), Kit.ROCK, 0.7, false)
	k.pt("", V(0, 1.1, 0))


## A hot spring pool; `v` picks who got there first.
func b_spring(k, f) -> void:
	k.clear_r = 8.0
	k.pool(V(0, 0.02, 0), 2.2, Kit.WATER, 0.25)
	k.fx.append({"kind": "steam", "pos": V(0, 0.4, 0), "r": 1.3, "n": 9})
	for i in 10:
		var a = i * TAU / 10.0
		k.rock(0.55, V(cos(a) * 2.7, 0.15, sin(a) * 2.7), Kit.ROCK if i % 2 else Kit.ROCK_D)
	match str(f.get("v", "")):
		"ducks":
			for i in 7:
				var p = V(cos(i * 0.9) * (0.4 + i * 0.2), 0.14, sin(i * 0.9) * (0.4 + i * 0.2))
				k.ball(0.13, p, Kit.YEL, false, V(1, 0.8, 1.2))
				k.ball(0.08, p + V(0, 0.14, -0.1), Kit.YEL, false)
		"sign":
			k.board("NO DIVING\n(IT IS 30 cm DEEP)", V(0, 0, 3.4), 180.0, 1.6, 0.8, Kit.WHITE, Color(0.7, 0.1, 0.1))
		"menu":
			k.cyl(0.5, 0.5, 0.05, V(0.5, 0.1, 0.2), Kit.WOOD, Vector3.ZERO, 10, false)
			k.cyl(0.07, 0.07, 0.3, V(0.5, 0.27, 0.2), Kit.RED, Vector3.ZERO, 8, false)
			k.board("SPA MENU\nSOAK ........ FREE\nLONG SOAK ... FREE\nTOWEL ....... NO", V(-3.4, 0, 1.0), 120.0, 1.7, 1.1)
		"frogs":
			for i in 6:
				var a = 0.4 + i * 0.35
				k.ball(0.11, V(cos(a) * 2.1, 0.38, sin(a) * 2.1), Kit.GREEN, false, V(1.2, 0.7, 1))
		"towels":
			k.box(V(0.7, 0.03, 1.3), V(3.4, 0.03, 0.5), Kit.PINK, V(0, 20, 0), false)
			k.box(V(0.12, 0.04, 0.26), V(3.2, 0.03, -0.8), Kit.BLUE, V(0, 10, 0), false)
			k.box(V(0.12, 0.04, 0.26), V(3.45, 0.03, -0.75), Kit.BLUE, V(0, -15, 0), false)
			k.board("BACK IN 5 MIN\n(written 2019)", V(3.8, 0, 1.8), 200.0, 1.3, 0.6)
		"noodles":
			k.cyl(0.28, 0.24, 0.3, V(1.9, 0.2, -0.3), Kit.STEEL, Vector3.ZERO, 10, false)
			k.box(V(0.5, 0.02, 0.02), V(1.9, 0.38, -0.3), Kit.WOOD_L, V(0, 30, 0), false)
			k.board("TOO HOT FOR YOU\nJUST RIGHT FOR NOODLES", V(-3.2, 0, -1.8), 60.0, 1.9, 0.7)
	k.pt("", V(0, 0.9, 0))


## One of Ranger Dale's very specific warning signs.
func b_sign(k, f) -> void:
	k.clear_r = 6.0
	k.board(str(f.sign), V(0, -0.2, 0), 180.0, 2.3, 1.3, Kit.YEL, Color(0.1, 0.08, 0.06), 1.5)
	k.label("- Ranger Dale", V(0.5, 1.5, -0.04), 180.0, 0.004, Color(0.1, 0.08, 0.06))
	k.pt("", V(0, 1.9, -2.0))


## A clue on a tin plate nailed to a post (clue trails).
func b_clue(k, f) -> void:
	k.clear_r = 5.0
	k.rock(0.6, V(-0.6, 0.1, 0.3), Kit.ROCK)
	k.board(str(f.clue), V(0, -0.2, 0), 180.0, 2.0, 1.1, Kit.TIN, Color(0.1, 0.1, 0.15), 1.0)
	k.glow(V(0.9, 2.0, -0.05), Kit.YEL, 0.05)
	k.pt("", V(0, 1.6, -1.6))


## The end of a clue trail: an ammo-box cache.
func b_cache(k, _f) -> void:
	k.clear_r = 5.0
	k.rock(0.9, V(-0.9, 0.2, 0), Kit.ROCK)
	k.rock(0.7, V(0.9, 0.15, 0.2), Kit.ROCK_D)
	k.pipe(V(-1.4, 0.55, -0.6), V(1.4, 0.45, -0.5), 0.2, Kit.BARK)
	k.box(V(0.5, 0.3, 0.25), V(0, 0.15, 0), Kit.CAMO)
	k.box(V(0.52, 0.04, 0.27), V(0, 0.32, 0.1), Kit.CAMO.darkened(0.2), V(35, 0, 0), false)
	k.glow(V(0, 0.3, 0), Kit.YEL, 0.07, 2.5)
	k.pt("", V(0, 0.7, -0.5))


# --- Home valley ------------------------------------------------------------------------

func b_lamb(k, _f) -> void:
	k.clear_r = 5.0
	for i in 8:
		k.post(0.02, 1.1, V(k.rng.randf_range(-1.5, 1.5), 0, k.rng.randf_range(-1.5, 1.5)), Kit.MOSS, false)
	k.board("LOST: ONE LAMB\nANSWERS TO 'BAA'\n(THEY ALL DO)", V(1.8, 0, 0.5), 200.0, 1.6, 0.9)
	var l = k.mover("", "item", V(0, 0.3, 0), {"name": "Lost lamb", "mass": 0.3, "dr": 4.0, "rest": 0.3})
	l.box(V(0.3, 0.3, 0.5), Vector3.ZERO, Kit.WHITE)
	l.ball(0.14, V(0, 0.18, -0.3), Kit.BLACK, false)
	for sx in [-0.1, 0.1]:
		for sz in [-0.18, 0.18]:
			l.box(V(0.06, 0.2, 0.06), V(sx, -0.22, sz), Kit.BLACK)
	k.pt("", V(0, 0.6, 0))


func b_sheep_pen(k, _f) -> void:
	k.clear_r = 6.0
	for a in 4:
		var d = Vector3(cos(a * PI * 0.5), 0, sin(a * PI * 0.5))
		var s = Vector3(-d.z, 0, d.x)
		for h in [0.4, 0.8]:
			if a == 3:
				k.beam(d * 2.5 - s * 2.5 + V(0, h, 0), d * 2.5 - s * 0.8 + V(0, h, 0), 0.06, Kit.WOOD)
			else:
				k.beam(d * 2.5 - s * 2.5 + V(0, h, 0), d * 2.5 + s * 2.5 + V(0, h, 0), 0.06, Kit.WOOD)
		k.post(0.07, 1.0, d * 2.5 + s * 2.5, Kit.WOOD_D)
	k.critter(V(-1.0, 0, 0.8), 40.0, 0.6, Kit.WHITE)
	k.critter(V(1.0, 0, 1.2), 160.0, 0.6, Kit.CREAM, true)
	k.box(V(1.0, 0.3, 0.5), V(1.5, 0.15, -1.5), Kit.HAY)
	k.pt("", V(0, 0.35, -0.5))


func b_fish_story(k, _f) -> void:
	k.beam(V(0, 0, 0), V(0, 0.7, 0), 0.05, Kit.WOOD_D, false)
	k.beam(V(0, 0.6, 0.4), V(0, 2.2, -2.6), 0.03, Kit.BLACK, false)
	k.beam(V(0, 2.2, -2.6), V(0, 0.45, -3.6), 0.01, Kit.WHITE, false)
	k.ball(0.14, V(0, 0.4, -3.6), Kit.RED, false, Vector3.ONE, 0.3)
	k.box(V(0.6, 0.45, 0.4), V(0.9, 0.22, 0.3), Kit.SKY)
	k.box(V(0.5, 0.5, 0.5), V(-0.8, 0.25, 0.5), Kit.CANVAS)
	k.board("IT WAS THIS BIG\n<------------------>", V(-1.2, 0, 1.6), 180.0, 2.6, 0.7)
	k.target("", V(0, 0.4, -3.6), 0.45)


func b_beaver_chess(k, _f) -> void:
	for i in 6:
		var p = V(-1.5 + (i % 3) * 1.5, 0, -0.6 + (i / 3) * 1.4)
		k.cyl(0.22, 0.3, 0.6, p + V(0, 0.3, 0), Kit.WOOD_L, Vector3.ZERO, 8)
		match i % 3:
			0:
				k.cyl(0.0, 0.2, 0.5, p + V(0, 0.85, 0), Kit.WOOD_L, Vector3.ZERO, 8, false)
			1:
				k.box(V(0.3, 0.3, 0.3), p + V(0, 0.75, 0), Kit.WOOD_L, V(0, 20, 0), false)
			2:
				k.ball(0.16, p + V(0, 0.78, 0), Kit.WOOD_L, false)
	k.board("BEAVER TO MOVE.\nMATE IN 3 TREES.", V(2.8, 0, 0), 210.0, 1.6, 0.7)
	k.pt("", V(0, 1.0, 0))


func b_picnic(k, _f) -> void:
	for i in 16:
		k.box(V(0.6, 0.02, 0.6), V(-0.9 + (i % 4) * 0.6, 0.03, -0.9 + (i / 4) * 0.6), Kit.RED if (i + i / 4) % 2 else Kit.WHITE, Vector3.ZERO, false)
	k.box(V(0.5, 0.3, 0.35), V(0.4, 0.2, 0.3), Kit.WOOD_L)
	k.torus(0.16, 0.19, V(0.4, 0.4, 0.3), Kit.WOOD_L, V(90, 0, 0))
	k.cyl(0.18, 0.18, 0.03, V(-0.5, 0.06, -0.3), Kit.WHITE, Vector3.ZERO, 10, false)
	k.ball(0.09, V(-0.5, 0.12, -0.3), Kit.RED, false)
	for i in 12:
		k.glow(V(1.2 + i * 0.25, 0.03, 0.4 + 0.1 * sin(i * 1.5)), Kit.BLACK, 0.025, 0.0)
	k.pt("", V(0, 0.8, 0))


func b_piano(k, _f) -> void:
	k.box(V(1.5, 1.2, 0.6), V(0, 0.6, 0), Kit.WOOD_D)
	k.box(V(1.4, 0.1, 0.3), V(0, 0.75, -0.42), Kit.WHITE)
	for i in 5:
		k.box(V(0.08, 0.04, 0.16), V(-0.5 + i * 0.25, 0.82, -0.36), Kit.BLACK, Vector3.ZERO, false)
	k.dome(0.5, V(0.3, 1.2, 0), Kit.MOSS, V(1, 0.3, 0.6))
	k.box(V(0.6, 0.45, 0.35), V(0, 0.22, -1.1), Kit.WOOD_D)
	for i in 3:
		k.target("", V(-0.5 + i * 0.5, 0.95, -0.45), 0.24)
	k.board("PLEASE DO NOT\nPLAY 'CHOPSTICKS'", V(1.8, 0, 0.2), 200.0, 1.5, 0.7)


func b_balloon_chair(k, _f) -> void:
	k.box(V(0.7, 0.06, 0.7), V(0, 0.5, 0), Kit.GREEN)
	k.box(V(0.7, 0.7, 0.06), V(0, 0.85, 0.35), Kit.GREEN, V(-12, 0, 0))
	for sx in [-0.32, 0.32]:
		for sz in [-0.32, 0.32]:
			k.post(0.03, 0.5, V(sx, 0, sz), Kit.TIN, false)
	k.box(V(0.3, 0.3, 0.3), V(0.9, 0.15, 0), Kit.ROCK_D)
	k.box(V(0.3, 0.3, 0.3), V(-0.9, 0.15, 0), Kit.ROCK_D)
	k.board("FLIGHT PLAN:\nUP\n(land on the seat)", V(1.8, 0, 0.5), 200.0, 1.3, 0.9)
	k.pt("", V(0, 0.58, -0.05))


func b_fairy_ring(k, _f) -> void:
	for i in 14:
		var a = i * TAU / 14.0
		var p = V(cos(a) * 2.4, 0, sin(a) * 2.4)
		k.cyl(0.05, 0.07, 0.3, p + V(0, 0.15, 0), Kit.CREAM, Vector3.ZERO, 6, false)
		k.dome(0.24, p + V(0, 0.3, 0), Kit.RED if i % 3 else Kit.ORANGE, V(1, 0.7, 1))
	k.cyl(0.25, 0.25, 0.03, V(0, 0.02, 0), Kit.WHITE, Vector3.ZERO, 8, false)
	k.label("WELCOME", V(0, 0.05, 0), 0.0, 0.0025, Color(0.2, 0.2, 0.2))
	k.pt("", V(0, 1.0, 0))


func b_bale_tunnel(k, _f) -> void:
	k.clear_r = 9.0
	for i in 5:
		var z = -4.0 + i * 2.0
		for sx in [-1.3, 1.3]:
			k.cyl(0.9, 0.9, 1.9, V(sx, 0.9, z), Kit.HAY, V(90, 0, 0), 10)
		k.cyl(0.9, 0.9, 1.9, V(0, 2.45, z), Kit.HAY, V(90, 0, 0), 10)
	k.gate("", V(0, 0.9, -3.0), 0.0, 0.4, 0.8)
	k.gate("", V(0, 0.9, 3.0), 0.0, 0.4, 0.8)
	k.board("MAZE\n(STRAIGHT. SORRY.)", V(2.6, 0, -5.5), 180.0, 1.7, 0.7)


func b_weather_balloon(k, _f) -> void:
	k.dome(2.2, V(1.5, 0.05, 0.5), Kit.WHITE, V(1.3, 0.25, 1.0))
	k.box(V(0.5, 0.5, 0.5), V(-1.6, 0.25, -0.5), Kit.WHITE)
	k.box(V(0.9, 0.9, 0.03), V(-1.6, 0.9, -0.5), Kit.ORANGE, V(30, 40, 0), false)
	k.string(V(-1.4, 0.5, -0.4), V(0.4, 0.3, 0.3), 5, [Kit.WHITE], 0.1, 0.0)
	k.fx.append({"kind": "blink", "pos": V(-1.6, 0.6, -0.5), "r": 0.06, "vis": 120.0})
	k.board("IF FOUND:\nIT IS RAINING. PROBABLY.", V(-2.6, 0, 1.2), 160.0, 1.9, 0.7, Kit.WHITE)
	k.pt("", V(-1.0, 0.9, -0.3))


func b_kite(k, _f) -> void:
	k.clear_r = 8.0
	k.trunk(V(0, -0.3, 0), 0.3, 7.0, Kit.BONE.darkened(0.3))
	k.beam(V(0, 5.5, 0), V(1.8, 6.6, 0.4), 0.1, Kit.BONE.darkened(0.3), false)
	k.beam(V(0, 4.6, 0), V(-1.5, 5.6, -0.6), 0.1, Kit.BONE.darkened(0.3), false)
	var kt = k.mover("", "item", V(1.7, 6.2, 0.4), {"dest": V(4.5, 0.7, -3.0), "dr": 1.8, "name": "Kite", "mass": 0.02})
	kt.box(V(0.7, 0.7, 0.02), Vector3.ZERO, Kit.RED, V(0, 0, 45))
	kt.box(V(0.04, 0.9, 0.03), V(0, -0.7, 0), Kit.YEL)
	var w = k.on(4.5, -3.0)
	k.box(V(0.6, 0.25, 1.0), w + V(0, 0.4, 0), Kit.RED)
	for sx in [-0.3, 0.3]:
		for sz in [-0.35, 0.35]:
			k.cyl(0.14, 0.14, 0.06, w + V(sx, 0.14, sz), Kit.BLACK, V(0, 0, 90), 8, false)
	k.board("MY KITE IS UP THERE.\n- AGE 7", w + V(1.2, 0, 0.6), 200.0, 1.5, 0.7)
	k.pt("", V(1.7, 6.2, 0.4))


func b_outhouse(k, _f) -> void:
	k.shack(Vector3.ZERO, 1.4, 1.4, 2.2, Kit.WOOD, Kit.WOOD_D, 0.9, false)
	k.box(V(1.2, 0.5, 0.6), V(0, 0.25, 0.3), Kit.WOOD_L)
	k.cyl(0.14, 0.14, 0.02, V(0, 1.75, -0.76), Kit.BLACK, V(90, 0, 0), 8, false)
	k.board("THE VIEW IS\nTHE OTHER WAY", V(0, 1.0, 0.63), 180.0, 1.0, 0.5, Kit.WOOD_L, Color(0.1, 0.08, 0.06), 0.0)
	k.pt("", V(0, 1.0, 0.1))


func b_mailboxes(k, _f) -> void:
	k.beam(V(-2.2, 1.0, 0), V(2.2, 1.0, 0), 0.1, Kit.WOOD_D)
	for sx in [-2.0, 0.0, 2.0]:
		k.post(0.07, 1.0, V(sx, 0, 0), Kit.WOOD_D)
	var cols = [Kit.TIN, Kit.RED, Kit.BLUE, Kit.TIN, Kit.GREEN]
	for i in 5:
		k.box(V(0.24, 0.22, 0.45), V(-1.9 + i * 0.8, 1.2, 0), cols[i])
	# The trout.
	k.ball(0.2, V(2.05, 1.25, 0), Kit.SKY, false, V(0.7, 0.8, 2.2))
	k.box(V(0.03, 0.3, 0.3), V(2.05, 1.25, 0.5), Kit.SKY, V(0, 0, 0), false)
	k.box(V(0.03, 0.22, 0.1), V(2.22, 1.45, -0.1), Kit.RED, Vector3.ZERO, false)
	k.target("", V(2.2, 1.4, -0.1), 0.35)
	k.pt("", V(2.2, 1.4, -0.4))


func b_hitchhiker(k, _f) -> void:
	k.scarecrow(Vector3.ZERO, 180.0, Kit.BLUE, Kit.HAY)
	k.box(V(0.7, 0.45, 0.03), V(0.75, 1.3, -0.1), Kit.WOOD_L, V(0, 0, -10), false)
	k.label("ANYWHERE\nBUT THE FAIR", V(0.75, 1.3, -0.13), 180.0, 0.0035, Color(0.1, 0.08, 0.06))
	k.box(V(0.5, 0.35, 0.25), V(-0.6, 0.18, -0.3), Kit.WOOD_D)
	k.pt("", V(0, 1.4, -1.5))


func b_fruit_stand(k, _f) -> void:
	k.box(V(2.4, 0.08, 0.9), V(0, 0.9, 0), Kit.WOOD)
	for sx in [-1.1, 1.1]:
		for sz in [-0.4, 0.4]:
			k.post(0.05, 2.2 if sz > 0 else 0.9, V(sx, 0, sz), Kit.WOOD_D)
	k.box(V(2.8, 0.05, 1.4), V(0, 2.25, 0), Kit.GREEN, V(10, 0, 0))
	k.box(V(0.4, 0.3, 0.3), V(0.7, 1.1, 0), Kit.TIN)
	k.label("HONESTY\nBOX", V(0.7, 1.1, -0.16), 180.0, 0.003, Color(0.1, 0.1, 0.1))
	k.board("TAKE A PEAR\nLEAVE A PEAR", V(0, 2.0, 0.45), 180.0, 2.0, 0.7, Kit.WOOD_L, Color(0.1, 0.08, 0.06), 0.0)
	k.crate(V(-4.0, 0, -1.5), 0.6)
	var p = k.mover("", "item", V(-4.0, 0.75, -1.5), {"dest": V(-0.3, 1.1, -0.1), "dr": 1.6, "name": "Pear", "mass": 0.02})
	p.ball(0.13, Vector3.ZERO, Color("b8c832"), false, V(0.85, 1.2, 0.85))
	k.pt("", V(-4.0, 0.9, -1.5))


func b_chime_tree(k, _f) -> void:
	k.trunk(V(0, -0.3, 0), 0.25, 5.0, Kit.BONE.darkened(0.25))
	for i in 4:
		var a = i * TAU / 4.0 + 0.4
		var e = V(cos(a) * 1.7, 3.6 + 0.3 * (i % 2), sin(a) * 1.7)
		k.beam(V(0, 3.2, 0), e, 0.07, Kit.BONE.darkened(0.25), false)
		k.beam(e, e - V(0, 0.9, 0), 0.012, Kit.BLACK, false)
		k.box(V(0.05, 0.5, 0.02), e - V(0, 1.15, 0), Kit.TIN, V(0, i * 40.0, 0), false)
		k.box(V(0.05, 0.4, 0.02), e - V(0.08, 1.1, 0.05), Kit.TIN, V(0, i * 70.0, 0), false)
		k.target("", e - V(0, 1.15, 0), 0.38)
	k.board("WIND CHIMES\n(CUTLERY DIVISION)", V(1.6, 0, -1.2), 180.0, 1.6, 0.7)


func b_putt(k, _f) -> void:
	k.clear_r = 8.0
	k.box(V(2.4, 0.3, 9.0), V(0, 0.05, 0), Kit.GREEN)
	for sx in [-1.25, 1.25]:
		k.box(V(0.12, 0.22, 9.0), V(sx, 0.3, 0), Kit.WOOD)
	k.box(V(2.6, 0.22, 0.12), V(0, 0.3, 4.5), Kit.WOOD)
	k.cyl(0.25, 0.25, 0.02, V(0, 0.21, 3.5), Kit.BLACK, Vector3.ZERO, 10, false)
	k.post(0.02, 1.2, V(0, 0.2, 3.5), Kit.WHITE, false)
	k.box(V(0.4, 0.25, 0.02), V(0.2, 1.3, 3.5), Kit.RED, Vector3.ZERO, false)
	var b = k.mover("", "rigid", V(0, 0.42, -3.0), {"r": 0.2, "mass": 0.04, "goal": V(0, 0.35, 3.5), "gr": 0.7, "damp": 0.5})
	b.ball(0.2, Vector3.ZERO, Kit.WHITE, false)
	k.board("HOLE 1 OF 1\nPAR: YES", V(2.2, 0, -4.0), 180.0, 1.3, 0.7)
	k.pt("", V(0, 0.8, -3.0))


func b_slide(k, _f) -> void:
	k.clear_r = 8.0
	var top = V(0, 4.2, 4.0)
	var bot = V(0, 0.9, -3.5)
	k.tube(top, bot, 0.7, 0.07, Kit.YEL, 8)
	for sx in [-0.8, 0.8]:
		k.post(0.08, 4.2 - k.g(sx, 4.6), V(sx, k.g(sx, 4.6), 4.6), Kit.STEEL)
	k.box(V(1.8, 0.1, 1.4), V(0, 3.4, 5.0), Kit.WOOD)
	k.ladder(V(0, k.g(0, 6.6), 6.6), V(0, 3.4, 5.6))
	k.gate("", top.lerp(bot, 0.2), 0.0, 0.6, 0.9, 0.0)
	k.gate("", top.lerp(bot, 0.8), 0.0, 0.6, 0.9, 0.0)
	k.board("ONE AT A TIME\n(DRONES: ALSO ONE)", V(2.0, 0, -4.0), 180.0, 1.6, 0.7)


func b_turtle(k, _f) -> void:
	k.clear_r = 6.0
	var pts = []
	for i in 7:
		pts.append(k.on(sin(i * 0.9) * 1.2, -i * 3.0, 0.03))   # on the grass (at 0.2 with the bob it hovered)
	k.path("", pts)
	var t = k.mover("", "node", pts[0])
	t.dome(0.3, Vector3.ZERO, Kit.GREEN.darkened(0.2), V(1, 0.6, 1.2))
	t.ball(0.09, V(0, 0.05, -0.38), Kit.MOSS, false)
	k.pool(k.on(sin(6 * 0.9) * 1.2, -20.5, 0.02), 1.6, Kit.WATER)
	k.board("TURTLE XING\n(ALLOW 40 MIN)", V(1.5, 0, 0.8), 180.0, 1.5, 0.7, Kit.YEL)


func b_telescope(k, _f) -> void:
	for a in 3:
		k.beam(V(cos(a * TAU / 3.0) * 0.6, k.g(cos(a * TAU / 3.0) * 0.6, sin(a * TAU / 3.0) * 0.6), sin(a * TAU / 3.0) * 0.6), V(0, 1.3, 0), 0.05, Kit.WOOD_D, false)
	k.pipe(V(0, 1.1, 0.6), V(0, 1.75, -0.7), 0.1, Kit.STEEL)
	k.box(V(0.45, 0.35, 0.45), V(1.0, 0.18, 0.2), Kit.WOOD_L)
	k.board("NOTES:\nDAY 212. THE CITY IN THE SKY\nIS STILL MADE OF CANDY.", V(1.6, 0, 1.0), 200.0, 2.1, 0.9)
	k.pt("", V(0, 1.15, 1.0))


# --- Canyon country ---------------------------------------------------------------------

func b_gold_pan(k, _f) -> void:
	k.box(V(0.5, 0.25, 3.0), V(0, 0.35, -1.0), Kit.WOOD, V(10, 0, 0))
	k.cyl(0.4, 0.25, 0.1, V(1.0, 0.08, 0), Kit.STEEL, Vector3.ZERO, 12, false)
	for i in 5:
		k.glow(V(1.0 + cos(i * 1.3) * 0.15, 0.14, sin(i * 1.3) * 0.15), Kit.YEL, 0.03, 2.0)
	k.box(V(0.08, 0.9, 0.08), V(-0.9, 0.45, 0.4), Kit.WOOD_D, V(0, 0, 20), false)
	k.board("CLAIM JUMPERS\nWILL BE ASKED\nNICELY TO LEAVE", V(-1.8, 0, 1.2), 170.0, 1.6, 1.0)
	k.pt("", V(1.0, 0.8, 0))


func b_canoe_tree(k, _f) -> void:
	k.clear_r = 8.0
	k.trunk(V(0, -0.4, 0), 0.5, 8.0)
	k.tree(V(0, 4.5, 0), 6.0)
	k.beam(V(0, 4.0, 0), V(2.2, 4.3, 0), 0.16, Kit.BARK)
	k.beam(V(0, 4.0, 0), V(-2.0, 4.4, 0.3), 0.16, Kit.BARK)
	k.box(V(4.4, 0.08, 0.9), V(0.3, 4.55, 0.1), Kit.RED)
	k.box(V(4.4, 0.4, 0.06), V(0.3, 4.75, 0.55), Kit.RED)
	k.box(V(4.4, 0.4, 0.06), V(0.3, 4.75, -0.35), Kit.RED)
	k.board("HIGH WATER MARK\n(WE THINK)", V(1.6, 0, -1.0), 180.0, 1.5, 0.7)
	k.pt("", V(0.9, 4.65, 0.1))


func b_raft(k, _f) -> void:
	k.clear_r = 5.0
	var wl = TQ.WATER_Y - k.origin.y
	var c = V(0, wl + 0.25, -9.0)
	for i in 6:
		k.pipe(c + V(-1.25 + i * 0.5, 0, -1.6), c + V(-1.25 + i * 0.5, 0, 1.6), 0.24, Kit.BARK if i % 2 else Kit.WOOD_D)
	k.box(V(0.6, 0.05, 0.5), c + V(0.5, 0.5, 0.4), Kit.SKY)
	k.box(V(0.6, 0.5, 0.05), c + V(0.5, 0.75, 0.65), Kit.SKY, V(-15, 0, 0))
	k.post(0.03, 1.9, c + V(-0.5, 0.2, 0.4), Kit.WHITE, false)
	k.cyl(0.0, 1.0, 0.4, c + V(-0.5, 2.2, 0.4), Kit.RED, Vector3.ZERO, 8, false)
	k.string(c + V(0, 0.2, 1.6), V(0, 0.6, 0), 6, [Kit.CANVAS], 0.3, 0.0)
	k.post(0.07, 0.8, V(0, 0, 0), Kit.WOOD_D)
	k.board("HOTEL RAFT\nVACANCY: 1\nSTARS: SOME", V(1.4, 0, 0.5), 190.0, 1.5, 0.9)
	k.pt("", c + V(-0.4, 0.3, -0.7))


func b_scoreboard(k, _f) -> void:
	k.board("SALMON  14\nRAPIDS   3\n(4th QUARTER)", V(0, -0.2, 0), 180.0, 2.8, 1.6, Kit.BLACK, Color(1, 0.8, 0.2), 1.8)
	k.box(V(0.5, 0.4, 0.4), V(2.0, 0.2, -0.5), Kit.SKY)
	k.pt("", V(0, 2.4, -2.5))


func b_paddles(k, _f) -> void:
	k.clear_r = 7.0
	var pts = []
	for i in 4:
		var b = k.on((0.9 if i % 2 else -0.9), -i * 2.6)
		k.post(0.04, 1.5, b, Kit.YEL if i % 2 else Kit.RED, false)
		k.box(V(0.22, 0.5, 0.03), b + V(0, 1.7, 0), Kit.YEL if i % 2 else Kit.RED, V(0, 30, 0), false)
		k.label(str(i + 1), b + V(0, 1.7, -0.03), 180.0, 0.005, Color(0, 0, 0))
		pts.append(b + V(0, 1.1, 0))
	k.seq("", pts)
	k.board("HERE LIES MY DIGNITY\nCLASS IV, MOSTLY UPSIDE DOWN", V(2.4, 0, 0.8), 190.0, 2.2, 0.8)


func b_horn(k, _f) -> void:
	k.cyl(0.07, 0.5, 3.6, V(0, 1.0, -0.4), Kit.WOOD_L, V(-68, 0, 0), 10)
	k.beam(V(-0.4, 0, -1.4), V(0, 0.65, -1.4), 0.07, Kit.WOOD_D, false)
	k.beam(V(0.4, 0, -1.4), V(0, 0.65, -1.4), 0.07, Kit.WOOD_D, false)
	k.target("", V(0, 1.75, 1.3), 0.4)
	k.board("ECHO TESTER\nRESULTS SO FAR:\nYES", V(1.6, 0, 0.6), 190.0, 1.5, 0.9)


func b_antlers(k, _f) -> void:
	for i in 16:
		var p = V(k.rng.randf_range(-1.2, 1.2), k.rng.randf_range(0.1, 1.0), k.rng.randf_range(-1.2, 1.2))
		var d = V(k.rng.randf_range(-1, 1), k.rng.randf_range(0.2, 1), k.rng.randf_range(-1, 1)).normalized()
		k.beam(p, p + d * 0.9, 0.05, Kit.BONE, false)
		k.beam(p + d * 0.5, p + d * 0.5 + V(d.z, 0.5, -d.x) * 0.4, 0.04, Kit.BONE, false)
	k.dome(1.2, V(0, 0, 0), Kit.BONE.darkened(0.15), V(1, 0.5, 1))
	k.post(0.05, 1.2, V(2.0, 0, 0), Kit.STEEL)
	k.box(V(0.3, 0.3, 0.2), V(2.0, 1.3, 0), Kit.RED)
	k.board("ELK: TAKE A NUMBER\nNOW SHEDDING: 47", V(2.6, 0, 0.8), 190.0, 1.7, 0.7)
	k.pt("", V(0, 1.6, 0))


func b_ufo_parking(k, _f) -> void:
	k.clear_r = 8.0
	k.cyl(3.0, 3.0, 0.2, V(0, 0.0, 0), Kit.STEEL.darkened(0.2), Vector3.ZERO, 16)
	k.torus(2.5, 2.7, V(0, 0.11, 0), Kit.YEL, Vector3.ZERO, 0.3)
	k.post(0.04, 1.2, V(3.4, 0, 0), Kit.STEEL)
	k.box(V(0.2, 0.3, 0.14), V(3.4, 1.3, 0), Kit.STEEL)
	k.glow(V(3.4, 1.35, -0.08), Kit.RED, 0.03)
	k.board("ALIEN PARKING ONLY\n2 HR LIMIT\n(EARTH HOURS)", V(-3.6, 0, 0.6), 160.0, 1.8, 1.0, Kit.GREEN, Color(1, 1, 1))
	k.pt("", V(0, 0.15, 0))


func b_bathtub(k, _f) -> void:
	k.box(V(0.9, 0.1, 1.7), V(0, 0.35, 0), Kit.WHITE)
	k.box(V(0.08, 0.5, 1.7), V(-0.45, 0.6, 0), Kit.WHITE)
	k.box(V(0.08, 0.5, 1.7), V(0.45, 0.6, 0), Kit.WHITE)
	k.box(V(0.9, 0.5, 0.08), V(0, 0.6, 0.85), Kit.WHITE)
	k.box(V(0.9, 0.5, 0.08), V(0, 0.6, -0.85), Kit.WHITE)
	for sx in [-0.35, 0.35]:
		for sz in [-0.7, 0.7]:
			k.ball(0.1, V(sx, 0.15, sz), Kit.YEL, false, Vector3.ONE, 0.0, 6)
	k.ball(0.1, V(0.2, 0.47, 0.3), Kit.YEL, false, V(1, 0.8, 1.2))
	k.board("ROOM WITH A VIEW\n(ROOM NOT INCLUDED)", V(1.6, 0, 0.8), 190.0, 1.7, 0.7)
	k.pt("", V(0, 0.45, 0))


func b_laundry(k, _f) -> void:
	k.clear_r = 7.0
	var a = k.on(-3, 0)
	var b = k.on(3, 0)
	k.post(0.06, 2.4, a, Kit.WOOD_D)
	k.post(0.06, 2.4, b, Kit.WOOD_D)
	k.beam(a + V(0, 2.3, 0), b + V(0, 2.3, 0), 0.015, Kit.WHITE, false)
	for i in 4:
		k.box(V(0.5, 0.6, 0.02), a.lerp(b, 0.15 + i * 0.14) + V(0, 1.95, 0), [Kit.RED, Kit.WHITE, Kit.BLUE, Kit.YEL][i], Vector3.ZERO, false)
	k.box(V(1.0, 1.5, 0.02), a.lerp(b, 0.82) + V(0, 1.5, 0), Kit.PINK, Vector3.ZERO, false)
	var s = k.mover("", "item", k.on(1.0, -2.5, 0.2), {"dest": a.lerp(b, 0.66) + V(0, 2.0, 0), "dr": 1.5, "name": "Enormous sock", "mass": 0.03})
	s.box(V(0.35, 0.9, 0.05), Vector3.ZERO, Kit.PINK)
	s.box(V(0.6, 0.3, 0.05), V(0.15, -0.5, 0), Kit.PINK)
	k.board("WHOSE SOCK IS THIS.\nSERIOUSLY.", k.on(-3.8, -1.0), 170.0, 1.5, 0.7)
	k.pt("", k.on(1.0, -2.5, 0.5))


func b_phone_booth(k, _f) -> void:
	k.box(V(1.1, 0.1, 1.1), V(0, 0.05, 0), Kit.STEEL)
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			k.post(0.05, 2.3, V(sx, 0, sz), Kit.RED)
	k.box(V(1.1, 2.2, 0.04), V(0, 1.2, 0.5), Color(0.7, 0.9, 1.0, 0.35))
	k.box(V(0.04, 2.2, 1.1), V(-0.5, 1.2, 0), Color(0.7, 0.9, 1.0, 0.35))
	k.box(V(0.04, 2.2, 1.1), V(0.5, 1.2, 0), Color(0.7, 0.9, 1.0, 0.35))
	k.box(V(1.2, 0.2, 1.2), V(0, 2.4, 0), Kit.RED)
	k.box(V(0.3, 0.4, 0.15), V(0, 1.3, 0.38), Kit.BLACK)
	k.fx.append({"kind": "light", "pos": V(0, 2.1, 0), "color": Color(1, 1, 0.9), "energy": 0.6, "range": 4.0})
	k.label("PHONE", V(0, 2.4, -0.61), 180.0, 0.005, Color(1, 1, 1))
	k.pt("", V(0, 1.2, -0.05))


func b_stump_tunnel(k, _f) -> void:
	k.clear_r = 9.0
	k.vis = 340.0
	k.tube(V(0, 1.25, -4.0), V(0, 1.25, 4.0), 1.1, 0.25, Kit.BARK, 9)
	for i in 6:
		k.dome(k.rng.randf_range(0.5, 0.9), V(k.rng.randf_range(-0.8, 0.8), 2.5, k.rng.randf_range(-3.5, 3.5)), Kit.MOSS, V(1, 0.3, 1))
	for i in 5:
		var a = i * 1.2
		k.pipe(V(cos(a) * 1.2, 0.6, 4.0), V(cos(a) * 2.6, -0.2, 5.0 + sin(a)), 0.2, Kit.BARK, false)
	k.gate("", V(0, 1.25, -3.0), 0.0, 0.95, 0.95)
	k.gate("", V(0, 1.25, 3.0), 0.0, 0.95, 0.95)
	k.board("OLD GROWTH\n(OLDER THAN YOUR\nFIRMWARE)", V(2.6, 0, -4.6), 180.0, 1.7, 1.0)


func b_still(k, _f) -> void:
	k.clear_r = 7.0
	k.cyl(0.5, 0.7, 1.1, V(0, 0.75, 0), Kit.ORANGE.darkened(0.25), Vector3.ZERO, 10)
	k.cyl(0.1, 0.5, 0.5, V(0, 1.55, 0), Kit.ORANGE.darkened(0.25), Vector3.ZERO, 10, false)
	k.pipe(V(0, 1.8, 0), V(1.4, 1.5, 0), 0.05, Kit.ORANGE.darkened(0.25), false)
	k.barrel(V(1.6, 0, 0), Kit.WOOD_D, 0.4, 1.3)
	for i in 4:
		k.rock(0.3, V(cos(i * 1.6) * 0.8, 0.1, sin(i * 1.6) * 0.8), Kit.ROCK_D, 0.8, false)
	for i in 3:
		var p = V(-1.6 + i * 0.5, 0.5, -1.0 - 0.2 * (i % 2))
		k.box(V(1.6, 0.06, 0.4), V(-1.1, 0.3, -1.1), Kit.WOOD, Vector3.ZERO, false)
		k.cyl(0.12, 0.17, 0.34, p, Kit.CREAM, Vector3.ZERO, 8, false)
		k.label("XXX", p + V(0, 0, -0.18), 180.0, 0.003, Color(0, 0, 0))
		k.target("", p, 0.26)
	k.board("DEFINITELY A\nMAPLE SYRUP OPERATION", V(2.6, 0, 1.0), 200.0, 1.9, 0.7)


func b_bees(k, _f) -> void:
	for i in 5:
		var p = k.on(-2.4 + i * 1.2, 0.3 * (i % 2))
		k.box(V(0.55, 0.9 + 0.3 * (i % 2), 0.55), p + V(0, 0.55 + 0.15 * (i % 2), 0), [Kit.WHITE, Kit.YEL, Kit.SKY][i % 3])
		k.box(V(0.65, 0.06, 0.65), p + V(0, 1.05 + 0.3 * (i % 2), 0), Kit.TIN)
	k.scarecrow(k.on(3.6, 0.5), 200.0, Kit.WHITE, Kit.WHITE)
	k.board("BEES: FRIENDLY\nSTEVE: LESS SO", k.on(-3.8, -0.8), 170.0, 1.5, 0.7)
	k.pt("", V(0, 1.4, -1.5))


func b_basket(k, _f) -> void:
	k.clear_r = 9.0
	k.vis = 380.0
	k.box(V(1.3, 0.08, 1.3), V(0, 0.1, 0), Kit.WOOD_L)
	for a in 4:
		var d = Vector3(cos(a * PI * 0.5), 0, sin(a * PI * 0.5))
		k.mk.box(V(0.06, 1.0, 1.3), Transform3D(Basis(Vector3.UP, -a * PI * 0.5), d * 0.65 + V(0, 0.6, 0)), Kit.m(Kit.WOOD_L), true)
	k.dome(4.0, k.on(5.5, 1.5, 0.1), Kit.RED, V(1.2, 0.3, 0.9))
	k.dome(2.5, k.on(7.0, -0.5, 0.2), Kit.YEL, V(1.0, 0.3, 1.0))
	k.string(V(0.6, 1.1, 0.6), k.on(3.0, 1.2, 0.5), 5, [Kit.CANVAS], 0.2, 0.0)
	k.board("AEROSTAT TOURS\n'MOSTLY UP'", V(-2.0, 0, -0.8), 170.0, 1.5, 0.7)
	k.pt("", V(0, 0.2, 0))


func b_gnome_parliament(k, _f) -> void:
	k.clear_r = 7.0
	for row in 3:
		for i in 7 + row * 2:
			var a = PI * (0.1 + 0.8 * i / float(6 + row * 2))
			var p = k.on(cos(a) * (2.2 + row * 0.8), sin(a) * (2.2 + row * 0.8))
			k.cyl(0.1, 0.13, 0.28, p + V(0, 0.14, 0), [Kit.BLUE, Kit.GREEN, Kit.YEL][(i + row) % 3], Vector3.ZERO, 6, false)
			k.cyl(0.0, 0.12, 0.26, p + V(0, 0.42, 0), Kit.RED, Vector3.ZERO, 6, false)
	k.cyl(0.4, 0.5, 0.5, V(0, 0.25, 0), Kit.WOOD_L, Vector3.ZERO, 8)
	k.box(V(0.1, 0.1, 0.3), V(0.1, 0.55, 0), Kit.WOOD_D, Vector3.ZERO, false)
	k.board("ORDER! ORDER!\nTHE MOTION ON\nTHE FLAMINGO CARRIES.", k.on(0, -2.2), 180.0, 2.0, 1.0)
	k.pt("", V(0, 1.1, 0))


func b_trampoline(k, _f) -> void:
	k.cyl(1.6, 1.6, 0.06, V(0, 0.8, 0), Kit.BLACK, Vector3.ZERO, 14)
	k.torus(1.55, 1.8, V(0, 0.8, 0), Kit.BLUE)
	for a in 6:
		k.post(0.04, 0.8, k.on(cos(a * TAU / 6.0) * 1.6, sin(a * TAU / 6.0) * 1.6), Kit.STEEL, false)
	k.board("MAX 1 JUMPER\nMAX 0 BEARS", V(2.6, 0, 0.5), 200.0, 1.4, 0.7)
	k.pt("", V(0, 0.88, 0))


func b_hat_totem(k, _f) -> void:
	k.post(0.1, 4.0, V(0, -0.3, 0), Kit.WOOD_D)
	var cols = [Kit.RED, Kit.YEL, Kit.BLUE, Kit.GREEN, Kit.ORANGE, Kit.WHITE, Kit.PINK]
	for i in 7:
		var y = 0.6 + i * 0.45
		k.cyl(0.36, 0.36, 0.03, V(0, y, 0), cols[i], Vector3.ZERO, 10, false)
		k.cyl(0.16, 0.2, 0.2, V(0, y + 0.1, 0), cols[i], Vector3.ZERO, 8, false)
	k.board("LOST HATS\n(THE WIND KNOWS\nWHAT IT DID)", V(1.6, 0, 0.4), 195.0, 1.6, 1.0)
	k.pt("", V(0, 2.2, -1.2))


func b_satellite(k, _f) -> void:
	k.torus(1.0, 1.5, V(0, 0.05, 0), Kit.DIRT)
	k.ball(0.55, V(0, 0.4, 0), Kit.TIN, true, Vector3.ONE, 0.0, 10)
	for a in 4:
		var d = Vector3(cos(a * PI * 0.5 + 0.4), 0.35, sin(a * PI * 0.5 + 0.4)).normalized()
		k.beam(d * 0.5 + V(0, 0.4, 0), d * 2.4 + V(0, 0.4, 0), 0.025, Kit.TIN, false)
	k.box(V(1.6, 0.03, 0.6), V(1.6, 0.25, 0.6), Kit.BLUE.darkened(0.3), V(10, 30, 15), false)
	k.fx.append({"kind": "blink", "pos": V(0, 1.0, 0), "r": 0.06, "vis": 150.0})
	k.board("IF FOUND\nRETURN TO: SPACE", V(-2.2, 0, 1.0), 160.0, 1.6, 0.7, Kit.WHITE)
	k.pt("", V(0, 1.3, 0))


func b_eagle_nest(k, _f) -> void:
	k.clear_r = 8.0
	k.vis = 340.0
	k.trunk(V(0, -0.5, 0), 0.45, 7.2, Kit.BONE.darkened(0.3))
	k.cyl(1.3, 0.9, 0.5, V(0, 6.95, 0), Kit.WOOD_D, Vector3.ZERO, 9)
	for i in 10:
		var a = i * TAU / 10.0
		k.pipe(V(cos(a) * 0.6, 7.0, sin(a) * 0.6), V(cos(a + 0.6) * 1.6, 7.3, sin(a + 0.6) * 1.6), 0.04, Kit.BARK, false)
	k.ball(0.14, V(0.35, 7.3, 0.2), Kit.CREAM, false, V(1, 1.3, 1))
	var e = k.mover("", "item", k.on(1.6, -1.2, 0.2), {"dest": V(-0.2, 7.4, -0.1), "dr": 1.5, "name": "Egg", "mass": 0.03})
	e.ball(0.15, Vector3.ZERO, Kit.CREAM, false, V(1, 1.3, 1))
	k.dome(0.5, k.on(1.6, -1.2), Kit.MOSS, V(1, 0.3, 1))
	k.board("EGG OVERBOARD.\nPARENTS DUE BACK\nANY MINUTE.", k.on(2.6, -2.2), 190.0, 1.6, 1.0)
	k.pt("", k.on(1.6, -1.2, 0.5))


func b_hang_glider(k, _f) -> void:
	k.clear_r = 6.0
	k.trunk(V(0, -0.5, 0), 0.35, 6.0)
	k.box(V(5.0, 0.04, 2.2), V(0.4, 5.2, 0.2), Kit.ORANGE, V(25, 20, 30))
	k.beam(V(-1.5, 4.2, 0), V(2.2, 6.3, 0.5), 0.05, Kit.STEEL, false)
	k.beam(V(0.4, 5.2, 0.2), V(0.8, 3.4, -0.4), 0.02, Kit.BLACK, false)
	k.box(V(0.5, 0.3, 0.02), V(0.8, 3.2, -0.4), Kit.WHITE, Vector3.ZERO, false)
	k.label("FOR SALE\nUSED ONCE", V(0.8, 3.2, -0.42), 180.0, 0.003, Color(0.7, 0.1, 0.1))
	k.pt("", V(0.8, 3.2, -1.3))


func b_goats(k, _f) -> void:
	k.clear_r = 8.0
	k.rubble(V(0, -0.5, 0), V(4.5, 3.2, 4.0), 8, Kit.ROCK)
	k.box(V(1.2, 0.5, 1.0), V(0, 3.0, 0), Kit.ROCK_D)
	k.critter(V(-1.6, 1.6, 0.4), 60.0, 0.5, Kit.WHITE)
	k.critter(V(1.5, 1.2, -0.8), 200.0, 0.5, Kit.CREAM)
	k.critter(V(0.6, 2.2, 1.3), 300.0, 0.45, Kit.WHITE)
	k.board("KING OF THE HILL\nCURRENT KING: GARY\n(72 DAYS)", k.on(3.4, -2.6), 190.0, 1.8, 1.0)
	k.pt("", V(0, 3.3, 0))


func b_treasure_x(k, _f) -> void:
	k.box(V(3.0, 0.03, 0.4), V(0, 0.04, 0), Kit.RED, V(0, 45, 0), false)
	k.box(V(3.0, 0.03, 0.4), V(0, 0.04, 0), Kit.RED, V(0, -45, 0), false)
	k.torus(0.5, 0.9, V(0, 0.05, 0), Kit.DIRT)
	k.cyl(0.5, 0.5, 0.02, V(0, 0.03, 0), Kit.BLACK, Vector3.ZERO, 10, false)
	k.dome(0.7, V(1.6, 0, 0.6), Kit.DIRT, V(1, 0.6, 1))
	k.beam(V(1.6, 0.3, 0.6), V(1.9, 1.5, 0.8), 0.04, Kit.WOOD_D, false)
	k.board("TOO LATE.\n- THE MANAGEMENT", V(-1.8, 0, 1.0), 165.0, 1.5, 0.7)
	k.pt("", V(0, 0.9, 0))


func b_bat_condo(k, _f) -> void:
	k.post(0.12, 5.5, V(0, -0.4, 0), Kit.WOOD_D)
	for i in 5:
		k.box(V(0.9, 0.5, 0.25), V(0, 2.4 + i * 0.6, -0.2), Kit.BLACK if i % 2 else Kit.WOOD_D)
		k.box(V(0.6, 0.04, 0.04), V(0, 2.2 + i * 0.6, -0.34), Kit.STEEL, Vector3.ZERO, false)
	k.box(V(1.1, 0.06, 0.5), V(0, 5.2, -0.2), Kit.TIN, V(15, 0, 0))
	k.board("BAT CONDOS\nNO VACANCY\nQUIET HOURS: DAY", V(1.6, 0, 0.3), 195.0, 1.6, 1.0)
	k.pt("", V(0, 3.6, -1.6))


func b_chairlift(k, _f) -> void:
	k.clear_r = 8.0
	k.vis = 380.0
	k.post(0.2, 8.0, V(0, -0.5, 0), Kit.STEEL)
	k.beam(V(-2.5, 7.4, 0), V(2.5, 7.4, 0), 0.18, Kit.STEEL)
	k.beam(V(2.3, 7.4, -6), V(2.3, 7.4, 6), 0.03, Kit.BLACK, false)
	k.beam(V(2.3, 7.4, 0), V(2.3, 5.4, 0), 0.05, Kit.STEEL, false)
	k.box(V(1.3, 0.07, 0.5), V(2.3, 4.6, 0), Kit.RED)
	k.box(V(1.3, 0.6, 0.06), V(2.3, 4.95, 0.25), Kit.RED)
	k.beam(V(1.7, 5.4, 0), V(2.9, 5.4, 0), 0.04, Kit.STEEL, false)
	k.beam(V(1.7, 5.4, 0), V(1.7, 4.6, 0.2), 0.04, Kit.STEEL, false)
	k.beam(V(2.9, 5.4, 0), V(2.9, 4.6, 0.2), 0.04, Kit.STEEL, false)
	k.board("SKI AREA\nOPENING SOON\n(est. 1971)", V(-1.8, 0, -1.0), 170.0, 1.5, 1.0)
	k.pt("", V(2.3, 4.7, -0.02))


func b_observatory(k, _f) -> void:
	k.clear_r = 9.0
	k.vis = 420.0
	k.tube(V(0, 0, 0), V(0, 2.0, 0), 1.9, 0.15, Kit.WHITE, 10)
	# Dome: a narrower drum with half a lid; the open half is the slit.
	k.tube(V(0, 2.0, 0), V(0, 3.1, 0), 1.45, 0.12, Kit.TIN, 10)
	k.box(V(3.2, 0.12, 1.5), V(0, 3.15, 0.85), Kit.TIN)
	k.torus(1.6, 2.05, V(0, 2.05, 0), Kit.TIN)
	k.pipe(V(0, 1.0, 0.3), V(0, 2.4, -0.9), 0.16, Kit.BLACK)
	k.post(0.1, 1.0, V(0, 0, 0.3), Kit.STEEL)
	k.board("PLEASE DO NOT\nWAVE AT SATURN.\nIT ENCOURAGES IT.", k.on(3.0, -2.0), 190.0, 1.8, 1.0)
	k.pt("", V(0, 2.5, -0.7))


func b_smoke_signal(k, _f) -> void:
	k.campfire(Vector3.ZERO, true)
	k.box(V(1.2, 0.03, 1.6), V(1.5, 0.03, 0.3), Kit.RED, V(0, 25, 0), false)
	k.box(V(1.2, 0.03, 0.2), V(1.5, 0.04, 0.3), Kit.YEL, V(0, 25, 0), false)
	k.board("SMOKE SIGNAL\nTRANSLATION:\n'SEND SNACKS'", V(-1.8, 0, 0.8), 165.0, 1.6, 1.0)
	k.pt("", V(0, 1.2, 0))


func b_balloon_cart(k, _f) -> void:
	k.box(V(1.4, 0.7, 0.8), V(0, 0.75, 0), Kit.RED)
	k.box(V(1.6, 0.05, 1.0), V(0, 2.0, 0), Kit.WHITE)
	for sx in [-0.65, 0.65]:
		k.post(0.03, 2.0, V(sx, 0, 0.35), Kit.WHITE, false)
		k.cyl(0.4, 0.4, 0.06, V(sx * 1.1, 0.4, 0), Kit.BLACK, V(0, 0, 90), 10, false)
	var cols = [Kit.YEL, Kit.BLUE, Kit.PINK]
	for i in 3:
		var p = V(-0.9 + i * 0.9, 3.2 + 0.4 * (i % 2), -0.2)
		k.ball(0.32, p, cols[i], false, V(1, 1.2, 1), 0.2)
		k.beam(V(0, 1.1, 0), p - V(0, 0.38, 0), 0.01, Kit.WHITE, false)
		k.target("", p, 0.42)
	k.board("BALLOONS\n(LAST THREE.\nBE NICE.)", V(1.8, 0, 0.3), 195.0, 1.4, 1.0)


func b_helipad(k, _f) -> void:
	k.clear_r = 8.0
	k.cyl(2.6, 2.6, 0.25, V(0, 0.0, 0), Kit.STEEL.darkened(0.3), Vector3.ZERO, 14)
	k.box(V(0.25, 0.02, 1.6), V(-0.6, 0.14, 0), Kit.WHITE, Vector3.ZERO, false)
	k.box(V(0.25, 0.02, 1.6), V(0.6, 0.14, 0), Kit.WHITE, Vector3.ZERO, false)
	k.box(V(1.2, 0.02, 0.25), V(0, 0.14, 0), Kit.WHITE, Vector3.ZERO, false)
	k.post(0.05, 4.0, V(3.2, 0, 0), Kit.WHITE)
	k.cyl(0.12, 0.3, 1.2, V(3.8, 3.8, 0), Kit.ORANGE, V(0, 0, 80), 8, false)
	k.board("HELIPAD\n(SMALL HELICOPTERS\nONLY. VERY SMALL.)", V(-3.2, 0, 1.0), 160.0, 1.8, 1.0)
	k.pt("", V(0, 0.2, 0))


func b_flags(k, _f) -> void:
	k.clear_r = 7.0
	var a = k.on(-3.5, 0)
	var b = k.on(3.5, 0)
	k.post(0.07, 4.2, a, Kit.WOOD_D)
	k.post(0.07, 4.2, b, Kit.WOOD_D)
	var cols = [Kit.BLUE, Kit.WHITE, Kit.RED, Kit.GREEN, Kit.YEL]
	for i in 11:
		var t = (i + 0.5) / 11.0
		var p = (a + V(0, 4.1, 0)).lerp(b + V(0, 4.1, 0), t) - V(0, sin(t * PI) * 0.5, 0)
		k.box(V(0.45, 0.5, 0.02), p - V(0, 0.28, 0), cols[i % 5], Vector3.ZERO, false)
	k.beam(a + V(0, 4.1, 0), b + V(0, 4.1, 0), 0.015, Kit.WHITE, false)
	k.gate("", V(0, (a.y + b.y) * 0.5 + 1.7, 0), 0.0, 3.2, 1.6)
	k.board("GOOD LUCK FLAGS\n(RESULTS VARY)", k.on(4.5, -1.0), 195.0, 1.5, 0.7)


# --- Coast Range ------------------------------------------------------------------------

func b_kiln(k, _f) -> void:
	k.clear_r = 8.0
	k.vis = 380.0
	k.tube(V(0, 0, 0), V(0, 2.2, 0), 1.6, 0.3, Kit.RUST.darkened(0.2), 10)
	# Door: leave it open by cutting nothing - the dome sits on posts above the door.
	k.dome(2.1, V(0, 2.2, 0), Kit.RUST.darkened(0.2), V(1, 0.8, 1))
	k.cyl(1.9, 1.9, 0.2, V(0, 2.3, 0), Kit.RUST.darkened(0.3), Vector3.ZERO, 10)
	k.pt("", V(0, 3.9, 0))
	k.board("CHARCOAL KILN\nSTILL WARM.\nNOBODY KNOWS WHY.", V(3.0, 0, -1.0), 190.0, 1.8, 1.0)


func b_wreck_drone(k, _f) -> void:
	k.clear_r = 8.0
	k.box(V(1.0, 0.3, 1.0), V(0, 0.3, 0), Kit.WHITE, V(12, 20, -8))
	for a in 6:
		var d = Vector3(cos(a * TAU / 6.0), 0.1, sin(a * TAU / 6.0))
		k.beam(V(0, 0.4, 0), d * 1.6 + V(0, 0.4, 0), 0.06, Kit.BLACK, false)
		k.cyl(0.5, 0.5, 0.02, d * 1.6 + V(0, 0.52, 0), Color(0.2, 0.2, 0.2, 0.5), V(8, 0, 6), 10, false)
	for i in 6:
		var p = k.on(k.rng.randf_range(-3, 3), k.rng.randf_range(-3, 3), 0.1)
		k.ball(0.12, p, Kit.YEL, false, V(1, 0.8, 1.2))
	var m = k.on(5.0, -4.0)
	k.box(V(1.0, 0.04, 0.6), m + V(0, 0.03, 0), Kit.GREEN, Vector3.ZERO, false)
	k.label("WELCOME", m + V(0, 0.06, 0), 180.0, 0.004, Color(1, 1, 1))
	k.board("PLEASE LEAVE\nPARCELS ON MAT\n(HOUSE PENDING)", m + V(1.4, 0, 0.6), 195.0, 1.6, 1.0)
	var pc = k.mover("", "item", V(0.9, 0.3, -0.9), {"dest": m + V(0, 0.25, 0), "dr": 1.8, "name": "Parcel of ducks", "mass": 0.08})
	pc.box(V(0.4, 0.3, 0.3), Vector3.ZERO, Kit.WOOD_L)
	k.pt("", V(0.9, 0.7, -0.9))


func b_balloon_arch(k, _f) -> void:
	k.clear_r = 8.0
	k.vis = 420.0
	var cols = [Kit.RED, Kit.WHITE, Kit.BLUE, Kit.YEL]
	for i in 17:
		var t = i / 16.0
		var p = V(-3.0 + 6.0 * t, sin(t * PI) * 3.6 + 0.3 + lerpf(k.g(-3, 0), k.g(3, 0), t), 0)
		k.ball(0.5, p, cols[i % 4], false, Vector3.ONE, 0.15)
	k.gate("", V(0, 1.6, 0), 0.0, 2.2, 1.4)
	k.board("FUN RUN CANCELLED\n(ELK ON COURSE)\n(ELK WON)", k.on(4.2, -1.0), 190.0, 1.9, 1.0, Kit.WHITE)


func b_vultures(k, _f) -> void:
	k.box(V(0.9, 0.5, 0.5), V(0, 0.25, 0), Kit.BLUE)
	k.box(V(0.92, 0.1, 0.52), V(0, 0.55, 0), Kit.WHITE)
	k.box(V(1.6, 0.03, 1.6), V(0.2, 0.02, 0.2), Kit.YEL, V(0, 15, 0), false)
	k.board("THEY ARE WAITING\nFOR THE POTATO SALAD.\nIT HAS BEEN DAYS.", V(1.8, 0, 0.6), 195.0, 2.0, 1.0)
	k.pt("", V(0, 1.2, 0))


func b_wisp(k, _f) -> void:
	k.clear_r = 5.0
	var pts = []
	for i in 9:
		pts.append(k.on(sin(i * 0.8) * 2.0, i * 3.2, 1.3))
	k.path("", pts)
	var w = k.mover("", "node", pts[0])
	w.ball(0.14, Vector3.ZERO, Color("9dffd0"), false, Vector3.ONE, 3.0)
	var e = k.on(sin(8 * 0.8) * 2.0, 27.0)
	k.box(V(1.6, 0.08, 0.45), e + V(0, 0.45, 0), Kit.WOOD)
	k.box(V(1.6, 0.4, 0.06), e + V(0, 0.75, 0.22), Kit.WOOD)
	for sx in [-0.7, 0.7]:
		k.post(0.05, 0.45, e + V(sx, 0, 0), Kit.WOOD_D, false)
	k.board("THE USHER\nWILL SEAT YOU", V(1.4, 0, -0.5), 190.0, 1.4, 0.7)


func b_chess(k, _f) -> void:
	k.clear_r = 8.0
	for i in 16:
		k.box(V(0.9, 0.06, 0.9), k.on(-1.35 + (i % 4) * 0.9, -1.35 + (i / 4) * 0.9, 0.04), Kit.WHITE if (i + i / 4) % 2 else Kit.BLACK, Vector3.ZERO, false)
	k.cyl(0.25, 0.32, 0.9, k.on(-1.35, 1.35, 0.45), Kit.BLACK, Vector3.ZERO, 8)
	k.cyl(0.25, 0.32, 0.9, k.on(1.35, 1.35, 0.45), Kit.BLACK, Vector3.ZERO, 8)
	var p = k.mover("", "rigid", k.on(0.45, -1.35, 0.4), {"box": V(0.4, 0.7, 0.4), "mass": 0.05, "dist": 0.9, "lock": true, "damp": 2.0})
	p.cyl(0.14, 0.2, 0.5, V(0, -0.1, 0), Kit.WHITE, Vector3.ZERO, 8, false)
	p.ball(0.14, V(0, 0.25, 0), Kit.WHITE, false)
	k.board("YOUR MOVE.\n(IT HAS BEEN YOUR MOVE\nSINCE AUGUST.)", k.on(3.0, -1.0), 190.0, 2.0, 1.0)
	k.pt("", k.on(0.45, -1.35, 1.0))


func b_base_camp(k, _f) -> void:
	k.clear_r = 10.0
	k.tent(k.on(-2.5, 0.5), 30.0, Kit.YEL)
	k.tent(k.on(2.0, 1.5), -20.0, Kit.RED)
	k.tent(k.on(0, 3.5), 80.0, Kit.BLUE)
	for i in 4:
		k.cyl(0.1, 0.1, 0.6, k.on(-0.6 + i * 0.3, -0.4, 0.12), Kit.ORANGE, V(0, 0, 90), 8, false)
	k.box(V(2.2, 0.04, 2.2), k.on(0, -3.5, 0.03), Kit.SKY, Vector3.ZERO, true)
	k.label("H", k.on(0, -3.5, 0.07) , 0.0, 0.02, Color(1, 1, 1))
	k.board("SUMMIT EXPEDITION\nBASE CAMP\nELEVATION GAIN: 300 m", k.on(3.5, -3.0), 190.0, 2.0, 1.0)
	k.pt("", k.on(0, -3.5, 0.1))


func b_driftwood_dragon(k, _f) -> void:
	k.clear_r = 7.0
	for i in 8:
		var p0 = V(-4.0 + i * 1.0, 0.5 + 0.8 * absf(sin(i * 0.9)), 0.4 * sin(i * 1.3))
		var p1 = V(-3.0 + i * 1.0, 0.5 + 0.8 * absf(sin((i + 1) * 0.9)), 0.4 * sin((i + 1) * 1.3))
		k.pipe(p0, p1, 0.28 - i * 0.015, Kit.BONE.darkened(0.2))
	k.box(V(0.5, 0.5, 0.9), V(4.3, 1.7, 0.2), Kit.BONE.darkened(0.2), V(0, 80, 20))
	k.glow(V(4.5, 1.9, -0.05), Kit.RED, 0.06)
	k.glow(V(4.5, 1.9, 0.45), Kit.RED, 0.06)
	for i in 5:
		k.cyl(0.0, 0.14, 0.4, V(-2.5 + i * 1.1, 1.5, 0), Kit.BONE, Vector3.ZERO, 5, false)
	k.board("DO NOT FEED\nTHE DRIFTWOOD", V(0, 0, -1.8), 180.0, 1.5, 0.7)
	k.pt("", V(4.6, 1.9, -1.2))


func b_bear_statue(k, _f) -> void:
	k.box(V(0.9, 1.5, 0.7), V(0, 0.95, 0), Kit.WOOD_D)
	k.box(V(0.6, 0.55, 0.6), V(0, 1.95, -0.05), Kit.WOOD_D)
	k.box(V(0.25, 0.2, 0.25), V(0, 1.85, -0.4), Kit.WOOD)
	for sx in [-0.25, 0.25]:
		k.ball(0.12, V(sx, 2.25, 0), Kit.WOOD_D, false)
	k.beam(V(0.5, 1.4, -0.2), V(0.9, 2.6, -1.4), 0.03, Kit.WOOD_L, false)
	k.beam(V(0.9, 2.6, -1.4), V(0.9, 1.2, -1.5), 0.01, Kit.WHITE, false)
	k.box(V(0.14, 0.3, 0.3), V(0.9, 1.05, -1.5), Kit.BLACK, Vector3.ZERO, false)
	k.board("CATCH OF THE DAY:\nBOOT", V(-1.6, 0, 0.3), 165.0, 1.5, 0.7)
	k.pt("", V(0.5, 1.6, -1.8))


func b_waterwheel(k, _f) -> void:
	k.clear_r = 6.0
	for sx in [-0.5, 0.5]:
		k.beam(V(sx, 0, -0.8), V(sx, 1.4, 0), 0.08, Kit.WOOD_D)
		k.beam(V(sx, 0, 0.8), V(sx, 1.4, 0), 0.08, Kit.WOOD_D)
	k.torus(1.0, 1.15, V(0, 1.4, 0), Kit.WOOD, V(0, 0, 90))
	for a in 8:
		k.box(V(0.7, 0.03, 0.4), V(0, 1.4 + sin(a * TAU / 8.0) * 1.05, cos(a * TAU / 8.0) * 1.05), Kit.WOOD_L, V(a * 45.0, 0, 0), false)
	k.box(V(0.4, 0.3, 0.4), V(1.2, 0.5, 0), Kit.WOOD)
	k.cyl(0.14, 0.1, 0.4, V(1.2, 0.85, 0), Color(0.8, 0.9, 1.0, 0.5), Vector3.ZERO, 8, false)
	k.board("HYDRO-POWERED\nSMOOTHIE BAR\n(SELF SERVE)", V(2.4, 0, 0.6), 195.0, 1.6, 1.0)
	k.pt("", V(1.2, 1.5, 0))


func b_houseboat(k, _f) -> void:
	k.clear_r = 7.0
	k.vis = 340.0
	k.box(V(3.0, 0.5, 6.0), V(0, 0.25, 0), Kit.BLUE.darkened(0.2))
	k.shack(V(0, 0.5, 0.8), 2.4, 3.0, 2.0, Kit.WHITE, Kit.RED, 0.9)
	k.box(V(3.0, 0.06, 1.6), V(0, 0.53, -2.2), Kit.WOOD)
	k.box(V(0.5, 0.05, 0.5), V(-0.8, 0.9, -2.2), Kit.YEL)
	k.box(V(0.5, 0.4, 0.05), V(-0.8, 1.1, -1.98), Kit.YEL)
	k.torus(0.22, 0.34, V(1.52, 1.3, 0.8), Kit.WHITE, V(0, 0, 90))
	k.board("M.V. OPTIMIST\n(CREEK DEPTH: 20 cm)", V(2.6, 0, -3.0), 190.0, 1.9, 0.7)
	k.pt("", V(0.4, 0.62, -2.3))


func b_surf_shack(k, _f) -> void:
	k.clear_r = 9.0
	k.vis = 420.0
	k.shack(Vector3.ZERO, 3.2, 2.6, 2.2, Kit.SKY, Kit.WOOD_L, 1.0)
	k.box(V(0.7, 0.1, 5.0), V(3.0, 3.0, 0), Kit.YEL, V(0, 0, 0))
	k.post(0.1, 3.0, V(3.0, 0, -1.5), Kit.WOOD_D)
	k.post(0.1, 3.0, V(3.0, 0, 1.5), Kit.WOOD_D)
	for i in 3:
		k.box(V(0.5, 2.0, 0.08), V(-2.4 - i * 0.2, 1.0, -0.6 + i * 0.5), [Kit.RED, Kit.GREEN, Kit.PINK][i], V(0, 0, 12))
	k.board("SURF SHOP\nSURF: 80 km  -->\nWAX: IN STOCK", V(0, 2.3, -1.36), 180.0, 2.2, 0.9, Kit.WHITE, Color(0.1, 0.3, 0.6), 0.0)
	k.pt("", V(3.0, 3.1, 0))


func b_sea_serpent(k, _f) -> void:
	k.clear_r = 6.0
	var wl = TQ.WATER_Y - k.origin.y
	for i in 4:
		k.torus(0.9, 1.4, V(-3.0 + i * 2.2, wl - 0.1, -9.0 - 0.6 * sin(i * 2.0)), Kit.GREEN, V(90, 20 * (i % 2), 0))
	k.box(V(0.6, 0.6, 1.0), V(5.6, wl + 1.2, -9.0), Kit.GREEN, V(0, 90, 0))
	k.beam(V(5.0, wl - 0.3, -9.0), V(5.6, wl + 1.0, -9.0), 0.4, Kit.GREEN, false)
	k.glow(V(5.9, wl + 1.35, -8.75), Kit.YEL, 0.07)
	k.glow(V(5.9, wl + 1.35, -9.25), Kit.YEL, 0.07)
	k.board("HERE BE DRAGONS\n(AND THE EDGE\nOF THE MAP)", V(0, 0, 0), 0.0, 2.4, 1.3, Kit.CREAM)
	k.pt("", V(0, 2.2, -2.5))


func b_rowboat(k, _f) -> void:
	k.clear_r = 6.0
	k.box(V(1.3, 0.1, 3.2), V(0, 0.3, 0), Kit.WHITE, V(0, 0, 12))
	k.box(V(0.08, 0.5, 3.2), V(-0.68, 0.45, 0), Kit.WHITE, V(0, 0, 12))
	k.box(V(0.08, 0.5, 3.2), V(0.6, 0.7, 0), Kit.WHITE, V(0, 0, 12))
	k.box(V(1.3, 0.5, 0.08), V(0, 0.55, 1.6), Kit.WHITE, V(0, 0, 12))
	k.cyl(0.03, 0.65, 0.9, V(0, 0.55, -2.0), Kit.WHITE, V(-90, 0, 12), 4)
	k.beam(V(0.9, 0.2, -0.5), V(1.3, 0.25, 1.9), 0.04, Kit.WOOD_L, false)
	k.barrel(V(-1.8, 0, 0.8), Kit.RED, 0.14, 0.3)
	k.barrel(V(-2.1, 0, 0.5), Kit.BLUE, 0.14, 0.3)
	k.board("THIS BOAT NEEDS\nA NAME AND A COAT\nOF PAINT. MOSTLY PAINT.", V(-2.0, 0, 2.0), 160.0, 2.1, 1.0)
	k.target("", V(0.6, 0.7, 0), 1.3)


func b_crop_square(k, _f) -> void:
	k.clear_r = 9.0
	for a in 4:
		var d = Vector3(cos(a * PI * 0.5), 0, sin(a * PI * 0.5))
		var s = Vector3(-d.z, 0, d.x)
		for i in 5:
			var p = d * 5.0 + s * (-4.0 + i * 2.0)
			k.box(V(2.1, 0.05, 0.9) if a % 2 else V(0.9, 0.05, 2.1), k.on(p.x, p.z, 0.05), Kit.HAY, Vector3.ZERO, false)
	k.box(V(1.0, 0.05, 1.0), V(0, 0.05, 0), Kit.HAY, Vector3.ZERO, false)
	k.board("CROP SQUARE\n(ALIENS, BUT\nWITH A RULER)", k.on(6.5, -6.5), 190.0, 1.8, 1.0)
	k.pt("", V(0, 1.5, 0))


func b_solar_system(k, _f) -> void:
	k.post(0.05, 1.6, V(0, 0, 0), Kit.STEEL)
	k.ball(0.3, V(0, 1.8, 0), Kit.YEL, false, Vector3.ONE, 1.0)
	k.post(0.02, 0.9, V(1.2, 0, 0), Kit.STEEL, false)
	k.glow(V(1.2, 0.92, 0), Kit.BLUE, 0.03, 0.5)
	k.board("SCALE MODEL\nYOU ARE AT: THE SUN\nPLUTO: 4 km THAT WAY\n(WE THINK)", V(-1.6, 0, 0.5), 160.0, 2.0, 1.2)
	k.pt("", V(0, 1.9, -1.2))


func b_coat_rack(k, _f) -> void:
	k.post(0.07, 2.0, V(0, 0, 0), Kit.WOOD_D)
	for a in 5:
		var d = Vector3(cos(a * TAU / 5.0), 0.6, sin(a * TAU / 5.0))
		k.beam(V(0, 1.5, 0), V(0, 1.5, 0) + d * 0.9, 0.05, Kit.BONE, false)
		k.beam(V(0, 1.5, 0) + d * 0.5, V(0, 1.5, 0) + d * 0.5 + V(0, 0.5, 0), 0.04, Kit.BONE, false)
	k.box(V(0.5, 0.9, 0.08), V(0.6, 1.3, 0.2), Kit.RED, V(0, 30, 8), false)
	k.cyl(0.3, 0.3, 0.03, V(-0.5, 2.2, -0.3), Kit.WOOD_L, Vector3.ZERO, 10, false)
	k.board("COATS LEFT\nAT OWNER'S RISK\n(THE ELK WANT THEM BACK)", V(1.8, 0, 0.4), 195.0, 2.0, 1.0)
	k.pt("", V(0, 1.8, -1.2))


func b_moon_dial(k, _f) -> void:
	k.clear_r = 8.0
	k.cyl(2.4, 2.4, 0.3, V(0, 0.05, 0), Kit.ROCK, Vector3.ZERO, 14)
	k.beam(V(0, 0.2, 0.3), V(0, 1.8, -1.2), 0.1, Kit.STEEL)
	for a in 12:
		k.box(V(0.1, 0.02, 0.4), V(cos(a * TAU / 12.0) * 2.0, 0.21, sin(a * TAU / 12.0) * 2.0), Kit.BLACK, V(0, -a * 30.0 + 90.0, 0), false)
	k.board("MOON DIAL\nACCURATE ONCE A NIGHT", V(3.2, 0, 0.5), 195.0, 1.8, 0.7)
	k.pt("", V(0.9, 0.25, 0.6))


func b_bed(k, _f) -> void:
	k.clear_r = 7.0
	k.box(V(1.6, 0.4, 2.1), V(0, 0.5, 0), Kit.WHITE)
	k.box(V(1.6, 0.12, 1.4), V(0, 0.76, 0.3), Kit.BLUE)
	k.box(V(0.6, 0.14, 0.4), V(0, 0.78, -0.75), Kit.CREAM)
	for sx in [-0.8, 0.8]:
		for sz in [-1.05, 1.05]:
			k.post(0.05, 2.2, V(sx, 0, sz), Kit.WOOD_D)
	k.box(V(1.8, 0.04, 2.3), V(0, 2.2, 0), Kit.PINK)
	k.board("SLEEP NUMBER:\nSTUMP", V(1.8, 0, 0.5), 195.0, 1.4, 0.7)
	k.pt("", V(0, 0.86, 0.2))


func b_bowling(k, _f) -> void:
	k.clear_r = 9.0
	k.box(V(1.4, 0.3, 10.0), V(0, 0.05, 0), Kit.WOOD_L)
	for sx in [-0.8, 0.8]:
		k.pipe(V(sx, 0.3, -5.0), V(sx, 0.3, 5.0), 0.14, Kit.BARK)
	k.box(V(1.8, 0.4, 0.2), V(0, 0.4, 5.1), Kit.BARK)
	for i in 6:
		var row = 0 if i < 3 else (1 if i < 5 else 2)
		var col = i if i < 3 else (i - 3 if i < 5 else 0)
		k.cyl(0.05, 0.1, 0.4, V(-0.4 + col * 0.4 + row * 0.2, 0.42, 4.4 - row * 0.4), Kit.WHITE, Vector3.ZERO, 6, false)
	var b = k.mover("", "rigid", V(0, 0.45, -3.8), {"r": 0.24, "mass": 0.06, "goal": V(0, 0.4, 4.2), "gr": 1.0, "damp": 0.3})
	b.ball(0.24, Vector3.ZERO, Kit.PURPLE, false)
	k.board("STUMP LANES\nSHOES OPTIONAL\nSTUMPS MANDATORY", V(2.2, 0, -4.5), 190.0, 1.8, 1.0)
	k.pt("", V(0, 0.9, -3.8))


func b_rocket(k, _f) -> void:
	k.clear_r = 8.0
	k.vis = 380.0
	for i in 3:
		k.barrel(V(0, 0.4 + i * 0.95, 0), [Kit.WHITE, Kit.RED, Kit.WHITE][i], 0.35, 0.95)
	k.cyl(0.0, 0.36, 0.9, V(0, 3.7, 0), Kit.RED, Vector3.ZERO, 10, false)
	for a in 3:
		var d = Vector3(cos(a * TAU / 3.0), 0, sin(a * TAU / 3.0))
		k.beam(d * 1.0, d * 0.35 + V(0, 0.9, 0), 0.07, Kit.RED)
	k.beam(V(0.7, 0, 0.7), V(0.7, 4.4, 0.7), 0.06, Kit.STEEL)
	k.box(V(0.4, 0.5, 0.3), V(-2.2, 0.7, -1.2), Kit.STEEL)
	k.post(0.04, 0.5, V(-2.2, 0, -1.2), Kit.STEEL, false)
	k.ball(0.12, V(-2.2, 1.0, -1.2), Kit.RED, false, V(1, 0.5, 1), 0.6)
	k.target("", V(-2.2, 1.0, -1.2), 0.35)
	k.board("COUNTDOWN ON HOLD\nSINCE 1997\n(T-MINUS 4)", V(-3.0, 0, 0.5), 160.0, 1.8, 1.0)


func b_drive_thru_stump(k, _f) -> void:
	k.clear_r = 10.0
	k.vis = 420.0
	for sx in [-1.0, 1.0]:
		k.box(V(1.6, 3.2, 3.6), V(sx * 1.9, 1.6, 0), Kit.BARK)
		k.cyl(1.0, 1.7, 3.2, V(sx * 2.6, 1.6, 0), Kit.BARK, Vector3.ZERO, 9)
	k.box(V(5.4, 2.6, 3.6), V(0, 4.5, 0), Kit.BARK)
	k.cyl(2.2, 2.9, 1.2, V(0, 6.2, 0), Kit.BARK, Vector3.ZERO, 10)
	k.dome(2.2, V(0, 6.8, 0), Kit.MOSS, V(1, 0.3, 1))
	k.gate("", V(0, 1.6, 0), 0.0, 1.0, 1.5)
	k.board("DRIVE-THRU TREE\nTOLL: 25c\nROAD: NOT INCLUDED", V(3.8, 0, -3.0), 190.0, 2.0, 1.0)


func b_hammocks(k, _f) -> void:
	k.clear_r = 8.0
	var cols = [Kit.RED, Kit.GREEN, Kit.BLUE]
	for i in 3:
		var a = k.on(-4.0 + i * 3.0, -1.5)
		var b = k.on(-4.0 + i * 3.0, 1.5)
		k.post(0.09, 2.0, a, Kit.WOOD_D)
		k.post(0.09, 2.0, b, Kit.WOOD_D)
		for j in 5:
			var t = (j + 0.5) / 5.0
			k.box(V(0.9, 0.04, 0.62), (a + V(0, 1.7, 0)).lerp(b + V(0, 1.7, 0), t) - V(0, sin(t * PI) * 0.7, 0), cols[i], Vector3.ZERO, false)
	k.label("z z z", k.on(-1.0, 0, 1.9), 0.0, 0.012, Color(1, 1, 1), true)
	k.board("QUIET GROVE\nSNORING BY\nAPPOINTMENT ONLY", k.on(4.5, -1.5), 190.0, 1.8, 1.0)
	k.pt("", k.on(-1.0, 0, 1.5))


func b_zipline(k, _f) -> void:
	k.clear_r = 6.0
	k.vis = 340.0
	var top = V(0, 5.0, 0)
	var e = k.on(0, -32.0, 1.6)
	k.post(0.14, 5.2, V(0, -0.3, 0), Kit.WOOD_D)
	k.box(V(1.6, 0.1, 1.6), V(0, 4.0, 0.6), Kit.WOOD)
	k.ladder(V(0, k.g(0, 2.4), 2.4), V(0, 4.0, 1.4))
	k.post(0.12, 2.0, e - V(0, 1.6, 0), Kit.WOOD_D)
	k.beam(top, e + V(0, 0.3, 0), 0.02, Kit.STEEL, false)
	var pts = []
	for i in 9:
		pts.append(top.lerp(e + V(0, 0.3, 0), i / 8.0) - V(0, 0.4, 0))
	k.path("", pts)
	var t = k.mover("", "node", pts[0])
	t.box(V(0.2, 0.1, 0.3), V(0, 0.35, 0), Kit.RED, Vector3.ZERO, false)
	t.box(V(0.03, 0.7, 0.03), V(0, 0, 0), Kit.BLACK, Vector3.ZERO, false)
	t.box(V(0.14, 0.3, 0.3), V(0, -0.45, 0), Kit.WOOD_D, Vector3.ZERO, false)
	k.board("ZIP LINE\nRIDER: ONE BOOT\n(IT INSISTED)", V(1.8, 0, 0.8), 195.0, 1.6, 1.0)


func b_junction(k, _f) -> void:
	k.post(0.1, 3.4, V(0, -0.3, 0), Kit.WOOD_D)
	for i in 9:
		var y = 1.0 + i * 0.25
		k.box(V(1.3, 0.2, 0.04), V(cos(i * 2.4) * 0.5, y, sin(i * 2.4) * 0.5), Kit.WOOD_L, V(0, -rad_to_deg(i * 2.4), 0), false)
		k.label("TRAIL", V(cos(i * 2.4) * 0.5, y, sin(i * 2.4) * 0.5), -rad_to_deg(i * 2.4), 0.003, Color(0.1, 0.08, 0.06), true)
	k.pt("", V(0, 2.4, -1.5))


func b_tiny_village(k, _f) -> void:
	k.clear_r = 9.0
	k.box(V(7.0, 0.3, 6.0), V(0, 0.0, 0), Kit.GREEN.darkened(0.15))
	var cols = [Kit.RED, Kit.CREAM, Kit.BLUE, Kit.YEL, Kit.WHITE, Kit.ORANGE]
	for i in 10:
		var a = i * TAU / 10.0
		var p = V(cos(a) * 2.4, 0.15, sin(a) * 2.0)
		k.box(V(0.5, 0.35, 0.4), p + V(0, 0.18, 0), cols[i % 6], V(0, -rad_to_deg(a), 0), false)
		k.cyl(0.0, 0.4, 0.25, p + V(0, 0.47, 0), Kit.RUST, V(0, 45 - rad_to_deg(a), 0), 4, false)
	k.torus(2.9, 3.0, V(0, 0.17, 0), Kit.STEEL, Vector3.ZERO)
	k.box(V(0.5, 0.14, 0.12), V(2.95, 0.25, 0), Kit.RED, Vector3.ZERO, false)
	k.cyl(0.5, 0.5, 0.03, V(0, 0.17, 0), Kit.ROCK, Vector3.ZERO, 10, false)
	k.board("PINE CONE JUNCTION\nPOP. 31 (1:20 SCALE)\nBEWARE OF GIANT DRONES", V(4.5, 0, -2.0), 190.0, 2.2, 1.0)
	k.pt("", V(0, 0.2, 0))


func b_ski_lodge(k, _f) -> void:
	k.clear_r = 10.0
	k.vis = 480.0
	for s in [-1.0, 1.0]:
		k.box(V(0.12, 6.4, 6.0), V(s * 1.65, 2.75, 0), Kit.WOOD_D, V(0, 0, s * 31.0))
	k.box(V(6.6, 0.15, 6.0), V(0, 0.0, 0), Kit.WOOD)
	k.box(V(1.4, 1.2, 0.1), V(-1.7, 0.6, 3.0), Kit.WOOD)
	k.box(V(1.4, 1.2, 0.1), V(1.7, 0.6, 3.0), Kit.WOOD)
	k.gate("", V(0, 1.2, -2.9), 0.0, 1.2, 1.0)
	k.gate("", V(0, 1.2, 2.9), 0.0, 0.9, 1.0)
	for i in 4:
		k.box(V(0.1, 1.7, 0.03), V(-3.6 - i * 0.14, 0.85, -1.0 + i * 0.3), [Kit.RED, Kit.BLUE, Kit.YEL, Kit.GREEN][i], V(8, 0, 0), false)
	k.board("GRAND OPENING\nWINTER 1974\n(SNOW PENDING)", V(3.8, 0, -3.6), 190.0, 2.0, 1.0)


func b_blimp(k, _f) -> void:
	k.clear_r = 10.0
	k.vis = 480.0
	k.tunnel(V(0, 0.2, 0), 0.0, 1.4, 1.3, 3.6, Kit.WHITE, 0.08)
	k.dome(5.0, k.on(1.0, 5.0, 0.2), Kit.TIN, V(1.4, 0.25, 0.8))
	k.dome(3.0, k.on(-4.0, 3.0, 0.3), Kit.TIN, V(1.2, 0.3, 0.9))
	k.box(V(0.1, 1.4, 1.2), V(2.6, 0.7, 2.6), Kit.BLUE, V(20, 30, 10))
	k.label("GOODYEAR-ISH", V(0.76, 0.9, 0), 90.0, 0.006, Color(0.1, 0.2, 0.6))
	k.board("AIRSHIP PARKING\n(LONG TERM)", V(-2.6, 0, -2.4), 165.0, 1.6, 0.7)
	k.pt("", V(0, 0.9, 0))


func b_tire_run(k, _f) -> void:
	k.clear_r = 8.0
	for i in 3:
		var c = k.on(0, -3.5 + i * 3.5, 1.3)
		k.torus(0.8, 1.2, c, Kit.BLACK, V(90, 0, 0))
		k.post(0.08, 0.5, c - V(0, 1.6, 0), Kit.WOOD_D, false)
		k.gate("", c, 0.0, 0.75, 0.75)
	for i in 7:
		k.torus(0.3, 0.55, k.on(2.2 + (i % 2) * 0.5, -3.0 + i * 0.9, 0.12 + 0.2 * (i % 3)), Kit.BLACK)
	k.board("TRACTOR TIRES\nFREE TO GOOD HOME\n(THE TRACTOR GOT AWAY)", k.on(-2.6, -4.5), 170.0, 2.1, 1.0)


func b_bobsled(k, _f) -> void:
	k.box(V(0.7, 0.4, 2.6), V(0, 0.4, 0), Kit.BLUE, V(-12, 0, 5))
	k.cyl(0.05, 0.35, 0.7, V(0.03, 0.55, -1.5), Kit.BLUE, V(-102, 0, 0), 6, false)
	for sx in [-0.3, 0.3]:
		k.beam(V(sx, 0.08, -1.2), V(sx, 0.35, 1.2), 0.05, Kit.STEEL, false)
	k.dome(0.2, V(0, 0.75, 0.5), Kit.RED)
	k.board("OREGON BOBSLED TEAM\nTRAINING FACILITY\n(SNOW NOT PROVIDED)", V(1.6, 0, 0.6), 195.0, 2.0, 1.0)
	k.pt("", V(0, 1.2, 0))


func b_letters(k, _f) -> void:
	k.clear_r = 10.0
	k.vis = 900.0
	var word = "UMPQUAWOO"
	for i in word.length():
		var x = -10.0 + i * 2.5
		var b = k.on(x, 0)
		k.box(V(2.0, 2.8, 0.1), b + V(0, 2.2, 0), Kit.WHITE)
		k.post(0.07, 1.0, b + V(-0.7, -0.2, 0.1), Kit.STEEL, false)
		k.post(0.07, 1.0, b + V(0.7, -0.2, 0.1), Kit.STEEL, false)
		k.label(word[i], b + V(0, 2.2, -0.06), 180.0, 0.035, Color(0.15, 0.15, 0.15), false, 500.0)
	k.board("THE 'D' IS ON ORDER", k.on(12.5, -0.5), 180.0, 1.6, 0.5)
	k.pt("", k.on(12.5, -2.0, 1.5))


func b_goat_tower(k, _f) -> void:
	k.clear_r = 7.0
	k.vis = 380.0
	k.cyl(0.9, 1.0, 5.0, V(0, 2.2, 0), Kit.ROCK, Vector3.ZERO, 10)
	for i in 14:
		var a = i * 0.7
		k.box(V(0.5, 0.06, 0.9), V(cos(a) * 1.3, 0.5 + i * 0.32, sin(a) * 1.3), Kit.WOOD, V(0, -rad_to_deg(a), 0))
	k.cyl(1.3, 0.95, 0.2, V(0, 4.8, 0), Kit.WOOD, Vector3.ZERO, 10)
	k.critter(V(0, 4.9, 0), 40.0, 0.5, Kit.WHITE)
	k.board("GOAT TOWER\nSTAIRS: FOR GOATS\nVIEW: FOR GOATS", V(2.6, 0, 0.5), 195.0, 1.7, 1.0)
	k.pt("", V(0, 6.2, 0))


func b_hubcap_tree(k, _f) -> void:
	k.trunk(V(0, -0.4, 0), 0.4, 5.5, Kit.BONE.darkened(0.3))
	for i in 9:
		var a = i * 2.4
		var y = 1.2 + i * 0.42
		k.cyl(0.28, 0.28, 0.04, V(cos(a) * 0.42, y, sin(a) * 0.42), Kit.TIN, V(90, -rad_to_deg(a) + 90.0, 0), 10, false)
	for i in 3:
		var a = -PI * 0.5 + (i - 1) * 0.7
		k.target("", V(cos(a) * 0.5, 1.6 + i * 0.9, sin(a) * 0.5), 0.36)
		k.cyl(0.3, 0.3, 0.05, V(cos(a) * 0.5, 1.6 + i * 0.9, sin(a) * 0.5), Kit.YEL, V(90, -rad_to_deg(a) + 90.0, 0), 10, false, 0.2)
	k.board("HUBCAPS: FOUND\nCARS: NOT", V(1.8, 0, 0.3), 195.0, 1.5, 0.7)


func b_cuckoo(k, _f) -> void:
	k.clear_r = 7.0
	k.post(0.15, 3.0, V(0, -0.4, 0), Kit.WOOD_D)
	k.box(V(1.6, 1.8, 0.8), V(0, 3.6, 0), Kit.WOOD)
	k.box(V(1.3, 0.08, 1.0), V(-0.5, 4.75, 0), Kit.RED, V(0, 0, 35))
	k.box(V(1.3, 0.08, 1.0), V(0.5, 4.75, 0), Kit.RED, V(0, 0, -35))
	k.cyl(0.5, 0.5, 0.05, V(0, 3.4, -0.42), Kit.WHITE, V(90, 0, 0), 12, false)
	k.box(V(0.04, 0.4, 0.02), V(0, 3.55, -0.46), Kit.BLACK, V(0, 0, 20), false)
	k.box(V(0.4, 0.4, 0.04), V(0, 4.2, -0.42), Kit.WOOD_D)
	k.beam(V(-0.3, 2.7, 0), V(-0.3, 1.6, 0), 0.02, Kit.STEEL, false)
	k.cyl(0.08, 0.1, 0.35, V(-0.3, 1.45, 0), Kit.BARK, Vector3.ZERO, 6, false)
	k.target("", V(0, 4.2, -0.5), 0.4)
	k.board("CUCKOO CLOCK\nCURRENTLY: CUCKOO", V(1.8, 0, 0.3), 195.0, 1.6, 0.7)


func b_bear_bbq(k, _f) -> void:
	k.cyl(0.45, 0.45, 0.4, V(0, 0.9, 0), Kit.BLACK, V(0, 0, 0), 10)
	for a in 3:
		k.beam(V(cos(a * TAU / 3.0) * 0.5, 0, sin(a * TAU / 3.0) * 0.5), V(cos(a * TAU / 3.0) * 0.3, 0.75, sin(a * TAU / 3.0) * 0.3), 0.04, Kit.STEEL, false)
	k.ball(0.7, V(1.4, 0.7, 0.4), Kit.LEAF, true)
	k.ball(0.42, V(1.4, 1.65, 0.3), Kit.LEAF, false)
	for sx in [-0.3, 0.3]:
		k.ball(0.16, V(1.4 + sx, 2.0, 0.3), Kit.LEAF, false)
	k.box(V(0.5, 0.6, 0.03), V(1.4, 1.0, -0.3), Kit.WHITE, V(-10, 0, 0), false)
	k.board("BEAR-PROOF GRILL\n(THE BEAR IS A SHRUB.\nWE THINK.)", V(-1.8, 0, 0.5), 165.0, 1.9, 1.0)
	k.pt("", V(0.6, 1.6, -1.2))


func b_marble_run(k, _f) -> void:
	k.clear_r = 8.0
	# A chute straight down the fall line (root faces downhill: -z).
	var a = k.on(0, 5.0, 0.8)
	var b = k.on(0, -7.0, 0.5)
	k.box(V(1.0, 0.08, a.distance_to(b)), (a + b) * 0.5 - V(0, 0.2, 0), Kit.WOOD, V(rad_to_deg(atan2(a.y - b.y, 12.0)), 0, 0))
	for sx in [-0.5, 0.5]:
		k.beam(a + V(sx, 0, 0), b + V(sx, 0, 0), 0.14, Kit.WOOD_D)
	k.box(V(1.2, 0.5, 0.1), b + V(0, 0.05, -0.2), Kit.WOOD_D)
	k.box(V(1.2, 0.5, 0.1), a + V(0, 0.05, 0.6), Kit.WOOD_D)
	var m = k.mover("", "rigid", a + V(0, 0.25, 0.2), {"r": 0.22, "mass": 0.05, "goal": b + V(0, 0.1, 0.3), "gr": 1.3, "damp": 0.1, "adamp": 0.1})
	m.ball(0.22, Vector3.ZERO, Color("3ad0e0"), false, Vector3.ONE, 0.4)
	k.board("MARBLE RUN\n1 MARBLE.\nDO NOT LOSE THE MARBLE.", a + V(1.8, -0.8, 0.5), 195.0, 2.0, 1.0)
	k.pt("", a + V(0, 0.8, 0.2))


func b_stairway(k, _f) -> void:
	k.clear_r = 7.0
	for i in 9:
		k.box(V(1.4, 0.3 * (i + 1), 0.5), V(0, 0.15 * (i + 1) - 0.3, 2.0 - i * 0.5), Kit.ROCK)
	k.box(V(1.4, 0.1, 1.0), V(0, 2.42, -2.5), Kit.ROCK)
	k.board("STAIRS TO THE\nSECOND FLOOR\n(SECOND FLOOR: TBD)", V(1.8, 0, 2.6), 195.0, 1.8, 1.0)
	k.pt("", V(0, 2.5, -2.5))


func b_hobbit_door(k, _f) -> void:
	k.clear_r = 6.0
	k.dome(3.0, V(0, -0.3, 1.5), Kit.MOSS, V(1.2, 0.8, 1.0), 0.0, true)
	k.cyl(1.0, 1.0, 0.15, V(0, 1.0, -1.25), Kit.GREEN, V(90, 0, 0), 12)
	k.torus(1.0, 1.15, V(0, 1.0, -1.3), Kit.WOOD_L, V(90, 0, 0))
	k.ball(0.08, V(0, 1.0, -1.36), Kit.YEL, false, Vector3.ONE, 0.6)
	k.box(V(0.3, 0.2, 0.02), V(0.5, 1.4, -1.35), Kit.WHITE, Vector3.ZERO, false)
	k.label("GONE\nADVENTURING", V(0.5, 1.4, -1.37), 180.0, 0.0018, Color(0.1, 0.1, 0.1))
	k.cyl(0.12, 0.12, 0.8, V(-1.8, 2.3, 1.0), Kit.ROCK_D)
	k.target("", V(0, 1.0, -1.4), 0.5)


func b_halfway_bell(k, _f) -> void:
	k.clear_r = 6.0
	k.post(0.1, 2.8, V(0, -0.5, 0), Kit.WOOD_D)
	k.beam(V(0, 2.2, 0), V(0, 2.2, -1.1), 0.08, Kit.WOOD_D, false)
	k.beam(V(0, 2.2, -1.0), V(0, 1.9, -1.0), 0.02, Kit.BLACK, false)
	k.cyl(0.1, 0.3, 0.42, V(0, 1.7, -1.0), Kit.YEL, Vector3.ZERO, 8, false, 0.25)
	k.target("", V(0, 1.7, -1.0), 0.42)
	k.board("HALFWAY BELL\nRING IF YOU\nREGRET THIS", V(1.4, k.g(1.4, 0.3) - 0.3, 0.3), 180.0, 1.5, 1.0)


func b_snowman(k, _f) -> void:
	k.ball(0.6, V(0, 0.5, 0), Kit.WHITE, true)
	k.ball(0.42, V(0, 1.3, 0), Kit.WHITE, false)
	k.ball(0.3, V(0, 1.9, 0), Kit.WHITE, false)
	k.cyl(0.0, 0.06, 0.3, V(0, 1.9, -0.4), Kit.ORANGE, V(-90, 0, 0), 6, false)
	k.box(V(0.4, 0.08, 0.05), V(0, 1.98, -0.28), Kit.BLACK, Vector3.ZERO, false)
	k.cyl(0.22, 0.22, 0.3, V(0, 2.3, 0), Kit.BLACK, Vector3.ZERO, 8, false)
	k.board("DAYS WITHOUT\nMELTING: 4,112\n(HE IS PLASTER)", V(1.6, 0, 0.3), 195.0, 1.6, 1.0)
	k.pt("", V(0, 1.9, -1.4))


func b_firefly_jar(k, _f) -> void:
	k.clear_r = 6.0
	k.cyl(0.8, 0.8, 1.8, V(0, 0.9, 0), Color(0.75, 0.9, 1.0, 0.3), Vector3.ZERO, 12)
	k.cyl(0.6, 0.6, 0.2, V(0, 1.9, 0), Kit.TIN, Vector3.ZERO, 12, false)
	for i in 12:
		k.glow(V(k.rng.randf_range(-0.5, 0.5), k.rng.randf_range(0.2, 1.6), k.rng.randf_range(-0.5, 0.5)), Color("d8ff60"), 0.035, 4.0)
	k.board("NIGHT LIGHT\n(RESIDENTS CLOCK IN\nAT DUSK)", V(1.8, 0, 0.3), 195.0, 1.7, 1.0)
	k.pt("", V(0, 2.6, 0))


func b_frog_band(k, _f) -> void:
	k.clear_r = 7.0
	k.cyl(2.0, 2.0, 0.3, V(0, 0.05, 0), Kit.WOOD, Vector3.ZERO, 8)
	for a in 4:
		k.post(0.06, 2.2, V(cos(a * PI * 0.5 + 0.78) * 1.8, 0.2, sin(a * PI * 0.5 + 0.78) * 1.8), Kit.WHITE)
	k.cyl(0.2, 2.4, 0.8, V(0, 2.8, 0), Kit.GREEN, Vector3.ZERO, 8, false)
	for i in 5:
		var p = V(-1.0 + i * 0.5, 0.35, 0.3 * absf(i - 2.0) - 0.3)
		k.ball(0.13, p, Kit.GREEN, false, V(1.2, 0.7, 1))
		k.box(V(0.04, 0.3, 0.04), p + V(0.15, 0.2, -0.1), Kit.YEL, V(0, 0, 30), false)
	k.board("THE CROAKERS\nPLAYING NIGHTLY\n(WEATHER PERMITTING: RAIN)", V(3.0, 0, 0.5), 195.0, 2.2, 1.0)
	k.pt("", V(0, 1.3, -1.0))


func b_slot(k, _f) -> void:
	k.clear_r = 9.0
	k.box(V(3.0, 3.4, 5.0), V(-1.78, 1.5, 0), Kit.ROCK_D)
	k.box(V(3.0, 3.4, 5.0), V(1.78, 1.5, 0), Kit.ROCK)
	k.box(V(0.6, 1.9, 5.0), V(0, 2.25, 0), Kit.ROCK_D)
	k.box(V(0.6, 0.75, 5.0), V(0, 0.2, 0), Kit.ROCK)
	for i in 8:
		k.rock(1.3, V(k.rng.randf_range(-3.0, 3.0), 3.2, k.rng.randf_range(-2.0, 2.0)), Kit.ROCK, 0.6, false)
	k.gate("", V(0, 0.94, -1.5), 0.0, 0.28, 0.36)
	k.gate("", V(0, 0.94, 1.5), 0.0, 0.28, 0.36)
	k.board("FAT MAN'S MISERY\n(THIN DRONE'S\nMILD CONCERN)", V(3.8, 0, -3.2), 190.0, 1.8, 1.0)
