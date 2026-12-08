extends RefCounted
## The second batch of Sutherlin's indoor one-offs (town_finds.gd ONEOFFS):
## attics, closets, the cupboard under the stairs, things behind things
## you have to break, and one in most of the shops that had none.
## town_finds.build_oneoff() hands over any id it does not know itself.
##
## Static, worker-thread safe (the interior worker).

const RK = preload("res://features/town/room_kit.gd")
const XB = preload("res://features/town/xb.gd")
const Builder = preload("res://features/indoor/builder.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const FINDS_PATH := "res://features/town/town_finds.gd"
const ANIM_PATH := "res://features/town/find_anim.gd"


static func _F():
	return load(FINDS_PATH)


static func _lab(px, text: String, pos: Vector3, size := 0.004, col := Color(0.12, 0.1, 0.1), yaw := 0.0) -> void:
	var l: Label3D = px.label(text, pos, yaw, size, col)
	l.outline_size = 0
	l.font_size = 48
	l.visibility_range_end = 14.0


## A moving / come-and-go part in the spot frame s (pivot `pos` there):
## [node, XB, builder]. body: it collides (a wall you burst through).
static func _an(c: Dictionary, s: Dictionary, name: String, pos: Vector3, mode: String, params := {}, body := false) -> Array:
	var n = Node3D.new()
	n.set_script(load(ANIM_PATH))
	n.name = "anim_" + name
	n.transform = (s.xf as Transform3D) * Transform3D(Basis(), pos)
	n.mode = mode
	n.params = params
	c.x.b.target.add_child(n)
	var sb: StaticBody3D = null
	if body:
		sb = StaticBody3D.new()
		sb.name = "body"
		n.add_child(sb)
	var b = Builder.new(n, sb, 5)
	b.jitter = 0.0
	b.visibility_end = 45.0
	var ax = XB.new(b, Transform3D.IDENTITY)
	ax.collide_default = body
	return [n, ax, b]


## The breakable just added through px (its item: "broken" turns true).
static func _last_item(px) -> Dictionary:
	var set = px.b.target.get_node_or_null("breakables")
	if set == null or set.items.is_empty():
		return {}
	return set.items[-1]


## The attic of a cape or a farmhouse (through a gable window), else an
## ordinary spot: {"x", "xf"} with the floor at y = 0.
static func _attic(c: Dictionary, w: float, d: float, h: float) -> Dictionary:
	if float(c.attic_y) > 0.0:
		var xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-0.6, float(c.attic_y) + 0.01, 0.0))
		return {"x": c.x.at(xf), "xf": xf, "attic": true}
	return _F()._spot(c, w, d, h)


## A closet built out from a wall: 1.9 wide, 1.3 deep, a door hole in its
## front. Returns the spot (draw inside it: back wall at z = 0).
static func _closet(c: Dictionary, col: Color) -> Dictionary:
	var s = _F()._spot(c, 1.9, 1.3, 2.6)
	var px = s.x
	var H = float(s.room.h)
	var pc = px.at(Transform3D.IDENTITY)
	pc.collide_default = true
	pc.wall_x(1.24, -0.95, 0.95, 0.0, H, 0.12, [[-0.38, 0.38, 0.0, 2.0]], col, true)
	pc.wall_z(-0.89, 0.0, 1.18, 0.0, H, 0.12, [], col, true)
	pc.wall_z(0.89, 0.0, 1.18, 0.0, H, 0.12, [], col, true)
	return s


