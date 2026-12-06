extends "res://features/exploration/landmark.gd"
## Old Radio Tower: a 60 m lattice mast on a ridge with blinking red
## aircraft lights. Cache on the service platform at 40 m; a drone part
## inside the radio shack at its foot.

const H := 60.0
const BASE := 5.0
const TOP := 1.0


func _half_at(y: float) -> float:
	return lerp(BASE, TOP, y / H)


func _build() -> void:
	var kit = new_kit()
	var steel = MeshKit.mat(Color("#b4422f"), 0.0, 0.6, 0.4)
	var white = MeshKit.mat(Color("#e8e4dc"), 0.0, 0.6, 0.3)
	var concrete = MeshKit.mat(Color("#8a8a86"))
	var roof = MeshKit.mat(Color("#4a4f55"), 0.0, 0.5, 0.5)

	# Foundation: deep enough to stay put if the hill gets blasted.
	kit.box(Vector3(14, 30, 14), MeshKit.at(Vector3(0, -14.6, 0)), concrete)

	# Legs and X braces in 10 m bays, alternating red/white like a real mast.
	var corners = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	var bays = 6
	for b in bays:
		var y0 = H * b / bays
		var y1 = H * (b + 1) / bays
		var m = steel if b % 2 == 0 else white
		for i in 4:
			var c0: Vector2 = corners[i]
			var c1: Vector2 = corners[(i + 1) % 4]
			var a0 = Vector3(c0.x * _half_at(y0), y0, c0.y * _half_at(y0))
			var a1 = Vector3(c0.x * _half_at(y1), y1, c0.y * _half_at(y1))
			var b0 = Vector3(c1.x * _half_at(y0), y0, c1.y * _half_at(y0))
			var b1 = Vector3(c1.x * _half_at(y1), y1, c1.y * _half_at(y1))
			kit.beam(a0, a1, 0.5, m)
			kit.beam(a0, b1, 0.18, m, false)
			kit.beam(b0, a1, 0.18, m, false)
			kit.beam(a1, b1, 0.22, m, false)
	# Mast on top.
	kit.cyl(0.25, 0.4, 15.0, MeshKit.at(Vector3(0, H + 7.5, 0)), white, 6)
	# Dish and panel antennas.
	kit.cyl(1.6, 0.4, 0.6, MeshKit.at(Vector3(1.6, 50, 0), Vector3(0, 0, 90)), white, 10, false)
	kit.box(Vector3(0.3, 2.4, 0.9), MeshKit.at(Vector3(0, 54, -1.7)), white, false)

	# Service platform at 40 m with a low rail.
	var py = 40.0
	var ph = _half_at(py) + 1.6
	kit.box(Vector3(ph * 2, 0.25, ph * 2), MeshKit.at(Vector3(0, py, 0)), roof)
	for i in 4:
		var c0: Vector2 = corners[i]
		var c1: Vector2 = corners[(i + 1) % 4]
		kit.beam(Vector3(c0.x * ph, py + 0.9, c0.y * ph), Vector3(c1.x * ph, py + 0.9, c1.y * ph), 0.08, white, false)

	# Radio shack at the foot (walls with a doorway facing +X, hollow inside).
	var sx = 9.5
	kit.box(Vector3(5, 0.3, 4), MeshKit.at(Vector3(sx, 0.15, 0)), concrete)
	kit.box(Vector3(5, 3, 0.25), MeshKit.at(Vector3(sx, 1.65, -2)), white)
	kit.box(Vector3(5, 3, 0.25), MeshKit.at(Vector3(sx, 1.65, 2)), white)
	kit.box(Vector3(0.25, 3, 4), MeshKit.at(Vector3(sx - 2.5, 1.65, 0)), white)
	kit.box(Vector3(0.25, 3, 1.3), MeshKit.at(Vector3(sx + 2.5, 1.65, -1.35)), white)
	kit.box(Vector3(0.25, 3, 1.3), MeshKit.at(Vector3(sx + 2.5, 1.65, 1.35)), white)
	kit.box(Vector3(0.25, 0.9, 1.4), MeshKit.at(Vector3(sx + 2.5, 2.7, 0)), white)
	kit.box(Vector3(5.6, 0.3, 4.6), MeshKit.at(Vector3(sx, 3.3, 0), Vector3(0, 0, 4)), roof)
	# Rack of old radio gear inside.
	kit.box(Vector3(0.8, 1.8, 2.5), MeshKit.at(Vector3(sx - 1.9, 1.2, 0)), roof, false)
	add_mesh(kit)

	add_beacon(Vector3(0, H + 15.4, 0), Color(1.0, 0.1, 0.05), 0.7, 3.0, 3.0, 30.0)
	add_beacon(Vector3(BASE * 0.55, 30, BASE * 0.55), Color(1.0, 0.1, 0.05), 0.45, 3.0, 2.0, 12.0)
	add_light(Vector3(sx - 0.5, 2.4, 0), Color(0.6, 1.0, 0.7), 1.2, 6.0, 80.0)

	add_cache("radio_tower_platform", Vector3(-0.6, py + 0.15, 1.2), 5, 60, "Signal Cache")
	add_part("rail_coil", Vector3(sx - 0.8, 0.35, 0.8))
