extends RigidBody3D
const SaveSlots = preload("res://features/frontend/save_slots.gd")
## The flight maths (sticks -> forces), shared with the dogfight arena's AI whoops.
const Flight = preload("res://features/flight/flight_model.gd")

@onready var bullet = preload("res://bullet.tscn")
@onready var animation_tree = get_node("mesh/AnimationTree")
@onready var camera = $Camera3D
#@onready var target = $Label3D
@onready var shoot_from = $shoot_from
@onready var back_cam_mount = $back_cam_mount
@onready var shield = $shield
@onready var shield_sound = $shield_sound
@onready var shield_cam = $shield/shield_camera
@onready var expload_effect = $expload_effect
@onready var expload_sound = $expload_sound
@onready var ingenuity_mesh = $ingenuity_mesh
@onready var mesh = $mesh
@onready var pause_screen = $"../pause_screen"
@onready var weckingball_skin = $weckingball_skin
var save_index = null
var inventory = null
var save_file = null
var unlocked_gun = true
## Gun muzzle speed (m/s). The land-making gun lobs at landgun_speed_scale of it.
## Perks (exploration's Rail Coil) scale it.
var shoot_speed = 90.0
var power_cell = 100
## Battery capacity. Perks (e.g. exploration's Alien Capacitor) raise it.
var max_power_cell = 100.0
var extra_power_cell = 0
var extra_power_per_upgrade = 10

var power_gain = 1
var power_gain_at_rest = 25
var power_cost = .5
## Power per trigger pull: a land-gun blob or a laser burst. A gun round costs
## fire_cost * gun_round_cost_scale. Perks (Focusing Lens) scale it.
var fire_cost = 3
var gun # features/combat/gun.gd
var shake = 0.0
var og_camera_angle
var dead = false
var dead_reset_counter = 0

# Legacy scale (the old max thrust in newtons). No longer sets the thrust -
# see thrust_to_weight below - but drone_sound.gd and the power economy were
# balanced around get_throttle() returning 0..3.9, so it is kept for those.
var max_throttle = 3.9

# Raw stick axes (-1..1) exactly as the joypad reports them. They are only
# stored in _unhandled_input(); the flight modes decide what they mean.
var axis_throttle = 0.0 # left stick Y  (up is -1)
var axis_yaw = 0.0      # left stick X  (right is +1)
var axis_pitch = 0.0    # right stick Y (forward is -1)
var axis_roll = 0.0     # right stick X (right is +1)

# Flight state
var motor_thrust = 0.0  # spooled thrust, fraction of what the motors can give right now (-1..1)
var motors_powered = true
var propwash_time = 0.0
var flight_mass = 0.22
var gravity = 9.8

var feet_on_ground = false
var tp_cooldown = 0
var world
var last_velocity = Vector3(0,0,0)
var tutorial_mode = false

var cam_inti_rot
var view               # features/view/chase_view.gd: the third-person camera
var cam_pitch_add = 0.0
var skeleton
var control_lock_yaw = false
var control_lock_tilt = false
var vt
var landed = false

# =============================================================================
# FLIGHT TUNING - modelled on a 65-75mm Tiny Whoop on Betaflight.
# Everything is relative to the body's mass, so the RigidBody mass (0.22) can
# stay what the rest of the game's collisions were balanced around.
# =============================================================================
@export_group("Whoop: thrust")
## Max static thrust / weight. An indoor 1S whoop on a sagging battery has
## little headroom: 1.5 with the curve below hovers at ~75% throttle, and
## full throttle only gives +0.5 g to arrest a fall (it can still hit the floor).
@export var thrust_to_weight := 1.5
## Shape of throttle -> thrust. 0 = linear, 1 = thrust goes with throttle squared.
@export_range(0.0, 1.0) var thrust_curve_expo := 0.45
## Seconds for the motors to (mostly) reach a higher / lower thrust.
@export var motor_spool_up_time := 0.04
@export var motor_spool_down_time := 0.07
## Fraction of max thrust lost when the power cell is empty (battery sag).
## 0.2 leaves a thrust-to-weight of 1.2 at 0% power: it only just flies.
@export_range(0.0, 1.0) var power_sag_at_empty := 0.2
## "Throttle zero at centre" only: how much of full thrust the lower half of
## the stick gives as a DOWNWARD push. Real props can't do this, so 0. The
## original game behaved like 1.0.
@export_range(0.0, 1.0) var reverse_thrust_fraction := 0.0
## Full range throttle only: put hover at stick centre (a Betaflight
## "throttle mid" curve) instead of a straight 0-100% line.
@export var full_range_centre_is_hover := true

