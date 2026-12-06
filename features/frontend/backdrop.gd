extends Node3D
## Title-screen backdrop: a slow FPV-style flyover of the real Umpqua valley
## around the home pad, at golden hour.
##
## Built from the same terrain resources as world.tscn (hive generator,
## mesher, format and terrain material) but with a short view distance, no
## collisions, no gameplay and only the multimesh vegetation (oaks, firs, far
## grass) - the world's instance library also spawns dogs, crows and
## crystals, which need a running world.
##
## Child names match what res://graphics.gd expects ("WorldEnvironment",
## "sun", "VoxelLodTerrain"), so the settings menu's graphics preset applies
## to the title screen too.

const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
const WaterScript = preload("res://features/hive/hive_water.gd")

## The world's spawn pad (world.tscn: spawn node).
const SPAWN := Vector3(-13.47, -44.2, 43.17)
## Flight path: a slow Lissajous loop around the pad (m, m/s).
const LOOP_RADIUS := Vector2(150.0, 110.0)
const SPEED := 7.0
const CLEARANCE := 9.0          # metres above the highest ground just ahead
const VIEW_DISTANCE := 384
const FOV := 82.0

const VEGETATION := [
	"res://features/vegetation/oak_item.tres",
	"res://features/vegetation/fir_a_item.tres",
	"res://features/vegetation/fir_b_item.tres",
	"res://features/vegetation/fir_c_item.tres",
	"res://features/grass/grass_far_item.tres",
]

var camera: Camera3D
var terrain: VoxelLodTerrain
var sun: DirectionalLight3D
var env: Environment
var _t := 0.0
var _alt := 0.0
var _roll := 0.0
var _last_dir := Vector3.FORWARD
var _query_ok := false
var _pad: Node3D


func _ready() -> void:
	_keep_shared()
	_query_ok = TerrainQuery.warm()
	_build_environment()
	_build_terrain()
	_build_pad()
	camera = Camera3D.new()
	camera.name = "camera"
	camera.fov = FOV
	camera.near = 0.08
	camera.far = 1500.0
	add_child(camera)
	var viewer = VoxelViewer.new()
	viewer.view_distance = VIEW_DISTANCE
	viewer.requires_collisions = false
	camera.add_child(viewer)
	var water = WaterScript.new()
	water.name = "river_water"
	add_child(water)
	water.global_position = Vector3(0, WaterScript.WATER_Y, 0)
	_t = 0.35 # start the loop with the pad in view
	_alt = _ground_ahead(_path(_t), Vector3.FORWARD) + CLEARANCE
	_update_camera(0.0, true)
	camera.make_current()


## The world shares these with the title screen. Keep them referenced from
## the autoload so freeing the title can't unload them while the game's
## background load is reading them.
func _keep_shared() -> void:
	var fe = get_node_or_null("/root/Frontend")
	if fe == null or fe.get("keep_alive") == null:
		return
	for r in [TerrainQuery, WaterScript, load("res://features/hive/hive_voxel_format.tres"),
			load("res://features/hive/hive_terrain_generator.tres"), load("res://features/hive/hive_mesher.tres"),
			load("res://features/hive/hive_terrain_material.tres"), load("res://drone_import.tscn")] + VEGETATION.map(func(p): return load(p)):
		if r and not fe.keep_alive.has(r):
			fe.keep_alive.append(r)


func _build_environment() -> void:
	var sky_mat = ProceduralSkyMaterial.new()
	# Late-afternoon palette from world.gd's day/dusk colours.
	sky_mat.sky_top_color = Color(0.2, 0.38, 0.72)
	sky_mat.sky_horizon_color = Color(0.93, 0.74, 0.56)
	sky_mat.ground_horizon_color = Color(0.62, 0.52, 0.44)
	sky_mat.ground_bottom_color = Color(0.2, 0.18, 0.16)
	sky_mat.sky_curve = 0.08
	sky_mat.sun_angle_max = 8.0
	sky_mat.sun_curve = 0.12
	var sky = Sky.new()
	sky.sky_material = sky_mat
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.66, 0.62)
	env.ambient_light_energy = 0.8
	env.ambient_light_sky_contribution = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.9, 0.76, 0.62)
	env.fog_density = 0.0009
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.5
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	var we = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "sun"
	sun.light_color = Color(1.0, 0.84, 0.64)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_fade_start = 0.85
	sun.rotation = Vector3(deg_to_rad(-16.0), deg_to_rad(-120.0), 0.0)
	add_child(sun)


