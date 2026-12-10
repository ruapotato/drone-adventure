extends "res://features/replay/event_base.gd"
## Kite stuck in a tree: shake it loose. Fly into the kite and stay on it (or
## bump it, back off and come again): three shakes and it drops to the kid
## waiting below. The whole tree is solid, branches included, and tree and
## kid stay where they are afterwards (events.gd keeps a finished event's
## props until the pilot has flown off).

const TUGS := 3

var kite: Node3D
var kid: Node3D
var base := Vector3.ZERO
var tugs := 0
var armed := true
var _rearm := 0.0
var _tag: Label3D = null
var falling := false
var _fall_t := 0.0


func _init() -> void:
	title = "Kite in a tree"
	announce = "Valley event: a kid's kite is stuck up a tree, and the kid is being very brave about it."
	detail = "Fly into the kite and keep bumping it: %d good shakes and it drops." % TUGS
	label = "Kite"
	win_text = "Kite down, kid delighted, tree unharmed."
	duration = 120.0
	base_pay = 50
	engage_radius = 25.0


func setup() -> bool:
	var c = find_spot(45.0, 100.0)
	if c == null:
		return false
	base = c
	var tree = Node3D.new()
	add_child(tree)
	tree.global_position = c
	part(tree, cyl(0.22, 0.34, 7.0), Vector3(0, 3.5, 0), mat(Color(0.36, 0.25, 0.16)))
	part(tree, cyl(0.2, 2.8, 5.0), Vector3(0, 8.0, 0), mat(Color(0.18, 0.42, 0.2)))
	part(tree, cyl(0.0, 2.0, 3.6), Vector3(0, 11.0, 0), mat(Color(0.2, 0.47, 0.22)))
	var body = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	var cs = CylinderShape3D.new()
	cs.radius = 0.34
	cs.height = 7.0
	shape.shape = cs
	shape.position.y = 3.5
	body.add_child(shape)
	# The branches are solid too: a cone for each tier of the canopy.
	for tier in [[2.8, 5.0, 8.0], [2.0, 3.6, 11.0]]:
		var cone = CollisionShape3D.new()
		var hull = ConvexPolygonShape3D.new()
		var pts = PackedVector3Array([Vector3(0, tier[1] * 0.5, 0)])
		for k in 10:
			var ang = TAU * k / 10.0
			pts.append(Vector3(cos(ang) * tier[0], -tier[1] * 0.5, sin(ang) * tier[0]))
		hull.points = pts
		cone.shape = hull
		cone.position.y = tier[2]
		body.add_child(cone)
	tree.add_child(body)
	var a = rng.randf() * TAU
	kite = Node3D.new()
	add_child(kite)
	# Caught on the outside of the lower cone (radius about 1.2 m at this
	# height): clear of the branches, so it can be seen and reached.
	kite.global_position = c + Vector3(cos(a) * 1.75, 8.6, sin(a) * 1.75)
	part(kite, box(Vector3(0.75, 0.75, 0.02)), Vector3.ZERO, mat(Color(1.0, 0.25, 0.2), 0.4), Vector3(0, 0, 45))
	part(kite, cyl(0.008, 0.008, 1.4), Vector3(0, -1.1, 0), mat(Color(1.0, 0.9, 0.3), 0.4))
	kite.rotation.y = a
	kid = person(self, c + Vector3(cos(a) * 4.0, 0, sin(a) * 4.0), "townsfolk", 1 + rng.randi() % 40, 0.7)
	kid.global_position.y = ground(kid.global_position.x, kid.global_position.z)
	_tag = tag(kid, "My kite!", Vector3(0, 2.6, 0))
	marker = kite
	return true


func tick(delta: float) -> void:
	if falling:
		_fall_t += delta
		var gy = ground(kite.global_position.x, kite.global_position.z) + 0.4
		kite.global_position.y = maxf(kite.global_position.y - 3.0 * delta, gy)
		kite.rotation.z = sin(_fall_t * 5.0) * 0.5
		if kite.global_position.y <= gy + 0.01:
			if kid.has_method("cheer"):
				kid.cheer()
			if _tag != null:
				_tag.text = "You got it! Thank you!"
			falling = false
			succeed()
		return
	var d = dist_to(kite.global_position)
	_rearm -= delta
	if (armed or _rearm <= 0.0) and d < 1.25:
		armed = false
		_rearm = 0.7
		tugs += 1
		kite.rotation.z += 0.5
		if tugs >= TUGS:
			falling = true
		else:
			replay.toast(["It moved!", "Nearly... one more!"][mini(tugs - 1, 1)], 2.0)
	elif not armed and d > 1.9:
		armed = true
	progress = "Nudges: %d / %d" % [tugs, TUGS]
