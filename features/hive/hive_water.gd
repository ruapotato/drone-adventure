extends MeshInstance3D
## The global river water plane for the Umpqua surface (features/terrain:
## every channel is carved below WATER_Y, all other ground is above -46.5,
## so one flat plane shows water only in the rivers and creeks).
##
## It follows the camera (snapped, so the normal maps don't swim), is hidden
## once the camera is below the ground (in a shaft or the hive), and has holes
## punched where the hive's entrance shafts cross the water height.

const WATER_Y := -48.0
const SIZE := 4000.0
const SNAP := 50.0
const HIDE_BELOW := -51.5     # the deepest river bed is -50.8

var holes: Array = []         # Vector3(x, z, radius)


## True if (x, z) is inside one of the shaft openings cut through the water.
func in_hole(x: float, z: float) -> bool:
	for h in holes:
		if Vector2(x - h.x, z - h.y).length() < h.z:
			return true
	return false

func _ready() -> void:
	add_to_group("river_water")
	var pm = PlaneMesh.new()
	pm.size = Vector2(SIZE, SIZE)
	mesh = pm
	var m = ShaderMaterial.new()
	m.shader = preload("res://features/hive/hive_water.gdshader")
	m.set_shader_parameter("color", Color(0.05, 0.22, 0.26))
	m.set_shader_parameter("color2", Color(0.45, 0.62, 0.66))
	m.set_shader_parameter("metallic", 0.6)
	m.set_shader_parameter("roughness", 0.05)
	m.set_shader_parameter("color_deep", Color(0.02, 0.10, 0.12, 1.0))
	m.set_shader_parameter("color_shallow", Color(0.12, 0.32, 0.30, 1.0))
	m.set_shader_parameter("beers_law", 1.2)
	m.set_shader_parameter("depth_offset", -0.4)
	m.set_shader_parameter("edge_scale", 0.06)
	m.set_shader_parameter("edge_color", Color(0.75, 0.85, 0.85))
	var nt = NoiseTexture2D.new()
	nt.seamless = true
	nt.as_normal_map = true
	nt.width = 256
	nt.height = 256
	var fn = FastNoiseLite.new()
	fn.frequency = 0.02
	nt.noise = fn
	m.set_shader_parameter("texture_normal", nt)
	m.set_shader_parameter("texture_normal2", nt)
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_holes(holes)


func set_holes(list: Array) -> void:
	holes = list
	if material_override:
		var arr = []
		for i in 6:
			arr.append(list[i] if i < list.size() else Vector3(0, 0, 0))
		material_override.set_shader_parameter("holes", arr)
		material_override.set_shader_parameter("hole_count", min(list.size(), 6))


func _process(_delta: float) -> void:
	var cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var p = cam.global_position
	var show = p.y > HIDE_BELOW
	if visible != show:
		visible = show
	if show:
		global_position = Vector3(snappedf(p.x, SNAP), WATER_Y, snappedf(p.z, SNAP))
