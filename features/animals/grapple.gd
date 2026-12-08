extends RefCounted
## The grabber claw (features/combat/claw.gd) on an animal: the shared half.
##
## An animal script that can be grappled keeps one of these and implements:
##   claw_info(shape: int) -> Dictionary   {"name", "mass" (claw kg: the drone
##        is 0.22, the plain claw lifts 0.6, the Anti-Grav Grapple 10),
##        "hang" (m from the drone down to the feet while carried),
##        "breaks_free" (optional: seconds a LEASHED animal puts up with it)}
##   claw_pos(shape) -> Vector3            where the line attaches
##   claw_grabbed(shape, drone, lifted)    lifted = carried under the drone;
##                                         false = on a leash, feet on the ground
##   claw_hold(shape, p, pull)             every physics tick while held.
##        lifted: p is where the feet go. Leashed: p is the drone; walk after
##        it, and `pull` (0..1) says how hard the taut line drags.
##   claw_released(shape, velocity)
## `shape` is the shape index of the airsoft hitbox the claw hit (one sphere
## per animal in the herds), so it is the animal's index.
##
## In its per-animal update the script asks owns(i): if true it skips its own
## AI for that animal and takes the feet position from step(). After a
## release the animal falls to the ground under gravity and the AI resumes
## from wherever it landed; one that lands in the river, on a roof or out of
## the world is put back at `home`.

const SLACK := 2.2            # a leashed animal stops this far (flat) from the drone
const GRAVITY := 9.8
const SILLY_TIME := 5.0       # seconds on a roof before it hops off towards home

var index := -1               # the animal on the line (-1: none)
var lifted := false
var want := Vector3.ZERO
var pull := 0.0
var falling := -1             # the animal dropping after a release
var fall_v := Vector3.ZERO
var perch := -1               # landed on something that is not the ground
var perch_t := 0.0
var hops := 0
var moving := false           # set by step(): walking / being dragged
var heading := 0.0            # yaw (atan2(-x, -z) convention) while moving
var _fall_time := 0.0
var _ground := NAN
var _ground_t := 0.0


func active() -> bool:
	return index >= 0 or falling >= 0 or perch >= 0


func owns(i: int) -> bool:
	return i == index or i == falling


func grab(i: int, is_lifted: bool, at: Vector3) -> void:
	index = i
	lifted = is_lifted
	want = at
	pull = 0.0
	if falling == i:
		falling = -1
	if perch == i:
		perch = -1


func hold(p: Vector3, how_hard: float) -> void:
	want = p
	pull = how_hard


func release(velocity: Vector3) -> void:
	if index < 0:
		return
	if lifted:
		falling = index
		fall_v = velocity
		_fall_time = 0.0
		hops = 0
	index = -1
	moving = false


static func _ray(owner: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	var q = PhysicsRayQueryParameters3D.create(from, to, 1)
	q.collide_with_areas = false
	# Never the drone itself: an animal let go under a landed drone starts
	# its fall above it, and "landed on the drone" read as a roof.
	var m = owner.get("manager")
	var dr = m.get("drone") if m != null else null
	if dr is CollisionObject3D and is_instance_valid(dr):
		q.exclude = [(dr as CollisionObject3D).get_rid()]
	return owner.get_world_3d().direct_space_state.intersect_ray(q)


static func _in_river(owner: Node3D, p: Vector3) -> bool:
	var water = owner.get_tree().get_first_node_in_group("river_water")
	if water == null or not ("WATER_Y" in water):
		return false
	return p.y < water.WATER_Y - 0.25 and p.y > water.WATER_Y - 8.0 and not water.in_hole(p.x, p.z)


## The feet position of animal i this tick (call only when owns(i)).
## `home` is where to put it back if it ends up somewhere impossible.
func step(owner: Node3D, i: int, feet: Vector3, delta: float, walk_speed: float, home: Vector3) -> Vector3:
	moving = false
	if i == index:
		if lifted:
			return want
		# On the leash: amble after the drone, dragged when the line is taut.
		var to = want - feet
		to.y = 0.0
		var d = to.length()
		if d > SLACK:
			var sp = walk_speed + pull * 5.0
			var dir = to / d
			feet += dir * minf(sp * delta, d - SLACK)
			moving = true
			heading = atan2(-dir.x, -dir.z)
		_ground_t -= delta
		if _ground_t <= 0.0 or moving:
			_ground_t = 0.25
			var hit = _ray(owner, feet + Vector3(0, 1.5, 0), feet + Vector3(0, -6.0, 0))
			_ground = hit.position.y if not hit.is_empty() else NAN
		if not is_nan(_ground):
			feet.y = move_toward(feet.y, _ground, delta * 6.0)
		return feet
	if i != falling:
		return feet
	# Dropped: fall, land, carry on.
	_fall_time += delta
	fall_v.y -= GRAVITY * delta
	fall_v.x *= exp(-delta * 1.5)
	fall_v.z *= exp(-delta * 1.5)
	var next = feet + fall_v * delta
	if _in_river(owner, next) or next.y < home.y - 120.0 or _fall_time > 8.0:
		falling = -1
		perch = -1
		return home          # fished out and put back with the others
	var hit = _ray(owner, feet + Vector3(0, 0.3, 0), next + Vector3(0, -0.05, 0))
	if hit.is_empty():
		return next
	falling = -1
	var c = hit.collider
	var on_ground = c is Node and (String(c.name).begins_with("VoxelLodTerrain") or absf(hit.position.y - home.y) < 2.5)
	if not on_ground and hops < 3:
		perch = i
		perch_t = SILLY_TIME
	else:
		perch = -1
		if not on_ground:
			return home
	return hit.position


## Call once a tick for the script as a whole: an animal left on a roof hops
## off towards home after a while. Returns true on the tick it jumps (i = perch
## before the call), so the script can make a noise.
func perch_step(delta: float, feet: Vector3, home: Vector3) -> bool:
	if perch < 0:
		return false
	perch_t -= delta
	if perch_t > 0.0:
		return false
	var to = home - feet
	to.y = 0.0
	var dir = to.normalized() if to.length() > 0.5 else Vector3.FORWARD
	falling = perch
	perch = -1
	hops += 1
	fall_v = dir * 3.5 + Vector3(0, 3.0, 0)
	_fall_time = 0.0
	return true
