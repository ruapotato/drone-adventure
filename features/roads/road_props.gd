extends RefCounted
## Roadside detail for the planned network, per chunk (road_mesher.CHUNK):
##   power poles + sagging lines along Rochester Road (poles are MultiMesh;
##   the lines are thin boxes with thin capsule collision: a classic gap),
##   pasture fences (MultiMesh posts + sheared barbed-wire strands), creek
##   bridges (concrete on paved roads, timber on gravel, with collision),
##   junction signs with network distances, mailboxes, parked pickups.
## Everything is built off-tree (thread-safe, like features/poi); roads.gd
## attaches it. Boxes go through features/indoor/builder.gd, so props share
## the buildings' one surface shader.

const Builder = preload("res://features/indoor/builder.gd")
const Mesher = preload("res://features/roads/road_mesher.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const PARKED_SCRIPT := "res://features/roads/parked_vehicle.gd"

const POLE_SPACING := 44.0
const POLE_H := 8.6
const ARM_Y := 7.95
const INS_Y := 8.2
const INS_X := 0.78
const WIRE_SAG := 0.022         # sag / span
const WIRE_SEGS := 8
const WIRE_R := 0.05            # collision capsule radius (visual wire is 3 cm)
const FENCE_STEP := 3.2
const FENCE_JUNCTION_CLEAR := 11.0

const WOOD := Color("#6b5038")
const WOOD_D := Color("#4e3a29")
const INSUL := Color("#7fa59a")
const WIRE := Color("#1d1d1d")
const SIGN_G := Color("#1f5f3f")
const SIGN_Y := Color("#e3b825")
const SIGN_POST := Color("#8a8f94")
const CONCRETE := Color("#a3a097")
const STEEL := Color("#6f777e")
const MAILBOX := Color("#2b2f33")
const PLANK := Color("#8d7253")
const FENCE_POST := Color("#7a6248")
const TRUCK_COLORS := [Color("#7b2b25"), Color("#2f4f73"), Color("#d8d2bf"), Color("#3f5f3a"), Color("#a0a4a8")]
const TIRE := Color("#1c1c1c")
const GLASS := Color("#26313b")
const CHROME := Color("#c8c8c8")
const LOG := Color("#6a4c33")
const LOG_END := Color("#c9a26b")

static func kinds(b) -> void:
	b.kinds = {
		WOOD: b.K_WOOD, WOOD_D: b.K_WOOD, INSUL: b.K_PLAIN, WIRE: b.K_METAL, SIGN_G: b.K_PAINTED_METAL,
		SIGN_Y: b.K_PAINTED_METAL, SIGN_POST: b.K_METAL, CONCRETE: b.K_CONCRETE, STEEL: b.K_METAL,
		MAILBOX: b.K_PAINTED_METAL, PLANK: b.K_PLANKS, FENCE_POST: b.K_WOOD, TIRE: b.K_PLAIN, GLASS: b.K_PLAIN,
		CHROME: b.K_METAL, LOG: b.K_WOOD, LOG_END: b.K_WOOD,
	}
	for c in TRUCK_COLORS:
		b.kinds[c] = b.K_PAINTED_METAL


# =====================================================================================
# Shared unit meshes (built once)
# =====================================================================================

static var _meshes := {}
static var _mesh_mutex := Mutex.new()


static func unit_mesh(key: String) -> Mesh:
	_mesh_mutex.lock()
	var m = _meshes.get(key)
	if m == null:
		m = _make_unit(key)
		_meshes[key] = m
	_mesh_mutex.unlock()
	return m


static func _make_unit(key: String) -> Mesh:
	var tmp = Node3D.new()
	var b = Builder.new(tmp, null, hash(key))
	kinds(b)
	b.jitter = 0.0
	match key:
		"pole":
			b.cube(-0.13, 0.13, -0.8, POLE_H, -0.13, 0.13, WOOD)
			b.cube(-1.0, 1.0, ARM_Y - 0.07, ARM_Y + 0.07, -0.07, 0.07, WOOD_D)
			for sx in [-INS_X, INS_X]:
				b.cube(sx - 0.05, sx + 0.05, ARM_Y + 0.07, INS_Y, -0.05, 0.05, INSUL)
			# Diagonal braces under the arm.
			b.beam(Vector3(0, ARM_Y - 0.7, 0), Vector3(-0.6, ARM_Y - 0.06, 0), 0.05, WOOD_D, false)
			b.beam(Vector3(0, ARM_Y - 0.7, 0), Vector3(0.6, ARM_Y - 0.06, 0), 0.05, WOOD_D, false)
		"fence_post":
			b.cube(-0.055, 0.055, -0.3, 1.15, -0.055, 0.055, FENCE_POST)
		"fence_wire":
			for y in [0.42, 0.72, 1.02]:
				b.cube(0.0, 1.0, y - 0.007, y + 0.007, -0.007, 0.007, WIRE)
	b.finish()
	var mesh: Mesh = null
	for c in tmp.get_children():
		if c is MeshInstance3D:
			mesh = c.mesh
	tmp.free()
	return mesh


# =====================================================================================
# Planning the props (pure data)
# =====================================================================================

## Returns {"poles": [Transform3D], "wires": [[a, b, sag]], "fences": [[a: Vector3, b: Vector3]],
##          "posts": [Vector3], "signs": [...], "mailboxes": [...], "pickups": [...]}
static func plan_props(plan: Dictionary, P, index) -> Dictionary:
	var out = {"poles": [], "wires": [], "posts": [], "fences": [], "signs": [], "mailboxes": [], "pickups": [],
		"bridges": plan.bridges}
	var roads: Array = plan.roads
	var by_id = {}
	for r in roads:
		by_id[r.id] = r
	_power_lines(plan, P, by_id, out)
	_fences(plan, P, index, out)
	_signs(plan, P, by_id, out)
	_mailboxes_pickups(plan, P, out)
	return out


static func frame(r: Dictionary, s_at: float) -> Dictionary:
	var s: PackedFloat32Array = r.s
	var n = s.size()
	var i = clampi(s.bsearch(s_at), 1, n - 1)
	var f = clampf((s_at - s[i - 1]) / maxf(s[i] - s[i - 1], 0.001), 0.0, 1.0)
	var p = (r.pts[i - 1] as Vector2).lerp(r.pts[i], f)
	var tg = ((r.pts[i] as Vector2) - (r.pts[i - 1] as Vector2)).normalized()
	return {"p": p, "tg": tg, "nm": Vector2(-tg.y, tg.x), "y": lerpf(r.y[i - 1], r.y[i], f), "w": r.w[i], "i": i}


static func _junction_points(plan: Dictionary) -> Array:
	var out = []
	for j in plan.junctions:
		out.append(j.p)
	for r in plan.roads:
		out.append(r.pts[0])
		out.append(r.pts[r.pts.size() - 1])
	return out


static func _on_bridge(r: Dictionary, plan: Dictionary, s: float, pad: float) -> bool:
	for bi in r.bridges:
		var b = plan.bridges[bi]
		if s > b.s0 - pad and s < b.s1 + pad:
			return true
	return false


# --- Power lines ---------------------------------------------------------------------------

static func _power_lines(plan: Dictionary, P, by_id: Dictionary, out: Dictionary) -> void:
	var jp = _junction_points(plan)
	var ms = plan.get("main_street", {})
	var chains = {}
	# county_west starts at Main Street's NE end heading out (+x of the street):
	# the street's poles stand on its local +z side, which is the road's +nm.
	for spec in [["county_west", 1.0], ["county_east", 1.0], ["south_road", -1.0]]:
		if not by_id.has(spec[0]):
			continue
		var r = by_id[spec[0]]
		var poles = []
		var s = 12.0
		while s < r.length - 6.0:
			var placed = false
			for d in [0.0, 4.0, -4.0, 8.0, -8.0, 12.0, -12.0, 16.0]:
				var ss = clampf(s + d, 4.0, r.length - 4.0)
				var fr = frame(r, ss)
				var off = maxf(fr.w * 0.5 + 2.4, 5.6)
				var q: Vector2 = fr.p + fr.nm * spec[1] * off
				if not _pole_ok(P, plan, r, ss, q, jp):
					continue
				poles.append({"q": q, "s": ss, "nm": fr.nm * spec[1], "tg": fr.tg})
				placed = true
				s = ss
				break
			s += POLE_SPACING if placed else 8.0
		chains[spec[0]] = poles
	# Each pole faces across the line (arm perpendicular to the spans).
	var xfs = {}
	for id in chains:
		var poles: Array = chains[id]
		var xf = []
		for k in poles.size():
			var a: Vector2 = poles[maxi(k - 1, 0)].q
			var c: Vector2 = poles[mini(k + 1, poles.size() - 1)].q
			var dir = (c - a).normalized() if c != a else poles[k].tg
			var y = P.height_at(poles[k].q.x, poles[k].q.y)
			var t = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3(poles[k].q.x, y, poles[k].q.y))
			xf.append(t)
			out.poles.append(t)
		for k in xf.size() - 1:
			_span(out, xf[k], xf[k + 1])
		xfs[id] = xf
	# Join the chains: across the covered bridge, and onto Main Street's poles.
	if xfs.has("county_west") and xfs.has("county_east") and xfs.county_west.size() > 1 and xfs.county_east.size() > 1:
		_span(out, xfs.county_west[-1], xfs.county_east[0])
	if not ms.is_empty():
		var mo: Vector3 = ms.origin
		var mb = Basis(Vector3.UP, ms.yaw)
		for spec in [["county_west", 44.0], ["south_road", -44.0]]:
			if not xfs.has(spec[0]) or xfs[spec[0]].size() < 2:
				continue
			# Main Street's poles stand at local z 6.73 and carry their arm along local z.
			var street = Transform3D(mb * Basis(Vector3.UP, -PI * 0.5), mo + mb * Vector3(spec[1], -0.05, 6.73))
			_span(out, street, xfs[spec[0]][0])


