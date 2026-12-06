extends Node3D
## A dropped relay beacon: a small glowing repeater that lights up its patch
## of cave and carries the video signal there. campaign.gd owns the logic.

const LIGHT_RANGE = 14.0

static var _shared_glow: StandardMaterial3D

var _light: OmniLight3D
var _t = 0.0


func _ready():
	if _shared_glow == null:
		_shared_glow = StandardMaterial3D.new()
		_shared_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_glow.albedo_color = Color(0.3, 0.9, 1.0)
		_shared_glow.emission_enabled = true
		_shared_glow.emission = Color(0.3, 0.9, 1.0)
		_shared_glow.emission_energy_multiplier = 3.0
	var body_mat = StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.15, 0.15, 0.17)
	body_mat.metallic = 0.5
	# Three little legs and a stalk.
	for i in 3:
		var leg = MeshInstance3D.new()
		var cm = CylinderMesh.new()
		cm.top_radius = 0.01
		cm.bottom_radius = 0.015
		cm.height = 0.22
		cm.radial_segments = 4
		leg.mesh = cm
		leg.material_override = body_mat
		var a = i * TAU / 3.0
		leg.position = Vector3(cos(a) * 0.06, 0.1, sin(a) * 0.06)
		leg.rotation = Vector3(sin(a) * 0.4, 0, -cos(a) * 0.4)
		add_child(leg)
	var stalk = MeshInstance3D.new()
	var sc = CylinderMesh.new()
	sc.top_radius = 0.012
	sc.bottom_radius = 0.02
	sc.height = 0.35
	sc.radial_segments = 6
	stalk.mesh = sc
	stalk.material_override = body_mat
	stalk.position.y = 0.3
	add_child(stalk)
	var bulb = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	sm.radial_segments = 8
	sm.rings = 4
	bulb.mesh = sm
	bulb.material_override = _shared_glow
	bulb.position.y = 0.5
	add_child(bulb)
	_light = OmniLight3D.new()
	_light.light_color = Color(0.45, 0.9, 1.0)
	_light.omni_range = LIGHT_RANGE
	_light.light_energy = 1.6
	_light.shadow_enabled = false
	_light.distance_fade_enabled = true
	_light.distance_fade_begin = 60.0
	_light.distance_fade_length = 20.0
	_light.position.y = 0.6
	add_child(_light)
	_t = randf() * TAU


func antenna_point() -> Vector3:
	return global_position + Vector3(0, 0.5, 0)


func _process(delta):
	_t += delta
	_light.light_energy = 1.4 + 0.3 * sin(_t * 3.0)
