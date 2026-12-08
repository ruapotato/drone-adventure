extends RefCounted
## The Candy City's one-off finds: a hundred-odd hand-made things to bump,
## ring, ride, herd, enter or stumble on, each one a find of its own
## (candy_data.gd EGGS; candy_eggs.gd counts, pays and saves them).
##
##   finds_toys.gd    contraptions that react to the drone
##   finds_places.gd  hidden places: under islands, inside hollow props,
##                    behind walls that only break at speed, secret crumbs
##   finds_folk.gd    Glonk one-offs, the runaway gummy bears, the misfiled
##                    Earth samples
##   finds_hard.gd    conditional and chained ones (night, cloak, clues,
##                    chases, waits) and the Hint Desk
##   finds_tools.gd   ones for the drone's tools: things to carry with the
##                    grabber claw (candy_carry.gd), to paint and to shock
##                    (candy_react.gd)
## This file is what they share: where each one goes (PLAN), a free spot
## on a crowded deck (spot), Glonks that do not stand in props (glonk),
## hollow shapes whose openings are real (drum, pipe), fly-through rings
## and landing spots (ring, perch), and the test recipes (rec).
##
## Everything is built AFTER an island's own content (candy_build.gd
## finds_step, one find a frame) with its own rng: the city seed, and so
## every prize-candy id, is untouched. Static pieces go into the island's
## kit and breakables (no extra draw calls); moving pieces are candy_toys.gd
## dyn()s with short visibility ranges.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const C = preload("res://features/candy_city/candy_palette.gd")
const ToysF = preload("res://features/candy_city/finds_toys.gd")
const PlacesF = preload("res://features/candy_city/finds_places.gd")
const FolkF = preload("res://features/candy_city/finds_folk.gd")
const HardF = preload("res://features/candy_city/finds_hard.gd")
const ToolsF = preload("res://features/candy_city/finds_tools.gd")
const Gumdrop = preload("res://features/candy_city/gumdrop.gd")
const React = preload("res://features/candy_city/candy_react.gd")
const Carry = preload("res://features/candy_city/candy_carry.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")

var b                    # candy_build.gd
var T                    # candy_toys.gd
var city
var rng := RandomNumberGenerator.new()
var toys
var places
var folk
var hard
var tools
var building := ""       # the find being built (build stats)
## Shared between finds (chains): whatever one find wants another to see.
var shared := {}

## Tests. recipes: id -> steps for a drone to trigger the find:
##   ["at", city pos, frames]  hold the drone there
##   ["fly", a, b, speed]      fly it from a to b (city space)
##   ["free", pos, vel, frames] put it there with that velocity and let go
##   ["track", fn, frames]     keep it at fn() until the find is found
##   ["clear", a, b]           a small body must fit from a to b (an opening)
##   ["carry", body, to]       grab `body` with the claw, let go at `to`
##   ["night", bool] ["cloak", bool] ["need", id] ["wait", frames] ["do", fn(drone)]
var recipes := {}
var moved: Array = []    # [find, island, wanted, got] where spot() had to move something
var places_at := {}      # id -> city position (hints, tests)
var _busy := {}          # island id -> [[Vector2, radius]...] of its breakables


func _init(builder, p_toys) -> void:
	b = builder
	T = p_toys
	city = builder.city
	rng.seed = 0xF1D5
	toys = ToysF.new(self)
	places = PlacesF.new(self)
	folk = FolkF.new(self)
	hard = HardF.new(self)
	tools = ToolsF.new(self)


static func dir(a: float) -> Vector3:
	return Vector3(sin(a), 0, cos(a))


# =====================================================================================
# Where everything goes. One entry = one frame of building.
# =====================================================================================

