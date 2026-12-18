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
	if mode == "stun":
		_stunned(delta, frame)
		return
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


## The shock pulse (features/combat/shock_pulse.gd), anywhere inside its
## sphere: the first burst STUNS a mini (it stops dead in the air, its rings
## go out, blue sparks crackle round it with a buzz, the gun jams) for
## STUN_TIME, longer than the pulse takes to recharge; the second burst
## destroys it, and it drops its crystals like any other kill. The count
## stays: a mini that has shaken off one jolt still goes down to the next.
## (A gun round still downs a mini on its own: life 1.1, a round is 1.2.)
## The Mothership (ufo.gd) is not a mini: the pulse only chips its parts.
const STUN_TIME := 6.0
const SND_STUN = preload("res://import/Audio/forceField_000.ogg")
var stun_time := 0.0
var stuns := 0                # for tests
var shocks := 0               # pulse bursts taken (2 = destroyed)
var _hold := Transform3D()
var _spark: OmniLight3D = null
var _buzz: AudioStreamPlayer3D = null
func shock_hit(from_drone, strength: float) -> void:
	if dead or life <= 0.0:
		return
	stuns += 1
	shocks += 1
	if shocks >= 2:
		life = 0.0                    # _process: the usual kill, crystals and all
		return
	stun_time = STUN_TIME
	set_mode("stun")
	$mini_ufo/AudioStreamPlayer3D.pitch_scale = 0.5
	if _spark == null:
		_spark = OmniLight3D.new()
		_spark.light_color = Color(0.45, 0.8, 1.0)
		_spark.omni_range = 3.5
		_spark.shadow_enabled = false
		body.add_child(_spark)
		# A crackling blue shell round the saucer (visible against open sky,
		# where the light has nothing to fall on).
		var shell = MeshInstance3D.new()
		var sm = SphereMesh.new()
		sm.radius = 0.55
		sm.height = 0.7
		sm.radial_segments = 16
		sm.rings = 8
		shell.mesh = sm
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(0.45, 0.8, 1.0, 0.55)
		shell.material_override = m
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.name = "stun_shell"
		_spark.add_child(shell)
		_buzz = AudioStreamPlayer3D.new()
		_buzz.stream = SND_STUN
		_buzz.bus = &"SFX"
		_buzz.unit_size = 6.0
		_buzz.max_distance = 60.0
		body.add_child(_buzz)
	_buzz.pitch_scale = 0.7
	_buzz.play()
	if pilot != null and is_instance_valid(pilot) and is_instance_valid(pilot.body):
		var frame: RigidBody3D = pilot.body
		frame.linear_velocity = Vector3.ZERO
		frame.angular_velocity = Vector3.ZERO
		frame.freeze = true               # airframe.gd: a frozen frame does not fly
		_hold = frame.global_transform
		pilot.set_stunned(stun_time)


## Stunned: held where the jolt caught it, flickering and buzzing.
func _stunned(delta: float, frame: RigidBody3D) -> void:
	stun_time -= delta
	var t = Time.get_ticks_msec() / 1000.0
	var jitter = Basis.from_euler(Vector3(sin(t * 53.0), sin(t * 41.0), sin(t * 67.0)) * 0.06)
	frame.global_transform = _hold
	body.global_transform = Transform3D(jitter * _hold.basis.orthonormalized(), _hold.origin)
	UfoFx.drive(rings, 0.0, delta)
	if _spark != null:
		var on = randf() < 0.45
		_spark.light_energy = 5.0 if on else 0.4
		var sh = _spark.get_node("stun_shell")
		sh.visible = on or randf() < 0.3
		sh.scale = Vector3.ONE * randf_range(0.9, 1.15)
	if stun_time > 0.0:
		return
	frame.freeze = false
	set_mode("fly")
	$mini_ufo/AudioStreamPlayer3D.pitch_scale = 1.0
	if _spark != null:
		_spark.light_energy = 0.0
		_spark.get_node("stun_shell").visible = false
		_buzz.stop()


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
		if _spark != null:
			_spark.light_energy = 0.0
			_spark.get_node("stun_shell").visible = false
			_buzz.stop()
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
