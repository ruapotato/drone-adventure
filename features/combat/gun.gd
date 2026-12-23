extends Node
## The drone's gun: rate of fire, spread, recoil, muzzle flash, power cost and
## hit marker. Rounds are bullet.tscn (ray-stepped, see bullet.gd).
##
## Tuning lives on the drone (drone.gd, "Whoop: gun" group) so perks can scale
## public fields: shoot_speed (muzzle speed) and fire_cost (power per trigger
## pull; a gun round costs fire_cost * gun_round_cost_scale).

const HitMarker = preload("res://features/combat/hit_marker.gd")
const LaserBeam = preload("res://features/combat/laser_beam.gd")
const Bullet = preload("res://bullet.gd")
const Weapons = preload("res://features/combat/weapons.gd")
const WeaponHud = preload("res://features/combat/weapon_hud.gd")
const Claw = preload("res://features/combat/claw.gd")
const Paintball = preload("res://features/combat/paintball.gd")
const ShockPulse = preload("res://features/combat/shock_pulse.gd")
const HomingDarts = preload("res://features/combat/homing_darts.gd")
const SND_SHOT = [preload("res://import/Audio/laserSmall_000.ogg"), preload("res://import/Audio/laserSmall_002.ogg"), preload("res://import/Audio/laserSmall_004.ogg")]
const SND_LAND = preload("res://import/Audio/laserLarge_003.ogg")
const SND_DRY = preload("res://import/Audio/computerNoise_000.ogg")

var drone: RigidBody3D
var camera: Camera3D
var cooldown := 0.0
var bloom := 0.0 # extra spread in degrees from sustained fire
var since_shot := 10.0
var tap := false # a press that arrived between physics ticks
var exclude: Array[RID] = []
var flash_light: OmniLight3D
var flash_mesh: MeshInstance3D
var flash_t := 0.0
var shot_player: AudioStreamPlayer
var dry_cooldown := 0.0
var hit_marker
var shots_fired := 0
var hits := 0
var beam               # features/combat/laser_beam.gd
var ball_t := 0.0
var claw               # features/combat/claw.gd (always owned)
var paint              # features/combat/paintball.gd
var shock              # features/combat/shock_pulse.gd
var darts              # features/combat/homing_darts.gd
var hud                # features/combat/weapon_hud.gd

## Where the tracer appears to come from, in camera space (just under the lens).
const MUZZLE := Vector3(0.0, -0.03, -0.06)

func setup(d):
	drone = d
	camera = d.camera
	_collect_exclude(drone)
	exclude.push_front(drone.get_rid())

	flash_light = OmniLight3D.new()
	flash_light.light_color = Color(1.0, 0.7, 0.35)
	flash_light.omni_range = 2.5
	flash_light.light_energy = 0.0
	flash_light.shadow_enabled = false
	flash_light.position = MUZZLE + Vector3(0, 0, -0.05)
	camera.add_child(flash_light)

	var q = QuadMesh.new()
	q.size = Vector2(0.045, 0.045)
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = _flash_texture()
	m.albedo_color = Color(1.0, 0.8, 0.45)
	m.no_depth_test = true
	q.material = m
	flash_mesh = MeshInstance3D.new()
	flash_mesh.mesh = q
	flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash_mesh.position = Vector3(0.0, -0.05, -0.16)
	flash_mesh.visible = false
	camera.add_child(flash_mesh)

	shot_player = AudioStreamPlayer.new()
	shot_player.volume_db = -9.0
	shot_player.bus = &"SFX"
	shot_player.max_polyphony = 4
	add_child(shot_player)

	hit_marker = HitMarker.new()
	add_child(hit_marker)
	hit_marker.drone = drone

	beam = LaserBeam.new()
	beam.name = "laser_beam"
	add_child(beam)
	beam.setup(self, drone)
	claw = _add_weapon(Claw, "claw")
	paint = _add_weapon(Paintball, "paintball")
	shock = _add_weapon(ShockPulse, "shock_pulse")
	darts = _add_weapon(HomingDarts, "homing_darts")
	hud = WeaponHud.new()
	hud.name = "weapon_hud"
	hud.setup(self, drone)
	add_child(hud)


func _add_weapon(script, node_name: String):
	var w = script.new()
	w.name = node_name
	add_child(w)
	w.setup(self, drone)
	return w


# --- Selecting and granting weapons -------------------------------------------------

## Next (+1) / previous (-1) owned weapon. Shows the HUD list.
func cycle_weapon(step: int) -> String:
	var before = Weapons.current(drone)
	var id = Weapons.cycle(drone, step)
	if id != before:
		_switch_click()
	return id


## Number key n (1-8): that slot of Weapons.ORDER, if owned.
func select_slot(n: int) -> bool:
	var before = Weapons.current(drone)
	var ok = Weapons.select_slot(drone, n)
	if ok and Weapons.current(drone) != before:
		_switch_click()
	return ok


