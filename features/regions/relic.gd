extends Node3D
## A region collectible: an obsidian shard (canyon) or a brass survey
## benchmark (coast). Fly into it to pick it up (regions.gd checks distance).

const HiveFx = preload("res://features/hive/hive_fx.gd")
const Fx = preload("res://features/regions/region_fx.gd")

const PICK_RANGE := 1.8

var relic_id := ""
var kind := "canyon"
var color := Color.WHITE
var collected := false
var gem: MeshInstance3D


func setup(id: String, k: String, c: Color) -> void:
	relic_id = id
	kind = k
	color = c
	name = id


func _ready() -> void:
	gem = MeshInstance3D.new()
	if kind == "canyon":
		var p = PrismMesh.new()
		p.size = Vector3(0.35, 0.7, 0.35)
		gem.mesh = p
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(0.05, 0.03, 0.08)
		m.metallic = 0.6
		m.roughness = 0.08
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.4
		gem.material_override = m
	else:
		var c = CylinderMesh.new()
		c.top_radius = 0.22
		c.bottom_radius = 0.22
		c.height = 0.06
		c.radial_segments = 16
		gem.mesh = c
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(0.85, 0.62, 0.25)
		m.metallic = 0.9
		m.roughness = 0.25
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 0.6
		gem.material_override = m
		gem.rotation.x = PI / 2
		var post = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = Vector3(0.35, 1.0, 0.35)
		post.mesh = bm
		post.material_override = Fx.std_mat(Color(0.6, 0.6, 0.58), 0.95)
		add_child(post)
		post.position = Vector3(0, -0.85, 0)
	gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gem.visibility_range_end = 220.0
	add_child(gem)
	var l = HiveFx.light(color, 1.2, 5.0, 90.0)
	add_child(l)
	# A faint beam so they can be spotted from a distance.
	var beam = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.12
	cm.height = 14.0
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 6
	beam.mesh = cm
	beam.material_override = HiveFx.add_mat(Color(color.r, color.g, color.b, 0.25), 1.0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.visibility_range_end = 260.0
	add_child(beam)
	beam.position = Vector3(0, 7.2, 0)


func _process(delta: float) -> void:
	if kind == "canyon":
		gem.rotate_y(delta * 1.4)
	else:
		rotate_y(delta * 0.8)


func collect() -> void:
	collected = true
	HiveFx.burst(get_parent(), global_position, color, 40, 4.0, 1.0)
	HiveFx.sfx(get_parent(), "res://import/Audio/forceField_000.ogg", global_position, -2.0, 1.6, 40.0)
	queue_free()
