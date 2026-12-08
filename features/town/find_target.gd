extends StaticBody3D
## The thing a one-off secret wants shot, painted, shocked or carried
## (town.gd makes one per target when the secret comes into range):
##   airsoft_hit()   a gun round (features/wanted bullet.gd)
##   paint_hit()     a paintball
##   shock_hit()     the shock pulse (group "shockable")
##   claw_grabbed() / claw_released()   the grabber claw (group "grabbable")
## Each call goes to `cb`(kind, index, value): kind = "shot" | "paint" |
## "shock" | "grab" | "drop"; value = the paint colour, the shock strength,
## the release velocity.

const AIRSOFT_LAYER := 1 << 10

var cb: Callable
var index := 0


static func make(parent: Node3D, kind: String, xf: Transform3D, shape: Shape3D, call: Callable, idx := 0) -> StaticBody3D:
	var b = StaticBody3D.new()
	b.set_script(load("res://features/town/find_target.gd"))
	b.name = "target_%s_%d" % [kind, idx]
	b.cb = call
	b.index = idx
	# Paint lands on what a paintball can hit (the world layer too: these sit
	# on something solid); the rest are for rounds, pulses and the claw only.
	b.collision_layer = (1 | AIRSOFT_LAYER) if kind == "paint" else AIRSOFT_LAYER
	b.collision_mask = 0
	b.transform = xf
	var cs = CollisionShape3D.new()
	cs.shape = shape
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
