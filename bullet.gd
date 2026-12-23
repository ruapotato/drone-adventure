extends Node3D
const HiveDig = preload("res://features/hive/hive_dig.gd")
## One gun round: a fast, ray-stepped projectile (no physics body).
##
## Every physics tick it sweeps a ray from where it was to where it will be,
## plus a small sphere sweep that only counts "targets" (UFOs, crows, balloons,
## dogs, boss parts...), so small fast things are hittable without the round
## snagging on the ground it skims over. The drone that fired it (and anything
## parented to it) is excluded from both, so a round can never hit its shooter.
##
## Normal rounds damage through world.hurt() and dig terrain; add_mode rounds
## (the land-making gun) lob under gravity and add crystal terrain where they land.

const ImpactFx = preload("res://features/combat/impact_fx.gd")
## Airsoft targets (people, windows, cars, breakable props, responders) live on
## their own collision layer so they never block the drone; rounds see them.
## Any body with airsoft_hit(point, from_pos, shape) is a target and is told
## about the hit; every normal-round impact is also reported to the group
## "wanted" (features/wanted) as on_round_impact(body, point, drone).
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const RAY_MASK := 1 | AirsoftBody.LAYER

var add_mode := false
## Set by the gun before add_child().
var drone: Node3D
var world: Node
var velocity := Vector3.ZERO
var damage := 1.2
var dig_radius := 1.2
var add_radius := 1.5
var hit_radius := 0.25
var gravity := 0.0
var max_range := 160.0
## Shooter's collision objects (RIDs) - never hit.
var exclude: Array[RID] = []
## Visual only: the tracer starts at the gun's muzzle and converges onto the
## true (camera-centred) path over the first few metres.
var muzzle_offset := Vector3.ZERO
const CONVERGE_DIST := 6.0
const CONVERGE_OUTSIDE := 12.0
const TRACER_LEN := 3.5
## Called on a hit with (body, point, killed).
var on_hit: Callable

var travelled := 0.0
var true_pos := Vector3.ZERO
var _fired_at := Vector3.ZERO
var done := false
var tracer: MeshInstance3D
var head: MeshInstance3D

static var _tracer_mesh: Mesh
static var _head_mesh: Mesh
static var _mat_normal: StandardMaterial3D
static var _mat_add: StandardMaterial3D

static func _make_mat(c: Color, energy: float) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _init_shared():
	if _tracer_mesh:
		return
	var cyl = CylinderMesh.new()
	cyl.top_radius = 0.004
	cyl.bottom_radius = 0.02
	cyl.height = 1.0
	cyl.radial_segments = 6
	cyl.rings = 1
	_tracer_mesh = cyl
	var s = SphereMesh.new()
	s.radius = 0.035
	s.height = 0.07
	s.radial_segments = 8
	s.rings = 4
	_head_mesh = s
	_mat_normal = _make_mat(Color(1.0, 0.7, 0.25, 1.0), 10.0)
	_mat_add = _make_mat(Color(0.3, 1.0, 0.35, 0.9), 6.0)

func _ready():
	_init_shared()
	top_level = true
	true_pos = global_position
	_fired_at = true_pos
	var mat = _mat_add if add_mode else _mat_normal
	tracer = MeshInstance3D.new()
	tracer.mesh = _tracer_mesh
	tracer.material_override = mat
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tracer.visible = false
	add_child(tracer)
	head = MeshInstance3D.new()
	head.mesh = _head_mesh
	head.material_override = mat
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if add_mode:
		head.scale = Vector3.ONE * 2.5
	add_child(head)
	_place_visuals()

func _physics_process(delta):
	if done:
		return
	velocity.y -= gravity * delta
	var from = true_pos
	var to = from + velocity * delta
	var hit = _sweep(from, to)
	if not hit.is_empty():
		true_pos = hit.position
		travelled += from.distance_to(true_pos)
		_place_visuals()
		_impact(hit)
		return
	true_pos = to
	travelled += from.distance_to(to)
	_place_visuals()
	if travelled > max_range:
		queue_free()

func _place_visuals():
	var outside = _from_outside()
	var p = true_pos + _visual_offset(travelled, outside)
	global_position = p
	var dir = velocity.normalized()
	if dir.length() < 0.5:
		return
	# Keep the tail (and the glowing head) out of the lens for the first
	# half metre, or it smears across the whole FPV view.
	# (Seen from outside, it starts at the drone itself.)
	head.visible = travelled > (0.05 if outside else 0.8)
	var length = min(TRACER_LEN, travelled if outside else travelled - 0.6)
	if length < 0.05:
		tracer.visible = false
		return
	tracer.visible = true
	# Cylinder runs along local Y: point it back along the path.
	var up = -dir
	var side = up.cross(Vector3.UP)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	var fwd = side.cross(up).normalized()
	# Grow with distance from the viewer so a far tracer stays a couple of
	# pixels wide instead of vanishing.
	var w = 1.0
	var cam = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam:
		w = clamp(cam.global_position.distance_to(p) / 6.0, 1.0, 12.0)
		if not add_mode:
			# (Beside the drone itself the full-size glow would be as big as the drone.)
			head.scale = Vector3.ONE * w * (clampf(travelled / 8.0, 0.25, 1.0) if outside else 1.0)
	if outside:
		# The tail end keeps to the drone longer than the head does.
		var tail = true_pos - dir * length + _visual_offset(travelled - length, true)
		up = (tail - p) / length
		tracer.global_transform = Transform3D(Basis(side * w, up * length, fwd * w), (p + tail) * 0.5)
		return
	tracer.global_transform = Transform3D(Basis(side * w, up * length, fwd * w), p - dir * length * 0.5)

