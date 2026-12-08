extends RefCounted
## The whoop flight model: stick axes in, forces and body rates out. One
## source of truth for every whoop in the game: the player's drone (drone.gd
## delegates to these, with the same arithmetic in the same order as before
## the code moved here) and the club pilots' whoops in the dogfight arena
## (features/dogfight/airframe.gd), so an AI pilot flies exactly the craft
## the player flies, through the same four axes.
##
## `c` is the craft: a RigidBody3D carrying the tuning fields documented in
## drone.gd ("Whoop: ..." groups: thrust_to_weight, thrust_curve_expo, rates,
## angle mode, aerodynamics, contacts, aim mode) and this state:
##   axis_throttle / axis_yaw / axis_pitch / axis_roll   raw sticks, -1..1
##   motor_thrust, motors_powered, propwash_time, flight_mass, gravity,
##   landed, feet_on_ground, control_lock_yaw / control_lock_tilt,
##   cam_pitch_add, power_cell, max_power_cell, _pen_params, _pen_result
## and these methods: sensitivity_scale(), is_acro(), draw_power(cost).

## What drone.gd's _ready sets on the body: the flight controller drives
## rotation and drag itself, so the engine's own damping is off.
static func configure_body(c) -> void:
	c.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	c.angular_damp = 0.0
	c.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	c.linear_damp = 0.0
	c.can_sleep = false
	# Small and fast: sweep collisions so hard knocks can't tunnel it into terrain.
	c.continuous_cd = true
	c.flight_mass = c.mass
	c.gravity = ProjectSettings.get_setting("physics/3d/default_gravity") * c.gravity_scale
	c.physics_material_override = PhysicsMaterial.new()


# --- Stick shaping -----------------------------------------------------------

static func apply_deadzone(c, value):
	var amount = abs(value)
	if amount <= c.stick_deadzone:
		return 0.0
	return sign(value) * (amount - c.stick_deadzone) / (1.0 - c.stick_deadzone)

# Betaflight "Betaflight rates": stick (-1..1) -> rad/s.
static func bf_rate(stick, rc_rate, super_rate, expo):
	var amount = abs(stick)
	var command = stick * amount * amount * amount * expo + stick * (1.0 - expo)
	if rc_rate > 2.0:
		rc_rate += 14.54 * (rc_rate - 2.0)
	var rate = 200.0 * rc_rate * command
	if super_rate > 0.0:
		rate /= clamp(1.0 - amount * super_rate, 0.01, 1.0)
	return deg_to_rad(rate)

# --- Throttle ----------------------------------------------------------------

# Throttle -> fraction of max thrust.
static func thrust_curve(c, command):
	var amount = abs(command)
	return sign(command) * amount * (c.thrust_curve_expo * amount + 1.0 - c.thrust_curve_expo)

# The throttle position that hovers on a full power cell.
static func hover_throttle(c):
	var needed = 1.0 / c.thrust_to_weight
	if c.thrust_curve_expo < 0.001:
		return needed
	var linear = 1.0 - c.thrust_curve_expo
	return (-linear + sqrt(linear * linear + 4.0 * c.thrust_curve_expo * needed)) / (2.0 * c.thrust_curve_expo)

# Pilot throttle from the stick, 0..1 (negative only with reverse_thrust_fraction).
# zero_centered: centre = motors off, top = full (the game's default).
static func throttle_command(c, zero_centered: bool):
	if zero_centered:
		# Centre = motors off, top = full. The lower half does nothing unless
		# reverse_thrust_fraction is set.
		var up = -apply_deadzone(c, c.axis_throttle)
		if up < 0.0:
			return(up * c.reverse_thrust_fraction)
		return(up)
	# Full range: bottom = motors off, top = full.
	if c.full_range_centre_is_hover:
		var up = -apply_deadzone(c, c.axis_throttle)
		var hover = hover_throttle(c)
		if up < 0.0:
			return((up + 1.0) * hover)
		return(hover + up * (1.0 - hover))
	return((-c.axis_throttle + 1.0) / 2.0)

# Motor speed on the old 0..3.9 scale.
static func get_throttle(c):
	return(sqrt(abs(c.motor_thrust)) * sign(c.motor_thrust) * c.max_throttle)

# Max thrust in newtons right now. Sags as the power cell runs down.
static func get_max_throttle(c):
	var effect = 1 - clamp(c.power_cell / c.max_power_cell, 0.0, 1.0)
	return(c.flight_mass * c.gravity * c.thrust_to_weight * (1.0 - effect * c.power_sag_at_empty))

# --- Aerodynamics and contacts ---------------------------------------------------

