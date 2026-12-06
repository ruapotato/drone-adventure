extends AnimatableBody3D
## Plasma mine dropped by the UFO boss. It flies in a straight line to the
## spot you were at when it was launched (it never steers), parks there
## blinking and beeping faster and faster, then pops. Move off the spot, or
## shoot it to set it off early. A blast near the ground digs a crater.

const FLY_SPEED := 9.0
## Blink/beep after parking before it blows (s). The launch wind-up comes first.
const ARM_TIME := 1.0
const MAX_FLIGHT := 5.0
const BLAST_RADIUS := 4.0
## Power drawn at the centre of the blast (half at the edge).
const BLAST_DAMAGE := 8.0
## Knock (m/s) at the centre; always sideways/up, never down.
const BLAST_KNOCK := 5.0
## Touching it in flight sets it off.
const CONTACT_RANGE := 1.0
const CRATER_RADIUS := 2.5
## Never dig the ground out from under the drone itself (it fell into caves).
const CRATER_SAFE_DISTANCE := 4.0

var drone: Node = null
var world: Node = null
var boss: Node = null
var target := Vector3.ZERO

var mode := "fly"
var t := 0.0
var beep_t := 0.0
var mesh: MeshInstance3D
var mat: StandardMaterial3D
var light: OmniLight3D
var beep: AudioStreamPlayer3D
var boom: AudioStreamPlayer3D
var blast_mesh: MeshInstance3D

# world.hurt() -> body.life -= amount. Any hit sets it off.
var life: float:
	get:
		return 1000.0
	set(value):
		if value < 1000.0 and mode != "boom":
			explode()

func _ready():
	name = "boss_mine"
	sync_to_physics = false
	var shape = CollisionShape3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = 0.6
	shape.shape = sphere
	add_child(shape)
	mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.35, 0.05)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.3, 0.0)
	mat.emission_energy_multiplier = 3.0
	var sm = SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.material = mat
	mesh = MeshInstance3D.new()
	mesh.mesh = sm
	add_child(mesh)
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.4, 0.1)
	light.light_energy = 2.0
	light.omni_range = 6.0
	add_child(light)
	beep = AudioStreamPlayer3D.new()
	beep.stream = preload("res://import/Audio/laserSmall_000.ogg")
	# Positional and local: the blink beep is a "this one, here" cue (file
	# measures -18.6 dBFS short-term), the pop -13.6. unit_size 40 used to
	# make every mine full volume anywhere in the fight.
	beep.pitch_scale = 2.0
	beep.unit_size = 6.0
	beep.max_distance = 120.0
	beep.volume_db = -6.0
	beep.max_db = -1.0
	beep.panning_strength = 2.0
	beep.bus = &"SFX"
	add_child(beep)
	boom = AudioStreamPlayer3D.new()
	boom.stream = preload("res://import/Audio/explosionCrunch_002.ogg")
	boom.unit_size = 8.0
	boom.max_distance = 250.0
	boom.volume_db = -4.0
	boom.max_db = 1.0
	boom.panning_strength = 2.0
	boom.bus = &"SFX"
	add_child(boom)
	if drone:
		add_collision_exception_with(drone)
		drone.add_collision_exception_with(self)

func _physics_process(delta):
	t += delta
	if drone == null or not is_instance_valid(drone):
		queue_free()
		return
	match mode:
		"fly":
			var to_target = target - global_position
			var step = FLY_SPEED * delta
			if to_target.length() <= step or t > MAX_FLIGHT:
				global_position = target if to_target.length() <= step else global_position
				mode = "arm"
				t = 0.0
			else:
				# It flies straight, but not through walls: hitting something
				# solid parks it there (against the wall, on your side).
				var nxt = global_position + to_target.normalized() * step
				var wall = _solid_hit(global_position, nxt + to_target.normalized() * 0.6)
				if not wall.is_empty():
					global_position = wall.position + wall.normal * 0.65
					mode = "arm"
					t = 0.0
				else:
					global_position = nxt
			if global_position.distance_to(drone.global_position) < CONTACT_RANGE:
				explode()
				return
			_blink(3.0)
		"arm":
			# Blink and beep faster and faster: get clear.
			var rate = lerp(4.0, 14.0, t / ARM_TIME)
			_blink(rate)
			mesh.scale = Vector3.ONE * (1.0 + 0.5 * t / ARM_TIME)
			if t >= ARM_TIME:
				explode()
		"boom":
			var k = t / 0.45
			blast_mesh.scale = Vector3.ONE * lerp(0.3, 1.0, min(k, 1.0))
			blast_mesh.get_surface_override_material(0).albedo_color.a = max(0.0, 0.6 * (1.0 - k))
			light.light_energy = max(0.0, 12.0 * (1.0 - k))
			if t > 1.5:
				queue_free()

