extends Node3D
## Light traffic: a couple of pickups on Rochester Road (Main Street ->
## through the covered bridge -> the farm and beyond, and back), a log
## truck between town and the mill, and cars on Sutherlin's streets (most
## on Central Ave). Kinematic: each vehicle is a baked mesh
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
const SOLID_RANGE := 45.0          # the landing deck is only solid this near the drone
const RIDE_ABOVE := 0.6            # carried along this far above a deck
const RIDE_MARGIN := 0.3
## Solid boxes per kind, [size, centre] in the vehicle frame (+x forward,
## tyres on y = 0): the same boxes road_props.gd draws.
const DECKS := {
	"pickup": [[Vector3(5.2, 0.7, 1.9), Vector3(0, 0.8, 0)], [Vector3(1.8, 0.8, 1.8), Vector3(0.2, 1.55, 0)]],
	"car": [[Vector3(4.5, 0.62, 1.78), Vector3(0, 0.62, 0)], [Vector3(2.2, 0.6, 1.62), Vector3(-0.15, 1.22, 0)]],
	"wagon": [[Vector3(4.5, 0.62, 1.78), Vector3(0, 0.62, 0)], [Vector3(2.9, 0.6, 1.62), Vector3(-0.55, 1.22, 0)]],
	"log": [[Vector3(2.6, 1.9, 2.4), Vector3(4.2, 1.75, 0)], [Vector3(1.6, 1.0, 2.2), Vector3(5.9, 1.3, 0)],
		[Vector3(10.5, 0.35, 1.2), Vector3(-1.2, 0.95, 0)], [Vector3(8.0, 0.6, 0.6), Vector3(-1.6, 1.5, -0.6)],
		[Vector3(8.0, 0.6, 0.6), Vector3(-1.6, 1.5, 0.6)], [Vector3(8.0, 0.6, 0.6), Vector3(-1.6, 2.1, 0)]],
}

var roads = null                   # roads.gd (for drone, toast)
var vehicles: Array = []
var knocks := 0
var rides := 0
const KIND_NAMES := {"log": "log truck", "car": "car", "wagon": "car"}
var stat_usec := 0
## Called with (vehicle_dict, point) when a round hits a vehicle (its hitbox
## is on the airsoft layer, so the drone never collides with it). Set by
## features/wanted; without it a hit just stops the vehicle for a moment.
var on_vehicle_hit: Callable

