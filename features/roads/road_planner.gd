extends RefCounted
## Plans the Umpqua road network: samples the terrain onto a coarse cost
## grid, routes every road with a grade-limited A* (Dijkstra for spurs that
## join "the nearest road"), smooths the result into a 2 m centreline and
## gives it a vertical profile that meets the fixed anchors exactly (the
## covered bridge deck, Sutherlin Main Street, creek bridges, junctions).
##
## Pure data: everything here runs on a worker thread. Inputs come in a
## context Dictionary built on the main thread (roads.gd: POI sites, building
## footprints, cabins, relay towers); terrain heights come straight from the
## surface function (features/terrain/terrain_query.gd graphs, sampled in
## 64 x 64 generate_block() tiles: about 0.25 us a sample).
##
## Output (plan()): {"roads": [road...], "bridges": [...], "junctions": [...]}
## road = {"id", "name", "kind" ("paved"/"gravel"), "pts" PackedVector2Array
## (xz every STEP m), "s" (arc length), "t" (terrain under the centre),
## "y" (road profile), "w" (width), "lines" (1 = centre line painted),
## "parent", "parent_s", "anchor_a"/"anchor_b" ({} or {"lift0"...}), "dest"}

const TQ = preload("res://features/terrain/terrain_query.gd")
const CoveredBridge = preload("res://features/poi/sites/covered_bridge.gd")
const MainStreet = preload("res://features/poi/sites/main_street.gd")

# --- Grids ------------------------------------------------------------------------
const CELL := 8.0                # coarse routing grid (m)
const FINE := 2.0                # fine height grid for draping (m)
const X0 := -1536                # grid origin (multiples of 128 so tiles line up)
const Z0 := -1152
const NX := 384                  # 3072 m: x -1536 .. 1536 (all of Sutherlin, features/town)
const NZ := 304                  # 2432 m: z -1152 .. 1280
const FX := NX * 4
const FZ := NZ * 4

const WATER_Y := TQ.WATER_Y
const WET_Y := WATER_Y + 0.05    # ground below this is under water
const DEEP_Y := -49.0            # river bed (rivers -50.8, creeks about -48.3)

# --- Road design ----------------------------------------------------------------------
const STEP := 2.0                # centreline sample spacing (m)
const PAVED_W := 6.6             # two 3.3 m lanes
const GRAVEL_W := 4.2
const STREET_W := 10.0           # Main Street asphalt
const PORTAL_W := 4.1            # covered bridge portal opening is 4.3 m
const PAVED_GRADE := 0.08
const GRAVEL_GRADE := 0.12
const ROUTE_MARGIN := 0.92       # A* keeps edges this fraction under the limit
const PROFILE_MARGIN := 0.9      # ramps are built at this fraction of the limit

const BRIDGE_APPROACH := 26.0    # straight run off each covered bridge portal
const STREET_APPROACH := 24.0
const WATER_CLEAR := 1.15        # creek bridge deck above the water plane
const TAPER := 30.0              # width taper length at anchors (bridge portal, street)
const FIXED_RUN := 14.0          # straight, unsmoothed length off an anchor
const DIR_SPUR_MIN := 140.0      # spurs longer than this are re-routed heading-aware (no hairpins)

const MAX_TURN := deg_to_rad(46.0)   # heading change per move on paved roads
const START_TURN := deg_to_rad(70.0) # first move off an anchor approach
const MAX_TURN_GRAVEL := deg_to_rad(70.0)  # gravel: free turning up to this per move
const HAIRPIN_COST := 260.0                # metres-equivalent for a sharper (switchback) turn
const TURN_COST := 9.0                # metres-equivalent for a full MAX_TURN
const LINE_TOL := 1.3                 # sub-move grade tolerance (the profile pass smooths the rest)
const H_WEIGHT := 1.35                # weighted A* for the heading-aware search (much faster, ~optimal)

# Move set: 32 directions (contour-following on steep hillsides needs fine
# headings). Built in _init: [di, dk, length (m), intermediate cell offsets].
var NB: Array = []
var turns_gravel: Array = []      # per direction: the wider turn set for gravel roads

var hf := PackedFloat32Array()     # fine heights FX * FZ
var hc := PackedFloat32Array()     # coarse heights
var hmin := PackedFloat32Array()   # coarse: min fine height within +-4 m
var forest := PackedFloat32Array()
var valley := PackedFloat32Array()
var block := PackedByteArray()     # 0 free, 1 creek (crossable, costly), 2 forbidden
var cost := PackedFloat32Array()   # per-node cost factor (>= 1)
var onroad := PackedInt32Array()   # road index + 1 on cells a road runs through
var obs: Array = []                # exact hard obstacles: [type, centre, a, b] (see _add_obstacle)
var obs_cells := {}                # Vector2i (64 m) -> [obstacle indices]
var ctx := {}
var roads: Array = []
var bridges: Array = []
var junctions: Array = []
var log_lines: Array = []
var stats := {}

# A* scratch
var _g := PackedFloat32Array()
var _from := PackedInt32Array()
var _closed := PackedByteArray()
var _hk := PackedFloat32Array()
var _hv := PackedInt32Array()
var _hn := 0
var _dg := PackedFloat32Array()
var _dfrom := PackedInt32Array()
var _dclosed := PackedByteArray()


func _init() -> void:
	var dirs = []
	for d in [[1, 0], [1, 1], [1, 2], [2, 1], [1, 3], [3, 1], [2, 3], [3, 2]]:
		for sx in [-1, 1]:
			for sz in [-1, 1]:
				var v = [d[0] * sx, d[1] * sz]
				if not v in dirs:
					dirs.append(v)
				var w = [d[1] * sx, d[0] * sz]
				if not w in dirs:
					dirs.append(w)
	for v in dirs:
		var steps = maxi(absi(v[0]), absi(v[1]))
		var mids = []
		for k in range(1, steps * 2):
			var t = k / float(steps * 2)
			var m = [roundi(v[0] * t), roundi(v[1] * t)]
			if m != [0, 0] and m != v and not m in mids:
				mids.append(m)
		for k in mids.size():
			var m = mids[k]
			# Distance along the move to this cell's projection.
			mids[k] = [m[0], m[1], CELL * (m[0] * v[0] + m[1] * v[1]) / sqrt(v[0] * v[0] + v[1] * v[1])]
		NB.append([v[0], v[1], CELL * sqrt(v[0] * v[0] + v[1] * v[1]), mids])
	# Sorted by heading, for the heading-aware search: each direction lists
	# the directions it may turn into (<= MAX_TURN) and the turn cost.
	NB.sort_custom(func(a, b): return atan2(a[1], a[0]) < atan2(b[1], b[0]))
	for d in NB.size():
		var a = atan2(NB[d][1], NB[d][0])
		var turns = []
		for e in NB.size():
			var b = atan2(NB[e][1], NB[e][0])
			var diff = absf(wrapf(b - a, -PI, PI))
			if diff <= MAX_TURN + 0.001:
				turns.append([e, TURN_COST * pow(diff / MAX_TURN, 2)])
		NB[d].append(turns)
		NB[d].append(Vector2(NB[d][0], NB[d][1]).normalized())
		var gturns = []
		for e in NB.size():
			var b = atan2(NB[e][1], NB[e][0])
			var diff = absf(wrapf(b - a, -PI, PI))
			if diff <= MAX_TURN_GRAVEL + 0.001:
				gturns.append([e, TURN_COST * pow(diff / MAX_TURN_GRAVEL, 2)])
			else:
				# A switchback hairpin: allowed (steep hillsides need them),
				# but expensive, so the road makes long legs and few turns.
				gturns.append([e, HAIRPIN_COST])
		turns_gravel.append(gturns)
		# Points along the move (every <= 1 cell) for the grade check.
		var v = NB[d]
		var steps = maxi(absi(v[0]), absi(v[1]))
		var line = []
		for k in range(1, steps):
			var t = float(k) / steps
			line.append([v[0] * t, v[1] * t, v[2] * t])
		NB[d].append(line)


