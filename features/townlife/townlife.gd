extends Node3D
## Town life: Sutherlin's ambient townsfolk and their day.
##
## Everybody has a home (a real house door), somewhere to be and a schedule
## by game hour (life_plan.gd): commuters walk to the car and are gone till
## evening, shoppers walk the sidewalks to the storefronts, shopkeepers
## sweep before opening and at closing, retirees sit on the porch, take a
## turn round the block and mow the lawn, kids go to school, play at recess
## and after class, neighbours chat, dogs get walked, joggers jog, the mail
## gets delivered. At night everyone is indoors; in the rain the fair-weather
## things are called off, the rest hurry and half of them carry umbrellas.
##
## Cost. The schedules are data: where anyone is at a given hour is a few
## lines of arithmetic, looked at once every CYCLE seconds per person (a
## couple of people per frame). Only people within SPAWN_R of the drone
## exist as nodes (at most CAP of them): a Person (features/people) that
## this script moves along the sidewalk graph (walk_graph.gd): no physics
## body, no navmesh; the height comes from the graph (one ray per
## off-sidewalk spot, cached). People nearer than NEAR are moved every
## frame, the rest every third frame; the Person's own LOD freezes its
## animation beyond 50 m and stops drawing it beyond 150 m.
##
## They still are Persons in the "people" group with their airsoft hitbox,
## so features/wanted's buzz and hit reactions work unchanged; on top, a fast
## pass within 3 m makes them duck or shake a fist, and a drone hovering
## close makes a walker stop, watch and wave.
##
## Also: an OPEN / CLOSED sign on the door of the storefronts near the drone
## (each shop has its hours), and the share of lit house windows at night
## follows how many people are home and awake (one shader parameter).
##
## Added by features/town/town.gd (_finish_build) as its child "townlife".
## Status (group "townlife"): get_status().

const Graph = preload("res://features/townlife/walk_graph.gd")
const Plan = preload("res://features/townlife/life_plan.gd")
const Props = preload("res://features/townlife/life_props.gd")
const PersonScene = preload("res://features/people/person.tscn")
const PersonBuilder = preload("res://features/people/person_builder.gd")

const SPAWN_R := 110.0
const DESPAWN_R := 135.0
const CAP := 30
const CYCLE := 2.0
const NEAR := 30.0
const STILL := ["sit", "chat", "argue", "peek", ""]     # nothing to move: looked at every 8th frame
const SIGN_R := 70.0
const SIGNS := 8
const RAIN_ON := 0.15
const CURFEW := 22.3
const DAWN := 5.0
const NO_WATCH := ["jogger", "sleepwalker", "dragged", "hatman"]

var town: Node = null
var world: Node = null
var drone: Node3D = null
var roads: Node = null
var graph = null
var agents: Array = []
var shops: Array = []
var shown: Array = []             # the agents that have a Person right now
var plan_info := {}
var hour := 12.0
var sph := 20.0                   # real seconds per game hour
var raining := false
var wind_speed := 0.0
var state := "wait"
var force_rain := -1               # tests: 0 / 1 overrides the weather
var outdoors := 0
var at_home := 0

var stat_usec_total := 0
var stat_usec_max := 0
var stat_frames := 0
var stat_spawned := 0
var stat_spawn_max_usec := 0
var stat_shown_max := 0

var _task := -1
var _job := {}
var _wait := 0.0
var _cursor := 0
var _carry := 0.0
var _frame := 0
var _slow := 0.0
var _slow_n := 0
var _spawn_cd := 0.0
var _n_out := 0
var _n_home := 0
var _dp := Vector3.ZERO
var _dspeed := 0.0
var _ground_cache := {}
var _labels: Array = []
var _warm: Array = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("townlife")
	top_level = true
	global_transform = Transform3D.IDENTITY
	town = get_parent()
	if OS.get_environment("TOWNLIFE_OFF") == "1":     # for A/B cost measurements
		state = "off"
		set_process(false)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func is_ready() -> bool:
	return state == "run"


