extends Node3D
## A sheriff's road vehicle: the deputies' patrol car (kind "patrol") or the
## signal-jammer truck (kind "jammer"). Kinematic: it follows a lane path the
## wanted manager builds from the road network (features/roads road_index),
## parks, and does its job. Cheap baked meshes (indoor builder + road props).
##
## patrol: light bar and siren; two deputies (Person preset "deputy") get out
##   and point at the drone (1 star). From 2 stars they fire net launchers:
##   a 0.8 s red aim laser and a beep, then a slow net (net.gd).
## jammer: parks, raises its dish; inside JAM_RADIUS the FPV feed gets heavy
##   static (campaign.extra_static, never a failsafe). Shoot the dish
##   (DISH_HP hits) to knock it out.

const Builder = preload("res://features/indoor/builder.gd")
const Props = preload("res://features/roads/road_props.gd")
const PersonScene = preload("res://features/people/person.tscn")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const NetScript = preload("res://features/wanted/net.gd")

const DRIVE_SPEED := 12.0
const SIGHT := 55.0
const NET_RANGE := 32.0
const AIM_TIME := 0.8
const JAM_RADIUS := 60.0
const DISH_HP := 8

## Script cost (tests / cost report): total usec spent in this class.
static var stat_usec := 0
var kind := "patrol"
var mgr = null                     # wanted.gd
var path := PackedVector3Array()   # lane points, driving order
var state := "drive"               # drive / parked / leave / gone
var s := 0.0
var _seg := 0
var deputies: Array = []           # {"p": Person, "cd": float, "aim": float, "laser": MeshInstance3D, "aim_to": Vector3}
var lights: Array = []             # [red mesh, blue mesh]
var siren: AudioStreamPlayer3D
var dish: Node3D
var dish_hp := DISH_HP
var dish_dead := false
var parked_t := 0.0
var _t := 0.0
var _lens: PackedFloat32Array
var hits := 0
var _red_mat: StandardMaterial3D
var _blue_mat: StandardMaterial3D


func setup(manager, unit_kind: String, lane: PackedVector3Array) -> void:
	mgr = manager
	kind = unit_kind
	set_path(lane)


func set_path(lane: PackedVector3Array) -> void:
	path = lane
	_lens = PackedFloat32Array()
	var acc = 0.0
	for i in path.size():
		if i > 0:
			acc += path[i].distance_to(path[i - 1])
		_lens.append(acc)
	s = 0.0
	state = "drive" if path.size() >= 2 else "parked"
	if path.size() >= 1:
		_place(0.0)


func _ready() -> void:
	var body = Node3D.new()
	body.name = "body"
	add_child(body)
	var b = Builder.new(body, null, 71 if kind == "patrol" else 73)
	Props.kinds(b)
	b.visibility_end = 400.0
	var t = Transform3D.IDENTITY
	var half = Vector3(2.3, 0.8, 0.95)
	if kind == "patrol":
		Props.sedan(b, t, Color(0.95, 0.95, 0.93), false)
		b.cube(-2.25, 2.25, 0.5, 0.68, -0.9, 0.9, Color("#2f5a3d"), false)     # green stripe
		b.cube(-0.6, 0.6, 1.52, 1.56, -0.7, 0.7, Color(0.15, 0.15, 0.16), false)  # bar base
	else:
		half = Vector3(3.2, 1.5, 1.2)
		b.cube(1.6, 3.2, 0.5, 2.3, -1.15, 1.15, Color("#4a5a3a"))            # cab
		b.cube(2.4, 3.15, 1.5, 2.15, -1.17, 1.17, Color("#25303a"), false)  # windscreen
		b.cube(-3.2, 1.5, 0.6, 3.0, -1.2, 1.2, Color("#5d6b4a"))             # box body
		b.cube(-3.2, 1.5, 1.6, 1.9, -1.21, 1.21, Color("#e0c84a"), false)    # stripe
		for wx in [-2.2, -1.2, 2.3]:
			for wz in [-1.1, 1.1]:
				b.cube(wx - 0.45, wx + 0.45, 0.0, 0.9, wz - 0.17, wz + 0.17, Color("#1e1e1e"), false)
		b.cube(-0.2, 0.2, 3.0, 5.2, -0.2, 0.2, Color("#7d8790"), false)        # mast
	b.finish()
	_red_mat = _lamp_mat(Color(1.0, 0.1, 0.08))
	_blue_mat = _lamp_mat(Color(0.15, 0.35, 1.0))
	var bar_y = 1.62 if kind == "patrol" else 3.08
	var bar_x = 0.0 if kind == "patrol" else 2.4
	for k in 2:
		var m = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = Vector3(0.3, 0.12, 0.55)
		m.mesh = bm
		m.material_override = _red_mat if k == 0 else _blue_mat
		m.position = Vector3(bar_x, bar_y, -0.33 if k == 0 else 0.33)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(m)
		lights.append(m)
	var lab = Label3D.new()
	lab.text = "SHERIFF" if kind == "patrol" else "SHERIFF  SIGNAL UNIT"
	lab.font_size = 64
	lab.pixel_size = 0.006
	lab.outline_size = 10
	lab.modulate = Color("#2f5a3d") if kind == "patrol" else Color("#e0c84a")
	lab.position = Vector3(0.0 if kind == "patrol" else -0.8, 0.95 if kind == "patrol" else 2.3, half.z + 0.02)
	lab.visibility_range_end = 80.0
	body.add_child(lab)
	var lab2 = lab.duplicate()
	lab2.position.z = -half.z - 0.02
	lab2.rotation.y = PI
	body.add_child(lab2)
	var box = BoxShape3D.new()
	box.size = half * 2.0
	AirsoftBody.make(self, box, Transform3D(Basis(), Vector3(0, half.y, 0)), func(p, f, _s): _on_hit(p, f, false), "responder")
	if kind == "jammer":
		dish = Node3D.new()
		dish.position = Vector3(0, 5.3, 0)
		add_child(dish)
		var dm = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.75
		cyl.bottom_radius = 0.2
		cyl.height = 0.35
		cyl.radial_segments = 14
		dm.mesh = cyl
		var mat = StandardMaterial3D.new()
		mat.albedo_color = Color(0.85, 0.87, 0.88)
		mat.metallic = 0.5
		mat.roughness = 0.35
		dm.material_override = mat
		dm.rotation = Vector3(PI * 0.5, 0, 0)
		dish.add_child(dm)
		var horn = MeshInstance3D.new()
		var hc = CylinderMesh.new()
		hc.top_radius = 0.05
		hc.bottom_radius = 0.05
		hc.height = 0.7
		horn.mesh = hc
		horn.position = Vector3(0, 0, 0.35)
		horn.rotation = Vector3(PI * 0.5, 0, 0)
		horn.material_override = _red_mat
		dish.add_child(horn)
		var sph = SphereShape3D.new()
		sph.radius = 0.85
		AirsoftBody.make(dish, sph, Transform3D.IDENTITY, func(p, f, _s): _on_hit(p, f, true), "jammer_dish")
	siren = AudioStreamPlayer3D.new()
	siren.stream = Sfx.stream("siren")
	siren.bus = &"SFX"
	siren.volume_db = -4.0 if kind == "patrol" else -10.0
	siren.max_distance = 220.0
	siren.unit_size = 18.0
	siren.position = Vector3(0, 1.6, 0)
	add_child(siren)
	siren.play(randf() * 3.0)


