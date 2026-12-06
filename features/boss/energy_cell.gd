extends Node3D
## A floating power cell the UFO boss drops (shot-off pods, phase changes,
## death). Fly through it - or just near it, it drifts to you - for power.
## The sky arena has nowhere to land and recharge, and every shot costs
## power, so the fight hands some back.

var power := 20.0
var drone: Node = null
const MAGNET_RANGE := 6.0
const MAGNET_SPEED := 7.0
const PICKUP_RANGE := 1.3
const LIFETIME := 45.0

var age := 0.0
var mesh: MeshInstance3D
var light: OmniLight3D
var base_y := 0.0

func _ready():
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 1.0, 0.3)
	m.emission_enabled = true
	m.emission = Color(0.4, 1.0, 0.2)
	m.emission_energy_multiplier = 4.0
	var cap = CapsuleMesh.new()
	cap.radius = 0.25
	cap.height = 0.8
	cap.material = m
	mesh = MeshInstance3D.new()
	mesh.mesh = cap
	add_child(mesh)
	light = OmniLight3D.new()
	light.light_color = Color(0.5, 1.0, 0.3)
	light.light_energy = 2.0
	light.omni_range = 5.0
	add_child(light)
	base_y = global_position.y

func _physics_process(delta):
	age += delta
	if drone == null or not is_instance_valid(drone) or age > LIFETIME:
		queue_free()
		return
	mesh.rotate_y(delta * 2.0)
	# Blink in the last few seconds.
	if age > LIFETIME - 5.0:
		mesh.visible = int(age * 6.0) % 2 == 0
	var to_drone = drone.global_position - global_position
	var d = to_drone.length()
	if d < PICKUP_RANGE:
		drone.add_power(power)
		var s = AudioStreamPlayer.new()
		s.stream = preload("res://import/Audio/forceField_004.ogg")
		s.pitch_scale = 1.6
		s.volume_db = -14.0 # forceField_004 is -7.8 dBFS short-term: lands ~-22
		s.bus = &"SFX"
		drone.add_child(s)
		s.finished.connect(s.queue_free)
		s.play()
		queue_free()
		return
	if d < MAGNET_RANGE:
		global_position += to_drone.normalized() * min(MAGNET_SPEED * delta, d)
		base_y = global_position.y
	else:
		global_position.y = base_y + sin(age * 2.0) * 0.25
