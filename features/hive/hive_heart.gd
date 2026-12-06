extends Node3D
## The Hive Heart: the set-piece at the bottom of the hive.
##
## A huge pulsing core hangs in a ribbed cathedral chamber, wrapped in a
## shield while its three guard pods orbit it. Shoot the guards to drop the
## shield for a while, then shoot the core. It fights back with telegraphed,
## dodgeable attacks in the style of mini_ufo.gd / ufo.gd:
##   volley  (all phases)  the core glows and whines for 1 s, then spits a fan
##                         of slow spore orbs at where you ARE - side-step.
##   ring    (below 2/3)   a glowing ring builds on the core's equator for
##                         1.4 s, then a shock ring expands at that height -
##                         climb or drop out of its band.
##   brood   (below 1/3)   it births two mini UFOs (within the mini caps).
## Hits are controlled knocks (never downward into the floor) that
## drone.figure_damage() turns into moderate power loss.
## Beating it pays the rarest crystals and installs the Heart Cell perk.

const Fx = preload("res://features/hive/hive_fx.gd")
const Hitbox = preload("res://features/hive/hive_hitbox.gd")
const MiniUfo = preload("res://mini_ufo.tscn")

const CORE_HP := 48.0           # 40 gun rounds
const GUARD_HP := 6.0           # 5 rounds each
const GUARD_COUNT := 3
const GUARD_ORBIT := 9.0
const SHIELD_DOWN_TIME := 14.0
const GUARD_REGROW_TIME := 2.5
const WAKE_RANGE := 42.0
const LEASH_RANGE := 90.0

const VOLLEY_WINDUP := 1.0
const ORB_SPEED := 9.0
const ORB_HIT_RANGE := 0.6
const ORB_KNOCK := 5.5
const RING_WINDUP := 1.4
const RING_SPEED := 11.0
const RING_MAX := 36.0
const RING_HALF_HEIGHT := 1.3
const RING_HALF_WIDTH := 0.9
const RING_KNOCK := 6.0
const BROOD_WINDUP := 1.2
const ATTACK_GAP_MIN := 2.2
const ATTACK_GAP_MAX := 3.6

const REWARD_COUNT := 6
const REWARD_VALUE := 250        # white crystals, the rarest colour
const PERK := {"id": "heart_cell", "name": "Heart Cell",
	"desc": "+20% battery capacity, +25% recharge when landed"}

const HUM := "res://import/Audio/spaceEngineLarge_001.ogg"
const SHIELD_SFX := "res://import/Audio/forceField_001.ogg"
const FIRE_SFX := "res://import/Audio/slime_001.ogg"
const DIE_SFX := "res://import/Audio/explosionCrunch_004.ogg"

var hive = null
var centre := Vector3.ZERO
var floor_y := 0.0
var core_hp := CORE_HP
var state := "dormant"     # dormant / fight / dying / dead
var phase := 1
var shield_up := true
var shield_timer := 0.0
var regrow_timer := 0.0
var attack := ""           # "" / volley / ring / brood
var attack_t := 0.0
var next_attack := 2.0
var dying_t := 0.0
var drone: Node3D = null

var core: Node3D
var core_mesh: MeshInstance3D
var core_mat: ShaderMaterial
var core_body: StaticBody3D
var shield: MeshInstance3D
var shield_mat: StandardMaterial3D
var core_light: OmniLight3D
var ring_mesh: MeshInstance3D
var ring_mat: StandardMaterial3D
var ring_r := 0.0
var ring_y := 0.0
var ring_live := false
var ring_hit := false
var hum: AudioStreamPlayer3D
var whine: AudioStreamPlayer3D
var guards := []           # {node, mesh, mat, body, hp, angle, alive}
var orbs := []             # {node, vel, ttl}
var guard_angle := 0.0
var _hurt := 0.0


func setup(owner_hive, c: Vector3, fy: float, defeated: bool) -> void:
	hive = owner_hive
	centre = c
	floor_y = fy
	if defeated:
		state = "dead"
	name = "hive_heart"