@export_group("Whoop: rates (Betaflight style)")
## Betaflight rates. Max deg/s = 200 * rc_rate / (1 - super_rate).
## Centre sensitivity = 200 * rc_rate * (1 - expo) deg/s per unit stick.
@export var roll_pitch_rc_rate := 1.0
@export var roll_pitch_super_rate := 0.65 # -> 571 deg/s at full stick
@export var roll_pitch_expo := 0.35
@export var yaw_rc_rate := 0.8
@export var yaw_super_rate := 0.45 # -> ~290 deg/s at full stick, gentle near centre
@export var yaw_expo := 0.45
## Stick deadzone (gamepad sticks don't centre perfectly). 0 for a real radio.
@export_range(0.0, 0.3) var stick_deadzone := 0.05
## How quickly the craft reaches the commanded rate (PID loop + motor lag), seconds.
@export var rate_response_time := 0.035
## Rates multiplier at the ends of the "Control sensitivity" slider
## (2.0 = half rates at the far left, double at the far right).
@export var sensitivity_range := 2.0

@export_group("Whoop: angle (self-level) mode")
## The default (indoor whoop in angle mode). Also used in the tutorial and
## (with its own tilt limit) while aiming.
@export var angle_max_tilt_deg := 50.0 # past ~48 deg, 1.5:1 thrust slowly loses height at full throttle
## How hard it levels: deg/s of correction per degree of error.
@export var angle_level_gain := 8.0
@export var angle_max_rate_deg := 500.0

@export_group("Whoop: aerodynamics")
## Quadratic drag per unit mass (1/m). With thrust_to_weight 1.5 this gives a
## level top speed of ~10 m/s; the same drag as the earlier 20 m/s tune.
@export var quadratic_drag := 0.082
## Small linear drag term (1/s) so a slow drift dies away. Ducts are draggy.
@export var linear_drag := 0.25
## Drag multiplier while moving downward. 1.0 = same as level flight
## (terminal fall ~9.4 m/s, felt floaty); 0.25 = terminal ~18 m/s.
@export_range(0.0, 1.0) var fall_drag_scale := 0.25
## Prop wash: wobble (deg/s) and thrust loss when sinking through its own air.
@export var propwash_wobble_deg := 90.0
@export_range(0.0, 0.5) var propwash_thrust_loss := 0.15
## Sink speed along the body's down axis where prop wash starts / is at full strength.
@export var propwash_start_speed := 1.5
@export var propwash_full_speed := 5.0

@export_group("Whoop: contacts")
## Bounciness / grip of the frame against the world. 0 bounce = old dead stop.
@export_range(0.0, 1.0) var bounce := 0.3
@export_range(0.0, 1.0) var friction := 0.8
## Landed with the sticks idle: how fast it settles flat on its ducts
## instead of rolling around (1/s), and the tilt beyond which it is
## treated as tipped over and left alone (degrees).
@export var landed_settle_rate := 12.0
@export var landed_settle_max_tilt_deg := 110.0
## Jolt leaves any overlap under its penetration slop (project default 0.02 m)
## uncorrected. That is a third of this frame's height, so a hard landing
## could leave it sunk 2 cm into the ground (camera at grass level, edges
## caught and stuck tilted). Push out anything deeper than this (m).
@export var ground_depenetration_slop := 0.002

@export_group("Whoop: aim mode")
## Aim mode is a levelled altitude-hold hover for shooting.
@export var aim_max_tilt_deg := 12.0
@export var aim_yaw_rate_deg := 170.0
## How firmly aim mode kills vertical speed (1/s).
@export var aim_climb_damping := 4.0
## How firmly aim mode stops horizontal drift when the strafe stick is centred (1/s).
@export var aim_drift_brake := 3.0

