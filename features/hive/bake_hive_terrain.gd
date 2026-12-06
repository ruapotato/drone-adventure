extends SceneTree
## Rebuilds features/hive/hive_terrain_generator.tres.
##
##   ./godot.linuxbsd.editor.x86_64 --headless --path . --script res://features/hive/bake_hive_terrain.gd
##
## The surface piece comes from SURFACE_FUNCTION if that file exists (the
## terrain feature's VoxelGraphFunction: x, y, z -> sdf [+ masks]); until then
## the old dirt surface graph is lifted out of world.tscn as a placeholder.

const Builder = preload("res://features/hive/hive_terrain_builder.gd")
const OUT := "res://features/hive/hive_terrain_generator.tres"
const SURFACE_CANDIDATES := [
	"res://features/terrain/umpqua_surface.tres",
	"res://features/terrain/surface_function.tres",
	"res://features/terrain/surface.tres",
]
const PLACEHOLDER := "res://features/hive/surface_placeholder.tres"
const MATERIAL := "res://features/hive/hive_terrain_material.tres"
const MESHER := "res://features/hive/hive_mesher.tres"
const LIBRARY := "res://features/hive/hive_instancer_library.tres"
const FORMAT := "res://features/hive/hive_voxel_format.tres"


static func load_surface() -> VoxelGraphFunction:
	for p in SURFACE_CANDIDATES:
		if ResourceLoader.exists(p):
			var r = load(p)
			if r is VoxelGraphFunction:
				print("[hive bake] surface piece: ", p)
				return r
			if r is VoxelGeneratorGraph:
				print("[hive bake] surface piece (graph): ", p)
				return r.get_main_function()
	if ResourceLoader.exists(PLACEHOLDER):
		print("[hive bake] surface piece: placeholder ", PLACEHOLDER)
		return load(PLACEHOLDER)
	# Lift the old dirt surface graph out of world.tscn (once).
	var st = load("res://world.tscn").get_state()
	for i in st.get_node_count():
		if st.get_node_name(i) == "VoxelLodTerrain":
			for j in st.get_node_property_count(i):
				if st.get_node_property_name(i, j) == "generator":
					var gen = st.get_node_property_value(i, j)
					if gen is VoxelGeneratorGraph:
						var fn: VoxelGraphFunction = gen.get_main_function().duplicate(true)
						# The old graph hollowed everything below y = -50 into one
						# huge void (a 3D noise term, node 66, subtracted at node
						# 106). Keep only the heightfield: solid ground below the
						# surface, so the crust is solid down to the hive.
						for c in fn.get_connections():
							if c.dst_node_id == 106 and c.dst_port_index == 1:
								fn.remove_connection(c.src_node_id, c.src_port_index, c.dst_node_id, c.dst_port_index)
								fn.set_node_default_input(106, 1, 0.0)
						ResourceSaver.save(fn, PLACEHOLDER)
						print("[hive bake] surface piece: lifted from world.tscn -> ", PLACEHOLDER)
						return load(PLACEHOLDER)
	push_error("no surface piece found")
	return null


static func world_prop(node_path: String, prop: String):
	var st = load("res://world.tscn").get_state()
	for i in st.get_node_count():
		if String(st.get_node_path(i)).trim_prefix("./") == node_path:
			for j in st.get_node_property_count(i):
				if st.get_node_property_name(i, j) == prop:
					return st.get_node_property_value(i, j)
	return null


## The one terrain material: hive_terrain.gdshader with land.tres's textures.
static func bake_material():
	var land: ShaderMaterial = load("res://addons/terrain-shader/example/land.tres")
	var m = ShaderMaterial.new()
	m.shader = load("res://features/hive/hive_terrain.gdshader")
	for p in ["WallTexScale", "WallTex", "WallColor", "TopTexScale", "TopTex", "TopColor", "BlendValues"]:
		var v = land.get_shader_parameter(p)
		if v is Resource:
			v = v.duplicate(true)
		m.set_shader_parameter(p, v)
	print("[hive bake] material err=", ResourceSaver.save(m, MATERIAL))


## The single-texture mode needs 8-bit material indices in the terrain's
## voxel data (the default is 2 bits).
static func bake_format():
	var fm = VoxelFormat.new()
	fm.set_channel_depth(VoxelBuffer.CHANNEL_INDICES, VoxelBuffer.DEPTH_8_BIT)
	print("[hive bake] format err=", ResourceSaver.save(fm, FORMAT))


static func bake_mesher():
	var m = VoxelMesherTransvoxel.new()
	m.texturing_mode = VoxelMesherTransvoxel.TEXTURES_SINGLE_S4
	print("[hive bake] mesher err=", ResourceSaver.save(m, MESHER))


## One instancer library: the dirt terrain's items plus the crystal terrain's
## (lava drips, wall mushrooms, crystal pickups), now filtered by material.
static func bake_library():
	var lib = VoxelInstanceLibrary.new()
	var dirt: VoxelInstanceLibrary = world_prop("VoxelLodTerrain/VoxelInstancer", "library")
	var crys: VoxelInstanceLibrary = world_prop("VoxelLodTerrain2/VoxelInstancer", "library")
	var next_id = 1
	for src in [dirt, crys]:
		if src == null:
			continue
		for id in src.get_all_item_ids():
			var orig: VoxelInstanceLibraryItem = src.get_item(id)
			# Items saved in their own file (grass_item.tres) stay shared, so
			# their owners can keep tuning them.
			var item: VoxelInstanceLibraryItem = orig if orig.resource_path.ends_with(".tres") else orig.duplicate(true)
			var gen: VoxelInstanceGenerator = item.generator
			var scene_path = item.scene.resource_path if "scene" in item and item.scene else ""
			var keep = true
			if src == crys:
				# The crystal terrain's things now live on the hive's veins
				# (lava drips, crystal pickups) and chitin (wall mushrooms).
				gen.voxel_texture_filter_enabled = true
				gen.max_height = min(gen.max_height, -100.0)
				if "lava_drip" in scene_path:
					keep = false   # bouncing lava balls up to 18 m wide; the hive has its own life now
				elif "wall_mush" in scene_path:
					gen.voxel_texture_filter_array = PackedInt32Array([Builder.TEX_HIVE])
					gen.min_height = -320.0
					gen.max_scale = 2.0
				else:
					gen.voxel_texture_filter_array = PackedInt32Array([Builder.TEX_VEIN])
			else:
				if "black_light" in scene_path:
					keep = false   # lit the old void's ceiling (-57..-49), which is now solid crust
				elif "crow" in scene_path:
					gen.min_height = max(gen.min_height, -58.0)   # no crows in the hive
				elif "tree_import" in scene_path:
					# min_height -20 was "25 m above the old meadow"; the Umpqua
					# valley floor is at -46.2. Interim until the vegetation
					# feature's fir/oak mask items replace this one.
					gen.min_height = -45.5
			if keep:
				lib.add_item(next_id, item)
				print("[hive bake]   item ", next_id, " ", item.resource_name if item.resource_name != "" else scene_path)
				next_id += 1
	print("[hive bake] library err=", ResourceSaver.save(lib, LIBRARY))


func _init():
	var surface = load_surface()
	var g = Builder.new().build(surface)
	var err = ResourceSaver.save(g, OUT)
	print("[hive bake] saved ", OUT, " err=", err, " nodes=", g.get_main_function().get_node_ids().size())
	if not ("--generator-only" in OS.get_cmdline_user_args()):
		bake_material()
		bake_mesher()
		bake_format()
		bake_library()
	quit()
