extends RefCounted
## Turns a planned network (road_planner.gd) into chunked meshes:
##  - near ribbon: 2 m sections, 5 (gravel) or 7 (paved) vertices across,
##    every vertex draped on the sampled terrain a few cm up, flattened to
##    the profile where the road is on fill (bridge / street approaches),
##    gravel shoulders that run down into the ground, earth embankment
##    sides where the fill is high;
##  - far strip: 8 m sections, edges only, a little higher (shown beyond
##    NEAR_END, so the network still reads from the lookout);
##  - collision faces for the travelled way (a 9 cm whoop sits on the road,
##    not 6 cm under it), attached near the drone only;
##  - vegetation-clearing spheres along the road;
##  - town streets (spec.town, features/town): a concrete curb and sidewalk
##    each side instead of gravel shoulders, cut away where another street
##    comes in (curb cuts), and no sidewalk across a junction mouth.
## Thread-safe: builds plain arrays; roads.gd turns them into nodes.

const CHUNK := 128.0
## (0.07 / 0.025 left the voxel surface up to ~10 cm above the ribbon in
## places: sub-2 m bumps the planner's height grid can't see, e.g. the town
## floor's micro relief.)
const LIFT := 0.12             # ribbon above the sampled terrain (m)
const CHILD_LIFT := 0.135      # spurs a touch higher, so they sit on the parent's shoulder
const FAR_LIFT := 0.16
const SHOULDER := 0.7
const MIN_ABOVE := 0.08        # never closer to the terrain than this
const SKIRT_SLOPE := 1.6       # embankment run per metre of fill
const CLEAR_STEP := 12.0       # spheres along the road: fewer, bigger calls (each call rebuilds instancer blocks)
const NEAR_END := 560.0
const FAR_BEGIN := 500.0
const FAR_END := 2800.0
const CURB_H := 0.14           # town sidewalks stand this far above the asphalt
const LIFT_STEP := 0.015       # each junction tier sits this much higher (no z-fight in the overlap)


static func chunk_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CHUNK), floori(z / CHUNK))


## Returns {Vector2i: chunk} with chunk = {"near": arrays, "far": arrays,
## "col": PackedVector3Array (triangles), "clear": [Vector4(x, y, z, r)]}.
static func build(plan: Dictionary, P) -> Dictionary:
	var chunks = {}
	var lifts = {}
	for r in plan.roads:
		# A road joining others sits a little above them (parents come first).
		var l = LIFT
		for pk in ["parent", "parent_a"]:
			var pi = int(r.get(pk, -1))
			if pi >= 0:
				l = maxf(l, float(lifts.get(pi, LIFT)) + LIFT_STEP)
		lifts[r.index] = l
		_road(r, plan, P, chunks, l)
	return chunks


static func _chunk(chunks: Dictionary, key: Vector2i) -> Dictionary:
	if not chunks.has(key):
		chunks[key] = {"near": _new_surf(), "far": _new_surf(), "col": PackedVector3Array(), "clear": []}
	return chunks[key]


static func _new_surf() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "uv": PackedVector2Array(),
		"i": PackedInt32Array()}


## Per-sample bridge flags: 1 = on a creek bridge deck.
static func _bridge_flags(r: Dictionary, plan: Dictionary) -> PackedByteArray:
	var f = PackedByteArray()
	f.resize(r.pts.size())
	for bi in r.bridges:
		var b = plan.bridges[bi]
		for i in range(b.i0, b.i1 + 1):
			f[i] = 1
	return f


## Sidewalk / shoulder allowance of a road beyond its asphalt edge.
static func _verge(r: Dictionary) -> float:
	var sp: Dictionary = r.get("spec", {})
	return float(sp.get("walk", 1.7)) if sp.get("town", false) else SHOULDER


