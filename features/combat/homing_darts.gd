extends Node
## Homing darts, fire-and-forget (owner: "you just shoot and they track out
## the nearest thing they can smash"): no aiming needed. Everything
## smashable ahead is ringed while the darts are selected; hold fire and each
## dart takes one, and a dart with nothing to chase finds its own target in
## flight. (Older note follows.) Hold AIM to lock: a ring closes on each
## hostile near the crosshair over LOCK_TIME seconds (up to MAX_LOCKS at
## once). Fire launches one dart per lock; each steers to its target on a
## bright trail. With no lock a dart flies dead straight.
##
## This is the end-game reward and it is meant to be overpowered: locks in a
## third of a second, a volley of up to five, each dart worth ten gun rounds.
## It still costs power per dart and has a short reload, a dart turns at most
## TURN_DEG a second, and terrain in the way eats it.
##
## WHAT A DART PICKS (rank()): hostile and intended things first (boss parts,
## story-gate targets, UFOs, the hive, quest probes, training targets, an
## animal that is attacking you), then the sheriff's own machines, then
## neutral things (wildlife, traffic, balloons). A lower class is only chosen
## when nothing of a higher class is in reach, so darts fired in an empty
## field still chase a turkey, but spare darts at a story fight do not wander
## off to a cow and earn a wanted star. Within a class the nearest wins. A
## dart in flight only ever retargets within its class or upward.
##
## Lockable: what bullet.gd calls a target and world.hurt() can damage (UFOs,
## mini UFOs, crows, boss parts and weak points, balloons, anything with a
## `life`). Never people, animals or airsoft props.
##
## Darts are ray-stepped (no physics bodies), MAX_DARTS in the air. Hits are
## reported like rounds: world.hurt(), group "wanted" on_round_impact, and
## gun._on_round_hit for the hit marker and the achievements.
##
## Created and stepped by gun.gd. Owned when "homing_darts" is in the inventory.

const Bullet = preload("res://bullet.gd")
const AirsoftLayer = preload("res://features/wanted/airsoft_body.gd")
const HiveDig = preload("res://features/hive/hive_dig.gd")
const ImpactFx = preload("res://features/combat/impact_fx.gd")

const KEY := "homing_darts"
const DAMAGE := 12.0           # a gun round is 1.2: this is the end-game reward, and it shows
const POWER := 8.0             # per dart (a gun round is 1.5)
const INTERVAL := 0.6          # seconds between launches, + SALVO_EXTRA per extra dart
const SALVO_EXTRA := 0.1
const SPEED := 55.0
const TURN_DEG := 260.0
const RANGE := 220.0
const LIFE := 5.0
const LOCK_TIME := 0.1
const LOCK_RANGE := 140.0
const LOCK_CONE_DEG := 35.0
const LOCK_KEEP := 1.5         # seconds a lock survives off the crosshair / after letting go of aim
const MAX_LOCKS := 5
const MAX_DARTS := 10
const SEEK_RADIUS := 45.0      # a dart with nothing to chase looks this far around itself
## Gun-only hitboxes (features/wanted/airsoft_body.gd `kind`) a dart will go
## for. People and windows are left alone: darts hunt, they do not vandalise.
const AIRSOFT_KINDS := ["animal", "vehicle", "helicopter", "interceptor", "jammer_dish", "training_target"]
## Target classes, best first (see rank()).
const RANK_HOSTILE := 2        # bosses, gates, UFOs, the hive, anything attacking
const RANK_LAW := 1            # the sheriff's helicopter, interceptor, jammer
const RANK_NEUTRAL := 0        # wildlife, traffic, balloons
const HIT_RADIUS := 0.6
const DIG_RADIUS := 1.6
const MUZZLE := Vector3(0.0, -0.05, -0.1)
const SND_LAUNCH = preload("res://import/Audio/laserLarge_000.ogg")
const SND_BOOM = [preload("res://import/Audio/explosionCrunch_000.ogg"), preload("res://import/Audio/explosionCrunch_002.ogg")]
const SND_LOCK = preload("res://import/Audio/computerNoise_002.ogg")