static func _pole_ok(P, plan: Dictionary, r: Dictionary, s: float, q: Vector2, jp: Array) -> bool:
	if P.obstacle_at(q, 0.8):
		return false
	var h = P.height_at(q.x, q.y)
	if h < P.WET_Y + 0.4:
		return false
	for o in [Vector2(2.5, 0), Vector2(-2.5, 0), Vector2(0, 2.5), Vector2(0, -2.5)]:
		if P.height_at(q.x + o.x, q.y + o.y) < P.WET_Y + 0.1:
			return false
	if _on_bridge(r, plan, s, 6.0):
		return false
	for p in jp:
		if q.distance_to(p) < 9.0:
			return false
	return true


## Two wires between the insulators of two poles (catenary-ish sag).
static func _span(out: Dictionary, a: Transform3D, b: Transform3D) -> void:
	var ins = [Vector3(-INS_X, INS_Y, 0), Vector3(INS_X, INS_Y, 0)]
	var pa = [a * ins[0], a * ins[1]]
	var pb = [b * ins[0], b * ins[1]]
	# Pair the insulators so the wires don't cross.
	if pa[0].distance_to(pb[0]) + pa[1].distance_to(pb[1]) > pa[0].distance_to(pb[1]) + pa[1].distance_to(pb[0]):
		pb = [pb[1], pb[0]]
	for k in 2:
		var span = pa[k].distance_to(pb[k])
		if span > 130.0 or span < 1.0:
			continue
		out.wires.append([pa[k], pb[k], span * WIRE_SAG])