## The one way to hand the player a weapon or weapon upgrade at run time (a
## shop, a boss reward, a story step): `key` is its inventory key ("claw",
## "paintball", "shock_pulse", "homing_darts", "laser_gun", "land_making_gun",
## "weckingball", or the claw upgrade "antigrav_grapple"). It is usable at
## once: with `select` it becomes the weapon in use, and the HUD shows the
## list with its one-line description. Returns true if it was new. Saves.
func grant_weapon(key: String, select := true) -> bool:
	var was_new = not (key in drone.inventory)
	if was_new:
		drone.inventory[key] = true
	if key in Weapons.ORDER:
		if select:
			Weapons.select(drone, key)
		else:
			drone.set_meta("weapon_switched", Time.get_ticks_msec())
	elif key == Claw.UPGRADE:
		if select:
			Weapons.select(drone, "claw")
		if was_new:
			toast("Anti-Grav Grapple fitted: the claw now lifts up to %d kg in a bubble." % int(Claw.ANTIGRAV_LIMIT))
	if was_new:
		_switch_click()
		if drone.has_method("save_game"):
			drone.save_game()
	return was_new


func _switch_click() -> void:
	shot_player.stream = SND_DRY
	shot_player.pitch_scale = 3.0
	shot_player.play()


## A short message on the HUD (the unified HUD's toast, else the old message line).
func toast(text: String, seconds := 3.5) -> void:
	var ui = get_tree().get_first_node_in_group("ui_hud") if is_inside_tree() else null
	if ui and ui.visible and ui.has_method("toast"):
		ui.toast(text, seconds)
	elif drone.world and drone.world.has_method("message"):
		drone.world.message(text)

func _collect_exclude(n: Node):
	for c in n.get_children():
		if c is CollisionObject3D:
			exclude.append(c.get_rid())
		_collect_exclude(c)

static func _flash_texture() -> Texture2D:
	var img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var v = Vector2(x - 31.5, y - 31.5) / 32.0
			var r = v.length()
			var ang = atan2(v.y, v.x)
			var star = pow(abs(cos(ang * 2.0)), 12.0) * 0.6 + pow(abs(cos(ang * 2.0 + PI / 4.0)), 20.0) * 0.3
			var a = clamp(1.0 - r / (0.35 + star * 0.65), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)

func round_cost() -> float:
	return drone.fire_cost * drone.gun_round_cost_scale

func has_power(cost: float) -> bool:
	return drone.power_cell + drone.extra_power_cell > cost + 1.0

func _physics_process(delta):
	cooldown = max(cooldown - delta, 0.0)
	dry_cooldown = max(dry_cooldown - delta, 0.0)
	since_shot += delta
	# Spread only recovers once you ease off the trigger.
	if since_shot > 0.25:
		bloom = max(bloom - drone.gun_bloom_recovery_deg * delta, 0.0)
	if flash_t > 0.0:
		flash_t -= delta
		var k = clamp(flash_t / 0.05, 0.0, 1.0)
		flash_light.light_energy = 3.0 * k
		flash_mesh.visible = k > 0.0
		flash_mesh.scale = Vector3.ONE * (0.7 + 0.6 * k)
	else:
		flash_light.light_energy = 0.0
		flash_mesh.visible = false

	var using = drone.inventory.get("using", "gun") if drone.inventory else "gun"
	hit_marker.crosshair = bool(Weapons.INFO.get(using, Weapons.INFO["gun"])[3]) and not drone.dead and not drone.is_paused()
	var pressed = tap or Input.is_action_pressed("fire")
	var was_tap = tap
	tap = false
	var just = was_tap or Input.is_action_just_pressed("fire")
	beam.step(delta, using == "laser_gun" and pressed)
	claw.step(delta, using == "claw", just, pressed)
	paint.step(delta, using == "paintball" and pressed)
	shock.step(delta, using == "shock_pulse" and just)
	darts.step(delta, using == "homing_darts", false, pressed)
	if not pressed or drone.dead or drone.is_paused() or cooldown > 0.001:
		return
	match drone.inventory.get("using", "gun"):
		"gun":
			fire_round()
		"land_making_gun":
			# Semi-auto: one blob per press.
			if was_tap or Input.is_action_just_pressed("fire"):
				fire_land()