var gun
var drone: RigidBody3D
var camera: Camera3D
var cooldown := 0.0
## [{body, t, lost}]: t counts up to LOCK_TIME; lost = seconds off the cone.
var locks: Array = []
var _scan_t := 0.0
var _seek_t := 0.0
var d_pos: Array[Vector3] = []
var d_dir: Array[Vector3] = []
var d_life := PackedFloat32Array()
var d_target: Array = []
var d_rank := PackedInt32Array()   # class of the dart's first target (-1: none yet)
var d_node: Array[Node3D] = []
var d_trail: Array[CPUParticles3D] = []
var live := 0
var launched := 0              # for tests
var dart_hits := 0
var last_hit: Object = null
var overlay: Control
var launch_snd: AudioStreamPlayer
var lock_snd: AudioStreamPlayer
var boom: AudioStreamPlayer3D
var boom_light: OmniLight3D
var _boom_t := 0.0
var _capsule := CapsuleShape3D.new()
var _sphere := SphereShape3D.new()
var _sphere_seek := SphereShape3D.new()


func setup(g, d) -> void:
	gun = g
	drone = d
	camera = d.camera
	_capsule.radius = 24.0
	_capsule.height = LOCK_RANGE
	_sphere.radius = HIT_RADIUS
	var body_mesh = CylinderMesh.new()
	body_mesh.top_radius = 0.0
	body_mesh.bottom_radius = 0.045
	body_mesh.height = 0.5
	body_mesh.radial_segments = 6
	body_mesh.rings = 1
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.9, 0.35)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.8, 0.2)
	mat.emission_energy_multiplier = 8.0
	var puff = QuadMesh.new()
	puff.size = Vector2(0.3, 0.3)
	var pm = StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pm.vertex_color_use_as_albedo = true
	pm.albedo_texture = gun._flash_texture()
	pm.albedo_color = Color(1.0, 0.75, 0.3)
	puff.material = pm
	var fade = Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.9))
	fade.set_color(1, Color(1, 0.4, 0.1, 0.0))
	var shrink = Curve.new()
	shrink.add_point(Vector2(0, 1))
	shrink.add_point(Vector2(1, 0.25))
	for i in MAX_DARTS:
		var n = Node3D.new()
		n.top_level = true
		n.visible = false
		n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(n)
		var mi = MeshInstance3D.new()
		mi.mesh = body_mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.rotation.x = -PI / 2.0        # the point leads along -Z
		n.add_child(mi)
		var l = OmniLight3D.new()
		l.light_color = Color(1.0, 0.8, 0.3)
		l.omni_range = 5.0
		l.light_energy = 2.0
		l.shadow_enabled = false
		n.add_child(l)
		var tr = CPUParticles3D.new()
		tr.mesh = puff
		tr.amount = 48
		tr.lifetime = 0.7
		tr.local_coords = false
		tr.gravity = Vector3.ZERO
		tr.spread = 180.0
		tr.initial_velocity_min = 0.0
		tr.initial_velocity_max = 0.3
		tr.color_ramp = fade
		tr.scale_amount_curve = shrink
		tr.emitting = false
		tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(tr)
		d_node.append(n)
		d_trail.append(tr)
		d_pos.append(Vector3.ZERO)
		d_dir.append(Vector3.FORWARD)
		d_life.append(0.0)
		d_target.append(null)
		d_rank.append(-1)

	var layer = CanvasLayer.new()
	layer.layer = 19
	add_child(layer)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_locks)
	layer.add_child(overlay)

	launch_snd = AudioStreamPlayer.new()
	launch_snd.stream = SND_LAUNCH
	launch_snd.bus = &"SFX"
	launch_snd.volume_db = -6.0
	launch_snd.max_polyphony = 3
	add_child(launch_snd)
	lock_snd = AudioStreamPlayer.new()
	lock_snd.stream = SND_LOCK
	lock_snd.bus = &"SFX"
	lock_snd.volume_db = -12.0
	lock_snd.pitch_scale = 2.4
	add_child(lock_snd)
	boom = AudioStreamPlayer3D.new()
	boom.bus = &"SFX"
	boom.unit_size = 18.0
	boom.max_distance = 300.0
	boom.max_polyphony = 3
	boom.top_level = true
	add_child(boom)
	boom_light = OmniLight3D.new()
	boom_light.light_color = Color(1.0, 0.75, 0.35)
	boom_light.omni_range = 12.0
	boom_light.light_energy = 0.0
	boom_light.shadow_enabled = false
	boom_light.top_level = true
	add_child(boom_light)