func _log(s: String) -> void:
	log_lines.append(s)


# =====================================================================================
# Entry point
# =====================================================================================

## ctx: {"pois": {id: site}, "footprints": [...], "cabins": [{"pos","yaw"}],
##       "spawn": Vector2, "towers": [[Vector2, placed: bool]], "hard": [[Vector2, r]],
##       "soft": [[Vector2, r, cost]], "rects": [{"xz","half","yaw"}]}
func plan(context: Dictionary) -> Dictionary:
	ctx = context
	var t0 = Time.get_ticks_usec()
	TQ.warm()
	_sample_terrain()
	stats["sample_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	var t1 = Time.get_ticks_usec()
	_build_cost()
	stats["cost_ms"] = (Time.get_ticks_usec() - t1) / 1000.0
	var t2 = Time.get_ticks_usec()
	_route_network()
	stats["route_ms"] = (Time.get_ticks_usec() - t2) / 1000.0
	stats["total_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	return {"roads": roads, "bridges": bridges, "junctions": junctions, "stats": stats, "log": log_lines,
		"main_street": ctx.get("pois", {}).get("main_street", {}), "covered_bridge": ctx.get("pois", {}).get("covered_bridge", {})}


## Terrain + cost grids only (for draping and props when the plan itself
## comes from the bake).
func prepare(context: Dictionary) -> void:
	ctx = context
	TQ.warm()
	_sample_terrain()
	_build_cost()


# =====================================================================================
# Terrain sampling
# =====================================================================================

func _sample_terrain() -> void:
	hf.resize(FX * FZ)
	var g = TQ._gen("height")
	var b = VoxelBuffer.new()
	b.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	b.create(64, 1, 64)
	for tz in range(0, FZ, 64):
		for tx in range(0, FX, 64):
			g.generate_block(b, Vector3i(X0 + tx * 2, 0, Z0 + tz * 2), 1)
			var a = b.get_channel_as_byte_array(VoxelBuffer.CHANNEL_SDF).to_float32_array()
			for k in 64:
				var row = (tz + k) * FX + tx
				var src = k * 64
				for i in 64:
					hf[row + i] = a[src + i]
	_stamp_flats()
	hc.resize(NX * NZ)
	hmin.resize(NX * NZ)
	for k in NZ:
		for i in NX:
			var fx = i * 4
			var fz = k * 4
			hc[k * NX + i] = hf[fz * FX + fx]
			var m = INF
			for dz in range(-2, 3):
				var zz = clampi(fz + dz, 0, FZ - 1) * FX
				for dx in range(-2, 3):
					var v = hf[zz + clampi(fx + dx, 0, FX - 1)]
					if v < m:
						m = v
			hmin[k * NX + i] = m
	forest = _coarse_output("forest")
	valley = _coarse_output("valley_floor")


## Buildings that level their yard at runtime (features/indoor, the hobby
## shop: Ground.flatten, floor - 5 cm over the footprint + front apron,
## smoothstep back to the land over `margin`): apply the same edit to the
## height grid, so drives that cross a levelled yard sit on it instead of up
## to a metre under it.
func _stamp_flats() -> void:
	for f in ctx.get("footprints", []):
		var fl = f.get("flat")
		if not (fl is Dictionary) or not is_finite(float(fl.center.y)):
			continue
		var c: Vector3 = fl.center
		var half: Vector2 = fl.half
		var margin = float(fl.margin)
		var front = float(fl.front)
		var inv = Basis(Vector3.UP, float(fl.yaw)).inverse()
		var floor_y = c.y - 0.05
		var r = Vector2(half.x, half.y + front).length() + margin + 2.0
		var i0 = maxi(int((c.x - r - X0) / FINE), 0)
		var i1 = mini(int((c.x + r - X0) / FINE) + 1, FX - 1)
		var k0 = maxi(int((c.z - r - Z0) / FINE), 0)
		var k1 = mini(int((c.z + r - Z0) / FINE) + 1, FZ - 1)
		for k in range(k0, k1 + 1):
			for i in range(i0, i1 + 1):
				var l = inv * Vector3(X0 + i * FINE - c.x, 0, Z0 + k * FINE - c.z)
				var dx = maxf(absf(l.x) - half.x, 0.0)
				var dz = maxf(maxf(l.z - (half.y + front), -half.y - l.z), 0.0)
				var d_out = Vector2(dx, dz).length()
				if d_out >= margin:
					continue
				var o = k * FX + i
				hf[o] = lerpf(floor_y, hf[o], smoothstep(0.0, margin, d_out))


func _coarse_output(name: String) -> PackedFloat32Array:
	var out = PackedFloat32Array()
	out.resize(NX * NZ)
	var g = TQ._gen(name)
	if g == null:
		return out
	var b = VoxelBuffer.new()
	b.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	b.create(64, 1, 64)
	for tz in range(0, NZ, 64):
		for tx in range(0, NX, 64):
			g.generate_block(b, Vector3i(X0 + tx * 8, 0, Z0 + tz * 8), 3)
			var a = b.get_channel_as_byte_array(VoxelBuffer.CHANNEL_SDF).to_float32_array()
			for k in 64:
				if tz + k >= NZ:
					break
				for i in 64:
					if tx + i < NX:
						out[(tz + k) * NX + tx + i] = a[k * 64 + i]
	return out


## Terrain height (bilinear on the 2 m grid). Falls back to the surface
## function outside the grid.
func height_at(x: float, z: float) -> float:
	var fx = (x - X0) / FINE
	var fz = (z - Z0) / FINE
	if fx < 0.0 or fz < 0.0 or fx >= FX - 1 or fz >= FZ - 1:
		var v = TQ.surface_height(x, z)
		return v if not is_nan(v) else -46.2
	var i = int(fx)
	var k = int(fz)
	var tx = fx - i
	var tz = fz - k
	var o = k * FX + i
	var a = lerpf(hf[o], hf[o + 1], tx)
	var c = lerpf(hf[o + FX], hf[o + FX + 1], tx)
	return lerpf(a, c, tz)


## Drape height for road meshes: the higher of bilinear and Catmull-Rom
## bicubic on the fine grid. Bilinear alone cuts under convex ground (crowns,
## banks, the basin rim) by up to ~15 cm between 2 m samples, and the voxel
## surface poked through the road there; bicubic follows the curvature.
func height_at_smooth(x: float, z: float) -> float:
	var fx = (x - X0) / FINE
	var fz = (z - Z0) / FINE
	var bl = height_at(x, z)
	if fx < 1.0 or fz < 1.0 or fx >= FX - 2 or fz >= FZ - 2:
		return bl
	var i = int(fx)
	var k = int(fz)
	var tx = fx - i
	var tz = fz - k
	var col = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for r in 4:
		var o = (k - 1 + r) * FX + i - 1
		col[r] = _cr(hf[o], hf[o + 1], hf[o + 2], hf[o + 3], tx)
	return maxf(bl, _cr(col[0], col[1], col[2], col[3], tz))


static func _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
	return p1 + 0.5 * t * (p2 - p0 + t * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3 + t * (3.0 * (p1 - p2) + p3 - p0)))


func in_grid(x: float, z: float) -> bool:
	return x > X0 + 4 and z > Z0 + 4 and x < X0 + NX * CELL - 12 and z < Z0 + NZ * CELL - 12


func node_of(x: float, z: float) -> int:
	var i = clampi(roundi((x - X0) / CELL), 0, NX - 1)
	var k = clampi(roundi((z - Z0) / CELL), 0, NZ - 1)
	return k * NX + i


func node_xz(n: int) -> Vector2:
	return Vector2(X0 + (n % NX) * CELL, Z0 + (n / NX) * CELL)


# =====================================================================================
# Cost field
# =====================================================================================

