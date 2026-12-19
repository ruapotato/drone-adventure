extends RefCounted
## House kits for Sutherlin: single-storey ranch houses, older two-storey
## farmhouses, craftsman bungalows and storey-and-a-half capes, each with a
## garage or carport, porch, chimney and windows, in varied colours and
## materials (features/indoor/builder.gd + indoor_surface.gdshader: lap
## siding, board and batten, brick, shingles, painted trim...).
##
## Frame (xb.gd): floor at y = 0, body centred on the origin, front (street)
## toward +z, x along the street. Real scale. Most houses are closed shells
## that collide through a handful of big boxes; the enterable ones ("enter"
## set) get real openings, rooms, furniture, a hidden crystal and a secret.
##
## build() returns {"crystals": [[id, local pos, value, scale, note]],
## "secret": local pos or null, "gaps": [gap dicts, local], "probe": AABB,
## "openings": [[centre, normal, half w, half h, name]] (for clearance tests),
## "porch": local pos for a townsperson, "interior": AABB, "interior_local":
## the same box in the house's own frame (houses stand at any angle)}.

const XB = preload("res://features/town/xb.gd")
const Kit = preload("res://features/poi/poi_kit.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const Builder = preload("res://features/indoor/builder.gd")
const Furniture = preload("res://features/wanted/furniture.gd")

const WALLS := ["#f2efe6", "#efe3c4", "#e9d98f", "#a9bfa3", "#9fb8cc", "#b9b6ae", "#c8b28a", "#b7d1c2",
	"#7d8e9c", "#d9c3a5", "#8a9a72", "#e7c9b0", "#c26a4a"]
const TRIMS := ["#f7f5ef", "#efe8d6", "#ffffff", "#3b3f45", "#5b4636"]
const ROOFS := ["#3d3f42", "#5a4a3c", "#6b6f72", "#4a5a46", "#7b3a30", "#2f3133", "#6e5a48"]
const DOORS := ["#9b2d26", "#2f4a6b", "#2f5a3d", "#6b4a2e", "#1f2226", "#c8a24a", "#7a8a4a"]
const BRICKS := ["#8a4a3a", "#9a5b45", "#7b4434"]
const FOUND := Color("#8d8a82")
const CONCRETE := Color("#a6a39b")
const GLASS := Color("#24303a")
const GLASS_LIT := Color("#ffd28a")
const STEEL := Color("#7d8790")
const DARK := Color("#2b2b2b")
const WOOD := Color("#9a6a43")
const WOOD_D := Color("#5b3a29")
const FLOOR := Color("#b08a5a")
const CEIL := Color("#f2efe6")
const CARPET := Color("#9c8f7a")
const TILE := Color("#c9cbc4")
const SOFA := Color("#5b6f8f")
const SOFA_B := Color("#8a5a3a")
const RUG := Color("#a8453c")
const WHITE := Color("#f0efe9")
const FRIDGE := Color("#e4e8ea")
const BLANKET := Color("#5a7fb0")
const CARDBOARD := Color("#b88b56")
const LAMP := Color("#ffe6a8")
const DOG_BED := Color("#7a4a8a")
const TOOLS := Color("#c0392b")
const GREEN := Color("#4f8a3a")

## Night windows use the "night" surface (town.gd swaps in an emissive
## material): dark glass by day, warm light after dusk.
const NIGHT := "night"


static func kinds(b) -> void:
	var k = {
		FOUND: b.K_STONE, CONCRETE: b.K_CONCRETE, GLASS: b.K_PLAIN, GLASS_LIT: b.K_PLAIN, STEEL: b.K_METAL,
		DARK: b.K_PLAIN, WOOD: b.K_PLANKS, WOOD_D: b.K_WOOD, FLOOR: b.K_PLANKS, CEIL: b.K_PLASTER,
		CARPET: b.K_FABRIC, TILE: b.K_TILE, SOFA: b.K_FABRIC, SOFA_B: b.K_FABRIC, RUG: b.K_FABRIC,
		WHITE: b.K_PLAIN, FRIDGE: b.K_PAINTED_METAL, BLANKET: b.K_FABRIC, CARDBOARD: b.K_CARDBOARD,
		DOG_BED: b.K_FABRIC, TOOLS: b.K_PAINTED_METAL, GREEN: b.K_PLAIN,
	}
	for c in TRIMS:
		k[Color(c)] = b.K_PAINTED_WOOD
	for c in ROOFS:
		k[Color(c)] = b.K_SHINGLE
	for c in DOORS:
		k[Color(c)] = b.K_PAINTED_WOOD
	for c in BRICKS:
		k[Color(c)] = b.K_BRICK
	for kind in [b.K_CLAPBOARD, b.K_SIDING, b.K_PLASTER, b.K_SHINGLE]:
		for c in WALLS:
			k[wall_color(c, kind)] = kind
	for kk in k:
		b.kinds[kk] = k[kk]


## The same paint in a different material is a slightly different Color, so
## the builder's Color -> kind map can tell them apart.
static func wall_color(hex: String, kind: int) -> Color:
	var c = Color(hex)
	c.b = clampf(c.b + kind * 0.0021, 0.0, 1.0)
	return c


## Look of one house from its seed.
static func style(h: Dictionary) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = int(h.rng_seed)
	var siding = [15, 15, 15, 1, 14][rng.randi() % 5]    # clapboard mostly, some board-and-batten / stucco
	if h.kit == "farm":
		siding = 15
	var wall_hex = WALLS[rng.randi() % WALLS.size()]
	if h.kit == "farm" and rng.randf() < 0.6:
		wall_hex = ["#f2efe6", "#efe3c4", "#e9d98f"][rng.randi() % 3]
	return {
		"wall": wall_color(wall_hex, siding), "siding": siding,
		"trim": Color(TRIMS[rng.randi() % 3] if rng.randf() < 0.8 else TRIMS[3 + rng.randi() % 2]),
		"roof": Color(ROOFS[rng.randi() % ROOFS.size()]),
		"door": Color(DOORS[rng.randi() % DOORS.size()]),
		"brick": Color(BRICKS[rng.randi() % BRICKS.size()]),
		"wainscot": h.kit == "ranch" and rng.randf() < 0.45,
		"shutters": rng.randf() < 0.45,
		"shutter": Color(DOORS[rng.randi() % DOORS.size()]),
		"chimney": rng.randf() < 0.75,
		"lit": rng.randf(),
		"rng": rng,
	}


# =====================================================================================
# Entry
# =====================================================================================

## x: XB in the house frame. h: town_layout.house_plan(). found: foundation
## depth below the floor. gl: local position of the garage centre (x, z).
static func build(x, h: Dictionary, found: float, garage_local: Vector3) -> Dictionary:
	kinds(x.b)
	var st = style(h)
	var out = {"crystals": [], "secret": null, "gaps": [], "probe": null, "openings": [], "porch": Vector3(0, 0, h.d * 0.5 + 1.2),
		"interior": null, "secret_hint": ""}
	var enter = str(h.enter) != ""
	var xc = x.at(Transform3D.IDENTITY)
	xc.collide_default = enter
	match h.kit:
		"ranch":
			_ranch(xc, h, st, found, out)
		"farm":
			_farm(xc, h, st, found, out)
		"bungalow":
			_bungalow(xc, h, st, found, out)
		_:
			_cape(xc, h, st, found, out)
	_garage(x, h, st, found, garage_local, out)
	out["gl"] = garage_local
	if enter:
		_interior(x, h, st, out)
	return out


# =====================================================================================
# Shared pieces
# =====================================================================================

## An invisible collision box (closed shells collide through a few of these).
static func col_box(x, center: Vector3, size: Vector3) -> CollisionShape3D:
	if x.b.body == null:
		return null
	var cs = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.transform = x.base * Transform3D(Basis(), center)
	x.b.body.add_child(cs)
	return cs


## Collision for a triangular gable end (gable_end_x / gable_end_z strips
## only draw: a strip each would be a dozen boxes): one prism per convex
## piece of the triangle minus the window holes. along_x: the gable stands
## in the plane x = `plane` (it spans z), else in the plane z = `plane`.
## holes: [a0, a1, y0, y1] along the wall. Gable ends used to have no
## collision at all: the drone flew straight through them into the roof.
static func gable_col(x, along_x: bool, plane: float, c: float, half: float, eave: float, ridge: float, t: float, holes := []) -> void:
	var body = x.b.body
	if body == null or half <= 0.05 or ridge - eave <= 0.05:
		return
	var tri = PackedVector2Array([Vector2(c - half, eave), Vector2(c + half, eave), Vector2(c, ridge)])
	var pieces = [tri]
	for hh in holes:
		var a0 = float(hh[0])
		var a1 = float(hh[1])
		var y0 = float(hh[2])
		var y1 = float(hh[3])
		var big = half + 2.0
		var cuts = [
			PackedVector2Array([Vector2(c - big, eave - 1.0), Vector2(a0, eave - 1.0), Vector2(a0, ridge + 1.0), Vector2(c - big, ridge + 1.0)]),
			PackedVector2Array([Vector2(a1, eave - 1.0), Vector2(c + big, eave - 1.0), Vector2(c + big, ridge + 1.0), Vector2(a1, ridge + 1.0)]),
			PackedVector2Array([Vector2(a0, eave - 1.0), Vector2(a1, eave - 1.0), Vector2(a1, y0), Vector2(a0, y0)]),
			PackedVector2Array([Vector2(a0, y1), Vector2(a1, y1), Vector2(a1, ridge + 1.0), Vector2(a0, ridge + 1.0)])]
		var next = []
		for pc in pieces:
			for ct in cuts:
				for q in Geometry2D.intersect_polygons(pc, ct):
					if q.size() >= 3:
						next.append(q)
		pieces = next
	for pc in pieces:
		var pts = PackedVector3Array()
		for q in pc:
			for o in [-t * 0.5, t * 0.5]:
				pts.append(x.base * (Vector3(plane + o, q.y, q.x) if along_x else Vector3(q.x, q.y, plane + o)))
		var sh = ConvexPolygonShape3D.new()
		sh.points = pts
		var cs = CollisionShape3D.new()
		cs.shape = sh
		body.add_child(cs)


## A closed window on the wall plane z = zw (normal sign nz = +1 front / -1
## back): glass, frame, sill, muntins, optional shutters.
static func win_z(x, zw: float, nz: float, cx: float, y0: float, y1: float, wdt: float, st: Dictionary, lit := false, collide := false) -> void:
	var t = st.trim
	var x0 = cx - wdt * 0.5
	var x1 = cx + wdt * 0.5
	var zo = zw + nz * 0.11
	# `collide` = an enterable shell: the wall has a real hole here. Then the
	# breakable pane IS the glass (drawn and solid until broken, then really
	# open: features/wanted/breakable.gd). Baked glass here used to stay put
	# after a break: still solid (you couldn't get in) and still drawn from
	# inside. Closed shells keep the cheap baked glass over a solid wall.
	if not collide:
		x.cube(x0, x1, y0, y1, zo - 0.02, zo + 0.02, GLASS_LIT if lit else GLASS, false, NIGHT if lit else "solid")
	var zf = zw + nz * 0.13
	x.cube(x0 - 0.09, x1 + 0.09, y1, y1 + 0.1, zf - 0.04, zf + 0.04, t, false)
	x.cube(x0 - 0.09, x1 + 0.09, y0 - 0.08, y0, zf - 0.07, zf + 0.07, t, false)
	x.cube(x0 - 0.09, x0, y0, y1, zf - 0.04, zf + 0.04, t, false)
	x.cube(x1, x1 + 0.09, y0, y1, zf - 0.04, zf + 0.04, t, false)
	x.cube(cx - 0.025, cx + 0.025, y0, y1, zf - 0.02, zf + 0.02, t, false)
	x.cube(x0, x1, (y0 + y1) * 0.5 - 0.025, (y0 + y1) * 0.5 + 0.025, zf - 0.02, zf + 0.02, t, false)
	if st.shutters and wdt < 1.6:
		for sx in [x0 - 0.52, x1 + 0.1]:
			x.cube(sx, sx + 0.42, y0, y1, zf - 0.03, zf + 0.03, st.shutter, false)
	# Breakable pane (features/wanted) over the glass, and now and then a
	# flower pot on a ground-floor front sill.
	var pane_b = Basis() if nz > 0.0 else Basis(Vector3.UP, PI)
	var opts = {"ctx": "window", "half": Vector3(wdt * 0.5, (y1 - y0) * 0.5, 0.06)}
	if collide:
		opts["visual"] = true
		opts["solid"] = true
		if lit:
			opts["color"] = Color(1.0, 0.86, 0.6)
	Breakable.add(x, "window", Transform3D(pane_b, Vector3(cx, (y0 + y1) * 0.5, zo)), opts)
	if nz > 0.0 and y0 < 1.5 and int(absf(cx * 13.0 + y0 * 7.0 + zw * 3.0)) % 3 == 0:
		Breakable.add(x, "pot", Transform3D(Basis(Vector3.UP, cx), Vector3(cx + wdt * 0.25, y0, zw + nz * 0.24)), {"ctx": "outdoor"})


## The same on a wall plane x = xw (side walls), normal sign nx.
static func win_x(x, xw: float, nx: float, cz: float, y0: float, y1: float, wdt: float, st: Dictionary, lit := false, collide := false) -> void:
	var w = x.at(Transform3D(Basis(Vector3.UP, nx * PI * 0.5), Vector3(xw, 0, 0)))
	w.collide_default = x.collide_default
	# In that frame the wall plane is z = 0 with +z outward; local x = -nx * world z.
	win_z(w, 0.0, 1.0, -nx * cz, y0, y1, wdt, st, lit, collide)


## A window in the gable end at x = sx * w/2: the gable wall gets a real
## hole there (exterior and interior faces; it collides on enterable houses)
## and the breakable pane is the glass, solid until broken, then open.
static func _gable_win(x, sx: float, w: float, d: float, eave: float, ridge: float, cz: float, y0: float, y1: float,
		wdt: float, st: Dictionary, lit: bool, enter: bool) -> void:
	var holes = [[cz - wdt * 0.5, cz + wdt * 0.5, y0, y1]]
	x.gable_end_x(sx * (w * 0.5 - 0.1), 0.0, d * 0.5, eave, ridge, 0.2, st.wall, true if enter else false, holes)
	if not enter:
		gable_col(x, true, sx * (w * 0.5 - 0.1), 0.0, d * 0.5, eave, ridge, 0.2, holes)
	win_x(x, sx * (w * 0.5 - 0.1), sx, cz, y0, y1, wdt, st, lit, true)


## Corner boards and an eave fascia around a w x d box with eaves at `eave`.
static func trim_box(x, w: float, d: float, eave: float, st: Dictionary) -> void:
	for cx in [-w * 0.5 - 0.06, w * 0.5 + 0.06]:
		for cz in [-d * 0.5 - 0.06, d * 0.5 + 0.06]:
			x.cube(cx - 0.07, cx + 0.07, 0.0, eave, cz - 0.07, cz + 0.07, st.trim, false)


## Foundation: concrete / stone skirt from below ground to the floor. (Its
## top used to stand 6 cm proud, over the whole footprint: every enterable
## house showed the foundation's stone instead of its floorboards.)
static func foundation(x, w: float, d: float, found: float, col := FOUND) -> void:
	x.cube(-w * 0.5 - 0.08, w * 0.5 + 0.08, -found, 0.0, -d * 0.5 - 0.08, d * 0.5 + 0.08, col, true)


static func chimney(x, cx: float, cz: float, y0: float, top: float, st: Dictionary) -> void:
	x.cube(cx - 0.38, cx + 0.38, y0, top, cz - 0.38, cz + 0.38, st.brick, false)
	col_box(x, Vector3(cx, (y0 + top) * 0.5 + 0.06, cz), Vector3(0.82, top - y0 + 0.12, 0.82))
	x.cube(cx - 0.44, cx + 0.44, top, top + 0.12, cz - 0.44, cz + 0.44, CONCRETE, false)
	x.cube(cx - 0.2, cx + 0.2, top + 0.12, top + 0.2, cz - 0.2, cz + 0.2, DARK, false)


## Front door (closed) with frame on the plane z = zw.
static func door_z(x, zw: float, cx: float, st: Dictionary, wdt := 0.95, hgt := 2.1) -> void:
	x.cube(cx - wdt * 0.5, cx + wdt * 0.5, 0.05, hgt, zw + 0.08, zw + 0.13, st.door, false)
	x.cube(cx - wdt * 0.5 - 0.1, cx + wdt * 0.5 + 0.1, hgt, hgt + 0.12, zw + 0.1, zw + 0.17, st.trim, false)
	for sx in [cx - wdt * 0.5 - 0.1, cx + wdt * 0.5]:
		x.cube(sx, sx + 0.1, 0.05, hgt, zw + 0.1, zw + 0.17, st.trim, false)
	x.cube(cx + wdt * 0.3, cx + wdt * 0.38, 1.0, 1.08, zw + 0.13, zw + 0.18, Color("#c8b060"), false)


## Steps from the floor down to the ground in front of z = z0 (toward +z).
## Returns the z of the bottom step's front edge.
static func steps(x, cx: float, wdt: float, z0: float, found: float) -> float:
	var n = clampi(int(ceil(found / 0.2)), 1, 4)
	for k in n:
		x.cube(cx - wdt * 0.5, cx + wdt * 0.5, -found, -0.18 * k + 0.05, z0 + k * 0.3, z0 + (k + 1) * 0.3, CONCRETE, true)
	return z0 + n * 0.3


## The porch's footprint (with its steps and roof) and the foot of its
## steps, for the yard (the front walk meets the steps, the picket fence
## leaves the porch alone) and for the wings of the real footprint (none is
## built through the porch: town.gd).
static func _porch_out(out: Dictionary, x0: float, x1: float, z0: float, z1: float, step_x: float, step_z: float) -> void:
	out["porch_rect"] = [x0, x1, z0, z1]
	out["steps"] = Vector3(step_x, 0.0, step_z)


# =====================================================================================
# Kits
# =====================================================================================

static func _walls_closed(x, w: float, d: float, eave: float, st: Dictionary) -> void:
	var c = st.wall
	x.cube(-w * 0.5, w * 0.5, 0.0, eave, d * 0.5 - 0.2, d * 0.5, c, false)
	x.cube(-w * 0.5, w * 0.5, 0.0, eave, -d * 0.5, -d * 0.5 + 0.2, c, false)
	x.cube(-w * 0.5, -w * 0.5 + 0.2, 0.0, eave, -d * 0.5 + 0.2, d * 0.5 - 0.2, c, false)
	x.cube(w * 0.5 - 0.2, w * 0.5, 0.0, eave, -d * 0.5 + 0.2, d * 0.5 - 0.2, c, false)
	x.cube(-w * 0.5 + 0.2, w * 0.5 - 0.2, eave - 0.12, eave, -d * 0.5 + 0.2, d * 0.5 - 0.2, CEIL, false)
	col_box(x, Vector3(0, eave * 0.5, 0), Vector3(w, eave, d))


## Every house's walls have real openings: a hole for the front door (the
## leaf stands open, swung inside) and one for each window, glazed with a
## breakable pane (features/wanted: solid until broken, then open), a warm
## curtain behind the lit ones (the night glow), a floor and a ceiling.
## The walls only draw here; the house collides as one box until the drone
## comes close, then town.gd swaps in the real walls and an interior
## (interior(), built on demand). op: {"door": [x, width, height], "front" /
## "back" / "left" / "right": [[centre, y0, y1, width, lit]], "upper": first
## floor height of a two-storey house}.
static func _open_walls(x, h: Dictionary, st: Dictionary, w: float, d: float, eave: float, op: Dictionary, out: Dictionary) -> void:
	var c = st.wall
	var holes = {"front": [], "back": [], "left": [], "right": []}
	var dr: Array = op.door
	holes.front.append([dr[0] - dr[1] * 0.5, dr[0] + dr[1] * 0.5, 0.0, dr[2]])
	for k in ["front", "back", "left", "right"]:
		for g in op.get(k, []):
			holes[k].append([g[0] - g[3] * 0.5, g[0] + g[3] * 0.5, g[1], g[2]])
	x.wall_x(d * 0.5 - 0.1, -w * 0.5, w * 0.5, 0.0, eave, 0.2, holes.front, c, false)
	x.wall_x(-d * 0.5 + 0.1, -w * 0.5, w * 0.5, 0.0, eave, 0.2, holes.back, c, false)
	x.wall_z(-w * 0.5 + 0.1, -d * 0.5 + 0.2, d * 0.5 - 0.2, 0.0, eave, 0.2, holes.left, c, false)
	x.wall_z(w * 0.5 - 0.1, -d * 0.5 + 0.2, d * 0.5 - 0.2, 0.0, eave, 0.2, holes.right, c, false)
	var walls = {"front": Transform3D(Basis(), Vector3(0, 0, d * 0.5 - 0.1)),
		"back": Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -d * 0.5 + 0.1)),
		"left": Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-w * 0.5 + 0.1, 0, 0)),
		"right": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(w * 0.5 - 0.1, 0, 0))}
	for k in walls:
		var wx = x.at(walls[k])
		wx.collide_default = false
		for g in op.get(k, []):
			# In the wall's own frame +z is outward and x runs left to right
			# seen from outside (the side walls' z axis maps to -x / +x).
			var cx = -float(g[0]) if k in ["back", "right"] else float(g[0])
			win_z(wx, 0.0, 1.0, cx, g[1], g[2], g[3], st, g[4], true)
			if g[4]:
				# The night glow: a curtain that only shows after dusk and from a
				# distance (alpha 0 = "curtain" to town_night.gdshader), so by
				# day and from close by you see the room behind the glass.
				wx.cube(cx - g[3] * 0.5, cx + g[3] * 0.5, g[1], g[2], -0.36, -0.33, Color(GLASS_LIT, 0.0), false, NIGHT)
	# Door: frame outside, the leaf open inside on its hinge.
	var zf = d * 0.5
	var dx = float(dr[0])
	var dw = float(dr[1])
	var dh = float(dr[2])
	x.cube(dx - dw * 0.5 - 0.1, dx + dw * 0.5 + 0.1, dh, dh + 0.12, zf + 0.0, zf + 0.07, st.trim, false)
	for sx in [dx - dw * 0.5 - 0.1, dx + dw * 0.5]:
		x.cube(sx, sx + 0.1, 0.05, dh, zf + 0.0, zf + 0.07, st.trim, false)
	var hinge = Vector3(dx - dw * 0.5 + 0.03, 0.0, zf - 0.22)
	var ang = deg_to_rad(78.0)
	x.box(Vector3(dw - 0.04, dh - 0.06, 0.05), hinge + Vector3(cos(ang), 0, -sin(ang)) * (dw * 0.5 - 0.02) + Vector3(0, dh * 0.5, 0),
		st.door, Vector3(0, 78.0, 0), false)
	# Floor, ceiling (and the upstairs floor's edge seen through the windows).
	x.cube(-w * 0.5 + 0.2, w * 0.5 - 0.2, -0.05, 0.02, -d * 0.5 + 0.2, d * 0.5 - 0.2, FLOOR, false)
	x.cube(-w * 0.5 + 0.2, w * 0.5 - 0.2, eave - 0.14, eave - 0.12, -d * 0.5 + 0.2, d * 0.5 - 0.2, CEIL, false)
	if op.has("upper"):
		var uy = float(op.upper)
		x.slab(uy, uy + 0.15, -w * 0.5 + 0.2, w * 0.5 - 0.2, -d * 0.5 + 0.2, d * 0.5 - 0.2, [_stairwell(w, d)], FLOOR, false)
	var cs = col_box(x, Vector3(0, eave * 0.5, 0), Vector3(w, eave, d))
	if cs != null:
		cs.name = "hc_" + str(h.lot)
	out["shell"] = {"w": w, "d": d, "eave": eave, "holes": holes, "door": dr, "kit": h.kit, "upper": float(op.get("upper", 0.0)),
		"gside": float(h.garage.side) if h.garage.kind != "none" else 0.0}


