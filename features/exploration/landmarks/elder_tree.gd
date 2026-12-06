extends "res://features/exploration/landmark.gd"
## The Elder Tree: a huge low-poly tree on a ridge, glowing seed pods in the
## canopy at night. A cache sits on the very top of the crown; a drone part
## hides in a hollow under the arch of its roots.

func _build() -> void:
	var kit = new_kit()
	var bark = MeshKit.mat(Color("#5b4433"))
	var bark_dark = MeshKit.mat(Color("#3e2e22"))
	var leaf = MeshKit.mat(Color("#2f6b2a"))
	var leaf2 = MeshKit.mat(Color("#3f8a33"))
	var pod = MeshKit.mat(Color(0.7, 1.0, 0.5), 2.5)

	# Root mass doubles as the foundation.
	kit.cyl(7.0, 10.0, 20.0, MeshKit.at(Vector3(0, -9.0, 0)), bark_dark, 7)
	# Trunk in three tapering sections, slight lean.
	kit.cyl(5.0, 6.5, 22.0, MeshKit.at(Vector3(0, 11.0, 0)), bark, 7)
	kit.cyl(3.6, 5.0, 20.0, MeshKit.at(Vector3(0.6, 32.0, 0.3), Vector3(0, 0, -3)), bark, 7)
	kit.cyl(2.2, 3.6, 18.0, MeshKit.at(Vector3(1.6, 50.0, 0.6), Vector3(0, 0, -5)), bark, 6)

	# Root arches, each a beam from trunk to ground. The +X one leaves a
	# hollow beneath it.
	for i in 6:
		var a = TAU * i / 6.0 + 0.3
		var out = Vector3(cos(a), 0, sin(a))
		kit.beam(out * 4.5 + Vector3(0, 7, 0), out * 13.0 + Vector3(0, -1.0, 0), 2.2, bark_dark)
	kit.beam(Vector3(5.5, 4.0, -1.0), Vector3(12.0, 2.6, -1.0), 2.0, bark_dark)

	# Branches.
	var rng = RandomNumberGenerator.new()
	rng.seed = 1717
	var tips = []
	for i in 7:
		var a = TAU * i / 7.0 + rng.randf_range(-0.3, 0.3)
		var y0 = rng.randf_range(34.0, 52.0)
		var start = Vector3(cos(a) * 2.0, y0, sin(a) * 2.0)
		var tip = Vector3(cos(a) * rng.randf_range(13.0, 19.0), y0 + rng.randf_range(8.0, 14.0), sin(a) * rng.randf_range(13.0, 19.0))
		kit.beam(start, tip, 1.3, bark)
		tips.append(tip)
	# Canopy blobs on branch tips and a crown on top.
	for i in tips.size():
		var t: Vector3 = tips[i]
		kit.sphere(rng.randf_range(7.0, 9.5), MeshKit.at(t + Vector3(0, 2.5, 0), Vector3(0, rng.randf() * 360, 0), Vector3(1, 0.7, 1)), leaf if i % 2 else leaf2, 7)
	kit.sphere(11.0, MeshKit.at(Vector3(2.0, 66.0, 0.8), Vector3.ZERO, Vector3(1, 0.65, 1)), leaf2, 8)
	# Glowing seed pods hanging under the canopy.
	for i in 9:
		var t: Vector3 = tips[i % tips.size()]
		kit.sphere(0.6, MeshKit.at(t + Vector3(rng.randf_range(-4, 4), -4.0, rng.randf_range(-4, 4))), pod, 6, false)
	add_mesh(kit)

	add_beacon(Vector3(2.0, 74.0, 0.8), Color(0.6, 1.0, 0.45), 0.8, 0.0, 1.5, 18.0)
	add_light(Vector3(9.0, 1.6, -1.0), Color(0.6, 1.0, 0.5), 1.0, 5.0, 60.0)

	# On top of the crown (crown top is at ~66 + 11*0.65 = 73).
	add_cache("elder_tree_crown", Vector3(2.0, 73.2, 0.8), 6, 80, "Crown Cache")
	add_part("solar_film", Vector3(9.0, 0.7, -1.0))