static func wire_points(a: Vector3, b: Vector3, sag: float) -> PackedVector3Array:
	var pts = PackedVector3Array()
	for k in WIRE_SEGS + 1:
		var t = float(k) / WIRE_SEGS
		pts.append(a.lerp(b, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0))
	return pts


# --- Fences --------------------------------------------------------------------------------

static func _fences(plan: Dictionary, P, index, out: Dictionary) -> void:
	var jp = _junction_points(plan)
	for r in plan.roads:
		if r.length < 30.0 or r.get("spec", {}).get("town", false):
			continue
		for side in [-1.0, 1.0]:
			var run = []
			var s = 6.0
			while s < r.length - 6.0:
				var fr = frame(r, s)
				var off = fr.w * 0.5 + (3.6 if r.kind == "paved" else 2.4)
				var q: Vector2 = fr.p + fr.nm * side * off
				var ok = _fence_ok(P, plan, r, s, q, jp, index, off)
				if ok:
					run.append(Vector3(q.x, P.height_at(q.x, q.y), q.y))
				if not ok or s + FENCE_STEP >= r.length - 6.0:
					_emit_fence(run, out)
					run = []
				s += FENCE_STEP


static func _fence_ok(P, plan: Dictionary, r: Dictionary, s: float, q: Vector2, jp: Array, index, off: float) -> bool:
	var n = P.node_of(q.x, q.y)
	if P.valley[n] < 0.4 or P.forest[n] > 0.4:
		return false
	if P.obstacle_at(q, 1.0):
		return false
	if P.height_at(q.x, q.y) < P.WET_Y + 0.6:
		return false
	for o in [Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3)]:
		if P.height_at(q.x + o.x, q.y + o.y) < P.WET_Y + 0.2:
			return false
	for a in [r.anchor_a, r.anchor_b]:
		if a.has("kind") and a.kind in ["bridge", "street"]:
			var ds = s if a == r.anchor_a else r.length - s
			if ds < 40.0:
				return false
	if _on_bridge(r, plan, s, 10.0):
		return false
	for p in jp:
		if q.distance_to(p) < FENCE_JUNCTION_CLEAR + off:
			return false
	# Not across another road.
	if index != null and index.distance_excluding(q, r.index) < 3.0:
		return false
	return true


static func _emit_fence(run: Array, out: Dictionary) -> void:
	if run.size() < 4:
		return
	for k in run.size():
		out.posts.append(run[k])
		if k > 0:
			out.fences.append([run[k - 1], run[k]])


# --- Signs ---------------------------------------------------------------------------------

## Network graph for sign distances: nodes are road ends and junctions,
## edges run along roads; Main Street and the covered bridge link roads.
static func _graph(plan: Dictionary, by_id: Dictionary) -> Dictionary:
	var g = {}   # node key -> [[other, length]]
	var key = func(ri: int, s: float) -> String: return "%d:%d" % [ri, roundi(s)]
	var stops = {}
	for r in plan.roads:
		stops[r.index] = [0.0, r.length]
	for r in plan.roads:
		if r.parent >= 0:
			stops[r.parent].append(r.parent_s)
	var link = func(a: String, b: String, l: float):
		if not g.has(a):
			g[a] = []
		if not g.has(b):
			g[b] = []
		g[a].append([b, l])
		g[b].append([a, l])
	for r in plan.roads:
		var st: Array = stops[r.index]
		st.sort()
		for k in st.size() - 1:
			link.call(key.call(r.index, st[k]), key.call(r.index, st[k + 1]), st[k + 1] - st[k])
		if r.parent >= 0:
			link.call(key.call(r.index, r.length), key.call(r.parent, r.parent_s), 0.0)
	var dests = {}
	if by_id.has("county_west"):
		var cw = by_id.county_west
		link.call("sutherlin", key.call(cw.index, 0.0), 46.0)
		dests["Sutherlin"] = "sutherlin"
		if by_id.has("south_road"):
			link.call("sutherlin", key.call(by_id.south_road.index, 0.0), 46.0)
		if by_id.has("county_east"):
			var bl = (cw.pts[cw.pts.size() - 1] as Vector2).distance_to(by_id.county_east.pts[0])
			link.call("bridge", key.call(cw.index, cw.length), bl * 0.5)
			link.call("bridge", key.call(by_id.county_east.index, 0.0), bl * 0.5)
			dests["Rochester Covered Bridge"] = "bridge"
	for r in plan.roads:
		if r.dest != "" and r.parent >= 0:
			dests[r.dest] = key.call(r.index, 0.0)
	if by_id.has("south_road"):
		dests["Roseburg"] = key.call(by_id.south_road.index, by_id.south_road.length)
	return {"g": g, "dests": dests, "key": key}


