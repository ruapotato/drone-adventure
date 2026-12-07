extends RefCounted
## What is inside the Candy City's houses. Every cake house and gingerbread
## shop is hollow (candy_build.gd builds the walls round real door and
## window openings and hands each room to furnish()); every one gets a
## different theme from the table below: its own furniture, its own
## breakables and ONE secret that exists nowhere else, registered as an
## Easter egg ("h_<theme>" in candy_data.gd EGGS).
##
## Named buildings have a fixed theme (ASSIGNED); the cake houses are dealt
## the rest of the deck, shuffled by the city seed, so no two houses are the
## same. Each room also gets its own rng (seeded by the house key) for
## where things stand. Upper cake tiers are small attics (attic()).
##
## Everything static goes into the kit's interior set (hidden past
## Kit.INTERIOR_RANGE); breakables go into the island's set; anything that
## moves or reacts goes through candy_toys.gd.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const C = preload("res://features/candy_city/candy_palette.gd")

## Building key (shop sign, or a fixed id) -> theme.
const ASSIGNED := {
	"THE SWEET SPOT": "stockroom", "JELLY & SONS": "beans", "FUDGE PACKERS": "choclab", "THE GOBSTOPPER": "vault",
	"TAFFY PULL": "taffy", "SHERBET LEMON": "sherbet", "LIQUORICE ALLSORTS": "library", "MINT CONDITION": "mint",
	"BON BON VOYAGE": "travel", "RELAY HUT": "radio", "dome": "valley", "gateau1": "teaparty", "gateau2": "mayor",
}
## Dealt to the cake houses, one each: FIRST (shuffled) to the first houses
## built, which are the ones round Sprinkle Square, then DECK (shuffled).
const FIRST := ["nap", "earth", "wafer_wall", "bakery", "aquarium", "arcade", "music"]
const DECK := ["gym", "greenhouse", "laundry", "post", "fortune", "bath", "trophy", "clock", "gallery", "dentist", "pantry", "chess"]
const VAULT_CODE := [1, 2, 0]      # mint, lemon, cherry (the note is in the Relay Hut)

var b                  # candy_build.gd
var T                  # candy_toys.gd
var deck: Array = []
var used := {}         # theme -> house key (tests)
var rooms: Array = []  # [key, theme, island id, floor centre (city space), inner radius] (tests)


func _init(builder, toys) -> void:
	b = builder
	T = toys
	var rng = RandomNumberGenerator.new()
	rng.seed = 0xCA9D1 + 7
	for part in [DECK, FIRST]:      # pick() deals from the back
		var cards: Array = part.duplicate()
		for i in range(cards.size() - 1, 0, -1):
			var j = rng.randi() % (i + 1)
			var t = cards[i]
			cards[i] = cards[j]
			cards[j] = t
		deck.append_array(cards)


## The theme for a house, decided before its walls are built (a few themes
## change the walls).
func pick(key: String) -> String:
	if ASSIGNED.has(key):
		return ASSIGNED[key]
	if deck.is_empty():
		push_warning("candy_homes: more houses than themes")
		return "pantry"
	return deck.pop_back()


class Room:
	var home
	var isl: Dictionary
	var k
	var brk
	var c := Vector3.ZERO           # floor centre, island space
	var face := 0.0                 # +Z of the room points at the door
	var bs := Basis()
	var R := 2.0                    # clear radius
	var h := 2.6
	var rect := Vector2.ZERO        # half extents for box rooms (ZERO: round)
	var door_x := 0.0
	var walls: Array = []           # free wall spots: {x, z, a (facing into the room), w}
	var claims: Array = []
	var rng := RandomNumberGenerator.new()
	var key := ""
	var extra := {}

	func p(v: Vector3) -> Vector3:
		return c + bs * v

	func cp(v: Vector3) -> Vector3:
		return isl.c + c + bs * v

	func yb(a: float) -> Basis:
		return bs * Basis(Vector3.UP, a)

	static func dir(a: float) -> Vector3:
		return Vector3(sin(a), 0, cos(a))

	## The next free stretch of wall (random order). Never empty-handed: with
	## no wall left it makes one up at the back.
	func wall() -> Dictionary:
		var w: Dictionary
		if walls.is_empty():
			var a = PI + rng.randf_range(-1.0, 1.0)
			var rr = R if rect == Vector2.ZERO else minf(rect.x, rect.y)
			w = {"x": sin(a) * rr, "z": cos(a) * rr, "a": a + PI, "w": 0.9}
		else:
			w = walls.pop_at(rng.randi() % walls.size())
		claims.append([rel(w, 0, 0, 0.4), 0.7])
		return w

	## The widest free wall spot.
	func big_wall() -> Dictionary:
		if walls.is_empty():
			return wall()
		# The widest; of equals, the one farthest from the door.
		var best = 0
		for i in walls.size():
			if walls[i].w > walls[best].w + 0.05 or (walls[i].w > walls[best].w - 0.05 and walls[i].z < walls[best].z):
				best = i
		var w: Dictionary = walls.pop_at(best)
		claims.append([rel(w, 0, 0, 0.5), 0.9])
		return w

	## A point `x` along the wall, `y` up and `z` out from it.
	func rel(w: Dictionary, x: float, y: float, z: float) -> Vector3:
		return Vector3(w.x, 0, w.z) + dir(w.a) * z + dir(w.a + PI * 0.5) * x + Vector3(0, y, 0)

	func claim(v: Vector3, rad: float) -> void:
		claims.append([Vector3(v.x, 0, v.z), rad])

	func _ok(v: Vector3, rad: float) -> bool:
		var front = R if rect == Vector2.ZERO else rect.y
		if absf(v.x - door_x) < 0.45 + rad and v.z > front - 1.7:
			return false
		for cl in claims:
			if v.distance_to(cl[0]) < cl[1] + rad:
				return false
		return true

	## Up to n free spots on the floor (never in the doorway).
	func spots(n: int, rad := 0.4) -> Array:
		var out = []
		for i in n:
			for t in 30:
				var v: Vector3
				if rect != Vector2.ZERO:
					v = Vector3(rng.randf_range(-rect.x + rad, rect.x - rad), 0, rng.randf_range(-rect.y + rad, rect.y - rad))
				else:
					v = dir(rng.randf() * TAU) * (sqrt(rng.randf()) * maxf(R - rad - 0.1, 0.1))
				if _ok(v, rad):
					claims.append([v, rad])
					out.append(v)
					break
		return out

	# Kit pieces, in room space.
	func box(v: Vector3, size: Vector3, col: Color, surf := "candy", a := 0.0) -> void:
		k.box(p(v), size, col, true, surf, yb(a))

	func cyl(v: Vector3, r: float, hh: float, col: Color, surf := "candy") -> void:
		k.cyl(p(v), r, hh, col, true, surf)

	func sph(v: Vector3, size, col: Color, surf := "candy", a := 0.0) -> void:
		k.sph(p(v), size, col, true, surf, yb(a))

	func cone(v: Vector3, r: float, hh: float, col: Color, surf := "candy") -> void:
		k.cone(p(v), r, hh, col, true, surf)

	func tube(v0: Vector3, v1: Vector3, r: float, col: Color, surf := "candy") -> void:
		k.tube(p(v0), p(v1), r, col, true, surf)

	func solid_box(v: Vector3, size: Vector3, a := 0.0) -> void:
		k.col_box(p(v), size, yb(a))

	func solid_cyl(v: Vector3, r: float, hh: float) -> void:
		k.col_cyl(p(v), r, hh)

	func put(kind: String, v: Vector3, tint: Color, opts := {}, a := 0.0) -> int:
		return brk.put(kind, Transform3D(yb(a), p(v)), tint, opts)

	func prize(chance: float) -> int:
		return home.b._prize(chance)

	func pick(arr: Array):
		return arr[rng.randi() % arr.size()]

	func label(text: String, v: Vector3, a := 0.0, px := 0.003, col := Color.WHITE, see := 12.0, billboard := false) -> Label3D:
		return home.b._label(isl, text, p(v), face + a, px, col, see, billboard)

	# Furniture.
	func rug(col: Color, r := -1.0) -> void:
		k.disc(p(Vector3(0, 0.0, 0)), (R * 0.72) if r < 0.0 else r, 0.03, col, true, "matte")

	func floor_tiles(col_a: Color, col_b: Color) -> void:
		var s = 0.75
		var hx = R if rect == Vector2.ZERO else rect.x
		var hz = R if rect == Vector2.ZERO else rect.y
		for ix in range(-int(ceil(hx / s)), int(ceil(hx / s))):
			for iz in range(-int(ceil(hz / s)), int(ceil(hz / s))):
				var v = Vector3((ix + 0.5) * s, 0.015, (iz + 0.5) * s)
				if rect == Vector2.ZERO and v.length() > R - 0.25:
					continue
				if rect != Vector2.ZERO and (absf(v.x) > hx - 0.2 or absf(v.z) > hz - 0.2):
					continue
				box(v, Vector3(s, 0.03, s), col_a if (ix + iz) % 2 == 0 else col_b, "matte")

	## A round table; returns the middle of its top.
	func table(v: Vector3, r := 0.6, hh := 0.7, col := Color(0.82, 0.62, 0.38)) -> Vector3:
		cyl(v, 0.09, hh, C.FROST)
		cyl(v + Vector3(0, hh, 0), r, 0.08, col, "matte")
		solid_cyl(v + Vector3(0, hh - 0.04, 0), r, 0.12)
		claim(v, r + 0.15)
		return v + Vector3(0, hh + 0.08, 0)

	## A bench against a wall; returns the middle of its top.
	func desk(w: Dictionary, width := 1.3, col := Color(0.93, 0.76, 0.48)) -> Vector3:
		width = minf(width, maxf(w.w, 0.9))
		var top = rel(w, 0, 0.72, 0.42)
		box(top, Vector3(width, 0.08, 0.62), col, "matte", w.a)
		for s in [-1.0, 1.0]:
			box(rel(w, s * (width * 0.5 - 0.06), 0.34, 0.42), Vector3(0.08, 0.68, 0.56), col.darkened(0.15), "matte", w.a)
		solid_box(rel(w, 0, 0.38, 0.42), Vector3(width, 0.76, 0.62), w.a)
		return top + Vector3(0, 0.04, 0)

	## Boards on a wall; returns the places to stand things on them.
	func shelf(w: Dictionary, levels := 2, col := Color(0.93, 0.76, 0.48), y0 := 0.7) -> Array:
		var bw = clampf(w.w - 0.15, 0.6, 1.9)
		var slots = []
		for l in levels:
			var y = y0 + l * 0.6
			box(rel(w, 0, y, 0.17), Vector3(bw, 0.05, 0.3), col, "matte", w.a)
			solid_box(rel(w, 0, y, 0.17), Vector3(bw, 0.05, 0.3), w.a)
			var n = maxi(1, int(bw / 0.42))
			for j in n:
				slots.append(rel(w, (j - (n - 1) * 0.5) * 0.42, y + 0.03, 0.17))
		for s in [-1.0, 1.0]:
			box(rel(w, s * bw * 0.5, (y0 + levels * 0.6) * 0.5, 0.17), Vector3(0.05, y0 + levels * 0.6, 0.3), col.darkened(0.12), "matte", w.a)
		return slots

	func stool(v: Vector3, col: Color) -> void:
		cyl(v, 0.06, 0.36, C.FROST)
		cyl(v + Vector3(0, 0.36, 0), 0.2, 0.08, col)

	## A breakable crate (sized wafer); may hold a prize.
	func crate(v: Vector3, s: float, col: Color, a := 0.0) -> void:
		put("wafer", v + Vector3(0, s * 0.5, 0), col, {"half": Vector3(s, s, s) * 0.5, "prize": prize(0.2)}, a)

	func picture(w: Dictionary, x: float, y: float, col: Color, title := "") -> void:
		box(rel(w, x, y, 0.04), Vector3(0.7, 0.55, 0.05), C.WAFER, "matte", w.a)
		box(rel(w, x, y, 0.07), Vector3(0.58, 0.43, 0.02), col, "glow", w.a)
		if title != "":
			label(title, rel(w, x, y - 0.4, 0.08), w.a, 0.0016, Color(1, 1, 0.9), 6.0)

	func light(col: Color, energy := 1.3) -> void:
		var l = OmniLight3D.new()
		l.light_color = col
		l.omni_range = maxf(R, 2.0) + 2.0
		l.light_energy = energy
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 32.0
		l.distance_fade_length = 10.0
		l.position = p(Vector3(0, minf(h - 0.45, 3.2), 0))
		isl.root.add_child(l)
		sph(Vector3(0, minf(h - 0.3, 3.4), 0), 0.13, col.lightened(0.5), "glow")

	## A Glonk at home (not one of the researchers: no job, just a remark).
	func glonk(v: Vector3, a: float, seed_v: int, name: String, lines: Array) -> Node3D:
		var g = home.b._person(isl, p(v), seed_v, face + a, 45.0)
		g.look_range = 6.0
		g.greet_range = 3.0
		claim(v, 0.55)
		if name != "":
			label(name, v + Vector3(0, 1.75, 0), 0.0, 0.003, Color.WHITE, 7.0, true)
		if not lines.is_empty():
			var st = {"i": 0}
			home.T.zone(cp(v + Vector3(0, 0.9, 0)), 2.0, func():
				home.T.say("%s: \"%s\"" % [name.get_slice("\n", 0), lines[st.i % lines.size()]])
				st.i += 1
				g.talk_for(3.0))
		return g