## Curb cuts on a town street: [s0, s1, side] where another road comes in.
static func _cuts(r: Dictionary, plan: Dictionary) -> Array:
	var out = []
	for j in plan.junctions:
		if j.parent != r.index:
			continue
		var child = plan.roads[j.road]
		# Exactly the child's asphalt (at its end on this street): the corner
		# squares stay this street's sidewalk, the child's own sidewalk starts
		# at this street's back edge (_road walk_start / walk_end).
		var cw = _width_at(child, 0.0 if j.get("start", false) else child.length) * 0.5
		var i = clampi(r.s.bsearch(j.parent_s), 1, r.pts.size() - 1)
		var tg = ((r.pts[i] as Vector2) - (r.pts[i - 1] as Vector2)).normalized()
		var nm = Vector2(-tg.y, tg.x)
		var side = signf((j.dir as Vector2).dot(nm))
		# The child may cross at an angle: widen by its slant.
		var c = absf((j.dir as Vector2).dot(tg))
		cw /= maxf(sqrt(1.0 - c * c), 0.5)
		out.append([j.parent_s - cw, j.parent_s + cw, side])
	return out


static func _road(r: Dictionary, plan: Dictionary, P, chunks: Dictionary, lift_base := LIFT) -> void:
	var pts: PackedVector2Array = r.pts
	var n = pts.size()
	if n < 2:
		return
	var S: PackedFloat32Array = r.s
	var W: PackedFloat32Array = r.w
	var Y: PackedFloat32Array = r.y
	var T: PackedFloat32Array = r.t
	var LN: PackedByteArray = r.lines
	# Tangent and signed curvature per sample (centre on the +nm side when > 0).
	var TG = PackedVector2Array()
	var KAP = PackedFloat32Array()
	for i in n:
		TG.append((pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized())
		var t0 = (pts[maxi(i, 1)] - pts[maxi(i - 2, 0)]).normalized()
		var t1 = (pts[mini(i + 2, n - 1)] - pts[mini(i, n - 2)]).normalized()
		KAP.append((t0.x * t1.y - t0.y * t1.x) / maxf(pts[mini(i + 2, n - 1)].distance_to(pts[maxi(i - 2, 0)]) * 0.5, 0.5))
	var paved = r.kind == "paved"
	var sp: Dictionary = r.get("spec", {})
	var town = sp.get("town", false)
	var walk = float(sp.get("walk", 1.7))
	# Spurs stop at the parent's edge (minus a little overlap); town streets
	# that start on another street begin at its edge.
	var end_s = r.length
	var walk_end = r.length
	if r.parent >= 0:
		var pr = plan.roads[r.parent]
		var pw = _width_at(pr, r.parent_s)
		end_s = r.length - (pw * 0.5 - 0.35)
		walk_end = r.length - (pw * 0.5 + _verge(pr) + 0.05)
	var start_s = 0.0
	var walk_start = 0.0
	var pa = int(r.get("parent_a", -1))
	if pa >= 0:
		var pr = plan.roads[pa]
		var pw = _width_at(pr, float(r.parent_a_s))
		start_s = pw * 0.5 - 0.35
		walk_start = pw * 0.5 + _verge(pr) + 0.05
	if r.parent >= 0:
		walk_end = r.length - (_width_at(plan.roads[r.parent], r.parent_s) * 0.5 + _verge(plan.roads[r.parent]))
	if pa >= 0:
		walk_start = _width_at(plan.roads[pa], float(r.parent_a_s)) * 0.5 + _verge(plan.roads[pa])
	var cuts = _cuts(r, plan) if town else []
	var bflag = _bridge_flags(r, plan)
	# Per side (-1 / +1) sidewalk start / end; L corners (the street this one
	# joins ends right here) bring the outer sidewalk down to that street's curb.
	var ws_side = {-1.0: walk_start, 1.0: walk_start}
	var we_side = {-1.0: walk_end, 1.0: walk_end}
	var ext_a = 0.0
	var ext_b = 0.0
	if town:
		if pa >= 0:
			_outer_corner(r, plan, pa, float(r.parent_a_s), true, ws_side)
		if r.parent >= 0:
			_outer_corner(r, plan, r.parent, float(r.parent_s), false, we_side)
		# ... and a street that ends where another joins it carries on across
		# that street's mouth (no missing corner of asphalt).
		for j in plan.junctions:
			if j.parent != r.index:
				continue
			var ch = plan.roads[j.road]
			var chw = _width_at(ch, 0.0 if j.get("start", false) else ch.length) * 0.5
			if float(j.parent_s) < 1.0:
				ext_a = maxf(ext_a, chw)
			elif float(j.parent_s) > r.length - 1.0:
				ext_b = maxf(ext_b, chw)
	if town:
		# Extra samples just either side of every sidewalk boundary (curb cuts,
		# where the sidewalk starts at a cross street's back edge): the curb
		# ends in a clean vertical step there instead of a 2 m ramp.
		var bounds = []
		for cu in cuts:
			bounds.append_array([float(cu[0]), float(cu[1])])
		bounds.append_array([walk_start, walk_end, ws_side[-1.0], ws_side[1.0], we_side[-1.0], we_side[1.0]])
		var extra = []
		for sb in bounds:
			for e in [-0.02, 0.02]:
				var sv = sb + e
				if sv > 0.05 and sv < r.length - 0.05:
					extra.append(sv)
		if not extra.is_empty() or ext_a > 0.0 or ext_b > 0.0:
			var all = []
			for i in n:
				all.append([S[i], i, 0.0])
			if ext_a > 0.0:
				all.append([-ext_a, -1, 0.0])
			if ext_b > 0.0:
				all.append([r.length + ext_b, -2, 0.0])
			for sv in extra:
				var i = clampi(S.bsearch(sv), 1, n - 1)
				var f = (sv - S[i - 1]) / maxf(S[i] - S[i - 1], 0.0001)
				all.append([sv, i - 1, clampf(f, 0.0, 1.0)])
			all.sort_custom(func(a, b): return a[0] < b[0])
			var np = PackedVector2Array()
			var ns = PackedFloat32Array()
			var nw = PackedFloat32Array()
			var ny = PackedFloat32Array()
			var nt = PackedFloat32Array()
			var nl = PackedByteArray()
			var ntg = PackedVector2Array()
			var nk = PackedFloat32Array()
			var nb = PackedByteArray()
			for it in all:
				if not ns.is_empty() and float(it[0]) - ns[ns.size() - 1] < 0.004:
					continue
				var i0: int = it[1]
				if i0 < 0:
					# Carried on past the end, straight along the end tangent.
					var ie = 0 if i0 == -1 else n - 1
					var ds = float(it[0]) - S[ie]
					np.append(pts[ie] + TG[ie] * ds)
					ns.append(it[0])
					nw.append(W[ie])
					ny.append(Y[ie])
					nt.append(T[ie])
					nl.append(0)
					ntg.append(TG[ie])
					nk.append(0.0)
					nb.append(0)
					continue
				var i1 = mini(i0 + 1, n - 1)
				var f: float = it[2]
				np.append(pts[i0].lerp(pts[i1], f))
				ns.append(it[0])
				nw.append(lerpf(W[i0], W[i1], f))
				ny.append(lerpf(Y[i0], Y[i1], f))
				nt.append(lerpf(T[i0], T[i1], f))
				nl.append(LN[i0])
				ntg.append(TG[i0].slerp(TG[i1], f).normalized() if f > 0.0 else TG[i0])
				nk.append(lerpf(KAP[i0], KAP[i1], f))
				nb.append(bflag[i0] if f < 0.5 else bflag[i1])
			pts = np
			S = ns
			W = nw
			Y = ny
			T = nt
			LN = nl
			TG = ntg
			KAP = nk
			bflag = nb
			n = pts.size()
	var a_fixed = r.anchor_a.has("y")
	var b_fixed = r.anchor_b.has("y")
	# Lateral layout of the travelled way.
	var fr = [-1.0, -0.5, 0.0, 0.5, 1.0] if paved else [-1.0, 0.0, 1.0]
	# --- Sections ---------------------------------------------------------------------
	var secs = []   # per sample: {"p3": [...], "uv": [...], "ok": bool}
	secs.resize(n)
	var lanes = int(sp.get("lanes", 2))
	for i in n:
		var s: float = S[i]
		if s > end_s + 1.9 + ext_b or s < start_s - 1.9 - ext_a:
			secs[i] = null
			continue
		var tg = TG[i]
		var nm = Vector2(-tg.y, tg.x)
		var hw: float = W[i] * 0.5
		# Offsets on the inside of a tight bend are clamped so the ribbon
		# never folds over.
		var kap = KAP[i]
		var inner = 0.8 / absf(kap) if absf(kap) > 0.001 else INF
		var prof: float = Y[i]
		var tc: float = T[i]
		var fill = prof - tc
		var k = clampf((fill - 0.05) / 0.5, 0.0, 1.0)
		if bflag[i]:
			k = 1.0
		var lift = lift_base
		if a_fixed:
			lift *= clampf(s / 3.0, 0.0, 1.0)
		if b_fixed:
			lift *= clampf((r.length - s) / 3.0, 0.0, 1.0)
		if a_fixed and s < 1.0 or b_fixed and r.length - s < 1.0:
			k = 1.0
		var row = []
		var uvs = []
		var edge_y = [0.0, 0.0]
		for f in fr:
			var o = f * hw
			if o * kap > 0.0:
				o = signf(o) * minf(absf(o), inner)
			var q = pts[i] + nm * o
			var tv = P.height_at_smooth(q.x, q.y)
			var y = lerpf(tv + fill, prof, k) + lift
			if not bflag[i]:
				y = maxf(y, tv + MIN_ABOVE)
			row.append(Vector3(q.x, y, q.y))
			uvs.append(Vector2(o, s))
			if f == -1.0:
				edge_y[0] = y - tv
			elif f == 1.0:
				edge_y[1] = y - tv
		var col = Color(0.0 if paved else 1.0, 0.5 * int(LN[i]) if paved else 0.0, 1.0 if paved else 0.0, hw / 8.0)
		var cols = []
		if town and not bflag[i]:
			# Curb + sidewalk each side (flat asphalt where a street comes in
			# or across a junction mouth), then the ground. COLOR.g: centre
			# markings (0.5 dashed yellow, 0.7 a centre turn lane for 3+ lanes);
			# COLOR.b: 0.3 + sidewalk width * 0.04 (road.gdshader).
			var g = 0.0
			if LN[i]:
				g = 0.7 if lanes >= 3 else 0.5
			var tb = 0.3 + walk * 0.04
			col = Color(0.0, g, tb, hw / 8.0)
			for c in fr:
				cols.append(col)
			for side in [-1.0, 1.0]:
				var on = (pa < 0 or s > ws_side[side]) and (r.parent < 0 or s < we_side[side])
				var walk_on = on
				var in_cut = false
				for cu in cuts:
					if cu[2] == side and s > cu[0] and s < cu[1]:
						walk_on = false
						in_cut = true
				var e: Vector3 = row[0] if side < 0.0 else row[row.size() - 1]
				var ca = col if walk_on else Color(0.0, g, tb, (hw + walk + 0.6) / 8.0)
				var lim = inner if kap * side > 0.0 else INF
				var o1 = minf(hw + 0.03, maxf(lim, hw))
				var o2 = minf(hw + walk, maxf(lim * 1.05, hw + 0.05))
				var o3 = minf(hw + walk + 0.45, maxf(lim * 1.1, hw + 0.1))
				var q1 = pts[i] + nm * side * o1
				var q2 = pts[i] + nm * side * o2
				var q3 = pts[i] + nm * side * o3
				var up = CURB_H if walk_on else 0.0
				var t2 = P.height_at_smooth(q2.x, q2.y)
				var y1 = e.y + up
				var y2 = maxf(e.y + up, t2 + MIN_ABOVE + (up * 0.5))
				if in_cut or not on:
					# Under the cross street's asphalt (or this street's own
					# corner squares): tucked a little below, never level with it.
					y1 = e.y - 0.06
					y2 = e.y - 0.06
				var y3 = minf(P.height_at_smooth(q3.x, q3.y) - 0.06, y2 - 0.08)
				var add = [[Vector3(q1.x, y1, q1.y), o1], [Vector3(q2.x, y2, q2.y), o2], [Vector3(q3.x, y3, q3.y), o3]]
				if side > 0.0:
					cols[cols.size() - 1] = ca
					for ad in add:
						row.append(ad[0])
						uvs.append(Vector2(ad[1], s))
						cols.append(ca)
				else:
					cols[0] = ca
					for ad in add:
						row.push_front(ad[0])
						uvs.push_front(Vector2(-ad[1], s))
						cols.push_front(ca)
		else:
			# Shoulders / embankment sides.
			var out_l = _shoulder(P, pts[i], nm, -1.0, hw, row[0], edge_y[0], bflag[i], inner if kap < 0.0 else INF)
			var out_r = _shoulder(P, pts[i], nm, 1.0, hw, row[row.size() - 1], edge_y[1], bflag[i], inner if kap > 0.0 else INF)
			row.push_front(out_l[0])
			uvs.push_front(Vector2(-out_l[1], s))
			row.append(out_r[0])
			uvs.append(Vector2(out_r[1], s))
		secs[i] = {"row": row, "uv": uvs, "col": col, "cols": cols, "p": pts[i], "hw": hw, "nm": nm, "prof": prof, "tc": tc,
			"k": k, "lift": lift, "bridge": bflag[i], "kap": kap, "town": town and not bflag[i]}
	# --- Emit per chunk: near ribbon (runs share their boundary section) ------------
	var i = 0
	while i < n - 1:
		if secs[i] == null or secs[i + 1] == null:
			i += 1
			continue
		var key = chunk_key(pts[i].x, pts[i].y)
		var run = [i]
		var j = i
		var m0 = secs[i].row.size()
		while j + 1 < n and secs[j + 1] != null and secs[j + 1].row.size() == m0:
			run.append(j + 1)
			j += 1
			if chunk_key(pts[j].x, pts[j].y) != key:
				break
		if run.size() < 2:
			i += 1
			continue
		var ch = _chunk(chunks, key)
		_emit_strip(ch.near, secs, run)
		if secs[i].town:
			_emit_collision(ch.col, secs, run, m0 - 2)
		else:
			_emit_collision(ch.col, secs, run, fr.size())
		i = j
	# --- Switchback pads: a gravel disc at each tight hairpin apex, so the
	# ribbon's folded inner side reads as one turnaround ------------------------------
	for i2 in range(2, n - 2):
		var sc = secs[i2]
		if sc == null or sc.bridge or sc.get("town", false):
			continue
		var ak = absf(sc.kap)
		if ak < 1.0 / (sc.hw + 1.5):
			continue
		var is_max = true
		for d in [-2, -1, 1, 2]:
			var o = secs[i2 + d]
			if o != null and absf(o.kap) > ak:
				is_max = false
		if is_max:
			_emit_pad(_chunk(chunks, chunk_key(pts[i2].x, pts[i2].y)).near, sc, P)
	# --- Far strips (every 4th sample) ------------------------------------------------
	var far_idx = []
	for k2 in range(0, n, 4):
		if secs[k2] != null:
			far_idx.append(k2)
	var last_ok = n - 1
	while last_ok > 0 and secs[last_ok] == null:
		last_ok -= 1
	if far_idx.size() > 0 and far_idx[-1] != last_ok:
		far_idx.append(last_ok)
	var fi = 0
	while fi < far_idx.size() - 1:
		var key = chunk_key(pts[far_idx[fi]].x, pts[far_idx[fi]].y)
		var run = [far_idx[fi]]
		var fj = fi
		while fj + 1 < far_idx.size():
			run.append(far_idx[fj + 1])
			fj += 1
			if chunk_key(pts[far_idx[fj]].x, pts[far_idx[fj]].y) != key:
				break
		_emit_far(_chunk(chunks, key).far, secs, run, P)
		fi = fj
	# --- Vegetation clearing spheres -----------------------------------------------------
	var next_s = 0.0
	for k3 in n:
		if secs[k3] == null:
			continue
		if S[k3] >= next_s:
			next_s = S[k3] + CLEAR_STEP
			var sc = secs[k3]
			var c = Vector4(pts[k3].x, sc.prof + 0.5, pts[k3].y, sc.hw + 4.2)
			_chunk(chunks, chunk_key(pts[k3].x, pts[k3].y)).clear.append(c)


## An L corner: the street r joins (pi, at ps) ends at the junction, so on
## r's outer side (away from that street's body) nothing of it stands
## between r's sidewalk and its asphalt: r's sidewalk there runs down to its
## curb line (half its width from its centreline) instead of its back edge.
static func _outer_corner(r: Dictionary, plan: Dictionary, pi: int, ps: float, at_start: bool, out: Dictionary) -> void:
	var pr = plan.roads[pi]
	var pp: PackedVector2Array = pr.pts
	var np = pp.size()
	if np < 2 or (ps > 1.0 and ps < pr.length - 1.0):
		return
	var into = (pp[mini(4, np - 1)] - pp[0]).normalized() if ps <= 1.0 else (pp[maxi(np - 5, 0)] - pp[np - 1]).normalized()
	var cp: PackedVector2Array = r.pts
	var m = cp.size()
	var tg = (cp[mini(3, m - 1)] - cp[0]).normalized() if at_start else (cp[m - 1] - cp[maxi(m - 4, 0)]).normalized()
	var nm = Vector2(-tg.y, tg.x)
	var pw = _width_at(pr, ps) * 0.5
	for side in [-1.0, 1.0]:
		if (nm * side).dot(into) < 0.0:
			out[side] = pw if at_start else r.length - pw


static func _width_at(r: Dictionary, s_at: float) -> float:
	var s: PackedFloat32Array = r.s
	var i = clampi(s.bsearch(s_at), 0, s.size() - 1)
	return r.w[i]


## Outer shoulder vertex: [Vector3, lateral offset]. Runs from the road edge
## down into the ground; on fill it becomes an embankment slope.
static func _shoulder(P, c: Vector2, nm: Vector2, side: float, hw: float, edge: Vector3, edge_above: float, bridge: int, lim := INF) -> Array:
	if bridge:
		var o = hw + 0.35
		var q = c + nm * side * o
		return [Vector3(q.x, edge.y - 0.3, q.y), o]
	var w = SHOULDER + clampf((edge_above - 0.1) * SKIRT_SLOPE, 0.0, 12.0)
	var o = minf(hw + w, maxf(lim * 1.05, minf(hw, lim) + 0.15))
	var q = c + nm * side * o
	var tv = P.height_at_smooth(q.x, q.y)
	# Sink the outer edge a little so the terrain swallows it irregularly.
	var y = minf(tv - 0.06, edge.y - 0.05)
	return [Vector3(q.x, y, q.y), o]


static func _emit_strip(surf: Dictionary, secs: Array, run: Array) -> void:
	var base = surf.v.size()
	var m = secs[run[0]].row.size()
	for a in run.size():
		var sc = secs[run[a]]
		var cols: Array = sc.get("cols", [])
		for j in m:
			surf.v.append(sc.row[j])
			surf.uv.append(sc.uv[j])
			surf.c.append(cols[j] if cols.size() == m else sc.col)
	# Normals from the grid.
	for a in run.size():
		for j in m:
			var pa = surf.v[base + maxi(a - 1, 0) * m + j]
			var pb = surf.v[base + mini(a + 1, run.size() - 1) * m + j]
			var pl = surf.v[base + a * m + maxi(j - 1, 0)]
			var prr = surf.v[base + a * m + mini(j + 1, m - 1)]
			var nn = (prr - pl).cross(pb - pa).normalized()
			if nn.y < 0.0:
				nn = -nn
			surf.n.append(nn)
	for a in run.size() - 1:
		for j in m - 1:
			var i00 = base + a * m + j
			var i01 = i00 + 1
			var i10 = i00 + m
			var i11 = i10 + 1
			_tri(surf, i00, i01, i11)
			_tri(surf, i00, i11, i10)


## Adds a triangle with Godot's front-face winding (normal up).
static func _tri(surf: Dictionary, a: int, b: int, c: int) -> void:
	var va: Vector3 = surf.v[a]
	var vb: Vector3 = surf.v[b]
	var vc: Vector3 = surf.v[c]
	if (vc - va).cross(vb - va).y >= 0.0:
		surf.i.append_array([a, b, c])
	else:
		surf.i.append_array([a, c, b])


## Collision: the travelled way only (the inner vertices of each row).
static func _emit_collision(col: PackedVector3Array, secs: Array, run: Array, inner: int) -> void:
	for a in run.size() - 1:
		var r0 = secs[run[a]].row
		var r1 = secs[run[a + 1]].row
		for j in range(1, inner):
			var p00: Vector3 = r0[j]
			var p01: Vector3 = r0[j + 1]
			var p10: Vector3 = r1[j]
			var p11: Vector3 = r1[j + 1]
			col.append_array([p00, p01, p11, p00, p11, p10])


## A flat-topped disc (draped) of travelled-way surface at a hairpin apex.
static func _emit_pad(surf: Dictionary, sc: Dictionary, P) -> void:
	var base = surf.v.size()
	var r: float = sc.hw + 0.9
	var c: Vector2 = sc.p
	var segs = 14
	var lift = float(sc.lift) + 0.012
	var cy = P.height_at_smooth(c.x, c.y)
	var fill = float(sc.prof) - float(sc.tc)
	surf.v.append(Vector3(c.x, maxf(cy + fill, cy) + lift, c.y))
	surf.uv.append(Vector2(0.0, 0.0))
	surf.c.append(sc.col)
	surf.n.append(Vector3.UP)
	for k in segs:
		var a = k * TAU / segs
		var q = c + Vector2(cos(a), sin(a)) * r
		var ty = P.height_at_smooth(q.x, q.y)
		surf.v.append(Vector3(q.x, maxf(ty + fill, ty) + lift - 0.04, q.y))
		surf.uv.append(Vector2(r * 0.97, a * r))
		surf.c.append(sc.col)
		surf.n.append(Vector3.UP)
	for k in segs:
		_tri(surf, base, base + 1 + k, base + 1 + (k + 1) % segs)


static func _emit_far(surf: Dictionary, secs: Array, run: Array, P) -> void:
	if run.size() < 2:
		return
	var base = surf.v.size()
	for idx in run:
		var sc = secs[idx]
		var hw: float = sc.hw + 0.25 + (1.7 if sc.get("town", false) else 0.0)
		for side in [-1.0, 1.0]:
			var q: Vector2 = sc.p + sc.nm * side * hw
			var tv = P.height_at_smooth(q.x, q.y)
			var y = lerpf(tv + (sc.prof - sc.tc), sc.prof, sc.k) + FAR_LIFT
			y = maxf(y, tv + FAR_LIFT)
			surf.v.append(Vector3(q.x, y, q.y))
			surf.uv.append(Vector2(side * hw, (sc.uv[0] as Vector2).y))
			surf.c.append(sc.col)
			surf.n.append(Vector3.UP)
	for a in run.size() - 1:
		var i0 = base + a * 2
		_tri(surf, i0, i0 + 1, i0 + 3)
		_tri(surf, i0, i0 + 3, i0 + 2)


static func to_mesh(surf: Dictionary, mat: Material) -> ArrayMesh:
	if surf.v.is_empty():
		return null
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = surf.v
	arrays[Mesh.ARRAY_NORMAL] = surf.n
	arrays[Mesh.ARRAY_COLOR] = surf.c
	arrays[Mesh.ARRAY_TEX_UV] = surf.uv
	arrays[Mesh.ARRAY_INDEX] = surf.i
	var mesh = preload("res://features/indoor/offthread.gd").array_mesh()   # (called from the roads worker: see offthread.gd)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	return mesh