var was_on := false
func _blink(rate):
	# Phase accumulates so the rate can ramp smoothly; beep on each flash.
	beep_t += get_physics_process_delta_time() * rate
	var on = fmod(beep_t, 1.0) < 0.5
	if on and not was_on:
		beep.play()
	was_on = on
	mat.emission_energy_multiplier = 8.0 if on else 1.0
	light.light_energy = 4.0 if on else 0.5

func explode():
	if mode == "boom":
		return
	mode = "boom"
	t = 0.0
	mesh.visible = false
	boom.play()
	# Blast shell (visual only).
	var bm = StandardMaterial3D.new()
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(1.0, 0.5, 0.1, 0.6)
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sm = SphereMesh.new()
	sm.radius = BLAST_RADIUS
	sm.height = BLAST_RADIUS * 2.0
	blast_mesh = MeshInstance3D.new()
	blast_mesh.mesh = sm
	blast_mesh.set_surface_override_material(0, bm)
	add_child(blast_mesh)
	light.omni_range = BLAST_RADIUS * 3.0
	# No more collisions with bullets.
	for c in get_children():
		if c is CollisionShape3D:
			c.set_deferred("disabled", true)
	_hurt_drone()
	_dig()

func _hurt_drone():
	if drone.dead:
		return
	var away = drone.global_position - global_position
	var d = away.length()
	if d > BLAST_RADIUS:
		return
	# Walls, roofs and terrain shield you from the blast.
	if not _solid_hit(global_position, drone.global_position).is_empty():
		return
	var falloff = 1.0 - 0.5 * d / BLAST_RADIUS
	away.y = 0.0
	if away.length() < 0.1:
		away = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	var knock = away.normalized() * BLAST_KNOCK * falloff
	if boss != null and is_instance_valid(boss) and boss.has_method("hurt_drone"):
		boss.hurt_drone(BLAST_DAMAGE * falloff, knock, "mine")
	else:
		drone.draw_power(BLAST_DAMAGE * falloff)
		knock.y = BLAST_KNOCK * falloff * 0.35
		drone.linear_velocity += knock
		drone.shake = max(drone.shake, 0.3)

## First static solid between two points (ignores the drone, the boss and
## moving bodies), or {}.
func _solid_hit(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree():
		return {}
	var space = get_world_3d().direct_space_state
	var ex = [get_rid()]
	if drone and is_instance_valid(drone):
		ex.append(drone.get_rid())
	if boss and is_instance_valid(boss) and "own_rids" in boss:
		ex.append_array(boss.own_rids)
	for i in 6:
		var q = PhysicsRayQueryParameters3D.create(from, to, 1)
		q.exclude = ex
		var hit = space.intersect_ray(q)
		if hit.is_empty():
			return {}
		var c = hit.get("collider")
		if c is RigidBody3D or c is CharacterBody3D or c is AnimatableBody3D:
			ex.append(hit.rid)
			continue
		return hit
	return {}

func _dig():
	# Crater only when the blast actually touches solid ground.
	if drone.tutorial_mode or world == null or not ("dirt_vt" in world) or world.dirt_vt == null:
		return
	if global_position.distance_to(drone.global_position) < CRATER_RADIUS + CRATER_SAFE_DISTANCE:
		return
	var q = PhysicsShapeQueryParameters3D.new()
	var s = SphereShape3D.new()
	s.radius = CRATER_RADIUS
	q.shape = s
	q.transform = Transform3D(Basis(), global_position)
	q.exclude = [get_rid(), drone.get_rid()]
	var hits = get_world_3d().direct_space_state.intersect_shape(q, 8)
	var solid = false
	for h in hits:
		var c = h.get("collider")
		if c == null or c is RigidBody3D or c is AnimatableBody3D or c is CharacterBody3D or c is Area3D:
			continue
		solid = true
		break
	if not solid:
		return
	world.dirt_vt.mode = VoxelTool.MODE_REMOVE
	world.dirt_vt.do_sphere(global_position, CRATER_RADIUS)
