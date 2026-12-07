extends RefCounted
## Who lives in Sutherlin and what they do all day (features/townlife).
## Pure data, made once on a worker thread from the town layout and the
## sidewalk graph: homes (real house doors), shops (real storefront doors,
## with opening hours) and every ambient person's schedule.
##
## An agent: {"id", "kind", "preset", "seed", "scale", "speed", "home"
## (door, world), "pet", "side", "sched": [entry...]}.
## An entry: {"h": start hour, "stops": [world points, walked in order],
## "nodes": the sidewalk node by each stop, "from": where they set off,
## "cum": seconds after `h` they reach each stop (abstract, for people out
## of sight), "pause": seconds at each stop on the way, "speed", "act":
## what they do at the last stop, "inside": true = gone indoors (or driven
## off) there, "fair": skipped in the rain, "yaw", "data"}.
## A game hour is `sph` real seconds (20 s), so walks are short: people use
## the shops, benches and corners within a couple of blocks of home, and
## the ones who work at the mill, the fairground or out of town walk to the
## car in the driveway and are gone for the day.

const L = preload("res://features/town/town_layout.gd")

const PersonBuilder = preload("res://features/people/person_builder.gd")

const WALK_FACTOR := 1.3          # sidewalk distance / straight-line distance, roughly

var graph
var xf := Transform3D.IDENTITY
var sph := 20.0
var rng := RandomNumberGenerator.new()
var houses: Array = []
var shops: Array = []
var agents: Array = []
var places := {}
var _used := {}


func build(p_graph, p_xf: Transform3D, p_sph: float) -> Dictionary:
	graph = p_graph
	xf = p_xf
	sph = p_sph
	rng.seed = 19620814
	_homes()
	_shops()
	_civic()
	_specials()
	_people()
	_keepers()
	_carriers()
	for a in agents:
		_finish(a)
	var kinds := {}
	for a in agents:
		kinds[a.kind] = int(kinds.get(a.kind, 0)) + 1
	# The outfits in use: townlife.gd builds them one at a time, on the main
	# thread, before the people who wear them come into sight.
	var looks := {}
	for a in agents:
		looks[str(a.preset) + ":" + str(a.seed)] = [str(a.preset), int(a.seed)]
	return {"agents": agents, "shops": shops, "houses": houses.size(), "kinds": kinds, "places": places, "looks": looks}


func W(uv: Vector2) -> Vector3:
	return xf * Vector3(uv.x, 0.0, -uv.y)


func _on_node(p: Vector3, radius := 60.0) -> int:
	return graph.nearest(p, radius)


# --- Places ---------------------------------------------------------------------------

func _homes() -> void:
	for h in L.houses():
		var fv = float(h.front_v)
		var walk = float(h.walk)
		var curb = W(L.h_uv(h, h.u, fv - walk * 0.5))
		var node = _on_node(curb, 30.0)
		if node < 0:
			continue
		var y = graph.pos[node].y
		var door = W(L.h_uv(h, h.u, h.v - h.d * 0.5 - 1.3))
		var g: Dictionary = h.garage
		var drive = W(L.h_uv(h, g.u, fv - walk * 0.5))
		var porch = W(L.h_uv(h, h.u + (1.5 if float(g.u) < float(h.u) else -1.5), h.v - h.d * 0.5 - 1.0))
		# The front lawn beside the driveway, as mowing stripes.
		var yd: Array = h.yard
		var u0 = float(yd[0]) + 1.5
		var u1 = float(yd[1]) - 1.5
		if float(g.u) > float(h.u):
			u1 = minf(u1, float(g.u) - float(g.w) * 0.5 - 1.0)
		else:
			u0 = maxf(u0, float(g.u) + float(g.w) * 0.5 + 1.0)
		var v0 = fv + 1.0
		var v1 = h.v - h.d * 0.5 - 2.6
		var lawn: Array = []
		if u1 - u0 > 4.0 and v1 - v0 > 2.5:
			var rows = clampi(int((v1 - v0) / 0.9), 3, 6)
			for k in rows:
				var v = lerpf(v0, v1, float(k) / (rows - 1))
				var a = W(L.h_uv(h, u0, v))
				var b = W(L.h_uv(h, u1, v))
				a.y = y
				b.y = y
				lawn.append_array([a, b] if k % 2 == 0 else [b, a])
		curb.y = y
		door.y = y
		drive.y = y
		porch.y = y
		var to_street = curb - door
		houses.append({"lot": str(h.lot), "door": door, "curb": curb, "drive": drive, "porch": porch, "node": node,
			"yaw": atan2(to_street.x, to_street.z), "lawn": lawn, "gap": Vector2(curb.x - graph.pos[node].x, curb.z - graph.pos[node].z).length(),
			"street": str(h.get("street", "")), "uv": L.h_uv(h, h.u, h.v)})


