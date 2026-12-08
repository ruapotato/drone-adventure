extends StaticBody3D
## Something a back-country find wants shot, painted, shocked or carried
## (wilds.gd makes these when a find comes into range). It lives on the
## airsoft layer only, so the drone flies through it and rounds, paintballs,
## the shock pulse and the claw all see it:
##   airsoft_hit()                       a gun round
##   paint_hit()                         a paintball
##   shock_hit()                         the shock pulse (group "shockable")
##   claw_grabbed() / claw_released()    the grabber claw (group "grabbable")
## Each goes to cb(kind, index, value): "shot" | "paint" | "shock" | "grab" | "drop".

const AIRSOFT_LAYER := 1 << 10

var cb: Callable
var index := 0


static func make(parent: Node3D, kind: String, pos: Vector3, radius: float, call: Callable, idx := 0) -> StaticBody3D:
	var b = StaticBody3D.new()
	b.set_script(load("res://features/wilds/wilds_target.gd"))
	b.name = "target_%s_%d" % [kind, idx]
	b.cb = call
	b.index = idx
	b.collision_layer = AIRSOFT_LAYER
	b.collision_mask = 0
	b.position = pos
	var cs = CollisionShape3D.new()
	var s = SphereShape3D.new()
	s.radius = radius
	cs.shape = s
	b.add_child(cs)
	if kind == "shock":
		b.add_to_group("shockable")
	elif kind == "grab":
		b.add_to_group("grabbable")
	parent.add_child(b)
	return b


func _send(kind: String, value = null) -> void:
	if cb.is_valid():
		cb.call(kind, index, value)


func airsoft_hit(_point: Vector3, _from_pos: Vector3, _shape_index := 0) -> void:
	_send("shot")


func paint_hit(_point: Vector3, _normal: Vector3, color: Color) -> void:
	_send("paint", color)


func shock_hit(_drone, strength: float) -> void:
	_send("shock", strength)


func claw_grabbed(_drone) -> void:
	_send("grab")


func claw_released(_drone, velocity: Vector3) -> void:
	_send("drop", velocity)
