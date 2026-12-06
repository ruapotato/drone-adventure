extends StaticBody3D
## A hitbox on the airsoft collision layer (LAYER below). The drone and every
## mask-1 ray ignore it; only gun rounds (bullet.gd: mask 1 | LAYER) hit it.
## bullet.gd treats any body with airsoft_hit() as a target and calls it.
##
##   var hb = AirsoftBody.make(owner_node, shape, xf, on_hit)
## on_hit: Callable(point: Vector3, from_pos: Vector3, shape_index: int)
## `owner_ref` is what the wanted system classifies the hit by (a Person, a
## traffic vehicle, a responder...); `kind` is a short tag for it.

const LAYER := 1 << 10        # collision layer 11: airsoft targets only

var owner_ref: Object = null
var kind := ""
var on_hit: Callable


static func make(owner_node: Node3D, shape: Shape3D, xf: Transform3D, hit: Callable, tag := "") -> StaticBody3D:
	var b = StaticBody3D.new()
	b.set_script(load("res://features/wanted/airsoft_body.gd"))
	b.name = "airsoft_hitbox"
	b.collision_layer = LAYER
	b.collision_mask = 0
	b.owner_ref = owner_node
	b.kind = tag
	b.on_hit = hit
	var cs = CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	b.add_child(cs)
	owner_node.add_child(b)
	return b


func airsoft_hit(point: Vector3, from_pos: Vector3, shape_index := 0) -> void:
	if on_hit.is_valid():
		on_hit.call(point, from_pos, shape_index)
