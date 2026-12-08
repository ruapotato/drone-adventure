extends Node
## The shock pulse: one press, a burst around the drone. A defensive tool for
## when aiming is not going well: everything within RADIUS m is hit at once.
##
##   * mini UFOs and crows are stunned and knocked back (their own shock_hit);
##   * animals scatter (hear_noise), townsfolk jump;
##   * breakable airsoft things (windows, pots, signs...) take one hit;
##   * anything else damageable takes a little damage (DAMAGE at the drone,
##     falling to nothing at the edge).
##
## Contract for other features: a node in group "shockable" gets
##     shock_hit(drone, strength: float)
## with strength 1 at the drone falling to 0 at RADIUS. A body (or the parent
## of a body) inside the burst that has shock_hit gets the same call without
## needing the group. Nothing is called twice in one burst.
##
## Created and stepped by gun.gd. Owned when "shock_pulse" is in the inventory.

const Bullet = preload("res://bullet.gd")

const KEY := "shock_pulse"
const RADIUS := 8.0
const COOLDOWN := 4.0
const POWER := 14.0
const DAMAGE := 0.5            # a gun round is 1.2
const RING_TIME := 0.45
const SND_ZAP = preload("res://import/Audio/forceField_002.ogg")
const SND_CRACK = preload("res://import/Audio/laserLarge_001.ogg")

var gun
var drone: RigidBody3D
var cooldown := 0.0
var bursts := 0                # for tests
var last_hits := 0
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var flash: OmniLight3D
var ring_t := 0.0
var zap: AudioStreamPlayer
var crack: AudioStreamPlayer
var _shape := SphereShape3D.new()


func setup(g, d) -> void:
	gun = g
	drone = d
	_shape.radius = RADIUS
	var tor = TorusMesh.new()
	tor.inner_radius = 0.96
	tor.outer_radius = 1.0
	tor.rings = 48
	tor.ring_segments = 6
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.albedo_color = Color(0.45, 0.85, 1.0, 0.9)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(0.4, 0.8, 1.0)
	ring_mat.emission_energy_multiplier = 6.0
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring = MeshInstance3D.new()
	ring.mesh = tor
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.top_level = true
	ring.visible = false
	ring.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(ring)
	flash = OmniLight3D.new()
	flash.light_color = Color(0.5, 0.85, 1.0)
	flash.omni_range = RADIUS * 1.5
	flash.light_energy = 0.0
	flash.shadow_enabled = false
	flash.top_level = true
	add_child(flash)
	zap = AudioStreamPlayer.new()
	zap.stream = SND_ZAP
	zap.bus = &"SFX"
	zap.volume_db = -5.0
	add_child(zap)
	crack = AudioStreamPlayer.new()
	crack.stream = SND_CRACK
	crack.bus = &"SFX"
	crack.volume_db = -9.0
	crack.pitch_scale = 1.8
	add_child(crack)


func ready_fraction() -> float:
	return 1.0 - clampf(cooldown / COOLDOWN, 0.0, 1.0)


func status() -> String:
	return "Ready" if cooldown <= 0.0 else "Charging %.1f s" % cooldown


## Called by gun.gd every physics tick; `fire` = selected and the trigger was
## just pulled.
func step(delta: float, fire: bool) -> void:
	cooldown = maxf(cooldown - delta, 0.0)
	if not fire or drone.dead or drone.is_paused() or not (KEY in drone.inventory):
		return
	if cooldown > 0.0 or not gun.has_power(POWER):
		gun._dry()
		return
	burst()


