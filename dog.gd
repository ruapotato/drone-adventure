extends RigidBody3D
## A valley dog (the old "chihuahuas"). About 0.5-0.65 m to the top of the
## head (SIZE_MIN..SIZE_MAX of the model; a deeper bark means a bigger dog).
##
## It sits until the drone comes within NOTICE, then trots over to say hello
## from HELLO_DIST, with a woof every few seconds (never two dogs at once, see
## BARK_GAP), and sits down again once you are past GIVE_UP.
##
## Hit one with an airsoft round and every dog within CHASE_RANGE is cross
## for CROSS_TIME seconds (world.dogs_pissed stays true for that long: the
## music, the HUD warning and the City Shop's restitution all still work).
## Cross dogs run after the drone on the ground, barking, and jump for it
## (up to JUMP_MAX m). A dog that reaches you nips: NIP_POWER power and a
## small bump, at most once per NIP_EVERY s per dog, and never below
## reactions.gd MIN_LEFT, so they cannot finish the drone off. Climb out of
## reach or outfly them.

const React = preload("res://features/animals/reactions.gd")

const SIZE_MIN := 1.0
const SIZE_MAX := 1.35
const NOTICE := 12.0
const HELLO_DIST := 4.0
const GIVE_UP := 28.0
const BARK_DB := -15.0
const BARK_EVERY := Vector2(3.5, 7.0)      # seconds between a calm dog's woofs
const BARK_EVERY_CROSS := Vector2(1.2, 2.2)
const BARK_LEN := Vector2(0.5, 0.9)        # the clip is one long track: play a slice
const BARK_GAP := 0.6                      # no two dogs start a woof closer together
const CHASE_RANGE := 60.0
const CROSS_TIME := 40.0
const JUMP_MAX := 2.2
const NIP_POWER := 3.0
const NIP_EVERY := 1.0
const SLEEP_DIST := 45.0

## Shared by every dog.
static var cross_until := 0.0
static var _last_bark := 0.0

@onready var animation_tree = get_node("mesh/AnimationTree")
@onready var bark_sound = $bark_sound
@onready var mesh = $mesh
var drone
var world
var mode = "sit"            # "sit", "bark" (saying hello), "kill" (cross: chasing)
var speed = 5.0
var size := 1.0
var max_range = 200
var init_pos
var jumps := 0              # for tests
var nips := 0
var barks := 0
var _bark_t := 1.0
var _bark_left := 0.0
var _jump_cd := 0.0
var _nip_cd := 0.0
var _sleep_t := 0.0


func _ready():
	init_pos = global_position
	drone = get_drone()
	world = drone.world
	bark_sound.pitch_scale = randf_range(0.8, 1.25)
	# Deeper bark, bigger dog.
	size = lerpf(SIZE_MAX, SIZE_MIN, (bark_sound.pitch_scale - 0.8) / 0.45)
	mesh.scale = Vector3.ONE * size
	bark_sound.volume_db = BARK_DB
	bark_sound.max_db = BARK_DB
	bark_sound.max_distance = 45.0
	# The box is a sub-resource shared by every dog: give each its own copy
	# before sizing it, or every dog ends up with the last one's box.
	$dog.shape = $dog.shape.duplicate()
	$dog.shape.size = Vector3(0.24, 0.46, 0.56) * size
	$dog.position = Vector3(0, $dog.shape.size.y / 2, 0)
	speed = 5.5 * size
	# Dogs jump at the drone: nips are scripted (reactions.gd), so the bodies
	# themselves must not ram it.
	add_collision_exception_with(drone)
	_bark_t = randf_range(0.5, 3.0)
	# The grabber claw (features/combat/claw.gd) can pick a dog up.
	add_to_group("grabbable")
	set_meta("claw_mass", 0.5)
	set_meta("claw_name", "Dog")


## Picked up by the claw: an indignant woof, and paddling legs.
func claw_grabbed(_drone) -> void:
	_bark_t = 0.0
	_last_bark = 0.0
	_woof(0.0, BARK_EVERY_CROSS)
	animation_tree.set("parameters/walk_run/blend_position", 7.0)
	if world and world.has_method("message"):
		world.message("The dog is not sure about this. The tail is still going, though.")


