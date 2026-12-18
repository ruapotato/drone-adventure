extends RefCounted
## Sutherlin's outdoor one-offs: the things on roofs, in back yards, up
## trees, on shop roofs and round the school, the church and the ball park
## (the entries of town_finds.gd ONEOFFS with "at": "out").
##
## Each entry says where it goes ("where") relative to something the town
## already has, so it follows the real layout:
##   ["roof", lot, f]            on the ridge of that house, f = -0.4..0.4 along it
##   ["chim", lot]               on top of its chimney (no chimney: the ridge)
##   ["yard", lot, fu, fv]       in its back yard (fractions across / back)
##   ["front", lot, fu]          on its front lawn
##   ["tree", lot]               in the top of the tree nearest that house
##   ["boxroof", box, du, dv]    on a shop's flat roof (offset from its middle)
##   ["uv", u, v, yaw_deg]       on the ground at a town-frame point
##   ["civic", key, x, y, z, yaw_deg]   an exact point in a civic building's frame
##   ["civicg", key, x, z, yaw_deg]     on the ground at a point in that frame
## resolve() turns that into a frame (town frame, y up, origin on the
## surface); ground spots step sideways off tree trunks and buildings.
## build() draws it into the tile's oddity group (one merged mesh per
## material per tile, collision in the tile's bodies) and returns its
## trigger in that frame; town.gd turns it into the town frame and runs it.
##
## Static, worker-thread safe.

const L = preload("res://features/town/town_layout.gd")
const XB = preload("res://features/town/xb.gd")
const RK = preload("res://features/town/room_kit.gd")
const House = preload("res://features/town/house_kit.gd")
const Builder = preload("res://features/indoor/builder.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const Props = preload("res://features/roads/road_props.gd")
const ANIM_PATH := "res://features/town/find_anim.gd"

const WOOD := Color("#9a7a55")
const WOOD_D := Color("#5d4430")
const WHITE := Color("#f2efe6")
const DARK := Color("#26282c")
const STEEL := Color("#8a9196")
const CONC := Color("#a6a39b")
const BRICK := Color("#8a4a3a")
const RED := Color("#c0392b")
const BLUE := Color("#3b78c2")
const YELLOW := Color("#e1b52a")
const GREEN := Color("#4f8a3a")
const GREEN_D := Color("#356b2a")
const PINK := Color("#f48fb1")
const ORANGE := Color("#e67e22")
const GOLD := Color("#d4ac0d")
const SOIL := Color("#5a4330")
const WATER := Color("#6fc3e0")
const LAMP := Color("#ffe6a8")

const EAVE := {"farm": 5.6, "ranch": 2.75, "bungalow": 2.9, "cape": 2.7}
const RISE := {"farm": [2.8, 3.4], "ranch": [1.35, 1.8], "bungalow": [1.9, 2.4], "cape": [3.1, 3.5]}
## Room each ground one-off wants round its middle (default 1.3 m).
const CLEAR := {"water_tower": 4.2, "tower_hatch": 4.2, "paint_tower": 4.2, "billboard_cow": 4.0, "paint_billboard": 4.0, "pie_window": 3.4, "snowman_hat": 3.0, "cat_rescue": 3.0,
	"paper_route": 3.4, "paint_fence": 2.4, "jump_start": 3.2, "treehouse": 3.0, "treehouse_bucket": 3.0, "backyard_railroad": 5.0,
	"hedge_maze": 3.8, "halfpipe": 3.6, "drive_in": 3.6, "troll_bridge": 2.6, "shed_band": 2.6, "shed_jars": 2.6, "culvert": 2.4,
	"the_squeeze": 2.6, "tunnel_wall": 2.6, "pumpkin_truck": 3.2, "boat_trailer": 3.2, "domino_yard": 3.0, "field_goal": 3.0,
	"bread_oven": 1.8, "storm_drain": 2.0, "feed_scale": 2.2, "tv_couch": 2.0, "laundry_hoop": 2.6, "shoe_wire": 2.6, "pet_cemetery": 2.0,
	"ghost_goldfish": 2.0, "rain_frogs": 2.0, "crop_circle": 4.0, "flamingo_arrow": 2.2, "flamingo_2": 2.0, "wind_chimes": 1.8,
	"teddy_hot_tub": 1.8, "phone_booth": 1.4, "lemonade": 1.6, "kevin_doghouse": 1.6, "bigfoot_camp": 2.2, "bigfoot_prints": 2.4}


## The tile an entry is built in ("" = its anchor does not exist).
static func block_of(def: Dictionary, lot_block: Dictionary, box_tile: Dictionary, civic_tile: Dictionary) -> String:
	var w: Array = def.get("where", [])
	if w.is_empty():
		return ""
	match str(w[0]):
		"roof", "chim", "yard", "front", "tree":
			return str(lot_block.get(str(w[1]), ""))
		"boxroof":
			return str(box_tile.get(str(w[1]), ""))
		"uv":
			return L.tile_id(Vector2(float(w[1]), float(w[2])))
		"civic", "civicg":
			return str(civic_tile.get(str(w[1]), ""))
	return ""


## The house frame (town frame, origin on its floor) and its roof numbers.
static func house_geo(h: Dictionary) -> Dictionary:
	var hx = (h.lx as Transform3D) * Transform3D(Basis(Vector3.UP, float(h.a)), Vector3(float(h.u), float(h.floor), -float(h.v)))
	var st = House.style(h)
	var kit = str(h.kit)
	var eave = float(EAVE[kit])
	var ridge = eave + (st.rng as RandomNumberGenerator).randf_range(RISE[kit][0], RISE[kit][1])
	var w = float(h.w)
	var d = float(h.d)
	var chim = null
	if st.chimney:
		match kit:
			"ranch":
				chim = Vector3(w * 0.3, ridge + 1.1, -d * 0.18)
			"farm":
				chim = Vector3(-w * 0.32, ridge + 1.0, -0.6)
			"cape":
				chim = Vector3(w * 0.5 - 0.7, ridge + 0.9, 0.0)
			"bungalow":
				chim = Vector3(-w * 0.5 - 0.3, ridge - 0.48, -d * 0.1)
	return {"hx": hx, "eave": eave, "ridge": ridge, "w": w, "d": d, "along_z": kit == "bungalow", "chim": chim}


static func _in_rect(p: Vector2, f: Array, pad: float) -> bool:
	var q = (Vector2(p.x - float(f[1]), -(p.y - float(f[2])))).rotated(float(f[6]))
	return absf(q.x) <= float(f[3]) + pad and absf(q.y) <= float(f[4]) + pad


## True if the town-frame ground point p has `cl` metres clear of buildings
## and of this tile's tree trunks, posts and mailboxes.
static func _is_clear(p: Vector3, cl: float, geo: Dictionary, props: Dictionary) -> bool:
	var uv = Vector2(p.x, -p.z)
	for f in geo.fp:
		if absf(uv.x - float(f[1])) > 45.0 or absf(uv.y - float(f[2])) > 45.0:
			continue
		if _in_rect(uv, f, cl * 0.7):
			return false
	for cb in props.get("col", []):
		# (Distance to the box, not to its middle: a fence panel is 2.4 m long.)
		var l: Vector3 = (cb[0] as Transform3D).affine_inverse() * p
		var hs: Vector3 = (cb[1] as Vector3) * 0.5
		if Vector2(maxf(absf(l.x) - hs.x, 0.0), maxf(absf(l.z) - hs.z, 0.0)).length() < cl + 0.3:
			return false
	return true


## The frame of a one-off: {} if its anchor is missing, else {"xf":
## Transform3D (town frame), "ground": bool, "cl"}.
static func resolve(def: Dictionary, geo: Dictionary, gy: Callable, props: Dictionary) -> Dictionary:
	var w: Array = def.get("where", [])
	if w.is_empty():
		return {}
	var kind = str(w[0])
	var cl = float(CLEAR.get(str(def.id), 1.3))
	match kind:
		"roof", "chim":
			var h = geo.lot.get(str(w[1]))
			if h == null:
				return {}
			var g = house_geo(h)
			var hx: Transform3D = g.hx
			if kind == "chim" and g.chim != null:
				return {"xf": hx * Transform3D(Basis(), g.chim), "ground": false, "cl": cl}
			var f = float(w[2]) if w.size() > 2 else 0.0
			var top = float(g.ridge) + 0.17
			if g.along_z:
				return {"xf": hx * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, top, -f * float(g.d))), "ground": false, "cl": cl}
			return {"xf": hx * Transform3D(Basis(), Vector3(f * float(g.w), top, 0)), "ground": false, "cl": cl}
		"tree":
			var h = geo.lot.get(str(w[1]))
			if h == null:
				return {}
			var c: Vector3 = (h.lx as Transform3D) * Vector3(float(h.u), 0, -float(h.v))
			var best = null
			var bd = 60.0
			var top = 7.5
			for k in ["tree_shade", "tree_fir"]:
				for t in props.get(k, []):
					var o: Vector3 = (t as Transform3D).origin
					var dd = Vector2(o.x - c.x, o.z - c.z).length()
					if dd < bd:
						bd = dd
						best = t
						top = 7.45 if k == "tree_shade" else 9.7
			if best == null:
				return {}
			var bt: Transform3D = best
			var lean = Vector3(0.2, 0, 0.4) if top < 8.0 else Vector3.ZERO
			return {"xf": Transform3D(Basis(Vector3.UP, float(Finds_mix(str(def.id)) % 628) * 0.01), bt * (lean + Vector3(0, top, 0))), "ground": false, "cl": cl}
		"boxroof":
			var bg = geo.box.get(str(w[1]))
			if bg == null:
				return {}
			var bx: Dictionary = bg.bx
			var p2 = PackedVector2Array()
			for q in bx.poly:
				p2.append(Vector2(q[0], q[1]))
			var a = float(bx.a)
			var uv = Vector2(float(bx.u), float(bx.v)) + Vector2(float(w[2]), float(w[3])).rotated(a)
			if not _roof_ok(uv, p2):
				# (An L-shaped outline: its middle can be outside.) The roomiest triangle.
				var tri = Geometry2D.triangulate_polygon(p2)
				var ba = 0.0
				for t in range(0, tri.size(), 3):
					var q0 = p2[tri[t]]
					var q1 = p2[tri[t + 1]]
					var q2 = p2[tri[t + 2]]
					var ar = absf((q1 - q0).cross(q2 - q0))
					var ctr = (q0 + q1 + q2) / 3.0
					if ar > ba and _roof_ok(ctr, p2):
						ba = ar
						uv = ctr
				if ba <= 0.0:
					return {}
			return {"xf": Transform3D(Basis(Vector3.UP, a), Vector3(uv.x, float(bg.fl) + float(bx.h) + 0.01, -uv.y)), "ground": false, "cl": cl}
		"civic":
			var cx = geo.civic.get(str(w[1]))
			if cx == null:
				return {}
			return {"xf": (cx as Transform3D) * Transform3D(Basis(Vector3.UP, deg_to_rad(float(w[5]) if w.size() > 5 else 0.0)), Vector3(float(w[2]), float(w[3]), float(w[4]))),
				"ground": false, "cl": cl}
	# --- On the ground: the spot, then sideways off anything in the way.
	var base: Transform3D
	match kind:
		"yard", "front":
			var h = geo.lot.get(str(w[1]))
			if h == null:
				return {}
			var yd: Array = h.yard
			var sgn = float(h.sgn)
			var u = lerpf(float(yd[0]), float(yd[1]), float(w[2]))
			var v = 0.0
			if kind == "yard":
				var hb = float(h.v) + sgn * float(h.d) * 0.5
				var back = float(yd[3]) if sgn > 0.0 else float(yd[2])
				v = lerpf(hb, back, float(w[3]) if w.size() > 3 else 0.5)
			else:
				v = float(h.front_v) + sgn * float(h.get("setback", 7.0)) * (float(w[3]) if w.size() > 3 else 0.5)
			var rot = L.facing_angle(str(h.facing)) + float(h.la)
			base = Transform3D(Basis(Vector3.UP, rot), (h.lx as Transform3D) * Vector3(u, 0, -v))
		"uv":
			base = Transform3D(Basis(Vector3.UP, deg_to_rad(float(w[3]) if w.size() > 3 else 0.0)), Vector3(float(w[1]), 0, -float(w[2])))
		"civicg":
			var cx = geo.civic.get(str(w[1]))
			if cx == null:
				return {}
			var o: Vector3 = (cx as Transform3D) * Vector3(float(w[2]), 0, float(w[3]))
			base = Transform3D((cx as Transform3D).basis * Basis(Vector3.UP, deg_to_rad(float(w[4]) if w.size() > 4 else 0.0)), Vector3(o.x, 0, o.z))
		_:
			return {}
	var pick = base.origin
	if kind != "civicg":
		var ok = false
		for step in [0.0, 2.0, -2.0, 4.0, -4.0, 6.0, -6.0, 8.0, -8.0]:
			for back in [0.0, 2.5, -2.5]:
				var q = base * Vector3(step, 0, back)
				if _is_clear(q, cl, geo, props):
					pick = q
					ok = true
					break
			if ok:
				break
	# The ground: the middle for small things, the highest of five for big ones.
	var y = float(gy.call(pick))
	if cl > 1.5:
		for o in [Vector3(cl, 0, 0), Vector3(-cl, 0, 0), Vector3(0, 0, cl), Vector3(0, 0, -cl)]:
			y = maxf(y, float(gy.call(pick + base.basis * (o * 0.7))))
	return {"xf": Transform3D(base.basis, Vector3(pick.x, y, pick.z)), "ground": true, "cl": cl}


static func _roof_ok(uv: Vector2, p2: PackedVector2Array) -> bool:
	if not Geometry2D.is_point_in_polygon(uv, p2):
		return false
	for o in [Vector2(2.2, 0), Vector2(-2.2, 0), Vector2(0, 2.2), Vector2(0, -2.2)]:
		if not Geometry2D.is_point_in_polygon(uv + o, p2):
			return false
	return true


static func Finds_mix(key: String) -> int:
	return key.md5_text().substr(0, 7).hex_to_int()


# =====================================================================================
# Small parts
# =====================================================================================

## A separate little mesh that moves or comes and goes (find_anim.gd):
## [node, XB to draw it with (pivot at its origin), its builder (finish())].
## body: it collides too (the wall you burst through).
static func _an(c: Dictionary, name: String, pos: Vector3, mode: String, params := {}, body := false) -> Array:
	var n = Node3D.new()
	n.set_script(load(ANIM_PATH))
	n.name = "an_%s_%s" % [str(c.def.id), name]
	n.transform = (c.x.base as Transform3D) * Transform3D(Basis(), pos)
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
	b.visibility_end = 70.0
	var ax = XB.new(b, Transform3D.IDENTITY)
	ax.collide_default = body
	return [n, ax, b]


static func _lab(x, text: String, pos: Vector3, size := 0.004, col := Color(0.12, 0.1, 0.1), yaw := 0.0, far := 16.0) -> void:
	var l: Label3D = x.label(text, pos, yaw, size, col)
	l.outline_size = 0
	l.font_size = 48
	l.visibility_range_end = far


static func _post(x, px: float, pz: float, y0: float, y1: float, t: float, col: Color, collide := true) -> void:
	x.cube(px - t * 0.5, px + t * 0.5, y0, y1, pz - t * 0.5, pz + t * 0.5, col, collide)


## A sign on a post, readable from +z: board centre height `y`.
static func _sign(x, text: String, y: float, w: float, hgt: float, board: Color, ink: Color, size := 0.004) -> void:
	_post(x, 0.0, 0.0, -0.3, y + hgt * 0.5, 0.07, WOOD_D, true)
	x.cube(-w * 0.5, w * 0.5, y - hgt * 0.5, y + hgt * 0.5, 0.035, 0.06, board, false)
	_lab(x, text, Vector3(0, y, 0.066), size, ink)


## A boxy tree of our own (a trunk and a crown you can fly round).
static func _tree(x, hgt: float, crown: float) -> void:
	_post(x, 0.0, 0.0, -0.4, hgt, 0.42, Color("#5a4632"), true)
	x.cube(-crown * 0.8, crown * 0.8, hgt, hgt + crown * 1.3, -crown * 0.8, crown * 0.8, Color("#4d7a33"), true)
	# (The same lump again, turned 45 degrees and a little squatter: reads as a crown, not a crate.)
	x.box(Vector3(crown * 1.6, crown * 1.0, crown * 1.6), Vector3(0, hgt + crown * 0.65, 0), Color("#466f30"), Vector3(0, 45, 0), false)
	x.box(Vector3(crown * 1.1, crown * 0.7, crown * 1.1), Vector3(crown * 0.2, hgt + crown * 1.5, 0), Color("#5a8a3a"), Vector3(0, 20, 0), false)
	x.cube(-crown * 0.6, crown * 0.6, hgt + crown * 1.3, hgt + crown * 1.9, -crown * 0.6, crown * 0.6, Color("#5a8a3a"), true)


static func _flamingo(x, px: float, pz: float, yaw: float, col := PINK) -> void:
	var f = x.at(Transform3D(Basis(Vector3.UP, yaw), Vector3(px, 0, pz)))
	f.cube(-0.01, 0.01, -0.1, 0.42, -0.01, 0.01, DARK)
	f.cube(-0.06, 0.06, 0.42, 0.56, -0.14, 0.12, col)
	f.cube(-0.02, 0.02, 0.5, 0.78, 0.1, 0.14, col)
	f.cube(-0.03, 0.03, 0.74, 0.8, 0.1, 0.24, col)
	f.cube(-0.015, 0.015, 0.73, 0.76, 0.24, 0.3, DARK)


static func _chair(x, px: float, pz: float, yaw: float, col: Color) -> void:
	var f = x.at(Transform3D(Basis(Vector3.UP, yaw), Vector3(px, 0, pz)))
	f.cube(-0.28, 0.28, 0.32, 0.38, -0.25, 0.3, col, true)
	f.box(Vector3(0.56, 0.6, 0.05), Vector3(0, 0.66, -0.3), col, Vector3(-12, 0, 0), true)
	for sx in [-0.26, 0.26]:
		f.cube(sx - 0.02, sx + 0.02, 0.0, 0.34, -0.24, -0.2, STEEL)
		f.cube(sx - 0.02, sx + 0.02, 0.0, 0.34, 0.24, 0.28, STEEL)


## A little open-fronted shed: 3 x 2.4 m, door toward +z, 2.1 m to the eave.
static func _shed(x, col: Color, roof: Color) -> void:
	x.cube(-1.6, 1.6, -0.4, 0.08, -1.3, 1.3, Color("#8d8a82"), true)
	x.wall_x(1.25, -1.5, 1.5, 0.08, 2.1, 0.08, [[-0.6, 0.6, 0.08, 1.95]], col, true)
	x.wall_x(-1.25, -1.5, 1.5, 0.08, 2.1, 0.08, [], col, true)
	x.wall_z(-1.46, -1.2, 1.2, 0.08, 2.1, 0.08, [], col, true)
	x.wall_z(1.46, -1.2, 1.2, 0.08, 2.1, 0.08, [], col, true)
	x.gable_x(-1.5, 1.5, 0.0, 1.25, 2.1, 2.75, 0.15, 0.2, 0.08, roof, true)
	x.gable_end_x(-1.46, 0.0, 1.25, 2.1, 2.75, 0.08, col, true)
	x.gable_end_x(1.46, 0.0, 1.25, 2.1, 2.75, 0.08, col, true)


