extends RefCounted
## Candy City finds: the contraptions. Things to bump, ring, ride, herd,
## hover over, land on, push and pop, one of each (candy_finds.gd places
## them and explains the helpers; candy_toys.gd is the machinery).
## `isl` is the builder's island record, `at` a point on its deck (island
## space) that spot() may nudge off a lollipop.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const C = preload("res://features/candy_city/candy_palette.gd")
const Breakables = preload("res://features/candy_city/candy_breakables.gd")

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


## Test steps: fly into a button at p (city space).
static func press(p: Vector3) -> Array:
	return [["at", p + Vector3(0.5, 0.05, 0.3), 24], ["fly", p + Vector3(0.5, 0.05, 0.3), p - Vector3(0.3, 0.0, 0.2), 2.5]]


# --- Sprinkle Square ----------------------------------------------------------------

## The sprinkle cannon: bump the plunger, four seconds of fuse, boom. The
## barrel is hollow (Moop keeps lunch in it), and anything in it when the
## fuse runs out leaves by the front.
func cannon(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var fw = dir(yaw)
	var side = Kit.yaw(yaw).x
	var up = (fw + Vector3(0, 0.8, 0)).normalized()
	var breech = at + Vector3(0, 1.05, 0) - fw * 1.0
	var mouth = breech + up * 3.4
	var bs = Kit.up_basis(up)
	f.pipe(k, breech, mouth, 0.58, C.LICORICE, 8, 0.1, "candy", C.JAM)
	k.cyl(breech - up * 0.14, 0.62, 0.14, C.JAM, false, "candy", bs)
	k.col_cyl(breech - up * 0.14, 0.62, 0.14, bs)
	k.torus(mouth, 0.64, C.GOLD, false, "candy", bs, true, 0.45)
	for s in [-1.0, 1.0]:
		var wb = Kit.up_basis(side * s)
		k.cyl(at + side * (s * 0.72) + Vector3(0, 0.75, 0), 0.75, 0.16, C.WAFER, false, "matte", wb)
		k.col_cyl(at + side * (s * 0.72) + Vector3(0, 0.75, 0), 0.75, 0.16, wb)
		k.cyl(at + side * (s * 0.86) + Vector3(0, 0.75, 0), 0.2, 0.06, C.RED, true, "candy", wb)
	k.box(at + Vector3(0, 0.55, 0) - fw * 0.5, Vector3(1.3, 0.3, 1.6), C.CHOC, false, "matte", Kit.yaw(yaw))
	k.col_box(at + Vector3(0, 0.55, 0) - fw * 0.5, Vector3(1.3, 0.3, 1.6), Kit.yaw(yaw))
	# Lunch, right at the back.
	f.shared["cannon_lunch"] = o + breech + up * 0.35
	f.plate(isl, "MOOP'S LUNCH\ndo not fire", breech + up * 0.72 - bs.z * 0.3, yaw + PI, 5.0, 0.0014)
	var pp = at + side * 1.75 + fw * 0.4
	k.cyl(pp, 0.16, 0.8, C.FROST)
	k.col_cyl(pp, 0.16, 0.8)
	k.sph(pp + Vector3(0, 0.9, 0), 0.2, C.RED, false, "glow")
	f.tag(isl, "SPRINKLE CANNON\nbump the plunger. four-second fuse. stand clear.", at + Vector3(0, 4.6, 0), 28.0)
	var st = {"fuse": 0.0}
	var btn: Vector3 = o + pp + Vector3(0, 0.9, 0)
	T.button(btn, 0.3, func(_pt):
		if st.fuse > 0.0:
			return
		st.fuse = 4.0
		T.snd("spark", o + breech, 2.0, 1.0, 60.0)
		T.say("Fssss. The fuse is lit."))
	T.anim(o + at, 70.0, func(delta: float):
		if st.fuse <= 0.0:
			return
		st.fuse -= delta
		if st.fuse > 0.0:
			return
		var m: Vector3 = o + mouth
		for i in 4:
			T.burst(m + up * (i * 0.9), C.BRIGHTS[(i * 2) % 7], 26, 0.09, 6.0)
		T.snd("pop", m, 8.0, 0.35, 170.0)
		T.snd("tonk", m, 4.0, 0.22, 170.0)
		city.sprinkle_storm(12.0)
		T.egg("t_cannon")
		var dp: Vector3 = city.dpos()
		var inside = Geometry3D.get_closest_point_to_segment(dp, o + breech, m).distance_to(dp) < 0.5
		if inside:
			T.fling(up * 22.0)
			T.egg("x_cannonball")
		T.emit("cannon", inside))
	f.place("p_cannon_barrel", o + breech + up * 0.75, 0.5)
	f.recipes["p_cannon_barrel"] = [["clear", o + mouth + up * 1.0, o + breech + up * 0.75], ["at", o + breech + up * 0.75, 30]]
	f.rec("t_cannon", press(btn) + [["at", o + at + Vector3(0, 6, 0), 280]])
	f.rec("x_cannonball", [["at", o + at + Vector3(4, 6, 0), 300]] + press(btn) + [["at", o + breech + up * 1.2, 280]])
	f.shared["cannon_btn"] = btn
	f.shared["cannon_wait"] = o + at + Vector3(0, 6, 0)


## THE BIG ONE: a gumball machine the size of a house. Rattle it.
func big_machine(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.taper(at, 1.0, 1.3, C.RED)
	k.col_based("taper", at, 1.0, 1.3)
	k.cyl(at + Vector3(0, 1.3, 0), 0.7, 0.12, Color(0.8, 0.8, 0.85))
	var gc = at + Vector3(0, 2.4, 0)
	k.sph(gc, 1.1, Color(0.85, 0.95, 1.0, 0.3), false, "glass")
	k.col_sph(gc, 1.1)
	k.cyl(gc + Vector3(0, 1.05, 0), 0.35, 0.16, C.RED)
	k.box(at + Vector3(0, 0.45, 0.95), Vector3(0.5, 0.4, 0.2), C.LICORICE, true)
	var xfs: Array = []
	var home: Array = []
	for i in 16:
		var a = i * 2.4
		var p = o + gc + Vector3(cos(a) * (0.3 + 0.04 * (i % 5)), -0.7 + 0.12 * (i % 6), sin(a) * (0.3 + 0.04 * (i % 5)))
		home.append(p)
		xfs.append(Transform3D(Basis().scaled(Vector3.ONE * 0.3), p))
	var mm = T.multi("sph", xfs, C.BRIGHTS, 110.0)
	var st = {"shake": 0.0, "t": 0.0, "n": 0}
	T.button(o + gc, 1.18, func(_pt):
		st.shake = 1.0
		st.n += 1
		T.snd("clatter", o + gc, 2.0, 0.7 + 0.1 * st.n, 60.0)
		if st.n % 3 == 0:
			isl.brk._loose_ball(city.to_world(o + at + Vector3(0, 0.5, 1.2)), Vector3(0, 0, 1), C.BRIGHTS[st.n % 7], 0.16, true)
			T.snd("pop", o + at, 2.0, 0.6, 60.0)
			T.egg("t_gumball_rattle")
		else:
			T.say("Rattle rattle. %d more." % (3 - st.n % 3)))
	T.anim(o + gc, 60.0, func(delta: float):
		if st.shake <= 0.0:
			return
		st.shake = maxf(0.0, st.shake - delta)
		st.t += delta
		for i in 16:
			var j = Vector3(sin(st.t * 43.0 + i), absf(sin(st.t * 31.0 + i * 2.0)), cos(st.t * 37.0 + i * 3.0)) * (0.09 * st.shake)
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.3), home[i] + j)))
	f.tag(isl, "THE BIG ONE\nrattle firmly. three times.", at + Vector3(0, 4.2, 0), 26.0)
	f.rec("t_gumball_rattle", press(o + gc + Vector3(1.0, 0, 0.5)) + press(o + gc + Vector3(1.0, 0, 0.5)) + press(o + gc + Vector3(1.0, 0, 0.5)))


## A birthday cake nobody has claimed. Blow out all eight candles with your
## downwash before the first one relights.
func candles(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.9)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.disc(at, 1.5, 0.7, C.PINK)
	k.disc(at + Vector3(0, 0.7, 0), 1.56, 0.12, C.FROST)
	k.col_cyl(at, 1.56, 0.82)
	var flames: Array = []
	var fx: Array = []
	for i in 8:
		var q = at + dir(TAU * i / 8.0) * 1.05 + Vector3(0, 0.82, 0)
		k.cane(q, q + Vector3(0, 0.45, 0), 0.05, 0.15, true, C.BRIGHTS[i % 7])
		k.col_cyl(q, 0.05, 0.45)
		fx.append(Transform3D(Basis().scaled(Vector3(0.13, 0.26, 0.13)), o + q + Vector3(0, 0.58, 0)))
		flames.append({"i": i, "p": o + q + Vector3(0, 0.58, 0), "out": 0.0})
	var fm = T.multi("cone", fx, [Color(1.0, 0.85, 0.3)], 45.0, "glow")
	var c0: Vector3 = o + at + Vector3(0, 1.4, 0)
	T.phys(c0, 10.0, func(_p0: Vector3, p1: Vector3, delta: float):
		var lit = 0
		for fl in flames:
			if fl.out > 0.0:
				fl.out -= delta
				if fl.out <= 0.0:
					fm.set_instance_transform(fl.i, fx[fl.i])
				continue
			var rel: Vector3 = p1 - fl.p
			if Vector2(rel.x, rel.z).length() < 0.42 and rel.y > 0.05 and rel.y < 1.5:
				fl.out = 18.0
				fm.set_instance_transform(fl.i, Transform3D(Basis().scaled(Vector3.ZERO), fl.p))
				T.snd("pop", fl.p, -6.0, 1.9, 30.0)
			else:
				lit += 1
		if lit == 0:
			T.egg("t_candles"))
	f.tag(isl, "HAPPY BIRTHDAY, SOMEBODY\n(blow them out. make a wish.)", at + Vector3(0, 2.6, 0))
	var steps: Array = []
	for fl in flames:
		steps.append(["at", fl.p + Vector3(0, 0.5, 0), 8])
	f.rec("t_candles", steps)


## A turnstile that counts. Nobody has ever needed one up here.
func turnstile(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.3)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	for s in [-1.0, 1.0]:
		k.cane(at + bs.x * (s * 0.75), at + bs.x * (s * 0.75) + Vector3(0, 1.25, 0), 0.1, 0.3)
		k.col_cyl(at + bs.x * (s * 0.75), 0.1, 1.25)
		k.sph(at + bs.x * (s * 0.75) + Vector3(0, 1.32, 0), 0.14, C.GOLD)
	var pv = T.pivot(o + at + bs.x * -0.75 + Vector3(0, 0.8, 0), yaw)
	var arms = func(bits):
		for i in 3:
			var a = TAU * i / 3.0
			bits.tube(Vector3.ZERO, Vector3(cos(a), 0, sin(a)) * 1.3, 0.035, C.FROST)
	T.bits_node(arms, Vector3.ZERO, 40.0, pv)
	var lab = f.plate(isl, "VISITORS TODAY: 0", at + Vector3(0, 1.75, 0), yaw, 16.0, 0.003)
	var st = {"w": 0.0, "n": 0}
	var c0: Vector3 = o + at + Vector3(0, 0.75, 0)
	f.ring(c0, bs.z, 0.62, func(sgn: float, _speed: float):
		st.w = 9.0 * sgn
		st.n += 1
		lab.text = "VISITORS TODAY: %d" % st.n
		T.snd("clatter", c0, -4.0, 1.5, 40.0)
		if st.n >= 3:
			T.egg("t_turnstile"))
	T.anim(c0, 35.0, func(delta: float):
		if absf(st.w) > 0.05:
			st.w *= exp(-2.0 * delta)
			pv.rotate_y(st.w * delta))
	var steps: Array = []
	for i in 3:
		steps.append(["at", c0 + bs.z * 1.2, 30])
		steps.append(["fly", c0 + bs.z * 1.2, c0 - bs.z * 1.2, 3.0])
	f.rec("t_turnstile", steps)


