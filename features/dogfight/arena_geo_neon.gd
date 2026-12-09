extends "res://features/dogfight/arena_geo.gd"
## Builds The Glow Pit: a 52 x 32 m laser-tag maze, 12 m high, under blacklight.
## Matte black walls splashed with UV paint, glowing tape on every edge so the
## place reads in the dark, and paintballs for ammunition (the venue's rules:
## arena_data.gd VENUES "neon").
##
## Arena-local like the gym: origin at the middle of the floor, x along the long
## side, y = 0 on the floor. Three levels: the ground maze (0), the mezzanine
## (4.0: a roof over each base, a gallery along each long wall and two catwalks
## across) and the nests (8.0: one in each corner and a perch on the central
## pylon). A base at each end (red at -x, blue at +x), an open pit in the
## middle, a tunnel under each gallery.
##
## Laid out on nav.gd's 2 m lattice (walls on even x / z, openings centred on
## odd ones) and built twice over: everything is placed for one half and again
## turned half a turn about the centre, so the two ends are the same fight.
## Collision is boxes only, none rotated (the "ramps" up to the base roofs are
## four big steps each). Same outputs as arena_geo.gd; no moving hazard.
## What moves (the sweeping spots and lasers) is neon_fx.gd, drawn only.

const Fx = preload("res://features/dogfight/neon_fx.gd")

const T := 0.4                      # wall thickness
const NX_ := 26.0                   # half the floor
const NZ_ := 16.0
const TOP := 12.0
const L1 := 4.0                     # mezzanine floor (its slab is 3.6 .. 4.0)
const L2 := 8.0                     # the nests (slabs 7.6 .. 8.0)
const WALL_H := 3.6                 # ground partitions reach the underside of the mezzanine
## nav.gd's layers of cells: two on the ground, one at each slab's height (free wherever there is no slab), two on the mezzanine, two up top.
const LAYERS := [1.2, 2.6, 3.8, 5.2, 6.6, 7.8, 9.2, 10.6]

const BLACK := Color(0.045, 0.045, 0.06)
const RED_Z := Color(1.0, 0.16, 0.34)
const BLUE_Z := Color(0.15, 0.68, 1.0)
const LIME := Color(0.45, 1.0, 0.25)
const LEMON := Color(1.0, 0.95, 0.2)
const VIOLET := Color(0.68, 0.32, 1.0)
const TANGERINE := Color(1.0, 0.52, 0.1)
const HOTPINK := Color(1.0, 0.3, 0.78)
const AQUA := Color(0.2, 1.0, 0.8)

# Where the mezzanine has no floor: the maze is open to the roof except under the two catwalks.
var holes1 := [Rect2(-18, -12, 6, 24), Rect2(-10, -12, 20, 24), Rect2(12, -12, 6, 24)]
var areas: Array = []         # [name, level, centre] for the report and the tests
var _font: Font


func build(parent: Node3D) -> void:
	root = parent
	hx = NX_
	hz = NZ_
	h = TOP
	fly_top = 11.2
	nav_ys = LAYERS
	mesh_name = "neon"
	hazard = null
	ambient_energy = 0.3
	ambient_dark = 0.06
	ambient_color = Color(0.5, 0.36, 1.0)
	blacklight = 1.5
	zone_centre = Vector3(0, 5.5, 6.0)
	perch = Vector3(0, 9.4, 13.0)
	exit_at = Vector3(-25.2, 1.3, -3.0)
	_font = ThemeDB.fallback_font
	kit = Kit.new()
	lamps = Kit.new()
	body = StaticBody3D.new()
	body.name = "neon_body"
	body.collision_layer = 1 | SOLID_LAYER
	body.collision_mask = 0
	root.add_child(body)
	thin_body = StaticBody3D.new()
	thin_body.name = "neon_thin"
	thin_body.collision_layer = 1
	thin_body.collision_mask = 0
	root.add_child(thin_body)
	_shell()
	_slabs()
	_ground()
	_bases()
	_mezzanine()
	_nests()
	_cover()
	_pads()
	_dressing()
	var mi = kit.instance("neon")
	root.add_child(mi)
	lamp_mesh = lamps.instance("lamps")
	root.add_child(lamp_mesh)
	stat_tris = 0
	for s in mi.mesh.get_surface_count():
		stat_tris += mi.mesh.surface_get_array_len(s) / 3
	for s in lamp_mesh.mesh.get_surface_count():
		stat_tris += lamp_mesh.mesh.surface_get_array_len(s) / 3
	_lights()
	if DisplayServer.get_name() != "headless":
		var fx = Fx.new()
		fx.name = "neon_fx"
		root.add_child(fx)
		fx.setup(self)
	# All in play in every format (arena_data.gd: all_spots). Each has its twin half a turn round.
	pickup_spots = [
		Vector3(-4, 1.3, 0), Vector3(4, 1.3, 0),             # the pit, either side of the pylon
		Vector3(0, 9.3, 0),                                  # the perch on top of the pylon
		Vector3(1, 1.3, -14), Vector3(-1, 1.3, 14),          # the middle of each tunnel
		Vector3(-11, 5.2, 0), Vector3(11, 5.2, 0),           # the middle of each catwalk
		Vector3(-24, 9.2, -14), Vector3(24, 9.2, 14),        # two of the corner nests
		Vector3(-15, 1.3, 3), Vector3(15, 1.3, -3),          # a maze room each side
		Vector3(-3, 6.2, 8), Vector3(3, 6.2, -8),            # in mid air over the maze
	]


