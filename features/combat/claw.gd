extends Node
## The grabber claw: owned from the start. Select it, aim, fire: a claw on a
## line shoots out along the crosshair (RANGE m); what it latches is reeled in
## and hangs just under the drone. Fire again to let go (it keeps the drone's
## velocity). A miss, or something it cannot hold, and it clinks and comes back.
##
## What it grabs, in this order:
##   1. a PhysicsBody3D in group "grabbable" (collider on world layer 1 or the
##      airsoft layer). Optional meta "claw_mass" (kg, default DEFAULT_MASS;
##      the drone is 0.22), "claw_name" and "claw_top" (metres from its origin
##      up to its top, for a thing whose origin is at its feet: it then hangs
##      wholly under the drone); optional methods
##      claw_grabbed(drone) and claw_released(drone, velocity: Vector3).
##      While held its global_position is set every physics tick (a
##      RigidBody3D is frozen while held and unfrozen with the release
##      velocity). drone.get_meta("claw_holding", null) is the held node, or
##      null (the meta is absent while nothing is held: pass the default).
##   2. loose crystals (reeled in and collected);
##   3. delivery packages (features/missions/delivery.gd: reeled in and hooked
##      onto the job's own rope, exactly as flying over it does);
##   4. animals (features/animals/grapple.gd): small ones are carried, big
##      ones go on a LEASH - they walk after the drone and the taut line tugs
##      it back - unless the Anti-Grav Grapple is owned;
##   5. any unfrozen RigidBody3D (its mass, or meta "claw_mass").
##
## Weight: the plain claw carries up to CARRY_LIMIT kg. With the Anti-Grav
## Grapple upgrade (inventory "antigrav_grapple") anything up to
## ANTIGRAV_LIMIT kg is lifted in a glowing bubble instead. The carried weight
## hangs off the drone as a steady downward force (thrust is unchanged, it
## still comes from drone.flight_mass, as with delivery packages): the winch
## takes most of it, so the pilot feels mass * FEEL (0.6 kg leaves about a
## fifth of the spare thrust), and mass * ANTIGRAV_FEEL in the bubble.
##
## Walls: a held thing is not a physics body, so a probe its size is swept
## along with it; where that overlaps the world the load is shown outside the
## wall and the drone is pushed back, as if the load had bumped (_bump()).
##
## No jitter: a held thing is not simulated. It sits at a fixed offset under
## the drone, placed every physics tick and again every rendered frame from
## the drone's interpolated transform.
##
## Created and stepped by gun.gd.

const Bullet = preload("res://bullet.gd")

const RANGE := 15.0
const SPEED := 48.0            # claw flight, m/s (0.3 s to full reach)
const REEL_SPEED := 16.0
const DEFAULT_MASS := 0.05
const CARRY_LIMIT := 0.6
const ANTIGRAV_LIMIT := 10.0
const FEEL := 0.15
const ANTIGRAV_FEEL := 0.003   # (0.01 took a third of the spare thrust for 4 kg: on a tired cell it would not leave the ground)
const BUMP_STIFF := 70.0       # N per metre the load is inside a wall
const BUMP_BOUNCE := 1.15      # speed into the wall taken off (over 1: a small bounce)
const BUMP_MAX := 9.0
const HANG := 0.26             # drone to the top of what it carries
const LEASH := 5.0             # line length to a leashed animal
const LEASH_SNAP := 18.0       # the line slips off beyond this (more than RANGE: at 13 a catch made at full reach slipped straight off)
const LEASH_STIFF := 0.5       # N per metre of stretch
const LEASH_GIVE := 1.5        # metres of stretch before the line goes taut (it is rope, not cable)
const LEASH_PULL := 1.5        # kg the drone can drag before the line holds IT back instead
const UPGRADE := "antigrav_grapple"
## Hooking the world (anything solid the claw cannot carry): the line reels
## the DRONE in, and holding fire at the end hangs it there.
const HOOK_SPEED := 15.0       # m/s the line reels the drone in at
const HOOK_ROPE := 0.75        # metres of line left when it hangs
const HOOK_RECHARGE := 0.6     # of the landed recharge rate, while hanging
const SND_FIRE = preload("res://import/Audio/laserSmall_004.ogg")
const SND_LATCH = preload("res://import/Audio/impactMetal_003.ogg")
const SND_CLINK = preload("res://import/Audio/impactMetal_000.ogg")
const SND_DROP = preload("res://import/Audio/doorOpen_001.ogg")

