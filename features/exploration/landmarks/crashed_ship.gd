extends "res://features/exploration/landmark.gd"

const Ground = preload("res://features/indoor/ground.gd")
## Crashed Saucer: an alien ship nose-down in a crater, glowing green. Its
## cockpit dome was thrown clear and lies on its side; the cache is inside
## the dome. A drone part hides in the wedge under the saucer's raised rim.

const DOME_XZ := Vector2(-17.0, 9.0)
## Lying on its side: the bulge points away from the crater, the open rim
## faces the saucer, tipped up 10 degrees.
var DOME_BASIS := Basis.from_euler(Vector3(0, deg_to_rad(35), deg_to_rad(80)), EULER_ORDER_YXZ)
const DOME_LIFT := 2.6  # dome centre above the ground under it
var _dome: Node3D
var _dome_fit := 0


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

	# The dome, lying on its side a little way off: an open hemisphere shell
	# you can fly into (built in _build_dome, its own node so it can be
	# lifted onto the local ground once collision is in).
	_build_dome(hull, glass)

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

	var c = add_cache("crashed_ship_dome", Vector3.ZERO, 6, 70, "Pilot's Stash")
	remove_child(c)
	_dome.add_child(c)
	# Inside the shell: 1.5 m in from the opening, low down.
	c.position = DOME_BASIS * Vector3(0, 1.5, 0) + Vector3(0, -2.0, 0)
	# High side of the tilted saucer (+X): the underside is ~3.4 m up at
	# x = 11, leaving a low wedge of air between hull and ground.
	add_part("alien_capacitor", Vector3(11.0, 0.6, -2.0))


## The SphereMesh hemisphere comes with a bottom cap disk, which sealed the
## dome shut (mesh and trimesh both): drop the cap triangles so the rim is a
## real opening, render both sides, and collide with the shell only.
func _build_dome(hull: Material, glass: Material) -> void:
	_dome = Node3D.new()
	_dome.name = "dome"
	_dome.position = Vector3(DOME_XZ.x, DOME_LIFT, DOME_XZ.y)
	add_child(_dome)
	var sm = SphereMesh.new()
	sm.radius = 4.0
	sm.height = 4.0
	sm.is_hemisphere = true
	sm.radial_segments = 12
	sm.rings = 5
	var arr = sm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces = PackedVector3Array()
	for t in range(0, idx.size(), 3):
		var a = v[idx[t]]
		var b = v[idx[t + 1]]
		var c = v[idx[t + 2]]
		if a.y < 0.01 and b.y < 0.01 and c.y < 0.01:
			continue  # the cap
		for p in [a, b, c]:
			st.set_normal(DOME_BASIS * p.normalized())
			st.add_vertex(DOME_BASIS * p)
			faces.append(DOME_BASIS * p)
	var mi = MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = glass
	_dome.add_child(mi)
	var rim = MeshInstance3D.new()
	var tm = TorusMesh.new()
	tm.inner_radius = 3.8
	tm.outer_radius = 4.4
	rim.mesh = tm
	rim.transform = Transform3D(DOME_BASIS, Vector3.ZERO)
	rim.material_override = hull
	_dome.add_child(rim)
	var sb = StaticBody3D.new()
	var shape = ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs = CollisionShape3D.new()
	cs.shape = shape
	sb.add_child(cs)
	_dome.add_child(sb)


## Seat the dome on the real ground (median terrain under it),
## so the rim opening and the stash are never buried on a slope.
func tick_near(_drone_pos: Vector3) -> void:
	if _dome == null or _dome_fit >= 2:
		return
	var space = get_world_3d().direct_space_state
	var c = global_transform * Vector3(DOME_XZ.x, 0, DOME_XZ.y)
	var ys = []
	for o in [Vector2.ZERO, Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
		var y = Ground.ray_terrain(space, c.x + o.x, c.z + o.y, global_position.y + 40.0, global_position.y - 40.0)
		if not is_nan(y):
			ys.append(y)
	if ys.size() < 3:
		return
	ys.sort()
	_dome.global_position.y = ys[ys.size() / 2] + DOME_LIFT
	# The stash sits low inside the shell, just above the ground under it.
	for cc in caches:
		if cc.get_parent() == _dome:
			var gy = Ground.ray_terrain(space, cc.global_position.x, cc.global_position.z, _dome.global_position.y + 6.0, _dome.global_position.y - 20.0)
			if not is_nan(gy):
				cc.global_position.y = clampf(gy + 0.8, _dome.global_position.y - 3.0, _dome.global_position.y + 1.0)
	_dome_fit += 1