func _build_cost() -> void:
	block.resize(NX * NZ)
	block.fill(0)
	cost.resize(NX * NZ)
	onroad.resize(NX * NZ)
	onroad.fill(0)
	# Water: deep river nodes (and their neighbours) are forbidden; shallow
	# creeks are crossable at a price (a culvert / small bridge goes there).
	var deep = PackedByteArray()
	deep.resize(NX * NZ)
	var wet = PackedByteArray()
	wet.resize(NX * NZ)
	for n in NX * NZ:
		var m = hmin[n]
		if m < DEEP_Y:
			deep[n] = 1
		if m < WET_Y:
			wet[n] = 1
	for k in NZ:
		for i in NX:
			var n = k * NX + i
			var d = false
			var w = false
			for dk in range(-1, 2):
				var kk = k + dk
				if kk < 0 or kk >= NZ:
					continue
				for di in range(-1, 2):
					var ii = i + di
					if ii < 0 or ii >= NX:
						continue
					var m = kk * NX + ii
					if deep[m]:
						d = true
					if wet[m]:
						w = true
			if d:
				block[n] = 2
			elif w:
				block[n] = 1
	# Base cost: slope (cross-slope makes draped roads lean), forest, banks.
	for k in NZ:
		for i in NX:
			var n = k * NX + i
			var hx0 = hc[n - 1] if i > 0 else hc[n]
			var hx1 = hc[n + 1] if i < NX - 1 else hc[n]
			var hz0 = hc[n - NX] if k > 0 else hc[n]
			var hz1 = hc[n + NX] if k < NZ - 1 else hc[n]
			var s2 = (pow(hx1 - hx0, 2) + pow(hz1 - hz0, 2)) / (4.0 * CELL * CELL)
			var c = 1.0 + 9.0 * s2 + 1.6 * clampf(forest[n], 0.0, 1.0)
			if wet[n] == 0 and block[n] != 0:
				c += 1.0  # river bank strip
			cost[n] = c
			if i < 2 or k < 2 or i >= NX - 2 or k >= NZ - 2:
				block[n] = 2
	# Hard keep-outs: circles, rotated rectangles; soft ones add cost.
	for h in ctx.get("hard", []):
		_stamp_circle(h[0], h[1], -1.0)
	for s in ctx.get("soft", []):
		_stamp_circle(s[0], s[1], s[2])
	for r in ctx.get("rects", []):
		_stamp_rect(r.xz, r.half, r.yaw)
	for f in ctx.get("footprints", []):
		_stamp_rect(f.xz, f.half + Vector2(2.5, 2.5), f.yaw)
	for e in ctx.get("ellipses", []):
		_stamp_ellipse(e[0], e[1])


const STAMP_PAD := 2.0             # grid keep-outs: obstacle + this (nodes are 8 m apart)
const OBS_CELL := 64.0


## type 0 circle (a = radius), 1 rect (a = half, b = yaw), 2 ellipse (a = radii).
func _add_obstacle(type: int, c: Vector2, a, b = 0.0) -> void:
	var idx = obs.size()
	var inv = Basis(Vector3.UP, float(b)).inverse() if type == 1 else Basis()
	obs.append([type, c, a, inv])
	var r = 0.0
	match type:
		0: r = float(a)
		1: r = (a as Vector2).length()
		2: r = maxf(a.x, a.y)
	r += 8.0
	for k in range(floori((c.y - r) / OBS_CELL), floori((c.y + r) / OBS_CELL) + 1):
		for i in range(floori((c.x - r) / OBS_CELL), floori((c.x + r) / OBS_CELL) + 1):
			var key = Vector2i(i, k)
			if not obs_cells.has(key):
				obs_cells[key] = []
			obs_cells[key].append(idx)


## True if a road centre at q with half width `need` (plus clearance)
## overlaps an exact obstacle.
func obstacle_at(q: Vector2, need: float) -> bool:
	var key = Vector2i(floori(q.x / OBS_CELL), floori(q.y / OBS_CELL))
	var list = obs_cells.get(key)
	if list == null:
		return false
	for idx in list:
		var o = obs[idx]
		var c: Vector2 = o[1]
		match o[0]:
			0:
				if q.distance_to(c) < float(o[2]) + need:
					return true
			1:
				var l = (o[3] as Basis) * Vector3(q.x - c.x, 0, q.y - c.y)
				var h: Vector2 = o[2]
				if absf(l.x) < h.x + need and absf(l.z) < h.y + need:
					return true
			2:
				var d = q - c
				var rr: Vector2 = o[2]
				if pow(d.x / (rr.x + need), 2) + pow(d.y / (rr.y + need), 2) < 1.0:
					return true
	return false


func _stamp_circle(c: Vector2, r: float, add: float) -> void:
	if add < 0.0:
		_add_obstacle(0, c, r)
	var i0 = clampi(floori((c.x - r - X0) / CELL), 0, NX - 1)
	var i1 = clampi(ceili((c.x + r - X0) / CELL), 0, NX - 1)
	var k0 = clampi(floori((c.y - r - Z0) / CELL), 0, NZ - 1)
	var k1 = clampi(ceili((c.y + r - Z0) / CELL), 0, NZ - 1)
	for k in range(k0, k1 + 1):
		for i in range(i0, i1 + 1):
			var p = Vector2(X0 + i * CELL, Z0 + k * CELL)
			if p.distance_to(c) < r + STAMP_PAD:
				var n = k * NX + i
				if add < 0.0:
					block[n] = 2
				else:
					cost[n] += add


func _stamp_ellipse(c: Vector2, rad: Vector2) -> void:
	_add_obstacle(2, c, rad)
	var r = maxf(rad.x, rad.y) + 4.0
	var i0 = clampi(floori((c.x - r - X0) / CELL), 0, NX - 1)
	var i1 = clampi(ceili((c.x + r - X0) / CELL), 0, NX - 1)
	var k0 = clampi(floori((c.y - r - Z0) / CELL), 0, NZ - 1)
	var k1 = clampi(ceili((c.y + r - Z0) / CELL), 0, NZ - 1)
	for k in range(k0, k1 + 1):
		for i in range(i0, i1 + 1):
			var d = Vector2(X0 + i * CELL, Z0 + k * CELL) - c
			if pow(d.x / (rad.x + STAMP_PAD), 2) + pow(d.y / (rad.y + STAMP_PAD), 2) < 1.0:
				block[k * NX + i] = 2


func _stamp_rect(c: Vector2, half: Vector2, yaw: float) -> void:
	_add_obstacle(1, c, half, yaw)
	var inv = Basis(Vector3.UP, yaw).inverse()
	var r = half.length() + 4.0
	var i0 = clampi(floori((c.x - r - X0) / CELL), 0, NX - 1)
	var i1 = clampi(ceili((c.x + r - X0) / CELL), 0, NX - 1)
	var k0 = clampi(floori((c.y - r - Z0) / CELL), 0, NZ - 1)
	var k1 = clampi(ceili((c.y + r - Z0) / CELL), 0, NZ - 1)
	for k in range(k0, k1 + 1):
		for i in range(i0, i1 + 1):
			var l = inv * Vector3(X0 + i * CELL - c.x, 0, Z0 + k * CELL - c.y)
			if absf(l.x) < half.x + STAMP_PAD and absf(l.z) < half.y + STAMP_PAD:
				block[k * NX + i] = 2


## Opens a corridor of free nodes along a -> b (anchor approaches start and
## end inside keep-outs that belong to the place itself).
func _clear_line(a: Vector2, b: Vector2) -> void:
	var n = maxi(1, int(a.distance_to(b) / 4.0))
	for s in n + 1:
		var p = a.lerp(b, float(s) / n)
		var nd = node_of(p.x, p.y)
		if hmin[nd] >= DEEP_Y:
			block[nd] = 0


# =====================================================================================
# A*
# =====================================================================================