func claw_released(_drone, _velocity: Vector3) -> void:
	_bark_t = 0.3
	init_pos = global_position       # wherever it lands is its spot now


func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## bullet.gd: an airsoft round landed. (The node is still called "dog", so
## features/wanted still counts it as "animal" mischief.)
func airsoft_hit(_point: Vector3, _from_pos: Vector3, _shape_index := 0) -> void:
	cross_until = _now() + CROSS_TIME
	world.dogs_pissed = true
	_bark_t = 0.0
	if linear_velocity.y < 0.5:
		linear_velocity.y = 2.5      # a startled hop


func _woof(delta: float, every: Vector2) -> void:
	if _bark_left > 0.0:
		_bark_left -= delta
		if _bark_left <= 0.0:
			bark_sound.stop()
	_bark_t -= delta
	if _bark_t > 0.0 or _now() - _last_bark < BARK_GAP:
		return
	_last_bark = _now()
	_bark_t = randf_range(every.x, every.y)
	_bark_left = randf_range(BARK_LEN.x, BARK_LEN.y)
	barks += 1
	bark_sound.play(randf_range(0.0, maxf(bark_sound.stream.get_length() - 1.0, 0.0)))


func _physics_process(delta):
	if mode == "sit":
		return
	var to: Vector3 = drone.global_position - global_position
	var flat := Vector3(to.x, 0, to.z)
	var dist := to.length()
	if flat.length() > 0.05:
		rotation = Vector3(0, atan2(flat.x, flat.z), 0)     # +Z (the nose) at the drone
	_jump_cd -= delta
	_nip_cd -= delta
	var want := Vector3.ZERO
	if mode == "bark":
		# Trot over, keep a polite distance, woof now and then.
		if flat.length() > HELLO_DIST + 1.0:
			want = flat.normalized() * speed * 0.6
		elif flat.length() < HELLO_DIST - 1.5:
			want = -flat.normalized() * speed * 0.4
		animation_tree.set("parameters/walk_run/blend_position", 1.0 if want != Vector3.ZERO else 0.5)
		_woof(delta, BARK_EVERY)
	elif mode == "kill":
		animation_tree.set("parameters/walk_run/blend_position", 7.0)
		if flat.length() > 0.4:
			want = flat.normalized() * speed * 1.3
		_woof(delta, BARK_EVERY_CROSS)
		var grounded: bool = absf(linear_velocity.y) < 0.6
		if grounded and _jump_cd <= 0.0 and flat.length() < 1.8 and to.y > 0.5 and to.y < JUMP_MAX + 0.4:
			_jump_cd = randf_range(1.3, 2.0)
			jumps += 1
			linear_velocity.y = sqrt(2.0 * 9.8 * minf(to.y + 0.1, JUMP_MAX))
		if _nip_cd <= 0.0 and (global_position + Vector3(0, 0.4 * size, 0)).distance_to(drone.global_position) < 0.45 + 0.2 * size:
			_nip_cd = NIP_EVERY
			nips += 1
			React.nip(drone, NIP_POWER)
			React.knock(drone, flat.normalized() + Vector3(0, 0.6, 0), 2.5)
	var v: Vector3 = linear_velocity
	v.x = lerpf(v.x, want.x, minf(delta * 4.0, 1.0))
	v.z = lerpf(v.z, want.z, minf(delta * 4.0, 1.0))
	linear_velocity = v


func _process(delta):
	# Far and sitting: look up twice a second, no more.
	if mode == "sit":
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 0.5
	var dist: float = global_position.distance_to(drone.global_position)
	var cross: bool = world.dogs_pissed
	if cross and cross_until > 0.0 and _now() > cross_until:
		# They have made their point.
		world.dogs_pissed = false
		cross_until = 0.0
		cross = false
	if cross and dist < CHASE_RANGE:
		mode = "kill"
		return
	if mode == "kill":
		mode = "bark"
	if dist > max_range:
		if mode != "sit":
			_sit()
			global_position = init_pos
	elif mode == "sit" and dist < NOTICE:
		mode = "bark"
	elif mode == "bark" and dist > GIVE_UP:
		_sit()


func _sit() -> void:
	mode = "sit"
	animation_tree.set("parameters/walk_run/blend_position", 0.0)
	if bark_sound.playing:
		bark_sound.stop()
	_bark_left = 0.0