static func _balloon(ax, col: Color, text: String) -> void:
	ax.cube(-0.16, 0.16, 0.5, 0.9, -0.16, 0.16, col)
	ax.cube(-0.12, 0.12, 0.9, 0.98, -0.12, 0.12, col)
	ax.cube(-0.12, 0.12, 0.42, 0.5, -0.12, 0.12, col)
	ax.cube(-0.006, 0.006, -0.3, 0.42, -0.006, 0.006, WHITE)
	if text != "":
		_lab(ax, text, Vector3(0, 0.7, 0.165), 0.0016, Color(1, 1, 1), 0.0, 9.0)


# =====================================================================================
# The one-offs
# =====================================================================================

const GNOME_COATS := ["#2e86c1", "#27ae60", "#8e44ad", "#d35400", "#c0392b", "#16a085", "#f1c40f", "#34495e"]
const CAT_COLS := {"cat_marmalade": "#e08a3c", "cat_tux": "#1c1c1e", "cat_smoke": "#8a8f98", "cat_snowball": "#f4f4f0", "cat_calico": "#c98a4a", "cat_void": "#0c0c0e"}


## Builds outdoor one-off `id` in the frame c.x (XB, draws only; pass true
## to collide). c: {"x", "rng", "def", "ground": bool}. Returns the trigger
## in that frame: {"id", "type", "pos", "r", ...} (see town.gd _one_step).
static func build(id: String, c: Dictionary) -> Dictionary:
	var x = c.x
	var r: RandomNumberGenerator = c.rng
	var t = {"id": id, "type": "near", "r": 1.2, "pos": Vector3(0, 0.6, 0)}
	# --- Town-wide sets ------------------------------------------------------------------
	if id.begins_with("gnome_") and id != "gnome_door":
		_gnome(id, c, t)
		return t
	if CAT_COLS.has(id):
		x.cube(-0.3, 0.3, -0.12, 0.02, -0.22, 0.22, Color("#6b6f72"), true)
		RK.cat(x.at(Transform3D(Basis().scaled(Vector3.ONE * 1.5), Vector3(0, 0.02, 0))), Vector3.ZERO, r.randf() * TAU, Color(CAT_COLS.get(id, "#e08a3c")), id in ["cat_smoke", "cat_calico"])
		if id == "cat_calico":
			x.cube(-0.1, 0.05, 0.02, 0.2, 0.05, 0.2, WHITE)
		t.pos = Vector3(0, 0.45, 0)
		t.r = 1.0
		return t
	if id.begins_with("rock_"):
		_rock(id, x, t)
		return t
	if id.begins_with("vane_"):
		_vane(id, c, t)
		return t
	if id.begins_with("balloon_"):
		var bd = {"balloon_red": [RED, "HAPPY\nBIRTHDAY"], "balloon_foil": [Color("#c9ced2"), "CONGRATS\nGRAD"], "balloon_unicorn": [Color("#c39bd3"), ""],
			"balloon_get_well": [YELLOW, "GET WELL\nSOON"]}.get(id, [RED, ""])
		var an = _an(c, "b", Vector3(0, 0.1, 0), "bob", {"speed": 1.3, "amp": 0.06})
		_balloon(an[1], bd[0], bd[1])
		if id == "balloon_unicorn":
			an[1].cube(-0.02, 0.02, 0.98, 1.16, -0.02, 0.02, GOLD)
			an[1].cube(0.16, 0.3, 0.6, 0.72, -0.05, 0.05, WHITE)
		an[2].finish()
		t.pos = Vector3(0, 0.8, 0)
		t.r = 1.0
		t["anim"] = an[0].name
		t["anim_when"] = "near"
		return t
	match id:
		# --- Roofs and chimneys ---------------------------------------------------------
		"stork_nest":
			for k in 10:
				var a = k * TAU / 10.0
				x.box(Vector3(0.5, 0.08, 0.1), Vector3(cos(a) * 0.3, 0.06 + (k % 3) * 0.04, sin(a) * 0.3), WOOD_D if k % 2 else WOOD, Vector3(0, -rad_to_deg(a) + 90.0, 8))
			x.cube(-0.1, 0.1, 0.1, 0.36, -0.16, 0.14, WHITE)
			x.cube(-0.03, 0.03, 0.36, 0.7, 0.08, 0.14, WHITE)
			x.cube(-0.05, 0.05, 0.7, 0.8, 0.06, 0.18, WHITE)
			x.cube(-0.015, 0.015, 0.72, 0.76, 0.18, 0.42, ORANGE)
			x.cube(-0.1, 0.1, 0.12, 0.3, -0.26, -0.16, DARK)
			x.cube(-0.2, -0.08, 0.14, 0.26, 0.1, 0.24, Color("#aed6f1"))
			t.pos = Vector3(0, 0.6, 0)
		"marv_tin":
			# On the ridge of the picnic shelter's roof (it only exists once the
			# vault on a shop computer has been opened).
			var tin = _an(c, "tin", Vector3(0, 0.0, 0), "pulse", {"speed": 0.6})
			tin[1].box(Vector3(0.34, 0.16, 0.34), Vector3(0, 0.08, 0), Color("#2e5fa8"), Vector3(0, 18, 0))
			tin[1].box(Vector3(0.36, 0.03, 0.36), Vector3(0, 0.17, 0), Color("#c9a227"), Vector3(0, 18, 0))
			tin[1].box(Vector3(0.4, 0.012, 0.06), Vector3(0, 0.186, 0), Color("#d8d2c0"), Vector3(0, 63, 0))
			tin[1].box(Vector3(0.4, 0.012, 0.06), Vector3(0, 0.186, 0), Color("#d8d2c0"), Vector3(0, -27, 0))
			_lab(tin[1].at(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.FORWARD, deg_to_rad(18)), Vector3(0, 0.19, 0))), "TAPE 117 - M.", Vector3.ZERO, 0.0011, Color(0.1, 0.08, 0.05), 0.0, 6.0)
			tin[2].finish()
			t.pos = Vector3(0, 0.3, 0)
			t.r = 1.0
			t["cond_node"] = [tin[0].name]
		"santa_legs":
			for sx in [-0.12, 0.12]:
				x.box(Vector3(0.14, 0.5, 0.14), Vector3(sx, 0.25, 0.0), RED, Vector3(0, 0, sx * 90.0))
				x.box(Vector3(0.16, 0.14, 0.26), Vector3(sx * 1.6, 0.55, 0.05), DARK, Vector3(0, 0, sx * 90.0))
				x.cube(sx * 1.2 - 0.09, sx * 1.2 + 0.09, 0.42, 0.48, -0.09, 0.09, WHITE)
			x.box(Vector3(0.5, 0.36, 0.4), Vector3(0.75, -0.1, 0.0), Color("#7b5a3a"), Vector3(0, 20, 15))
			t.pos = Vector3(0, 0.6, 0)
		"frisbee_roof":
			for k in 7:
				var px = -1.5 + k * 0.5
				var sz = [-1.0, 1.0][k % 2] * (0.5 + (k % 3) * 0.3)
				x.box(Vector3(0.28, 0.035, 0.28), Vector3(px, -0.28 - absf(sz) * 0.3, sz), [RED, BLUE, YELLOW, ORANGE, GREEN, PINK, WHITE][k], Vector3(signf(sz) * 22.0, k * 31, 0))
			x.box(Vector3(0.5, 0.03, 0.1), Vector3(0.4, 0.03, 0.0), WOOD, Vector3(0, 30, 0))
			x.box(Vector3(0.1, 0.03, 0.4), Vector3(0.6, 0.03, 0.14), WOOD, Vector3(0, 30, 0))
			x.box(Vector3(0.22, 0.22, 0.22), Vector3(-0.6, 0.1, 0.0), Color("#e8e8e8"), Vector3(20, 30, 0))
			t.pos = Vector3(0, 0.5, 0)
			t.r = 1.5
		"stargazer":
			x.cube(-0.9, 0.9, -0.1, 0.03, -0.5, 0.5, WOOD, true)
			_chair(x, -0.4, 0.0, 0.0, Color("#3d6d9a"))
			x.cube(0.2, 0.6, 0.03, 0.3, -0.15, 0.15, RED)
			x.cube(0.2, 0.6, 0.3, 0.34, -0.15, 0.15, WHITE)
			for k in 3:
				x.box(Vector3(0.025, 0.7, 0.025), Vector3(0.5 + cos(k * 2.1) * 0.12, 0.35, 0.35 + sin(k * 2.1) * 0.12), DARK, Vector3(sin(k * 2.1) * 12.0, 0, -cos(k * 2.1) * 12.0))
			x.box(Vector3(0.1, 0.1, 0.6), Vector3(0.5, 0.78, 0.35), WHITE, Vector3(-40, 20, 0))
			x.glow(-0.75, -0.7, 0.03, 0.2, 0.3, 0.35, Color("#ffb347"), "lamp")
			t.type = "hover"
			t["hold"] = 3.0
			t.pos = Vector3(-0.4, 0.9, 0.2)
			t.r = 0.9
		"wok_dish":
			_post(x, 0.0, 0.0, -0.2, 0.7, 0.06, STEEL, true)
			x.box(Vector3(0.8, 0.8, 0.06), Vector3(0, 0.85, 0.05), Color("#3a3d42"), Vector3(-50, 0, 0), true)
			x.box(Vector3(0.6, 0.6, 0.06), Vector3(0, 0.88, 0.09), Color("#4a4d52"), Vector3(-50, 0, 45))
			x.box(Vector3(0.03, 0.03, 0.5), Vector3(0, 1.05, 0.25), STEEL, Vector3(-50, 0, 0))
			x.box(Vector3(0.1, 0.04, 0.3), Vector3(0, 1.22, 0.4), WOOD, Vector3(-50, 0, 0))
			x.glow(-0.03, 0.03, 0.4, 0.46, 0.04, 0.05, Color("#7dff5a"))
			_lab(x, "PHONE HOME", Vector3(0, 0.35, 0.05), 0.003, Color(0.9, 0.9, 0.8))
			t.pos = Vector3(0, 0.9, 0.4)
		"flamingo_king":
			x.cube(-0.25, 0.25, -0.15, 0.02, -0.25, 0.25, WHITE, true)
			_flamingo(x.at(Transform3D(Basis().scaled(Vector3.ONE * 1.6), Vector3(0, 0.12, 0))), 0.0, 0.0, 0.0, GOLD)
			x.cube(-0.08, 0.08, 1.42, 1.46, 0.14, 0.4, GOLD)
			for k in 3:
				x.cube(-0.07 + k * 0.05, -0.03 + k * 0.05, 1.46, 1.54, 0.2, 0.24, GOLD)
			t.pos = Vector3(0, 0.9, 0)
			t["cond_all"] = true
		# --- Shop roofs -------------------------------------------------------------------
		"sky_garden":
			x.cube(-2.0, 2.0, 0.0, 0.05, -1.5, 1.5, WOOD, true)
			for k in 4:
				var px = -1.6 + k * 1.05
				x.cube(px - 0.4, px + 0.4, 0.05, 0.45, -1.4, -0.9, WOOD_D, true)
				x.cube(px - 0.34, px + 0.34, 0.45, 0.47, -1.34, -0.96, SOIL)
				for j in 3:
					x.cube(px - 0.3 + j * 0.24, px - 0.14 + j * 0.24, 0.47, 0.9 + (j % 2) * 0.2, -1.25, -1.05, GREEN if j % 2 else GREEN_D)
					x.cube(px - 0.26 + j * 0.24, px - 0.18 + j * 0.24, 0.7, 0.78, -1.05, -0.98, RED)
			_chair(x, 0.9, 0.4, 2.6, Color("#e9d98f"))
			x.cube(-0.2, 0.2, 0.05, 0.5, 0.3, 0.7, WHITE, true)
			x.cube(-0.06, 0.02, 0.5, 0.64, 0.42, 0.5, Color("#aed6f1"))
			_post(x, -1.5, 0.9, 0.05, 2.1, 0.05, STEEL)
			x.box(Vector3(1.8, 0.04, 1.8), Vector3(-1.5, 2.1, 0.9), Color("#d9534f"), Vector3(0, 45, 0))
			t.pos = Vector3(0, 0.9, 0.2)
			t.r = 1.6
		"roof_golf":
			x.cube(-2.6, 2.6, 0.0, 0.04, -0.6, 0.6, Color("#3f8f4a"), true)
			for sz in [-0.62, 0.62]:
				x.cube(-2.6, 2.6, 0.04, 0.14, sz - 0.04, sz + 0.04, WOOD)
			x.cube(2.2, 2.34, 0.04, 0.045, -0.07, 0.07, DARK)
			_post(x, 2.27, 0.0, 0.04, 0.7, 0.02, WHITE)
			x.cube(2.28, 2.5, 0.55, 0.7, -0.005, 0.005, RED)
			x.glow(-2.3, -2.22, 0.04, 0.12, -0.04, 0.04, WHITE)
			# The windmill: an arch to fly through.
			x.cube(-0.1, 0.1, 0.04, 1.3, -0.75, -0.5, RED, true)
			x.cube(-0.1, 0.1, 0.04, 1.3, 0.5, 0.75, RED, true)
			x.cube(-0.14, 0.14, 1.3, 2.0, -0.8, 0.8, RED, true)
			var an = _an(c, "sails", Vector3(0.16, 1.65, 0), "spin", {"speed": 1.4, "axis": Vector3.RIGHT})
			an[1].cube(-0.02, 0.02, -0.9, 0.9, -0.08, 0.08, WHITE)
			an[1].cube(-0.02, 0.02, -0.08, 0.08, -0.9, 0.9, WHITE)
			an[2].finish()
			t.type = "gates"
			t["pts"] = [Vector3(0, 0.7, 0)]
			t["pr"] = 0.5
			t.pos = Vector3(0, 0.7, 0)
			t.r = 2.5
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"roof_pool":
			x.cube(-1.1, 1.1, 0.0, 0.06, -1.1, 1.1, BLUE, true)
			for k in 4:
				var a = k * PI * 0.5
				x.box(Vector3(2.3, 0.4, 0.1), Vector3(cos(a) * 1.1, 0.2, sin(a) * 1.1), BLUE, Vector3(0, -rad_to_deg(a) + 90.0, 0), true)
			x.cube(-1.05, 1.05, 0.06, 0.3, -1.05, 1.05, Color(WATER, 1.0))
			x.box(Vector3(0.5, 0.14, 0.2), Vector3(0.4, 0.34, 0.3), Color("#7f8c8d"), Vector3(0, 35, 0))
			x.box(Vector3(0.04, 0.2, 0.16), Vector3(0.4, 0.46, 0.3), Color("#7f8c8d"), Vector3(0, 35, 0))
			RK.duck(x, Vector3(-0.5, 0.3, -0.4), 1.0, 1.6)
			x.cube(1.4, 1.9, 0.0, 0.5, -0.3, 0.3, WHITE, true)
			_lab(x, "NO LIFEGUARD\n(ON ROOF)", Vector3(1.65, 0.3, 0.31), 0.0022, Color(0.7, 0.1, 0.1))
			t.type = "land"
			t["hold"] = 1.5
			t.pos = Vector3(0, 0.4, 0)
			t.r = 0.9
		"pigeon_loft":
			x.cube(-0.9, 0.9, 0.0, 0.5, -0.5, 0.5, WOOD_D, true)
			x.cube(-0.9, 0.9, 0.5, 1.6, -0.5, 0.5, WOOD, true)
			x.box(Vector3(2.0, 0.06, 1.3), Vector3(0, 1.7, 0.0), Color("#4a5a46"), Vector3(8, 0, 0), true)
			for k in 6:
				var px = -0.6 + (k % 3) * 0.6
				var py = 0.75 + (k / 3) * 0.45
				x.cube(px - 0.14, px + 0.14, py, py + 0.28, 0.5, 0.51, DARK)
			x.cube(-0.9, 0.9, 0.48, 0.52, 0.5, 0.8, WOOD)
			# The brass bell by the door: bump it and the flock goes up.
			var bell = _an(c, "bell", Vector3(1.05, 1.5, 0.4), "swing", {"speed": 2.4, "amp": 0.6})
			bell[1].cube(-0.01, 0.01, -0.2, 0.0, -0.01, 0.01, DARK)
			bell[1].cube(-0.08, 0.08, -0.36, -0.2, -0.08, 0.08, GOLD)
			bell[2].finish()
			x.cube(0.9, 1.1, 1.48, 1.52, 0.38, 0.42, STEEL)
			var fl = _an(c, "flock", Vector3(0, 2.4, 0), "orbit", {"rx": 2.2, "rz": 1.6, "speed": 1.8, "hidden": true})
			for k in 7:
				var q = Vector3(r.randf_range(-0.7, 0.7), r.randf_range(-0.3, 0.5), r.randf_range(-0.7, 0.7))
				fl[1].cube(q.x - 0.05, q.x + 0.05, q.y, q.y + 0.08, q.z - 0.1, q.z + 0.1, Color("#8e9aa6"))
				fl[1].box(Vector3(0.36, 0.02, 0.1), q + Vector3(0, 0.07, 0), Color("#b8c2cc"), Vector3(0, 0, 14 if k % 2 else -14))
			fl[2].finish()
			x.cube(-0.5, -0.4, 0.52, 0.6, 0.6, 0.72, Color("#8e9aa6"))
			_lab(x, "RING FOR SERVICE", Vector3(0.3, 1.45, 0.515), 0.002, Color(0.95, 0.9, 0.7))
			t.type = "bump"
			t.pos = Vector3(1.05, 1.2, 0.4)
			t.r = 0.5
			t["anim"] = bell[0].name
			t["anim_when"] = "bump"
			t["show_found"] = [fl[0].name]
			t["spin_found"] = [fl[0].name]
		"gnome_shoproof":
			pass
		# --- Big set pieces ----------------------------------------------------------------
		"billboard_cow":
			for sx in [-3.76, 3.76]:
				_post(x, sx, 0.0, -0.6, 6.5, 0.3, STEEL, true)
			x.cube(-3.6, 3.6, 3.2, 6.4, -0.12, 0.12, WHITE, true)
			x.cube(-3.7, 3.7, 3.0, 3.2, -0.5, 0.5, STEEL, true)
			x.cube(-3.5, 3.5, 3.3, 4.3, 0.12, 0.13, Color("#7ab648"))
			x.cube(-3.5, 3.5, 4.3, 6.3, 0.12, 0.13, Color("#8fd0ee"))
			# The cow, and what somebody added.
			x.cube(0.6, 2.4, 3.9, 4.9, 0.13, 0.14, WHITE)
			x.cube(1.0, 1.5, 4.2, 4.7, 0.14, 0.145, DARK)
			x.cube(1.9, 2.2, 4.0, 4.4, 0.14, 0.145, DARK)
			x.cube(0.2, 0.9, 4.6, 5.3, 0.13, 0.14, WHITE)
			x.cube(0.25, 0.6, 4.6, 4.85, 0.14, 0.145, PINK)
			for sx in [0.75, 1.2, 1.9, 2.3]:
				x.cube(sx - 0.07, sx + 0.07, 3.4, 3.9, 0.13, 0.14, WHITE)
			x.cube(0.2, 0.75, 4.86, 4.92, 0.145, 0.15, DARK)
			x.box(Vector3(0.2, 0.06, 0.004), Vector3(0.13, 4.95, 0.148), DARK, Vector3(0, 0, -30))
			x.box(Vector3(0.2, 0.06, 0.004), Vector3(0.82, 4.95, 0.148), DARK, Vector3(0, 0, 30))
			x.cube(0.33, 0.43, 5.0, 5.1, 0.145, 0.15, DARK)
			x.cube(0.58, 0.68, 5.0, 5.1, 0.145, 0.15, DARK)
			x.cube(0.3, 0.72, 5.07, 5.1, 0.146, 0.151, DARK)
			_lab(x, "SUTHERLIN", Vector3(-1.7, 5.5, 0.14), 0.014, Color(0.1, 0.25, 0.5), 0.0, 60.0)
			_lab(x, "UDDERLY\nCHARMING", Vector3(-1.7, 4.4, 0.14), 0.008, Color(0.5, 0.15, 0.1), 0.0, 40.0)
			t.pos = Vector3(0.5, 4.8, 1.2)
			t.r = 1.6
		"water_tower":
			for sx in [-1.8, 1.8]:
				for sz in [-1.8, 1.8]:
					x.member(Vector3(sx * 1.25, -0.8, sz * 1.25), Vector3(sx, 8.0, sz), 0.22, 0.22, STEEL, true)
			for yy in [2.6, 5.4]:
				for k in 4:
					var a = k * PI * 0.5
					var e = 2.25 - yy * 0.056
					x.box(Vector3(e * 2.0, 0.1, 0.1), Vector3(cos(a) * e, yy, sin(a) * e), STEEL, Vector3(0, -rad_to_deg(a) + 90.0, 0))
			# The tank: eight staves round, a floor, a lid with an open hatch.
			x.cube(-2.3, 2.3, 8.0, 8.2, -2.3, 2.3, STEEL, true)
			for k in 8:
				var a = k * TAU / 8.0 + PI / 8.0
				x.box(Vector3(1.86, 3.6, 0.14), Vector3(cos(a) * 2.2, 10.0, sin(a) * 2.2), Color("#d9d4c5"), Vector3(0, -rad_to_deg(a) + 90.0, 0), true)
			x.slab(11.8, 11.95, -2.35, 2.35, -2.35, 2.35, [[-0.6, 0.6, -0.6, 0.6]], Color("#b7b2a3"), true)
			x.box(Vector3(1.2, 0.08, 1.2), Vector3(0.0, 12.5, -0.75), Color("#8a8f94"), Vector3(-65, 0, 0), true)
			_post(x, 0.0, 2.2, 11.95, 13.2, 0.05, STEEL)
			x.glow(-0.07, 0.07, 13.2, 13.34, 2.13, 2.27, Color("#ff3b30"), "lamp")
			x.cube(-1.3, 1.3, 9.0, 11.0, 2.28, 2.4, Color("#d9d4c5"))
			_lab(x, "SUTHERLIN", Vector3(0, 10.5, 2.41), 0.009, Color(0.15, 0.2, 0.35), 0.0, 90.0)
			_lab(x, "CLASS OF '99 RULES", Vector3(0, 9.4, 2.41), 0.004, Color(0.75, 0.15, 0.15), 0.0, 25.0)
			t.type = "land"
			t["hold"] = 2.0
			t.pos = Vector3(1.4, 12.1, 1.3)
			t.r = 1.3
		"tower_hatch":
			# (Inside the water tower's tank: the tower itself is "water_tower".)
			x.cube(-1.4, 1.4, 8.2, 8.26, -1.4, 1.4, Color("#a8453c"))
			x.cube(-1.3, -0.5, 8.26, 8.5, -1.2, 0.2, Color("#5b6f8f"), true)
			x.cube(-1.3, -1.1, 8.5, 8.9, -1.2, 0.2, Color("#5b6f8f"))
			x.cube(0.5, 1.2, 8.26, 8.7, -0.4, 0.4, WOOD, true)
			x.glow(0.75, 0.95, 8.7, 8.95, -0.1, 0.1, LAMP)
			for k in 5:
				x.cube(0.55 + k * 0.12, 0.63 + k * 0.12, 8.7, 8.92, 0.2, 0.34, [RED, BLUE, YELLOW, GREEN, WHITE][k])
			for k in 10:
				var a = k * TAU / 10.0
				x.glow(cos(a) * 1.8 - 0.03, cos(a) * 1.8 + 0.03, 11.3, 11.36, sin(a) * 1.8 - 0.03, sin(a) * 1.8 + 0.03, [Color("#ff6b6b"), Color("#ffe66d"), Color("#4ecdc4")][k % 3])
			_lab(x, "TOP SECRET CLUB\nmembers: 1", Vector3(0, 10.2, -1.95), 0.004, Color(0.2, 0.2, 0.25))
			t.pos = Vector3(0, 9.4, 0)
			t.r = 1.2
			t["cond_all"] = false
		"treehouse":
			_tree(x.at(Transform3D(Basis(), Vector3(0, 0, -1.3))), 3.4, 1.7)
			x.cube(-1.5, 1.5, 2.9, 3.0, 0.4, 3.2, WOOD, true)
			x.cube(-0.2, 0.2, 2.7, 2.9, -1.3, 0.6, WOOD_D, true)
			for sx in [-1.4, 1.4]:
				_post(x, sx, 3.1, -0.4, 2.9, 0.12, WOOD_D, true)
			x.wall_x(3.15, -1.45, 1.45, 3.0, 4.6, 0.08, [[-0.45, 0.45, 3.5, 4.3]], Color("#b98a5a"), true)
			x.wall_x(0.9, -1.45, 1.45, 3.0, 4.6, 0.08, [], Color("#b98a5a"), true)
			x.wall_z(-1.45, 0.9, 3.15, 3.0, 4.6, 0.08, [], Color("#b98a5a"), true)
			x.wall_z(1.45, 0.9, 3.15, 3.0, 4.6, 0.08, [[1.6, 2.5, 3.0, 4.2]], Color("#b98a5a"), true)
			x.box(Vector3(3.3, 0.08, 2.7), Vector3(0, 4.85, 2.0), Color("#7b3a30"), Vector3(10, 0, 0), true)
			for k in 7:
				x.cube(1.5, 1.9, 0.3 + k * 0.4, 0.36 + k * 0.4, 1.8, 2.3, WOOD_D)
			x.cube(-1.2, -0.4, 3.0, 3.25, 1.2, 2.6, Color("#5a7fb0"))
			x.cube(0.5, 1.1, 3.0, 3.4, 1.1, 1.5, Color("#b88b56"))
			x.glow(0.7, 0.9, 3.4, 3.6, 1.2, 1.4, LAMP)
			_lab(x, "NO GROWN-UPS", Vector3(0, 4.45, 3.2), 0.0045, Color(0.7, 0.12, 0.1))
			_lab(x, "send snacks\nup in the bucket", Vector3(0, 3.9, 0.96), 0.0026, Color(0.15, 0.15, 0.2))
			t.pos = Vector3(0, 3.7, 2.0)
			t.r = 0.8
			t["hint_r"] = 5.0
		"treehouse_bucket":
			# (The bucket lift under the "treehouse": same yard, same frame.)
			x.cube(-2.3, -1.9, 0.0, 0.34, 2.2, 2.6, STEEL, true)
			x.cube(-2.11, -2.09, 0.34, 4.7, 2.39, 2.41, Color("#c9b98a"))
			x.cube(-2.3, -1.4, 4.66, 4.74, 2.36, 2.44, WOOD_D)
			var sn = _an(c, "snack", Vector3(-2.1, 0.36, 2.4), "bob", {"speed": 2.0, "amp": 0.03})
			sn[1].cube(-0.1, 0.1, 0.0, 0.22, -0.07, 0.07, ORANGE)
			sn[1].cube(-0.1, 0.1, 0.08, 0.14, -0.072, 0.072, WHITE)
			sn[2].finish()
			var up = _an(c, "up", Vector3(0.8, 3.42, 1.6), "still", {"hidden": true})
			up[1].cube(-0.1, 0.1, 0.0, 0.22, -0.07, 0.07, ORANGE)
			up[1].cube(-0.1, 0.1, 0.08, 0.14, -0.072, 0.072, WHITE)
			up[2].finish()
			t.type = "grab"
			t["pts"] = [Vector3(-2.1, 0.5, 2.4), Vector3(0, 3.6, 2.0)]
			t["pr"] = 0.9
			t["grab_node"] = sn[0].name
			t["grab_off"] = Vector3(0, -0.14, 0)
			t["carry_text"] = "Cheese puffs acquired. Up to the treehouse!"
			t.pos = Vector3(-2.1, 0.6, 2.4)
			t.r = 6.0
			t["hide_found"] = [sn[0].name]
			t["show_found"] = [up[0].name]
		"backyard_railroad":
			for sz in [-0.3, 0.3]:
				x.cube(-4.6, 4.6, 0.06, 0.12, sz - 0.03, sz + 0.03, STEEL)
			for k in 19:
				x.cube(-4.5 + k * 0.5 - 0.07, -4.5 + k * 0.5 + 0.07, -0.05, 0.06, -0.5, 0.5, WOOD_D)
			x.cube(4.6, 4.8, 0.0, 0.7, -0.5, 0.5, RED, true)
			x.cube(-4.8, -4.6, 0.0, 0.7, -0.5, 0.5, RED, true)
			_sign(x.at(Transform3D(Basis(), Vector3(-4.2, 0, 1.0))), "S & U RR\nMAIN LINE", 1.3, 0.8, 0.45, WHITE, Color(0.1, 0.1, 0.1), 0.0028)
			var car = _an(c, "car", Vector3(-3.6, 0.12, 0.0), "still", {"hop": 0.0})
			car[1].cube(-0.5, 0.5, 0.1, 0.2, -0.4, 0.4, WOOD)
			for sx in [-0.35, 0.35]:
				for sz in [-0.3, 0.3]:
					car[1].cube(sx - 0.1, sx + 0.1, 0.0, 0.2, sz - 0.03, sz + 0.03, DARK)
			car[1].cube(-0.03, 0.03, 0.2, 0.75, -0.03, 0.03, STEEL)
			car[1].box(Vector3(0.9, 0.05, 0.05), Vector3(0, 0.75, 0.0), RED, Vector3(0, 0, 14))
			RK.gnome(car[1], Vector3(0.3, 0.2, 0.0), -PI * 0.5, Color("#2e86c1"), 1.2)
			car[2].finish()
			t.type = "chase"
			t["pts"] = [Vector3(-3.6, 0.5, 0), Vector3(-1.2, 0.5, 0), Vector3(1.4, 0.5, 0), Vector3(4.0, 0.5, 0)]
			t["chase_y"] = -0.38
			t["pr"] = 0.9
			t["anim"] = car[0].name
			t.pos = Vector3(0, 0.5, 0)
			t.r = 6.0
		"hedge_maze":
			var hd = Color("#2f6b3a")
			for wl in [[-3.2, 3.2, -3.2, -2.9], [-3.2, 3.2, 2.9, 3.2], [-3.2, -2.9, -3.2, 3.2], [2.9, 3.2, -3.2, 1.6], [-1.9, 1.9, -1.9, -1.6], [-1.9, -1.6, -1.9, 1.9],
					[-1.9, 0.6, 1.6, 1.9], [1.6, 1.9, -1.9, 1.9], [-0.7, 0.7, -0.7, -0.5], [-0.7, -0.5, -0.7, 0.7], [0.5, 0.7, -0.7, 0.2]]:
				x.cube(wl[0], wl[1], -0.3, 1.5, wl[2], wl[3], hd, true)
			x.cube(-0.12, 0.12, 0.0, 0.5, -0.12, 0.12, CONC, true)
			x.cube(-0.3, 0.3, 0.5, 0.58, -0.3, 0.3, CONC)
			x.cube(-0.24, 0.24, 0.58, 0.6, -0.24, 0.24, Color(WATER, 1.0))
			RK.duck(x, Vector3(0.05, 0.6, 0.0), 0.7, 1.2)
			_lab(x, "YOU MADE IT\n(please do not tell the others)", Vector3(0, 0.3, 0.13), 0.002, Color(0.15, 0.15, 0.15))
			t.pos = Vector3(0, 0.75, 0.25)
			t.r = 0.5
			t["hint_r"] = 5.0
		"halfpipe":
			for k in 7:
				var a = (k - 3) * 0.33
				var px = sin(a) * 2.6
				var py = 2.6 - cos(a) * 2.6
				x.box(Vector3(0.95, 0.07, 3.0), Vector3(px, py + 0.1, 0.0), WOOD, Vector3(0, 0, rad_to_deg(a)), true)
			for sx in [-2.9, 2.9]:
				x.cube(sx - 0.45, sx + 0.45, 1.25, 1.33, -1.5, 1.5, WOOD_D, true)
				for sz in [-1.4, 1.4]:
					_post(x, sx + signf(sx) * 0.35, sz, -0.3, 1.25, 0.1, WOOD_D)
				x.cube(sx - 0.03, sx + 0.03, 1.33, 1.39, -1.5, 1.5, STEEL)
			x.box(Vector3(0.75, 0.04, 0.2), Vector3(2.9, 1.37, 0.6), RED, Vector3(0, 25, 0))
			_lab(x, "DROP IN", Vector3(-2.9, 0.9, 1.52), 0.004, Color(0.9, 0.3, 0.2))
			t.type = "seq"
			t["pts"] = [Vector3(-2.9, 1.8, 0), Vector3(0, 0.55, 0), Vector3(2.9, 1.8, 0)]
			t["pr"] = 0.7
			t["time"] = 5.0
			t["strict"] = false
			t.pos = Vector3(0, 1.0, 0)
			t.r = 4.0
		"drive_in":
			for sx in [-1.9, 1.9]:
				_post(x, sx, -2.5, -0.4, 3.0, 0.1, WOOD_D, true)
			x.cube(-1.9, 1.9, 0.8, 2.9, -2.52, -2.48, WHITE, true)
			x.cube(-0.25, 0.25, 0.0, 0.7, 2.2, 2.6, WOOD, true)
			x.cube(-0.15, 0.15, 0.7, 0.9, 2.25, 2.55, DARK)
			x.cube(-0.05, 0.05, 0.76, 0.84, 2.15, 2.25, STEEL)
			for k in 3:
				_chair(x, -1.0 + k * 1.0, 1.0, PI, [RED, BLUE, GREEN][k])
			x.cube(1.5, 1.8, 0.0, 0.4, 0.8, 1.1, RED)
			for k in 5:
				x.cube(1.52 + k * 0.05, 1.56 + k * 0.05, 0.4, 0.48 + (k % 2) * 0.04, 0.85, 1.05, Color("#fff6d5"))
			# The film only runs after dark.
			var film = _an(c, "film", Vector3(0, 1.85, -2.46), "pulse", {"speed": 0.9})
			film[1].glow(-1.7, 1.7, -0.9, 0.9, 0.0, 0.01, Color("#3a4a6a"))
			film[1].glow(-0.5, 0.5, -0.5, -0.1, 0.01, 0.02, Color("#7a8a9a"))
			film[1].glow(-0.3, 0.3, -0.1, 0.15, 0.01, 0.02, Color("#9aa7b5"))
			film[1].glow(0.3, 0.75, -0.6, -0.5, 0.01, 0.02, Color("#9aa7b5"))
			film[1].glow(1.1, 1.3, 0.4, 0.6, 0.01, 0.02, Color("#fff3b0"))
			film[2].finish()
			t.type = "hover"
			t["hold"] = 3.0
			t.pos = Vector3(0, 1.2, 1.0)
			t.r = 1.3
			t["cond_node"] = [film[0].name]
			t["anim"] = film[0].name
			t["anim_when"] = "near"
		"troll_bridge":
			x.cube(-2.4, 2.4, -0.5, -0.1, -0.9, 0.9, Color("#6f8fa0"))
			for k in 9:
				var a = (k - 4) * 0.2
				x.box(Vector3(0.56, 0.08, 1.6), Vector3(sin(a) * 2.6, cos(a) * 2.6 - 1.25, 0.0), WOOD, Vector3(0, 0, -rad_to_deg(a)), true)
			for sx in [-2.1, 2.1]:
				x.cube(sx - 0.25, sx + 0.25, -0.5, 0.75, -0.9, 0.9, CONC, true)
			for sz in [-0.82, 0.82]:
				for k in 5:
					var a = (k - 2) * 0.36
					_post(x, sin(a) * 2.6, sz, cos(a) * 2.6 - 1.25, cos(a) * 2.6 - 0.6, 0.06, WOOD_D)
				x.cube(-1.9, 1.9, 1.75, 1.81, sz - 0.03, sz + 0.03, WOOD_D)
			# Under it: the troll (a doll with a lot of hair) and his toll box.
			x.cube(-0.12, 0.12, -0.1, 0.2, -0.1, 0.1, Color("#d7a86e"))
			x.cube(-0.14, 0.14, 0.2, 0.62, -0.12, 0.12, Color("#ff5fa2"))
			x.cube(0.3, 0.55, -0.1, 0.1, -0.1, 0.1, WOOD_D)
			_lab(x, "TOLL: 1 SNACK", Vector3(0.42, 0.2, 0.11), 0.002, Color(0.95, 0.9, 0.7))
			t.pos = Vector3(0, 0.45, 0)
			t.r = 0.6
			t["hint_r"] = 4.0
		"shed_band":
			_shed(x, Color("#8fa3b5"), Color("#3d3f42"))
			x.cube(-0.5, 0.1, 0.08, 0.5, -0.9, -0.3, RED)
			x.cube(-0.52, 0.12, 0.2, 0.38, -0.92, -0.28, WHITE)
			x.cube(0.3, 0.7, 0.08, 0.55, -0.6, -0.2, Color("#2f4f73"))
			x.cube(-1.0, -0.7, 0.08, 0.6, -0.5, -0.2, Color("#2f4f73"))
			x.cube(0.9, 1.3, 0.08, 0.8, -1.1, -0.7, DARK)
			x.cube(0.95, 1.25, 0.3, 0.7, -0.7, -0.69, Color("#555"))
			_post(x, 0.7, 0.2, 0.08, 1.2, 0.03, STEEL)
			var cym = _an(c, "cym", Vector3(0.7, 1.22, 0.2), "shake", {"speed": 1.5, "amp": 0.22})
			cym[1].cube(-0.25, 0.25, -0.01, 0.01, -0.25, 0.25, GOLD)
			cym[2].finish()
			_lab(x, "THE LAWN DARTS\nworld tour (this shed)", Vector3(0, 2.3, 1.3), 0.003, Color(0.1, 0.1, 0.1))
			t.type = "bump"
			t.pos = Vector3(0.7, 1.25, 0.2)
			t.r = 0.45
			t["anim"] = cym[0].name
			t["anim_when"] = "bump"
			t["hint_r"] = 4.0
		"shed_jars":
			_shed(x, Color("#b9b19a"), Color("#4a5a46"))
			for lv in 4:
				x.cube(-1.4, 1.4, 0.5 + lv * 0.4, 0.53 + lv * 0.4, -1.2, -0.95, WOOD)
				for k in 12:
					var px = -1.3 + k * 0.23
					x.cube(px - 0.07, px + 0.07, 0.53 + lv * 0.4, 0.73 + lv * 0.4, -1.15, -1.0, [Color("#aab7b8"), Color("#85929e"), Color("#b7950b"), Color("#a04000")][(k + lv) % 4])
					x.cube(px - 0.075, px + 0.075, 0.73 + lv * 0.4, 0.76 + lv * 0.4, -1.155, -0.995, GOLD)
			_lab(x, "SORTED BY VIBES", Vector3(0, 2.0, -1.2), 0.003, Color(0.15, 0.15, 0.15))
			t.pos = Vector3(0, 1.1, -0.2)
			t.r = 0.8
			t["hint_r"] = 4.0
		"the_squeeze":
			for sx in [-0.5, 0.5]:
				x.cube(sx - 0.05, sx + 0.05, -0.3, 2.4, -3.0, 3.0, Color("#8a5f3e"), true)
			x.cube(-0.5, 0.5, 2.4, 2.5, -3.0, 3.0, Color("#8a5f3e"), true)
			# What lives in the gap.
			x.cube(-0.2, 0.2, 0.0, 0.3, -0.3, 0.3, RED)
			x.cube(-0.25, 0.25, 0.3, 0.36, -0.1, 0.1, DARK)
			for sz in [-0.3, 0.3]:
				x.cube(-0.26, -0.2, 0.0, 0.24, sz - 0.12, sz + 0.12, DARK)
				x.cube(0.2, 0.26, 0.0, 0.24, sz - 0.12, sz + 0.12, DARK)
			x.cube(-0.15, 0.15, 0.0, 0.2, 1.6, 1.9, ORANGE)
			_lab(x, "THE SQUEEZE", Vector3(0, 2.2, 3.02), 0.0035, Color(0.95, 0.9, 0.7))
			t.type = "gates"
			t["pts"] = [Vector3(0, 1.3, 2.6), Vector3(0, 1.3, -2.6)]
			t["pr"] = 0.5
			t["any_order"] = true
			t.pos = Vector3(0, 1.3, 0)
			t.r = 4.0
		"tunnel_wall":
			# A little lean-to with one wall painted like a tunnel.
			x.cube(-1.6, 1.6, -0.4, 0.06, -1.4, 1.4, CONC, true)
			x.wall_x(-1.35, -1.5, 1.5, 0.06, 2.3, 0.1, [], Color("#9a8f7d"), true)
			x.wall_z(-1.45, -1.4, 1.4, 0.06, 2.3, 0.1, [], Color("#9a8f7d"), true)
			x.wall_z(1.45, -1.4, 1.4, 0.06, 2.3, 0.1, [], Color("#9a8f7d"), true)
			x.cube(-1.6, 1.6, 2.3, 2.42, -1.5, 1.5, Color("#4a4d52"), true)
			x.wall_x(1.35, -1.5, 1.5, 0.06, 2.3, 0.1, [[-0.8, 0.8, 0.06, 1.8]], Color("#9a8f7d"), true)
			var pan = _an(c, "panel", Vector3(0, 0.93, 1.36), "still", {}, true)
			pan[1].cube(-0.8, 0.8, -0.87, 0.87, -0.03, 0.03, Color("#c9b99a"), true)
			pan[1].cube(-0.6, 0.6, -0.87, 0.5, 0.03, 0.035, Color("#1c1c1e"), false)
			pan[1].cube(-0.45, 0.45, 0.5, 0.68, 0.03, 0.035, Color("#1c1c1e"), false)
			pan[1].cube(-0.05, 0.05, -0.87, -0.3, 0.035, 0.04, YELLOW, false)
			pan[2].finish()
			x.cube(-0.6, 0.0, 0.06, 0.5, -1.2, -0.7, WOOD_D)
			x.glow(-0.5, -0.1, 0.5, 0.62, -1.1, -0.8, Color("#ffd86b"))
			x.cube(0.4, 1.0, 0.06, 0.9, -1.2, -0.9, Color("#b88b56"))
			_lab(x, "ACME", Vector3(0.7, 0.5, -0.89), 0.004, Color(0.6, 0.1, 0.1))
			t.type = "smash"
			t["speed"] = 7.0
			t.pos = Vector3(0, 1.0, 1.36)
			t.r = 0.9
			t["hint_r"] = 5.0
			t["hide_found"] = [pan[0].name]
		"culvert":
			x.cube(-2.2, 2.2, -0.4, 1.9, -1.5, 1.5, Color("#6f8f4a"), false)
			x.wall_x(1.45, -2.2, 2.2, -0.4, 1.9, 0.12, [[-0.55, 0.55, 0.15, 1.25]], CONC, true)
			x.wall_x(-1.45, -2.2, 2.2, -0.4, 1.9, 0.12, [[-0.55, 0.55, 0.15, 1.25]], CONC, true)
			x.cube(-0.67, -0.55, 0.0, 1.37, -1.5, 1.5, CONC, true)
			x.cube(0.55, 0.67, 0.0, 1.37, -1.5, 1.5, CONC, true)
			x.cube(-0.67, 0.67, 1.25, 1.37, -1.5, 1.5, CONC, true)
			x.cube(-0.67, 0.67, 0.03, 0.15, -1.5, 1.5, CONC, true)
			x.cube(-2.2, -0.67, 1.9, 1.95, -1.5, 1.5, Color("#6f8f4a"), true)
			x.cube(0.67, 2.2, 1.9, 1.95, -1.5, 1.5, Color("#6f8f4a"), true)
			x.cube(-0.67, 0.67, 1.37, 1.95, -1.5, 1.5, Color("#6f8f4a"), true)
			x.cube(-2.2, -0.67, -0.4, 1.9, -1.4, 1.4, Color("#6f8f4a"), true)
			x.cube(0.67, 2.2, -0.4, 1.9, -1.4, 1.4, Color("#6f8f4a"), true)
			RK.duck(x, Vector3(0.2, 0.15, 0.3), 0.6, 1.3)
			x.glow(-0.4, -0.34, 0.9, 0.96, -0.2, -0.14, Color("#7dff5a"))
			_lab(x, "frog was here", Vector3(-0.54, 0.8, 0.4), 0.002, Color(0.2, 0.5, 0.2), 90.0)
			t.type = "gates"
			t["pts"] = [Vector3(0, 0.7, 1.3), Vector3(0, 0.7, -1.3)]
			t["pr"] = 0.5
			t["any_order"] = true
			t.pos = Vector3(0, 0.7, 0)
			t.r = 3.0
		"storm_drain":
			x.cube(-1.5, 1.5, -0.4, 0.9, -1.2, 1.2, CONC, false)
			x.wall_x(1.15, -1.5, 1.5, -0.4, 0.9, 0.12, [[-0.6, 0.6, 0.12, 0.72]], CONC, true)
			x.cube(-1.5, 1.5, 0.78, 0.9, -1.2, 1.2, CONC, true)
			x.cube(-1.5, -0.6, -0.4, 0.78, -1.2, 1.1, CONC, true)
			x.cube(0.6, 1.5, -0.4, 0.78, -1.2, 1.1, CONC, true)
			x.cube(-0.6, 0.6, -0.4, 0.78, -1.2, -1.0, CONC, true)
			x.cube(-0.6, 0.6, 0.0, 0.12, -1.0, 1.2, Color("#4a4d52"), true)
			for k in 5:
				x.cube(-1.0 + k * 0.5 - 0.04, -1.0 + k * 0.5 + 0.04, 0.9, 0.93, -0.3, 0.3, DARK)
			# In the dark at the back: every ball this street ever lost.
			for k in 7:
				var s2 = [0.11, 0.07, 0.09, 0.12, 0.06, 0.1, 0.08][k]
				x.cube(-0.45 + k * 0.14 - s2, -0.45 + k * 0.14 + s2, 0.12, 0.12 + s2 * 2.0, -0.9 + (k % 2) * 0.2 - s2, -0.9 + (k % 2) * 0.2 + s2,
					[ORANGE, Color("#d7f25a"), WHITE, RED, Color("#d7f25a"), BLUE, PINK][k])
			x.glow(0.2, 0.26, 0.4, 0.46, -0.99, -0.98, Color("#d7f25a"))
			x.glow(0.36, 0.42, 0.4, 0.46, -0.99, -0.98, Color("#d7f25a"))
			t.pos = Vector3(0, 0.42, -0.5)
			t.r = 0.45
			t["hint_r"] = 3.5
		"bread_oven":
			x.cube(-1.0, 1.0, -0.4, 1.1, -0.8, 0.8, BRICK, false)
			x.cube(-1.0, 1.0, -0.4, 0.1, -0.8, 0.8, BRICK, true)
			x.wall_x(0.74, -1.0, 1.0, 0.1, 1.1, 0.12, [[-0.4, 0.4, 0.1, 0.6]], BRICK, false)
			# The stack: hollow, a metre across inside, open at the top.
			for wl in [[-0.75, 0.75, -0.75, -0.6], [-0.75, 0.75, 0.6, 0.75], [-0.75, -0.6, -0.6, 0.6], [0.6, 0.75, -0.6, 0.6]]:
				x.cube(wl[0], wl[1], 0.1, 4.2, wl[2], wl[3], BRICK, true)
			x.cube(-0.8, 0.8, 4.2, 4.3, -0.8, -0.58, CONC)
			x.cube(-0.8, 0.8, 4.2, 4.3, 0.58, 0.8, CONC)
			x.cube(-0.5, 0.5, 0.1, 0.16, -0.5, 0.5, DARK)
			x.cube(-0.3, 0.3, 0.16, 0.2, -0.3, 0.3, Color("#e8b96a"))
			for k in 5:
				x.cube(-0.2 + (k % 3) * 0.15, -0.14 + (k % 3) * 0.15, 0.2, 0.215, -0.18 + (k / 3) * 0.2, -0.1 + (k / 3) * 0.2, RED)
			x.glow(-0.45, 0.45, 0.16, 0.18, -0.52, -0.5, Color("#ff7a2a"))
			_lab(x, "STILL WARM", Vector3(0, 0.85, 0.81), 0.003, Color(0.95, 0.9, 0.8))
			t.pos = Vector3(0, 0.5, 0)
			t.r = 0.5
			t["hint_r"] = 4.5
		"pumpkin_truck":
			Props.pickup(x.b, x.base * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO), Color("#5f7f8a"), true)
			for k in 9:
				var s2 = [0.2, 0.16, 0.24, 0.18, 0.15, 0.22, 0.17, 0.2, 0.14][k]
				var q = Vector3(-0.55 + (k % 3) * 0.55, 1.15 + s2 + (0.3 if k > 5 else 0.0), 0.9 + (k / 3) * 0.6 - (0.4 if k > 5 else 0.0))
				x.cube(q.x - s2, q.x + s2, q.y - s2 * 0.8, q.y + s2 * 0.8, q.z - s2, q.z + s2, ORANGE if k % 4 else Color("#f0c27a"))
				x.cube(q.x - 0.02, q.x + 0.02, q.y + s2 * 0.8, q.y + s2 * 0.8 + 0.06, q.z - 0.02, q.z + 0.02, GREEN_D)
			x.cube(-0.14, 0.14, 1.15, 1.4, 2.2, 2.4, WOOD)
			_lab(x, "$3 EACH\nTHE BIG ONE IS NOT FOR SALE", Vector3(0, 1.3, 2.41), 0.0016, Color(0.1, 0.1, 0.1))
			x.cube(-0.95, 0.95, 0.4, 1.1, -2.62, -2.6, DARK)
			_lab(x, "RUNS GREAT\n(ran great)", Vector3(0, 1.75, -1.15), 0.002, Color(0.9, 0.9, 0.8), 180.0)
			t.pos = Vector3(0, 1.7, 1.4)
			t.r = 0.9
		"boat_trailer":
			for sx in [-0.9, 0.9]:
				x.cube(sx - 0.14, sx + 0.14, 0.0, 0.6, -0.9, -0.3, DARK, false)
			x.cube(-0.8, 0.8, 0.35, 0.45, -2.6, 2.4, STEEL, true)
			x.cube(-0.04, 0.04, 0.35, 0.45, 2.4, 3.6, STEEL)
			_post(x, 0.0, 3.5, -0.1, 0.4, 0.08, STEEL)
			x.cube(-0.95, 0.95, 0.5, 1.2, -2.4, 1.6, WHITE, true)
			x.box(Vector3(1.35, 0.7, 1.35), Vector3(0, 0.85, 1.6), WHITE, Vector3(0, 45, 0), true)
			x.cube(-0.97, 0.97, 0.9, 1.0, -2.42, 1.62, BLUE)
			x.cube(-0.8, 0.8, 1.2, 1.24, -2.3, 1.5, Color("#c9b99a"))
			x.cube(-0.5, 0.5, 1.24, 1.9, -0.4, 0.2, WHITE, true)
			x.cube(-0.52, 0.52, 1.5, 1.8, 0.2, 0.22, Color("#24303a"))
			x.cube(-0.3, 0.3, 1.24, 1.4, -1.8, -1.2, Color("#3a3d42"))
			x.cube(-0.6, 0.6, 1.24, 1.29, 0.7, 1.3, Color("#27ae60"))
			x.cube(-0.5, 0.5, 1.29, 1.5, 0.75, 1.25, Color("#6fbf73"))
			for k in 3:
				x.cube(-0.3 + k * 0.3 - 0.05, -0.3 + k * 0.3 + 0.05, 1.5, 1.72, 0.95, 1.05, RED if k != 1 else YELLOW)
			_lab(x, "UNSINKABLE II", Vector3(0.96, 1.05, -0.8), 0.0045, Color(0.1, 0.2, 0.45), 90.0)
			_lab(x, "UNSINKABLE II", Vector3(-0.96, 1.05, -0.8), 0.0045, Color(0.1, 0.2, 0.45), -90.0)
			t.pos = Vector3(0, 1.75, 1.0)
			t.r = 1.0
		# --- Back yards ----------------------------------------------------------------------
		"laundry_hoop":
			for sx in [-2.2, 2.2]:
				_post(x, sx, 0.0, -0.3, 2.3, 0.1, WHITE, true)
				x.cube(sx - 0.5, sx + 0.5, 2.2, 2.28, -0.04, 0.04, WHITE)
			x.cube(-2.2, 2.2, 2.2, 2.215, -0.008, 0.008, DARK)
			for k in 4:
				var px = [-1.9, -1.4, 1.4, 1.9][k]
				x.cube(px - 0.2, px + 0.2, 1.5, 2.2, -0.012, 0.012, [Color("#d9534f"), WHITE, Color("#5bc0de"), Color("#f0ad4e")][k])
			# The hula hoop pegged up between the long johns.
			for k in 12:
				var a = k * TAU / 12.0
				x.box(Vector3(0.36, 0.045, 0.045), Vector3(cos(a) * 0.65, 1.5 + sin(a) * 0.65, 0.0), PINK if k % 2 else Color("#8e44ad"), Vector3(0, 0, rad_to_deg(a) + 90.0))
			t.type = "gates"
			t["pts"] = [Vector3(0, 1.5, 0)]
			t["pr"] = 0.5
			t.pos = Vector3(0, 1.5, 0)
			t.r = 3.0
		"shoe_wire":
			for sx in [-2.4, 2.4]:
				_post(x, sx, 0.0, -0.4, 4.6, 0.16, WOOD_D, true)
			x.cube(-2.4, 2.4, 4.4, 4.42, -0.01, 0.01, DARK)
			for k in 3:
				var px = -1.1 + k * 0.9
				x.cube(px - 0.005, px + 0.005, 3.9, 4.4, -0.005, 0.005, WHITE)
				for sz in [-0.08, 0.08]:
					x.box(Vector3(0.12, 0.14, 0.3), Vector3(px, 3.8, sz * 1.2), [RED, WHITE, BLUE][k], Vector3(60, 0, sz * 200.0))
			# One pair of roller skates makes a ring to thread.
			for k in 10:
				var a = k * TAU / 10.0
				x.box(Vector3(0.3, 0.04, 0.04), Vector3(1.6 + cos(a) * 0.45, 3.5 + sin(a) * 0.45, 0.0), YELLOW, Vector3(0, 0, rad_to_deg(a) + 90.0))
			x.cube(1.595, 1.605, 3.95, 4.4, -0.005, 0.005, WHITE)
			t.type = "gates"
			t["pts"] = [Vector3(1.6, 3.5, 0)]
			t["pr"] = 0.42
			t.pos = Vector3(0.5, 3.6, 0)
			t.r = 3.0
		"feed_scale":
			x.cube(-1.2, 1.2, -0.3, 0.12, -1.2, 1.2, STEEL, true)
			x.cube(-1.1, 1.1, 0.12, 0.14, -1.1, 1.1, Color("#5d6d7e"))
			_post(x, 0.0, -1.35, -0.3, 1.9, 0.12, STEEL, true)
			x.cube(-0.4, 0.4, 1.4, 2.2, -1.45, -1.3, WHITE, true)
			var nd = _an(c, "needle", Vector3(0, 1.8, -1.29), "swing", {"speed": 2.0, "amp": 0.9, "axis": Vector3.BACK})
			nd[1].cube(-0.012, 0.012, 0.0, 0.3, 0.0, 0.01, RED)
			nd[2].finish()
			for k in 7:
				var a = (k - 3) * 0.35
				x.box(Vector3(0.015, 0.06, 0.004), Vector3(sin(a) * 0.32, 1.8 + cos(a) * 0.32, -1.295), DARK, Vector3(0, 0, -rad_to_deg(a)))
			_lab(x, "HONEST WEIGHT\nno hovering", Vector3(0, 1.55, -1.29), 0.0022, Color(0.1, 0.1, 0.1))
			t.type = "land"
			t["hold"] = 1.5
			t.pos = Vector3(0, 0.25, 0)
			t.r = 1.0
			t["anim"] = nd[0].name
			t["anim_when"] = "near"
		"kevin_doghouse":
			x.cube(-0.9, 0.9, 0.0, 0.1, -0.8, 0.8, WOOD, true)
			x.wall_x(0.75, -0.9, 0.9, 0.1, 1.2, 0.06, [[-0.35, 0.35, 0.1, 0.9]], Color("#3b78c2"), true)
			x.wall_x(-0.75, -0.9, 0.9, 0.1, 1.2, 0.06, [], Color("#3b78c2"), true)
			x.wall_z(-0.87, -0.75, 0.75, 0.1, 1.2, 0.06, [], Color("#3b78c2"), true)
			x.wall_z(0.87, -0.75, 0.75, 0.1, 1.2, 0.06, [], Color("#3b78c2"), true)
			x.gable_x(-0.9, 0.9, 0.0, 0.8, 1.2, 1.75, 0.12, 0.15, 0.06, Color("#3d3f42"), true)
			x.gable_end_x(-0.87, 0.0, 0.8, 1.2, 1.75, 0.06, Color("#3b78c2"), true)
			x.gable_end_x(0.87, 0.0, 0.8, 1.2, 1.75, 0.06, Color("#3b78c2"), true)
			_lab(x, "KEVIN", Vector3(0, 1.05, 0.79), 0.004, Color(1, 1, 0.9))
			# Kevin, asleep half out of the door: a very large dog.
			var fur = Color("#c9a877")
			x.cube(-0.28, 0.28, 0.1, 0.5, 0.2, 1.0, fur)
			x.cube(-0.22, 0.22, 0.1, 0.42, 1.0, 1.4, fur)
			x.cube(-0.1, 0.1, 0.1, 0.26, 1.4, 1.6, Color("#8a6a45"))
			x.cube(-0.3, -0.2, 0.2, 0.44, 0.95, 1.1, Color("#8a6a45"))
			x.cube(0.2, 0.3, 0.2, 0.44, 0.95, 1.1, Color("#8a6a45"))
			x.cube(0.5, 0.9, 0.0, 0.12, 1.2, 1.6, STEEL)
			x.cube(-0.7, -0.5, 0.0, 0.1, 1.3, 1.9, WHITE)
			t.type = "swat"
			t.pos = Vector3(0, 0.6, 1.3)
			t.r = 0.7
			t["hint_r"] = 3.0
		"pet_cemetery":
			x.cube(-1.6, 1.6, -0.2, 0.02, -1.2, 1.2, Color("#557a3a"))
			for k in 5:
				var px = -1.2 + k * 0.6
				var pz = -0.3 + (k % 2) * 0.5
				x.cube(px - 0.14, px + 0.14, -0.1, 0.34, pz - 0.03, pz + 0.03, CONC, true)
				x.cube(px - 0.1, px + 0.1, 0.34, 0.4, pz - 0.03, pz + 0.03, CONC)
				_lab(x, ["GOLDIE\n2019-2019", "GOLDIE II\n2019-2019", "MR. HOPS", "BUBBLES\n(a rock)", "GOLDIE III"][k], Vector3(px, 0.2, pz + 0.035), 0.0011, Color(0.15, 0.15, 0.15), 0.0, 6.0)
				x.cube(px - 0.04, px + 0.04, 0.0, 0.1, pz + 0.12, pz + 0.2, [YELLOW, PINK, WHITE, RED, YELLOW][k])
			for sx in [-1.6, 1.6]:
				for k in 5:
					_post(x, sx, -1.2 + k * 0.6, -0.1, 0.35, 0.04, WHITE, false)
			t.pos = Vector3(0, 0.5, 0.2)
			t.r = 1.1
		"ghost_goldfish":
			# (Over the "pet_cemetery", after dark.)
			var gh = _an(c, "ghost", Vector3(-0.6, 1.1, 0.2), "bob", {"speed": 1.1, "amp": 0.16})
			gh[1].glow(-0.16, 0.12, -0.08, 0.08, -0.04, 0.04, Color(0.75, 1.0, 0.95))
			gh[1].glow(-0.3, -0.16, -0.12, 0.12, -0.02, 0.02, Color(0.6, 0.95, 0.9))
			gh[1].glow(0.04, 0.08, 0.01, 0.05, 0.04, 0.045, Color(0.1, 0.2, 0.2))
			gh[1].glow(-0.05, 0.05, 0.14, 0.17, -0.1, 0.1, Color(1.0, 0.95, 0.6))
			gh[2].finish()
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = Vector3(-0.6, 1.1, 0.2)
			t.r = 0.9
			t["cond_node"] = [gh[0].name]
			t["anim"] = gh[0].name
			t["anim_when"] = "near"
		"wind_chimes":
			for sx in [-1.2, 1.2]:
				_post(x, sx, 0.0, -0.3, 2.5, 0.1, WOOD_D, true)
			x.cube(-1.4, 1.4, 2.5, 2.6, -0.06, 0.06, WOOD_D, true)
			var pts = []
			for k in 5:
				var px = -0.8 + k * 0.4
				var ln = 0.9 - k * 0.12
				x.cube(px - 0.004, px + 0.004, 2.2, 2.5, -0.004, 0.004, DARK)
				x.cube(px - 0.035, px + 0.035, 2.2 - ln, 2.2, -0.035, 0.035, [Color("#c9ced2"), Color("#d4ac0d"), Color("#c9ced2"), Color("#d4ac0d"), Color("#c9ced2")][k])
				pts.append(Vector3(px, 2.2 - ln * 0.5, 0))
			RK.plant_pot(x, -1.2, 0.5, 0.6, {"pot": Color("#b8643c"), "green": GREEN, "green_d": GREEN_D, "wood_d": WOOD_D}, r)
			t.type = "all"
			t["pts"] = pts
			t["pr"] = 0.26
			t["time"] = 12.0
			t.pos = Vector3(0, 1.8, 0)
			t.r = 2.2
		"domino_yard":
			var st = _an(c, "up", Vector3.ZERO, "still")
			var dn = _an(c, "down", Vector3.ZERO, "still", {"hidden": true})
			for k in 12:
				var pz = -2.75 + k * 0.5
				var col = WHITE if k % 2 else Color("#1c1c1e")
				st[1].cube(-0.3, 0.3, 0.0, 1.1, pz - 0.05, pz + 0.05, col)
				st[1].cube(-0.1, 0.1, 0.5, 0.6, pz + 0.05, pz + 0.056, DARK if k % 2 else WHITE)
				dn[1].box(Vector3(0.6, 1.1, 0.1), Vector3(0, 0.2, pz - 0.42), col, Vector3(-74, 0, 0))
			st[2].finish()
			dn[2].finish()
			_sign(x.at(Transform3D(Basis(), Vector3(1.0, 0, 3.1))), "DO NOT", 0.9, 0.7, 0.3, YELLOW, Color(0.1, 0.1, 0.1), 0.004)
			t.type = "bump"
			t["speed"] = 0.6
			t.pos = Vector3(0, 0.8, 2.75)
			t.r = 0.55
			t["hide_found"] = [st[0].name]
			t["show_found"] = [dn[0].name]
			t["hint_r"] = 4.0
		"scarecrow":
			_post(x, 0.0, 0.0, -0.3, 1.9, 0.08, WOOD_D, true)
			x.cube(-0.9, 0.9, 1.4, 1.48, -0.04, 0.04, WOOD_D)
			x.cube(-0.3, 0.3, 0.9, 1.55, -0.14, 0.14, Color("#b03a2e"), true)
			x.cube(-0.9, -0.3, 1.34, 1.54, -0.1, 0.1, Color("#b03a2e"))
			x.cube(0.3, 0.9, 1.34, 1.54, -0.1, 0.1, Color("#b03a2e"))
			x.cube(-0.25, 0.25, 0.4, 0.9, -0.12, 0.12, Color("#2f4f73"))
			x.cube(-0.2, 0.2, 1.55, 1.95, -0.18, 0.18, Color("#e8d39a"))
			x.cube(-0.36, 0.36, 1.95, 2.0, -0.34, 0.34, Color("#c9a24a"))
			x.cube(-0.2, 0.2, 2.0, 2.2, -0.18, 0.18, Color("#c9a24a"))
			# FPV goggles. Of course.
			x.cube(-0.22, 0.22, 1.72, 1.88, 0.18, 0.3, DARK)
			x.cube(-0.02, 0.02, 1.88, 2.1, 0.22, 0.26, DARK)
			x.glow(-0.16, -0.04, 1.76, 1.84, 0.3, 0.305, Color("#34c7ff"))
			x.glow(0.04, 0.16, 1.76, 1.84, 0.3, 0.305, Color("#34c7ff"))
			for k in 6:
				x.cube(-1.5 + k * 0.6 - 0.1, -1.5 + k * 0.6 + 0.1, 0.0, 0.35, 0.8, 1.0, GREEN if k % 2 else GREEN_D)
			t.type = "hover"
			t["hold"] = 2.5
			t.pos = Vector3(0, 1.8, 1.0)
			t.r = 0.7
		"teddy_hot_tub":
			x.cube(-1.1, 1.1, 0.0, 0.8, -1.1, 1.1, Color("#7b5a3a"), true)
			x.cube(-0.9, 0.9, 0.8, 0.82, -0.9, 0.9, Color(WATER, 1.0))
			for k in 2:
				var px = -0.45 + k * 0.9
				var fur = [Color("#b07a45"), Color("#e8d8b8")][k]
				x.cube(px - 0.18, px + 0.18, 0.75, 1.05, -0.7, -0.4, fur)
				x.cube(px - 0.15, px + 0.15, 1.05, 1.32, -0.68, -0.42, fur)
				for ex in [-0.14, 0.14]:
					x.cube(px + ex - 0.05, px + ex + 0.05, 1.3, 1.4, -0.58, -0.52, fur)
				x.cube(px - 0.05, px + 0.05, 1.1, 1.18, -0.42, -0.38, DARK)
			x.cube(-0.2, -0.08, 0.82, 0.96, 0.3, 0.42, Color("#aed6f1"))
			RK.duck(x, Vector3(0.3, 0.82, 0.2), 2.0, 1.2)
			x.cube(1.2, 1.5, 0.0, 0.45, -0.2, 0.2, WOOD)
			_lab(x, "BEARS ONLY", Vector3(0, 0.5, 1.11), 0.003, Color(0.95, 0.9, 0.75))
			t.pos = Vector3(0, 1.4, 0.2)
			t.r = 1.0
		"rocket_mower":
			x.cube(-0.5, 0.5, 0.25, 0.6, -0.9, 0.9, RED, true)
			x.cube(-0.4, 0.4, 0.6, 0.85, 0.2, 0.9, RED)
			x.cube(-0.3, 0.3, 0.6, 0.72, -0.6, 0.0, DARK)
			x.cube(-0.3, 0.3, 0.72, 1.2, -0.7, -0.6, DARK)
			_post(x, 0.0, 0.15, 0.85, 1.15, 0.04, DARK, false)
			x.cube(-0.2, 0.2, 1.1, 1.16, 0.1, 0.2, DARK)
			for sx in [-0.55, 0.55]:
				x.cube(sx - 0.1, sx + 0.1, 0.0, 0.5, -0.85, -0.35, DARK)
				x.cube(sx - 0.08, sx + 0.08, 0.0, 0.34, 0.5, 0.84, DARK)
				# The upgrade.
				x.cube(sx * 1.5 - 0.11, sx * 1.5 + 0.11, 0.5, 0.72, -1.0, 0.3, WHITE)
				x.box(Vector3(0.2, 0.2, 0.3), Vector3(sx * 1.5, 0.61, 0.42), RED, Vector3(0, 0, 45))
				x.glow(sx * 1.5 - 0.07, sx * 1.5 + 0.07, 0.54, 0.68, -1.12, -1.0, Color("#ff9a2a"))
				x.cube(sx * 1.2 - 0.12, sx * 1.2 + 0.12, 0.52, 0.56, -0.5, -0.4, Color("#bdc3c7"))
			_lab(x, "0 - 60: yes", Vector3(0, 0.45, 0.91), 0.003, Color(1, 1, 0.9))
			t.pos = Vector3(0, 1.45, 0.0)
			t.r = 1.0
		"tire_swing":
			_post(x, -1.8, 0.0, -0.4, 3.6, 0.3, Color("#5a4632"), true)
			x.cube(-1.8, 0.6, 3.3, 3.5, -0.1, 0.1, Color("#5a4632"), true)
			x.cube(-2.6, -1.0, 3.6, 4.8, -0.8, 0.8, Color("#4d7a33"), true)
			x.cube(-0.01, 0.01, 1.75, 3.3, -0.01, 0.01, Color("#c9b98a"))
			for k in 10:
				var a = k * TAU / 10.0
				x.box(Vector3(0.36, 0.16, 0.2), Vector3(cos(a) * 0.5, 1.2 + sin(a) * 0.5, 0.0), DARK, Vector3(0, 0, rad_to_deg(a) + 90.0))
			t.type = "gates"
			t["pts"] = [Vector3(0, 1.2, 0)]
			t["pr"] = 0.36
			t.pos = Vector3(0, 1.2, 0)
			t.r = 2.5
		"birdhouse_hotel":
			_post(x, 0.0, 0.0, -0.4, 3.6, 0.14, WOOD_D, true)
			for k in 12:
				var a = k * TAU / 4.0 + (k / 4) * 0.6
				var py = 1.6 + (k / 4) * 0.7
				var q = Vector3(cos(a) * 0.3, py, sin(a) * 0.3)
				x.box(Vector3(0.3, 0.34, 0.3), q, [RED, BLUE, YELLOW, WHITE, GREEN, PINK][k % 6], Vector3(0, -rad_to_deg(a), 0), k < 4)
				x.box(Vector3(0.4, 0.05, 0.4), q + Vector3(0, 0.2, 0), DARK, Vector3(0, -rad_to_deg(a), 0))
				x.box(Vector3(0.02, 0.09, 0.09), q + Vector3(cos(a) * 0.15, 0.03, sin(a) * 0.15), DARK, Vector3(0, -rad_to_deg(a), 0))
			x.cube(-0.5, 0.5, 3.55, 3.7, -0.02, 0.02, WHITE)
			_lab(x, "THE ROOST REGENCY", Vector3(0, 3.625, 0.025), 0.0022, Color(0.1, 0.1, 0.3))
			_lab(x, "NO VACANCY", Vector3(0, 1.2, 0.08), 0.002, Color(0.8, 0.15, 0.1))
			t.pos = Vector3(0, 2.4, 0.9)
			t.r = 1.2
		"giant_pumpkin":
			x.cube(-1.0, 1.0, 0.0, 0.14, -0.8, 0.8, WOOD, true)
			x.cube(-0.8, 0.8, 0.14, 1.2, -0.7, 0.7, ORANGE, true)
			x.cube(-0.65, 0.65, 0.2, 1.3, -0.82, 0.82, Color("#d9731a"))
			x.cube(-0.92, 0.92, 0.2, 1.1, -0.5, 0.5, Color("#f08a2a"))
			x.cube(-0.08, 0.08, 1.3, 1.5, -0.08, 0.08, GREEN_D)
			x.cube(0.3, 0.6, 0.7, 1.0, 0.82, 0.84, BLUE)
			x.cube(0.38, 0.52, 0.4, 0.7, 0.82, 0.83, BLUE)
			_lab(x, "1st", Vector3(0.45, 0.85, 0.845), 0.003, Color(1, 0.95, 0.6))
			_lab(x, "412 kg\nNAME: DOUG", Vector3(-0.3, 0.6, 0.83), 0.0026, Color(0.15, 0.1, 0.05))
			t.pos = Vector3(0, 1.3, 0.9)
			t.r = 1.2
		"bird_table":
			_post(x, 0.0, 0.0, -0.3, 1.5, 0.1, WOOD_D, true)
			x.cube(-0.5, 0.5, 1.5, 1.56, -0.5, 0.5, WOOD, true)
			for k in 4:
				var a = k * PI * 0.5
				x.box(Vector3(1.0, 0.06, 0.04), Vector3(cos(a) * 0.5, 1.59, sin(a) * 0.5), WOOD_D, Vector3(0, -rad_to_deg(a) + 90.0, 0))
			for k in 8:
				x.cube(-0.3 + (k % 4) * 0.2, -0.27 + (k % 4) * 0.2, 1.56, 1.575, -0.3 + (k / 4) * 0.5, -0.27 + (k / 4) * 0.5, Color("#e8d39a"))
			var bd = _an(c, "birds", Vector3(0, 1.56, 0), "bob", {"speed": 5.0, "amp": 0.015, "hidden": true})
			for k in 3:
				var a = k * 2.1
				var q = Vector3(cos(a) * 0.38, 0, sin(a) * 0.38)
				bd[1].cube(q.x - 0.04, q.x + 0.04, 0.0, 0.08, q.z - 0.06, q.z + 0.06, [Color("#8e6e53"), RED, Color("#5d6d7e")][k])
				bd[1].cube(q.x - 0.03, q.x + 0.03, 0.07, 0.13, q.z + 0.02, q.z + 0.08, [Color("#8e6e53"), RED, Color("#5d6d7e")][k])
			bd[2].finish()
			t.type = "land"
			t["hold"] = 6.0
			t.pos = Vector3(0, 1.72, 0)
			t.r = 0.5
			t["show_found"] = [bd[0].name]
			t["spin_found"] = [bd[0].name]
		"rain_frogs":
			x.cube(-1.5, 1.5, -0.3, 0.06, -1.1, 1.1, Color("#6b6f72"), true)
			x.cube(-1.3, 1.3, 0.06, 0.07, -0.9, 0.9, Color(WATER, 1.0).darkened(0.25))
			for k in 3:
				x.cube(-0.9 + k * 0.8 - 0.2, -0.9 + k * 0.8 + 0.2, 0.07, 0.085, -0.3 + (k % 2) * 0.5 - 0.2, -0.3 + (k % 2) * 0.5 + 0.2, GREEN)
			var fr = _an(c, "frogs", Vector3(0, 0.085, 0), "bob", {"speed": 6.0, "amp": 0.03})
			for k in 5:
				var q = Vector3(-0.9 + k * 0.45, 0, -0.3 + (k % 2) * 0.5)
				fr[1].cube(q.x - 0.07, q.x + 0.07, 0.0, 0.08, q.z - 0.08, q.z + 0.08, Color("#58a03a"))
				fr[1].cube(q.x - 0.06, q.x - 0.02, 0.08, 0.12, q.z + 0.03, q.z + 0.07, Color("#58a03a"))
				fr[1].cube(q.x + 0.02, q.x + 0.06, 0.08, 0.12, q.z + 0.03, q.z + 0.07, Color("#58a03a"))
				fr[1].cube(q.x - 0.05, q.x + 0.05, 0.01, 0.05, q.z + 0.08, q.z + 0.1, Color("#f7dc6f"))
			fr[1].cube(1.0, 1.02, 0.0, 0.3, 0.0, 0.02, DARK)
			fr[2].finish()
			t.pos = Vector3(0, 0.5, 0)
			t.r = 1.1
			t["cond_node"] = [fr[0].name]
			t["anim"] = fr[0].name
			t["anim_when"] = "near"
		"fireflies":
			x.cube(-0.3, 0.3, 0.0, 0.5, -0.3, 0.3, WOOD, true)
			x.cube(-0.1, 0.1, 0.5, 0.78, -0.1, 0.1, Color("#d6eaf8"))
			x.cube(-0.11, 0.11, 0.78, 0.81, -0.11, 0.11, GOLD)
			var ff = _an(c, "flies", Vector3(0, 1.3, 0), "spin", {"speed": 0.5})
			for k in 14:
				var q = Vector3(r.randf_range(-1.2, 1.2), r.randf_range(-0.6, 0.9), r.randf_range(-1.2, 1.2))
				ff[1].glow(q.x - 0.02, q.x + 0.02, q.y - 0.02, q.y + 0.02, q.z - 0.02, q.z + 0.02, Color("#e6ff7a"))
			ff[2].finish()
			_lab(x, "lid is OFF on purpose", Vector3(0, 0.3, 0.31), 0.002, Color(0.1, 0.1, 0.1))
			t.pos = Vector3(0, 1.2, 0)
			t.r = 1.1
			t["cond_node"] = [ff[0].name]
			t["anim"] = ff[0].name
			t["anim_when"] = "near"
		"x_marks":
			var xm = _an(c, "x", Vector3(0, 0.03, 0), "still")
			xm[1].box(Vector3(1.6, 0.02, 0.26), Vector3.ZERO, RED, Vector3(0, 45, 0))
			xm[1].box(Vector3(1.6, 0.02, 0.26), Vector3.ZERO, RED, Vector3(0, -45, 0))
			xm[1].cube(0.9, 1.0, 0.0, 0.7, -0.05, 0.05, WOOD_D)
			xm[1].cube(0.8, 1.1, 0.7, 0.75, -0.02, 0.02, STEEL)
			xm[2].finish()
			var ch = _an(c, "chest", Vector3(0, 0.03, 0), "still", {"hidden": true})
			ch[1].cube(-0.35, 0.35, 0.0, 0.35, -0.22, 0.22, WOOD_D)
			ch[1].box(Vector3(0.7, 0.06, 0.44), Vector3(0, 0.52, -0.26), GOLD, Vector3(-60, 0, 0))
			ch[1].glow(-0.28, 0.28, 0.35, 0.42, -0.16, 0.16, Color("#ffd86b"))
			ch[2].finish()
			t.type = "land"
			t["hold"] = 3.0
			t.pos = Vector3(0, 0.2, 0)
			t.r = 0.8
			t["cond_node"] = [xm[0].name]
			t["hide_found"] = [xm[0].name]
			t["show_found"] = [ch[0].name]
		"gnome_door":
			_tree(x, 3.0, 2.0)
			x.cube(-0.16, 0.16, 0.0, 0.42, 0.21, 0.24, RED)
			x.cube(-0.19, 0.19, 0.42, 0.46, 0.21, 0.25, WOOD_D)
			x.glow(0.09, 0.12, 0.2, 0.23, 0.24, 0.245, GOLD)
			x.cube(-0.3, 0.3, 0.0, 0.02, 0.24, 0.6, CONC)
			var hm = _an(c, "home", Vector3(0, 0, 0.5), "still", {"hidden": true})
			for k in 8:
				var a = (k - 3.5) * 0.36
				RK.gnome(hm[1], Vector3(sin(a) * 0.9, 0, cos(a) * 0.45), a, Color(GNOME_COATS[k]), 1.3)
			hm[1].glow(-0.12, 0.12, 0.05, 0.38, -0.262, -0.258, Color("#ffd86b"))
			hm[2].finish()
			_lab(x, "G. NOME & CO.", Vector3(0, 0.56, 0.22), 0.0018, Color(0.95, 0.9, 0.7), 0.0, 7.0)
			t.pos = Vector3(0, 0.5, 0.9)
			t.r = 0.8
			t["cond_node"] = [hm[0].name]
		"bigfoot_prints":
			var fp = _an(c, "prints", Vector3.ZERO, "still")
			for k in 7:
				var q = Vector3((k % 2) * 0.6 - 0.3, 0.02, -2.1 + k * 0.7)
				fp[1].cube(q.x - 0.14, q.x + 0.14, 0.0, 0.03, q.z - 0.26, q.z + 0.2, Color("#3d3024"))
				for j in 5:
					fp[1].cube(q.x - 0.14 + j * 0.06, q.x - 0.1 + j * 0.06, 0.0, 0.03, q.z + 0.22, q.z + 0.28, Color("#3d3024"))
			fp[1].cube(-0.5, -0.1, 0.0, 0.06, 2.6, 2.9, Color("#8e6e53"))
			fp[2].finish()
			t.pos = Vector3(0, 0.5, 0)
			t.r = 1.2
			t["cond_node"] = [fp[0].name]
		"bigfoot_camp":
			var cp = _an(c, "camp", Vector3.ZERO, "still")
			var ax = cp[1]
			_chair(ax.at(Transform3D(Basis().scaled(Vector3.ONE * 1.5), Vector3.ZERO)), 0.0, 0.0, 0.3, Color("#3f5f3a"))
			ax.cube(0.8, 1.3, 0.0, 0.4, -0.2, 0.2, BLUE)
			ax.cube(0.8, 1.3, 0.4, 0.45, -0.2, 0.2, WHITE)
			for sx in [-0.2, 0.3]:
				ax.cube(sx - 0.14, sx + 0.14, 0.0, 0.14, 0.9, 1.5, PINK)
				ax.cube(sx - 0.1, sx + 0.1, 0.14, 0.2, 1.3, 1.46, WHITE)
			ax.cube(-1.2, -0.8, 0.0, 0.5, 0.2, 0.6, WOOD)
			ax.cube(-1.15, -0.85, 0.5, 0.52, 0.25, 0.55, WHITE)
			ax.glow(-1.02, -0.98, 0.52, 0.72, 0.38, 0.42, Color("#ffb347"))
			cp[2].finish()
			_lab(ax, "'BLURRY ON PURPOSE'\na memoir", Vector3(-1.0, 0.56, 0.4), 0.0016, Color(0.1, 0.1, 0.1), 0.0, 7.0)
			t.pos = Vector3(0, 0.9, 0.4)
			t.r = 1.2
			t["cond_node"] = [cp[0].name]
		# --- Front yards and the street ---------------------------------------------------
		"hammer_time_sign":
			_post(x, 0.0, 0.0, -0.3, 2.1, 0.07, STEEL, true)
			x.box(Vector3(0.7, 0.7, 0.03), Vector3(0, 2.3, 0.02), RED, Vector3(0, 0, 22.5))
			x.box(Vector3(0.7, 0.7, 0.03), Vector3(0, 2.3, 0.02), RED, Vector3(0, 0, 67.5))
			_lab(x, "STOP", Vector3(0, 2.36, 0.04), 0.007, Color(1, 1, 1), 0.0, 30.0)
			x.cube(-0.3, 0.3, 2.06, 2.2, 0.036, 0.04, WHITE)
			_lab(x, "HAMMER TIME", Vector3(0, 2.13, 0.045), 0.0022, Color(0.1, 0.1, 0.1))
			t.pos = Vector3(0, 2.2, 0.8)
			t.r = 1.0
		"sprinkler":
			x.cube(-0.1, 0.1, 0.0, 0.08, -0.1, 0.1, GREEN_D)
			x.cube(-0.01, 0.01, 0.0, 0.03, 0.1, 3.0, GREEN)
			var sp = _an(c, "spray", Vector3(0, 0.1, 0), "spin", {"speed": 5.0, "hidden": true})
			sp[1].cube(-0.25, 0.25, 0.0, 0.03, -0.02, 0.02, STEEL)
			for k in 12:
				var d2 = 0.4 + k * 0.16
				sp[1].glow(d2 - 0.03, d2 + 0.03, 0.2 + sin(k * 0.3) * 0.5, 0.26 + sin(k * 0.3) * 0.5, -0.03, 0.03, Color("#cfefff"))
				sp[1].glow(-d2 - 0.03, -d2 + 0.03, 0.2 + sin(k * 0.3) * 0.5, 0.26 + sin(k * 0.3) * 0.5, -0.03, 0.03, Color("#cfefff"))
			sp[2].finish()
			var idle = _an(c, "arm", Vector3(0, 0.1, 0), "still")
			idle[1].cube(-0.25, 0.25, 0.0, 0.03, -0.02, 0.02, STEEL)
			idle[2].finish()
			t.type = "bump"
			t["speed"] = 0.5
			t.pos = Vector3(0, 0.3, 0)
			t.r = 0.5
			t["show_found"] = [sp[0].name]
			t["spin_found"] = [sp[0].name]
			t["hide_found"] = [idle[0].name]
			t["kick_up"] = 2.5
		"xmas_switch":
			_post(x, 0.0, 0.0, -0.3, 1.3, 0.1, WOOD_D, true)
			x.cube(-0.2, 0.2, 0.9, 1.4, 0.05, 0.2, STEEL, true)
			x.cube(-0.04, 0.04, 1.05, 1.3, 0.2, 0.26, RED)
			_lab(x, "DO NOT FLIP\n(until December)", Vector3(0, 1.55, 0.06), 0.0026, Color(0.75, 0.1, 0.1))
			var li = _an(c, "lights", Vector3.ZERO, "pulse", {"speed": 1.6, "hidden": true})
			var cols = [Color("#ff3b30"), Color("#34c759"), Color("#ffd60a"), Color("#0a84ff"), Color("#ff9f0a")]
			for k in 40:
				var a = k * TAU / 40.0
				li[1].glow(cos(a) * 2.2 - 0.04, cos(a) * 2.2 + 0.04, 0.3 + absf(sin(a * 4.0)) * 0.5, 0.38 + absf(sin(a * 4.0)) * 0.5, sin(a) * 1.6 - 0.04, sin(a) * 1.6 + 0.04, cols[k % 5])
			# A light-up reindeer, slightly melted.
			li[1].glow(1.2, 1.9, 0.6, 0.95, -0.12, 0.12, Color("#fff3b0"))
			li[1].glow(1.8, 2.0, 0.9, 1.3, -0.08, 0.08, Color("#fff3b0"))
			li[1].glow(1.9, 2.2, 1.2, 1.4, -0.08, 0.08, Color("#fff3b0"))
			li[1].glow(2.2, 2.27, 1.26, 1.33, -0.04, 0.04, Color("#ff3b30"))
			for sx in [1.28, 1.82]:
				li[1].glow(sx - 0.04, sx + 0.04, 0.0, 0.6, -0.04, 0.04, Color("#fff3b0"))
			li[2].finish()
			t.type = "bump"
			t["speed"] = 0.4
			t.pos = Vector3(0, 1.2, 0.3)
			t.r = 0.45
			t["show_found"] = [li[0].name]
			t["spin_found"] = [li[0].name]
			t["hint_r"] = 3.0
		"honey_stand":
			x.cube(-0.7, 0.7, 0.7, 0.76, -0.3, 0.3, WOOD, true)
			for sx in [-0.62, 0.62]:
				for sz in [-0.24, 0.24]:
					_post(x, sx, sz, -0.2, 0.7, 0.07, WOOD_D)
			x.cube(-0.75, 0.75, 1.6, 1.66, -0.4, 0.4, YELLOW, true)
			for sx in [-0.66, 0.66]:
				_post(x, sx, -0.26, 0.76, 1.6, 0.05, WOOD_D)
			for k in 6:
				var px = -0.5 + k * 0.2
				x.cube(px - 0.06, px + 0.06, 0.76, 0.92, -0.1, 0.02, Color("#e0a020"))
				x.cube(px - 0.065, px + 0.065, 0.92, 0.95, -0.105, 0.025, GOLD)
			x.cube(0.35, 0.6, 0.76, 0.9, 0.08, 0.26, DARK)
			x.cube(0.44, 0.52, 0.9, 0.905, 0.12, 0.22, Color("#555"))
			_lab(x, "HONEY $5", Vector3(0, 1.4, 0.3), 0.005, Color(0.3, 0.2, 0.05))
			_lab(x, "take change if you must.\nthe bees are watching.", Vector3(0, 1.15, 0.3), 0.002, Color(0.3, 0.2, 0.05))
			var bee = _an(c, "bee", Vector3(0, 1.1, 0), "orbit", {"rx": 0.5, "rz": 0.3, "speed": 4.0})
			bee[1].glow(-0.02, 0.02, -0.02, 0.02, -0.03, 0.03, Color("#f7dc6f"))
			bee[1].cube(-0.021, 0.021, -0.021, 0.021, -0.008, 0.008, DARK)
			bee[2].finish()
			t.pos = Vector3(0, 1.1, 0.6)
			t.r = 1.0
			t["anim"] = bee[0].name
			t["anim_when"] = "near"
		"trout_mailbox":
			_post(x, 0.0, 0.0, -0.3, 1.1, 0.1, WOOD_D, true)
			var tr = Color("#7d9a6a")
			x.cube(-0.16, 0.16, 1.1, 1.42, -0.5, 0.45, tr, true)
			x.cube(-0.12, 0.12, 1.14, 1.38, 0.45, 0.7, tr)
			x.cube(-0.1, 0.1, 1.18, 1.3, 0.7, 0.78, Color("#f0c9a0"))
			x.cube(-0.02, 0.02, 1.0, 1.52, -0.8, -0.5, tr)
			x.cube(-0.02, 0.02, 1.42, 1.56, -0.2, 0.2, tr)
			x.cube(-0.165, 0.165, 1.2, 1.3, -0.4, 0.4, PINK)
			x.glow(0.16, 0.165, 1.3, 1.36, 0.5, 0.56, WHITE)
			x.glow(-0.165, -0.16, 1.3, 1.36, 0.5, 0.56, WHITE)
			x.cube(0.16, 0.2, 1.3, 1.5, -0.1, -0.06, RED)
			_lab(x, "THE BASS FAMILY", Vector3(0.17, 1.26, 0.0), 0.002, Color(1, 1, 1), 90.0)
			t.pos = Vector3(0.5, 1.3, 0.2)
			t.r = 1.0
		"lemonade":
			x.cube(-0.8, 0.8, 0.0, 0.8, -0.3, 0.3, YELLOW, true)
			x.cube(-0.85, 0.85, 0.8, 0.85, -0.35, 0.35, WOOD, true)
			for sx in [-0.78, 0.78]:
				_post(x, sx, -0.25, 0.85, 1.9, 0.05, WOOD_D)
			x.cube(-0.9, 0.9, 1.7, 2.05, -0.3, -0.26, WHITE, true)
			_lab(x, "LEMONADE 25c", Vector3(0, 1.88, -0.25), 0.005, Color(0.8, 0.5, 0.05))
			_lab(x, "BACK IN 5 MIN\n(2019)", Vector3(0, 0.45, 0.31), 0.003, Color(0.2, 0.2, 0.2))
			x.cube(-0.55, -0.3, 0.85, 1.15, -0.1, 0.1, Color("#f9e79f"))
			for k in 3:
				x.cube(0.1 + k * 0.18, 0.2 + k * 0.18, 0.85, 0.97, -0.05, 0.05, WHITE)
			x.cube(0.5, 0.7, 0.85, 0.95, 0.12, 0.28, STEEL)
			t.type = "land"
			t["hold"] = 1.5
			t.pos = Vector3(-0.05, 1.0, 0.0)
			t.r = 0.6
		"flamingo_arrow":
			# Forty flamingos in an arrow. It points at something.
			for k in 22:
				_flamingo(x, 0.0, -2.0 + k * 0.17, 0.0)
			for k in 9:
				_flamingo(x, -0.2 - k * 0.14, 1.75 - k * 0.14, 0.4)
				_flamingo(x, 0.2 + k * 0.14, 1.75 - k * 0.14, -0.4)
			t.pos = Vector3(0, 0.9, 0)
			t.r = 1.6
		"flamingo_2":
			var fa = _an(c, "flock", Vector3.ZERO, "still")
			for k in 12:
				_flamingo(fa[1], cos(k * TAU / 12.0) * 1.1, sin(k * TAU / 12.0) * 1.1, -k * TAU / 12.0 + PI * 0.5)
			_flamingo(fa[1].at(Transform3D(Basis(Vector3.RIGHT, -0.7), Vector3(0, 0.2, 0))), 0.0, 0.0, 0.0)
			fa[2].finish()
			t.pos = Vector3(0, 0.9, 0)
			t.r = 1.4
			t["cond_node"] = [fa[0].name]
		"bigfoot_xing":
			_post(x, 0.0, 0.0, -0.3, 2.0, 0.07, STEEL, true)
			x.box(Vector3(0.75, 0.75, 0.03), Vector3(0, 2.2, 0.02), YELLOW, Vector3(0, 0, 45))
			x.cube(-0.08, 0.08, 2.0, 2.36, 0.04, 0.045, DARK)
			x.cube(-0.06, 0.06, 2.36, 2.48, 0.04, 0.045, DARK)
			x.box(Vector3(0.05, 0.26, 0.005), Vector3(-0.13, 2.2, 0.043), DARK, Vector3(0, 0, -30))
			x.box(Vector3(0.05, 0.26, 0.005), Vector3(0.13, 2.2, 0.043), DARK, Vector3(0, 0, 30))
			x.box(Vector3(0.06, 0.2, 0.005), Vector3(-0.06, 1.94, 0.043), DARK, Vector3(0, 0, 20))
			x.box(Vector3(0.06, 0.2, 0.005), Vector3(0.07, 1.94, 0.043), DARK, Vector3(0, 0, -25))
			x.cube(-0.3, 0.3, 1.5, 1.7, 0.035, 0.04, YELLOW)
			_lab(x, "XING", Vector3(0, 1.6, 0.045), 0.004, Color(0.1, 0.1, 0.1))
			t.pos = Vector3(0, 2.0, 0.8)
			t.r = 1.0
		"phone_booth":
			x.cube(-0.5, 0.5, -0.2, 0.06, -0.5, 0.5, CONC, true)
			for sx in [-0.46, 0.46]:
				for sz in [-0.46, 0.46]:
					_post(x, sx, sz, 0.06, 2.3, 0.08, RED, true)
			x.cube(-0.5, 0.5, 2.3, 2.5, -0.5, 0.5, RED, true)
			x.wall_x(-0.46, -0.42, 0.42, 0.06, 2.3, 0.04, [], Color("#b03a2e"), true)
			x.cube(-0.5, -0.46, 0.06, 1.0, -0.42, 0.42, Color("#b03a2e"), true)
			x.cube(0.46, 0.5, 0.06, 1.0, -0.42, 0.42, Color("#b03a2e"), true)
			x.cube(-0.2, 0.2, 1.1, 1.6, -0.44, -0.3, DARK)
			x.cube(0.06, 0.14, 1.2, 1.5, -0.3, -0.24, DARK)
			var rg = _an(c, "ring", Vector3(0.1, 1.35, -0.27), "shake", {"speed": 2.0, "amp": 0.3})
			rg[1].glow(-0.03, 0.03, -0.03, 0.03, 0.0, 0.02, Color("#ffd60a"))
			rg[2].finish()
			_lab(x, "TELEPHONE", Vector3(0, 2.4, 0.51), 0.004, Color(1, 1, 1))
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = Vector3(0, 1.3, 0.05)
			t.r = 0.45
			t["hint_r"] = 3.5
			t["anim"] = rg[0].name
			t["anim_when"] = "near"
		"little_library":
			_post(x, 0.0, 0.0, -0.3, 1.1, 0.1, WHITE, true)
			x.cube(-0.3, 0.3, 1.1, 1.14, -0.22, 0.22, WOOD)
			x.cube(-0.3, 0.3, 1.14, 1.6, -0.22, -0.18, BLUE)
			x.cube(-0.3, -0.26, 1.14, 1.6, -0.18, 0.2, BLUE)
			x.cube(0.26, 0.3, 1.14, 1.6, -0.18, 0.2, BLUE)
			x.gable_x(-0.3, 0.3, 0.0, 0.24, 1.6, 1.8, 0.05, 0.05, 0.03, Color("#7b3a30"), true)
			x.box(Vector3(0.06, 0.34, 0.24), Vector3(0.0, 1.31, 0.0), RED, Vector3(0, 0, -8))
			_lab(x, "DRONE REPAIR\nFOR DUMMIES", Vector3(0.0, 1.32, 0.125), 0.0011, Color(1, 1, 0.9), 0.0, 5.0)
			_lab(x, "TAKE A BOOK\n(there is one book)", Vector3(0, 1.9, 0.02), 0.002, Color(0.15, 0.15, 0.3))
			t.pos = Vector3(0, 1.4, 0.6)
			t.r = 0.8
		"tv_couch":
			x.cube(-1.0, 1.0, 0.0, 0.42, -0.4, 0.4, Color("#8a5a3a"), true)
			x.cube(-1.0, 1.0, 0.42, 0.9, -0.4, -0.2, Color("#8a5a3a"), true)
			for sx in [-1.0, 0.82]:
				x.cube(sx, sx + 0.18, 0.42, 0.62, -0.2, 0.4, Color("#7a4e32"))
			x.cube(-0.5, 0.5, 0.0, 0.5, 1.6, 2.0, WOOD_D, true)
			x.cube(-0.4, 0.4, 0.5, 1.1, 1.65, 1.95, DARK, true)
			x.glow(-0.34, 0.34, 0.56, 1.04, 1.64, 1.65, Color("#8fb6d9"))
			x.box(Vector3(0.012, 0.4, 0.012), Vector3(-0.12, 1.3, 1.8), STEEL, Vector3(0, 0, 25))
			x.box(Vector3(0.012, 0.4, 0.012), Vector3(0.12, 1.3, 1.8), STEEL, Vector3(0, 0, -25))
			x.cube(-1.3, -1.1, 0.0, 0.6, 0.2, 0.25, WHITE)
			_lab(x, "FREE\n(TV works. sort of.)", Vector3(-1.2, 0.4, 0.26), 0.002, Color(0.1, 0.1, 0.1))
			t.type = "land"
			t["hold"] = 3.0
			t.pos = Vector3(0, 0.6, 0.05)
			t.r = 0.7
		"puddle_regatta":
			var pd = _an(c, "puddle", Vector3(0, 0.02, 0), "still")
			pd[1].cube(-1.2, 1.2, 0.0, 0.015, -0.7, 0.7, Color(WATER, 1.0).darkened(0.15))
			pd[1].cube(-0.8, 1.5, 0.0, 0.014, -0.3, 0.9, Color(WATER, 1.0).darkened(0.15))
			pd[2].finish()
			var bt = _an(c, "boats", Vector3(0, 0.04, 0.1), "orbit", {"rx": 0.8, "rz": 0.4, "speed": 0.7})
			for k in 3:
				bt[1].cube(-0.06, 0.06, 0.0, 0.04, -0.3 + k * 0.3 - 0.1, -0.3 + k * 0.3 + 0.1, [RED, WHITE, YELLOW][k])
				bt[1].cube(-0.004, 0.004, 0.04, 0.2, -0.3 + k * 0.3 - 0.004, -0.3 + k * 0.3 + 0.004, WOOD_D)
				bt[1].cube(-0.004, 0.004, 0.08, 0.2, -0.3 + k * 0.3, -0.3 + k * 0.3 + 0.09, WHITE)
			bt[2].finish()
			t.pos = Vector3(0, 0.45, 0)
			t.r = 1.0
			t["cond_node"] = [pd[0].name, bt[0].name]
			t["anim"] = bt[0].name
			t["anim_when"] = "near"
		"cat_lady_porch":
			x.cube(-1.2, 1.2, 0.0, 0.12, -0.5, 0.5, WOOD, true)
			var rk = x.at(Transform3D(Basis(Vector3.UP, 0.3), Vector3(-0.6, 0.12, 0)))
			_chair(rk, 0.0, 0.0, 0.0, Color("#8a5a3a"))
			for k in 6:
				x.cube(-0.1 + k * 0.22 - 0.07, -0.1 + k * 0.22 + 0.07, 0.12, 0.17, 0.25, 0.39, [RED, BLUE, YELLOW, GREEN, PINK, WHITE][k])
			var cs = _an(c, "cats", Vector3(0, 0.12, 0), "still", {"hidden": true})
			var k2 = 0
			for cid in CAT_COLS:
				RK.cat(cs[1], Vector3(-0.1 + k2 * 0.22, 0, 0.05), 0.0, Color(CAT_COLS[cid]))
				k2 += 1
			cs[2].finish()
			_lab(x, "DINNER IS AT SIX", Vector3(0.5, 0.75, -0.5), 0.003, Color(0.2, 0.15, 0.1))
			t.pos = Vector3(0.4, 0.7, 0.5)
			t.r = 1.0
			t["cond_node"] = [cs[0].name]
		# --- Trees ------------------------------------------------------------------------
		"kite_tree":
			x.box(Vector3(0.9, 0.9, 0.03), Vector3(0, 0.3, 0), RED, Vector3(35, 20, 45))
			x.box(Vector3(1.25, 0.03, 0.035), Vector3(0, 0.3, 0), WOOD, Vector3(35, 20, 0))
			x.box(Vector3(0.03, 1.25, 0.035), Vector3(0, 0.3, 0), WOOD, Vector3(35, 20, 0))
			for k in 5:
				x.box(Vector3(0.16, 0.08, 0.01), Vector3(0.3 + k * 0.22, -0.2 - k * 0.2, 0.3 + k * 0.1), [YELLOW, BLUE, PINK, GREEN, ORANGE][k], Vector3(0, k * 40, 30))
			t.pos = Vector3(0, 0.7, 0)
			t.r = 1.1
		"drone_tree":
			x.box(Vector3(0.3, 0.06, 0.3), Vector3(0, 0.1, 0), DARK, Vector3(25, 30, 160))
			for k in 4:
				var a = k * PI * 0.5 + 0.5
				x.box(Vector3(0.13, 0.02, 0.13), Vector3(cos(a) * 0.17, 0.1 + sin(a) * 0.05, sin(a) * 0.17), ORANGE, Vector3(25, 30, 160))
			var bl = _an(c, "led", Vector3(0, 0.16, 0), "pulse", {"speed": 3.0})
			bl[1].glow(-0.03, 0.03, -0.03, 0.03, -0.03, 0.03, Color("#ff3b30"))
			bl[2].finish()
			x.cube(-0.2, 0.2, -0.3, -0.26, -0.02, 0.02, WHITE)
			_lab(x, "IF FOUND: keep it. I quit.", Vector3(0, -0.28, 0.025), 0.0013, Color(0.1, 0.1, 0.1), 0.0, 6.0)
			t.pos = Vector3(0, 0.5, 0)
			t.r = 1.0
			t["anim"] = bl[0].name
			t["anim_when"] = "near"
		"tree_owls":
			var ow = _an(c, "owls", Vector3.ZERO, "still")
			ow[1].cube(-0.8, 0.8, 0.0, 0.08, -0.06, 0.06, Color("#5a4632"))
			for k in 4:
				var px = -0.6 + k * 0.4
				var sc = 1.0 if k != 2 else 0.6
				ow[1].cube(px - 0.1 * sc, px + 0.1 * sc, 0.08, 0.08 + 0.3 * sc, -0.08 * sc, 0.08 * sc, Color("#8e6e53"))
				ow[1].glow(px - 0.07 * sc, px - 0.02 * sc, 0.08 + 0.2 * sc, 0.08 + 0.26 * sc, 0.08 * sc, 0.08 * sc + 0.006, Color("#ffd60a"))
				ow[1].glow(px + 0.02 * sc, px + 0.07 * sc, 0.08 + 0.2 * sc, 0.08 + 0.26 * sc, 0.08 * sc, 0.08 * sc + 0.006, Color("#ffd60a"))
			ow[2].finish()
			t.pos = Vector3(0, 0.6, 0.3)
			t.r = 1.1
			t["cond_node"] = [ow[0].name]
		# --- The school, the church, the ball park, the fire station ----------------------
		"spring_duck":
			x.cube(-0.25, 0.25, -0.2, 0.05, -0.25, 0.25, CONC, true)
			var sd = _an(c, "duck", Vector3(0, 0.05, 0), "shake", {"speed": 1.2, "amp": 0.3})
			for k in 5:
				sd[1].cube(-0.06 + (k % 2) * 0.03, 0.06 - (k % 2) * 0.03, k * 0.08, k * 0.08 + 0.05, -0.06, 0.06, STEEL)
			RK.duck(sd[1], Vector3(0, 0.42, -0.1), 0.0, 5.0)
			sd[1].cube(-0.3, 0.3, 0.72, 0.76, 0.02, 0.06, RED)
			sd[2].finish()
			t.type = "bump"
			t.pos = Vector3(0, 0.75, 0)
			t.r = 0.55
			t["anim"] = sd[0].name
			t["anim_when"] = "bump"
		"field_goal":
			_post(x, 0.0, 0.0, -0.4, 2.4, 0.16, YELLOW, true)
			x.cube(-1.6, 1.6, 2.4, 2.52, -0.06, 0.06, YELLOW, true)
			for sx in [-1.6, 1.6]:
				_post(x, sx, 0.0, 2.52, 5.4, 0.1, YELLOW, true)
				x.cube(sx - 0.1, sx + 0.1, 5.2, 5.4, 0.05, 0.2, ORANGE)
			x.box(Vector3(0.28, 0.17, 0.17), Vector3(0, 0.12, 6.0), Color("#7b4a2a"), Vector3(0, 0, 30))
			x.cube(-0.04, 0.04, 0.0, 0.06, 5.9, 6.1, ORANGE)
			_lab(x, "BULLDOGS 0 - VISITORS 0\n(it is always 0 - 0)", Vector3(0, 2.0, 0.09), 0.003, Color(0.1, 0.1, 0.1))
			t.type = "gates"
			t["pts"] = [Vector3(0, 3.8, 0)]
			t["pr"] = 1.3
			t["speed"] = 6.0
			t.pos = Vector3(0, 3.8, 0)
			t.r = 5.0
		"flagpole_top":
			x.glow(-0.09, 0.09, 0.0, 0.18, -0.09, 0.09, GOLD)
			t.type = "hover"
			t["hold"] = 3.0
			t.pos = Vector3(0, 0.55, 0)
			t.r = 0.6
			t["hint_r"] = 4.0
		"church_bell":
			var cl = _an(c, "clapper", Vector3(0, 0.7, 0), "swing", {"speed": 1.6, "amp": 0.5, "axis": Vector3.BACK})
			cl[1].cube(-0.03, 0.03, -0.75, 0.0, -0.03, 0.03, Color("#b88a2a"))
			cl[1].cube(-0.09, 0.09, -0.9, -0.75, -0.09, 0.09, Color("#b88a2a"))
			cl[2].finish()
			t.type = "bump"
			t["speed"] = 0.8
			t.pos = Vector3(0, 0.0, 0)
			t.r = 0.85
			t["anim"] = cl[0].name
			t["anim_when"] = "bump"
			t["repeat"] = true
		"mound_strike":
			t.type = "land"
			t["hold"] = 2.0
			t.pos = Vector3(0, 0.25, 0)
			t.r = 0.8
			x.cube(-0.06, 0.06, 0.13, 0.26, 0.5, 0.62, WHITE)
			x.cube(-0.062, 0.062, 0.18, 0.2, 0.498, 0.622, RED)
		"run_bases":
			# (Frame: home plate; the bases are the ball park's own.)
			var b = 18.29 * 0.7071
			t.type = "seq"
			t["pts"] = [Vector3(-b, 0.5, b), Vector3(0, 0.5, 2.0 * b), Vector3(b, 0.5, b), Vector3(0, 0.5, 0)]
			t["pr"] = 1.3
			t["time"] = 12.0
			t["strict"] = false
			t.pos = Vector3(0, 0.5, 0)
			t.r = 3.0
			t["hint_r"] = 4.0
			t["reach"] = 40.0
		"hydrant_school":
			var pts = []
			var order = [2, 0, 3, 1]
			for k in 4:
				var px = -1.5 + k * 1.0
				var col = [RED, YELLOW, BLUE, GREEN][k]
				x.cube(px - 0.12, px + 0.12, 0.0, 0.55, -0.12, 0.12, col, true)
				x.cube(px - 0.09, px + 0.09, 0.55, 0.68, -0.09, 0.09, col)
				x.cube(px - 0.2, px + 0.2, 0.3, 0.42, -0.06, 0.06, col)
				_lab(x, str(order.find(k) + 1), Vector3(px, 0.2, 0.125), 0.004, Color(1, 1, 1))
			for k in 4:
				pts.append(Vector3(-1.5 + order[k] * 1.0, 0.95, 0.0))
			_sign(x.at(Transform3D(Basis(), Vector3(2.4, 0, 0))), "HYDRANT SCHOOL\ntap them in order", 1.2, 1.0, 0.5, WHITE, Color(0.6, 0.1, 0.1), 0.0024)
			t.type = "seq"
			t["pts"] = pts
			t["pr"] = 0.38
			t["time"] = 15.0
			t["strict"] = true
			t.pos = Vector3(0, 0.9, 0)
			t.r = 2.6
		"crop_circle":
			var cc = _an(c, "ring", Vector3(0, 0.04, 0), "pulse", {"speed": 0.6})
			for k in 24:
				var a = k * TAU / 24.0
				cc[1].glow(cos(a) * 3.0 - 0.2, cos(a) * 3.0 + 0.2, 0.0, 0.02, sin(a) * 3.0 - 0.2, sin(a) * 3.0 + 0.2, Color("#9dff8a").darkened(0.3))
			for k in 6:
				var a = k * TAU / 6.0
				cc[1].glow(cos(a) * 1.2 - 0.15, cos(a) * 1.2 + 0.15, 0.0, 0.02, sin(a) * 1.2 - 0.15, sin(a) * 1.2 + 0.15, Color("#9dff8a").darkened(0.2))
			cc[1].glow(-0.25, 0.25, 0.0, 0.02, -0.25, 0.25, Color("#d7ffcf"))
			cc[2].finish()
			t.type = "hover"
			t["hold"] = 3.0
			t.pos = Vector3(0, 1.6, 0)
			t.r = 1.4
			t["cond_node"] = [cc[0].name]
			t["anim"] = cc[0].name
			t["anim_when"] = "near"
		# --- The grabber claw ------------------------------------------------------------
		"pie_window":
			x.cube(-0.9, 0.9, 0.72, 0.78, 1.6, 2.4, WOOD, true)
			for sz in [1.3, 2.7]:
				x.cube(-0.9, 0.9, 0.42, 0.46, sz - 0.14, sz + 0.14, WOOD, true)
			for lx in [-0.75, 0.75]:
				x.cube(lx - 0.04, lx + 0.04, 0.0, 0.72, 1.4, 2.6, WOOD_D)
			# Grandma's kitchen window (a wall with a sill, and a curtain).
			x.wall_x(-3.0, -1.2, 1.2, -0.3, 2.4, 0.14, [[-0.5, 0.5, 1.3, 2.1]], Color("#e9d98f"), true)
			x.cube(-0.6, 0.6, 1.24, 1.3, -3.0, -2.7, WHITE, true)
			x.cube(-0.5, -0.3, 1.3, 2.1, -3.1, -3.08, Color("#d9534f"))
			x.cube(0.3, 0.5, 1.3, 2.1, -3.1, -3.08, Color("#d9534f"))
			_lab(x, "PIES GO ON THE SILL TO COOL.\nmy knees say YOU do it.", Vector3(0, 0.9, -2.92), 0.0022, Color(0.3, 0.15, 0.1))
			var pie = _an(c, "pie", Vector3(0, 0.78, 2.0), "still")
			pie[1].cube(-0.16, 0.16, 0.0, 0.05, -0.16, 0.16, Color("#c9ced2"))
			pie[1].cube(-0.14, 0.14, 0.05, 0.1, -0.14, 0.14, Color("#d9a441"))
			pie[1].cube(-0.03, 0.03, 0.1, 0.105, -0.1, 0.1, Color("#a0522d"))
			pie[1].cube(-0.1, 0.1, 0.1, 0.105, -0.03, 0.03, Color("#a0522d"))
			pie[2].finish()
			t.type = "grab"
			t["pts"] = [Vector3(0, 0.93, 2.0), Vector3(0, 1.45, -2.85)]
			t["pr"] = 0.7
			t["grab_node"] = pie[0].name
			t["grab_off"] = Vector3(0, -0.15, 0)
			t["mass"] = 0.3
			t["carry_text"] = "One apple pie, still hot. To the window sill, gently."
			t.pos = Vector3(0, 1.0, 2.0)
			t.r = 5.0
		"snowman_hat":
			x.cube(-0.5, 0.5, 0.0, 0.7, -0.03, 0.03, WHITE, true)
			x.cube(-0.38, 0.38, 0.7, 1.25, -0.03, 0.03, WHITE, true)
			x.cube(-0.26, 0.26, 1.25, 1.65, -0.03, 0.03, WHITE, true)
			for k in 3:
				x.cube(-0.04, 0.04, 0.8 + k * 0.15, 0.86 + k * 0.15, 0.03, 0.036, DARK)
			x.cube(-0.12, -0.07, 1.48, 1.53, 0.03, 0.036, DARK)
			x.cube(0.07, 0.12, 1.48, 1.53, 0.03, 0.036, DARK)
			x.cube(-0.03, 0.03, 1.38, 1.44, 0.03, 0.16, ORANGE)
			x.box(Vector3(0.5, 0.03, 0.03), Vector3(-0.6, 1.1, 0.0), WOOD_D, Vector3(0, 0, 25))
			x.box(Vector3(0.5, 0.03, 0.03), Vector3(0.6, 1.1, 0.0), WOOD_D, Vector3(0, 0, -25))
			x.box(Vector3(0.05, 0.9, 0.05), Vector3(0, 0.4, -0.3), WOOD_D, Vector3(35, 0, 0))
			_lab(x, "EST. JULY", Vector3(0, 0.35, 0.035), 0.003, Color(0.2, 0.3, 0.5))
			var hat = _an(c, "hat", Vector3(2.4, 0.02, 1.6), "still")
			hat[1].cube(-0.22, 0.22, 0.0, 0.03, -0.22, 0.22, DARK)
			hat[1].cube(-0.14, 0.14, 0.03, 0.28, -0.14, 0.14, DARK)
			hat[1].cube(-0.145, 0.145, 0.05, 0.1, -0.145, 0.145, RED)
			hat[2].finish()
			t.type = "grab"
			t["pts"] = [Vector3(2.4, 0.2, 1.6), Vector3(0, 1.75, 0)]
			t["pr"] = 0.6
			t["grab_node"] = hat[0].name
			t["grab_off"] = Vector3(0, -0.1, 0)
			t["carry_text"] = "A top hat! The plywood snowman over there is missing one."
			t.pos = Vector3(2.4, 0.4, 1.6)
			t.r = 4.0
		"cat_rescue":
			_tree(x, 2.6, 1.5)
			x.cube(2.1, 2.9, 0.0, 0.06, -0.3, 0.3, Color("#8a5a3a"))
			for k in 4:
				var a = k * PI * 0.5
				x.box(Vector3(0.7, 0.24, 0.04), Vector3(2.5 + cos(a) * 0.35, 0.16, sin(a) * 0.3), Color("#c9a24a"), Vector3(0, -rad_to_deg(a) + 90.0, 0))
			x.cube(2.2, 2.8, 0.06, 0.1, -0.22, 0.22, Color("#d9534f"))
			_lab(x, "PIP! COME DOWN! (please)", Vector3(2.5, 0.45, 0.32), 0.0022, Color(0.15, 0.15, 0.2))
			var kit = _an(c, "kitten", Vector3(0.3, 5.46, 0.2), "still")
			RK.cat(kit[1], Vector3.ZERO, 0.6, Color("#f4f4f0"))
			kit[2].finish()
			t.type = "grab"
			t["pts"] = [Vector3(0.3, 5.7, 0.2), Vector3(2.5, 0.35, 0)]
			t["pr"] = 0.7
			t["grab_node"] = kit[0].name
			t["grab_off"] = Vector3(0, -0.2, 0)
			t["mass"] = 0.4
			t["carry_text"] = "You have a kitten. The kitten has opinions. Basket, at the foot of the tree."
			t.pos = Vector3(0.3, 5.8, 0.2)
			t.r = 5.0
		"paper_route":
			x.cube(-0.4, 0.4, 0.0, 0.03, -1.5, -0.9, Color("#7b5a3a"))
			_lab(x.at(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.035, -1.2))), "WELCOME-ISH", Vector3.ZERO, 0.002, Color(1, 0.95, 0.8), 0.0, 7.0)
			x.cube(0.6, 0.9, 0.0, 0.3, -1.4, -1.1, Color("#b8643c"))
			x.cube(0.68, 0.82, 0.3, 0.7, -1.3, -1.2, GREEN)
			var np = _an(c, "paper", Vector3(0.2, 0.02, 3.0), "still")
			np[1].box(Vector3(0.34, 0.07, 0.12), Vector3(0, 0.04, 0), Color("#e8e4d8"), Vector3(0, 30, 0))
			np[1].box(Vector3(0.02, 0.075, 0.125), Vector3(0, 0.04, 0), RED, Vector3(0, 30, 0))
			np[2].finish()
			t.type = "grab"
			t["pts"] = [Vector3(0.2, 0.2, 3.0), Vector3(0, 0.25, -1.2)]
			t["pr"] = 0.8
			t["grab_node"] = np[0].name
			t["grab_off"] = Vector3(0, -0.12, 0)
			t["carry_text"] = "The Sutherlin Sun, thrown short again. Doormat is by the house."
			t.pos = Vector3(0.2, 0.4, 3.0)
			t.r = 4.5
		# --- The paintball launcher ------------------------------------------------------
		"paint_tower":
			# (The back of the "water_tower" tank.)
			var nodes = []
			for k in 3:
				var sp = _an(c, "p%d" % k, Vector3([-1.0, 0.9, 0.0][k], [10.6, 10.4, 9.2][k], -2.42), "still", {"hidden": true})
				sp[1].glow(-0.5, 0.5, -0.4, 0.4, -0.02, 0.0, [Color("#ff5fa2"), Color("#34c7ff"), Color("#ffd60a")][k])
				sp[1].glow(-0.7, -0.5, -0.1, 0.2, -0.02, 0.0, [Color("#ff5fa2"), Color("#34c7ff"), Color("#ffd60a")][k])
				sp[1].glow(0.1, 0.3, -0.7, -0.4, -0.02, 0.0, [Color("#ff5fa2"), Color("#34c7ff"), Color("#ffd60a")][k])
				sp[2].finish()
				nodes.append(sp[0].name)
			var sm = _an(c, "smile", Vector3(0, 10.0, -2.45), "still", {"hidden": true})
			sm[1].glow(-0.7, -0.4, 0.2, 0.6, -0.02, 0.0, DARK)
			sm[1].glow(0.4, 0.7, 0.2, 0.6, -0.02, 0.0, DARK)
			sm[1].glow(-0.8, 0.8, -0.6, -0.4, -0.02, 0.0, DARK)
			sm[1].glow(-1.0, -0.8, -0.4, -0.1, -0.02, 0.0, DARK)
			sm[1].glow(0.8, 1.0, -0.4, -0.1, -0.02, 0.0, DARK)
			sm[2].finish()
			t.type = "paint"
			t["pts"] = [Vector3(0, 10.0, -2.36)]
			t["box"] = Vector3(3.6, 3.4, 0.16)
			t["hits"] = 3
			t["paint_nodes"] = nodes
			t["show_found"] = [sm[0].name]
			t.pos = Vector3(0, 10.0, -4.5)
			t.r = 5.0
			t["hint_r"] = 9.0
		"paint_billboard":
			# (The back of the "billboard_cow".)
			x.cube(-3.5, 3.5, 3.3, 6.3, -0.13, -0.12, Color("#f4f1ea"))
			_lab(x, "YOUR AD HERE", Vector3(0, 5.9, -0.135), 0.008, Color(0.6, 0.6, 0.6), 180.0, 40.0)
			var nodes = []
			var parts = [[[-3.5, 3.5, 3.3, 4.2, Color("#6fbf4a")], [-3.5, -1.0, 4.2, 4.7, Color("#58a03a")]],
				[[1.6, 2.8, 4.9, 6.0, Color("#ffd60a")], [1.2, 3.2, 5.4, 5.5, Color("#ffd60a")]],
				[[-1.4, 0.2, 3.9, 4.8, Color("#fdfefe")], [-1.0, -0.5, 4.2, 4.6, Color("#1c1c1e")], [0.2, 0.8, 4.5, 5.1, Color("#fdfefe")], [-1.3, -1.15, 3.4, 3.9, Color("#fdfefe")], [-0.1, 0.05, 3.4, 3.9, Color("#fdfefe")]]]
			for k in 3:
				var sp = _an(c, "m%d" % k, Vector3(0, 0, -0.14 - k * 0.004), "still", {"hidden": true})
				for q in parts[k]:
					sp[1].glow(-q[1], -q[0], q[2], q[3], -0.004, 0.0, q[4])
				sp[2].finish()
				nodes.append(sp[0].name)
			t.type = "paint"
			t["pts"] = [Vector3(0, 4.8, -0.2)]
			t["box"] = Vector3(7.0, 3.0, 0.14)
			t["hits"] = 3
			t["paint_nodes"] = nodes
			t.pos = Vector3(0, 4.8, -2.5)
			t.r = 5.0
			t["hint_r"] = 9.0
		"paint_hydrants":
			# (The four practice hydrants of "hydrant_school".)
			var nodes = []
			var pts = []
			for k in 4:
				var px = -1.5 + k * 1.0
				var sp = _an(c, "h%d" % k, Vector3(px, 0, 0), "still", {"hidden": true})
				sp[1].glow(-0.13, 0.13, 0.1, 0.5, -0.13, 0.13, [Color("#ff5fa2"), Color("#7dff5a"), Color("#b36bff"), Color("#34c7ff")][k])
				sp[1].glow(-0.1, 0.1, 0.55, 0.7, -0.1, 0.1, Color("#ffd60a"))
				sp[2].finish()
				nodes.append(sp[0].name)
				pts.append(Vector3(px, 0.36, 0))
			t.type = "paint"
			t["pts"] = pts
			t["box"] = Vector3(0.44, 0.76, 0.44)
			t["paint_nodes"] = nodes
			t.pos = Vector3(0, 0.9, 1.5)
			t.r = 3.0
			t["hint_r"] = 6.0
		"paint_fence":
			var nodes = []
			var pts = []
			for k in 5:
				var px = -1.2 + k * 0.6
				x.cube(px - 0.26, px + 0.26, -0.2, 1.5, -0.04, 0.04, WHITE, true)
				x.box(Vector3(0.37, 0.37, 0.08), Vector3(px, 1.5, 0.0), WHITE, Vector3(0, 0, 45))
				var sp = _an(c, "b%d" % k, Vector3(px, 0, 0.045), "still", {"hidden": true})
				sp[1].glow(-0.25, 0.25, 0.0, 1.5, 0.0, 0.006, [Color("#ff3b30"), Color("#ff9f0a"), Color("#ffd60a"), Color("#34c759"), Color("#0a84ff")][k])
				sp[2].finish()
				nodes.append(sp[0].name)
				pts.append(Vector3(px, 0.75, 0.06))
			x.cube(-1.6, -1.3, 0.0, 0.3, 0.5, 0.8, STEEL)
			x.cube(-1.55, -1.35, 0.3, 0.32, 0.55, 0.75, WHITE)
			_sign(x.at(Transform3D(Basis(), Vector3(2.0, 0, 0.3))), "PAINT ME\n(any colour but white)", 0.9, 0.9, 0.4, WHITE, Color(0.15, 0.15, 0.15), 0.0024)
			t.type = "paint"
			t["pts"] = pts
			t["box"] = Vector3(0.5, 1.6, 0.12)
			t["paint_nodes"] = nodes
			t.pos = Vector3(0, 0.9, 1.5)
			t.r = 3.0
			t["hint_r"] = 6.0
		# --- The shock pulse ---------------------------------------------------------------
		"neon_sign":
			for sx in [-1.6, 1.6]:
				_post(x, sx, 0.0, 0.0, 2.6, 0.1, STEEL, true)
			x.cube(-1.7, 1.7, 0.9, 2.6, -0.06, 0.06, Color("#22252a"), true)
			var shapes = [[-1.3, -0.5, 1.2, 1.32], [-1.3, -0.5, 1.68, 1.8], [-1.3, -0.5, 2.18, 2.3], [-1.3, -1.18, 1.2, 2.3],
				[-0.3, -0.18, 1.2, 2.3], [0.3, 0.42, 1.2, 2.3], [-0.3, 0.42, 2.18, 2.3], [-0.3, 0.42, 1.68, 1.8],
				[0.6, 1.4, 2.18, 2.3], [0.94, 1.06, 1.2, 2.3]]
			for q in shapes:
				x.cube(q[0], q[1], q[2], q[3], 0.06, 0.08, Color("#4a4d52"))
			var on = _an(c, "on", Vector3(0, 0, 0.082), "pulse", {"speed": 0.8, "hidden": true})
			for q in shapes:
				on[1].glow(q[0], q[1], q[2], q[3], 0.0, 0.012, Color("#ff3b7f"))
			on[1].glow(-1.5, 1.5, 0.98, 1.04, 0.0, 0.012, Color("#34c7ff"))
			on[2].finish()
			x.cube(1.2, 1.5, 0.0, 0.4, 0.2, 0.5, STEEL)
			_lab(x, "DEAD SINCE '04\nneeds a jolt", Vector3(1.35, 0.25, 0.51), 0.0018, Color(0.1, 0.1, 0.1))
			t.type = "shock"
			t.pos = Vector3(0, 1.7, 0.6)
			t.r = 2.0
			t["show_found"] = [on[0].name]
			t["spin_found"] = [on[0].name]
			t["hint_r"] = 6.0
		"jump_start":
			Props.sedan(x.b, x.base * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3.ZERO), Color("#a3552f"), true)
			x.box(Vector3(1.6, 0.05, 1.1), Vector3(0, 1.35, 1.6), Color("#a3552f"), Vector3(50, 0, 0))
			x.cube(-0.3, 0.3, 0.85, 0.95, 1.5, 2.0, DARK)
			x.box(Vector3(0.02, 0.02, 1.2), Vector3(-0.2, 0.6, 2.7), RED, Vector3(35, 10, 0))
			x.box(Vector3(0.02, 0.02, 1.2), Vector3(0.2, 0.6, 2.7), DARK, Vector3(35, -10, 0))
			x.cube(-0.7, 0.7, 0.3, 0.5, 2.3, 2.32, WHITE)
			_lab(x, "BATTERY: NO", Vector3(0, 0.4, 2.33), 0.003, Color(0.6, 0.1, 0.1))
			var on = _an(c, "on", Vector3(0, 0, 0), "pulse", {"speed": 2.5, "hidden": true})
			for sx in [-0.65, 0.65]:
				on[1].glow(sx - 0.14, sx + 0.14, 0.62, 0.78, 2.27, 2.3, Color("#fff6c9"))
			for k in 3:
				on[1].glow(-0.3 + k * 0.3 - 0.04, -0.3 + k * 0.3 + 0.04, 1.9 + k * 0.2, 1.98 + k * 0.2, 0.0, 0.03, Color("#7dff5a"))
				on[1].glow(-0.3 + k * 0.3 + 0.03, -0.3 + k * 0.3 + 0.05, 1.98 + k * 0.2, 2.2 + k * 0.2, 0.0, 0.03, Color("#7dff5a"))
			on[2].finish()
			t.type = "shock"
			t.pos = Vector3(0, 1.2, 2.0)
			t.r = 2.0
			t["show_found"] = [on[0].name]
			t["spin_found"] = [on[0].name]
			t["hint_r"] = 6.0
		_:
			x.cube(-0.2, 0.2, 0.0, 0.9, -0.2, 0.2, WHITE, true)
			x.glow(-0.06, 0.06, 0.9, 1.05, -0.06, 0.06, Color("#ffd86b"))
			t.pos = Vector3(0, 1.1, 0)
	return t


