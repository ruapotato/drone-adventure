extends Node3D
## Mini UFO: a UFO-shaped drone. It flies with the same flight model as the
## player's whoop (features/dogfight/airframe.gd) and is flown by the dogfight
## arena's learned pilot, the general net (features/ufo_squad/: sky_arena.gd
## makes the open world look like an arena to it, ufo_pilot.gd is the pilot).
## So it banks, climbs, strafes, takes cover and shoots the way the arena
## pilots do, and it never rams. (It used to stalk, wind up and smack into the
## drone at speed.)
##
## Its gun is the arena gun turned right down: slow green bolts that each cost
## a sliver of power (the shield flashes). One mini is a nuisance; several,
## shooting from different sides, add up quickly.
##
## This node is the saucer itself: the model, the body the player's rounds and
## the shock pulse hit, the four green thrust rings under it (where a whoop
## has props; they brighten with the throttle), the hum, the kill streak. The
## body is kinematic and rides on the pilot's airframe.

const SkyArena = preload("res://features/ufo_squad/sky_arena.gd")
const UfoFx = preload("res://features/ufo_squad/ufo_fx.gd")

@onready var body = $mini_ufo
var drone

# Kill streak across all minis (see _process).
const STREAK_WINDOW = 30.0
static var streak := 0
static var last_kill_time := -100.0

var dead_counter = 3.0
var dead = false
var life = 1.1

var mode = "fly"               # fly, stun, dead (kept for tests and the raid event)
var arena = null
var pilot = null               # ufo_pilot.gd
var rings: Node3D = null
var warn_light: OmniLight3D
var _shots_seen := 0
var _flash := 0.0

func _ready():
	add_to_group("mini_ufos")
	$mini_ufo.add_to_group("dart_targets")      # features/combat/homing_darts.gd
	drone = get_drone()
	warn_light = OmniLight3D.new()
	warn_light.light_color = Color(0.3, 1.0, 0.4)
	warn_light.omni_range = 4.0
	warn_light.light_energy = 0.0
	body.add_child(warn_light)
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	rings = UfoFx.thrust_rings(0.25, 0.12)
	rings.position = Vector3(0, -0.16, 0)
	body.add_child(rings)
	if drone:
		body.add_collision_exception_with(drone)
		drone.add_collision_exception_with(body)

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

func set_mode(m):
	mode = m


## The pilot and its airframe are made on the first physics frame, once the
## spawner has put this node where it wants it.
func _start() -> void:
	arena = SkyArena.obtain(drone.world if drone.get("world") != null else get_parent(), drone)
	pilot = arena.add_ufo(self, body.global_position)
	var frame: RigidBody3D = pilot.body
	for other in [body, drone]:
		frame.add_collision_exception_with(other)
		other.add_collision_exception_with(frame)


func _physics_process(delta):
	if dead or drone == null:
		return
	if pilot == null:
		_start()
		return
	if not is_instance_valid(pilot) or not is_instance_valid(pilot.body):
		return
	var frame: RigidBody3D = pilot.body
	# The saucer rides the airframe: same place, same tilt.
	body.global_transform = Transform3D(frame.global_transform.basis.orthonormalized(), frame.global_position)
	if mode == "stun" and pilot.stun <= 0.0:
		set_mode("fly")
		$mini_ufo/AudioStreamPlayer3D.pitch_scale = 1.0
	# Thrust rings and hum follow the throttle; a flash each time it fires.
	var thrust = clampf(float(frame.motor_thrust), 0.0, 1.0) if mode != "stun" else 0.0
	UfoFx.drive(rings, thrust, delta)
	if mode != "stun":
		$mini_ufo/AudioStreamPlayer3D.pitch_scale = lerpf($mini_ufo/AudioStreamPlayer3D.pitch_scale, 0.85 + 0.5 * thrust, delta * 6.0)
	if int(pilot.shots) != _shots_seen:
		_shots_seen = int(pilot.shots)
		_flash = 1.0
	_flash = maxf(_flash - delta * 5.0, 0.0)
	warn_light.light_energy = 6.0 * _flash


## The shock pulse (features/combat/shock_pulse.gd) destroys a mini anywhere
## inside its sphere (owner: "the shock pulse still doesn't destroy UFOs and it
## should"). It is knocked away from the drone as it pops.
var stun_time := 0.0
var stuns := 0                # for tests
func shock_hit(from_drone, strength: float) -> void:
	if dead:
		return
	stuns += 1
	stun_time = 2.0 + 2.0 * strength
	life = 0.0                        # the pulse fries a mini outright, anywhere inside the sphere
	set_mode("stun")
	$mini_ufo/AudioStreamPlayer3D.pitch_scale = 0.6
	if pilot != null and is_instance_valid(pilot) and is_instance_valid(pilot.body):
		var away: Vector3 = body.global_position - from_drone.global_position
		away = away.normalized() if away.length() > 0.05 else Vector3.UP
		away.y = maxf(away.y, 0.2)
		pilot.body.linear_velocity = away.normalized() * (4.0 + 8.0 * strength)
		pilot.set_stunned(stun_time)


## features/candy_city: true while the drone's Sugar-Coat Cloak is on.
func cloaked() -> bool:
	return drone != null and bool(drone.get_meta("ufo_cloak", false))

func _process(delta):
	if dead:
		if dead_counter > 0:
			dead_counter -= delta
		else:
			queue_free()
		return
	if life <= 0:
		print("mini down")
		set_mode("dead")
		warn_light.light_energy = 0.0
		rings.visible = false
		_retire()
		# Kill streak: 1st kill 1 crystal, 2nd 2, ... (max 10) if each comes
		# within 30 s of the last; plus a rare 5 or 10 bonus drop.
		var now = Time.get_ticks_msec() / 1000.0
		streak = streak + 1 if now - last_kill_time < STREAK_WINDOW else 1
		last_kill_time = now
		var value = mini(streak, 10)
		var roll = randf()
		if roll < 0.05:
			value += 10
		elif roll < 0.15:
			value += 5
		drone.world.add_crystal_to_world(value, body.global_position)
		if streak >= 2 and drone.world.has_method("message"):
			drone.world.message("UFO streak x%d!" % streak)
		$mini_ufo/expload.play()
		$mini_ufo/ufo2.visible = false
		$mini_ufo/expload_effect.emitting = true
		dead = true

func _retire() -> void:
	if pilot != null and arena != null and is_instance_valid(arena):
		arena.remove_ufo(pilot)
	pilot = null


func _exit_tree():
	_retire()

func _on_audio_stream_player_3d_finished():
	$mini_ufo/AudioStreamPlayer3D.play()
