extends RigidBody3D
## Something the drone's grabber claw can pick up and take somewhere
## (group "grabbable"; meta "claw_mass"; claw_grabbed / claw_released).
## It sits frozen at `home` until grabbed. Let go within `target_r` of
## `target` (both city space) and on_deliver(self) is called; left anywhere
## else, or dropped off the city, it finds its own way home.

var city
var home := Vector3.ZERO
var target := Vector3.ZERO
var target_r := 1.0
var on_deliver := Callable()
var held := false
var _away := 0.0


func _ready() -> void:
	add_to_group("grabbable")
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	set_physics_process(false)


func claw_grabbed(_drone) -> void:
	held = true
	_away = 0.0
	set_physics_process(true)


func claw_released(_drone, velocity: Vector3) -> void:
	held = false
	_away = 0.0
	# The claw puts back the freeze it found (we wait frozen): let it fall.
	freeze = false
	linear_velocity = velocity


func go_home() -> void:
	held = false
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_position = city.to_world(home)
	rotation = Vector3.ZERO
	set_physics_process(false)


func _physics_process(delta: float) -> void:
	if held:
		return
	var p: Vector3 = global_position - city.global_position
	if p.distance_to(target) < target_r:
		var fn = on_deliver
		go_home()
		if fn.is_valid():
			fn.call(self)
		return
	_away += delta
	if _away > 45.0 or p.y < home.y - 150.0:
		go_home()
