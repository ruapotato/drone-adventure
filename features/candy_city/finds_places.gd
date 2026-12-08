extends RefCounted
## Candy City finds: the hidden places. Under the islands, inside hollow
## props, behind seals that only give way to speed, and on crumbs you have
## to go looking for. Every opening is a real opening (the tests fly a
## body through each one); every wall is a wall.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const C = preload("res://features/candy_city/candy_palette.gd")

var f
var T
var b
var city


func _init(finds) -> void:
	f = finds
	T = finds.T
	b = finds.b
	city = finds.city


static func dir(a: float) -> Vector3:
	return Vector3(sin(a), 0, cos(a))


func _slab(k: Kit, c: Vector3, size: Vector3, col: Color, bs := Basis(), surf := "matte") -> void:
	k.box(c, size, col, false, surf, bs)
	k.col_box(c, size, bs)


## The underside of an island's wafer slice i (0 = the widest): [y, radius].
static func under(isl: Dictionary, i: int, depth_k := 0.45) -> Array:
	var r: float = isl.r
	return [-1.8 - (i + 1) * r * depth_k / 5.0, r * (1.0 - (i + 1.0) / 6.0)]


## A room slung under an island: floor, roof, back and sides, the front
## (+Z after yaw) wide open, on four licorice cables up to hang_y.
func gondola(isl: Dictionary, floor_c: Vector3, yaw: float, size: Vector3, col: Color, hang_y: float) -> void:
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	_slab(k, floor_c + Vector3(0, -0.06, 0), Vector3(size.x, 0.12, size.z), col, bs)
	_slab(k, floor_c + Vector3(0, size.y + 0.06, 0), Vector3(size.x + 0.2, 0.12, size.z + 0.2), col.darkened(0.15), bs)
	_slab(k, floor_c - bs.z * (size.z * 0.5 - 0.06) + Vector3(0, size.y * 0.5, 0), Vector3(size.x, size.y, 0.12), col, bs)
	for s in [-1.0, 1.0]:
		_slab(k, floor_c + bs.x * (s * (size.x * 0.5 - 0.06)) + Vector3(0, size.y * 0.5, 0), Vector3(0.12, size.y, size.z), col, bs)
		for e in [-1.0, 1.0]:
			var q = floor_c + bs.x * (s * size.x * 0.5) + bs.z * (e * size.z * 0.5) + Vector3(0, size.y + 0.1, 0)
			k.tube(q, Vector3(q.x, hang_y, q.z), 0.04, C.LICORICE)