## Grade-limited A* over the coarse grid from `start` to `goal` (node), or
## (goal < 0) Dijkstra to the nearest node with onroad != 0. Returns node list.
func astar(start: int, goal: int, gmax: float, max_nodes := 400000) -> PackedInt32Array:
	var total = NX * NZ
	if _g.size() != total:
		_g.resize(total)
		_from.resize(total)
		_closed.resize(total)
	_g.fill(INF)
	_from.fill(-1)
	_closed.fill(0)
	_hk.resize(0)
	_hv.resize(0)
	_hn = 0
	var gx = 0.0
	var gz = 0.0
	if goal >= 0:
		gx = goal % NX
		gz = goal / NX
	_g[start] = 0.0
	_push(_h(start, goal, gx, gz), start)
	var expanded = 0
	var found = -1
	var lim = gmax * ROUTE_MARGIN
	while _hn > 0:
		var cur = _pop()
		if _closed[cur]:
			continue
		_closed[cur] = 1
		expanded += 1
		if (goal >= 0 and cur == goal) or (goal < 0 and onroad[cur] != 0 and cur != start):
			found = cur
			break
		if expanded > max_nodes:
			break
		var ci = cur % NX
		var ck = cur / NX
		var hcur = hc[cur]
		var gcur = _g[cur]
		var ccur = cost[cur]
		for d in NB:
			var ni = ci + d[0]
			var nk = ck + d[1]
			if ni < 0 or nk < 0 or ni >= NX or nk >= NZ:
				continue
			var nb = nk * NX + ni
			if _closed[nb] or block[nb] == 2:
				continue
			var ln: float = d[2]
			var dh = absf(hc[nb] - hcur)
			if dh > lim * ln:
				continue
			var ok = true
			var prev_h = hcur
			var prev_a = 0.0
			for m in d[3]:
				# Long moves: every cell they brush must be free (no creek
				# skipping) and the grade must hold along the way too.
				var mi = ci + m[0]
				var mk = ck + m[1]
				if mi < 0 or mk < 0 or mi >= NX or mk >= NZ or block[mk * NX + mi] != 0:
					ok = false
					break
			if not ok:
				continue
			for sp in d[6]:
				# Points on the move itself (bilinear): the grade must hold along it.
				var fx = ci + sp[0]
				var fz = ck + sp[1]
				var ix = int(fx)
				var iz = int(fz)
				var tx = fx - ix
				var tz = fz - iz
				var o = iz * NX + ix
				var mh = lerpf(lerpf(hc[o], hc[o + 1], tx), lerpf(hc[o + NX], hc[o + NX + 1], tx), tz)
				if absf(mh - prev_h) > lim * LINE_TOL * (sp[2] - prev_a):
					ok = false
					break
				prev_h = mh
				prev_a = sp[2]
			if not ok or absf(hc[nb] - prev_h) > lim * LINE_TOL * (ln - prev_a) + 0.001:
				continue
			var c = ln * 0.5 * (ccur + cost[nb])
			var gr = dh / ln
			if gr > lim * 0.55:
				c += ln * 4.0 * (gr - lim * 0.55) / lim
			if block[nb] == 1:
				c += 70.0
			var ng = gcur + c
			if ng < _g[nb]:
				_g[nb] = ng
				_from[nb] = cur
				_push(ng + _h(nb, goal, gx, gz), nb)
	stats["expanded"] = int(stats.get("expanded", 0)) + expanded
	var out = PackedInt32Array()
	if found < 0:
		return out
	var n = found
	while n >= 0:
		out.append(n)
		n = _from[n]
	out.reverse()
	return out


## Heading-aware A* (state = node x direction): every move may turn at most
## MAX_TURN from the previous one, with a cost growing with the turn, so
## paved roads get gentle curves and never hairpin. start_dir / goal_dir
## (unit xz, or ZERO for any) pin the first / last heading (anchors).
func astar_dir(start: int, start_dir: Vector2, goal: int, goal_dir: Vector2, gmax: float, max_states := 350000, gravel := false) -> PackedInt32Array:
	var nd = NB.size()
	var total = NX * NZ * nd
	if _dg.size() != total:
		_dg.resize(total)
		_dfrom.resize(total)
		_dclosed.resize(total)
	_dg.fill(INF)
	_dfrom.fill(-1)
	_dclosed.fill(0)
	_hk.resize(0)
	_hv.resize(0)
	_hn = 0
	var gx = goal % NX
	var gz = goal / NX
	var lim = gmax * ROUTE_MARGIN
	for d in nd:
		if start_dir != Vector2.ZERO and (NB[d][5] as Vector2).dot(start_dir) < cos(START_TURN):
			continue
		var st = start * nd + d
		_dg[st] = 0.0
		_push(_h(start, goal, gx, gz) * H_WEIGHT, st)
	var found = -1
	var expanded = 0
	while _hn > 0:
		var cur = _pop()
		if _dclosed[cur]:
			continue
		_dclosed[cur] = 1
		expanded += 1
		var cn = cur / nd
		var cd = cur % nd
		if cn == goal and (goal_dir == Vector2.ZERO or (NB[cd][5] as Vector2).dot(goal_dir) >= cos(MAX_TURN)):
			found = cur
			break
		if expanded > max_states:
			break
		var ci = cn % NX
		var ck = cn / NX
		var hcur = hc[cn]
		var gcur = _dg[cur]
		var ccur = cost[cn]
		for t in (turns_gravel[cd] if gravel else NB[cd][4]):
			var e: int = t[0]
			var d = NB[e]
			var ni = ci + d[0]
			var nk = ck + d[1]
			if ni < 0 or nk < 0 or ni >= NX or nk >= NZ:
				continue
			var nb = nk * NX + ni
			var ns = nb * nd + e
			if _dclosed[ns] or block[nb] == 2:
				continue
			var ln: float = d[2]
			var dh = absf(hc[nb] - hcur)
			if dh > lim * ln:
				continue
			var ok = true
			var prev_h = hcur
			var prev_a = 0.0
			for m in d[3]:
				var mi = ci + m[0]
				var mk = ck + m[1]
				if mi < 0 or mk < 0 or mi >= NX or mk >= NZ or block[mk * NX + mi] != 0:
					ok = false
					break
			if not ok:
				continue
			for sp in d[6]:
				# Points on the move itself (bilinear): the grade must hold along it.
				var fx = ci + sp[0]
				var fz = ck + sp[1]
				var ix = int(fx)
				var iz = int(fz)
				var tx = fx - ix
				var tz = fz - iz
				var o = iz * NX + ix
				var mh = lerpf(lerpf(hc[o], hc[o + 1], tx), lerpf(hc[o + NX], hc[o + NX + 1], tx), tz)
				if absf(mh - prev_h) > lim * LINE_TOL * (sp[2] - prev_a):
					ok = false
					break
				prev_h = mh
				prev_a = sp[2]
			if not ok or absf(hc[nb] - prev_h) > lim * LINE_TOL * (ln - prev_a) + 0.001:
				continue
			var c = ln * 0.5 * (ccur + cost[nb]) + t[1]
			var gr = dh / ln
			if gr > lim * 0.55:
				c += ln * 4.0 * (gr - lim * 0.55) / lim
			if block[nb] == 1:
				c += 70.0
			var ng = gcur + c
			if ng < _dg[ns]:
				_dg[ns] = ng
				_dfrom[ns] = cur
				_push(ng + _h(nb, goal, gx, gz) * H_WEIGHT, ns)
	stats["expanded_dir"] = int(stats.get("expanded_dir", 0)) + expanded
	var out = PackedInt32Array()
	if found < 0:
		return out
	var n = found
	while n >= 0:
		out.append(n / nd)
		n = _dfrom[n]
	out.reverse()
	return out


func _h(n: int, goal: int, gx: float, gz: float) -> float:
	if goal < 0:
		return 0.0
	var dx = (n % NX) - gx
	var dz = (n / NX) - gz
	return sqrt(dx * dx + dz * dz) * CELL