func jobs(isl: Dictionary) -> Array:
	var out: Array = []
	var list: Array = []
	match isl.id:
		"plaza":
			_keep(isl, [[Vector3(0, 0, -1.1), 3.4], [Vector3(0, 0, 5.5), 3.2], [Vector3(10, 0, -6), 1.2]])
			list = [
				["t_cannon", toys.cannon.bind(isl, Vector3(13.5, 0, 2.5), -1.9)],
				["t_gumball_rattle", toys.big_machine.bind(isl, Vector3(-13, 0, -4.5))],
				["t_candles", toys.candles.bind(isl, Vector3(4.5, 0, -12.5))],
				["t_turnstile", toys.turnstile.bind(isl, Vector3(-3.5, 0, 12.5), 0.3)],
				["t_stamp", toys.stamp.bind(isl, Vector3(2.5, 0, 14.5), 0, "A")],
				["g_queue", folk.queue.bind(isl, Vector3(9.5, 0, 13.0), 2.4)],
				["g_sweeper", folk.sweeper.bind(isl, Vector3(-7.5, 0, 3.0), 1.2)],
				["g_cloud_measure", folk.cloud_measure.bind(isl, Vector3(14.0, 0, -11.5), 2.2)],
				["x_hints", hard.hint_desk.bind(isl, Vector3(5.5, 0, 9.5), PI)],
				["x_sleepwalker", hard.sleepwalker.bind(isl, Vector3(0, 0, 0), 8.5)],
				["es_1", folk.sample.bind(isl, "es_1", Vector3(-15.5, 0, 5.5))],
			]
		"river":
			_keep(isl, [[Vector3(-6, 0, -10), 3.2], [Vector3(3, 0, -12.5), 3.6], [Vector3(12, 0, -18), 3.4], [Vector3(20, 0, -20), 4.0]])
			list = [
				["t_maze", toys.maze.bind(isl, Vector3(12.5, 0, -5.0), 0.25)],
				["t_sheep", toys.sheep.bind(isl, Vector3(-17.5, 0, -1.0))],
				["t_poprocks", toys.poprocks.bind(isl, Vector3(-3.5, 0, -19.5))],
				["t_limbo", toys.limbo.bind(isl, Vector3(-8.0, 0, 3.0), 1.0)],
				["p_wafer_tube", places.wafer_tube.bind(isl, Vector3(-26, 0, -9.5), 0.5)],
				["p_pump_room", places.pump_room.bind(isl, Vector3(-14, 0, -12))],
				["p_falls_hide", places.falls_hide.bind(isl)],
				["g_fisher", folk.fisher.bind(isl, 1.25)],
				["g_union", folk.union.bind(isl, Vector3(17.5, 0, 12.5), -2.2)],
				["bear_1", folk.bear.bind(isl, "bear_1", Vector3(-14, 5.5, -12) + dir(2.2) * 1.2, 2.2, "sunbathing in the top bowl of the fountain")],
			]
		"market":
			list = [
				["t_fondue", toys.fondue.bind(isl, Vector3(-7.0, 0, 2.0))],
				["t_hammer", toys.hammer.bind(isl, Vector3(9.5, 0, 12.5))],
				["t_whack", toys.whack.bind(isl, Vector3(-3.5, 0, -15.0))],
				["t_typewriter", toys.typewriter.bind(isl, Vector3(-1.5, 0, 11.0), 0.6)],
				["t_slots", toys.slots.bind(isl, Vector3(16.0, 0, 8.5), -1.3)],
				["t_stamp_b", toys.stamp.bind(isl, Vector3(8.5, 0, -8.5), 1, "B")],
				["p_cellar", places.cellar.bind(isl)],
				["g_complaint", folk.complaint.bind(isl, Vector3(-11.5, 0, -1.5), 1.2)],
				["g_translator", folk.translator.bind(isl, Vector3(1.5, 0, 16.5), 2.9)],
				["x_runaway", hard.runaway.bind(isl)],
				["x_club", hard.club.bind(isl, Vector3(-17.5, 0, -8.0), 1.0)],
				["es_2", folk.sample.bind(isl, "es_2", Vector3(15.5, 0, -5.5))],
				["bear_2", folk.bear.bind(isl, "bear_2", Vector3(13, 2.85, -17.8), 0.0, "guarding the bank from the roof")],
			]
		"mast":
			list = [
				["t_choir", toys.choir.bind(isl, Vector3(-1.5, 0, -10.5), 0.1)],
				["t_hourglass", toys.hourglass.bind(isl, Vector3(10.5, 0, -0.5), false)],
				["g_painter", folk.painter.bind(isl, Vector3(-11.5, 0, 4.5), -1.2)],
				["g_spotter", folk.spotter.bind(isl, Vector3(1.5, 0, 11.5), 0.2)],
				["x_dive", hard.high_dive.bind(isl)],
				["bear_3", folk.bear.bind(isl, "bear_3", Vector3(-8 - 2.2, 26.75, -4), 1.6, "at the very top of the candy-cane mast")],
			]
		"heights":
			list = [
				["t_harp", toys.harp.bind(isl, Vector3(-10.5, 0, 2.5), 1.3)],
				["t_carousel", toys.carousel.bind(isl, Vector3(10.5, 0, 3.0))],
				["t_gobstopper", toys.gobstopper.bind(isl, Vector3(2.5, 0, 12.0))],
				["t_balloon", toys.balloon.bind(isl, Vector3(13.0, 0, -5.5))],
				["t_jackbox", toys.jackbox.bind(isl, Vector3(-4.5, 0, -11.5), 0.4)],
				["p_teapot", places.teapot.bind(isl, Vector3(-13.0, 0, -6.0), 2.0)],
				["p_allotment", places.allotment.bind(isl)],
				["g_statue", folk.statue.bind(isl, Vector3(4.5, 0, -12.5), 0.3)],
				["g_inventor", folk.inventor.bind(isl, 3.75)],
				["g_tourist", folk.tourist.bind(isl, Vector3(-2.5, 0, 12.5), 2.6)],
				["x_bus", hard.bus_stop.bind(isl, Vector3(12.5, 0, 9.0), 0.9)],
				["es_3", folk.sample.bind(isl, "es_3", Vector3(0, 12.9, 0) + dir(4.0) * 2.4)],
			]
		"lab":
			list = [
				["t_catapult", toys.catapult.bind(isl, Vector3(13.5, 0, 6.5), 2.6)],
				["t_scale", toys.scale.bind(isl, Vector3(-9.5, 0, 9.5))],
				["t_photo", toys.photo_booth.bind(isl, Vector3(-13.5, 0, 2.0), 1.7)],
				["t_stamp_c", toys.stamp.bind(isl, Vector3(7.5, 0, 14.0), 2, "C")],
				["p_archive", places.archive.bind(isl, Vector3(9.5, 0, -6.5), -0.9)],
				["p_listening", places.listening_post.bind(isl)],
				["g_class", folk.school.bind(isl, Vector3(-3.5, 0, 13.5), PI)],
				["x_trolley", hard.trolley.bind(isl, Vector3(4.0, 0, 5.5))],
				["es_4", folk.sample.bind(isl, "es_4", Vector3(13.5, 0, -8.5))],
				["bear_4", folk.bear.bind(isl, "bear_4", Vector3(-4, 6.4, -2), 0.9, "on top of the observatory dome, observing")],
			]
		"speedway":
			list = [
				["t_fireworks", toys.fireworks.bind(isl, Vector3(-5.5, 0, 8.5))],
				["p_pit", places.pit_garage.bind(isl)],
				["g_counter", folk.counter.bind(isl, Vector3(8.5, 0, 6.5), -2.0)],
				["es_5", folk.sample.bind(isl, "es_5", Vector3(-2.5, 0, -2.0))],
			]
		"graveyard":
			_keep(isl, [[Vector3(-1.4, 0, 9.8), 0.5], [Vector3(1.4, 0, 9.8), 0.5], [Vector3(0, 0, 3.0), 1.6]])
			list = [
				["t_pinata", toys.pinata.bind(isl, Vector3(6.0, 0, 1.0))],
				["p_catacomb", places.catacomb.bind(isl)],
				["g_lost", folk.lost.bind(isl, Vector3(-6.0, 0, 2.0), 1.9)],
				["bear_5", folk.bear.bind(isl, "bear_5", Vector3(0, 3.0, 0), 0.0, "sitting on the crypt roof, not scared at all")],
			]
		"fizz":
			list = [
				["t_well", toys.well.bind(isl, Vector3(-4.8, 0, 2.0))],
				["g_yoga", folk.yoga.bind(isl, Vector3(3.8, 0, 3.8), -2.3)],
			]
		"picnic":
			_keep(isl, [[Vector3(0, 0, 0), 2.0], [Vector3(-1.2, 0, 1.0), 0.8]])
			list = [
				["g_tea", folk.tea_for_one.bind(isl, Vector3(-2.5, 0, 2.4), 2.4)],
				["t_claw", toys.claw.bind(isl, Vector3(1.0, 0, 3.3))],
			]
		"jaw":
			_keep(isl, [[Vector3.ZERO, 2.7], [Vector3(0, 0, 4.1), 1.8]])
			list = [
				["g_bubble_herd", folk.bubble_herd.bind(isl, Vector3(-2.2, 0, -4.6), 0.4)],
				["t_hourglass_b", toys.hourglass.bind(isl, Vector3(4.6, 0, -2.2), true)],
				["p_honeycomb", places.honeycomb.bind(isl)],
				["x_jaw_core", hard.jaw_core.bind(isl)],
			]
		"nap":
			list = [
				["bear_6", folk.bear.bind(isl, "bear_6", Vector3(2.6, 0.0, 2.2), -2.0, "on Cloud Nine, keeping the intern company")],
			]
		"sky":
			list = [
				["t_volcano", toys.volcano.bind(isl, Vector3(-108, -8, 76))],
				["t_dominoes", toys.dominoes.bind(isl, Vector3(-108, -8, 76))],
				["t_bowling", toys.bowling.bind(isl, Vector3(28, -12, -104))],
				["t_football", toys.football.bind(isl, Vector3(74, -6, -92))],
				["p_crawlspace", places.pavlova.bind(isl, Vector3(88, -4, -30))],
				["p_jam_donut", places.jam_donut.bind(isl, Vector3(-46, 20, -16))],
				["p_hollow_lolli", places.hollow_lolli.bind(isl, Vector3(-150, 14, 46))],
				["p_cloud_ten", places.cloud_ten.bind(isl, Vector3(98, 34, 48))],
				["p_thin_mint", places.thin_mint.bind(isl, Vector3(-198, 6, 36))],
				["p_moon_back", places.moon_back.bind(isl)],
				["p_luggage", places.luggage.bind(isl, Vector3(-236, -24, -38))],
				["p_snowglobe", places.snowglobe.bind(isl, Vector3(-34, 14, -116))],
				["p_hammock", places.hammock.bind(isl)],
				["p_weather_office", places.weather_office.bind(isl)],
				["x_knock", hard.speakeasy.bind(isl, Vector3(-104, -32, -94))],
				["x_quiet", hard.quiet_zone.bind(isl, Vector3(34, -14, -22))],
				["x_chains", hard.chains.bind(isl)],
				["bear_7", folk.bear.bind(isl, "bear_7", D.EGGS.moon.pos + Vector3(-2.2, 12.0, -3.6), 0.0, "on top of the cookie moon, planting a flag")],
				["es_6", folk.sample.bind(isl, "es_6", D.EGGS.donut.pos + Vector3(0, 2.55, 0))],
				["tools", tools.build.bind(isl)],
			]
	for e in list:
		out.append(_run.bind(e[0], e[1]))
	return out


