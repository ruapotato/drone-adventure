extends Node3D
## A hive node: a glowing organ set into a cavern wall. The mini UFOs of its
## region come from it. Shoot it to death (world.hurt -> hive_hitbox.gd ->
## on_hit) for a big crystal payout; that region then never spawns minis
## again and the surface nights get calmer (see hive.gd).

const Fx = preload("res://features/hive/hive_fx.gd")
const Hitbox = preload("res://features/hive/hive_hitbox.gd")

const MAX_HP := 12.0          # 10 gun rounds at 1.2
const HUM := "res://import/Audio/spaceEngineLow_001.ogg"
const HIT_SFX := ["res://import/Audio/slime_000.ogg", "res://import/Audio/slime_001.ogg"]
const DIE_SFX := "res://import/Audio/explosionCrunch_004.ogg"

var hive = null
var node_id := ""
var chamber_id := ""
var dir := Vector3.FORWARD     # from the chamber centre towards the wall
var color := Color(1.0, 0.3, 0.8)
var dead := false
var hp := MAX_HP
var refined := false
var _ray_tries := 0
var defender_called := false

var organ: MeshInstance3D
var mat: ShaderMaterial
var light: OmniLight3D
var hum: AudioStreamPlayer3D
var body: StaticBody3D
var _hurt := 0.0


func setup(owner_hive, id: String, chamber: String, d: Vector3, c: Color, destroyed: bool) -> void:
	hive = owner_hive
	node_id = id
	chamber_id = chamber
	dir = d.normalized()
	color = c
	dead = destroyed
	name = id


func _ready() -> void:
	mat = Fx.organ_mat(color, 2.4, 2.0)
	organ = MeshInstance3D.new()
	organ.mesh = Fx.sphere(1.1, 16, 8)
	organ.material_override = mat
	organ.scale = Vector3(1.0, 1.25, 1.0)
	organ.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	organ.visibility_range_end = 140.0
	add_child(organ)
	# Tendrils anchoring it to the wall, and a few small pods around it.
	var kit = SurfaceTool.new()
	kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(node_id)
	for i in 6:
		var a = TAU * i / 6.0 + rng.randf_range(-0.3, 0.3)
		var out = Vector3(cos(a), rng.randf_range(-0.4, 0.6), sin(a)).normalized()
		var length = rng.randf_range(2.2, 3.6)
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.22
		cyl.bottom_radius = 0.06
		cyl.height = length
		cyl.radial_segments = 6
		cyl.rings = 1
		var b = Fx.basis_up(out)
		kit.append_from(cyl, 0, Transform3D(b, out * (0.6 + length * 0.5)))
	for i in 5:
		var a = rng.randf() * TAU
		var p = Vector3(cos(a) * rng.randf_range(1.5, 2.6), rng.randf_range(-1.2, 1.2), sin(a) * rng.randf_range(1.5, 2.6))
		var s = SphereMesh.new()
		s.radius = rng.randf_range(0.25, 0.45)
		s.height = s.radius * 2.4
		s.radial_segments = 8
		s.rings = 4
		kit.append_from(s, 0, Transform3D(Basis(), p))
	var tendrils = MeshInstance3D.new()
	tendrils.mesh = kit.commit()
	tendrils.material_override = Fx.chitin_mat()
	tendrils.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tendrils.visibility_range_end = 120.0
	add_child(tendrils)

	body = StaticBody3D.new()
	body.set_script(Hitbox)
	body.name = "hive_node_body"
	body.target = self
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 1.25
	cs.shape = sh
	body.add_child(cs)
	add_child(body)

	light = Fx.light(color, 2.2, 10.0, 80.0)
	light.position = Vector3(0, 0, 0) - dir * 1.8
	add_child(light)

	hum = AudioStreamPlayer3D.new()
	hum.stream = Fx.looping(HUM)
	hum.volume_db = -10.0
	hum.pitch_scale = 0.55
	hum.unit_size = 5.0
	hum.max_distance = 40.0
	hum.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(hum)
	_apply_state()


## Called by hive.gd while the drone is near: settle against the real wall
## once its collision exists. Returns true when done.
func refine(space: PhysicsDirectSpaceState3D, centre: Vector3, reach: float, exclude: Array) -> bool:
	if refined:
		return true
	var q = PhysicsRayQueryParameters3D.create(centre, centre + dir * reach, 1)
	var ex: Array[RID] = [body.get_rid()]
	for r in exclude:
		ex.append(r)
	q.exclude = ex
	var hit = space.intersect_ray(q)
	if hit.is_empty() or not String(hit.collider.name).begins_with("VoxelLodTerrain"):
		_ray_tries += 1
		if _ray_tries > 30:
			refined = true
		return refined
	global_position = hit.position - dir * 0.9
	# Face out of the wall.
	global_basis = Fx.basis_up(-dir)
	refined = true
	return true


func set_active(on: bool) -> void:
	visible = on
	if dead:
		on = false
	if hum.playing != on:
		if on:
			hum.play()
		else:
			hum.stop()
	set_process(on)


func on_hit(amount: float, _from) -> void:
	if dead:
		return
	hp -= amount
	_hurt = 1.0
	Fx.sfx(self, HIT_SFX[randi() % HIT_SFX.size()], global_position, -4.0, randf_range(0.8, 1.1))
	if hive:
		hive.on_node_hit(self)
	if not defender_called and hp < MAX_HP * 0.5:
		defender_called = true
		if hive:
			hive.spawn_defender(global_position - dir * 3.0)
	if hp <= 0.0:
		die()


func die() -> void:
	dead = true
	Fx.burst(get_parent(), global_position, color, 90, 8.0, 2.0)
	Fx.sfx(get_parent(), DIE_SFX, global_position, 2.0, 0.6, 120.0)
	_apply_state()
	if hive:
		hive.on_node_destroyed(self)


func _apply_state() -> void:
	mat.set_shader_parameter("alive", 0.0 if dead else 1.0)
	light.visible = not dead
	if dead:
		organ.scale = Vector3(0.75, 0.6, 0.75)
		hum.stop()


func _process(delta: float) -> void:
	if _hurt > 0.0:
		_hurt = max(0.0, _hurt - delta * 4.0)
		mat.set_shader_parameter("hurt", _hurt)
		light.light_energy = 2.2 + _hurt * 4.0