func _push(key: float, v: int) -> void:
	if _hn >= _hk.size():
		_hk.resize(maxi(1024, _hk.size() * 2))
		_hv.resize(_hk.size())
	var i = _hn
	_hn += 1
	while i > 0:
		var p = (i - 1) >> 1
		if _hk[p] <= key:
			break
		_hk[i] = _hk[p]
		_hv[i] = _hv[p]
		i = p
	_hk[i] = key
	_hv[i] = v


func _pop() -> int:
	var top = _hv[0]
	_hn -= 1
	if _hn == 0:
		return top
	var key = _hk[_hn]
	var v = _hv[_hn]
	var i = 0
	var half = _hn >> 1
	while i < half:
		var c = 2 * i + 1
		if c + 1 < _hn and _hk[c + 1] < _hk[c]:
			c += 1
		if _hk[c] >= key:
			break
		_hk[i] = _hk[c]
		_hv[i] = _hv[c]
		i = c
	_hk[i] = key
	_hv[i] = v
	return top


# =====================================================================================
# Network
# =====================================================================================

func _route_network() -> void:
	var pois: Dictionary = ctx.get("pois", {})
	var spawn: Vector2 = ctx.get("spawn", Vector2(-13.5, 43.2))
	# --- Anchors ------------------------------------------------------------------
	var br = pois.get("covered_bridge", {})
	var ms = pois.get("main_street", {})
	var bridge_w = {}
	var bridge_e = {}
	if not br.is_empty():
		# The covered bridge's own hook: deck ends at deck-top height.
		var de = CoveredBridge.deck_ends(br)
		var ax: Vector2 = de.axis
		bridge_w = {"end": Vector2(de.west.x, de.west.z), "dir": -ax, "y": de.west.y, "w0": PORTAL_W, "kind": "bridge"}
		bridge_e = {"end": Vector2(de.east.x, de.east.z), "dir": ax, "y": de.east.y, "w0": PORTAL_W, "kind": "bridge"}
	var street_ne = {}
	var street_sw = {}
	var gates: Dictionary = ctx.get("town_gates", {})
	if gates.has("north") and gates.has("south"):
		# Sutherlin's real streets (features/town): Rochester Road starts where
		# N State St leaves town to the north, the road to Roseburg where
		# Umpqua St leaves it to the south. The town street ends there on the
		# ground, so the anchor height is the ground's.
		for k in ["north", "south"]:
			var g = gates[k]
			var e: Vector2 = g.end
			var an = {"end": e, "dir": g.dir, "y": height_at(e.x, e.y), "w0": float(g.w0), "kind": "street", "gate": g.street}
			if k == "north":
				street_ne = an
			else:
				street_sw = an
	elif not ms.is_empty():
		var sl = MainStreet.street_line(ms)
		var ax = Vector2(sl.b.x - sl.a.x, sl.b.z - sl.a.z).normalized()
		var w0 = float(sl.half_width) * 2.0
		street_ne = {"end": Vector2(sl.b.x, sl.b.z), "dir": ax, "y": sl.b.y, "w0": w0, "kind": "street"}
		street_sw = {"end": Vector2(sl.a.x, sl.a.z), "dir": -ax, "y": sl.a.y, "w0": w0, "kind": "street"}
	for a in [bridge_w, bridge_e, street_ne, street_sw]:
		if not a.is_empty():
			var ln = BRIDGE_APPROACH if a.kind == "bridge" else STREET_APPROACH
			a["approach"] = a.end + a.dir * ln
			_clear_line(a.end + a.dir * 4.0, a.approach)

	# --- County road (paved): Sutherlin -> west bank -> covered bridge ---------
	if not street_ne.is_empty() and not bridge_w.is_empty():
		_add_route("county_west", "Rochester Road", "paved", street_ne, bridge_w, [], "Sutherlin")
	# Bridge east end -> farm -> east to the vineyard / lookout country.
	var east_end = ctx.get("east_end", Vector2(330, 150))
	if not bridge_e.is_empty():
		_add_route("county_east", "Rochester Road", "paved", bridge_e, {"end": east_end}, ctx.get("east_via", []), "")
	# Sutherlin -> south along the west bank, toward Roseburg.
	if not street_sw.is_empty():
		_add_route("south_road", "Rochester Road", "paved", street_sw, {"end": ctx.get("south_end", Vector2(-150, 500))},
			ctx.get("south_via", []), "Roseburg")
	# --- Sutherlin's town streets (fixed polylines, features/town/town_layout.gd) ------
	_add_town_streets()
	# --- Gravel spurs ----------------------------------------------------------------------
	for sp in ctx.get("spurs", []):
		_add_spur(sp)


func _axis(yaw: float) -> Vector2:
	var v = Basis(Vector3.UP, yaw) * Vector3.RIGHT
	return Vector2(v.x, v.z)


## One road between two anchors / points via optional via points.
func _add_route(id: String, name: String, kind: String, a: Dictionary, b: Dictionary, via: Array, dest: String) -> void:
	var gmax = PAVED_GRADE if kind == "paved" else GRAVEL_GRADE
	var pts = PackedVector2Array()
	var start_xz: Vector2 = a.get("approach", a.end)
	var end_xz: Vector2 = b.get("approach", b.end)
	if a.has("approach"):
		pts.append(a.end)
	var stops = [start_xz] + via + [end_xz]
	for k in stops.size() - 1:
		var sn = node_of(stops[k].x, stops[k].y)
		var gn = node_of(stops[k + 1].x, stops[k + 1].y)
		if block[gn] == 2:
			_log("route %s: stop %s blocked, moved" % [id, stops[k + 1]])
			gn = _nearest_free(gn)
			stops[k + 1] = node_xz(gn)
		var path: PackedInt32Array
		if kind == "paved":
			var sd = (a.dir as Vector2) if (k == 0 and a.has("dir")) else Vector2.ZERO
			var gd = -(b.dir as Vector2) if (k == stops.size() - 2 and b.has("dir")) else Vector2.ZERO
			path = astar_dir(sn, sd, gn, gd, gmax)
		else:
			path = astar(sn, gn, gmax)
		if path.is_empty():
			_log("route %s: no path %s -> %s" % [id, stops[k], stops[k + 1]])
			return
		var seg = _nodes_to_pts(path)
		seg[0] = stops[k]
		seg[seg.size() - 1] = stops[k + 1]
		if pts.size() > 0 and pts[pts.size() - 1].distance_to(seg[0]) < 0.5:
			seg.remove_at(0)
		pts.append_array(seg)
	if b.has("approach"):
		pts.append(b.end)
	_commit(id, name, kind, pts, a, b, dest, -1)