var gun
var drone: RigidBody3D
var camera: Camera3D
## "idle", "out" (flying), "back" (returning empty), "reel", "hold", "leash"
var state := "idle"
var head_pos := Vector3.ZERO
var head_dir := Vector3.FORWARD
var travelled := 0.0
var debounce := 0.0
## What is on the claw: {kind: "node" | "crystal" | "package" | "animal",
## node, mass, name, hang, bubble, owner, index, frozen, interp}
var held := {}
var carried_mass := 0.0        # what the drone feels (kg), for tests and the HUD
var grabs := 0                 # for tests
var refused := 0
var bumps := 0                 # physics ticks the load spent against a wall (for tests)
var _leash_t := 0.0
var hook_body: Node3D = null   # what the hook is in (null: the terrain)
var hook_local := Vector3.ZERO # the hook point in that body's space (it may move: a truck)
var hook_hanging := false
var hook_age := 0.0
var hook_tip_done := false
var _floor_t := 0.0
var _floor_y := -1e9
var _floor_at := Vector3.ZERO
var _exceptions: Array = []    # [body, seconds left]
var line: MeshInstance3D
var claw_mesh: MeshInstance3D
var bubble: MeshInstance3D
var bubble_light: OmniLight3D
var hum: AudioStreamPlayer
var snd: AudioStreamPlayer
var _probe := SphereShape3D.new()


func setup(g, d) -> void:
	gun = g
	drone = d
	camera = d.camera
	_probe.radius = 0.3
	var cyl = CylinderMesh.new()
	# Thin at the drone's end (it starts a hand's width from the lens, where a
	# cord of any real thickness would fill the view), thicker out at the claw.
	cyl.top_radius = 0.007
	cyl.bottom_radius = 0.0012
	cyl.height = 1.0
	cyl.radial_segments = 5
	cyl.rings = 1
	var lm = StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(0.16, 0.16, 0.19)
	line = _mesh(cyl, lm)
	# The claw: a small ring with a hub, enough to read as a grabber in flight.
	var tor = TorusMesh.new()
	tor.inner_radius = 0.035
	tor.outer_radius = 0.06
	tor.rings = 10
	tor.ring_segments = 6
	claw_mesh = _mesh(tor, _mat(Color(0.85, 0.87, 0.92), 0.6, false))
	var sph = SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	sph.radial_segments = 20
	sph.rings = 10
	# The anti-gravity bubble: bright at the rim, nearly clear face-on, so
	# it reads as a bubble from outside and does not wash the view out when
	# the camera looks down through it.
	var sh = Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.4, 1.0, 0.8, 1.0);
