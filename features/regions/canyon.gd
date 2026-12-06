extends Node3D
## North Umpqua Canyon set dressing: the waterfalls and the white-water
## rapids (foam, boulders, spray, roar). The rock itself (columnar walls,
## the Rock Bridge, the Narrows roof, the grotto) is terrain, carved by
## features/terrain/build_umpqua_surface.gd.

const RD = preload("res://features/regions/region_data.gd")
const Fx = preload("res://features/regions/region_fx.gd")
const Waterfall = preload("res://features/regions/waterfall.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const WATER_Y := -48.0

var falls := []
var _steps := []


func _ready() -> void:
	for f in RD.WATERFALLS:
		_steps.append(_add_fall.bind(f))
	for r in RD.RAPIDS:
		_steps.append(_add_rapid.bind(r))
	_steps.append(_add_basalt_talus)


## One piece per call; true when everything is built.
func build_step() -> bool:
	if _steps.is_empty():
		return true
	_steps.pop_front().call()
	return _steps.is_empty()


func _add_fall(f: Dictionary) -> void:
	var w = Waterfall.new()
	w.name = "fall_" + String(f.name).to_snake_case()
	w.setup(f.top, f.bottom, f.width)
	add_child(w)
	falls.append(w)


## Flow direction of the river at (x, z): the direction along which d_river
## stays smallest on a 15 m circle.
static func flow_dir(x: float, z: float) -> Vector3:
	var best = 0.0
	var best_d = INF
	for k in 16:
		var a = PI * k / 16.0
		var d = TQ.sample("d_river", x + cos(a) * 15.0, z + sin(a) * 15.0) + TQ.sample("d_river", x - cos(a) * 15.0, z - sin(a) * 15.0)
		if d < best_d:
			best_d = d
			best = a
	return Vector3(cos(best), 0, sin(best))


func _add_rapid(r: Vector3) -> void:
	var c = Vector3(r.x, WATER_Y, r.y)
	var dir = flow_dir(r.x, r.y)
	var side = dir.cross(Vector3.UP)
	var node = Node3D.new()
	node.name = "rapid_%d_%d" % [int(r.x), int(r.y)]
	add_child(node)
	node.global_position = c
	var rng = RandomNumberGenerator.new()
	rng.seed = int(r.x * 31 + r.y * 7)
	# Foam patches strung along the flow.
	var n = int(r.z / 9.0)
	for i in n:
		var t = (float(i) / maxi(n - 1, 1) - 0.5) * r.z
		var m = MeshInstance3D.new()
		var q = QuadMesh.new()
		q.size = Vector2(rng.randf_range(7.0, 11.0), rng.randf_range(10.0, 16.0))
		q.orientation = PlaneMesh.FACE_Y
		m.mesh = q
		m.material_override = Fx.foam_mat()
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = 450.0
		node.add_child(m)
		m.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), c + dir * t + side * rng.randf_range(-1.5, 1.5) + Vector3(0, 0.06 + i * 0.01, 0))
	# Boulders breaking the surface (solid: a crash is a crash).
	for i in rng.randi_range(4, 7):
		var p = c + dir * rng.randf_range(-r.z * 0.5, r.z * 0.5) + side * rng.randf_range(-4.0, 4.0)
		if TQ.surface_height(p.x, p.z) > WATER_Y - 0.5:
			continue  # on the bank, not in the water
		var rad = rng.randf_range(0.8, 1.7)
		var rock = MeshInstance3D.new()
		rock.mesh = Fx.rock_mesh(rng.randi() % 6, rad, rng.randf_range(0.55, 0.8))
		rock.material_override = Fx.std_mat(Color(0.17, 0.17, 0.18), 0.85)
		rock.visibility_range_end = 350.0
		node.add_child(rock)
		rock.global_position = p + Vector3(0, rad * 0.15, 0)
		rock.rotation.y = rng.randf() * TAU
		var body = StaticBody3D.new()
		var cs = CollisionShape3D.new()
		var sh = SphereShape3D.new()
		sh.radius = rad * 0.8
		cs.shape = sh
		body.add_child(cs)
		rock.add_child(body)
	var spray = Fx.spray(40, 1.8, Vector3(3.5, 0.3, r.z * 0.4), Vector3(0, 1.4, 0) + dir * 1.5, 50.0, 0.5, 1.8, Color(1, 1, 1, 0.45), 220.0)
	node.add_child(spray)
	spray.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), c + Vector3(0, 0.4, 0))
	var a = Fx.sound(node, Fx.noise_loop(0.16, 0.5, 3.0, 23), c + Vector3(0, 1, 0), -4.0, 10.0, 110.0, rng.randf_range(0.9, 1.1))
	a.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE


## Fallen basalt columns: hexagonal prisms piled at the foot of the walls by
## the Rock Bridge and the falls (one MultiMesh).
func _add_basalt_talus() -> void:
	var hex = CylinderMesh.new()
	hex.radial_segments = 6
	hex.rings = 1
	hex.top_radius = 0.55
	hex.bottom_radius = 0.55
	hex.height = 3.0
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = hex
	var xforms = []
	var rng = RandomNumberGenerator.new()
	rng.seed = 5150
	var sites = [Vector3(-212, 0, -2245), Vector3(-163, 0, -2258), Vector3(-243, 0, -2088), Vector3(-243, 0, -2114),
		Vector3(-116, 0, -1795), Vector3(-73, 0, -1806), Vector3(-226, 0, -2365), Vector3(-312, 0, -2560)]
	for s in sites:
		for i in 14:
			var p = s + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
			var h = TQ.surface_height(p.x, p.z)
			if is_nan(h) or h < WATER_Y + 1.0:
				continue
			# Only on the gravel / benches, not stuck to a cliff face.
			var hx = TQ.surface_height(p.x + 1.5, p.z)
			var hz = TQ.surface_height(p.x, p.z + 1.5)
			if absf(hx - h) > 1.2 or absf(hz - h) > 1.2:
				continue
			var b = Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(1.1, 1.57)) * Basis(Vector3.UP, rng.randf() * TAU)
			b = b.scaled(Vector3(1, rng.randf_range(0.5, 1.4), 1))
			xforms.append(Transform3D(b, Vector3(p.x, h + 0.3, p.z)))
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi = MultiMeshInstance3D.new()
	mi.name = "basalt_talus"
	mi.multimesh = mm
	mi.material_override = Fx.std_mat(Color(0.2, 0.19, 0.19), 0.8)
	mi.visibility_range_end = 400.0
	add_child(mi)


func downdraft_at(p: Vector3) -> float:
	var best = 0.0
	for f in falls:
		best = maxf(best, f.downdraft_at(p))
	return best