@export_group("Whoop: gun")
## Hold the trigger for automatic fire at this many rounds per second.
@export var gun_rate_of_fire := 6.0
## Damage per round through world.hurt(). 1.2 one-shots a mini UFO (life 1.1);
## the boss scales it per part (pods x2.5, core x2).
@export var bullet_damage := 1.2
## A round costs fire_cost * this (0.5 -> 1.5 power: the same power per damage
## as the old 3-power, 2-damage bullet).
@export var gun_round_cost_scale := 0.5
## Spread cone (half angle) of the first shot, and how it blooms when held.
@export var gun_spread_deg := 0.3
@export var gun_bloom_per_shot_deg := 0.25
@export var gun_bloom_max_deg := 1.8
@export var gun_bloom_recovery_deg := 4.0
## Recoil per round: push back (N s; 0.012 on 0.22 kg = 5 cm/s) and a nose-up flick.
@export var gun_recoil_impulse := 0.012
@export var gun_recoil_kick_deg := 25.0
## Crater dug per round on voxel terrain (m).
@export var gun_dig_radius := 1.2
## Rounds count anything shootable within this radius of their path (m).
@export var gun_hit_radius := 0.25
@export var gun_range := 160.0
## Land-making gun: seconds between blobs and their speed (x shoot_speed).
@export var landgun_interval := 0.35
@export var landgun_speed_scale := 0.4
@export_group("")

# Called when the node enters the scene tree for the first time.
func _ready():
	# The flight controller below drives rotation and drag itself, so the
	# engine's own damping (drone.tscn still says angular_damp = 100) is off.
	# (features/flight/flight_model.gd: shared with every other whoop.)
	Flight.configure_body(self)
	# Render faster than the 60 Hz physics tick without judder: interpolate
	# the drone (and the FPV camera riding on it) between physics steps.
	# Everything else in the world is moved from _process in places, so
	# interpolation stays off for the rest of the tree.
	get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	world = get_parent()
	global_position = world.find_child("spawn").global_position
	skeleton = mesh.find_child("Skeleton3D")
	if get_parent().find_child("is_tutorial"):
		tutorial_mode = true
		# The tutorial teaches the sticks one at a time, so it self-levels.
		inventory = {"crystals":0, "using":"gun", "acro_mode":false}
	if not tutorial_mode:
		vt = world.find_child("VoxelLodTerrain").get_voxel_tool()
		save_index = get_parent().game_index
		save_file = "user://savegame_" + str(save_index) + ".json"
		inventory = load_save(save_file)
		if has_meta("save_reset"):
			_save_reset_notice.call_deferred()
		if "control_sensitivity" in inventory:
			world.control_sensitivity_effector = inventory["control_sensitivity"]
	
	og_camera_angle = camera.rotation_degrees
	cam_inti_rot = camera.rotation
	gun = preload("res://features/combat/gun.gd").new()
	gun.name = "gun"
	add_child(gun)
	gun.setup(self)
	view = preload("res://features/view/chase_view.gd").new()
	add_child(view)
	view.setup(self)




func save_game():
	if not save_file:
		return
	# Crash-safe: write .tmp, keep the previous file as .bak, then rename.
	SaveSlots.write_json_atomic(save_file, inventory)

func _save_reset_notice():
	# Tell the pilot once the HUD exists (it is built after the drone).
	await get_tree().create_timer(4.0).timeout
	var h = get_tree().get_first_node_in_group("ui_hud")
	if h and h.has_method("toast"):
		h.toast("This save is from an older version. You keep your %d crystals; the adventure starts fresh." % int(get_meta("save_reset")), 8.0)
	remove_meta("save_reset")


## Bump when saves from older builds can no longer be loaded as they are.
const SAVE_VERSION := 2

func load_save(save_file):
	# Falls back to the .bak copy if the main file is missing or corrupt.
	var save_data = SaveSlots.read(save_index)
	if save_data == null:
		save_data = {"crystals": 0, "name": "Tiny Drone"}
	# A save from before this version of the game cannot be carried over (the
	# story, tools and finds all changed): it keeps its name and every crystal
	# it had, on the drone and in the vault, and starts again.
	if int(save_data.get("save_version", 0)) < SAVE_VERSION:
		var had_progress = save_data.size() > 4
		var kept = int(float(save_data.get("crystals", 0))) + int(float(save_data.get("bank", 0)))
		save_data = {"crystals": kept, "name": str(save_data.get("name", "Tiny Drone")), "save_version": SAVE_VERSION,
			"training": {"state": "pending", "step": 0}}
		if had_progress:
			set_meta("save_reset", kept)
	save_data["using"] = "gun"
	save_data["claw"] = true   # the grabber claw comes with every drone (old saves too)
	return(save_data)