static func lockable(body) -> bool:
	if body == null or not is_instance_valid(body) or not (body is Node3D):
		return false
	if body.has_method("airsoft_hit"):
		return str(body.get("kind")) in AIRSOFT_KINDS
	if not Bullet.is_target(body):
		return false
	var n = String(body.name)
	if "crystal" in n or n == "dog":
		return false
	return not Bullet._is_dead(body)


## The class of a lockable body: RANK_HOSTILE / RANK_LAW / RANK_NEUTRAL.
static func rank(body) -> int:
	if body.has_method("airsoft_hit"):
		match str(body.get("kind")):
			"training_target":
				return RANK_HOSTILE
			"helicopter", "interceptor", "jammer_dish":
				return RANK_LAW
			"animal":
				# An animal that is having a go at you (the angry bear, a
				# mobbing flock) is fair game; one minding its business is not.
				var o = body.get("owner_ref")
				if o != null and is_instance_valid(o):
					if o.get("angry") == true:
						return RANK_HOSTILE
					var mob = o.get("mob_t")
					if (mob is float or mob is int) and mob > 0.0:
						return RANK_HOSTILE
		return RANK_NEUTRAL
	# No gun-only hitbox: what world.hurt() damages. All of it is something
	# the game wants shot (UFOs, boss and gate parts, the hive, quest probes),
	# except the fairground balloons, which the sheriff minds.
	if String(body.name) == "top_balloon":
		return RANK_NEUTRAL
	return RANK_HOSTILE


func locked_count() -> int:
	var c := 0
	for l in locks:
		if l.t >= LOCK_TIME:
			c += 1
	return c


func status() -> String:
	var c = locked_count()
	if c > 0:
		return "LOCKED x%d" % c
	if cooldown > 0.05:
		return "Reloading %.1f s" % cooldown
	return "Fire: darts hunt"


## Called by gun.gd every physics tick. `selected`: darts are the weapon in
## use; `aiming`: aim is held; `fire`: the trigger was just pulled.
func step(delta: float, selected: bool, aiming: bool, fire: bool) -> void:
	cooldown = maxf(cooldown - delta, 0.0)
	_boom_t = maxf(_boom_t - delta, 0.0)
	boom_light.light_energy = 10.0 * _boom_t / 0.25
	var ok = selected and KEY in drone.inventory and not drone.dead and not drone.is_paused()
	# No aiming needed: with the darts out, everything smashable ahead is
	# marked, and each dart picks one. `aiming` only keeps old callers working.
	_update_locks(delta, ok)
	if ok and fire and cooldown <= 0.0:
		_salvo()
	if live > 0:
		_fly(delta)


# --- Locking ------------------------------------------------------------------

func _update_locks(delta: float, seeking: bool) -> void:
	if not seeking and locks.is_empty():
		return
	var from = camera.global_position
	var fwd = -camera.global_transform.basis.orthonormalized().z
	var cone = cos(deg_to_rad(LOCK_CONE_DEG))
	if seeking:
		_scan_t -= delta
		if _scan_t <= 0.0:
			_scan_t = 0.1
			_scan(from, fwd, cone)
	for i in range(locks.size() - 1, -1, -1):
		var l = locks[i]
		var b = l.body
		if not lockable(b):
			locks.remove_at(i)
			continue
		var to: Vector3 = b.global_position - from
		var on = seeking and to.length() < LOCK_RANGE and to.normalized().dot(fwd) > cone
		if on:
			l.lost = 0.0
			var was = l.t
			l.t = minf(l.t + delta, LOCK_TIME)
			if was < LOCK_TIME and l.t >= LOCK_TIME:
				lock_snd.play()
		else:
			l.lost += delta
			if l.lost > LOCK_KEEP:
				locks.remove_at(i)


