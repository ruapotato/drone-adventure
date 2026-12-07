extends RefCounted
## The town's sidewalks as a path graph, made from the road plan
## (features/roads: every town street has a sidewalk of `spec.walk` metres
## beyond its asphalt on both sides). One node every STEP metres down the
## middle of each sidewalk, at the sidewalk's own height (road surface +
## curb), so walkers snap to the ground without a single ray.
##
## Edges: along each sidewalk; across the street at every junction (a
## crosswalk either side of the street coming in); a side street's sidewalk
## ends stitched to the sidewalk it meets. Paths come from AStar3D, so
## people cross at the corners. Read-only once built: build() may run on a
## worker thread.

const STEP := 9.0
const CURB := 0.27                # road_mesher: LIFT (0.12) + CURB_H (0.14) + a hair
const CELL := 24.0

var pos := PackedVector3Array()        # node -> world position
var road_of := PackedInt32Array()      # node -> plan road index
var astar := AStar3D.new()
var crossings := {}                    # Vector2i(lo, hi) -> true: an edge over asphalt
var main := PackedByteArray()          # node -> 1 if in the largest connected part
var stats := {}

var _cells := {}                       # Vector2i -> PackedInt32Array (main-part nodes)
var _ends: Array = []                  # [node, outward dir (Vector2), road]


func build(plan: Dictionary) -> void:
	var roads: Array = plan.get("roads", [])
	var extra := {}                    # road index -> [s...] where a crosswalk goes
	var mouths := {}                   # road index -> [[s0, s1, side]...]: a side street's mouth
	for j in plan.get("junctions", []):
		var pr: Dictionary = roads[j.parent]
		var ch: Dictionary = roads[j.road]
		if not _is_town(pr) or not _is_town(ch):
			continue
		var off = _half_width(ch, 0.0 if j.get("start", false) else float(ch.length)) + _walk(ch) * 0.5 + 0.4
		if not extra.has(j.parent):
			extra[j.parent] = []
			mouths[j.parent] = []
		var jc = _centre(pr, float(j.parent_s))
		mouths[j.parent].append([float(j.parent_s) - off - 0.1, float(j.parent_s) + off + 0.1, signf((j.dir as Vector2).dot(jc.nm))])
		for s in [float(j.parent_s) - off, float(j.parent_s) + off]:
			if s > 1.0 and s < float(pr.length) - 1.0:
				extra[j.parent].append(s)
	var chains: Array = []             # [road, side, PackedInt32Array nodes]
	var cross_pairs: Array = []
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		if not _is_town(r) or float(r.length) < 6.0:
			continue
		var s0 = 0.0
		var s1 = float(r.length)
		if int(r.get("parent_a", -1)) >= 0:
			var pa: Dictionary = roads[int(r.parent_a)]
			s0 = _half_width(pa, float(r.parent_a_s)) + _walk(pa) * 0.5
		if int(r.get("parent", -1)) >= 0:
			var pb: Dictionary = roads[int(r.parent)]
			s1 -= _half_width(pb, float(r.parent_s)) + _walk(pb) * 0.5
		if s1 - s0 < 2.0:
			continue
		# Sample distances: the crosswalks exactly, the rest every STEP.
		var marks: Array = []
		for s in extra.get(ri, []):
			if s > s0 + 1.0 and s < s1 - 1.0:
				marks.append(s)
		marks.sort()
		var ss: Array = [s0]
		var is_cross: Array = [false]
		for m in marks + [s1]:
			var a: float = ss[-1]
			if m - a < 1.5:
				if m != s1:
					is_cross[-1] = true
					continue
				ss[-1] = m
				continue
			var n = maxi(1, int(ceil((m - a) / STEP)))
			for k in range(1, n + 1):
				ss.append(lerpf(a, m, float(k) / n))
				is_cross.append(k == n and m != s1)
		var ids := {-1.0: PackedInt32Array(), 1.0: PackedInt32Array()}
		for k in ss.size():
			var c = _centre(r, ss[k])
			var off = c.hw + _walk(r) * 0.5
			for side in [-1.0, 1.0]:
				var q: Vector2 = c.p + c.nm * side * off
				var id = pos.size()
				pos.append(Vector3(q.x, c.y + CURB, q.y))
				road_of.append(ri)
				astar.add_point(id, pos[id])
				if k > 0:
					astar.connect_points(ids[side][-1], id)
					for mo in mouths.get(ri, []):
						if mo[2] == side and ss[k - 1] >= mo[0] and ss[k] <= mo[1]:
							crossings[_key(ids[side][-1], id)] = true     # over the side street's asphalt
				ids[side].append(id)
			if is_cross[k]:
				cross_pairs.append(Vector2i(ids[-1.0][-1], ids[1.0][-1]))
		for side in [-1.0, 1.0]:
			var arr: PackedInt32Array = ids[side]
			chains.append([ri, side, arr])
			_ends.append([arr[0], (_xz(pos[arr[0]]) - _xz(pos[arr[1]])).normalized(), ri])
			_ends.append([arr[-1], (_xz(pos[arr[-1]]) - _xz(pos[arr[-2]])).normalized(), ri])
	# A coarse hash of every node, for the stitching.
	var all := {}
	for i in pos.size():
		var key = Vector2i(floori(pos[i].x / CELL), floori(pos[i].z / CELL))
		if not all.has(key):
			all[key] = PackedInt32Array()
		all[key].append(i)
	# Crosswalks.
	for cp in cross_pairs:
		_cross(cp.x, cp.y)
	# Sidewalk ends: join the sidewalk they run into; a street that simply
	# carries on (Central Ave either side of Main Street) joins end to end.
	var stitched = 0
	var bridged = 0
	for e in _ends:
		var id: int = e[0]
		var best = _near(all, pos[id], 15.0, e[2])
		if best >= 0:
			astar.connect_points(id, best)
			if _xz(pos[id]).distance_to(_xz(pos[best])) > 4.5:
				crossings[_key(id, best)] = true
			stitched += 1
			continue
		var bd = 130.0
		for o in _ends:
			if o[2] == e[2]:
				continue
			var d: Vector2 = _xz(pos[o[0]]) - _xz(pos[id])
			var dl = d.length()
			if dl < bd and dl > 0.1 and (d / dl).dot(e[1]) > 0.985:
				bd = dl
				best = o[0]
		if best >= 0:
			astar.connect_points(id, best)
			crossings[_key(id, best)] = true
			bridged += 1
	# Largest connected part.
	main.resize(pos.size())
	var seen := PackedInt32Array()
	seen.resize(pos.size())
	var best_comp = 0
	var best_n = 0
	var comp = 0
	for i in pos.size():
		if seen[i] != 0:
			continue
		comp += 1
		var n = 0
		var stack: Array = [i]
		seen[i] = comp
		while not stack.is_empty():
			var c: int = stack.pop_back()
			n += 1
			for nb in astar.get_point_connections(c):
				if seen[nb] == 0:
					seen[nb] = comp
					stack.append(nb)
		if n > best_n:
			best_n = n
			best_comp = comp
	for i in pos.size():
		main[i] = 1 if seen[i] == best_comp else 0
		if main[i] == 1:
			var key = Vector2i(floori(pos[i].x / CELL), floori(pos[i].z / CELL))
			if not _cells.has(key):
				_cells[key] = PackedInt32Array()
			_cells[key].append(i)
	stats = {"nodes": pos.size(), "main": best_n, "parts": comp, "chains": chains.size(), "crossings": crossings.size(),
		"stitched": stitched, "bridged": bridged}