func _ready() -> void:
	global_position = Vector3(centre.x, floor_y + 13.0, centre.z)
	_build_chamber()
	core = Node3D.new()
	add_child(core)
	core_mat = Fx.organ_mat(Color(1.0, 0.15, 0.45), 2.6, 1.4)
	core_mat.set_shader_parameter("wobble", 0.18)
	core_mesh = MeshInstance3D.new()
	core_mesh.mesh = Fx.sphere(2.8, 24, 12)
	core_mesh.material_override = core_mat
	core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(core_mesh)
	core_body = StaticBody3D.new()
	core_body.set_script(Hitbox)
	core_body.name = "hive_heart_core"
	core_body.target = self
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 2.9
	cs.shape = sh
	core_body.add_child(cs)
	core.add_child(core_body)

	shield_mat = Fx.add_mat(Color(0.5, 0.9, 1.0, 0.18), 1.0).duplicate()
	shield = MeshInstance3D.new()
	shield.mesh = Fx.sphere(3.8, 24, 12)
	shield.material_override = shield_mat
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(shield)

	ring_mat = Fx.add_mat(Color(1.0, 0.35, 0.6, 1.0), 1.0).duplicate()
	ring_mesh = MeshInstance3D.new()
	var tor = TorusMesh.new()
	tor.inner_radius = 0.92
	tor.outer_radius = 1.0
	tor.rings = 64
	tor.ring_segments = 6
	ring_mesh.mesh = tor
	ring_mesh.material_override = ring_mat
	ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_mesh.visible = false
	add_child(ring_mesh)

	core_light = Fx.light(Color(1.0, 0.25, 0.5), 3.0, 34.0, 140.0)
	add_child(core_light)

	hum = AudioStreamPlayer3D.new()
	hum.stream = Fx.looping(HUM)
	hum.volume_db = -6.0
	hum.pitch_scale = 0.45
	hum.unit_size = 10.0
	hum.max_distance = 90.0
	add_child(hum)
	whine = AudioStreamPlayer3D.new()
	whine.stream = Fx.looping("res://import/Sci-Fi Drone.wav")
	whine.volume_db = -14.0
	whine.unit_size = 10.0
	whine.max_distance = 80.0
	add_child(whine)

	for i in GUARD_COUNT:
		guards.append(_make_guard(i))
	if state == "dead":
		_set_dead_look()
	else:
		_set_shield(true)


## Ribs arching over the chamber, floor pods and glow - all one mesh + a few lights.
func _build_chamber() -> void:
	var kit = SurfaceTool.new()
	kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow_kit = SurfaceTool.new()
	glow_kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng = RandomNumberGenerator.new()
	rng.seed = 4242
	var base_y = floor_y - global_position.y
	for i in 10:
		var a = TAU * i / 10.0 + rng.randf_range(-0.1, 0.1)
		var outward = Vector3(cos(a), 0, sin(a))
		# A rib: a chain of tapered segments from the floor, leaning in.
		var p = outward * 24.0 + Vector3(0, base_y, 0)
		var segs = 7
		for s in segs:
			var t = float(s + 1) / segs
			var q = outward * lerp(24.0, 7.0, t * t) + Vector3(0, base_y + t * 30.0, 0)
			var cyl = CylinderMesh.new()
			cyl.bottom_radius = lerp(0.9, 0.35, float(s) / segs)
			cyl.top_radius = lerp(0.9, 0.35, t)
			cyl.height = p.distance_to(q) + 0.2
			cyl.radial_segments = 7
			cyl.rings = 1
			var b = Fx.basis_up(q - p)
			kit.append_from(cyl, 0, Transform3D(b, (p + q) * 0.5))
			if s % 2 == 1:
				var g = SphereMesh.new()
				g.radius = 0.32
				g.height = 0.5
				g.radial_segments = 8
				g.rings = 4
				glow_kit.append_from(g, 0, Transform3D(Basis(), q))
			p = q
		# Floor pods between the ribs.
		var pa = a + PI / 10.0
		var pp = Vector3(cos(pa), 0, sin(pa)) * rng.randf_range(15.0, 20.0) + Vector3(0, base_y + 0.6, 0)
		var pod = SphereMesh.new()
		pod.radius = rng.randf_range(0.8, 1.3)
		pod.height = pod.radius * 2.6
		pod.radial_segments = 10
		pod.rings = 5
		glow_kit.append_from(pod, 0, Transform3D(Basis(), pp))
	var ribs = MeshInstance3D.new()
	ribs.mesh = kit.commit()
	ribs.material_override = Fx.chitin_mat()
	ribs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ribs.visibility_range_end = 160.0
	add_child(ribs)
	var glows = MeshInstance3D.new()
	glows.mesh = glow_kit.commit()
	glows.material_override = Fx.glow_mat(Color(1.0, 0.3, 0.7), 3.0)
	glows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glows.visibility_range_end = 160.0
	add_child(glows)
	for i in 2:
		var a = PI * i + 0.6
		var l = Fx.light(Color(0.9, 0.2, 0.7), 1.6, 22.0, 120.0)
		l.position = Vector3(cos(a) * 16.0, base_y + 3.0, sin(a) * 16.0)
		add_child(l)


