extends RefCounted
## Candy City finds for the drone's tools.
##   Grabber claw (everybody has one): things to pick up and take somewhere
##     (candy_carry.gd: group "grabbable", claw_grabbed / claw_released).
##   Paintball launcher (a story unlock): bodies with paint_hit(point, normal, color).
##   Shock pulse (a story unlock): group "shockable", shock_hit(drone, strength).
## Built last, on top of things the other files have already put down
## (they leave what is needed in finds.shared). Paint and shock finds are
## "hard": their hints name the tool.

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


func build(isl: Dictionary) -> void:
	_claw(isl)
	_paint(isl)
	_shock(isl)


func _done(id: String, at: Vector3, text: String, col: Color) -> Callable:
	return func(_body):
		T.burst(at, col, 18, 0.07, 3.0)
		T.snd("pop", at, 2.0, 1.4, 60.0)
		if T.found(id):
			T.say(text)
		T.egg(id)


# --- Grabber claw -------------------------------------------------------------------

func _claw(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var sh: Dictionary = f.shared
	# Moop's lunch is in the sprinkle cannon. Moop is at Cocoa Falls.
	var moop: Vector3 = Vector3(-58, -8, -44) + Vector3(0, 1.0, 0)
	var lunch = func(bits):
		bits.box(Vector3.ZERO, Vector3(0.34, 0.2, 0.26), C.MINT)
		bits.box(Vector3(0, 0.12, 0), Vector3(0.2, 0.04, 0.04), C.FROST)
	_item("c_lunch", sh.cannon_lunch, lunch, 0.16, 0.06, moop, 2.4, "Moop has lunch. Moop says thank you with his mouth full.", C.MINT)
	# The other sock, on Lost Luggage, belongs in the Archive's returns box.
	var sock = func(bits):
		bits.box(Vector3(0, 0.1, 0), Vector3(0.16, 0.44, 0.16), C.FROST)
		bits.box(Vector3(0.1, -0.16, 0), Vector3(0.36, 0.14, 0.16), C.FROST)
		bits.box(Vector3(0, 0.3, 0), Vector3(0.17, 0.08, 0.17), C.RED)
	_item("c_sock", sh.luggage + Vector3(1.6, 0.9, 2.6), sock, 0.2, 0.05, sh.archive_tray, 1.5, "Filed. Under 'foot glove, the other one'.", C.FROST)
	# A very small bear, stranded on the Wafer-Thin Island, wants the picnic.
	var baby = func(bits):
		bits.sph(Vector3(0, 0.0, 0), Vector3(0.3, 0.34, 0.26), C.BRIGHTS[6])
		bits.sph(Vector3(0, 0.22, 0), Vector3.ONE * 0.22, C.BRIGHTS[6])
		for e in [-1.0, 1.0]:
			bits.sph(Vector3(0.09 * e, 0.34, 0), Vector3.ONE * 0.08, C.BRIGHTS[6])
			bits.sph(Vector3(0.045 * e, 0.25, 0.1), Vector3.ONE * 0.03, C.LICORICE)
	_item("c_bear", sh.thin_ledge, baby, 0.2, 0.08, D.ISLANDS.picnic[0] + Vector3(0, 0.5, 0), 2.4, "Home in time for the picnic. The big bears pretend they were not worried.", C.BRIGHTS[6])
	# A marshmallow for the catapult.
	var mallow = func(bits):
		bits.cyl(Vector3(0, -0.14, 0), 0.17, 0.28, C.FROST)
	var spoon: Vector3 = sh.catapult_spoon
	_item("c_marshmallow", sh.catapult_side, mallow, 0.18, 0.04, spoon + Vector3(0, 0.15, 0), 0.75, "Loaded and launched. Somewhere east of here it is snowing marshmallow.", C.FROST, func():
		sh.catapult_fire.call(false))
	# The cherry that fell off Pavlova Tower.
	var cherry = func(bits):
		bits.sph(Vector3.ZERO, Vector3.ONE * 0.44, Color(0.85, 0.05, 0.15))
		bits.tube(Vector3(0, 0.18, 0), Vector3(0.1, 0.5, 0.04), 0.02, Color(0.3, 0.5, 0.15))
	var pav: Vector3 = sh.pavlova
	f.plate(isl, "MISSING: one cherry\n(last seen: on top)", pav + Vector3(0, 1.4, 3.3), 0.0, 9.0, 0.002)
	_item("c_cherry", pav + Vector3(4.0, 0.25, 0.6), cherry, 0.22, 0.05, pav + Vector3(0, 6.6, 0), 1.3, "The cherry is back on top. Pavlova Tower is complete, and slightly smug.", C.RED)
	# A chocolate coin from the bank roof, for the wishing well.
	var coin = func(bits):
		bits.cyl(Vector3(0, -0.03, 0), 0.2, 0.06, C.GOLD)
	_item("c_coin", D.ISLANDS.market[0] + Vector3(11.6, 3.0, -18.6), coin, 0.14, 0.03, sh.well, 0.9, "Ploink. A proper wish, paid for. The well upgrades you to 'valued customer'.", C.GOLD)
	# The complaint, by hand, to the complaints desk.
	var letter = func(bits):
		bits.box(Vector3.ZERO, Vector3(0.36, 0.03, 0.24), C.FROST)
		bits.box(Vector3(0, 0.02, 0), Vector3(0.08, 0.01, 0.08), C.RED)
	_item("c_letter", sh.typewriter, letter, 0.14, 0.02, sh.in_tray, 1.3, "Complaint delivered, by the party complained about. Grizzle needs a new form for this.", C.FROST)


func _item(id: String, home: Vector3, build: Callable, radius: float, kg: float, target: Vector3, r: float, again: String, col: Color, extra := Callable()) -> void:
	var done = _done(id, target, again, col)
	var body = f.carry(home, build, radius, kg, target, r, func(bd):
		if extra.is_valid():
			extra.call()
		done.call(bd))
	f.places_at[id] = home
	f.rec(id, [["carry", body, target]])


# --- Paintball launcher ---------------------------------------------------------------

func _paint(isl: Dictionary) -> void:
	var k: Kit = isl.kit
	var sh: Dictionary = f.shared
	# A Glonk artist on Pavlova's crumb with a blank canvas.
	var pav: Vector3 = sh.pavlova
	var at = pav + Vector3(-3.6, 0, 2.2)
	var yaw = 2.3
	var bs = Kit.yaw(yaw)
	var board = at + Vector3(0, 1.3, 0)
	for s in [-0.5, 0.5]:
		k.tube(at + bs.x * s, board + Vector3(0, 0.5, 0), 0.03, C.WAFER, true)
	k.box(board, Vector3(1.5, 1.1, 0.06), C.FROST, false, "matte", bs)
	var g = f.glonk(isl, at + bs.x * 1.5, yaw, 390, "Daub\nArtist (blocked)", 42.0)
	f.chat(isl, g, at + bs.x * 1.5, "Daub", ["It is called 'White, On White, By Nobody'. I hate it. If only something would HIT it.", "A paintball launcher would be a start. I am told the shop has one.", "Art is suffering. Mine is mostly waiting."], "", 2.4)
	var splats: Array = []
	var st = {"n": 0}
	var shape = BoxShape3D.new()
	shape.size = Vector3(1.5, 1.1, 0.08)
	var canvas = f.react(board, shape, func(point: Vector3, normal: Vector3, color: Color):
		st.n += 1
		if splats.size() >= 10:
			splats.pop_front().queue_free()
		var s = T.dyn("sph", point - city.global_position, Vector3(0.34, 0.34, 0.05), color, "matte", 50.0)
		s.basis = Kit.up_basis(normal.normalized() if normal.length() > 0.1 else bs.z).scaled_local(Vector3(0.34, 0.04, 0.34))
		splats.append(s)
		T.snd("pop", board, 0.0, 1.5, 40.0)
		if st.n == 5:
			g.cheer()
			T.say("Daub: \"FIVE splats. It is finished. It is called 'Assault By Insect'. It will hang in the gallery.\"")
			T.egg("k_canvas"))
	canvas.basis = bs
	f.places_at["k_canvas"] = board
	f.rec("k_canvas", [["at", board + bs.z * 3.0, 20], ["do", func(_d):
		for i in 5:
			canvas.paint_hit(city.to_world(board + bs.z * 0.05 + bs.x * (i * 0.2 - 0.4)), bs.z, C.BRIGHTS[i])]])
	# The Everlasting Gobstopper takes paint.
	if sh.has("gob"):
		var ball: MeshInstance3D = sh.gob.ball
		var gs = SphereShape3D.new()
		gs.radius = 0.68        # outside the toy's own hit ball, so paint lands here first
		var gob = f.react(sh.gob.c, gs, func(_point: Vector3, _normal: Vector3, color: Color):
			ball.material_override = T.dmat(color)
			T.snd("pop", sh.gob.c, 0.0, 1.2, 40.0)
			T.say("The gobstopper is now YOUR colour. It will sulk back to its own in a hit or two.")
			T.egg("k_gobstopper"), Callable(), false)
		f.rec("k_gobstopper", [["at", sh.gob.c + Vector3(0, 0, 3), 20], ["do", func(_d): gob.paint_hit(city.to_world(sh.gob.c), Vector3.BACK, Color(0.2, 0.9, 0.9))]])
	# The statue is not a statue.
	if sh.has("statue"):
		var cap = CapsuleShape3D.new()
		cap.radius = 0.32
		cap.height = 1.15
		var sg = sh.statue.g
		var stat = f.react(sh.statue.p, cap, func(_point: Vector3, _normal: Vector3, _color: Color):
			sg.cheer()
			T.snd("eep", sh.statue.p, 2.0, 1.0, 50.0)
			T.say("The Statue: \"AAGH! Cold! ...I mean. Statues enjoy paint. This is fine. Tell no one I moved.\"")
			T.egg("k_statue"))
		f.rec("k_statue", [["at", sh.statue.p + Vector3(0, 0.5, 3), 20], ["do", func(_d): stat.paint_hit(city.to_world(sh.statue.p), Vector3.BACK, C.PINK)]])


# --- Shock pulse ---------------------------------------------------------------------

func _shock(_isl: Dictionary) -> void:
	var sh: Dictionary = f.shared
	if sh.has("poprocks"):
		var n = f.react(sh.poprocks.c, null, Callable(), func(_drone, strength: float):
			if strength < 0.15:
				return
			sh.poprocks.all.call()
			T.say("Every pop rock at once. For one second Cocoa Falls was a drum kit.")
			T.egg("s_poprocks"))
		f.rec("s_poprocks", [["at", sh.poprocks.c + Vector3(0, 2, 0), 20], ["do", func(d): n.shock_hit(d, 0.8)]])
	if sh.has("school"):
		var n = f.react(sh.school.p + Vector3(0, 1, 0), null, Callable(), func(_drone, strength: float):
			if strength < 0.15:
				return
			for g in sh.school.all:
				g.cheer()
			T.snd("eep", sh.school.p, 4.0, 1.5, 60.0)
			T.say("Miss Plink: \"Thank you. That is the first time this class has all been awake at once.\"")
			T.egg("s_class"))
		f.rec("s_class", [["at", sh.school.p + Vector3(0, 2.5, 0), 20], ["do", func(d): n.shock_hit(d, 0.8)]])
	if sh.has("carousel"):
		var n = f.react(sh.carousel.c, null, Callable(), func(_drone, strength: float):
			if strength < 0.15:
				return
			sh.carousel.st.w = 2.4
			T.snd("spark", sh.carousel.c, 4.0, 0.8, 60.0)
			T.say("A jump start! The carousel turns on its own for the first time since somebody ate the motor.")
			T.egg("s_carousel"))
		f.rec("s_carousel", [["at", sh.carousel.c + Vector3(0, 3, 0), 20], ["do", func(d): n.shock_hit(d, 0.8)]])
	# The intern on Cloud Nine. The sign says do not wake.
	var nap: Dictionary = city.islands.get("nap", {})
	if not nap.is_empty():
		var sleeper: Node3D = null
		for c in nap.root.get_children():
			if c.get("seed") == 11:
				sleeper = c
		var p: Vector3 = nap.c + Vector3(-1.0, 0.6, 0.4)
		var n = f.react(p, null, Callable(), func(_drone, strength: float):
			if strength < 0.15:
				return
			if sleeper != null:
				var y0 = 0.25
				var tw = T.create_tween()
				tw.tween_property(sleeper, "position:y", y0 + 1.2, 0.18)
				tw.tween_property(sleeper, "position:y", y0, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			T.snd("eep", p, 4.0, 0.9, 60.0)
			T.say("The intern: \"I WAS DOING FIELD WORK.\" (Asleep again inside four seconds. A professional.)")
			T.egg("s_wake"))
		f.rec("s_wake", [["at", p + Vector3(0, 2, 0), 20], ["do", func(d): n.shock_hit(d, 0.8)]])