## Builds a room record. `info`: {c, face, R, h, walls, rect?, door_x?}.
func room(isl: Dictionary, key: String, info: Dictionary) -> Room:
	var r = Room.new()
	r.home = self
	r.isl = isl
	r.k = isl.kit
	r.brk = isl.brk
	r.c = info.c
	r.face = info.face
	r.bs = Kit.yaw(info.face)
	r.R = info.R
	r.h = info.h
	r.rect = info.get("rect", Vector2.ZERO)
	r.door_x = info.get("door_x", 0.0)
	r.walls = info.walls
	r.extra = info.get("extra", {})
	r.key = key
	r.rng.seed = hash(key) + 0xCA9D1
	return r


## Furnishes a ground-floor room with `theme`.
func furnish(isl: Dictionary, key: String, theme: String, info: Dictionary) -> void:
	var r = room(isl, key, info)
	used[theme] = key
	rooms.append([key, theme, isl.id, isl.c + r.c, r.R])
	isl.kit.inside = true
	call("_t_" + theme, r)
	isl.kit.inside = false


## An upper cake tier: a small attic, one of a few sorts.
func attic(isl: Dictionary, key: String, info: Dictionary) -> void:
	var r = room(isl, key, info)
	isl.kit.inside = true
	match r.rng.randi() % 5:
		0:      # storage
			for v in r.spots(3, 0.35):
				r.crate(v, r.rng.randf_range(0.35, 0.55), r.pick([C.WAFER, C.COOKIE, C.PEACH]), r.rng.randf() * 3.0)
			for v in r.spots(2, 0.2):
				r.put("jar", v, r.pick(C.BRIGHTS), {"prize": r.prize(0.4)})
		1:      # somebody's stash of gumballs
			for v in r.spots(1, 0.6):
				for i in 9:
					r.put("gumball", v + Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * (0.12 + 0.04 * i), r.pick(C.BRIGHTS), {"s": 1.2, "prize": r.prize(0.12)})
		2:      # a spare cherry, in case
			var t = r.table(Vector3.ZERO, 0.4, 0.5)
			r.put("cherry", t, Color.WHITE, {"s": 0.8, "prize": r.prize(0.6)})
			r.label("SPARE", t + Vector3(0, 0.75, 0), 0.0, 0.002, Color(1, 0.9, 0.9), 5.0, true)
		3:      # cushions and a midnight cupcake
			r.rug(r.pick(C.PASTELS).darkened(0.1), r.R * 0.8)
			for v in r.spots(3, 0.3):
				r.sph(v + Vector3(0, 0.12, 0), Vector3(0.6, 0.22, 0.6), r.pick(C.PASTELS))
			for v in r.spots(1, 0.25):
				r.put("cupcake", v, r.pick(C.PASTELS), {"prize": r.prize(0.5)})
		4:      # bottles of something fizzy
			var w = r.wall()
			for v in r.shelf(w, 1, C.WAFER, 0.5):
				r.put("bottle", v, r.pick(C.BRIGHTS), {"prize": r.prize(0.15)}, w.a)
			for v in r.spots(2, 0.3):
				r.put("rock", v, r.pick(C.PASTELS), {"prize": r.prize(0.3)})
	isl.kit.inside = false


# =====================================================================================
# Themes. One function each; the last thing in each is the house's secret.
# =====================================================================================

## The sleeping Glonk who mumbles.
func _t_nap(r: Room) -> void:
	r.rug(C.LILAC.darkened(0.15))
	r.light(Color(0.6, 0.6, 1.0), 0.7)
	var w = r.big_wall()
	var bed = r.rel(w, 0, 0, 0.95)
	r.box(bed + Vector3(0, 0.2, 0), Vector3(1.0, 0.28, 1.8), C.WAFER, "matte", w.a)
	r.box(bed + Vector3(0, 0.4, 0), Vector3(0.95, 0.14, 1.75), C.FROST, "candy", w.a)
	r.sph(r.rel(w, 0, 0.55, 0.3), Vector3(0.7, 0.22, 0.4), C.PINK.lightened(0.4), "candy", w.a)
	r.solid_box(bed + Vector3(0, 0.24, 0), Vector3(1.0, 0.48, 1.8), w.a)
	r.claim(bed, 1.1)
	var g = b._person(r.isl, r.p(r.rel(w, 0, 0.75, 0.5)), 21, 0.0, 45.0)
	g.rotation = Vector3(-PI * 0.5, r.face + w.a, 0)
	g.auto_greet = false
	g.look_at_camera = false
	g.set_animating.call_deferred(false)
	r.label("z z z", r.rel(w, 0, 1.5, 0.9), 0.0, 0.006, Color(0.8, 0.9, 1), 10.0, true)
	var w2 = r.wall()
	var t = r.table(r.rel(w2, 0, 0, 0.5), 0.35, 0.5)
	r.put("teacup", t, C.CHOC)
	r.put("cupcake", t + Vector3(0.15, 0, 0.1), C.PINK, {"s": 0.8, "prize": r.prize(0.4)})
	for v in r.spots(2, 0.3):
		r.sph(v + Vector3(0, 0.08, 0), Vector3(0.36, 0.16, 0.5), C.SKY)       # slippers, more or less
	var lines = ["mmm... peer review... five more minutes...", "...no, YOU are a cow...", "...the frosting is load-bearing...",
		"...do not lick the... zzz...", "...insect, loud... file under... zzz..."]
	var st = {"i": 0}
	T.zone(r.cp(bed + Vector3(0, 0.9, 0)), 1.9, func():
		T.say("The sleeper mumbles: \"%s\"" % lines[st.i % lines.size()])
		st.i += 1
		T.egg("h_nap"))


## A fridge of "Earth samples". Open it (break the door).
func _t_earth(r: Room) -> void:
	r.floor_tiles(C.FROST, C.SKY.lightened(0.3))
	r.light(Color(0.85, 0.95, 1.0))
	var w = r.big_wall()
	for s in [-1.0, 1.0]:
		r.box(r.rel(w, s * 0.5, 0.9, 0.4), Vector3(0.06, 1.8, 0.7), C.FROST, "candy", w.a)
		r.solid_box(r.rel(w, s * 0.5, 0.9, 0.4), Vector3(0.06, 1.8, 0.7), w.a)
	r.box(r.rel(w, 0, 0.9, 0.08), Vector3(1.0, 1.8, 0.06), C.FROST, "candy", w.a)
	for y in [0.03, 1.83]:
		r.box(r.rel(w, 0, y, 0.4), Vector3(1.06, 0.06, 0.7), C.FROST, "candy", w.a)
	r.solid_box(r.rel(w, 0, 1.83, 0.4), Vector3(1.06, 0.06, 0.7), w.a)
	var names = ["KALE\n(evidence)", "A SOCK\n(left)", "TAP WATER\nvintage", "CHIHUAHUA\nHAIR (1)", "GRAVEL", "A TUESDAY"]
	for i in 6:
		var y = 0.12 + (i / 2) * 0.58
		var x = -0.22 + (i % 2) * 0.44
		if i % 2 == 0:
			r.box(r.rel(w, 0, y - 0.03, 0.4), Vector3(0.94, 0.04, 0.6), C.SKY.lightened(0.5), "glass", w.a)
		r.put("jar", r.rel(w, x, y, 0.42), [C.MINT, C.FROST, C.SKY, C.COOKIE, C.LILAC, C.LEMON][i], {"s": 1.1, "prize": r.prize(0.3)}, w.a)
		r.label(names[i], r.rel(w, x, y + 0.5, 0.6), w.a, 0.0011, Color(0.2, 0.25, 0.4), 4.0)
	var tag = "fridge_" + r.key
	r.put("wafer", r.rel(w, 0, 0.93, 0.78), C.FROST, {"half": Vector3(0.52, 0.9, 0.035), "solid": true, "bump": 1.0, "tag": tag}, w.a)
	r.label("EARTH SAMPLES\nkeep shut", r.rel(w, 0, 2.1, 0.5), w.a, 0.003, Color(0.7, 0.9, 1), 9.0)
	var w2 = r.wall()
	var d = r.desk(w2, 1.2, C.FROST)
	r.put("beaker", d + Vector3(-0.3, 0, 0), C.MINT, {}, w2.a)
	r.put("beaker", d + Vector3(0.3, 0, 0), C.PINK, {"prize": r.prize(0.3)}, w2.a)
	T.on_tag(tag, func(_it, _wpos):
		T.say("The fridge of Earth samples. Somebody has labelled a sock.")
		T.egg("h_earth"))


## A hidden room behind a wafer wall (candy_build.gd keeps windows out of
## the back half).
func _t_wafer_wall(r: Room) -> void:
	r.rug(C.PEACH.darkened(0.1), r.R * 0.5)
	r.light(Color(1.0, 0.85, 0.6))
	var z = -r.R * 0.22
	var half_w = sqrt(maxf(r.R * r.R - z * z, 0.1)) + 0.25
	var cols = int(ceil(half_w * 2.0 / 0.62))
	var rows = int(ceil(r.h / 0.5))
	for iy in rows:
		for ix in cols:
			var x = -half_w + (ix + 0.5 + (0.25 if iy % 2 == 0 else -0.25)) * (half_w * 2.0 / cols)
			r.put("wafer", Vector3(x, 0.25 + iy * 0.5, z), C.WAFER.darkened(0.06 * ((ix + iy * 2) % 3)),
				{"half": Vector3(half_w / cols + 0.14, 0.25, 0.07), "solid": true, "bump": 1.6, "prize": r.prize(0.02)})
	r.claim(Vector3(0, 0, z), 0.1)
	# In front: an ordinary, slightly too tidy sitting room.
	var t = r.table(Vector3(0, 0, r.R * 0.3), 0.5, 0.55)
	r.put("teacup", t, C.CHOC)
	r.put("jar", t + Vector3(0.2, 0, -0.1), r.pick(C.BRIGHTS), {"prize": r.prize(0.2)})
	for s in [-1.0, 1.0]:
		r.stool(Vector3(s * 0.85, 0, r.R * 0.3), C.PINK)
	r.label("NOTHING BEHIND THIS WALL", Vector3(0, 1.9, z + 0.12), 0.0, 0.0028, Color(0.45, 0.25, 0.15), 8.0)
	# Behind: the hoard.
	var back = Vector3(0, 0, -r.R * 0.62)
	r.box(back + Vector3(0, 0.25, 0), Vector3(0.9, 0.5, 0.6), C.CHOC, "matte")
	r.box(back + Vector3(0, 0.53, 0), Vector3(0.94, 0.08, 0.64), C.GOLD)
	r.solid_box(back + Vector3(0, 0.28, 0), Vector3(0.9, 0.56, 0.6))
	for i in 5:
		r.put("rock", back + Vector3(-0.8 + i * 0.4, 0, 0.5 - absf(i - 2) * 0.12), r.pick(C.PASTELS), {"s": 1.2, "prize": r.prize(1.0 if i == 2 else 0.5)})
	r.sph(back + Vector3(0, 1.6, 0), 0.1, C.GOLD, "glow")
	T.egg_zone("h_wafer_wall", r.cp(back + Vector3(0, 1.0, 0)), minf(1.0, r.R * 0.3))