func _scan(from: Vector3, fwd: Vector3, cone: float) -> void:
	# The best class held so far. A full set of hostile locks needs no scan;
	# a full set of cows still has to give way if something hostile shows up.
	var top := -1
	for l in locks:
		if lockable(l.body):
			top = maxi(top, rank(l.body))
	if locks.size() >= MAX_LOCKS and top >= RANK_HOSTILE:
		return
	var space = drone.get_world_3d().direct_space_state
	var q = PhysicsShapeQueryParameters3D.new()
	q.shape = _capsule
	q.collision_mask = Bullet.RAY_MASK
	q.collide_with_areas = false
	q.exclude = gun.exclude
	# The capsule's long axis (Y) lies along the view.
	var x = fwd.cross(Vector3.UP)
	if x.length() < 0.05:
		x = fwd.cross(Vector3.RIGHT)
	x = x.normalized()
	q.transform = Transform3D(Basis(x, fwd, x.cross(fwd)), from + fwd * (LOCK_RANGE * 0.5))
	var found = []
	# Two passes: gun-only hitboxes on their own first (boss parts, wildlife,
	# vehicles), then the world layer. One mixed query fills up with scenery.
	var hits = []
	q.collision_mask = AirsoftLayer.LAYER
	hits.append_array(space.intersect_shape(q, 128))
	q.collision_mask = 1
	hits.append_array(space.intersect_shape(q, 192))
	for r in hits:
		var b = r.collider
		if not lockable(b) or _has_lock(b):
			continue
		var to: Vector3 = b.global_position - from
		var d = to.length()
		if d > LOCK_RANGE or d < 1.0:
			continue
		var dot = to.normalized().dot(fwd)
		if dot < cone:
			continue
		# Line of sight: terrain between us blocks a lock.
		var rq = PhysicsRayQueryParameters3D.create(from, b.global_position, 1, gun.exclude)
		rq.collide_with_areas = false
		var hit = space.intersect_ray(rq)
		if not hit.is_empty() and hit.collider != b and not b.is_ancestor_of(hit.collider) \
				and hit.position.distance_to(b.global_position) > 2.5:
			continue
		var rk = rank(b)
		top = maxi(top, rk)
		found.append([dot, b, rk])
	# Only the best class in view is locked: hostile things before the
	# sheriff's machines before wildlife and cars. Locks of a lower class
	# are dropped the moment something better is in view.
	for i in range(locks.size() - 1, -1, -1):
		if lockable(locks[i].body) and rank(locks[i].body) < top:
			locks.remove_at(i)
	found.sort_custom(func(a, c): return a[0] > c[0])
	for f in found:
		if locks.size() >= MAX_LOCKS:
			break
		if f[2] == top and not _has_lock(f[1]):
			locks.append({"body": f[1], "t": 0.0, "lost": 0.0})


func _has_lock(b) -> bool:
	for l in locks:
		if l.body == b:
			return true
	return false


# --- Launching ----------------------------------------------------------------

func _salvo() -> void:
	var targets = []
	for l in locks:
		if l.t >= LOCK_TIME and lockable(l.body):
			targets.append(l.body)
	if targets.is_empty():
		targets.append(null)
	var sent := 0
	for t in targets:
		if not gun.has_power(POWER):
			break
		if not _launch(t, sent, targets.size()):
			break
		sent += 1
	if sent == 0:
		gun._dry()
		return
	cooldown = INTERVAL + SALVO_EXTRA * (sent - 1)
	launch_snd.pitch_scale = randf_range(0.75, 0.85)
	launch_snd.play()
	gun._kick(-camera.global_transform.basis.z * (2.0 + sent))
	gun._flash()


func _launch(target, k: int, of: int) -> bool:
	var slot := -1
	for i in MAX_DARTS:
		if d_life[i] <= 0.0:
			slot = i
			break
	if slot < 0:
		return false
	drone.draw_power(POWER)
	var basis = camera.global_transform.basis.orthonormalized()
	var dir = -basis.z
	if of > 1:
		# A salvo fans out a little before each dart turns in.
		var a = (float(k) / float(of - 1) - 0.5) * 0.7
		dir = (dir + basis.x * a + basis.y * 0.12).normalized()
	d_pos[slot] = camera.global_position + basis * MUZZLE
	d_dir[slot] = dir
	d_life[slot] = LIFE
	d_target[slot] = target
	d_rank[slot] = rank(target) if target != null and lockable(target) else -1
	var n = d_node[slot]
	n.global_position = d_pos[slot]
	n.visible = false
	d_trail[slot].restart()
	d_trail[slot].emitting = true
	live += 1
	launched += 1
	gun.shots_fired += 1
	return true


