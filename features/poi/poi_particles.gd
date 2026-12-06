extends GPUParticles3D
## Particles owned by a POI (smoke, spray): emit only while the drone is
## within `active_range` (poi.gd calls poi_tick every 0.25 s).

@export var active_range := 650.0


func poi_tick(_drone_pos: Vector3, dist: float) -> void:
	var on = dist < active_range
	if emitting != on:
		emitting = on