func _shops() -> void:
	for bx in L.BOXES:
		var poly: Array = bx.poly
		var n = poly.size()
		var p2 = PackedVector2Array()
		for p in poly:
			p2.append(Vector2(p[0], -float(p[1])))
		for un in bx.get("units", []):
			var k = int(un[0])
			var a: Vector2 = p2[k]
			var c: Vector2 = p2[(k + 1) % n]
			var ln = a.distance_to(c)
			if ln < 2.0:
				continue
			var dir = (c - a) / ln
			var nrm = Vector2(-dir.y, dir.x)
			var u0 = -ln * 0.5 + float(un[1]) * ln
			var u1 = -ln * 0.5 + float(un[2]) * ln
			var lu = u1 - u0
			var door_x = (u0 + u1) * 0.5 if lu < 5.5 else u0 + minf(1.6, lu * 0.25)
			var d2 = (a + c) * 0.5 + dir * door_x
			if Geometry2D.is_point_in_polygon(d2 + nrm * 1.3, p2):
				nrm = -nrm
			var front2 = d2 + nrm * 1.4
			var front = xf * Vector3(front2.x, 0.0, front2.y)
			var node = _on_node(front, 70.0)
			if node < 0:
				continue
			var y = graph.pos[node].y
			front.y = y
			var wn = (xf.basis * Vector3(nrm.x, 0.0, nrm.y)).normalized()
			var wd = (xf.basis * Vector3(dir.x, 0.0, dir.y)).normalized()
			var name = str(un[3])
			var hours = _hours(name)
			var side = 1.0 if door_x - u0 < lu * 0.5 else -1.0      # the bench goes on the wider side of the door
			var bench = front + wd * side * minf(2.4, lu * 0.3) - wn * 0.75
			shops.append({"name": name, "front": front, "sign": front - wn * 1.23, "nrm": wn, "dir": wd, "node": node,
				"open": hours[0], "close": hours[1], "bench": bench, "yaw": atan2(wn.x, wn.z), "has_bench": lu > 5.0})


func _hours(name: String) -> Array:
	var n = name.to_lower()
	for k in ["grill", "domino", "mexican", "pizza", "tavern"]:
		if n.contains(k):
			return [11.0, 21.0]
	for k in ["bank", "insurance", "hearing", "funeral", "district"]:
		if n.contains(k):
			return [9.0, 17.0]
	for k in ["shell", "convenience", "dollar"]:
		if n.contains(k):
			return [6.0, 21.5]
	if n.contains("church"):
		return [9.0, 13.0]
	return [[7.0, 8.0, 9.0, 10.0][rng.randi() % 4], [17.0, 18.0, 19.0][rng.randi() % 3]]


func _civic() -> void:
	for k in ["school", "playground", "shelter", "church", "fire"]:
		if not L.CIVIC.has(k):
			continue
		var c: Dictionary = L.CIVIC[k]
		var p = W(Vector2(float(c.u), float(c.v)))
		var node = _on_node(p, 120.0)
		if node < 0:
			continue
		var gate: Vector3 = graph.pos[node]
		p.y = gate.y
		# The spot people use: toward the sidewalk from the building / equipment.
		var spot = p.lerp(gate, 0.45) if k in ["playground", "shelter"] else gate
		places[k] = {"gate": gate, "node": node, "spot": spot}


func _shops_near(p: Vector3, radius: float) -> Array:
	var out: Array = []
	for s in shops:
		if absf(s.front.x - p.x) < radius and absf(s.front.z - p.z) < radius and s.front.distance_to(p) < radius:
			out.append(s)
	return out