## The eight escaped gnomes: each up to something.
static func _gnome(id: String, c: Dictionary, t: Dictionary) -> void:
	var x = c.x
	var k = ["gnome_fishing", "gnome_roof", "gnome_hitchhiker", "gnome_trucker", "gnome_shoproof", "gnome_playground", "gnome_church", "gnome_umpire"].find(id)
	var coat = Color(GNOME_COATS[maxi(k, 0)])
	t.r = 0.9
	t.pos = Vector3(0, 0.5, 0)
	match id:
		"gnome_fishing":
			x.cube(-0.1, 0.1, 0.0, 0.5, -0.4, -0.2, CONC, true)
			x.cube(-0.35, 0.35, 0.5, 0.58, -0.65, 0.05, CONC, true)
			x.cube(-0.28, 0.28, 0.58, 0.6, -0.58, -0.02, Color(WATER, 1.0))
			RK.gnome(x, Vector3(0, 0.58, 0.02), PI, coat, 1.6)
			x.box(Vector3(0.012, 0.012, 0.6), Vector3(0.1, 0.95, -0.25), WOOD_D, Vector3(35, 0, 0))
			x.cube(0.095, 0.105, 0.6, 1.1, -0.5, -0.49, WHITE)
			t.pos = Vector3(0, 0.9, 0.1)
		"gnome_roof":
			RK.gnome(x, Vector3(0, 0.0, 0), 0.0, coat, 1.8)
			x.box(Vector3(0.05, 0.05, 0.3), Vector3(0.0, 0.42, 0.2), GOLD, Vector3(-25, 0, 0))
			x.cube(-0.2, 0.2, -0.05, 0.0, -0.15, 0.15, Color("#6b6f72"), true)
		"gnome_hitchhiker":
			RK.gnome(x, Vector3(0, 0.0, 0), 0.0, coat, 1.8)
			x.cube(0.14, 0.44, 0.3, 0.52, 0.0, 0.02, Color("#b88b56"))
			_lab(x, "PORTLAND\n(or anywhere)", Vector3(0.29, 0.41, 0.025), 0.0011, Color(0.1, 0.1, 0.1), 0.0, 5.0)
			x.cube(-0.34, -0.16, 0.0, 0.14, -0.06, 0.06, Color("#7b3a30"))
		"gnome_trucker":
			x.cube(-0.2, 0.2, 0.06, 0.22, -0.4, 0.4, YELLOW, true)
			x.cube(-0.2, 0.2, 0.22, 0.42, 0.14, 0.4, YELLOW)
			x.box(Vector3(0.4, 0.04, 0.5), Vector3(0, 0.34, -0.2), YELLOW, Vector3(-18, 0, 0))
			for sx in [-0.22, 0.22]:
				for sz in [-0.26, 0.26]:
					x.cube(sx - 0.03, sx + 0.03, 0.0, 0.16, sz - 0.08, sz + 0.08, DARK)
			RK.gnome(x, Vector3(0, 0.3, -0.12), 0.0, coat, 1.4)
			t.pos = Vector3(0, 0.7, 0)
		"gnome_shoproof":
			x.box(Vector3(0.36, 0.03, 0.9), Vector3(0, 0.22, 0), WHITE, Vector3(-14, 0, 0))
			x.cube(-0.18, 0.18, 0.0, 0.03, -0.42, 0.42, BLUE, true)
			for sx in [-0.16, 0.16]:
				x.cube(sx - 0.012, sx + 0.012, 0.0, 0.3, 0.38, 0.4, STEEL)
			var g = x.at(Transform3D(Basis(Vector3.RIGHT, -1.2), Vector3(0, 0.18, -0.2)))
			RK.gnome(g, Vector3.ZERO, 0.0, coat, 1.6)
			x.cube(0.3, 0.4, 0.0, 0.16, -0.05, 0.05, Color("#f9e79f"))
			x.cube(-0.08, 0.08, 0.47, 0.5, 0.26, 0.34, DARK)
			t.pos = Vector3(0, 0.6, 0)
		"gnome_playground":
			RK.gnome(x, Vector3(0, 0.0, 0), 0.0, coat, 1.8)
			_sign(x.at(Transform3D(Basis(), Vector3(0.5, 0, 0))), "QUEUE FOR SLIDE\n(1 gnome)", 0.5, 0.42, 0.2, WHITE, Color(0.1, 0.1, 0.1), 0.0012)
		"gnome_church":
			RK.gnome(x, Vector3(0, 0.0, 0), 0.0, coat, 1.8)
			x.cube(0.16, 0.36, 0.0, 0.16, -0.05, 0.05, Color("#7b3a30"))
			x.cube(0.24, 0.28, 0.16, 0.2, -0.02, 0.02, DARK)
			x.cube(-0.25, -0.15, 0.0, 0.3, -0.01, 0.01, DARK)
			x.cube(-0.32, -0.08, 0.3, 0.36, -0.12, 0.12, DARK)
		_:
			RK.gnome(x, Vector3(0, 0.0, 0), 0.0, DARK, 1.8)
			x.cube(-0.1, 0.1, 0.12, 0.3, 0.1, 0.14, DARK)
			x.cube(-0.08, 0.08, 0.3, 0.44, 0.1, 0.12, STEEL)
			_lab(x, "YER OUT", Vector3(0, 0.9, 0), 0.002, Color(1, 1, 1), 0.0, 6.0)


