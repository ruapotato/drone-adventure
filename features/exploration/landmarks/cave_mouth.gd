extends "res://features/exploration/landmark.gd"
## Glowing Cave Mouth: a ring of tall cyan crystals around a shaft that drops
## through the crust into the cavern below (and the alien depths, y < -99).
## A light pillar marks it from afar and shines down the shaft. The shaft is
## carved with a VoxelTool as the drone gets near, a segment at a time as the
## terrain becomes editable. The deep cache and a drone part wait on the
## cavern floor.

## Used when the generator can't be read.
@export var fallback_ceiling_depth := 70.0
@export var fallback_floor_depth := 125.0
@export var shaft_radius := 3.6

var _ceiling_local := -70.0
var _floor_local := -125.0
var _segments: Array = []      # local Y centres still to carve
var _tools: Array = []


func _build() -> void:
	var gy = global_position.y
	_ceiling_local = (column.gap - gy) if column.has("gap") else -fallback_ceiling_depth
	_floor_local = (column.floor - gy) if column.has("floor") else -fallback_floor_depth

	var kit = new_kit()
	var crystal = MeshKit.mat(Color(0.25, 0.95, 1.0), 2.2, 0.2, 0.1)
	var crystal2 = MeshKit.mat(Color(0.55, 0.45, 1.0), 2.0, 0.2, 0.1)
	var stone = MeshKit.mat(Color("#55524e"))

	# Crystal spikes leaning out around the mouth.
	var rng = RandomNumberGenerator.new()
	rng.seed = 909
	for i in 9:
		var a = TAU * i / 9.0 + rng.randf_range(-0.15, 0.15)
		var r = shaft_radius + 2.5 + rng.randf_range(0.0, 2.0)
		var h = rng.randf_range(7.0, 15.0)
		var lean_out = rng.randf_range(10.0, 22.0)
		var xf = MeshKit.at(Vector3(cos(a) * r, h * 0.45 - 1.0, sin(a) * r), Vector3(0, -rad_to_deg(a), 0)) \
			* MeshKit.at(Vector3.ZERO, Vector3(0, 0, -lean_out))
		kit.cyl(0.0, rng.randf_range(0.8, 1.4), h, xf, crystal if i % 3 else crystal2, 4)
	# Broken stone ring.
	for i in 12:
		if i % 4 == 3:
			continue
		var a = TAU * i / 12.0
		var r = shaft_radius + 1.2
		kit.box(Vector3(1.8, 1.0, 1.2), MeshKit.at(Vector3(cos(a) * r, 0.3, sin(a) * r), Vector3(0, -rad_to_deg(a), rng.randf_range(-8, 8))), stone)

	# Deep chamber: crystals around the cache on the cavern floor.
	var deep = Vector3(0, _floor_local, 0)
	for i in 6:
		var a = TAU * i / 6.0
		var xf = MeshKit.at(deep + Vector3(cos(a) * 4.0, 1.2, sin(a) * 4.0), Vector3(0, -rad_to_deg(a), 0)) \
			* MeshKit.at(Vector3.ZERO, Vector3(0, 0, -25))
		kit.cyl(0.0, 0.7, 4.0, xf, crystal2 if i % 2 else crystal, 4, false)
	add_mesh(kit)

	# Light pillar from the cavern floor up into the sky.
	var top = 160.0
	var pillar = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = shaft_radius * 1.2
	cm.bottom_radius = shaft_radius * 0.7
	cm.height = top - _floor_local
	cm.radial_segments = 12
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	pillar.mesh = cm
	pillar.position = Vector3(0, (top + _floor_local) * 0.5, 0)
	# Fade in local mesh space: bright at the floor end, gone at the top.
	var half = cm.height * 0.5
	pillar.material_override = glow_material(Color(0.3, 0.9, 1.0), 0.5, 0.0, 1, 0.0, -half, half)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pillar)

	add_beacon(Vector3(0, 3.0, 0), Color(0.3, 0.95, 1.0), 1.0, 0.0, 1.8, 18.0)
	add_light(Vector3(0, 2.0, 0), Color(0.3, 0.9, 1.0), 2.5, 16.0, 150.0)
	add_light(deep + Vector3(0, 3.0, 0), Color(0.4, 0.8, 1.0), 3.0, 22.0, 120.0)

	add_cache("cave_mouth_deep", deep + Vector3(0, 0.1, 0), 8, 120, "Deep Cache")
	# The part sits a little way off across the cavern floor.
	var off = Vector3(9.0, 0, -5.0)
	var pcol = explorer.terrain_column(global_position.x + off.x, global_position.z + off.z) if explorer else {}
	var py = _floor_local
	if pcol.has("floor") and abs(pcol.floor - gy - _floor_local) < 15.0:
		py = pcol.floor - gy
	add_part("graphene_cell", off + Vector3(0, py + 0.1, 0))

	# Shaft segments, top to bottom: from just above ground to the ceiling.
	var y = 3.0
	while y > _ceiling_local - 3.0:
		_segments.append(y)
		y -= shaft_radius * 0.9


func tick_near(drone_pos: Vector3) -> void:
	if _segments.is_empty() or not refined:
		return
	if Vector2(drone_pos.x - global_position.x, drone_pos.z - global_position.z).length() > 90.0:
		return
	if _tools.is_empty():
		var w = explorer.world if explorer else null
		if w == null:
			return
		for tn in ["VoxelLodTerrain", "VoxelLodTerrain2"]:
			var t = w.get_node_or_null(tn)
			if t != null and t.has_method("get_voxel_tool"):
				var vt = t.get_voxel_tool()
				vt.mode = VoxelTool.MODE_REMOVE
				_tools.append(vt)
		if _tools.is_empty():
			_segments.clear()
			return
	# Carve whatever is editable now (a few per tick to spread the cost).
	var carved = 0
	var i = 0
	while i < _segments.size() and carved < 4:
		var c = global_position + Vector3(0, _segments[i], 0)
		var r = shaft_radius
		# do_sphere touches a little beyond the radius; check with margin.
		var m = r + 3.0
		var box = AABB(c - Vector3(m, m, m), Vector3(m, m, m) * 2.0)
		var ok = true
		for vt in _tools:
			if not vt.is_area_editable(box):
				ok = false
				break
		if ok:
			for vt in _tools:
				vt.mode = VoxelTool.MODE_REMOVE
				vt.do_sphere(c, r)
			_segments.remove_at(i)
			carved += 1
		else:
			i += 1