func get_status() -> Dictionary:
	return {"ready": state == "run", "agents": agents.size(), "visible": shown.size(), "visible_max": stat_shown_max,
		"outdoors": outdoors, "home": at_home, "hour": hour, "raining": raining,
		"usec_avg": float(stat_usec_total) / maxi(stat_frames, 1), "usec_max": stat_usec_max, "spawned": stat_spawned,
		"spawn_max_usec": stat_spawn_max_usec, "graph": graph.stats if graph != null else {}, "kinds": plan_info.get("kinds", {})}


func _process(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	match state:
		"wait":
			_wait -= delta
			if _wait <= 0.0:
				_wait = 0.5
				_try_start()
		"build":
			if WorkerThreadPool.is_task_completed(_task):
				WorkerThreadPool.wait_for_task_completion(_task)
				_task = -1
				graph = _job.graph
				_warm = (_job.plan.looks as Dictionary).values()
				_job.plan.erase("looks")
				agents = _job.plan.agents
				shops = _job.plan.shops
				plan_info = _job.plan
				state = "run"
				print("[townlife] %d townsfolk, %d shops, %d sidewalk nodes (%d crossings) in %.0f ms (worker)" % [agents.size(),
					shops.size(), graph.pos.size(), graph.crossings.size(), _job.ms])
		"run":
			_run(delta)
			var us = Time.get_ticks_usec() - t0
			stat_usec_total += us
			stat_usec_max = maxi(stat_usec_max, us)
			stat_frames += 1


func _try_start() -> void:
	if town == null or not town.has_method("is_ready") or not town.is_ready():
		return
	world = town.get("world")
	drone = town.get("drone")
	if world == null or drone == null:
		return
	roads = world.get_node_or_null("roads")
	if roads == null or not roads.is_ready() or (roads.plan as Dictionary).is_empty():
		return
	var consts: Dictionary = world.get_script().get_script_constant_map() if world.get_script() != null else {}
	sph = float(consts.get("day_len", 240.0)) / 12.0
	_job = {"plan_roads": roads.plan, "xf": town.xform, "sph": sph}
	state = "build"
	_task = WorkerThreadPool.add_task(_worker.bind(_job), false, "townlife plan")


func _worker(job: Dictionary) -> void:
	var t0 = Time.get_ticks_msec()
	var g = Graph.new()
	g.build(job.plan_roads)
	job["graph"] = g
	job["plan"] = Plan.new().build(g, job.xf, job.sph)
	job["ms"] = Time.get_ticks_msec() - t0


# =====================================================================================
# Per frame
# =====================================================================================

func _run(delta: float) -> void:
	if not is_instance_valid(drone):
		return
	_frame += 1
	_dp = drone.global_position
	_spawn_cd -= delta
	_slow -= delta
	if _slow <= 0.0:
		_slow = 0.25
		_slow_tick()
	# The schedules: a few people per frame, everyone once per CYCLE.
	_carry += agents.size() * delta / CYCLE
	var n = mini(int(_carry), 48)
	_carry -= int(_carry)
	for i in n:
		_consider(agents[_cursor])
		_cursor += 1
		if _cursor >= agents.size():
			_cursor = 0
			outdoors = _n_out
			at_home = _n_home
			_n_out = 0
			_n_home = 0
	# The people in sight.
	var k = shown.size() - 1
	while k >= 0:
		var a: Dictionary = shown[k]
		var v: Dictionary = a.v
		v.acc += delta
		if (k + _frame) % 8 == 0 or (not v.still and (v.near or (k + _frame) % 3 == 0)):
			_drive(a, v, v.acc)
			v.acc = 0.0
		k -= 1


func _slow_tick() -> void:
	_slow_n += 1
	# The hour, from the sun's own rotation (world.gd turns it about X).
	var sun = world.get("sun")
	if sun != null:
		var b: Basis = sun.transform.basis
		hour = fposmod(18.0 + rad_to_deg(atan2(-b.z.y, b.y.y)) / 15.0, 24.0)
	_dspeed = (drone.linear_velocity as Vector3).length() if "linear_velocity" in drone else 0.0
	if _slow_n % 8 == 1:
		var w = get_tree().get_first_node_in_group("weather")
		if w != null and w.has_method("get_status"):
			var st: Dictionary = w.get_status()
			raining = float(st.get("precip_intensity", 0.0)) > RAIN_ON and str(st.get("precip", "none")) != "none"
			if force_rain >= 0:
				raining = force_rain == 1
			wind_speed = float(st.get("wind_speed", 0.0))
		_lights()
	if _slow_n % 4 == 2:
		_signs()
	elif _slow_n % 2 == 1 and not _warm.is_empty():
		# One outfit mesh every half second (a first build costs several ms; main
		# thread only: the builder reads its primitives back from the renderer),
		# so they are all there before the people who wear them come into sight.
		var lk: Array = _warm.pop_back()
		PersonBuilder.get_built(lk[0], lk[1])
	# The drone and the people near it.
	for a in shown:
		var v: Dictionary = a.v
		v.cool -= 0.25
		var d = (v.pos + Vector3(0, 1.0, 0)).distance_to(_dp)
		var p: Person = v.p
		if raining != v.wet:
			_set_wet(a, v, raining)
		if v.cool > 0.0 or p.is_fleeing():
			continue
		if d < 3.2 and _dspeed > 5.0:
			# Buzzed: duck, or shake a fist at it.
			if (a.id + _slow_n) % 2 == 0:
				p.duck(0.9)
			else:
				p.shake_fist()
			v.hold = maxf(v.hold, 1.5)
			v.watch = v.state == "walk"
			v.cool = 5.0
		elif d < 6.5 and _dspeed < 1.6 and v.state == "walk" and not (a.kind in NO_WATCH):
			# It hovers close: stop, watch, wave (the Person greets by itself).
			v.hold = 3.5
			v.watch = true
			v.cool = 25.0


# =====================================================================================
# The schedule
# =====================================================================================

func _entry_at(a: Dictionary) -> int:
	var sched: Array = a.sched
	var ei = sched.size() - 1
	for i in sched.size():
		if sched[i].h <= hour:
			ei = i
		else:
			break
	return ei


func _consider(a: Dictionary) -> void:
	var sched: Array = a.sched
	if sched.is_empty():
		return
	var ei = _entry_at(a)
	var e: Dictionary = sched[ei]
	# Nobody is out after bedtime (but the sleepwalker); rain calls off the fair-weather things.
	var curfew = (hour >= CURFEW or hour < DAWN) and not e.night
	var rained = (raining and e.fair) or curfew
	var v = a.v
	if v != null:
		_n_out += 1
		var want = -2 if rained else ei
		var d2 = (v.pos as Vector3).distance_squared_to(_dp)
		if v.ei != want:
			v.ei = want
			_begin(a, v, _home_entry(a) if rained else e)
		if d2 > DESPAWN_R * DESPAWN_R or (curfew and d2 > 55.0 * 55.0):
			_despawn(a)
		return
	if rained:
		_n_home += 1
		return
	# Out of sight: where the schedule says they are.
	var el = fposmod(hour - float(e.h), 24.0) * sph
	var cum: PackedFloat32Array = e.cum
	var last = cum.size() - 1
	var stops: Array = e.stops
	var idx = last
	var frac = 1.0
	var pos: Vector3 = stops[last]
	var done: Vector2 = a.get("done", Vector2(-1, 0))
	if int(done.x) == ei and el < done.y:
		a.erase("done")          # a new day
	elif int(done.x) == ei:
		el = maxf(el, cum[last])  # seen arriving already
	if el >= cum[last]:
		if e.inside:
			if e.home:
				_n_home += 1
			return
	else:
		for i in cum.size():
			if el < cum[i]:
				idx = i
				break
		var t0 = 0.0 if idx == 0 else cum[idx - 1] + float(e.pause)
		var from: Vector3 = e.from if idx == 0 else stops[idx - 1]
		frac = clampf((el - t0) / maxf(cum[idx] - t0, 0.01), 0.0, 1.0)
		pos = from.lerp(stops[idx], frac)
	_n_out += 1
	if pos.distance_squared_to(_dp) < SPAWN_R * SPAWN_R and shown.size() < preload("res://graphics.gd").pick([12, 20, CAP, CAP]) and _spawn_cd <= 0.0:
		_spawn(a, e, ei, idx, frac)


func _home_entry(a: Dictionary) -> Dictionary:
	if not a.has("he"):
		a["he"] = {"h": 0.0, "stops": [a.home], "nodes": PackedInt32Array([graph.nearest(a.home, 80.0)]), "act": "in", "inside": true,
			"home": true, "fair": false, "pause": 0.0, "speed": float(a.speed), "yaw": NAN, "data": null, "from": a.home}
	return a.he


# =====================================================================================
# People in sight
# =====================================================================================

func _spawn(a: Dictionary, e: Dictionary, ei: int, idx: int, frac: float) -> void:
	var t0 = Time.get_ticks_usec()
	_spawn_cd = 0.06
	var p: Person = PersonScene.instantiate()
	p.preset = str(a.preset)
	p.seed = int(a.seed)
	p.anim_range = 50.0
	p.visible_range = 150.0
	p.driven = true
	p.turn_to_target = false
	p.name = "%s_%d" % [a.kind, a.id]
	add_child(p)
	if float(a.scale) != 1.0:
		p.scale = Vector3.ONE * float(a.scale)
	var stops: Array = e.stops
	var from: Vector3 = e.from if idx == 0 else stops[idx - 1]
	var v = {"p": p, "ei": ei, "e": e, "pos": from, "yaw": 0.0, "pts": PackedVector3Array(), "seg": PackedByteArray(), "pi": 0,
		"stop": idx, "state": "walk", "acc": 0.0, "near": false, "hold": 0.0, "watch": false, "cool": 2.0, "t": 0.0, "sub": 0,
		"props": [], "pet": null, "side": 0.0, "wet": false, "umb": null, "fled": false, "tgt": from, "hat": null, "face": null, "still": false}
	a.v = v
	shown.append(a)
	stat_shown_max = maxi(stat_shown_max, shown.size())
	if frac >= 1.0:
		v.pos = _ground(stops[idx])
		v.stop = stops.size() - 1
		if not is_nan(e.yaw):
			v.yaw = e.yaw
		_pets(a, v)
		_arrive(a, v)
	else:
		_leg(a, v, _ground(from) if idx == 0 else from, e, idx)
		# Part of the way already.
		var pts: PackedVector3Array = v.pts
		var total = 0.0
		var prev: Vector3 = v.pos
		for q in pts:
			total += prev.distance_to(q)
			prev = q
		var left = total * frac
		prev = v.pos
		for i in pts.size():
			var d = prev.distance_to(pts[i])
			if left <= d or i == pts.size() - 1:
				v.pos = prev.lerp(pts[i], clampf(left / maxf(d, 0.01), 0.0, 0.98))
				v.pi = i
				var dir: Vector3 = pts[i] - prev
				v.yaw = atan2(dir.x, dir.z)
				break
			left -= d
			prev = pts[i]
		_pets(a, v)
	if v.is_empty() or a.v == null:
		return
	if raining:
		_set_wet(a, v, true)
	_place(v)
	stat_spawned += 1
	stat_spawn_max_usec = maxi(stat_spawn_max_usec, Time.get_ticks_usec() - t0)


func _pets(a: Dictionary, v: Dictionary) -> void:
	var kind = str(a.pet)
	if kind != "":
		var n: MeshInstance3D
		var off = Vector3(0.55, 0, 0.9)
		if kind == "cat":
			n = Props.make("cat")
			off = Vector3(-0.35, 0, -2.0)
		else:
			n = town._dog_mesh()
			if kind == "bigdog":
				n.scale = Vector3.ONE * 1.5
				off = Vector3(0.15, 0, 2.3)
		add_child(n)
		n.position = v.pos
		v.pet = {"n": n, "off": off, "t": 0.0}
	if a.kind == "hatman":
		var hat = Props.make("hat")
		add_child(hat)
		v.hat = {"n": hat, "on": true, "t": 5.0, "u": 0.0, "from": v.pos, "to": v.pos}
	elif a.kind == "lost" and a.id % 2 == 0:
		v.p.add_child(Props.make("map"))


func _despawn(a: Dictionary) -> void:
	var v = a.v
	if v == null:
		return
	_clear_act(v)
	if v.pet != null:
		v.pet.n.queue_free()
	if v.hat != null:
		v.hat.n.queue_free()
	v.p.queue_free()
	a.v = null
	shown.erase(a)


func _clear_act(v: Dictionary) -> void:
	for n in v.props:
		if is_instance_valid(n):
			n.queue_free()
	v.props.clear()
	var p: Person = v.p
	p.talk(false)
	p.point_at(null)
	p.look_at_target(null)
	p.look_range = 12.0
	v.face = null


func _walk_pose(a: Dictionary, v: Dictionary) -> String:
	if a.kind == "sleepwalker":
		return "sleepwalk"
	if v.umb != null or a.pet == "dog" or a.pet == "bigdog":
		return "carry"
	return ""


## Start on an entry from wherever they are.
func _begin(a: Dictionary, v: Dictionary, e: Dictionary) -> void:
	_clear_act(v)
	v.e = e
	v.stop = 0
	v.hold = 0.0
	_leg(a, v, v.pos, e, 0)


## The way to stop `idx` of an entry: along the sidewalks when it is far
## enough to matter, then straight to the spot.
func _leg(a: Dictionary, v: Dictionary, from: Vector3, e: Dictionary, idx: int) -> void:
	var to: Vector3 = e.stops[idx]
	var b: int = e.nodes[idx]
	var pts = PackedVector3Array()
	var seg = PackedByteArray()
	var P: PackedVector3Array = graph.pos
	if b >= 0 and from.distance_to(to) > 14.0:
		var ids = graph.route(graph.nearest(from, 80.0), b)
		var k0 = 0
		var k1 = ids.size()
		if k1 >= 2 and from.distance_to(P[ids[1]]) < P[ids[0]].distance_to(P[ids[1]]):
			k0 = 1
		if k1 - k0 >= 2 and to.distance_to(P[ids[k1 - 2]]) < P[ids[k1 - 1]].distance_to(P[ids[k1 - 2]]):
			k1 -= 1
		for k in range(k0, k1):
			pts.append(P[ids[k]])
			seg.append(1 if k > k0 and not graph.is_crossing(ids[k - 1], ids[k]) else 0)
	var tg = _ground(to)
	if pts.is_empty() or pts[pts.size() - 1].distance_to(tg) > 0.5:
		pts.append(tg)
		seg.append(0)
	v.pos = from
	v.pts = pts
	v.seg = seg
	v.pi = 0
	v.state = "walk"
	v.still = false
	v.p.set_pose(_walk_pose(a, v))


## Ground height at an off-sidewalk spot: one ray, remembered.
func _ground(p: Vector3) -> Vector3:
	var key = Vector2i(floori(p.x * 2.0), floori(p.z * 2.0))
	if _ground_cache.has(key):
		return Vector3(p.x, _ground_cache[key], p.z)
	var space = get_world_3d().direct_space_state
	for up in [1.6, 7.0]:
		var q = PhysicsRayQueryParameters3D.create(p + Vector3(0, up, 0), p - Vector3(0, 3.5, 0), 1)
		var hit = space.intersect_ray(q)
		if not hit.is_empty():
			if _ground_cache.size() > 4000:
				_ground_cache.clear()
			_ground_cache[key] = hit.position.y
			return Vector3(p.x, hit.position.y, p.z)
	return p


func _place(v: Dictionary) -> void:
	var p: Person = v.p
	var s: float = v.side
	p.position = v.pos + Vector3(cos(v.yaw) * s, 0.0, -sin(v.yaw) * s) if s != 0.0 else v.pos
	p.rotation.y = v.yaw


func _drive(a: Dictionary, v: Dictionary, dt: float) -> void:
	var p: Person = v.p
	if p.is_fleeing():
		# Shot twice with the airsoft gun: the Person runs off and comes back by itself.
		v.pos = p.position
		v.yaw = p.rotation.y
		v.fled = true
		return
	if v.fled:
		v.fled = false
		v.side = 0.0
		if v.state == "walk":
			_leg(a, v, p.position, v.e, v.stop)
	var dx = v.pos.x - _dp.x
	var dz = v.pos.z - _dp.z
	v.near = dx * dx + dz * dz < NEAR * NEAR
	if v.hold > 0.0:
		v.hold -= dt
		if v.watch:
			v.yaw = lerp_angle(v.yaw, atan2(-dx, -dz), 1.0 - exp(-dt * 5.0))
			p.rotation.y = v.yaw
		if v.hold > 0.0:
			return
		v.watch = false
	if v.state == "walk":
		var speed: float = float(v.e.speed) * (1.45 if v.wet or v.ei == -2 else 1.0)
		if v.hat != null:
			speed = _hat(a, v, dt, speed)
		var want_side: float = float(a.side) if v.seg[v.pi] == 1 else 0.0
		v.side = move_toward(v.side, want_side, dt * 0.4)
		if _step(v, v.pts[v.pi], speed, dt):
			v.pi += 1
			if v.pi >= v.pts.size():
				v.pi = v.pts.size() - 1
				_reached(a, v)
				if a.v == null:
					return
		_place(v)
	else:
		_act(a, v, dt)
	if v.pet != null:
		var pet: Dictionary = v.pet
		var n: Node3D = pet.n
		var o: Vector3 = pet.off
		var tgt: Vector3 = v.pos + Vector3(o.x * cos(v.yaw) + o.z * sin(v.yaw), 0.0, -o.x * sin(v.yaw) + o.z * cos(v.yaw))
		var mv = tgt - n.position
		pet.t += dt * (9.0 if mv.length() > 0.08 else 0.0)
		n.position = n.position.lerp(tgt, clampf(dt * 4.0, 0.0, 1.0))
		n.position.y = tgt.y + absf(sin(pet.t)) * 0.04
		n.rotation.y = lerp_angle(n.rotation.y, v.yaw, clampf(dt * 5.0, 0.0, 1.0))


## Move toward a point with a smooth turn; true once there.
func _step(v: Dictionary, tgt: Vector3, speed: float, dt: float) -> bool:
	var pos: Vector3 = v.pos
	var to = tgt - pos
	var dy = to.y
	to.y = 0.0
	var d = to.length()
	if d < maxf(0.2, speed * dt):
		v.pos = tgt
		return true
	var diff = angle_difference(v.yaw, atan2(to.x, to.z))
	v.yaw += diff * (1.0 - exp(-dt * 7.0))
	var st = minf(speed * dt * clampf(cos(diff) * 1.25, 0.12, 1.0), d)
	pos += to * (st / d)
	pos.y += dy * st / d
	v.pos = pos
	return false


func _reached(a: Dictionary, v: Dictionary) -> void:
	var e: Dictionary = v.e
	if v.stop < e.stops.size() - 1:
		v.stop += 1
		v.hold = float(e.pause)
		_leg(a, v, v.pos, e, v.stop)
	else:
		_arrive(a, v)


func _arrive(a: Dictionary, v: Dictionary) -> void:
	var e: Dictionary = v.e
	if e.inside:
		if v.ei >= 0:
			a["done"] = Vector2(v.ei, fposmod(hour - float(e.h), 24.0) * sph)
		_despawn(a)
		return
	_clear_act(v)
	var p: Person = v.p
	v.state = "act"
	v.t = 0.0
	v.sub = 0
	v.side = 0.0
	v.tgt = v.pos
	var yaw = float(e.yaw)
	match str(e.act):
		"sit":
			p.set_pose("sit")
			var seat = Props.make(str(e.data) if e.data != null else "bench")
			add_child(seat)
			seat.position = v.pos
			seat.rotation.y = yaw if not is_nan(yaw) else v.yaw
			v.props.append(seat)
			if a.kind == "pigeons":
				for k in 6:
					var b = Props.make("pigeon")
					add_child(b)
					var ang = (k + 0.5) / 6.0 * PI - PI * 0.5 + seat.rotation.y
					b.set_meta("home", v.pos + Vector3(sin(ang), 0, cos(ang)) * (1.3 + 0.35 * (k % 3)))
					b.position = b.get_meta("home")
					b.rotation.y = ang + PI
					v.props.append(b)
		"sweep":
			p.set_pose("sweep")
			var broom = Props.make("broom")
			p.add_child(broom)
			v.props.append(broom)
		"mow":
			p.set_pose("push")
			var mower = Props.make("mower")
			p.add_child(mower)
			v.props.append(mower)
		"chat", "argue":
			p.set_pose("")
			v.face = e.data
			if e.act == "argue":
				var mark = Node3D.new()
				add_child(mark)
				v.props.append(mark)
		"fan":
			p.set_pose("")
			p.look_range = 30.0
		_:
			p.set_pose("")
	if v.face != null:
		var f: Vector3 = v.face - v.pos
		yaw = atan2(f.x, f.z)
	if not is_nan(yaw):
		v.yaw = yaw
	if e.act == "peek":
		p.talk_for(1.4)
	v.still = str(e.act) in STILL and a.kind != "pigeons"
	_place(v)


## What they do at the place, a little at a time.
func _act(a: Dictionary, v: Dictionary, dt: float) -> void:
	var e: Dictionary = v.e
	var p: Person = v.p
	v.t -= dt
	match str(e.act):
		"sweep", "mow":
			var pts: Array = e.data
			if _step(v, _ground(pts[v.sub % pts.size()]) if e.act == "mow" else pts[v.sub % pts.size()], 0.3 if e.act == "sweep" else 0.85, dt):
				v.sub += 1
			_place(v)
		"play":
			if _step(v, v.tgt, 2.7, dt):
				var home: Vector3 = e.stops[e.stops.size() - 1]
				v.tgt = _ground(home + Vector3(_rng.randf_range(-4.5, 4.5), 0, _rng.randf_range(-4.5, 4.5)))
				if _rng.randf() < 0.3:
					v.hold = _rng.randf_range(0.8, 2.4)
					if _rng.randf() < 0.5:
						p.cheer()
			_place(v)
		"chat":
			if v.t <= 0.0:
				v.t = _rng.randf_range(2.5, 6.0)
				p.talk_for(_rng.randf_range(1.5, 3.0))
		"argue":
			if v.t <= 0.0:
				v.t = _rng.randf_range(2.2, 4.0)
				p.talk_for(2.0)
				var mark: Node3D = v.props[0]
				if _rng.randf() < 0.7:
					var ang = _rng.randf() * TAU
					mark.position = v.pos + Vector3(sin(ang) * 9.0, 1.5, cos(ang) * 9.0)
					p.point_at(mark)
				else:
					p.point_at(null)
					p.look_at_target(null)
					p.shake_fist()
		"salute":
			var d = v.pos.distance_to(_dp)
			if d < 11.0:
				p.set_pose("salute")
				v.yaw = lerp_angle(v.yaw, atan2(_dp.x - v.pos.x, _dp.z - v.pos.z), 1.0 - exp(-dt * 6.0))
				p.rotation.y = v.yaw
			elif d > 13.0:
				p.set_pose("")
		"fan":
			var d = v.pos.distance_to(_dp)
			if d < 28.0:
				v.yaw = lerp_angle(v.yaw, atan2(_dp.x - v.pos.x, _dp.z - v.pos.z), 1.0 - exp(-dt * 5.0))
				p.rotation.y = v.yaw
				p.point_at(drone if d > 7.0 else null)
				if _dspeed > 7.0 and d < 18.0 and v.t <= 0.0:
					v.t = 4.0
					p.cheer()
			else:
				p.point_at(null)
				p.look_at_target(null)
		"sit":
			if a.kind == "pigeons":
				# The pigeons scatter when the drone comes close and wander back.
				var close = v.pos.distance_to(_dp) < 6.0
				var s: float = move_toward(float(v.sub) * 0.001, 1.0 if close else 0.0, dt * (2.5 if close else 0.35))
				if int(s * 1000.0) != v.sub:
					v.sub = int(s * 1000.0)
					for k in range(1, v.props.size()):
						var b: Node3D = v.props[k]
						var h: Vector3 = b.get_meta("home")
						var out = (h - v.pos).normalized()
						b.position = h + out * 4.5 * s + Vector3(0, sin(s * PI) * 1.6 + s * 0.02, 0)


## The hat blows off, he runs after it. Returns his speed.
func _hat(a: Dictionary, v: Dictionary, dt: float, speed: float) -> float:
	var hat: Dictionary = v.hat
	var n: Node3D = hat.n
	var top = (float(v.p.rig["height"]) - 0.09) * v.p.scale.y
	if hat.on:
		n.position = v.p.position + Vector3(0, top, 0)
		n.rotation = Vector3(0, v.yaw, 0)
		hat.t -= dt * (1.0 + wind_speed * 0.35)
		if hat.t <= 0.0:
			# Somewhere up the sidewalk ahead of him.
			var left = _rng.randf_range(6.0, 9.0)
			var prev: Vector3 = v.pos
			var land: Vector3 = v.pos
			for i in range(v.pi, v.pts.size()):
				var d = prev.distance_to(v.pts[i])
				if left <= d:
					land = prev.lerp(v.pts[i], left / maxf(d, 0.01))
					left = 0.0
					break
				left -= d
				prev = v.pts[i]
				land = prev
			if land.distance_to(v.pos) > 2.5:
				hat.on = false
				hat.u = 0.0
				hat.from = n.position
				hat.to = land
			else:
				hat.t = 3.0
		return speed
	hat.u = minf(hat.u + dt / 1.1, 1.0)
	var u: float = hat.u
	n.position = (hat.from as Vector3).lerp(hat.to, u) + Vector3(0, sin(u * PI) * 1.1, 0)
	n.rotation = Vector3(u * 14.0, v.yaw, u * 9.0) if u < 1.0 else Vector3.ZERO
	if u >= 1.0 and v.pos.distance_to(hat.to) > 16.0:
		hat.on = true
		hat.t = 6.0
	elif u >= 1.0 and v.pos.distance_to(hat.to) < 0.9:
		hat.on = true
		hat.t = _rng.randf_range(5.0, 10.0)
		v.p.duck(0.5)
		v.hold = 0.7
	return 3.1


func _set_wet(a: Dictionary, v: Dictionary, wet: bool) -> void:
	v.wet = wet
	if wet and v.umb == null and a.id % 2 == 0 and float(a.scale) > 0.9 and a.kind != "jogger":
		v.umb = Props.make("umbrella")
		v.p.add_child(v.umb)
	elif not wet and v.umb != null:
		v.umb.queue_free()
		v.umb = null
	if v.state == "walk":
		v.p.set_pose(_walk_pose(a, v))


# =====================================================================================
# Shops and houses
# =====================================================================================

## OPEN / CLOSED on the doors of the storefronts nearest the drone.
func _signs() -> void:
	var near: Array = []
	for i in shops.size():
		var s: Dictionary = shops[i]
		var d = (s.front as Vector3).distance_squared_to(_dp)
		if d < SIGN_R * SIGN_R:
			near.append([d, i])
	near.sort()
	for k in SIGNS:
		if k >= near.size():
			if k < _labels.size():
				_labels[k].visible = false
			continue
		if k >= _labels.size():
			var l = Label3D.new()
			l.font_size = 56
			l.pixel_size = 0.0036
			l.outline_size = 10
			l.visibility_range_end = SIGN_R + 10.0
			l.set_meta("shop", -1)
			add_child(l)
			_labels.append(l)
		var lab: Label3D = _labels[k]
		var si: int = near[k][1]
		var s: Dictionary = shops[si]
		var open = hour >= float(s.open) and hour < float(s.close)
		var tag = si * 2 + (1 if open else 0)
		lab.visible = true
		if lab.get_meta("shop") != tag:
			lab.set_meta("shop", tag)
			lab.text = "OPEN" if open else "CLOSED"
			lab.modulate = Color(0.45, 1.0, 0.5) if open else Color(1.0, 0.4, 0.35)
			lab.outline_modulate = Color(0.05, 0.12, 0.06) if open else Color(0.15, 0.04, 0.04)
			var g = _ground(s.front)
			lab.position = Vector3(s.sign.x, g.y + 1.55, s.sign.z)
			lab.rotation.y = s.yaw


## Lit windows at night follow the people who are home and still up.
func _lights() -> void:
	var mats = town.get("materials")
	if not (mats is Dictionary) or not mats.has("night") or agents.is_empty():
		return
	var home = clampf(float(at_home) / maxf(agents.size() * 0.8, 1.0), 0.0, 1.0)
	var up = 1.0
	if hour >= 21.5:
		up = lerpf(1.0, 0.1, clampf((hour - 21.5) / 2.0, 0.0, 1.0))
	elif hour < 4.5:
		up = 0.1
	elif hour < 6.0:
		up = lerpf(0.1, 1.0, (hour - 4.5) / 1.5)
	mats.night.set_shader_parameter("lit_fraction", clampf((0.15 + 0.6 * home) * up, 0.04, 0.8))
