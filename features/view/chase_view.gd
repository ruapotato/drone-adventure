extends Node
## Third-person view: a camera just behind the drone, instead of the FPV feed.
## FPV stays the default. V / (Y) switches while flying, or Settings > Graphics.
##
## Only the picture changes. The FPV camera (drone.camera) keeps riding on the
## drone and is still what every weapon aims along, so flying, aiming and
## hitting are the same in both views; the crosshair is drawn where the shot
## really goes (aim_point()). The corner picture swaps to the FPV feed.
##
## Whenever the drone's own camera would be the one on screen, this one takes
## its place; any other camera (menus, cutscenes) is left alone.

const BACK := 0.55            # metres behind the drone
const UP := 0.17
const TILT_KEPT := 0.55       # share of the FPV camera's upward tilt this one keeps, so the drone sits low and the ground stays in view
const FOLLOW := 16.0          # how fast it swings round behind a turn (1/s)
const RADIUS := 0.07          # kept clear of walls and the ground
const AIM_FAR := 60.0
## The whoop's body, battery and gun: hidden from the FPV camera, so its
## cull_mask can't be copied as it is.
const BODY_LAYER: int = preload("res://features/parts/drone_look.gd").BODY_LAYER

var drone
var cam: Camera3D
var on := false
var _q := Quaternion.IDENTITY
var _dist := 1.0              # 0..1 of the way out from the drone (walls pull it in)
var _fresh := true
var _cast := PhysicsShapeQueryParameters3D.new()
var _base_tilt := 0.0


## The view a drone's pilot is looking through, for code that needs to know.
static func of(d) -> Node:
	return d.get_node_or_null("chase_view") if is_instance_valid(d) else null


func setup(d) -> void:
	drone = d
	name = "chase_view"
	process_priority = 90         # after everything that moves the drone this frame
	_base_tilt = d.camera.rotation.x
	cam = Camera3D.new()
	cam.name = "chase_camera"
	cam.top_level = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	var s = SphereShape3D.new()
	s.radius = RADIUS
	_cast.shape = s
	_cast.collision_mask = 1
	_cast.collide_with_areas = false
	_cast.exclude = [d.get_rid()]
	var fe = get_node_or_null("/root/Frontend")
	if fe != null:
		on = bool(fe.get_setting("view", "third_person"))
		fe.settings_changed.connect(_on_setting)


func _on_setting(section: String, key: String) -> void:
	if section == "view" and key in ["third_person", ""]:
		on = bool(get_node("/root/Frontend").get_setting("view", "third_person"))


## True while the third-person picture is the one on screen.
func active() -> bool:
	return cam != null and cam.current


func toggle() -> void:
	on = not on
	var fe = get_node_or_null("/root/Frontend")
	if fe != null:
		fe.set_setting("view", "third_person", on)
	if drone.gun != null:
		drone.gun.toast("Third-person view" if on else "FPV view", 1.5)


func _process(delta: float) -> void:
	if not is_instance_valid(drone) or not drone.is_inside_tree():
		return
	var fpv: Camera3D = drone.camera
	if on and fpv.current:
		cam.make_current()
		_fresh = true
	elif not on and cam.current:
		fpv.make_current()
	if not cam.current:
		return
	cam.fov = fpv.fov
	cam.near = fpv.near
	cam.far = fpv.far
	cam.cull_mask = fpv.cull_mask | BODY_LAYER
	cam.attributes = fpv.attributes
	cam.environment = fpv.environment
	var xf: Transform3D = drone.get_global_transform_interpolated()
	var tilt = fpv.rotation.x - _base_tilt * (1.0 - TILT_KEPT)
	var want = (xf.basis.orthonormalized() * Basis(Vector3.RIGHT, tilt)).get_rotation_quaternion()
	_q = want if _fresh else _q.slerp(want, 1.0 - exp(-FOLLOW * delta)).normalized()
	var b = Basis(_q)
	var out = b.z * BACK + b.y * UP
	if drone.weckingball_skin.visible:
		out *= 1.6
	# Pulled in at once by a wall, eased back out after it.
	_cast.transform = Transform3D(Basis.IDENTITY, xf.origin)
	_cast.motion = out
	var free = drone.get_world_3d().direct_space_state.cast_motion(_cast)
	var k = free[0] if not free.is_empty() else 1.0
	_dist = k if _fresh or k < _dist else lerpf(_dist, k, 1.0 - exp(-6.0 * delta))
	cam.global_transform = Transform3D(b, xf.origin + out * _dist)
	_fresh = false


## Where the drone's gun points, on this screen. (The FPV camera's middle, a
## good way out: near enough to where rounds go at any range.)
func aim_point(fallback: Vector2) -> Vector2:
	if not active():
		return fallback
	var x: Transform3D = drone.camera.get_global_transform_interpolated()
	var p = x.origin - x.basis.z.normalized() * AIM_FAR
	return fallback if cam.is_position_behind(p) else cam.unproject_position(p)
