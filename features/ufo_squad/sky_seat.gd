extends "res://features/dogfight/fighter.gd"
## The player's drone as the UFOs' pilots see it (sky_arena.gd): where it is,
## how it is moving, where its gun points. Nothing about the drone is changed.
## A bolt that lands costs a sliver of power and flashes the shield.

const SkyData = preload("res://features/dogfight/arena_data.gd")

var drone: RigidBody3D = null
var bolts_taken := 0


func setup(p_arena, p_drone: RigidBody3D) -> void:
	arena = p_arena
	drone = p_drone
	is_seat = true
	display = "YOU"
	max_hp = SkyData.SEAT_HP
	hp = max_hp


func pos() -> Vector3:
	return drone.global_position


func aim_vector() -> Vector3:
	return -drone.camera.global_transform.basis.z


func tick(_delta: float) -> void:
	global_position = drone.global_position
	vel = drone.linear_velocity
	# Nobody to hunt while the drone is down, or hidden by the Sugar-Coat Cloak.
	alive = not drone.dead and not bool(drone.get_meta("ufo_cloak", false))


func take_hit(_amount: float, from, _point: Vector3) -> bool:
	if not alive or float(drone.get("spawn_grace")) > 0.0:
		return false
	bolts_taken += 1
	if from != null and is_instance_valid(from):
		from.hits += 1
	drone.draw_power(arena.BOLT_POWER)
	drone.set("shake", 0.12)
	var snd = drone.get("shield_sound")
	if snd != null and not snd.playing and float(drone.power_cell) > 0.0:
		snd.play()
	_tip()
	return false


func _tip() -> void:
	if not (drone.get("inventory") is Dictionary):
		return
	var tips = drone.inventory.get("tips")
	if not (tips is Dictionary):
		tips = {}
		drone.inventory["tips"] = tips
	if tips.has("mini_laser"):
		return
	tips["mini_laser"] = true
	if drone.world != null and drone.world.has_method("message"):
		drone.world.message("UFO lasers only nick your power, but they add up fast. Keep moving, use cover, and shoot them down.")