static func build(id: String, c: Dictionary, t: Dictionary) -> bool:
	var F = _F()
	var r: RandomNumberGenerator = c.rng
	var pal: Dictionary = c.pal
	match id:
		# --- Attics ---------------------------------------------------------------------
		"treasure_map":
			var s = _attic(c, 1.4, 1.0, 1.2)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 0.45, 0.1, 0.7, pal.wood_d)
			px.cube(-0.52, 0.52, 0.45, 0.5, 0.08, 0.72, pal.gold)
			px.box(Vector3(0.6, 0.01, 0.42), Vector3(0, 0.51, 0.4), Color("#e8d39a"), Vector3(0, 12, 0))
			px.box(Vector3(0.12, 0.012, 0.03), Vector3(0.12, 0.52, 0.42), pal.red, Vector3(0, 45, 0))
			px.box(Vector3(0.12, 0.012, 0.03), Vector3(0.12, 0.52, 0.42), pal.red, Vector3(0, -45, 0))
			for k in 5:
				px.cube(-0.2 + k * 0.06, -0.17 + k * 0.06, 0.515, 0.52, 0.3 + (k % 2) * 0.05, 0.33 + (k % 2) * 0.05, pal.dark)
			px.cube(0.6, 0.66, 0.0, 0.9, 0.3, 0.36, pal.wood)
			px.cube(0.5, 0.76, 0.9, 0.96, 0.3, 0.36, pal.wood)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.4)
			t.r = 0.8
		"attic_xmas":
			var s = _attic(c, 1.4, 1.2, 1.6)
			var px = s.x
			for k in 4:
				var e = 0.5 - k * 0.11
				px.cube(-e, e, 0.2 + k * 0.28, 0.5 + k * 0.28, 0.6 - e, 0.6 + e, pal.green_d if k % 2 else pal.green)
			px.cube(-0.05, 0.05, 0.0, 0.2, 0.55, 0.65, pal.wood_d)
			var star = _an(c, s, "star", Vector3(0.75, 0.02, 0.9), "still")
			star[1].glow(-0.07, 0.07, 0.0, 0.14, -0.02, 0.02, Color("#ffd60a"))
			star[1].glow(-0.02, 0.02, 0.0, 0.14, -0.07, 0.07, Color("#ffd60a"))
			star[2].finish()
			var top = _an(c, s, "top", Vector3(0, 1.32, 0.6), "pulse", {"speed": 1.5, "hidden": true})
			top[1].glow(-0.07, 0.07, 0.0, 0.14, -0.02, 0.02, Color("#ffd60a"))
			top[1].glow(-0.02, 0.02, 0.0, 0.14, -0.07, 0.07, Color("#ffd60a"))
			top[2].finish()
			for k in 12:
				var a = k * 1.9
				var e = 0.5 - (k % 4) * 0.11
				px.glow(cos(a) * e - 0.025, cos(a) * e + 0.025, 0.3 + (k % 4) * 0.28, 0.35 + (k % 4) * 0.28, 0.6 + sin(a) * e - 0.025, 0.6 + sin(a) * e + 0.025,
					[Color("#ff3b30"), Color("#0a84ff"), Color("#ffd60a")][k % 3])
			for k in 3:
				px.cube(-0.7 + k * 0.5, -0.4 + k * 0.5, 0.0, 0.2 + k * 0.05, 0.05, 0.3, [pal.red, pal.gold, pal.accent][k])
			t.type = "grab"
			t["pts"] = [(s.xf as Transform3D) * Vector3(0.75, 0.2, 0.9), (s.xf as Transform3D) * Vector3(0, 1.45, 0.6)]
			t["pr"] = 0.45
			t["grab_node"] = star[0].name
			t["grab_off"] = Vector3(0, -0.12, 0)
			t["carry_text"] = "The star! It goes on top of the tree."
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.6)
			t.r = 1.6
			t["hide_found"] = [star[0].name]
			t["show_found"] = [top[0].name]
			t["spin_found"] = [top[0].name]
		"attic_telescope":
			var s = _attic(c, 1.2, 1.2, 1.5)
			var px = s.x
			for k in 3:
				px.box(Vector3(0.03, 0.9, 0.03), Vector3(cos(k * 2.1) * 0.2, 0.42, 0.5 + sin(k * 2.1) * 0.2), pal.wood_d, Vector3(sin(k * 2.1) * 20.0, 0, -cos(k * 2.1) * 20.0))
			px.box(Vector3(0.14, 0.14, 0.9), Vector3(0, 0.95, 0.5), pal.white, Vector3(-28, 0, 0))
			px.box(Vector3(0.05, 0.12, 0.05), Vector3(0, 0.78, 0.9), pal.dark, Vector3(-28, 0, 0))
			px.cube(0.4, 0.8, 0.0, 0.4, 0.2, 0.6, pal.card)
			px.box(Vector3(0.5, 0.01, 0.36), Vector3(0.6, 0.41, 0.4), Color("#1a237e"), Vector3(0, 10, 0))
			for k in 6:
				px.glow(0.42 + k * 0.06, 0.44 + k * 0.06, 0.416, 0.42, 0.3 + ((k * 7) % 5) * 0.04, 0.32 + ((k * 7) % 5) * 0.04, Color("#fdfefe"))
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 1.05)
			t.r = 0.5
		"attic_accordions":
			var s = _attic(c, 1.8, 0.8, 1.3)
			var px = s.x
			for k in 5:
				var cx = -0.75 + k * 0.38
				px.cube(cx - 0.15, cx - 0.09, 0.0, 0.42, 0.2, 0.5, [pal.red, pal.dark, Color("#1a5276"), pal.red, pal.white][k])
				px.cube(cx + 0.09, cx + 0.15, 0.0, 0.42, 0.2, 0.5, [pal.red, pal.dark, Color("#1a5276"), pal.red, pal.white][k])
				for j in 4:
					px.cube(cx - 0.09 + j * 0.045, cx - 0.07 + j * 0.045, 0.02, 0.4, 0.22, 0.48, pal.white if j % 2 else pal.dark)
			px.cube(-0.3, 0.3, 0.5, 0.8, 0.02, 0.04, pal.gold)
			_lab(px, "POLKA CHAMPION\n1971 - 1979", Vector3(0, 0.65, 0.045), 0.0022)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.6, 0.6)
			t.r = 0.9
		# --- Closets, cupboards, holes ---------------------------------------------------
		"closet_coats":
			var s = _closet(c, pal.paint2)
			var px = s.x
			px.cube(-0.83, 0.83, 1.85, 1.89, 0.4, 0.44, pal.metal)
			for k in 7:
				var cx = -0.7 + k * 0.23
				px.cube(cx - 0.1, cx + 0.1, 0.5, 1.82, 0.3, 0.56, [Color("#7b5a3a"), Color("#d9cdb8"), Color("#3a3a3a"), Color("#a67b5b"), Color("#f1ece1"), Color("#5a4632"), Color("#8a8f98")][k])
			Breakable.picture(px, Vector3(0, 1.2, 0.0), 0.0, 2)
			t["brk"] = _last_item(px)
			px.glow(-0.2, 0.2, 1.0, 1.4, 0.004, 0.01, Color("#dff3ff"))
			px.cube(-0.01, 0.01, 1.02, 1.3, 0.01, 0.016, pal.dark)
			px.glow(-0.03, 0.03, 1.3, 1.36, 0.01, 0.018, Color("#ffe6a8"))
			t.type = "break"
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.6)
			t.r = 1.0
			t["hint_r"] = 2.2
		"closet_shoes":
			var s = _closet(c, pal.paint2)
			var px = s.x
			for lv in 6:
				px.cube(-0.83, 0.83, 0.2 + lv * 0.34, 0.22 + lv * 0.34, 0.0, 0.3, pal.wood)
				for k in 8:
					var cx = -0.75 + k * 0.21
					px.cube(cx - 0.05, cx + 0.05, 0.22 + lv * 0.34, 0.32 + lv * 0.34 + (k % 3) * 0.03, 0.04, 0.28, Color.from_hsv(float((k * 5 + lv * 3) % 17) / 17.0, 0.55, 0.7))
			_lab(px, "LEFT SHOES ONLY", Vector3(0, 2.25, 1.31), 0.003, Color(0.2, 0.2, 0.2))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.7)
			t.r = 0.7
		"closet_kitten":
			var s = _closet(c, pal.paint2)
			var px = s.x
			px.cube(-0.83, 0.83, 0.0, 2.2, 0.0, 0.012, pal.dark)
			px.cube(-0.6, 0.6, 0.0, 0.5, 0.05, 0.6, pal.card)
			px.cube(-0.5, 0.5, 0.5, 0.56, 0.1, 0.55, pal.bed)
			px.glow(-0.12, -0.05, 0.75, 0.8, 0.3, 0.31, Color("#d7f25a"))
			px.glow(0.05, 0.12, 0.75, 0.8, 0.3, 0.31, Color("#d7f25a"))
			RK.cat(px.at(Transform3D(Basis().scaled(Vector3.ONE * 0.55), Vector3(0, 0.56, 0.2))), Vector3.ZERO, 0.0, Color("#3a3a3a"))
			_lab(px, "MONSTER\n(do not open)", Vector3(0, 2.25, 1.31), 0.003, Color(0.6, 0.1, 0.1))
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.9, 0.8)
			t.r = 0.6
			t["hint_r"] = 2.4
		"under_stairs":
			# Two-storey houses: the cupboard under the stairs (the tin's old spot).
			var w: float = c.w
			var d: float = c.d
			var o = Vector3(w * 0.5 - 0.7, 0.0, -d * 0.5 + 1.05) if str(c.kit) == "farm" else Vector3.ZERO
			var px = c.x.at(Transform3D(Basis(), o))
			if str(c.kit) != "farm":
				var s = F._spot(c, 1.0, 0.8, 0.8)
				px = s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.4)))
				o = (s.xf as Transform3D) * Vector3(0, 0, 0.4)
			px.cube(-0.4, 0.4, 0.0, 0.1, -0.35, 0.35, pal.bed)
			px.cube(-0.4, -0.2, 0.1, 0.16, -0.3, 0.3, pal.white)
			px.glow(0.25, 0.33, 0.0, 0.2, 0.2, 0.28, Color("#ffe6a8"))
			px.cube(0.1, 0.4, 0.0, 0.02, -0.3, 0.0, pal.rug)
			for k in 4:
				px.cube(-0.1 + k * 0.07, -0.05 + k * 0.07, 0.1, 0.24, 0.3, 0.34, [pal.red, pal.gold, pal.green, pal.accent][k])
			px.cube(-0.2, 0.2, 0.5, 0.62, 0.36, 0.37, pal.card)
			_lab(px, "NO WIZARDS HERE.\nGO AWAY.", Vector3(0, 0.56, 0.375), 0.0014, Color(0.1, 0.1, 0.1), 180.0)
			t.pos = o + Vector3(0, 0.35, 0)
			t.r = 0.55
			t["hint_r"] = 2.5
		"mouse_hole":
			var s = F._spot(c, 0.9, 0.5, 0.5, {"flat": true})
			var px = s.x
			px.cube(-0.16, 0.16, 0.0, 0.2, 0.0, 0.012, pal.dark)
			px.cube(-0.1, 0.1, 0.2, 0.27, 0.0, 0.012, pal.dark)
			px.glow(-0.13, 0.13, 0.0, 0.18, 0.012, 0.016, Color("#ffcf7a"))
			px.cube(-0.1, -0.02, 0.0, 0.06, 0.016, 0.02, pal.red)
			px.cube(0.02, 0.1, 0.0, 0.1, 0.016, 0.02, pal.wood_d)
			px.cube(-0.3, 0.3, 0.0, 0.005, 0.02, 0.25, pal.rug)
			px.cube(0.2, 0.26, 0.0, 0.05, 0.1, 0.16, Color("#f4d03f"))
			_lab(px, "WELCOME", Vector3(0, 0.003, 0.14), 0.0007, Color(1, 1, 0.9))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.18, 0.3)
			t.r = 0.4
			t["hint_r"] = 2.0
		# --- Break it -------------------------------------------------------------------
		"piggy_bank":
			var s = F._spot(c, 0.9, 0.5, 1.4)
			var px = s.x
			px.cube(-0.4, 0.4, 0.0, 0.9, 0.05, 0.45, pal.wood)
			RK.solid(px, 0.8, 0.9, 0.4, 0.0, 0.05)
			Breakable.add(px, "vase", Transform3D(Basis().scaled(Vector3(1.6, 1.0, 1.6)), Vector3(0, 0.9, 0.25)), {"color": Color("#f48fb1")})
			t["brk"] = _last_item(px)
			_lab(px, "COLLEGE FUND\n(or a boat)", Vector3(0, 0.6, 0.455), 0.0024)
			t.type = "break"
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.25)
			t.r = 0.8
			t["hint_r"] = 2.0
		"cookie_jar":
			var s = F._spot(c, 1.0, 0.4, 2.1)
			var px = s.x
			px.cube(-0.5, 0.5, 1.7, 1.74, 0.0, 0.3, pal.wood)
			px.cube(-0.45, -0.41, 1.5, 1.7, 0.0, 0.26, pal.wood_d)
			px.cube(0.41, 0.45, 1.5, 1.7, 0.0, 0.26, pal.wood_d)
			Breakable.add(px, "pot", Transform3D(Basis(), Vector3(0, 1.74, 0.15)), {"color": Color("#5dade2")})
			t["brk"] = _last_item(px)
			px.cube(-0.2, 0.2, 1.3, 1.44, 0.0, 0.01, pal.white)
			_lab(px, "COOKIES\n(too high for you)", Vector3(0, 1.37, 0.015), 0.002)
			t.type = "break"
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.9, 0.2)
			t.r = 0.8
			t["hint_r"] = 2.0
		# --- Rooms of somebody's hobby --------------------------------------------------
		"cereal_museum":
			var s = F._spot(c, 2.4, 0.3, 2.2, {"flat": true, "from": 0.5})
			var px = s.x
			for lv in 4:
				px.cube(-1.2, 1.2, 0.6 + lv * 0.4, 0.62 + lv * 0.4, 0.0, 0.14, pal.wood)
				for k in 9:
					var cx = -1.08 + k * 0.27
					px.cube(cx - 0.1, cx + 0.1, 0.62 + lv * 0.4, 0.94 + lv * 0.4, 0.02, 0.1, Color.from_hsv(float((k * 3 + lv * 5) % 11) / 11.0, 0.75, 0.9))
					px.cube(cx - 0.06, cx + 0.06, 0.72 + lv * 0.4, 0.84 + lv * 0.4, 0.1, 0.104, pal.white)
			_lab(px, "PART OF A COMPLETE BREAKFAST\n1979 - 1994", Vector3(0, 2.25, 0.02), 0.003)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.7)
			t.r = 1.3
		"bonsai_forest":
			var s = F._spot(c, 2.2, 0.8, 1.4)
			var px = s.x
			F._table(px, 2.2, 0.8, 0.75, pal.wood)
			px.cube(-1.05, 1.05, 0.75, 0.78, 0.05, 0.75, Color("#e8d39a"))
			for k in 11:
				var cx = -0.95 + (k % 6) * 0.38 + (k / 6) * 0.19
				var cz = 0.25 + (k / 6) * 0.32
				px.cube(cx - 0.07, cx + 0.07, 0.78, 0.82, cz - 0.05, cz + 0.05, pal.pot)
				px.box(Vector3(0.02, 0.14, 0.02), Vector3(cx, 0.89, cz), pal.wood_d, Vector3(0, 0, r.randf_range(-25, 25)))
				px.cube(cx - 0.08, cx + 0.06, 0.95, 1.02, cz - 0.07, cz + 0.07, pal.green_d)
				px.cube(cx - 0.02, cx + 0.1, 1.0, 1.06, cz - 0.05, cz + 0.05, pal.green)
			px.box(Vector3(0.012, 0.012, 0.2), Vector3(0.95, 0.79, 0.6), pal.wood_d, Vector3(0, 30, 0))
			_lab(px, "PLEASE DO NOT WATER\n(I mean it, Dale)", Vector3(0, 0.5, 0.81), 0.0022)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.6)
			t.r = 1.1
		"hall_golf":
			var s = F._spot(c, 2.6, 0.9, 1.0)
			var px = s.x
			px.cube(-1.3, 1.3, 0.0, 0.02, 0.1, 0.8, Color("#3f8f4a"))
			px.cube(1.05, 1.17, 0.02, 0.022, 0.39, 0.51, pal.dark)
			px.cube(1.1, 1.12, 0.02, 0.5, 0.44, 0.46, pal.white)
			px.cube(1.12, 1.3, 0.4, 0.5, 0.445, 0.455, pal.red)
			px.glow(-1.15, -1.09, 0.02, 0.08, 0.42, 0.48, Color("#fdfefe"))
			px.cube(-0.08, 0.08, 0.02, 0.75, 0.1, 0.22, pal.red)
			px.cube(-0.08, 0.08, 0.02, 0.75, 0.68, 0.8, pal.red)
			px.cube(-0.1, 0.1, 0.75, 1.0, 0.08, 0.82, pal.red)
			RK.solid(px, 0.2, 1.0, 0.14, 0.0, 0.08)
			RK.solid(px, 0.2, 1.0, 0.14, 0.0, 0.68)
			_lab(px, "HOLE 1 OF 1\nPAR: 1", Vector3(0, 0.88, 0.83), 0.0018, Color(1, 1, 1))
			t.type = "gates"
			t["pts"] = [(s.xf as Transform3D) * Vector3(0, 0.4, 0.45)]
			t["pr"] = 0.26
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.5, 0.45)
			t.r = 1.6
		"piano_cab":
			var s = F._spot(c, 1.6, 0.7, 1.4)
			var px = s.x
			px.cube(-0.75, 0.75, 0.0, 1.2, 0.0, 0.35, pal.wood_d)
			px.cube(-0.75, 0.75, 0.68, 0.74, 0.35, 0.62, pal.wood_d)
			px.cube(-0.7, 0.7, 0.74, 0.76, 0.37, 0.6, pal.white)
			RK.solid(px, 1.5, 1.2, 0.35)
			var pts = []
			var keys = [-0.5, 0.0, 0.5]
			var order = [1, 0, 2]
			for k in 3:
				px.glow(keys[k] - 0.08, keys[k] + 0.08, 0.76, 0.775, 0.38, 0.6, [Color("#ff6b6b"), Color("#ffe66d"), Color("#4ecdc4")][k])
			for k in 3:
				pts.append((s.xf as Transform3D) * Vector3(keys[order[k]], 0.92, 0.5))
			px.cube(-0.3, 0.3, 0.95, 1.18, 0.35, 0.36, pal.white)
			_lab(px, "yellow, red, green.\n(the only song I know)", Vector3(0, 1.06, 0.365), 0.0016)
			t.type = "seq"
			t["pts"] = pts
			t["pr"] = 0.2
			t["time"] = 10.0
			t["strict"] = true
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.95, 0.6)
			t.r = 1.2
		"fish_sings":
			var s = F._spot(c, 1.0, 0.2, 1.9, {"flat": true, "from": 1.2})
			var px = s.x
			px.cube(-0.35, 0.35, 1.35, 1.75, 0.0, 0.03, pal.wood_d)
			var fi = _an(c, s, "fish", Vector3(0, 1.55, 0.05), "shake", {"speed": 1.2, "amp": 0.35})
			fi[1].cube(-0.25, 0.2, -0.08, 0.08, 0.0, 0.06, Color("#7d9a6a"))
			fi[1].cube(0.2, 0.32, -0.12, 0.12, 0.0, 0.03, Color("#7d9a6a"))
			fi[1].cube(-0.25, -0.15, -0.05, 0.0, 0.0, 0.07, Color("#f0c9a0"))
			fi[1].glow(-0.2, -0.16, 0.02, 0.06, 0.06, 0.065, Color("#fdfefe"))
			fi[2].finish()
			px.glow(-0.04, 0.04, 1.38, 1.42, 0.03, 0.04, Color("#ff3b30"))
			_lab(px, "PRESS HERE", Vector3(0, 1.3, 0.01), 0.0018)
			t.type = "bump"
			t["speed"] = 0.4
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.45, 0.25)
			t.r = 0.35
			t["anim"] = fi[0].name
			t["anim_when"] = "bump"
			t["hint_r"] = 2.0
		"yarn_bomb":
			var s = F._spot(c, 1.3, 1.1, 1.3)
			var px = s.x
			for k in 9:
				px.cube(-0.5, 0.5, k * 0.05, k * 0.05 + 0.05, 0.1, 0.9, Color.from_hsv(k * 0.11, 0.6, 0.85))
			for k in 8:
				px.cube(-0.5, 0.5, 0.45 + k * 0.08, 0.53 + k * 0.08, 0.1, 0.28, Color.from_hsv(0.5 + k * 0.06, 0.6, 0.85))
			for sx in [-0.5, 0.38]:
				px.cube(sx, sx + 0.12, 0.45, 0.68, 0.28, 0.9, Color("#e67e22"))
			RK.solid(px, 1.0, 0.45, 0.8, 0.0, 0.1)
			px.box(Vector3(0.2, 0.2, 0.2), Vector3(0.2, 0.55, 0.6), Color("#9b59b6"), Vector3(20, 30, 10))
			px.box(Vector3(0.01, 0.01, 0.5), Vector3(0.05, 0.6, 0.6), pal.metal, Vector3(30, 40, 0))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.9, 0.9)
			t.r = 1.0
		"snow_globes":
			var s = F._spot(c, 2.0, 0.4, 2.0)
			var px = s.x
			RK.shelving(px, 2.0, 0.3, 1.8, 5, "none", r, pal.wood_d)
			RK.solid(px, 2.0, 1.8, 0.3)
			for lv in 5:
				for k in 9:
					var cx = -0.85 + k * 0.21
					var y = 0.06 + lv * 0.36
					px.cube(cx - 0.05, cx + 0.05, y, y + 0.04, 0.1, 0.2, pal.dark)
					px.cube(cx - 0.045, cx + 0.045, y + 0.04, y + 0.13, 0.105, 0.195, Color("#d6eaf8"))
			px.glow(-0.05, 0.05, 0.82, 0.92, 0.2, 0.206, Color("#fff3b0"))
			_lab(px, "one of these is Sutherlin.\nit is snowing in it.", Vector3(0, 1.95, 0.05), 0.0022)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.8)
			t.r = 1.1
		"ant_farm":
			var s = F._spot(c, 2.2, 0.2, 2.0, {"flat": true, "from": 0.6})
			var px = s.x
			px.cube(-1.1, 1.1, 0.7, 1.9, 0.0, 0.04, pal.wood_d)
			px.cube(-1.04, 1.04, 0.76, 1.84, 0.04, 0.05, Color("#d9b77a"))
			# The tunnels spell it out.
			for q in [[-0.7, 1.0, 0.04, 0.6], [-0.4, 1.0, 0.04, 0.6], [-0.7, 1.28, 0.34, 0.04], [0.1, 1.0, 0.04, 0.6], [0.5, 1.0, 0.04, 0.6], [0.5, 1.7, 0.04, 0.05]]:
				px.cube(q[0], q[0] + q[2], q[1], q[1] + q[3], 0.05, 0.054, Color("#6e4b2a"))
			for k in 9:
				px.cube(-0.9 + k * 0.22, -0.88 + k * 0.22, 0.8 + (k % 3) * 0.05, 0.815 + (k % 3) * 0.05, 0.054, 0.058, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.7)
			t.r = 1.2
		"magic_8":
			var s = F._spot(c, 1.0, 1.0, 1.4)
			var px = s.x
			px.cube(-0.3, 0.3, 0.0, 0.3, 0.2, 0.8, pal.wood_d)
			px.box(Vector3(0.7, 0.7, 0.7), Vector3(0, 0.72, 0.5), Color("#141416"), Vector3(0, 45, 0))
			px.cube(-0.3, 0.3, 0.42, 1.02, 0.2, 0.8, Color("#141416"))
			RK.solid(px, 0.7, 1.05, 0.7, 0.0, 0.15)
			px.cube(-0.18, 0.18, 0.56, 0.9, 0.8, 0.81, pal.white)
			_lab(px, "8", Vector3(0, 0.73, 0.815), 0.008, Color(0.05, 0.05, 0.05))
			px.glow(-0.12, 0.12, 1.02, 1.03, 0.38, 0.62, Color("#3b5bdb"))
			_lab(px.at(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 1.035, 0.5))), "REPLY HAZY\nFLY AGAIN", Vector3.ZERO, 0.0011, Color(1, 1, 1))
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.5)
			t.r = 0.5
		"keypad_safe":
			var s = F._spot(c, 1.6, 0.7, 1.8)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 1.2, 0.0, 0.6, Color("#4a5560"))
			RK.solid(px, 1.0, 1.2, 0.6)
			px.cube(-0.42, 0.42, 0.1, 1.1, 0.6, 0.62, Color("#5d6d7e"))
			px.cube(-0.06, 0.06, 0.5, 0.62, 0.62, 0.68, pal.gold)
			var pts = []
			var bx = [-0.42, 0.0, 0.42]
			var order = [2, 0, 1]
			for k in 3:
				px.glow(bx[k] - 0.07, bx[k] + 0.07, 1.36, 1.5, 0.0, 0.02, [Color("#ff6b6b"), Color("#ffe66d"), Color("#4ecdc4")][k])
				_lab(px, str(k + 1), Vector3(bx[k], 1.43, 0.025), 0.003, Color(0.1, 0.1, 0.1))
			for k in 3:
				pts.append((s.xf as Transform3D) * Vector3(bx[order[k]], 1.43, 0.22))
			px.cube(0.55, 0.75, 0.9, 1.1, 0.0, 0.006, Color("#f9e79f"))
			_lab(px, "3 - 1 - 2\ndo NOT\nwrite this\ndown", Vector3(0.65, 1.0, 0.01), 0.0011)
			var op = _an(c, s, "open", Vector3(0, 0.6, 0.63), "still", {"hidden": true})
			op[1].glow(-0.36, 0.36, -0.44, 0.44, 0.0, 0.01, Color("#ffd86b"))
			op[1].cube(-0.2, 0.2, -0.4, -0.2, 0.01, 0.2, Color("#e8d39a"))
			op[2].finish()
			t.type = "seq"
			t["pts"] = pts
			t["pr"] = 0.17
			t["time"] = 10.0
			t["strict"] = true
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.5)
			t.r = 1.1
			t["show_found"] = [op[0].name]
		"dart_board":
			var s = F._spot(c, 1.2, 0.1, 2.0, {"flat": true, "from": 1.0})
			var px = s.x
			px.cube(-0.5, 0.5, 1.2, 2.0, 0.0, 0.02, pal.wood_d)
			px.box(Vector3(0.5, 0.5, 0.03), Vector3(0, 1.6, 0.03), pal.dark, Vector3(0, 0, 22.5))
			px.box(Vector3(0.5, 0.5, 0.03), Vector3(0, 1.6, 0.03), pal.dark, Vector3(0, 0, 67.5))
			px.cube(-0.16, 0.16, 1.44, 1.76, 0.045, 0.05, pal.white)
			px.cube(-0.09, 0.09, 1.51, 1.69, 0.05, 0.055, pal.green_d)
			px.glow(-0.035, 0.035, 1.565, 1.635, 0.055, 0.06, Color("#ff3b30"))
			for k in 3:
				px.box(Vector3(0.012, 0.012, 0.12), Vector3(-0.42 + k * 0.03, 1.3 + k * 0.2, 0.07), pal.gold, Vector3(10, 20, 0))
			_lab(px, "HOUSE RECORD: the wall", Vector3(0, 1.1, 0.01), 0.002)
			t.type = "shoot"
			t["pts"] = [(s.xf as Transform3D) * Vector3(0, 1.6, 0.1)]
			t["sr"] = 0.2
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.6, 0.3)
			t.r = 3.0
			t["hint_r"] = 3.0
		"cat_tree":
			var s = F._spot(c, 1.0, 1.0, 2.3)
			var px = s.x
			px.cube(-0.4, 0.4, 0.0, 0.06, 0.1, 0.9, pal.rug)
			for k in 3:
				px.cube(-0.06 + (k - 1) * 0.25, 0.06 + (k - 1) * 0.25, 0.06, 0.7 + k * 0.55, 0.44, 0.56, Color("#c9b98a"))
				px.cube(-0.25 + (k - 1) * 0.25, 0.25 + (k - 1) * 0.25, 0.7 + k * 0.55, 0.76 + k * 0.55, 0.25, 0.75, pal.rug)
			RK.solid(px, 0.8, 1.86, 0.5, 0.0, 0.25)
			var top = (s.xf as Transform3D) * Vector3(0.25, 1.86, 0.5)
			RK.cat(c.x, top, r.randf() * TAU, Color("#8a8f98"), true)
			t.type = "swat"
			t.pos = top + Vector3(0, 0.2, 0)
			t.r = 0.7
			t["hint_r"] = 2.4
		"night_stars":
			var room = c.room
			var ctr: Vector3 = room.center()
			var H = float(room.h)
			var st = Node3D.new()
			st.set_script(load(ANIM_PATH))
			st.name = "anim_stars"
			st.position = Vector3(ctr.x, H - 0.03, ctr.z)
			st.mode = "still"
			c.x.b.target.add_child(st)
			var sb = Builder.new(st, null, 5)
			sb.jitter = 0.0
			sb.visibility_end = 45.0
			var sx = XB.new(sb, Transform3D.IDENTITY)
			var hx = minf(room.r.size.x, 4.0) * 0.5 - 0.2
			var hz = minf(room.r.size.y, 4.0) * 0.5 - 0.2
			for k in 40:
				var q = Vector3(r.randf_range(-hx, hx), 0, r.randf_range(-hz, hz))
				var e = r.randf_range(0.015, 0.04)
				sx.glow(q.x - e, q.x + e, -0.005, 0.0, q.z - e, q.z + e, Color("#c8ff9a"))
			for k in 7:
				var q = Vector3(-0.6 + k * 0.2, 0, [0.0, 0.05, 0.12, 0.2, 0.18, 0.3, 0.28][k])
				sx.glow(q.x - 0.035, q.x + 0.035, -0.006, 0.0, q.z - 0.035, q.z + 0.035, Color("#eaffd0"))
			sb.finish()
			t.pos = Vector3(ctr.x, H - 0.6, ctr.z)
			t.r = 1.3
			t["cond_node"] = [st.name]
		"midnight_raccoon":
			var top: Vector3
			if c.info.has("fridge_top"):
				top = c.info.fridge_top
			else:
				var s0 = F._spot(c, 0.75, 0.72, 1.85)
				RK.prop("fridge", s0.x, r, pal)
				top = (s0.xf as Transform3D) * Vector3(0, 1.85, 0.36)
			c.info.erase("fridge_top")
			var rc = Node3D.new()
			rc.set_script(load(ANIM_PATH))
			rc.name = "anim_raccoon"
			rc.position = top
			rc.mode = "still"
			c.x.b.target.add_child(rc)
			var rb = Builder.new(rc, null, 5)
			rb.jitter = 0.0
			rb.visibility_end = 45.0
			var rx = XB.new(rb, Transform3D.IDENTITY)
			rx.cube(-0.12, 0.12, 0.0, 0.22, -0.16, 0.14, Color("#7f8c8d"))
			rx.cube(-0.1, 0.1, 0.18, 0.34, 0.06, 0.24, Color("#95a5a6"))
			rx.cube(-0.1, 0.1, 0.24, 0.29, 0.24, 0.245, Color("#1c1c1e"))
			rx.glow(-0.07, -0.03, 0.25, 0.28, 0.245, 0.25, Color("#d7f25a"))
			rx.glow(0.03, 0.07, 0.25, 0.28, 0.245, 0.25, Color("#d7f25a"))
			for k in 4:
				rx.cube(-0.04, 0.04, 0.04, 0.12, -0.2 - k * 0.07, -0.14 - k * 0.07, Color("#1c1c1e") if k % 2 else Color("#95a5a6"))
			rx.cube(0.14, 0.26, 0.0, 0.1, 0.0, 0.12, Color("#e8b96a"))
			rb.finish()
			t.pos = top + Vector3(0, 0.3, 0.2)
			t.r = 0.9
			t["cond_node"] = [rc.name]
		"false_wall":
			var s = F._spot(c, 2.0, 1.5, 2.6)
			var px = s.x
			var H = float(s.room.h)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_x(1.42, -1.0, 1.0, 0.0, H, 0.12, [[-0.5, 0.5, 0.5, 1.7]], pal.paint, true)
			pc.wall_z(-0.94, 0.0, 1.36, 0.0, H, 0.12, [], pal.paint, true)
			pc.wall_z(0.94, 0.0, 1.36, 0.0, H, 0.12, [], pal.paint, true)
			var pan = _an(c, s, "panel", Vector3(0, 1.1, 1.44), "still", {}, true)
			pan[1].cube(-0.5, 0.5, -0.6, 0.6, -0.02, 0.02, pal.paint, true)
			pan[1].cube(-0.3, 0.3, -0.2, 0.3, 0.02, 0.03, pal.wood_d, false)
			pan[1].cube(-0.26, 0.26, -0.16, 0.26, 0.03, 0.034, Color("#7fb3d5"), false)
			pan[2].finish()
			# Behind it: the room nobody mentions.
			px.cube(-0.6, 0.6, 0.0, 0.5, 0.1, 0.6, pal.wood_d)
			px.glow(-0.5, 0.5, 0.5, 0.56, 0.15, 0.55, Color("#ffd86b"))
			for k in 6:
				px.glow(-0.5 + k * 0.2, -0.44 + k * 0.2, 0.56, 0.7 + (k % 3) * 0.08, 0.3, 0.36, Color("#9be7ff"))
			_lab(px, "THE GOOD SNACKS", Vector3(0, 1.6, 0.02), 0.003)
			t.type = "smash"
			t["speed"] = 5.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 1.44)
			t.r = 0.8
			t["hint_r"] = 2.4
			t["hide_found"] = [pan[0].name]
		"jigsaw_last":
			var s = F._spot(c, 1.8, 1.0, 1.2)
			var px = s.x
			F._table(px, 1.8, 1.0, 0.75, pal.wood)
			px.cube(-0.8, 0.8, 0.75, 0.76, 0.1, 0.9, Color("#8fb6d9"))
			px.cube(-0.8, 0.8, 0.75, 0.762, 0.1, 0.35, Color("#6aa84f"))
			px.cube(0.2, 0.3, 0.75, 0.765, 0.5, 0.6, pal.dark)
			var sh = F._spot(c, 0.8, 0.35, 2.0)
			RK.shelving(sh.x, 0.8, 0.3, 1.7, 4, "books", r, pal.wood_d)
			RK.solid(sh.x, 0.8, 1.7, 0.3)
			var pc2 = Node3D.new()
			pc2.set_script(load(ANIM_PATH))
			pc2.name = "anim_piece"
			pc2.position = (sh.xf as Transform3D) * Vector3(0.2, 1.72, 0.15)
			pc2.mode = "bob"
			pc2.params = {"speed": 2.0, "amp": 0.02}
			c.x.b.target.add_child(pc2)
			var pb = Builder.new(pc2, null, 5)
			pb.jitter = 0.0
			XB.new(pb, Transform3D.IDENTITY).glow(-0.05, 0.05, 0.0, 0.02, -0.05, 0.05, Color("#8fd0ff"))
			pb.finish()
			var dn = _an(c, s, "done", Vector3(0.25, 0.763, 0.55), "still", {"hidden": true})
			dn[1].glow(-0.05, 0.05, 0.0, 0.004, -0.05, 0.05, Color("#8fd0ff"))
			dn[2].finish()
			_lab(px, "4,999 / 5,000", Vector3(0, 0.5, 1.01), 0.003)
			t.type = "grab"
			t["pts"] = [(sh.xf as Transform3D) * Vector3(0.2, 1.84, 0.15), (s.xf as Transform3D) * Vector3(0.25, 0.9, 0.55)]
			t["pr"] = 0.45
			t["grab_node"] = pc2.name
			t["grab_off"] = Vector3(0, -0.1, 0)
			t["carry_text"] = "The last piece! Take it to the jigsaw."
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.55)
			t.r = 2.0
			t["hide_found"] = [pc2.name]
			t["show_found"] = [dn[0].name]
		"fan_monkey":
			var room = c.room
			var ctr: Vector3 = room.center()
			var H = float(room.h)
			c.x.cube(ctr.x - 0.03, ctr.x + 0.03, H - 0.3, H, ctr.z - 0.03, ctr.z + 0.03, pal.metal)
			var an = F._anim(c, "fan", Vector3(ctr.x, H - 0.34, ctr.z), "spin", {"speed": 2.2})
			for k in 4:
				an[1].box(Vector3(1.3, 0.02, 0.16), Vector3(cos(k * PI * 0.5) * 0.7, 0, sin(k * PI * 0.5) * 0.7), pal.wood, Vector3(0, -k * 90.0, 8))
			an[1].cube(-0.1, 0.1, -0.06, 0.04, -0.1, 0.1, pal.metal)
			an[1].cube(1.05, 1.25, -0.3, -0.02, -0.08, 0.08, Color("#8e6e53"))
			an[1].cube(1.08, 1.22, -0.44, -0.3, -0.07, 0.07, Color("#a67b5b"))
			an[1].cube(1.1, 1.2, -0.02, 0.06, -0.05, 0.05, Color("#8e6e53"))
			an[1].cube(1.11, 1.19, -0.5, -0.44, -0.09, -0.07, Color("#c0392b"))
			an[2].finish()
			t.pos = Vector3(ctr.x, H - 0.8, ctr.z)
			t.r = 1.2
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"volcano":
			var s = F._spot(c, 1.4, 0.9, 1.5)
			var px = s.x
			F._table(px, 1.4, 0.9, 0.75, pal.wood)
			for k in 5:
				var e = 0.4 - k * 0.075
				px.cube(-e, e, 0.75 + k * 0.1, 0.85 + k * 0.1, 0.45 - e, 0.45 + e, Color("#7b5a3a").darkened(k * 0.05))
			px.cube(0.45, 0.65, 0.75, 0.95, 0.1, 0.12, pal.white)
			_lab(px, "2nd PLACE\n(robbed)", Vector3(0.55, 0.85, 0.125), 0.0014, Color(0.1, 0.1, 0.4))
			var lv = _an(c, s, "lava", Vector3(0, 1.25, 0.45), "pulse", {"speed": 3.0, "hidden": true})
			lv[1].glow(-0.06, 0.06, 0.0, 0.3, -0.06, 0.06, Color("#ff5a1f"))
			lv[1].glow(-0.14, 0.14, 0.3, 0.38, -0.14, 0.14, Color("#ffb347"))
			for k in 4:
				lv[1].glow(cos(k * 1.6) * 0.1 - 0.02, cos(k * 1.6) * 0.1 + 0.02, -0.3, 0.0, sin(k * 1.6) * 0.1 - 0.02, sin(k * 1.6) * 0.1 + 0.02, Color("#ff5a1f"))
			lv[2].finish()
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.55, 0.45)
			t.r = 0.5
			t["show_found"] = [lv[0].name]
			t["spin_found"] = [lv[0].name]
		"spoon_wall":
			var s = F._spot(c, 2.4, 0.1, 2.2, {"flat": true, "from": 0.6})
			var px = s.x
			for k in 60:
				var cx = -1.1 + (k % 15) * 0.157
				var cy = 0.85 + (k / 15) * 0.34
				px.cube(cx - 0.008, cx + 0.008, cy, cy + 0.2, 0.0, 0.01, pal.steel)
				px.cube(cx - 0.025, cx + 0.025, cy + 0.2, cy + 0.27, 0.0, 0.012, pal.steel if k % 7 else pal.gold)
			_lab(px, "ALL 50 STATES. AND GUAM.", Vector3(0, 0.75, 0.01), 0.0026)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.3
		"drone_shrine":
			var s = F._spot(c, 1.6, 0.5, 2.0)
			var px = s.x
			RK.shelving(px, 1.6, 0.4, 1.5, 3, "none", r, pal.wood_d)
			RK.solid(px, 1.6, 1.5, 0.4)
			for k in 5:
				var cx = -0.6 + k * 0.3
				px.box(Vector3(0.14, 0.03, 0.14), Vector3(cx, 0.6, 0.2), [pal.dark, pal.red, pal.white, pal.dark, Color("#e67e22")][k], Vector3(0, k * 17, k * 9))
				for j in 4:
					px.cube(cx - 0.09 + (j % 2) * 0.12, cx - 0.03 + (j % 2) * 0.12, 0.61, 0.62, 0.13 + (j / 2) * 0.1, 0.19 + (j / 2) * 0.1, pal.gold)
			for k in 3:
				px.cube(-0.5 + k * 0.5 - 0.06, -0.5 + k * 0.5 + 0.06, 1.05, 1.3, 0.14, 0.26, pal.gold)
			px.glow(-0.06, 0.06, 1.52, 1.7, 0.15, 0.25, Color("#ffb347"))
			_lab(px, "GONE BUT NOT FORGOTTEN\n(mostly ceiling fans)", Vector3(0, 1.85, 0.03), 0.0024)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.8)
			t.r = 1.1
		# --- Shops ----------------------------------------------------------------------
		"high_score":
			var s = F._spot(c, 1.0, 0.9, 2.0)
			var px = s.x
			px.cube(-0.38, 0.38, 0.0, 1.9, 0.0, 0.6, Color("#1a237e"))
			RK.solid(px, 0.76, 1.9, 0.6)
			px.glow(-0.3, 0.3, 1.15, 1.7, 0.6, 0.61, Color("#101820"))
			_lab(px, "HIGH SCORES\n1. AAA 999990\n2. AAA 999980\n3. MOM 000450", Vector3(0, 1.43, 0.615), 0.0016, Color(0.4, 1.0, 0.4))
			px.cube(-0.38, 0.38, 0.9, 1.0, 0.6, 0.86, Color("#283593"))
			var pts = []
			var bx = [-0.25, 0.0, 0.25]
			var order = [0, 2, 1]
			for k in 3:
				px.glow(bx[k] - 0.05, bx[k] + 0.05, 1.0, 1.03, 0.68, 0.78, [Color("#ff3b30"), Color("#ffd60a"), Color("#0a84ff")][k])
			for k in 3:
				pts.append((s.xf as Transform3D) * Vector3(bx[order[k]], 1.2, 0.76))
			_lab(px, "CHEAT: red, blue, yellow", Vector3(0, 0.6, 0.605), 0.0014, Color(1, 1, 1))
			t.type = "seq"
			t["pts"] = pts
			t["pr"] = 0.125
			t["time"] = 8.0
			t["strict"] = true
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.9)
			t.r = 1.2
		"late_fee":
			var s = F._spot(c, 1.2, 0.6, 1.4)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 1.0, 0.0, 0.5, Color("#1f4e9c"))
			RK.solid(px, 1.0, 1.0, 0.5)
			px.cube(-0.3, 0.3, 0.7, 0.78, 0.5, 0.51, pal.dark)
			_lab(px, "RETURNS", Vector3(0, 0.88, 0.51), 0.004, Color(1, 0.9, 0.2))
			px.box(Vector3(0.2, 0.03, 0.12), Vector3(0.1, 1.02, 0.25), pal.dark, Vector3(0, 20, 0))
			px.cube(0.03, 0.17, 1.035, 1.04, 0.21, 0.29, pal.white)
			_lab(px, "LATE FEE: $9,214.50\n(be kind, rewind)", Vector3(0, 0.4, 0.51), 0.002, Color(1, 1, 1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.5)
			t.r = 0.9
		"fur_trout":
			var s = F._spot(c, 1.4, 0.3, 2.0, {"flat": true, "from": 1.1})
			var px = s.x
			px.cube(-0.6, 0.6, 1.3, 1.8, 0.0, 0.03, pal.wood_d)
			var fur = Color("#d9cdb8")
			px.cube(-0.4, 0.3, 1.45, 1.67, 0.03, 0.13, fur)
			px.cube(0.3, 0.46, 1.4, 1.72, 0.03, 0.08, fur)
			px.cube(-0.5, -0.4, 1.5, 1.62, 0.03, 0.11, Color("#f0c9a0"))
			for k in 8:
				px.cube(-0.36 + k * 0.08, -0.33 + k * 0.08, 1.67, 1.71, 0.05, 0.11, fur.lightened(0.15))
				px.cube(-0.36 + k * 0.08, -0.33 + k * 0.08, 1.41, 1.45, 0.05, 0.11, fur.lightened(0.15))
			px.cube(-0.44, -0.4, 1.58, 1.62, 0.13, 0.135, pal.dark)
			px.cube(-0.3, 0.3, 1.14, 1.24, 0.0, 0.012, pal.gold)
			_lab(px, "FUR-BEARING TROUT\n'for the cold water'", Vector3(0, 1.19, 0.016), 0.0016)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.5, 0.7)
			t.r = 1.0
		"dead_letters":
			var s = F._spot(c, 1.2, 0.8, 1.3)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 0.7, 0.05, 0.7, Color("#c9b99a"))
			RK.solid(px, 1.0, 0.7, 0.65, 0.0, 0.05)
			for k in 14:
				px.box(Vector3(0.24, 0.012, 0.14), Vector3(r.randf_range(-0.35, 0.35), 0.71 + k * 0.012, r.randf_range(0.2, 0.55)), [pal.white, Color("#f9e79f"), Color("#aed6f1")][k % 3], Vector3(0, r.randf_range(0, 180), 0))
			px.box(Vector3(0.24, 0.012, 0.14), Vector3(0, 0.89, 0.4), pal.red, Vector3(0, 15, 0))
			_lab(px, "UNDELIVERABLE", Vector3(0, 0.45, 0.705), 0.003, Color(0.6, 0.1, 0.1))
			_lab(px, "to: Santa   to: Bigfoot\nto: 'the cow people'", Vector3(0, 0.25, 0.705), 0.0018, Color(0.15, 0.15, 0.15))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.5)
			t.r = 0.9
		"cuckoo_noon":
			var s = F._spot(c, 1.2, 0.5, 2.3, {"from": 0.3})
			var px = s.x
			px.cube(-0.4, 0.4, 1.2, 2.0, 0.0, 0.3, pal.wood_d)
			px.gable_x(-0.4, 0.4, 0.15, 0.2, 2.0, 2.3, 0.08, 0.06, 0.04, Color("#7b3a30"), false)
			px.cube(-0.22, 0.22, 1.4, 1.84, 0.3, 0.31, Color("#f7f2e2"))
			px.box(Vector3(0.02, 0.18, 0.006), Vector3(0, 1.7, 0.315), pal.dark, Vector3(0, 0, 0))
			px.box(Vector3(0.02, 0.12, 0.006), Vector3(0, 1.67, 0.317), pal.dark, Vector3(0, 0, 4))
			px.cube(-0.08, 0.08, 1.86, 1.98, 0.3, 0.31, pal.dark)
			var pd = _an(c, s, "pend", Vector3(0, 1.2, 0.2), "swing", {"speed": 1.2, "amp": 0.5, "axis": Vector3.BACK})
			pd[1].cube(-0.01, 0.01, -0.6, 0.0, -0.01, 0.01, pal.gold)
			pd[1].cube(-0.08, 0.08, -0.72, -0.56, -0.02, 0.02, pal.gold)
			pd[2].finish()
			var ck = _an(c, s, "cuckoo", Vector3(0, 1.92, 0.32), "shake", {"speed": 1.5, "amp": 0.25, "hidden": true})
			ck[1].cube(-0.04, 0.04, -0.04, 0.04, 0.0, 0.2, pal.wood)
			ck[1].cube(-0.05, 0.05, -0.03, 0.07, 0.2, 0.3, Color("#5dade2"))
			ck[1].cube(-0.015, 0.015, 0.0, 0.03, 0.3, 0.36, pal.gold)
			ck[2].finish()
			t.type = "bump"
			t["speed"] = 0.4
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.6, 0.22)
			t.r = 0.4
			t["anim"] = pd[0].name
			t["anim_when"] = "bump"
			t["show_found"] = [ck[0].name]
			t["spin_found"] = [ck[0].name]
			t["hint_r"] = 2.2
		"air_guitar":
			var s = F._spot(c, 1.0, 0.6, 1.6)
			var px = s.x
			px.cube(-0.3, 0.3, 0.0, 0.06, 0.1, 0.5, pal.dark)
			px.cube(-0.02, 0.02, 0.06, 1.1, 0.14, 0.18, pal.metal)
			px.cube(-0.12, 0.12, 0.3, 0.34, 0.18, 0.3, pal.metal)
			px.cube(-0.06, 0.06, 1.06, 1.1, 0.18, 0.26, pal.metal)
			px.glow(-0.25, 0.25, 1.3, 1.36, 0.1, 0.5, pal.glow, "lamp")
			px.cube(0.1, 0.34, 0.5, 0.66, 0.3, 0.31, pal.white)
			_lab(px, "AIR GUITAR\n$400\n(case extra)", Vector3(0.22, 0.58, 0.315), 0.0012)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.6)
			t.r = 0.9
		"gingerbread_town":
			var s = F._spot(c, 2.2, 0.9, 1.3)
			var px = s.x
			F._table(px, 2.2, 0.9, 0.8, pal.wood)
			px.cube(-1.05, 1.05, 0.8, 0.82, 0.05, 0.85, pal.white)
			var gb = Color("#a0622d")
			for k in 7:
				var cx = -0.9 + k * 0.3
				var hh = 0.16 + (k % 3) * 0.05
				px.cube(cx - 0.1, cx + 0.1, 0.82, 0.82 + hh, 0.5, 0.72, gb)
				px.cube(cx - 0.11, cx + 0.11, 0.82 + hh, 0.85 + hh, 0.49, 0.73, pal.white)
				px.cube(cx - 0.03, cx + 0.03, 0.82, 0.9, 0.49, 0.5, [pal.red, pal.green, pal.gold][k % 3])
			px.cube(-0.1, 0.1, 0.82, 1.15, 0.15, 0.3, gb)
			px.cube(-0.03, 0.03, 1.15, 1.35, 0.2, 0.26, gb)
			px.cube(-0.9, 0.9, 0.82, 0.825, 0.36, 0.44, pal.dark)
			px.box(Vector3(0.06, 0.012, 0.06), Vector3(0.5, 1.0, 0.4), pal.dark, Vector3(0, 20, 0))
			px.cube(0.495, 0.505, 0.83, 1.0, 0.395, 0.405, pal.white)
			_lab(px, "DO NOT EAT MAIN STREET", Vector3(0, 0.5, 0.91), 0.0026)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.6)
			t.r = 1.1
		"sock_portal":
			var s = F._spot(c, 1.0, 0.9, 2.0)
			var px = s.x
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_x(0.76, -0.45, 0.45, 0.0, 1.9, 0.08, [[-0.3, 0.3, 0.7, 1.3]], pal.white, true)
			pc.wall_z(-0.41, 0.0, 0.72, 0.0, 1.9, 0.08, [], pal.white, true)
			pc.wall_z(0.41, 0.0, 0.72, 0.0, 1.9, 0.08, [], pal.white, true)
			pc.cube(-0.45, 0.45, 1.82, 1.9, 0.0, 0.8, pal.white, true)
			pc.cube(-0.37, 0.37, 0.6, 0.7, 0.0, 0.72, pal.steel, true)
			px.glow(-0.37, 0.37, 0.7, 1.4, 0.0, 0.01, Color("#7a4cff"))
			px.glow(-0.2, 0.2, 0.85, 1.25, 0.01, 0.02, Color("#c9b6ff"))
			for k in 6:
				px.box(Vector3(0.06, 0.2, 0.03), Vector3(-0.25 + k * 0.1, 0.9 + (k % 3) * 0.12, 0.1 + (k % 2) * 0.2), Color.from_hsv(k * 0.16, 0.6, 0.9), Vector3(k * 30, k * 50, k * 20))
			_lab(px, "DRYER 7: OUT OF ORDER\n(or is it)", Vector3(0, 1.6, 0.805), 0.002, Color(0.6, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.35)
			t.r = 0.35
			t["hint_r"] = 2.2
		"armor_visor":
			var s = F._spot(c, 1.0, 0.7, 2.1)
			var px = s.x
			var st = Color("#aab7b8")
			px.cube(-0.3, 0.3, 0.0, 0.1, 0.1, 0.6, pal.wood_d)
			for sx in [-0.12, 0.12]:
				px.cube(sx - 0.08, sx + 0.08, 0.1, 0.9, 0.28, 0.44, st)
			px.cube(-0.25, 0.25, 0.9, 1.5, 0.24, 0.48, st)
			px.cube(-0.38, -0.25, 0.95, 1.45, 0.28, 0.44, st)
			px.cube(0.25, 0.38, 0.95, 1.45, 0.28, 0.44, st)
			px.cube(-0.13, 0.13, 1.5, 1.8, 0.26, 0.48, st)
			px.cube(-0.02, 0.02, 1.8, 1.95, 0.34, 0.38, pal.red)
			RK.solid(px, 0.76, 1.8, 0.3, 0.0, 0.22)
			var vz = _an(c, s, "visor", Vector3(0, 1.74, 0.48), "swing", {"speed": 3.0, "amp": 0.5})
			vz[1].cube(-0.13, 0.13, -0.16, 0.0, 0.0, 0.04, st.darkened(0.2))
			vz[1].cube(-0.1, 0.1, -0.1, -0.08, 0.04, 0.045, pal.dark)
			vz[2].finish()
			px.cube(0.3, 0.5, 0.6, 0.75, 0.5, 0.51, pal.white)
			_lab(px, "PLEASE\nDO NOT\nTOUCH", Vector3(0.4, 0.675, 0.515), 0.0012)
			t.type = "bump"
			t["speed"] = 0.5
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.65, 0.62)
			t.r = 0.35
			t["anim"] = vz[0].name
			t["anim_when"] = "bump"
			t["hint_r"] = 2.2
		"shush_corner":
			var s = F._spot(c, 1.4, 1.0, 2.0)
			var px = s.x
			RK.chair(px, 0.0, 0.5, 0.0, pal.sofa)
			px.cube(-0.6, -0.35, 0.0, 0.5, 0.2, 0.5, pal.wood_d)
			px.glow(-0.52, -0.42, 0.5, 0.75, 0.3, 0.4, pal.glow, "lamp")
			px.cube(0.35, 0.65, 0.0, 0.4, 0.2, 0.5, pal.card)
			for k in 5:
				px.cube(0.37, 0.63, 0.4 + k * 0.04, 0.44 + k * 0.04, 0.22, 0.48, [pal.red, pal.green, pal.accent, pal.gold, pal.dark][k])
			px.cube(-0.35, 0.35, 1.5, 1.8, 0.0, 0.012, pal.white)
			_lab(px, "SHHHH", Vector3(0, 1.65, 0.016), 0.006, Color(0.6, 0.1, 0.1))
			_lab(px, "overdue since 1974: 'How to Be on Time'", Vector3(0, 1.4, 0.016), 0.0014)
			t.type = "hover"
			t["hold"] = 3.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.7)
			t.r = 0.6
		"board_break":
			var s = F._spot(c, 1.4, 0.8, 1.6)
			var px = s.x
			for sx in [-0.55, 0.55]:
				px.cube(sx - 0.15, sx + 0.15, 0.0, 0.9, 0.2, 0.6, Color("#9a9a9a"))
				RK.solid(px, 0.3, 0.9, 0.4, 0.0, 0.2, sx)
			var bd = _an(c, s, "boards", Vector3(0, 0.96, 0.4), "still", {}, true)
			for k in 4:
				bd[1].cube(-0.42, 0.42, -0.06 + k * 0.03, -0.035 + k * 0.03, -0.18, 0.18, Color("#d9b77a") if k % 2 else Color("#caa66a"), k == 0)
			bd[2].finish()
			var bk = _an(c, s, "broken", Vector3(0, 0.3, 0.4), "still", {"hidden": true})
			for k in 4:
				bk[1].box(Vector3(0.4, 0.025, 0.36), Vector3(-0.22, k * 0.05, 0.0), Color("#d9b77a"), Vector3(0, k * 9, 25))
				bk[1].box(Vector3(0.4, 0.025, 0.36), Vector3(0.22, k * 0.05, 0.0), Color("#caa66a"), Vector3(0, -k * 7, -25))
			bk[2].finish()
			_lab(px, "BOARDS DO NOT HIT BACK", Vector3(0, 1.5, 0.02), 0.003)
			t.type = "smash"
			t["speed"] = 4.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.05, 0.4)
			t.r = 0.6
			t["hint_r"] = 2.2
			t["hide_found"] = [bd[0].name]
			t["show_found"] = [bk[0].name]
		"headline_wall":
			var s = F._spot(c, 2.4, 0.1, 2.2, {"flat": true, "from": 0.7})
			var px = s.x
			var heads = ["DRONE SEEN OVER TOWN;\nCOWS UNIMPRESSED", "LOCAL MAN FINDS\nOTHER SOCK", "PUMPKIN 'DOUG'\nWINS AGAIN", "COUNCIL DEBATES\nBENCH", "WEATHER: YES", "GNOMES STILL\nAT LARGE"]
			for k in 6:
				var cx = -0.8 + (k % 3) * 0.8
				var cy = 1.2 + (k / 3) * 0.62
				px.cube(cx - 0.36, cx + 0.36, cy - 0.27, cy + 0.27, 0.0, 0.02, pal.dark)
				px.cube(cx - 0.33, cx + 0.33, cy - 0.24, cy + 0.24, 0.02, 0.025, Color("#f1ece1"))
				_lab(px, heads[k], Vector3(cx, cy + 0.08, 0.03), 0.0013)
				px.cube(cx - 0.28, cx + 0.28, cy - 0.2, cy - 0.06, 0.025, 0.028, Color("#b0b0a8"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.5, 0.7)
			t.r = 1.3
		"nat_20":
			var s = F._spot(c, 1.0, 1.0, 1.4)
			var px = s.x
			px.cube(-0.35, 0.35, 0.0, 0.6, 0.15, 0.85, pal.wood_d)
			RK.solid(px, 0.7, 0.6, 0.7, 0.0, 0.15)
			var di = _an(c, s, "die", Vector3(0, 0.95, 0.5), "spin", {"speed": 9.0, "axis": Vector3(0.5, 1, 0.3).normalized()})
			di[1].box(Vector3(0.42, 0.42, 0.42), Vector3.ZERO, Color("#8e44ad"), Vector3(0, 0, 0))
			di[1].box(Vector3(0.42, 0.42, 0.42), Vector3.ZERO, Color("#9b59b6"), Vector3(45, 45, 0))
			di[1].box(Vector3(0.42, 0.42, 0.42), Vector3.ZERO, Color("#7d3c98"), Vector3(0, 45, 45))
			di[2].finish()
			_lab(px, "ROLL FOR INITIATIVE", Vector3(0, 0.35, 0.86), 0.0024, Color(1, 1, 1))
			t.type = "bump"
			t["speed"] = 0.6
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.95, 0.5)
			t.r = 0.55
			t["anim"] = di[0].name
			t["anim_when"] = "bump"
		"hamster_ball":
			var s = F._spot(c, 2.4, 1.2, 0.8)
			var px = s.x
			px.cube(-1.1, 1.1, 0.0, 0.01, 0.1, 1.1, pal.rug)
			px.cube(-1.15, -0.75, 0.0, 0.4, 0.1, 0.5, pal.steel)
			_lab(px, "SIR SQUEAKS\n(escape artist)", Vector3(-0.95, 0.25, 0.505), 0.0014)
			var hb = _an(c, s, "ball", Vector3(-0.5, 0.14, 0.8), "spin", {"speed": 6.0, "axis": Vector3.RIGHT, "hop": 0.05})
			hb[1].glow(-0.13, 0.13, -0.13, 0.13, -0.13, 0.13, Color("#aee6ff"))
			hb[1].cube(-0.05, 0.05, -0.06, 0.02, -0.07, 0.07, Color("#e0a45a"))
			hb[2].finish()
			var pts = []
			for q in [Vector3(-0.5, 0.4, 0.8), Vector3(0.4, 0.4, 0.4), Vector3(1.0, 0.4, 0.9), Vector3(0.1, 0.4, 1.0)]:
				pts.append((s.xf as Transform3D) * q)
			t.type = "chase"
			t["pts"] = pts
			t["chase_y"] = -0.26
			t["pr"] = 0.4
			t["anim"] = hb[0].name
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.4, 0.7)
			t.r = 1.8
		"jack_box":
			var s = F._spot(c, 0.9, 0.9, 1.6)
			var px = s.x
			px.cube(-0.3, 0.3, 0.0, 0.6, 0.15, 0.75, pal.red)
			px.cube(-0.31, 0.31, 0.2, 0.4, 0.14, 0.76, pal.gold)
			RK.solid(px, 0.6, 0.6, 0.6, 0.0, 0.15)
			px.box(Vector3(0.04, 0.04, 0.2), Vector3(0.38, 0.35, 0.45), pal.metal, Vector3(0, 90, 0))
			var jk = _an(c, s, "jack", Vector3(0, 0.6, 0.45), "shake", {"speed": 1.0, "amp": 0.2, "hidden": true})
			for k in 6:
				jk[1].cube(-0.08 + (k % 2) * 0.03, 0.08 - (k % 2) * 0.03, k * 0.07, k * 0.07 + 0.04, -0.06, 0.06, pal.metal)
			jk[1].cube(-0.13, 0.13, 0.42, 0.66, -0.1, 0.1, Color("#f0c9a0"))
			jk[1].cube(-0.03, 0.03, 0.5, 0.56, 0.1, 0.16, pal.red)
			jk[1].box(Vector3(0.2, 0.2, 0.16), Vector3(0, 0.74, 0), Color("#8e44ad"), Vector3(0, 0, 45))
			jk[2].finish()
			var lid = _an(c, s, "lid", Vector3(0, 0.6, 0.45), "still")
			lid[1].cube(-0.3, 0.3, 0.0, 0.04, -0.3, 0.3, pal.red)
			lid[2].finish()
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.45)
			t.r = 0.5
			t["show_found"] = [jk[0].name]
			t["spin_found"] = [jk[0].name]
			t["hide_found"] = [lid[0].name]
			t["hint_r"] = 2.0
		"organ_pipes":
			var s = F._spot(c, 2.0, 0.6, 2.4)
			var px = s.x
			px.cube(-0.9, 0.9, 0.0, 0.9, 0.0, 0.5, pal.wood_d)
			RK.solid(px, 1.8, 0.9, 0.5)
			px.cube(-0.6, 0.6, 0.9, 0.95, 0.25, 0.5, pal.white)
			var pts = []
			for k in 4:
				var cx = -0.6 + k * 0.4
				var hh = 1.2 - k * 0.2
				px.cube(cx - 0.08, cx + 0.08, 0.9, 0.9 + hh, 0.04, 0.2, pal.gold)
				px.cube(cx - 0.05, cx + 0.05, 1.0, 1.06, 0.2, 0.205, pal.dark)
				pts.append((s.xf as Transform3D) * Vector3(cx, 0.9 + hh + 0.14, 0.14))
			_lab(px, "CHOIR PRACTICE THURSDAY\n(bring your own key)", Vector3(0, 0.5, 0.51), 0.0022, Color(1, 1, 0.9))
			t.type = "all"
			t["pts"] = pts
			t["pr"] = 0.2
			t["time"] = 12.0
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.8, 0.4)
			t.r = 1.5
		"pancake_stack":
			var s = F._spot(c, 1.2, 1.0, 1.6)
			var px = s.x
			F._table(px, 1.2, 1.0, 0.75, pal.wood)
			px.cube(-0.32, 0.32, 0.75, 0.78, 0.18, 0.82, pal.white)
			for k in 12:
				px.cube(-0.25 + (k % 3) * 0.01, 0.25 - (k % 2) * 0.01, 0.78 + k * 0.035, 0.81 + k * 0.035, 0.25, 0.75, Color("#d9a441") if k % 2 else Color("#c9913a"))
			px.cube(-0.06, 0.06, 1.2, 1.23, 0.44, 0.56, Color("#fff3b0"))
			px.cube(-0.26, 0.2, 1.19, 1.2, 0.24, 0.6, Color("#7b3f10"))
			RK.solid(px, 0.5, 0.45, 0.5, 0.75, 0.25)
			_lab(px, "THE LUMBERJACK\nfinish it and it is free\n(nobody has)", Vector3(0, 0.5, 1.01), 0.002)
			t.type = "land"
			t["hold"] = 1.5
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.32, 0.5)
			t.r = 0.4
		"donut_hole":
			var s = F._spot(c, 1.8, 0.6, 2.2)
			var px = s.x
			px.cube(-0.06, 0.06, 0.0, 0.7, 0.24, 0.36, pal.metal)
			for k in 12:
				var a = k * TAU / 12.0
				px.box(Vector3(0.42, 0.3, 0.3), Vector3(cos(a) * 0.7, 1.35 + sin(a) * 0.7, 0.3), Color("#d9a441"), Vector3(0, 0, rad_to_deg(a) + 90.0))
				px.box(Vector3(0.4, 0.1, 0.31), Vector3(cos(a) * 0.76, 1.35 + sin(a) * 0.76, 0.3), Color("#f48fb1"), Vector3(0, 0, rad_to_deg(a) + 90.0))
				if k % 2 == 0:
					px.box(Vector3(0.08, 0.02, 0.02), Vector3(cos(a) * 0.8, 1.35 + sin(a) * 0.8, 0.46), [pal.white, pal.gold, Color("#5dade2")][k % 3], Vector3(0, 0, k * 37))
			_lab(px, "THE HOLE IS FREE", Vector3(0, 0.45, 0.37), 0.0024)
			t.type = "gates"
			t["pts"] = [(s.xf as Transform3D) * Vector3(0, 1.35, 0.3)]
			t["pr"] = 0.4
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.35, 0.3)
			t.r = 1.8
		"hair_gary":
			var s = F._spot(c, 1.0, 0.9, 1.0)
			var px = s.x
			px.box(Vector3(0.5, 0.42, 0.5), Vector3(0, 0.22, 0.45), Color("#5a4632"), Vector3(0, 30, 0))
			px.box(Vector3(0.44, 0.48, 0.44), Vector3(0, 0.26, 0.45), Color("#8a6a45"), Vector3(0, 65, 0))
			px.box(Vector3(0.3, 0.3, 0.3), Vector3(0.05, 0.5, 0.42), Color("#c9a877"), Vector3(20, 10, 30))
			for sx in [-0.09, 0.09]:
				px.cube(sx - 0.05, sx + 0.05, 0.3, 0.4, 0.68, 0.7, pal.white)
				px.cube(sx - 0.02, sx + 0.02, 0.32, 0.36, 0.7, 0.71, pal.dark)
			px.box(Vector3(0.03, 1.2, 0.03), Vector3(0.45, 0.6, 0.2), pal.wood, Vector3(0, 0, -12))
			px.cube(0.25, 0.5, 0.0, 0.05, 0.1, 0.3, pal.wood_d)
			_lab(px, "HIS NAME IS GARY.\nDO NOT SWEEP GARY.", Vector3(0, 0.85, 0.02), 0.0022)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.8)
			t.r = 0.9
		"nap_time":
			var s = F._spot(c, 2.2, 1.2, 0.8)
			var px = s.x
			for k in 5:
				var cx = -0.9 + k * 0.45
				px.cube(cx - 0.18, cx + 0.18, 0.0, 0.05, 0.2, 1.0, [Color("#aed6f1"), Color("#f9e79f"), Color("#f5b7b1"), Color("#abebc6"), Color("#d7bde2")][k])
				var fur = [Color("#b07a45"), Color("#e8d8b8"), Color("#8e6e53"), Color("#f4f4f0"), Color("#b07a45")][k]
				px.cube(cx - 0.08, cx + 0.08, 0.05, 0.15, 0.4, 0.7, fur)
				px.cube(cx - 0.07, cx + 0.07, 0.05, 0.17, 0.7, 0.84, fur)
				px.cube(cx - 0.18, cx + 0.18, 0.15, 0.17, 0.2, 0.62, [Color("#5dade2"), Color("#f4d03f"), Color("#ec7063"), Color("#58d68d"), Color("#a569bd")][k])
			_lab(px, "NAP TIME. HOVER QUIETLY.", Vector3(0, 0.9, 0.02), 0.003, Color(0.2, 0.2, 0.5))
			t.type = "hover"
			t["hold"] = 3.0
			t["still"] = 0.6
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.7, 0.6)
			t.r = 0.8
		# --- Paintball, shock pulse -----------------------------------------------------
		"blank_canvas":
			var s = F._spot(c, 1.4, 0.9, 1.9)
			var px = s.x
			for sx in [-0.4, 0.4]:
				px.box(Vector3(0.05, 1.7, 0.05), Vector3(sx, 0.83, 0.35), pal.wood, Vector3(-10, 0, 0))
			px.box(Vector3(0.05, 1.6, 0.05), Vector3(0, 0.78, 0.05), pal.wood, Vector3(14, 0, 0))
			px.cube(-0.5, 0.5, 0.7, 0.75, 0.38, 0.5, pal.wood)
			px.cube(-0.45, 0.45, 0.75, 1.55, 0.4, 0.44, pal.white)
			RK.solid(px, 0.9, 1.55, 0.3, 0.0, 0.2)
			var nodes = []
			var parts = [[[-0.45, 0.45, 0.0, 0.3, Color("#58a03a")]], [[0.1, 0.36, 0.5, 0.74, Color("#ffd60a")]],
				[[-0.3, 0.0, 0.2, 0.42, Color("#fdfefe")], [-0.36, -0.3, 0.32, 0.5, Color("#fdfefe")], [-0.22, -0.12, 0.26, 0.36, Color("#1c1c1e")]]]
			for k in 3:
				var sp = _an(c, s, "paint%d" % k, Vector3(0, 0.75, 0.442 + k * 0.003), "still", {"hidden": true})
				for q in parts[k]:
					sp[1].glow(q[0], q[1], q[2], q[3], 0.0, 0.003, q[4])
				sp[2].finish()
				nodes.append(sp[0].name)
			px.cube(0.6, 0.68, 0.0, 0.5, 0.3, 0.38, pal.wood_d)
			_lab(px, "UNTITLED (waiting for inspiration)", Vector3(0, 0.6, 0.51), 0.0016)
			t.type = "paint"
			t["pts"] = [(s.xf as Transform3D) * Vector3(0, 1.15, 0.47)]
			t["box"] = Vector3(0.95, 0.85, 0.08)
			t["basis"] = (s.xf as Transform3D).basis
			t["hits"] = 3
			t["paint_nodes"] = nodes
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.15, 1.0)
			t.r = 2.0
			t["hint_r"] = 3.0
		"popcorn":
			var s = F._spot(c, 1.0, 0.8, 2.0)
			var px = s.x
			px.cube(-0.35, 0.35, 0.0, 0.9, 0.1, 0.7, pal.red)
			px.cube(-0.35, 0.35, 0.9, 1.6, 0.1, 0.7, Color("#d6eaf8"))
			px.cube(-0.38, 0.38, 1.6, 1.75, 0.07, 0.73, pal.red)
			px.cube(-0.1, 0.1, 1.3, 1.42, 0.3, 0.5, pal.metal)
			RK.solid(px, 0.7, 1.75, 0.6, 0.0, 0.1)
			for sx in [-0.4, 0.34]:
				px.cube(sx, sx + 0.06, 0.0, 0.4, 0.3, 0.5, pal.dark)
			px.cube(-0.3, 0.3, 0.9, 0.96, 0.12, 0.68, Color("#e8b96a"))
			_lab(px, "POPCORN", Vector3(0, 1.675, 0.735), 0.004, Color(1, 0.9, 0.3))
			_lab(px, "kernels: in. heat: broken since '09", Vector3(0, 0.5, 0.705), 0.0014, Color(1, 1, 1))
			var pop = _an(c, s, "pop", Vector3(0, 0.96, 0.4), "shake", {"speed": 2.0, "amp": 0.05, "hidden": true})
			for k in 40:
				var q = Vector3(r.randf_range(-0.28, 0.28), r.randf_range(0.0, 0.55), r.randf_range(-0.24, 0.24))
				pop[1].glow(q.x - 0.035, q.x + 0.035, q.y, q.y + 0.07, q.z - 0.035, q.z + 0.035, Color("#fff6d5") if k % 3 else Color("#ffe9a8"))
			pop[2].finish()
			t.type = "shock"
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.9)
			t.r = 1.5
			t["show_found"] = [pop[0].name]
			t["spin_found"] = [pop[0].name]
			t["hint_r"] = 2.6
		"alarm_clocks":
			var s = F._spot(c, 2.2, 0.4, 2.0)
			var px = s.x
			RK.shelving(px, 2.2, 0.3, 1.8, 5, "none", r, pal.wood_d)
			RK.solid(px, 2.2, 1.8, 0.3)
			var rg = _an(c, s, "ringing", Vector3.ZERO, "shake", {"speed": 3.0, "amp": 0.03, "hidden": true})
			for lv in 5:
				for k in 6:
					var cx = -0.9 + k * 0.36
					var y = 0.06 + lv * 0.36
					var col = [pal.red, Color("#5dade2"), pal.gold, pal.white, pal.green][(k + lv) % 5]
					px.cube(cx - 0.08, cx + 0.08, y, y + 0.16, 0.1, 0.2, col)
					px.cube(cx - 0.06, cx + 0.06, y + 0.02, y + 0.14, 0.2, 0.204, Color("#f7f2e2"))
					rg[1].glow(cx - 0.09, cx - 0.03, y + 0.16, y + 0.21, 0.12, 0.18, Color("#ffd60a"))
					rg[1].glow(cx + 0.03, cx + 0.09, y + 0.16, y + 0.21, 0.12, 0.18, Color("#ffd60a"))
			rg[2].finish()
			_lab(px, "ALL SET FOR 6:00. NONE WORK.\n(I sleep GREAT.)", Vector3(0, 1.95, 0.05), 0.0022)
			t.type = "shock"
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.8)
			t.r = 1.5
			t["show_found"] = [rg[0].name]
			t["spin_found"] = [rg[0].name]
			t["hint_r"] = 2.6
		"robo_vacs":
			var s = F._spot(c, 2.4, 1.2, 0.8)
			var px = s.x
			px.cube(-1.15, 1.15, 0.0, 0.03, 0.05, 0.4, pal.dark)
			var off = _an(c, s, "docked", Vector3.ZERO, "still")
			var on = _an(c, s, "loose", Vector3(0, 0, 0.75), "orbit", {"rx": 0.8, "rz": 0.3, "speed": 1.6, "hidden": true})
			for k in 5:
				var cx = -0.9 + k * 0.45
				off[1].cube(cx - 0.16, cx + 0.16, 0.03, 0.11, 0.08, 0.4, Color("#34495e"))
				off[1].cube(cx - 0.03, cx + 0.03, 0.11, 0.12, 0.2, 0.26, pal.dark)
				var a = k * TAU / 5.0
				on[1].cube(cos(a) * 0.5 - 0.16, cos(a) * 0.5 + 0.16, 0.0, 0.08, sin(a) * 0.5 - 0.16, sin(a) * 0.5 + 0.16, Color("#34495e"))
				on[1].glow(cos(a) * 0.5 - 0.03, cos(a) * 0.5 + 0.03, 0.08, 0.1, sin(a) * 0.5 - 0.03, sin(a) * 0.5 + 0.03, Color("#7dff5a"))
			off[2].finish()
			on[2].finish()
			_lab(px, "FLOOR MODELS. BATTERIES FLAT.\nplease do not wake", Vector3(0, 0.6, 0.02), 0.0024)
			t.type = "shock"
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.6, 0.7)
			t.r = 1.5
			t["hide_found"] = [off[0].name]
			t["show_found"] = [on[0].name]
			t["spin_found"] = [on[0].name]
			t["hint_r"] = 2.6
		_:
			return false
	return true
