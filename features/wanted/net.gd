extends Node3D
## A slow, dodgeable capture net (deputies' launchers, the interceptor, the
## helicopter). It flies straight with a little drop, unfolds from a bundle
## to a ~1.8 m web in half a second, and asks the wanted manager what a hit
## means (net_hit(): tangle above 70 % power, capture below). Kinematic:
## a distance test against the drone each tick, no physics body.

const SPEED := 15.0
const DROP := 2.5             # m/s^2
const LIFE := 3.0
const R_START := 0.25
const R_FULL := 0.9

var velocity := Vector3.ZERO
var mgr = null                # wanted.gd
var drone: Node3D = null
var age := 0.0
var done := false
var mesh: MeshInstance3D

static var _mesh: Mesh
static var _mat: StandardMaterial3D


static func web_mesh() -> Mesh:
	if _mesh:
		return _mesh
	# A unit-radius octagonal web: rope rings and spokes as thin quads, with
	# orange floats on the rim.
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rope = Color(0.92, 0.9, 0.8)
	var w = 0.025
	var quad = func(a: Vector3, b: Vector3, col: Color):
		var d = (b - a).normalized()
		var s = d.cross(Vector3.BACK).normalized() * w
		for p in [a - s, b - s, b + s, a - s, b + s, a + s]:
			st.set_color(col)
			st.set_normal(Vector3.BACK)
			st.add_vertex(p)
	var n = 8
	for ring in [0.35, 0.68, 1.0]:
		for k in n:
			var a0 = k * TAU / n
			var a1 = (k + 1) * TAU / n
			quad.call(Vector3(cos(a0), sin(a0), 0) * ring, Vector3(cos(a1), sin(a1), 0) * ring, rope)
	for k in n:
		var a = k * TAU / n
		quad.call(Vector3.ZERO, Vector3(cos(a), sin(a), 0), rope)
		var c = Vector3(cos(a), sin(a), 0)
		var f = 0.06
		for p in [c + Vector3(-f, -f, 0), c + Vector3(f, -f, 0), c + Vector3(f, f, 0), c + Vector3(-f, -f, 0), c + Vector3(f, f, 0), c + Vector3(-f, f, 0)]:
			st.set_color(Color(1.0, 0.45, 0.1))
			st.set_normal(Vector3.BACK)
			st.add_vertex(p)
	_mesh = st.commit()
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.emission_enabled = true
	_mat.emission = Color(0.25, 0.22, 0.18)
	_mesh.surface_set_material(0, _mat)
	return _mesh


func _ready() -> void:
	top_level = true
	mesh = MeshInstance3D.new()
	mesh.mesh = web_mesh()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	_orient()


func _orient() -> void:
	var d = velocity.normalized()
	if d.length() < 0.5:
		return
	var up = Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT
	mesh.global_basis = Basis.looking_at(d, up).scaled(Vector3.ONE * radius())
	mesh.rotate_object_local(Vector3.BACK, age * 6.0)


func radius() -> float:
	return lerpf(R_START, R_FULL, smoothstep(0.0, 0.5, age))


func _physics_process(delta: float) -> void:
	if done:
		return
	age += delta
	velocity.y -= DROP * delta
	var from = global_position
	var to = from + velocity * delta
	global_position = to
	_orient()
	if is_instance_valid(drone):
		# Closest approach of the drone to this tick's path, inside the web.
		var seg = to - from
		var t = clampf((drone.global_position - from).dot(seg) / maxf(seg.length_squared(), 1e-6), 0.0, 1.0)
		if drone.global_position.distance_to(from + seg * t) < radius() * 0.8 + 0.06:
			done = true
			if mgr != null:
				mgr.net_hit(self)
			queue_free()
			return
	# Snagged on something solid.
	var q = PhysicsRayQueryParameters3D.create(from, to, 1)
	if is_instance_valid(drone):
		q.exclude = [drone.get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty() or age > LIFE:
		done = true
		var tw = create_tween()
		tw.tween_property(mesh, "scale", Vector3.ONE * 0.01, 0.4)
		tw.tween_callback(queue_free)
