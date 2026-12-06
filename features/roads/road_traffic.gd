extends Node3D
## Light traffic: a couple of pickups on Rochester Road (Main Street ->
## through the covered bridge -> the farm and beyond, and back) and a log
## truck between town and the mill. Kinematic: each vehicle is a baked mesh
## moved along a precomputed lane polyline; no physics body. When far from
## the drone it is hidden and only its distance along the route advances.
##
## A vehicle that touches the drone bumps it up and aside with a scripted
## velocity change (like the Cow Creek train): never a crash, never fatal,
## and never toward the river (the side with water near it is not used).

const Builder = preload("res://features/indoor/builder.gd")
const Props = preload("res://features/roads/road_props.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")

const SHOW_RANGE := 650.0
const KNOCK_COOLDOWN := 1.5
const KNOCK_COST := 3.0
const TURNAROUND := 9.0            # seconds hidden at each end of the route

var roads = null                   # roads.gd (for drone, toast)
var vehicles: Array = []
var knocks := 0
var stat_usec := 0
## Called with (vehicle_dict, point) when a round hits a vehicle (its hitbox
## is on the airsoft layer, so the drone never collides with it). Set by
## features/wanted; without it a hit just stops the vehicle for a moment.
var on_vehicle_hit: Callable

## routes: [{"pts": PackedVector3Array (lane centre, both directions are
## separate routes), "s": PackedFloat32Array, "speed": PackedFloat32Array,
## "kind": "pickup"/"log", "color"}]
func setup(owner_roads, routes: Array) -> void:
	roads = owner_roads
	var k = 0
	for r in routes:
		if r.pts.size() < 4:
			continue
		var v = Node3D.new()
		v.name = "%s_%d" % [r.kind, k]
		var b = Builder.new(v, null, 31 + k)
		Props.kinds(b)
		b.visibility_end = SHOW_RANGE
		var t = Transform3D(Basis(), Vector3.ZERO)
		var half = Vector3(2.7, 1.1, 1.0)
		if r.kind == "log":
			Props.log_truck(b, t, r.color, false)
			half = Vector3(6.5, 1.6, 1.3)
		elif r.kind == "car":
			Props.sedan(b, t, r.color, false, k % 2 == 1)
			half = Vector3(2.3, 0.8, 0.95)
		else:
			Props.pickup(b, t, r.color, false)
		b.finish()
		v.visible = false
		add_child(v)
		var vd = {"node": v, "route": r, "s": float(r.get("start", 0.0)) * r.s[r.s.size() - 1],
			"dir": 1.0 if k % 2 == 0 else -1.0, "wait": 0.0, "half": half, "cool": 0.0, "kind": r.kind, "hold": 0.0}
		vehicles.append(vd)
		var box = BoxShape3D.new()
		box.size = half * 2.0
		AirsoftBody.make(v, box, Transform3D(Basis(), Vector3(0, half.y, 0)), func(p, _f, _s): _hit(vd, p), "vehicle")
		k += 1


func _process(delta: float) -> void:
	if roads == null or vehicles.is_empty():
		return
	var t0 = Time.get_ticks_usec()
	var drone = roads.drone
	var dp = drone.global_position if is_instance_valid(drone) else Vector3(0, -1e6, 0)
	for v in vehicles:
		_drive(v, delta, dp, drone)
	stat_usec = Time.get_ticks_usec() - t0