func _house_near(uv: Vector2) -> Dictionary:
	var best = {}
	var bd = INF
	for h in houses:
		if _used.has(h.lot):
			continue
		var d = (h.uv as Vector2).distance_squared_to(uv)
		if d < bd:
			bd = d
			best = h
	if not best.is_empty():
		_used[best.lot] = true
	return best


# --- Schedules ------------------------------------------------------------------------

func _agent(kind: String, h: Dictionary, preset := "townsfolk") -> Dictionary:
	var a = {"id": agents.size(), "kind": kind, "preset": preset, "seed": rng.randi() % 16, "scale": 1.0,
		"speed": rng.randf_range(1.15, 1.45), "home": h.door, "house": h, "pet": "", "side": rng.randf_range(0.15, 0.45),
		"sched": [], "v": null, "ei": -1}
	if preset != "townsfolk":
		a.seed = int(a.seed) % 5       # few outfits per trade: fewer meshes to build
	agents.append(a)
	return a


## Adds an entry; returns the hour they get there (straight-line estimate).
func E(a: Dictionary, h: float, stops: Array, act := "", opts := {}) -> float:
	var e = {"h": fposmod(h, 24.0), "stops": stops, "act": act, "inside": act == "in", "fair": false, "pause": 0.0,
		"speed": float(a.speed), "yaw": NAN, "data": null, "night": false}
	for k in opts:
		e[k] = opts[k]
	a.sched.append(e)
	var from: Vector3 = e.get("from", a.get("_at", a.home))
	var t = 0.0
	for s in stops:
		t += from.distance_to(s) * WALK_FACTOR / float(e.speed) + float(e.pause)
		from = s
	a["_at"] = from
	return h + t / sph


func _finish(a: Dictionary) -> void:
	a.sched.sort_custom(func(x, y): return x.h < y.h)
	var n = a.sched.size()
	for i in n:
		var e: Dictionary = a.sched[i]
		if not e.has("from"):
			var prev: Dictionary = a.sched[(i + n - 1) % n]
			e["from"] = prev.stops[-1] if n > 1 else a.home
		var nodes = PackedInt32Array()
		var cum = PackedFloat32Array()
		var from: Vector3 = e.from
		var t = 0.0
		for s in e.stops:
			nodes.append(_on_node(s, 80.0))
			t += from.distance_to(s) * WALK_FACTOR / float(e.speed)
			cum.append(t)
			t += float(e.pause)
			from = s
		e["nodes"] = nodes
		e["home"] = bool(e.inside) and (e.stops[-1] as Vector3).distance_to(a.home) < 0.5
		e["cum"] = cum
	a.erase("_at")
	a.erase("house")


func _porch_evening(a: Dictionary, h: Dictionary, after: float) -> void:
	var t = maxf(after + 0.4, rng.randf_range(18.4, 19.3))
	if t > 20.3:
		return
	E(a, t, [h.porch], "sit", {"fair": true, "yaw": h.yaw, "data": "chair"})
	E(a, minf(t + rng.randf_range(0.9, 1.7), 21.2), [h.door], "in")