## A gummy fish tank. Break the glass and they are free.
func _t_aquarium(r: Room) -> void:
	r.rug(C.SKY.darkened(0.2))
	r.light(Color(0.5, 0.8, 1.0))
	var w = r.big_wall()
	var tw = minf(1.7, maxf(w.w, 1.0))
	r.box(r.rel(w, 0, 0.35, 0.42), Vector3(tw, 0.7, 0.7), C.LICORICE, "matte", w.a)
	r.solid_box(r.rel(w, 0, 0.35, 0.42), Vector3(tw, 0.7, 0.7), w.a)
	r.box(r.rel(w, 0, 1.15, 0.42), Vector3(tw - 0.06, 0.86, 0.6), Color(0.3, 0.6, 1.0, 0.3), "glass", w.a)
	r.box(r.rel(w, 0, 1.62, 0.42), Vector3(tw, 0.06, 0.7), C.LICORICE, "matte", w.a)
	for s in [-1.0, 1.0]:
		r.solid_box(r.rel(w, s * tw * 0.5, 1.15, 0.42), Vector3(0.05, 0.9, 0.7), w.a)
	r.solid_box(r.rel(w, 0, 1.15, 0.1), Vector3(tw, 0.9, 0.05), w.a)
	r.solid_box(r.rel(w, 0, 1.62, 0.42), Vector3(tw, 0.06, 0.7), w.a)
	var fish: Array = []
	for i in 6:
		fish.append(r.put("bean", r.rel(w, r.rng.randf_range(-tw * 0.4, tw * 0.4), 0.8 + r.rng.randf() * 0.6, 0.3 + r.rng.randf() * 0.25),
			r.pick([C.RED, C.PEACH, C.LEMON, C.BRIGHTS[1]]), {"s": 1.2, "prize": r.prize(0.25)}, w.a + PI * 0.5))
	for i in 3:
		r.cone(r.rel(w, -tw * 0.3 + i * tw * 0.3, 0.7, 0.42), 0.06, 0.4 + 0.1 * i, C.MINT.darkened(0.2))
	var tag = "tank_" + r.key
	r.put("pane", r.rel(w, 0, 1.15, 0.76), C.SKY, {"half": Vector3(tw * 0.5, 0.43, 0.04), "solid": true, "bump": 1.2, "tag": tag}, w.a)
	r.label("GUMMY FISH\ndo not tap the glass", r.rel(w, 0, 1.95, 0.3), w.a, 0.0028, Color(0.8, 0.95, 1), 9.0)
	for v in r.spots(2, 0.3):
		r.stool(v, C.SKY)
	var brk = r.brk
	T.on_tag(tag, func(_it, wpos: Vector3):
		for i in fish:
			if not brk.items[i].broken:
				brk.hit_item(i, brk.item_pos(i), Vector3(0, 0.6, 0), false)
		T.burst(wpos - r.isl.root.global_position + r.isl.c, C.SKY, 30, 0.06, 3.0)
		T.say("You tapped the glass. The gummy fish are free. They did not get far.")
		T.egg("h_aquarium"))


## The bakery: ring the oven bell.
func _t_bakery(r: Room) -> void:
	r.floor_tiles(C.WAFER, C.COOKIE)
	r.light(Color(1.0, 0.75, 0.45))
	var w = r.big_wall()
	r.box(r.rel(w, 0, 0.65, 0.42), Vector3(1.2, 1.3, 0.75), C.CHOC, "matte", w.a)
	r.solid_box(r.rel(w, 0, 0.65, 0.42), Vector3(1.2, 1.3, 0.75), w.a)
	r.box(r.rel(w, 0, 0.6, 0.8), Vector3(0.8, 0.5, 0.03), Color(1.0, 0.5, 0.1), "glow", w.a)
	r.cyl(r.rel(w, 0.35, 1.3, 0.3), 0.14, r.h - 1.3, C.DCHOC, "matte")
	r.sph(r.rel(w, -0.4, 1.38, 0.5), Vector3(0.22, 0.16, 0.22), C.GOLD)
	var bell = r.cp(r.rel(w, -0.4, 1.4, 0.5))
	var w2 = r.wall()
	var d = r.desk(w2, 1.4)
	var tray: Array = []
	for i in 3:
		tray.append(r.put("cookie", d + Basis(Vector3.UP, w2.a) * Vector3(-0.45 + i * 0.45, 0, 0), Color.WHITE, {"s": 0.4, "prize": r.prize(0.3)}, w2.a))
	for v in r.spots(3, 0.35):
		r.sph(v + Vector3(0, 0.25, 0), Vector3(0.6, 0.5, 0.5), C.FROST, "matte")          # flour sacks
	for v in r.spots(2, 0.25):
		r.put("cupcake", v, r.pick(C.PASTELS), {"prize": r.prize(0.3)})
	for v in r.spots(1, 0.5):
		r.glonk(v, r.rng.randf() * TAU, 22, "Baker Crumb\nDo not open the oven", ["Out! The souffle is sleeping.", "Everything here is edible. Including, technically, the oven.",
			"Ring the bell again and I am putting you in a pie."])
	var st = {"n": 0}
	T.button(bell, 0.3, func(_pt):
		T.snd("tonk", bell, 2.0, 2.2, 50.0)
		st.n += 1
		if st.n == 1:
			T.say("DING. A fresh batch! (It is the same batch. It is always the same batch.)")
			T.burst(bell, C.WAFER, 12, 0.08)
			T.egg("h_bakery"))


## The music room: a rock-candy xylophone. Play every bar.
func _t_music(r: Room) -> void:
	r.rug(C.PINK.darkened(0.2))
	r.light(Color(1.0, 0.7, 0.9))
	r.claim(Vector3.ZERO, 1.0)
	r.box(Vector3(0, 0.3, 0), Vector3(1.7, 0.6, 0.5), C.WAFER, "matte")
	r.solid_box(Vector3(0, 0.3, 0), Vector3(1.7, 0.6, 0.5))
	var played := {}
	for i in 5:
		var v = Vector3(-0.66 + i * 0.33, 0.66, 0)
		r.box(v, Vector3(0.26, 0.07, 0.9 - i * 0.1), C.BRIGHTS[i], "candy")
		var at = r.cp(v + Vector3(0, 0.1, 0))
		T.button(at, 0.2, func(_pt):
			T.snd("tonk", at, 0.0, T.SCALE[i] * 0.9, 50.0)
			played[i] = true
			if played.size() >= 5:
				T.egg("h_music"))
	var w = r.wall()
	var g = r.rel(w, 0, 0, 0.45)
	r.box(g + Vector3(0, 0.35, 0), Vector3(0.6, 0.7, 0.6), C.CHOC, "matte", w.a)
	r.solid_box(g + Vector3(0, 0.35, 0), Vector3(0.6, 0.7, 0.6), w.a)
	r.cyl(g + Vector3(0, 0.7, 0), 0.25, 0.04, C.LICORICE)
	r.k.cone(r.p(g + Vector3(0, 0.85, 0)), 0.4, 0.7, C.GOLD, true, "candy", r.yb(w.a) * Basis(Vector3.RIGHT, 2.2))
	r.label("Now playing:\nWHALE SONG (EXTENDED MIX)", g + Vector3(0, 1.8, 0), w.a, 0.0022, Color(1, 0.9, 1), 7.0)
	for v in r.spots(3, 0.3):
		r.stool(v, r.pick(C.PASTELS))
	for v in r.spots(2, 0.25):
		r.put("bottle", v, r.pick(C.BRIGHTS), {"prize": r.prize(0.2)})


## The gym: a punching bag.
func _t_gym(r: Room) -> void:
	r.floor_tiles(C.SKY.darkened(0.25), C.SKY.darkened(0.4))
	r.light(Color(0.8, 0.9, 1.0))
	var hang = Vector3(-r.R * 0.3, minf(r.h, 2.7), -r.R * 0.2)
	r.claim(hang, 0.7)
	var pv = T.pivot(r.cp(hang))
	T.dyn("cyl", Vector3(0, -0.4, 0), Vector3(0.03, 0.8, 0.03), C.LICORICE, "matte", 50.0, pv)
	T.dyn("cyl", Vector3(0, -1.3, 0), Vector3(0.5, 1.0, 0.5), C.RED, "candy", 50.0, pv)
	T.dyn("sph", Vector3(0, -1.8, 0), Vector3(0.5, 0.3, 0.5), C.RED, "candy", 50.0, pv)
	var st = {"amp": 0.0, "t": 0.0, "ax": Vector3.RIGHT}
	var bag = r.cp(hang + Vector3(0, -1.3, 0))
	T.button(bag, 0.42, func(pt: Vector3):
		var away = (bag - pt)
		away.y = 0.0
		st.ax = Vector3.UP.cross(away.normalized()) if away.length() > 0.01 else Vector3.RIGHT
		st.amp = 0.6
		st.t = 0.0
		T.snd("pop", bag, 0.0, 0.5, 40.0)
		if T.count("gym_" + r.key, 3, "h_gym"):
			T.say("Float like a gumdrop, sting like a 9 cm drone."))
	T.anim(bag, 30.0, func(delta: float):
		if st.amp < 0.01:
			return
		st.t += delta
		st.amp *= exp(-delta * 1.2)
		pv.basis = Basis(st.ax, sin(st.t * 6.0) * st.amp))
	for v in r.spots(3, 0.4):
		r.tube(v + Vector3(-0.3, 0.15, 0), v + Vector3(0.3, 0.15, 0), 0.03, C.LICORICE)
		for s in [-1.0, 1.0]:
			r.sph(v + Vector3(s * 0.3, 0.15, 0), 0.15, C.FROST)             # marshmallow dumbbells
	var w = r.wall()
	r.box(r.rel(w, 0, 0.12, 0.7), Vector3(0.7, 0.24, 1.3), C.LICORICE, "matte", w.a)
	r.solid_box(r.rel(w, 0, 0.12, 0.7), Vector3(0.7, 0.24, 1.3), w.a)
	r.claim(r.rel(w, 0, 0, 0.7), 0.8)
	r.label("TODAY: LEG DAY\n(we do not have legs)", r.rel(w, 0, 1.7, 0.05), w.a, 0.0025, Color(0.9, 1, 1), 8.0)
	for v in r.spots(1, 0.5):
		r.glonk(v, r.rng.randf() * TAU, 23, "Flex\nPersonal trainer", ["One more rep! You have no arms. Neither do I. One more!", "Hit the bag three times. For your core. You do have a core?"])


## The greenhouse: hover over the sprout and your downwash waters it.
func _t_greenhouse(r: Room) -> void:
	r.rug(C.MINT.darkened(0.3))
	r.light(Color(0.75, 1.0, 0.7))
	r.claim(Vector3.ZERO, 0.8)
	r.cyl(Vector3.ZERO, 0.45, 0.4, C.PEACH.darkened(0.2), "matte")
	r.solid_cyl(Vector3.ZERO, 0.45, 0.4)
	r.cyl(Vector3(0, 0.4, 0), 0.4, 0.03, C.DCHOC, "matte")
	var pv = T.pivot(r.cp(Vector3(0, 0.42, 0)))
	T.dyn("cyl", Vector3(0, 0.5, 0), Vector3(0.06, 1.0, 0.06), C.MINT.darkened(0.2), "candy", 50.0, pv)
	T.dyn("sph", Vector3(0, 1.05, 0), Vector3(0.3, 0.2, 0.2), C.BRIGHTS[3], "candy", 50.0, pv)
	pv.scale = Vector3(1, 0.25, 1)
	var st = {"grown": false}
	var grow = func():
		if st.grown:
			return
		st.grown = true
		T.create_tween().tween_property(pv, "scale", Vector3(1.6, minf(1.9, (r.h - 0.6)), 1.6), 2.5).set_trans(Tween.TRANS_ELASTIC)
		T.say("Your downwash waters the sprout. It becomes a beanstalk. A jelly beanstalk.")
		T.egg("h_greenhouse")
	T.zone(r.cp(Vector3(0, 1.3, 0)), 0.9, grow, 1.5)
	for i in 2:
		var w = r.wall()
		for v in r.shelf(w, 1, C.WAFER, 0.55):
			r.cyl(v, 0.12, 0.12, C.PEACH.darkened(0.2), "matte")
			r.put("lolli_ball", v + Vector3(0, 0.1, 0), r.pick(C.BRIGHTS), {"s": 0.32, "prize": r.prize(0.15)})
	for v in r.spots(3, 0.3):
		r.cyl(v, 0.16, 0.18, C.PEACH.darkened(0.2), "matte")
		r.put("lolli_ball", v + Vector3(0, 0.15, 0), r.pick(C.BRIGHTS), {"s": 0.5, "prize": r.prize(0.15)})
	r.label("DO NOT OVERWATER\n(hover gently)", Vector3(0, 0.25, 0.5), 0.0, 0.002, Color(0.9, 1, 0.85), 6.0)


