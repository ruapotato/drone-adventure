extends RefCounted
## Painted ground for the town (driveways, front walks, the ballfield's
## infield dirt and lines, playground mulch, parking): flat colour draped on
## the terrain a few centimetres up, one merged mesh per block. Shapes are
## given in a frame (`xf`, town-frame Transform3D) and split into triangles
## no longer than MAX_EDGE, every vertex sitting on the sampled ground, so a
## large shape follows the ground's gentle swells.

const MAX_EDGE := 1.6

var v := PackedVector3Array()
var c := PackedColorArray()
var ground: Callable           # func(p: Vector3 town frame) -> town-frame ground y
var offset_y := 0.0            # the mesh's node sits this high in the town frame


func _init(ground_fn: Callable) -> void:
	ground = ground_fn


func _p(xf: Transform3D, lx: float, lz: float) -> Vector3:
	return xf * Vector3(lx, 0, lz)


func tri(a: Vector3, b: Vector3, cc: Vector3, col: Color, lift: float) -> void:
	var la = a.distance_to(b)
	var lb = b.distance_to(cc)
	var lc = cc.distance_to(a)
	var m = maxf(la, maxf(lb, lc))
	if m > MAX_EDGE:
		if m == la:
			var p = (a + b) * 0.5
			tri(a, p, cc, col, lift)
			tri(p, b, cc, col, lift)
		elif m == lb:
			var p = (b + cc) * 0.5
			tri(a, b, p, col, lift)
			tri(a, p, cc, col, lift)
		else:
			var p = (cc + a) * 0.5
			tri(a, b, p, col, lift)
			tri(p, b, cc, col, lift)
		return
	for q in [a, b, cc]:
		v.append(Vector3(q.x, ground.call(q) + lift - offset_y, q.z))
		c.append(col)
	# Godot front faces are clockwise seen from above (normal up).
	var n = v.size()
	var e1 = v[n - 2] - v[n - 3]
	var e2 = v[n - 1] - v[n - 3]
	if e1.cross(e2).y > 0.0:
		var t = v[n - 1]
		v[n - 1] = v[n - 2]
		v[n - 2] = t


func quad(a: Vector3, b: Vector3, cc: Vector3, d: Vector3, col: Color, lift: float) -> void:
	tri(a, b, cc, col, lift)
	tri(a, cc, d, col, lift)


func rect(xf: Transform3D, half: Vector2, col: Color, lift := 0.05) -> void:
	quad(_p(xf, -half.x, -half.y), _p(xf, half.x, -half.y), _p(xf, half.x, half.y), _p(xf, -half.x, half.y), col, lift)


func disc(xf: Transform3D, center: Vector3, r: float, col: Color, lift := 0.05, segs := 14) -> void:
	var cw = xf * center
	for k in segs:
		var a0 = k * TAU / segs
		var a1 = (k + 1) * TAU / segs
		tri(cw, xf * (center + Vector3(sin(a0), 0, cos(a0)) * r), xf * (center + Vector3(sin(a1), 0, cos(a1)) * r), col, lift)


## Pie slice around `center`, angles from +z toward +x.
func sector(xf: Transform3D, center: Vector3, a_mid: float, half_angle: float, r: float, col: Color, lift := 0.05, segs := 16) -> void:
	var cw = xf * center
	for k in segs:
		var a0 = a_mid - half_angle + 2.0 * half_angle * k / segs
		var a1 = a_mid - half_angle + 2.0 * half_angle * (k + 1) / segs
		tri(cw, xf * (center + Vector3(sin(a0), 0, cos(a0)) * r), xf * (center + Vector3(sin(a1), 0, cos(a1)) * r), col, lift)


## A square turned 45 degrees with side `s`, centred on the base paths'
## centre (home plate at the frame origin, second base on +z).
func diamond(xf: Transform3D, s: float, col: Color, lift := 0.06, base := 18.29) -> void:
	var cz = base * 0.7071
	var r = s * 0.7071
	quad(xf * Vector3(0, 0, cz - r), xf * Vector3(r, 0, cz), xf * Vector3(0, 0, cz + r), xf * Vector3(-r, 0, cz), col, lift)


func line(xf: Transform3D, a: Vector3, b: Vector3, width: float, col: Color, lift := 0.07) -> void:
	var d = (b - a)
	d.y = 0.0
	var n = Vector3(-d.z, 0, d.x).normalized() * width * 0.5
	quad(xf * (a - n), xf * (b - n), xf * (b + n), xf * (a + n), col, lift)


func box_outline(xf: Transform3D, center: Vector3, half: Vector2, width: float, col: Color, lift := 0.07) -> void:
	var p = [center + Vector3(-half.x, 0, -half.y), center + Vector3(half.x, 0, -half.y), center + Vector3(half.x, 0, half.y), center + Vector3(-half.x, 0, half.y)]
	for k in 4:
		line(xf, p[k], p[(k + 1) % 4], width, col, lift)


func is_empty() -> bool:
	return v.is_empty()


func to_mesh(mat: Material) -> ArrayMesh:
	if v.is_empty():
		return null
	var n = PackedVector3Array()
	n.resize(v.size())
	for i in range(0, v.size(), 3):
		var nn = (v[i + 1] - v[i]).cross(v[i + 2] - v[i]).normalized()
		if nn.y < 0.0:
			nn = -nn
		n[i] = nn
		n[i + 1] = nn
		n[i + 2] = nn
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	var mesh = preload("res://features/indoor/offthread.gd").array_mesh()   # (worker: see offthread.gd)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	return mesh