## A wing of the real footprint (L / T / U shaped houses): a single-storey
## block against the body, its own gable roof and windows. x0..x1, z0..z1 in
## the house frame (front toward +z).
static func wing(x, h: Dictionary, x0: float, x1: float, z0: float, z1: float, found: float) -> void:
	var st = style(h)
	var w = x1 - x0
	var d = z1 - z0
	var cx = (x0 + x1) * 0.5
	var cz = (z0 + z1) * 0.5
	var eave = 2.6
	var wx = x.at(Transform3D(Basis(), Vector3(cx, 0, cz)))
	wx.collide_default = false
	wx.cube(-w * 0.5 - 0.06, w * 0.5 + 0.06, -found, 0.06, -d * 0.5 - 0.06, d * 0.5 + 0.06, FOUND, true)
	wx.cube(-w * 0.5, w * 0.5, 0.0, eave, -d * 0.5, d * 0.5, st.wall, false)
	wx.cube(-w * 0.5 - 0.05, -w * 0.5 + 0.05, 0.0, eave, d * 0.5 - 0.05, d * 0.5 + 0.05, st.trim, false)
	wx.cube(w * 0.5 - 0.05, w * 0.5 + 0.05, 0.0, eave, d * 0.5 - 0.05, d * 0.5 + 0.05, st.trim, false)
	if w >= d:
		var ridge = eave + minf(d * 0.3, 1.8)
		wx.gable_x(-w * 0.5, w * 0.5, 0.0, d * 0.5, eave, ridge, 0.35, 0.4, 0.12, st.roof, true)
		wx.gable_end_x(-w * 0.5 + 0.1, 0.0, d * 0.5, eave, ridge, 0.2, st.wall, false)
		wx.gable_end_x(w * 0.5 - 0.1, 0.0, d * 0.5, eave, ridge, 0.2, st.wall, false)
		gable_col(wx, true, -w * 0.5 + 0.1, 0.0, d * 0.5, eave, ridge, 0.2)
		gable_col(wx, true, w * 0.5 - 0.1, 0.0, d * 0.5, eave, ridge, 0.2)
	else:
		var ridge = eave + minf(w * 0.3, 1.8)
		wx.gable_z(-d * 0.5, d * 0.5, 0.0, w * 0.5, eave, ridge, 0.35, 0.4, 0.12, st.roof, true)
		wx.gable_end_z(d * 0.5 - 0.1, 0.0, w * 0.5, eave, ridge, 0.2, st.wall, false)
		wx.gable_end_z(-d * 0.5 + 0.1, 0.0, w * 0.5, eave, ridge, 0.2, st.wall, false)
		gable_col(wx, false, d * 0.5 - 0.1, 0.0, w * 0.5, eave, ridge, 0.2)
		gable_col(wx, false, -d * 0.5 + 0.1, 0.0, w * 0.5, eave, ridge, 0.2)
	# Windows on the outer faces (not the one against the body).
	var bw = float(h.w)
	var bd = float(h.d)
	var faces = ["front", "left", "right"]
	if z1 <= -bd * 0.5 + 0.3:
		faces = ["back", "left", "right"]
	elif x0 >= bw * 0.5 - 0.3:
		faces = ["right", "front", "back"]
	elif x1 <= -bw * 0.5 + 0.3:
		faces = ["left", "front", "back"]
	for f in faces:
		var along = w if f in ["front", "back"] else d
		if along < 2.4:
			continue
		var n = maxi(1, int(along / 3.5))
		for k in n:
			var p = -along * 0.5 + along * (k + 0.5) / n
			var ww = minf(1.1, along / n - 0.7)
			match f:
				"front":
					win_z(wx, d * 0.5, 1.0, p, 1.0, 2.0, ww, st, st.lit > 0.6 and k == 0)
				"back":
					win_z(wx, -d * 0.5, -1.0, p, 1.0, 2.0, ww, st, false)
				"left":
					win_x(wx, -w * 0.5, -1.0, p, 1.0, 2.0, ww, st, false)
				"right":
					win_x(wx, w * 0.5, 1.0, p, 1.0, 2.0, ww, st, false)
	col_box(wx, Vector3(0, eave * 0.5, 0), Vector3(w, eave, d))


