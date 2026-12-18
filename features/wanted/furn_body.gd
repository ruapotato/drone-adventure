extends StaticBody3D
## The collision boxes of breakable furniture (features/wanted/furniture.gd):
## one body per breakable set, on the world layer (the drone bumps into the
## furniture as before), passing gun rounds on to its set.


func airsoft_hit(point: Vector3, from_pos: Vector3, shape_index := 0) -> void:
	var s = get_parent()
	if s != null and s.has_method("furn_hit"):
		s.furn_hit(self, point, from_pos, shape_index)