# --- Stick shaping -----------------------------------------------------------

func apply_deadzone(value):
	return Flight.apply_deadzone(self, value)

# Betaflight "Betaflight rates": stick (-1..1) -> rad/s.
func bf_rate(stick, rc_rate, super_rate, expo):
	return Flight.bf_rate(stick, rc_rate, super_rate, expo)

# The settings slider (-4..4) as a multiplier on rates.
func sensitivity_scale():
	return pow(sensitivity_range, world.control_sensitivity_effector / 4.0)

func is_acro():
	return inventory.get("acro_mode", false)

# --- Throttle ----------------------------------------------------------------

# Throttle -> fraction of max thrust.
func thrust_curve(command):
	return Flight.thrust_curve(self, command)

# The throttle position that hovers on a full power cell.
func hover_throttle():
	return Flight.hover_throttle(self)

# Pilot throttle from the stick, 0..1 (negative only with reverse_thrust_fraction).
func get_throttle_command():
	return Flight.throttle_command(self, _zero_centered())

# Motor speed on the old 0..3.9 scale. Used by drone_sound.gd for the pitch of
# the motor sound and by the power drain.
func get_throttle():
	return Flight.get_throttle(self)

# Both guns live in features/combat/gun.gd (rate of fire, spread, recoil,
# power). These stay as the entry points.
func fire_landgun():
	return gun.fire_land()

func fire_laser():
	return null   # the beam fires itself while fire is held (features/combat/laser_beam.gd)
func fire_normal():
	return gun.fire_round()

# Max thrust in newtons right now. Sags as the power cell runs down.
func get_max_throttle():
	return Flight.get_max_throttle(self)

func _unhandled_input(event):

	if is_paused() or has_meta("ui_hold"):
		return  # ui_hold: a town computer has the controls (features/pc)
	# Weapons: next / previous among the ones owned (D-pad right / left, R / Q,
	# the mouse wheel), or number keys 1-8 for a slot. The list, the HUD and
	# the weapons themselves are in features/combat (weapons.gd, gun.gd).
	if event.is_action_pressed("view_mode"):
		view.toggle()
	if event.is_action_pressed("weapon_next"):
		gun.cycle_weapon(1)
	elif event.is_action_pressed("weapon_prev"):
		gun.cycle_weapon(-1)
	elif event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_8:
		gun.select_slot(event.physical_keycode - KEY_1 + 1)
	
	#if event.is_action("throttle"):
	#	print(event.value)
	# The gun fires from _physics_process (held = automatic); remember a
	# press so a quick tap between ticks still fires.
	if event.is_action_pressed("fire"):
		gun.tap = true
	
	# Sticks. Only the raw axis values are stored here; drone_physics() and
	# drone_aim_mode() decide what they do, so nothing goes stale when aim
	# mode is entered or left.
	if event is InputEventJoypadMotion:
		if event.is_action("throttle"):
			axis_throttle = event.axis_value
		if event.is_action("yaw"):
			axis_yaw = event.axis_value
		if event.is_action("pitch"):
			axis_pitch = event.axis_value
		if event.is_action("roll"):
			axis_roll = event.axis_value

## Crash power-loss multiplier; parts (shield generator, Brawler frame) lower it.
@export var crash_damage_scale := 1.0

## Seconds after (re)spawning during which bumps don't count as crashes: the
## drone drops onto the pad when it spawns, which used to flash the shield.
var spawn_grace := 2.0

## Rivers are deadly: a whoop that goes under is gone (instant kill).
func check_water():
	if dead or tutorial_mode:
		return
	var water = get_tree().get_first_node_in_group("river_water")
	if water == null:
		return
	var y = global_position.y
	# Only the band just under the river surface: hive tunnels deeper down
	# cross this height only inside the shafts, which have holes cut.
	if y < water.WATER_Y - 0.02 and y > water.WATER_Y - 6.0 and not water.in_hole(global_position.x, global_position.z):
		drown("Splash! Your whoop drowned in the river.")


## Gone under: an instant kill (the river, Cocoa Falls in the candy city).
func drown(text: String) -> void:
	if dead or tutorial_mode:
		return
	if world and world.has_method("message"):
		world.message(text)
	power_cell = -1.0
	expload_sound.play()
	expload_effect.emitting = true
	dead_reset_counter = 2
	dead = true