func _make_guard(i: int) -> Dictionary:
	var n = Node3D.new()
	add_child(n)
	var m = MeshInstance3D.new()
	m.mesh = Fx.sphere(0.95, 14, 7)
	var mat = Fx.organ_mat(Color(0.3, 1.0, 0.7), 2.4, 3.0)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(m)
	var b = StaticBody3D.new()
	b.set_script(Hitbox)
	b.name = "hive_heart_guard"
	b.target = self
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 1.05
	cs.shape = sh
	b.add_child(cs)
	n.add_child(b)
	return {"node": n, "mesh": m, "mat": mat, "body": b, "hp": GUARD_HP, "alive": true, "angle": TAU * i / GUARD_COUNT, "grow": 1.0, "hurt": 0.0}


# --- Damage --------------------------------------------------------------------

func on_hit(amount: float, from) -> void:
	if state == "dead" or state == "dying":
		return
	if state == "dormant":
		_wake()
	if from == core_body:
		if shield_up:
			Fx.sfx(self, SHIELD_SFX, core.global_position, -8.0, 1.6, 60.0)
			shield_mat.albedo_color.a = 0.5
			return
		core_hp -= amount
		_hurt = 1.0
		Fx.sfx(self, FIRE_SFX, core.global_position, -2.0, 0.6, 80.0)
		var old_phase = phase
		phase = 1 if core_hp > CORE_HP * 0.66 else (2 if core_hp > CORE_HP * 0.33 else 3)
		if phase != old_phase and hive:
			hive.banner("The Heart convulses!", ["", "", "It sends out shock rings - climb or dive out of their band.", "It is birthing minis - finish it!"][phase])
		if core_hp <= 0.0:
			_start_dying()
		return
	for g in guards:
		if g.body == from and g.alive and g.grow >= 1.0:
			g.hp -= amount
			g.hurt = 1.0
			if g.hp <= 0.0:
				g.alive = false
				g.node.visible = false
				g.body.process_mode = Node.PROCESS_MODE_DISABLED
				g.body.get_child(0).disabled = true
				Fx.burst(self, g.node.global_position, Color(0.3, 1.0, 0.7), 50, 6.0)
				Fx.sfx(self, DIE_SFX, g.node.global_position, -4.0, 1.4, 80.0)
				if _guards_alive() == 0:
					_set_shield(false)
					shield_timer = SHIELD_DOWN_TIME
					if hive:
						hive.banner("Shield down!", "Hit the core now - the guards regrow in %d s." % int(SHIELD_DOWN_TIME))
			return


func _guards_alive() -> int:
	var n = 0
	for g in guards:
		if g.alive:
			n += 1
	return n


func _set_shield(on: bool) -> void:
	shield_up = on
	shield.visible = on
	if on:
		Fx.sfx(self, SHIELD_SFX, global_position, -6.0, 1.0, 80.0)


func _wake() -> void:
	if state != "dormant":
		return
	state = "fight"
	next_attack = 2.5
	if hive:
		hive.banner("THE HIVE HEART AWAKENS", "Shoot the green guard pods to drop its shield, then the core.")
		hive.on_heart_state(state)


func _start_dying() -> void:
	state = "dying"
	dying_t = 0.0
	attack = ""
	ring_live = false
	ring_mesh.visible = false
	whine.stop()
	_clear_orbs()


func _finish_dying() -> void:
	state = "dead"
	Fx.burst(self, core.global_position, Color(1.0, 0.4, 0.7), 160, 12.0, 2.6)
	Fx.sfx(self, DIE_SFX, core.global_position, 6.0, 0.4, 200.0)
	_set_dead_look()
	if hive:
		hive.on_heart_defeated(self)


func _set_dead_look() -> void:
	core_mat.set_shader_parameter("alive", 0.0)
	core_mat.set_shader_parameter("hurt", 0.0)
	core.scale = Vector3.ONE * 0.7
	shield.visible = false
	shield_up = false
	core_light.light_color = Color(0.2, 0.9, 0.8)
	core_light.light_energy = 1.4
	hum.stop()
	whine.stop()
	for g in guards:
		g.node.visible = false
		g.body.get_child(0).disabled = true
		g.alive = false


func reward_positions() -> Array:
	var out = []
	for i in REWARD_COUNT:
		var a = TAU * i / REWARD_COUNT
		out.append(Vector3(centre.x + cos(a) * 5.0, floor_y + 1.2, centre.z + sin(a) * 5.0))
	return out


# --- Tick ----------------------------------------------------------------------

