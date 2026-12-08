extends Node3D
## Mini UFO. It used to home in at 25 m/s and swat you over and over, which
## at whoop speeds (~10 m/s) could not be dodged. Now it stalks you at a
## distance, telegraphs every attack (it stops, glows red and whines), then
## lunges in a straight line it cannot steer. Dodge sideways and it sails past.
## Only one mini attacks at a time; the rest circle and wait their turn.

@onready var body = $mini_ufo
var drone

## Cruise speed while circling you (m/s).
const STALK_SPEED = 7.0
## How far away it circles before it is allowed to attack (m).
const STALK_RANGE = 8.0
## Wind-up before a lunge: long enough to see and react to (s).
const WINDUP_TIME = 0.8
## Lunge speed. The drone tops out near 10 m/s, so it can be outrun briefly
## but not forever - side-step instead (m/s).
const LUNGE_SPEED = 13.0
const LUNGE_TIME = 1.1
## Time spent backing off after a lunge before it can line up again (s).
const RECOVER_TIME = 2.5
## A hit is a controlled knock (m/s added to the drone), not a 10 kg body
## ramming a 0.22 kg one. That used to drive the drone through the ground.
const HIT_KNOCK = 6.0
const HIT_RANGE = 0.7

# One attacker at a time across every mini in the world.
static var attacker: Node = null
# Kill streak across all minis (see _process).
const STREAK_WINDOW = 30.0
static var streak := 0
static var last_kill_time := -100.0
# Breathing room between one mini's attack and the next one's (s).
const ATTACK_GAP = 1.5
static var next_attack_at := 0.0

var dead_counter = 3.0
var dead = false
var life = 1.1

var mode = "stalk"
var mode_time = 0.0
var lunge_dir = Vector3.ZERO
var orbit_angle = randf() * TAU
var orbit_dir = 1.0 if randf() < 0.5 else -1.0
var warn_light: OmniLight3D

func _ready():
	add_to_group("mini_ufos")
	drone = get_drone()
	warn_light = OmniLight3D.new()
	warn_light.light_color = Color(1.0, 0.15, 0.1)
	warn_light.omni_range = 4.0
	warn_light.light_energy = 0.0
	body.add_child(warn_light)
	body.contact_monitor = true
	body.max_contacts_reported = 2
	body.body_entered.connect(_on_body_entered)
	# No physical contact with the drone at all; hits are scripted below.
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
	mode_time = 0.0
	if m != "windup" and m != "lunge" and attacker == self:
		attacker = null
		next_attack_at = Time.get_ticks_msec() / 1000.0 + ATTACK_GAP

func steer(wanted: Vector3, delta: float, response: float):
	body.linear_velocity = body.linear_velocity.lerp(wanted, 1.0 - exp(-delta * response))

func _physics_process(delta):
	if dead or drone == null:
		return
	mode_time += delta
	var to_drone = drone.global_position - body.global_position
	var dist = to_drone.length()

	match mode:
		"stalk":
			# Circle the drone at a distance, a little above it.
			orbit_angle += orbit_dir * delta * 0.6
			var ring = Vector3(cos(orbit_angle), 0.0, sin(orbit_angle)) * STALK_RANGE
			var target = drone.global_position + ring + Vector3(0, 2.0, 0)
			var wanted = (target - body.global_position).limit_length(STALK_SPEED)
			steer(wanted, delta, 2.0)
			if cloaked():
				# features/candy_city cloak: it cannot find the drone. Drift off.
				steer(Vector3(cos(orbit_angle), 0.15, sin(orbit_angle)) * STALK_SPEED * 0.5, delta, 1.0)
				return
			if mode_time > 1.5 and dist < STALK_RANGE * 1.6 and attacker == null \
					and Time.get_ticks_msec() / 1000.0 > next_attack_at:
				attacker = self
				set_mode("windup")
		"windup":
			if cloaked():
				set_mode("recover")   # lost the lock
				return
			# Stop, glow and whine: this is your warning.
			steer(Vector3.ZERO, delta, 6.0)
			warn_light.light_energy = 2.0 + 6.0 * abs(sin(mode_time * 18.0))
			$mini_ufo/AudioStreamPlayer3D.pitch_scale = 1.0 + mode_time
			if mode_time > WINDUP_TIME:
				# Aim where the drone is NOW; the lunge cannot turn.
				lunge_dir = to_drone.normalized()
				set_mode("lunge")
		"lunge":
			warn_light.light_energy = 8.0
			steer(lunge_dir * LUNGE_SPEED, delta, 10.0)
			if dist < HIT_RANGE:
				hit_drone()
				set_mode("recover")
				return
			if mode_time > LUNGE_TIME or to_drone.dot(lunge_dir) < -2.0:
				set_mode("recover")
		"stun":
			# Shock pulse: lights out, tumbling, drifting to a stop.
			warn_light.light_energy = 0.0
			steer(Vector3(0, -0.6, 0), delta, 0.9)
			body.angular_velocity = Vector3(0, 9.0, 3.0) * clampf(1.0 - mode_time / maxf(stun_time, 0.1), 0.0, 1.0)
			$mini_ufo/AudioStreamPlayer3D.pitch_scale = 0.6
			if mode_time > stun_time:
				body.angular_velocity = Vector3.ZERO
				set_mode("recover")
		"recover":
			warn_light.light_energy = lerp(warn_light.light_energy, 0.0, delta * 5.0)
			$mini_ufo/AudioStreamPlayer3D.pitch_scale = 1.0
			var away = -to_drone.normalized() * STALK_SPEED * 0.6
			steer(away, delta, 2.0)
			if mode_time > RECOVER_TIME:
				set_mode("stalk")

## The shock pulse (features/combat/shock_pulse.gd): stunned for 2-4 s,
## knocked away from the drone, and a little damage (a point-blank burst on a
## mini that a round already winged finishes it).
var stun_time := 0.0
var stuns := 0                # for tests
func shock_hit(from_drone, strength: float) -> void:
	if dead:
		return
	stuns += 1
	stun_time = 2.0 + 2.0 * strength
	var away: Vector3 = body.global_position - from_drone.global_position
	away = away.normalized() if away.length() > 0.05 else Vector3.UP
	away.y = maxf(away.y, 0.2)
	body.linear_velocity = away.normalized() * (4.0 + 8.0 * strength)
	life -= 0.7 + 0.8 * strength      # a near burst pops a mini outright
	set_mode("stun")


## features/candy_city: true while the drone's Sugar-Coat Cloak is on.
func cloaked() -> bool:
	return drone != null and bool(drone.get_meta("ufo_cloak", false))

func hit_drone():
	# Knock it away and a little upward - never down into the ground.
	var dir = lunge_dir
	var min_up = 0.7 if drone.has_method("touching_ground") and drone.touching_ground() else 0.35
	dir.y = max(dir.y, min_up)
	drone.linear_velocity += dir.normalized() * HIT_KNOCK  # figure_damage() turns this into power loss

func _on_body_entered(other):
	# Hit (or got hit): back off rather than grinding against you.
	if mode == "lunge" and other == drone:
		set_mode("recover")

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

func _exit_tree():
	if attacker == self:
		attacker = null

func _on_audio_stream_player_3d_finished():
	$mini_ufo/AudioStreamPlayer3D.play()