## The laundry: bump the washing machine.
func _t_laundry(r: Room) -> void:
	r.floor_tiles(C.FROST, C.LILAC.lightened(0.3))
	r.light(Color(0.9, 0.9, 1.0))
	var w = r.big_wall()
	var m = r.rel(w, 0, 0.5, 0.5)
	r.box(m, Vector3(1.0, 1.0, 0.9), C.FROST, "candy", w.a)
	r.solid_box(m, Vector3(1.0, 1.0, 0.9), w.a)
	r.sph(r.rel(w, 0, 0.5, 0.95), Vector3(0.6, 0.6, 0.1), Color(0.5, 0.7, 1.0, 0.5), "glass", w.a)
	var drum = T.dyn("box", r.cp(r.rel(w, 0, 0.5, 0.9)), Vector3(0.36, 0.12, 0.05), C.PINK, "candy", 40.0)
	drum.rotation.y = r.face + w.a
	var front = r.cp(r.rel(w, 0, 0.5, 1.05))
	var st = {"spin": 0.0}
	T.button(front, 0.55, func(_pt):
		if st.spin > 0.0:
			return
		st.spin = 4.0
		T.snd("beep", front, 0.0, 0.8, 40.0)
		T.egg("h_laundry"))
	T.anim(front, 30.0, func(delta: float):
		if st.spin <= 0.0:
			return
		st.spin -= delta
		drum.rotate_object_local(Vector3.BACK, delta * 18.0)
		if randf() < delta * 5.0:
			T.burst(front + Vector3(0, 0.5, 0), Color(0.9, 0.95, 1.0), 5, 0.1, 1.2)
		if st.spin <= 0.0:
			T.say("Spin cycle complete. One sock is missing. One sock is always missing."))
	var y = minf(r.h - 0.5, 2.1)
	var rr = r.R if r.rect == Vector2.ZERO else r.rect.x
	r.tube(Vector3(-rr, y, 0.2), Vector3(rr, y, 0.2), 0.015, C.LICORICE)
	for i in 5:
		var x = -rr * 0.7 + i * rr * 0.35
		r.box(Vector3(x, y - 0.32, 0.2), Vector3(0.4, 0.6, 0.02), C.FROST if i != 3 else C.PINK, "matte")
	r.label("LAB COATS ONLY\n(the pink one was an accident)", r.rel(w, 0, 1.5, 0.05), w.a, 0.0022, Color(0.7, 0.75, 1), 8.0)
	for v in r.spots(2, 0.35):
		r.crate(v, 0.45, C.WAFER, r.rng.randf())
	for v in r.spots(2, 0.2):
		r.put("bottle", v, C.SKY, {"prize": r.prize(0.2)})


## The arcade: beat Moop's high score by bumping the cabinet.
func _t_arcade(r: Room) -> void:
	r.rug(C.LICORICE)
	r.light(Color(0.7, 0.4, 1.0), 0.9)
	var games = ["HIVE INVADERS", "PAC-GLONK", "FROSTER"]
	for i in mini(3, maxi(1, r.walls.size() - 1)):
		var w = r.wall()
		var col: Color = [C.BRIGHTS[5], C.BRIGHTS[0], C.BRIGHTS[4]][i]
		r.box(r.rel(w, 0, 0.9, 0.35), Vector3(0.75, 1.8, 0.6), col, "candy", w.a)
		r.solid_box(r.rel(w, 0, 0.9, 0.35), Vector3(0.75, 1.8, 0.6), w.a)
		r.box(r.rel(w, 0, 1.25, 0.66), Vector3(0.58, 0.48, 0.02), Color(0.1, 0.9, 0.6) if i == 0 else Color(0.2, 0.3, 0.9), "glow", w.a)
		r.box(r.rel(w, 0, 0.85, 0.72), Vector3(0.7, 0.06, 0.24), C.LICORICE, "matte", w.a)
		r.sph(r.rel(w, -0.15, 0.95, 0.74), 0.05, C.RED)
		if i > 0:
			r.label(games[i] + "\nINSERT CRYSTAL", r.rel(w, 0, 1.25, 0.68), w.a, 0.0016, Color.WHITE, 6.0)
			continue
		var lb = r.label("HIVE INVADERS\nHIGH SCORE\nMOOP 000012", r.rel(w, 0, 1.25, 0.68), w.a, 0.0016, Color.WHITE, 6.0)
		var at = r.cp(r.rel(w, 0, 0.95, 0.8))
		var st = {"done": false}
		T.button(at, 0.4, func(_pt):
			for n in 3:
				T.snd("beep", at, -4.0, 1.0 + 0.4 * n, 40.0)
			if st.done:
				return
			st.done = true
			lb.text = "HIVE INVADERS\nHIGH SCORE\nINSECT, LOUD 999999"
			T.say("New high score! You beat Intern Moop's twelve points by hitting the cabinet.")
			T.egg("h_arcade"))
	for v in r.spots(3, 0.3):
		r.stool(v, r.pick(C.BRIGHTS))
	for v in r.spots(2, 0.2):
		r.put("gumball", v, r.pick(C.BRIGHTS), {"s": 1.4, "prize": r.prize(0.3)})


## The post office: ring for service. Once.
func _t_post(r: Room) -> void:
	r.floor_tiles(C.COOKIE, C.WAFER)
	r.light(Color(1.0, 0.9, 0.7))
	var z = -r.R * 0.15
	var half = (r.R if r.rect == Vector2.ZERO else r.rect.x) * 0.62
	r.box(Vector3(0, 0.45, z), Vector3(half * 2.0, 0.9, 0.5), C.WAFER, "matte")
	r.box(Vector3(0, 0.92, z), Vector3(half * 2.0 + 0.1, 0.06, 0.6), C.CHOC, "matte")
	r.solid_box(Vector3(0, 0.475, z), Vector3(half * 2.0, 0.95, 0.5))
	r.claim(Vector3(0, 0, z), half)
	r.sph(Vector3(half * 0.5, 1.0, z), Vector3(0.2, 0.14, 0.2), C.GOLD)
	var bell = r.cp(Vector3(half * 0.5, 1.02, z))
	r.put("wafer", Vector3(-half * 0.5, 1.13, z), C.PEACH, {"half": Vector3(0.22, 0.17, 0.16), "prize": r.prize(0.5)}, 0.3)
	r.label("TO: EARTH\n(the blue one)", Vector3(-half * 0.5, 1.45, z), 0.0, 0.0016, Color(1, 1, 0.9), 5.0, true)
	for i in mini(2, r.walls.size()):
		var w = r.wall()
		for v in r.shelf(w, 3, C.WAFER, 0.5):
			if r.rng.randf() < 0.75:
				r.put("wafer", v + Vector3(0, 0.1, 0), r.pick([C.FROST, C.PINK.lightened(0.4), C.LEMON.lightened(0.3), C.SKY.lightened(0.4)]),
					{"half": Vector3(0.15, 0.09, 0.01), "prize": r.prize(0.04)}, w.a + r.rng.randf_range(-0.3, 0.3))
	r.label("POST OFFICE\ndeliveries: eventually", Vector3(0, minf(r.h - 0.4, 2.3), z), 0.0, 0.003, Color(1, 0.95, 0.8), 9.0)
	var st = {"n": 0}
	T.button(bell, 0.25, func(_pt):
		T.snd("tonk", bell, 0.0, 2.6, 40.0)
		st.n += 1
		if st.n == 1:
			T.say("Ding. (The sign says: ring for service.)")
		elif st.n == 3:
			T.say("A note slides under the back door: \"RING ONCE.\"")
			T.egg("h_post"))


## The fortune teller's: hover at the crystal ball.
func _t_fortune(r: Room) -> void:
	r.rug(C.LILAC.darkened(0.45))
	r.light(Color(0.6, 0.3, 0.9), 0.8)
	var t = r.table(Vector3.ZERO, 0.6, 0.65, C.LILAC.darkened(0.3))
	r.cyl(t, 0.14, 0.06, C.GOLD)
	r.sph(t + Vector3(0, 0.3, 0), 0.24, Color(0.7, 0.9, 1.0, 0.55), "glass")
	r.sph(t + Vector3(0, 0.3, 0), 0.1, Color(0.8, 0.6, 1.0), "glow")
	for i in 5:
		var a = TAU * i / 5.0
		var v = Room.dir(a) * minf(r.R * 0.7, 1.7)
		r.cyl(v, 0.05, 0.3 + 0.1 * (i % 2), C.FROST)
		r.cone(v + Vector3(0, 0.3 + 0.1 * (i % 2), 0), 0.03, 0.09, Color(1.0, 0.8, 0.3), "glow")
		r.claim(v, 0.15)
	for v in r.spots(2, 0.3):
		r.sph(v + Vector3(0, 0.1, 0), Vector3(0.6, 0.2, 0.6), C.LILAC)
	for v in r.spots(2, 0.2):
		r.put("jar", v, C.LILAC, {"prize": r.prize(0.3)})
	var fortunes = ["You will crash. Soon. Into something pink.", "A tall dark stranger is a lamp post. Avoid it.", "Your battery is lower than you think.",
		"Great wealth awaits behind a wall that says there is nothing behind it.", "Beware the chihuahua.", "Somebody is thinking of you. It is Dr. Blip. He is filing you."]
	var st = {"i": r.rng.randi() % 6}
	var tell = func():
		T.say("The crystal ball clears: \"%s\"" % fortunes[st.i % fortunes.size()])
		st.i += 1
		T.egg("h_fortune")
	T.zone(r.cp(t + Vector3(0, 0.5, 0)), 0.8, tell, 1.2)
	r.label("MADAME GLOOP SEES ALL\n(hover to enquire)", Vector3(0, 1.75, 0), 0.0, 0.0022, Color(0.9, 0.8, 1), 7.0, true)


## The bath house: a rubber duck.
func _t_bath(r: Room) -> void:
	r.floor_tiles(C.SKY.lightened(0.4), C.FROST)
	r.light(Color(0.8, 1.0, 1.0))
	r.claim(Vector3.ZERO, 1.2)
	r.k.torus(r.p(Vector3(0, 0.35, 0)), 1.0, C.FROST, true, "candy", Basis(), true, 1.4)
	r.cyl(Vector3.ZERO, 0.85, 0.5, Color(0.6, 0.85, 1.0, 0.6), "glass")
	r.solid_cyl(Vector3.ZERO, 1.0, 0.62)
	for i in 6:
		var a = i * 1.1
		r.put("dollop", Vector3(cos(a) * 0.45, 0.6, sin(a) * 0.45), C.FROST, {"s": 1.0, "prize": r.prize(0.1)})
	var duck = T.pivot(r.cp(Vector3(0.15, 0.72, 0.1)), r.face + 0.6)
	T.dyn("sph", Vector3.ZERO, Vector3(0.34, 0.24, 0.26), C.LEMON, "candy", 40.0, duck)
	T.dyn("sph", Vector3(0.12, 0.17, 0), Vector3.ONE * 0.17, C.LEMON, "candy", 40.0, duck)
	T.dyn("cone", Vector3(0.24, 0.16, 0), Vector3(0.07, 0.1, 0.07), C.BRIGHTS[1], "candy", 30.0, duck).rotation.z = -PI * 0.5
	var at = r.cp(Vector3(0.15, 0.8, 0.1))
	var y0 = duck.position.y
	var st = {"hop": 0.0}
	T.button(at, 0.3, func(_pt):
		st.hop = 1.0
		T.snd("pop", at, 0.0, 2.4, 40.0)
		T.egg("h_bath"))
	T.anim(at, 25.0, func(delta: float):
		st.hop = maxf(0.0, st.hop - delta * 1.5)
		duck.position.y = y0 + absf(sin(st.hop * 9.0)) * 0.3 * st.hop
		duck.rotation.y += delta * (0.3 + st.hop * 8.0))
	var w = r.wall()
	for v in r.shelf(w, 2, C.FROST):
		r.put("bottle", v, r.pick(C.PASTELS), {"prize": r.prize(0.12)}, w.a)
	for v in r.spots(2, 0.3):
		r.box(v + Vector3(0, 0.06, 0), Vector3(0.5, 0.1, 0.4), r.pick(C.PASTELS), "matte", r.rng.randf())       # folded towels


## The trophy room: one trophy is not like the others.
func _t_trophy(r: Room) -> void:
	r.rug(C.RED.darkened(0.3))
	r.light(Color(1.0, 0.9, 0.6))
	var tag = "trophy_" + r.key
	var special = false
	for i in mini(3, maxi(1, r.walls.size())):
		var w = r.wall()
		var slots = r.shelf(w, 2, C.CHOC)
		for j in slots.size():
			var v: Vector3 = slots[j]
			if not special and i == 0 and j == slots.size() - 1:
				special = true
				r.cyl(v, 0.1, 0.04, C.LICORICE)
				r.put("rock", v + Vector3(0, 0.04, 0), C.COOKIE.darkened(0.2), {"s": 0.5, "tag": tag}, w.a)
				r.label("PARTICIPATION\nG. Gus", v + Vector3(0, -0.12, 0.17), w.a, 0.001, Color(1, 1, 0.9), 4.0)
			else:
				r.cyl(v, 0.1, 0.04, C.LICORICE)
				r.put("rock", v + Vector3(0, 0.04, 0), C.GOLD, {"s": r.rng.randf_range(0.7, 1.0), "prize": r.prize(0.12)}, w.a)
	var t = r.table(Vector3.ZERO, 0.45, 0.8, C.CHOC)
	r.cyl(t, 0.16, 0.05, C.LICORICE)
	r.cone(t + Vector3(0, 0.05, 0), 0.07, 0.25, C.GOLD)
	r.k.taper(r.p(t + Vector3(0, 0.6, 0)), 0.22, 0.32, C.GOLD, true, "candy", Basis(Vector3.RIGHT, PI))
	r.label("GRAND SUCROSE CIRCUIT\nwinner: (your name here)", t + Vector3(0, 0.85, 0), 0.0, 0.0018, Color(1, 0.95, 0.7), 6.0, true)
	T.on_tag(tag, func(_it, _wpos):
		T.say("You broke the participation trophy. It was Gummi Gus's only one.")
		T.egg("h_trophy"))