func set_drone(d) -> void:
	drone = d


func set_active(on: bool) -> void:
	visible = on
	set_physics_process(on)
	set_process(on)
	if on and state != "dead":
		if not hum.playing:
			hum.play()
	else:
		hum.stop()
		whine.stop()


func _process(delta: float) -> void:
	guard_angle += delta * 0.5
	var t = Time.get_ticks_msec() / 1000.0
	core.position = Vector3(0, sin(t * 0.7) * 0.6, 0)
	if _hurt > 0.0:
		_hurt = max(0.0, _hurt - delta * 3.0)
		core_mat.set_shader_parameter("hurt", _hurt)
	shield_mat.albedo_color.a = move_toward(shield_mat.albedo_color.a, 0.18, delta)
	for g in guards:
		var a = g.angle + guard_angle
		g.node.position = Vector3(cos(a) * GUARD_ORBIT, sin(t * 1.3 + g.angle) * 2.0, sin(a) * GUARD_ORBIT)
		g.node.scale = Vector3.ONE * max(g.grow, 0.05)
		if g.hurt > 0.0:
			g.hurt = max(0.0, g.hurt - delta * 4.0)
			g.mat.set_shader_parameter("hurt", g.hurt)
	if state == "dying":
		dying_t += delta
		core.scale = Vector3.ONE * (1.0 + sin(dying_t * 30.0) * 0.08 * dying_t)
		core_mat.set_shader_parameter("hurt", 0.5 + 0.5 * sin(dying_t * 20.0))
		if int(dying_t * 4.0) != int((dying_t - delta) * 4.0):
			Fx.burst(self, core.global_position + Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2)), Color(1.0, 0.4, 0.7), 20, 5.0)
		if dying_t > 2.2:
			_finish_dying()


func _physics_process(delta: float) -> void:
	_update_orbs(delta)
	if state == "dormant":
		if drone and drone.global_position.distance_to(core.global_position) < WAKE_RANGE:
			_wake()
		return
	if state != "fight":
		return
	var dp = drone.global_position
	if dp.distance_to(core.global_position) > LEASH_RANGE or drone.get("dead"):
		_reset()
		return
	# Shield / guard cycle.
	if not shield_up:
		shield_timer -= delta
		if shield_timer <= 0.0:
			_regrow_guards()
	for g in guards:
		if g.alive and g.grow < 1.0:
			g.grow = min(1.0, g.grow + delta / GUARD_REGROW_TIME)
	# Attacks.
	if attack == "":
		next_attack -= delta
		if next_attack <= 0.0:
			var pool = ["volley"]
			if phase >= 2:
				pool.append("ring")
			if phase >= 3 and get_tree().get_nodes_in_group("mini_ufos").size() < 3:
				pool.append("brood")
			attack = pool[randi() % pool.size()]
			attack_t = 0.0
			whine.pitch_scale = 0.8
			whine.play()
		return
	attack_t += delta
	match attack:
		"volley":
			_telegraph(attack_t / VOLLEY_WINDUP, Color(1.0, 0.3, 0.5))
			if attack_t >= VOLLEY_WINDUP:
				_fire_volley(dp)
				_end_attack()
		"ring":
			_telegraph(attack_t / RING_WINDUP, Color(1.0, 0.6, 0.2))
			ring_mesh.visible = true
			ring_y = core.global_position.y
			var s = 3.4 + 0.3 * sin(attack_t * 30.0)
			ring_mesh.global_position = Vector3(global_position.x, ring_y, global_position.z)
			ring_mesh.scale = Vector3(s, 2.0, s)
			ring_mat.albedo_color = Color(1.0, 0.6, 0.2, 0.3 + 0.7 * attack_t / RING_WINDUP)
			if attack_t >= RING_WINDUP:
				ring_live = true
				ring_hit = false
				ring_r = 3.4
				_end_attack()
		"brood":
			_telegraph(attack_t / BROOD_WINDUP, Color(0.3, 1.0, 0.5))
			if attack_t >= BROOD_WINDUP:
				for i in 2:
					if hive:
						hive.spawn_defender(core.global_position + Vector3(randf_range(-4, 4), 3.5, randf_range(-4, 4)))
				_end_attack()
	_update_ring(delta, dp)


func _telegraph(k: float, c: Color) -> void:
	k = clamp(k, 0.0, 1.0)
	core_light.light_color = Color(1.0, 0.25, 0.5).lerp(c, k)
	core_light.light_energy = 3.0 + 6.0 * k * abs(sin(k * 25.0))
	core_mat.set_shader_parameter("energy", 2.6 + 4.0 * k)
	whine.pitch_scale = 0.8 + k * 1.2


