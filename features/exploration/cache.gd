extends Area3D
## A hidden crystal cache. Fly into it to burst it open: it sprays crystals
## (via world.add_crystal_to_world) and is remembered in
## drone.inventory["caches_opened"], so it stays empty on later visits.

const MeshKit = preload("res://features/exploration/mesh_kit.gd")
const BeaconShader = preload("res://features/exploration/beacon.gdshader")

var cache_id := ""
var crystal_count := 5
var crystal_value := 50
var label_text := ""
var explorer = null
var opened := false

var _lid: MeshInstance3D
var _glow: MeshInstance3D
var _label: Label3D


func _ready() -> void:
	name = "cache_" + cache_id
	monitoring = true
	monitorable = false
	collision_layer = 0
	collision_mask = 0xFFFFFFFF
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 0.9
	cs.shape = sh
	add_child(cs)
	_build_visual()
	body_entered.connect(_on_body_entered)
	if explorer and explorer.is_cache_opened(cache_id):
		_show_opened()


func _build_visual() -> void:
	var kit = MeshKit.new()
	var wood = MeshKit.mat(Color("#5a3b22"))
	var trim = MeshKit.mat(Color("#d9a520"), 0.4, 0.3, 0.8)
	kit.box(Vector3(0.6, 0.32, 0.4), MeshKit.at(Vector3(0, 0.16, 0)), wood, false)
	kit.box(Vector3(0.64, 0.05, 0.44), MeshKit.at(Vector3(0, 0.02, 0)), trim, false)
	kit.box(Vector3(0.08, 0.34, 0.42), MeshKit.at(Vector3(-0.22, 0.17, 0)), trim, false)
	kit.box(Vector3(0.08, 0.34, 0.42), MeshKit.at(Vector3(0.22, 0.17, 0)), trim, false)
	var base = MeshInstance3D.new()
	base.mesh = kit.commit()
	base.visibility_range_end = 220.0
	add_child(base)

	var lid_kit = MeshKit.new()
	lid_kit.box(Vector3(0.62, 0.12, 0.42), MeshKit.at(Vector3(0, 0.06, 0.21)), wood, false)
	lid_kit.box(Vector3(0.1, 0.13, 0.43), MeshKit.at(Vector3(0, 0.065, 0.21)), trim, false)
	_lid = MeshInstance3D.new()
	_lid.mesh = lid_kit.commit()
	_lid.position = Vector3(0, 0.32, -0.21)
	_lid.visibility_range_end = 220.0
	add_child(_lid)

	# Soft golden glow so a sharp-eyed pilot can spot it from a distance.
	_glow = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.35
	s.height = 0.7
	s.radial_segments = 8
	s.rings = 4
	_glow.mesh = s
	var m = ShaderMaterial.new()
	m.shader = BeaconShader
	m.set_shader_parameter("color", Color(1.0, 0.75, 0.2))
	m.set_shader_parameter("energy", 1.6)
	m.set_shader_parameter("ref_distance", 20.0)
	m.set_shader_parameter("max_scale", 4.0)
	_glow.material_override = m
	_glow.position = Vector3(0, 0.45, 0)
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.visibility_range_end = 160.0
	_glow.extra_cull_margin = 2.0
	add_child(_glow)

	if label_text != "":
		_label = Label3D.new()
		_label.text = label_text
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.pixel_size = 0.004
		_label.font_size = 48
		_label.outline_size = 12
		_label.modulate = Color(1.0, 0.85, 0.4)
		_label.position = Vector3(0, 1.0, 0)
		_label.visibility_range_end = 18.0
		_label.no_depth_test = false
		add_child(_label)


func _show_opened() -> void:
	opened = true
	_lid.rotation.x = -1.9
	_glow.visible = false
	if _label:
		_label.text = label_text + "\n(empty)"
		_label.modulate = Color(0.7, 0.7, 0.7)


func _on_body_entered(body: Node) -> void:
	if opened or explorer == null or body != explorer.drone:
		return
	open()


func open() -> void:
	if opened:
		return
	_show_opened()
	var total = 0
	if explorer.world:
		for i in crystal_count:
			var a = TAU * float(i) / max(crystal_count, 1)
			var p = global_position + Vector3(cos(a) * 1.1, 0.7 + 0.25 * (i % 2), sin(a) * 1.1)
			explorer.world.add_crystal_to_world(crystal_value, p)
			total += crystal_value
	explorer.on_cache_opened(cache_id, label_text, total)