## The clockmaker's: knock on the cuckoo clock.
func _t_clock(r: Room) -> void:
	r.rug(C.COOKIE.darkened(0.2))
	r.light(Color(1.0, 0.85, 0.6))
	var w = r.big_wall()
	r.box(r.rel(w, 0, 1.25, 0.18), Vector3(0.9, 1.5, 0.36), C.CHOC, "matte", w.a)
	r.k.prism(r.p(r.rel(w, 0, 2.2, 0.18)), Vector3(1.1, 0.4, 0.5), C.RED, true, "candy", r.yb(w.a))
	r.solid_box(r.rel(w, 0, 1.4, 0.18), Vector3(0.9, 1.9, 0.36), w.a)
	r.sph(r.rel(w, 0, 1.25, 0.37), Vector3(0.66, 0.66, 0.04), C.FROST, "candy", w.a)
	var face_c = r.cp(r.rel(w, 0, 1.25, 0.41))
	var hands = T.pivot(face_c, r.face + w.a)
	T.dyn("box", Vector3(0, 0.12, 0), Vector3(0.03, 0.26, 0.02), C.LICORICE, "matte", 30.0, hands)
	var hour = T.pivot(face_c, r.face + w.a)
	T.dyn("box", Vector3(0, 0.08, 0), Vector3(0.04, 0.16, 0.02), C.RED, "matte", 30.0, hour)
	var pend = T.pivot(r.cp(r.rel(w, 0, 0.55, 0.2)), r.face + w.a)
	T.dyn("cyl", Vector3(0, -0.22, 0), Vector3(0.02, 0.45, 0.02), C.GOLD, "candy", 30.0, pend)
	T.dyn("sph", Vector3(0, -0.45, 0), Vector3(0.16, 0.16, 0.06), C.GOLD, "candy", 30.0, pend)
	var bird = T.dyn("dome", r.cp(r.rel(w, 0, 1.85, 0.1)), Vector3(0.22, 0.3, 0.22), C.BRIGHTS[3], "candy", 30.0)
	var out = Room.dir(r.face + w.a)
	var home = bird.position
	var st = {"t": 0.0, "pop": 0.0}
	T.button(face_c, 0.4, func(_pt):
		if st.pop > 0.0:
			return
		st.pop = 2.0
		T.snd("pop", face_c, 0.0, 1.8, 40.0)
		T.say("CUCKOO. ...sorry. GLONK.")
		T.egg("h_clock"))
	T.anim(face_c, 25.0, func(delta: float):
		st.t += delta
		st.pop = maxf(0.0, st.pop - delta)
		hands.rotation.z = -st.t * 1.5
		hour.rotation.z = -st.t * 0.125
		pend.rotation.z = sin(st.t * 3.0) * 0.35
		bird.position = home + out * (0.5 * sin(minf(st.pop, 1.0) * PI * 0.5)))
	for i in mini(2, r.walls.size()):
		var w2 = r.wall()
		for v in r.shelf(w2, 2, C.WAFER):
			r.cyl(v, 0.1, 0.03, C.GOLD)
			r.k.torus(r.p(v + Vector3(0, 0.14, 0)), 0.11, r.pick(C.BRIGHTS), true, "candy", r.yb(w2.a) * Basis(Vector3.RIGHT, PI * 0.5), true)
	for v in r.spots(2, 0.2):
		r.put("gumdrop", v, r.pick(C.BRIGHTS), {"s": 1.4, "prize": r.prize(0.3)})
	r.label("ALL CLOCKS CORRECT\ntwice a day", r.rel(w, 0, 0.2, 0.4), w.a, 0.002, Color(1, 0.95, 0.8), 6.0)


## The gallery: one painting hangs crooked. Straighten it.
func _t_gallery(r: Room) -> void:
	r.floor_tiles(C.FROST, C.FROST.darkened(0.08))
	r.light(Color(1.0, 1.0, 0.95), 1.5)
	var titles = ["STILL LIFE WITH KALE\n(disturbing)", "PORTRAIT OF A COW\noil on wafer", "THE HIVE, PARKED BADLY", "UNTITLED (SPRINKLES)"]
	var cols = [C.MINT.darkened(0.3), C.PEACH, C.LILAC.darkened(0.2), C.BRIGHTS[6]]
	var n = mini(4, maxi(2, r.walls.size()))
	for i in n - 1:
		var w = r.wall()
		r.picture(w, 0.0, 1.35, cols[i], titles[i])
	var w = r.wall()
	var at = r.cp(r.rel(w, 0, 1.35, 0.08))
	var pv = T.pivot(at, r.face + w.a)
	T.dyn("box", Vector3.ZERO, Vector3(0.7, 0.55, 0.05), C.WAFER, "matte", 30.0, pv)
	T.dyn("box", Vector3(0, 0, 0.03), Vector3(0.58, 0.43, 0.02), C.RED, "glow", 30.0, pv)
	pv.rotation.z = 0.32
	r.label("SELF PORTRAIT\n(the artist was in a hurry)", r.rel(w, 0, 0.9, 0.08), w.a, 0.0016, Color(1, 1, 0.9), 6.0)
	var st = {"done": false}
	T.button(at, 0.4, func(_pt):
		if st.done:
			return
		st.done = true
		T.create_tween().tween_property(pv, "rotation:z", 0.0, 0.4).set_trans(Tween.TRANS_BACK)
		T.snd("clatter", at, -4.0, 1.4, 40.0)
		T.say("You straightened the painting. The gallery is finally at peace.")
		T.egg("h_gallery"))
	var t = r.table(Vector3.ZERO, 0.35, 0.9, C.FROST)
	r.put("cherry", t, Color.WHITE, {"s": 0.7, "prize": r.prize(0.5)})
	r.label("'CHERRY' (2026)\nplease do not eat the art", t + Vector3(0, 0.75, 0), 0.0, 0.0016, Color(1, 1, 0.9), 5.0, true)
	for v in r.spots(2, 0.3):
		r.stool(v, C.LICORICE)


## The dentist. Nobody has ever come in.
func _t_dentist(r: Room) -> void:
	r.floor_tiles(C.FROST, C.MINT.lightened(0.4))
	r.light(Color(0.9, 1.0, 0.95), 1.5)
	r.claim(Vector3.ZERO, 0.9)
	r.cyl(Vector3.ZERO, 0.5, 0.25, C.MINT)
	r.sph(Vector3(0, 0.95, 0), Vector3(0.8, 0.8, 0.7), C.FROST)
	for s in [-1.0, 1.0]:
		r.k.cone(r.p(Vector3(s * 0.2, 0.75, 0)), 0.16, 0.5, C.FROST, true, "candy", Basis(Vector3.RIGHT, PI))
	r.solid_cyl(Vector3.ZERO, 0.45, 1.3)
	var w = r.big_wall()
	r.box(r.rel(w, 0, 0.3, 0.8), Vector3(0.7, 0.2, 1.3), C.SKY, "candy", w.a)
	r.box(r.rel(w, 0, 0.7, 0.25), Vector3(0.7, 0.9, 0.18), C.SKY, "candy", w.a)
	r.cyl(r.rel(w, 0, 0, 0.8), 0.12, 0.2, C.FROST)
	r.solid_box(r.rel(w, 0, 0.25, 0.8), Vector3(0.7, 0.5, 1.3), w.a)
	r.claim(r.rel(w, 0, 0, 0.8), 0.9)
	var w2 = r.wall()
	r.tube(r.rel(w2, 0, 0, 0.3), r.rel(w2, 0.2, 1.5, 0.08), 0.04, C.BRIGHTS[4])
	r.box(r.rel(w2, 0.2, 1.55, 0.14), Vector3(0.12, 0.22, 0.12), C.FROST, "matte", w2.a)
	var d = r.desk(r.wall(), 1.1, C.FROST)
	r.put("jar", d + Vector3(-0.25, 0, 0), C.RED, {"prize": r.prize(0.3)})
	r.put("lolli_ball", d + Vector3(0.25, 0, 0), C.BRIGHTS[0], {"s": 0.3})
	r.label("DENTIST\nappointments today: 0\nappointments ever: 0", Vector3(0, minf(r.h - 0.5, 2.2), 0), 0.0, 0.0026, Color(0.8, 1, 0.95), 8.0, true)
	var at = r.cp(Vector3(0, 0.95, 0))
	T.button(at, 0.55, func(_pt):
		T.snd("tonk", at, -2.0, 1.5, 40.0)
		T.say("The tooth is a display model. Nobody in this city has teeth. The dentist has never noticed.")
		T.egg("h_dentist"))


## The pantry: the big cookie jar on the top shelf.
func _t_pantry(r: Room) -> void:
	r.rug(C.COOKIE)
	r.light(Color(1.0, 0.9, 0.7))
	var tag = "cookiejar_" + r.key
	var first = true
	for i in mini(3, maxi(1, r.walls.size())):
		var w = r.wall()
		var slots = r.shelf(w, 3, C.WAFER, 0.5)
		for j in slots.size():
			var v: Vector3 = slots[j]
			if first and j == slots.size() - 1:
				first = false
				r.put("jar", v, C.COOKIE, {"s": 1.9, "tag": tag}, w.a)
				r.label("NOT COOKIES", v + Vector3(0, 0.95, 0), w.a, 0.0014, Color(1, 1, 0.9), 5.0)
			elif r.rng.randf() < 0.8:
				r.put(r.pick(["jar", "jar", "bottle", "cupcake"]), v, r.pick(C.BRIGHTS), {"prize": r.prize(0.06)}, w.a)
	for v in r.spots(3, 0.4):
		r.crate(v, r.rng.randf_range(0.4, 0.6), r.pick([C.WAFER, C.COOKIE]), r.rng.randf())
	for v in r.spots(2, 0.35):
		r.sph(v + Vector3(0, 0.25, 0), Vector3(0.6, 0.5, 0.5), C.FROST, "matte")
	T.on_tag(tag, func(_it, wpos: Vector3):
		if city_world() != null:
			city_world().add_crystal_to_world(3, wpos + Vector3(0, 0.2, 0))
		T.say("The jar marked NOT COOKIES was full of cookies. A classic.")
		T.egg("h_pantry"))


## A chess game in progress. Take the king.
func _t_chess(r: Room) -> void:
	r.light(Color(1.0, 0.95, 0.85))
	var s = minf(0.5, (r.R * 1.3) / 6.0)
	for ix in 6:
		for iz in 6:
			r.box(Vector3((ix - 2.5) * s, 0.015, (iz - 2.5) * s), Vector3(s, 0.03, s), C.LICORICE if (ix + iz) % 2 == 0 else C.FROST, "matte")
	r.claim(Vector3.ZERO, s * 3.2)
	var tag = "king_" + r.key
	for side in 2:
		var col = C.FROST if side == 0 else C.DCHOC
		var z = (-2.5 if side == 0 else 2.5) * s
		for ix in 6:
			if side == 0 and ix == 2:
				r.put("cherry", Vector3((ix - 2.5) * s, 0.03, z), Color.WHITE, {"s": 0.8, "tag": tag})
			elif (ix * 7 + side * 3) % 5 != 0:
				r.put("gumdrop", Vector3((ix - 2.5) * s, 0.03, z + (s if (ix + side) % 3 == 0 else 0.0) * (1.0 if side == 0 else -1.0)), col, {"s": 1.3 if ix in [0, 5] else 1.0, "prize": r.prize(0.05)})
	for w in [r.wall(), r.wall()]:
		r.stool(r.rel(w, 0, 0, 0.5), C.PINK)
	var w3 = r.wall()
	r.picture(w3, 0.0, 1.4, C.LICORICE, "GRANDMASTER NIB\n0 wins")
	r.label("GAME IN PROGRESS\nsince Tuesday", Vector3(0, 1.5, 0), 0.0, 0.0022, Color(1, 1, 0.9), 7.0, true)
	T.on_tag(tag, func(_it, _wpos):
		T.say("You took the king. With a drone. That is not how chess works, but nobody here knew the rules anyway.")
		T.egg("h_chess"))


func city_world():
	return b.city.world if b.city.world != null and b.city.world.has_method("add_crystal_to_world") else null


# --- The named buildings ---------------------------------------------------------------

