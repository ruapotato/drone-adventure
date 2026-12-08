extends Node3D
## Easter eggs: the one-off finds (candy_data.gd EGGS). The original
## eighteen are mostly found by flying to them; the toys (candy_toys.gd) and
## the secret in every house (candy_homes.gd) call find() themselves. A few
## have their own trick here:
##   jawbreaker  takes 50 hits (rounds or bumps), then gives up its prize
##   button      the DO NOT PRESS gumdrop on the square: a sprinkle storm
##   golden      the one golden gumball machine in the market
##   cherry      pop the cherry on the tallest cake
##   fountain    get behind the chocolate curtain
##   diary       a new page each visit
## Found eggs are kept in city.st().eggs and pay once.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")

const JAW_HITS := 50
const JAW_RADIUS := 2.0
const JAW_LAYERS := [Color(0.95, 0.95, 1.0), Color(1.0, 0.45, 0.6), Color(1.0, 0.85, 0.3), Color(0.4, 0.85, 0.5), Color(0.4, 0.6, 1.0)]

var city
var _t := 0.0
var _diary_cd := 0.0
var _diary_page := 0
var jaw: StaticBody3D = null
var jaw_mesh: MeshInstance3D
var jaw_mat: StandardMaterial3D
var jaw_label: Label3D
var jaw_centre := Vector3.ZERO
var _jaw_cd := 0.0


func _ready() -> void:
	_build_jawbreaker()


func found(id: String) -> bool:
	return city.st().eggs.has(id)


func find(id: String) -> void:
	if found(id) or not D.EGGS.has(id):
		return
	var e: Dictionary = D.EGGS[id]
	city.st().eggs[id] = 1
	var p = int(e.get("pay", 0))
	if id != "jawbreaker":
		city.pay(p)
	city.save_soon()
	city.hud.play("finish")
	city.toast("Candy City finds %d/%d: %s.  %s%s" % [count(), D.EGGS.size(), e.name, e.text, ("  +%d crystals" % p) if p > 0 else ""])
	# Sets (candy_data.gd SETS): the bonus is a find of its own.
	for sid in D.SETS:
		if not found(sid) and id in D.SETS[sid]:
			var have = 0
			for m in D.SETS[sid]:
				if found(m):
					have += 1
			if have >= D.SETS[sid].size():
				find(sid)
			else:
				city.toast("%s: %d of %d." % [D.EGGS[sid].name, have, D.SETS[sid].size()])


## How many of the finds in the save are still in the catalogue.
func count() -> int:
	var n = 0
	for id in city.st().eggs:
		if D.EGGS.has(id):
			n += 1
	return n


func tick(delta: float) -> void:
	_jaw_cd = maxf(0.0, _jaw_cd - delta)
	_diary_cd = maxf(0.0, _diary_cd - delta)
	_jaw_bump()
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.2
	var dp: Vector3 = city.dpos()
	for id in D.EGGS:
		var e: Dictionary = D.EGGS[id]
		if not e.has("pos"):
			continue
		var kind = str(e.get("kind", "near"))
		var p: Vector3 = e.pos
		if kind == "ring":
			# Behind the curtain: between the fountain's column and the fall.
			var flat = Vector2(dp.x - p.x, dp.z - p.z).length()
			if flat > 1.25 and flat < 3.2 and absf(dp.y - p.y) < 1.3:
				find(id)
			continue
		if dp.distance_to(p) > float(e.r):
			continue
		if kind == "diary" and _diary_cd <= 0.0:
			_diary_cd = 12.0
			city.toast("Field diary. " + D.DIARY[_diary_page % D.DIARY.size()])
			_diary_page += 1
		find(id)


## candy_city.gd: a prop broke.
func on_break(it: Dictionary, wpos: Vector3) -> void:
	match it.tag:
		"button":
			city.sprinkle_storm(30.0)
			if found("button"):
				city.toast("It still says DO NOT PRESS. Sprinkle storm!")
			find("button")
		"golden":
			if not found("golden") and city.world and city.world.has_method("add_crystal_to_world"):
				pass
			find("golden")
		"top_cherry":
			find("cherry")


# --- The Great Jawbreaker -----------------------------------------------------------

func _hits() -> int:
	return int(city.st().get("jaw", 0))