## A spur from a destination to the nearest existing road.
## sp: {"id","name","kind","end": Vector2, "approach": Vector2 (optional), "dir", "dest", "y" (optional fixed end y)}
func _add_spur(sp: Dictionary) -> void:
	var kind: String = sp.get("kind", "gravel")
	var gmax = PAVED_GRADE if kind == "paved" else GRAVEL_GRADE
	gmax = float(sp.get("grade", gmax))  # e.g. the lookout's steeper switchbacks
	if not in_grid(sp.end.x, sp.end.y):
		return
	if sp.get("cabin", false):
		var best = INF
		for r in roads:
			for i in range(0, r.pts.size(), 4):
				best = minf(best, r.pts[i].distance_squared_to(sp.end))
		if best > pow(float(ctx.get("cabin_reach", 320.0)), 2):
			return
	var a = {"end": sp.end}
	if sp.has("approach"):
		a["approach"] = sp.approach
		_clear_line(sp.end, sp.approach)
	if sp.has("y"):
		a["y"] = sp.y
		a["kind"] = sp.get("anchor_kind", "pad")
		a["w0"] = sp.get("w0", GRAVEL_W)
		a["dir"] = (sp.approach - sp.end).normalized() if sp.has("approach") else Vector2.ZERO
	var start: Vector2 = a.get("approach", a.end)
	var sn = node_of(start.x, start.y)
	if block[sn] == 2:
		sn = _nearest_free(sn)
		if sn < 0:
			_log("spur %s: start blocked" % sp.id)
			return
	var path = astar(sn, -1, gmax, int(sp.get("max_nodes", 120000)))
	if path.is_empty():
		_log("spur %s: no path to the network" % sp.id)
		return
	var goal = path[path.size() - 1]
	var parent = onroad[goal] - 1
	# Long spurs: re-route heading-aware to the same junction, so they get
	# proper curves and wide switchback turns instead of grid hairpins.
	if path.size() * CELL > DIR_SPUR_MIN and not sp.get("cabin", false):
		var sd = (a.approach - a.end).normalized() if a.has("approach") else Vector2.ZERO
		var p2 = astar_dir(sn, sd, goal, Vector2.ZERO, gmax, 600000, kind != "paved")
		if not p2.is_empty():
			path = p2
		else:
			_log("spur %s: heading-aware re-route failed, grid route kept" % sp.id)
	if sp.get("cabin", false):
		var plen = 0.0
		for k in range(1, path.size()):
			plen += node_xz(path[k]).distance_to(node_xz(path[k - 1]))
		if plen > 280.0 or plen > start.distance_to(node_xz(goal)) * 1.6 + 40.0:
			_log("spur %s: driveway too long (%.0f m), skipped" % [sp.id, plen])
			return
	var pts = PackedVector2Array()
	if a.has("approach"):
		pts.append(a.end)
	var seg = _nodes_to_pts(path)
	seg[0] = start
	# Join the parent at the closest point of its centreline.
	var proj = _project(roads[parent], node_xz(goal))
	seg[seg.size() - 1] = proj.p
	if pts.size() > 0 and pts[pts.size() - 1].distance_to(seg[0]) < 0.5:
		seg.remove_at(0)
	pts.append_array(seg)
	var b = {"end": proj.p, "parent": parent, "parent_s": proj.s}
	_commit(sp.id, sp.get("name", ""), kind, pts, a, b, sp.get("dest", ""), parent, sp)


# =====================================================================================
# Town streets (Sutherlin): fixed polylines, not routed
# =====================================================================================

const TOWN_LIFT_STEP := 0.015
const MAIN_STREET_HW := 5.0      # Sutherlin Main Street's asphalt half width (features/poi main_street.gd)

## ctx.town_streets: [{"id", "name", "pts" (world xz), "a", "b", "hw", "walk",
## "y_a"/"dir_a" (Main Street end)}]. Each end either meets Main Street's
## curb at a fixed height, lies on an earlier street ("join": id, a T or +
## junction: the road starts / ends on that street's centreline), or is
## carried straight on until it meets a network road ("net": true).
func _add_town_streets() -> void:
	var by_id = {}
	for r in roads:
		by_id[r.id] = r
	for sp in ctx.get("town_streets", []):
		var pts: PackedVector2Array = (sp.pts as PackedVector2Array).duplicate()
		if pts.size() < 2:
			continue
		var a = {"end": pts[0]}
		var b = {"end": pts[pts.size() - 1]}
		var parent = -1
		if sp.a.get("main", false):
			a = {"end": pts[0], "y": float(sp.y_a), "kind": "street", "hold": 2.0, "dir": sp.get("dir_a", Vector2.ZERO)}
		elif sp.a.has("join") and by_id.has(sp.a.join):
			var pr = by_id[sp.a.join]
			var pj = _project_exact(pr, pts[0])
			pts[0] = pj.p
			a = {"end": pj.p, "parent_a": pr.index, "parent_s": pj.s}
		if sp.b.has("join") and by_id.has(sp.b.join):
			var pr = by_id[sp.b.join]
			var n = pts.size()
			var pj = {}
			if sp.b.get("net", false):
				pj = _ray_hit(pr, pts[n - 1], (pts[n - 1] - pts[n - 2]).normalized(), 60.0)
				if pj.is_empty():
					pj = _project_exact(pr, pts[n - 1])
				if pj.p.distance_to(pts[n - 1]) > 0.5:
					pts.append(pj.p)
				else:
					pts[n - 1] = pj.p
			else:
				pj = _project_exact(pr, pts[n - 1])
				pts[n - 1] = pj.p
			parent = pr.index
			b = {"end": pj.p, "parent": parent, "parent_s": pj.s}
		elif sp.b.has("join"):
			_log("town %s: join %s missing" % [sp.id, sp.b.join])
		_commit_town(sp, pts, a, b, parent)
		by_id[sp.id] = roads[roads.size() - 1]


## Closest point on a road's centreline segments: {"p", "s", "d"}.
func _project_exact(road: Dictionary, q: Vector2) -> Dictionary:
	var pts: PackedVector2Array = road.pts
	var best = INF
	var out = {"p": pts[0], "s": 0.0, "d": INF}
	for i in pts.size() - 1:
		var a = pts[i]
		var ab = pts[i + 1] - a
		var l2 = ab.length_squared()
		var t = 0.0 if l2 < 1e-6 else clampf((q - a).dot(ab) / l2, 0.0, 1.0)
		var p = a + ab * t
		var d = p.distance_squared_to(q)
		if d < best:
			best = d
			out = {"p": p, "s": road.s[i] + (road.s[i + 1] - road.s[i]) * t, "d": sqrt(d)}
	return out


## First crossing of the ray o + dir * t (t <= max_len) with a road's
## centreline: {"p", "s"} or {}.
func _ray_hit(road: Dictionary, o: Vector2, dir: Vector2, max_len: float) -> Dictionary:
	var pts: PackedVector2Array = road.pts
	var best_t = INF
	var out = {}
	var e = o + dir * max_len
	for i in pts.size() - 1:
		var hit = Geometry2D.segment_intersects_segment(o, e, pts[i], pts[i + 1])
		if hit == null:
			continue
		var t = (hit as Vector2).distance_to(o)
		if t < best_t:
			best_t = t
			var f = (hit as Vector2).distance_to(pts[i]) / maxf(pts[i].distance_to(pts[i + 1]), 0.001)
			out = {"p": hit, "s": road.s[i] + (road.s[i + 1] - road.s[i]) * f}
	return out


