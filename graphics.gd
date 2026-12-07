extends RefCounted
## Graphics quality presets. Saved as drone.inventory["graphics_quality"].
##
## Target: 120 fps (8.3 ms) on a modern GPU at "High". FSR 2 is used where
## it actually saves time: high resolutions and the Low/Medium presets.

const LEVELS = ["Low", "Medium", "High", "Ultra"]
const DEFAULT = 2 # High

## The preset in force (set by apply()). Features read it through detail()
## and pick() for their own draw distances and caps, so Low also cuts the
## town, Candy City, hive lights and townsfolk. Ranges are read when a block
## / building is built: a preset change mid-game reaches what is built after it.
static var current := DEFAULT
## Draw-distance scale for town houses, Candy City detail and hive lights.
const DETAIL_SCALE = [0.6, 0.8, 1.0, 1.0]

static func detail() -> float:
	return DETAIL_SCALE[clampi(current, 0, 3)]

## values[preset], e.g. Graphics.pick([12, 20, 30, 30]).
static func pick(values: Array):
	return values[clampi(current, 0, values.size() - 1)]

static func level_name(level: int) -> String:
	return LEVELS[clamp(level, 0, LEVELS.size() - 1)]

static func get_level(drone) -> int:
	if drone and drone.inventory and "graphics_quality" in drone.inventory:
		return int(drone.inventory["graphics_quality"])
	return DEFAULT

static func apply(world: Node, level: int) -> void:
	level = clamp(level, 0, LEVELS.size() - 1)
	current = level
	var vp: Viewport = world.get_viewport()
	# Coarser mesh LODs on the low presets (pixels of error allowed).
	vp.mesh_lod_threshold = [4.0, 2.0, 1.0, 1.0][level]
	var env: Environment = world.get_node("WorldEnvironment").environment
	var sun: DirectionalLight3D = world.get_node("sun")
	var dirt: Node = world.get_node("VoxelLodTerrain")

	# Grass draw distance (the biggest vegetation cost: ~2 ms at High).
	var grass_mat = load("res://features/grass/grass_material.tres")
	if grass_mat:
		var fade = [[14.0, 26.0], [18.0, 32.0], [22.0, 40.0], [26.0, 48.0]][level]
		grass_mat.set_shader_parameter("fade_start", fade[0])
		grass_mat.set_shader_parameter("fade_end", fade[1])

	match level:
		0: # Low: FSR 2 performance, short shadows, short terrain view
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = 0.5
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			sun.directional_shadow_max_distance = 60.0
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			dirt.view_distance = 320
			env.glow_enabled = false
			env.volumetric_fog_enabled = false
		1: # Medium
			# Measured at 1080p: FSR 2's fixed cost made Medium slower than
			# native High, so only upscale where there are lots of pixels.
			if vp.get_visible_rect().size.y > 1200:
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
				vp.scaling_3d_scale = 0.59
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			else:
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
				vp.scaling_3d_scale = 1.0
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.msaa_3d = Viewport.MSAA_DISABLED
			sun.directional_shadow_max_distance = 100.0
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			dirt.view_distance = 448
			env.glow_enabled = true
			env.volumetric_fog_enabled = false
		2: # High (default)
			# Measured (RTX 3090, 1080p, meadow, median GPU): native 7.8 ms,
			# FSR 2 @ 0.77 10.1 ms. FSR 2's fixed cost only pays off once
			# there are a lot of pixels, so upscale only above ~1200p.
			if vp.get_visible_rect().size.y > 1200:
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
				vp.scaling_3d_scale = 0.67
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED # FSR 2 does its own AA
			else:
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
				vp.scaling_3d_scale = 1.0
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.msaa_3d = Viewport.MSAA_DISABLED
			sun.directional_shadow_max_distance = 140.0
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			dirt.view_distance = 512
			env.glow_enabled = true
			env.volumetric_fog_enabled = false
		3: # Ultra: native resolution, MSAA, volumetric fog (the old look)
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			sun.directional_shadow_max_distance = 200.0
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			dirt.view_distance = 640
			env.glow_enabled = true
			env.volumetric_fog_enabled = true
			env.volumetric_fog_length = 400.0