static func _stairwell(w: float, d: float) -> Array:
	return [w * 0.5 - 1.2, w * 0.5 - 0.2, -d * 0.5 + 0.6, d * 0.5 - 1.4]


## The inside of a house, built on demand when the drone comes close
## (town.gd): collision for the real walls with their openings (the shell
## already draws them), the floor and ceiling (two-storey houses: the
## upstairs floor and the stairs), then the household's rooms, furniture,
## clutter, stash and secret: features/town/home_kit.gd, different in every
## house. x: an XB on the interior's own builder, in the house frame.
## finds: {"stash": {} or town_finds.house_stash(), "oneoff": {} or a
## town_finds ONEOFFS entry}. Returns home_kit.furnish()'s info.
static func interior(x, h: Dictionary, sh: Dictionary, finds := {}) -> Dictionary:
	var w: float = sh.w
	var d: float = sh.d
	var eave: float = sh.eave
	var holes: Dictionary = sh.holes
	var body = x.b.body
	var walls = [[Transform3D(Basis(), Vector3(0, 0, d * 0.5 - 0.1)), -w * 0.5, w * 0.5, holes.front],
		[Transform3D(Basis(), Vector3(0, 0, -d * 0.5 + 0.1)), -w * 0.5, w * 0.5, holes.back],
		[Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(-w * 0.5 + 0.1, 0, 0)), -d * 0.5 + 0.2, d * 0.5 - 0.2, holes.left],
		[Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(w * 0.5 - 0.1, 0, 0)), -d * 0.5 + 0.2, d * 0.5 - 0.2, holes.right]]
	for wl in walls:
		for r in Builder.subtract_rects(wl[1], wl[2], 0.0, eave, wl[3]):
			var xf: Transform3D = x.base * wl[0]
			var cs = CollisionShape3D.new()
			var bs = BoxShape3D.new()
			bs.size = Vector3(r[1] - r[0], r[3] - r[2], 0.2)
			cs.shape = bs
			cs.transform = Transform3D(xf.basis, xf * Vector3((r[0] + r[1]) * 0.5, (r[2] + r[3]) * 0.5, 0.0))
			body.add_child(cs)
	col_box(x, Vector3(0, -0.04, 0), Vector3(w - 0.4, 0.08, d - 0.4))
	col_box(x, Vector3(0, eave - 0.07, 0), Vector3(w, 0.14, d))
	var dr: Array = sh.door
	var ang = deg_to_rad(78.0)
	var hinge = Vector3(float(dr[0]) - float(dr[1]) * 0.5 + 0.03, 0.0, d * 0.5 - 0.22)
	var leaf = Transform3D(Basis(Vector3.UP, ang), hinge + Vector3(cos(ang), 0, -sin(ang)) * (float(dr[1]) * 0.5 - 0.02) + Vector3(0, float(dr[2]) * 0.5, 0))
	var lc = CollisionShape3D.new()
	var lb = BoxShape3D.new()
	lb.size = Vector3(float(dr[1]) - 0.04, float(dr[2]) - 0.06, 0.05)
	lc.shape = lb
	lc.transform = x.base * leaf
	body.add_child(lc)
	# Two-storey houses: the upstairs floor (with a stairwell) and stairs.
	if float(sh.upper) > 0.0:
		var uy = float(sh.upper)
		var stair = _stairwell(w, d)
		col_box(x, Vector3((-w * 0.5 + 0.2 + stair[0]) * 0.5, uy + 0.075, 0), Vector3(stair[0] - (-w * 0.5 + 0.2), 0.15, d - 0.4))
		# (The floor beyond both ends of the stairwell drew but did not collide.)
		col_box(x, Vector3((stair[0] + w * 0.5 - 0.2) * 0.5, uy + 0.075, (-d * 0.5 + 0.2 + stair[2]) * 0.5),
			Vector3(w * 0.5 - 0.2 - stair[0], 0.15, stair[2] - (-d * 0.5 + 0.2)))
		col_box(x, Vector3((stair[0] + w * 0.5 - 0.2) * 0.5, uy + 0.075, (stair[3] + d * 0.5 - 0.2) * 0.5),
			Vector3(w * 0.5 - 0.2 - stair[0], 0.15, d * 0.5 - 0.2 - stair[3]))
		var n = 12
		for i in n:
			var z_hi = stair[3] - i * (stair[3] - stair[2]) / n
			var top = (i + 1) * uy / n
			x.cube(stair[0], stair[1], top - 0.05, top, z_hi - (stair[3] - stair[2]) / n - 0.02, z_hi, WOOD, true)
	return load("res://features/town/home_kit.gd").furnish(x, h, sh, finds)


