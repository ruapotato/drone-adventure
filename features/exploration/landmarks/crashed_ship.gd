extends "res://features/exploration/landmark.gd"
## Crashed Saucer: an alien ship nose-down in a crater, glowing green. Its
## cockpit dome was thrown clear and lies on its side; the cache is inside
## the dome. A drone part hides in the wedge under the saucer's raised rim.

func _build() -> void:
	var kit = new_kit()
	var hull = MeshKit.mat(Color("#7d8a96"), 0.0, 0.35, 0.8)
	var dark = MeshKit.mat(Color("#2e3338"), 0.0, 0.5, 0.6)
	var green = MeshKit.mat(Color(0.3, 1.0, 0.35), 3.0)
	var dirt = MeshKit.mat(Color("#4b3a2a"))
	var glass = MeshKit.glass(Color(0.4, 1.0, 0.6, 0.35), 0.8)

	# Crater rim.
	kit.torus(13.0, 19.0, MeshKit.at(Vector3(0, 0.2, 0), Vector3.ZERO, Vector3(1, 0.35, 1)), dirt, 14)

	# The saucer, tilted 18 degrees and half buried. Pivot near the low rim.
	var tilt = MeshKit.at(Vector3(0, 1.5, 0), Vector3(0, 0, 18))
	kit.cyl(7.0, 15.0, 2.2, tilt * MeshKit.at(Vector3(0, 0.6, 0)), hull, 16)
	kit.cyl(15.0, 9.0, 1.6, tilt * MeshKit.at(Vector3(0, -1.3, 0)), dark, 16, false)
	kit.torus(14.4, 15.4, tilt * MeshKit.at(Vector3(0, -0.4, 0)), green, 20)
	kit.cyl(5.0, 7.0, 1.0, tilt * MeshKit.at(Vector3(0, 2.2, 0)), dark, 12, false)
	# Torn hole where the dome was, glowing reactor inside.
	kit.cyl(2.2, 2.2, 0.4, tilt * MeshKit.at(Vector3(0, 2.6, 0)), green, 10, false)

	# The dome, lying on its side a little way off: a hemisphere shell you
	# can fly into. Collision is the shell's trimesh.
	var dome_xf = MeshKit.at(Vector3(-17, 2.6, 9), Vector3(0, 35, 80))
	var dome = SphereMesh.new()
	dome.radius = 4.0
	dome.height = 4.0
	dome.is_hemisphere = true
	dome.radial_segments = 12
	dome.rings = 5
	kit.add(dome, dome_xf, glass)
	var shell = CollisionShape3D.new()
	shell.shape = dome.create_trimesh_shape()
	shell.transform = dome_xf
	body.add_child(shell)
	kit.torus(3.8, 4.4, dome_xf, hull, 14)

	# Scattered hull plates.
	var rng = RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 7:
		var a = rng.randf() * TAU
		var r = rng.randf_range(16.0, 26.0)
		kit.box(Vector3(rng.randf_range(1.5, 3.5), 0.25, rng.randf_range(1.0, 2.5)),
			MeshKit.at(Vector3(cos(a) * r, 0.4, sin(a) * r), Vector3(rng.randf_range(-25, 25), rng.randf() * 360, rng.randf_range(-25, 25))),
			hull if i % 2 else dark, false)
	add_mesh(kit)

	add_beacon(Vector3(0, 6, 0), Color(0.3, 1.0, 0.35), 1.2, 0.0, 1.6, 20.0)
	# Faint green column, a crash signal you can see over the hills.
	var col = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = 2.5
	cm.bottom_radius = 1.6
	cm.height = 120.0
	cm.radial_segments = 10
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	col.mesh = cm
	col.position = Vector3(0, 62, 0)
	col.material_override = glow_material(Color(0.3, 1.0, 0.4), 0.7, 0.0, 1, 0.0, -60.0, 60.0)
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(col)
	add_light(Vector3(0, 4, 0), Color(0.3, 1.0, 0.4), 3.0, 18.0, 150.0)
	add_light(Vector3(-17, 2.5, 9), Color(0.3, 1.0, 0.5), 1.5, 6.0, 80.0)

	add_cache("crashed_ship_dome", Vector3(-18.0, 0.9, 9.7), 6, 70, "Pilot's Stash")
	# High side of the tilted saucer (+X): the underside is ~3.4 m up at
	# x = 11, leaving a low wedge of air between hull and ground.
	add_part("alien_capacitor", Vector3(11.0, 0.6, -2.0))