# --- Helpers ------------------------------------------------------------------------

## A rectangle of floor minus holes, as a few rectangles: [x0, x1, z0, z1].
func rects_minus(x0: float, x1: float, z0: float, z1: float, holes: Array) -> Array:
	var xs = [x0, x1]
	for hl in holes:
		for v in [(hl as Rect2).position.x, (hl as Rect2).end.x]:
			if v > x0 + 0.001 and v < x1 - 0.001 and not xs.has(v):
				xs.append(v)
	xs.sort()
	var out = []
	for i in xs.size() - 1:
		var xa: float = xs[i]
		var xb: float = xs[i + 1]
		var xm = (xa + xb) * 0.5
		var cuts = []
		for hl in holes:
			var r: Rect2 = hl
			if r.position.x < xm and r.end.x > xm and r.end.y > z0 and r.position.y < z1:
				cuts.append([maxf(r.position.y, z0), minf(r.end.y, z1)])
		cuts.sort_custom(func(p, q): return p[0] < q[0])
		var cur = z0
		var segs = []
		for c in cuts:
			if c[0] - cur > 0.001:
				segs.append([cur, c[0]])
			cur = maxf(cur, c[1])
		if z1 - cur > 0.001:
			segs.append([cur, z1])
		for s in segs:
			var merged = false
			for o in out:
				if absf(o[1] - xa) < 0.001 and absf(o[2] - s[0]) < 0.001 and absf(o[3] - s[1]) < 0.001:
					o[1] = xb
					merged = true
					break
			if not merged:
				out.append([xa, xb, s[0], s[1]])
	return out


## The other team's colour (what a base colour becomes half a turn round).
func other(c: Color) -> Color:
	if c == RED_Z:
		return BLUE_Z
	if c == BLUE_Z:
		return RED_Z
	return c


## A strip of glowing tape (drawn only).
func tape(c: Vector3, s: Vector3, col: Color) -> void:
	lamps.box("tape", c, s, col, Basis.IDENTITY, 1.0)


## A matte black box with glowing tape along its top edges and down its corners. solid_it: also collided with.
func block(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, tint: Color, solid_it := true, nav := true, paint := 0.32) -> void:
	var c = Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
	var s = Vector3(x1 - x0, y1 - y0, z1 - z0)
	kit.kind = Kit.K_NEON
	kit.param = paint
	kit.box("matte", c, s, BLACK, Basis.IDENTITY, 1.0)
	if solid_it:
		collide(c, s, Basis.IDENTITY, nav)
	var e = 0.05
	for sz in [z0, z1]:
		tape(Vector3(c.x, y1, sz), Vector3(s.x + e, e, e), tint)
	for sx in [x0, x1]:
		tape(Vector3(sx, y1, c.z), Vector3(e, e, s.z + e), tint)
		for sz in [z0, z1]:
			tape(Vector3(sx, c.y, sz), Vector3(e, s.y, e), tint)


## block(), and the same again half a turn round.
func block2(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, tint: Color, solid_it := true, nav := true) -> void:
	block(x0, x1, y0, y1, z0, z1, tint, solid_it, nav)
	block(-x1, -x0, y0, y1, -z1, -z0, other(tint), solid_it, nav)


