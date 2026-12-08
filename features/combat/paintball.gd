extends Node
## The paintball launcher: hold fire for lobbed, arcing balls in bright
## colours that leave a splat where they land. No damage at all.
##
## Balls are ray-stepped (no physics bodies), at most MAX_BALLS in the air.
## Splats on the world are one MultiMesh of MAX_SPLATS quads laid on the
## surface: one draw call; the oldest fade out as new ones land, and every
## splat fades after SPLAT_LIFE seconds.
##
## Whatever a ball hits is told, if it wants to know:
##     paint_hit(point: Vector3, normal: Vector3, color: Color)
## on the body (airsoft hitboxes pass it on to their owner: people, animals
## and traffic keep the splat and react). Each impact also goes to group
## "wanted" as on_paint_impact(body, point, drone, color): paint alone is not
## a crime, but see features/wanted/wanted.gd for what is.
##
## Created and stepped by gun.gd. Owned when "paintball" is in the inventory.

const Bullet = preload("res://bullet.gd")

const KEY := "paintball"
const RATE := 5.0              # balls a second
const SPEED := 26.0            # m/s, plus the drone's own speed along the shot
const GRAVITY := 8.0
const POWER := 0.4             # per ball (a gun round is 1.5)
const LIFE := 4.0              # seconds in the air
const MAX_BALLS := 24
const MAX_SPLATS := 80
const SPLAT_LIFE := 120.0
const SPLAT_FADE := 8.0
const MUZZLE := Vector3(0.0, -0.05, -0.12)
const COLORS := [Color(1.0, 0.2, 0.55), Color(0.2, 0.85, 1.0), Color(1.0, 0.85, 0.1), Color(0.4, 1.0, 0.3),
	Color(1.0, 0.45, 0.1), Color(0.65, 0.35, 1.0), Color(1.0, 0.25, 0.2), Color(0.2, 0.5, 1.0)]
const SND_SPLAT = [preload("res://import/Audio/slime_000.ogg"), preload("res://import/Audio/slime_001.ogg")]

var gun
var drone: RigidBody3D
var camera: Camera3D
var cooldown := 0.0
var color_i := 0
var b_pos: Array[Vector3] = []
var b_vel: Array[Vector3] = []
var b_life := PackedFloat32Array()
var b_mesh: Array[MeshInstance3D] = []
var b_color: Array[Color] = []
var live := 0
var splats: MultiMesh
var s_age := PackedFloat32Array()
var s_color: Array[Color] = []
var s_next := 0
var s_count := 0
var _fade_t := 0.0
var fired := 0                 # for tests
var landed := 0
var told := 0                  # paint_hit calls made
var pop: AudioStreamPlayer
var splat_snd: AudioStreamPlayer3D


func setup(g, d) -> void:
	gun = g
	drone = d
	camera = d.camera
	var sph = SphereMesh.new()
	sph.radius = 0.055
	sph.height = 0.11
	sph.radial_segments = 8
	sph.rings = 4
	for i in MAX_BALLS:
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var mi = MeshInstance3D.new()
		mi.mesh = sph
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.top_level = true
		mi.visible = false
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(mi)
		b_mesh.append(mi)
		b_pos.append(Vector3.ZERO)
		b_vel.append(Vector3.ZERO)
		b_color.append(Color.WHITE)
		b_life.append(0.0)

	var quad = QuadMesh.new()
	quad.size = Vector2.ONE
	var sm = StandardMaterial3D.new()
	sm.albedo_texture = _splat_texture()
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.roughness = 0.35
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = sm
	splats = MultiMesh.new()
	splats.transform_format = MultiMesh.TRANSFORM_3D
	splats.use_colors = true
	splats.mesh = quad
	splats.instance_count = MAX_SPLATS
	splats.visible_instance_count = 0
	splats.custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = splats
	mmi.top_level = true
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mmi)
	mmi.global_transform = Transform3D.IDENTITY
	for i in MAX_SPLATS:
		s_age.append(SPLAT_LIFE)
		s_color.append(Color.WHITE)

	pop = AudioStreamPlayer.new()
	pop.stream = _pop_stream()
	pop.bus = &"SFX"
	pop.volume_db = -10.0
	pop.max_polyphony = 3
	add_child(pop)
	splat_snd = AudioStreamPlayer3D.new()
	splat_snd.bus = &"SFX"
	splat_snd.unit_size = 6.0
	splat_snd.max_distance = 70.0
	splat_snd.max_polyphony = 3
	splat_snd.top_level = true
	add_child(splat_snd)


## A blobby splat with a few runs, white on clear (tinted per instance).
static func _splat_texture() -> Texture2D:
	var img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	var lobes = []
	for i in 9:
		var a = rng.randf() * TAU
		var d = rng.randf_range(0.25, 0.72)
		lobes.append([Vector2(cos(a), sin(a)) * d, rng.randf_range(0.08, 0.2)])
	for y in 64:
		for x in 64:
			var v = Vector2(x - 31.5, y - 31.5) / 32.0
			var a = clampf((0.5 - v.length()) * 8.0, 0.0, 1.0)
			for l in lobes:
				a = maxf(a, clampf((l[1] - v.distance_to(l[0])) * 14.0, 0.0, 1.0))
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


## The launcher's "thup".
static func _pop_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.09)
	var data = PackedByteArray()
	data.resize(n * 2)
	var ph := 0.0
	for i in n:
		var t = float(i) / n
		ph += TAU * lerpf(420.0, 110.0, t) / rate
		var s = sin(ph) * (1.0 - t) * (1.0 - t)
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 22000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


