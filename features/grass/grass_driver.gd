extends Node
## Grass runtime glue. Add one instance of this node as a child of the world
## node (next to "drone"; target_path defaults to ../drone).
##  - Every frame: passes the drone position to the grass material so blades
##    bend away from it when it flies low (one shader-parameter write).
##  - On ready: copies the terrain's TopColor into the grass ground_color so
##    blade roots always blend into whatever the terrain top looks like, and
##    copies the grass colours/dry-patch settings to the far grass material
##    and to the terrain shader (its distant "grass impression").
##  - Road mask: once the road network (features/roads) is ready, keeps a
##    road-distance texture around the camera baked (road_mask.gd) and hands
##    it to both grass materials, which drop every clump on a road.

const GRASS_MATERIAL := preload("res://features/grass/grass_material.tres")
const GRASS_FAR_MATERIAL := preload("res://features/grass/grass_far_material.tres")
const RoadMask = preload("res://features/grass/road_mask.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
## Colour parameters shared by the near grass, the far grass and the terrain
## top (Terrain.gdshader). Edit them on grass_material.tres; they are copied.
const SHARED_PARAMS := ["dry_color", "dry_amount", "dry_patch_cover", "grass_far_color"]
const SHARED_GRASS_ONLY := ["ground_color", "root_color", "tip_color", "hue_variation"]
## Fallback if the terrain node is not found (the world's VoxelLodTerrain
## material is used when present).
const TERRAIN_MATERIAL_PATH := "res://features/hive/hive_terrain_material.tres"
## The terrain multiplies TopColor by a noise texture; this is roughly its mean.
const TERRAIN_TEX_MEAN := 0.6

@export var target_path: NodePath = NodePath("../drone")
@export var terrain_path: NodePath = NodePath("../VoxelLodTerrain")
@export var sync_ground_color := true
var _target: Node3D
var road_mask = RoadMask.new()
var _boxes_t := 0.0
var _boxes_n := -1
var _roads_t := 0.0


func _ready() -> void:
	_target = get_node_or_null(target_path) as Node3D
	var land: ShaderMaterial = null
	var terrain := get_node_or_null(terrain_path)
	if terrain and terrain.get("material") is ShaderMaterial:
		land = terrain.material
	elif ResourceLoader.exists(TERRAIN_MATERIAL_PATH):
		land = load(TERRAIN_MATERIAL_PATH) as ShaderMaterial
	if sync_ground_color:
		if land:
			var top = land.get_shader_parameter("TopColor")
			if top is Color:
				var c: Color = top * TERRAIN_TEX_MEAN
				c.a = 1.0
				GRASS_MATERIAL.set_shader_parameter("ground_color", c)
			for p in SHARED_PARAMS:
				var v = GRASS_MATERIAL.get_shader_parameter(p)
				if v != null:
					land.set_shader_parameter(p, v)
	for p in SHARED_PARAMS + SHARED_GRASS_ONLY:
		var v = GRASS_MATERIAL.get_shader_parameter(p)
		if v != null:
			GRASS_FAR_MATERIAL.set_shader_parameter(p, v)
	# No mask until the roads are known (the materials are shared resources:
	# clear whatever a previous world left behind).
	for m in [GRASS_MATERIAL, GRASS_FAR_MATERIAL]:
		m.set_shader_parameter("road_mask_rect", Vector4.ZERO)


func _exit_tree() -> void:
	road_mask.finish()
	for m in [GRASS_MATERIAL, GRASS_FAR_MATERIAL]:
		m.set_shader_parameter("road_mask_rect", Vector4.ZERO)


func _process(_delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		_target = get_node_or_null(target_path) as Node3D
		if _target == null:
			return
	GRASS_MATERIAL.set_shader_parameter("player_position", _target.global_position)
	GRASS_FAR_MATERIAL.set_shader_parameter("player_position", _target.global_position)
	_update_road_mask(_delta)


func _update_road_mask(delta: float) -> void:
	if road_mask.index == null:
		_roads_t -= delta
		if _roads_t > 0.0:
			return
		_roads_t = 1.0
		var roads = get_tree().get_first_node_in_group("roads")
		if roads == null or not roads.has_method("is_ready") or not roads.is_ready() or roads.get("index") == null:
			return
		road_mask.index = roads.index
	# Building floors, once the town has laid itself out (and again when the
	# set grows): the next bake picks them up.
	_boxes_t -= delta
	if _boxes_t <= 0.0:
		_boxes_t = 5.0
		var fps = TerrainQuery.building_footprints(get_tree().get_first_node_in_group("roads").get_parent())
		if fps.size() != _boxes_n:
			_boxes_n = fps.size()
			var bx = []
			for fp in fps:
				if fp.has("xz") and fp.has("half") and is_finite(float(fp.get("top", 0.0))):
					bx.append([fp.xz, fp.half, float(fp.get("yaw", 0.0))])
			road_mask.boxes = bx
			road_mask.centre = Vector2(INF, INF)       # re-bake
	var cam = get_viewport().get_camera_3d()
	var p: Vector3 = cam.global_position if cam else _target.global_position
	if road_mask.update(p):
		for m in [GRASS_MATERIAL, GRASS_FAR_MATERIAL]:
			m.set_shader_parameter("road_mask", road_mask.texture)
			m.set_shader_parameter("road_mask_rect", road_mask.rect())