## A partition on the line x = at (axis "x", running along z from a0 to a1) or z = at, from y0 up to top.
## ops: openings [centre, width, top above y0, sill above y0]: a doorway (no sill), a window to fly
## through, or a slit to shoot through (0.16 m: far too small for a whoop). Every edge gets tape.
func wall(axis: String, at: float, a0: float, a1: float, y0: float, top: float, ops: Array, tint: Color, paint := 0.32) -> void:
	var pieces = []      # [u0, u1, y0, y1]
	var cur = a0
	var sorted = ops.duplicate()
	sorted.sort_custom(func(p, q): return p[0] < q[0])
	var e = 0.05
	var w = T + 0.04
	for o in sorted:
		var u0 = maxf(float(o[0]) - float(o[1]) * 0.5, a0)
		var u1 = minf(float(o[0]) + float(o[1]) * 0.5, a1)
		var oy0 = y0 + (float(o[3]) if o.size() > 3 else 0.0)
		var oy1 = minf(y0 + float(o[2]), top)
		if u0 - cur > 0.05:
			pieces.append([cur, u0, y0, top])
		if top - oy1 > 0.05:
			pieces.append([u0, u1, oy1, top])
		if oy0 - y0 > 0.05:
			pieces.append([u0, u1, y0, oy0])
		cur = u1
		# Tape round the opening.
		for u in [u0, u1]:
			tape(Vector3(at, (oy0 + oy1) * 0.5, u) if axis == "x" else Vector3(u, (oy0 + oy1) * 0.5, at), Vector3(w, oy1 - oy0, e) if axis == "x" else Vector3(e, oy1 - oy0, w), tint)
		for y in ([oy0, oy1] if oy0 - y0 > 0.05 else [oy1]):
			if top - y > 0.05:
				tape(Vector3(at, y, (u0 + u1) * 0.5) if axis == "x" else Vector3((u0 + u1) * 0.5, y, at), Vector3(w, e, u1 - u0) if axis == "x" else Vector3(u1 - u0, e, w), tint)
	if a1 - cur > 0.05:
		pieces.append([cur, a1, y0, top])
	kit.kind = Kit.K_NEON
	kit.param = paint
	for p in pieces:
		var mid = (float(p[0]) + float(p[1])) * 0.5
		var ln = float(p[1]) - float(p[0])
		var ym = (float(p[2]) + float(p[3])) * 0.5
		var yh = float(p[3]) - float(p[2])
		var c = Vector3(at, ym, mid) if axis == "x" else Vector3(mid, ym, at)
		var s = Vector3(T, yh, ln) if axis == "x" else Vector3(ln, yh, T)
		collide(c, s)
		kit.box("matte", c, s, BLACK, Basis.IDENTITY, 1.0)
		_face_paint(axis, at, mid, ln, float(p[2]), float(p[3]), y0, top, tint)
		if absf(float(p[3]) - top) < 0.01 and top < TOP - 0.5:
			tape(Vector3(at, top, mid) if axis == "x" else Vector3(mid, top, at), Vector3(w, e, ln) if axis == "x" else Vector3(ln, e, w), tint)
	# Tape down both ends.
	for u in [a0, a1]:
		tape(Vector3(at, (y0 + top) * 0.5, u) if axis == "x" else Vector3(u, (y0 + top) * 0.5, at), Vector3(w, top - y0, e) if axis == "x" else Vector3(e, top - y0, w), tint)


## What makes a big black face readable from close by (drawn only): a soft glow on the floor along its foot,
## and on a full-height stretch a stencil in the wall's colour, dim enough not to change the look from afar.
func _face_paint(axis: String, at: float, mid: float, ln: float, py0: float, py1: float, y0: float, top: float, tint: Color) -> void:
	var foot = absf(py0 - y0) < 0.01 and (absf(y0) < 0.01 or absf(y0 - L1) < 0.01)
	var full = foot and absf(py1 - top) < 0.01 and top - y0 >= 3.0 and ln >= 2.6
	var c0 = Color(tint.r, tint.g, tint.b, 0.14)
	var c1 = Color(tint.r, tint.g, tint.b, 0.0)
	for side in [-1.0, 1.0]:
		var n = Vector3(side, 0, 0) if axis == "x" else Vector3(0, 0, side)
		var along = Vector3(0, 0, 1) if axis == "x" else Vector3(1, 0, 0)
		var face = (Vector3(at, 0, mid) if axis == "x" else Vector3(mid, 0, at)) + n * (T * 0.5)
		if foot:
			var y = y0 + 0.022
			var a = face + Vector3(0, y, 0) - along * ln * 0.5
			var b = face + Vector3(0, y, 0) + along * ln * 0.5
			lamps.quad("shaft", a, b, b + n * 0.7, a + n * 0.7, Vector3.UP, c0, c0, c1, c1)
		if full:
			var bs = Basis(Vector3.UP, (PI * 0.5 * side) if axis == "x" else (0.0 if side > 0.0 else PI))
			var sc = face + n * 0.014 + Vector3(0, y0 + 2.25, 0)
			var col = tint.darkened(0.5)
			match (int(absf(mid) * 3.0 + absf(at) * 5.0) + (1 if side > 0.0 else 0)) % 5:
				0:
					lamps.torus("tape", sc, bs, 0.5, 0.03, col, 18, 4)
					lamps.torus("tape", sc, bs, 0.2, 0.03, col, 12, 4)
				1:
					for a2 in [PI * 0.25, -PI * 0.25]:
						lamps.box("tape", sc, Vector3(1.1, 0.07, 0.012), col, bs * Basis(Vector3(0, 0, 1), a2), 1.0)
				2:
					for k in 3:
						var a3 = k * TAU / 3.0 + PI * 0.5
						lamps.box("tape", sc + bs * Vector3(cos(a3 + PI) * 0.26, sin(a3 + PI) * 0.26, 0), Vector3(0.9, 0.06, 0.012), col, bs * Basis(Vector3(0, 0, 1), a3 + PI * 0.5), 1.0)
				3:
					for k in 4:
						lamps.box("tape", sc + bs * Vector3(0, 0.36 - k * 0.24, 0), Vector3(1.1 - k * 0.22, 0.07, 0.012), col, bs, 1.0)
				_:
					for sy in [-1.0, 1.0]:
						lamps.box("tape", sc + bs * Vector3(0, sy * 0.2, 0), Vector3(0.75, 0.07, 0.012), col, bs * Basis(Vector3(0, 0, 1), -sy * 0.55), 1.0)
						lamps.box("tape", sc + bs * Vector3(-0.5, sy * 0.2, 0), Vector3(0.75, 0.07, 0.012), col, bs * Basis(Vector3(0, 0, 1), -sy * 0.55), 1.0)