func _run(name: String, fn: Callable) -> void:
	building = name
	fn.call()


## Circles of deck that hold something the builder never claimed.
func _keep(isl: Dictionary, list: Array) -> void:
	for c in list:
		b._claim(isl, c[0], c[1])


# =====================================================================================
# Helpers
# =====================================================================================

func rec(id: String, steps: Array) -> void:
	recipes[id] = steps


## True if a circle of deck (island space) is clear of claims, breakables,
## bridge heads and the rim.
func open_deck(isl: Dictionary, p: Vector3, r: float) -> bool:
	var flat = Vector2(p.x, p.z)
	if float(isl.r) > 0.0:
		if flat.length() + r > float(isl.r) - 1.3:
			return false
		if flat.length() > float(isl.r) - 6.0 and b._gap(isl, atan2(p.x, p.z), 3.2 / maxf(flat.length(), 1.0)):
			return false
	if not b._free(isl, p, r):
		return false
	if not _busy.has(isl.id):
		var list: Array = []
		for it in isl.brk.items:
			var o: Vector3 = (it.xf as Transform3D).origin
			if absf(o.y) < 2.5:
				list.append([Vector2(o.x, o.z), maxf(it.half.x, it.half.z)])
		_busy[isl.id] = list
	for e in _busy[isl.id]:
		if flat.distance_to(e[0]) < r + e[1]:
			return false
	return true