## routes: [{"pts": PackedVector3Array (lane centre, both directions are
## separate routes), "s": PackedFloat32Array, "speed": PackedFloat32Array,
## "kind": "pickup" / "car" / "wagon" / "log", "color"}]
##
## Drawing: every vehicle of one kind and colour shares a MultiMesh (a
## handful of draw calls for all the traffic); each vehicle keeps a plain
## Node3D for its transform and airsoft hitbox. Smooth turns: the lanes are
## smoothed curves (roads.gd _lane), a vehicle's heading is the chord between
## its rear and front axle points on the lane (a long log truck swings
## through a turn instead of snapping at every lane vertex), and its basis
## is slerped toward that, frame by frame (it moves in _process, so it is
## drawn from the same transform it is updated to: no physics-tick steps).
func setup(owner_roads, routes: Array) -> void:
	roads = owner_roads
	var k = 0
	var groups = {}
	for r in routes:
		if r.pts.size() < 4:
			continue
		var v = Node3D.new()
		v.name = "%s_%d" % [r.kind, k]
		var half = Vector3(2.7, 1.1, 1.0)
		var axle = 1.7
		if r.kind == "log":
			half = Vector3(6.5, 1.6, 1.3)
			axle = 4.6
		elif r.kind == "car" or r.kind == "wagon":
			half = Vector3(2.3, 0.8, 0.95)
			axle = 1.4
		var key = "%s_%s" % [r.kind, (r.color as Color).to_html(false)]
		if not groups.has(key):
			groups[key] = {"kind": r.kind, "color": r.color, "members": []}
		v.visible = false
		add_child(v)
		var vd = {"node": v, "route": r, "s": float(r.get("start", 0.0)) * r.s[r.s.size() - 1],
			"dir": 1.0 if k % 2 == 0 else -1.0, "wait": 0.0, "half": half, "cool": 0.0, "kind": r.kind, "hold": 0.0,
			"axle": axle, "basis": Basis(), "fresh": true, "group": key, "slot": groups[key].members.size(), "shown": false}
		groups[key].members.append(vd)
		vehicles.append(vd)
		var box = BoxShape3D.new()
		box.size = half * 2.0
		var hb = AirsoftBody.make(v, box, Transform3D(Basis(), Vector3(0, half.y, 0)), func(p, _f, _s): _hit(vd, p), "vehicle")
		# Paintballs: the splat rides along, and the driver brakes to look.
		hb.on_paint = func(p, _n, c, _s):
			AirsoftBody.add_blob(vd.node, p, c, 10, 0.45)
			hold_vehicle(vd, 1.5)
		# The landing deck: a body the drone can set down on. It is moved once
		# a physics tick and is only solid near the drone; a drone on it is
		# carried along by _physics_process below.
		var deck = StaticBody3D.new()
		deck.name = "deck"
		deck.top_level = true
		deck.collision_layer = 0
		deck.collision_mask = 0
		var boxes: Array = DECKS.get(r.kind, DECKS.pickup)
		var lo = Vector3(1e6, 1e6, 1e6)
		var hi = -lo
		for bx in boxes:
			var cs = CollisionShape3D.new()
			var sh = BoxShape3D.new()
			sh.size = bx[0]
			cs.shape = sh
			cs.position = bx[1]
			deck.add_child(cs)
			lo = lo.min(bx[1] - bx[0] * 0.5)
			hi = hi.max(bx[1] + bx[0] * 0.5)
		v.add_child(deck)
		vd["deck"] = deck
		vd["boxes"] = boxes
		vd["lo"] = lo
		vd["hi"] = hi
		vd["solid"] = false
		vd["riding"] = false
		vd["ride_t"] = 0.0
		vd["pxf"] = Transform3D()
		vd["pxf_ok"] = false
		k += 1
	# One MultiMesh per mesh surface per kind + colour.
	var gi = 0
	for key in groups:
		var g = groups[key]
		var tmp = Node3D.new()
		var b = Builder.new(tmp, null, 31 + gi)
		Props.kinds(b)
		b.visibility_end = SHOW_RANGE
		var t = Transform3D(Basis(), Vector3.ZERO)
		match g.kind:
			"log":
				Props.log_truck(b, t, g.color, false)
			"car":
				Props.sedan(b, t, g.color, false, false)
			"wagon":
				Props.sedan(b, t, g.color, false, true)
			_:
				Props.pickup(b, t, g.color, false)
		b.finish()
		g["mms"] = []
		for c in tmp.get_children():
			if not (c is MeshInstance3D):
				continue
			var mm = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = c.mesh
			mm.instance_count = g.members.size()
			for i in g.members.size():
				mm.set_instance_transform(i, HIDDEN)
			var mi = MultiMeshInstance3D.new()
			mi.name = "mm_%s_%s" % [key, c.name]
			mi.multimesh = mm
			mi.cast_shadow = c.cast_shadow
			mi.custom_aabb = AABB(Vector3(-4000, -500, -4000), Vector3(8000, 1500, 8000))
			add_child(mi)
			g.mms.append(mm)
		tmp.free()
		gi += 1
	_groups = groups


var HIDDEN := Transform3D(Basis.from_scale(Vector3(0.0001, 0.0001, 0.0001)), Vector3(0, -2000, 0))
var _groups := {}


func _process(delta: float) -> void:
	if roads == null or vehicles.is_empty():
		return
	var t0 = Time.get_ticks_usec()
	var drone = roads.drone
	var dp = drone.global_position if is_instance_valid(drone) else Vector3(0, -1e6, 0)
	if not _ends_checked and roads.has_method("is_ready") and roads.is_ready():
		_ends_checked = true
		_trim_ends()
	for v in vehicles:
		_drive(v, delta, dp, drone)
	stat_usec = Time.get_ticks_usec() - t0