## JELLY & SONS: the jellybean counting room. One bean is the wrong flavour.
func _t_beans(r: Room) -> void:
	r.rug(C.MINT.darkened(0.15))
	r.light(Color(1.0, 0.95, 0.8))
	var tag = "oddbean_" + r.key
	var piles = r.spots(3, 0.6)
	for i in piles.size():
		var v: Vector3 = piles[i]
		r.sph(v + Vector3(0, 0.1, 0), Vector3(1.1, 0.5, 1.1), C.BRIGHTS[(i * 2) % 7])
		for j in 9:
			var a = j * 2.4
			var q = v + Vector3(cos(a), 0, sin(a)) * (0.2 + 0.05 * j)
			r.put("bean", q + Vector3(0, 0.3 - 0.03 * j, 0), r.pick(C.BRIGHTS), {"prize": r.prize(0.05)}, a)
	var w = r.big_wall()
	var d = r.desk(w, 1.5)
	for i in 7:
		r.put("bean", d + Basis(Vector3.UP, w.a) * Vector3(-0.55 + i * 0.18, 0, 0.1), C.LICORICE if i == 4 else C.BRIGHTS[i % 7], {"tag": tag if i == 4 else "", "prize": -1}, w.a)
	r.box(d + Basis(Vector3.UP, w.a) * Vector3(0.45, 0.2, -0.15), Vector3(0.5, 0.4, 0.04), C.WAFER, "matte", w.a)
	for i in 4:
		r.tube(d + Basis(Vector3.UP, w.a) * Vector3(0.25, 0.08 + i * 0.09, -0.12), d + Basis(Vector3.UP, w.a) * Vector3(0.65, 0.08 + i * 0.09, -0.12), 0.012, C.LICORICE)
		r.sph(d + Basis(Vector3.UP, w.a) * Vector3(0.3 + i * 0.09, 0.08 + i * 0.09, -0.12), 0.035, C.BRIGHTS[i])
	r.label("TODAY'S COUNT\n41,297\n41,298\n...lost count.\n1", r.rel(w, 0, 1.75, 0.05), w.a, 0.0024, Color(1, 1, 0.9), 8.0)
	for i in mini(2, r.walls.size()):
		var w2 = r.wall()
		for v in r.shelf(w2, 2):
			r.put("jar", v, r.pick(C.BRIGHTS), {"prize": r.prize(0.08)}, w2.a)
	T.on_tag(tag, func(_it, _wpos):
		T.say("The one liquorice bean. The count was wrong all along. Jelly's sons will have to start again.")
		T.egg("h_beans"))


## FUDGE PACKERS: the chocolate lab. Break all three beakers on the bench.
func _t_choclab(r: Room) -> void:
	r.floor_tiles(C.FROST, C.CHOC.lightened(0.3))
	r.light(Color(0.8, 1.0, 0.8))
	var tag = "labbeaker_" + r.key
	var w = r.big_wall()
	var d = r.desk(w, 1.7, C.FROST)
	for i in 3:
		r.put("beaker", d + Basis(Vector3.UP, w.a) * Vector3(-0.5 + i * 0.5, 0, 0), [C.MINT, C.PINK, C.LEMON][i], {"s": 1.3, "tag": tag}, w.a)
	r.tube(d + Basis(Vector3.UP, w.a) * Vector3(-0.5, 0.45, 0), d + Basis(Vector3.UP, w.a) * Vector3(0.5, 0.6, 0), 0.015, Color(0.8, 0.95, 1.0, 0.6), "glass")
	r.claim(Vector3.ZERO, 0.8)
	r.cyl(Vector3.ZERO, 0.55, 0.6, C.LICORICE, "matte")
	r.solid_cyl(Vector3.ZERO, 0.55, 0.6)
	r.cyl(Vector3(0, 0.6, 0), 0.5, 0.03, C.CHOC)
	var mid = r.cp(Vector3(0, 0.66, 0))
	var bubs: Array = []
	for i in 4:
		bubs.append(T.dyn("sph", mid + Vector3(cos(i * 1.7) * 0.25, 0, sin(i * 1.7) * 0.25), Vector3.ONE * 0.12, C.CHOC.lightened(0.15), "candy", 30.0))
	var st = {"t": 0.0}
	T.anim(mid, 22.0, func(delta: float):
		st.t += delta
		for i in 4:
			var ph = fmod(st.t * (0.7 + 0.2 * i) + i * 0.4, 1.0)
			(bubs[i] as MeshInstance3D).scale = Vector3.ONE * (0.04 + 0.14 * ph)
			(bubs[i] as MeshInstance3D).position.y = mid.y + 0.02 * ph)
	for i in mini(2, r.walls.size()):
		var w2 = r.wall()
		for v in r.shelf(w2, 2, C.FROST):
			r.put(r.pick(["beaker", "beaker", "bottle"]), v, r.pick(C.BRIGHTS), {"prize": r.prize(0.08)}, w2.a)
	for v in r.spots(1, 0.5):
		r.glonk(v, r.rng.randf() * TAU, 24, "Dr. Ganache\nApplied Fudge", ["Do NOT mix the mint, the pink and the lemon. I mean it. Unless you are curious.", "Fudge is a liquid. Fudge is a solid. Fudge is a state of mind."])
	r.label("DAYS SINCE LAST INCIDENT: 0", r.rel(w, 0, 1.8, 0.05), w.a, 0.0024, Color(1, 0.9, 0.8), 8.0)
	T.on_tag(tag, func(_it, _wpos):
		if T.count(tag, 3):
			for i in 4:
				T.burst(mid + Vector3(0, 0.3, 0), C.CHOC, 24, 0.12, 4.5)
			T.snd("pop", mid, 6.0, 0.4, 80.0)
			T.say("Unstable fudge! The lab will need repainting. Days since last incident: still 0.")
			T.egg("h_choclab"))


## THE GOBSTOPPER: the candy vault. Three buttons, in the right order (the
## order is on a note in the Relay Hut on Peppermint Point).
func _t_vault(r: Room) -> void:
	r.floor_tiles(C.LICORICE, C.DCHOC)
	r.light(Color(1.0, 0.9, 0.6))
	var hx = r.rect.x + 0.27
	var z = -r.rect.y + 1.25
	b._wall(r.isl, r.p(Vector3(0, 0, z)), r.bs, hx * 2.0, r.h, 0.24, C.LICORICE.lightened(0.12), "matte", [[0.0, 1.1, 0.0, 1.5]])
	r.claim(Vector3(0, 0, z), 0.3)
	var g = T.gate(r.cp(Vector3(0, 0.75, z)), Vector3(1.1, 1.5, 0.2), r.bs, C.GOLD.darkened(0.15), r.bs * Vector3(1.15, 0, 0), "candy")
	T.dyn("torus", Vector3(0, 0, 0.11), Vector3(0.7, 0.7, 0.7), C.GOLD, "candy", 40.0, g.body).rotation.x = PI * 0.5
	T.dyn("cyl", Vector3(0, 0, 0.12), Vector3(0.2, 0.08, 0.2), C.LICORICE, "matte", 40.0, g.body).rotation.x = PI * 0.5
	r.walls = r.walls.filter(func(w): return w.z > z + 0.6)
	# The hoard behind it.
	for i in 12:
		var v = Vector3(-hx * 0.7 + (i % 6) * hx * 0.28, 0, z - 0.45 - (i / 6) * 0.35)
		r.put("gumball", v, C.GOLD, {"s": 1.6, "prize": r.prize(0.5)})
	r.put("rock", Vector3(0, 0, z - 0.85), C.GOLD, {"s": 1.6, "prize": r.prize(1.0)})
	r.sph(Vector3(0, r.h - 0.5, z - 0.6), 0.1, C.GOLD, "glow")
	# The buttons.
	var cols = [C.RED, C.MINT, C.LEMON, C.SKY]
	var names = ["cherry", "mint", "lemon", "blueberry"]
	var st = {"seq": []}
	for i in 4:
		var v = Vector3(-0.9 + i * 0.6, 0, z + 0.9)
		r.cyl(v, 0.14, 0.7, C.FROST)
		r.solid_cyl(v, 0.14, 0.7)
		r.claim(v, 0.3)
		r.k.dome(r.p(v + Vector3(0, 0.7, 0)), 0.18, 0.16, cols[i], true, "glow")
		var at = r.cp(v + Vector3(0, 0.8, 0))
		T.button(at, 0.22, func(_pt):
			if g.open:
				return
			st.seq.append(i)
			T.snd("tonk", at, -2.0, 1.2 + 0.25 * i, 40.0)
			if st.seq.size() < 3:
				return
			if st.seq == VAULT_CODE:
				T.open_gate(g, 2.0)
				T.snd("clatter", at, 2.0, 0.5, 60.0)
				T.say("Mint, lemon, cherry. The vault rolls open. It is full of chocolate money, which is the only kind they have.")
				T.egg("h_vault")
			else:
				T.snd("beep", at, 0.0, 0.5, 40.0)
				T.say("BZZT. Wrong order. (Somebody wrote the combination down. Somebody always does.)")
			st.seq = [])
		r.label(names[i], v + Vector3(0, 0.35, 0.16), 0.0, 0.0012, Color(0.3, 0.2, 0.2), 4.0)
	r.label("VAULT\n3 flavours, in order", Vector3(0, 1.85, z + 0.14), 0.0, 0.003, Color(1, 0.9, 0.5), 9.0)
	for i in mini(2, r.walls.size()):
		var w = r.wall()
		for v in r.shelf(w, 2, C.CHOC):
			r.put("gumball", v, r.pick(C.BRIGHTS), {"s": 2.2, "prize": r.prize(0.1)})       # gobstoppers


## TAFFY PULL: the taffy-pulling machine. Jam it.
func _t_taffy(r: Room) -> void:
	r.floor_tiles(C.PINK.lightened(0.3), C.FROST)
	r.light(Color(1.0, 0.8, 0.9))
	r.claim(Vector3.ZERO, 1.2)
	r.box(Vector3(0, 0.4, 0), Vector3(1.4, 0.8, 0.6), C.SKY.darkened(0.2))
	r.solid_box(Vector3(0, 0.4, 0), Vector3(1.4, 0.8, 0.6))
	r.box(Vector3(0, 1.3, -0.2), Vector3(0.2, 1.0, 0.2), C.SKY.darkened(0.2))
	r.solid_box(Vector3(0, 1.3, -0.2), Vector3(0.2, 1.0, 0.2))
	var hub = r.cp(Vector3(0, 1.45, 0.12))
	var arms: Array = []
	for s in [-1.0, 1.0]:
		var pv = T.pivot(hub + r.bs * Vector3(s * 0.28, 0, 0), r.face)
		T.dyn("box", Vector3(0, 0.2, 0), Vector3(0.07, 0.5, 0.07), C.FROST, "candy", 40.0, pv)
		T.dyn("sph", Vector3(0, 0.42, 0.05), Vector3.ONE * 0.14, C.RED, "candy", 40.0, pv)
		arms.append(pv)
	var taffy = T.dyn("box", hub, Vector3(0.1, 0.1, 0.1), C.PINK, "candy", 40.0)
	var st = {"t": 0.0, "jam": 0.0}
	T.button(hub + Vector3(0, 0.1, 0), 0.6, func(_pt):
		if st.jam > 0.0:
			return
		st.jam = 9.0
		T.snd("spark", hub, 2.0, 0.8, 60.0)
		T.snd("clatter", hub, 0.0, 0.6, 60.0)
		T.burst(hub, C.PINK, 20, 0.1, 3.0)
		T.say("JAM! You have jammed the taffy puller. Dr. Quarka would call that a result.")
		T.egg("h_taffy"))
	T.anim(hub, 28.0, func(delta: float):
		if st.jam > 0.0:
			st.jam -= delta
			arms[0].rotation.z += sin(st.jam * 40.0) * 0.02
			return
		st.t += delta * 2.4
		arms[0].rotation.z = st.t
		arms[1].rotation.z = -st.t + PI
		var a: Vector3 = arms[0].position + arms[0].basis * Vector3(0, 0.42, 0.05)
		var e: Vector3 = arms[1].position + arms[1].basis * Vector3(0, 0.42, 0.05)
		taffy.position = (a + e) * 0.5
		var l = maxf(a.distance_to(e), 0.05)
		taffy.basis = Kit.up_basis((e - a) / l).scaled_local(Vector3(0.14 / (1.0 + l * 2.0) + 0.03, l, 0.14 / (1.0 + l * 2.0) + 0.03)))
	for i in mini(2, r.walls.size()):
		var w = r.wall()
		for v in r.shelf(w, 2):
			r.put("wafer", v + Vector3(0, 0.06, 0), r.pick(C.PASTELS), {"half": Vector3(0.16, 0.05, 0.07), "prize": r.prize(0.08)}, w.a)
	for v in r.spots(2, 0.4):
		r.crate(v, 0.5, C.PINK.lightened(0.2), r.rng.randf())
	r.label("TAFFY PULLER\nkeep rotors clear", Vector3(0, 2.15, 0), 0.0, 0.0026, Color(1, 0.9, 0.95), 8.0, true)