## The free spot nearest `want` for something of radius r, claimed. Things
## are placed by hand, but a deck's gardens are dealt by the city seed: this
## is what keeps a find out of a lollipop.
func spot(isl: Dictionary, want: Vector3, r: float) -> Vector3:
	var best = Vector3(want.x, 0, want.z)
	if not open_deck(isl, best, r):
		var ok = false
		for ring in range(1, 36):
			var rr = ring * 0.5
			var n = maxi(8, int(TAU * rr / 0.6))
			for i in n:
				var q = Vector3(want.x, 0, want.z) + dir(TAU * i / n + ring) * rr
				if open_deck(isl, q, r):
					best = q
					ok = true
					break
			if ok:
				break
		moved.append([building, isl.id, want, best, ok])
	b._claim(isl, best, r)
	return best


func tag(isl: Dictionary, text: String, p: Vector3, see := 22.0, px := 0.0035, col := Color(1, 0.96, 0.86)) -> Label3D:
	return b._label(isl, text, p, 0.0, px, col, see, true)


## A flat sign facing `yaw`.
func plate(isl: Dictionary, text: String, p: Vector3, yaw: float, see := 14.0, px := 0.0026, col := Color(1, 0.96, 0.86)) -> Label3D:
	return b._label(isl, text, p, yaw, px, col, see, false)


