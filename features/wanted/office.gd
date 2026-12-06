extends RefCounted
## The Sutherlin sheriff's substation: a little clapboard office with a false
## front, a gold star, a flag and a patrol car out front, on the lot east of
## the grain elevator on Main Street's north side, where real Central Ave
## runs on toward Umpqua St (Main Street's own frame: LOT_X / LOT_Z, the
## front faces the street at +z; features/town keeps the lot clear). Built once by
## wanted.gd when the town layout is known. Shooting it is the "high" heat
## source (group "sheriff_office"); its windows are breakable ("sheriff").

const Builder = preload("res://features/indoor/builder.gd")
const Props = preload("res://features/roads/road_props.gd")
const Breakable = preload("res://features/wanted/breakable.gd")

const LOT_X := 55.0
const LOT_Z := -13.5
const W := 8.0
const D := 6.0
const EAVE := 3.6
const WALL := Color("#d9c3a5")
const TRIM := Color("#2f5a3d")
const ROOF := Color("#3f3d3b")
const STONE := Color("#8d8a82")
const DOOR := Color("#5b3b28")
const GLASS := Color("#24303a")
const GOLD := Color("#e0b84a")


## Builds the office under a new Node3D placed at `xf` (Main Street frame ->
## world, already offset to the lot). Returns the root.
static func build(xf: Transform3D) -> Node3D:
	var root = Node3D.new()
	root.name = "sheriff_office"
	root.transform = xf
	var body = StaticBody3D.new()
	body.name = "office_body"
	root.add_child(body)
	var b = Builder.new(root, body, 991)
	b.kinds = {WALL: b.K_CLAPBOARD, TRIM: b.K_PAINTED_WOOD, ROOF: b.K_PLAIN, STONE: b.K_STONE, DOOR: b.K_PAINTED_WOOD, GLASS: b.K_PLAIN}
	Props.kinds(b)
	b.visibility_end = 600.0
	var hw = W * 0.5
	var hd = D * 0.5
	b.cube(-hw - 0.2, hw + 0.2, -2.5, 0.2, -hd - 0.2, hd + 0.2, STONE)
	var door = [-0.55, 0.55, 0.2, 2.4]
	var wins = [[-3.0, -1.4, 1.0, 2.5], [1.4, 3.0, 1.0, 2.5]]
	b.wall_x(hd - 0.1, -hw, hw, 0.2, EAVE, 0.2, [door] + wins, WALL)
	b.wall_x(-hd + 0.1, -hw, hw, 0.2, EAVE, 0.2, [], WALL)
	b.wall_z(-hw + 0.1, -hd + 0.2, hd - 0.2, 0.2, EAVE, 0.2, [], WALL)
	b.wall_z(hw - 0.1, -hd + 0.2, hd - 0.2, 0.2, EAVE, 0.2, [], WALL)
	b.cube(-hw - 0.3, hw + 0.3, EAVE, EAVE + 0.25, -hd - 0.3, hd + 0.3, ROOF)
	# False front with the sign and the star.
	b.cube(-hw - 0.1, hw + 0.1, EAVE, EAVE + 1.6, hd - 0.1, hd + 0.1, WALL)
	b.cube(-hw - 0.2, hw + 0.2, EAVE + 1.5, EAVE + 1.7, hd - 0.15, hd + 0.25, TRIM, false)
	b.cube(-0.6, 0.6, 0.2, 2.35, hd - 0.15, hd - 0.08, DOOR)
	for wn in wins:
		# The breakable pane is the glass (drawn, solid until shot out; the
		# wall has a real hole behind it). The old baked glass had no
		# collision (you flew straight through it) and stayed drawn after a
		# break (intact from inside).
		b.cube(wn[0] - 0.1, wn[1] + 0.1, wn[2] - 0.1, wn[2], hd, hd + 0.15, TRIM, false)
		b.cube(wn[0] - 0.1, wn[1] + 0.1, wn[3], wn[3] + 0.1, hd, hd + 0.1, TRIM, false)
		Breakable.add(b, "window", Transform3D(Basis(), Vector3((wn[0] + wn[1]) * 0.5, (wn[2] + wn[3]) * 0.5, hd + 0.02)),
			{"ctx": "sheriff", "half": Vector3((wn[1] - wn[0]) * 0.5, (wn[3] - wn[2]) * 0.5, 0.06), "visual": true, "solid": true})
	b.cube(-1.2, 1.2, 0.0, 0.2, hd + 0.2, hd + 1.0, STONE)        # step
	b.cube(-hw, hw, 2.75, 2.85, hd + 0.1, hd + 1.4, ROOF, false)  # porch roof
	for px in [-hw + 0.2, hw - 0.2]:
		b.cube(px - 0.07, px + 0.07, 0.2, 2.75, hd + 1.25, hd + 1.39, TRIM, false)
	var lab = b.label("SHERIFF", Vector3(0, EAVE + 0.8, hd + 0.13), 0.0, 0.018, Color(0.98, 0.95, 0.85))
	lab.visibility_range_end = 160.0
	var lab2 = b.label("Douglas County - Sutherlin Substation", Vector3(0, 3.1, hd + 1.42), 0.0, 0.005, Color(0.95, 0.92, 0.8))
	lab2.visibility_range_end = 40.0
	# Flag pole.
	b.cube(hw + 1.0, hw + 1.12, 0.0, 7.0, hd + 0.6, hd + 0.72, Color("#c8c8c8"))
	b.cube(hw + 1.12, hw + 2.5, 5.9, 6.8, hd + 0.64, hd + 0.68, TRIM, false)
	b.cube(hw + 1.5, hw + 2.1, 6.1, 6.6, hd + 0.62, hd + 0.70, GOLD, false)
	b.finish()
	# Gold star on the false front (its own little mesh).
	var star = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = 0.45
	cyl.bottom_radius = 0.45
	cyl.height = 0.05
	cyl.radial_segments = 5
	star.mesh = cyl
	var sm = StandardMaterial3D.new()
	sm.albedo_color = GOLD
	sm.metallic = 0.7
	sm.roughness = 0.3
	star.material_override = sm
	star.position = Vector3(-hw + 0.9, EAVE + 0.8, hd + 0.14)
	star.rotation = Vector3(PI * 0.5, 0, 0)
	root.add_child(star)
	# A patrol car parked out front (static prop; faces +x).
	var car = Node3D.new()
	car.name = "parked_patrol"
	root.add_child(car)
	var cb = Builder.new(car, body, 992)
	Props.kinds(cb)
	var ct = Transform3D(Basis(), Vector3(hw + 4.2, 0.0, hd + 4.5))
	Props.sedan(cb, ct, Color(0.95, 0.95, 0.93), true)
	cb.cube(ct.origin.x - 2.25, ct.origin.x + 2.25, 0.5, 0.68, ct.origin.z - 0.9, ct.origin.z + 0.9, TRIM, false)
	cb.cube(ct.origin.x - 0.15, ct.origin.x + 0.15, 1.52, 1.66, ct.origin.z - 0.6, ct.origin.z - 0.05, Color(0.9, 0.15, 0.1), false, "glow")
	cb.cube(ct.origin.x - 0.15, ct.origin.x + 0.15, 1.52, 1.66, ct.origin.z + 0.05, ct.origin.z + 0.6, Color(0.15, 0.35, 1.0), false, "glow")
	cb.finish()
	root.add_to_group("sheriff_office")
	return root
