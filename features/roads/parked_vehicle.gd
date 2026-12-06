extends Node3D
## A parked vehicle (roadside pickup / log truck, town driveway car, Main
## Street pickup) built as its own little node by road_props.gd parked(), so
## it can settle onto the ground it actually stands on.
##
## Every vehicle used to be baked into a merged mesh at a planned height
## (the road planner's height model, the town's terrain function, the site
## floor). The live ground differs: buildings flatten / raise the terrain
## around them (the Old House by the spawn pad lifts it ~1 m, burying the
## pickup out front), the Transvoxel surface is not the generator's surface,
## roads sit on top. So, once the drone is near and collision has streamed
## in, each wheel's contact point is ray-cast against the static ground (the
## vehicle's own body and moving things skipped), the vehicle is tilted to
## the best-fit plane of those contacts (capped) and lowered / raised until
## the lowest wheel touches: no wheel is buried, none floats more than the
## fit residual. Re-checked every few seconds while near (the town re-snaps
## its blocks, terrain gets dug).

const NEAR := 130.0               # settle when the camera / drone is this close
const RECHECK := 3.0              # s between checks once settled
const TOL := 0.02                 # m: smaller corrections are skipped
const MAX_SLOPE := 0.25           # tan of the steepest tilt accepted (~14 deg)
const RAY_UP := 2.2               # rays start this far above the current wheel
const RAY_DOWN := 4.0             # ... and reach this far below it

## Tyre contact points in the vehicle's own frame (y = 0 at the tyre bottom).
var wheels := PackedVector3Array()
var body: CollisionObject3D = null
var settled := false
## Last settle: per-wheel gap to the ground (m, + is above). Tests read it.
var gaps := PackedFloat32Array()
var _yaw_basis := Basis()
var _t := 0.0
## Stats (tests / cost report).
static var stat_settles := 0


func _ready() -> void:
	add_to_group("parked_vehicles")
	var b = global_transform.basis.orthonormalized()
	var fwd = b.x
	_yaw_basis = Basis(Vector3.UP, atan2(-fwd.z, fwd.x))
	_t = randf() * 0.5


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = RECHECK if settled else 0.7
	var cam = get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(global_position) > NEAR:
		return
	settle()


## Fits the vehicle to the ground under its wheels. False if the ground is
## not there yet (collision not streamed in).
func settle() -> bool:
	if wheels.is_empty() or not is_inside_tree():
		return false
	var space = get_world_3d().direct_space_state
	var o = global_position
	var hs = PackedFloat32Array()
	for w in wheels:
		var p = o + _yaw_basis * w
		var h = _ground(space, p.x, p.z, p.y + RAY_UP, p.y - RAY_DOWN)
		if is_nan(h):
			return false
		hs.append(h)
	# Best-fit plane h = a + sx * x + sz * z over the contacts (vehicle frame).
	var mean = 0.0
	for h in hs:
		mean += h
	mean /= hs.size()
	var nx = 0.0
	var dx = 0.0
	var nz = 0.0
	var dz = 0.0
	var cx = 0.0
	var cz = 0.0
	for w in wheels:
		cx += w.x
		cz += w.z
	cx /= wheels.size()
	cz /= wheels.size()
	for i in wheels.size():
		var lx = wheels[i].x - cx
		var lz = wheels[i].z - cz
		nx += (hs[i] - mean) * lx
		dx += lx * lx
		nz += (hs[i] - mean) * lz
		dz += lz * lz
	var sx = clampf(nx / dx, -MAX_SLOPE, MAX_SLOPE) if dx > 1e-4 else 0.0
	var sz = clampf(nz / dz, -MAX_SLOPE, MAX_SLOPE) if dz > 1e-4 else 0.0
	var ax = Vector3(1, sx, 0).normalized()
	var az = Vector3(0, sz, 1).normalized()
	var ay = az.cross(ax).normalized()
	az = ax.cross(ay).normalized()
	var tilt = _yaw_basis * Basis(ax, ay, az)
	# Lowest wheel touches: the origin height that buries no wheel.
	var oy = -INF
	for i in wheels.size():
		oy = maxf(oy, hs[i] - (tilt * wheels[i]).y)
	gaps.resize(wheels.size())
	for i in wheels.size():
		gaps[i] = oy + (tilt * wheels[i]).y - hs[i]
	var nxf = Transform3D(tilt, Vector3(o.x, oy, o.z))
	if not settled or absf(oy - o.y) > TOL or not nxf.basis.is_equal_approx(global_transform.basis):
		global_transform = nxf
		stat_settles += 1
	settled = true
	return true


## First static surface under (x, z) between top and bottom, skipping this
## vehicle, other parked vehicles, the drone and anything that moves.
func _ground(space: PhysicsDirectSpaceState3D, x: float, z: float, top: float, bottom: float) -> float:
	var ex: Array[RID] = []
	if body:
		ex.append(body.get_rid())
	for i in 8:
		var q = PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, bottom, z), 1)
		q.exclude = ex
		var hit = space.intersect_ray(q)
		if hit.is_empty():
			return NAN
		var c = hit.collider
		if c is RigidBody3D or c is CharacterBody3D or c is AnimatableBody3D or (c is Node and c.is_in_group("parked_vehicle_body")):
			ex.append(hit.rid)
			continue
		return hit.position.y
	return NAN