static func _rock(id: String, x, t: Dictionary) -> void:
	t.r = 0.75
	t.pos = Vector3(0, 0.35, 0)
	var g = Color("#8a8f94")
	x.cube(-0.2, 0.2, -0.05, 0.14, -0.15, 0.15, g, true)
	x.cube(-0.15, 0.15, 0.14, 0.2, -0.11, 0.11, g)
	match id:
		"rock_ladybug":
			x.cube(-0.16, 0.16, 0.14, 0.205, -0.12, 0.08, RED)
			x.cube(-0.1, 0.1, 0.14, 0.2, 0.08, 0.15, DARK)
			for q in [[-0.08, -0.05], [0.07, -0.06], [-0.03, 0.02], [0.09, 0.03]]:
				x.cube(q[0] - 0.02, q[0] + 0.02, 0.205, 0.21, q[1] - 0.02, q[1] + 0.02, DARK)
			x.cube(-0.004, 0.004, 0.205, 0.21, -0.12, 0.08, DARK)
		"rock_kind":
			x.cube(-0.16, 0.16, 0.2, 0.204, -0.11, 0.11, Color("#aed6f1"))
			_lab(x.at(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.206, 0))), "BE KIND\n(also: land softly)", Vector3.ZERO, 0.0009, Color(0.1, 0.15, 0.4), 0.0, 4.0)
		"rock_rainbow":
			for k in 6:
				x.cube(-0.15 + k * 0.05, -0.1 + k * 0.05, 0.2, 0.204, -0.11, 0.11, [RED, ORANGE, YELLOW, GREEN, BLUE, Color("#8e44ad")][k])
		"rock_rock":
			x.cube(-0.08, 0.08, 0.2, 0.26, -0.06, 0.06, g.lightened(0.15))
			x.cube(-0.06, 0.06, 0.26, 0.29, -0.045, 0.045, g.lightened(0.15))
		_:
			x.cube(-0.15, 0.15, 0.2, 0.204, -0.11, 0.11, Color("#f9e79f"))
			x.cube(-0.05, 0.05, 0.204, 0.208, -0.05, 0.05, DARK)
			for sx in [-0.09, 0.09]:
				for sz in [-0.08, 0.08]:
					x.cube(sx - 0.035, sx + 0.035, 0.204, 0.208, sz - 0.035, sz + 0.035, ORANGE)