func _people() -> void:
	var school = places.get("school", {})
	var play = places.get("playground", {})
	var park = places.get("shelter", {})
	for i in houses.size():
		var h: Dictionary = houses[i]
		if _used.has(h.lot):
			continue
		var roll = rng.randf()
		if roll < 0.22:
			# Works at the mill, the fairground or out of town: drives off, drives home.
			var a = _agent("commuter", h, "farmer" if rng.randf() < 0.3 else "townsfolk")
			E(a, rng.randf_range(6.2, 8.6), [h.drive], "in")
			var back = E(a, rng.randf_range(15.8, 18.2), [h.door], "in", {"from": h.drive})
			if rng.randf() < 0.35:
				_porch_evening(a, h, back)
		elif roll < 0.40:
			var near = _shops_near(h.door, 75.0)
			var a = _agent("shopper", h)
			if near.is_empty():
				_stroll_day(a, h)
				continue
			var s: Dictionary = near[rng.randi() % near.size()]
			var t = E(a, rng.randf_range(7.8, 11.0), [s.front], "in") + rng.randf_range(0.6, 1.3)
			if s.has_bench and rng.randf() < 0.4:
				E(a, t, [s.bench], "sit", {"fair": true, "yaw": s.yaw, "data": "bench"})
				t += rng.randf_range(1.0, 1.8)
			var near2 = _shops_near(s.front, 40.0)
			if near2.size() > 1 and rng.randf() < 0.5:
				var s2: Dictionary = near2[rng.randi() % near2.size()]
				if s2 != s:
					t = E(a, t, [s2.front], "in") + rng.randf_range(0.5, 1.0)
			t = E(a, t, [h.door], "in")
			if t < 17.5 and rng.randf() < 0.5:
				_porch_evening(a, h, t)
		elif roll < 0.52:
			_stroll_day(_agent("retiree", h, "farmer" if rng.randf() < 0.4 else "townsfolk"), h)
		elif roll < 0.62:
			var a = _agent("kid", h)
			a.scale = rng.randf_range(0.56, 0.68)
			a.speed = 1.5
			var r = rng.randf_range(0.0, 0.5)
			var yard: Vector3 = h.lawn[0] if not h.lawn.is_empty() else h.curb
			var after: Vector3 = yard
			if not park.is_empty() and h.door.distance_to(park.spot) < 70.0:
				after = park.spot + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
			if not school.is_empty() and h.door.distance_to(school.gate) < 75.0:
				E(a, 6.9 + r, [school.gate], "in")
				if not play.is_empty():
					E(a, 10.6 + r, [play.spot + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))], "play", {"from": school.gate})
					E(a, 11.9 + r, [school.gate], "in")
				E(a, 15.2 + r, [after], "play", {"fair": true, "from": school.gate})
			else:
				E(a, 7.2 + r, [h.curb], "in")       # the school bus
				E(a, 15.6 + r, [after], "play", {"fair": true, "from": h.curb})
			E(a, 18.6 + r, [h.door], "in")
		elif roll < 0.67:
			var a = _agent("dogwalker", h)
			a.pet = "dog"
			a.speed = 1.15
			for t in [rng.randf_range(6.3, 8.0), rng.randf_range(16.2, 17.6)]:
				var far: Vector3 = graph.pos[graph.wander(h.node, rng.randf_range(25.0, 45.0), rng)]
				E(a, t, [far, h.door], "in")
		elif roll < 0.70:
			var a = _agent("jogger", h, "coach")
			a.speed = 3.1
			var times = [rng.randf_range(5.8, 7.5)]
			if rng.randf() < 0.5:
				times.append(rng.randf_range(16.5, 18.0))
			for t in times:
				var stops: Array = []
				var nd: int = h.node
				for k in 3:
					nd = graph.wander(nd, rng.randf_range(45.0, 70.0), rng)
					stops.append(graph.pos[nd])
				stops.append(h.door)
				E(a, t, stops, "in")
		elif roll < 0.75 and i + 1 < houses.size():
			# Two neighbours who meet on the sidewalk for a chat.
			var h2: Dictionary = houses[i + 1]
			if _used.has(h2.lot) or h2.door.distance_to(h.door) > 60.0:
				continue
			_used[h2.lot] = true
			var m: Vector3 = graph.pos[_on_node(h.curb.lerp(h2.curb, 0.5), 80.0)]
			var t0 = rng.randf_range(9.0, 16.5)
			var long = rng.randf_range(1.6, 3.0)
			var pair = [_agent("chatter", h), _agent("chatter", h2)]
			for k in 2:
				var hk: Dictionary = [h, h2][k]
				var off = Vector3(0.42 if k == 0 else -0.42, 0, 0)
				var arrive = E(pair[k], t0, [m + off], "chat", {"fair": true, "data": m - off})
				var back = E(pair[k], maxf(arrive, t0) + long, [hk.door], "in")
				if k == 0:
					_porch_evening(pair[k], hk, back)


func _stroll_day(a: Dictionary, h: Dictionary) -> void:
	var t = rng.randf_range(6.6, 8.6)
	E(a, t, [h.porch], "sit", {"fair": true, "yaw": h.yaw, "data": "chair"})
	t += rng.randf_range(1.2, 2.6)
	var far: Vector3 = graph.pos[graph.wander(h.node, rng.randf_range(25.0, 45.0), rng)]
	t = E(a, t, [far, h.porch], "sit", {"fair": true, "yaw": h.yaw, "data": "chair"})
	t = maxf(t + 0.8, rng.randf_range(13.5, 15.5))
	if not h.lawn.is_empty() and rng.randf() < 0.45:
		E(a, t, [h.lawn[0]], "mow", {"fair": true, "data": h.lawn})
		t += rng.randf_range(1.6, 2.6)
		E(a, t, [h.porch], "sit", {"fair": true, "yaw": h.yaw, "data": "chair"})
	E(a, rng.randf_range(maxf(t + 0.6, 18.8), 20.9), [h.door], "in")


