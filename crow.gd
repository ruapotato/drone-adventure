extends RigidBody3D
## One of the old valley crows: about 0.4 m long (crow.tscn scales the model).
## It sits until the drone comes within run_range, then flies off.
##
## Hit one with an airsoft round and it drops the shiny thing it was hoarding
## (crystals, once per crow), flaps off cawing - and tells every blackbird in
## the valley (features/animals/flock.gd grudge()): the flocks mob you for a
## while. (The node is still called "crow", so features/wanted still counts
## the hit as "animal" mischief.)
##
## Nothing is hurt (the gun is an airsoft toy), so the hit has to read as
## the SAME bird reacting, not a kill: a puff of black feathers, a squawk,
## a short tumble (FLINCH_TIME) - then it flies off head first. It used to
## flee facing the drone (look_at the drone), i.e. backwards, straight from
## the impact, which in play looked like "the bird died, dropped its loot,
## and a second bird flew away".

const Flock = preload("res://features/animals/flock.gd")
const Kit = preload("res://features/animals/animal_mesh.gd")
const WildAudio = preload("res://features/animals/wild_audio.gd")

const FLINCH_TIME := 0.45

## Perches whose crow has already dropped its hoard this session (keys from
## _perch_key). The instancer frees a perch (spawn_crow.gd) with its terrain
## block and makes a fresh one when the block streams back in: without this
## every trip away and back re-filled the hoard ("once per crow").
static var robbed_perches := {}

static var _feather_mesh: QuadMesh = null

@onready var animation_tree = get_node("mesh/AnimationTree")

var drone
var run_range = 20
var mode = "sit"
var speed = 20

var max_range = 200
var init_pos
var robbed := false
var _sleep_t := 0.0
var flinches := 0             # for tests
var _caw: AudioStreamPlayer3D

func _ready():
	init_pos = global_position
	drone = get_drone()
	robbed = robbed_perches.has(_perch_key())


## Same perch, same key: the spawner's position (stable across reloads).
func _perch_key() -> Vector3i:
	var p = get_parent()
	var at: Vector3 = p.global_position if p is Node3D else init_pos
	return Vector3i((at / 2.0).round())

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

## bullet.gd: an airsoft round landed.
func airsoft_hit(_point: Vector3, from_pos: Vector3, _shape_index := 0) -> void:
	Flock.grudge()
	if mode != "stun":
		_flinch(from_pos)
	animation_tree.set("parameters/fly/blend_position", 1.0)
	var world = drone.world if drone else null
	if world == null:
		return
	if not robbed:
		robbed = true
		robbed_perches[_perch_key()] = true
		if world.has_method("add_crystal_to_world"):
			world.add_crystal_to_world(randi_range(20, 100), global_position)
		if world.has_method("message"):
			world.message("The crow dropped its shiny hoard. It will be telling the other birds about this.")

## Startled, not hurt: feathers, a squawk and a short tumble away from the
## shot, then "run" (head first, see _physics_process).
func _flinch(from_pos: Vector3) -> void:
	flinches += 1
	_stun_t = FLINCH_TIME
	mode = "stun"
	sleeping = false
	var away: Vector3 = global_position - from_pos
	away.y = 0.0
	away = away.normalized() if away.length() > 0.05 else Vector3.FORWARD
	linear_velocity = away * 2.5 + Vector3.UP * 2.0
	angular_velocity = Vector3(randf_range(-4, 4), randf_range(-6, 6), randf_range(-4, 4))
	_feathers()
	if _caw == null:
		_caw = Kit.player(WildAudio.stream("caw"), -2.0, 60.0)
		add_child(_caw)
	_caw.pitch_scale = randf_range(1.05, 1.3)
	_caw.play()


## A one-shot puff of black feathers left hanging in the air where it was hit.
func _feathers() -> void:
	var parent = get_parent()
	if parent == null:
		return
	if _feather_mesh == null:
		_feather_mesh = QuadMesh.new()
		_feather_mesh.size = Vector2(0.05, 0.11)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.08, 0.08, 0.1)
		m.roughness = 0.9
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_feather_mesh.material = m
	var p := CPUParticles3D.new()
	p.mesh = _feather_mesh
	p.amount = 12
	p.one_shot = true
	p.explosiveness = 0.9
	p.lifetime = 1.8
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.8
	p.gravity = Vector3(0, -0.7, 0)
	p.damping_min = 1.5
	p.damping_max = 2.5
	p.angular_velocity_min = -220.0
	p.angular_velocity_max = 220.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.particle_flag_rotate_y = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.12
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.local_coords = false
	p.name = "crow_feathers"
	parent.add_child(p)
	p.global_position = global_position + Vector3(0, 0.25, 0)
	p.emitting = true
	get_tree().create_timer(2.2).timeout.connect(p.queue_free)


## The shock pulse (features/combat/shock_pulse.gd): knocked tumbling for a
## few seconds, then it flies off (unhurt, and it keeps its hoard).
var _stun_t := 0.0
var stuns := 0                # for tests
func shock_hit(from_drone, strength: float) -> void:
	stuns += 1
	_stun_t = 2.0 + 2.0 * strength
	mode = "stun"
	sleeping = false
	var away: Vector3 = global_position - from_drone.global_position
	away = away.normalized() if away.length() > 0.05 else Vector3.UP
	away.y = maxf(away.y, 0.4)
	linear_velocity = away.normalized() * (3.0 + 6.0 * strength)
	angular_velocity = Vector3(7.0, 3.0, 5.0)
	animation_tree.set("parameters/fly/blend_position", 1.0)


func _physics_process(delta):
	if mode == "stun":
		_stun_t -= delta
		if _stun_t <= 0.0:
			angular_velocity = Vector3.ZERO
			mode = "run"
		return
	if mode == "run":
		var wanted_speed = global_position.direction_to(drone.global_position) * speed
		wanted_speed *= -1
		wanted_speed.y = abs(wanted_speed.y)
		linear_velocity = linear_velocity.lerp(wanted_speed,delta)
		# Head first along its flight (the model faces -Z, like look_at).
		var heading: Vector3 = linear_velocity if linear_velocity.length() > 0.5 else wanted_speed
		if heading.length() > 0.05 and absf(heading.normalized().y) < 0.98:
			angular_velocity = Vector3.ZERO
			look_at(global_position + heading)

func _process(delta):
	# Sitting: look up twice a second, no more.
	if mode == "sit":
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 0.5
	var dist = global_position.distance_to(drone.global_position)
	if dist > max_range:
		if mode == "run":
			mode = "sit"
			animation_tree.set("parameters/fly/blend_position", 0.0)
			linear_velocity = Vector3.ZERO
			global_position = init_pos
	if dist < run_range and mode != "stun":
		mode = "run"
	if mode == "run":
		animation_tree.set("parameters/fly/blend_position", 1.0)