# Air drag: mostly quadratic (ducts), plus a little linear so drift settles.
static func add_wind_push(c):
	var speed = c.linear_velocity.length()
	if speed < 0.001 or c.mass != c.flight_mass: # no drag on the wrecking ball
		return
	var linear = c.linear_drag * c.flight_mass
	var quadratic = c.quadratic_drag * c.flight_mass
	var drag = linear + quadratic * speed
	# Falling gets its own (lower) drag so drops feel like a whoop dropping,
	# not a leaf. Forward/sideways flight and climbing keep the full drag.
	var down = min(c.linear_velocity.y, 0.0)
	var horizontal = c.linear_velocity - Vector3(0, down, 0)
	c.apply_central_force(-horizontal * drag - Vector3(0, down, 0) * drag * c.fall_drag_scale)

# Push the frame back out of whatever it has sunk into (see
# ground_depenetration_slop) and drop the velocity still heading into it.
static func resolve_penetration(c):
	if c.mass != c.flight_mass: # the wrecking ball digs through on purpose
		return
	c._pen_params.from = c.global_transform
	c._pen_params.motion = Vector3.ZERO
	c._pen_params.margin = 0.0005
	if not PhysicsServer3D.body_test_motion(c.get_rid(), c._pen_params, c._pen_result):
		return
	var push = c._pen_result.get_travel()
	if push.length() <= c.ground_depenetration_slop:
		return
	c.global_position += push
	var n = push.normalized()
	var into = c.linear_velocity.dot(n)
	if into < 0.0:
		c.linear_velocity -= n * into

# Something solid just under the frame (terrain, roofs, pads).
static func touching_ground(c):
	if c.feet_on_ground:
		return true
	var space = c.get_world_3d().direct_space_state
	var query = PhysicsRayQueryParameters3D.create(c.global_position, c.global_position + Vector3(0, -0.09, 0))
	query.exclude = [c.get_rid()]
	query.collision_mask = c.collision_mask  # only what the drone can stand on (not gun-only hitboxes)
	return not space.intersect_ray(query).is_empty()

# Normal of the surface just below the frame (Vector3.UP if nothing is there).
static func ground_normal(c):
	var space = c.get_world_3d().direct_space_state
	var query = PhysicsRayQueryParameters3D.create(c.global_position, c.global_position + Vector3(0, -0.12, 0))
	query.exclude = [c.get_rid()]
	var hit = space.intersect_ray(query)
	if hit.is_empty() or hit.normal.y < 0.3:
		return Vector3.UP
	return hit.normal

static func on_ground(c):
	# Slow and with the motors at less than half of hover thrust
	# ...and actually touching something: slow, low-throttle flight in mid-air
	# (e.g. motors cut on an empty battery) used to count as landed and got
	# the fast at-rest recharge.
	if c.linear_velocity.length() < 1 and abs(c.motor_thrust) * c.thrust_to_weight < 0.5 and touching_ground(c):
		return(true)
	return(c.feet_on_ground)

# --- Flight controller -------------------------------------------------------

# Spool the motors towards a thrust target (fraction of get_max_throttle(),
# -1..1), push along the body's up axis and pay for it in power.
static func run_motors(c, delta, target):
	target = clamp(target, -1.0, 1.0)
	var spool_time = c.motor_spool_up_time
	if abs(target) < abs(c.motor_thrust):
		spool_time = c.motor_spool_down_time
	c.motor_thrust = lerp(c.motor_thrust, target, 1.0 - exp(-delta / max(spool_time, 0.001)))
	if abs(c.motor_thrust) < 0.0005:
		c.motor_thrust = 0.0

	var cost = abs(get_throttle(c)) * delta * c.power_cost
	if c.has_meta("claw_hanging") and bool(c.get_meta("claw_hanging")):
		cost = 0.0     # hanging from the grapple (features/combat/claw.gd): the line holds it up
	c.motors_powered = c.power_cell - 1 > cost
	if not c.motors_powered:
		c.motor_thrust = 0.0
		return
	var wash = propwash_amount(c)
	c.apply_central_force(c.global_transform.basis.y * c.motor_thrust * get_max_throttle(c) * (1.0 - c.propwash_thrust_loss * wash))
	c.draw_power(cost)

# 0..1: how much the props are chewing on their own dirty air. Happens when
# the craft moves "down" along its own thrust axis with the motors working.
static func propwash_amount(c):
	var sink = -c.linear_velocity.dot(c.global_transform.basis.y)
	var working = clamp(abs(c.motor_thrust) * c.thrust_to_weight, 0.0, 1.0)
	return smoothstep(c.propwash_start_speed, c.propwash_full_speed, sink) * working