## Form 27-B must be stamped. Land on the stamp. (There are three desks:
## finds_hard.gd wants them done in the right order.)
func stamp(isl: Dictionary, at: Vector3, idx: int, letter: String) -> void:
	at = f.spot(isl, at, 1.4)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.box(at + Vector3(0, 0.38, 0), Vector3(1.7, 0.76, 1.1), C.WAFER, false, "matte")
	k.col_box(at + Vector3(0, 0.38, 0), Vector3(1.7, 0.76, 1.1))
	k.box(at + Vector3(0, 0.775, 0), Vector3(0.9, 0.02, 0.7), C.FROST, true, "matte")
	k.cane(at + Vector3(-0.75, 0.76, -0.4), at + Vector3(-0.75, 2.35, -0.4), 0.06, 0.3)
	k.col_cyl(at + Vector3(-0.75, 0.76, -0.4), 0.06, 1.6)
	k.tube(at + Vector3(-0.75, 2.35, -0.4), at + Vector3(0, 2.3, 0), 0.05, C.FROST)
	k.cyl(at + Vector3(0, 2.22, 0), 0.5, 0.1, C.RED)
	k.col_cyl(at + Vector3(0, 2.22, 0), 0.5, 0.1)
	var mk = func(bits):
		bits.cyl(Vector3(0, 0.25, 0), 0.07, 0.5, C.WAFER)
		bits.box(Vector3(0, 0.12, 0), Vector3(0.6, 0.24, 0.42), C.CHOC)
		bits.box(Vector3(0, -0.01, 0), Vector3(0.62, 0.03, 0.44), C.RED)
	var head = T.bits_node(mk, o + at + Vector3(0, 1.5, 0), 40.0)
	var ink = f.plate(isl, "APPROVED", at + Vector3(0, 0.80, 0), 0.0, 9.0, 0.0034, Color(0.9, 0.1, 0.15))
	ink.rotation.x = -PI * 0.5
	ink.visible = false
	f.plate(isl, "FORM 27-B, COPY %s\nrequest to exist (insect)" % letter, at + Vector3(0, 0.45, 0.56), 0.0, 9.0, 0.002)
	f.tag(isl, "FORM 27-B (%s)\nland on the stamp to approve" % letter, at + Vector3(0, 3.0, 0), 18.0, 0.003)
	var top: Vector3 = o + at + Vector3(0, 2.42, 0)
	f.perch(top, 0.5, 0.5, func():
		var tw = T.create_tween()
		tw.tween_property(head, "position:y", o.y + at.y + 0.82, 0.12)
		tw.tween_callback(func():
			ink.visible = true
			T.snd("tonk", top, 2.0, 0.5, 50.0))
		tw.tween_property(head, "position:y", o.y + at.y + 1.5, 0.5)
		T.egg("t_stamp")
		T.emit("stamped", idx))
	f.shared["stamp_%d" % idx] = top
	if idx == 0:
		f.rec("t_stamp", [["at", top, 50]])


# --- Cocoa Falls --------------------------------------------------------------------

## The jelly-mould maze: five cells by five of wobbling jelly, with a jelly
## roof. The cherry is in the middle. (A new maze every... no. Same maze.)
func maze(isl: Dictionary, at: Vector3, yaw: float) -> void:
	var n := 5
	var cell := 1.15
	var h := 1.3
	at = f.spot(isl, at, n * cell * 0.72 + 0.6)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	var rng = RandomNumberGenerator.new()
	rng.seed = 0x3A2E
	# Recursive backtracker from the middle. open_e[r][c]: no wall east of
	# (r, c); open_s[r][c]: none south of it.
	var open_e: Array = []
	var open_s: Array = []
	var seen: Array = []
	var from := {}
	for r in n:
		open_e.append([false, false, false, false, false])
		open_s.append([false, false, false, false, false])
		seen.append([false, false, false, false, false])
	var stack: Array = [Vector2i(2, 2)]
	seen[2][2] = true
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var opts: Array = []
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: Vector2i = cur + d
			if nx.x >= 0 and nx.x < n and nx.y >= 0 and nx.y < n and not seen[nx.y][nx.x]:
				opts.append(nx)
		if opts.is_empty():
			stack.pop_back()
			continue
		var nxt: Vector2i = opts[rng.randi() % opts.size()]
		if nxt.x != cur.x:
			open_e[cur.y][mini(cur.x, nxt.x)] = true
		else:
			open_s[mini(cur.y, nxt.y)][cur.x] = true
		seen[nxt.y][nxt.x] = true
		from[nxt] = cur
		stack.append(nxt)
	var half = n * cell * 0.5
	var jelly = Color(0.95, 0.2, 0.35, 0.5)
	var lime = Color(0.4, 0.9, 0.35, 0.5)
	var centre = func(cx: int, cy: int) -> Vector3:
		return at + bs * Vector3(-half + (cx + 0.5) * cell, 0, -half + (cy + 0.5) * cell)
	var wall = func(c: Vector3, along_x: bool, col: Color):
		var wb = bs if along_x else bs * Kit.yaw(PI * 0.5)
		k.box(c + Vector3(0, h * 0.5, 0), Vector3(cell + 0.1, h, 0.1), col, false, "glass", wb)
		k.col_box(c + Vector3(0, h * 0.5, 0), Vector3(cell + 0.1, h, 0.1), wb)
	for r in n:
		for c in n:
			var m: Vector3 = centre.call(c, r)
			if c < n - 1 and not open_e[r][c]:
				wall.call(m + bs.x * (cell * 0.5), false, jelly if (r + c) % 2 == 0 else lime)
			if r < n - 1 and not open_s[r][c]:
				wall.call(m + bs.z * (cell * 0.5), true, lime if (r + c) % 2 == 0 else jelly)
			if r == 0:
				wall.call(m - bs.z * (cell * 0.5), true, jelly)
			if r == n - 1 and c != 0:        # the way in: south of the bottom-left cell
				wall.call(m + bs.z * (cell * 0.5), true, jelly)
			if c == 0:
				wall.call(m - bs.x * (cell * 0.5), false, lime)
			if c == n - 1:
				wall.call(m + bs.x * (cell * 0.5), false, lime)
	k.box(at + Vector3(0, h + 0.04, 0), Vector3(n * cell + 0.1, 0.08, n * cell + 0.1), Color(1.0, 0.75, 0.3, 0.35), false, "glass", bs)
	k.col_box(at + Vector3(0, h + 0.04, 0), Vector3(n * cell + 0.1, 0.08, n * cell + 0.1), bs)
	var goal: Vector3 = centre.call(2, 2)
	k.sph(goal + Vector3(0, 0.3, 0), 0.26, C.RED, true)
	k.tube(goal + Vector3(0, 0.5, 0), goal + Vector3(0.1, 0.8, 0.04), 0.02, Color(0.3, 0.5, 0.15), true)
	var door: Vector3 = centre.call(0, n - 1) + bs.z * (cell * 0.5 + 0.9)
	k.cane(door + bs.x * 0.7, door + bs.x * 0.7 + Vector3(0, 1.6, 0), 0.05, 0.3, true)
	f.tag(isl, "JELLY MAZE\nway in. the cherry is in the middle.", door + Vector3(0, 2.0, 0), 20.0, 0.003)
	T.egg_zone("t_maze", o + goal + Vector3(0, 0.6, 0), 0.5)
	# The way through, for the tests: back along the tree from the door cell.
	var path: Array = [Vector2i(0, n - 1)]
	while path[path.size() - 1] != Vector2i(2, 2):
		path.append(from[path[path.size() - 1]])
	var steps: Array = [["at", o + door + Vector3(0, 0.6, 0), 20]]
	var prev: Vector3 = o + door + Vector3(0, 0.6, 0)
	for cc in path:
		var q: Vector3 = o + centre.call(cc.x, cc.y) + Vector3(0, 0.6, 0)
		steps.append(["clear", prev, q])
		steps.append(["fly", prev, q, 2.5])
		prev = q
	steps.append(["at", prev, 30])
	f.rec("t_maze", steps)


static var _sheep_mesh: ArrayMesh = null

## Three candy-floss sheep and a pen. They run from the drone, so get behind
## them. (The Glonk who used to do this retired to bubbles.)
func sheep(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 4.4)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var pen = at + Vector3(2.7, 0, 0)
	for i in 9:
		var a = TAU * (i + 2.5) / 12.0 - PI * 0.5
		var q = pen + dir(a) * 1.35
		k.cane(q, q + Vector3(0, 0.6, 0), 0.05, 0.2, true)
		k.col_cyl(q, 0.05, 0.6)
		if i > 0:
			var q0 = pen + dir(TAU * (i + 1.5) / 12.0 - PI * 0.5) * 1.35
			k.tube(q0 + Vector3(0, 0.45, 0), q + Vector3(0, 0.45, 0), 0.025, C.FROST, true)
	k.disc(pen, 1.3, 0.03, C.MINT.lightened(0.3), true, "matte")
	if _sheep_mesh == null:
		var bits = Breakables.MeshBits.new()
		for q in [[0, 0.0, 0, 1.3], [0.6, -0.1, 0.1, 1.0], [-0.6, -0.1, -0.1, 1.05], [0.2, 0.3, 0.2, 0.9], [-0.3, 0.3, -0.2, 0.85]]:
			bits.sph(Vector3(q[0], q[1] + 0.9, q[2]) * 0.42, Vector3.ONE * q[3] * 0.42, C.PINK.lightened(0.55))
		bits.sph(Vector3(0.5, 0.42, 0), Vector3(0.26, 0.24, 0.22), C.CHOC)
		for e in [-1.0, 1.0]:
			bits.sph(Vector3(0.56, 0.47, 0.09 * e), Vector3.ONE * 0.05, Color.WHITE)
			for x in [-0.2, 0.22]:
				bits.cyl(Vector3(x, 0, 0.12 * e), 0.035, 0.24, C.CHOC)
		_sheep_mesh = bits.commit()
	var flock: Array = []
	for i in 3:
		var p0 = o + at + dir(2.0 + i * 2.1) * 2.2 + Vector3(-1.0, 0, 0)
		var n = T.dyn(_sheep_mesh, p0, Vector3.ONE, Color.WHITE, "candy", 90.0)
		n.material_override = T.vmat()
		flock.append({"node": n, "p": p0, "home": p0, "v": Vector3.ZERO, "in": false, "ph": i * 2.0})
	var c0: Vector3 = o + at
	var pc: Vector3 = o + pen
	var st = {"t": 0.0, "rest": 0.0}
	T.anim(c0, 45.0, func(delta: float):
		st.t += delta
		var dp: Vector3 = city.dpos()
		if st.rest > 0.0:
			st.rest -= delta
			if st.rest <= 0.0:
				for s in flock:
					s["in"] = false
					s.p = s.home
			return
		var penned = 0
		for s in flock:
			var n: MeshInstance3D = s.node
			if s["in"]:
				penned += 1
				n.position = s.p + Vector3(0, absf(sin(st.t * 6.0 + s.ph)) * 0.05, 0)
				continue
			var away: Vector3 = s.p - dp
			away.y = 0.0
			var want = Vector3.ZERO
			if away.length() < 3.4 and absf(dp.y - c0.y) < 3.0 and away.length() > 0.01:
				want = away.normalized() * (1.2 + 2.2 * (1.0 - away.length() / 3.4))
			s.v = (s.v as Vector3).lerp(want, 1.0 - exp(-6.0 * delta))
			var q: Vector3 = s.p + s.v * delta
			var out = q - c0
			if out.length() > 4.1:
				q = c0 + out.normalized() * 4.1
			s.p = q
			if (s.v as Vector3).length() > 0.2:
				n.rotation.y = atan2(-s.v.z, s.v.x)
			n.position = q + Vector3(0, absf(sin(st.t * 9.0 + s.ph)) * 0.09 * minf((s.v as Vector3).length(), 1.0), 0)
			if q.distance_to(pc) < 0.95:
				s["in"] = true
				s.p = pc + dir(s.ph) * 0.5
				T.snd("eep", s.p, -2.0, 1.5, 40.0)
		if penned == 3:
			st.rest = 45.0
			T.say("All three sheep penned. They will have forgotten why in a minute.")
			T.egg("t_sheep"))
	f.tag(isl, "FLOSS FLOCK\nplease return sheep to pen", pen + Vector3(0, 1.7, 0), 20.0, 0.003)
	var herd = func():
		for s in flock:
			if not s["in"]:
				var back: Vector3 = s.p - pc
				back.y = 0.0
				return s.p + back.normalized() * 1.3 + Vector3(0, 0.5, 0)
		return c0 + Vector3(0, 3, 0)
	f.rec("t_sheep", [["at", c0 + Vector3(0, 4, 0), 20], ["track", herd, 2400]])


