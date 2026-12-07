extends Node3D
@onready var dog = preload("res://dog.tscn")
@onready var tmp_mesh = $tmp_mesh
var drone
var spawn_range = 80
var spawned = false
## The instance library scatters these thickly: only KEEP_OF of them have a
## dog at home (picked by position, so it is the same ones every run).
const KEEP_NUM := 2
const KEEP_OF := 5


func _ready():
	tmp_mesh.hide()
	drone = get_drone()
	if posmod(hash(Vector3i(global_position.round())), KEEP_OF) >= KEEP_NUM:
		spawned = true      # nobody home
		set_process(false)
	
func get_drone():
	var root_i_hope = get_parent()
	#print(root_i_hope.name)
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	if global_position.distance_to(drone.global_position) < spawn_range:
		if not spawned:
			add_child(dog.instantiate())
			spawned = true
			set_process(false)