## A seal that only gives way to speed: a solid slab nothing else breaks.
## It goes a moment BEFORE the drone arrives (a fly-through, not a crash)
## when the drone is closing on it faster than `need` m/s.
func speed_wall(isl: Dictionary, c: Vector3, bs: Basis, half: Vector2, need: float, col: Color) -> int:
	var i: int = isl.brk.put("wafer", Transform3D(bs, c), col, {"half": Vector3(half.x, half.y, 0.06), "solid": true, "bump": 999.0, "hp": 9999, "tag": "speed_wall"})
	var cc: Vector3 = isl.c + c
	var n: Vector3 = bs.z
	var st = {"cd": 0.0}
	T.phys(cc, 9.0, func(p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var it: Dictionary = isl.brk.items[i]
		if it.broken:
			return
		var rel: Vector3 = p1 - cc
		if absf(rel.dot(bs.x)) > half.x + 0.15 or absf(rel.dot(bs.y)) > half.y + 0.15:
			return
		var s = rel.dot(n)
		var closing = -((p1 - p0) / maxf(delta, 0.001)).dot(n) * signf(s)
		if closing >= need and absf(s) < 0.22 + closing * delta * 2.5:
			it.hp = 1
			isl.brk.hit_item(i, city.to_world(cc), -n * signf(s), true)
		elif closing > 1.2 and absf(s) < 0.4 and st.cd <= 0.0:
			st.cd = 4.0
			T.say("Thud. That was %.0f m/s. The seal says AUTHORISED SPEEDS ONLY: %d." % [closing, int(need)]))
	return i


# --- Cocoa Falls --------------------------------------------------------------------

## A giant wafer roll lying in the lollipop wood. It is hollow. Somebody
## has been living on the cream.
func wafer_tube(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.7)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var ax = dir(yaw)
	var mid = at + Vector3(0, 0.95, 0)
	f.pipe(k, mid - ax * 2.6, mid + ax * 2.6, 0.95, C.WAFER, 10, 0.12, "matte", C.COOKIE)
	for s in [-1.0, 1.0]:
		k.torus(mid + ax * (s * 2.6), 0.9, C.FROST, false, "candy", Kit.up_basis(ax), false, 0.6)
		k.box(at + ax * (s * 1.4) + Kit.yaw(yaw).x * 0.85 + Vector3(0, 0.12, 0), Vector3(0.3, 0.24, 0.3), C.CHOC, true, "matte")
	k.sph(mid - Vector3(0, 0.68, 0), Vector3(1.1, 0.3, 0.9), C.FROST, true, "matte")
	for i in 5:
		k.sph(mid + ax * (-0.5 + i * 0.25) + Vector3(0.1 * (i % 2), -0.62, 0), 0.1, C.BRIGHTS[i], true)
	f.plate(isl, "the cream is mine\n(signed) a lodger", mid + Vector3(0, 0.55, 0), yaw + PI * 0.5, 5.0, 0.0016)
	f.place("p_wafer_tube", o + mid, 0.6)
	f.recipes["p_wafer_tube"] = [["clear", o + mid + ax * 4.0, o + mid], ["clear", o + mid - ax * 4.0, o + mid], ["at", o + mid, 30]]


## The pump room: a pipe hanging under the fountain. Fly up it.
func pump_room(isl: Dictionary, src: Vector3) -> void:
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var top: float = under(isl, 1)[0]
	var p0 = Vector3(src.x, top - 8.5, src.z)
	var p1 = Vector3(src.x, top, src.z)
	f.pipe(k, p0, p1, 1.0, C.CHOC, 8, 0.12, "matte", C.COOKIE.darkened(0.2))
	k.torus(p0, 1.02, C.GOLD, false, "candy", Basis(), false, 0.7)
	k.torus(p1 - Vector3(0, 1.3, 0.78), 0.3, C.RED, true, "candy", Basis(Vector3.RIGHT, PI * 0.5), true)
	k.cyl(p1 - Vector3(0.5, 0.9, 0.82), 0.16, 0.05, C.FROST, true, "glow", Basis(Vector3.RIGHT, PI * 0.5))
	f.plate(isl, "PUMP ROOM\nchocolate goes up.\ndo not ask how.", p1 - Vector3(0, 0.6, 0.84), 0.0, 6.0, 0.0018)
	f.lamp(isl, p1 - Vector3(0, 1.2, 0), Color(1.0, 0.7, 0.4), 4.0, 1.0)
	f.place("p_pump_room", o + p1 - Vector3(0, 1.1, 0), 0.7)
	f.recipes["p_pump_room"] = [["clear", o + p0 - Vector3(0, 2, 0), o + p1 - Vector3(0, 1.1, 0)], ["at", o + p1 - Vector3(0, 1.1, 0), 30]]


## The Fall-Watcher's Hide: a rock behind the chocolate falls, half way down.
func falls_hide(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var out = Vector3(24.4, 0, -20.7).normalized()
	var c = out * (float(isl.r) + 0.3 + 1.0) + Vector3(0, -22, 0)
	f.crumb(isl, c, 2.3, C.CHOC.lightened(0.15))
	k.box(c + Vector3(0, 0.3, 0) - out * 0.8, Vector3(0.7, 0.08, 1.2), C.RED, true, "matte", Kit.yaw(atan2(out.x, out.z)) * Basis(Vector3.RIGHT, -0.5))
	k.tube(c + out * 0.9, c + out * 0.9 + Vector3(0, 0.9, 0), 0.03, C.FROST, true)
	k.tube(c + out * 0.7 + Vector3(0, 0.9, 0), c + out * 1.2 + Vector3(0, 0.95, 0), 0.07, C.LICORICE, true)
	f.plate(isl, "FALL-WATCHER'S LOG\nday 40: still falling.\nday 41: still falling.", c + Vector3(0, 1.2, 0) - out * 1.4, atan2(out.x, out.z), 7.0, 0.002)
	f.place("p_falls_hide", o + c + Vector3(0, 0.8, 0), 1.9)


# --- Gingerbread Row ----------------------------------------------------------------

## Glorp's cellar: a room slung under The Sweet Spot. The hatch is a wafer.
func cellar(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var u = under(isl, 1)
	var a = atan2(-13.4, 11.1)
	var out = dir(a)
	var size = Vector3(3.0, 2.2, 3.0)
	var base = out * 17.4 + Vector3(0, u[0] - size.y - 0.14, 0)
	var bs = Kit.yaw(a)
	b._box_walls(isl, base, a, size, 0.15, C.GINGER.darkened(0.25), "matte", {"front": [[0.0, 1.0, 0.4, 1.7]]})
	_slab(k, base + Vector3(0, -0.07, 0), Vector3(3.0, 0.14, 3.0), C.GINGER.darkened(0.35), bs)
	_slab(k, base + Vector3(0, size.y + 0.07, 0), Vector3(3.0, 0.14, 3.0), C.GINGER.darkened(0.35), bs)
	var door = base + out * (1.5 - 0.075) + Vector3(0, 1.05, 0)
	isl.brk.put("wafer", Transform3D(bs, door), C.WAFER, {"half": Vector3(0.49, 0.64, 0.05), "solid": true, "bump": 1.4, "tag": "cellar_door"})
	f.plate(isl, "CELLAR\nstaff only (Glorp)", door + out * 0.12 + Vector3(0, 0.95, 0), a, 9.0, 0.002)
	k.inside = true
	for i in 5:
		var q = base + bs * Vector3(-1.0 + (i % 3) * 0.75, 0.3 + 0.6 * (i / 3), -1.05)
		k.box(q, Vector3(0.6, 0.6, 0.6), [C.WAFER, C.COOKIE, C.PEACH][i % 3], true, "matte", bs)
	for i in 4:
		isl.brk.put("bottle", Transform3D(bs, base + bs * Vector3(1.1, 0.0, -0.9 + i * 0.4)), C.BRIGHTS[i + 1], {"s": 1.2})
	isl.brk.put("jar", Transform3D(bs, base + bs * Vector3(-0.2, 0.9, -1.05)), C.GOLD, {"s": 1.3, "prize": 9010})
	k.inside = false
	f.plate(isl, "THE REAL STOCK\n(display models upstairs are for licking)\n\nmemo: the Speakeasy knock\nis TWO, then THREE.", base + bs * Vector3(0, 1.45, -1.4), a, 6.0, 0.0017)
	f.lamp(isl, base + Vector3(0, 1.8, 0), Color(1.0, 0.8, 0.5), 4.0, 1.2)
	var mid: Vector3 = o + base + Vector3(0, 1.0, 0)
	f.place("p_cellar", mid, 1.0)
	f.recipes["p_cellar"] = [["at", mid + out * 3.5, 20], ["fly", mid + out * 3.5, mid, 3.0], ["clear", mid + out * 3.5, mid], ["at", mid, 30]]


# --- Layer Cake Heights ---------------------------------------------------------------

## A teapot the size of a shed. The way in is the spout. There is weather
## in it.
func teapot(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var fw = dir(yaw)
	var bs = Kit.yaw(yaw)
	var col = C.SKY.lightened(0.25)
	f.drum(k, at, 1.6, 2.0, col, 10, [0], 0.14, "candy", true, false, bs)
	var w = 2.0 * 1.6 * tan(PI / 10.0) + 0.04
	_slab(k, at + fw * 1.53 + Vector3(0, 0.25, 0), Vector3(w, 0.5, 0.14), col, bs, "candy")
	_slab(k, at + fw * 1.53 + Vector3(0, 1.8, 0), Vector3(w, 0.4, 0.14), col, bs, "candy")
	var p0 = at + fw * 1.35 + Vector3(0, 0.95, 0)
	var p1 = at + fw * 3.0 + Vector3(0, 2.3, 0)
	f.pipe(k, p0, p1, 0.52, col, 8, 0.08, "candy", C.FROST)
	k.sph(at + Vector3(0, 2.15, 0), Vector3(0.5, 0.4, 0.5), C.GOLD)
	k.col_sph(at + Vector3(0, 2.15, 0), 0.22)
	for i in 4:
		var q = at - fw * (1.6 + 0.55 * sin(PI * (i + 0.5) / 4.0)) + Vector3(0, 0.5 + i * 0.4, 0)
		k.sph(q, 0.2, col.darkened(0.1))
		k.col_sph(q, 0.2)
	for i in 6:
		k.sph(at + dir(i * 1.05) * 0.9 + Vector3(0, 0.02, 0), Vector3(0.5, 0.05, 0.5), C.PINK if i % 2 == 0 else C.LEMON, true)
	k.inside = true
	k.sph(at + Vector3(0, 1.5, 0), Vector3(1.5, 0.6, 1.3), Color(0.4, 0.4, 0.5), false, "matte")
	k.box(at + Vector3(0.1, 1.05, 0), Vector3(0.06, 0.5, 0.06), C.LEMON, false, "glow", Basis(Vector3.FORWARD, 0.4))
	k.inside = false
	f.plate(isl, "tempest\n(do not stir)", at + Vector3(0, 0.6, 0) - fw * 1.4, yaw, 5.0, 0.0018)
	f.tag(isl, "A TEAPOT\n(there is weather in it)", at + Vector3(0, 3.1, 0), 20.0, 0.003)
	var mid: Vector3 = o + at + Vector3(0, 0.9, 0)
	T.zone(mid, 0.9, func():
		T.snd("spark", mid, 0.0, 0.5, 30.0)
		T.egg("p_teapot"))
	f.places_at["p_teapot"] = mid
	var mouth: Vector3 = o + p1
	var up = (p1 - p0).normalized()
	f.rec("p_teapot", [["clear", mouth + up * 1.2, mouth], ["clear", mouth, o + p0], ["clear", o + p0, mid], ["at", mid, 30]])


## The Underside Allotment: a garden growing down, and its gardener.
func allotment(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var u = under(isl, 1)
	var y: float = u[0]
	for i in 7:
		var a = 0.5 + i * 0.16
		var q = dir(a) * (14.2 + (i % 2) * 1.4) + Vector3(0, y, 0)
		var l = 1.0 + 0.25 * (i % 3)
		k.tube(q, q - Vector3(0, l, 0), 0.04, C.FROST)
		k.sph(q - Vector3(0, l + 0.35, 0), Vector3(0.8, 0.8, 0.22), C.BRIGHTS[i % 7], false, "candy", Kit.yaw(a))
		k.col_sph(q - Vector3(0, l + 0.35, 0), 0.3)
	var at = dir(1.75) * 15.0 + Vector3(0, y, 0)
	var g = b._person(isl, at, 61, 0.0, 45.0)
	g.rotation = Vector3(0, 1.75 + PI, PI)
	g.look_at_camera = false
	g.auto_greet = false
	k.col_cyl(at - Vector3(0, 1.1, 0), 0.3, 1.1)
	k.cyl(at + dir(1.75 + 0.5) * 0.7 - Vector3(0, 0.45, 0), 0.16, 0.3, C.MINT, true)
	b._label(isl, "Umm\nGardener (other way up)", at - Vector3(0, 1.95, 0), 0.0, 0.003, Color.WHITE, 11.0, true)
	f.plate(isl, "UNDERSIDE ALLOTMENT\nplease do not water (it falls off)", dir(1.1) * 15.5 + Vector3(0, y - 0.5, 0), 1.1, 12.0, 0.0024)
	var lines = ["Everything grows down here. That is the direction things grow. Look it up.", "You are upside down. I did not like to say.", "The carrots went well. We have not found them yet."]
	var st = {"i": 0}
	var c0: Vector3 = isl.c + at - Vector3(0, 1.0, 0)
	T.zone(c0, 2.4, func():
		g.talk_for(3.0)
		if not T.found("p_allotment"):
			T.egg("p_allotment")
			return
		T.say("Umm: \"%s\"" % lines[st.i % lines.size()])
		st.i += 1)
	f.places_at["p_allotment"] = c0
	f.rec("p_allotment", [["at", c0 + Vector3(0, -0.8, 0.8), 40]])


# --- The Observation Deck -----------------------------------------------------------

## The Archive: a sealed bunker. Authorised speeds only: go through both
## seals in one pass.
func archive(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.4)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	var hole = [[0.0, 1.4, 0.3, 1.7]]
	b._box_walls(isl, at, yaw, Vector3(2.6, 2.0, 3.2), 0.18, C.CHOC.lightened(0.12), "matte", {"front": hole, "back": hole})
	_slab(k, at + Vector3(0, 2.07, 0), Vector3(2.8, 0.14, 3.4), C.FROST, bs, "candy")
	for s in [-1.0, 1.0]:
		speed_wall(isl, at + bs.z * (s * 1.51) + Vector3(0, 1.0, 0), bs, Vector2(0.69, 0.69), 7.0, C.JAM)
		f.plate(isl, "ARCHIVE\nSEALED\nauthorised speeds only\n(7 m/s)", at + bs.z * (s * 1.68) + Vector3(0, 1.0, 0), yaw if s > 0 else yaw + PI, 14.0, 0.0022)
	k.inside = true
	for s in [-1.0, 1.0]:
		for l in 3:
			k.box(at + bs.x * (s * 0.98) + Vector3(0, 0.5 + l * 0.55, 0), Vector3(0.3, 0.05, 2.6), C.WAFER, false, "matte", bs)
			for j in 6:
				k.box(at + bs.x * (s * 0.98) + bs.z * (-1.1 + j * 0.44) + Vector3(0, 0.68 + l * 0.55, 0), Vector3(0.22, 0.3, 0.3), C.PASTELS[(j + l) % 6], false, "matte", bs)
	k.inside = false
	for s in [-1.0, 1.0]:
		k.col_box(at + bs.x * (s * 0.98) + Vector3(0, 0.95, 0), Vector3(0.3, 1.7, 2.6), bs)
	f.plate(isl, "FILE: EARTH\nstatus: mostly harmless?\n(pending. since Tuesday.)", at + bs.x * 0.8 + Vector3(0, 1.75, 0), yaw - PI * 0.5, 5.0, 0.0016)
	var tray = at + bs.x * 1.75
	k.box(tray + Vector3(0, 0.3, 0), Vector3(0.7, 0.6, 0.7), C.WAFER, false, "matte", bs)
	k.col_box(tray + Vector3(0, 0.3, 0), Vector3(0.7, 0.6, 0.7), bs)
	f.plate(isl, "RETURNS
(misfiled Earth items)", tray + bs.x * 0.36 + Vector3(0, 0.35, 0), yaw + PI * 0.5, 8.0, 0.0017)
	f.shared["archive_tray"] = o + tray + Vector3(0, 0.8, 0)
	f.plate(isl, "NOTICE: Form 27-B is stamped in order.
Copy A, then B, then C. Three minutes.", at - bs.x * 1.32 + Vector3(0, 1.2, 0), yaw - PI * 0.5, 9.0, 0.0018)
	var mid: Vector3 = o + at + Vector3(0, 1.0, 0)
	f.place("p_archive", mid, 0.9)
	f.recipes["p_archive"] = [["at", mid + bs.z * 7.0, 20], ["fly", mid + bs.z * 7.0, mid - bs.z * 6.0, 9.0], ["clear", mid + bs.z * 5.0, mid - bs.z * 5.0]]


## The Listening Post: a hide slung under the deck, and Agent Hush.
func listening_post(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var u = under(isl, 1)
	var a = 4.1
	var out = dir(a)
	var floor_c = out * 11.6 + Vector3(0, u[0] - 2.6, 0)
	gondola(isl, floor_c, a, Vector3(2.4, 1.7, 2.2), C.LICORICE.lightened(0.15), u[0])
	k.dome(floor_c + out * 1.9 + Vector3(0, -0.5, 0), 0.9, 0.5, C.SKY, false, "candy", Basis(Vector3.RIGHT, PI))
	k.col_sph(floor_c + out * 1.9 + Vector3(0, -0.75, 0), 0.5)
	k.tube(floor_c + out * 1.1, floor_c + out * 1.9 + Vector3(0, -0.5, 0), 0.04, C.FROST)
	k.box(floor_c - out * 0.7 + Vector3(0, 0.4, 0), Vector3(1.2, 0.8, 0.5), C.WAFER, true, "matte", Kit.yaw(a))
	k.col_box(floor_c - out * 0.7 + Vector3(0, 0.4, 0), Vector3(1.2, 0.8, 0.5), Kit.yaw(a))
	k.sph(floor_c - out * 0.7 + Vector3(0, 0.95, 0), 0.12, Color(0.4, 1.0, 0.5), true, "glow")
	var gp = floor_c + Kit.yaw(a).x * 0.5 - out * 0.1
	var g = f.glonk(isl, gp, a, 62, "Agent Hush\nListening Post", 40.0, 0.85)
	f.chat(isl, g, gp, "Agent Hush", ["Shh. I am listening to the hive. So far: humming. I have 400 pages of humming.", "You are very loud. I have you down as 'thunder, small'.", "If anyone asks, this is a bird box."], "p_listening", 2.2)
	f.recipes["p_listening"] = [["clear", isl.c + floor_c + out * 4.0 + Vector3(0, 0.8, 0), isl.c + floor_c + out * 0.4 + Vector3(0, 0.8, 0)], ["at", isl.c + floor_c + out * 0.4 + Vector3(0, 0.8, 0), 40]]


# --- Gumdrop Speedway, Recipe Rest, Jawbreaker Rock -------------------------------------

## The Pit: a garage slung under the speedway. Sour Patch's spare engine.
func pit_garage(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var u = under(isl, 1)
	var a = 2.2
	var out = dir(a)
	var bs = Kit.yaw(a)
	var floor_c = out * 8.2 + Vector3(0, u[0] - 1.75, 0)
	gondola(isl, floor_c, a, Vector3(2.8, 1.5, 2.2), C.PEACH.darkened(0.15), u[0])
	k.inside = true
	k.cyl(floor_c - out * 0.3, 0.12, 0.45, C.FROST)
	k.sph(floor_c - out * 0.3 + Vector3(0, 0.62, 0), Vector3(0.7, 0.4, 0.5), Color(1.0, 0.85, 0.15))
	k.torus(floor_c + bs.x * 0.9 - out * 0.5 + Vector3(0, 0.45, 0), 0.4, C.WAFER, false, "matte", Basis(Vector3.FORWARD, PI * 0.5) * bs, false, 2.0)
	for i in 4:
		k.box(floor_c - bs.x * 1.25 + bs.z * (-0.6 + i * 0.4) + Vector3(0, 1.0, 0), Vector3(0.04, 0.4, 0.08), C.BRIGHTS[i], false, "candy", bs)
	k.inside = false
	k.col_cyl(floor_c - out * 0.3, 0.3, 0.8)
	f.plate(isl, "THE PIT\nSour Patch's spare engine\n(it is a hamster wheel. tell no one.)", floor_c - out * 0.98 + Vector3(0, 1.1, 0), a, 7.0, 0.0018)
	f.lamp(isl, floor_c + Vector3(0, 1.2, 0), Color(1.0, 0.8, 0.5), 4.0, 1.0)
	var mid: Vector3 = isl.c + floor_c + out * 0.5 + Vector3(0, 0.75, 0)
	f.place("p_pit", mid, 0.9)
	f.recipes["p_pit"] = [["clear", mid + out * 3.5, mid], ["at", mid, 30]]


## The catacomb under Recipe Rest: the recipes too dangerous to bury.
func catacomb(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var u = under(isl, 4)
	var base = Vector3(0, u[0] - 2.3, 0)
	f.drum(k, base, 1.6, 2.0, C.DCHOC.lightened(0.08), 10, [0], 0.15, "matte")
	for i in 3:
		var a = TAU * i / 3.0 + 1.0
		k.tube(base + dir(a) * 1.5 + Vector3(0, 2.0, 0), dir(a) * 1.5 + Vector3(0, u[0], 0), 0.05, C.LICORICE)
	k.inside = true
	for i in 5:
		var a = PI + (i - 2) * 0.45
		var q = base + dir(a) * 1.15 + Vector3(0, 0.15, 0)
		k.cyl(q, 0.2, 0.5, C.FROST, false, "matte")
		k.sph(q + Vector3(0, 0.72, 0), 0.2, C.FROST, false, "matte")
		for e in [-1.0, 1.0]:
			k.sph(q + Vector3(0, 0.75, 0) + dir(a + PI + e * 0.4) * 0.17, 0.045, C.LICORICE, false, "matte")
	k.inside = false
	f.plate(isl, "CATACOMB\nrecipes too dangerous to bury\n\n'SPROUT SORBET'\ndo not open. do not sniff.", base + dir(PI) * 1.4 + Vector3(0, 1.45, 0), 0.0, 6.0, 0.0017)
	f.lamp(isl, base + Vector3(0, 1.5, 0), C.LILAC, 4.0, 1.2)
	var mid: Vector3 = isl.c + base + Vector3(0, 0.9, 0)
	f.place("p_catacomb", mid, 1.0)
	f.recipes["p_catacomb"] = [["clear", mid + Vector3(0, 0, 4.0), mid], ["at", mid, 30]]


## A honeycomb of cinder toffee hanging under Jawbreaker Rock: seven cells,
## and the middle one is sealed (it opens to speed, and you come out the back).
func honeycomb(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var u = under(isl, 4, 0.7)
	var n = dir(1.2)
	var side = n.cross(Vector3.UP).normalized()
	var mid = Vector3(0, u[0] - 2.6, 0)
	var bs = Kit.up_basis(n)
	var toffee = Color(0.95, 0.68, 0.2)
	var cells = [Vector2.ZERO, Vector2(1.36, 0), Vector2(-1.36, 0), Vector2(0.68, 1.18), Vector2(-0.68, 1.18), Vector2(0.68, -1.18), Vector2(-0.68, -1.18)]
	for i in cells.size():
		var c = mid + side * cells[i].x + Vector3(0, cells[i].y, 0)
		f.drum(k, c - n * 0.8, 0.78, 1.6, toffee if i % 2 == 0 else toffee.darkened(0.12), 6, [], 0.1, "matte", false, i > 0, bs)
		if i > 0:
			k.cyl(c - n * 0.66, 0.6, 0.04, Color(1.0, 0.8, 0.2), true, "glow", bs)
	for s in [-1.0, 1.0]:
		var top = mid + side * (s * 0.68) + Vector3(0, 1.18 + 0.7, 0)
		k.tube(top, Vector3(top.x, u[0], top.z), 0.05, C.LICORICE)
	speed_wall(isl, mid + n * 0.74, Basis(side, Vector3.UP, n), Vector2(0.62, 0.62), 6.0, Color(1.0, 0.8, 0.25))
	f.plate(isl, "QUEEN'S CELL\n(vacant. 6 m/s to view)", mid + n * 0.85 + Vector3(0, 1.0, 0), atan2(n.x, n.z), 9.0, 0.002)
	var c0: Vector3 = isl.c + mid
	f.place("p_honeycomb", c0, 0.7)
	f.recipes["p_honeycomb"] = [["at", c0 + n * 6.0, 20], ["fly", c0 + n * 6.0, c0 - n * 5.0, 8.0], ["clear", c0 + n * 4.0, c0 - n * 4.0]]


# --- Crumbs and things in the sky (sky kit; city space) --------------------------------

## Pavlova Tower: two tiers with a gap between them, and somebody lives in
## the gap.
func pavlova(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.crumb(isl, c, 5.0, C.PEACH, "PAVLOVA TOWER")
	k.disc(c, 3.2, 2.2, C.FROST)
	k.col_cyl(c, 3.2, 2.2)
	for i in 8:
		var a = TAU * i / 8.0
		k.cane(c + dir(a) * 2.9 + Vector3(0, 2.2, 0), c + dir(a) * 2.9 + Vector3(0, 2.95, 0), 0.09, 0.25)
		k.col_cyl(c + dir(a) * 2.9 + Vector3(0, 2.2, 0), 0.09, 0.75)
		k.sph(c + dir(a + 0.39) * 3.25 + Vector3(0, 2.0, 0), Vector3(0.9, 0.7, 0.7), C.FROST.darkened(0.04), true)
	k.disc(c + Vector3(0, 2.95, 0), 3.2, 0.25, C.PINK.lightened(0.3))
	k.col_cyl(c + Vector3(0, 2.95, 0), 3.2, 0.25)
	k.disc(c + Vector3(0, 3.2, 0), 2.3, 1.8, C.FROST)
	k.col_cyl(c + Vector3(0, 3.2, 0), 2.3, 1.8)
	k.dome(c + Vector3(0, 5.0, 0), 2.3, 1.3, C.FROST.darkened(0.03))
	k.col_based("cone", c + Vector3(0, 5.0, 0), 2.3, 1.5)
	for i in 5:
		k.sph(c + dir(i * 1.3) * 1.2 + Vector3(0, 5.9, 0), 0.22, C.RED if i % 2 == 0 else Color(0.3, 0.2, 0.6))
	# The lodger's room (70 cm of headroom).
	var fl = c + Vector3(0, 2.2, 0)
	k.inside = true
	k.box(fl + Vector3(0.9, 0.1, 0.2), Vector3(0.8, 0.2, 0.45), C.LILAC, false, "matte")
	k.sph(fl + Vector3(0.6, 0.24, 0.2), Vector3(0.22, 0.1, 0.3), C.FROST, false, "matte")
	k.cyl(fl + Vector3(-0.6, 0, -0.5), 0.25, 0.22, C.WAFER, false, "matte")
	k.cyl(fl + Vector3(-0.6, 0.22, -0.5), 0.05, 0.12, C.FROST)
	k.sph(fl + Vector3(-0.6, 0.42, -0.5), 0.1, C.LEMON, false, "glow")
	k.disc(fl + Vector3(0, 0.0, 0), 1.6, 0.02, C.JAM)
	k.inside = false
	f.plate(isl, "LODGER\n(very small rent)", fl + Vector3(0, 0.45, -1.2), 0.0, 5.0, 0.0015)
	f.place("p_crawlspace", fl + Vector3(0, 0.35, 0), 1.1)
	f.shared["pavlova"] = c
	f.recipes["p_crawlspace"] = [["clear", fl + Vector3(0.6, 0.35, 5.0), fl + Vector3(0, 0.35, 0)], ["at", fl + Vector3(0, 0.35, 0), 30]]


## The jam doughnut: somebody took one bite. Go in through the bite.
func jam_donut(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	var dough = Color(0.86, 0.6, 0.3)
	var base = c - Vector3(0, 1.1, 0)
	f.drum(k, base, 2.5, 2.2, dough, 12, [0], 0.2, "matte")
	for e in [0.35, 1.85]:
		k.torus(base + Vector3(0, e, 0), 2.55, dough.lightened(0.08), false, "matte", Basis(), true, 0.75)
	k.sph(base + Vector3(0, 2.25, 0), Vector3(4.4, 0.5, 4.4), C.FROST, false, "matte")
	for i in 6:
		var a = (i - 2.5) * 0.11
		k.sph(base + dir(a) * 2.45 + Vector3(0, 2.0 - 0.3 * (i % 3), 0), Vector3(0.3, 0.5 + 0.2 * (i % 2), 0.3), C.JAM, true)
	for i in 3:
		var a = TAU * i / 3.0 + 1.0
		var q = base + dir(a) * 2.0 + Vector3(0, 2.3, 0)
		k.tube(q, q + Vector3(0, 2.4, 0), 0.02, C.LICORICE, true)
		k.sph(q + Vector3(0, 3.0, 0), 0.65, C.BRIGHTS[i * 2])
	k.inside = true
	k.disc(base + Vector3(0, 0.02, 0), 2.2, 0.06, C.JAM, false, "candy")
	k.tube(base + Vector3(-1.0, 0.1, -0.9), base + Vector3(-1.6, 1.3, -1.4), 0.04, C.FROST)
	k.sph(base + Vector3(-0.95, 0.12, -0.85), Vector3(0.3, 0.1, 0.22), C.FROST)
	k.inside = false
	f.plate(isl, "CONGRATULATIONS\nyou are the filling now", base + Vector3(0, 1.4, -2.2), 0.0, 6.0, 0.002)
	f.lamp(isl, base + Vector3(0, 1.7, 0), Color(1.0, 0.4, 0.5), 5.0, 1.4)
	f.place("p_jam_donut", c, 1.2)
	f.recipes["p_jam_donut"] = [["clear", c + Vector3(0, 0, 6.0), c], ["at", c, 30]]


## The hollow lollipop: a giant one on a very long stick. The way in is
## low on the rim. Inside: a music stand (the choir on Peppermint Point
## would like its score back).
func hollow_lolli(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	var ax = Vector3(0, 0, 1)
	var bs = Kit.up_basis(ax)       # slab 0 faces straight down
	f.drum(k, c - ax * 0.7, 2.6, 1.4, C.PINK, 12, [1], 0.14, "candy", true, true, bs)
	for s in [-1.0, 1.0]:
		for r in [1.9, 1.1]:
			k.torus(c + ax * (s * 0.72), r, C.FROST, false, "candy", bs, false, 0.5)
	k.cane(c + Vector3(0, -16, 0), c + Vector3(0, -2.5, 0), 0.16, 0.8)
	k.col_cyl(c + Vector3(0, -16, 0), 0.16, 13.5)
	k.inside = true
	k.tube(c + Vector3(0.3, -2.4, 0), c + Vector3(0.3, -1.2, 0), 0.03, C.LICORICE)
	k.box(c + Vector3(0.3, -1.0, 0), Vector3(0.7, 0.5, 0.04), C.FROST, false, "matte", Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.RIGHT, -0.3))
	k.inside = false
	f.plate(isl, "'PI, A ROUND'\nfor choir of five\n\n3 - 1 - 4 - 1 - 5", c + Vector3(0.27, -0.98, 0), -PI * 0.5, 6.0, 0.0016, Color(0.2, 0.1, 0.15)).outline_size = 0
	f.lamp(isl, c + Vector3(0, 0.8, 0), Color(1.0, 0.7, 0.85), 5.0, 1.2)
	f.place("p_hollow_lolli", c, 1.1)
	var way = bs * dir(TAU / 12.0)
	f.recipes["p_hollow_lolli"] = [["clear", c + way * 5.0, c + way * 1.2], ["clear", c + way * 1.2, c], ["at", c, 30]]


## Cloud Ten: a cloud with a room in the middle. One better than Cloud Nine.
func cloud_ten(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	var puff = C.FROST.lerp(C.PINK, 0.12)
	for v in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(0, 0.9, 0), Vector3(0, -0.9, 0), Vector3(0.7, 0.5, 0.7), Vector3(-0.7, 0.5, -0.7), Vector3(0.7, -0.4, -0.7), Vector3(-0.7, -0.4, 0.7), Vector3(0.7, 0.5, -0.7), Vector3(-0.7, 0.5, 0.7)]:
		k.sph(c + v.normalized() * 5.0 * Vector3(1, 0.75, 1), Vector3(7.6, 6.4, 7.6), puff, false, "matte")
	var fl = c + Vector3(0, -1.0, 0)
	k.disc(fl + Vector3(0, -0.2, 0), 1.7, 0.2, C.PINK.lightened(0.4), true, "frost")
	k.col_cyl(fl + Vector3(0, -0.2, 0), 1.7, 0.2)
	k.cyl(fl + Vector3(0.6, 0, 0), 0.06, 0.5, C.FROST, true)
	k.cyl(fl + Vector3(0.6, 0.5, 0), 0.4, 0.05, C.WAFER, true, "matte")
	k.col_cyl(fl + Vector3(0.6, 0, 0), 0.4, 0.55)
	isl.brk.put("teacup", Transform3D(Basis(), fl + Vector3(0.6, 0.55, 0)), C.SKY, {"s": 1.4, "prize": 9011})
	k.box(fl + Vector3(-0.6, 0.25, 0.2), Vector3(0.5, 0.06, 1.0), C.LEMON, true, "matte", Basis(Vector3.RIGHT, 0.3))
	f.tag(isl, "CLOUD TEN\n(one better)", fl + Vector3(0, 1.7, 0), 9.0, 0.003)
	f.place("p_cloud_ten", fl + Vector3(0, 0.7, 0), 1.4)


## The Wafer-Thin Island: stands on edge, edge-on to the city. From there
## it is a line in the sky. From the side it is somewhere to sit.
func thin_mint(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	var to_city = (Vector3(-60, 0, -20) - c)
	to_city.y = 0.0
	to_city = to_city.normalized()
	var n = to_city.cross(Vector3.UP).normalized()
	var bs = Kit.up_basis(n)
	k.cyl(c - n * 0.07, 5.0, 0.14, C.DCHOC.lightened(0.1), false, "candy", bs)
	k.col_cyl(c - n * 0.07, 5.0, 0.14, bs)
	k.cyl(c + n * 0.07, 4.6, 0.03, C.MINT, false, "candy", bs)
	var ledge = c + n * 0.75 + Vector3(0, -1.2, 0)
	var lb = Basis(to_city, Vector3.UP, n)
	_slab(k, ledge, Vector3(2.6, 0.12, 1.4), C.MINT.darkened(0.1), lb, "candy")
	k.box(ledge + n * 0.2 + Vector3(0, 0.3, 0) - to_city * 0.6, Vector3(0.6, 0.06, 1.0), C.RED, true, "matte", lb * Basis(Vector3.RIGHT, 0.35))
	k.cane(ledge + to_city * 0.9 + n * 0.3, ledge + to_city * 0.9 + n * 0.3 + Vector3(0, 1.4, 0), 0.03, 0.2, true)
	k.box(ledge + to_city * 0.9 + n * 0.3 + Vector3(0, 1.25, 0) + to_city * 0.25, Vector3(0.5, 0.3, 0.02), C.PINK, true, "candy", lb)
	f.plate(isl, "WAFER-THIN ISLAND\nvisible from one angle\n(two, technically)", c + n * 0.1 + Vector3(0, 0.8, 0), atan2(n.x, n.z), 16.0, 0.004)
	f.place("p_thin_mint", isl.c + ledge + Vector3(0, 0.6, 0), 1.5)
	f.shared["thin_ledge"] = ledge + to_city * -0.9 + Vector3(0, 0.3, 0)


## Behind the cookie moon: the Glonk-1 landing site. The dark side is
## chocolate.
func moon_back(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var mo: Vector3 = D.EGGS.moon.pos + Vector3(0, 7, -4)
	k.cyl(mo - Vector3(0, 0, 0.04), 4.9, 0.04, C.DCHOC, false, "candy", Basis(Vector3.RIGHT, PI * 0.5))
	var ledge = mo + Vector3(0, -1.2, -0.75)
	_slab(k, ledge, Vector3(3.0, 0.14, 1.4), C.COOKIE.darkened(0.2))
	k.taper(ledge + Vector3(-0.7, 0.07, 0), 0.35, 0.6, C.FROST, false)
	k.col_based("taper", ledge + Vector3(-0.7, 0.07, 0), 0.35, 0.6)
	k.cone(ledge + Vector3(-0.7, 0.67, 0), 0.21, 0.3, C.RED, true)
	k.cane(ledge + Vector3(0.8, 0.07, -0.2), ledge + Vector3(0.8, 1.4, -0.2), 0.03, 0.2, true)
	k.box(ledge + Vector3(1.1, 1.22, -0.2), Vector3(0.6, 0.36, 0.02), C.MINT, true)
	f.plate(isl, "GLONK-1 LANDING SITE\n'one small hop'\n(the dark side is chocolate)", ledge + Vector3(0, 1.9, 0.6), PI, 9.0, 0.0022)
	f.place("p_moon_back", ledge + Vector3(0, 0.8, -0.1), 1.6)


## Lost Luggage: a crumb a long way west where everything misplaced ends up.
func luggage(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.crumb(isl, c, 5.2, C.LILAC, "LOST LUGGAGE")
	var rng = RandomNumberGenerator.new()
	rng.seed = 0x1066
	for i in 16:
		var a = rng.randf() * TAU
		var q = c + dir(a) * rng.randf_range(1.2, 4.0)
		var s = Vector3(rng.randf_range(0.5, 1.0), rng.randf_range(0.35, 0.7), rng.randf_range(0.3, 0.5))
		var bs = Kit.yaw(rng.randf() * TAU)
		var lift = 0.0
		if i % 4 == 3:
			lift = 0.7
		k.box(q + Vector3(0, s.y * 0.5 + lift, 0), s, C.BRIGHTS[i % 7].darkened(0.1), i % 2 == 1, "matte", bs)
		k.col_box(q + Vector3(0, s.y * 0.5 + lift, 0), s, bs)
		k.torus(q + Vector3(0, s.y + lift, 0), 0.12, C.LICORICE, true, "candy", bs * Basis(Vector3.RIGHT, PI * 0.5))
	k.cyl(c, 0.9, 0.5, C.LICORICE, false, "matte")
	k.col_cyl(c, 0.9, 0.5)
	isl.brk.put("jar", Transform3D(Basis(), c + Vector3(0, 0.5, 0)), C.GOLD, {"s": 1.6, "prize": 9012})
	f.plate(isl, "LOST PROPERTY OFFICE\nitems held for 400 years, then eaten", c + Vector3(0, 1.9, 0), 1.4, 16.0, 0.003)
	f.plate(isl, "LOST PROPERTY OFFICE\nitems held for 400 years, then eaten", c + Vector3(0, 1.9, 0), 1.4 + PI, 16.0, 0.003)
	f.place("p_luggage", c + Vector3(0, 1.2, 0), 3.0)
	f.shared["luggage"] = c


## The snow globe: a village under glass on a hollow stand. The way in is
## up through the stand.
func snowglobe(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.drum(k, c - Vector3(0, 1.6, 0), 2.1, 1.6, C.JAM, 12, [], 0.18, "candy", false, false)
	k.torus(c - Vector3(0, 1.6, 0), 2.15, C.GOLD, false, "candy", Basis(), false, 0.6)
	k.torus(c, 2.15, C.GOLD, false, "candy", Basis(), false, 0.6)
	var xf = Transform3D(Basis().scaled(Vector3(4.2, 4.6, 4.2)), c)
	k.add("dome", xf, Color(0.8, 0.95, 1.0, 0.22), false, "glass")
	k.col_shell("dome", xf, true)
	for i in 5:
		var a = TAU * i / 5.0
		var q = c + dir(a) * 1.55 + Vector3(0, -0.02, 0)
		_slab(k, q, Vector3(0.9, 0.06, 0.7), C.FROST, Kit.yaw(a), "candy")
		k.box(q + Vector3(0, 0.25, 0), Vector3(0.45, 0.4, 0.4), C.PASTELS[i], true, "matte", Kit.yaw(a))
		k.prism(q + Vector3(0, 0.56, 0), Vector3(0.55, 0.24, 0.5), C.RED, true, "candy", Kit.yaw(a))
	for i in 26:
		k.sph(c + Vector3(sin(i * 2.4) * (0.3 + 0.06 * i), 0.3 + 0.07 * ((i * 7) % 20), cos(i * 2.4) * (0.3 + 0.06 * i)), 0.035, Color.WHITE, true, "glow")
	for i in 3:
		var a = TAU * i / 3.0
		var q = c + dir(a) * 1.9 + Vector3(0, 0.6, 0)
		k.tube(q + Vector3(0, 1.0, 0) + dir(a) * 0.3, q + Vector3(0, 3.6, 0) + dir(a) * 1.4, 0.02, C.LICORICE, true)
		k.sph(q + Vector3(0, 4.2, 0) + dir(a) * 1.4, 0.7, C.BRIGHTS[i * 2 + 1])
	f.plate(isl, "SHAKE WELL\n(way in: underneath)", c + Vector3(0, -0.8, 2.15), 0.0, 14.0, 0.0028)
	f.place("p_snowglobe", c + Vector3(0, 0.8, 0), 0.9)
	f.recipes["p_snowglobe"] = [["clear", c + Vector3(0, -4.5, 0), c + Vector3(0, 0.8, 0)], ["at", c + Vector3(0, 0.8, 0), 30]]


## A hammock slung under the bridge from Sprinkle Square to Cocoa Falls,
## and the toll collector in it.
func hammock(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var ia: Array = D.ISLANDS.plaza
	var ib: Array = D.ISLANDS.river
	var flat = Vector3(ib[0].x - ia[0].x, 0, ib[0].z - ia[0].z).normalized()
	var a: Vector3 = ia[0] + flat * (float(ia[1]) - 0.3)
	var e: Vector3 = ib[0] - flat * (float(ib[1]) - 0.3)
	var mid = a.lerp(e, 0.5) - Vector3(0, a.distance_to(e) * 0.07, 0)
	var c = mid + Vector3(0, -2.1, 0)
	k.sph(c, Vector3(1.2, 0.5, 2.4), C.LILAC, false, "matte", Kit.yaw(atan2(flat.x, flat.z)))
	k.col_sph3(c, Vector3(1.2, 0.5, 2.4), Kit.yaw(atan2(flat.x, flat.z)))
	for s in [-1.0, 1.0]:
		k.tube(c + flat * (s * 1.1) + Vector3(0, 0.1, 0), mid + flat * (s * 2.4) - Vector3(0, 0.1, 0), 0.03, C.LICORICE)
	var g = b._person(isl, c + Vector3(0, 0.32, 0) - flat * 0.5, 63, 0.0, 40.0)
	g.rotation = Vector3(-PI * 0.5, atan2(flat.x, flat.z), 0)
	g.auto_greet = false
	g.look_at_camera = false
	b._label(isl, "Brill\nToll Collector (bridge)", c + Vector3(0, -0.8, 0), 0.0, 0.003, Color.WHITE, 11.0, true)
	var lines = ["The toll is no crystals. It has always been no crystals. Exact change only.", "You flew UNDER the bridge. There is no toll for under. I checked. I am furious.", "Wim inspects the top. I inspect the bottom. We do not speak."]
	var st = {"i": 0}
	var c0: Vector3 = c + Vector3(0, -0.2, 0)
	T.zone(c0, 2.2, func():
		g.talk_for(3.0)
		if not T.found("p_hammock"):
			T.egg("p_hammock")
			return
		T.say("Brill: \"%s\"" % lines[st.i % lines.size()])
		st.i += 1)
	f.places_at["p_hammock"] = c0
	f.rec("p_hammock", [["at", c0 + Vector3(0.8, -0.6, 0.8), 40]])


## The Upper Weather Office: where Nib's balloon goes (finds_toys.gd).
func weather_office(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var c: Vector3 = f.shared.get("balloon_top", Vector3(-57, 37, 36)) + Vector3(3.4, -1.2, 0)
	for q in [[0, -0.7, 0, 2.6], [1.8, -0.9, 0.6, 1.8], [-1.6, -0.9, -0.5, 1.9], [0.3, -1.0, 1.7, 1.7], [-0.4, -0.9, -1.8, 1.7]]:
		k.sph(c + Vector3(q[0], q[1], q[2]), Vector3(q[3] * 2.0, q[3] * 0.8, q[3] * 2.0), C.SKY.lightened(0.55))
	k.col_cyl(c + Vector3(0, -1.0, 0), 2.5, 1.0)
	k.box(c + Vector3(0.5, 0.4, -0.6), Vector3(1.2, 0.8, 0.6), C.WAFER, true, "matte")
	k.col_box(c + Vector3(0.5, 0.4, -0.6), Vector3(1.2, 0.8, 0.6))
	k.cyl(c + Vector3(0.5, 0.8, -0.6), 0.2, 0.3, C.FROST, true)
	k.cane(c + Vector3(-1.2, 0, 0.6), c + Vector3(-1.2, 2.2, 0.6), 0.04, 0.3, true)
	k.col_cyl(c + Vector3(-1.2, 0, 0.6), 0.04, 2.2)
	k.cone(c + Vector3(-1.2, 2.1, 0.6), 0.25, 1.0, Color(1.0, 0.5, 0.2), true, "candy", Basis(Vector3.FORWARD, PI * 0.5))
	f.plate(isl, "UPPER WEATHER OFFICE\ntoday: sprinkles.\ntomorrow: see today.", c + Vector3(0.5, 1.5, -0.6), 0.0, 9.0, 0.0022)
	f.place("p_weather_office", c + Vector3(0, 0.7, 0.3), 1.8)
