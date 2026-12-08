extends RefCounted
## Candy City finds: the hard ones. Only at night, only in the Sugar-Coat
## Cloak, only after another find, only with a clue from somewhere else,
## only if you are quick, or only if you wait. Every one has a `hint` in
## candy_data.gd, and the Hint Desk on Sprinkle Square reads them out.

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


## The Hint Desk: Archivist Fenn counts what you have found and reads out
## the hint for something you have not.
func hint_desk(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.5)
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	var desk = at + bs.z * 0.8
	k.box(desk + Vector3(0, 0.45, 0), Vector3(1.6, 0.9, 0.6), C.LILAC, false, "candy", bs)
	k.col_box(desk + Vector3(0, 0.45, 0), Vector3(1.6, 0.9, 0.6), bs)
	for i in 5:
		k.box(desk + bs.x * (-0.5 + i * 0.22) + Vector3(0, 1.05, 0), Vector3(0.06, 0.3, 0.4), C.PASTELS[i], true, "matte", bs)
	f.tag(isl, "HINT DESK\ncatalogue of everything findable", at + Vector3(0, 2.4, 0), 26.0)
	var g = f.glonk(isl, at, yaw, 380, "Archivist Fenn", 42.0)
	var st = {"i": 0}
	T.zone(isl.c + at + Vector3(0, 0.9, 0), 2.8, func():
		g.talk_for(4.0)
		var left: Array = []
		for id in D.EGGS:
			if D.EGGS[id].has("hint") and not T.found(id):
				left.append(id)
		var have = city.eggs.count() if city.eggs != null else 0
		if left.is_empty():
			T.say("Fenn: \"%d of %d catalogued. I have no hints left. The rest you must simply bump into.\"" % [have, D.EGGS.size()])
			return
		var id: String = left[st.i % left.size()]
		st.i += 1
		T.say("Fenn: \"%d of %d catalogued. Unfiled: '%s'. %s\"" % [have, D.EGGS.size(), D.EGGS[id].name, D.EGGS[id].hint]))


## After dark a Glonk sleepwalks round the landing spot on the square.
func sleepwalker(isl: Dictionary, centre: Vector3, rad: float) -> void:
	var g = b._person(isl, centre + Vector3(rad, 0, 0), 381, 0.0, 45.0)
	g.look_at_camera = false
	g.auto_greet = false
	g.visible = false
	var st = {"a": 0.0, "chk": 0.0, "night": false}
	var c0: Vector3 = isl.c + centre
	T.anim(c0, 60.0, func(delta: float):
		st.chk -= delta
		if st.chk <= 0.0:
			st.chk = 1.0
			st.night = city.is_night()
			g.visible = st.night
		if not st.night:
			return
		st.a += delta * 0.35
		g.position = centre + dir(st.a) * rad
		g.rotation = Vector3(0, st.a + PI * 0.5, sin(st.a * 5.0) * 0.08)
		if city.dpos().distance_to(c0 + dir(st.a) * rad + Vector3(0, 0.8, 0)) < 2.0 and not T.found("x_sleepwalker"):
			g.talk_for(3.0)
			T.egg("x_sleepwalker"))
	var follow = func():
		return c0 + dir(st.a) * rad + Vector3(0.5, 1.0, 0.5)
	f.rec("x_sleepwalker", [["night", true], ["at", c0 + Vector3(0, 4, 0), 90], ["track", follow, 200], ["night", null]])


## The one that got away: once you have the golden gumball, its twin does
## laps of Gingerbread Row. Catch it.
func runaway(isl: Dictionary) -> void:
	var c0: Vector3 = isl.c + Vector3(0, 3.0, 0)
	var ball = T.dyn("sph", c0, Vector3.ONE * 0.5, C.GOLD, "glow", 120.0)
	ball.visible = false
	var st = {"a": 0.0, "chk": 0.0, "on": false, "p": c0, "w": 0.55}
	T.anim(c0, 90.0, func(delta: float):
		st.chk -= delta
		if st.chk <= 0.0:
			st.chk = 1.0
			st.on = T.found("golden") and not T.found("x_runaway")
			ball.visible = st.on
		if not st.on:
			return
		var dp: Vector3 = city.dpos()
		# It speeds up when you get close, and now and then doubles back.
		var near = dp.distance_to(st.p) < 5.0
		st.a += (st.w * (1.5 if near else 1.0)) * delta * (1.0 if sin(T.clock() * 0.23) > -0.6 else -1.0)
		st.p = c0 + dir(st.a) * 13.0 + Vector3(0, sin(st.a * 3.0) * 1.5, 0)
		ball.position = st.p
		if dp.distance_to(st.p) < 0.55:
			st.on = false
			ball.visible = false
			T.burst(st.p, C.GOLD, 30, 0.08, 5.0)
			T.snd("glass", st.p, 4.0, 1.6, 80.0)
			T.egg("x_runaway"))
	var chase = func():
		return st.p
	f.rec("x_runaway", [["need", "golden"], ["at", c0 + Vector3(0, 5, 0), 90], ["track", chase, 200]])
	f.rec("golden", [["do", func(_d): city.eggs.find("golden")]])


