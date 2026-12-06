extends RefCounted
## Shared geometry helpers for the points of interest, on top of
## features/indoor/builder.gd (every box goes into the builder's single
## baked mesh, so these cost nothing extra in draw calls).
##
## All coordinates are local to the builder's target (the POI root).

const Builder = preload("res://features/indoor/builder.gd")

const GAP_COLOR := Color("#ffb629")     # gap marker brackets (glow)
const GAP_COLOR_B := Color("#1d1d1d")


## Box from an arbitrary basis (columns = axes) and centre.
static func obox(b, basis: Basis, center: Vector3, size: Vector3, color: Color, collide := true, surface := "solid"):
	b.box_xf(Transform3D(basis, center), size, color, collide, surface)


## Basis whose z axis runs along `dir`, rolled `roll` radians about it.
static func along(dir: Vector3, roll := 0.0) -> Basis:
	var z = dir.normalized()
	var up = Vector3.UP if absf(z.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x = up.cross(z).normalized()
	var y = z.cross(x)
	var bs = Basis(x, y, z)
	if roll != 0.0:
		bs = bs * Basis(Vector3(0, 0, 1), roll)
	return bs


## A rectangular timber/steel member from p0 to p1 (w across, h up).
static func member(b, p0: Vector3, p1: Vector3, w: float, h: float, color: Color, collide := true):
	var d = p1 - p0
	var l = d.length()
	if l < 0.001:
		return
	b.box_xf(Transform3D(along(d), (p0 + p1) * 0.5), Vector3(w, h, l), color, collide)


## An octagonal log from p0 to p1: two square boxes, one rolled 45 degrees.
static func log_xy(b, p0: Vector3, p1: Vector3, radius: float, color: Color, collide := true, end_color = null):
	var d = p1 - p0
	var l = d.length()
	if l < 0.001:
		return
	var s = radius * 1.75
	var c = (p0 + p1) * 0.5
	b.box_xf(Transform3D(along(d), c), Vector3(s, s, l), color, collide)
	b.box_xf(Transform3D(along(d, PI * 0.25), c), Vector3(s, s, l - 0.04), color, false)
	if end_color is Color:
		# Lighter sawn ends, a sliver proud of the bark.
		for e in [p0, p1]:
			var n = (e - c).normalized()
			b.box_xf(Transform3D(along(d, PI * 0.125), e + n * 0.01), Vector3(s * 0.9, s * 0.9, 0.03), end_color, false)


## Vertical ring of `sides` flat panels (a tank, a silo, a burner wall).
## `gaps`: list of [angle0, angle1, y0, y1] (radians, metres) to leave open.
static func ring(b, center: Vector3, radius: float, y0: float, y1: float, sides: int, thickness: float,
		color: Color, collide := true, gaps := []):
	var w = 2.0 * radius * tan(PI / sides) * 1.04
	for k in sides:
		var a = (k + 0.5) * TAU / sides
		var dir = Vector3(sin(a), 0, cos(a))
		var holes = []
		for g in gaps:
			if a >= g[0] and a <= g[1]:
				holes.append([-w, w, g[2], g[3]])
		var bs = Basis(dir.cross(Vector3.UP).normalized() * -1.0, Vector3.UP, dir)
		var xf = Transform3D(bs, center + dir * (radius + thickness * 0.5))
		b.panel(xf, -w * 0.5, w * 0.5, y0, y1, thickness, holes, color, collide)


## Frustum shell (a wigwam burner, a tank roof): `sides` panels per tier,
## radius r0 at y0 narrowing to r1 at y1, split into `tiers` bands.
## `door`: [angle0, angle1, tier_count] - lower tiers left open in that arc.
static func cone(b, center: Vector3, r0: float, r1: float, y0: float, y1: float, sides: int, tiers: int,
		thickness: float, color: Color, collide := true, door := [], a0 := 0.0):
	for t in tiers:
		var ya = lerpf(y0, y1, float(t) / tiers)
		var yb = lerpf(y0, y1, float(t + 1) / tiers)
		var ra = lerpf(r0, r1, float(t) / tiers)
		var rb = lerpf(r0, r1, float(t + 1) / tiers)
		var rm = (ra + rb) * 0.5
		var w = 2.0 * maxf(ra, rb) * tan(PI / sides) * 1.06
		var slant = Vector2(rb - ra, yb - ya)
		var len = slant.length()
		var tilt = atan2(ra - rb, yb - ya)
		for k in sides:
			var a = (k + 0.5) * TAU / sides + a0
			if not door.is_empty() and t < int(door[2]) and a >= door[0] and a <= door[1]:
				continue
			var dir = Vector3(sin(a), 0, cos(a))
			var side = dir.cross(Vector3.UP).normalized()
			# Panel plane: up the slant, normal tilted outwards-up.
			var up_s = (Vector3.UP * cos(tilt) - dir * sin(tilt)).normalized()
			var nrm = side.cross(up_s).normalized() * -1.0
			var bs = Basis(side, up_s, nrm)
			if bs.determinant() < 0.0:
				bs = Basis(-side, up_s, nrm)
			var c = center + Vector3(0, (ya + yb) * 0.5, 0) + dir * (rm + thickness * 0.5)
			b.box_xf(Transform3D(bs, c), Vector3(w, len + 0.02, thickness), color, collide)


## Corner brackets marking a flythrough gap: a frame of four L-shaped glow
## strips just outside the opening. `xf`: centre, basis x = width, y = up,
## z = normal (the fly-through direction). hw/hh: half width/height.
static func gap_marker(b, xf: Transform3D, hw: float, hh: float, color := GAP_COLOR):
	var arm = clampf(minf(hw, hh) * 0.45, 0.18, 0.7)
	var t = 0.05
	var o = 0.07
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner = Vector3(sx * (hw + o), sy * (hh + o), 0)
			var h_c = corner + Vector3(-sx * arm * 0.5, 0, 0)
			var v_c = corner + Vector3(0, -sy * arm * 0.5, 0)
			b.box_xf(Transform3D(xf.basis, xf * h_c), Vector3(arm, t, t), color, false, "glow")
			b.box_xf(Transform3D(xf.basis, xf * v_c), Vector3(t, arm, t), color, false, "glow")


## A gap description for poi.gd (local space). The normal is the basis z.
static func gap(id: String, name: String, center: Vector3, hw: float, hh: float, yaw := 0.0, reward := 15) -> Dictionary:
	return {"id": id, "name": name, "xf": Transform3D(Basis(Vector3.UP, yaw), center), "hw": hw, "hh": hh, "reward": reward}


## Adds the gap's marker to the builder and returns the gap dict.
static func marked_gap(b, id: String, name: String, center: Vector3, hw: float, hh: float, yaw := 0.0, reward := 15) -> Dictionary:
	var g = gap(id, name, center, hw, hh, yaw, reward)
	gap_marker(b, g.xf, hw, hh)
	return g


## X-braced bay between two posts (pa/pb bottom, pa2/pb2 top).
static func x_brace(b, pa: Vector3, pb: Vector3, pa2: Vector3, pb2: Vector3, w: float, color: Color, collide := true):
	member(b, pa, pb2, w, w, color, collide)
	member(b, pb, pa2, w, w, color, collide)


## A simple signboard with a Label3D on it (label is double-sided off).
static func sign_board(b, text: String, center: Vector3, size: Vector2, yaw_deg: float, board: Color, ink := Color(1, 1, 1), pixel := 0.008):
	var bs = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	b.box_xf(Transform3D(bs, center), Vector3(size.x, size.y, 0.06), board, false)
	var l = b.label(text, center + bs * Vector3(0, 0, 0.04), yaw_deg, pixel, ink)
	l.visibility_range_end = 90.0
	return l


## builder.gable_roof() with the ridge at z = zc instead of z = 0.
static func gable_roof_at(b, x0: float, x1: float, zc: float, z_half: float, eave_y: float, ridge_y: float,
		overhang_x: float, overhang_z: float, t: float, color: Color):
	var a = atan2(ridge_y - eave_y, z_half)
	var s = sin(a)
	var c = cos(a)
	for side in [1.0, -1.0]:
		var y_axis = Vector3(0, -s, c * side)
		var z_axis = Vector3.RIGHT.cross(y_axis)
		var origin = Vector3(0, ridge_y, zc) + Vector3(0, c, s * side) * (t * 0.5)
		b.panel(Transform3D(Basis(Vector3.RIGHT, y_axis, z_axis), origin), x0 - overhang_x, x1 + overhang_x,
			-t * 0.5, (z_half + overhang_z) / c, t, [], color)


## builder.gable_wall() centred on z = zc. Holes are [z0, z1, y0, y1] in
## absolute z.
static func gable_wall_at(b, x: float, zc: float, z_half: float, eave_y: float, ridge_y: float, t: float,
		holes: Array, color: Color, strip := 0.15):
	var y = eave_y
	while y < ridge_y - 0.02:
		var yt = minf(y + strip, ridge_y)
		var w = z_half * (ridge_y - yt) / (ridge_y - eave_y)
		if w > 0.04:
			b.wall_z(x, zc - w, zc + w, y, yt, t, holes, color)
		y = yt
