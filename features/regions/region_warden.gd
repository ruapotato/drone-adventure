extends Node3D
## A regional hive outpost's mini-guardian: a smaller cousin of the Hive
## Heart (features/hive/hive_heart.gd). It hangs over its nest wrapped in a
## shield that only falls for good when all three of the outpost's nodes are
## dead. Then it fights back with the Heart's telegraphed, dodgeable attacks:
##   volley  a fan of slow spore orbs at where you are (side-step)
##   ring    (below half health) a shock ring at its own height (climb/dive)
## and calls one mini UFO when it is first hurt. Hits knock, never kill.

const Fx = preload("res://features/hive/hive_fx.gd")
const Hitbox = preload("res://features/hive/hive_hitbox.gd")
const RD = preload("res://features/regions/region_data.gd")

const HP := 30.0
const WAKE_RANGE := 45.0
const LEASH_RANGE := 110.0
const ORB_SPEED := 8.0
const ORB_HIT := 0.6
const ORB_KNOCK := 5.0
const RING_SPEED := 10.0
const RING_MAX := 28.0
const RING_HALF_H := 1.2
const RING_HALF_W := 0.9
const RING_KNOCK := 5.5

var outpost = null
var home := Vector3.ZERO
var color := Color(1, 0.4, 0.8)
var hp := HP
var state := "dormant"       # dormant / fight / dying / dead
var shield_up := true
var drone: Node3D = null
var attack := ""
var attack_t := 0.0
var next_attack := 2.0
var dying_t := 0.0
var called_help := false

var core: Node3D
var core_mat: ShaderMaterial
var body: StaticBody3D
var shield: MeshInstance3D
var shield_mat: StandardMaterial3D
var light: OmniLight3D
var ring_mesh: MeshInstance3D
var ring_mat: StandardMaterial3D
var ring_live := false
var ring_r := 0.0
var ring_y := 0.0
var ring_hit := false
var orbs := []
var hum: AudioStreamPlayer3D
var _hurt := 0.0


func setup(o, at: Vector3, c: Color, defeated: bool) -> void:
	outpost = o
	home = at
	color = c
	if defeated:
		state = "dead"
	name = "warden"


func _ready() -> void:
	global_position = home
	core = Node3D.new()
	add_child(core)
	core_mat = Fx.organ_mat(color, 2.6, 1.8)
	core_mat.set_shader_parameter("wobble", 0.2)
	var m = MeshInstance3D.new()
	m.mesh = Fx.sphere(1.5, 20, 10)
	m.material_override = core_mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(m)
	# Spines.
	var kit = SurfaceTool.new()
	kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 10:
		var dir = Vector3(cos(i * 2.4), sin(i * 1.7) * 0.8, sin(i * 2.4)).normalized()
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.02
		cyl.bottom_radius = 0.18
		cyl.height = 1.6
		cyl.radial_segments = 5
		cyl.rings = 1
		kit.append_from(cyl, 0, Transform3D(Fx.basis_up(dir), dir * 1.9))
	var spines = MeshInstance3D.new()
	spines.mesh = kit.commit()
	spines.material_override = Fx.chitin_mat()
	core.add_child(spines)
	body = StaticBody3D.new()
	body.set_script(Hitbox)
	body.name = "warden_core"
	body.target = self
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 1.6
	cs.shape = sh
	body.add_child(cs)
	core.add_child(body)
	shield_mat = Fx.add_mat(Color(color.r, color.g, color.b, 0.2), 1.0).duplicate()
	shield = MeshInstance3D.new()
	shield.mesh = Fx.sphere(2.6, 20, 10)
	shield.material_override = shield_mat
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(shield)
	ring_mat = Fx.add_mat(Color(1.0, 0.6, 0.2, 1.0), 1.0).duplicate()
	ring_mesh = MeshInstance3D.new()
	var tor = TorusMesh.new()
	tor.inner_radius = 0.92
	tor.outer_radius = 1.0
	tor.rings = 48
	tor.ring_segments = 6
	ring_mesh.mesh = tor
	ring_mesh.material_override = ring_mat
	ring_mesh.visible = false
	add_child(ring_mesh)
	light = Fx.light(color, 2.4, 22.0, 140.0)
	add_child(light)
	hum = AudioStreamPlayer3D.new()
	hum.stream = Fx.looping("res://import/Audio/spaceEngineLarge_001.ogg")
	hum.volume_db = -10.0
	hum.pitch_scale = 0.7
	hum.unit_size = 6.0
	hum.max_distance = 70.0
	add_child(hum)
	if state == "dead":
		_dead_look()
	else:
		shield_up = outpost.alive_nodes() > 0
		shield.visible = shield_up