static func _dijkstra(g: Dictionary, src: String) -> Dictionary:
	var dist = {src: 0.0}
	var open = [src]
	while not open.is_empty():
		var bi = 0
		for k in open.size():
			if dist[open[k]] < dist[open[bi]]:
				bi = k
		var cur = open[bi]
		open.remove_at(bi)
		for e in g.get(cur, []):
			var nd = dist[cur] + e[1]
			if nd < dist.get(e[0], INF):
				if not dist.has(e[0]):
					open.append(e[0])
				dist[e[0]] = nd
	return dist


static func miles(m: float) -> String:
	var mi = maxf(m / 1609.0, 0.1)
	return ("%.1f mi" % mi) if mi < 10.0 else ("%d mi" % roundi(mi))


static func _signs(plan: Dictionary, P, by_id: Dictionary, out: Dictionary) -> void:
	var gr = _graph(plan, by_id)
	var g: Dictionary = gr.g
	var key: Callable = gr.key
	# 1. A sign at every spur junction that leads somewhere: the spur's
	# destination, plus the main places along the parent road.
	for r in plan.roads:
		if r.parent < 0 or r.dest == "" or r.get("spec", {}).get("cabin", false):
			continue
		var pr = plan.roads[r.parent]
		var jn = r.pts[r.pts.size() - 1]
		var into = ((r.pts[maxi(0, r.pts.size() - 8)] as Vector2) - jn).normalized()
		var fr = frame(pr, r.parent_s)
		var side = signf(into.dot(fr.nm))
		# Sign before the junction (for traffic heading +tg), on the spur's side.
		var s_at = r.parent_s - 7.0 * 1.0
		var f2 = frame(pr, clampf(s_at, 1.0, pr.length - 1.0))
		var q: Vector2 = f2.p + f2.nm * side * (f2.w * 0.5 + 1.6)
		if P.obstacle_at(q, 0.3):
			continue
		var lines = []
		lines.append([r.dest, miles(r.length), side])
		out.signs.append({"q": q, "y": P.height_at(q.x, q.y), "face": f2.tg, "lines": lines, "kind": "guide"})
	# 2. Guide signs on Rochester Road listing what lies ahead each way.
	for spec in [["county_east", 45.0, 1.0], ["county_east", -60.0, -1.0], ["county_west", 70.0, 1.0],
			["county_west", -70.0, -1.0], ["south_road", 40.0, 1.0]]:
		if not by_id.has(spec[0]):
			continue
		var r = by_id[spec[0]]
		var s_at = spec[1] if spec[1] > 0.0 else r.length + spec[1]
		if s_at < 5.0 or s_at > r.length - 5.0:
			continue
		var heading = spec[2]
		var fr = frame(r, s_at)
		var q: Vector2 = fr.p + fr.nm * heading * (fr.w * 0.5 + 1.8)
		if P.obstacle_at(q, 0.3):
			continue
		var src = "probe"
		# A temporary node on the road at s_at.
		var tmp = g.duplicate(true)
		var stops = []
		for k in tmp.keys():
			var parts = k.split(":")
			if parts.size() == 2 and int(parts[0]) == r.index:
				stops.append(float(parts[1]))
		stops.sort()
		tmp[src] = []
		for sv in stops:
			var kk = key.call(r.index, sv)
			if (sv - s_at) * heading >= 0.0:
				# Only nodes ahead in the travel direction...
				tmp[src].append([kk, absf(sv - s_at)])
			else:
				# ...and nothing reached by turning back along this road.
				tmp.erase(kk)
				for k2 in tmp:
					var keep = []
					for e in tmp[k2]:
						if e[0] != kk:
							keep.append(e)
					tmp[k2] = keep
		var d = _dijkstra(tmp, src)
		var cand = []
		for name in gr.dests:
			var dd = d.get(gr.dests[name], INF)
			if dd < INF and dd > 30.0:
				cand.append([dd, name])
		cand.sort_custom(func(a, b): return a[0] < b[0])
		var lines = []
		for c in cand.slice(0, 4):
			lines.append([c[1], miles(c[0]), 0.0])
		if lines.is_empty():
			continue
		out.signs.append({"q": q, "y": P.height_at(q.x, q.y), "face": fr.tg * heading, "lines": lines, "kind": "guide", "one_sided": true})
	# 3. Covered bridge: name and ONE LANE BRIDGE on both approaches.
	for spec in [["county_west", -1.0], ["county_east", 1.0]]:
		if not by_id.has(spec[0]):
			continue
		var r = by_id[spec[0]]
		var s_at = r.length - 36.0 if spec[1] < 0.0 else 36.0
		var fr = frame(r, s_at)
		var heading = -spec[1]   # traffic heading toward the bridge
		var q: Vector2 = fr.p + fr.nm * heading * (fr.w * 0.5 + 1.4)
		if P.obstacle_at(q, 0.3):
			q = fr.p - fr.nm * heading * (fr.w * 0.5 + 1.4)
		out.signs.append({"q": q, "y": P.height_at(q.x, q.y), "face": fr.tg * heading, "kind": "warning",
			"lines": [["ONE LANE\nBRIDGE", "", 0.0]], "one_sided": true})
	# 4. Sutherlin city limit on the way into town.
	if by_id.has("county_west"):
		var r = by_id.county_west
		var fr = frame(r, minf(110.0, r.length * 0.4))
		var q: Vector2 = fr.p - fr.nm * (fr.w * 0.5 + 1.8)
		if not P.obstacle_at(q, 0.3):
			out.signs.append({"q": q, "y": P.height_at(q.x, q.y), "face": -fr.tg, "kind": "city",
				"lines": [["SUTHERLIN\nCITY LIMIT", "", 0.0]], "one_sided": true})