static func _lamp_mat(c: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 4.0
	return m


func _place(dist: float) -> void:
	if path.size() == 0:
		return
	if path.size() == 1:
		global_position = path[0]
		return
	while _seg < path.size() - 2 and _lens[_seg + 1] < dist:
		_seg += 1
	while _seg > 0 and _lens[_seg] > dist:
		_seg -= 1
	var a = path[_seg]
	var b = path[_seg + 1]
	var f = clampf((dist - _lens[_seg]) / maxf(_lens[_seg + 1] - _lens[_seg], 0.001), 0.0, 1.0)
	var p = a.lerp(b, f)
	var fwd = (b - a)
	fwd.y = 0.0
	if fwd.length() < 0.01:
		global_position = p
		return
	fwd = fwd.normalized()
	# Props face local +x.
	var z = fwd.cross(Vector3.UP).normalized()
	global_transform = Transform3D(Basis(fwd, Vector3.UP, z), p)


func total() -> float:
	return _lens[_lens.size() - 1] if _lens.size() > 0 else 0.0


func eye() -> Vector3:
	return global_position + Vector3(0, 1.6, 0)


func can_see(target: Vector3) -> bool:
	if state == "drive" and kind == "patrol":
		return false
	var range_m = SIGHT
	if dish != null and not dish_dead:
		range_m = 45.0
	var eyes = [eye()]
	for d in deputies:
		if is_instance_valid(d.p) and d.p.visible:
			eyes.append(d.p.global_position + Vector3(0, 1.6, 0))
	for e in eyes:
		if e.distance_to(target) < range_m and mgr.los(e, target):
			return true
	return false


func _process(delta: float) -> void:
	var _t0 = Time.get_ticks_usec()
	_inner_tick(delta)
	stat_usec += Time.get_ticks_usec() - _t0


func _inner_tick(delta: float) -> void:
	_t += delta
	# Light bar: alternate red / blue.
	var ph = fmod(_t * 3.0, 1.0) < 0.5
	if lights.size() == 2:
		lights[0].visible = ph or state == "gone"
		lights[1].visible = not ph
	match state:
		"drive", "leave":
			var spd = DRIVE_SPEED * clampf((total() - s) / 12.0 + 0.25, 0.25, 1.0)
			s = minf(s + spd * delta, total())
			_place(s)
			if s >= total() - 0.01:
				if state == "leave":
					state = "gone"
					queue_free()
					return
				_park()
		"parked":
			parked_t += delta
			if siren.playing and parked_t > 5.0:
				siren.stop()
			_update_deputies(delta)


func _park() -> void:
	state = "parked"
	parked_t = 0.0
	if kind == "patrol":
		if deputies.is_empty():
			for k in 2:
				var p = PersonScene.instantiate()
				p.preset = "deputy"
				p.seed = 3 + k * 5 + (get_instance_id() % 7)
				p.stay_put = true
				p.auto_greet = false
				p.look_range = 70.0
				p.anim_range = 80.0
				add_child(p)
				var laser = MeshInstance3D.new()
				var cm = CylinderMesh.new()
				cm.top_radius = 0.012
				cm.bottom_radius = 0.012
				cm.height = 1.0
				cm.radial_segments = 4
				cm.rings = 0
				laser.mesh = cm
				laser.material_override = _red_mat
				laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				laser.top_level = true
				laser.visible = false
				add_child(laser)
				deputies.append({"p": p, "cd": randf_range(1.5, 3.0) + k * 1.7, "aim": 0.0, "laser": laser, "aim_to": Vector3.ZERO})
		for k in deputies.size():
			var p: Node3D = deputies[k].p
			p.visible = true
			p.position = Vector3(-0.9 + k * 1.8, 0.0, 1.9)   # kerb side (local +z is the right of +x)
			p.rotation.y = 0.0
			if is_instance_valid(mgr.drone):
				p.look_at_target(mgr.drone)
				p.point_at(mgr.drone)
		if mgr:
			mgr.radio("Deputies on scene.")


## Back in the car and drive to a new lane path.
func reroute(lane: PackedVector3Array) -> void:
	for d in deputies:
		if is_instance_valid(d.p):
			d.p.visible = false
		d.laser.visible = false
		d.aim = 0.0
	siren.play()
	_seg = 0
	set_path(lane)


func leave() -> void:
	for d in deputies:
		if is_instance_valid(d.p):
			d.p.visible = false
		d.laser.visible = false
	if siren:
		siren.stop()
	var back = PackedVector3Array()
	var cur = global_position
	back.append(cur)
	for i in range(_seg, -1, -1):
		back.append(path[i])
	if back.size() < 2 or cur.distance_to(back[back.size() - 1]) < 5.0:
		queue_free()
		state = "gone"
		return
	_seg = 0
	set_path(back)
	state = "leave"


func _update_deputies(delta: float) -> void:
	if kind != "patrol" or mgr == null or not is_instance_valid(mgr.drone):
		return
	var dp: Vector3 = mgr.drone.global_position
	var nets = mgr.stars >= 2 and mgr.can_capture()
	for d in deputies:
		var p: Node3D = d.p
		if not is_instance_valid(p) or not p.visible:
			continue
		var hand = p.global_transform * Vector3(-0.2, 1.25, 0.4)
		if d.aim > 0.0:
			d.aim -= delta
			# Keep tracking (slowly) during the wind-up: the tell.
			d.aim_to = d.aim_to.lerp(dp, 1.0 - exp(-delta * 3.0))
			_laser(d.laser, hand, d.aim_to, fmod(d.aim, 0.16) < 0.1)
			if d.aim <= 0.0:
				d.laser.visible = false
				mgr.fire_net(hand, d.aim_to, self)
				d.cd = randf_range(3.5, 5.5)
			continue
		d.cd -= delta
		if nets and d.cd <= 0.0 and hand.distance_to(dp) < NET_RANGE and mgr.los(hand, dp):
			d.aim = AIM_TIME
			d.aim_to = dp
			p.point_at(mgr.drone)
			Sfx.play3d(self, "beep", hand, -2.0, 1.0, 60.0)
			mgr.warn_net(hand)


func _laser(l: MeshInstance3D, a: Vector3, b: Vector3, on: bool) -> void:
	var d = b - a
	var len = d.length()
	if len < 0.1:
		l.visible = false
		return
	l.visible = on
	var y = d / len
	var x = y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	var z = x.cross(y).normalized()
	l.global_transform = Transform3D(Basis(x, y * len, z), (a + b) * 0.5)


func _on_hit(point: Vector3, from_pos: Vector3, on_dish: bool) -> void:
	hits += 1
	Sfx.play3d(self, "tonk", point, -3.0, randf_range(0.9, 1.1), 60.0)
	if on_dish and not dish_dead:
		dish_hp -= 1
		if dish_hp <= 0:
			dish_dead = true
			dish.rotation = Vector3(0.9, 0.4, 0.3)
			Sfx.play3d(self, "spark", dish.global_position, 0.0, 1.0, 80.0)
			if mgr:
				mgr.on_jammer_down(self)
	if mgr:
		mgr.report_mischief("jammer_hit" if kind == "jammer" else "police_car", point, {"from": from_pos})


func jam_amount(target: Vector3) -> float:
	if kind != "jammer" or dish_dead or state != "parked":
		return 0.0
	var d = dish.global_position.distance_to(target)
	return clampf(1.0 - d / JAM_RADIUS, 0.0, 1.0)


func status() -> Dictionary:
	return {"kind": kind, "state": state, "position": global_position, "deputies": deputies.size(),
		"dish": ("down" if dish_dead else "up") if kind == "jammer" else ""}
