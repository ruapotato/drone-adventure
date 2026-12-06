extends "res://features/exploration/landmark.gd"
## Sky Shrine: a floating island in the balloon layer with a little temple and
## a violet beacon you can see from the meadow. The cache is in the temple;
## a drone part is tucked under the island's overhanging lip.

func _build() -> void:
	var kit = new_kit()
	var rock = MeshKit.mat(Color("#6b6259"))
	var rock_dark = MeshKit.mat(Color("#4d463f"))
	var grass = MeshKit.mat(Color("#4f9a3c"))
	var marble = MeshKit.mat(Color("#e9e4f2"), 0.0, 0.4)
	var violet = MeshKit.mat(Color(0.75, 0.4, 1.0), 2.5)

	# Lip (flat top slab) over an inverted rock cone.
	kit.cyl(16.0, 15.0, 1.6, MeshKit.at(Vector3(0, -0.8, 0)), rock, 9)
	kit.cyl(16.2, 16.2, 0.4, MeshKit.at(Vector3(0, 0.1, 0)), grass, 9, false)
	kit.cyl(14.0, 1.5, 20.0, MeshKit.at(Vector3(0, -11.6, 0)), rock_dark, 8)
	kit.cyl(5.0, 0.3, 10.0, MeshKit.at(Vector3(4.0, -24.0, 2.0), Vector3(0, 0, 10)), rock_dark, 6, false)
	# Temple: plinth, 6 columns, roof, little spire.
	kit.cyl(5.0, 5.4, 0.8, MeshKit.at(Vector3(0, 0.7, 0)), marble, 6)
	for i in 6:
		var a = TAU * i / 6.0
		kit.cyl(0.35, 0.4, 5.0, MeshKit.at(Vector3(cos(a) * 4.0, 3.6, sin(a) * 4.0)), marble, 6)
	kit.cyl(4.8, 4.8, 0.6, MeshKit.at(Vector3(0, 6.4, 0)), marble, 6)
	kit.cyl(0.2, 4.6, 2.5, MeshKit.at(Vector3(0, 7.9, 0)), marble, 6)
	kit.torus(1.4, 1.7, MeshKit.at(Vector3(0, 11.5, 0)), violet, 14)
	# A few boulders.
	kit.sphere(1.6, MeshKit.at(Vector3(-10, 0.8, 5), Vector3(0, 30, 0), Vector3(1, 0.7, 1.2)), rock, 6)
	kit.sphere(1.2, MeshKit.at(Vector3(8, 0.6, -9), Vector3(0, 70, 0), Vector3(1.3, 0.6, 1)), rock, 6)
	add_mesh(kit)

	add_beacon(Vector3(0, 11.5, 0), Color(0.75, 0.4, 1.0), 1.0, 0.0, 2.2, 30.0)
	add_light(Vector3(0, 3.0, 0), Color(0.8, 0.6, 1.0), 1.5, 9.0, 120.0)

	add_cache("sky_shrine_altar", Vector3(0, 1.1, 0), 6, 100, "Shrine Offering")
	# Under the lip: radius 14.2, ~1.3 m below the slab bottom. The cone's
	# surface is at radius ~13.1 there, so it's open air you reach from below.
	add_part("ceramic_bearings", Vector3(14.2, -3.4, 0.0))