func _end_attack() -> void:
	attack = ""
	next_attack = randf_range(ATTACK_GAP_MIN, ATTACK_GAP_MAX) * (1.0 if phase < 3 else 0.8)
	core_light.light_color = Color(1.0, 0.25, 0.5)
	core_light.light_energy = 3.0
	core_mat.set_shader_parameter("energy", 2.6)
	whine.stop()


func _regrow_guards() -> void:
	for g in guards:
		g.alive = true
		g.hp = GUARD_HP
		g.grow = 0.0
		g.node.visible = true
		g.body.process_mode = Node.PROCESS_MODE_INHERIT
		g.body.get_child(0).disabled = false
	_set_shield(true)


func _reset() -> void:
	# The pilot left (or died): calm down, keep the core's wounds.
	state = "dormant"
	attack = ""
	whine.stop()
	ring_live = false
	ring_mesh.visible = false
	_clear_orbs()
	_regrow_guards()
	for g in guards:
		g.grow = 1.0
	if hive:
		hive.on_heart_state(state)


# --- Volley ------------------------------------------------------------------------

func _fire_volley(target: Vector3) -> void:
	var from = core.global_position
	var aim = (target - from).normalized()
	var n = 3 if phase == 1 else 5
	var side = aim.cross(Vector3.UP)
	if side.length() < 0.1:
		side = Vector3.RIGHT
	side = side.normalized()
	Fx.sfx(self, FIRE_SFX, from, 0.0, 0.5, 90.0)
	for i in n:
		var off = (float(i) - (n - 1) * 0.5) * 0.14
		var d = (aim + side * off).normalized()
		var node = MeshInstance3D.new()
		node.mesh = Fx.sphere(0.32, 10, 5)
		node.material_override = Fx.glow_mat(Color(1.0, 0.35, 0.6), 5.0, true)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		node.global_position = from + d * 3.2
		orbs.append({"node": node, "vel": d * ORB_SPEED, "ttl": 6.0})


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
			# Closest approach of this step's segment to the drone.
			var dp = drone.global_position
			var seg = p1 - p0
			var tt = clamp((dp - p0).dot(seg) / max(seg.length_squared(), 1e-6), 0.0, 1.0)
			if (p0 + seg * tt).distance_to(dp) < ORB_HIT_RANGE:
				_knock(o.vel.normalized(), ORB_KNOCK)
				Fx.burst(self, dp, Color(1.0, 0.35, 0.6), 20, 3.0, 0.8)
				gone = true
		if not gone:
			var q = PhysicsRayQueryParameters3D.create(p0, p1, 1)
			q.exclude = [core_body.get_rid()]
			var hit = space.intersect_ray(q)
			if not hit.is_empty() and hit.collider != drone:
				Fx.burst(self, hit.position, Color(1.0, 0.35, 0.6), 12, 2.0, 0.6)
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


# --- Ring ----------------------------------------------------------------------------

func _update_ring(delta: float, dp: Vector3) -> void:
	if not ring_live:
		return
	ring_r += RING_SPEED * delta
	ring_mesh.visible = true
	ring_mesh.global_position = Vector3(global_position.x, ring_y, global_position.z)
	ring_mesh.scale = Vector3(ring_r, 2.5, ring_r)
	ring_mat.albedo_color = Color(1.0, 0.6, 0.2, clamp(1.2 - ring_r / RING_MAX, 0.0, 1.0))
	if not ring_hit:
		var h = Vector2(dp.x - global_position.x, dp.z - global_position.z)
		if abs(h.length() - ring_r) < RING_HALF_WIDTH and abs(dp.y - ring_y) < RING_HALF_HEIGHT:
			ring_hit = true
			var out = Vector3(h.x, 0, h.y).normalized()
			_knock(out, RING_KNOCK)
	if ring_r > RING_MAX:
		ring_live = false
		ring_mesh.visible = false


func _knock(dir: Vector3, speed: float) -> void:
	if drone == null:
		return
	# Away and a little up - never down into the floor.
	var min_up = 0.7 if drone.has_method("touching_ground") and drone.touching_ground() else 0.35
	dir.y = max(dir.y, min_up)
	drone.linear_velocity += dir.normalized() * speed   # figure_damage() turns this into power loss
	if hive:
		hive.on_drone_hit()


func status() -> Dictionary:
	return {"state": state, "core_hp": max(core_hp, 0.0), "core_max": CORE_HP,
		"shield": shield_up, "guards": _guards_alive(), "phase": phase}