func _commit_town(sp: Dictionary, raw: PackedVector2Array, a: Dictionary, b: Dictionary, parent: int) -> void:
	var gmax = PAVED_GRADE
	var pts = _resample(raw, STEP)
	var n = pts.size()
	var s = PackedFloat32Array()
	s.resize(n)
	var acc = 0.0
	for i in n:
		if i > 0:
			acc += pts[i].distance_to(pts[i - 1])
		s[i] = acc
	var length = acc
	var t = PackedFloat32Array()
	t.resize(n)
	var w = PackedFloat32Array()
	w.resize(n)
	var lines = PackedByteArray()
	lines.resize(n)
	var hw = float(sp.get("hw", 3.5))
	var centre = int(sp.get("centre", 0))
	for i in n:
		t[i] = height_at(pts[i].x, pts[i].y)
		w[i] = hw * 2.0
		# A wide street meeting Main Street (its own 10 m asphalt) tapers into it.
		if a.has("y") and hw > MAIN_STREET_HW:
			w[i] = lerpf(MAIN_STREET_HW, hw, smoothstep(3.0, 30.0, s[i])) * 2.0
		lines[i] = centre
	var parent_a = int(a.get("parent_a", -1))
	var spec = {"town": true, "walk": float(sp.get("walk", 1.7)), "name": sp.name, "lanes": int(sp.get("lanes", 2))}
	var road = {"id": sp.id, "name": sp.name, "kind": "paved", "pts": pts, "s": s, "t": t, "w": w, "lines": lines,
		"length": length, "parent": parent, "parent_s": float(b.get("parent_s", -1.0)), "dest": "",
		"parent_a": parent_a, "parent_a_s": float(a.get("parent_s", -1.0)),
		"anchor_a": a.duplicate(), "anchor_b": b.duplicate(), "index": roads.size(), "grade": gmax,
		"bridges": [], "spec": spec}
	var cons = []
	if a.has("y"):
		cons.append([0.0, float(a.y), float(a.get("hold", 0.0))])
	if parent_a >= 0:
		cons.append([0.0, _road_y_at(roads[parent_a], road.parent_a_s), 0.0])
	if parent >= 0:
		cons.append([length, _road_y_at(roads[parent], road.parent_s), 0.0])
	for spn in _find_wet_spans(road):
		var y0 = height_at(pts[spn[0]].x, pts[spn[0]].y)
		var y1 = height_at(pts[spn[1]].x, pts[spn[1]].y)
		var deck = maxf(maxf(y0, y1) + 0.15, WATER_Y + WATER_CLEAR)
		var s0 = s[spn[0]]
		var s1 = s[spn[1]]
		cons.append([(s0 + s1) * 0.5, deck, (s1 - s0) * 0.5])
		var bd = {"road": road.index, "i0": spn[0], "i1": spn[1], "s0": s0, "s1": s1, "deck": deck, "kind": "paved",
			"width": w[0], "a3": Vector3(pts[spn[0]].x, deck, pts[spn[0]].y), "b3": Vector3(pts[spn[1]].x, deck, pts[spn[1]].y)}
		road.bridges.append(bridges.size())
		bridges.append(bd)
	var y = _profile(s, t, cons, gmax * PROFILE_MARGIN)
	# Town streets hug the ground: never in a cut (the terrain would show
	# through the asphalt), a few centimetres of fill at most where the
	# grade limit or a junction lifts them.
	for i in n:
		var held = false
		for c in cons:
			if absf(s[i] - c[0]) <= c[2] + 0.01:
				held = true
		if not held:
			y[i] = maxf(y[i], t[i])
	road["y"] = y
	road["cons"] = cons
	roads.append(road)
	_mark_onroad(road)
	if parent >= 0:
		junctions.append({"road": road.index, "parent": parent, "p": pts[n - 1], "parent_s": road.parent_s,
			"dir": (pts[maxi(0, n - 8)] - pts[n - 1]).normalized()})
	if parent_a >= 0:
		junctions.append({"road": road.index, "parent": parent_a, "p": pts[0], "parent_s": road.parent_a_s,
			"dir": (pts[mini(n - 1, 7)] - pts[0]).normalized(), "start": true})
	_log("town %s: %.0f m, %d pts" % [sp.id, length, n])


func _nearest_free(n: int) -> int:
	var ci = n % NX
	var ck = n / NX
	for r in range(1, 6):
		for dk in range(-r, r + 1):
			for di in range(-r, r + 1):
				var i = ci + di
				var k = ck + dk
				if i >= 0 and k >= 0 and i < NX and k < NZ and block[k * NX + i] != 2:
					return k * NX + i
	return -1


func _nodes_to_pts(path: PackedInt32Array) -> PackedVector2Array:
	var out = PackedVector2Array()
	for n in path:
		out.append(node_xz(n))
	return out


## Closest point on a committed road's centreline: {"p", "s", "i"}.
func _project(road: Dictionary, q: Vector2) -> Dictionary:
	var pts: PackedVector2Array = road.pts
	var best = INF
	var bi = 0
	for i in pts.size():
		var d = pts[i].distance_squared_to(q)
		if d < best:
			best = d
			bi = i
	return {"p": pts[bi], "s": road.s[bi], "i": bi}


# =====================================================================================
# Commit: smooth, resample, profile, creek bridges
# =====================================================================================

func _commit(id: String, name: String, kind: String, raw: PackedVector2Array, a: Dictionary, b: Dictionary, dest: String, parent: int, spec := {}) -> void:
	var gmax = PAVED_GRADE if kind == "paved" else GRAVEL_GRADE
	gmax = float(spec.get("grade", gmax))
	var base_w = PAVED_W if kind == "paved" else GRAVEL_W
	# Fixed (unsmoothed) lengths at each end: the anchor approach.
	# Only the first stretch of an approach stays dead straight; the rest
	# blends into the routed curve.
	var fix_a = minf(a.end.distance_to(a.approach), FIXED_RUN) if a.has("approach") else 0.0
	var fix_b = minf(b.end.distance_to(b.approach), FIXED_RUN) if b.has("approach") else 0.0
	var pts = _resample(raw, 4.0)
	pts = _smooth(pts, fix_a, fix_b, gmax, 40, base_w * 0.5 + 0.8)
	pts = _resample(pts, STEP)
	var n = pts.size()
	var s = PackedFloat32Array()
	s.resize(n)
	var acc = 0.0
	for i in n:
		if i > 0:
			acc += pts[i].distance_to(pts[i - 1])
		s[i] = acc
	var length = acc
	var t = PackedFloat32Array()
	t.resize(n)
	for i in n:
		t[i] = height_at(pts[i].x, pts[i].y)
	# Width: tapers to the anchor widths over 20 m.
	var w = PackedFloat32Array()
	w.resize(n)
	var lines = PackedByteArray()
	lines.resize(n)
	for i in n:
		var ww = base_w
		var ln = 1 if kind == "paved" else 0
		if a.has("w0"):
			var f = clampf((s[i] - 3.0) / TAPER, 0.0, 1.0)
			ww = lerpf(a.w0, ww, smoothstep(0.0, 1.0, f))
			if a.get("kind", "") == "bridge" and s[i] < TAPER + 3.0:
				ln = 0
		if b.has("w0"):
			var f = clampf((length - s[i] - 3.0) / TAPER, 0.0, 1.0)
			ww = lerpf(b.w0, ww, smoothstep(0.0, 1.0, f))
			if b.get("kind", "") == "bridge" and length - s[i] < TAPER + 3.0:
				ln = 0
		w[i] = ww
		lines[i] = ln
	var road = {"id": id, "name": name, "kind": kind, "pts": pts, "s": s, "t": t, "w": w, "lines": lines,
		"length": length, "parent": parent, "parent_s": float(b.get("parent_s", -1.0)), "dest": dest,
		"anchor_a": a.duplicate(), "anchor_b": b.duplicate(), "index": roads.size(), "grade": gmax,
		"bridges": [], "spec": spec}
	# Vertical constraints: anchors, junctions, creek bridges.
	var cons = []
	if a.has("y"):
		cons.append([0.0, float(a.y), 0.0])
	if b.has("y"):
		cons.append([length, float(b.y), 0.0])
	if parent >= 0:
		var pr = roads[parent]
		cons.append([length, _road_y_at(pr, road.parent_s), 0.0])
	for sp in _find_wet_spans(road):
		var y0 = height_at(pts[sp[0]].x, pts[sp[0]].y)
		var y1 = height_at(pts[sp[1]].x, pts[sp[1]].y)
		var deck = maxf(maxf(y0, y1) + 0.15, WATER_Y + WATER_CLEAR)
		var s0 = s[sp[0]]
		var s1 = s[sp[1]]
		cons.append([(s0 + s1) * 0.5, deck, (s1 - s0) * 0.5])
		var bd = {"road": road.index, "i0": sp[0], "i1": sp[1], "s0": s0, "s1": s1, "deck": deck, "kind": kind,
			"width": w[(sp[0] + sp[1]) / 2], "a3": Vector3(pts[sp[0]].x, deck, pts[sp[0]].y),
			"b3": Vector3(pts[sp[1]].x, deck, pts[sp[1]].y)}
		road.bridges.append(bridges.size())
		bridges.append(bd)
	road["y"] = _profile(s, t, cons, gmax * PROFILE_MARGIN)
	road["cons"] = cons
	roads.append(road)
	_mark_onroad(road)
	if parent >= 0:
		junctions.append({"road": road.index, "parent": parent, "p": pts[n - 1], "parent_s": road.parent_s,
			"dir": (pts[maxi(0, n - 8)] - pts[n - 1]).normalized()})
	_log("road %s (%s): %.0f m, %d pts" % [id, kind, length, n])