## A weathervane to shoot: a rooster, a whale or a flying pig on a spindle.
static func _vane(id: String, c: Dictionary, t: Dictionary) -> void:
	var x = c.x
	_post(x, 0.0, 0.0, -0.2, 1.0, 0.04, DARK, true)
	x.cube(-0.3, 0.3, 0.55, 0.57, -0.01, 0.01, DARK)
	x.cube(-0.01, 0.01, 0.55, 0.57, -0.3, 0.3, DARK)
	_lab(x, "N", Vector3(0, 0.62, -0.3), 0.0016, Color(0.1, 0.1, 0.1), 0.0, 6.0)
	var an = _an(c, "vane", Vector3(0, 1.0, 0), "spin", {"speed": 9.0})
	var ax = an[1]
	ax.cube(-0.45, 0.45, 0.0, 0.03, -0.01, 0.01, DARK)
	ax.cube(0.4, 0.55, -0.05, 0.08, -0.012, 0.012, DARK)
	match id:
		"vane_rooster":
			ax.cube(-0.2, 0.12, 0.03, 0.3, -0.015, 0.015, GOLD)
			ax.cube(0.05, 0.2, 0.25, 0.48, -0.015, 0.015, GOLD)
			ax.cube(0.2, 0.28, 0.36, 0.4, -0.012, 0.012, ORANGE)
			ax.cube(0.08, 0.18, 0.48, 0.54, -0.012, 0.012, RED)
			ax.cube(-0.36, -0.2, 0.15, 0.5, -0.012, 0.012, GOLD)
		"vane_whale":
			ax.cube(-0.25, 0.3, 0.03, 0.26, -0.02, 0.02, Color("#5d6d7e"))
			ax.cube(-0.42, -0.25, 0.1, 0.2, -0.015, 0.015, Color("#5d6d7e"))
			ax.cube(-0.5, -0.4, 0.14, 0.34, -0.012, 0.012, Color("#5d6d7e"))
			ax.cube(0.12, 0.14, 0.26, 0.42, -0.008, 0.008, Color("#aed6f1"))
			ax.cube(0.04, 0.22, 0.42, 0.45, -0.008, 0.008, Color("#aed6f1"))
		_:
			ax.cube(-0.22, 0.2, 0.06, 0.3, -0.03, 0.03, PINK)
			ax.cube(0.2, 0.3, 0.12, 0.24, -0.025, 0.025, PINK)
			ax.cube(-0.16, -0.1, 0.0, 0.06, -0.02, 0.02, PINK)
			ax.cube(0.08, 0.14, 0.0, 0.06, -0.02, 0.02, PINK)
			ax.box(Vector3(0.24, 0.14, 0.012), Vector3(-0.02, 0.38, 0.0), WHITE, Vector3(0, 0, 25))
	an[2].finish()
	t.type = "shoot"
	t["pts"] = [Vector3(0, 1.2, 0)]
	t["sr"] = 0.5
	t.pos = Vector3(0, 1.2, 0)
	t.r = 6.0
	t["hint_r"] = 9.0
	t["anim"] = an[0].name
	t["anim_when"] = "found"
	t["kick_hit"] = true