func _fly(delta: float) -> void:
	var space = drone.get_world_3d().direct_space_state
	var max_turn = deg_to_rad(TURN_DEG) * delta
	_seek_t -= delta
	var seek_now = _seek_t <= 0.0
	if seek_now:
		_seek_t = 0.12
	for i in MAX_DARTS:
		if d_life[i] <= 0.0:
			continue
		d_life[i] -= delta
		var dir = d_dir[i]
		var t = d_target[i]
		if t != null:
			if lockable(t):
				var want: Vector3 = (t.global_position - d_pos[i]).normalized()
				var ang = dir.angle_to(want)
				if ang > 0.0005:
					var axis = dir.cross(want)
					if axis.length() > 0.0001:
						dir = dir.rotated(axis.normalized(), minf(ang, max_turn)).normalized()
				# Chasing something neutral: trade up if a hostile thing
				# has come into reach (never the other way).
				if seek_now and d_rank[i] < RANK_HOSTILE:
					var better = _nearest(space, d_pos[i], dir, d_rank[i] + 1)
					if better != null:
						d_target[i] = better
						d_rank[i] = rank(better)
			else:
				d_target[i] = null      # it died: look for the next thing
		elif seek_now:
			# Within the class it was launched at, or upward: a dart whose
			# gnat was popped by another dart does not turn on a cow.
			var nt = _nearest(space, d_pos[i], dir, d_rank[i])
			if nt != null:
				d_target[i] = nt
				d_rank[i] = maxi(d_rank[i], rank(nt))
		d_dir[i] = dir
		var from = d_pos[i]
		var to = from + dir * SPEED * delta
		var hit = _sweep(space, from, to)
		if not hit.is_empty():
			_impact(hit, dir)
			d_life[i] = 0.0
		else:
			d_pos[i] = to
		var n = d_node[i]
		if d_life[i] <= 0.0:
			n.visible = false
			d_trail[i].emitting = false
			live -= 1
			continue
		n.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT), to)
		n.visible = LIFE - d_life[i] > 0.05


## The nearest smashable thing ahead of a dart that has nothing to chase.
## The best class in reach wins; within it, the nearest. Nothing below
## `min_rank` is considered.
func _nearest(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, min_rank := -1):
	_sphere_seek.radius = SEEK_RADIUS
	var q = PhysicsShapeQueryParameters3D.new()
	q.shape = _sphere_seek
	q.collision_mask = Bullet.RAY_MASK
	q.collide_with_areas = false
	q.exclude = gun.exclude
	q.transform = Transform3D(Basis.IDENTITY, from + dir * SEEK_RADIUS * 0.6)
	var best = null
	var best_score := 1e9
	var best_rank := min_rank - 1
	var hits = []
	q.collision_mask = AirsoftLayer.LAYER
	hits.append_array(space.intersect_shape(q, 96))
	q.collision_mask = 1
	hits.append_array(space.intersect_shape(q, 128))
	for r in hits:
		var b = r.collider
		if not lockable(b):
			continue
		var to: Vector3 = b.global_position - from
		var d = to.length()
		if d < 0.5 or to.normalized().dot(dir) < 0.1:
			continue
		var rk = rank(b)
		if rk < min_rank or rk < best_rank:
			continue
		if rk > best_rank or d < best_score:
			best_rank = rk
			best_score = d
			best = b
	return best