# Rate (acro) commands from the sticks, as body rates in rad/s:
# x = pitch, y = yaw, z = roll.
static func pilot_rates(c):
	var rates = Vector3.ZERO
	if not c.control_lock_yaw:
		rates.y = bf_rate(-apply_deadzone(c, c.axis_yaw), c.yaw_rc_rate, c.yaw_super_rate, c.yaw_expo)
	if not c.control_lock_tilt:
		rates.x = bf_rate(apply_deadzone(c, c.axis_pitch), c.roll_pitch_rc_rate, c.roll_pitch_super_rate, c.roll_pitch_expo)
		rates.z = bf_rate(-apply_deadzone(c, c.axis_roll), c.roll_pitch_rc_rate, c.roll_pitch_super_rate, c.roll_pitch_expo)
	return rates * c.sensitivity_scale()

# Angle mode: body rates (rad/s) that steer towards the given pitch / roll
# tilt (radians, same sense as rotation.x / rotation.z). Yaw stays a rate.
static func level_rates(c, pitch_angle, roll_angle, yaw_rate):
	var b = c.global_transform.basis.orthonormalized()
	# Which way are we heading? Use the nose, or the belly when the nose is
	# pointing nearly straight up or down.
	var forward = -b.z
	forward.y = 0.0
	if forward.length() < 0.2:
		forward = b.y * sign(b.z.y)
		forward.y = 0.0
	if forward.length() < 0.001:
		forward = Vector3.FORWARD
	var wanted = Basis.looking_at(forward.normalized(), Vector3.UP) * Basis.from_euler(Vector3(pitch_angle, 0.0, roll_angle))
	var error = (b.inverse() * wanted).get_rotation_quaternion()
	if error.w < 0.0:
		error = -error
	var rates = Vector3.ZERO
	var axis = Vector3(error.x, error.y, error.z)
	if axis.length() > 0.00001:
		rates = axis.normalized() * 2.0 * acos(clamp(error.w, -1.0, 1.0)) * c.angle_level_gain
		rates.y = 0.0
		rates = rates.limit_length(deg_to_rad(c.angle_max_rate_deg))
	rates.y = yaw_rate
	return rates

# Chase the commanded body rates like a Betaflight rate loop: the craft holds
# whatever attitude it has when the command is zero, and a knock from a wall
# is flown out again within a few frames. With engaged = false the motors are
# idle and the body is left to the physics engine (resting on the ground).
static func run_attitude(c, delta, body_rates, engaged):
	if not engaged:
		var up = c.global_transform.basis.y
		var ground_up = ground_normal(c)
		if touching_ground(c) and up.dot(ground_up) > cos(deg_to_rad(c.landed_settle_max_tilt_deg)):
			# Sitting on its ducts: settle flat (on the surface, so it sits
			# on a slope rather than trying to stand level on it) and stop
			# sliding, so you can sit and charge without rolling around.
			# The last few degrees are left to gravity: driving them from
			# here pivots the frame about its centre of mass and grinds the
			# ducts against the ground, leaving it propped a degree or two off.
			var off = up.cross(ground_up)
			if off.length() > sin(deg_to_rad(4.0)):
				var right_it = off * c.landed_settle_rate
				c.angular_velocity = c.angular_velocity.lerp(right_it, 1.0 - exp(-delta * c.landed_settle_rate))
			var slide = exp(-delta * c.landed_settle_rate * 0.5)
			if Vector2(c.linear_velocity.x, c.linear_velocity.z).length() > 0.05:
				c.linear_velocity.x *= slide
				c.linear_velocity.z *= slide
			return
		# Tipped over on the ground: stop rocking (any stick input flips it
		# back over). In the air: let it tumble.
		c.angular_velocity *= exp(-delta * (8.0 if touching_ground(c) else 3.0))
		return
	var wash = propwash_amount(c)
	if wash > 0.0:
		c.propwash_time += delta
		var wobble = deg_to_rad(c.propwash_wobble_deg) * wash
		body_rates.x += wobble * (sin(c.propwash_time * 46.0) + 0.5 * sin(c.propwash_time * 71.0 + 1.3)) / 1.5
		body_rates.z += wobble * (sin(c.propwash_time * 41.0 + 2.1) + 0.5 * sin(c.propwash_time * 83.0)) / 1.5
	var wanted = c.global_transform.basis.orthonormalized() * body_rates
	c.angular_velocity = c.angular_velocity.lerp(wanted, 1.0 - exp(-delta / max(c.rate_response_time, 0.001)))


# --- The two ways to fly -------------------------------------------------------------

