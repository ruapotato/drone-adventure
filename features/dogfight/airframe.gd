extends RigidBody3D
## A club pilot's airframe: the player's whoop, flown through four virtual
## stick axes by features/flight/flight_model.gd (the same code drone.gd
## flies the player with). Nothing here is tuned separately: mass, centre of
## mass, collision shape, every flight constant and the camera / gun angle are
## read off drone.tscn itself (a stock drone: no parts fitted), so a pilot's
## skill is all in how they move the sticks (whoop.gd).
##
## Set the sticks (axis_*), aim_held and `cut` from outside; this node only
## runs the flight step, in the order drone.gd's _physics_process does.

const Flight = preload("res://features/flight/flight_model.gd")
const DroneScene = preload("res://drone.tscn")

## Every tuning field the flight model and the gun read (declared below with
## no values of their own: setup() copies them from the stock drone).
const FIELDS := ["thrust_to_weight", "thrust_curve_expo", "motor_spool_up_time", "motor_spool_down_time", "power_sag_at_empty",
	"reverse_thrust_fraction", "full_range_centre_is_hover", "roll_pitch_rc_rate", "roll_pitch_super_rate", "roll_pitch_expo",
	"yaw_rc_rate", "yaw_super_rate", "yaw_expo", "stick_deadzone", "rate_response_time", "angle_max_tilt_deg", "angle_level_gain",
	"angle_max_rate_deg", "quadratic_drag", "linear_drag", "fall_drag_scale", "propwash_wobble_deg", "propwash_thrust_loss",
	"propwash_start_speed", "propwash_full_speed", "bounce", "friction", "landed_settle_rate", "landed_settle_max_tilt_deg",
	"ground_depenetration_slop", "aim_max_tilt_deg", "aim_yaw_rate_deg", "aim_climb_damping", "aim_drift_brake", "max_throttle",
	"power_cost", "max_power_cell", "gun_rate_of_fire", "shoot_speed", "gun_spread_deg", "gun_bloom_per_shot_deg", "gun_bloom_max_deg",
	"gun_bloom_recovery_deg", "gun_recoil_impulse", "gun_recoil_kick_deg"]

var thrust_to_weight
var thrust_curve_expo
var motor_spool_up_time
var motor_spool_down_time
var power_sag_at_empty
var reverse_thrust_fraction
var full_range_centre_is_hover
var roll_pitch_rc_rate
var roll_pitch_super_rate
var roll_pitch_expo
var yaw_rc_rate
var yaw_super_rate
var yaw_expo
var stick_deadzone
var rate_response_time
var angle_max_tilt_deg
var angle_level_gain
var angle_max_rate_deg
var quadratic_drag
var linear_drag
var fall_drag_scale
var propwash_wobble_deg
var propwash_thrust_loss
var propwash_start_speed
var propwash_full_speed
var bounce
var friction
var landed_settle_rate
var landed_settle_max_tilt_deg
var ground_depenetration_slop
var aim_max_tilt_deg
var aim_yaw_rate_deg
var aim_climb_damping
var aim_drift_brake
var max_throttle
var power_cost
var max_power_cell
var gun_rate_of_fire
var shoot_speed
var gun_spread_deg
var gun_bloom_per_shot_deg
var gun_bloom_max_deg
var gun_bloom_recovery_deg
var gun_recoil_impulse
var gun_recoil_kick_deg

# The sticks, exactly as a pad would report them (-1..1).
var axis_throttle := 0.0
var axis_yaw := 0.0
var axis_pitch := 0.0
var axis_roll := 0.0
var aim_held := false         # the player's "aim" button
var cut := false              # motors off (knocked out): the body is left to the physics engine
var pilot = null              # whoop.gd: told when one of the player's rounds lands on the frame itself

# Flight state (the names flight_model.gd expects).
var motor_thrust := 0.0
var motors_powered := true
var propwash_time := 0.0
var flight_mass := 0.22
var gravity := 9.8
var landed := false
var feet_on_ground := false
var control_lock_yaw := false
var control_lock_tilt := false
var cam_pitch_add := 0.0
var cam_init_pitch := 0.0     # the FPV camera's uptilt: the gun looks along it
var power_cell := 100.0
var _pen_params := PhysicsTestMotionParameters3D.new()
var _pen_result := PhysicsTestMotionResult3D.new()

static var _stock := {}       # what was read off drone.tscn


## Reads the stock drone once: its fields, body settings, shape and camera.
static func stock() -> Dictionary:
	if not _stock.is_empty():
		return _stock
	var proto = DroneScene.instantiate()      # never enters the tree: no _ready, no side effects
	var out = {"fields": {}}
	for f in FIELDS:
		out.fields[f] = proto.get(f)
	out["mass"] = proto.mass
	out["com_mode"] = proto.center_of_mass_mode
	out["com"] = proto.center_of_mass
	out["gravity_scale"] = proto.gravity_scale
	out["layer"] = proto.collision_layer
	out["mask"] = proto.collision_mask
	var cs = proto.get_node("CollisionShape3D")
	out["shape"] = cs.shape
	out["shape_xf"] = cs.transform
	out["cam_pitch"] = proto.get_node("Camera3D").rotation.x
	proto.free()
	_stock = out
	return out


static func clear_cache() -> void:
	_stock = {}


func setup() -> void:
	var s = stock()
	for f in FIELDS:
		set(f, s.fields[f])
	mass = s.mass
	center_of_mass_mode = s.com_mode
	center_of_mass = s.com
	gravity_scale = s.gravity_scale
	collision_layer = s.layer
	collision_mask = s.mask
	cam_init_pitch = s.cam_pitch
	power_cell = max_power_cell
	var cs = CollisionShape3D.new()
	cs.shape = s.shape
	cs.transform = s.shape_xf
	add_child(cs)
	Flight.configure_body(self)


## bullet.gd: a round hit the frame (not just the hit halo round it).
func airsoft_hit(point: Vector3, from_pos: Vector3, shape_index := 0) -> void:
	if pilot != null and is_instance_valid(pilot):
		pilot._on_round(point, from_pos, shape_index)


func sensitivity_scale() -> float:
	return 1.0                # the settings slider at its centre


func is_acro() -> bool:
	return false              # club rules: angle mode, as the game's default


func draw_power(_cost) -> bool:
	return true               # a fresh pack every launch (the player's cell is held full in here too)


## Where the gun points: along the FPV camera, as the player's does.
func gun_basis() -> Basis:
	return global_transform.basis.orthonormalized() * Basis.from_euler(Vector3(cam_init_pitch + cam_pitch_add, 0.0, 0.0))


## Still and level at a point (a launch).
func place(at: Vector3, yaw: float) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	motor_thrust = 0.0
	cam_pitch_add = 0.0
	axis_throttle = 0.0
	axis_yaw = 0.0
	axis_pitch = 0.0
	axis_roll = 0.0
	aim_held = false
	cut = false


static var profile := false   # tests: time the flight step
static var stat_usec := 0
static var stat_steps := 0


func _physics_process(delta: float) -> void:
	if cut or freeze:
		return
	if profile:
		var t0 = Time.get_ticks_usec()
		_step(delta)
		stat_usec += Time.get_ticks_usec() - t0
		stat_steps += 1
	else:
		_step(delta)


func _step(delta: float) -> void:
	physics_material_override.bounce = bounce
	physics_material_override.friction = friction
	Flight.resolve_penetration(self)
	Flight.add_wind_push(self)
	if aim_held:
		Flight.aim_step(self, delta)
	else:
		cam_pitch_add = 0.0
		Flight.fly_step(self, delta, true)
