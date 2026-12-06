extends Node
## Grass runtime glue. Add one instance of this node as a child of the world
## node (next to "drone"; target_path defaults to ../drone).
##  - Every frame: passes the drone position to the grass material so blades
##    bend away from it when it flies low (one shader-parameter write).
##  - On ready: copies the terrain's TopColor into the grass ground_color so
##    blade roots always blend into whatever the terrain top looks like, and
##    copies the grass colours/dry-patch settings to the far grass material
##    and to the terrain shader (its distant "grass impression").

const GRASS_MATERIAL := preload("res://features/grass/grass_material.tres")
const GRASS_FAR_MATERIAL := preload("res://features/grass/grass_far_material.tres")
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


func _process(_delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		_target = get_node_or_null(target_path) as Node3D
		if _target == null:
			return
	GRASS_MATERIAL.set_shader_parameter("player_position", _target.global_position)
	GRASS_FAR_MATERIAL.set_shader_parameter("player_position", _target.global_position)