static func _ranch(x, h: Dictionary, st: Dictionary, found: float, out: Dictionary) -> void:
	var w: float = h.w
	var d: float = h.d
	var rng: RandomNumberGenerator = st.rng
	var eave = 2.75
	var ridge = eave + rng.randf_range(1.35, 1.8)
	var enter = str(h.enter) != ""
	foundation(x, w, d, found)
	var door_x = -w * 0.18
	if not enter:
		var gs = float(h.garage.side) if h.garage.kind != "none" else 0.0
		var op = {"door": [door_x, 0.95, 2.1], "front": [[w * 0.2, 0.8, 2.1, 2.2, st.lit > 0.3], [-w * 0.4, 1.0, 2.0, 1.1, st.lit > 0.6]],
			"back": [[-w * 0.3, 1.0, 2.0, 1.3, st.lit > 0.5], [w * 0.25, 1.0, 2.0, 1.3, st.lit > 0.5]], "left": [], "right": []}
		if w > 13.0:
			op.front.append([w * 0.42, 1.0, 2.0, 1.0, false])
		if gs >= 0.0:
			op.left.append([0.0, 1.0, 2.0, 1.2, st.lit > 0.7])
		if gs <= 0.0:
			op.right.append([0.0, 1.0, 2.0, 1.2, st.lit > 0.7])
		_open_walls(x, h, st, w, d, eave, op, out)
	if st.wainscot:
		# Below the lowest front window sill (0.8 m): it used to cover the
		# bottom of the enterable picture-window hole.
		x.cube(-w * 0.5 - 0.04, w * 0.5 + 0.04, 0.0, 0.7, d * 0.5 - 0.02, d * 0.5 + 0.06, st.brick, false)
	trim_box(x, w, d, eave, st)
	# Roof: low gable along the house, with fascia boards and a hip-ish look
	# from the deep overhang.
	x.gable_x(-w * 0.5, w * 0.5, 0.0, d * 0.5, eave, ridge, 0.55, 0.6, 0.14, st.roof, true)
	x.gable_end_x(-w * 0.5 + 0.1, 0.0, d * 0.5, eave, ridge, 0.2, st.wall, false)
	x.gable_end_x(w * 0.5 - 0.1, 0.0, d * 0.5, eave, ridge, 0.2, st.wall, false)
	gable_col(x, true, -w * 0.5 + 0.1, 0.0, d * 0.5, eave, ridge, 0.2)
	gable_col(x, true, w * 0.5 - 0.1, 0.0, d * 0.5, eave, ridge, 0.2)
	x.cube(-w * 0.5 - 0.6, w * 0.5 + 0.6, ridge + 0.02, ridge + 0.14, -0.12, 0.12, st.roof, false)
	for sz in [-1.0, 1.0]:
		var zf = sz * (d * 0.5 + 0.6)
		x.cube(-w * 0.5 - 0.6, w * 0.5 + 0.6, eave - 0.2, eave - 0.02, zf - 0.04, zf + 0.04, st.trim, true)
	# Front: door off-centre, a big picture window, two smaller windows
	# (real openings: _open_walls).
	var zf = d * 0.5
	# Stoop with a small roof on two posts.
	x.cube(door_x - 1.1, door_x + 1.1, -found, 0.05, zf, zf + 1.5, CONCRETE, true)
	var sz = steps(x, door_x, 1.6, zf + 1.5, maxf(found - 0.3, 0.2))
	for px in [door_x - 1.0, door_x + 1.0]:
		x.cube(px - 0.07, px + 0.07, 0.05, eave - 0.15, zf + 1.35, zf + 1.49, st.trim, true)
	# ... and the roof on them (the posts used to hold up nothing): a small
	# front gable tucked under the main eave, a header beam, a trim gable end.
	var py = eave - 0.15
	x.cube(door_x - 1.07, door_x + 1.07, py - 0.14, py, zf + 1.33, zf + 1.51, st.trim, false)
	x.gable_z(zf + 0.05, zf + 1.5, door_x, 1.15, py, py + 0.6, 0.15, 0.12, 0.1, st.roof, true)
	x.gable_end_z(zf + 1.44, door_x, 1.07, py, py + 0.6, 0.08, st.trim, false)
	if st.chimney:
		chimney(x, w * 0.3, -d * 0.18, eave - 0.1, ridge + 0.9, st)
	out.porch = Vector3(door_x + 0.6, 0.05, zf + 0.9)
	_porch_out(out, door_x - 1.3, door_x + 1.3, zf, sz, door_x, sz)


static func _farm(x, h: Dictionary, st: Dictionary, found: float, out: Dictionary) -> void:
	var w: float = h.w
	var d: float = h.d
	var rng: RandomNumberGenerator = st.rng
	var eave = 5.6
	var ridge = eave + rng.randf_range(2.8, 3.4)
	var enter = str(h.enter) != ""
	foundation(x, w, d, found + 0.3)
	if not enter:
		var gs = float(h.garage.side) if h.garage.kind != "none" else 0.0
		var op = {"door": [0.0, 1.0, 2.2], "front": [[0.0, 3.5, 4.9, 0.9, false]], "back": [], "left": [], "right": [], "upper": 2.75}
		for sx in [-1.0, 1.0]:
			op.front.append([sx * w * 0.3, 0.8, 2.3, 1.0, st.lit > 0.4])
			op.front.append([sx * w * 0.3, 3.5, 4.9, 0.9, st.lit > 0.7])
			var side = op.left if sx < 0.0 else op.right
			if gs == 0.0 or signf(gs) != sx:
				side.append([0.0, 0.9, 2.3, 1.0, false])
			side.append([0.0, 3.5, 4.9, 0.9, st.lit > 0.8])
		for k in [-0.25, 0.25]:
			op.back.append([w * k, 0.9, 2.3, 1.0, false])
			op.back.append([w * k, 3.5, 4.9, 0.9, false])
		_open_walls(x, h, st, w, d, eave, op, out)
	trim_box(x, w, d, eave, st)
	x.cube(-w * 0.5 - 0.06, w * 0.5 + 0.06, 2.75, 2.9, d * 0.5, d * 0.5 + 0.08, st.trim, false)
	x.cube(-w * 0.5 - 0.06, w * 0.5 + 0.06, 2.75, 2.9, -d * 0.5 - 0.08, -d * 0.5, st.trim, false)
	x.gable_x(-w * 0.5, w * 0.5, 0.0, d * 0.5, eave, ridge, 0.35, 0.45, 0.14, st.roof, true)
	# Attic window in each gable: a real hole in the gable wall (both faces),
	# the breakable pane is the glass (see _gable_win).
	for sx in [-1.0, 1.0]:
		_gable_win(x, sx, w, d, eave, ridge, 0.0, eave + 0.7, eave + 1.7, 0.8, st, false, enter)
	# Wraparound-ish front porch: deck, posts, railing, shed roof.
	var zf = d * 0.5
	var pd = 2.5
	x.cube(-w * 0.5 - 0.1, w * 0.5 + 0.1, -found, 0.0, zf, zf + pd, WOOD_D, true)
	x.cube(-w * 0.5, w * 0.5, -0.02, 0.02, zf + 0.05, zf + pd - 0.05, WOOD, false)
	var posts = maxi(3, int(w / 2.6) + 1)
	for k in posts:
		var px = -w * 0.5 + 0.15 + (w - 0.3) * k / (posts - 1)
		x.cube(px - 0.08, px + 0.08, 0.0, 2.75, zf + pd - 0.25, zf + pd - 0.09, st.trim, true)
	var door_x = 0.0
	for side in [-1.0, 1.0]:
		var xa = door_x + side * 0.9
		var xb = side * (w * 0.5 - 0.1)
		x.cube(minf(xa, xb), maxf(xa, xb), 0.85, 0.92, zf + pd - 0.2, zf + pd - 0.12, st.trim, false)
		var n = int(absf(xb - xa) / 0.14)
		for k in n:
			var bx = minf(xa, xb) + 0.07 + k * 0.14
			x.cube(bx - 0.02, bx + 0.02, 0.0, 0.86, zf + pd - 0.18, zf + pd - 0.14, st.trim, false)
		col_box(x, Vector3((xa + xb) * 0.5, 0.46, zf + pd - 0.16), Vector3(absf(xb - xa), 0.92, 0.08))
	x.box(Vector3(w + 0.5, 0.1, pd + 0.4), Vector3(0, 2.95, zf + pd * 0.5 + 0.1), st.roof, Vector3(-8.0, 0, 0), true)
	# A header beam along the post tops under the roof's front edge (seen
	# from the street the thin roof sheet alone read as no roof at all).
	x.cube(-w * 0.5 - 0.05, w * 0.5 + 0.05, 2.55, 2.71, zf + pd - 0.27, zf + pd - 0.07, st.trim, false)
	var sz = steps(x, door_x, 1.8, zf + pd, maxf(found, 0.2))
	if st.chimney:
		chimney(x, -w * 0.32, -0.6, eave, ridge + 0.8, st)
	out.porch = Vector3(w * 0.25, 0.02, zf + 1.2)
	_porch_out(out, -w * 0.5 - 0.3, w * 0.5 + 0.3, zf, sz, door_x, sz)


static func _bungalow(x, h: Dictionary, st: Dictionary, found: float, out: Dictionary) -> void:
	var w: float = h.w
	var d: float = h.d
	var rng: RandomNumberGenerator = st.rng
	var eave = 2.9
	var ridge = eave + rng.randf_range(1.9, 2.4)
	var enter = str(h.enter) != ""
	foundation(x, w, d, found + 0.25)
	if not enter:
		var op = {"door": [-w * 0.12, 0.95, 2.1], "front": [[w * 0.22, 0.9, 2.1, 1.6, st.lit > 0.35]],
			"back": [[w * 0.2, 1.0, 2.0, 1.2, false]], "left": [], "right": []}
		var gs = float(h.garage.side) if h.garage.kind != "none" else 0.0
		for sx in [-1.0, 1.0]:
			var side = op.left if sx < 0.0 else op.right
			side.append([d * 0.15, 0.9, 2.1, 1.1, st.lit > 0.75])
			if gs == 0.0 or signf(gs) != sx:
				side.append([-d * 0.3, 0.9, 2.1, 0.9, false])
		_open_walls(x, h, st, w, d, eave, op, out)
	trim_box(x, w, d, eave, st)
	# Front-facing gable (ridge runs front to back), deep eaves with brackets.
	x.gable_z(-d * 0.5, d * 0.5, 0.0, w * 0.5, eave, ridge, 0.5, 0.65, 0.14, st.roof, true)
	var gh = [[-0.6, 0.6, eave + 0.5, eave + 1.2]]
	x.gable_end_z(d * 0.5 - 0.1, 0.0, w * 0.5, eave, ridge, 0.2, st.wall, true if enter else false, gh)
	x.gable_end_z(-d * 0.5 + 0.1, 0.0, w * 0.5, eave, ridge, 0.2, st.wall, true if enter else false)
	if not enter:
		gable_col(x, false, d * 0.5 - 0.1, 0.0, w * 0.5, eave, ridge, 0.2, gh)
		gable_col(x, false, -d * 0.5 + 0.1, 0.0, w * 0.5, eave, ridge, 0.2)
	x.cube(-0.12, 0.12, ridge + 0.02, ridge + 0.14, -d * 0.5 - 0.5, d * 0.5 + 0.5, st.roof, false)
	win_z(x, d * 0.5 - 0.1, 1.0, 0.0, eave + 0.5, eave + 1.2, 1.2, st, false, true)
	for sx in [-1.0, 1.0]:
		for bz in [-d * 0.3, 0.0, d * 0.3]:
			x.cube(sx * (w * 0.5 + 0.05), sx * (w * 0.5 + 0.55), eave - 0.35, eave - 0.2, bz - 0.06, bz + 0.06, st.trim, false)
	# Porch: full width, its own lower front gable on brick piers and tapered columns.
	var zf = d * 0.5
	var pd = 2.6
	x.cube(-w * 0.5, w * 0.5, -found, 0.0, zf, zf + pd, CONCRETE, true)
	for sx in [-1.0, 1.0]:
		var px = sx * (w * 0.5 - 0.35)
		x.cube(px - 0.3, px + 0.3, 0.0, 0.95, zf + pd - 0.6, zf + pd, st.brick, true)
		x.cube(px - 0.17, px + 0.17, 0.95, 2.35, zf + pd - 0.47, zf + pd - 0.13, st.trim, true)
		x.cube(px - 0.12, px + 0.12, 2.35, 2.55, zf + pd - 0.42, zf + pd - 0.18, st.trim, false)
		# Low porch wall
		var xa = sx * 0.85
		x.cube(minf(xa, px), maxf(xa, px), 0.0, 0.8, zf + pd - 0.5, zf + pd - 0.1, st.brick, true)
	var pr = 2.55 + (w * 0.5) * 0.45
	x.gable_z(zf, zf + pd + 0.3, 0.0, w * 0.5, 2.55, pr, 0.0, 0.35, 0.12, st.roof, true)
	# The porch gable sided like the house (a bare trim-white triangle the
	# width of the house read as a blank sheet), on a header beam across
	# the column tops.
	x.cube(-w * 0.5 + 0.02, w * 0.5 - 0.02, 2.38, 2.55, zf + pd - 0.45, zf + pd - 0.03, st.trim, false)
	x.gable_end_z(zf + pd - 0.05, 0.0, w * 0.5 - 0.1, 2.55, pr, 0.12, st.wall, false)
	gable_col(x, false, zf + pd - 0.05, 0.0, w * 0.5 - 0.1, 2.55, pr, 0.12)
	var sz = steps(x, 0.0, 1.7, zf + pd, maxf(found, 0.2))
	if st.chimney:
		x.cube(-w * 0.5 - 0.55, -w * 0.5 - 0.05, -found, ridge - 0.6, -d * 0.1 - 0.45, -d * 0.1 + 0.45, st.brick, true)
		x.cube(-w * 0.5 - 0.6, -w * 0.5, ridge - 0.6, ridge - 0.48, -d * 0.1 - 0.5, -d * 0.1 + 0.5, CONCRETE, false)
	out.porch = Vector3(w * 0.2, 0.02, zf + 1.3)
	_porch_out(out, -w * 0.5 - 0.4, w * 0.5 + 0.4, zf, sz, 0.0, sz)