## A Glonk (island space), solid, with a name tag.
func glonk(isl: Dictionary, at: Vector3, yaw: float, seed_v: int, name := "", see := 42.0, size := 1.0, crowd := false) -> Node3D:
	var g = Node3D.new()
	g.set_script(Gumdrop)
	g.seed = seed_v
	g.see = see
	g.simple = crowd
	g.position = at
	g.rotation.y = yaw
	isl.root.add_child(g)
	g.look_range = 9.0
	g.greet_range = 5.0
	if size != 1.0:
		g.scale = Vector3.ONE * size
	isl.kit.col_cyl(at, 0.3 * size, 1.1 * size)
	if name != "":
		b._label(isl, name, at + Vector3(0, 1.8 * size + 0.05, 0), 0.0, 0.003, Color.WHITE, 11.0, true)
	return g


## The Glonk speaks when the drone comes close: the first time is the find,
## after that its lines in turn.
func chat(isl: Dictionary, g, at: Vector3, who: String, lines: Array, id := "", r := 2.6) -> void:
	var st = {"i": 0}
	var c: Vector3 = isl.c + at + Vector3(0, 0.9, 0)
	T.zone(c, r, func():
		if g != null:
			g.talk_for(3.0)
		if id != "" and city.eggs != null and not city.eggs.found(id):
			T.egg(id)
			return
		T.say("%s: \"%s\"" % [who, lines[st.i % lines.size()]])
		st.i += 1)
	if id != "":
		places_at[id] = c
		rec(id, [["at", c + Vector3(0.9, 0.3, 0.9), 40]])


## A find for flying into a place (city space).
func place(id: String, c: Vector3, r: float, hold := 0.0) -> void:
	T.egg_zone(id, c, r, hold)
	places_at[id] = c
	rec(id, [["at", c, int(hold * 60.0) + 40]])