func _build_terrain() -> void:
	terrain = VoxelLodTerrain.new()
	terrain.name = "VoxelLodTerrain"
	terrain.format = load("res://features/hive/hive_voxel_format.tres")
	terrain.generator = load("res://features/hive/hive_terrain_generator.tres")
	terrain.mesher = load("res://features/hive/hive_mesher.tres")
	terrain.material = load("res://features/hive/hive_terrain_material.tres")
	terrain.lod_distance = 48.0
	terrain.lod_fade_duration = 0.4
	terrain.mesh_block_size = 32
	terrain.view_distance = VIEW_DISTANCE
	terrain.generate_collisions = false
	terrain.threaded_update_enabled = true
	add_child(terrain)
	var lib = VoxelInstanceLibrary.new()
	var id = 1
	for p in VEGETATION:
		var item = load(p)
		if item:
			lib.add_item(id, item)
			id += 1
	var inst = VoxelInstancer.new()
	inst.name = "VoxelInstancer"
	inst.library = lib
	inst.fading_enabled = true
	terrain.add_child(inst)


## The home pad (same proportions as world.tscn's spawn) with a whoop on it,
## so the first seconds of the loop show where the game starts.
func _build_pad() -> void:
	_pad = Node3D.new()
	_pad.name = "pad"
	add_child(_pad)
	var ground_y = _height(SPAWN.x, SPAWN.z)
	_pad.position = Vector3(SPAWN.x, maxf(SPAWN.y - 2.16, ground_y - 1.0), SPAWN.z)
	_pad.rotation.y = deg_to_rad(-23.4)
	var box = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = Vector3(12, 2.55, 12)
	box.mesh = bm
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.37, 0.39)
	m.roughness = 0.9
	box.material_override = m
	_pad.add_child(box)
	var mark = MeshInstance3D.new()
	var pm = PlaneMesh.new()
	pm.size = Vector2(9, 9)
	mark.mesh = pm
	mark.position.y = 1.29
	var mm = StandardMaterial3D.new()
	mm.albedo_color = Color(0.95, 0.72, 0.2)
	mm.albedo_texture = _pad_texture()
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mark.material_override = mm
	_pad.add_child(mark)
	var drone_scene = load("res://drone_import.tscn")
	if drone_scene:
		var d = drone_scene.instantiate()
		d.position = Vector3(0, 1.3, 0)
		d.scale = Vector3.ONE * 1.0
		_pad.add_child(d)


## Called by Frontend.apply_graphics() after the preset is applied: keep the
## title screen cheap whatever the preset says.
func on_graphics_applied() -> void:
	terrain.view_distance = mini(terrain.view_distance, VIEW_DISTANCE)
	env.volumetric_fog_enabled = false


func _pad_texture() -> Texture2D:
	var img = Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in 128:
		for x in 128:
			var d = Vector2(x - 63.5, y - 63.5).length()
			if (d > 54 and d < 60) or (absf(x - 63.5) < 4 and d < 40) or (absf(y - 63.5) < 4 and absf(x - 63.5) < 22 and d < 40):
				img.set_pixel(x, y, Color(1, 1, 1, 0.85))
	return ImageTexture.create_from_image(img)


func _height(x: float, z: float) -> float:
	if _query_ok:
		var h = TerrainQuery.surface_height(x, z)
		if is_finite(h):
			return maxf(h, WaterScript.WATER_Y)
	return SPAWN.y - 3.0


func _path(t: float) -> Vector3:
	var a = t * TAU
	return SPAWN + Vector3(sin(a) * LOOP_RADIUS.x, 0.0, sin(a * 2.0) * LOOP_RADIUS.y * 0.6 + cos(a) * 30.0)


func _ground_ahead(p: Vector3, dir: Vector3) -> float:
	var h = -INF
	for d in [0.0, 8.0, 18.0, 30.0]:
		var q = p + dir * d
		h = maxf(h, _height(q.x, q.z))
	return h


func _update_camera(delta: float, snap := false) -> void:
	var p = _path(_t)
	var ahead = _path(_t + 0.004)
	var dir = (ahead - p)
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.001 else _last_dir
	var target_alt = _ground_ahead(p, dir) + CLEARANCE
	_alt = target_alt if snap else lerpf(_alt, target_alt, clampf(delta * 0.8, 0.0, 1.0))
	# Bank into the turn like a quad would.
	var turn = _last_dir.signed_angle_to(dir, Vector3.UP) / maxf(delta, 0.001)
	_last_dir = dir
	_roll = 0.0 if snap else lerpf(_roll, clampf(turn * 0.35, -0.35, 0.35), clampf(delta * 1.5, 0.0, 1.0))
	camera.global_position = Vector3(p.x, _alt, p.z)
	var look = camera.global_position + dir * 20.0 + Vector3(0, -1.6, 0)
	camera.look_at(look, Vector3.UP)
	camera.rotate_object_local(Vector3.FORWARD, _roll)


func _process(delta: float) -> void:
	var loop_len = (LOOP_RADIUS.x + LOOP_RADIUS.y) * PI * 1.6
	_t += delta * SPEED / loop_len
	_update_camera(delta)