# --- Mailboxes and pickups -------------------------------------------------------------------

static func _mailboxes_pickups(plan: Dictionary, P, out: Dictionary) -> void:
	var names = {"house": "HENDERSON", "trailer": "M. PRATT"}
	var k = 0
	for r in plan.roads:
		var sp: Dictionary = r.get("spec", {})
		if r.parent >= 0 and sp.get("mailbox", false):
			var pr = plan.roads[r.parent]
			var jn = r.pts[r.pts.size() - 1]
			var into = ((r.pts[maxi(0, r.pts.size() - 8)] as Vector2) - jn).normalized()
			var fr = frame(pr, r.parent_s)
			var side = signf(into.dot(fr.nm))
			var f2 = frame(pr, clampf(r.parent_s + 5.0, 1.0, pr.length - 1.0))
			var q: Vector2 = f2.p + f2.nm * side * (f2.w * 0.5 + 1.1)
			if not P.obstacle_at(q, 0.2):
				out.mailboxes.append({"q": q, "y": P.height_at(q.x, q.y), "face": -f2.nm * side, "name": names.get(r.id, "")})
		if sp.get("pickup", false) or sp.get("parking", false) or sp.get("logging", false):
			var s_at = minf(9.0, r.length * 0.5)
			var fr = frame(r, s_at)
			var off = fr.w * 0.5 + 1.5
			for side in [1.0, -1.0]:
				var q: Vector2 = fr.p + fr.nm * side * off
				if P.obstacle_at(q, 1.2) or P.height_at(q.x, q.y) < P.WET_Y + 0.8:
					continue
				out.pickups.append({"q": q, "y": P.height_at(q.x, q.y), "dir": fr.tg, "color": TRUCK_COLORS[k % TRUCK_COLORS.size()],
					"log": sp.get("logging", false)})
				k += 1
				break


# =====================================================================================
# Building (off-tree)
# =====================================================================================

## Builds one chunk's props. Returns {"node": Node3D, "body_shapes": [CollisionShape3D],
## "labels": int}.
static func build_chunk(key: Vector2i, items: Dictionary, P) -> Dictionary:
	var root = Node3D.new()
	root.name = "props_%d_%d" % [key.x, key.y]
	var body = StaticBody3D.new()
	body.name = "props_body"
	var b = Builder.new(root, body, hash(key))
	kinds(b)
	b.visibility_end = 300.0
	# Poles (MultiMesh).
	if not items.poles.is_empty():
		root.add_child(_multimesh("poles", unit_mesh("pole"), items.poles, 950.0))
		for t in items.poles:
			var cs = CollisionShape3D.new()
			var sh = BoxShape3D.new()
			sh.size = Vector3(0.26, POLE_H + 0.8, 0.26)
			cs.shape = sh
			cs.transform = Transform3D(t.basis, t.origin + Vector3(0, (POLE_H - 0.8) * 0.5, 0))
			body.add_child(cs)
	# Wires: thin boxes (own builder, longer range) + capsules.
	if not items.wires.is_empty():
		var wn = Node3D.new()
		wn.name = "wires"
		root.add_child(wn)
		var wb = Builder.new(wn, null, 7)
		kinds(wb)
		wb.jitter = 0.0
		wb.visibility_end = 520.0
		for w in items.wires:
			var pts = wire_points(w[0], w[1], w[2])
			for k in pts.size() - 1:
				wb.beam(pts[k], pts[k + 1], 0.03, WIRE, false)
				var cs = CollisionShape3D.new()
				var cap = CapsuleShape3D.new()
				cap.radius = WIRE_R
				cap.height = pts[k].distance_to(pts[k + 1]) + WIRE_R * 2.0
				cs.shape = cap
				var d = (pts[k + 1] - pts[k]).normalized()
				var up = d
				var x = up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
				var z = x.cross(up)
				cs.transform = Transform3D(Basis(x, up, z), (pts[k] + pts[k + 1]) * 0.5)
				cs.name = "wire"
				body.add_child(cs)
		wb.finish()
		for c in wn.get_children():
			if c is GeometryInstance3D:
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Fences (MultiMesh posts + sheared strands).
	if not items.posts.is_empty():
		var xf = []
		for p in items.posts:
			xf.append(Transform3D(Basis(), p))
		var pm = _multimesh("fence_posts", unit_mesh("fence_post"), xf, 240.0)
		pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(pm)
	if not items.fences.is_empty():
		var xf = []
		for f in items.fences:
			var a: Vector3 = f[0]
			var c: Vector3 = f[1]
			var d = c - a
			var hz = Vector3(d.x, 0, d.z).normalized()
			xf.append(Transform3D(Basis(d, Vector3.UP, hz.cross(Vector3.UP)), a))
		var mm = _multimesh("fence_wires", unit_mesh("fence_wire"), xf, 160.0)
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mm)
	# Creek bridges.
	for bd in items.bridges:
		_bridge(b, bd)
	# Signs, mailboxes, pickups.
	var labels = 0
	for sg in items.signs:
		labels += _sign(b, root, sg)
	for mb in items.mailboxes:
		_mailbox(b, root, mb)
	for pk in items.pickups:
		var t = Transform3D(Basis(Vector3.UP, atan2(pk.dir.x, pk.dir.y) - PI * 0.5), Vector3(pk.q.x, pk.y, pk.q.y))
		# Its own node: it settles onto the live ground when the drone is near
		# (parked_vehicle.gd); the planned height can be a metre off.
		parked(root, t, "log_truck" if pk.log else "pickup", pk.color, hash(key) + int(pk.q.x))
	b.finish()
	return {"node": root, "body": body, "labels": labels}