static func _cape(x, h: Dictionary, st: Dictionary, found: float, out: Dictionary) -> void:
	var w: float = h.w
	var d: float = h.d
	var rng: RandomNumberGenerator = st.rng
	var eave = 2.7
	var ridge = eave + rng.randf_range(3.1, 3.5)
	foundation(x, w, d, found)
	var op = {"door": [0.0, 0.95, 2.1], "front": [], "back": [], "left": [], "right": []}
	for sx in [-1.0, 1.0]:
		op.front.append([sx * w * 0.3, 0.9, 2.1, 1.1, st.lit > 0.45])
		op.back.append([sx * w * 0.25, 0.9, 2.1, 1.1, false])
	_open_walls(x, h, st, w, d, eave, op, out)
	trim_box(x, w, d, eave, st)
	x.gable_x(-w * 0.5, w * 0.5, 0.0, d * 0.5, eave, ridge, 0.3, 0.35, 0.14, st.roof, true)
	x.cube(-w * 0.5 - 0.3, w * 0.5 + 0.3, ridge + 0.02, ridge + 0.14, -0.12, 0.12, st.roof, false)
	for sx in [-1.0, 1.0]:
		_gable_win(x, sx, w, d, eave, ridge, 0.0, eave + 0.5, eave + 1.6, 0.9, st, st.lit > 0.6, false)
	# Two dormers on the front slope.
	var slope = (ridge - eave) / (d * 0.5)
	var st_dormer = st.duplicate()
	st_dormer.shutters = false
	for sx in [-1.0, 1.0]:
		var cx = sx * w * 0.24
		var z0 = d * 0.5 - 1.0
		var yb = eave + slope * 1.0
		var dh = 1.5
		# Hollow dormer: front wall with a real window hole, two cheeks.
		var dw = [[cx - 0.375, cx + 0.375, yb + 0.15, yb + dh - 0.15]]
		# (Solid: the dormers used to draw only, the drone flew through them.)
		x.wall_x(z0 - 0.1, cx - 0.75, cx + 0.75, yb - 0.4, yb + dh, 0.2, dw, st.wall, true)
		for ex in [cx - 0.7, cx + 0.7]:
			x.cube(ex - 0.05, ex + 0.05, yb - 0.4, yb + dh, z0 - 1.6, z0 - 0.2, st.wall, true)
		x.cube(cx - 0.65, cx + 0.65, yb - 0.42, yb - 0.38, z0 - 1.6, z0 - 0.2, WOOD_D, false)
		x.gable_z(z0 - 1.6, z0 + 0.15, cx, 0.75, yb + dh, yb + dh + 0.6, 0.0, 0.15, 0.1, st.roof, true)
		x.gable_end_z(z0, cx, 0.75, yb + dh, yb + dh + 0.6, 0.1, st.wall, false)
		gable_col(x, false, z0, cx, 0.75, yb + dh, yb + dh + 0.6, 0.1)
		# (No shutters: on a 1.5 m dormer they hung out past its cheeks, on the roof.)
		win_z(x, z0 - 0.1, 1.0, cx, yb + 0.15, yb + dh - 0.15, 0.75, st_dormer, st.lit > 0.5, true)
	# Centre door with a little portico, windows each side.
	var zf = d * 0.5
	x.cube(-0.9, 0.9, -found, 0.05, zf, zf + 1.3, CONCRETE, true)
	var sz = steps(x, 0.0, 1.4, zf + 1.3, maxf(found - 0.3, 0.2))
	for px in [-0.8, 0.8]:
		x.cube(px - 0.07, px + 0.07, 0.05, 2.45, zf + 1.1, zf + 1.24, st.trim, true)
	x.gable_x(-1.0, 1.0, zf + 0.7, 0.75, 2.45, 2.95, 0.05, 0.05, 0.08, st.roof, true)
	if st.chimney:
		chimney(x, w * 0.5 - 0.7, 0.0, eave, ridge + 0.7, st)
	out.porch = Vector3(1.4, 0.05, zf + 0.8)
	_porch_out(out, -1.1, 1.1, zf, sz, 0.0, sz)


# =====================================================================================
# Garages and carports
# =====================================================================================

static func _garage(x, h: Dictionary, st: Dictionary, found: float, gl: Vector3, out: Dictionary) -> void:
	var g: Dictionary = h.garage
	var gw: float = g.w
	var gd: float = g.d
	var kind: String = g.kind
	if kind == "none":
		return      # no room on the real lot (the driveway is just paint)
	var gx = x.at(Transform3D(Basis(), gl))
	gx.collide_default = false
	var open = str(h.enter) == "garage"
	var fl = -0.25
	if kind == "carport":
		gx.cube(-gw * 0.5, gw * 0.5, -found, fl + 0.05, -gd * 0.5, gd * 0.5, CONCRETE, true)
		for px in [-gw * 0.5 + 0.12, gw * 0.5 - 0.12]:
			for pz in [-gd * 0.5 + 0.15, gd * 0.5 - 0.15]:
				gx.cube(px - 0.07, px + 0.07, fl, 2.45, pz - 0.07, pz + 0.07, st.trim, true)
		gx.box(Vector3(gw + 0.5, 0.1, gd + 0.4), Vector3(0, 2.55, 0), st.roof, Vector3(-3.0, 0, 0), true)
		gx.cube(-gw * 0.5 - 0.25, gw * 0.5 + 0.25, 2.38, 2.5, gd * 0.5 + 0.1, gd * 0.5 + 0.2, st.trim, false)
		return
	var eave = 2.55
	var ridge = eave + (1.3 if gw > 5.0 else 1.0)
	gx.cube(-gw * 0.5 - 0.08, gw * 0.5 + 0.08, -found, fl + 0.05, -gd * 0.5 - 0.08, gd * 0.5 + 0.08, CONCRETE, true)
	var dw = gw - 1.4 if gw > 5.0 else gw - 0.8
	var dh = 2.15
	var c = st.wall
	if open:
		gx.collide_default = true
		gx.wall_x(gd * 0.5 - 0.1, -gw * 0.5, gw * 0.5, fl, eave, 0.2, [[-dw * 0.5, dw * 0.5, fl, fl + dh]], c)
		# The back wall has the service door (open) out to the yard.
		gx.wall_x(-gd * 0.5 + 0.1, -gw * 0.5, gw * 0.5, fl, eave, 0.2, [[gw * 0.5 - 1.6, gw * 0.5 - 0.7, fl, fl + 2.05]], c)
		var side = float(g.side)
		# House-side wall has the door into the kitchen; the far wall is plain.
		gx.wall_z(-side * (gw * 0.5 - 0.1), -gd * 0.5 + 0.2, gd * 0.5 - 0.2, fl, eave, 0.2, [[-0.5, 0.45, fl + 0.25, fl + 2.3]], c)
		gx.wall_z(side * (gw * 0.5 - 0.1), -gd * 0.5 + 0.2, gd * 0.5 - 0.2, fl, eave, 0.2, [], c)
		gx.cube(-gw * 0.5 + 0.2, gw * 0.5 - 0.2, eave - 0.1, eave, -gd * 0.5 + 0.2, gd * 0.5 - 0.2, CEIL, true)
		# Door rolled up under the ceiling on its tracks.
		gx.cube(-dw * 0.5, dw * 0.5, eave - 0.32, eave - 0.27, gd * 0.5 - 2.4, gd * 0.5 - 0.3, Color(st.trim), false)
		for sx in [-dw * 0.5 - 0.05, dw * 0.5 + 0.05]:
			gx.cube(sx - 0.02, sx + 0.02, fl + dh, eave - 0.25, gd * 0.5 - 2.5, gd * 0.5 - 0.25, STEEL, false)
		# Inside: workbench, shelves with boxes, a bike, a freezer.
		var bx = side * (gw * 0.5 - 0.45)
		gx.cube(bx - 0.35, bx + 0.35, fl, fl + 0.9, -gd * 0.5 + 0.4, -gd * 0.5 + 2.6, WOOD, true)
		gx.cube(bx - 0.3, bx + 0.3, fl + 0.9, fl + 0.95, -gd * 0.5 + 0.4, -gd * 0.5 + 2.6, WOOD_D, true)
		gx.cube(bx - 0.05, bx + 0.05, fl + 1.2, fl + 1.9, -gd * 0.5 + 0.4, -gd * 0.5 + 2.6, Color("#c7b48f"), false)
		gx.cube(-gw * 0.5 + 0.4, gw * 0.5 - 0.4, fl, fl + 0.95, -gd * 0.5 + 0.25, -gd * 0.5 + 0.75, FRIDGE, true)
		for y in [0.5, 1.15, 1.8]:
			gx.cube(-gw * 0.5 + 0.4, -gw * 0.5 + 2.6, fl + y + 0.2, fl + y + 0.24, gd * 0.5 - 1.2, gd * 0.5 - 0.7, WOOD, true)
			gx.cube(-gw * 0.5 + 0.6, -gw * 0.5 + 1.2, fl + y + 0.24, fl + y + 0.6, gd * 0.5 - 1.15, gd * 0.5 - 0.75, CARDBOARD, false)
			gx.cube(-gw * 0.5 + 1.6, -gw * 0.5 + 2.3, fl + y + 0.24, fl + y + 0.5, gd * 0.5 - 1.15, gd * 0.5 - 0.75, TOOLS, false)
		for pz in [gd * 0.5 - 1.2, gd * 0.5 - 0.7]:
			for px in [-gw * 0.5 + 0.4, -gw * 0.5 + 2.6]:
				gx.cube(px - 0.02, px + 0.02, fl, fl + 2.2, pz - 0.02, pz + 0.02, STEEL, true)
		out.crystals.append(["garage_shelf", gx.to_parent(Vector3(-gw * 0.5 + 1.95, fl + 2.1, gd * 0.5 - 0.95)), 25, 0.35,
			"On the top shelf in the garage."])
		out.gaps.append({"id": "garage_" + h.lot, "name": "Through the Garage", "xf": gx.base * Transform3D(Basis(), Vector3(0, fl + dh * 0.5, gd * 0.5 - 0.1)),
			"hw": dw * 0.5 - 0.05, "hh": dh * 0.5 - 0.05, "reward": 15})
		Kit.gap_marker(gx.b, gx.base * Transform3D(Basis(), Vector3(0, fl + dh * 0.5, gd * 0.5 + 0.02)), dw * 0.5 - 0.05, dh * 0.5 - 0.05)
		out.openings.append([gx.to_parent(Vector3(0, fl + 1.0, gd * 0.5)), gx.base.basis * Vector3(0, 0, 1), dw * 0.5, 1.0, "garage door"])
		out.openings.append([gx.to_parent(Vector3(gw * 0.5 - 1.15, fl + 1.0, -gd * 0.5)), gx.base.basis * Vector3(0, 0, -1), 0.45, 1.0, "garage back door"])
		gx.collide_default = false
	else:
		gx.cube(-gw * 0.5, gw * 0.5, fl, eave, -gd * 0.5, gd * 0.5, c, false)
		col_box(gx, Vector3(0, (fl + eave) * 0.5, 0), Vector3(gw, eave - fl, gd))
		# Panel door with grooves.
		gx.cube(-dw * 0.5, dw * 0.5, fl + 0.02, fl + dh, gd * 0.5, gd * 0.5 + 0.05, st.trim, false)
		for k in range(1, 4):
			var y = fl + dh * k / 4.0
			gx.cube(-dw * 0.5, dw * 0.5, y - 0.015, y + 0.015, gd * 0.5 + 0.05, gd * 0.5 + 0.06, DARK.lightened(0.5), false)
		gx.cube(-dw * 0.5 - 0.1, dw * 0.5 + 0.1, fl + dh, fl + dh + 0.12, gd * 0.5, gd * 0.5 + 0.08, st.trim, false)
	# Roof: gable across the door (ridge front to back), trim.
	gx.collide_default = true
	gx.gable_z(-gd * 0.5, gd * 0.5, 0.0, gw * 0.5, eave, ridge, 0.35, 0.35, 0.12, st.roof, true)
	gx.collide_default = false
	gx.gable_end_z(gd * 0.5 - 0.1, 0.0, gw * 0.5, eave, ridge, 0.2, c, false)
	gx.gable_end_z(-gd * 0.5 + 0.1, 0.0, gw * 0.5, eave, ridge, 0.2, c, false)
	gable_col(gx, false, gd * 0.5 - 0.1, 0.0, gw * 0.5, eave, ridge, 0.2)
	gable_col(gx, false, -gd * 0.5 + 0.1, 0.0, gw * 0.5, eave, ridge, 0.2)
	gx.cube(-0.1, 0.1, ridge + 0.02, ridge + 0.12, -gd * 0.5 - 0.35, gd * 0.5 + 0.35, st.roof, false)
	gx.glow(-0.12, 0.12, eave - 0.3, eave - 0.1, gd * 0.5 + 0.05, gd * 0.5 + 0.15, LAMP, "lamp")