## wall(), and the same again half a turn round.
func wall2(axis: String, at: float, a0: float, a1: float, y0: float, top: float, ops: Array, tint: Color, paint := 0.32) -> void:
	wall(axis, at, a0, a1, y0, top, ops, tint, paint)
	var back = []
	for o in ops:
		var m = (o as Array).duplicate()
		m[0] = -float(m[0])
		back.append(m)
	wall(axis, -at, -a1, -a0, y0, top, back, other(tint), paint)


func door(c: float, hgt := 2.8) -> Array:
	return [c, 2.0, hgt]


func window(c: float) -> Array:
	return [c, 2.0, 2.0, 0.6]


func slit(c: float) -> Array:
	return [c, 1.6, 1.46, 1.3]


## Glowing letters straight on a wall or the floor, sized to fit a box w x hgt.
func paint_text(text: String, at: Vector3, yaw: float, w: float, hgt: float, col: Color, flat := false, far := 60.0) -> Label3D:
	var sz = _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 64)
	var px = minf(w / maxf(sz.x, 1.0), hgt / maxf(sz.y, 1.0))
	var l = label(text, at, yaw, px, col, 64)
	l.font = _font
	l.outline_size = 10
	l.outline_modulate = Color(col.r * 0.25, col.g * 0.25, col.b * 0.25)
	l.double_sided = false
	l.visibility_range_end = far
	if flat:
		l.basis = Basis(Vector3.UP, yaw) * Basis(Vector3(1, 0, 0), -PI * 0.5)
	return l


## A chevron of tape on the floor (or a wall), pointing along `dir` (radians about y; 0 = +z).
func chevron(at: Vector3, yaw: float, size: float, col: Color) -> void:
	var b = Basis(Vector3.UP, yaw)
	for s in [-1.0, 1.0]:
		lamps.box("tape", at + b * Vector3(s * size * 0.25, 0, -size * 0.2), Vector3(size * 0.72, 0.02, size * 0.14), col, b * Basis(Vector3.UP, -s * 0.9), 1.0)


# --- The hall ------------------------------------------------------------------------

