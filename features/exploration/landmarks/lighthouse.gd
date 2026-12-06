extends "res://features/exploration/landmark.gd"
## Lonely Lighthouse: a striped tower on a far peak whose sweeping beam can be
## seen from most of the map. Cache on the gallery balcony; the lantern room
## has no glass collision, so you can fly in and take the lens.

const H := 32.0


func _build() -> void:
	var kit = new_kit()
	var white = MeshKit.mat(Color("#f2efe8"))
	var red = MeshKit.mat(Color("#c1352b"))
	var rock = MeshKit.mat(Color("#6d665d"))
	var iron = MeshKit.mat(Color("#2b2d30"), 0.0, 0.5, 0.7)
	var lamp = MeshKit.mat(Color(1.0, 0.93, 0.6), 4.0)
	var glass = MeshKit.glass(Color(1.0, 0.95, 0.75, 0.25), 1.2)

	# Rocky plinth reaching well into the ground.
	kit.cyl(7.5, 10.0, 34.0, MeshKit.at(Vector3(0, -15.0, 0)), rock, 7)
	kit.cyl(6.0, 7.5, 2.0, MeshKit.at(Vector3(0, 3.0, 0)), rock, 7)
	# Tower in 4 m bands, tapering 4 m -> 2.6 m.
	var bands = 7
	for i in bands:
		var y0 = 4.0 + (H - 4.0) * i / bands
		var y1 = 4.0 + (H - 4.0) * (i + 1) / bands
		var r0 = lerp(4.0, 2.6, float(i) / bands)
		var r1 = lerp(4.0, 2.6, float(i + 1) / bands)
		kit.cyl(r1, r0, y1 - y0, MeshKit.at(Vector3(0, (y0 + y1) * 0.5, 0)), red if i % 2 else white, 10)
	# Door.
	kit.box(Vector3(0.3, 2.2, 1.3), MeshKit.at(Vector3(3.95, 5.1, 0)), iron, false)
	# Gallery deck and rail.
	kit.cyl(4.2, 4.2, 0.4, MeshKit.at(Vector3(0, H + 0.2, 0)), iron, 12)
	kit.torus(4.0, 4.15, MeshKit.at(Vector3(0, H + 1.3, 0)), iron, 16)
	# Lantern room: 6 thin mullions, glass (no collision), roof cone.
	var lr = 2.0
	for i in 6:
		var a = TAU * i / 6.0
		kit.box(Vector3(0.15, 3.2, 0.15), MeshKit.at(Vector3(cos(a) * lr, H + 2.0, sin(a) * lr)), iron)
	kit.cyl(lr, lr, 3.2, MeshKit.at(Vector3(0, H + 2.0, 0)), glass, 6, false)
	kit.cyl(0.2, lr + 0.4, 1.8, MeshKit.at(Vector3(0, H + 4.5, 0)), red, 8)
	kit.cyl(0.05, 0.12, 1.5, MeshKit.at(Vector3(0, H + 6.0, 0)), iron, 4, false)
	# The lamp itself on a pedestal.
	kit.cyl(0.35, 0.5, 0.9, MeshKit.at(Vector3(0, H + 0.85, 0)), iron, 6)
	kit.sphere(0.55, MeshKit.at(Vector3(0, H + 1.9, 0)), lamp, 8, false)
	add_mesh(kit)

	# Sweeping double beam, rotated on the GPU.
	var bk = MeshKit.new()
	var cone = CylinderMesh.new()
	cone.top_radius = 0.4
	cone.bottom_radius = 9.0
	cone.height = 160.0
	cone.radial_segments = 10
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var beam_mat = glow_material(Color(1.0, 0.92, 0.6), 0.55, 0.9, 0, 160.0)
	bk.add(cone, MeshKit.at(Vector3(80.4, 0, 0), Vector3(0, 0, 90)), beam_mat)
	bk.add(cone, MeshKit.at(Vector3(-80.4, 0, 0), Vector3(0, 0, -90)), beam_mat)
	var beam = MeshInstance3D.new()
	beam.name = "beam"
	beam.mesh = bk.commit()
	beam.position = Vector3(0, H + 1.9, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.custom_aabb = AABB(Vector3(-170, -12, -170), Vector3(340, 24, 340))
	add_child(beam)

	add_beacon(Vector3(0, H + 1.9, 0), Color(1.0, 0.9, 0.55), 0.9, 0.0, 2.2, 25.0)
	add_light(Vector3(0, H + 1.9, 0), Color(1.0, 0.9, 0.6), 2.0, 14.0, 160.0)

	add_cache("lighthouse_gallery", Vector3(-3.3, H + 0.4, 0.8), 6, 100, "Keeper's Chest")
	add_part("focusing_lens", Vector3(1.0, H + 0.4, -0.6))
