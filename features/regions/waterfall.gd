extends Node3D
## A waterfall: a curved sheet from the lip to the foot (waterfall.gdshader),
## spray and mist at the foot, a little mist at the lip, and a roar. Flying
## into the sheet pushes the whoop down (regions.gd asks downdraft_at()).
## The water is harmless; the river below it is not.

const Fx = preload("res://features/regions/region_fx.gd")

var top := Vector3.ZERO
var bottom := Vector3.ZERO
var width := 6.0
var across := Vector3.BACK      # horizontal, along the lip
var out_dir := Vector3.RIGHT    # horizontal, the way the water leaves the lip
var segs := 14
var points := []                # sheet centreline, top -> bottom


func setup(t: Vector3, b: Vector3, w: float) -> void:
	top = t
	bottom = b
	width = w
	var h = Vector3(b.x - t.x, 0, b.z - t.z)
	out_dir = h.normalized() if h.length() > 0.3 else Vector3.RIGHT
	across = out_dir.cross(Vector3.UP).normalized()


func _ready() -> void:
	global_position = top
	_build_sheet()
	var fall = top.y - bottom.y
	# Foot: churning spray + rising mist + a white plunge.
	var foot = Fx.spray(int(clampf(fall * 1.6, 40.0, 140.0)), 2.2, Vector3(width * 0.45, 0.6, width * 0.45),
		Vector3(0, 2.5, 0), 70.0, 1.0, 3.2 + fall * 0.04, Color(1, 1, 1, 0.55))
	add_child(foot)
	foot.global_position = bottom + Vector3(0, 0.8, 0)
	var mist = Fx.spray(24, 6.0, Vector3(width, 1.5, width), Vector3(0, 1.2, 0) + out_dir * 0.8, 30.0, 4.0, 9.0 + fall * 0.06, Color(0.95, 0.97, 1.0, 0.22))
	add_child(mist)
	mist.global_position = bottom + Vector3(0, 3.0, 0)
	var lip = Fx.spray(14, 1.6, Vector3(0.3, 0.2, width * 0.45), out_dir * 1.2 + Vector3(0, 0.5, 0), 25.0, 0.6, 1.8, Color(1, 1, 1, 0.4))
	add_child(lip)
	lip.global_position = top + Vector3(0, -0.3, 0)
	var pool = MeshInstance3D.new()
	var q = QuadMesh.new()
	q.size = Vector2(width * 2.4, width * 2.4)
	q.orientation = PlaneMesh.FACE_Y
	pool.mesh = q
	pool.material_override = Fx.foam_mat()
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.visibility_range_end = 300.0
	add_child(pool)
	pool.global_position = bottom + Vector3(0, 0.12, 0)
	var roar = Fx.sound(self, Fx.noise_loop(0.09, 0.35, 3.0, 11), bottom + Vector3(0, 4, 0), -2.0 + fall * 0.05, 14.0, 160.0)
	roar.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE


## Ballistic-looking curve: the water shoots out over the lip, then drops.
func _curve(t: float) -> Vector3:
	var h = Vector3(bottom.x - top.x, 0, bottom.z - top.z)
	var horiz = h * (1.0 - pow(1.0 - t, 2.2))
	return top + horiz + Vector3(0, (bottom.y - top.y) * t * t * 0.35 + (bottom.y - top.y) * t * 0.65, 0)


func _build_sheet() -> void:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	points.clear()
	for i in segs + 1:
		points.append(_curve(float(i) / segs))
	var fall = top.y - bottom.y
	for i in segs:
		var a: Vector3 = points[i] - top
		var b: Vector3 = points[i + 1] - top
		# spread a little as it falls
		var wa = width * (1.0 + 0.25 * float(i) / segs) * 0.5
		var wb = width * (1.0 + 0.25 * float(i + 1) / segs) * 0.5
		var va = float(i) / segs
		var vb = float(i + 1) / segs
		var q = [a - across * wa, a + across * wa, b + across * wb, b - across * wb]
		var uv = [Vector2(0, va), Vector2(1, va), Vector2(1, vb), Vector2(0, vb)]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_uv(uv[k])
			st.set_normal(out_dir)
			st.add_vertex(q[k])
	var m = MeshInstance3D.new()
	m.mesh = st.commit()
	var mat: ShaderMaterial = Fx.waterfall_mat().duplicate()
	mat.set_shader_parameter("length_m", fall)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = 900.0
	add_child(m)


## Downward push (m/s^2) for a point: strong inside the sheet, 0 elsewhere.
func downdraft_at(p: Vector3) -> float:
	if p.y > top.y + 1.0 or p.y < bottom.y - 1.0:
		return 0.0
	var t = clampf((top.y - p.y) / maxf(top.y - bottom.y, 0.1), 0.0, 1.0)
	var c = _curve(t)
	var d = p - c
	var along = absf(d.dot(across))
	var off = absf(d.dot(out_dir))
	var w = width * (1.0 + 0.25 * t) * 0.5
	if along > w + 0.5 or off > 1.6:
		return 0.0
	return 9.0 * (1.0 - off / 1.6)
