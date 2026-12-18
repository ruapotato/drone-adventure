extends RefCounted
## A thin wrapper around features/indoor/builder.gd that builds in a local
## frame (`base`), so a house kit written around its own origin (floor at
## y = 0, front toward +z) can be baked, rotated and moved, into a merged
## group mesh shared with its neighbours. Same calls as the builder.

var b                      # features/indoor/builder.gd
var base := Transform3D.IDENTITY
## Collision off for everything added through this wrapper (cheap houses
## that only collide through a few explicit boxes).
var collide_default := true


func _init(builder, xf := Transform3D.IDENTITY) -> void:
	b = builder
	base = xf


func at(xf: Transform3D):
	var w = get_script().new(b, base * xf)
	w.collide_default = collide_default
	return w


func _c(collide) -> bool:
	return collide_default if collide == null else bool(collide)


func box_xf(xf: Transform3D, size: Vector3, color: Color, collide = null, surface := "solid") -> void:
	b.box_xf(base * xf, size, color, _c(collide), surface)


func cube(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, color: Color, collide = null, surface := "solid") -> void:
	b.box_xf(base * Transform3D(Basis(), Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)),
		Vector3(absf(x1 - x0), absf(y1 - y0), absf(z1 - z0)), color, _c(collide), surface)


func glow(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, color: Color, surface := "glow") -> void:
	cube(x0, x1, y0, y1, z0, z1, color, false, surface)


func box(size: Vector3, center: Vector3, color: Color, rot_deg := Vector3.ZERO, collide = null, surface := "solid") -> void:
	b.box_xf(base * Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)), center), size, color, _c(collide), surface)


func beam(p0: Vector3, p1: Vector3, thickness: float, color: Color, collide = null) -> void:
	var d = p1 - p0
	var length = d.length()
	if length < 0.001:
		return
	var z_axis = d / length
	var up = Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis = up.cross(z_axis).normalized()
	var y_axis = z_axis.cross(x_axis)
	box_xf(Transform3D(Basis(x_axis, y_axis, z_axis), (p0 + p1) * 0.5), Vector3(thickness, thickness, length), color, collide)


## Rectangular member (w across, h up) from p0 to p1.
func member(p0: Vector3, p1: Vector3, w: float, h: float, color: Color, collide = null) -> void:
	var d = p1 - p0
	var l = d.length()
	if l < 0.001:
		return
	var z = d / l
	var up = Vector3.UP if absf(z.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x = up.cross(z).normalized()
	var y = z.cross(x)
	box_xf(Transform3D(Basis(x, y, z), (p0 + p1) * 0.5), Vector3(w, h, l), color, collide)


func panel(xf: Transform3D, u0: float, u1: float, v0: float, v1: float, thickness: float, holes: Array, color: Color, collide = null) -> void:
	for r in b.subtract_rects(u0, u1, v0, v1, holes):
		var center = xf * Vector3((r[0] + r[1]) * 0.5, (r[2] + r[3]) * 0.5, 0.0)
		box_xf(Transform3D(xf.basis, center), Vector3(r[1] - r[0], r[3] - r[2], thickness), color, collide)


func wall_x(z: float, x0: float, x1: float, y0: float, y1: float, t: float, holes: Array, color: Color, collide = null) -> void:
	panel(Transform3D(Basis(), Vector3(0, 0, z)), x0, x1, y0, y1, t, holes, color, collide)


func wall_z(x: float, z0: float, z1: float, y0: float, y1: float, t: float, holes: Array, color: Color, collide = null) -> void:
	panel(Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(x, 0, 0)), z0, z1, y0, y1, t, holes, color, collide)


func slab(y0: float, y1: float, x0: float, x1: float, z0: float, z1: float, holes: Array, color: Color, collide = null) -> void:
	panel(Transform3D(Basis(Vector3.RIGHT, Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3(0, (y0 + y1) * 0.5, 0)),
		x0, x1, z0, z1, absf(y1 - y0), holes, color, collide)


## Gable roof, ridge along x at z = zc.
func gable_x(x0: float, x1: float, zc: float, z_half: float, eave_y: float, ridge_y: float, ov_x: float, ov_z: float, t: float,
		color: Color, collide = null) -> void:
	var a = atan2(ridge_y - eave_y, z_half)
	var s = sin(a)
	var c = cos(a)
	for side in [1.0, -1.0]:
		var y_axis = Vector3(0, -s, c * side)
		var z_axis = Vector3.RIGHT.cross(y_axis)
		var origin = Vector3(0, ridge_y, zc) + Vector3(0, c, s * side) * (t * 0.5)
		panel(Transform3D(Basis(Vector3.RIGHT, y_axis, z_axis), origin), x0 - ov_x, x1 + ov_x, -t * 0.5,
			(z_half + ov_z) / c, t, [], color, collide)


## Gable roof, ridge along z at x = xc.
func gable_z(z0: float, z1: float, xc: float, x_half: float, eave_y: float, ridge_y: float, ov_z: float, ov_x: float, t: float,
		color: Color, collide = null) -> void:
	var w = at(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(xc, 0, 0)))
	# In the rotated frame local x = -world z.
	w.gable_x(-z1, -z0, 0.0, x_half, eave_y, ridge_y, ov_z, ov_x, t, color, collide)