func set_drone(d) -> void:
	drone = d


func set_active(on: bool) -> void:
	visible = on
	set_process(on)
	set_physics_process(on)
	if on and state != "dead":
		if not hum.playing:
			hum.play()
	else:
		hum.stop()


func drop_shield_for_good() -> void:
	if state == "dead":
		return
	shield_up = false
	shield.visible = false
	Fx.sfx(self, "res://import/Audio/forceField_001.ogg", global_position, -4.0, 0.7, 90.0)
	outpost.banner("The warden's shield is down!", "Shoot its core. It fights back: side-step the spore volleys, climb or dive out of the rings.")


func on_hit(amount: float, _from) -> void:
	if state == "dead" or state == "dying":
		return
	if shield_up:
		Fx.sfx(self, "res://import/Audio/forceField_001.ogg", core.global_position, -8.0, 1.6, 60.0)
		shield_mat.albedo_color.a = 0.55
		return
	if state == "dormant":
		_wake()
	hp -= amount
	_hurt = 1.0
	Fx.sfx(self, "res://import/Audio/slime_001.ogg", core.global_position, -2.0, 0.8, 80.0)
	if not called_help:
		called_help = true
		outpost.spawn_defender(core.global_position + Vector3(0, 3, 0))
	if hp <= 0.0:
		state = "dying"
		dying_t = 0.0
		attack = ""
		_clear_orbs()
		ring_live = false
		ring_mesh.visible = false


func _wake() -> void:
	state = "fight"
	next_attack = 1.8


func _dead_look() -> void:
	core_mat.set_shader_parameter("alive", 0.0)
	core.scale = Vector3.ONE * 0.6
	shield.visible = false
	shield_up = false
	light.light_energy = 0.8
	hum.stop()


func reward_positions() -> Array:
	var out = []
	for i in RD.WARDEN_REWARD:
		var a = TAU * i / RD.WARDEN_REWARD
		out.append(home + Vector3(cos(a) * 2.5, -1.0, sin(a) * 2.5))
	return out


func _process(delta: float) -> void:
	var tt = Time.get_ticks_msec() / 1000.0
	core.position = Vector3(0, sin(tt * 0.9) * 0.5, 0)
	core.rotate_y(delta * 0.4)
	if _hurt > 0.0:
		_hurt = maxf(0.0, _hurt - delta * 3.0)
		core_mat.set_shader_parameter("hurt", _hurt)
	shield_mat.albedo_color.a = move_toward(shield_mat.albedo_color.a, 0.2, delta)
	if state == "dying":
		dying_t += delta
		core.scale = Vector3.ONE * (1.0 + sin(dying_t * 30.0) * 0.1 * dying_t)
		if dying_t > 1.8:
			state = "dead"
			Fx.burst(get_parent(), core.global_position, color, 120, 10.0, 2.2)
			Fx.sfx(get_parent(), "res://import/Audio/explosionCrunch_004.ogg", core.global_position, 4.0, 0.5, 160.0)
			_dead_look()
			outpost.on_warden_defeated(self)


