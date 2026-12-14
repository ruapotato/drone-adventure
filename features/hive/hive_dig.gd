extends RefCounted
## Digging the ONE merged terrain (for bullets, the laser, mines).
##
## There is no separate crystal terrain any more: crystal veins are a
## material inside the same voxels. HiveDig.dig() carves the terrain and,
## when the carved spot was crystal vein, knocks a crystal loose (worth more
## the deeper it is), so digging still reveals veins and harvests crystals.
##
##   const HiveDig = preload("res://features/hive/hive_dig.gd")
##   HiveDig.dig(world, point, radius)          # instead of the two do_sphere calls
##   HiveDig.add(world, point, radius)          # land-making gun: crystal-looking land
##
## Cheap: one voxel read plus the do_sphere the caller did anyway.

const TEX_VEIN := 6          # hive_terrain_builder.gd TEX_VEIN
const HARVEST_COOLDOWN := 0.35
static var _last_harvest := -10.0


static func _tool(world: Node) -> VoxelTool:
	if world == null:
		return null
	var vt = world.get("dirt_vt")
	if vt == null:
		var t = world.get_node_or_null("VoxelLodTerrain")
		if t:
			vt = t.get_voxel_tool()
	return vt


## Material index of the voxel at p (-1 if unknown / not loaded).
static func material_at(world: Node, p: Vector3) -> int:
	var vt = _tool(world)
	if vt == null:
		return -1
	var ip = Vector3i(roundi(p.x), roundi(p.y), roundi(p.z))
	if not vt.is_area_editable(AABB(Vector3(ip), Vector3.ONE)):
		return -1
	var old = vt.channel
	vt.channel = VoxelBuffer.CHANNEL_INDICES
	var v = vt.get_voxel(ip)
	vt.channel = old
	return v


static func dig(world: Node, p: Vector3, radius: float) -> void:
	var vt = _tool(world)
	if vt == null:
		return
	# features/hive: a closed signal lock armours the rock around it.
	if world.is_inside_tree():
		var hive = world.get_tree().get_first_node_in_group("hive")
		if hive != null and hive.has_method("dig_blocked") and hive.dig_blocked(p):
			return
	# Sample just inside the surface that was hit.
	var mat = material_at(world, p)
	vt.channel = VoxelBuffer.CHANNEL_SDF
	vt.mode = VoxelTool.MODE_REMOVE
	vt.do_sphere(p, radius)
	if mat == TEX_VEIN:
		var now = Time.get_ticks_msec() / 1000.0
		if now - _last_harvest >= HARVEST_COOLDOWN and world.has_method("add_crystal_to_world"):
			_last_harvest = now
			var depth = max(0.0, -p.y)
			world.add_crystal_to_world(maxi(1, roundi(depth / 25.0)), p)


## Adds land and paints it as crystal vein (the old land-making gun added
## crystal terrain).
static func add(world: Node, p: Vector3, radius: float) -> void:
	var vt = _tool(world)
	if vt == null:
		return
	vt.channel = VoxelBuffer.CHANNEL_SDF
	vt.mode = VoxelTool.MODE_ADD
	vt.do_sphere(p, radius)
	vt.mode = VoxelTool.MODE_TEXTURE_PAINT
	vt.texture_index = TEX_VEIN
	vt.texture_opacity = 1.0
	vt.do_sphere(p, radius + 0.5)
	vt.mode = VoxelTool.MODE_REMOVE
