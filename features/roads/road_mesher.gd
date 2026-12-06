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
##  - vegetation-clearing spheres along the road.
## Thread-safe: builds plain arrays; roads.gd turns them into nodes.

const CHUNK := 128.0
const LIFT := 0.07             # ribbon above the sampled terrain (m)
const CHILD_LIFT := 0.085      # spurs a touch higher, so they sit on the parent's shoulder
const FAR_LIFT := 0.16
const SHOULDER := 0.7
const MIN_ABOVE := 0.025       # never closer to the terrain than this
const SKIRT_SLOPE := 1.6       # embankment run per metre of fill
const CLEAR_STEP := 12.0       # spheres along the road: fewer, bigger calls (each call rebuilds instancer blocks)
const NEAR_END := 560.0
const FAR_BEGIN := 500.0
const FAR_END := 2800.0


static func chunk_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CHUNK), floori(z / CHUNK))


## Returns {Vector2i: chunk} with chunk = {"near": arrays, "far": arrays,
## "col": PackedVector3Array (triangles), "clear": [Vector4(x, y, z, r)]}.
static func build(plan: Dictionary, P) -> Dictionary:
	var chunks = {}
	for r in plan.roads:
		_road(r, plan, P, chunks)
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


static func _road(r: Dictionary, plan: Dictionary, P, chunks: Dictionary) -> void:
	var pts: PackedVector2Array = r.pts
	var n = pts.size()
	if n < 2:
		return
	var paved = r.kind == "paved"
	var bflag = _bridge_flags(r, plan)
	var lift_base = CHILD_LIFT if r.parent >= 0 else LIFT
	# Spurs stop at the parent's edge (minus a little overlap).
	var end_s = r.length
	if r.parent >= 0:
		var pr = plan.roads[r.parent]
		var pw = _width_at(pr, r.parent_s)
		end_s = r.length - (pw * 0.5 - 0.35)
	var a_fixed = r.anchor_a.has("y")
	var b_fixed = r.anchor_b.has("y")
	# Lateral layout of the travelled way.
	var fr = [-1.0, -0.5, 0.0, 0.5, 1.0] if paved else [-1.0, 0.0, 1.0]
	# --- Sections ---------------------------------------------------------------------
	var secs = []   # per sample: {"p3": [...], "uv": [...], "ok": bool}
	secs.resize(n)
	for i in n:
		var s: float = r.s[i]
		if s > end_s + 1.9:
			secs[i] = null
			continue
		var tg = (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var nm = Vector2(-tg.y, tg.x)
		var hw: float = r.w[i] * 0.5
		# Signed curvature (centre on the +nm side when > 0): offsets on the
		# inside of a tight bend are clamped so the ribbon never folds over.
		var t0 = (pts[maxi(i, 1)] - pts[maxi(i - 2, 0)]).normalized()
		var t1 = (pts[mini(i + 2, n - 1)] - pts[mini(i, n - 2)]).normalized()
		var kap = (t0.x * t1.y - t0.y * t1.x) / maxf(pts[mini(i + 2, n - 1)].distance_to(pts[maxi(i - 2, 0)]) * 0.5, 0.5)
		var inner = 0.8 / absf(kap) if absf(kap) > 0.001 else INF
		var prof: float = r.y[i]
		var tc: float = r.t[i]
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
			var tv = P.height_at(q.x, q.y)
			var y = lerpf(tv + fill, prof, k) + lift
			if not bflag[i]:
				y = maxf(y, tv + MIN_ABOVE)
			row.append(Vector3(q.x, y, q.y))
			uvs.append(Vector2(o, s))
			if f == -1.0:
				edge_y[0] = y - tv
			elif f == 1.0:
				edge_y[1] = y - tv
		# Shoulders / embankment sides.
		var out_l = _shoulder(P, pts[i], nm, -1.0, hw, row[0], edge_y[0], bflag[i], inner if kap < 0.0 else INF)
		var out_r = _shoulder(P, pts[i], nm, 1.0, hw, row[row.size() - 1], edge_y[1], bflag[i], inner if kap > 0.0 else INF)
		row.push_front(out_l[0])
		uvs.push_front(Vector2(-out_l[1], s))
		row.append(out_r[0])
		uvs.append(Vector2(out_r[1], s))
		var col = Color(0.0 if paved else 1.0, 0.5 * int(r.lines[i]) if paved else 0.0, 1.0 if paved else 0.0, hw / 8.0)
		secs[i] = {"row": row, "uv": uvs, "col": col, "p": pts[i], "hw": hw, "nm": nm, "prof": prof, "tc": tc,
			"k": k, "lift": lift, "bridge": bflag[i], "kap": kap}
	# --- Emit per chunk: near ribbon (runs share their boundary section) ------------
	var i = 0
	while i < n - 1:
		if secs[i] == null or secs[i + 1] == null:
			i += 1
			continue
		var key = chunk_key(pts[i].x, pts[i].y)
		var run = [i]
		var j = i
		while j + 1 < n and secs[j + 1] != null:
			run.append(j + 1)
			j += 1
			if chunk_key(pts[j].x, pts[j].y) != key:
				break
		var ch = _chunk(chunks, key)
		_emit_strip(ch.near, secs, run)
		_emit_collision(ch.col, secs, run, fr.size())
		i = j
	# --- Switchback pads: a gravel disc at each tight hairpin apex, so the
	# ribbon's folded inner side reads as one turnaround ------------------------------
	for i2 in range(2, n - 2):
		var sc = secs[i2]
		if sc == null or sc.bridge:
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
		if r.s[k3] >= next_s:
			next_s = r.s[k3] + CLEAR_STEP
			var sc = secs[k3]
			var c = Vector4(pts[k3].x, sc.prof + 0.5, pts[k3].y, sc.hw + 4.2)
			_chunk(chunks, chunk_key(pts[k3].x, pts[k3].y)).clear.append(c)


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
	var tv = P.height_at(q.x, q.y)
	# Sink the outer edge a little so the terrain swallows it irregularly.
	var y = minf(tv - 0.06, edge.y - 0.05)
	return [Vector3(q.x, y, q.y), o]


static func _emit_strip(surf: Dictionary, secs: Array, run: Array) -> void:
	var base = surf.v.size()
	var m = secs[run[0]].row.size()
	for a in run.size():
		var sc = secs[run[a]]
		for j in m:
			surf.v.append(sc.row[j])
			surf.uv.append(sc.uv[j])
			surf.c.append(sc.col)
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
	var cy = P.height_at(c.x, c.y)
	var fill = float(sc.prof) - float(sc.tc)
	surf.v.append(Vector3(c.x, maxf(cy + fill, cy) + lift, c.y))
	surf.uv.append(Vector2(0.0, 0.0))
	surf.c.append(sc.col)
	surf.n.append(Vector3.UP)
	for k in segs:
		var a = k * TAU / segs
		var q = c + Vector2(cos(a), sin(a)) * r
		var ty = P.height_at(q.x, q.y)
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
		var hw: float = sc.hw + 0.25
		for side in [-1.0, 1.0]:
			var q: Vector2 = sc.p + sc.nm * side * hw
			var tv = P.height_at(q.x, q.y)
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
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	return mesh