void fragment() {
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	float band = 0.5 + 0.5 * sin(UV.y * 40.0 - TIME * 3.0);
	ALBEDO = tint.rgb;
	ALPHA = 0.035 + pow(rim, 3.0) * 0.55 + pow(rim, 1.5) * band * 0.06;
	// The drone hangs just above the top of the bubble, so the pilot sees its
	// near side at a grazing angle (all rim): clear within arm's reach of the lens.
	ALPHA *= smoothstep(0.4, 1.6, length(VERTEX));
}
"""
	var bm = ShaderMaterial.new()
	bm.shader = sh
	bubble = _mesh(sph, bm)
	bubble_light = OmniLight3D.new()
	bubble_light.light_color = Color(0.4, 1.0, 0.8)
	bubble_light.omni_range = 5.0
	bubble_light.light_energy = 0.0
	bubble_light.shadow_enabled = false
	bubble_light.top_level = true
	add_child(bubble_light)
	hum = AudioStreamPlayer.new()
	hum.stream = _hum_stream()
	hum.bus = &"SFX"
	hum.volume_db = -16.0
	add_child(hum)
	snd = AudioStreamPlayer.new()
	snd.bus = &"SFX"
	snd.volume_db = -8.0
	snd.max_polyphony = 2
	add_child(snd)


func _mat(c: Color, energy: float, _add: bool) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.6
	m.roughness = 0.35
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
	return m


func _mesh(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	mi.visible = false
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)
	return mi


## A soft wobbling chord for the anti-gravity bubble (seamless 1 s loop).
static func _hum_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := rate
	var data = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t = float(i) / rate
		var s = 0.3 * sin(TAU * 180.0 * t) + 0.22 * sin(TAU * 270.0 * t) + 0.15 * sin(TAU * 541.0 * t)
		s *= 0.75 + 0.25 * sin(TAU * 3.0 * t)
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 18000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


func has_upgrade() -> bool:
	return drone.inventory != null and UPGRADE in drone.inventory


func limit() -> float:
	return ANTIGRAV_LIMIT if has_upgrade() else CARRY_LIMIT


func holding() -> bool:
	return state == "hold" or state == "leash" or state == "reel"


## A short status for the weapon HUD ("" = nothing to say).
func status() -> String:
	if state == "hook":
		return "Hanging: recharging" if hook_hanging else "Hooked: hold fire"
	if state == "leash":
		return "Leading: %s" % held.get("name", "")
	if state == "hold" or state == "reel":
		return "Holding: %s" % held.get("name", "")
	return ""


func _play(stream: AudioStream, pitch: float) -> void:
	if not snd.is_inside_tree():
		return
	snd.stream = stream
	snd.pitch_scale = pitch
	snd.play()


# --- Per tick -----------------------------------------------------------------

## Called by gun.gd every physics tick. `selected` = the claw is the weapon in
## use; `fire` = the trigger was just pulled.
func step(delta: float, selected: bool, fire: bool, fire_held := false) -> void:
	debounce = maxf(debounce - delta, 0.0)
	_floor_t = maxf(_floor_t - delta, 0.0)
	for e in _exceptions:
		e[1] -= delta
	while not _exceptions.is_empty() and _exceptions[0][1] <= 0.0:
		var b = _exceptions.pop_front()[0]
		if is_instance_valid(b) and b is PhysicsBody3D:
			drone.remove_collision_exception_with(b)
	if drone.dead:
		if state == "hook":
			_unhook()
		if state != "idle":
			release()
			state = "idle"
		return
	if state == "hook":
		# The trigger is the line: held, it reels the drone in and then hangs
		# it at the end; let go (or change tool) and the claw lets go, at
		# once, wherever the drone is on the way. (It used to reel in by
		# itself after a tap: a hook on the ground by mistake dragged the
		# drone all the way down before it could be dropped.)
		if not selected or drone.is_paused() or not fire_held:
			_unhook()
		else:
			hook_age += delta
			_hook(delta)
		return
	if selected and fire and debounce <= 0.0 and not drone.is_paused():
		debounce = 0.2
		if state == "idle":
			_launch()
		elif holding():
			release()
	match state:
		"out":
			_fly(delta)
		"back":
			_return(delta)
		"reel":
			_reel(delta)
		"hold":
			_hold(delta)
		"leash":
			_leash(delta)


func _launch() -> void:
	var basis = camera.global_transform.basis.orthonormalized()
	head_dir = -basis.z
	head_pos = camera.global_position
	travelled = 0.0
	state = "out"
	_play(SND_FIRE, 1.7)


func _fly(delta: float) -> void:
	var step_len = SPEED * delta
	var to = head_pos + head_dir * step_len
	var hit = _sweep(head_pos, to)
	if not hit.is_empty():
		head_pos = hit.position
		if _latch(hit):
			return
		if state == "back":
			return                 # refused (too heavy): it has said so
		if _hook_on(hit):
			return
		_play(SND_CLINK, 2.0)
		state = "back"
		return
	head_pos = to
	travelled += step_len
	if travelled >= RANGE:
		state = "back"


# --- Hooking the world ---------------------------------------------------------

## The claw bit into something it cannot carry: ground, rock, a wall, a roof,
## a truck. Returns false for things that are not solid scenery.
func _hook_on(hit: Dictionary) -> bool:
	var body = hit.collider
	if body == null or not is_instance_valid(body) or not (body is Node3D):
		return false
	# The terrain is not a CollisionObject3D, and the forest's trees are the
	# instancer's own static bodies (a RigidBody3D subclass): both are scenery.
	var scenery = Bullet.is_terrain(body) or _is_instancer_body(body)
	if not scenery:
		if body.has_method("airsoft_hit") or body is RigidBody3D or body is CharacterBody3D:
			return false
		if not (body is CollisionObject3D) or (body.collision_layer & 1) == 0:
			return false
	hook_body = null if scenery else body
	hook_local = hit.position if hook_body == null else hook_body.global_transform.affine_inverse() * hit.position
	hook_hanging = false
	hook_age = 0.0
	state = "hook"
	_play(SND_LATCH, 0.8)
	if not hook_tip_done:
		hook_tip_done = true
		gun.toast("Hooked! Keep fire held to be reeled in and to hang there (hanging recharges). Let go to drop off.", 5.0)
	return true


static func _is_instancer_body(body: Object) -> bool:
	return body != null and body.get_class() == "VoxelInstancerRigidBody"


func _hook_point() -> Vector3:
	if hook_body != null and is_instance_valid(hook_body):
		return hook_body.global_transform * hook_local
	return hook_local


func _hook(delta: float) -> void:
	if hook_body != null and not is_instance_valid(hook_body):
		_unhook()
		return
	var anchor = _hook_point()
	head_pos = anchor
	var to = anchor - drone.global_position
	var dist = to.length()
	if dist > RANGE * 1.6:
		_unhook()                  # dragged off by something much faster
		return
	var dir = to / maxf(dist, 0.001)
	var g = float(drone.gravity)
	if dist > HOOK_ROPE:
		# Reel in: steer the velocity along the line, easing off at the end so
		# the arrival is a touch, not a crash. Gravity is carried by the line.
		hook_hanging = false
		var want = dir * minf(HOOK_SPEED, 2.0 + (dist - HOOK_ROPE) * 3.5)
		drone.linear_velocity = drone.linear_velocity.lerp(want, 1.0 - exp(-7.0 * delta))
		drone.apply_central_force(Vector3(0, drone.mass * g, 0))
	else:
		# Hanging: the line holds the weight and kills the swing.
		hook_hanging = true
		drone.apply_central_force(Vector3(0, drone.mass * g, 0))
		drone.linear_velocity *= exp(-5.0 * delta)
	if "last_velocity" in drone:
		drone.last_velocity = drone.linear_velocity      # the line's doing, not an impact
	drone.set_meta("claw_hanging", hook_hanging)
	if hook_hanging and drone.has_method("add_power"):
		drone.add_power(float(drone.power_gain_at_rest) * HOOK_RECHARGE * delta)


func _unhook() -> void:
	hook_body = null
	hook_hanging = false
	if drone.has_meta("claw_hanging"):
		drone.remove_meta("claw_hanging")
	state = "back"
	_play(SND_DROP, 1.4)


func _return(delta: float) -> void:
	var home = drone.global_position
	head_pos = head_pos.move_toward(home, SPEED * 1.2 * delta)
	if head_pos.distance_to(home) < 0.3:
		state = "idle"


## What is between two points: crystals (areas), delivery packages (they have
## no collision layer) and bodies. The nearest wins.
func _sweep(from: Vector3, to: Vector3) -> Dictionary:
	var space = drone.get_world_3d().direct_space_state
	var q = PhysicsRayQueryParameters3D.create(from, to, Bullet.RAY_MASK, gun.exclude)
	q.collide_with_areas = false
	var best = space.intersect_ray(q)
	var best_d = from.distance_to(best.position) if not best.is_empty() else from.distance_to(to)
	# Crystals are Area3Ds: a small sphere sweep (forgiving, a crystal is a
	# thin thing to hit with a ray), skipping any other area in the way.
	var seg = to - from
	var sq = PhysicsShapeQueryParameters3D.new()
	sq.shape = _probe
	sq.collision_mask = 0xFFFFFFFF
	sq.collide_with_areas = true
	sq.collide_with_bodies = false
	sq.motion = seg
	var ex: Array[RID] = gun.exclude.duplicate()
	for attempt in 5:
		sq.exclude = ex
		sq.transform = Transform3D(Basis.IDENTITY, from)
		var frac = space.cast_motion(sq)
		if frac.is_empty() or frac[1] >= 1.0:
			break
		var at = from + seg * frac[1]
		sq.transform = Transform3D(Basis.IDENTITY, at)
		var info = space.get_rest_info(sq)
		if info.is_empty():
			break
		var area = instance_from_id(info.collider_id)
		if _is_crystal(area):
			var d = from.distance_to(at)
			if d <= best_d:
				best = {"position": at, "collider": area, "normal": -head_dir}
				best_d = d
			break
		ex.append(info.rid)
	# Packages: a point within reach of the claw's path.
	for p in get_tree().get_nodes_in_group("claw_package"):
		if not (p is Node3D) or not is_instance_valid(p):
			continue
		var rel: Vector3 = p.global_position - from
		var t = clampf(rel.dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
		var near = from + seg * t
		if near.distance_to(p.global_position) < 0.4 and from.distance_to(near) <= best_d:
			best = {"position": near, "collider": p, "normal": -head_dir}
			best_d = from.distance_to(near)
	return best


static func _is_crystal(n) -> bool:
	return n is Area3D and n.has_method("_on_body_entered") and "collected" in n and "value" in n and not n.collected


func _grabbable(body: Node) -> Node:
	var n = body
	for i in 3:
		if n == null:
			return null
		if n.is_in_group("grabbable") and n is PhysicsBody3D:
			return n
		n = n.get_parent()
	return null


## Decide what the claw just touched. True if it latched (or dealt with it).
func _latch(hit: Dictionary) -> bool:
	var body = hit.collider
	if body == null or not is_instance_valid(body):
		return false
	var g = _grabbable(body)
	if g != null:
		return _take_node(g, float(g.get_meta("claw_mass", DEFAULT_MASS)))
	if _is_crystal(body):
		held = {"kind": "crystal", "node": body, "mass": 0.0, "name": "Crystal", "hang": 0.0}
		_latched("reel")
		return true
	if body.is_in_group("claw_package"):
		var job = body.get_meta("delivery", null)
		if job == null or not is_instance_valid(job) or not (job.state in ["pickup", "loose"]):
			return false
		held = {"kind": "package", "node": body, "mass": 0.0, "name": "Package", "hang": HANG, "owner": job}
		body.freeze = true
		_latched("reel")
		return true
	if "owner_ref" in body:
		var owner = body.get_meta("claw_owner", body.owner_ref)
		if owner != null and is_instance_valid(owner) and owner.has_method("claw_info"):
			return _take_animal(owner, int(body.get_meta("claw_index", int(hit.get("shape", 0)))))
		return false
	if body is RigidBody3D and not body.freeze and body != drone and not _is_instancer_body(body):
		return _take_node(body, float(body.get_meta("claw_mass", body.mass)))
	return false


func _too_heavy(what: String, mass: float) -> void:
	refused += 1
	if mass <= ANTIGRAV_LIMIT and not has_upgrade():
		gun.toast("%s is too heavy for the claw (it lifts %.1f kg).\nThe Anti-Grav Grapple at the hobby shop could manage it." % [what, CARRY_LIMIT])
	else:
		gun.toast("%s is far too heavy to lift." % what)
	_play(SND_CLINK, 1.2)
	state = "back"


func _take_node(n: PhysicsBody3D, mass: float) -> bool:
	var label = str(n.get_meta("claw_name", String(n.name).capitalize()))
	if mass > limit():
		_too_heavy(label, mass)
		return true
	var half = _half_height(n)
	var top = float(n.get_meta("claw_top", -1.0))
	held = {"kind": "node", "node": n, "mass": mass, "name": label, "hang": HANG + (top if top > 0.0 else half),
		"mid": top * 0.5 if top > 0.0 else 0.0, "rad": top * 0.5 if top > 0.0 else half,
		"bubble": mass > CARRY_LIMIT, "interp": n.physics_interpolation_mode}
	if n is RigidBody3D:
		held["frozen"] = n.freeze
		n.freeze = true
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	drone.add_collision_exception_with(n)
	if n.has_method("claw_grabbed"):
		n.claw_grabbed(drone)
	_latched("reel")
	return true


func _take_animal(owner: Node, index: int) -> bool:
	var info: Dictionary = owner.claw_info(index)
	if info.is_empty():
		return false
	var mass = float(info.get("mass", 1.0))
	var lifted = mass <= limit()
	held = {"kind": "animal", "node": owner, "owner": owner, "index": index, "mass": mass,
		"name": str(info.get("name", "Animal")), "hang": float(info.get("hang", 0.5)),
		"mid": float(info.get("hang", 0.5)) * 0.5, "rad": float(info.get("hang", 0.5)) * 0.5,
		"bubble": lifted and mass > CARRY_LIMIT, "lifted": lifted,
		"breaks_free": float(info.get("breaks_free", 0.0)), "feet": owner.claw_pos(index)}
	# The feet are below the grab point by this much (kept while reeling).
	owner.claw_grabbed(index, drone, lifted)
	if not lifted and mass <= ANTIGRAV_LIMIT and not has_upgrade() and not drone.has_meta("claw_leash_hint"):
		drone.set_meta("claw_leash_hint", true)
		gun.toast("Too big to lift: it is on a lead instead. (The Anti-Grav Grapple could carry it.)")
	_leash_t = 0.0
	_latched("reel" if lifted else "leash")
	return true


func _latched(next: String) -> void:
	state = next
	grabs += 1
	_play(SND_LATCH, 1.5)
	drone.set_meta("claw_holding", held.get("node"))
	if held.kind != "crystal" and held.kind != "package":
		_carry_hud(str(held.name) + (" (on a lead)" if next == "leash" else ""))
	if held.get("bubble", false):
		hum.play()


static func _half_height(n: Node) -> float:
	for c in n.get_children():
		if c is CollisionShape3D and c.shape != null:
			var s = c.shape
			var sc: float = c.global_transform.basis.get_scale().y
			if s is SphereShape3D:
				return s.radius * sc
			if s is BoxShape3D:
				return s.size.y * 0.5 * sc
			if s is CapsuleShape3D or s is CylinderShape3D:
				return s.height * 0.5 * sc
			return 0.25
	return 0.15


func _valid() -> bool:
	return not held.is_empty() and is_instance_valid(held.get("node"))


## Where the held thing's origin goes (under the drone, world down).
func _hang_point(from: Vector3) -> Vector3:
	var p = from + Vector3(0, -float(held.hang), 0)
	# Never through the floor: when the drone sits on the ground (too heavy
	# to lift off, or just landed) what it holds rests on the ground beside
	# the line instead of sinking in.
	if _floor_t <= 0.0 or absf(from.x - _floor_at.x) + absf(from.z - _floor_at.z) > 0.25:
		_floor_t = 0.1
		_floor_at = from
		var ex: Array[RID] = gun.exclude.duplicate()
		var hn = held.get("node")
		if hn is CollisionObject3D and is_instance_valid(hn):
			ex.append(hn.get_rid())
		var q = PhysicsRayQueryParameters3D.create(from + Vector3(0, 0.3, 0), from + Vector3(0, -float(held.hang) - 1.5, 0), 1, ex)
		q.collide_with_areas = false
		var hit = drone.get_world_3d().direct_space_state.intersect_ray(q)
		_floor_y = float(hit.position.y) if not hit.is_empty() else -1e9
	if p.y < _floor_y + 0.02:
		p.y = _floor_y + 0.02
	return p


func _target_pos() -> Vector3:
	if held.kind == "animal":
		return held.owner.claw_pos(held.index)
	return held.node.global_position


func _reel(delta: float) -> void:
	if not _valid():
		_clear()
		return
	var want = _hang_point(drone.global_position)
	match held.kind:
		"animal":
			var feet: Vector3 = held.feet
			feet = feet.move_toward(want, REEL_SPEED * delta)
			held.feet = feet
			held.owner.claw_hold(held.index, feet, 0.0)
			head_pos = feet
			if feet.distance_to(want) < 0.05:
				state = "hold"
		"crystal":
			var n: Node3D = held.node
			if n.collected:
				_clear()
				return
			n.global_position = n.global_position.move_toward(drone.global_position, REEL_SPEED * delta)
			head_pos = n.global_position
			if n.global_position.distance_to(drone.global_position) < 0.35:
				n._on_body_entered(drone)
				_clear()
		"package":
			var n: RigidBody3D = held.node
			var job = held.owner
			if not is_instance_valid(job) or job.state == "done" or job.state == "carrying":
				n.freeze = false
				_clear()
				return
			n.global_position = n.global_position.move_toward(want, REEL_SPEED * delta)
			head_pos = n.global_position
			if n.global_position.distance_to(want) < 0.1:
				n.freeze = false
				job.attach()         # the job's own rope takes it from here
				_clear()
		_:
			var n: Node3D = held.node
			n.global_position = n.global_position.move_toward(want, REEL_SPEED * delta)
			head_pos = n.global_position
			if n.global_position.distance_to(want) < 0.05:
				state = "hold"
	_weigh(0.5)


func _hold(_delta: float) -> void:
	if not _valid():
		_clear()
		return
	var want = _bump(_hang_point(drone.global_position))
	if held.kind == "animal":
		held.feet = want
		held.owner.claw_hold(held.index, want, 0.0)
	else:
		held.node.global_position = want
	head_pos = want
	_weigh(1.0)


## The load against the world. `want` is where it would hang; returns where
## it is shown. Floors are _hang_point()'s business (the load rests on them),
## so the probe is a little smaller than the load and only walls count.
func _bump(want: Vector3) -> Vector3:
	var r = clampf(float(held.get("rad", 0.0)), 0.0, 1.5) * 0.85
	if r < 0.12:
		return want
	var centre = want + Vector3(0, float(held.get("mid", 0.0)), 0)
	_probe.radius = r
	var q = PhysicsShapeQueryParameters3D.new()
	q.shape = _probe
	q.transform = Transform3D(Basis(), centre)
	q.collision_mask = 1
	q.collide_with_areas = false
	var ex: Array[RID] = gun.exclude.duplicate()
	var hn = held.get("node")
	if hn is CollisionObject3D and is_instance_valid(hn):
		ex.append(hn.get_rid())
	q.exclude = ex
	var hit = drone.get_world_3d().direct_space_state.get_rest_info(q)
	_probe.radius = 0.3
	if hit.is_empty():
		return want
	var n: Vector3 = hit.normal
	if n.y > 0.7:
		return want
	var depth = r - (centre - Vector3(hit.point)).dot(n)
	if depth <= 0.0:
		return want
	bumps += 1
	# A bump: the drone loses its speed into the wall at once (a spring alone
	# let a load at 5 m/s sail through), with a little bounce, and a spring
	# pushes out what is left. It is the load that hit, not the whoop: no
	# crash damage (drone.gd reads a sudden change of speed as an impact).
	var into = drone.linear_velocity.dot(n)
	if into < 0.0:
		drone.linear_velocity -= n * into * BUMP_BOUNCE
		if drone.get("last_velocity") is Vector3:
			drone.set("last_velocity", drone.linear_velocity)
	drone.apply_central_force(n * minf(depth * BUMP_STIFF, BUMP_MAX))
	return want + n * depth


## The carried weight, as a steady pull straight down on the drone.
func _weigh(scale: float) -> void:
	var m = float(held.get("mass", 0.0))
	carried_mass = m * (ANTIGRAV_FEEL if held.get("bubble", false) else FEEL) * scale
	if carried_mass > 0.0:
		drone.apply_central_force(Vector3(0, -carried_mass * drone.gravity, 0))


func _leash(delta: float) -> void:
	if not _valid():
		_clear()
		return
	var owner = held.owner
	var at: Vector3 = owner.claw_pos(held.index)
	var span = at - drone.global_position
	var d = span.length()
	head_pos = at
	if d > LEASH_SNAP:
		gun.toast("The line slipped off the %s." % str(held.name).to_lower())
		release()
		return
	_leash_t += delta
	var patience = float(held.get("breaks_free", 0.0))
	if patience > 0.0 and _leash_t > patience:
		gun.toast("The %s shakes the line off. It was never going to be led." % str(held.name).to_lower())
		release()
		return
	var stretch = maxf(d - LEASH, 0.0)
	var pull = clampf(stretch / 3.0, 0.0, 1.0)
	owner.claw_hold(held.index, drone.global_position, pull)
	carried_mass = 0.0
	if stretch > 0.0 and d > 0.01:
		# The taut line tugs the drone back toward the animal: firmer for a
		# heavier one, and always well inside the spare thrust.
		var dir = span / d                                   # drone -> animal
		var cap = clampf(0.25 + float(held.mass) * 0.06, 0.3, 0.8)
		var f = minf(stretch * LEASH_STIFF * (0.5 + float(held.mass) * 0.1), cap)
		var rel = drone.linear_velocity.dot(-dir)            # speed away from it
		f = minf(f + maxf(rel, 0.0) * 0.15, cap)
		drone.apply_central_force(dir * f)
		# Past the rope's give the line is simply a line: it holds. How much
		# of the drone's flight the other end can cancel out is how much
		# heavier it is - a cow anchors the drone where it stands, a chicken
		# is dragged along behind. (Without this a pilot could climb the full
		# eighteen metres to the snap on a cow that never left the field.)
		if stretch > LEASH_GIVE:
			var anchor = clampf(float(held.mass) / (float(held.mass) + LEASH_PULL), 0.0, 1.0)
			var out = drone.linear_velocity.dot(-dir)
			if out > 0.0:
				drone.linear_velocity += dir * out * anchor
			drone.global_position += dir * (stretch - LEASH_GIVE) * anchor * 0.25


## Let go of whatever is held. It keeps the drone's velocity.
func release() -> void:
	if held.is_empty():
		state = "idle"
		return
	var v = drone.linear_velocity
	var n = held.get("node")
	if is_instance_valid(n):
		match held.kind:
			"animal":
				held.owner.claw_released(held.index, v)
			"package":
				n.freeze = false
				n.linear_velocity = v
			"crystal":
				pass
			_:
				n.physics_interpolation_mode = held.get("interp", Node.PHYSICS_INTERPOLATION_MODE_INHERIT)
				if n is RigidBody3D:
					n.freeze = held.get("frozen", false)
					n.linear_velocity = v
					n.angular_velocity = Vector3.ZERO
				_exceptions.append([n, 0.5])
				if n.has_method("claw_released"):
					n.claw_released(drone, v)
		_play(SND_DROP, 1.4)
	_clear()


func _clear() -> void:
	held = {}
	carried_mass = 0.0
	state = "idle"
	drone.set_meta("claw_holding", null)
	_carry_hud("")
	hum.stop()
	bubble.visible = false
	bubble_light.light_energy = 0.0


func _carry_hud(item: String) -> void:
	var ui = get_tree().get_first_node_in_group("ui_hud") if is_inside_tree() else null
	if ui and ui.has_method("set_carrying"):
		ui.set_carrying("claw", item)


func _exit_tree() -> void:
	if held.is_empty() or not is_instance_valid(drone):
		return
	# Quitting to the menu takes the whole world down: what is held has left
	# the tree (or is about to), and letting go of it there made the animal
	# roar and the claw play its sounds into a scene that is gone (a page of
	# engine errors on the way out).
	var n = held.get("node")
	var w = drone.get("world")
	if (w is Node and (w as Node).is_queued_for_deletion()) or not is_instance_valid(n) \
			or not (n as Node).is_inside_tree() or not drone.is_inside_tree():
		held = {}
		carried_mass = 0.0
		state = "idle"
		return
	release()


# --- Drawing (every rendered frame, from the interpolated drone) --------------------

func _process(_delta: float) -> void:
	if state == "idle" or not is_instance_valid(drone):
		if line.visible:
			line.visible = false
			claw_mesh.visible = false
		return
	var top: Vector3 = drone.get_global_transform_interpolated().origin + Vector3(0, -0.14, 0)
	var end := head_pos
	var centre := head_pos         # middle of what is carried (the bubble)
	var size := 0.6                # bubble diameter
	if state == "hold" and _valid():
		# Glue what is carried to the drawn drone, not the last physics tick.
		var want = _hang_point(drone.get_global_transform_interpolated().origin)
		var hang := float(held.hang)
		if held.kind == "animal":
			end = held.owner.claw_pos(held.index)
			centre = want + Vector3(0, hang * 0.42, 0)
			size = hang * 1.1
		else:
			held.node.global_position = want
			end = want + Vector3(0, hang - HANG + 0.04, 0)
			centre = want
			size = (hang - HANG) * 2.5 + 0.2
	elif state == "leash" and _valid():
		end = held.owner.claw_pos(held.index)
	var span = end - top
	var length = span.length()
	if length < 0.02:
		line.visible = false
	else:
		var up = span / length
		var side = up.cross(Vector3.RIGHT)
		if side.length() < 0.1:
			side = up.cross(Vector3.FORWARD)
		side = side.normalized()
		var fwd = side.cross(up).normalized()
		line.global_transform = Transform3D(Basis(side, up * length, fwd), top + span * 0.5)
		line.visible = true
		claw_mesh.global_transform = Transform3D(Basis(side, up, fwd), end)
		claw_mesh.visible = true
	var show_bubble = held.get("bubble", false) and state == "hold" and _valid()
	bubble.visible = show_bubble
	if show_bubble:
		var wob = 1.0 + 0.04 * sin(Time.get_ticks_msec() * 0.006)
		bubble.global_transform = Transform3D(Basis.from_scale(Vector3(size, size * wob, size)), centre)
		bubble_light.global_position = centre
		bubble_light.light_energy = 1.6 * wob
	else:
		bubble_light.light_energy = 0.0