func _drive(v: Dictionary, delta: float, dp: Vector3, drone) -> void:
	var r = v.route
	var s_arr: PackedFloat32Array = r.s
	var total = s_arr[s_arr.size() - 1]
	if v.wait > 0.0:
		v.wait -= delta
		v.node.visible = false
		return
	var i = clampi(s_arr.bsearch(v.s), 1, s_arr.size() - 1)
	var speed: float = r.speed[i]
	if v.hold > 0.0:
		v.hold -= delta     # stopped (hit by a round): the driver is out complaining
		speed = 0.0
	v.s += speed * delta * v.dir
	if v.s >= total or v.s <= 0.0:
		v.s = clampf(v.s, 0.0, total)
		v.dir = -v.dir
		v.wait = TURNAROUND
		v.node.visible = false
		return
	i = clampi(s_arr.bsearch(v.s), 1, s_arr.size() - 1)
	var f = clampf((v.s - s_arr[i - 1]) / maxf(s_arr[i] - s_arr[i - 1], 0.001), 0.0, 1.0)
	# Lane: the route stores the right-hand lane for dir +1; dir -1 uses the
	# mirrored offset stored alongside.
	var pa: Vector3
	var pb: Vector3
	if v.dir > 0.0:
		pa = r.pts[i - 1]
		pb = r.pts[i]
	else:
		pa = r.back[i - 1]
		pb = r.back[i]
	var p = pa.lerp(pb, f)
	var fwd = (pb - pa).normalized() * v.dir
	if fwd.length_squared() < 0.5:
		return
	var near = Vector2(p.x - dp.x, p.z - dp.z).length() < SHOW_RANGE
	v.node.visible = near
	if not near:
		return
	var side = Vector3(fwd.z, 0, -fwd.x).normalized()
	var up = side.cross(fwd).normalized()
	if up.y < 0.0:
		up = -up
	var x = fwd
	var z = x.cross(up).normalized()
	v.node.global_transform = Transform3D(Basis(x, up, z), p)
	v.cool = maxf(0.0, v.cool - delta)
	if v.cool <= 0.0 and drone != null and is_instance_valid(drone) and not drone.get("dead"):
		_check_bump(v, drone, speed)


func _check_bump(v: Dictionary, drone, speed: float) -> void:
	var lp: Vector3 = v.node.global_transform.affine_inverse() * drone.global_position
	var h: Vector3 = v.half
	var m = 0.25
	if absf(lp.x) > h.x + m or lp.y < -0.2 or lp.y > h.y * 2.0 + m or absf(lp.z) > h.z + m:
		return
	v.cool = KNOCK_COOLDOWN
	knocks += 1
	var bs = v.node.global_transform.basis
	var dpos: Vector3 = drone.global_position
	var side = bs.z * (1.0 if lp.z >= 0.0 else -1.0)
	side.y = 0.0
	side = side.normalized()
	# Never toward the river: pick a dry side, or go straight up.
	var dry = func(dir: Vector3) -> bool:
		var q = dpos + dir * 7.0
		return TQ.water_distance(q.x, q.z) > 6.0
	if not dry.call(side):
		side = -side if dry.call(-side) else Vector3.ZERO
	var fwd = bs.x.normalized()
	var vel = side * 4.5 + Vector3.UP * 4.0 + fwd * speed * 0.4
	if side == Vector3.ZERO:
		vel = Vector3.UP * 5.0
	drone.linear_velocity = vel
	if "last_velocity" in drone:
		drone.last_velocity = vel      # not an impact: no crash damage
	drone.global_position += Vector3.UP * 0.25 + side * 0.25
	if "power_cell" in drone:
		drone.power_cell = maxf(minf(drone.power_cell, 5.0), drone.power_cell - KNOCK_COST)
	if "shake" in drone:
		drone.shake = 0.3
	var shield = drone.get_node_or_null("shield_sound")
	if shield:
		shield.play()
	if roads.has_method("toast"):
		roads.toast("Bumped by a %s! -%d battery" % [{"log": "log truck", "car": "car"}.get(v.kind, "pickup"), int(KNOCK_COST)])


## Stop a vehicle where it is for `seconds` (features/wanted: it was shot).
func hold_vehicle(v: Dictionary, seconds: float) -> void:
	v.hold = maxf(float(v.get("hold", 0.0)), seconds)


func _hit(v: Dictionary, point: Vector3) -> void:
	if on_vehicle_hit.is_valid():
		on_vehicle_hit.call(v, point)
	else:
		hold_vehicle(v, 3.0)