## Normal flight for one physics tick: throttle, then attitude (acro: the
## sticks are rates; angle: the right stick is a tilt and it levels itself).
## Sets c.landed. Returns nothing; the caller does its own book-keeping
## (power at rest, animation) afterwards.
static func fly_step(c, delta, zero_centered: bool) -> void:
	var throttle_cmd = throttle_command(c, zero_centered)
	run_motors(c, delta, thrust_curve(c, throttle_cmd))
	c.landed = on_ground(c)
	# Attitude. Acro: the sticks are rates and the craft stays where you
	# leave it. Angle: the right stick is a tilt and it levels itself.
	var rates = pilot_rates(c)
	var sticks_idle = rates.length() < 0.01 and abs(throttle_cmd) < 0.02
	if not c.is_acro():
		var tilt = deg_to_rad(c.angle_max_tilt_deg)
		var pitch_angle = 0.0
		var roll_angle = 0.0
		if not c.control_lock_tilt:
			pitch_angle = apply_deadzone(c, c.axis_pitch) * tilt
			roll_angle = -apply_deadzone(c, c.axis_roll) * tilt
		sticks_idle = sticks_idle and pitch_angle == 0.0 and roll_angle == 0.0
		rates = level_rates(c, pitch_angle, roll_angle, rates.y)
	# Sitting on the ground with the sticks alone: motors idle, let it rest.
	# Any stick input wakes it up, which also flips it back over if it
	# landed on its back.
	run_attitude(c, delta, rates, c.motors_powered and not (c.landed and sticks_idle))


## Aim mode for one tick: a levelled, altitude-holding hover so you can line
## up a shot. Left stick strafes (small tilts), right stick X turns, right
## stick Y tilts the camera / gun (c.cam_pitch_add; the caller applies it).
static func aim_step(c, delta) -> void:
	# Hold height: thrust that carries the weight at this tilt, plus a push
	# against any climb or sink.
	var up_amount = c.global_transform.basis.y.y
	var thrust_wanted = 0.0
	if up_amount > 0.0:
		var lift = c.flight_mass * (c.gravity - c.linear_velocity.y * c.aim_climb_damping)
		thrust_wanted = clamp(lift / max(up_amount, 0.3) / get_max_throttle(c), 0.0, 1.0)
	run_motors(c, delta, thrust_wanted)

	var tilt = deg_to_rad(c.aim_max_tilt_deg)
	var yaw_rate = -apply_deadzone(c, c.axis_roll) * deg_to_rad(c.aim_yaw_rate_deg) * c.sensitivity_scale()
	var rates = level_rates(c, apply_deadzone(c, c.axis_throttle) * tilt, -apply_deadzone(c, c.axis_yaw) * tilt, yaw_rate)
	run_attitude(c, delta, rates, c.motors_powered)
	# Position hold: with the strafe stick centred, brake drift forward/back
	# and left/right too (it used to hold height only).
	if c.motors_powered:
		var strafe = Vector2(apply_deadzone(c, c.axis_throttle), apply_deadzone(c, c.axis_yaw)).length()
		var hold = 1.0 - clamp(strafe * 4.0, 0.0, 1.0)
		var hv = Vector3(c.linear_velocity.x, 0.0, c.linear_velocity.z)
		c.apply_central_force(-hv * c.flight_mass * c.aim_drift_brake * hold)

	# Camera / gun pitch, relative to the craft.
	c.cam_pitch_add += apply_deadzone(c, c.axis_pitch) * delta * 2.5 * c.sensitivity_scale()
	if c.cam_pitch_add > PI * 2:
		c.cam_pitch_add -= PI * 2
	if -c.cam_pitch_add > PI * 2:
		c.cam_pitch_add += PI * 2


# --- Helpers for anything that flies the model through virtual sticks ----------------

## The throttle position (0..1) that gives `needed` of the maximum thrust
## (the inverse of thrust_curve(); hover_throttle() is this at 1 / thrust_to_weight).
static func throttle_for(c, needed: float) -> float:
	needed = clampf(needed, 0.0, 1.0)
	if c.thrust_curve_expo < 0.001:
		return needed
	var linear = 1.0 - c.thrust_curve_expo
	return (-linear + sqrt(linear * linear + 4.0 * c.thrust_curve_expo * needed)) / (2.0 * c.thrust_curve_expo)


## The raw stick value that reads as `value` (-1..1) after the deadzone.
static func stick_for(c, value: float) -> float:
	var a = clampf(absf(value), 0.0, 1.0)
	if a <= 0.0005:
		return 0.0
	return signf(value) * (c.stick_deadzone + a * (1.0 - c.stick_deadzone))