## A patch of pop rocks. Skim it: every one that goes off kicks you up.
## All twelve before the first one grows back.
func poprocks(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 2.9)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.disc(at, 2.7, 0.04, Color(0.25, 0.2, 0.3), true, "matte")
	var xfs: Array = []
	var rocks: Array = []
	var rng = RandomNumberGenerator.new()
	rng.seed = 0x909
	for i in 12:
		var q = o + at + dir(i * 2.4) * (0.5 + 0.17 * i) + Vector3(0, 0.04, 0)
		var s = rng.randf_range(0.28, 0.42)
		var xf = Transform3D(Basis(Vector3.UP, i * 1.3).scaled(Vector3(s, s * 1.5, s)), q + Vector3(0, s * 0.75, 0))
		xfs.append(xf)
		rocks.append({"p": q, "xf": xf, "out": 0.0})
	var mm = T.multi("cone", xfs, C.BRIGHTS, 70.0, "glow")
	var c0: Vector3 = o + at
	T.phys(c0, 12.0, func(_p0: Vector3, p1: Vector3, delta: float):
		var live = 0
		for i in 12:
			var r: Dictionary = rocks[i]
			if r.out > 0.0:
				r.out -= delta
				if r.out <= 0.0:
					mm.set_instance_transform(i, r.xf)
				continue
			var rel: Vector3 = p1 - r.p
			if Vector2(rel.x, rel.z).length() < 0.5 and rel.y > -0.2 and rel.y < 1.0:
				r.out = 22.0
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), r.p))
				T.snd("pop", r.p, 2.0, randf_range(1.1, 1.9), 50.0)
				T.burst(r.p + Vector3(0, 0.3, 0), C.BRIGHTS[i % 7], 12, 0.06, 4.0)
				var v: Vector3 = city.drone.linear_velocity
				T.fling(Vector3(v.x, maxf(v.y, 0.0) + 3.2, v.z))
			else:
				live += 1
		if live == 0:
			T.egg("t_poprocks"))
	f.shared["poprocks"] = {"c": c0, "all": func():
		for i in 12:
			if rocks[i].out <= 0.0:
				rocks[i].out = 22.0
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), rocks[i].p))
				T.burst(rocks[i].p + Vector3(0, 0.3, 0), C.BRIGHTS[i % 7], 12, 0.06, 4.0)
		T.snd("pop", c0, 6.0, 1.2, 80.0)}
	f.tag(isl, "POP ROCK PATCH\ndanger: delicious", at + Vector3(0, 1.8, 0), 20.0, 0.003)
	var steps: Array = []
	for r in rocks:
		steps.append(["at", r.p + Vector3(0, 0.4, 0), 5])
	f.rec("t_poprocks", steps)