static func _multimesh(name: String, mesh: Mesh, xfs: Array, range_end: float) -> MultiMeshInstance3D:
	var mm = preload("res://features/indoor/offthread.gd").multimesh()   # (worker: see offthread.gd)
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
	var mi = MultiMeshInstance3D.new()
	mi.name = name
	mi.multimesh = mm
	mi.visibility_range_end = range_end
	mi.visibility_range_end_margin = 30.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return mi


## Box helper in a local frame `t`.
static func _bx(b, t: Transform3D, size: Vector3, c: Vector3, color: Color, collide := false, rot := Vector3.ZERO) -> void:
	b.box_xf(t * Transform3D(Basis.from_euler(rot * (PI / 180.0)), c), size, color, collide)


static func _bridge(b, bd: Dictionary) -> void:
	var a: Vector3 = bd.a3
	var c: Vector3 = bd.b3
	var d = c - a
	var L = Vector2(d.x, d.z).length()
	if L < 1.0:
		return
	var dir = Vector3(d.x, 0, d.z) / L
	var t = Transform3D(Basis(dir, Vector3.UP, dir.cross(Vector3.UP)), (a + c) * 0.5)
	var hw: float = bd.width * 0.5
	var deck: float = bd.deck
	var y0 = deck - t.origin.y
	var paved = bd.kind == "paved"
	var mat = CONCRETE if paved else PLANK
	# Deck slab under the road ribbon, beams, curbs and rails.
	_bx(b, t, Vector3(L + 1.0, 0.45, hw * 2.0 + 0.8), Vector3(0, y0 - 0.24, 0), mat, true)
	for sz in [-1.0, 1.0]:
		var z = sz * (hw + 0.25)
		if paved:
			_bx(b, t, Vector3(L + 1.0, 0.75, 0.3), Vector3(0, y0 + 0.3, z), CONCRETE, true)
			_bx(b, t, Vector3(L + 1.0, 0.08, 0.36), Vector3(0, y0 + 0.7, z), CONCRETE, false)
		else:
			_bx(b, t, Vector3(L + 1.0, 0.25, 0.3), Vector3(0, y0 + 0.08, z), WOOD_D, true)
			var n = maxi(2, int(L / 2.0) + 1)
			for k in n:
				var x = -L * 0.5 + L * k / (n - 1)
				_bx(b, t, Vector3(0.18, 1.0, 0.18), Vector3(x, y0 + 0.5, z), WOOD_D, true)
			_bx(b, t, Vector3(L + 0.4, 0.14, 0.12), Vector3(0, y0 + 0.95, z), WOOD, true)
			_bx(b, t, Vector3(L + 0.4, 0.1, 0.1), Vector3(0, y0 + 0.55, z), WOOD, false)
	# Footings at both ends, down below the creek bed.
	for sx in [-1.0, 1.0]:
		_bx(b, t, Vector3(1.2, 3.2, hw * 2.0 + 1.2), Vector3(sx * (L * 0.5 - 0.2), y0 - 2.0, 0), CONCRETE if paved else WOOD_D, true)