## Shopkeepers live over the shop: sweep the front before opening, lunch on
## the bench, sweep again at closing.
func _keepers() -> void:
	for s in shops:
		if rng.randf() < 0.25:
			continue
		var h = {"door": s.front, "lot": ""}
		var a = _agent("keeper", h)
		var sweep = [s.front + s.dir * 1.8 + s.nrm * 0.3, s.front - s.dir * 1.8 + s.nrm * 0.3]
		E(a, float(s.open) - rng.randf_range(0.5, 0.9), [sweep[0]], "sweep", {"data": sweep, "fair": true})
		E(a, float(s.open) + rng.randf_range(0.05, 0.3), [s.front], "in")
		if s.has_bench and rng.randf() < 0.55 and float(s.open) < 11.0 and float(s.close) > 14.0:
			var t = rng.randf_range(12.0, 13.0)
			E(a, t, [s.bench], "sit", {"fair": true, "yaw": s.yaw, "data": "bench"})
			E(a, t + rng.randf_range(0.7, 1.2), [s.front], "in")
		E(a, float(s.close) - 0.15, [sweep[1]], "sweep", {"data": sweep, "fair": true})
		E(a, float(s.close) + rng.randf_range(0.4, 0.8), [s.front], "in")


## Mail carriers: a dozen mailboxes down one side of a street, then back to
## the truck.
func _carriers() -> void:
	var by_street := {}
	for h in houses:
		if h.street == "":
			continue
		if not by_street.has(h.street):
			by_street[h.street] = []
		by_street[h.street].append(h)
	var names: Array = []
	for k in by_street:
		if by_street[k].size() >= 10:
			var c = Vector2.ZERO
			for h in by_street[k]:
				c += h.uv
			c /= by_street[k].size()
			names.append([c.distance_to(Vector2(-140.0, 45.0)), k])
	names.sort_custom(func(x, y): return x[0] < y[0])
	for ci in mini(4, names.size()):
		var hs: Array = by_street[names[ci][1]]
		# Along the street's long axis, the side most of them are on.
		var lo = Vector2(INF, INF)
		var hi = Vector2(-INF, -INF)
		for h in hs:
			lo = lo.min(h.uv)
			hi = hi.max(h.uv)
		var along_u = (hi.x - lo.x) > (hi.y - lo.y)
		var mid = (lo.y + hi.y) * 0.5 if along_u else (lo.x + hi.x) * 0.5
		var side: Array = []
		for h in hs:
			if ((h.uv.y if along_u else h.uv.x) > mid) == (ci % 2 == 0):
				side.append(h)
		if side.size() < 5:
			side = hs.duplicate()
		side.sort_custom(func(x, y): return (x.uv.x < y.uv.x) if along_u else (x.uv.y < y.uv.y))
		var stops: Array = []
		for h in side.slice(0, 12):
			stops.append(h.curb)
		var a = _agent("carrier", {"door": stops[0], "lot": ""}, "courier")
		a.speed = 1.45
		a.side = 0.0
		if ci == 0:
			a.pet = "cat"           # the cat that follows the mail carrier
		E(a, 9.0 + ci * 0.4, stops, "in", {"pause": 2.2, "from": stops[0]})


# --- The one-offs ---------------------------------------------------------------------