## Limbo: under the licorice bar, three times, lower each time.
func limbo(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.0)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	var heights = [1.3, 0.85, 0.5]
	for s in [-1.0, 1.0]:
		k.cane(at + bs.x * (s * 1.5), at + bs.x * (s * 1.5) + Vector3(0, 1.9, 0), 0.08, 0.3)
		k.col_cyl(at + bs.x * (s * 1.5), 0.08, 1.9)
	var bar = T.dyn("cyl", o + at + Vector3(0, heights[0], 0), Vector3(0.07, 3.0, 0.07), C.LICORICE, "candy", 60.0)
	bar.basis = Kit.up_basis(bs.x) * Basis.from_scale(Vector3(0.07, 3.0, 0.07))
	var st = {"lv": 0, "rest": 0.0, "cd": 0.0}
	var c0: Vector3 = o + at
	T.phys(c0, 12.0, func(p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		if st.rest > 0.0:
			st.rest -= delta
			if st.rest <= 0.0:
				st.lv = 0
				bar.position.y = c0.y + heights[0]
			return
		var s0 = (p0 - c0).dot(bs.z)
		var s1 = (p1 - c0).dot(bs.z)
		if s0 * s1 > 0.0 or s0 == s1 or st.cd > 0.0:
			return
		var hit: Vector3 = p0.lerp(p1, s0 / (s0 - s1)) - c0
		if absf(hit.dot(bs.x)) > 1.4 or hit.y < 0.0 or hit.y > 2.6:
			return
		st.cd = 0.6
		if hit.y > heights[st.lv]:
			T.say("That was over. Limbo goes under.")
			return
		st.lv += 1
		T.snd("tonk", c0, 0.0, 1.0 + 0.3 * st.lv, 40.0)
		if st.lv >= 3:
			st.rest = 8.0
			T.say("How low can an insect go? %d centimetres." % int(heights[2] * 100.0))
			T.egg("t_limbo")
		else:
			T.create_tween().tween_property(bar, "position:y", c0.y + heights[st.lv], 0.4))
	f.tag(isl, "LIMBO\nunder the bar. it gets lower.", at + Vector3(0, 2.5, 0), 20.0, 0.003)
	var steps: Array = []
	for i in 3:
		var y = heights[i] * 0.5
		steps.append(["at", c0 + bs.z * 1.2 + Vector3(0, y, 0), 45])
		steps.append(["fly", c0 + bs.z * 1.2 + Vector3(0, y, 0), c0 - bs.z * 1.2 + Vector3(0, y, 0), 3.0])
	f.rec("t_limbo", steps)


# --- Gingerbread Row ----------------------------------------------------------------

## Free fondue. Dip the drone: it comes out coated for a minute.
func fondue(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.9)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var copper = Color(0.85, 0.5, 0.25)
	for i in 3:
		var a = TAU * i / 3.0
		k.tube(at + dir(a) * 1.2, at + dir(a) * 0.9 + Vector3(0, 0.5, 0), 0.06, C.LICORICE)
		k.col_tube(at + dir(a) * 1.2, at + dir(a) * 0.9 + Vector3(0, 0.5, 0), 0.06)
	k.sph(at + Vector3(0, 0.22, 0), Vector3(0.5, 0.3, 0.5), Color(1.0, 0.6, 0.2), true, "glow")
	f.drum(k, at + Vector3(0, 0.5, 0), 1.3, 1.1, copper, 10, [], 0.14, "candy", false, true)
	k.torus(at + Vector3(0, 1.6, 0), 1.32, copper.lightened(0.2), false, "candy", Basis(), false, 0.6)
	city.flow_disc(isl.root, at + Vector3(0, 1.35, 0), 1.16)
	for i in 2:
		var q = at + dir(0.8 + i * 2.6) * 1.75
		k.tube(q, q + Vector3(0, 1.5, 0) - dir(0.8 + i * 2.6) * 0.5, 0.025, C.WAFER, true)
		k.cyl(q + Vector3(0, 1.4, 0) - dir(0.8 + i * 2.6) * 0.47, 0.13, 0.2, C.FROST, true)
	f.tag(isl, "FREE FONDUE\ndip yourself. (coat lasts one minute)", at + Vector3(0, 2.7, 0))
	var dip: Vector3 = o + at + Vector3(0, 1.0, 0)
	T.zone(dip, 0.6, func():
		coat(60.0)
		T.snd("pop", dip, 0.0, 0.4, 40.0)
		T.burst(dip + Vector3(0, 0.4, 0), C.CHOC, 14, 0.07, 2.0)
		if T.found("t_fondue"):
			T.say("Re-dipped. Sixty more seconds of chocolate.")
		T.egg("t_fondue"))
	f.rec("t_fondue", [["clear", dip + Vector3(0, 2.0, 0), dip], ["at", dip, 30]])
	f.shared["fondue"] = dip


## Chocolate-coats the drone for `seconds` (a shell on the drone itself).
func coat(seconds: float) -> void:
	var d: Node3D = city.drone
	var shell = d.get_node_or_null("fondue_coat")
	if shell == null:
		shell = MeshInstance3D.new()
		shell.name = "fondue_coat"
		shell.mesh = Kit.mesh("sph")
		shell.scale = Vector3(0.15, 0.07, 0.15)
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(0.3, 0.16, 0.08)
		m.roughness = 0.1
		m.metallic_specular = 0.9
		shell.material_override = m
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		d.add_child(shell)
	shell.visible = true
	shell.set_meta("sprinkled", false)
	f.shared["coat_until"] = T.clock() + seconds
	var token = int(f.shared.get("coat_token", 0)) + 1
	f.shared["coat_token"] = token
	city.get_tree().create_timer(seconds, false).timeout.connect(func():
		if int(f.shared.get("coat_token", 0)) == token and is_instance_valid(shell):
			shell.visible = false
			city.toast("The chocolate has set and flaked off. You are an insect again."))


## Test your strength: hit the marshmallow as hard as you dare.
func hammer(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.6)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var tower = at + Vector3(0, 0, -0.9)
	k.box(tower + Vector3(0, 3.0, 0), Vector3(0.7, 6.0, 0.12), C.FROST, false, "candy")
	k.col_box(tower + Vector3(0, 3.0, 0), Vector3(0.7, 6.0, 0.12))
	for i in 6:
		k.box(tower + Vector3(0, 0.8 + i * 0.9, 0.07), Vector3(0.6, 0.06, 0.02), C.BRIGHTS[i % 7], true, "glow")
	k.dome(tower + Vector3(0, 6.0, 0), 0.45, 0.5, C.GOLD)
	k.col_sph(tower + Vector3(0, 6.15, 0), 0.42)
	k.cyl(at, 0.75, 0.25, C.CHOC, false, "matte")
	k.col_cyl(at, 0.75, 0.25)
	var pad = T.dyn("cyl", o + at + Vector3(0, 0.5, 0), Vector3(1.3, 0.5, 1.3), C.PINK.lightened(0.3), "candy", 80.0)
	var puck = T.dyn("sph", o + tower + Vector3(0, 0.5, 0.2), Vector3.ONE * 0.3, C.RED, "candy", 80.0)
	var lab = f.plate(isl, "", tower + Vector3(0, 1.2, 0.5), 0.0, 14.0, 0.003)
	var ranks = ["Intern", "Postgraduate", "Lecturer", "Senior Lecturer", "Professor"]
	var c0: Vector3 = o + at + Vector3(0, 0.5, 0)
	var st = {"cd": 0.0, "sq": 0.0}
	T.phys(c0, 12.0, func(p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var rel: Vector3 = p1 - c0
		if st.cd > 0.0 or Vector2(rel.x, rel.z).length() > 0.65 or rel.y > 0.3 or rel.y < -0.3:
			return
		var down: float = maxf((p0.y - p1.y) / maxf(delta, 0.001), -city._last_vel.y)
		if down < 1.0:
			return
		st.cd = 1.2
		st.sq = 1.0
		var v: Vector3 = city.drone.linear_velocity
		T.fling(Vector3(v.x * 0.5, clampf(down * 0.35, 1.5, 4.0), v.z * 0.5))
		var k01 = clampf(down / 7.0, 0.0, 1.0)
		var tw = T.create_tween()
		tw.tween_property(puck, "position:y", o.y + tower.y + 0.5 + 5.2 * k01, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(puck, "position:y", o.y + tower.y + 0.5, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		T.snd("pop", c0, 2.0, 0.5, 50.0)
		if k01 >= 1.0:
			lab.text = "DING!\nRank: Head of Department"
			T.snd("tonk", o + tower + Vector3(0, 6, 0), 6.0, 1.7, 120.0)
			T.emit("bell", "hammer")
			T.egg("t_hammer")
		else:
			lab.text = "%.1f m/s\nRank: %s" % [down, ranks[mini(int(k01 * 5.0), 4)]])
	T.anim(c0, 50.0, func(delta: float):
		if st.sq <= 0.0:
			return
		st.sq = maxf(0.0, st.sq - delta * 2.5)
		pad.scale = Vector3(1.3 * (1.0 + 0.3 * st.sq), 0.5 * (1.0 - 0.5 * st.sq), 1.3 * (1.0 + 0.3 * st.sq)))
	f.tag(isl, "TEST YOUR STRENGTH\ndrop on the marshmallow. hard. (7 m/s rings the bell)", at + Vector3(0, 7.2, -0.9), 30.0)
	f.rec("t_hammer", [["at", c0 + Vector3(0, 3.5, 0), 20], ["fly", c0 + Vector3(0, 3.5, 0), c0 + Vector3(0, 0.1, 0), 8.0], ["wait", 20]])
	f.shared["hammer"] = c0


## Whack-a-worm: five holes, one gummy worm. Five whacks.
func whack(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.8)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.box(at + Vector3(0, 0.3, 0), Vector3(2.6, 0.6, 1.9), C.LILAC.darkened(0.2), false, "candy")
	k.col_box(at + Vector3(0, 0.3, 0), Vector3(2.6, 0.6, 1.9))
	var holes: Array = []
	for i in 5:
		var q = at + Vector3(-0.85 + (i % 3) * 0.85 + (0.42 if i >= 3 else 0.0), 0.6, -0.4 if i < 3 else 0.45)
		k.cyl(q, 0.26, 0.02, C.LICORICE, true, "matte")
		holes.append(o + q)
	var mk = func(bits):
		for j in 4:
			bits.sph(Vector3(0, 0.1 + j * 0.16, 0), Vector3(0.3, 0.22, 0.3), C.BRIGHTS[(j * 2) % 7])
		for e in [-1.0, 1.0]:
			bits.sph(Vector3(0.07 * e, 0.62, 0.12), Vector3.ONE * 0.06, Color.WHITE)
	var worm = T.bits_node(mk, holes[0] + Vector3(0, -0.8, 0), 50.0)
	var st = {"i": 0, "t": 0.0, "up": false, "n": 0, "wait": 1.0}
	var c0: Vector3 = o + at + Vector3(0, 0.8, 0)
	T.anim(c0, 22.0, func(delta: float):
		if not st.up:
			st.wait -= delta
			worm.position.y = move_toward(worm.position.y, c0.y - 1.0, delta * 4.0)
			if st.wait <= 0.0:
				st.i = (st.i + 1 + randi() % 4) % 5
				st.up = true
				st.t = 1.7
				worm.position = holes[st.i] + Vector3(0, -0.8, 0)
			return
		st.t -= delta
		worm.position.y = move_toward(worm.position.y, c0.y - 0.2, delta * 5.0)
		var hit = city.dpos().distance_to(worm.position + Vector3(0, 0.45, 0)) < 0.4 and city.drone.linear_velocity.length() > 0.4
		if hit or st.t <= 0.0:
			st.up = false
			st.wait = 0.6
			if hit:
				st.n += 1
				T.snd("eep", worm.position, 0.0, 1.3, 40.0)
				T.burst(worm.position + Vector3(0, 0.5, 0), C.BRIGHTS[st.n % 7], 10, 0.05, 2.0)
				if st.n == 5:
					T.say("Five whacks. The worm would like it noted that it has feelings.")
					T.egg("t_whack"))
	f.tag(isl, "WHACK-A-WORM\nfive whacks wins", at + Vector3(0, 1.9, 0), 20.0, 0.003)
	var chase = func():
		if st.up and worm.position.y > c0.y - 0.5:
			return worm.position + Vector3(0, 0.45 + 0.25 * sin(T.clock() * 30.0), 0)
		return c0 + Vector3(0, 1.2 + 0.2 * sin(T.clock() * 30.0), 0)
	f.rec("t_whack", [["at", c0 + Vector3(0, 1.5, 0), 30], ["track", chase, 2400]])


## The Complaint Typewriter. Every key types the next bit of the letter.
func typewriter(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.9)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	k.box(at + Vector3(0, 0.35, 0), Vector3(2.5, 0.7, 1.5), C.LICORICE, false, "candy", bs)
	k.col_box(at + Vector3(0, 0.35, 0), Vector3(2.5, 0.7, 1.5), bs)
	k.box(at + bs * Vector3(0, 1.45, -0.62), Vector3(1.9, 1.5, 0.06), C.FROST, false, "matte", bs)
	k.col_box(at + bs * Vector3(0, 1.45, -0.62), Vector3(1.9, 1.5, 0.06), bs)
	k.cyl(at + bs * Vector3(-1.15, 0.78, -0.62), 0.14, 2.3, C.CHOC, true, "candy", Kit.up_basis(bs.x))
	var lab = f.plate(isl, "", at + bs * Vector3(0, 1.5, -0.57), yaw, 18.0, 0.0036, Color(0.2, 0.1, 0.16))
	lab.outline_size = 0
	var letter = "DEAR SIR OR INSECT,\nYOU ARE LOUD.\nPLEASE BE LESS.\nYOURS, A GLONK"
	var st = {"n": 0}
	var chunk = int(ceil(letter.length() / 8.0))
	var first = Vector3.ZERO
	for i in 8:
		var q = at + bs * Vector3(-0.9 + (i % 4) * 0.6, 0.7, 0.05 + (i / 4) * 0.42)
		k.cyl(q, 0.17, 0.09, C.FROST, true)
		k.cyl(q + Vector3(0, 0.09, 0), 0.13, 0.015, C.BRIGHTS[i % 7], true)
		if i == 5:
			first = o + q + Vector3(0, 0.12, 0)
		T.button(o + q + Vector3(0, 0.12, 0), 0.2, func(pt):
			if st.n >= 8:
				st.n = 0
			st.n += 1
			lab.text = letter.substr(0, mini(st.n * chunk, letter.length()))
			T.snd("clatter", pt, -4.0, 2.2, 30.0)
			if st.n == 8:
				T.snd("tonk", pt, 2.0, 2.4, 50.0)
				T.say("Ding. The complaint is typed. It is about you.")
				T.egg("t_typewriter"), false, 0.4)
	f.shared["typewriter"] = o + at + bs * Vector3(0.9, 0.95, 0.2)
	f.tag(isl, "COMPLAINT TYPEWRITER\nbump the keys", at + Vector3(0, 2.7, 0), 20.0, 0.003)
	var steps: Array = []
	for i in 8:
		steps.append(["at", first + Vector3(0, 0.7, 0), 36])
		steps.append(["fly", first + Vector3(0, 0.7, 0), first, 2.0])
	f.rec("t_typewriter", steps)


## The one-armed bandit. The house always wins. Nearly always.
func slots(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	k.box(at + Vector3(0, 1.15, 0), Vector3(1.9, 2.3, 0.9), C.RED, false, "candy", bs)
	k.col_box(at + Vector3(0, 1.15, 0), Vector3(1.9, 2.3, 0.9), bs)
	k.box(at + bs * Vector3(0, 1.5, 0.44), Vector3(1.7, 0.7, 0.06), C.LICORICE, true, "matte", bs)
	k.box(at + bs * Vector3(0, 0.6, 0.5), Vector3(0.9, 0.2, 0.2), C.GOLD, true, "candy", bs)
	var sym = [C.RED, C.LEMON, C.MINT, C.LILAC]
	var names = ["cherry", "lemon", "mint", "grape"]
	var reels: Array = []
	for i in 3:
		reels.append(T.dyn("sph", o + at + bs * Vector3(-0.55 + i * 0.55, 1.5, 0.5), Vector3.ONE * 0.42, sym[i], "candy", 50.0))
	var knob = at + bs * Vector3(1.3, 2.0, 0.1)
	k.tube(at + bs * Vector3(0.95, 1.1, 0.1), knob, 0.05, C.FROST)
	k.col_tube(at + bs * Vector3(0.95, 1.1, 0.1), knob, 0.05)
	k.sph(knob, 0.2, C.GOLD)
	var table = [[1, 2, 0], [2, 2, 1], [0, 1, 1], [3, 0, 2], [1, 3, 3], [2, 0, 0]]
	var st = {"n": 0, "spin": 0.0, "out": [0, 1, 2], "tick": 0.0}
	T.button(o + knob, 0.28, func(_pt):
		if st.spin > 0.0:
			return
		st.n += 1
		st.out = [0, 0, 0] if st.n % 7 == 0 else table[st.n % 6]
		st.spin = 2.0
		T.snd("clatter", o + knob, 0.0, 1.2, 40.0)
		T.egg("t_slots"))
	T.anim(o + at, 40.0, func(delta: float):
		if st.spin <= 0.0:
			return
		st.spin -= delta
		st.tick -= delta
		if st.tick <= 0.0 or st.spin <= 0.0:
			st.tick = 0.07
			for i in 3:
				var stopped = st.spin < (2 - i) * 0.5
				(reels[i] as MeshInstance3D).material_override = T.dmat(sym[st.out[i]] if stopped else sym[randi() % 4])
		if st.spin <= 0.0:
			if st.out[0] == st.out[1] and st.out[1] == st.out[2]:
				T.snd("tonk", o + at, 6.0, 2.0, 80.0)
				for i in 8:
					isl.brk._loose_ball(city.to_world(o + at + bs * Vector3(0, 0.7, 0.8)), bs.z, C.BRIGHTS[i % 7], 0.09, true)
				T.say("Three cherries! The machine pays out in gumballs and looks faintly ill.")
				T.egg("x_jackpot")
			else:
				T.say("A %s, a %s and a %s. The house wins. The house is a Glonk." % [names[st.out[0]], names[st.out[1]], names[st.out[2]]]))
	f.tag(isl, "ONE-ARMED BANDIT\npull the lever (bump it)", at + Vector3(0, 2.9, 0), 20.0, 0.003)
	f.rec("t_slots", press(o + knob))
	var steps: Array = []
	for i in 7:
		steps.append_array(press(o + knob))
		steps.append(["at", o + knob + Vector3(0.5, 0.6, 0.3), 130])
	f.rec("x_jackpot", steps)


# --- Peppermint Point ---------------------------------------------------------------

## The Glonk choir: each one sings its note while you hover over it.
## (finds_places.gd hides a score in the hollow lollipop.)
func choir(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.9)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	k.box(at + Vector3(0, 0.15, 0), Vector3(5.2, 0.3, 1.5), C.WAFER, false, "matte", bs)
	k.col_box(at + Vector3(0, 0.15, 0), Vector3(5.2, 0.3, 1.5), bs)
	var notes = [1.0, 1.122, 1.26, 1.498, 1.682]
	var code = [2, 0, 3, 0, 4]
	var heads: Array = []
	var singers: Array = []
	var last: Array = []
	for i in 5:
		var q = at + bs * Vector3((i - 2) * 1.0, 0.3, -0.25 + 0.15 * absi(i - 2))
		singers.append(f.glonk(isl, q, yaw, 210 + i, "", 32.0, 0.8, true))
		f.tag(isl, str(i + 1), q + Vector3(0, 1.5, 0), 12.0, 0.004, C.BRIGHTS[i])
		heads.append(o + q + Vector3(0, 1.0, 0))
		last.append(-99.0)
	var seq: Array = []
	var st = {"time": 0.0}
	var c0: Vector3 = o + at + Vector3(0, 1.3, 0)
	T.phys(c0, 12.0, func(_p0: Vector3, p1: Vector3, delta: float):
		st.time += delta
		for i in 5:
			var rel: Vector3 = p1 - heads[i]
			if Vector2(rel.x, rel.z).length() > 0.42 or rel.y < 0.1 or rel.y > 1.6 or st.time - last[i] < 0.9:
				continue
			last[i] = st.time
			singers[i].cheer()
			T.snd("hey", heads[i], 3.0, notes[i], 70.0)
			seq.append(i)
			if seq.size() > 5:
				seq.pop_front()
			var all = true
			for t in last:
				if st.time - t > 25.0:
					all = false
			if all:
				T.egg("t_choir")
			if seq == code:
				T.say("Three, one, four, one, five. The choir knows this one: 'Pi, a Round'. They cannot stop now.")
				T.egg("x_choir_tune"))
	f.tag(isl, "THE GLONK CHOIR\nhover over a singer", at + Vector3(0, 2.7, 0), 22.0)
	var steps: Array = []
	for i in 5:
		steps.append(["at", heads[i] + Vector3(0, 0.6, 0), 20])
	f.rec("t_choir", steps)
	steps = [["at", c0 + Vector3(0, 4, 0), 70]]
	for i in code:
		steps.append(["at", heads[i] + Vector3(0, 0.6, 0), 20])
		steps.append(["at", c0 + Vector3(0, 4, 0), 50])
	f.rec("x_choir_tune", steps)


## A sugar hourglass (there are two: Peppermint Point and Jawbreaker Rock).
## Bump one to turn it. Turn both inside fifteen seconds for the hard one.
func hourglass(isl: Dictionary, at: Vector3, twin: bool) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.cyl(at, 0.75, 0.14, C.CHOC, false, "matte")
	k.cyl(at + Vector3(0, 2.3, 0), 0.75, 0.14, C.CHOC, false, "matte")
	for i in 3:
		k.cane(at + dir(TAU * i / 3.0) * 0.66, at + dir(TAU * i / 3.0) * 0.66 + Vector3(0, 2.3, 0), 0.045, 0.3)
	k.col_cyl(at, 0.72, 2.44)
	var pv = T.pivot(o + at + Vector3(0, 1.22, 0))
	var mk = func(bits):
		bits.cyl(Vector3(0, 1.07, 0), 0.5, 1.05, Color(0.8, 0.93, 1.0), "taper", false, Basis(Vector3.RIGHT, PI))
		bits.cyl(Vector3(0, -1.07, 0), 0.5, 1.05, Color(0.8, 0.93, 1.0), "taper")
		bits.cyl(Vector3(0, -1.08, 0), 0.47, 0.4, C.LEMON)
	T.bits_node(mk, Vector3.ZERO, 70.0, pv)
	var c0: Vector3 = o + at + Vector3(0, 1.22, 0)
	var st = {"busy": 0.0, "flips": 0}
	var place_name = "Jawbreaker Rock" if not twin else "Peppermint Point"
	T.button(c0, 0.78, func(_pt):
		if st.busy > T.clock():
			return
		st.busy = T.clock() + 1.0
		st.flips += 1
		T.create_tween().tween_property(pv, "rotation:x", st.flips * PI, 0.8).set_trans(Tween.TRANS_BACK)
		T.snd("clatter", c0, 0.0, 0.7, 50.0)
		T.egg("t_hourglass")
		var who = f.shared.get("glass_who")
		if who != null and who != twin and T.clock() - float(f.shared.get("glass_t", -99.0)) < 15.0:
			T.say("Both hourglasses turned inside fifteen seconds. Time is now officially confused.")
			T.egg("x_hourglass_dash")
		elif T.found("t_hourglass"):
			T.say("The sand is running. Its twin on %s wants turning within fifteen seconds." % place_name)
		f.shared["glass_who"] = twin
		f.shared["glass_t"] = T.clock())
	f.tag(isl, "SUGAR HOURGLASS\nbump to turn. (one of a pair)", at + Vector3(0, 3.0, 0), 20.0, 0.003)
	f.shared["glass_%d" % int(twin)] = c0
	if twin:
		var a: Vector3 = f.shared["glass_0"]
		f.rec("t_hourglass", press(a + Vector3(0.6, 0, 0.4)))
		f.rec("x_hourglass_dash", [["at", a + Vector3(2, 1, 2), 90]] + press(a + Vector3(0.6, 0, 0.4)) + [["fly", a + Vector3(0, 4, 0), c0 + Vector3(1.1, 0.05, 0.7), 9.0]] + press(c0 + Vector3(0.6, 0, 0.4)))


# --- Layer Cake Heights ---------------------------------------------------------------

## The licorice harp. Brush along the strings: all seven in a row is a
## glissando.
func harp(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.2)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	k.box(at + Vector3(0, 0.12, 0), Vector3(3.4, 0.24, 0.6), C.GOLD, false, "candy", bs)
	k.col_box(at + Vector3(0, 0.12, 0), Vector3(3.4, 0.24, 0.6), bs)
	k.cane(at - bs.x * 1.55, at - bs.x * 1.55 + Vector3(0, 3.4, 0), 0.1, 0.4)
	k.col_cyl(at - bs.x * 1.55, 0.1, 3.4)
	var n0 = at - bs.x * 1.55 + Vector3(0, 3.4, 0)
	var n1 = at + bs.x * 1.55 + Vector3(0, 1.5, 0)
	k.tube(n0, n1, 0.09, C.GOLD)
	k.col_tube(n0, n1, 0.09)
	k.sph(n0, 0.2, C.GOLD)
	var strings: Array = []
	for i in 7:
		var x = -1.15 + i * 0.4
		var foot = at + bs.x * x + Vector3(0, 0.24, 0)
		var top = n0.lerp(n1, (x + 1.55) / 3.1)
		k.tube(foot, top, 0.014, C.LICORICE if i % 2 == 0 else C.RED, true)
		strings.append({"a": o + foot, "b": o + top, "t": -9.0})
	var st = {"time": 0.0}
	var seq: Array = []
	var c0: Vector3 = o + at + Vector3(0, 1.4, 0)
	T.phys(c0, 10.0, func(_p0: Vector3, p1: Vector3, delta: float):
		st.time += delta
		for i in 7:
			var s: Dictionary = strings[i]
			if st.time - s.t < 0.4 or Geometry3D.get_closest_point_to_segment(p1, s.a, s.b).distance_to(p1) > 0.17:
				continue
			s.t = st.time
			T.snd("tonk", (s.a as Vector3).lerp(s.b, 0.5), 2.0, T.SCALE[i] * 1.3, 60.0)
			seq.append([i, st.time])
			if seq.size() > 7:
				seq.pop_front()
			if seq.size() == 7 and st.time - seq[0][1] < 6.0:
				var up = true
				var down = true
				for j in 7:
					if seq[j][0] != j:
						up = false
					if seq[j][0] != 6 - j:
						down = false
				if up or down:
					T.say("A clean glissando. Somewhere a Glonk weeps, and makes a note of it.")
					T.egg("t_harp"))
	f.tag(isl, "LICORICE HARP\nbrush the strings. all seven in a row.", at + Vector3(0, 3.9, 0), 22.0)
	f.rec("t_harp", [["at", c0 - bs.x * 1.45 + Vector3(0, -0.4, 0), 20], ["fly", c0 - bs.x * 1.45 + Vector3(0, -0.4, 0), c0 + bs.x * 1.5 + Vector3(0, -0.4, 0), 1.6]])


## The lollipop carousel. Fly round it and it comes with you. Fast enough,
## and the riders leave.
func carousel(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 2.7)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.disc(at, 2.3, 0.18, C.PINK)
	k.col_cyl(at, 2.3, 0.18)
	k.cane(at, at + Vector3(0, 3.0, 0), 0.12, 0.4)
	k.col_cyl(at, 0.12, 3.0)
	k.col_based("cone", at + Vector3(0, 2.75, 0), 2.4, 0.9)
	var mk = func(bits):
		bits.cyl(Vector3(0, 2.57, 0), 2.4, 0.9, C.RED, "cone")
		bits.cyl(Vector3(0, 2.5, 0), 2.42, 0.1, C.FROST)
		for i in 4:
			var q = Vector3(cos(i * PI * 0.5), 0, sin(i * PI * 0.5)) * 1.7
			bits.cyl(q, 0.035, 2.55, C.FROST)
			var col: Color = C.BRIGHTS[(i * 2 + 1) % 7]
			bits.sph(q + Vector3(0, 0.75, 0), Vector3(0.42, 0.5, 0.36), col)
			bits.sph(q + Vector3(0, 1.1, 0), Vector3.ONE * 0.3, col)
	var rotor = T.bits_node(mk, o + at + Vector3(0, 0.18, 0), 110.0)
	var c0: Vector3 = o + at + Vector3(0, 1.2, 0)
	var st = {"w": 0.0, "rest": 0.0}
	T.phys(c0, 12.0, func(p0: Vector3, p1: Vector3, delta: float):
		var rel: Vector3 = p1 - c0
		var rad = Vector2(rel.x, rel.z).length()
		if rad < 0.8 or rad > 3.5 or absf(rel.y) > 1.6:
			return
		var v: Vector3 = (p1 - p0) / maxf(delta, 0.001)
		var vt = (v.x * rel.z - v.z * rel.x) / rad
		if absf(vt) > 0.5:
			st.w = lerpf(st.w, clampf(2.2 * vt / rad, -4.0, 4.0), 1.0 - exp(-0.9 * delta)))
	T.anim(c0, 60.0, func(delta: float):
		st.rest = maxf(0.0, st.rest - delta)
		if absf(st.w) < 0.01:
			return
		st.w *= exp(-0.12 * delta)
		rotor.rotate_y(st.w * delta)
		if absf(st.w) > 2.6 and st.rest <= 0.0:
			st.rest = 20.0
			for i in 4:
				T.burst(c0 + dir(i * PI * 0.5 + rotor.rotation.y) * 1.7, C.BRIGHTS[(i * 2 + 1) % 7], 12, 0.08, 5.0)
			T.snd("eep", c0, 4.0, 1.2, 70.0)
			T.say("The carousel reaches escape velocity. The riders have filed for a refund.")
			T.egg("t_carousel"))
	f.shared["carousel"] = {"c": c0, "st": st}
	f.tag(isl, "LOLLIPOP CAROUSEL\nno engine. fly round it.", at + Vector3(0, 4.2, 0), 26.0)
	var orbit = func():
		return c0 + dir(T.clock() * 1.7) * 2.8
	f.rec("t_carousel", [["at", c0 + Vector3(2.8, 0, 0), 5], ["track", orbit, 900]])


## The Everlasting Gobstopper: a new colour every hit. (And one colour it
## only shows after dark.)
func gobstopper(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.0)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.cyl(at, 0.45, 0.95, C.FROST)
	k.col_cyl(at, 0.45, 0.95)
	k.col_sph(at + Vector3(0, 1.5, 0), 0.55)
	var ball = T.dyn("sph", o + at + Vector3(0, 1.5, 0), Vector3.ONE * 1.1, C.BRIGHTS[0], "candy", 110.0)
	var c0: Vector3 = o + at + Vector3(0, 1.5, 0)
	var st = {"n": 0}
	T.button(c0, 0.62, func(_pt):
		st.n += 1
		T.snd("tonk", c0, 0.0, 0.8 + 0.12 * (st.n % 7), 50.0)
		T.burst(c0, C.BRIGHTS[(st.n + 6) % 7], 8, 0.05, 2.0)
		if city.is_night() and st.n % 4 == 0:
			ball.material_override = T.dmat(C.GOLD, "glow")
			T.say("Gold. It only does that after dark, and it would rather you had not seen.")
			T.egg("x_gobstopper_gold")
			return
		ball.material_override = T.dmat(C.BRIGHTS[st.n % 7])
		if st.n == 7:
			T.say("Seven hits, seven colours, and it is not one millimetre smaller.")
			T.egg("t_gobstopper"))
	f.shared["gob"] = {"c": c0, "ball": ball}
	f.tag(isl, "THE EVERLASTING GOBSTOPPER\ncolours may vary. (more so at night)", at + Vector3(0, 2.6, 0), 22.0, 0.003)
	var steps: Array = []
	for i in 7:
		steps.append_array(press(c0 + Vector3(0.45, 0, 0.3)))
	f.rec("t_gobstopper", steps)
	steps = [["night", true]]
	for i in 4:
		steps.append_array(press(c0 + Vector3(0.45, 0, 0.3)))
	steps.append(["night", null])
	f.rec("x_gobstopper_gold", steps)


## Nib's weather balloon: take the handle and it takes you up to the Upper
## Weather Office (finds_places.gd).
func balloon(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.cane(at, at + Vector3(0, 0.9, 0), 0.08, 0.3)
	k.col_cyl(at, 0.08, 0.9)
	k.torus(at + Vector3(0, 0.95, 0), 0.16, C.GOLD, true, "candy", Basis(), true)
	var base: Vector3 = o + at + Vector3(0.9, 2.3, 0)
	var top_y := 34.0
	var bn = T.pivot(base)
	var mk = func(bits):
		bits.p("dome", Transform3D(Basis.from_scale(Vector3(0.5, 0.6, 0.5)), Vector3(0, -0.1, 0)), C.RED)
		bits.cyl(Vector3(0, 0.2, 0), 0.015, 1.5, C.LICORICE)
		bits.sph(Vector3(0, 2.75, 0), Vector3(2.0, 2.3, 2.0), Color(1.0, 0.45, 0.2))
		bits.cyl(Vector3(0, 1.55, 0), 0.14, 0.2, Color(1.0, 0.45, 0.2), "cone")
	T.bits_node(mk, Vector3.ZERO, 260.0, bn)
	var st = {"on": false, "y": 0.0, "v": 0.0, "cd": 0.0}
	T.phys(base + Vector3(0, top_y * 0.5, 0), top_y * 0.5 + 14.0, func(_p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var dr = city.drone
		if not st.on:
			if st.cd <= 0.0 and p1.distance_to(base) < 0.8 and not dr.dead and (city.races == null or city.races.racing == null):
				st.on = true
				st.y = 0.0
				st.v = 2.0
				T.say("Going up. Hold on to the string.")
				T.snd("pop", base, 0.0, 0.8, 50.0)
			return
		st.v = minf(st.v + 3.0 * delta, 7.0)
		st.y += st.v * delta
		bn.position = base + Vector3(0, st.y, 0)
		var tgt: Vector3 = bn.position + Vector3(0, -0.3, 0)
		var done = st.y >= top_y
		if done or dr.dead or p1.distance_to(tgt) > 3.5:
			st.on = false
			st.cd = 6.0
			if done:
				T.fling(Vector3(1.5, 1.0, 0))
				T.say("Top floor: weather. Mind the step. There is no step.")
				T.egg("t_balloon")
			T.create_tween().tween_property(bn, "position", base, 5.0)
			return
		dr.linear_velocity = Vector3(0, st.v, 0) + ((tgt - p1) * 6.0).limit_length(5.0))
	f.tag(isl, "WEATHER BALLOON\nproperty of Nib. do not take the handle.", at + Vector3(0, 1.7, 0), 20.0, 0.003)
	f.shared["balloon_top"] = base + Vector3(0, top_y, 0)
	f.rec("t_balloon", [["at", base + Vector3(0, 0.3, 0.5), 30], ["free", base, Vector3.ZERO, 560]])


## A jack-in-the-box with the lid off. Have a look inside.
func jackbox(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.4)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	b._box_walls(isl, at, yaw, Vector3(1.5, 1.3, 1.5), 0.12, C.SKY, "candy", {})
	for s in [-1.0, 1.0]:
		k.box(at + bs.z * (s * 0.76) + Vector3(0, 0.65, 0), Vector3(0.3, 1.3, 0.02), C.LEMON, true, "candy", bs)
		k.box(at + bs.x * (s * 0.76) + Vector3(0, 0.65, 0), Vector3(0.02, 1.3, 0.3), C.LEMON, true, "candy", bs)
	k.box(at + bs * Vector3(0.95, 0.5, 0), Vector3(0.3, 0.08, 0.08), C.RED, true, "candy", bs)
	k.sph(at + bs * Vector3(1.1, 0.62, 0), 0.1, C.RED, true)
	var mk = func(bits):
		for j in 7:
			bits.cyl(Vector3(0, j * 0.24, 0), 0.24 if j % 2 == 0 else 0.14, 0.24, C.FROST if j % 2 == 0 else Color(0.75, 0.75, 0.8))
		bits.p("dome", Transform3D(Basis.from_scale(Vector3(0.7, 0.9, 0.7)), Vector3(0, 1.68, 0)), C.MINT)
		for e in [-1.0, 1.0]:
			bits.sph(Vector3(0.14 * e, 2.0, 0.26), Vector3.ONE * 0.14, Color.WHITE)
			bits.sph(Vector3(0.14 * e, 2.0, 0.32), Vector3.ONE * 0.06, C.LICORICE)
		bits.cyl(Vector3(0, 2.1, 0), 0.2, 0.5, C.RED, "cone")
	var jack = T.bits_node(mk, o + at + Vector3(0, 0.05, 0), 70.0)
	jack.rotation.y = yaw
	jack.scale = Vector3(1, 0.3, 1)
	var top: Vector3 = o + at + Vector3(0, 0.7, 0)
	var st = {"busy": 0.0}
	f.perch(top, 0.75, 0.7, func():
		if st.busy > T.clock():
			return
		st.busy = T.clock() + 5.0
		var tw = T.create_tween()
		tw.tween_property(jack, "scale:y", 1.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		tw.tween_interval(2.5)
		tw.tween_property(jack, "scale:y", 0.3, 0.8)
		T.fling(Vector3(0, 7.5, 0))
		T.snd("hey", top, 4.0, 1.6, 60.0)
		T.snd("pop", top, 2.0, 0.5, 60.0)
		T.say("BOO. (Sorry. It is the only thing he knows how to do.)")
		T.egg("t_jackbox"), 0.9)
	f.tag(isl, "DO NOT LOOK IN THE BOX", at + Vector3(0, 2.0, 0), 18.0, 0.003)
	f.rec("t_jackbox", [["clear", top + Vector3(0, 2.0, 0), top], ["at", top, 70]])


# --- The Observation Deck -----------------------------------------------------------

## The marshmallow catapult. Sit in the spoon. (The hoop out past the rim
## is for whoever gets it right: finds_hard.gd.)
func catapult(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.3)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var fw = dir(yaw)
	var bs = Kit.yaw(yaw)
	for s in [-1.0, 1.0]:
		k.box(at + bs.x * (s * 0.55) + Vector3(0, 0.55, 0), Vector3(0.14, 1.1, 1.3), C.WAFER, false, "matte", bs)
		k.col_box(at + bs.x * (s * 0.55) + Vector3(0, 0.55, 0), Vector3(0.14, 1.1, 1.3), bs)
	k.cyl(at - bs.x * 0.7 + Vector3(0, 1.1, 0), 0.07, 1.4, C.LICORICE, false, "candy", Kit.up_basis(bs.x))
	var pv = T.pivot(o + at + Vector3(0, 1.1, 0), yaw)
	var mk = func(bits):
		bits.box(Vector3(0, 0, -0.65), Vector3(0.14, 0.1, 2.6), C.GINGER)
		bits.box(Vector3(0, -0.1, 0.65), Vector3(0.5, 0.5, 0.5), C.CHOC)
		bits.p("dome", Transform3D(Basis(Vector3.RIGHT, PI).scaled_local(Vector3(0.9, 0.5, 0.9)), Vector3(0, 0.12, -1.9)), C.FROST)
	T.bits_node(mk, Vector3.ZERO, 80.0, pv)
	pv.rotation.x = -0.35
	var spoon: Vector3 = o + at + Vector3(0, 0.5, 0) - fw * 1.78
	var hoop: Vector3 = spoon + fw * 10.5 + Vector3(0, 6.0, 0)
	f.shared["catapult_spoon"] = spoon
	f.shared["catapult_fw"] = fw
	var st = {"busy": 0.0}
	var fire = func(with_drone: bool):
		if st.busy > T.clock():
			return
		st.busy = T.clock() + 3.0
		var tw = T.create_tween()
		tw.tween_property(pv, "rotation:x", 1.1, 0.12)
		tw.tween_interval(1.5)
		tw.tween_property(pv, "rotation:x", -0.35, 1.0)
		T.snd("clatter", spoon, 4.0, 0.6, 70.0)
		if with_drone:
			T.fling(fw * 28.0 + Vector3(0, 14.0, 0))
			f.shared["catapult_t"] = T.clock()
			T.say("Launch! Trajectory: up. Then: not up.")
			T.egg("t_catapult")
	f.shared["catapult_fire"] = fire
	f.shared["catapult_side"] = spoon + bs.x * 2.2 + Vector3(0, -0.2, 0)
	f.perch(spoon + Vector3(0, -0.15, 0), 0.7, 0.7, fire.bind(true))
	f.tag(isl, "MARSHMALLOW CATAPULT\nsit in the spoon", at + Vector3(0, 2.6, 0), 22.0)
	f.rec("t_catapult", [["at", spoon + Vector3(0, 0.1, 0), 20], ["free", null, null, 150]])


## The Official Weighing Station. Land on it.
func scale(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.3)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.disc(at, 0.9, 0.22, C.FROST)
	k.col_cyl(at, 0.9, 0.22)
	k.box(at + Vector3(0, 0.95, -1.0), Vector3(0.3, 1.9, 0.2), C.SKY, false, "candy")
	k.col_box(at + Vector3(0, 0.95, -1.0), Vector3(0.3, 1.9, 0.2))
	k.cyl(at + Vector3(0, 2.0, -0.94), 0.55, 0.08, C.FROST, false, "candy", Basis(Vector3.RIGHT, PI * 0.5))
	var pv = T.pivot(o + at + Vector3(0, 2.0, -0.84))
	T.dyn("box", Vector3(0, 0.22, 0), Vector3(0.04, 0.44, 0.02), C.RED, "candy", 40.0, pv)
	var lab = f.plate(isl, "0.000000\nGlonk-tonnes", at + Vector3(0, 1.2, -0.88), 0.0, 12.0, 0.0024)
	var top: Vector3 = o + at + Vector3(0, 0.32, 0)
	f.perch(top, 0.75, 1.0, func():
		var tw = T.create_tween()
		tw.tween_property(pv, "rotation:z", -2.6, 0.3)
		tw.tween_property(pv, "rotation:z", -0.07, 0.9).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		lab.text = "0.000031\nGlonk-tonnes\n(one insect, loud)"
		T.snd("tonk", top, 0.0, 1.5, 40.0)
		T.egg("t_scale"))
	f.tag(isl, "OFFICIAL WEIGHING STATION\nland here. all visitors must be weighed.", at + Vector3(0, 3.0, 0), 20.0, 0.003)
	f.rec("t_scale", [["at", top, 90]])


## The photo booth. Fly in and hold still.
func photo_booth(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.6)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	b._box_walls(isl, at, yaw, Vector3(1.7, 2.1, 1.7), 0.1, C.LILAC, "candy", {"front": [[0.0, 1.0, 0.0, 1.6]]})
	k.box(at + Vector3(0, 2.16, 0), Vector3(1.9, 0.12, 1.9), C.FROST, false, "candy", bs)
	k.col_box(at + Vector3(0, 2.16, 0), Vector3(1.9, 0.12, 1.9), bs)
	k.box(at + bs * Vector3(-0.36, 1.1, 0.87), Vector3(0.28, 1.0, 0.03), C.JAM, true, "candy", bs)
	k.sph(at + bs * Vector3(0, 1.1, -0.7), 0.16, C.LICORICE, true)
	k.torus(at + bs * Vector3(0, 1.1, -0.66), 0.2, C.GOLD, true, "candy", bs * Basis(Vector3.RIGHT, PI * 0.5))
	var light = f.lamp(isl, at + Vector3(0, 1.6, 0), Color(1, 1, 1), 5.0, 0.0)
	var mid: Vector3 = o + at + Vector3(0, 0.55, 0)
	var st = {"busy": 0.0}
	f.perch(mid, 0.7, 1.2, func():
		if st.busy > T.clock():
			return
		st.busy = T.clock() + 6.0
		var tw = T.create_tween()
		for i in 3:
			tw.tween_callback(func(): T.snd("beep", mid, 0.0, 1.4, 30.0))
			tw.tween_property(light, "light_energy", 9.0, 0.05)
			tw.tween_property(light, "light_energy", 0.0, 0.45)
		tw.tween_callback(func():
			T.say("Three photographs of a blur. Collect your strip at the desk. There is no desk.")
			T.egg("t_photo")))
	f.tag(isl, "PHOTO BOOTH\nfly in. hold still. (you will not)", at + Vector3(0, 2.8, 0), 20.0, 0.003)
	f.rec("t_photo", [["clear", mid + bs.z * 2.2, mid], ["at", mid, 190]])


# --- Recipe Rest, Fizz Rock, Picnic Crumb ---------------------------------------------

## Speedway: the sparkler rack. Touch all five fuses before the first one
## fizzles. (After dark the display is bigger: finds_hard.gd counts it.)
func fireworks(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.7)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.box(at + Vector3(0, 0.15, 0), Vector3(2.8, 0.3, 0.7), C.LICORICE, false, "matte")
	k.col_box(at + Vector3(0, 0.15, 0), Vector3(2.8, 0.3, 0.7))
	var mk = func(bits):
		for i in 5:
			var q = Vector3(-1.1 + i * 0.55, 0.3, 0)
			bits.cyl(q, 0.02, 0.5, C.WAFER)
			bits.cyl(q + Vector3(0, 0.5, 0), 0.11, 0.55, C.BRIGHTS[i])
			bits.cyl(q + Vector3(0, 1.05, 0), 0.13, 0.28, C.FROST, "cone")
	var rockets = T.bits_node(mk, o + at, 70.0)
	var tips: Array = []
	var xfs: Array = []
	var lit: Array = []
	for i in 5:
		var q = o + at + Vector3(-1.1 + i * 0.55, 0.42, 0.5)
		tips.append(q)
		lit.append(0.0)
		xfs.append(Transform3D(Basis().scaled(Vector3.ONE * 0.16), q))
		k.tube(at + Vector3(-1.1 + i * 0.55, 0.3, 0.2), at + Vector3(-1.1 + i * 0.55, 0.42, 0.5), 0.015, C.FROST, true)
	var dark = Color(0.3, 0.25, 0.2)
	var mm = T.multi("sph", xfs, [dark], 50.0, "glow")
	var c0: Vector3 = o + at + Vector3(0, 0.8, 0)
	var st = {"show": 0.0, "n": 0, "next": 0.0}
	T.phys(c0, 10.0, func(_p0: Vector3, p1: Vector3, delta: float):
		if st.show > 0.0:
			return
		var all = true
		for i in 5:
			if lit[i] > 0.0:
				lit[i] -= delta
				if lit[i] <= 0.0:
					mm.set_instance_color(i, dark)
			if lit[i] <= 0.0 and p1.distance_to(tips[i]) < 0.34:
				lit[i] = 9.0
				mm.set_instance_color(i, Color(1.0, 0.9, 0.4))
				T.snd("spark", tips[i], 0.0, 1.0 + 0.1 * i, 40.0)
			if lit[i] <= 0.0:
				all = false
		if all:
			var night: bool = city.is_night()
			st.show = 12.0
			st.n = 16 if night else 6
			st.next = 0.6
			rockets.visible = false
			T.snd("whine", c0, 2.0, 1.4, 90.0)
			T.egg("t_fireworks")
			if night:
				T.say("A full night display. Every Glonk in the city says 'ooh'. It is in the minutes.")
				T.egg("x_night_fireworks")
			else:
				T.say("Whee, pop. Pretty. They say it is better after dark."))
	T.anim(c0, 90.0, func(delta: float):
		if st.show <= 0.0:
			return
		st.show -= delta
		st.next -= delta
		if st.n > 0 and st.next <= 0.0:
			st.n -= 1
			st.next = 0.3
			var q: Vector3 = c0 + Vector3(randf_range(-6, 6), randf_range(9, 16), randf_range(-6, 6))
			T.burst(q, C.BRIGHTS[randi() % 7], 40, 0.12, 7.0)
			T.snd("pop", q, 6.0, randf_range(0.5, 0.9), 200.0)
		if st.show <= 0.0:
			rockets.visible = true
			for i in 5:
				lit[i] = 0.0
				mm.set_instance_color(i, dark))
	f.tag(isl, "SPARKLER RACK\nlight all five fuses (touch them)", at + Vector3(0, 2.2, 0), 20.0, 0.003)
	var steps: Array = []
	for q in tips:
		steps.append(["at", q, 8])
	f.rec("t_fireworks", steps + [["at", c0 + Vector3(0, 3, 0), 30]])
	f.rec("x_night_fireworks", [["at", c0 + Vector3(0, 3, 0), 800], ["night", true]] + steps + [["night", null]])


## Recipe Rest: the Pinata of the Departed. Five hits.
func pinata(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.cane(at + Vector3(-1.0, 0, 0), at + Vector3(-1.0, 3.3, 0), 0.09, 0.4, false, Color(0.4, 0.4, 0.45), Color(0.8, 0.8, 0.85))
	k.col_cyl(at + Vector3(-1.0, 0, 0), 0.09, 3.3)
	k.tube(at + Vector3(-1.0, 3.3, 0), at + Vector3(0.4, 3.3, 0), 0.06, Color(0.5, 0.5, 0.55))
	k.col_tube(at + Vector3(-1.0, 3.3, 0), at + Vector3(0.4, 3.3, 0), 0.06)
	var pv = T.pivot(o + at + Vector3(0.3, 3.3, 0))
	var mk = func(bits):
		bits.cyl(Vector3(0, -1.0, 0), 0.012, 1.0, C.LICORICE)
		for j in 4:
			bits.box(Vector3(-0.33 + j * 0.22, -1.3, 0), Vector3(0.22, 0.5, 0.42), C.BRIGHTS[(j * 2) % 7])
		bits.box(Vector3(0.6, -1.0, 0), Vector3(0.34, 0.34, 0.3), C.BRIGHTS[5])
		for e in [-1.0, 1.0]:
			bits.cyl(Vector3(0.62, -0.85, 0.1 * e), 0.05, 0.3, C.BRIGHTS[2], "cone")
			for x in [-0.3, 0.3]:
				bits.box(Vector3(x, -1.75, 0.13 * e), Vector3(0.12, 0.4, 0.12), C.BRIGHTS[1])
	var body = T.bits_node(mk, Vector3.ZERO, 70.0, pv)
	var c0: Vector3 = o + at + Vector3(0.3, 2.0, 0)
	var st = {"n": 0, "amp": 0.0, "t": 0.0, "gone": 0.0}
	var btn = T.button(c0, 0.6, func(_pt):
		st.n += 1
		st.amp = 0.6
		st.t = 0.0
		T.snd("clatter", c0, 0.0, 0.9, 50.0)
		if st.n < 5:
			return
		st.n = 0
		st.gone = 30.0
		body.visible = false
		for i in 8:
			isl.brk._loose_ball(city.to_world(c0), Vector3(cos(i * 0.8), 0, sin(i * 0.8)), C.BRIGHTS[i % 7], 0.09, true)
		T.burst(c0, C.BRIGHTS[2], 30, 0.08, 4.0)
		T.say("The pinata gives up its sweets. It is what it would have wanted.")
		T.egg("t_pinata"))
	T.anim(c0, 50.0, func(delta: float):
		if st.gone > 0.0:
			btn.on = false
			st.gone -= delta
			if st.gone <= 0.0:
				body.visible = true
				btn.on = true
			return
		if st.amp < 0.01:
			return
		st.t += delta
		st.amp *= exp(-delta * 0.9)
		pv.rotation.z = sin(st.t * 4.0) * st.amp)
	f.tag(isl, "PINATA OF THE DEPARTED\nfive hits. it is what it would have wanted.", at + Vector3(0, 4.0, 0), 20.0, 0.003)
	var steps: Array = []
	for i in 5:
		steps.append_array(press(c0 + Vector3(0.2, 0, 0.3)))
	f.rec("t_pinata", steps)


## Fizz Rock: the soda wishing well. Go down and make a wish.
func well(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.25)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	f.drum(k, at, 0.95, 1.0, C.COOKIE, 10, [], 0.16, "matte", false, false)
	k.cyl(at + Vector3(0, 0.1, 0), 0.78, 0.04, Color(0.5, 1.0, 0.75), true, "glow")
	for s in [-1.0, 1.0]:
		k.cane(at + Vector3(s * 0.95, 1.0, 0), at + Vector3(s * 0.95, 2.3, 0), 0.06, 0.3)
		k.col_cyl(at + Vector3(s * 0.95, 1.0, 0), 0.06, 1.3)
	k.prism(at + Vector3(0, 2.65, 0), Vector3(2.5, 0.7, 1.7), C.JAM)
	k.col_prism(at + Vector3(0, 2.65, 0), Vector3(2.5, 0.7, 1.7))
	k.tube(at + Vector3(-0.95, 2.1, 0), at + Vector3(0.95, 2.1, 0), 0.04, C.WAFER, true)
	k.tube(at + Vector3(0.2, 2.1, 0), at + Vector3(0.2, 1.5, 0), 0.012, C.LICORICE, true)
	k.taper(at + Vector3(0.2, 1.3, 0), 0.12, 0.22, C.WAFER, true, "matte", Basis(Vector3.RIGHT, PI))
	var c0: Vector3 = o + at + Vector3(0, 0.45, 0)
	T.zone(c0, 0.5, func():
		T.snd("pop", c0, 2.0, 2.0, 40.0)
		T.burst(c0, Color(0.6, 1.0, 0.8), 18, 0.06, 3.0)
		if T.found("t_well"):
			T.say("Ploink. One wish per insect. The well was quite clear about that.")
		T.egg("t_well"))
	f.shared["well"] = c0
	f.tag(isl, "SODA WISHING WELL\nwishes granted (terms apply)", at + Vector3(0, 3.5, 0), 20.0, 0.003)
	f.rec("t_well", [["clear", c0 + Vector3(0, 1.1, 1.6), c0 + Vector3(0, 1.1, 0)], ["clear", c0 + Vector3(0, 1.1, 0), c0], ["at", c0, 30]])


## Picnic Crumb: the claw machine. Open at the top. You are the prize.
func claw(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.box(at + Vector3(0, 0.25, 0), Vector3(1.5, 0.5, 1.5), C.RED, false, "candy")
	k.col_box(at + Vector3(0, 0.25, 0), Vector3(1.5, 0.5, 1.5))
	b._box_walls(isl, at + Vector3(0, 0.5, 0), 0.0, Vector3(1.5, 1.5, 1.5), 0.05, Color(0.8, 0.95, 1.0, 0.25), "glass", {})
	for i in 9:
		k.sph(at + Vector3(-0.45 + (i % 3) * 0.45, 0.62, -0.45 + (i / 3) * 0.45), 0.16, C.BRIGHTS[i % 7], true)
	k.cane(at + Vector3(-0.85, 0, -0.85), at + Vector3(-0.85, 3.6, -0.85), 0.07, 0.4)
	k.col_cyl(at + Vector3(-0.85, 0, -0.85), 0.07, 3.6)
	k.tube(at + Vector3(-0.85, 3.6, -0.85), at + Vector3(0, 3.6, 0), 0.05, C.FROST)
	k.col_tube(at + Vector3(-0.85, 3.6, -0.85), at + Vector3(0, 3.6, 0), 0.05)
	var mk = func(bits):
		bits.cyl(Vector3(0, 0.12, 0), 0.012, 3.0, C.LICORICE)
		bits.sph(Vector3(0, 0.1, 0), Vector3.ONE * 0.2, Color(0.8, 0.8, 0.85))
		for i in 3:
			var a = TAU * i / 3.0
			bits.tube(Vector3(0, 0.08, 0), Vector3(cos(a) * 0.2, -0.12, sin(a) * 0.2), 0.025, Color(0.8, 0.8, 0.85))
	var hook = T.bits_node(mk, o + at + Vector3(0, 3.2, 0), 60.0)
	var rest: Vector3 = o + at + Vector3(0, 3.2, 0)
	var c0: Vector3 = o + at + Vector3(0, 1.25, 0)
	var st = {"ph": 0, "t": 0.0, "cd": 0.0}
	T.phys(c0, 10.0, func(_p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var dr = city.drone
		if st.ph == 0:
			hook.position = hook.position.move_toward(rest, delta * 2.0)
			if st.cd <= 0.0 and p1.distance_to(c0) < 0.55 and not dr.dead:
				st.ph = 1
				T.snd("beep", c0, 0.0, 0.8, 40.0)
		elif st.ph == 1:
			hook.position = hook.position.move_toward(p1 + Vector3(0, 0.22, 0), delta * 4.5)
			if hook.position.distance_to(p1 + Vector3(0, 0.22, 0)) < 0.08:
				st.ph = 2
				st.t = 0.0
			elif p1.distance_to(c0) > 1.2:
				st.ph = 0
		else:
			st.t += delta
			hook.position = p1 + Vector3(0, 0.22, 0)
			var pull: Vector3 = (c0 - p1) * 5.0
			dr.linear_velocity = Vector3(pull.x, 2.6, pull.z)
			if p1.y > c0.y + 1.7 or st.t > 3.0 or dr.dead:
				st.ph = 0
				st.cd = 4.0
				T.fling(Vector3(2.8, 1.5, 1.0))
				T.say("The claw has chosen. You are the prize. Please collect yourself from the chute.")
				T.egg("t_claw"))
	f.tag(isl, "CLAW MACHINE\nevery go wins (open at the top)", at + Vector3(0, 4.1, 0), 20.0, 0.003)
	f.rec("t_claw", [["clear", c0 + Vector3(0.3, 1.9, 0.3), c0], ["free", c0, Vector3.ZERO, 240]])


# --- Crumbs (sky kit; city space) -----------------------------------------------------

## Kickabout Crumb: one ball, one goal. Push the ball in.
func football(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.crumb(isl, c, 6.6, C.MINT, "KICKABOUT CRUMB")
	k.torus(c + Vector3(0, 0.02, 0), 1.5, C.FROST, true, "candy", Basis(), false, 0.1)
	var goal = c + Vector3(5.0, 0, 0)
	for s in [-1.0, 1.0]:
		k.cane(goal + Vector3(0, 0, s * 1.15), goal + Vector3(0, 1.4, s * 1.15), 0.07, 0.3)
		k.col_cyl(goal + Vector3(0, 0, s * 1.15), 0.07, 1.4)
	k.cane(goal + Vector3(0, 1.4, -1.15), goal + Vector3(0, 1.4, 1.15), 0.07, 0.3)
	k.col_tube(goal + Vector3(0, 1.4, -1.15), goal + Vector3(0, 1.4, 1.15), 0.07)
	k.box(goal + Vector3(0.9, 0.7, 0), Vector3(0.04, 1.4, 2.3), Color(1, 1, 1, 0.25), false, "glass")
	k.col_box(goal + Vector3(0.9, 0.7, 0), Vector3(0.04, 1.4, 2.3))
	var ball = T.dyn("sph", c + Vector3(0, 0.42, 0), Vector3.ONE * 0.84, C.BRIGHTS[4], "candy", 110.0)
	var st = {"p": c + Vector3(0, 0.42, 0), "v": Vector3.ZERO, "rest": 0.0}
	T.phys(c, 16.0, func(p0: Vector3, p1: Vector3, delta: float):
		if st.rest > 0.0:
			st.rest -= delta
			if st.rest <= 0.0:
				st.p = c + Vector3(0, 0.42, 0)
				st.v = Vector3.ZERO
				ball.position = st.p
			return
		var bp: Vector3 = st.p
		var rel: Vector3 = bp - p1
		var flat = Vector3(rel.x, 0, rel.z)
		if flat.length() < 0.65 and absf(rel.y) < 0.75 and flat.length() > 0.001:
			var dv: Vector3 = (p1 - p0) / maxf(delta, 0.001)
			dv.y = 0.0
			if dv.length() > 0.4:
				st.v = (dv * 1.25).limit_length(12.0) + flat.normalized()
		if (st.v as Vector3).length() < 0.02:
			return
		st.v *= exp(-1.1 * delta)
		bp += st.v * delta
		var out: Vector3 = bp - c
		out.y = 0.0
		if out.x > 5.0 and absf(out.z) < 1.0:
			st.rest = 2.5
			T.burst(bp, C.BRIGHTS[4], 24, 0.08, 4.0)
			T.snd("hey", bp, 4.0, 1.3, 80.0)
			T.say("GOAL! Insects 1, Nobody 0.")
			T.egg("t_football")
		elif out.length() > 5.6:
			var nrm = out.normalized()
			st.v = (st.v as Vector3).bounce(nrm) * 0.7
			bp = c + nrm * 5.6 + Vector3(0, 0.42, 0)
		st.p = bp
		ball.position = bp
		ball.rotate(Vector3(st.v.z, 0, -st.v.x).normalized() if (st.v as Vector3).length() > 0.05 else Vector3.RIGHT, (st.v as Vector3).length() * delta / 0.42))
	var dribble = func():
		var back: Vector3 = st.p - (goal + Vector3(0.4, 0.42, 0))
		back.y = 0.0
		return st.p + back.normalized() * (0.15 + 1.1 * absf(sin(T.clock() * 3.0)))
	f.rec("t_football", [["at", c + Vector3(-0.5, 0.42, 0), 20], ["track", dribble, 900]])


## Sherbet Peak: a volcano with three vents. Press all three and stand back.
func volcano(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.crumb(isl, c, 7.0, C.LEMON, "SHERBET PEAK")
	var orange = Color(1.0, 0.62, 0.25)
	k.taper(c, 2.6, 3.0, orange)
	k.col_based("taper", c, 2.6, 3.0)
	k.torus(c + Vector3(0, 3.0, 0), 1.6, orange.lightened(0.25), false, "candy", Basis(), true, 0.6)
	k.cyl(c + Vector3(0, 2.95, 0), 1.3, 0.12, C.LEMON, false, "glow")
	for i in 7:
		var a = i * 0.9
		k.sph(c + dir(a) * 2.0 + Vector3(0, 1.3 + 0.2 * (i % 3), 0), Vector3(0.5, 1.6, 0.5), C.LEMON.lightened(0.3), true, "candy", Kit.yaw(a) * Basis(Vector3.RIGHT, 0.6))
	var vents: Array = []
	var xfs: Array = []
	var crater: Vector3 = c + Vector3(0, 3.2, 0)
	for i in 3:
		var q = c + dir(TAU * i / 3.0 + 0.5) * 3.5
		k.cone(q, 0.4, 0.6, orange.darkened(0.2))
		k.col_based("cone", q, 0.4, 0.6)
		vents.append({"p": q + Vector3(0, 0.7, 0), "lit": 0.0})
		xfs.append(Transform3D(Basis().scaled(Vector3.ONE * 0.26), q + Vector3(0, 0.7, 0)))
	var dark = Color(0.4, 0.3, 0.25)
	var mm = T.multi("sph", xfs, [dark], 60.0, "glow")
	var st = {"fuse": 0.0, "blow": 0.0, "next": 0.0}
	for i in 3:
		T.button(vents[i].p, 0.34, func(_pt):
			if st.blow > 0.0:
				return
			vents[i].lit = 14.0
			mm.set_instance_color(i, Color(1.0, 0.4, 0.2))
			T.snd("spark", vents[i].p, 2.0, 0.6, 60.0)
			var all = true
			for v in vents:
				if v.lit <= 0.0:
					all = false
			if all:
				st.fuse = 1.2
				T.say("All three vents are blocked. The mountain has noticed."))
	T.anim(c, 90.0, func(delta: float):
		for i in 3:
			if vents[i].lit > 0.0:
				vents[i].lit -= delta
				if vents[i].lit <= 0.0:
					mm.set_instance_color(i, dark)
		if st.fuse > 0.0:
			st.fuse -= delta
			if st.fuse <= 0.0:
				st.blow = 4.0
				st.next = 0.0
				T.snd("pop", crater, 8.0, 0.3, 220.0)
				city.sprinkle_storm(15.0)
				T.egg("t_volcano")
		if st.blow > 0.0:
			st.blow -= delta
			st.next -= delta
			if st.next <= 0.0:
				st.next = 0.25
				T.burst(crater, C.LEMON if randf() < 0.5 else C.PINK, 34, 0.14, 11.0)
			var rel: Vector3 = city.dpos() - crater
			if Vector2(rel.x, rel.z).length() < 1.8 and rel.y > -0.5 and rel.y < 12.0:
				var v: Vector3 = city.drone.linear_velocity
				city.drone.linear_velocity = Vector3(v.x, move_toward(v.y, 13.0, 60.0 * delta), v.z))
	f.tag(isl, "DORMANT (three vents. do not block all three.)", c + Vector3(0, 4.4, 0), 24.0, 0.003)
	var steps: Array = []
	for v in vents:
		steps.append_array(press(v.p))
	f.rec("t_volcano", steps + [["at", c + Vector3(5, 3, 0), 120]])


## Sherbet Peak: a ring of wafer dominoes. Knock the first one over.
func dominoes(isl: Dictionary, c: Vector3) -> void:
	var n := 14
	var rad := 5.3
	var xfs: Array = []
	var feet: Array = []
	var bases: Array = []
	for i in n:
		var a = 0.9 + i * 0.26
		var foot = c + dir(a) * rad
		# Thin along the arc (so they fall along it), wide across it.
		var bs = Kit.yaw(a + PI * 0.5)
		feet.append(foot)
		bases.append(bs)
		xfs.append(Transform3D(bs.scaled_local(Vector3(0.6, 1.1, 0.1)), foot + Vector3(0, 0.55, 0)))
	var mm = T.multi("box", xfs, [C.WAFER, C.FROST, C.PINK.lightened(0.3)], 80.0, "matte")
	var bell = c + dir(0.9 + n * 0.26) * rad
	isl.kit.cane(bell, bell + Vector3(0, 0.9, 0), 0.05, 0.3, true)
	isl.kit.col_cyl(bell, 0.05, 0.9)
	isl.kit.dome(bell + Vector3(0, 0.9, 0), 0.22, 0.26, C.GOLD, true)
	var st = {"go": false, "t": 0.0, "from": 0, "rest": 0.0}
	var pose = func(i: int, lean: float):
		var bs: Basis = bases[i]
		# Tips forward along the arc (its own -Z... the next domino is at +X of the arc heading).
		var tip = Basis(bs.x, -lean) * bs
		mm.set_instance_transform(i, Transform3D(tip.scaled_local(Vector3(0.6, 1.1, 0.1)), feet[i] + tip.y * 0.55))
	T.phys(c, 14.0, func(_p0: Vector3, p1: Vector3, _delta: float):
		if st.go or st.rest > 0.0:
			return
		for i in n:
			if p1.distance_to(feet[i] + Vector3(0, 0.6, 0)) < 0.55 and city.drone.linear_velocity.length() > 0.4:
				st.go = true
				st.t = 0.0
				st.from = i
				break)
	T.anim(c, 60.0, func(delta: float):
		if st.rest > 0.0:
			st.rest -= delta
			if st.rest <= 0.0:
				for i in n:
					pose.call(i, 0.0)
			return
		if not st.go:
			return
		st.t += delta
		var last = 0.0
		for i in range(st.from, n):
			var k01 = clampf((st.t - (i - st.from) * 0.16) / 0.3, 0.0, 1.0)
			if k01 > 0.0:
				pose.call(i, k01 * (1.25 if i < n - 1 else 1.45))
			if i == n - 1:
				last = k01
			elif k01 > 0.0 and k01 < 1.0 and int(st.t * 30.0) % 4 == 0:
				T.snd("clatter", feet[i], -8.0, 1.4 + 0.04 * i, 30.0)
		if last >= 1.0:
			st.go = false
			st.rest = 12.0
			T.snd("tonk", bell, 2.0, 2.2, 60.0)
			if st.from == 0:
				T.say("Fourteen dominoes, one ding. Nobody knows who stands them back up.")
				T.egg("t_dominoes")
			else:
				T.say("Ding. (From the first one, next time, and it counts.)"))
	f.plate(isl, "START HERE ->", feet[0] + Vector3(0, 1.5, 0), 0.9 + PI, 12.0, 0.0028)
	f.rec("t_dominoes", [["at", feet[0] + Vector3(0, 0.6, 1.5), 20], ["fly", feet[0] + Vector3(0, 0.6, 1.5), feet[0] + Vector3(0, 0.6, 0), 2.0], ["at", c + Vector3(0, 6, 0), 240]])


## Skittle Alley: a gumball and six candy pins. One push. Aim.
func bowling(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.crumb(isl, c, 5.6, C.SKY, "SKITTLE ALLEY")
	k.box(c + Vector3(0, 0.02, 0), Vector3(9.4, 0.04, 1.7), C.WAFER, false, "matte")
	for s in [-1.0, 1.0]:
		k.box(c + Vector3(0, 0.08, s * 0.95), Vector3(9.4, 0.16, 0.12), C.CHOC, true, "matte")
	var start: Vector3 = c + Vector3(-3.3, 0.32, 0)
	var spots: Array = []
	var xfs: Array = []
	var down: Array = []
	for row in 3:
		for j in row + 1:
			var q = c + Vector3(2.6 + row * 0.42, 0, (j - row * 0.5) * 0.46)
			spots.append(q)
			down.append(false)
			xfs.append(Transform3D(Basis().scaled(Vector3(0.22, 0.6, 0.22)), q + Vector3(0, 0.3, 0)))
	var mm = T.multi("taper", xfs, [C.FROST, C.RED], 80.0)
	var ball = T.dyn("sph", start, Vector3.ONE * 0.64, C.BRIGHTS[5], "candy", 100.0)
	var st = {"p": start, "v": Vector3.ZERO, "rolling": false, "rest": 0.0, "hits": 0}
	var topple = func(i: int, d: Vector3):
		down[i] = true
		st.hits += 1
		var bs = Basis(Vector3.UP.cross(d).normalized(), 1.45)
		mm.set_instance_transform(i, Transform3D(bs.scaled_local(Vector3(0.22, 0.6, 0.22)), spots[i] + d * 0.3 + Vector3(0, 0.12, 0)))
		T.snd("clatter", spots[i], 0.0, randf_range(1.2, 1.6), 50.0)
	T.phys(c, 16.0, func(p0: Vector3, p1: Vector3, delta: float):
		if st.rest > 0.0:
			st.rest -= delta
			if st.rest <= 0.0:
				st.p = start
				st.v = Vector3.ZERO
				st.rolling = false
				st.hits = 0
				ball.position = start
				for i in 6:
					down[i] = false
					mm.set_instance_transform(i, xfs[i])
			return
		if not st.rolling:
			var rel: Vector3 = st.p - p1
			var dv: Vector3 = (p1 - p0) / maxf(delta, 0.001)
			dv.y = 0.0
			if rel.length() < 0.6 and dv.length() > 0.8 and dv.dot(rel) > 0.0:
				st.rolling = true
				st.v = dv.normalized() * clampf(dv.length() * 1.6, 4.0, 11.0)
				T.snd("tonk", st.p, 0.0, 0.5, 50.0)
			return
		st.p += st.v * delta
		ball.position = st.p
		ball.rotate(Vector3(st.v.z, 0, -st.v.x).normalized(), (st.v as Vector3).length() * delta / 0.32)
		var d: Vector3 = (st.v as Vector3).normalized()
		for i in 6:
			if not down[i] and Vector2(st.p.x - spots[i].x, st.p.z - spots[i].z).length() < 0.42:
				topple.call(i, d)
		# A falling pin takes the ones right behind it, and so on back.
		for sweep in 3:
			for i in 6:
				if not down[i]:
					continue
				for j in 6:
					var back: Vector3 = spots[j] - spots[i]
					if not down[j] and back.dot(d) > 0.2 and back.length() < 0.7:
						topple.call(j, d)
		var out: Vector3 = st.p - c
		if absf(out.z) > 1.3 or absf(out.x) > 4.6:
			st.rest = 2.5
			if st.hits == 6:
				T.say("STRIKE. All six. The pins request a transfer to a quieter department.")
				T.egg("t_bowling")
			elif st.hits > 0:
				T.say("%d of 6. A strike needs the front pin, dead centre." % st.hits)
			else:
				T.say("Gutter ball. The gumball is embarrassed for both of you."))
	f.tag(isl, "one push. six pins.", c + Vector3(-3.3, 1.6, 0), 20.0, 0.003)
	f.rec("t_bowling", [["at", start + Vector3(-1.5, 0, 0), 150], ["fly", start + Vector3(-1.5, 0, 0), start + Vector3(-0.2, 0, 0), 4.0], ["at", c + Vector3(0, 4, 0), 200]])