## fn() when the drone crosses the disc (c, normal n, radius r), city space.
## fn gets the signed direction (+1 along n) and the drone's speed.
func ring(c: Vector3, n: Vector3, r: float, fn: Callable, near := 10.0) -> void:
	var st = {"cd": 0.0}
	T.phys(c, r + near, func(p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var s0 = (p0 - c).dot(n)
		var s1 = (p1 - c).dot(n)
		if s0 * s1 > 0.0 or s0 == s1 or st.cd > 0.0:
			return
		if p0.lerp(p1, s0 / (s0 - s1)).distance_to(c) > r:
			return
		st.cd = 0.4
		fn.call(1.0 if s1 > s0 else -1.0, p0.distance_to(p1) / maxf(delta, 0.001)))


## fn() once the drone has sat within r of p (city space), slower than
## `still`, for `secs`. tick(t) (optional) hears the progress 0..1.
func perch(p: Vector3, r: float, secs: float, fn: Callable, still := 0.7, tick := Callable()) -> Dictionary:
	var st = {"t": 0.0, "done": false}
	T.phys(p, r + 8.0, func(_p0: Vector3, p1: Vector3, delta: float):
		if p1.distance_to(p) < r and city.drone.linear_velocity.length() < still and not city.drone.dead:
			st.t += delta
			if tick.is_valid():
				tick.call(minf(st.t / secs, 1.0))
			if not st.done and st.t >= secs:
				st.done = true
				fn.call()
		elif st.t > 0.0:
			st.t = 0.0
			st.done = false
			if tick.is_valid():
				tick.call(0.0))
	return st


## A hollow drum: `seg` wall slabs round `base` (axis bs.y), with a floor
## and a lid. skip: slab indices left open (slab i faces dir(TAU * i / seg)
## in the drum's own space). Visual and collision are the same pieces.
func drum(k: Kit, base: Vector3, r: float, h: float, col: Color, seg := 10, skip := [], th := 0.14, surf := "candy", lid := true, floor := true, bs := Basis(), detail := false) -> void:
	var w = 2.0 * r * tan(PI / seg) + 0.04
	for i in seg:
		if i in skip:
			continue
		var a = TAU * i / seg
		var wb = bs * Kit.yaw(a)
		var c = base + bs * (dir(a) * (r - th * 0.5)) + bs.y * (h * 0.5)
		k.box(c, Vector3(w, h, th), col, detail, surf, wb)
		k.col_box(c, Vector3(w, h, th), wb)
	for e in [[floor, 0.0], [lid, h]]:
		if e[0]:
			k.cyl(base + bs.y * (e[1] - th * 0.5), r, th, col, detail, surf, bs)
			k.col_cyl(base + bs.y * (e[1] - th * 0.5), r, th, bs)


## A hollow tube from p0 to p1, open at both ends.
func pipe(k: Kit, p0: Vector3, p1: Vector3, r: float, col: Color, seg := 8, th := 0.1, surf := "candy", col2 = null) -> void:
	var d = p1 - p0
	var bs = Kit.up_basis(d.normalized())
	var l = d.length()
	var w = 2.0 * r * tan(PI / seg) + 0.03
	for i in seg:
		var a = TAU * i / seg
		var wb = bs * Kit.yaw(a)
		var c = p0 + bs * (dir(a) * (r - th * 0.5)) + bs.y * (l * 0.5)
		k.box(c, Vector3(w, l, th), col if (col2 == null or i % 2 == 0) else col2, false, surf, wb)
		k.col_box(c, Vector3(w, l, th), wb)


## A crumb: a small floating cookie with its own deck (sky kit, city
## space). Returns the middle of its top.
func crumb(isl: Dictionary, c: Vector3, r: float, col: Color, name := "") -> Vector3:
	var k: Kit = isl.kit
	k.disc(c + Vector3(0, -0.2, 0), r, 0.2, col, false, "frost")
	k.disc(c + Vector3(0, -1.2, 0), r * 1.02, 1.0, C.COOKIE, false, "matte")
	k.col_cyl(c + Vector3(0, -1.2, 0), r, 1.2)
	for i in 3:
		var rr = r * (0.72 - 0.22 * i)
		k.disc(c + Vector3(0, -1.2 - (i + 1) * r * 0.22, 0), rr, r * 0.22, C.WAFER if i % 2 == 0 else C.COOKIE.darkened(0.1), false, "matte")
		k.col_cyl(c + Vector3(0, -1.2 - (i + 1) * r * 0.22, 0), rr, r * 0.22)
	for i in int(r * 1.6):
		var a = TAU * i / int(r * 1.6) + rng.randf() * 0.2
		var l = rng.randf_range(0.5, 1.5)
		k.sph(c + dir(a) * (r + 0.04) + Vector3(0, -0.15 - l * 0.4, 0), Vector3(1.0, l, 0.7), col, true, "candy", Kit.yaw(a))
	if name != "":
		tag(isl, name, c + Vector3(0, 3.4, 0), 70.0, 0.007)
	return c


func lamp(isl: Dictionary, p: Vector3, col: Color, reach := 5.0, energy := 1.4) -> OmniLight3D:
	var l = OmniLight3D.new()
	l.light_color = col
	l.omni_range = reach
	l.light_energy = energy
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 34.0
	l.distance_fade_length = 10.0
	l.position = p
	isl.root.add_child(l)
	return l


## Something that answers the paintball launcher (a body: `shape` makes it
## solid; not `solid`: a shell on the airsoft layer only, round something
## that is already there) and/or the shock pulse. City space. See candy_react.gd.
func react(p: Vector3, shape: Shape3D, on_paint := Callable(), on_shock := Callable(), solid := true) -> StaticBody3D:
	var n = StaticBody3D.new()
	n.set_script(React)
	n.on_paint = on_paint
	n.on_shock = on_shock
	n.position = p
	n.collision_mask = 0
	n.collision_layer = 0
	if shape != null:
		n.collision_layer = (1 | AirsoftBody.LAYER) if solid else AirsoftBody.LAYER
		var cs = CollisionShape3D.new()
		cs.shape = shape
		n.add_child(cs)
	T.add_child(n)
	return n


## Something for the grabber claw: sits at `home` until carried to within
## target_r of `target` (city space), then on_deliver(body). build(bits)
## draws it. See candy_carry.gd.
func carry(home: Vector3, build: Callable, radius: float, kg: float, target: Vector3, target_r: float, on_deliver: Callable) -> RigidBody3D:
	var n = RigidBody3D.new()
	n.set_script(Carry)
	n.city = city
	n.home = home
	n.target = target
	n.target_r = target_r
	n.on_deliver = on_deliver
	n.position = home
	n.mass = kg
	n.set_meta("claw_mass", kg)
	n.collision_layer = 1
	n.collision_mask = 1
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = radius
	cs.shape = sh
	n.add_child(cs)
	T.add_child(n)
	T.bits_node(build, Vector3.ZERO, 70.0, n)
	return n


## A specimen jar on a stalk (island space, `at` = the foot).
func jar(k: Kit, at: Vector3, col := Color(0.8, 0.95, 1.0, 0.35)) -> Vector3:
	k.cyl(at, 0.1, 0.7, C.FROST, true)
	k.cyl(at + Vector3(0, 0.7, 0), 0.42, 0.08, C.WAFER, true, "matte")
	k.col_cyl(at, 0.42, 0.78)
	k.cyl(at + Vector3(0, 0.78, 0), 0.36, 0.72, col, true, "glass")
	k.cyl(at + Vector3(0, 1.5, 0), 0.38, 0.07, C.JAM, true)
	return at + Vector3(0, 1.1, 0)


## A gummy bear made of kit pieces (not breakable: these ones are finds).
func kit_bear(k: Kit, at: Vector3, yaw: float, col: Color, s := 1.0, detail := false) -> void:
	var bs = Kit.yaw(yaw)
	k.sph(at + Vector3(0, 0.3, 0) * s, Vector3(0.5, 0.56, 0.42) * s, col, detail, "candy", bs)
	k.sph(at + Vector3(0, 0.66, 0) * s, Vector3.ONE * 0.36 * s, col, detail)
	for e in [-1.0, 1.0]:
		k.sph(at + bs * Vector3(0.14 * e, 0.84, 0) * s, Vector3.ONE * 0.13 * s, col, detail)
		k.sph(at + bs * Vector3(0.26 * e, 0.38, 0.08) * s, Vector3(0.16, 0.24, 0.16) * s, col, detail)
		k.sph(at + bs * Vector3(0.15 * e, 0.07, 0.1) * s, Vector3(0.2, 0.16, 0.26) * s, col, detail)
		k.sph(at + bs * Vector3(0.07 * e, 0.7, 0.16) * s, Vector3.ONE * 0.045 * s, C.LICORICE, true)
