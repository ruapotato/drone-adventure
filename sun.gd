extends DirectionalLight3D

var drone


func _ready():
	drone = get_drone()


func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))
	
# Sun energy and colour are driven by world.gd's day/night cycle
# (update_sky_energy); this used to force full brightness every frame.