static func _sign(b, root: Node3D, sg: Dictionary) -> int:
	var face: Vector2 = sg.face
	# The board faces traffic heading `face`: its front normal is -face.
	var yaw = atan2(-face.x, -face.y)
	var t = Transform3D(Basis(Vector3.UP, yaw), Vector3(sg.q.x, sg.y, sg.q.y))
	var lines: Array = sg.lines
	var kind: String = sg.kind
	var rows = lines.size()
	var longest = 0
	for row in sign_text(lines, false).split("\n"):
		longest = maxi(longest, row.length())
	var w = clampf(longest * 0.118 + 0.45, 1.2, 4.8)
	var h = 0.3 * rows + 0.28
	var col = SIGN_G
	if kind == "warning":
		w = 1.3
		h = 1.0
		col = SIGN_Y
	elif kind == "city":
		w = 1.6
		h = 0.9
	var top = 2.4 + h
	for sx in ([-w * 0.35, w * 0.35] if w > 1.5 else [0.0]):
		_bx(b, t, Vector3(0.08, top, 0.08), Vector3(sx, top * 0.5 - 0.3, -0.06), SIGN_POST, true)
	_bx(b, t, Vector3(w, h, 0.05), Vector3(0, top - h * 0.5, 0), col, true)
	var n = 0
	var faces = [false] if sg.get("one_sided", false) else [false, true]
	for flip in faces:
		var lab = preload("res://features/indoor/offthread.gd").label()   # (worker: see offthread.gd)
		lab.text = sign_text(lines, flip)
		lab.font_size = 48
		lab.pixel_size = 0.0045 if kind == "guide" else 0.0062
		lab.outline_size = 0
		lab.modulate = Color(0.08, 0.07, 0.05) if kind == "warning" else Color(0.97, 0.97, 0.95)
		lab.double_sided = false
		lab.visibility_range_end = 70.0
		var fy = yaw + (PI if flip else 0.0)
		var off = Basis(Vector3.UP, fy) * Vector3(0, 0, 0.035)
		lab.transform = Transform3D(Basis(Vector3.UP, fy), t.origin + Vector3(0, top - h * 0.5, 0) + off)
		root.add_child(lab)
		n += 1
	return n


## Sign text; each line is [place, distance, side] with side +1 = to the
## right of a driver facing the board, -1 = left, 0 = straight on. The back
## face (flip) sees the sides swapped.
static func sign_text(lines: Array, flip: bool) -> String:
	var rows = []
	for l in lines:
		var side = float(l[2]) * (-1.0 if flip else 1.0)
		var t = str(l[0])
		if str(l[1]) != "":
			t += "   " + str(l[1])
		if side > 0.0:
			t += "  \u2192"
		elif side < 0.0:
			t = "\u2190  " + t
		rows.append(t)
	return "\n".join(rows)


static func _mailbox(b, root: Node3D, mb: Dictionary) -> void:
	var face: Vector2 = mb.face
	var yaw = atan2(face.x, face.y)
	var t = Transform3D(Basis(Vector3.UP, yaw), Vector3(mb.q.x, mb.y, mb.q.y))
	_bx(b, t, Vector3(0.1, 1.15, 0.1), Vector3(0, 0.5, 0), WOOD, true)
	_bx(b, t, Vector3(0.24, 0.22, 0.5), Vector3(0, 1.17, 0.05), MAILBOX, true)
	_bx(b, t, Vector3(0.26, 0.06, 0.52), Vector3(0, 1.3, 0.05), MAILBOX, false)
	_bx(b, t, Vector3(0.02, 0.2, 0.05), Vector3(0.14, 1.32, -0.1), Color("#c0392b"), false)
	if str(mb.name) != "":
		var lab = preload("res://features/indoor/offthread.gd").label()
		lab.text = mb.name
		lab.font_size = 32
		lab.pixel_size = 0.003
		lab.outline_size = 0
		lab.modulate = Color(0.95, 0.93, 0.85)
		lab.visibility_range_end = 18.0
		lab.transform = Transform3D(Basis(Vector3.UP, yaw + PI * 0.5), t * Vector3(0.125, 1.18, 0.05))
		root.add_child(lab)


## A parked vehicle as its own node under `parent` (local transform t, faces
## local +x, tyres on y = 0): its own mesh and collision body, and
## parked_vehicle.gd, which settles it onto the real ground near the drone.
## kind: "pickup", "sedan", "wagon" or "log_truck". shootable: half extents of
## a features/wanted "car" hitbox (dent / alarm / heat), or ZERO for none.
## extra: [[size, centre, color], ...] boxes riding along (cargo).
static func parked(parent: Node3D, t: Transform3D, kind: String, col: Color, seed_value: int, shootable := Vector3.ZERO, extra := []) -> Node3D:
	var n = Node3D.new()
	n.set_script(load(PARKED_SCRIPT))
	n.name = "parked_%d_%d" % [roundi(t.origin.x), roundi(t.origin.z)]
	n.transform = t
	var body = StaticBody3D.new()
	body.name = "body"
	body.add_to_group("parked_vehicle_body")
	n.add_child(body)
	var b = Builder.new(n, body, seed_value)
	kinds(b)
	b.kinds[col] = b.K_PAINTED_METAL
	b.visibility_end = 300.0
	var I = Transform3D.IDENTITY
	var wheels = PackedVector3Array()
	match kind:
		"log_truck":
			log_truck(b, I, col, true)
			for wx in [-5.0, -4.0, 0.0, 3.6, 5.5]:
				for wz in [-1.0, 1.0]:
					wheels.append(Vector3(wx, 0, wz))
		"sedan", "wagon":
			sedan(b, I, col, true, kind == "wagon")
			for wx in [-1.45, 1.45]:
				for wz in [-0.86, 0.86]:
					wheels.append(Vector3(wx, 0, wz))
		_:
			pickup(b, I, col, true)
			for wx in [-1.7, 1.7]:
				for wz in [-0.95, 0.95]:
					wheels.append(Vector3(wx, 0, wz))
	for e in extra:
		_bx(b, I, e[0], e[1], e[2], false)
	if shootable != Vector3.ZERO:
		Breakable.add(b, "car", Transform3D(Basis(), Vector3(0, shootable.y + 0.05, 0)), {"ctx": "car", "half": shootable})
	b.finish()
	n.wheels = wheels
	n.body = body
	parent.add_child(n)
	return n


