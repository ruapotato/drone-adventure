extends AnimatableBody3D
## Something to shoot down for a "defeat" step (Marge's alien probe).
## Bullets find it the usual way: it is on collision layer 1 and has a
## `life` field, so features/combat's rounds call world.hurt(body, damage)
## and world.hurt subtracts from `life`. The name must not contain "crow",
## "ufo", "crystal" or "dog": world.hurt special-cases those.

const Props = preload("res://features/quests/quest_props.gd")

var life := 6.0
var max_life := 6.0
var center := Vector3.ZERO
var radius := 7.0
var dead := false
var gone := false
var t := 0.0
var model: Node3D
var _last_life := 6.0
var _flash := 0.0


func setup(at: Vector3, hp: float, orbit: float) -> void:
	center = at
	life = hp
	max_life = hp
	_last_life = hp
	radius = orbit
	name = "q_probe"


func _ready() -> void:
	sync_to_physics = false
	collision_layer = 1
	collision_mask = 0
	var cs = CollisionShape3D.new()
	var s = CylinderShape3D.new()
	s.radius = 0.65
	s.height = 0.5
	cs.shape = s
	add_child(cs)
	model = Props.probe()
	add_child(model)
	global_position = center + Vector3(radius, 0, 0)


func _physics_process(delta: float) -> void:
	if gone:
		return
	t += delta
	if dead:
		# Tumble down, then vanish in a puff.
		global_position += Vector3(0, -6.0 * delta, 0)
		model.rotation += Vector3(4.0, 7.0, 2.0) * delta
		model.scale = model.scale.lerp(Vector3.ONE * 0.05, delta * 2.0)
		if t > 1.2:
			gone = true
			visible = false
			collision_layer = 0
		return
	if life < _last_life:
		_flash = 0.15
		radius = max(3.0, radius - 0.4)
	_last_life = life
	var a = t * (0.55 + 0.4 * (1.0 - life / max_life))
	var p = center + Vector3(cos(a) * radius, sin(t * 1.7) * 1.2, sin(a) * radius)
	global_position = p
	model.rotation.y += delta * 3.0
	for k in 6:
		var b = model.get_node_or_null("blink%d" % k)
		if b:
			b.visible = int(t * 6.0 + k) % 6 < 3
	if _flash > 0.0:
		_flash -= delta
		model.scale = Vector3.ONE * (1.25 if _flash > 0.0 else 1.0)
	if life <= 0.0:
		dead = true
		t = 0.0