func figure_damage():
	if spawn_grace > 0.0:
		spawn_grace -= get_physics_process_delta_time()
		last_velocity = linear_velocity
		return
	var damge_vector = last_velocity - linear_velocity
	last_velocity = linear_velocity
	if damge_vector.length() > 4:
		print("Smaked! " + str(damge_vector.length()))
		shake = .3
		draw_power(abs(damge_vector.length()) * crash_damage_scale)
		if power_cell > 0:
			shield_sound.play()
		else:
			expload_sound.play()
	#print(power_cell)
	if power_cell < 0:
		print("You are dead!")
		expload_effect.emitting = true
		dead_reset_counter = 2
		dead = true
	if power_cell > max_power_cell:
		power_cell = max_power_cell


func do_shake(delta):
	if shake > 0:
		var randome_angle = Vector3(randf_range(-180,180),randf_range(-180,180),randf_range(-180,180))
		camera.rotation_degrees = lerp(camera.rotation_degrees, randome_angle, .03 * shake)
		shake -= delta
	elif shake < 0:
		shake = 0
	else:
		if not Input.is_action_pressed("aim"):
			camera.rotation_degrees = lerp(camera.rotation_degrees, og_camera_angle, .03)

# Air drag: mostly quadratic (ducts), plus a little linear so drift settles.
# Linear + quadratic drag; level top speed falls out of thrust_to_weight.
func add_wind_push():
	Flight.add_wind_push(self)

func cooldowns(delta):
	if tp_cooldown > 0:
		tp_cooldown -= delta
	
func update_shield():
	# Rain on the shield: the faintest shimmer (the flash is for hits). Rain,
	# fog and a bright shield together hid the picture, so in the rain the
	# shimmer is nearly clear and a hit flashes at half strength.
	var wx = get_tree().get_first_node_in_group("weather")
	var raining = wx != null and wx.get("draining") == true
	if raining and not shield_sound.playing:
		shield.visible = true
		shield_cam.visible = true
		shield.transparency = 0.94
		shield_cam.modulate.a = 0.07
		return
	shield.transparency = 0.5 if raining else 0.0
	shield_cam.modulate.a = 0.45 if raining else 1.0
	if shield_sound.playing:
		shield.visible = true
		shield_cam.visible = true
	else:
		shield.visible = false
		shield_cam.visible = false

# Push the frame back out of whatever it has sunk into (see
# ground_depenetration_slop) and drop the velocity still heading into it.
var _pen_params := PhysicsTestMotionParameters3D.new()
var _pen_result := PhysicsTestMotionResult3D.new()
func resolve_penetration():
	Flight.resolve_penetration(self)

func add_power(power_to_add):
	if power_cell < max_power_cell:
		power_cell += power_to_add
		if power_cell > max_power_cell:
			power_to_add = power_cell - max_power_cell
			power_cell = max_power_cell
		else:
			return
	
	if "extra_power" in inventory:
		var max_extra_power = extra_power_per_upgrade * inventory["extra_power"]
		if extra_power_cell < max_extra_power:
			extra_power_cell += power_to_add
			if extra_power_cell > max_extra_power:
				extra_power_cell = max_extra_power
		else:
			power_cell += power_to_add

func is_paused():
	return(pause_screen.visible)

func draw_power(power_to_draw):
	var power_left_to_draw = power_to_draw
	if extra_power_cell > 0:
		if extra_power_cell >= power_left_to_draw:
			extra_power_cell -= power_left_to_draw
			#print(extra_power_cell)
			return(true)
		else:
			power_left_to_draw -= extra_power_cell
			extra_power_cell = 0
	if power_cell > power_left_to_draw:
		power_cell -= power_left_to_draw
		return(true)
	else:
		power_cell = -1
		return(false)
		

# --- Flight controller -------------------------------------------------------

# Spool the motors towards a thrust target (fraction of get_max_throttle(),
# -1..1), push along the body's up axis and pay for it in power.
func run_motors(delta, target):
	Flight.run_motors(self, delta, target)

# 0..1: how much the props are chewing on their own dirty air. Happens when
# the craft moves "down" along its own thrust axis with the motors working.
func propwash_amount():
	return Flight.propwash_amount(self)

