extends Area3D
## A named "lost drone part". Fly through it to collect it: the explorer adds
## it to drone.inventory["drone_parts"] and applies its lasting perk.

const MeshKit = preload("res://features/exploration/mesh_kit.gd")
const BeaconShader = preload("res://features/exploration/beacon.gdshader")

var part_id := ""
var explorer = null
var collected := false
var _spinner: Node3D


func _ready() -> void:
	name = "part_" + part_id
	add_to_group("drone_parts")   # features/audio/hum.gd: a part can be found by ear
	monitoring = true
	monitorable = false
	collision_layer = 0
	collision_mask = 0xFFFFFFFF
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 0.7
	cs.shape = sh
	add_child(cs)
	body_entered.connect(_on_body_entered)
	set_process(false)   # the explorer turns spinning on only when close
	if explorer and explorer.has_part(part_id):
		collected = true
		visible = false
		set_deferred("monitoring", false)
		return
	_build_visual()


func _build_visual() -> void:
	var info = explorer.PARTS.get(part_id, {}) if explorer else {}
	var col: Color = info.get("color", Color(0.3, 0.9, 1.0))
	_spinner = Node3D.new()
	_spinner.position = Vector3(0, 0.5, 0)
	add_child(_spinner)
	var kit = MeshKit.new()
	kit.box(Vector3(0.28, 0.06, 0.28), MeshKit.at(Vector3.ZERO), MeshKit.mat(Color("#2b2f36"), 0.0, 0.4, 0.6), false)
	kit.box(Vector3(0.14, 0.08, 0.14), MeshKit.at(Vector3(0, 0.05, 0)), MeshKit.mat(col, 2.5), false)
	kit.torus(0.22, 0.27, MeshKit.at(Vector3.ZERO, Vector3(90, 0, 0)), MeshKit.mat(col, 1.2, 0.3, 0.5), 12)
	var mi = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.visibility_range_end = 200.0
	_spinner.add_child(mi)

	var glow = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.3
	s.height = 0.6
	s.radial_segments = 8
	s.rings = 4
	glow.mesh = s
	var m = ShaderMaterial.new()
	m.shader = BeaconShader
	m.set_shader_parameter("color", col)
	m.set_shader_parameter("energy", 1.4)
	m.set_shader_parameter("ref_distance", 15.0)
	m.set_shader_parameter("max_scale", 4.0)
	glow.material_override = m
	glow.position = Vector3(0, 0.5, 0)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.visibility_range_end = 140.0
	glow.extra_cull_margin = 2.0
	add_child(glow)

	var label = Label3D.new()
	label.text = info.get("name", part_id)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.004
	label.font_size = 44
	label.outline_size = 12
	label.modulate = col.lightened(0.4)
	label.position = Vector3(0, 1.0, 0)
	label.visibility_range_end = 15.0
	add_child(label)


func _process(delta: float) -> void:
	if _spinner:
		_spinner.rotate_y(delta * 1.6)


func _on_body_entered(body: Node) -> void:
	if collected or explorer == null or body != explorer.drone:
		return
	collected = true
	visible = false
	set_process(false)
	set_deferred("monitoring", false)
	explorer.on_part_collected(part_id)