func _road_y_at(road: Dictionary, s_at: float) -> float:
	var s: PackedFloat32Array = road.s
	var i = clampi(s.bsearch(s_at), 1, s.size() - 1)
	var f = clampf((s_at - s[i - 1]) / maxf(s[i] - s[i - 1], 0.001), 0.0, 1.0)
	return lerpf(road.y[i - 1], road.y[i], f)


## Grade-limited profile: the terrain, clamped into the cone each
## constraint allows (y_c +- g * distance beyond its hold length).
func _profile(s: PackedFloat32Array, t: PackedFloat32Array, cons: Array, g: float) -> PackedFloat32Array:
	var n = s.size()
	var y = PackedFloat32Array()
	y.resize(n)
	# Light smoothing of the terrain first (6 m window) so tiny bumps don't
	# show as grade spikes.
	for i in n:
		var acc = 0.0
		var wsum = 0.0
		for d in range(-3, 4):
			var j = clampi(i + d, 0, n - 1)
			var wt = 4.0 - absf(d)
			acc += t[j] * wt
			wsum += wt
		y[i] = acc / wsum
	for i in n:
		var lo = -INF
		var hi = INF
		for c in cons:
			var d = maxf(0.0, absf(s[i] - c[0]) - c[2])
			lo = maxf(lo, c[1] - g * d)
			hi = minf(hi, c[1] + g * d)
		var v = y[i]
		if lo > hi:
			v = (lo + hi) * 0.5
		else:
			v = clampf(v, lo, hi)
		y[i] = maxf(v, WATER_Y + 0.6)
	# Grade limit along the profile (forward and backward passes); where the
	# terrain is steeper the road goes onto fill (embankment) or into a
	# shallow cut. Constraints are restored afterwards.
	var gl = g / PROFILE_MARGIN * 0.97
	for it in 2:
		for i in range(1, n):
			var ds = s[i] - s[i - 1]
			y[i] = clampf(y[i], y[i - 1] - gl * ds, y[i - 1] + gl * ds)
		for i in range(n - 2, -1, -1):
			var ds = s[i + 1] - s[i]
			y[i] = clampf(y[i], y[i + 1] - gl * ds, y[i + 1] + gl * ds)
	for c in cons:
		for i in n:
			if absf(s[i] - c[0]) <= c[2] + 0.01:
				y[i] = c[1]
	return y


## Index ranges [i0, i1] where the road (centre or edges) is over water,
## padded by 3 m each side.
func _find_wet_spans(road: Dictionary) -> Array:
	var pts: PackedVector2Array = road.pts
	var n = pts.size()
	var wet = PackedByteArray()
	wet.resize(n)
	for i in n:
		var tg = (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var nm = Vector2(-tg.y, tg.x)
		var hw = road.w[i] * 0.5 + 1.0
		for o in [-hw, 0.0, hw]:
			var p = pts[i] + nm * o
			if height_at(p.x, p.y) < WET_Y:
				wet[i] = 1
	var spans = []
	var i = 0
	while i < n:
		if wet[i]:
			var j = i
			while j + 1 < n and wet[j + 1]:
				j += 1
			spans.append([maxi(0, i - 2), mini(n - 1, j + 2)])
			i = j + 1
		else:
			i += 1
	# Merge spans that nearly touch.
	var out = []
	for sp in spans:
		if not out.is_empty() and sp[0] - out[-1][1] < 4:
			out[-1][1] = sp[1]
		else:
			out.append(sp)
	return out


func _mark_onroad(road: Dictionary) -> void:
	var pts: PackedVector2Array = road.pts
	var idx = road.index + 1
	var a: Dictionary = road.anchor_a
	var b: Dictionary = road.anchor_b
	for i in pts.size():
		# Spurs must not join on top of an anchor approach or a bridge.
		var s = road.s[i]
		if a.has("approach") and s < a.end.distance_to(a.approach) + 6.0:
			continue
		if b.has("approach") and road.length - s < b.end.distance_to(b.approach) + 6.0:
			continue
		var nd = node_of(pts[i].x, pts[i].y)
		if block[nd] == 2:
			continue
		onroad[nd] = idx
	# Discourage new roads from running alongside this one.
	for i in range(0, pts.size(), 3):
		var c = node_of(pts[i].x, pts[i].y)
		var ci = c % NX
		var ck = c / NX
		for dk in range(-2, 3):
			for di in range(-2, 3):
				var ii = ci + di
				var kk = ck + dk
				if ii < 0 or kk < 0 or ii >= NX or kk >= NZ:
					continue
				var m = kk * NX + ii
				if onroad[m] == 0:
					cost[m] = maxf(cost[m], 2.2)


func _resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out = PackedVector2Array()
	if pts.size() < 2:
		return pts
	out.append(pts[0])
	var carry = 0.0
	for i in range(1, pts.size()):
		var a = pts[i - 1]
		var b = pts[i]
		var seg = a.distance_to(b)
		if seg < 0.0001:
			continue
		var t = step - carry
		while t <= seg:
			out.append(a.lerp(b, t / seg))
			t += step
		carry = seg - (t - step)
	if out[out.size() - 1].distance_to(pts[pts.size() - 1]) > step * 0.3:
		out.append(pts[pts.size() - 1])
	else:
		out[out.size() - 1] = pts[pts.size() - 1]
	return out


## Laplacian smoothing with fixed end runs; a move is rejected if it brings
## the road onto an obstacle (exact shapes, half width `need`), out over water
## it wasn't over before, or makes the local grade worse than allowed.
func _smooth(pts: PackedVector2Array, fix_a: float, fix_b: float, gmax: float, iters: int, need: float) -> PackedVector2Array:
	var n = pts.size()
	if n < 3:
		return pts
	var s = PackedFloat32Array()
	s.resize(n)
	for i in range(1, n):
		s[i] = s[i - 1] + pts[i].distance_to(pts[i - 1])
	var total = s[n - 1]
	var free = PackedByteArray()
	free.resize(n)
	for i in range(1, n - 1):
		free[i] = 1 if (s[i] > fix_a + 0.5 and total - s[i] > fix_b + 0.5) else 0
	var h = PackedFloat32Array()
	h.resize(n)
	var wet = PackedByteArray()
	wet.resize(n)
	for i in n:
		h[i] = height_at(pts[i].x, pts[i].y)
		wet[i] = 1 if _wet_across(pts, i, pts[i], need) else 0
	var lim = gmax * 0.98
	for it in iters:
		for i in range(1, n - 1):
			if not free[i]:
				continue
			var q = pts[i].lerp((pts[i - 1] + pts[i + 1]) * 0.5, 0.5)
			if q.distance_squared_to(pts[i]) < 0.0004:
				continue
			if obstacle_at(q, need):
				continue
			var hq = height_at(q.x, q.y)
			var g_old = maxf(absf(h[i] - h[i - 1]) / maxf(pts[i].distance_to(pts[i - 1]), 0.5),
				absf(h[i + 1] - h[i]) / maxf(pts[i].distance_to(pts[i + 1]), 0.5))
			var g_new = maxf(absf(hq - h[i - 1]) / maxf(q.distance_to(pts[i - 1]), 0.5),
				absf(h[i + 1] - hq) / maxf(q.distance_to(pts[i + 1]), 0.5))
			if g_new > lim and g_new > g_old:
				continue
			if not wet[i] and _wet_across(pts, i, q, need):
				continue
			pts[i] = q
			h[i] = hq
	return pts


func _wet_across(pts: PackedVector2Array, i: int, q: Vector2, need: float) -> bool:
	var n = pts.size()
	var tg = (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
	var nm = Vector2(-tg.y, tg.x) * (need + 1.5)
	return height_at(q.x, q.y) < WET_Y + 0.3 or height_at(q.x + nm.x, q.y + nm.y) < WET_Y + 0.3 \
		or height_at(q.x - nm.x, q.y - nm.y) < WET_Y + 0.3