# =====================================================================================
# Interiors (enterable houses)
# =====================================================================================

static func _interior(x, h: Dictionary, st: Dictionary, out: Dictionary) -> void:
	match str(h.enter):
		"garage":
			_int_ranch(x, h, st, out, "garage")
		"window":
			_int_ranch(x, h, st, out, "window")
		"doggy":
			_int_bungalow(x, h, st, out)
		"farm":
			_int_farm(x, h, st, out)
	# The golden whoop stays where it is: what it sits on, in or under does
	# not break. Crystals do not need that: smashing the bookshelf a crystal
	# sits in only makes it easier to grab (playtest: "a bookshelf I couldn't
	# destroy").
	Furniture.keep(x.b, [out.secret])


## Walls with openings. holes_*: [a0, a1, y0, y1] along the wall (x for
## front/back, z for sides). glass_*: closed windows [a, y0, y1, width].
static func _shell(x, w: float, d: float, eave: float, st: Dictionary, holes: Dictionary, glass: Dictionary, ceil_holes := []) -> void:
	var c = st.wall
	x.wall_x(d * 0.5 - 0.1, -w * 0.5, w * 0.5, 0.0, eave, 0.2, holes.get("front", []) + _glass_holes(glass.get("front", [])), c)
	x.wall_x(-d * 0.5 + 0.1, -w * 0.5, w * 0.5, 0.0, eave, 0.2, holes.get("back", []) + _glass_holes(glass.get("back", [])), c)
	x.wall_z(-w * 0.5 + 0.1, -d * 0.5 + 0.2, d * 0.5 - 0.2, 0.0, eave, 0.2, holes.get("left", []) + _glass_holes(glass.get("left", [])), c)
	x.wall_z(w * 0.5 - 0.1, -d * 0.5 + 0.2, d * 0.5 - 0.2, 0.0, eave, 0.2, holes.get("right", []) + _glass_holes(glass.get("right", [])), c)
	for g in glass.get("front", []):
		win_z(x, d * 0.5 - 0.1, 1.0, g[0], g[1], g[2], g[3], st, true, true)
	for g in glass.get("back", []):
		win_z(x, -d * 0.5 + 0.1, -1.0, g[0], g[1], g[2], g[3], st, false, true)
	for g in glass.get("left", []):
		win_x(x, -w * 0.5 + 0.1, -1.0, g[0], g[1], g[2], g[3], st, false, true)
	for g in glass.get("right", []):
		win_x(x, w * 0.5 - 0.1, 1.0, g[0], g[1], g[2], g[3], st, false, true)
	# Open-hole frames (trim) on the outside.
	for k in ["front", "back"]:
		var zw = (d * 0.5 + 0.03) if k == "front" else (-d * 0.5 - 0.03)
		for hh in holes.get(k, []):
			x.cube(hh[0] - 0.08, hh[1] + 0.08, hh[3], hh[3] + 0.1, zw - 0.03, zw + 0.03, st.trim, false)
			x.cube(hh[0] - 0.08, hh[0], hh[2], hh[3], zw - 0.03, zw + 0.03, st.trim, false)
			x.cube(hh[1], hh[1] + 0.08, hh[2], hh[3], zw - 0.03, zw + 0.03, st.trim, false)
	# Floor and ceiling.
	x.cube(-w * 0.5 + 0.2, w * 0.5 - 0.2, -0.05, 0.02, -d * 0.5 + 0.2, d * 0.5 - 0.2, FLOOR, true)
	# (ceil_holes: [x0, x1, z0, z1] openings, e.g. the farmhouse attic hatch,
	# which this solid ceiling used to cover.)
	x.slab(eave - 0.14, eave - 0.12, -w * 0.5 + 0.2, w * 0.5 - 0.2, -d * 0.5 + 0.2, d * 0.5 - 0.2, ceil_holes, CEIL, false)
	x.slab(eave - 0.12, eave, -w * 0.5, w * 0.5, -d * 0.5, d * 0.5, ceil_holes, WOOD_D, true)


static func _glass_holes(gl: Array) -> Array:
	var out = []
	for g in gl:
		out.append([g[0] - g[3] * 0.5, g[0] + g[3] * 0.5, g[1], g[2]])
	return out


## (The furniture of the enterable houses breaks: features/wanted/
## furniture.gd. Pieces a secret or a crystal is on, in or under do not.)
static func sofa(x, cx: float, cz: float, len: float, facing_z: float) -> void:
	# Long along x, back on the -facing side.
	var fp = Furniture.begin(x, "sofa", "home")
	x.cube(cx - len * 0.5, cx + len * 0.5, 0.0, 0.42, cz - 0.45, cz + 0.45, SOFA, true)
	var bz = cz - facing_z * 0.38
	x.cube(cx - len * 0.5, cx + len * 0.5, 0.42, 0.9, bz - 0.12, bz + 0.12, SOFA, true)
	for sx in [cx - len * 0.5, cx + len * 0.5 - 0.22]:
		x.cube(sx, sx + 0.22, 0.42, 0.62, cz - 0.45, cz + 0.45, SOFA, false)
	Furniture.end(x, fp)


static func table(x, x0: float, x1: float, z0: float, z1: float, top: float, col := WOOD) -> void:
	var fp = Furniture.begin(x, "coffee" if top < 0.6 else "dining", "home")
	x.cube(x0, x1, top - 0.05, top, z0, z1, col, true)
	for lx in [x0 + 0.04, x1 - 0.1]:
		for lz in [z0 + 0.04, z1 - 0.1]:
			x.cube(lx, lx + 0.06, 0.0, top - 0.05, lz, lz + 0.06, col, false)
	Furniture.end(x, fp)


static func bed(x, cx: float, cz: float, along_x: bool) -> void:
	var sx = 1.0 if along_x else 0.75
	var sz = 0.75 if along_x else 1.0
	var fp = Furniture.begin(x, "bed", "home")
	for lx in [-1.0, 1.0]:
		for lz in [-1.0, 1.0]:
			x.cube(cx + lx * sx - 0.04, cx + lx * sx + 0.04, 0.0, 0.32, cz + lz * sz - 0.04, cz + lz * sz + 0.04, WOOD_D, true)
	x.cube(cx - sx, cx + sx, 0.32, 0.52, cz - sz, cz + sz, WOOD, true)
	x.cube(cx - sx + 0.05, cx + sx - 0.05, 0.52, 0.68, cz - sz + 0.05, cz + sz - 0.05, BLANKET, true)
	Furniture.end(x, fp)


static func kitchen(x, x0: float, x1: float, zback: float, dir: float) -> void:
	# Counter run along x against a wall at z = zback (dir = +1 means the room is at +z).
	var z0 = zback
	var z1 = zback + dir * 0.62
	x.cube(x0, x1, 0.0, 0.88, minf(z0, z1), maxf(z0, z1), WHITE, true)
	x.cube(x0, x1, 0.88, 0.92, minf(z0, z1 + dir * 0.03), maxf(z0, z1 + dir * 0.03), TILE, true)
	var u0 = zback + dir * 0.05
	var u1 = zback + dir * 0.4
	x.cube(x0, x0 + 1.4, 1.45, 2.15, minf(u0, u1), maxf(u0, u1), WHITE, true)
	x.cube(x1 - 1.4, x1, 1.45, 2.15, minf(u0, u1), maxf(u0, u1), WHITE, true)


static func lamp_glow(x, cx: float, cz: float, y: float) -> void:
	x.glow(cx - 0.18, cx + 0.18, y - 0.12, y, cz - 0.18, cz + 0.18, LAMP, "lamp")


