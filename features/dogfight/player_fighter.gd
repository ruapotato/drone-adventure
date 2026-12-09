extends "res://features/dogfight/fighter.gd"
## The player's seat in a dogfight: the real drone, flown with the real
## flight model and the real airsoft gun. Only the arena's own hit points are
## at stake; pickups work by nudging the drone's public tuning fields and are
## put back exactly when they run out (and when the player leaves).

var drone: RigidBody3D = null
var base := {}                # the drone fields this seat borrows, as they were
var _down := false


func setup(p_arena, p_drone: RigidBody3D) -> void:
	arena = p_arena
	drone = p_drone
	is_seat = true
	display = "YOU"
	pilot_name = str(drone.inventory.get("name", "You")) if drone.inventory is Dictionary else "You"
	color = Color(1.0, 0.85, 0.35)
	max_hp = Data.SEAT_HP
	hp = max_hp
	for f in ["gun_rate_of_fire", "thrust_to_weight", "quadratic_drag", "unlocked_gun"]:
		base[f] = drone.get(f)
	drone.unlocked_gun = true


func pos() -> Vector3:
	return drone.global_position


func tick(delta: float) -> void:
	tick_common(delta)
	global_position = drone.global_position
	vel = drone.linear_velocity
	if stun > 0.0 and alive:
		# Scrambled: the gun jams and the gyro twitches.
		drone.unlocked_gun = false
		drone.angular_velocity += Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * 14.0 * delta
	elif overheated and alive:
		drone.unlocked_gun = false
	elif not drone.unlocked_gun:
		drone.unlocked_gun = true


## Overheated: the real gun is locked the way a stun jams it, from this very round on.
func _heat_changed() -> void:
	if drone != null and is_instance_valid(drone) and stun <= 0.0:
		drone.unlocked_gun = not overheated


func _fx_changed() -> void:
	if drone == null or not is_instance_valid(drone):
		return
	drone.gun_rate_of_fire = float(base.gun_rate_of_fire) * (2.0 if fx.has("rapid") else 1.0)
	drone.thrust_to_weight = float(base.thrust_to_weight) * (Data.TURBO_THRUST if fx.has("turbo") else 1.0)
	drone.quadratic_drag = float(base.quadratic_drag) * (Data.TURBO_DRAG if fx.has("turbo") else 1.0)


func aim_vector() -> Vector3:
	return -drone.camera.global_transform.basis.z


func set_frozen(on: bool) -> void:
	drone.freeze = on


func _on_hurt(_amount: float, _from, _point: Vector3) -> void:
	drone.shake = maxf(drone.shake, 0.12)


func _on_shield_hit(_point: Vector3) -> void:
	if drone.get("shield_sound") != null:
		drone.shield_sound.play()


func _on_knocked_out() -> void:
	# Motors cut: the drone's own physics is paused and it just tumbles down.
	_down = true
	drone.motor_thrust = 0.0
	drone.set_physics_process(false)
	drone.angular_velocity += Vector3(randf_range(-5, 5), randf_range(-2, 2), randf_range(-5, 5))


func _on_relaunch(at: Vector3, yaw: float) -> void:
	place(at, yaw)


## Still, level and with the motors idle at a point (as fast travel does).
func place(at: Vector3, yaw: float) -> void:
	_down = false
	drone.set_physics_process(true)
	drone.global_position = at
	drone.rotation = Vector3(0.0, yaw, 0.0)
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.last_velocity = Vector3.ZERO
	drone.motor_thrust = 0.0
	drone.spawn_grace = 1.0
	drone.cam_pitch_add = 0.0
	drone.unlocked_gun = true
	drone.reset_physics_interpolation()
	global_position = at


## Everything borrowed goes back (leaving, or the end of a match).
func restore() -> void:
	fx.clear()
	stun = 0.0
	heat = 0.0
	overheated = false
	if drone == null or not is_instance_valid(drone):
		return
	if _down:
		_down = false
		drone.set_physics_process(true)
	for f in base:
		drone.set(f, base[f])