func _specials() -> void:
	# The man who always loses his hat in the wind.
	var h = _house_near(Vector2(-150.0, 70.0))
	if not h.is_empty():
		var a = _agent("hatman", h)
		for sd in 64:
			if str(PersonBuilder.describe("townsfolk", sd).hat) == "":
				a.seed = sd        # bare-headed: the hat is his own
				break
		for t in [7.6, 13.8]:
			var stops: Array = []
			var nd: int = h.node
			for k in 2:
				nd = graph.wander(nd, 30.0, rng)
				stops.append(graph.pos[nd])
			stops.append(h.door)
			E(a, t, stops, "in")
	# A couple arguing about directions at Central Ave and State St.
	var corner = _on_node(W(Vector2(float(L.STOPS[0][0]) + 9.0, float(L.STOPS[0][1]) + 9.0)), 60.0)
	if corner >= 0:
		var m: Vector3 = graph.pos[corner]
		for k in 2:
			var hk = _house_near(Vector2(-55.0, 25.0))
			if hk.is_empty():
				break
			var a = _agent("lost", hk)
			a.seed = 11 + k * 5
			var off = Vector3(0.5 if k == 0 else -0.5, 0, 0)
			E(a, 9.2, [m + off], "argue", {"data": m - off})
			E(a, 15.5, [hk.door], "in")
	# The kid who salutes the drone.
	h = _house_near(Vector2(-125.0, 100.0))
	if not h.is_empty():
		var a = _agent("cadet", h)
		a.scale = 0.62
		a.seed = 7
		E(a, 6.4, [h.curb], "salute", {"yaw": h.yaw})
		E(a, 7.6, [h.door], "in")
		E(a, 15.3, [h.curb], "salute", {"yaw": h.yaw})
		E(a, 19.2, [h.door], "in")
	# The sleepwalker: the only soul out at night.
	h = _house_near(Vector2(-185.0, 30.0))
	if not h.is_empty():
		var a = _agent("sleepwalker", h, "doctor")
		a.speed = 0.7
		var far: Vector3 = graph.pos[graph.wander(h.node, 32.0, rng)]
		E(a, 1.0, [far, h.door], "in", {"night": true})
	# The pigeon lady on her bench.
	var best = {}
	for s in shops:
		if s.has_bench and (best.is_empty() or s.front.distance_to(W(Vector2(-140, 0))) < best.front.distance_to(W(Vector2(-140, 0)))):
			best = s
	h = _house_near(Vector2(-170.0, -40.0))
	if not best.is_empty() and not h.is_empty():
		var a = _agent("pigeons", h)
		a.seed = 19
		best.has_bench = false        # hers
		E(a, 8.4, [best.bench], "sit", {"yaw": best.yaw, "data": "bench", "fair": true})
		E(a, 17.4, [h.door], "in")
	# The man who checks his mailbox on the hour, every hour.
	h = _house_near(Vector2(-100.0, 100.0))
	if not h.is_empty():
		var a = _agent("mailbox", h, "farmer")
		a.seed = 5
		var box: Vector3 = h.curb.lerp(h.drive, 0.6)
		for hr in range(8, 19):
			E(a, float(hr), [box], "peek", {"yaw": h.yaw + PI})
			E(a, float(hr) + 0.55, [h.porch], "sit", {"yaw": h.yaw, "data": "chair"})
		E(a, 19.3, [h.door], "in")
	# The dog that walks its owner.
	h = _house_near(Vector2(-230.0, 60.0))
	if not h.is_empty():
		var a = _agent("dragged", h)
		a.pet = "bigdog"
		a.speed = 3.0
		for t in [8.2, 16.4]:
			var stops: Array = []
			var nd: int = h.node
			for k in 3:
				nd = graph.wander(nd, 50.0, rng)
				stops.append(graph.pos[nd])
			stops.append(h.door)
			E(a, t, stops, "in")
	# The drone's biggest fan, on Central Ave.
	h = _house_near(Vector2(-140.0, 20.0))
	var fan_node = _on_node(W(Vector2(-140.0, 8.0)), 60.0)
	if not h.is_empty() and fan_node >= 0:
		var a = _agent("fan", h)
		a.seed = 23
		E(a, 9.0, [graph.pos[fan_node] + Vector3(0.3, 0, 0.3)], "fan")
		E(a, 18.0, [h.door], "in")
	# The twins, who go everywhere in step.
	h = _house_near(Vector2(-110.0, 50.0))
	if not h.is_empty():
		var stops: Array = []
		var nd: int = h.node
		for k in 2:
			nd = graph.wander(nd, 30.0, rng)
			stops.append(graph.pos[nd])
		stops.append(h.door)
		for k in 2:
			var a = _agent("twin", h)
			a.seed = 14
			a.speed = 1.25
			a.side = 0.55 if k == 0 else -0.35
			for t in [9.5, 15.0]:
				E(a, t, stops, "in")