## SHERBET LEMON: the dip tub. Fly through the powder.
func _t_sherbet(r: Room) -> void:
	r.floor_tiles(C.LEMON.lightened(0.3), C.FROST)
	r.light(Color(1.0, 1.0, 0.7))
	r.claim(Vector3.ZERO, 1.1)
	r.cyl(Vector3.ZERO, 0.9, 0.5, C.LEMON)
	r.solid_cyl(Vector3.ZERO, 0.9, 0.5)
	r.cyl(Vector3(0, 0.5, 0), 0.82, 0.04, C.FROST, "matte")
	r.tube(Vector3(0.3, 0.5, 0.1), Vector3(0.5, 1.3, 0.2), 0.05, C.RED)
	var at = r.cp(Vector3(0, 0.85, 0))
	T.zone(at, 0.6, func():
		T.burst(at, Color(1, 1, 0.9), 40, 0.12, 2.5)
		T.snd("pop", at, 0.0, 0.8, 40.0)
		T.say("Achoo. Sherbet in the rotors. You fizz for the rest of the day.")
		T.egg("h_sherbet"))
	for i in mini(3, r.walls.size()):
		var w = r.wall()
		for v in r.shelf(w, 2):
			r.put(r.pick(["gumdrop", "gumdrop", "bottle", "jar"]), v, r.pick([C.LEMON, C.LEMON, C.BRIGHTS[2], C.FROST]), {"s": 1.3, "prize": r.prize(0.08)}, w.a)
	for v in r.spots(3, 0.3):
		r.put("gumdrop", v, C.LEMON, {"s": 1.8, "prize": r.prize(0.15)})
	r.label("DIP TUB\none dip per customer", Vector3(0, 1.7, 0), 0.0, 0.0024, Color(0.5, 0.4, 0.1), 7.0, true)


## LIQUORICE ALLSORTS: the library. One book opens the passage to the
## reading nook behind the back wall (candy_build.gd builds the nook).
func _t_library(r: Room) -> void:
	r.rug(C.RED.darkened(0.45))
	r.light(Color(1.0, 0.85, 0.6), 1.0)
	var hole_x: float = r.extra.hole_x      # candy_build.gd: the hole in the back wall
	var zb = -r.rect.y
	var book_at = Vector3.INF
	var book_a = 0.0
	for w in r.walls:
		var slots = r.shelf(w, 3, C.LICORICE.lightened(0.1), 0.45)
		r.claim(r.rel(w, 0, 0, 0.3), 0.6)
		for j in slots.size():
			var v: Vector3 = slots[j]
			if book_at == Vector3.INF and j == slots.size() / 2:
				book_at = v
				book_a = w.a
				continue
			for q in 3:
				r.put("wafer", v + Basis(Vector3.UP, w.a) * Vector3(-0.12 + q * 0.12, 0.15, 0), r.pick(C.BRIGHTS).darkened(0.25),
					{"half": Vector3(0.045, 0.13 + 0.03 * ((q + j) % 2), 0.1), "prize": r.prize(0.015)}, w.a)
	r.walls = []
	r.box(book_at + Vector3(0, 0.17, 0.06), Vector3(0.1, 0.34, 0.2), C.RED, "candy", book_a)
	r.box(book_at + Vector3(0, 0.17, 0.165), Vector3(0.105, 0.08, 0.01), C.FROST, "candy", book_a)
	# The bookcase over the passage.
	var g = T.gate(r.cp(Vector3(hole_x, 0.9, zb + 0.14)), Vector3(1.1, 1.8, 0.26), r.bs, C.LICORICE.lightened(0.1), Vector3(0, -1.86, 0))
	for i in 9:
		T.dyn("box", Vector3(-0.4 + (i % 3) * 0.4, -0.55 + (i / 3) * 0.55, 0.11), Vector3(0.3, 0.36, 0.06), C.BRIGHTS[(i * 3) % 7].darkened(0.25), "matte", 30.0, g.body)
	var at = r.cp(book_at + Vector3(0, 0.17, 0.12))
	T.button(at, 0.2, func(_pt):
		if g.open:
			return
		T.open_gate(g, 1.8)
		T.snd("clatter", at, 0.0, 0.7, 50.0)
		T.say("The red book tips. Click. A bookcase sinks into the floor."))
	# The nook.
	var nook = Vector3(hole_x, 0, zb - 1.25)
	r.sph(nook + Vector3(0, 0.15, -0.2), Vector3(1.0, 0.3, 0.9), C.LILAC)
	r.cyl(nook + Vector3(0.6, 0, 0.3), 0.04, 1.1, C.GOLD)
	r.cone(nook + Vector3(0.6, 1.1, 0.3), 0.2, 0.25, C.LEMON, "glow")
	r.put("wafer", nook + Vector3(-0.5, 0.1, -0.5), C.MINT.darkened(0.3), {"half": Vector3(0.14, 0.05, 0.19), "prize": r.prize(1.0)}, 0.4)
	r.label("KALE: A COOKBOOK\n(banned)", nook + Vector3(-0.5, 0.45, -0.5), 0.0, 0.0014, Color(0.9, 1, 0.85), 4.0, true)
	T.egg_zone("h_library", r.cp(nook + Vector3(0, 0.9, 0)), 0.8)
	var t = r.table(Vector3(-r.rect.x * 0.3, 0, 0.2), 0.5, 0.6, C.CHOC)
	r.put("teacup", t, C.CHOC)
	r.put("wafer", t + Vector3(0.2, 0.05, 0.1), C.SKY.darkened(0.3), {"half": Vector3(0.12, 0.04, 0.16)}, 0.5)
	for v in r.spots(1, 0.5):
		r.glonk(v, r.rng.randf() * TAU, 25, "The Librarian\nShh", ["Shh.", "The red one is not for borrowing. Or touching. Or looking at.", "Shh!"])
	r.label("QUIET PLEASE\n(this means you, insect)", Vector3(0, minf(r.h - 0.4, 2.4), 0), 0.0, 0.0026, Color(1, 0.9, 0.8), 8.0, true)


## MINT CONDITION: collectibles in glass cases. One is the prize exhibit.
func _t_mint(r: Room) -> void:
	r.floor_tiles(C.MINT.lightened(0.3), C.FROST)
	r.light(Color(0.8, 1.0, 0.9), 1.5)
	var tag = "mintcase_" + r.key
	var places = [Vector3.ZERO]
	r.claim(Vector3.ZERO, 0.5)
	places.append_array(r.spots(4, 0.45))
	var names = ["MINT. CONDITION: MINT.", "A SPRINKLE\n(first edition)", "GUMBALL, UNCHEWED", "WRAPPER, 1 OWNER", "LOLLIPOP STICK\nsigned"]
	for i in places.size():
		var v: Vector3 = places[i]
		r.cyl(v, 0.24, 0.8, C.FROST)
		r.solid_cyl(v, 0.24, 0.8)
		match i:
			0: r.cyl(v + Vector3(0, 0.82, 0), 0.12, 0.05, C.FROST)
			1: r.box(v + Vector3(0, 0.85, 0), Vector3(0.04, 0.04, 0.16), C.BRIGHTS[0])
			2: r.sph(v + Vector3(0, 0.92, 0), 0.1, C.BRIGHTS[4])
			3: r.box(v + Vector3(0, 0.82, 0), Vector3(0.2, 0.01, 0.14), C.GOLD)
			_: r.tube(v + Vector3(-0.1, 0.83, 0), v + Vector3(0.1, 0.83, 0), 0.012, C.FROST)
		r.put("pane", v + Vector3(0, 1.03, 0), C.SKY.lightened(0.3), {"half": Vector3(0.21, 0.21, 0.42), "tag": tag if i == 0 else "", "prize": r.prize(0.0 if i == 0 else 0.3), "bump": 1.2})
		r.label(names[i], v + Vector3(0, 1.42, 0), 0.0, 0.0014, Color(0.2, 0.35, 0.3), 5.0, true)
	for i in mini(2, r.walls.size()):
		var w = r.wall()
		r.picture(w, 0.0, 1.4, r.pick(C.PASTELS), "LIMITED EDITION\n(of several million)")
	T.on_tag(tag, func(_it, _wpos):
		T.say("Condition: was mint. You break it, you bought it. You cannot afford it.")
		T.egg("h_mint"))


## BON BON VOYAGE: the travel agency. Spin the globe.
func _t_travel(r: Room) -> void:
	r.rug(C.SKY.darkened(0.2))
	r.light(Color(0.85, 0.95, 1.0))
	r.claim(Vector3.ZERO, 0.8)
	r.cyl(Vector3.ZERO, 0.3, 0.08, C.CHOC, "matte")
	r.cyl(Vector3.ZERO, 0.05, 0.7, C.GOLD)
	r.solid_cyl(Vector3.ZERO, 0.2, 0.7)
	var at = r.cp(Vector3(0, 1.15, 0))
	var globe = T.pivot(at)
	globe.rotation.z = 0.4
	T.dyn("sph", Vector3.ZERO, Vector3.ONE * 0.9, Color(0.25, 0.5, 0.95), "candy", 45.0, globe)
	for i in 7:
		var d = Vector3(cos(i * 2.4) * cos(i * 0.9), sin(i * 0.9) * 0.8, sin(i * 2.4) * cos(i * 0.9)).normalized()
		T.dyn("sph", d * 0.4, Vector3(0.3, 0.3, 0.3) * (0.6 + 0.1 * (i % 3)), Color(0.35, 0.8, 0.4), "matte", 30.0, globe)
	var st = {"w": 0.3}
	T.button(at, 0.5, func(_pt):
		st.w = 14.0
		T.snd("pop", at, -2.0, 1.2, 40.0)
		T.say("You spin the Earth. \"You are here,\" says the pin. \"Roughly. Do not tell the hive.\"")
		T.egg("h_travel"))
	T.anim(at, 28.0, func(delta: float):
		st.w = maxf(0.3, st.w * exp(-delta * 0.6))
		globe.rotate_object_local(Vector3.UP, st.w * delta))
	var posters = ["VISIT EARTH\nbring a coat", "THE HIVE\n3/10. no parking.", "COCOA FALLS\nswim at your own risk", "CLOUD NINE\nby geyser only"]
	var cols = [C.SKY, C.LILAC.darkened(0.3), C.CHOC.lightened(0.2), C.PINK]
	for i in mini(3, r.walls.size()):
		var w = r.wall()
		r.picture(w, 0.0, 1.4, cols[i], posters[i])
	for v in r.spots(4, 0.35):
		r.crate(v, r.rng.randf_range(0.35, 0.5), r.pick([C.RED.darkened(0.2), C.CHOC, C.SKY.darkened(0.3)]), r.rng.randf())      # suitcases
	var w = r.wall()
	var d = r.desk(w, 1.2)
	r.put("jar", d, C.SKY, {"prize": r.prize(0.3)})


## RELAY HUT: the radio room, and the note with the vault combination.
func _t_radio(r: Room) -> void:
	r.rug(C.SKY.darkened(0.35))
	r.light(Color(0.7, 0.9, 1.0), 1.0)
	var w = r.big_wall()
	var d = r.desk(w, 1.5, C.LICORICE.lightened(0.15))
	r.box(r.rel(w, 0, 1.15, 0.2), Vector3(1.4, 0.7, 0.3), C.LICORICE.lightened(0.1), "matte", w.a)
	r.solid_box(r.rel(w, 0, 1.15, 0.2), Vector3(1.4, 0.7, 0.3), w.a)
	for i in 10:
		r.sph(r.rel(w, -0.55 + (i % 5) * 0.27, 1.0 + (i / 5) * 0.25, 0.36), 0.035, C.BRIGHTS[(i * 3) % 7], "glow")
	r.k.cyl(r.p(r.rel(w, 0.45, 1.3, 0.36)), 0.11, 0.05, C.RED, true, "candy", r.yb(w.a) * Basis(Vector3.RIGHT, PI * 0.5))
	var at = r.cp(r.rel(w, 0.45, 1.3, 0.42))
	var stations = ["Glonk FM: all whale song, all the time.", "Hive Traffic Radio: \"...congestion at every landing pad, again...\"",
		"Static. Then, faintly: \"...is this thing on? Moop here. I am in the river.\"", "Earth radio. A human is very upset about a sports."]
	var st = {"i": 0}
	T.button(at, 0.22, func(_pt):
		T.snd("beep", at, -2.0, 0.8 + 0.2 * (st.i % 4), 40.0)
		T.say("You nudge the dial. " + stations[st.i % stations.size()])
		st.i += 1
		T.egg("h_radio"))
	# The note.
	var w2 = r.wall()
	r.box(r.rel(w2, 0, 1.3, 0.03), Vector3(0.5, 0.4, 0.02), C.LEMON, "matte", w2.a)
	r.label("VAULT (Gobstopper):\nmint, lemon, cherry\nDO NOT WRITE THIS DOWN", r.rel(w2, 0, 1.3, 0.05), w2.a, 0.0011, Color(0.2, 0.15, 0.1), 5.0)
	r.put("teacup", d + Basis(Vector3.UP, w.a) * Vector3(-0.5, 0, 0.1), C.CHOC)
	r.put("bottle", d + Basis(Vector3.UP, w.a) * Vector3(0.6, 0, 0.1), C.MINT, {"prize": r.prize(0.4)})
	for v in r.spots(1, 0.3):
		r.stool(v, C.RED)


