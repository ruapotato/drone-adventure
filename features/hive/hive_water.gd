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
	# Look is tuned in the shader's defaults (Umpqua: clear green-brown
	# shallows, dark teal channel). Ripple and foam textures:
	m.set_shader_parameter("ripple_a", _noise_normal(0.035, 3))
	m.set_shader_parameter("ripple_b", _noise_normal(0.09, 2))
	var foam = NoiseTexture2D.new()
	foam.seamless = true
	foam.width = 256
	foam.height = 256
	var ff = FastNoiseLite.new()
	ff.frequency = 0.05
	ff.fractal_octaves = 3
	foam.noise = ff
	m.set_shader_parameter("foam_noise", foam)
	# Draw the water before other transparent things (hoops, rings, beams),
	# or a hoop with water behind it vanished into the water.
	m.render_priority = -10
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_holes(holes)


static func _noise_normal(freq: float, octaves: int) -> NoiseTexture2D:
	var nt = NoiseTexture2D.new()
	nt.seamless = true
	nt.as_normal_map = true
	nt.bump_strength = 6.0
	nt.width = 256
	nt.height = 256
	var fn = FastNoiseLite.new()
	fn.frequency = freq
	fn.fractal_octaves = octaves
	nt.noise = fn
	return nt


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
