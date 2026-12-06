extends RigidBody3D
## Hot-air balloon (balloon.tscn, spawned by spawner.gd in the sky above
## 200 m). One rigid body: envelope sphere + basket boxes, with a crystal in
## the basket.
##
## It used to be two RigidBody3Ds - the envelope with gravity_scale = -1 and
## the basket nested under it through a HingeJoint3D, all three angular axes
## of the basket locked. Under Jolt that fell apart: the nested basket was
## teleported along with its parent every frame (child rigid bodies follow the
## parent's transform) while the joint pulled it back, so the pair jittered
## and spun, the envelope (-1 g at 70 kg vs +1 g at 65 kg) climbed away
## forever, nothing ever despawned, and the shot "pop" only zeroed the
## envelope's mass, leaving a basket that hung or drifted off.
##
## Now: no joints, no negative gravity. While floating it holds a cruise
## altitude with a soft spring (with a slow bob), drifts with the weather's
## wind (weather.world_wind(), drag towards the moving air) and rights itself
## like a pendulum. world.hurt() still pops it the old way (mass 0.1, envelope
## radius 0.1, envelope mesh hidden - the node must stay "top_balloon"); this
## script notices, plays a pop with shreds, leaves a deflated rag on top, and
## the basket falls. When it hits the ground it crashes: dust and a crunch,
## and the crystals spill out (the basket's own crystal if you didn't grab it,
## plus a few loose ones). The wreck lies there a while, then goes.

const CRUISE_K = 0.5          # 1/s^2: spring back to the cruise altitude
const CRUISE_C = 1.4          # 1/s: vertical damping
const MAX_LIFT_ACCEL = 3.0    # m/s^2
const BOB_AMPLITUDE = 2.5     # m
const BOB_RATE = 0.22         # rad/s
const WIND_COUPLE = 0.35      # 1/s: horizontal drag towards the moving air
const HIGH_WIND = 1.2         # weather's altitude factor up here (~1.2 at 250 m)
const OWN_DRIFT = 0.6         # m/s of its own, so it moves even when calm
const RIGHTING_K = 2.0
const RIGHTING_C = 1.6
const FALL_DAMP = 0.35        # a deflated envelope still drags a little
const POPPED_MASS = 60.0
const DESPAWN_DIST = 700.0
const WRECK_TIME = 25.0
const FALL_TIMEOUT = 40.0
const BASKET_BOTTOM = Vector3(0, -3.75, 0)
const BONUS_CRYSTALS = Vector2i(1, 2)
const BONUS_VALUE = Vector2i(5, 20)   # each loose crystal (balloons respawn: ~15/min if you hunt them)

const SND_POP = preload("res://import/Audio/explosionCrunch_002.ogg")
const SND_CRASH = preload("res://import/Audio/explosionCrunch_000.ogg")
const SHRED_COLORS = [Color(0.85, 0.15, 0.12), Color(0.95, 0.75, 0.15), Color(0.2, 0.35, 0.8), Color(0.95, 0.95, 0.9)]

@onready var envelope_mesh: Node3D = $balloon_mesh
@onready var envelope_shape: CollisionShape3D = $balloon_shape
@onready var basket: Node3D = $basket

var world: Node = null
var drone: Node3D = null
var popped := false
var crashed := false
var cruise_y = null
var t := 0.0
var fall_t := 0.0
var wreck_t := 0.0
var bob_phase := randf() * TAU
var own_drift := Vector3.ZERO
var rag: Node3D = null
var crystals_dropped := 0     # for tests


func _ready():
	add_to_group("balloons")
	world = _find_world()
	if world:
		drone = world.get("drone")
	var a = randf() * TAU
	own_drift = Vector3(cos(a), 0, sin(a)) * OWN_DRIFT
	gravity_scale = 0.0
	linear_damp = 0.0
	angular_damp = 0.6
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -1.8, 0)   # the basket hangs low: pendulum
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	if is_inside_tree():
		cruise_y = global_position.y


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _wind() -> Vector3:
	var wx = get_tree().get_first_node_in_group("weather")
	if wx and wx.has_method("world_wind"):
		return wx.world_wind() * HIGH_WIND
	return Vector3.ZERO


func _physics_process(delta):
	t += delta
	if cruise_y == null:
		cruise_y = global_position.y
	if not popped and (not envelope_mesh.visible or mass < 1.0):
		pop()
	if crashed:
		wreck_t += delta
		if wreck_t > WRECK_TIME or _far():
			_free_all()
		return
	if popped:
		fall_t += delta
		# Landed on something that didn't report a contact (or got stuck).
		if fall_t > FALL_TIMEOUT or (fall_t > 1.5 and linear_velocity.length() < 0.4):
			crash()
			return
		_righting(0.4)
		return
	if _far():
		_free_all()
		return
	var target_y = cruise_y + sin(t * BOB_RATE + bob_phase) * BOB_AMPLITUDE
	var ay = clampf((target_y - global_position.y) * CRUISE_K - linear_velocity.y * CRUISE_C, -MAX_LIFT_ACCEL, MAX_LIFT_ACCEL)
	var air = _wind() + own_drift
	var ah = (air - Vector3(linear_velocity.x, 0, linear_velocity.z)) * WIND_COUPLE
	apply_central_force(Vector3(ah.x, ay, ah.z) * mass)
	_righting(1.0)