static func _int_ranch(x, h: Dictionary, st: Dictionary, out: Dictionary, mode: String) -> void:
	var w: float = h.w
	var d: float = h.d
	var eave = 2.75
	var door_x = -w * 0.18
	var side = float(h.garage.side)
	var holes = {"front": [], "back": [], "left": [], "right": []}
	var glass = {"front": [[w * 0.2, 0.8, 2.1, 2.2], [-w * 0.4, 1.0, 2.0, 1.1]], "back": [], "left": [], "right": []}
	# Front door (closed, painted onto the wall with a solid leaf).
	holes.front.append([door_x - 0.48, door_x + 0.48, 0.0, 2.1])
	x.cube(door_x - 0.47, door_x + 0.47, 0.02, 2.08, d * 0.5 - 0.15, d * 0.5 - 0.05, st.door, true)
	# Back: sliding patio door (open half) and a window.
	var slide_x = w * 0.15
	holes.back.append([slide_x - 1.2, slide_x + 1.2, 0.0, 2.1])
	x.cube(slide_x - 1.2, slide_x, 0.02, 2.08, -d * 0.5 + 0.02, -d * 0.5 + 0.08, Color(GLASS, 0.6), true)
	x.cube(slide_x - 1.2, slide_x + 1.2, 2.06, 2.12, -d * 0.5 + 0.0, -d * 0.5 + 0.2, STEEL, true)
	glass.back.append([-w * 0.32, 1.0, 2.0, 1.3])
	if mode == "window":
		# The picture window is wide open (no glass): fly straight in.
		glass.front = [[-w * 0.4, 1.0, 2.0, 1.1]]
		holes.front.append([w * 0.2 - 1.1, w * 0.2 + 1.1, 0.8, 2.1])
		out.gaps.append({"id": "window_" + h.lot, "name": "Open Front Window", "xf": x.base * Transform3D(Basis(), Vector3(w * 0.2, 1.45, d * 0.5)),
			"hw": 1.05, "hh": 0.6, "reward": 15})
		Kit.gap_marker(x.b, x.base * Transform3D(Basis(), Vector3(w * 0.2, 1.45, d * 0.5 + 0.12)), 1.05, 0.6)
		out.openings.append([x.to_parent(Vector3(w * 0.2, 1.45, d * 0.5)), x.base.basis * Vector3(0, 0, 1), 1.0, 0.6, "open window"])
	# The garage-side wall has the door from the garage (open).
	var gwall = "right" if side > 0.0 else "left"
	if mode == "garage":
		# Lines up with the garage's own house-side door (garage-local z -0.5 .. 0.45).
		var gz: float = out.gl.z
		holes[gwall].append([gz - 0.5, gz + 0.45, 0.0, 2.05])
	glass[("left" if side > 0.0 else "right")].append([0.0, 1.0, 2.0, 1.2])
	_shell(x, w, d, eave, st, holes, glass)
	# Rooms: a partition at x = bed_x splits off the bedroom wing (door open).
	var bed_side = -side
	var px = bed_side * (w * 0.5 - 4.2)
	x.wall_z(px, -d * 0.5 + 0.2, d * 0.5 - 0.2, 0.0, eave - 0.12, 0.12, [[-1.5, -0.6, 0.0, 2.05]], Color("#e8e2d4"), true)
	# Living room (front, garage side) and kitchen (back).
	var lx0 = minf(px, side * (w * 0.5 - 0.2))
	var lx1 = maxf(px, side * (w * 0.5 - 0.2))
	var lc = (lx0 + lx1) * 0.5
	x.cube(lc - 1.6, lc + 1.6, 0.02, 0.03, 0.2, d * 0.5 - 1.2, RUG, false)
	sofa(x, lc, 0.6, 2.2, 1.0)
	table(x, lc - 0.6, lc + 0.6, 1.7, 2.5, 0.42, WOOD_D)
	var fp = Furniture.begin(x, "tv", "home")
	x.cube(lc - 0.6, lc + 0.6, 0.0, 0.5, d * 0.5 - 0.65, d * 0.5 - 0.25, WOOD_D, true)
	x.cube(lc - 0.55, lc + 0.55, 0.5, 1.15, d * 0.5 - 0.5, d * 0.5 - 0.44, Color("#202226"), false)
	Furniture.end(x, fp)
	kitchen(x, lx0 + 0.3, lx1 - 1.1, -d * 0.5 + 0.2, 1.0)
	fp = Furniture.begin(x, "fridge", "home")
	x.cube(lx1 - 1.0, lx1 - 0.25, 0.0, 1.85, -d * 0.5 + 0.9, -d * 0.5 + 1.6, FRIDGE, true)
	Furniture.end(x, fp)
	table(x, lc - 0.8, lc + 0.8, -1.6, -0.6, 0.76)
	# Bedroom wing: bed (30 cm under it), dresser.
	var bx = (px + bed_side * (w * 0.5 - 0.2)) * 0.5
	bed(x, bx, -d * 0.5 + 1.6, false)
	fp = Furniture.begin(x, "dresser", "home")
	x.cube(bx - 0.6, bx + 0.6, 0.0, 0.9, d * 0.5 - 0.7, d * 0.5 - 0.25, WOOD, true)
	Furniture.end(x, fp)
	lamp_glow(x, lc, 0.0, eave - 0.15)
	lamp_glow(x, bx, 0.0, eave - 0.15)
	# Breakables (features/wanted): the kitchen counter and table, the coffee
	# table, the dresser, pictures on the partition and over the dresser.
	var sd = int(h.seed)
	Breakable.counter(x, Vector3(lx0 + 0.6, 0.92, -d * 0.5 + 0.55), Vector3(lx1 - 1.4, 0.92, -d * 0.5 + 0.55), sd)
	Breakable.table_setting(x, Vector3(lc, 0.76, -1.1), Vector2(1.6, 1.0), sd + 1)
	Breakable.add(x, "mug", Transform3D(Basis(), Vector3(lc + 0.3, 0.42, 2.0)), {"color": Color("#c0453a")})
	Breakable.add(x, "vase", Transform3D(Basis(), Vector3(lc - 0.3, 0.42, 2.2)), {"color": Color("#3d6fb0")})
	Breakable.add(x, "lamp", Transform3D(Basis(), Vector3(bx - 0.45, 0.9, d * 0.5 - 0.5)))
	Breakable.add(x, "pot", Transform3D(Basis(), Vector3(bx + 0.42, 0.9, d * 0.5 - 0.5)))
	Breakable.picture(x, Vector3(bx, 1.65, d * 0.5 - 0.2), PI, sd)
	Breakable.picture(x, Vector3(px + side * 0.06, 1.55, 1.0), PI * 0.5 * side, sd + 1)
	Breakable.picture(x, Vector3(px + side * 0.06, 1.55, 2.0), PI * 0.5 * side, sd + 2)
	if mode == "garage":
		out.secret = x.to_parent(Vector3(lx1 - 0.62, 1.95, -d * 0.5 + 1.25))
		out.secret_hint = "Something golden is up on top of the fridge."
		out.openings.append([x.to_parent(Vector3(slide_x + 0.6, 1.0, -d * 0.5)), x.base.basis * Vector3(0, 0, -1), 0.55, 1.0, "patio door"])
		out.gaps.append({"id": "patio_" + h.lot, "name": "Patio Door", "xf": x.base * Transform3D(Basis(), Vector3(slide_x + 0.6, 1.05, -d * 0.5 + 0.1)),
			"hw": 0.55, "hh": 1.0, "reward": 10})
		Kit.gap_marker(x.b, x.base * Transform3D(Basis(), Vector3(slide_x + 0.6, 1.05, -d * 0.5 - 0.05)), 0.55, 1.0)
	else:
		out.secret = x.to_parent(Vector3(bx, 0.16, -d * 0.5 + 1.6))
		out.secret_hint = "Check under the bed."
		out.crystals.append(["coffee_table_" + h.lot, x.to_parent(Vector3(lc, 0.05, 2.1)), 20, 0.3, "Under the coffee table!"])
		out.openings.append([x.to_parent(Vector3(slide_x + 0.6, 1.0, -d * 0.5)), x.base.basis * Vector3(0, 0, -1), 0.55, 1.0, "patio door"])
	out.interior = AABB(x.to_parent(Vector3(-w * 0.5, 0, -d * 0.5)), Vector3.ZERO).expand(x.to_parent(Vector3(w * 0.5, eave, d * 0.5)))
	out.probe = out.interior
	out["interior_local"] = AABB(Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w, eave, d))


static func _int_bungalow(x, h: Dictionary, st: Dictionary, out: Dictionary) -> void:
	var w: float = h.w
	var d: float = h.d
	var eave = 2.9
	var door_x = -w * 0.12
	var holes = {"front": [[door_x - 0.48, door_x + 0.48, 0.0, 2.1]], "back": [[w * 0.2 - 0.45, w * 0.2 + 0.45, 0.0, 2.05]],
		"left": [], "right": []}
	var glass = {"front": [[w * 0.22, 0.9, 2.1, 1.6]], "back": [], "left": [[-d * 0.3, 0.9, 2.1, 0.9]], "right": [[d * 0.15, 0.9, 2.1, 1.1]]}
	# Side bedroom window open (left, toward the front).
	holes.left.append([d * 0.15 - 0.55, d * 0.15 + 0.55, 0.9, 2.1])
	_shell(x, w, d, eave, st, holes, glass)
	# Front and back doors closed, each with a doggy door at the bottom.
	for spec in [[d * 0.5 - 0.1, door_x], [-d * 0.5 + 0.1, w * 0.2]]:
		var zd: float = spec[0]
		var dx: float = spec[1]
		x.panel(Transform3D(Basis(), Vector3(dx, 0, zd)), -0.47, 0.47, 0.02, 2.08, 0.07, [[-0.16, 0.16, 0.06, 0.42]], st.door, true)
		x.cube(dx - 0.2, dx + 0.2, 0.42, 0.47, zd - 0.05, zd + 0.05, DARK, false)
		x.cube(dx - 0.2, dx - 0.16, 0.06, 0.47, zd - 0.05, zd + 0.05, DARK, false)
		x.cube(dx + 0.16, dx + 0.2, 0.06, 0.47, zd - 0.05, zd + 0.05, DARK, false)
	out.gaps.append({"id": "doggy_" + h.lot, "name": "Doggy Door", "xf": x.base * Transform3D(Basis(), Vector3(w * 0.2, 0.24, -d * 0.5 + 0.1)),
		"hw": 0.15, "hh": 0.17, "reward": 40})
	Kit.gap_marker(x.b, x.base * Transform3D(Basis(), Vector3(w * 0.2, 0.24, -d * 0.5 - 0.02)), 0.15, 0.17)
	out.openings.append([x.to_parent(Vector3(door_x, 0.24, d * 0.5)), x.base.basis * Vector3(0, 0, 1), 0.15, 0.17, "front doggy door"])
	out.openings.append([x.to_parent(Vector3(w * 0.2, 0.24, -d * 0.5)), x.base.basis * Vector3(0, 0, -1), 0.15, 0.17, "back doggy door"])
	out.openings.append([x.to_parent(Vector3(-w * 0.5, 1.5, d * 0.15)), x.base.basis * Vector3(-1, 0, 0), 0.5, 0.55, "bedroom window"])
	# Partition: bedroom on the left front, living/dining right, kitchen back.
	x.wall_x(-0.5, -w * 0.5 + 0.2, w * 0.5 - 0.2, 0.0, eave - 0.12, 0.12, [[-w * 0.5 + 0.6, -w * 0.5 + 1.5, 0.0, 2.05], [0.2, 1.4, 0.0, 2.1]], Color("#e8e2d4"), true)
	x.wall_z(-w * 0.12 - 0.7, -0.5, d * 0.5 - 0.2, 0.0, eave - 0.12, 0.12, [[0.6, 1.5, 0.0, 2.05]], Color("#e8e2d4"), true)
	bed(x, -w * 0.5 + 1.2, d * 0.5 - 1.6, false)
	sofa(x, w * 0.22, 1.2, 2.0, -1.0)
	x.cube(w * 0.22 - 1.2, w * 0.22 + 1.2, 0.02, 0.03, 1.8, d * 0.5 - 0.6, RUG, false)
	# The dog's bed by the back door, a bowl, and a chewed slipper.
	x.cube(w * 0.2 - 1.6, w * 0.2 - 0.8, 0.02, 0.2, -d * 0.5 + 0.4, -d * 0.5 + 1.2, DOG_BED, true)
	x.cube(w * 0.2 + 0.7, w * 0.2 + 0.95, 0.02, 0.1, -d * 0.5 + 0.5, -d * 0.5 + 0.75, STEEL, false)
	kitchen(x, -w * 0.5 + 0.3, w * 0.2 - 1.9, -d * 0.5 + 0.2, 1.0)
	table(x, -0.6, 0.6, -2.4, -1.4, 0.76)
	lamp_glow(x, w * 0.2, 1.5, eave - 0.15)
	lamp_glow(x, -w * 0.2, -2.0, eave - 0.15)
	# Breakables (features/wanted).
	var sd = int(h.seed)
	Breakable.counter(x, Vector3(-w * 0.5 + 0.6, 0.92, -d * 0.5 + 0.55), Vector3(w * 0.2 - 2.2, 0.92, -d * 0.5 + 0.55), sd)
	Breakable.table_setting(x, Vector3(0, 0.76, -1.9), Vector2(1.2, 1.0), sd + 1)
	Breakable.picture(x, Vector3(-w * 0.25, 1.55, -0.56), PI, sd)
	if w * 0.5 - 0.8 > 1.9:
		Breakable.picture(x, Vector3(minf(w * 0.5 - 0.8, 2.4), 1.55, -0.44), 0.0, sd + 1)
	out.crystals.append(["dog_bed_" + h.lot, x.to_parent(Vector3(w * 0.2 - 1.2, 0.22, -d * 0.5 + 0.8)), 25, 0.32, "The dog was sleeping on it."])
	out.secret = x.to_parent(Vector3(-w * 0.5 + 1.2, 0.17, d * 0.5 - 1.6))
	out.secret_hint = "Biscuit hides the good stuff under the bed."
	out.interior = AABB(x.to_parent(Vector3(-w * 0.5, 0, -d * 0.5)), Vector3.ZERO).expand(x.to_parent(Vector3(w * 0.5, eave, d * 0.5)))
	out.probe = out.interior
	out["interior_local"] = AABB(Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w, eave, d))