# Rate (acro) commands from the sticks, as body rates in rad/s:
# x = pitch, y = yaw, z = roll.
func pilot_rates():
	return Flight.pilot_rates(self)

# Angle mode: body rates (rad/s) that steer towards the given pitch / roll
# tilt (radians, same sense as rotation.x / rotation.z). Yaw stays a rate.
func level_rates(pitch_angle, roll_angle, yaw_rate):
	return Flight.level_rates(self, pitch_angle, roll_angle, yaw_rate)

# Chase the commanded body rates like a Betaflight rate loop: the craft holds
# whatever attitude it has when the command is zero, and a knock from a wall
# is flown out again within a few frames. With engaged = false the motors are
# idle and the body is left to the physics engine (resting on the ground).
func run_attitude(delta, body_rates, engaged):
	Flight.run_attitude(self, delta, body_rates, engaged)


# Aim mode: a levelled, altitude-holding hover so you can line up a shot.
# Left stick strafes (small tilts), right stick X turns, right stick Y tilts
# the camera / gun.
func drone_aim_mode(delta):
	Flight.aim_step(self, delta)
	camera.rotation = Vector3(cam_inti_rot.x + cam_pitch_add, 0.0, 0.0)

# Something solid just under the frame (terrain, roofs, pads).
func touching_ground():
	return Flight.touching_ground(self)

# Normal of the surface just below the frame (Vector3.UP if nothing is there).
func ground_normal():
	return Flight.ground_normal(self)

func on_ground():
	return Flight.on_ground(self)

func ball_mode(delta):
	vt.mode = VoxelTool.MODE_REMOVE
	vt.grow_sphere(global_position,  linear_velocity.length()/20, delta * clamp(linear_velocity.length(),1,60))
	mass = 1000
	weckingball_skin.visible = true
	if $drone_sound.playing:
		$drone_sound.stop()
	
func drone_physics(delta):
	
	# The laser beam is driven by features/combat/gun.gd (laser_beam.gd).
	if Input.is_action_pressed("aim"):
		#print("Aim mode")
		drone_aim_mode(delta)
		return
	else:
		cam_pitch_add = 0.0
	
	# weckingball mode
	if inventory["using"] == "weckingball" and Input.is_action_pressed("fire"):
		draw_power(delta)
		ball_mode(delta)
		gun.ball_smash(delta)
		# No thrust as a ball, but keep holding attitude so the view stays put.
		motor_thrust = 0.0
		run_attitude(delta, pilot_rates(), true)
		return
	else:
		if weckingball_skin.visible:
			mass = flight_mass
			weckingball_skin.visible = false
			$drone_sound.play()
	
	# Throttle and attitude: features/flight/flight_model.gd (sets `landed`).
	Flight.fly_step(self, delta, _zero_centered())
	if landed:
		add_power(power_gain_at_rest * delta)
		#var max_extra_power = drone.extra_power_per_upgrade * drone.inventory["extra_power"]
	else:
		add_power(power_gain * delta)

	if landed:
		var current_blend = animation_tree.get("parameters/fly/blend_position")
		var new_blend = lerp(current_blend,0.0, delta * 5)
		animation_tree.set("parameters/fly/blend_position", new_blend)
	else:
		var current_blend = animation_tree.get("parameters/fly/blend_position")
		var new_blend = lerp(current_blend,1.0, delta * 5)
		animation_tree.set("parameters/fly/blend_position", new_blend)

func _zero_centered() -> bool:
	#inventory init this really should not be here
	if "throttle_zero_centered" not in inventory:
		inventory["throttle_zero_centered"] = true
	return inventory["throttle_zero_centered"]

func update_user_settings():
	
	if ingenuity_mesh.visible:
		ingenuity_mesh.visible = false
		mesh.visible = true

func update_gun_pos():
	pass
	#var tmp = Quaternion(rotation.x,rotation.x,rotation.x,0)
	#skeleton.set_bone_pose_rotation(skeleton.find_bone("gun"), tmp)

## A tall pillar of light where you died, so you can fly back and pick your
## dropped crystals up again. Cleared when you get there (or die again).
var death_marker: Node3D = null