func _cross(a: int, b: int) -> void:
	astar.connect_points(a, b)
	crossings[_key(a, b)] = true


static func _key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _is_town(r: Dictionary) -> bool:
	return (r.get("spec", {}) as Dictionary).get("town", false)


static func _walk(r: Dictionary) -> float:
	return float((r.get("spec", {}) as Dictionary).get("walk", 1.7))


static func _half_width(r: Dictionary, s: float) -> float:
	var S: PackedFloat32Array = r.s
	var i = clampi(S.bsearch(s), 1, S.size() - 1)
	var t = clampf((s - S[i - 1]) / maxf(S[i] - S[i - 1], 0.001), 0.0, 1.0)
	return lerpf(r.w[i - 1], r.w[i], t) * 0.5


static func _centre(r: Dictionary, s: float) -> Dictionary:
	var S: PackedFloat32Array = r.s
	var P: PackedVector2Array = r.pts
	var i = clampi(S.bsearch(s), 1, S.size() - 1)
	var t = clampf((s - S[i - 1]) / maxf(S[i] - S[i - 1], 0.001), 0.0, 1.0)
	var tg: Vector2 = (P[mini(i + 1, P.size() - 1)] - P[maxi(i - 2, 0)]).normalized()
	return {"p": P[i - 1].lerp(P[i], t), "nm": Vector2(-tg.y, tg.x), "y": lerpf(r.y[i - 1], r.y[i], t),
		"hw": lerpf(r.w[i - 1], r.w[i], t) * 0.5}


func _near(cells: Dictionary, p: Vector3, radius: float, not_road := -1) -> int:
	var best = -1
	var bd = radius * radius
	var c = Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var r = int(ceil(radius / CELL))
	for kz in range(c.y - r, c.y + r + 1):
		for kx in range(c.x - r, c.x + r + 1):
			var list = cells.get(Vector2i(kx, kz))
			if list == null:
				continue
			for i in list:
				if road_of[i] == not_road:
					continue
				var dx = pos[i].x - p.x
				var dz = pos[i].z - p.z
				var d2 = dx * dx + dz * dz
				if d2 < bd:
					bd = d2
					best = i
	return best


## The nearest sidewalk node (in the connected network) to a world point; -1 if none within `radius`.
func nearest(p: Vector3, radius := 60.0) -> int:
	return _near(_cells, p, radius)


## Node ids from a to b along the sidewalks (empty if there is no way).
func route(a: int, b: int) -> PackedInt64Array:
	if a < 0 or b < 0:
		return PackedInt64Array()
	return astar.get_id_path(a, b)


func is_crossing(a: int, b: int) -> bool:
	return crossings.has(_key(a, b))


## A node about `dist` metres of sidewalk away from `from` (a seeded wander that never turns straight back).
func wander(from: int, dist: float, rng: RandomNumberGenerator) -> int:
	var cur = from
	var prev = -1
	var left = dist
	while left > 0.0:
		var opts: Array = []
		for nb in astar.get_point_connections(cur):
			if nb != prev and main[nb] == 1 and not is_crossing(cur, nb):
				opts.append(nb)
		if opts.is_empty():
			for nb in astar.get_point_connections(cur):
				if nb != prev and main[nb] == 1:
					opts.append(nb)
		if opts.is_empty():
			break
		var nx: int = opts[rng.randi() % opts.size()]
		left -= pos[cur].distance_to(pos[nx])
		prev = cur
		cur = nx
	return cur
