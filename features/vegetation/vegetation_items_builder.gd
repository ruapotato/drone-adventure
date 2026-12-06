@tool
## Writes fir_{a,b,c}_item.tres and oak_item.tres (VoxelInstanceLibraryMultiMeshItem).
## Run after vegetation_builder.gd:
##   ./godot.linuxbsd.editor.x86_64 --headless -s res://features/vegetation/vegetation_items_builder.gd
## Optional: -- firth=0.15 oakth=-0.15  (noise_threshold; HIGHER = MORE trees in this build)
extends SceneTree
const D := "res://features/vegetation/"
var FIR_TH := 0.15
var OAK_TH := -0.15
func forest_noise(seed_: int, freq: float) -> FastNoiseLite:
	var n = FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 3
	return n
func fir(v: String, h: float, density: float):
	var it = VoxelInstanceLibraryMultiMeshItem.new()
	it.name = "fir_" + v
	it.lod_index = 3
	var g = VoxelInstanceGenerator.new()
	g.emit_mode = VoxelInstanceGenerator.EMIT_FROM_FACES_FAST
	g.density = density
	g.min_scale = 0.7; g.max_scale = 1.25
	g.scale_distribution = VoxelInstanceGenerator.DISTRIBUTION_QUADRATIC
	g.vertical_alignment = 1.0
	g.max_slope_degrees = 38.0; g.max_slope_falloff_degrees = 10.0
	# Keeps the valley-floor pasture (y ~ -46.2 .. -44.7) and the water open:
	# firs start ~4 m above the floor and are full density from ~12 m up.
	g.min_height = -42.0; g.min_height_falloff = 8.0
	g.max_height = 100000.0
	# Forest patches (all fir variants share this noise = one forest mask).
	# (noise_graph with the terrain masks had no effect in this build; see NOTES.md)
	g.noise = forest_noise(1907, 0.0028)
	g.noise_dimension = VoxelInstanceGenerator.DIMENSION_2D
	g.noise_threshold = FIR_TH
	g.noise_falloff = 0.3
	g.noise_on_scale = 0.25
	g.snap_to_generator_sdf_enabled = true
	g.snap_to_generator_sdf_search_distance = 10.0
	g.snap_to_generator_sdf_sample_count = 6
	it.generator = g
	it.mesh = load(D + "fir_%s_lod0.res" % v)
	it.mesh_lod1 = load(D + "fir_%s_lod1.res" % v)
	it.mesh_lod2 = load(D + "fir_%s_lod2.res" % v)
	it.mesh_lod3 = load(D + "fir_%s_lod3.res" % v)
	it.mesh_lod0_distance_ratio = 0.12
	it.mesh_lod1_distance_ratio = 0.35
	it.mesh_lod2_distance_ratio = 1.0
	it.mesh_lod3_distance_ratio = 1.0
	it.hide_beyond_max_lod = false
	it.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	it.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var trunk = CylinderShape3D.new()
	trunk.radius = h * 0.02 * 0.9
	trunk.height = h
	it.collision_shapes = [trunk, Transform3D(Basis(), Vector3(0, h * 0.5 - 1.2, 0))]
	it.collision_distance = 80.0
	it.collision_layer = 1
	it.collision_mask = 0
	ResourceSaver.save(it, D + "fir_%s_item.tres" % v)
func oak():
	var it = VoxelInstanceLibraryMultiMeshItem.new()
	it.name = "oak"
	it.lod_index = 3
	var g = VoxelInstanceGenerator.new()
	g.emit_mode = VoxelInstanceGenerator.EMIT_FROM_FACES_FAST
	g.density = 0.05
	g.min_scale = 1.1; g.max_scale = 2.2
	g.scale_distribution = VoxelInstanceGenerator.DISTRIBUTION_LINEAR
	g.vertical_alignment = 1.0
	g.max_slope_degrees = 28.0; g.max_slope_falloff_degrees = 8.0
	g.min_height = -47.6; g.min_height_falloff = 0.0
	g.max_height = 100000.0
	# Broad independent patches: scattered savanna oaks on the open floor and hills.
	g.noise = forest_noise(733, 0.004)
	g.noise_dimension = VoxelInstanceGenerator.DIMENSION_2D
	g.noise_threshold = OAK_TH
	g.noise_falloff = 0.3
	g.snap_to_generator_sdf_enabled = true
	g.snap_to_generator_sdf_search_distance = 10.0
	g.snap_to_generator_sdf_sample_count = 6
	it.generator = g
	it.mesh = load(D + "oak_lod0.res")
	it.mesh_lod1 = load(D + "oak_lod1.res")
	it.mesh_lod0_distance_ratio = 0.2
	it.mesh_lod1_distance_ratio = 1.0
	it.hide_beyond_max_lod = false
	it.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	it.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var trunk = CylinderShape3D.new()
	trunk.radius = 0.22; trunk.height = 3.0
	var crown = CylinderShape3D.new()
	crown.radius = 2.6; crown.height = 2.4
	it.collision_shapes = [trunk, Transform3D(Basis(), Vector3(0, 1.0, 0)), crown, Transform3D(Basis(), Vector3(0, 4.6, 0))]
	it.collision_distance = 80.0
	it.collision_layer = 1
	it.collision_mask = 0
	ResourceSaver.save(it, D + "oak_item.tres")
func _initialize():
	for a in OS.get_cmdline_user_args():
		var kv = a.split("=")
		if kv[0] == "firth": FIR_TH = float(kv[1])
		if kv[0] == "oakth": OAK_TH = float(kv[1])
	fir("a", 32.0, 0.45)
	fir("b", 26.0, 0.35)
	fir("c", 40.0, 0.25)
	oak()
	quit()