var _ends_checked := false
const END_ZONE := 90.0             # a parked vehicle this near a route's end shortens the route
const END_GAP := 9.5               # ... to stop this far (plus the vehicle's half length) short of it

## A route that ends where something is parked on its lane (the mill road
## ends in the yard, right through the parked log truck: the traffic truck
## drove through it, and it swept a rider off the logs) turns round short of
## it. Once, when every road chunk and its parked vehicles exist.
func _trim_ends() -> void:
	var parked = get_tree().get_nodes_in_group("parked_vehicles")
	for v in vehicles:
		var r = v.route
		var s_arr: PackedFloat32Array = r.s
		var n = s_arr.size()
		var total: float = s_arr[n - 1]
		var lo := 0.0
		var hi := total
		for pv in parked:
			if not (pv is Node3D) or not is_instance_valid(pv):
				continue
			var pp: Vector3 = (pv as Node3D).global_position
			for lane in [r.pts, r.back]:
				var near_start = Vector2(lane[0].x - pp.x, lane[0].z - pp.z).length() < END_ZONE + 10.0
				var near_end = Vector2(lane[n - 1].x - pp.x, lane[n - 1].z - pp.z).length() < END_ZONE + 10.0
				if not near_start and not near_end:
					continue
				# (Lanes are resampled to about a metre: only the two end zones are walked.)
				var k1 = mini(s_arr.bsearch(END_ZONE) + 1, n)
				var k2 = maxi(s_arr.bsearch(total - END_ZONE) - 1, k1)
				for i in range(0, k1) + range(k2, n):
					if Vector2(lane[i].x - pp.x, lane[i].z - pp.z).length() < float(v.half.z) + 1.4:
						if s_arr[i] > total * 0.5:
							hi = minf(hi, s_arr[i] - float(v.half.x) - END_GAP)
						else:
							lo = maxf(lo, s_arr[i] + float(v.half.x) + END_GAP)
		if hi - lo > 60.0:
			v["s_lo"] = lo
			v["s_hi"] = hi
			v.s = clampf(v.s, lo + 0.5, hi - 0.5)


## A point on a lane polyline at distance s (clamped to its ends).
static func _at(pts: PackedVector3Array, s_arr: PackedFloat32Array, s: float) -> Vector3:
	var n = s_arr.size()
	if s <= 0.0:
		return pts[0]
	if s >= s_arr[n - 1]:
		return pts[n - 1]
	var i = clampi(s_arr.bsearch(s), 1, n - 1)
	var f = clampf((s - s_arr[i - 1]) / maxf(s_arr[i] - s_arr[i - 1], 0.001), 0.0, 1.0)
	return pts[i - 1].lerp(pts[i], f)


## Height of the vehicle's top surface under local point lp (the deck the
## drone would land on there); -1 outside the footprint.
func _top_at(v: Dictionary, lp: Vector3, margin: float) -> float:
	var top := -1.0
	for bx in v.boxes:
		var hs: Vector3 = bx[0] * 0.5
		var c: Vector3 = bx[1]
		if absf(lp.x - c.x) <= hs.x + margin and absf(lp.z - c.z) <= hs.z + margin:
			top = maxf(top, c.y + hs.y)
	return top


## The deck the drone is on or just above at local point lp: the highest top
## surface under it, ignoring anything taller that merely stands next to it
## (the cab beside the bed, the logs beside the trailer deck: with _top_at a
## drone set down within `margin` of the cab was "below the roof", so it was
## not carried and the truck knocked it off). -1: not over the vehicle.
func _deck_under(v: Dictionary, lp: Vector3, margin: float) -> float:
	var top := -1.0
	for bx in v.boxes:
		var hs: Vector3 = bx[0] * 0.5
		var c: Vector3 = bx[1]
		if absf(lp.x - c.x) <= hs.x + margin and absf(lp.z - c.z) <= hs.z + margin:
			var t: float = c.y + hs.y
			if t <= lp.y + 0.15:
				top = maxf(top, t)
	return top