## How far off its true path a round is drawn, `dist` metres out: at the muzzle
## to begin with, on the true path from CONVERGE_DIST
## (from outside: CONVERGE_OUTSIDE) on. A round does not carry
## the drone's sideways speed, so seen from outside (where the drone is in the
## picture) the muzzle is wherever the drone has got to since.
func _visual_offset(dist: float, outside: bool) -> Vector3:
	var off = muzzle_offset
	if outside:
		off += drone.get_global_transform_interpolated().origin - _fired_at
		var far = clampf(dist / CONVERGE_OUTSIDE, 0.0, 1.0)
		return off * (1.0 - far * far)
	return off * clampf(1.0 - dist / CONVERGE_DIST, 0.0, 1.0)

func _process(_delta):
	# Between physics ticks, only while it is still tied to the drone on screen.
	if not done and travelled < CONVERGE_OUTSIDE + TRACER_LEN and _from_outside():
		_place_visuals()

## Is the player watching this round from outside the drone that fired it
## (third-person view)?
func _from_outside() -> bool:
	if not is_inside_tree() or not is_instance_valid(drone):
		return false
	var cam = get_viewport().get_camera_3d()
	return cam != null and cam != drone.get("camera")

func _query_ray(from: Vector3, to: Vector3) -> Dictionary:
	var q = PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, exclude)
	q.collide_with_areas = false
	q.hit_from_inside = false
	return get_world_3d().direct_space_state.intersect_ray(q)

# Sphere sweep that only reports targets. Non-target blockers (the ground it
# is skimming) get excluded and the sweep retried.
func _query_target(from: Vector3, to: Vector3) -> Dictionary:
	var space = get_world_3d().direct_space_state
	var sphere = SphereShape3D.new()
	sphere.radius = hit_radius
	var q = PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.collision_mask = RAY_MASK
	q.collide_with_areas = false
	q.motion = to - from
	var ex: Array[RID] = exclude.duplicate()
	for attempt in 4:
		q.exclude = ex
		q.transform = Transform3D(Basis.IDENTITY, from)
		var frac = space.cast_motion(q)
		if frac.is_empty() or frac[1] >= 1.0:
			return {}
		q.transform = Transform3D(Basis.IDENTITY, from + q.motion * frac[1])
		var info = space.get_rest_info(q)
		if info.is_empty():
			return {}
		var body = instance_from_id(info.collider_id)
		if body and is_target(body):
			return {"position": info.point, "normal": info.normal, "collider": body, "fraction": frac[1], "shape": info.shape}
		ex.append(info.rid)
	return {}

func _sweep(from: Vector3, to: Vector3) -> Dictionary:
	var hit = _query_ray(from, to)
	if add_mode:
		return hit
	var t = _query_target(from, to)
	if t.is_empty():
		return hit
	if hit.is_empty() or from.distance_to(hit.position) > from.distance_to(from.lerp(to, t.fraction)):
		return t
	return hit

static func is_target(body: Object) -> bool:
	if not (body is Node):
		return false
	if body.has_method("airsoft_hit"):
		return true
	var n = String(body.name)
	if "ufo" in n or "crow" in n or "weak_point" in n or "crystal" in n:
		return true
	if n == "top_balloon" or n == "dog":
		return true
	return "life" in body

static func is_terrain(body: Object) -> bool:
	return body is Node and String(body.name).begins_with("VoxelLodTerrain")

func _impact(hit: Dictionary):
	done = true
	var body = hit.collider
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.get("normal", -velocity.normalized())
	if normal.length() < 0.5:
		normal = -velocity.normalized()
	var tutorial = drone == null or drone.tutorial_mode
	var killed = false
	var target = false
	var dug = false
	if add_mode:
		if not tutorial and "dirt_vt" in world:
			HiveDig.add(world, point, add_radius)
		ImpactFx.spawn(world, point, normal, "add", velocity.normalized())
	else:
		target = is_target(body)
		if body and is_instance_valid(body) and body.has_method("airsoft_hit"):
			body.airsoft_hit(point, drone.global_position if is_instance_valid(drone) else point - velocity.normalized() * 10.0, int(hit.get("shape", 0)))
		elif body and is_instance_valid(body) and world.has_method("hurt"):
			world.hurt(body, damage)
			killed = _is_dead(body)
		if is_terrain(body) and not tutorial and "dirt_vt" in world:
			# Carves the merged terrain; digging into a crystal vein knocks a crystal out.
			HiveDig.dig(world, point, dig_radius)
			dug = true
		var kind = "target" if target else ("dig" if dug else "solid")
		ImpactFx.spawn(world, point, normal, kind, velocity.normalized())
		if is_inside_tree():
			get_tree().call_group("wanted", "on_round_impact", body, point, drone)
	if on_hit.is_valid():
		on_hit.call(body, point, target, killed)
	queue_free()

static func _is_dead(body: Object) -> bool:
	if not is_instance_valid(body):
		return true
	if String(body.name) == "mini_ufo" and body.get_parent() and "life" in body.get_parent():
		return body.get_parent().life <= 0
	if "crow" in String(body.name):
		return not body.visible
	if "life" in body and not ("part_kind" in body):
		var l = body.get("life")
		return (l is float or l is int) and l <= 0
	return false