func _shell() -> void:
	collide(Vector3(0, -0.5, 0), Vector3(NX_ * 2 + 2, 1, NZ_ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(0, TOP + 0.5, 0), Vector3(NX_ * 2 + 2, 1, NZ_ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(-NX_ - 0.5, TOP * 0.5, 0), Vector3(1, TOP, NZ_ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(NX_ + 0.5, TOP * 0.5, 0), Vector3(1, TOP, NZ_ * 2 + 2), Basis.IDENTITY, false)
	collide(Vector3(0, TOP * 0.5, -NZ_ - 0.5), Vector3(NX_ * 2 + 2, TOP, 1), Basis.IDENTITY, false)
	collide(Vector3(0, TOP * 0.5, NZ_ + 0.5), Vector3(NX_ * 2 + 2, TOP, 1), Basis.IDENTITY, false)
	# The floor: black rubber with a faint grid, tinted toward each base.
	kit.kind = Kit.K_NEONFLOOR
	for seg in [[-NX_, -18.0, RED_Z], [-18.0, 18.0, VIOLET], [18.0, NX_, BLUE_Z]]:
		var c: Color = seg[2]
		kit.quad("matte", Vector3(seg[0], 0, -NZ_), Vector3(seg[1], 0, -NZ_), Vector3(seg[1], 0, NZ_), Vector3(seg[0], 0, NZ_), Vector3.UP, Color(c.r * 0.07, c.g * 0.07, c.b * 0.07))
	# The walls and the roof: black, well splattered low down.
	kit.kind = Kit.K_NEON
	kit.param = 0.42
	kit.quad("matte", Vector3(-NX_, 0, -NZ_), Vector3(NX_, 0, -NZ_), Vector3(NX_, TOP, -NZ_), Vector3(-NX_, TOP, -NZ_), Vector3(0, 0, 1), BLACK)
	kit.quad("matte", Vector3(-NX_, 0, NZ_), Vector3(NX_, 0, NZ_), Vector3(NX_, TOP, NZ_), Vector3(-NX_, TOP, NZ_), Vector3(0, 0, -1), BLACK)
	kit.quad("matte", Vector3(-NX_, 0, -NZ_), Vector3(-NX_, 0, NZ_), Vector3(-NX_, TOP, NZ_), Vector3(-NX_, TOP, -NZ_), Vector3(1, 0, 0), BLACK)
	kit.quad("matte", Vector3(NX_, 0, -NZ_), Vector3(NX_, 0, NZ_), Vector3(NX_, TOP, NZ_), Vector3(NX_, TOP, -NZ_), Vector3(-1, 0, 0), BLACK)
	kit.kind = Kit.K_PAINT
	kit.quad("matte", Vector3(-NX_, TOP, -NZ_), Vector3(NX_, TOP, -NZ_), Vector3(NX_, TOP, NZ_), Vector3(-NX_, TOP, NZ_), Vector3.DOWN, Color(0.02, 0.02, 0.03))
	# The blacklight tubes, in their battens.
	for x in [-20.0, -10.0, 0.0, 10.0, 20.0]:
		for z in [-8.0, 8.0]:
			kit.box("matte", Vector3(x, TOP - 0.08, z), Vector3(0.3, 0.14, 4.4), Color(0.08, 0.08, 0.1), Basis.IDENTITY, 1.0)
			lamps.box("lamp", Vector3(x, TOP - 0.18, z), Vector3(0.12, 0.1, 4.0), Color(0.62, 0.3, 1.0), Basis.IDENTITY, 1.0)
	# Tape where the walls meet the floor, so the edge of the room is never in doubt.
	for sz in [-1.0, 1.0]:
		tape(Vector3(0, 0.03, sz * (NZ_ - 0.03)), Vector3(NX_ * 2, 0.05, 0.05), VIOLET)
	tape(Vector3(-NX_ + 0.03, 0.03, 0), Vector3(0.05, 0.05, NZ_ * 2), RED_Z)
	tape(Vector3(NX_ - 0.03, 0.03, 0), Vector3(0.05, 0.05, NZ_ * 2), BLUE_Z)


func _slabs() -> void:
	# The mezzanine floor.
	for r in rects_minus(-NX_, NX_, -NZ_, NZ_, holes1):
		var c = Vector3((r[0] + r[1]) * 0.5, L1 - 0.2, (r[2] + r[3]) * 0.5)
		var s = Vector3(r[1] - r[0], 0.4, r[3] - r[2])
		collide(c, s)
		kit.kind = Kit.K_NEON
		kit.param = 0.3
		kit.box("matte", c, s - Vector3(0, 0.02, 0), BLACK, Basis.IDENTITY, 1.0)
		kit.kind = Kit.K_NEONFLOOR
		var tint = RED_Z if c.x < -18.0 else (BLUE_Z if c.x > 18.0 else LEMON)
		kit.quad("matte", Vector3(r[0], L1 + 0.004, r[2]), Vector3(r[1], L1 + 0.004, r[2]), Vector3(r[1], L1 + 0.004, r[3]), Vector3(r[0], L1 + 0.004, r[3]), Vector3.UP, Color(tint.r * 0.07, tint.g * 0.07, tint.b * 0.07))
	# Tape round every edge you could fly off (or up into).
	for hl in holes1:
		var r: Rect2 = hl
		for y in [L1 - 0.4, L1]:
			tape(Vector3(r.get_center().x, y, r.position.y), Vector3(r.size.x, 0.05, 0.05), LEMON)
			tape(Vector3(r.get_center().x, y, r.end.y), Vector3(r.size.x, 0.05, 0.05), LEMON)
			tape(Vector3(r.position.x, y, r.get_center().y), Vector3(0.05, 0.05, r.size.y), LEMON)
			tape(Vector3(r.end.x, y, r.get_center().y), Vector3(0.05, 0.05, r.size.y), LEMON)
	areas.append(["North gallery", 1, Vector3(0, L1, -14)])
	areas.append(["South gallery", 1, Vector3(0, L1, 14)])
	areas.append(["West catwalk", 1, Vector3(-11, L1, 0)])
	areas.append(["East catwalk", 1, Vector3(11, L1, 0)])
	areas.append(["Red base roof", 1, Vector3(-22, L1, 0)])
	areas.append(["Blue base roof", 1, Vector3(22, L1, 0)])


## The maze between the bases, the pit in its middle and the tunnels along its sides.
func _ground() -> void:
	# The tunnels' inner walls (under the galleries' edges).
	wall2("z", -12.0, -18, 18, 0.0, WALL_H, [door(-15), slit(-9), door(-3), slit(3), door(9), window(15)], VIOLET, 0.4)
	# The maze.
	wall2("x", -12.0, -6, 6, 0.0, WALL_H, [window(-3), slit(3)], LIME)
	wall2("x", -6.0, -12, -6, 0.0, WALL_H, [door(-9, WALL_H)], LIME)
	wall2("x", -6.0, 6, 12, 0.0, WALL_H, [window(9)], LIME)
	wall2("z", -6.0, -18, -6, 0.0, WALL_H, [slit(-15), door(-9, WALL_H)], AQUA)
	wall2("z", 6.0, -18, -6, 0.0, WALL_H, [window(-15), door(-9, WALL_H)], AQUA)
	# The pit: a low wall round it with two gaps a side, and the pylon in the middle.
	wall2("x", -6.0, -6, 6, 0.0, 1.2, [[-3, 2, 1.2], [3, 2, 1.2]], TANGERINE, 0.8)
	wall2("z", -6.0, -6, 6, 0.0, 1.2, [[-3, 2, 1.2], [3, 2, 1.2]], TANGERINE, 0.8)
	block(-1, 1, 0.0, L2 - 0.4, -1, 1, HOTPINK, true, true, 0.9)
	for y in [1.5, 3.0, 4.5, 6.0]:
		lamps.box("glow", Vector3(0, y, 0), Vector3(2.06, 0.12, 2.06), HOTPINK.lerp(LEMON, y / 7.0), Basis.IDENTITY, 1.0)
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for ring in [[2.6, HOTPINK], [4.2, TANGERINE], [5.6, LEMON]]:
		lamps.torus("tape", Vector3(0, 0.02, 0), flat, ring[0], 0.035, ring[1], 40, 4)
	# The steps up to each base's roof ("ramps": four risers of a metre).
	for sz in [-9.0, 9.0]:
		for i in 4:
			block2(-12.0 - 2.0 * i, -10.0 - 2.0 * i, 0.0, 1.0 + i, sz - 1.0, sz + 1.0, RED_Z)
	areas.append(["The pit", 0, Vector3(0, 0, 0)])
	areas.append(["West maze", 0, Vector3(-12, 0, 0)])
	areas.append(["East maze", 0, Vector3(12, 0, 0)])
	areas.append(["North tunnel", 0, Vector3(0, 0, -14)])
	areas.append(["South tunnel", 0, Vector3(0, 0, 14)])


func _bases() -> void:
	# Each base's front: four doorways and a slit; inside, a wall down the middle with a way round its end.
	wall2("x", -18.0, -16, 16, 0.0, WALL_H, [door(-13), door(-5), slit(-1), door(5), door(13)], RED_Z, 0.7)
	wall2("z", 0.0, -26, -20, 0.0, WALL_H, [], RED_Z, 0.7)
	block2(-24.0, -22.4, 0.0, 1.5, -13.6, -12.0, RED_Z)
	block2(-22.6, -21.0, 0.0, 1.5, 11.0, 12.6, RED_Z)
	block2(-25.99, -24.8, 0.0, 2.2, 2.2, 5.0, RED_Z)
	areas.append(["Red base", 0, Vector3(-22, 0, 0)])
	areas.append(["Blue base", 0, Vector3(22, 0, 0)])


func _mezzanine() -> void:
	var P = 0.9       # parapet height
	# Galleries: a parapet along the open edge, with a gap where each catwalk joins.
	wall2("z", -12.0, -18, 18, L1, L1 + P, [[-11, 2, P], [11, 2, P]], LEMON, 0.3)
	# Base roofs: a parapet along the front, with gaps at the tops of the steps; and a screen to snipe from.
	wall2("x", -18.0, -12, 12, L1, L1 + P, [[-9, 2, P], [9, 2, P]], RED_Z, 0.3)
	wall2("x", -22.0, -5, 5, L1, L1 + 2.2, [slit(-3), window(3)], RED_Z, 0.6)
	# The catwalks: a parapet each side.
	wall2("x", -12.0, -12, 12, L1, L1 + P, [], LEMON, 0.3)
	wall2("x", -10.0, -12, 12, L1, L1 + P, [], LEMON, 0.3)
	block2(-5.0, -3.4, L1, L1 + 1.4, -15.99, -14.6, VIOLET)
	block2(3.4, 5.0, L1, L1 + 1.4, -15.99, -14.6, VIOLET)
	block2(-25.99, -24.6, L1, L1 + 1.6, 8.0, 11.0, RED_Z)


## The third level: a nest in each corner, and the perch on the pylon.
func _nests() -> void:
	for sz in [-1.0, 1.0]:
		var z0 = -16.0 if sz < 0.0 else 12.0
		block2(-26.0, -22.0, L2 - 0.4, L2, z0, z0 + 4.0, HOTPINK)
		wall2("x", -22.0, z0, z0 + 4.0, L2, L2 + 1.0, [], HOTPINK, 0.4)
		wall2("z", -12.0 * (1.0 if sz < 0.0 else -1.0), -26, -22, L2, L2 + 1.0, [], HOTPINK, 0.4)
		# A post under the free corner, down to the base's roof.
		block2(-22.3, -21.9, L1, L2 - 0.4, (-12.3 if sz < 0.0 else 11.9), (-11.9 if sz < 0.0 else 12.3), HOTPINK, false)
	block(-2, 2, L2 - 0.4, L2, -2, 2, HOTPINK)
	areas.append(["North-west nest", 2, Vector3(-24, L2, -14)])
	areas.append(["South-west nest", 2, Vector3(-24, L2, 14)])
	areas.append(["North-east nest", 2, Vector3(24, L2, -14)])
	areas.append(["South-east nest", 2, Vector3(24, L2, 14)])
	areas.append(["The perch", 2, Vector3(0, L2, 0)])


## Free-standing cover: crates and drums with taped edges.
func _cover() -> void:
	block2(-16.0, -14.4, 0.0, 1.6, -4.0, -2.4, LIME)
	block2(-9.8, -8.2, 0.0, 1.3, 2.2, 3.8, LIME)
	block2(-4.4, -3.0, 0.0, 1.0, -4.4, -3.0, TANGERINE)
	block2(-17.79, -16.4, 0.0, 2.0, 0.8, 2.4, AQUA)
	block2(-9.0, -7.0, 0.0, 1.5, -10.0, -8.6, AQUA)
	block2(5.0, 6.6, 0.0, 1.5, -15.99, -14.6, VIOLET)
	block2(-11.0, -9.4, 0.0, 1.5, -15.99, -14.6, VIOLET)
	block2(-3.0, -1.0, 0.0, 1.8, 8.6, 10.0, LIME)


func _pads() -> void:
	var cols = [RED_Z, BLUE_Z, RED_Z, BLUE_Z, LEMON, LEMON]
	# Two in each base (either side of its middle wall) and one on each gallery. A duel uses the first two: one from each end.
	var at = [Vector3(-23, 0, -7), Vector3(23, 0, 7), Vector3(-23, 0, 7), Vector3(23, 0, -7), Vector3(9, L1, -14), Vector3(-9, L1, 14)]
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for i in at.size():
		var p: Vector3 = at[i]
		kit.kind = Kit.K_PAINT
		solid(p + Vector3(0, 0.2, 0), Vector3(1.3, 0.4, 1.3), Color(0.06, 0.06, 0.08), false)
		lamps.torus("glow", p + Vector3(0, 0.41, 0), flat, 0.5, 0.035, cols[i], 16, 4)
		lamps.torus("tape", p + Vector3(0, 0.02, 0), flat, 1.1, 0.03, cols[i], 20, 4)
		pads.append([p + Vector3(0, 1.5, 0), atan2(p.x, p.z)])


## Paint, signs and the scoreboard. Drawn only.
func _dressing() -> void:
	# Whose end is whose, in letters two metres high, and on the floor inside each gate.
	paint_text("RED BASE", Vector3(-NX_ + 0.03, 9.2, 0), PI * 0.5, 14.0, 2.0, RED_Z)
	paint_text("BLUE BASE", Vector3(NX_ - 0.03, 9.2, 0), -PI * 0.5, 14.0, 2.0, BLUE_Z)
	paint_text("RED", Vector3(-17.75, 2.9, 0), PI * 0.5, 2.6, 0.5, RED_Z, false, 34.0)
	paint_text("BLUE", Vector3(17.75, 2.9, 0), -PI * 0.5, 2.6, 0.5, BLUE_Z, false, 34.0)
	paint_text("THE PIT", Vector3(0, 0.03, 3.4), 0.0, 3.2, 0.7, TANGERINE, true, 40.0)
	paint_text("THE GLOW PIT", Vector3(0, 10.4, NZ_ - 0.03), PI, 16.0, 1.5, HOTPINK)
	paint_text("NO RUNNING.  FLYING IS FINE.", Vector3(0, 9.0, NZ_ - 0.03), PI, 11.0, 0.6, AQUA, false, 50.0)
	# The scoreboard, chalked in glow paint on the north wall.
	paint_text("WHOOP CLUB DOGFIGHTS", Vector3(0, 10.9, -NZ_ + 0.03), 0.0, 11.0, 0.8, LEMON)
	score_label = label("", Vector3(0, 9.9, -NZ_ + 0.03), 0.0, 0.012, Color(1, 1, 1), 64)
	clock_label = label("", Vector3(0, 9.0, -NZ_ + 0.03), 0.0, 0.009, AQUA, 48)
	# The way out: a green doorway in the back of the red base.
	var e = Vector3(-NX_, 0, exit_at.z)
	lamps.box("tape", e + Vector3(0.03, 1.3, 0), Vector3(0.04, 2.5, 0.08), LIME, Basis.IDENTITY, 1.0)
	for s in [-1.0, 1.0]:
		lamps.box("tape", e + Vector3(0.03, 1.3, s * 0.95), Vector3(0.05, 2.6, 0.08), LIME, Basis.IDENTITY, 1.0)
	lamps.box("tape", e + Vector3(0.03, 2.6, 0), Vector3(0.05, 0.08, 1.98), LIME, Basis.IDENTITY, 1.0)
	paint_text("EXIT", e + Vector3(0.04, 2.95, 0), PI * 0.5, 1.2, 0.36, LIME, false, 30.0)
	# Arrows on the floor: down the tunnels, and in at every gate.
	for i in 7:
		var x = -15.0 + i * 5.0
		chevron(Vector3(x, 0.02, -14.0), -PI * 0.5, 1.2, VIOLET)
		chevron(Vector3(-x, 0.02, 14.0), PI * 0.5, 1.2, VIOLET)
	for z in [-13.0, -5.0, 5.0, 13.0]:
		chevron(Vector3(-16.6, 0.02, z), -PI * 0.5, 1.0, RED_Z)
		chevron(Vector3(16.6, 0.02, -z), PI * 0.5, 1.0, BLUE_Z)
	for z in [-9.0, 9.0]:
		paint_text("UP", Vector3(-9.2, 0.03, z), PI * 0.5, 1.2, 0.6, RED_Z, true, 24.0)
		paint_text("UP", Vector3(9.2, 0.03, z), -PI * 0.5, 1.2, 0.6, BLUE_Z, true, 24.0)
	# Murals on the long walls above the galleries: a whoop, a comet, stars, a grinning ghost.
	var ring = Basis.IDENTITY
	for side in [-1.0, 1.0]:
		var z = side * (NZ_ - 0.04)
		var yaw = 0.0 if side < 0.0 else PI
		var b = Basis(Vector3.UP, yaw)
		# The whoop: four prop rings and a cross.
		var wc = Vector3(-12.0 * side, 7.6, z)
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				lamps.torus("tape", wc + b * Vector3(sx * 0.95, sy * 0.95, 0), b, 0.7, 0.06, LIME if side < 0.0 else AQUA, 20, 4)
		for a in [PI * 0.25, -PI * 0.25]:
			lamps.box("tape", wc, Vector3(2.9, 0.12, 0.03), LEMON, b * Basis(Vector3(0, 0, 1), a), 1.0)
		lamps.torus("tape", wc, b, 0.3, 0.07, HOTPINK, 12, 4)
		# The comet: a ball and three streaks.
		var cc = Vector3(8.0 * side, 8.0, z)
		lamps.sphere("tape", cc, 0.45, TANGERINE, 10, 5, Vector3(1, 1, 0.1))
		for i in 3:
			lamps.box("tape", cc + b * Vector3(-1.6 - i * 0.25, 0.45 - i * 0.42, 0), Vector3(2.4 - i * 0.3, 0.08, 0.03), [LEMON, TANGERINE, HOTPINK][i], b * Basis(Vector3(0, 0, 1), -0.25), 1.0)
		# Stars.
		for i in 9:
			var sc = Vector3((-22.0 + i * 5.3) * side, 5.6 + (i * 37 % 5) * 1.15, z)
			for a in [0.0, PI * 0.5, PI * 0.25, -PI * 0.25]:
				lamps.box("tape", sc, Vector3(0.5 if absf(a) < 0.1 or absf(a - PI * 0.5) < 0.1 else 0.3, 0.05, 0.03), [LEMON, AQUA, HOTPINK, VIOLET][i % 4], b * Basis(Vector3(0, 0, 1), a), 1.0)
		# The ghost: an arch, two eyes and a grin.
		var gc = Vector3(19.0 * side, 6.6, z)
		lamps.torus("tape", gc + Vector3(0, 0.5, 0), b, 0.9, 0.06, AQUA, 16, 4, 0.0, PI)
		for sx in [-1.0, 1.0]:
			lamps.box("tape", gc + b * Vector3(sx * 0.9, -0.2, 0), Vector3(0.12, 1.4, 0.03), AQUA, b, 1.0)
			lamps.sphere("tape", gc + b * Vector3(sx * 0.35, 0.6, 0), 0.14, LEMON, 8, 4, Vector3(1, 1.3, 0.1))
		lamps.torus("tape", gc + Vector3(0, 0.25, 0), b, 0.4, 0.045, HOTPINK, 10, 4, PI, PI)
		for i in 4:
			lamps.torus("tape", gc + b * Vector3(-0.675 + i * 0.45, -0.9, 0), b, 0.225, 0.05, AQUA, 8, 4, PI, PI)
	# Targets on the back wall of each base, and hazard stripes round each gate.
	for side in [-1.0, 1.0]:
		var bx = Basis(Vector3.UP, PI * 0.5 * (1.0 if side < 0.0 else -1.0))
		var col = RED_Z if side < 0.0 else BLUE_Z
		for z in [-9.0, 9.0]:
			for r in [0.3, 0.75, 1.2]:
				lamps.torus("tape", Vector3(side * (NX_ - 0.04), 6.2, z), bx, r, 0.05, col if r != 0.75 else Color(1, 1, 1), 20, 4)
	# A little haze in the air: two faint sheets that the beams and the tape shine through.
	for y in [1.0, 5.4]:
		lamps.quad("shaft", Vector3(-NX_, y, -NZ_), Vector3(NX_, y, -NZ_), Vector3(NX_, y, NZ_), Vector3(-NX_, y, NZ_), Vector3.UP, Color(0.35, 0.2, 0.8, 0.035))


## Nothing but the tubes' purple wash (dogfight.gd's ambient, set in build()) and one faint light to give the
## black shapes some form: everything that matters here glows by itself.
func _lights() -> void:
	var l = DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-64, 24, 0)
	l.light_energy = 0.22
	l.light_color = Color(0.6, 0.4, 1.0)
	l.shadow_enabled = false
	l.light_cull_mask = Kit.LAYER
	l.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	root.add_child(l)
	lights.append([l, 0.22])