func _physics_process(delta: float) -> void:
	_update_orbs(delta)
	_update_ring(delta)
	if drone == null or state == "dead" or state == "dying":
		return
	var dp = drone.global_position
	var d = dp.distance_to(core.global_position)
	if state == "dormant":
		if not shield_up and d < WAKE_RANGE:
			_wake()
		return
	if d > LEASH_RANGE or drone.get("dead"):
		state = "dormant"
		attack = ""
		_clear_orbs()
		return
	if attack == "":
		next_attack -= delta
		if next_attack <= 0.0:
			attack = "ring" if hp < HP * 0.5 and randf() < 0.45 else "volley"
			attack_t = 0.0
		return
	attack_t += delta
	var wind = 1.0 if attack == "volley" else 1.3
	var k = clampf(attack_t / wind, 0.0, 1.0)
	light.light_energy = 2.4 + 6.0 * k * absf(sin(k * 25.0))
	core_mat.set_shader_parameter("energy", 2.6 + 4.0 * k)
	if attack == "ring":
		ring_mesh.visible = true
		ring_y = core.global_position.y
		ring_mesh.global_position = Vector3(global_position.x, ring_y, global_position.z)
		ring_mesh.scale = Vector3(2.4, 2.0, 2.4)
		ring_mat.albedo_color = Color(1.0, 0.6, 0.2, 0.3 + 0.7 * k)
	if attack_t >= wind:
		if attack == "volley":
			_fire_volley(dp)
		else:
			ring_live = true
			ring_hit = false
			ring_r = 2.4
		attack = ""
		next_attack = randf_range(2.0, 3.4)
		light.light_energy = 2.4
		core_mat.set_shader_parameter("energy", 2.6)


func _fire_volley(target: Vector3) -> void:
	var from = core.global_position
	var aim = (target - from).normalized()
	var side = aim.cross(Vector3.UP)
	side = side.normalized() if side.length() > 0.1 else Vector3.RIGHT
	var n = 3 if hp > HP * 0.5 else 5
	Fx.sfx(self, "res://import/Audio/slime_001.ogg", from, 0.0, 0.6, 90.0)
	for i in n:
		var dir = (aim + side * (float(i) - (n - 1) * 0.5) * 0.15).normalized()
		var o = MeshInstance3D.new()
		o.mesh = Fx.sphere(0.3, 10, 5)
		o.material_override = Fx.glow_mat(color, 5.0, true)
		o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(o)
		o.global_position = from + dir * 2.2
		orbs.append({"node": o, "vel": dir * ORB_SPEED, "ttl": 6.0})


func _update_orbs(delta: float) -> void:
	if orbs.is_empty():
		return
	var space = get_world_3d().direct_space_state
	var keep = []
	for o in orbs:
		o.ttl -= delta
		var p0 = o.node.global_position
		var p1 = p0 + o.vel * delta
		var gone = o.ttl <= 0.0
		if not gone and drone and not drone.get("dead"):
			var dp = drone.global_position
			var seg = p1 - p0
			var tt = clampf((dp - p0).dot(seg) / maxf(seg.length_squared(), 1e-6), 0.0, 1.0)
			if (p0 + seg * tt).distance_to(dp) < ORB_HIT:
				_knock(o.vel.normalized(), ORB_KNOCK)
				gone = true
		if not gone:
			var q = PhysicsRayQueryParameters3D.create(p0, p1, 1)
			q.exclude = [body.get_rid()]
			var hit = space.intersect_ray(q)
			if not hit.is_empty() and hit.collider != drone:
				gone = true
		if gone:
			o.node.queue_free()
		else:
			o.node.global_position = p1
			keep.append(o)
	orbs = keep


func _clear_orbs() -> void:
	for o in orbs:
		o.node.queue_free()
	orbs.clear()


func _update_ring(delta: float) -> void:
	if not ring_live:
		return
	ring_r += RING_SPEED * delta
	ring_mesh.visible = true
	ring_mesh.global_position = Vector3(global_position.x, ring_y, global_position.z)
	ring_mesh.scale = Vector3(ring_r, 2.5, ring_r)
	ring_mat.albedo_color = Color(1.0, 0.6, 0.2, clampf(1.2 - ring_r / RING_MAX, 0.0, 1.0))
	if not ring_hit and drone:
		var dp = drone.global_position
		var h = Vector2(dp.x - global_position.x, dp.z - global_position.z)
		if absf(h.length() - ring_r) < RING_HALF_W and absf(dp.y - ring_y) < RING_HALF_H:
			ring_hit = true
			_knock(Vector3(h.x, 0, h.y).normalized(), RING_KNOCK)
	if ring_r > RING_MAX:
		ring_live = false
		ring_mesh.visible = false


func _knock(dir: Vector3, speed: float) -> void:
	if drone == null:
		return
	dir.y = maxf(dir.y, 0.35)
	drone.linear_velocity += dir.normalized() * speed