## Triangular gable end in the plane z = z (ridge along z... i.e. the end of
## a gable_z roof) spanning x in xc +- x_half. Drawn as a true triangle
## (minus the holes); with collision, from strips (boxes) as before.
func gable_end_z(z: float, xc: float, x_half: float, eave_y: float, ridge_y: float, t: float, color: Color, collide = null, holes := []) -> void:
	if not _c(collide):
		_gable_tri(false, z, xc, x_half, eave_y, ridge_y, t, color, holes)
		return
	var y = eave_y
	var strip = 0.25
	while y < ridge_y - 0.02:
		var yt = minf(y + strip, ridge_y)
		var w = x_half * (ridge_y - yt) / (ridge_y - eave_y)
		if w > 0.04:
			wall_x(z, xc - w, xc + w, y, yt, t, holes, color, collide)
		y = yt


## Triangular gable end in the plane x = x (end of a gable_x roof).
func gable_end_x(x: float, zc: float, z_half: float, eave_y: float, ridge_y: float, t: float, color: Color, collide = null, holes := []) -> void:
	if not _c(collide):
		_gable_tri(true, x, zc, z_half, eave_y, ridge_y, t, color, holes)
		return
	var y = eave_y
	var strip = 0.25
	while y < ridge_y - 0.02:
		var yt = minf(y + strip, ridge_y)
		var w = z_half * (ridge_y - yt) / (ridge_y - eave_y)
		if w > 0.04:
			wall_z(x, zc - w, zc + w, y, yt, t, holes, color, collide)
		y = yt


## The gable triangle as flat faces on both sides of the wall (and the
## reveals of its holes). The strips it used to be stepped in 25 cm stairs
## under the roof: from below the eaves every gable end showed a saw edge
## of sky between the wall and the roof. One face is two triangles where
## the strips were a dozen boxes. along_x: the plane x = `plane` (the
## triangle spans z), else z = `plane` (spans x). holes: [a0, a1, y0, y1].
func _gable_tri(along_x: bool, plane: float, c: float, half: float, eave: float, ridge: float, t: float, color: Color, holes: Array) -> void:
	if half <= 0.04 or ridge - eave <= 0.02:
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
	var P = func(q: Vector2, o: float) -> Vector3:
		return base * (Vector3(plane + o, q.y, q.x) if along_x else Vector3(q.x, q.y, plane + o))
	var n_out = (base.basis * (Vector3.RIGHT if along_x else Vector3.BACK)).normalized()
	for pc in pieces:
		for side in [1.0, -1.0]:
			var o = side * t * 0.5
			for k in range(1, pc.size() - 1):
				_tri(P.call(pc[0], o), P.call(pc[k], o), P.call(pc[k + 1], o), n_out * side, color)
	# Hole reveals (the wall's thickness round each opening).
	for hh in holes:
		var r = [Vector2(hh[0], hh[2]), Vector2(hh[1], hh[2]), Vector2(hh[1], hh[3]), Vector2(hh[0], hh[3])]
		for k in 4:
			var p0: Vector2 = r[k]
			var p1: Vector2 = r[(k + 1) % 4]
			var a = P.call(p0, t * 0.5)
			var b2 = P.call(p1, t * 0.5)
			var a2 = P.call(p0, -t * 0.5)
			var b3 = P.call(p1, -t * 0.5)
			var ctr = P.call((r[0] + r[2]) * 0.5, 0.0)
			var mid = (a + b2 + a2 + b3) * 0.25
			_tri(a, b2, b3, ctr - mid, color)
			_tri(a, b3, a2, ctr - mid, color)


## One triangle, wound to face `facing`.
func _tri(p0: Vector3, p1: Vector3, p2: Vector3, facing: Vector3, color: Color) -> void:
	if (p1 - p0).cross(p2 - p0).dot(facing) < 0.0:
		var tmp = p1
		p1 = p2
		p2 = tmp
	b.quad(p0, p1, p2, p2, color)


func label(text: String, pos: Vector3, yaw_deg := 0.0, pixel := 0.01, color := Color(1, 1, 1)) -> Label3D:
	var l: Label3D = b.label(text, Vector3.ZERO, 0.0, pixel, color)
	l.transform = base * Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
	return l


func to_parent(p: Vector3) -> Vector3:
	return base * p