## A pickup in local frame t (faces local +x, ground at y = 0).
static func pickup(b, t: Transform3D, col: Color, collide: bool) -> void:
	_bx(b, t, Vector3(5.2, 0.7, 1.9), Vector3(0, 0.8, 0), col, collide)
	_bx(b, t, Vector3(1.8, 0.8, 1.8), Vector3(0.2, 1.55, 0), col, collide)
	_bx(b, t, Vector3(1.7, 0.55, 1.84), Vector3(0.2, 1.6, 0), GLASS, false)
	_bx(b, t, Vector3(0.1, 0.4, 1.6), Vector3(2.62, 0.75, 0), CHROME, false)
	_bx(b, t, Vector3(0.1, 0.35, 1.9), Vector3(-2.55, 1.32, 0), col, false)
	for wx in [-1.7, 1.7]:
		for wz in [-0.95, 0.95]:
			_bx(b, t, Vector3(0.76, 0.76, 0.3), Vector3(wx, 0.38, wz), TIRE, false)


## A small sedan / station wagon in local frame t (faces local +x, ground
## at y = 0). `wagon` gives it the long roof.
static func sedan(b, t: Transform3D, col: Color, collide: bool, wagon := false) -> void:
	_bx(b, t, Vector3(4.5, 0.62, 1.78), Vector3(0, 0.62, 0), col, collide)
	var rl = 2.9 if wagon else 2.2
	var rx = -0.55 if wagon else -0.15
	_bx(b, t, Vector3(rl, 0.6, 1.62), Vector3(rx, 1.22, 0), col, collide)
	_bx(b, t, Vector3(rl - 0.12, 0.44, 1.66), Vector3(rx, 1.2, 0), GLASS, false)
	_bx(b, t, Vector3(0.08, 0.3, 1.5), Vector3(2.26, 0.6, 0), CHROME, false)
	_bx(b, t, Vector3(0.08, 0.22, 1.6), Vector3(-2.26, 0.55, 0), CHROME, false)
	for wx in [-1.45, 1.45]:
		for wz in [-0.86, 0.86]:
			_bx(b, t, Vector3(0.66, 0.66, 0.24), Vector3(wx, 0.33, wz), TIRE, false)


## A log truck: cab + trailer with three logs (faces local +x).
static func log_truck(b, t: Transform3D, col: Color, collide: bool) -> void:
	_bx(b, t, Vector3(2.6, 1.9, 2.4), Vector3(4.2, 1.75, 0), col, collide)
	_bx(b, t, Vector3(1.6, 1.0, 2.2), Vector3(5.9, 1.3, 0), col, collide)
	_bx(b, t, Vector3(0.9, 0.7, 2.44), Vector3(4.5, 2.1, 0), GLASS, false)
	_bx(b, t, Vector3(10.5, 0.35, 1.2), Vector3(-1.2, 0.95, 0), STEEL, collide)
	# One headboard behind the cab; the logs run unbroken behind it.
	_bx(b, t, Vector3(0.25, 1.5, 2.4), Vector3(2.6, 1.85, 0), STEEL, false)
	for z in [-0.6, 0.6]:
		_bx(b, t, Vector3(8.0, 0.6, 0.6), Vector3(-1.6, 1.5, z), LOG, collide)
		_bx(b, t, Vector3(0.05, 0.56, 0.56), Vector3(2.42, 1.5, z), LOG_END, false)
	_bx(b, t, Vector3(8.0, 0.6, 0.6), Vector3(-1.6, 2.1, 0), LOG, collide)
	for wx in [-5.0, -4.0, 0.0, 3.6, 5.5]:
		for wz in [-1.0, 1.0]:
			_bx(b, t, Vector3(0.95, 0.95, 0.35), Vector3(wx, 0.48, wz), TIRE, false)


## Splits the planned props into chunks (by position).
static func by_chunk(props: Dictionary) -> Dictionary:
	var out = {}
	var get_items = func(x: float, z: float) -> Dictionary:
		var key = Mesher.chunk_key(x, z)
		if not out.has(key):
			out[key] = {"poles": [], "wires": [], "posts": [], "fences": [], "bridges": [], "signs": [], "mailboxes": [], "pickups": []}
		return out[key]
	for t in props.poles:
		get_items.call(t.origin.x, t.origin.z).poles.append(t)
	for w in props.wires:
		var m = (w[0] + w[1]) * 0.5
		get_items.call(m.x, m.z).wires.append(w)
	for p in props.posts:
		get_items.call(p.x, p.z).posts.append(p)
	for f in props.fences:
		get_items.call(f[0].x, f[0].z).fences.append(f)
	for bd in props.bridges:
		var m = (bd.a3 + bd.b3) * 0.5
		get_items.call(m.x, m.z).bridges.append(bd)
	for k in ["signs", "mailboxes", "pickups"]:
		for it in props[k]:
			get_items.call(it.q.x, it.q.y)[k].append(it)
	return out
