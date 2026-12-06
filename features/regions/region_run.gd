extends Node3D
## A region's signature hoop line (RUNS in region_data.gd). Looks like the
## procedural trails (features/hoops/trail.gd's materials, tori and pillar).
## Fly through the green start hoop to begin; hoops must be taken in order.
## Pay (features/hoops/hoop_rules.gd rule): difficulty x seconds under par,
## plus a finish bonus, on the first finish; after that only the seconds you
## beat your best by pay (plus a token repeat bonus), so a run pays its full
## value once and re-flying it is for the leaderboard, not a farm.

const Trail = preload("res://features/hoops/trail.gd")
const R = preload("res://features/hoops/hoop_rules.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const ABANDON_DIST := 140.0
const REPEAT_BONUS := 4
const HOOP_VIS := 420.0

var regions = null               # regions.gd
var run_id := ""
var info := {}
var centers := []
var normals := []
var meshes := []
var radius := 2.0
var par := 60.0
var pillar: MeshInstance3D
var label: Label3D
var running := false
var next := 0
var t := 0.0
var _prev_p = null
var _built := 0


func setup(owner_regions, id: String, data: Dictionary, points: Array) -> void:
	regions = owner_regions
	run_id = id
	info = data
	radius = data.radius
	name = id
	for p in points:
		var c: Vector3 = p
		# Keep the whole ring clear of the ground under it.
		var h = -INF
		for o in [Vector2.ZERO, Vector2(radius, 0), Vector2(-radius, 0), Vector2(0, radius), Vector2(0, -radius)]:
			var g = TQ.surface_height(c.x + o.x, c.z + o.y)
			if not is_nan(g):
				h = maxf(h, g)
		c.y = maxf(c.y, h + radius + 1.0)
		centers.append(c)
	_compute_normals()
	var length = 0.0
	for i in centers.size() - 1:
		length += centers[i].distance_to(centers[i + 1])
	par = snappedf(length / data.speed + 0.5 * centers.size(), 1.0)


func _compute_normals() -> void:
	normals.clear()
	var n = centers.size()
	for i in n:
		var out_dir = (centers[i + 1] - centers[i]).normalized() if i + 1 < n else Vector3.ZERO
		var in_dir = (centers[i] - centers[i - 1]).normalized() if i > 0 else Vector3.ZERO
		var dir = out_dir + in_dir
		if dir.length() < 0.01:
			dir = in_dir if in_dir != Vector3.ZERO else Vector3.FORWARD
		normals.append(dir.normalized())


## Builds a few hoops per call; true when done.
func build_step() -> bool:
	for k in 4:
		if _built < centers.size():
			var m = MeshInstance3D.new()
			m.name = "hoop_%d" % _built
			m.mesh = Trail.torus(radius)
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.visibility_range_end = HOOP_VIS if _built > 0 else 700.0
			add_child(m)
			var up = Vector3.UP if absf(normals[_built].y) < 0.95 else Vector3.FORWARD
			m.global_transform = Transform3D(Basis.looking_at(normals[_built], up) * Basis(Vector3.RIGHT, PI / 2.0), centers[_built])
			meshes.append(m)
			_built += 1
	if _built < centers.size():
		return false
	if pillar == null:
		pillar = MeshInstance3D.new()
		pillar.mesh = Trail.pillar_mesh()
		pillar.material_override = Trail.mat("pillar")
		pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pillar.visibility_range_end = 900.0
		add_child(pillar)
		pillar.global_position = centers[0] + Vector3(0, radius + 0.4 + Trail.PILLAR_HEIGHT * 0.5, 0)
		label = Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.006
		label.font_size = 56
		label.outline_size = 12
		label.outline_modulate = Color(0, 0, 0)
		label.visibility_range_end = 60.0
		add_child(label)
		label.global_position = centers[0] + Vector3(0, radius + 1.4, 0)
		_idle_look()
	return true


func is_built() -> bool:
	return pillar != null


func _idle_look() -> void:
	for i in meshes.size():
		meshes[i].visible = true
		meshes[i].material_override = Trail.mat("start") if i == 0 else Trail.mat("idle")
	if pillar:
		pillar.visible = true
		label.visible = true
		var res = regions.run_result(run_id)
		var best = ""
		if res.has("best_time"):
			best = "\nBest %.1f s" % res.best_time
		label.text = "%s\n%d hoops  -  par %d s%s\nFly through the green hoop" % [info.name, centers.size(), int(par), best]


func _run_look() -> void:
	pillar.visible = false
	label.visible = false
	for i in meshes.size():
		meshes[i].visible = i >= next
		if i == next:
			meshes[i].material_override = Trail.mat("next")
		elif i == next + 1:
			meshes[i].material_override = Trail.mat("after")
		else:
			meshes[i].material_override = Trail.mat("idle")


func crossed(i: int, p0: Vector3, p1: Vector3) -> bool:
	var c = centers[i]
	var n = normals[i]
	var d0 = (p0 - c).dot(n)
	var d1 = (p1 - c).dot(n)
	if (d0 < 0.0) == (d1 < 0.0):
		return false
	var k = d0 / (d0 - d1)
	return p0.lerp(p1, k).distance_to(c) <= radius + 0.1


## Called every physics frame by regions.gd while the drone is near.
func tick(delta: float, p: Vector3, drone_dead: bool) -> void:
	if not is_built():
		_prev_p = p
		return
	var p0 = _prev_p if _prev_p != null else p
	_prev_p = p
	if not running:
		if p.distance_to(centers[0]) < 40.0 and crossed(0, p0, p) and not drone_dead:
			running = true
			next = 1
			t = 0.0
			_run_look()
			regions.run_started(self)
		return
	t += delta
	if drone_dead:
		_fail("Crashed out of the run.")
		return
	if crossed(next, p0, p):
		next += 1
		regions.run_progress(self)
		if next >= centers.size():
			_finish()
			return
		_run_look()
	elif p.distance_to(centers[next]) > ABANDON_DIST:
		_fail("Run abandoned: too far from the next hoop.")
	elif t > par * 3.0:
		_fail("Run timed out.")


func _finish() -> void:
	running = false
	var saved = par - t
	var res = regions.run_result(run_id)
	var best_saved = float(res.get("best_saved", -1.0)) if res.has("best_time") else -1.0
	var d = clampf((float(info.difficulty) - 1.0) / 4.0, 0.0, 1.0)
	var pay = R.run_pay(maxf(saved, 0.0), d, best_saved)
	var first = best_saved < 0.0
	var bonus = int(info.bonus) if first else REPEAT_BONUS
	regions.run_finished(self, t, saved, int(pay[1]), bonus, first)
	_idle_look()


func _fail(why: String) -> void:
	running = false
	regions.run_failed(self, why)
	_idle_look()


func cancel() -> void:
	if running:
		_fail("Run cancelled.")


## Trees grow back whenever their terrain block reloads (VoxelInstancer), so
## keep the line clear around the hoops near the drone (like hoops.gd does).
## The instancer removes by sphere and trees are found by their base, so the
## spheres sit on the ground under the line (points worked out once).
var _clear_t := 0.0
var _clear_pts := []      # per hoop: ground points under it and the line to the next one
func _clear_points() -> void:
	for i in centers.size():
		var pts = []
		var a: Vector3 = centers[i]
		var b: Vector3 = centers[mini(i + 1, centers.size() - 1)]
		var n = maxi(1, int(a.distance_to(b) / 6.0))
		for k in n:
			var p = a.lerp(b, float(k) / n)
			var g = TQ.surface_height(p.x, p.z)
			if not is_nan(g) and p.y - g < 45.0:
				pts.append(Vector3(p.x, g, p.z))
		_clear_pts.append(pts)


## Sphere removal is not cheap (~0.3-0.5 ms where grass is dense), so only
## the hoops within CLEAR_NEAR of the drone are re-cleared, each at most every
## CLEAR_EVERY seconds, two spheres per physics frame.
const CLEAR_NEAR := 80.0
const CLEAR_EVERY := 3.0
var _clear_queue := []
var _cleared_at := {}
func clear_tick(delta: float, dp: Vector3, world: Node) -> void:
	if world == null:
		return
	var inst = world.get_node_or_null("VoxelLodTerrain/VoxelInstancer")
	if inst == null or not inst.has_method("remove_instances_in_sphere"):
		return
	if _clear_pts.is_empty():
		_clear_points()
	_clear_t -= delta
	if _clear_t <= 0.0:
		_clear_t = 0.25
		var now = Time.get_ticks_msec() / 1000.0
		for i in centers.size():
			if centers[i].distance_to(dp) < CLEAR_NEAR and now - float(_cleared_at.get(i, -100.0)) > CLEAR_EVERY:
				_cleared_at[i] = now
				_clear_queue.append_array(_clear_pts[i])
	for k in 2:
		if _clear_queue.is_empty():
			break
		inst.remove_instances_in_sphere(_clear_queue.pop_front(), radius + 4.5)


func status_text() -> String:
	if not running:
		return ""
	return "%s   hoop %d/%d   %.1f s  (par %d)" % [info.name, next, centers.size(), t, int(par)]


func start_point() -> Vector3:
	return centers[0] if not centers.is_empty() else global_position