## The Dessert Club. Desserts only: the bouncer cannot tell a cloaked
## drone from a tiramisu.
func club(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	b._box_walls(isl, at, yaw, Vector3(3.0, 2.2, 3.0), 0.15, C.JAM.darkened(0.3), "candy", {"front": [[0.0, 1.0, 0.0, 1.7]]})
	k.box(at + Vector3(0, 2.27, 0), Vector3(3.2, 0.14, 3.2), C.LICORICE, false, "candy", bs)
	k.col_box(at + Vector3(0, 2.27, 0), Vector3(3.2, 0.14, 3.2), bs)
	var door = at + bs.z * 1.42 + Vector3(0, 0.85, 0)
	var g = T.gate(o + door, Vector3(1.0, 1.7, 0.1), bs, C.GOLD, Vector3(0, -1.75, 0), "candy")
	f.plate(isl, "THE DESSERT CLUB\nmembers only. desserts only.", at + bs.z * 1.56 + Vector3(0, 1.95, 0), yaw, 16.0, 0.0024)
	k.inside = true
	for i in 6:
		k.box(at + bs * Vector3(-0.9 + (i % 3) * 0.9, 0.03, -0.6 + (i / 3) * 0.9), Vector3(0.8, 0.04, 0.8), C.BRIGHTS[i], false, "glow", bs)
	k.sph(at + Vector3(0, 1.8, 0), 0.3, Color(0.9, 0.95, 1.0))
	k.inside = false
	isl.brk.put("cupcake", Transform3D(bs, at + bs * Vector3(0.9, 0, -0.9)), C.PINK, {"s": 1.6, "prize": 9013})
	isl.brk.put("cherry", Transform3D(bs, at + bs * Vector3(-0.9, 0, -0.9)), Color.WHITE, {"s": 1.2})
	f.lamp(isl, at + Vector3(0, 1.7, 0), Color(1.0, 0.4, 0.8), 4.0, 1.5)
	var bp = at + bs.z * 2.2 + bs.x * 1.1
	var bouncer = f.glonk(isl, bp, yaw, 382, "Crumble\nDoor Policy", 42.0, 1.15)
	var st = {"cd": 0.0}
	T.zone(o + at + bs.z * 2.6 + Vector3(0, 0.9, 0), 2.0, func():
		bouncer.talk_for(3.0)
		if g.open:
			T.say("Crumble: \"Evening, Tiramisu.\"")
		elif city.cloaked():
			T.open_gate(g)
			T.say("Crumble: \"Name? ...You look like a tiramisu. In you go, Tiramisu.\"")
		else:
			T.say("Crumble: \"Desserts only. You are an insect. I can tell. It is the buzzing.\""))
	var mid: Vector3 = o + at + Vector3(0, 1.0, 0)
	f.place("x_club", mid, 1.0)
	f.recipes["x_club"] = [["cloak", true], ["at", mid + bs.z * 2.6, 150], ["clear", mid + bs.z * 2.6, mid], ["at", mid, 30], ["cloak", false]]


## The high dive: off the springboard at the top of the candy-cane mast,
## into a teacup sixty metres down.
func high_dive(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var m = Vector3(-8, 0, -4)
	var out = Vector3(m.x, 0, m.z).normalized()
	var a = atan2(out.x, out.z)
	var root = m + Vector3(0, 21.0, 0)
	var end = root + out * 10.5
	k.box(root + out * 5.4 + Vector3(0, -0.06, 0), Vector3(0.9, 0.12, 10.2), C.WAFER, false, "matte", Kit.yaw(a))
	k.col_box(root + out * 5.4 + Vector3(0, -0.06, 0), Vector3(0.9, 0.12, 10.2), Kit.yaw(a))
	k.tube(m + Vector3(0, 18.0, 0), root + out * 4.0 + Vector3(0, -0.1, 0), 0.07, C.FROST)
	f.tag(isl, "HIGH DIVE\nteacup: straight down. no flapping.", end + Vector3(0, 1.4, 0), 24.0, 0.0035)
	var cup = Vector3(end.x, -44.0, end.z)
	f.drum(k, cup, 1.7, 1.5, C.FROST, 12, [], 0.12, "candy", false, true)
	k.disc(cup + Vector3(0, -0.2, 0), 2.8, 0.14, C.PINK.lightened(0.3))
	k.col_cyl(cup + Vector3(0, -0.2, 0), 2.8, 0.14)
	k.cyl(cup + Vector3(0, 1.2, 0), 1.56, 0.04, Color(0.7, 0.45, 0.2), false, "glow")
	k.torus(cup + out * 2.1 + Vector3(0, 0.8, 0), 0.5, C.FROST, false, "candy", Kit.yaw(a) * Basis(Vector3.FORWARD, PI * 0.5), true)
	for i in 3:
		var q = cup + dir(i * 2.1) * 2.4 + Vector3(0, -0.1, 0)
		k.tube(q, q + Vector3(0, 5.0, 0) + dir(i * 2.1) * 1.5, 0.02, C.LICORICE, true)
		k.sph(q + Vector3(0, 5.7, 0) + dir(i * 2.1) * 1.5, 0.8, C.BRIGHTS[i * 2])
	var tip: Vector3 = o + end + Vector3(0, 0.25, 0) - out * 0.6
	var st = {"t": -99.0}
	f.perch(tip, 1.0, 0.4, func():
		st.t = T.clock()
		T.say("On the board. The teacup is directly below. Probably."))
	f.ring(o + cup + Vector3(0, 1.5, 0), Vector3.UP, 1.55, func(sgn: float, speed: float):
		if sgn > 0.0:
			return
		var v: Vector3 = city.drone.linear_velocity
		T.fling(Vector3(v.x * 0.2, -1.0, v.z * 0.2))
		T.burst(o + cup + Vector3(0, 1.4, 0), Color(0.7, 0.45, 0.2), 30, 0.08, 6.0)
		T.snd("pop", o + cup, 6.0, 0.5, 120.0)
		if T.clock() - st.t < 20.0 and speed >= 10.0:
			T.say("SPLOSH. Sixty metres into a teacup. The judges give it a 9. The tea gives it a 2.")
			T.egg("x_dive")
		else:
			T.say("Plop. That was a paddle. The dive starts on the springboard, and it is FAST."), 14.0)
	f.rec("x_dive", [["at", tip, 50], ["fly", tip + out * 0.6 + Vector3(0, -1, 0), o + cup + Vector3(0, 0.8, 0), 14.0], ["wait", 20]])


## The cloud bus stop. The timetable says wait.
func bus_stop(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.4)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	var bs = Kit.yaw(yaw)
	k.cane(at - bs.x * 1.0, at - bs.x * 1.0 + Vector3(0, 2.4, 0), 0.05, 0.3)
	k.col_cyl(at - bs.x * 1.0, 0.05, 2.4)
	k.cyl(at - bs.x * 1.0 + Vector3(0, 2.5, -0.03), 0.34, 0.06, C.SKY, false, "candy", Basis(Vector3.RIGHT, PI * 0.5))
	f.plate(isl, "CLOUD BUS\nevery 20 seconds\n(approx.) (ish.)", at - bs.x * 1.0 + Vector3(0, 1.7, 0.06), yaw, 12.0, 0.0022)
	k.box(at + Vector3(0, 0.4, 0), Vector3(1.4, 0.1, 0.5), C.WAFER, false, "matte", bs)
	k.col_box(at + Vector3(0, 0.2, 0), Vector3(1.4, 0.5, 0.5), bs)
	var bus = T.dyn(T.blob_mesh(), o + at + Vector3(0, -60, 0), Vector3(2.2, 1.4, 1.6), C.SKY.lightened(0.6), "matte", 200.0)
	var seat: Vector3 = o + at + Vector3(0, 0.56, 0)
	var st = {"said": false, "busy": 0.0}
	var progress = func(t: float):
		if t > 0.4 and not st.said:
			st.said = true
			T.say("Still waiting. The timetable says 'any minute now'. It has said that since Tuesday.")
		if t == 0.0:
			st.said = false
	f.perch(seat, 0.75, 20.0, func():
		if st.busy > T.clock():
			return
		st.busy = T.clock() + 15.0
		bus.position = seat + bs.z * 4.0 + bs.x * 40.0 + Vector3(0, 1.2, 0)
		var tw = T.create_tween()
		tw.tween_property(bus, "position", seat + bs.z * 4.0 + Vector3(0, 1.2, 0), 3.0).set_trans(Tween.TRANS_SINE)
		tw.tween_callback(func():
			T.snd("honk", seat, 0.0, 1.6, 80.0)
			T.say("The cloud bus! It does not stop. It has never stopped. But you saw it.")
			T.egg("x_bus"))
		tw.tween_interval(1.0)
		tw.tween_property(bus, "position", seat + bs.z * 4.0 - bs.x * 60.0 + Vector3(0, 1.2, 0), 4.0), 0.7, progress)
	f.rec("x_bus", [["at", seat, 1500]])


## The dessert trolley. In the cloak you are dessert: sit on the doily.
func trolley(isl: Dictionary, at: Vector3) -> void:
	at = f.spot(isl, at, 1.5)
	var k: Kit = isl.kit
	var o: Vector3 = isl.c
	k.box(at + Vector3(0, 0.75, 0), Vector3(1.5, 0.08, 0.8), C.GOLD, false, "candy")
	k.box(at + Vector3(0, 0.3, 0), Vector3(1.4, 0.06, 0.7), C.GOLD, true, "candy")
	k.col_box(at + Vector3(0, 0.42, 0), Vector3(1.5, 0.75, 0.8))
	for sx in [-0.65, 0.65]:
		for sz in [-0.35, 0.35]:
			k.tube(at + Vector3(sx, 0.1, sz), at + Vector3(sx, 0.75, sz), 0.025, C.FROST, true)
			k.sph(at + Vector3(sx, 0.08, sz), 0.08, C.LICORICE, true)
	isl.brk.put("cupcake", Transform3D(Basis(), at + Vector3(-0.5, 0.79, 0)), C.MINT, {"s": 1.1})
	isl.brk.put("cupcake", Transform3D(Basis(), at + Vector3(0.5, 0.79, 0)), C.LEMON, {"s": 1.1})
	k.cyl(at + Vector3(0, 0.79, 0), 0.24, 0.012, C.FROST, true, "matte")
	f.plate(isl, "DESSERT TROLLEY\ntoday: cupcake, [EMPTY], cupcake", at + Vector3(0, 0.5, 0.42), 0.0, 9.0, 0.0018)
	var wp = at + Vector3(0, 0, -1.1)
	var waiter = f.glonk(isl, wp, 0.0, 383, "Flan\nWaiter", 42.0)
	var seat: Vector3 = o + at + Vector3(0, 0.9, 0)
	var st = {"cd": 0.0}
	f.perch(seat, 0.4, 2.5, func():
		waiter.talk_for(3.0)
		if city.cloaked():
			waiter.cheer()
			T.say("Flan: \"Ah, the missing dessert. Table four ordered you an hour ago. Do not move.\"")
			T.egg("x_trolley")
		else:
			T.say("Flan: \"There is an insect on my trolley. If you were a dessert, that would be different.\""))
	f.rec("x_trolley", [["cloak", true], ["at", seat, 200], ["cloak", false]])


## The middle of the Great Jawbreaker: once it has cracked, sit on what is
## left.
func jaw_core(isl: Dictionary) -> void:
	var seat: Vector3 = isl.c + Vector3(0, 1.2, 0)
	f.perch(seat, 0.55, 3.0, func():
		if not T.found("jawbreaker"):
			return
		T.say("You sat on Jawbreaker Jr. for three seconds. It is warm. It is ticking. Best not.")
		T.egg("x_jaw_core"), 0.9)
	f.rec("jawbreaker", [["do", func(_d):
		for i in 60:
			city.eggs.hit(city.to_world(city.eggs.jaw_centre))]])
	f.rec("x_jaw_core", [["need", "jawbreaker"], ["at", seat, 240]])


## The Speakeasy: a hut on a crumb under the north-west sky. Knock twice,
## then three times (the memo is in Glorp's cellar).
func speakeasy(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	f.crumb(isl, c, 4.6, C.CHOC.lightened(0.2))
	b._box_walls(isl, c, 0.0, Vector3(3.0, 2.2, 3.0), 0.15, C.DCHOC.lightened(0.1), "matte", {"front": [[0.0, 1.0, 0.0, 1.7]]})
	k.box(c + Vector3(0, 2.27, 0), Vector3(3.3, 0.14, 3.3), C.LICORICE, false, "candy")
	k.col_box(c + Vector3(0, 2.27, 0), Vector3(3.3, 0.14, 3.3))
	var door = c + Vector3(0, 0.85, 1.42)
	var g = T.gate(door, Vector3(1.0, 1.7, 0.1), Basis(), C.CHOC, Vector3(0, -1.75, 0))
	k.box(door + Vector3(0, 0.45, 0.07), Vector3(0.3, 0.1, 0.02), C.LICORICE, true, "matte")
	k.inside = true
	k.box(c + Vector3(0, 0.5, -0.9), Vector3(2.2, 1.0, 0.5), C.GINGER, false, "matte")
	for i in 4:
		k.cyl(c + Vector3(-0.75 + i * 0.5, 1.0, -0.9), 0.08, 0.2, Color(0.8, 0.95, 1.0, 0.4), false, "glass")
	k.inside = false
	k.col_box(c + Vector3(0, 0.5, -0.9), Vector3(2.2, 1.0, 0.5))
	f.plate(isl, "THE SPEAKEASY\nwe serve water. plain water.\ntell NOBODY.", c + Vector3(0, 1.6, -1.3), 0.0, 6.0, 0.0018)
	f.lamp(isl, c + Vector3(0, 1.7, 0), Color(0.6, 0.8, 1.0), 4.0, 1.2)
	var knocks: Array = []
	var kp: Vector3 = door + Vector3(0, 0.2, 0.1)
	T.button(kp, 0.45, func(_pt):
		if g.open:
			return
		knocks.append(T.clock())
		T.snd("tonk", kp, 0.0, 0.6, 40.0), false)
	T.anim(c, 30.0, func(_delta: float):
		if knocks.is_empty() or T.clock() - knocks[knocks.size() - 1] < 3.0:
			return
		var groups: Array = [1]
		for i in range(1, knocks.size()):
			if knocks[i] - knocks[i - 1] > 1.0:
				groups.append(1)
			else:
				groups[groups.size() - 1] += 1
		knocks.clear()
		if groups == [2, 3]:
			T.open_gate(g)
			T.say("A slot opens. An eye stalk looks you over. The door slides down.")
		else:
			T.say("A voice behind the door: \"That is not the knock.\""))
	var mid: Vector3 = c + Vector3(0, 1.0, 0.2)
	f.place("x_knock", mid, 1.0)
	var steps: Array = [["at", kp + Vector3(0, 0, 2.5), 150]]
	for n in [2, 3]:
		for i in n:
			steps.append(["at", kp + Vector3(0, 0, 0.9), 24])
			steps.append(["fly", kp + Vector3(0, 0, 0.9), kp + Vector3(0, 0, 0.2), 3.0])
		steps.append(["at", kp + Vector3(0, 0, 2.5), 70])
	f.rec("x_knock", steps + [["at", kp + Vector3(0, 0, 2.5), 300], ["clear", mid + Vector3(0, 0, 3.0), mid], ["at", mid, 30]])


## The Reading Garden: silence, and no rushing. All the way down the row
## of arches without going faster than a stroll.
func quiet_zone(isl: Dictionary, c: Vector3) -> void:
	var k: Kit = isl.kit
	var ax = Vector3(1, 0, 0)
	var a0 = c + Vector3(2.5, 1.6, 0)
	var a1 = a0 + ax * 14.0
	f.crumb(isl, c, 2.2, C.LILAC)
	for i in 7:
		var q = a0 + ax * (i * 14.0 / 6.0)
		k.torus(q, 1.5, C.PASTELS[i % 6], false, "candy", Kit.up_basis(ax), false, 0.5)
		k.box(q + Vector3(0, 1.75, 0), Vector3(0.1, 0.4, 0.6), C.BRIGHTS[i], true, "matte")
	var g = f.glonk(isl, c + Vector3(-0.6, 0, 0.5), PI * 0.5, 384, "Librarian Shh", 42.0)
	f.tag(isl, "THE READING GARDEN\nSILENCE. no faster than 1.5 m/s. all the way through.", c + Vector3(0, 2.6, 0), 30.0)
	var st = {"on": false, "cd": 0.0}
	T.phys((a0 + a1) * 0.5, 16.0, func(_p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var t = (p1 - a0).dot(ax) / 14.0
		var off = (p1 - a0 - ax * (t * 14.0)).length()
		if t < -0.05 or t > 1.05 or off > 1.35:
			st.on = false
			return
		if t < 0.08:
			st.on = true
		if not st.on:
			return
		if city.drone.linear_velocity.length() > 1.5:
			st.on = false
			if st.cd <= 0.0:
				st.cd = 3.0
				g.talk_for(2.0)
				T.snd("hey", c, 0.0, 0.7, 40.0)
				T.say("Librarian Shh: \"SHHH. Back to the start. Slowly.\"")
		elif t > 0.96:
			st.on = false
			T.say("Librarian Shh: \"...Acceptable.\" She has stamped your card. You have a card now.")
			T.egg("x_quiet"))
	f.rec("x_quiet", [["at", a0 - ax * 0.5, 30], ["fly", a0 - ax * 0.5, a1 + ax * 0.3, 1.2]])


## The chains: finds that need two or three other things done right.
func chains(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	# Dipped in the fondue, then caught in the sprinkle cannon's blast.
	T.listen("cannon", func(_inside):
		if T.clock() < float(f.shared.get("coat_until", 0.0)):
			T.say("Chocolate, then sprinkles. You are, technically, a truffle.")
			T.egg("x_decorated"))
	if f.shared.has("fondue") and f.shared.has("cannon_btn"):
		f.rec("x_decorated", [["at", f.shared.cannon_wait, 300], ["at", f.shared.fondue, 30]] + f.toys.press(f.shared.cannon_btn) + [["at", f.shared.cannon_wait, 280]])
	# Form 27-B in triplicate: A, B, C, in that order, inside three minutes.
	var stamps: Array = []
	T.listen("stamped", func(idx):
		stamps.append([idx, T.clock()])
		if stamps.size() > 3:
			stamps.pop_front()
		if stamps.size() == 3 and stamps[0][0] == 0 and stamps[1][0] == 1 and stamps[2][0] == 2 and stamps[2][1] - stamps[0][1] < 180.0:
			T.say("Form 27-B, approved in triplicate, in order, on time. You now officially exist.")
			T.egg("x_triplicate"))
	if f.shared.has("stamp_2"):
		f.rec("x_triplicate", [["at", f.shared.stamp_0, 50], ["at", f.shared.stamp_1, 50], ["at", f.shared.stamp_2, 50]])
	# Three bells inside ninety seconds: gong, strength tester, school bell.
	var bells := {}
	T.listen("bell", func(which):
		bells[which] = T.clock()
		var n = 0
		for w in ["gong", "hammer", "school"]:
			if T.clock() - float(bells.get(w, -999.0)) < 90.0:
				n += 1
		if n == 3:
			T.say("The gong, the strongman bell and the school bell, all inside ninety seconds. Lunch, victory and home time at once.")
			T.egg("x_bells"))
	if f.shared.has("hammer") and f.shared.has("school"):
		var gong: Vector3 = D.ISLANDS.mast[0] + Vector3(-5, 1.5, 9.5)
		var h: Vector3 = f.shared.hammer
		f.rec("x_bells", f.toys.press(gong) + [["at", h + Vector3(0, 3.5, 0), 20], ["fly", h + Vector3(0, 3.5, 0), h + Vector3(0, 0.1, 0), 8.0], ["wait", 10]] + f.toys.press(f.shared.school.bell))
	# The catapult's hoop.
	if f.shared.has("catapult_spoon"):
		var fw: Vector3 = f.shared.catapult_fw
		var hoop: Vector3 = f.shared.catapult_spoon + fw * D.CATAPULT_HOOP.x + Vector3(0, D.CATAPULT_HOOP.y, 0)
		var hb = Kit.up_basis(fw)
		k.torus(hoop, 2.5, C.LEMON, false, "candy", hb, false, 0.5)
		for i in 8:
			var q = hb.x * cos(TAU * i / 8.0) + hb.z * sin(TAU * i / 8.0)
			k.sph(hoop + q * 2.5, 0.3, C.BRIGHTS[i % 7])
		f.ring(hoop, fw, 2.3, func(_sgn: float, _speed: float):
			if T.clock() - float(f.shared.get("catapult_t", -99.0)) < 4.0:
				T.say("Through the hoop, by catapult. Zibbet is calling it 'the first insect in sub-orbit'.")
				T.egg("x_catapult_hoop"), 12.0)
		f.rec("x_catapult_hoop", [["at", f.shared.catapult_spoon + Vector3(0, 0.1, 0), 20], ["free", null, null, 260]])