static func _int_farm(x, h: Dictionary, st: Dictionary, out: Dictionary) -> void:
	var w: float = h.w
	var d: float = h.d
	var eave = 5.6
	var holes = {"front": [[-0.5, 0.5, 0.0, 2.2]], "back": [[w * 0.25 - 0.45, w * 0.25 + 0.45, 3.5, 4.9]], "left": [], "right": []}
	var glass = {"front": [[-w * 0.3, 0.8, 2.3, 1.0], [w * 0.3, 0.8, 2.3, 1.0], [-w * 0.3, 3.5, 4.9, 0.9], [w * 0.3, 3.5, 4.9, 0.9], [0.0, 3.5, 4.9, 0.9]],
		# (The kitchen's left wall cabinet, x -w/2+1.4 .. -w/2+2.8, used to hang
		# right over the left back window: shifted clear of it.)
		"back": [[-w * 0.5 + 3.4, 0.9, 2.3, 1.0], [w * 0.25, 0.9, 2.3, 1.0], [-w * 0.25, 3.5, 4.9, 0.9]],
		# (The upstairs right window sits behind the bedroom partition's end,
		# z = 0.2, so it is moved back into the bedroom: centred on it, the
		# partition blocked the opening once the glass was broken.)
		"left": [[0.0, 0.9, 2.3, 1.0], [0.0, 3.5, 4.9, 0.9]], "right": [[0.0, 0.9, 2.3, 1.0], [-1.2, 3.5, 4.9, 0.9]]}
	# The garage is built flush against one side wall: no ground-floor
	# window there (it looked straight into the garage's wall).
	var gside = "right" if float(h.garage.side) > 0.0 else "left"
	glass[gside] = glass[gside].filter(func(g): return g[1] > 3.0)
	var hatch = [w * 0.15, w * 0.15 + 0.5, -1.0, -0.5]
	_shell(x, w, d, eave, st, holes, glass, [hatch])
	# Front door swung open inside.
	x.box(Vector3(1.0, 2.15, 0.06), Vector3(-0.5 + 0.12, 1.1, d * 0.5 - 0.6), st.door, Vector3(0, 80, 0), true)
	# Upper floor with a stairwell along the left wall and an attic hatch.
	var stair = [-w * 0.5 + 0.2, -w * 0.5 + 1.2, -d * 0.5 + 0.6, d * 0.5 - 1.2]
	x.slab(2.75, 2.9, -w * 0.5 + 0.2, w * 0.5 - 0.2, -d * 0.5 + 0.2, d * 0.5 - 0.2, [stair], FLOOR, true)
	x.slab(2.73, 2.75, -w * 0.5 + 0.2, w * 0.5 - 0.2, -d * 0.5 + 0.2, d * 0.5 - 0.2, [stair], CEIL, false)
	x.slab(5.46, 5.6, -w * 0.5 + 0.2, w * 0.5 - 0.2, -d * 0.5 + 0.2, d * 0.5 - 0.2, [hatch], WOOD, true)
	var n = 14
	var rise = 2.9 / n
	var run = (stair[3] - stair[2]) / n
	for i in n:
		var z_hi = stair[3] - i * run
		var top = (i + 1) * rise
		x.cube(stair[0], stair[1], top - 0.05, top, z_hi - run - 0.02, z_hi, WOOD, true)
	x.cube(stair[1] + 0.02, stair[1] + 0.08, 2.9, 3.85, stair[2], stair[3], WOOD_D, true)
	# Ground floor: parlour (front right), kitchen (back), hall.
	x.wall_x(-0.4, -w * 0.5 + 1.3, w * 0.5 - 0.2, 0.0, 2.73, 0.12, [[0.6, 1.6, 0.0, 2.1]], Color("#dfe6d4"), true)
	sofa(x, w * 0.25, 1.8, 2.0, -1.0)
	x.cube(w * 0.05, w * 0.45, 0.02, 0.03, 0.4, 1.4, RUG, false)
	kitchen(x, -w * 0.5 + 1.4, w * 0.5 - 0.3, -d * 0.5 + 0.2, 1.0)
	table(x, -0.7, 0.9, -2.6, -1.6, 0.76)
	var fp = Furniture.begin(x, "fridge", "home")
	x.cube(w * 0.5 - 1.0, w * 0.5 - 0.25, 0.0, 1.85, -d * 0.5 + 0.9, -d * 0.5 + 1.6, FRIDGE, true)
	Furniture.end(x, fp)
	# Upstairs: bedroom with the open back window, a quilt chest.
	x.wall_x(0.2, -w * 0.5 + 1.3, w * 0.5 - 0.2, 2.9, 5.46, 0.12, [[-1.0, 0.0, 2.9, 4.95]], Color("#d4dbe6"), true)
	var by = 2.9
	var bxx = w * 0.15
	var bz = -d * 0.5 + 1.6
	fp = Furniture.begin(x, "bed", "home")
	for lx in [-0.75, 0.75]:
		for lz in [-1.0, 1.0]:
			x.cube(bxx + lx - 0.04, bxx + lx + 0.04, by, by + 0.32, bz + lz - 0.04, bz + lz + 0.04, WOOD_D, true)
	x.cube(bxx - 0.75, bxx + 0.75, by + 0.32, by + 0.62, bz - 1.0, bz + 1.0, Color("#c25b3a"), true)
	Furniture.end(x, fp)
	fp = Furniture.begin(x, "chest", "home")
	x.cube(-w * 0.3, -w * 0.3 + 1.0, by, by + 0.5, d * 0.5 - 0.8, d * 0.5 - 0.3, WOOD, true)
	Furniture.end(x, fp)
	lamp_glow(x, w * 0.2, 0.8, 2.6)
	lamp_glow(x, 0.0, -1.8, 2.6)
	lamp_glow(x, w * 0.15, -1.5, 5.3)
	# Breakables (features/wanted): kitchen, parlour, the chest upstairs.
	var sd = int(h.seed)
	Breakable.counter(x, Vector3(-w * 0.5 + 1.7, 0.92, -d * 0.5 + 0.55), Vector3(w * 0.5 - 1.3, 0.92, -d * 0.5 + 0.55), sd)
	Breakable.table_setting(x, Vector3(0.1, 0.76, -2.1), Vector2(1.6, 1.0), sd + 1)
	Breakable.picture(x, Vector3(maxf(w * 0.3, 1.9), 1.55, -0.34), 0.0, sd)
	Breakable.picture(x, Vector3(w * 0.25, by + 1.6, 0.26), 0.0, sd + 2)
	Breakable.add(x, "vase", Transform3D(Basis(), Vector3(-w * 0.3 + 0.5, by + 0.5, d * 0.5 - 0.55)), {"color": Color("#5f9a6a")})
	out.crystals.append(["landing_" + h.lot, x.to_parent(Vector3(-w * 0.5 + 0.7, 2.95, -d * 0.5 + 0.4)), 20, 0.32, "Top of the stairs."])
	out.secret = x.to_parent(Vector3(w * 0.15 + 0.25, 5.8, -0.75 - 1.2))
	out.secret_hint = "Grandma's attic: through the little hatch upstairs."
	out.gaps.append({"id": "farm_window_" + h.lot, "name": "Upstairs Window", "xf": x.base * Transform3D(Basis(), Vector3(w * 0.25, 4.2, -d * 0.5 + 0.1)),
		"hw": 0.42, "hh": 0.66, "reward": 20})
	Kit.gap_marker(x.b, x.base * Transform3D(Basis(), Vector3(w * 0.25, 4.2, -d * 0.5 - 0.05)), 0.42, 0.66)
	out.openings.append([x.to_parent(Vector3(0, 1.1, d * 0.5)), x.base.basis * Vector3(0, 0, 1), 0.45, 1.0, "front door"])
	out.openings.append([x.to_parent(Vector3(w * 0.25, 4.2, -d * 0.5)), x.base.basis * Vector3(0, 0, -1), 0.4, 0.65, "upstairs window"])
	out.openings.append([x.to_parent(Vector3(hatch[0] + 0.25, 5.53, -0.75)), x.base.basis * Vector3(0, 1, 0), 0.22, 0.22, "attic hatch"])
	# Attic: boxes and the secret.
	x.cube(-w * 0.3, -w * 0.3 + 0.8, 5.6, 6.1, -1.5, -0.8, CARDBOARD, true)
	x.cube(w * 0.15 - 0.3, w * 0.15 + 0.8, 5.6, 5.75, -2.4, -1.5, WOOD_D, true)
	out.interior = AABB(x.to_parent(Vector3(-w * 0.5, 0, -d * 0.5)), Vector3.ZERO).expand(x.to_parent(Vector3(w * 0.5, eave + 2.5, d * 0.5)))
	out.probe = out.interior
	out["interior_local"] = AABB(Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w, eave + 2.5, d))