func _set_solid(v: Dictionary, on: bool) -> void:
	if v.solid == on:
		return
	v.solid = on
	v.deck.collision_layer = 1 if on else 0
	v.pxf_ok = false


func _end_ride(v: Dictionary, drone, vel: Vector3) -> void:
	if not v.riding:
		return
	v.riding = false
	v.ride_t = 0.0
	if drone != null and is_instance_valid(drone):
		# Back in the world's frame: the drone keeps the vehicle's speed.
		drone.linear_velocity += vel
		if "last_velocity" in drone:
			drone.last_velocity += vel


## Landing and riding. The deck follows the vehicle once a tick. While the
## drone is on (or just above) a deck it lives in the vehicle's frame: it is
## moved by exactly what the vehicle moved, and its velocity is relative to
## the vehicle, so it can sit still on a truck doing 30 mph and a landing
## at matched speed is a soft one.
func _physics_process(delta: float) -> void:
	if roads == null:
		return
	var drone = roads.drone
	var ok = drone != null and is_instance_valid(drone) and not drone.get("dead")
	for v in vehicles:
		if not v.shown or not ok:
			if v.riding:
				_end_ride(v, drone, v.get("vel", Vector3.ZERO))
			_set_solid(v, false)
			continue
		var xf: Transform3D = v.node.global_transform
		var dpos: Vector3 = drone.global_position
		if xf.origin.distance_squared_to(dpos) > SOLID_RANGE * SOLID_RANGE:
			if v.riding:
				_end_ride(v, drone, v.get("vel", Vector3.ZERO))
			_set_solid(v, false)
			continue
		var step = xf * (v.pxf as Transform3D).affine_inverse() if v.pxf_ok else Transform3D()
		v.pxf = xf
		v.pxf_ok = true
		v.deck.global_transform = xf
		_set_solid(v, true)
		v.pxf_ok = true
		# A rider moves with the vehicle first, so everything below sees it
		# where it now is on the deck.
		if v.riding:
			var dx: Transform3D = drone.global_transform
			drone.global_transform = Transform3D(step.basis * dx.basis, step * dx.origin)
			drone.linear_velocity = step.basis * drone.linear_velocity
			if "last_velocity" in drone:
				drone.last_velocity = step.basis * drone.last_velocity
			dpos = drone.global_position
		var lp: Vector3 = xf.affine_inverse() * dpos
		var top = _deck_under(v, lp, RIDE_MARGIN)
		var on_deck = top > 0.0 and lp.y <= top + RIDE_ABOVE
		# The vehicle is driven per rendered frame, so its step per tick is
		# uneven: the speed handed over on landing / take-off is the route's.
		var vel: Vector3 = v.get("vel", Vector3.ZERO)
		if on_deck and not v.riding:
			v.riding = true
			v.ride_t = 0.0
			drone.linear_velocity -= vel
			if "last_velocity" in drone:
				drone.last_velocity -= vel
		elif not on_deck and v.riding:
			_end_ride(v, drone, vel)
		if v.riding:
			# Grip: touching the deck, sideways speed bleeds off fast, so a
			# landing that did not quite match the vehicle still sticks.
			if lp.y <= top + 0.12:
				var k = exp(-6.0 * delta)
				drone.linear_velocity.x *= k
				drone.linear_velocity.z *= k
			# Settled on it for a moment: say so, once per ride.
			if v.ride_t >= 0.0 and lp.y <= top + 0.2 and drone.linear_velocity.length() < 0.8 and vel.length() > 2.0:
				v.ride_t += delta
				if v.ride_t > 1.0:
					v.ride_t = -1.0
					rides += 1
					if roads.has_method("toast"):
						roads.toast("Hitching a ride on a %s." % KIND_NAMES.get(v.kind, "pickup"))
					get_tree().call_group("achievements", "on_vehicle_ride", v.kind)


