extends "res://features/exploration/landmark.gd"
## A stand-alone hidden cache (no landmark structure, not on the compass).

@export var cache_id := ""
@export var cache_label := "Hidden Cache"
@export var crystal_count := 5
@export var crystal_value := 80
## Small glowing hint crystals around the cache, so it's findable once close.
@export var hint_crystals := true


func _build() -> void:
	if hint_crystals:
		var kit = new_kit()
		var m = MeshKit.mat(Color(1.0, 0.75, 0.3), 1.6, 0.2)
		for i in 3:
			var a = TAU * i / 3.0 + 0.4
			var xf = MeshKit.at(Vector3(cos(a) * 1.4, 0.4, sin(a) * 1.4), Vector3(0, -rad_to_deg(a), 0)) \
				* MeshKit.at(Vector3.ZERO, Vector3(0, 0, -20))
			kit.cyl(0.0, 0.25, 1.0, xf, m, 4, false)
		add_mesh(kit, "hint", 120.0, false)
	add_cache(cache_id, Vector3(0, 0.05, 0), crystal_count, crystal_value, cache_label)