## Pendulum-like: torque the up axis back to vertical, damped.
func _righting(k: float):
	var up = global_transform.basis.y
	var axis = up.cross(Vector3.UP)
	var w = angular_velocity
	apply_torque((axis * RIGHTING_K * k - Vector3(w.x, w.y * 0.3, w.z) * RIGHTING_C) * mass * 3.0)


func _far() -> bool:
	return drone != null and is_instance_valid(drone) and global_position.distance_to(drone.global_position) > DESPAWN_DIST


func _free_all():
	var root = get_parent()
	if root != null and root != world and root.get_child_count() == 1:
		root.queue_free()   # the scene's plain Node3D root
	else:
		queue_free()


## Called from _physics_process once world.hurt() has popped the envelope.
## Also callable directly.
func pop():
	if popped:
		return
	popped = true
	envelope_mesh.visible = false
	if envelope_shape.shape is SphereShape3D:
		envelope_shape.shape.radius = 0.1
	mass = POPPED_MASS
	gravity_scale = 1.0
	linear_damp = FALL_DAMP
	angular_velocity += Vector3(randf_range(-1.5, 1.5), randf_range(-3, 3), randf_range(-1.5, 1.5))
	linear_velocity += Vector3(0, 1.5, 0)
	_spawn_rag()
	_burst(global_position, SHRED_COLORS, 60, 6.0, 1.6, 0.12)
	_sound(SND_POP, global_position, 1.6, 4.0)
	print("[balloon] popped at ", global_position)


func _on_body_entered(body):
	if popped and not crashed and body != drone:
		crash()


func crash():
	if crashed:
		return
	crashed = true
	var at = to_global(BASKET_BOTTOM)
	# Spill the crystals.
	var c = _basket_crystal()
	if c != null and not c.collected and c.get("value") != null:
		_drop_crystal(int(c.value), at + Vector3(0, 0.4, 0))
		c.queue_free()
	for i in randi_range(BONUS_CRYSTALS.x, BONUS_CRYSTALS.y):
		_drop_crystal(randi_range(BONUS_VALUE.x, BONUS_VALUE.y), at + Vector3(randf_range(-1.6, 1.6), 0.3, randf_range(-1.6, 1.6)))
	_burst(at, [Color(0.45, 0.36, 0.25), Color(0.35, 0.3, 0.22), Color(0.6, 0.5, 0.35)], 40, 4.0, 1.2, 0.3)
	_sound(SND_CRASH, at, 0.8, 6.0)
	# A static wreck from here on.
	set_deferred("freeze", true)
	print("[balloon] crashed at ", at, " dropped ", crystals_dropped, " crystals")


## The crystal riding in the basket (crystal.gd renames itself to
## "value_crystal_crystal" in _ready), or null once collected / freed.
func _basket_crystal():
	for ch in basket.get_children():
		if ch is Area3D and "collected" in ch:
			return ch
	return null


func _drop_crystal(value: int, at: Vector3):
	if world and world.has_method("add_crystal_to_world"):
		world.add_crystal_to_world(value, at)
		crystals_dropped += 1


func _spawn_rag():
	# The deflated envelope: the same mesh, squashed, draped over the basket.
	rag = envelope_mesh.duplicate()
	rag.name = "rag"
	rag.visible = true
	rag.position = Vector3(0, -2.6, 0)
	rag.scale = Vector3(0.6, 0.18, 0.6)
	add_child(rag)
	var tw = create_tween().set_loops(6)
	tw.tween_property(rag, "scale", Vector3(0.7, 0.12, 0.5), 0.18)
	tw.tween_property(rag, "scale", Vector3(0.5, 0.22, 0.68), 0.18)


func _burst(at: Vector3, colors: Array, amount: int, speed: float, life: float, size: float):
	if world == null:
		return
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = life
	var q = QuadMesh.new()
	q.size = Vector2(size, size * 0.7)
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material = m
	p.mesh = q
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -4.0, 0)
	p.damping_min = 1.0
	p.damping_max = 3.0
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	var g = Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for i in colors.size():
		g.add_point(float(i) / max(1, colors.size() - 1), colors[i])
	p.color_initial_ramp = g
	world.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)


func _sound(stream: AudioStream, at: Vector3, pitch: float, db: float):
	if world == null:
		return
	var s = AudioStreamPlayer3D.new()
	s.stream = stream
	s.pitch_scale = pitch
	s.volume_db = db
	s.max_distance = 400.0
	s.unit_size = 25.0
	world.add_child(s)
	s.global_position = at
	s.play()
	s.finished.connect(s.queue_free)