func _build_jawbreaker() -> void:
	jaw_centre = D.ISLANDS.jaw[0] + Vector3(0, 0.4 + JAW_RADIUS, 0)
	jaw = StaticBody3D.new()
	jaw.name = "jawbreaker"
	jaw.position = jaw_centre
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 1.0
	cs.shape = sh
	jaw.add_child(cs)
	jaw_mesh = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	jaw_mesh.mesh = sm
	jaw_mat = StandardMaterial3D.new()
	jaw_mat.roughness = 0.15
	jaw_mat.metallic_specular = 0.8
	jaw_mesh.material_override = jaw_mat
	jaw_mesh.visibility_range_end = 600.0
	jaw.add_child(jaw_mesh)
	add_child(jaw)
	var ball = SphereShape3D.new()
	ball.radius = 1.03
	AirsoftBody.make(jaw, ball, Transform3D(), func(point: Vector3, _from: Vector3, _shape: int): hit(point), "jawbreaker")
	jaw_label = Label3D.new()
	jaw_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	jaw_label.pixel_size = 0.008
	jaw_label.font_size = 56
	jaw_label.outline_size = 12
	jaw_label.position = jaw_centre + Vector3(0, JAW_RADIUS + 1.0, 0)
	jaw_label.visibility_range_end = 40.0
	add_child(jaw_label)
	_jaw_look()


func _jaw_look() -> void:
	var h = _hits()
	if h >= JAW_HITS:
		# Cracked: what is left is Jawbreaker Jr.
		jaw.scale = Vector3.ONE * 0.3
		jaw.position = jaw_centre - Vector3(0, JAW_RADIUS - 0.3, 0)
		jaw_mat.albedo_color = Color(1.0, 0.8, 0.2)
		jaw_label.text = "Jawbreaker Jr.\n(give it a few centuries)"
		jaw_label.position = jaw.position + Vector3(0, 1.0, 0)
		return
	var s = JAW_RADIUS * (1.0 - 0.35 * h / JAW_HITS)
	jaw.scale = Vector3.ONE * s
	jaw.position = jaw_centre - Vector3(0, JAW_RADIUS - s, 0)
	jaw_mat.albedo_color = JAW_LAYERS[mini(h / 10, JAW_LAYERS.size() - 1)]
	jaw_label.text = "" if h == 0 else "%d / %d" % [h, JAW_HITS]


## One hit on the jawbreaker (a round, or the drone itself).
func hit(point: Vector3) -> void:
	var h = _hits()
	if h >= JAW_HITS:
		return
	h += 1
	city.st()["jaw"] = h
	city.save_soon()
	Sfx.play3d(self, "tonk", point, -2.0, 0.8 + 0.6 * h / JAW_HITS, 60.0)
	_chips(point, JAW_LAYERS[mini((h - 1) / 10, JAW_LAYERS.size() - 1)], 8)
	if h % 10 == 0 and h < JAW_HITS:
		city.toast("The jawbreaker loses a layer. %d hits to go." % (JAW_HITS - h))
	if h >= JAW_HITS:
		Sfx.play3d(self, "glass", point, 4.0, 0.6, 120.0)
		for c in JAW_LAYERS:
			_chips(city.to_world(jaw_centre), c, 30)
		if city.world and city.world.has_method("add_crystal_to_world"):
			for i in 5:
				var a = TAU * i / 5
				city.world.add_crystal_to_world(int(D.EGGS.jawbreaker.pay) / 5, city.to_world(jaw_centre) + Vector3(cos(a) * 2.0, 0.3, sin(a) * 2.0))
		find("jawbreaker")
	_jaw_look()


func _jaw_bump() -> void:
	if _jaw_cd > 0.0 or _hits() >= JAW_HITS:
		return
	var d: Node = city.drone
	var p: Vector3 = d.global_position
	var c: Vector3 = jaw.global_position
	if p.distance_to(c) < jaw.scale.x + 0.22 and d.linear_velocity.length() > 1.2:
		_jaw_cd = 0.35
		hit(c + (p - c).normalized() * jaw.scale.x)


func _chips(pos: Vector3, col: Color, n: int) -> void:
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = n
	p.lifetime = 1.2
	p.local_coords = false
	var m = BoxMesh.new()
	m.size = Vector3(0.12, 0.05, 0.1)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.2
	m.material = mat
	p.mesh = m
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 5.0
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