func _place_death_marker(at: Vector3, amount: int) -> void:
	if is_instance_valid(death_marker):
		death_marker.queue_free()
	var m = Node3D.new()
	m.name = "death_marker"
	var beam = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = 0.35
	cyl.bottom_radius = 0.6
	cyl.height = 220.0
	beam.mesh = cyl
	beam.position = Vector3(0, 110.0, 0)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.75, 0.25, 0.35)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(beam)
	var lamp = OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.8, 0.35)
	lamp.light_energy = 2.0
	lamp.omni_range = 6.0
	m.add_child(lamp)
	world.add_child(m)
	m.global_position = at
	m.set_meta("amount", amount)
	death_marker = m
	if world.has_method("message"):
		world.message("You dropped %d crystals - follow the orange light pillar back to pick them up." % amount)

func _update_death_marker() -> void:
	if is_instance_valid(death_marker) and not dead:
		if global_position.distance_to(death_marker.global_position) < 4.0:
			death_marker.queue_free()
			death_marker = null

## The dropped relay beacon nearest to `p`, or null if there is none within
## BEACON_RESPAWN_RANGE or the home pad is nearer.
const BEACON_RESPAWN_RANGE := 400.0
func nearest_beacon(p: Vector3):
	var placed = inventory.get("relay_beacons_placed") if inventory is Dictionary else null
	if not (placed is Array):
		return null
	var best = null
	var bd = minf(BEACON_RESPAWN_RANGE, p.distance_to(world.spawn.global_position))
	for q in placed:
		if not (q is Array) or q.size() < 3:
			continue
		var at = Vector3(float(q[0]), float(q[1]), float(q[2]))
		var dist = at.distance_to(p)
		if dist < bd:
			bd = dist
			best = at
	return best


func dead_logic(delta):
	if dead_reset_counter < 0:
		if inventory["crystals"] > 0:
			var drop = global_position + Vector3(0, 1, 0)
			# Died in (or just above) a river: drop the crystals well clear of
			# the water so they can be grabbed without drowning again.
			var water = get_tree().get_first_node_in_group("river_water")
			if water and drop.y < water.WATER_Y + 1.8 and drop.y > water.WATER_Y - 8.0 and not water.in_hole(drop.x, drop.z):
				drop.y = water.WATER_Y + 1.8
			world.add_crystal_to_world(inventory["crystals"], drop)
			_place_death_marker(drop, int(inventory["crystals"]))
		var fell_at: Vector3 = global_position
		global_position = world.spawn.global_position
		# A feature may put the pilot back somewhere closer (features/bosses:
		# next to the fight that just shot them down).
		var placed = false
		for rp in get_tree().get_nodes_in_group("respawn_point"):
			var at = rp.respawn_point() if rp.has_method("respawn_point") else null
			if at is Vector3:
				global_position = at
				placed = true
				break
		# Otherwise, anywhere in the world: the nearest relay beacon the pilot
		# has dropped, if it is closer to where they went down than home is.
		# (Owner: "drop a beacon before a fight and have a small death run".)
		if not placed:
			var beacon = nearest_beacon(fell_at)
			if beacon != null:
				global_position = (beacon as Vector3) + Vector3(0, 0.7, 0)
				if world.has_method("message"):
					world.message("Back at your nearest relay beacon." + (" Your crystals are where you fell." if inventory["crystals"] > 0 else ""))
		# Come back level and still (you can die mid-flip in acro)
		rotation = Vector3(0.0, rotation.y, 0.0)
		reset_physics_interpolation()
		spawn_grace = 2.0
		angular_velocity = Vector3.ZERO
		motor_thrust = 0.0
		inventory["crystals"] = 0
		power_cell = max_power_cell
		save_game()
		dead = false
	else:
		dead_reset_counter -= delta
		shield.visible = false
		shield_cam.visible = false
		linear_velocity = Vector3(0,0,0)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _physics_process(delta):
	#print(world.control_sensitivity_effector)
	if dead:
		dead_logic(delta)
		return
	if is_paused():
		return
	if not tutorial_mode:
		cooldowns(delta)
		_update_death_marker()
		check_water()
		figure_damage()
		update_shield()
	
	physics_material_override.bounce = bounce
	physics_material_override.friction = friction
	resolve_penetration()
	do_shake(delta)
	add_wind_push()
	drone_physics(delta)
	update_user_settings()
	update_gun_pos()
	



func _on_feet_area_area_entered(area):
	if area.name == "ground":
		feet_on_ground = true


func _on_feet_area_area_exited(area):
	if area.name == "ground":
		feet_on_ground = false