## Fires the burst now (no cooldown / power checks).
func burst() -> void:
	drone.draw_power(POWER)
	cooldown = COOLDOWN
	bursts += 1
	gun.shots_fired += 1
	ring_t = RING_TIME
	ring.visible = true
	zap.pitch_scale = randf_range(1.3, 1.5)
	zap.play()
	crack.play()
	if "shake" in drone:
		drone.shake = maxf(float(drone.shake), 0.15)
	var centre = drone.global_position
	var done := {}
	last_hits = 0
	var world = drone.world

	var q = PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.collision_mask = Bullet.RAY_MASK
	q.collide_with_areas = false
	q.exclude = gun.exclude
	q.transform = Transform3D(Basis.IDENTITY, centre)
	for r in drone.get_world_3d().direct_space_state.intersect_shape(q, 48):
		var body = r.collider
		if body == null or not is_instance_valid(body) or done.has(body.get_instance_id()):
			continue
		done[body.get_instance_id()] = true
		if Bullet.is_terrain(body):
			continue
		var at: Vector3 = body.global_position if body is Node3D else centre
		var strength = _strength(centre, at)
		# Something with its own idea of being shocked (the body or its parent).
		var target = null
		if body.has_method("shock_hit"):
			target = body
		elif body.get_parent() != null and body.get_parent().has_method("shock_hit"):
			target = body.get_parent()
		if target != null:
			if not done.has(target.get_instance_id()) or target == body:
				done[target.get_instance_id()] = true
				target.shock_hit(drone, maxf(strength, 0.05))
				_count(body, at)
			continue
		if "owner_ref" in body:
			var who = body.owner_ref
			if who == null or not is_instance_valid(who) or done.has(who.get_instance_id()):
				continue
			done[who.get_instance_id()] = true
			match str(body.kind):
				"person":
					if who.has_method("shock_hit"):
						who.shock_hit(drone, strength)
					elif who.has_method("startle"):
						who.startle(centre)
				"animal":
					if who.has_method("hear_noise"):
						who.hear_noise(centre)
				"vehicle":
					pass
				_:
					# Responders and the like: one airsoft hit.
					body.airsoft_hit(at, centre, int(r.get("shape", 0)))
					get_tree().call_group("wanted", "on_round_impact", body, at, drone)
			last_hits += 1
			continue
		if body.has_method("airsoft_hit"):
			# Breakables: one hit each.
			body.airsoft_hit(at, centre, int(r.get("shape", 0)))
			get_tree().call_group("wanted", "on_round_impact", body, at, drone)
			last_hits += 1
			continue
		if Bullet.is_target(body) and world != null and world.has_method("hurt"):
			var n = String(body.name)
			if n == "dog" or "crystal" in n or n == "top_balloon":
				continue        # a zap is no reason to upset the dogs
			world.hurt(body, DAMAGE * strength)
			_count(body, at)

	# The group contract.
	for n in get_tree().get_nodes_in_group("shockable"):
		if not is_instance_valid(n) or done.has(n.get_instance_id()) or not n.has_method("shock_hit"):
			continue
		if not (n is Node3D):
			continue
		var d = centre.distance_to(n.global_position)
		if d > RADIUS:
			continue
		done[n.get_instance_id()] = true
		n.shock_hit(drone, 1.0 - d / RADIUS)
		last_hits += 1
	# Wildlife further out hears it (features/animals).
	get_tree().call_group("wildlife", "noise", centre, RADIUS * 3.0)
	get_tree().call_group("achievements", "event", "shock_pulse")
	if last_hits >= 3:
		get_tree().call_group("achievements", "event", "shock_triple")


func _strength(centre: Vector3, at: Vector3) -> float:
	return clampf(1.0 - centre.distance_to(at) / RADIUS, 0.0, 1.0)


func _count(body, at: Vector3) -> void:
	last_hits += 1
	if Bullet.is_target(body):
		gun._on_round_hit(body, at, true, Bullet._is_dead(body))


func _process(delta: float) -> void:
	if ring_t <= 0.0:
		return
	ring_t -= delta
	var k = 1.0 - clampf(ring_t / RING_TIME, 0.0, 1.0)
	var r = lerpf(0.4, RADIUS, 1.0 - (1.0 - k) * (1.0 - k))
	var at: Vector3 = drone.get_global_transform_interpolated().origin
	ring.global_transform = Transform3D(Basis.from_scale(Vector3(r, 0.6 + 1.4 * (1.0 - k), r)), at + Vector3(0, -0.25, 0))
	ring_mat.albedo_color.a = 0.9 * (1.0 - k)
	flash.global_position = at
	flash.light_energy = 5.0 * (1.0 - k)
	if ring_t <= 0.0:
		ring.visible = false
		flash.light_energy = 0.0
