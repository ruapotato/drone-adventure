extends Area3D
## A hidden bonus: a spinning golden whoop trophy. Touching it pays out once
## per save file (tracked in drone.inventory["indoor_secrets"]).

signal found(secret_id)

var secret_id := ""
var drone: Node3D
var visual: Node3D
var spinning := false


func setup(id: String, the_drone: Node3D):
	secret_id = id
	drone = the_drone
	monitoring = true
	collision_mask = 0xFFFFFFFF
	var shape = CollisionShape3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = 0.3
	shape.shape = sphere
	add_child(shape)
	visual = _make_trophy()
	add_child(visual)
	body_entered.connect(_on_body_entered)
	set_process(false)


func set_spinning(on: bool):
	spinning = on
	set_process(on)


func _process(delta):
	visual.rotate_y(delta * 1.8)


func _on_body_entered(body):
	if body == drone and visible:
		found.emit(secret_id)


func _make_trophy() -> Node3D:
	var root = Node3D.new()
	var gold = StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.78, 0.2)
	gold.metallic = 0.9
	gold.roughness = 0.25
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.6, 0.1)
	gold.emission_energy_multiplier = 0.6
	# A tiny golden whoop: frame, four ducts and a canopy.
	var frame = MeshInstance3D.new()
	var fm = BoxMesh.new()
	fm.size = Vector3(0.22, 0.03, 0.22)
	fm.material = gold
	frame.mesh = fm
	frame.position.y = 0.12
	root.add_child(frame)
	for i in 4:
		var duct = MeshInstance3D.new()
		var dm = CylinderMesh.new()
		dm.top_radius = 0.07
		dm.bottom_radius = 0.07
		dm.height = 0.05
		dm.radial_segments = 10
		dm.rings = 1
		dm.material = gold
		duct.mesh = dm
		var a = PI * 0.25 + i * PI * 0.5
		duct.position = Vector3(cos(a) * 0.13, 0.12, sin(a) * 0.13)
		root.add_child(duct)
	var canopy = MeshInstance3D.new()
	var cm = SphereMesh.new()
	cm.radius = 0.06
	cm.height = 0.08
	cm.radial_segments = 10
	cm.rings = 4
	cm.material = gold
	canopy.mesh = cm
	canopy.position.y = 0.16
	root.add_child(canopy)
	var glow = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.8, 0.4)
	glow.omni_range = 1.5
	glow.light_energy = 0.8
	glow.position.y = 0.3
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = 25.0
	glow.distance_fade_length = 5.0
	root.add_child(glow)
	return root
