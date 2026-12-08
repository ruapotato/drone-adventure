extends RigidBody3D
## One of the old valley crows: about 0.4 m long (crow.tscn scales the model).
## It sits until the drone comes within run_range, then flies off.
##
## Hit one with an airsoft round and it drops the shiny thing it was hoarding
## (crystals, once per crow), flaps off cawing - and tells every blackbird in
## the valley (features/animals/flock.gd grudge()): the flocks mob you for a
## while. (The node is still called "crow", so features/wanted still counts
## the hit as "animal" mischief.)

const Flock = preload("res://features/animals/flock.gd")

@onready var animation_tree = get_node("mesh/AnimationTree")

var drone
var run_range = 20
var mode = "sit"
var speed = 20

var max_range = 200
var init_pos
var robbed := false
var _sleep_t := 0.0

func _ready():
	init_pos = global_position
	drone = get_drone()

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

## bullet.gd: an airsoft round landed.
func airsoft_hit(_point: Vector3, _from_pos: Vector3, _shape_index := 0) -> void:
	Flock.grudge()
	mode = "run"
	animation_tree.set("parameters/fly/blend_position", 1.0)
	var world = drone.world if drone else null
	if world == null:
		return
	if not robbed:
		robbed = true
		if world.has_method("add_crystal_to_world"):
			world.add_crystal_to_world(randi_range(20, 100), global_position)
		if world.has_method("message"):
			world.message("The crow dropped its shiny hoard. It will be telling the other birds about this.")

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
		look_at(drone.global_position)
		var wanted_speed = global_position.direction_to(drone.global_position) * speed
		wanted_speed *= -1
		wanted_speed.y = abs(wanted_speed.y)
		linear_velocity = linear_velocity.lerp(wanted_speed,delta)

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