func _sweep(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var q = PhysicsRayQueryParameters3D.create(from, to, Bullet.RAY_MASK, gun.exclude)
	q.collide_with_areas = false
	var hit = space.intersect_ray(q)
	# A fat sweep that only counts targets, as rounds have.
	var sq = PhysicsShapeQueryParameters3D.new()
	sq.shape = _sphere
	sq.collision_mask = Bullet.RAY_MASK
	sq.collide_with_areas = false
	sq.motion = to - from
	var ex: Array[RID] = gun.exclude.duplicate()
	for attempt in 3:
		sq.exclude = ex
		sq.transform = Transform3D(Basis.IDENTITY, from)
		var frac = space.cast_motion(sq)
		if frac.is_empty() or frac[1] >= 1.0:
			break
		sq.transform = Transform3D(Basis.IDENTITY, from + sq.motion * frac[1])
		var info = space.get_rest_info(sq)
		if info.is_empty():
			break
		var body = instance_from_id(info.collider_id)
		if body and Bullet.is_target(body):
			var at = from + sq.motion * frac[1]
			if hit.is_empty() or from.distance_to(hit.position) > from.distance_to(at):
				return {"position": info.point, "normal": info.normal, "collider": body, "shape": info.shape}
			break
		ex.append(info.rid)
	return hit


func _impact(hit: Dictionary, dir: Vector3) -> void:
	var body = hit.collider
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.get("normal", -dir)
	if normal.length() < 0.5:
		normal = -dir
	var world = drone.world
	var valid = body != null and is_instance_valid(body)
	var target = valid and Bullet.is_target(body)
	var killed = false
	if valid and body.has_method("airsoft_hit"):
		body.airsoft_hit(point, drone.global_position, int(hit.get("shape", 0)))
	elif valid and world.has_method("hurt"):
		world.hurt(body, DAMAGE)
		killed = Bullet._is_dead(body)
	if valid and Bullet.is_terrain(body) and not drone.tutorial_mode and "dirt_vt" in world:
		HiveDig.dig(world, point, DIG_RADIUS)
	# Bigger than a round's impact: two bursts, a flash and a proper bang.
	ImpactFx.spawn(world, point, normal, "target" if target else "dig", dir)
	ImpactFx.spawn(world, point + normal * 0.3, normal, "target", -dir)
	boom_light.global_position = point + normal * 0.5
	_boom_t = 0.25
	boom.global_position = point
	boom.stream = SND_BOOM[dart_hits % 2]
	boom.pitch_scale = randf_range(1.1, 1.3)
	boom.play()
	if "shake" in drone and point.distance_to(drone.global_position) < 25.0:
		drone.shake = maxf(float(drone.shake), 0.2)
	if target:
		dart_hits += 1
		last_hit = body
	get_tree().call_group("wanted", "on_round_impact", body, point, drone)
	gun._on_round_hit(body, point, target, killed)
	if target:
		get_tree().call_group("achievements", "event", "dart_hit")


# --- Lock rings -------------------------------------------------------------------

func _process(_delta: float) -> void:
	if overlay.visible != (not locks.is_empty()):
		overlay.visible = not locks.is_empty()
	if not locks.is_empty():
		overlay.queue_redraw()


func _draw_locks() -> void:
	if not is_instance_valid(camera):
		return
	var k = overlay.get_viewport_rect().size.y / 1080.0
	var font = ThemeDB.fallback_font
	for l in locks:
		var b = l.body
		if not is_instance_valid(b) or camera.is_position_behind(b.global_position):
			continue
		var sp = camera.unproject_position(b.global_position)
		var f = clampf(l.t / LOCK_TIME, 0.0, 1.0)
		var done = f >= 1.0
		var r = lerpf(70.0, 22.0, f) * k
		var col = Color(1.0, 0.85, 0.2, 0.95) if done else Color(1.0, 1.0, 1.0, 0.75)
		var w = maxf(2.0, (4.0 if done else 2.5) * k)
		overlay.draw_arc(sp, r + 1.5, 0.0, TAU, 40, Color(0, 0, 0, 0.4), w + 2.0, true)
		overlay.draw_arc(sp, r, 0.0, TAU * (1.0 if done else f), 40, col, w, true)
		# Four ticks that close in with the ring.
		for a in 4:
			var d = Vector2.RIGHT.rotated(a * PI / 2.0 + PI / 4.0)
			overlay.draw_line(sp + d * r * 1.15, sp + d * r * 1.5, col, w, true)
		if done:
			overlay.draw_string(font, sp + Vector2(-26.0 * k, -r - 10.0 * k), "LOCK", HORIZONTAL_ALIGNMENT_LEFT, -1, int(20 * k), col)