## The observatory dome: the Department's model of the valley.
func _t_valley(r: Room) -> void:
	r.rug(C.MINT.darkened(0.4), r.R * 0.85)
	r.light(Color(0.9, 1.0, 0.9), 1.6)
	r.claim(Vector3.ZERO, 2.0)
	r.cyl(Vector3.ZERO, 0.25, 0.7, C.FROST)
	r.cyl(Vector3(0, 0.7, 0), 1.7, 0.1, C.COOKIE, "matte")
	r.solid_cyl(Vector3(0, 0.0, 0), 0.25, 0.7)
	r.solid_cyl(Vector3(0, 0.66, 0), 1.7, 0.14)
	var top = Vector3(0, 0.8, 0)
	r.cyl(top, 1.6, 0.03, Color(0.4, 0.75, 0.35), "matte")
	for i in 7:
		var a = i * 0.9 + 0.3
		var rr = 0.7 + 0.12 * (i % 4)
		r.sph(top + Vector3(cos(a) * rr, 0.02, sin(a) * rr), Vector3(0.5, 0.18 + 0.05 * (i % 3), 0.45), Color(0.3, 0.6, 0.3).lightened(0.05 * (i % 3)), "matte")
	for i in 6:
		r.box(top + Vector3(-0.9 + i * 0.32, 0.035, 0.35 * sin(i * 1.1)), Vector3(0.36, 0.01, 0.1), C.SKY, "candy", 0.5 * cos(i * 1.1))
	r.box(top + Vector3(-0.1, 0.07, -0.1), Vector3(0.08, 0.06, 0.1), C.CHOC, "matte")                    # the cabin
	r.k.prism(r.p(top + Vector3(-0.1, 0.12, -0.1)), Vector3(0.1, 0.05, 0.12), C.RED, true, "matte", r.bs)
	for i in 5:
		r.box(top + Vector3(0.45 + (i % 3) * 0.09, 0.06, 0.75 + (i / 3) * 0.1), Vector3(0.06, 0.07, 0.06), C.FROST, "matte")   # the town
	r.cyl(top + Vector3(0.6, 0.03, -0.5), 0.14, 0.012, C.LICORICE, "matte")                               # a hive shaft
	for i in 3:
		r.cone(top + Vector3(0.6 + cos(i * 2.1) * 0.2, 0.03, -0.5 + sin(i * 2.1) * 0.2), 0.02, 0.09, C.RED)
	r.tube(top + Vector3(-0.5, 1.6, 0.4), top + Vector3(-0.5, 0.75, 0.4), 0.006, C.LICORICE)
	r.cyl(top + Vector3(-0.5, 0.68, 0.4), 0.2, 0.05, C.LILAC.darkened(0.2))
	r.sph(top + Vector3(-0.5, 0.76, 0.4), Vector3(0.2, 0.12, 0.2), Color(0.6, 0.9, 1.0, 0.6), "glass")
	r.cone(top + Vector3(0.1, 0.03, 0.2), 0.012, 0.16, C.FROST)
	r.label("YOU ARE NOT HERE\n(you are 450 m above here)", top + Vector3(0.1, 0.42, 0.2), 0.0, 0.0012, Color(1, 1, 0.9), 5.0, true)
	r.label("THE VALLEY (1:2000)\nred pins: things we will not be invading", Vector3(0, 2.3, 0), 0.0, 0.003, Color(0.9, 1, 0.9), 9.0, true)
	T.egg_zone("h_valley", r.cp(top + Vector3(0, 0.6, 0)), 1.5, 0.6)
	# Filing.
	for i in mini(5, r.walls.size()):
		var w = r.wall()
		r.box(r.rel(w, 0, 0.75, 0.3), Vector3(0.8, 1.5, 0.5), C.SKY.darkened(0.3) if i % 2 == 0 else C.LILAC.darkened(0.3), "candy", w.a)
		r.solid_box(r.rel(w, 0, 0.75, 0.3), Vector3(0.8, 1.5, 0.5), w.a)
		for j in 3:
			r.box(r.rel(w, 0, 0.3 + j * 0.45, 0.56), Vector3(0.3, 0.05, 0.03), C.GOLD, "candy", w.a)
		r.put("wafer", r.rel(w, 0.1, 1.56, 0.3), C.FROST, {"half": Vector3(0.16, 0.05, 0.22), "prize": r.prize(0.15)}, w.a + 0.2)
	for v in r.spots(3, 0.35):
		r.put("wafer", v + Vector3(0, 0.12, 0), C.FROST, {"half": Vector3(0.17, 0.12, 0.23), "prize": r.prize(0.1)}, r.rng.randf())
	for v in r.spots(1, 0.5):
		r.glonk(v, r.rng.randf() * TAU, 26, "Archivist Tab\nFiling (all of it)", ["Welcome to the Department of Other People's Invasions. Touch nothing. Especially the mothership.",
			"We have a file on you. It is one page. The page says 'loud'."])


## The Grand Gateau, first floor: the gummy bears' tea party.
func _t_teaparty(r: Room) -> void:
	r.rug(C.PINK.lightened(0.2))
	r.light(Color(1.0, 0.85, 0.9))
	var t = r.table(Vector3.ZERO, 1.1, 0.6, C.FROST)
	r.claim(Vector3.ZERO, 2.3)
	r.sph(t + Vector3(0, 0.2, 0), Vector3(0.4, 0.36, 0.4), C.LILAC)
	r.tube(t + Vector3(0.15, 0.2, 0), t + Vector3(0.36, 0.34, 0), 0.03, C.LILAC)
	r.cyl(t + Vector3(0, 0.38, 0), 0.07, 0.06, C.GOLD)
	var seat = Vector3.ZERO
	for i in 6:
		var a = TAU * i / 6.0
		var v = Room.dir(a) * 1.75
		r.stool(v, C.PASTELS[i])
		if i == 0:
			seat = v
			r.label("RESERVED:\nINSECT, LOUD", v + Vector3(0, 0.75, 0), 0.0, 0.0016, Color(1, 1, 0.9), 6.0, true)
		else:
			r.put("bear", v + Vector3(0, 0.44, 0), C.BRIGHTS[i], {"s": 1.0, "prize": r.prize(0.2)}, a + PI)
		r.put("teacup", t + Room.dir(a) * 0.8, C.CHOC)
	for i in 3:
		r.put("cupcake", t + Room.dir(i * 2.1 + 0.5) * 0.45, C.PASTELS[i * 2], {"s": 0.8, "prize": r.prize(0.2)})
	for i in mini(2, r.walls.size()):
		var w = r.wall()
		for v in r.shelf(w, 2, C.FROST):
			r.put(r.pick(["teacup", "jar", "cupcake"]), v, r.pick(C.PASTELS), {"prize": r.prize(0.1)}, w.a)
	var at = r.cp(seat + Vector3(0, 0.8, 0))
	var sit = func():
		T.say("You take your seat. The gummy bears raise their cups. \"To the insect!\"")
		T.snd("pop", at, 0.0, 1.4, 40.0)
		T.egg("h_teaparty")
	T.zone(at, 0.6, sit, 1.2)


## The Grand Gateau, top floor: the mayor's office.
func _t_mayor(r: Room) -> void:
	r.rug(C.RED.darkened(0.2))
	r.light(Color(1.0, 0.9, 0.8))
	var w = r.big_wall()
	var d = r.rel(w, 0, 0, 1.2)
	r.box(d + Vector3(0, 0.4, 0), Vector3(1.5, 0.8, 0.7), C.CHOC, "matte", w.a)
	r.solid_box(d + Vector3(0, 0.4, 0), Vector3(1.5, 0.8, 0.7), w.a)
	r.claim(d, 1.0)
	r.box(r.rel(w, 0, 0.6, 0.45), Vector3(0.6, 1.2, 0.12), C.RED.darkened(0.3), "candy", w.a)
	r.picture(w, 0.0, 1.9, C.FROST, "OUR MAYOR\n(the cherry, upstairs)")
	r.sph(r.rel(w, 0, 1.9, 0.09), Vector3(0.22, 0.22, 0.03), C.RED, "candy", w.a)
	var top = d + Vector3(0, 0.8, 0)
	r.box(top + Basis(Vector3.UP, w.a) * Vector3(0.45, 0.05, 0), Vector3(0.26, 0.1, 0.18), C.RED, "candy", w.a)
	r.tube(top + Basis(Vector3.UP, w.a) * Vector3(0.34, 0.13, 0), top + Basis(Vector3.UP, w.a) * Vector3(0.56, 0.13, 0), 0.03, C.RED)
	r.put("jar", top + Basis(Vector3.UP, w.a) * Vector3(-0.5, 0, 0), C.RED, {"prize": r.prize(0.5)}, w.a)
	r.cyl(r.rel(w, 1.0, 0, 0.3), 0.03, 1.8, C.GOLD)
	r.box(r.rel(w, 1.22, 1.55, 0.3), Vector3(0.44, 0.3, 0.02), C.PINK, "candy", w.a)
	var at = r.cp(top + Basis(Vector3.UP, w.a) * Vector3(0.45, 0.14, 0))
	var lines = ["The red phone rings out. A recording: \"The mayor is out.\"", "\"The mayor is the cherry on the roof. Please do not pop the mayor.\"",
		"\"If you have popped the mayor, a new mayor will be along in four minutes.\""]
	var st = {"i": 0}
	T.button(at, 0.25, func(_pt):
		T.snd("beep", at, -2.0, 1.6, 40.0)
		T.say(lines[st.i % lines.size()])
		st.i += 1
		T.egg("h_mayor"))
	for v in r.spots(2, 0.3):
		r.stool(v, C.GOLD)


## THE SWEET SPOT: Glorp's stockroom, and the display model.
func _t_stockroom(r: Room) -> void:
	r.floor_tiles(C.WAFER, C.WAFER.darkened(0.1))
	r.light(Color(1.0, 0.9, 0.75), 1.5)
	r.claim(Vector3.ZERO, 0.8)
	r.cyl(Vector3.ZERO, 0.4, 0.5, C.FROST)
	r.solid_cyl(Vector3.ZERO, 0.4, 0.5)
	var at = r.cp(Vector3(0, 1.0, 0))
	var model = T.pivot(at)
	T.dyn("box", Vector3.ZERO, Vector3(0.3, 0.12, 0.36), C.PINK, "candy", 45.0, model)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			T.dyn("torus", Vector3(sx * 0.24, 0.02, sz * 0.24), Vector3(0.34, 0.5, 0.34), C.FROST, "candy", 35.0, model)
	r.label("DISPLAY MODEL\nno licking", Vector3(0, 0.3, 0.42), 0.0, 0.002, Color(0.6, 0.2, 0.3), 6.0)
	var st = {"w": 0.6, "n": 0}
	T.button(at, 0.4, func(_pt):
		st.w = 16.0
		st.n += 1
		T.snd("tonk", at, -4.0, 1.7, 40.0)
		T.say("You bumped the display model. That counts as licking. Glorp saw." if st.n == 1 else "Glorp adds another line to your tab.")
		T.egg("h_stockroom"))
	T.anim(at, 30.0, func(delta: float):
		st.w = maxf(0.6, st.w * exp(-delta * 0.8))
		model.rotate_y(st.w * delta))
	for i in mini(4, r.walls.size()):
		var w = r.wall()
		if i % 2 == 0:
			for v in r.shelf(w, 3, C.WAFER, 0.5):
				r.put(r.pick(["bottle", "jar", "rock", "gumball"]), v, r.pick(C.BRIGHTS), {"prize": r.prize(0.08)}, w.a)
		else:
			var d = r.desk(w, 1.6)
			r.box(d + Vector3(0, 0.05, 0), Vector3(0.22, 0.08, 0.26), C.MINT, "candy", w.a + 0.4)
			r.k.torus(r.p(d + Vector3(0.3, 0.03, 0.1)), 0.09, C.FROST, true)
			r.put("jar", d + Basis(Vector3.UP, w.a) * Vector3(-0.5, 0, 0), C.BRIGHTS[1], {"prize": r.prize(0.3)})
	for v in r.spots(6, 0.45):
		var s = r.rng.randf_range(0.45, 0.7)
		r.crate(v, s, r.pick([C.WAFER, C.COOKIE, C.PEACH]), r.rng.randf())
		if r.rng.randf() < 0.4:
			r.crate(v + Vector3(0, s, 0), s * 0.7, C.WAFER.darkened(0.1), r.rng.randf())
	r.label("STOCK ROOM\nstaff only (the staff is Glorp)", Vector3(0, minf(r.h - 0.6, 3.0), -r.rect.y + 0.3), 0.0, 0.004, Color(1, 0.95, 0.8), 10.0)
