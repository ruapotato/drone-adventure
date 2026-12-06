extends Node3D
## The tutorial's stand-in person: a Person (features/people) that keeps an
## eye on the drone. It used to be a capsule with two eyes turned with
## look_at(); the Person now turns its head and body itself.

var drone
var world

# Called when the node enters the scene tree for the first time.
func _ready():
	drone = get_drone()
	world = drone.get_parent()
	$person.look_at_target(drone)

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))