## Called by gun.gd every physics tick; `want` = selected and fire held.
func step(delta: float, want: bool) -> void:
	cooldown = maxf(cooldown - delta, 0.0)
	if want and cooldown <= 0.0 and KEY in drone.inventory and not drone.dead and not drone.is_paused():
		if gun.has_power(POWER):
			_fire()
		else:
			gun._dry()
	if live > 0:
		_fly(delta)
	if s_count > 0:
		_fade_t -= delta
		if _fade_t <= 0.0:
			_fade_t = 0.5
			_age_splats(0.5)


func _fire() -> void:
	var slot := -1
	for i in MAX_BALLS:
		if b_life[i] <= 0.0:
			slot = i
			break
	if slot < 0:
		return
	drone.draw_power(POWER)
	cooldown = 1.0 / RATE
	var basis = camera.global_transform.basis.orthonormalized()
	# A touch of scatter and a slight upward loft so the arc reads.
	var dir = (-basis.z + basis.y * 0.06 + basis.x * randf_range(-0.012, 0.012) + basis.y * randf_range(-0.012, 0.012)).normalized()
	var c: Color = COLORS[color_i % COLORS.size()]
	color_i += 1
	b_pos[slot] = camera.global_position + basis * MUZZLE
	b_vel[slot] = dir * (SPEED + maxf(drone.linear_velocity.dot(dir), 0.0))
	b_life[slot] = LIFE
	b_color[slot] = c
	(b_mesh[slot].material_override as StandardMaterial3D).albedo_color = c
	b_mesh[slot].global_position = b_pos[slot]
	b_mesh[slot].visible = false       # shown once clear of the lens
	live += 1
	fired += 1
	gun.shots_fired += 1
	pop.pitch_scale = randf_range(0.9, 1.15)
	pop.play()


func _fly(delta: float) -> void:
	var space = drone.get_world_3d().direct_space_state
	for i in MAX_BALLS:
		if b_life[i] <= 0.0:
			continue
		b_life[i] -= delta
		var v = b_vel[i]
		v.y -= GRAVITY * delta
		b_vel[i] = v
		var from = b_pos[i]
		var to = from + v * delta
		var q = PhysicsRayQueryParameters3D.create(from, to, Bullet.RAY_MASK, gun.exclude)
		q.collide_with_areas = false
		var hit = space.intersect_ray(q)
		if not hit.is_empty():
			_splat(hit, b_color[i], v)
			b_life[i] = 0.0
		else:
			b_pos[i] = to
		if b_life[i] <= 0.0:
			b_mesh[i].visible = false
			live -= 1
		else:
			b_mesh[i].global_position = to
			b_mesh[i].visible = LIFE - b_life[i] > 0.04


func _splat(hit: Dictionary, color: Color, vel: Vector3) -> void:
	landed += 1
	var body = hit.collider
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.get("normal", Vector3.UP)
	if normal.length() < 0.5:
		normal = -vel.normalized()
	splat_snd.global_position = point
	splat_snd.stream = SND_SPLAT[landed % 2]
	splat_snd.pitch_scale = randf_range(1.1, 1.5)
	splat_snd.play()
	var valid = body != null and is_instance_valid(body)
	var handled = false
	if valid and body.has_method("paint_hit"):
		if body.get_script() == Bullet.AirsoftBody:
			handled = body.paint_hit(point, normal, color, int(hit.get("shape", 0)))
		else:
			body.paint_hit(point, normal, color)
			handled = true
		told += 1
	# Things that move keep their own splat (or none): a quad left in the air
	# where a car was would look wrong.
	var moving = valid and (body is RigidBody3D or body is CharacterBody3D or body is AnimatableBody3D or "owner_ref" in body)
	if not handled and not moving:
		_place_splat(point, normal, color)
	elif not handled and body is Node3D:
		# A UFO, a crow, a boss part: the paint sticks to it and rides along,
		# so a hit is never a ball that simply vanishes.
		Bullet.AirsoftBody.add_blob(body, point, color)
	if is_inside_tree():
		get_tree().call_group("wanted", "on_paint_impact", body, point, drone, color)
		get_tree().call_group("achievements", "event", "paint_splat")


func _place_splat(point: Vector3, normal: Vector3, color: Color) -> void:
	var z = normal.normalized()
	var x = z.cross(Vector3.UP)
	if x.length() < 0.05:
		x = z.cross(Vector3.RIGHT)
	x = x.normalized().rotated(z, randf() * TAU)
	var y = z.cross(x)
	var size = randf_range(0.55, 0.9)
	var i = s_next
	s_next = (s_next + 1) % MAX_SPLATS
	s_count = mini(s_count + 1, MAX_SPLATS)
	splats.visible_instance_count = s_count
	splats.set_instance_transform(i, Transform3D(Basis(x * size, y * size, z), point + z * (0.015 + 0.0004 * i)))
	s_age[i] = 0.0
	s_color[i] = color
	splats.set_instance_color(i, color)
	if s_count == MAX_SPLATS:
		# Full: the next few to be painted over start fading now.
		for k in 6:
			var j = (s_next + k) % MAX_SPLATS
			s_age[j] = maxf(s_age[j], SPLAT_LIFE - SPLAT_FADE * (0.3 + 0.12 * k))


func _age_splats(dt: float) -> void:
	for i in s_count:
		var a = s_age[i]
		if a >= SPLAT_LIFE:
			continue
		a += dt
		s_age[i] = a
		if a > SPLAT_LIFE - SPLAT_FADE:
			var c = s_color[i]
			c.a = clampf((SPLAT_LIFE - a) / SPLAT_FADE, 0.0, 1.0)
			splats.set_instance_color(i, c)


## Ammo line for the weapon HUD.
func status() -> String:
	return ""