## A normal gun round. Returns the round (or null if it couldn't fire).
func fire_round():
	if not drone.unlocked_gun:
		return null
	var cost = round_cost()
	if not has_power(cost):
		_dry()
		return null
	drone.draw_power(cost)
	cooldown = 1.0 / max(drone.gun_rate_of_fire, 0.1)

	var basis = camera.global_transform.basis.orthonormalized()
	var dir = -basis.z
	# Spread: a random direction inside a cone that blooms with sustained fire.
	var cone = deg_to_rad(drone.gun_spread_deg + bloom)
	var a = randf() * TAU
	var r = cone * sqrt(randf())
	dir = (dir + basis.x * cos(a) * tan(r) + basis.y * sin(a) * tan(r)).normalized()
	bloom = min(bloom + drone.gun_bloom_per_shot_deg, drone.gun_bloom_max_deg)
	since_shot = 0.0

	# Inherit the drone's speed along the shot so rounds never lag behind
	# when you fly forward, without skewing them off the crosshair.
	var speed = drone.shoot_speed + max(drone.linear_velocity.dot(dir), 0.0)
	var b = _spawn(dir * speed, false, basis)
	b.damage = drone.bullet_damage
	b.dig_radius = drone.gun_dig_radius
	b.hit_radius = drone.gun_hit_radius
	b.max_range = drone.gun_range

	_kick(dir)
	_flash()
	shot_player.stream = SND_SHOT.pick_random()
	shot_player.pitch_scale = randf_range(1.25, 1.45)
	shot_player.play()
	return b

## Land-making gun: a lobbed blob that adds terrain where it lands.
func fire_land():
	if not "land_making_gun" in drone.inventory:
		return null
	if not has_power(drone.fire_cost):
		_dry()
		return null
	drone.draw_power(drone.fire_cost)
	cooldown = drone.landgun_interval
	var basis = camera.global_transform.basis.orthonormalized()
	var dir = -basis.z
	var b = _spawn(dir * drone.shoot_speed * drone.landgun_speed_scale + drone.linear_velocity, true, basis)
	b.gravity = drone.gravity
	b.max_range = drone.gun_range
	_kick(dir * 2.0)
	_flash()
	shot_player.stream = SND_LAND
	shot_player.pitch_scale = 1.0
	shot_player.play()
	return b

## Wrecking ball: whatever the ball rolls into gets hit, harder the faster it
## is going (called by the drone while it is a ball).
func ball_smash(delta: float) -> void:
	ball_t -= delta
	var speed = drone.linear_velocity.length()
	if ball_t > 0.0 or speed < 2.0:
		return
	ball_t = 0.12
	var sq = PhysicsShapeQueryParameters3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = 0.9
	sq.shape = sphere
	sq.collision_mask = Bullet.RAY_MASK
	sq.collide_with_areas = false
	sq.exclude = exclude
	sq.transform = Transform3D(Basis.IDENTITY, drone.global_position + drone.linear_velocity.normalized() * 0.4)
	for r in drone.get_world_3d().direct_space_state.intersect_shape(sq, 6):
		var body = r.collider
		if body == null or not is_instance_valid(body) or not Bullet.is_target(body):
			continue
		var p: Vector3 = body.global_position if body is Node3D else drone.global_position
		if body.has_method("airsoft_hit"):
			body.airsoft_hit(p, drone.global_position, int(r.get("shape", 0)))
		elif drone.world.has_method("hurt"):
			drone.world.hurt(body, clampf(speed * 0.25, 1.0, 8.0))
		get_tree().call_group("wanted", "on_round_impact", body, p, drone)
		_on_round_hit(body, p, true, Bullet._is_dead(body))


func _spawn(velocity: Vector3, add_mode: bool, basis: Basis):
	var b = drone.bullet.instantiate()
	b.add_mode = add_mode
	b.drone = drone
	b.world = drone.world
	b.velocity = velocity
	b.exclude = exclude
	b.muzzle_offset = basis * MUZZLE
	b.on_hit = _on_round_hit
	b.position = camera.global_position
	drone.world.add_child(b)
	b.global_position = camera.global_position
	b.true_pos = camera.global_position
	shots_fired += 1
	return b

# Recoil: a small push back along the shot and a nose-up flick that the rate
# loop flies out within a few frames.
func _kick(dir: Vector3):
	drone.apply_central_impulse(-dir * drone.gun_recoil_impulse)
	drone.angular_velocity += drone.global_transform.basis.x * deg_to_rad(drone.gun_recoil_kick_deg)

func _flash():
	flash_t = 0.05
	flash_light.light_energy = 3.0
	flash_mesh.visible = true
	flash_mesh.scale = Vector3.ONE * 1.3
	flash_mesh.rotation.z = randf() * TAU

func _dry():
	if dry_cooldown > 0.0:
		return
	dry_cooldown = 0.4
	shot_player.stream = SND_DRY
	shot_player.pitch_scale = 2.0
	shot_player.play()

func _on_round_hit(body, point: Vector3, target: bool, killed: bool):
	if not target:
		return
	# A boss said this round landed on armour (this very tick): no hit marker,
	# or the marker would promise damage the clink denies.
	if is_instance_valid(body) and body.has_meta("armour_frame") and int(body.get_meta("armour_frame")) == Engine.get_physics_frames():
		return
	hits += 1
	get_tree().call_group("achievements", "on_round_hit", body, point, killed)
	var sp = null
	var eye = get_viewport().get_camera_3d()       # (third person: not the drone's own camera)
	if eye != null and not eye.is_position_behind(point):
		sp = eye.unproject_position(point)
	hit_marker.show_hit(killed, sp)
