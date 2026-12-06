extends AnimatableBody3D
## A spinning obstacle (ceiling fan, duct fan). The indoor root switches
## `active` on only while the drone is close, so idle fans cost nothing.

var axis := Vector3.UP
var speed := 10.0  # rad/s
var active := false:
	set(value):
		active = value
		set_physics_process(value)


func _ready():
	set_physics_process(active)


func _physics_process(delta):
	rotate_object_local(axis, speed * delta)