func _show(v: Dictionary, on: bool) -> void:
	v.node.visible = on
	if not on and v.shown:
		for mm in _groups[v.group].mms:
			mm.set_instance_transform(v.slot, HIDDEN)
		v.shown = false
		v.fresh = true


func _drive(v: Dictionary, delta: float, dp: Vector3, drone) -> void:
	var r = v.route
	var s_arr: PackedFloat32Array = r.s
	var total = s_arr[s_arr.size() - 1]
	if v.wait > 0.0:
		v.wait -= delta
		_show(v, false)
		return
	var i = clampi(s_arr.bsearch(v.s), 1, s_arr.size() - 1)
	var speed: float = r.speed[i]
	if v.hold > 0.0:
		v.hold -= delta     # stopped (hit by a round): the driver is out complaining
		speed = 0.0
	v.s += speed * delta * v.dir
	var s_lo: float = v.get("s_lo", 0.0)
	var s_hi: float = v.get("s_hi", total)
	if v.s >= s_hi or v.s <= s_lo:
		v.s = clampf(v.s, s_lo, s_hi)
		v.dir = -v.dir
		v.wait = TURNAROUND
		_show(v, false)
		return
	# Lane: the route stores the right-hand lane for dir +1; dir -1 uses the
	# mirrored offset stored alongside.
	var lane: PackedVector3Array = r.pts if v.dir > 0.0 else r.back
	var p = _at(lane, s_arr, v.s)
	var near = Vector2(p.x - dp.x, p.z - dp.z).length() < SHOW_RANGE
	if not near:
		_show(v, false)
		return
	var front = _at(lane, s_arr, v.s + v.axle * v.dir)
	var rear = _at(lane, s_arr, v.s - v.axle * v.dir)
	var fwd = front - rear
	if fwd.length_squared() < 0.01:
		return
	fwd = fwd.normalized()
	v["vel"] = fwd * speed
	var side = Vector3(fwd.z, 0, -fwd.x).normalized()
	var up = side.cross(fwd).normalized()
	if up.y < 0.0:
		up = -up
	var target = Basis(fwd, up, fwd.cross(up).normalized()).orthonormalized()
	if v.fresh:
		v.basis = target
		v.fresh = false
	else:
		v.basis = (v.basis as Basis).slerp(target, 1.0 - exp(-10.0 * delta)).orthonormalized()
	# The body rides between its axles (the lane point at mid-wheelbase).
	var xf = Transform3D(v.basis, (front + rear) * 0.5)
	v.node.visible = true
	v.node.global_transform = xf
	var gx = global_transform.affine_inverse() * xf
	for mm in _groups[v.group].mms:
		mm.set_instance_transform(v.slot, gx)
	v.shown = true
	v.cool = maxf(0.0, v.cool - delta)
	if v.cool <= 0.0 and drone != null and is_instance_valid(drone) and not drone.get("dead"):
		_check_bump(v, drone, speed)


func _check_bump(v: Dictionary, drone, speed: float) -> void:
	var lp: Vector3 = v.node.global_transform.affine_inverse() * drone.global_position
	var h: Vector3 = v.half
	var m = 0.25
	if absf(lp.x) > h.x + m or lp.y < -0.2 or lp.y > h.y * 2.0 + m or absf(lp.z) > h.z + m:
		return
	# On top of it (or coming down onto it) is a landing, not a bump.
	if v.riding:
		return
	if _deck_under(v, lp, RIDE_MARGIN) > 0.0:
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
		roads.toast("Bumped by a %s! -%d battery" % [KIND_NAMES.get(v.kind, "pickup"), int(KNOCK_COST)])


## Stop a vehicle where it is for `seconds` (features/wanted: it was shot).
func hold_vehicle(v: Dictionary, seconds: float) -> void:
	v.hold = maxf(float(v.get("hold", 0.0)), seconds)


func _hit(v: Dictionary, point: Vector3) -> void:
	if on_vehicle_hit.is_valid():
		on_vehicle_hit.call(v, point)
	else:
		hold_vehicle(v, 3.0)
