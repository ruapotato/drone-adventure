extends RefCounted
## Builds one hoop trail for a grid cell, straight from the terrain generator
## (VoxelGeneratorGraph.raycast_sdf_approx, like features/cabins; generate_single
## hangs in this build). Runs on the hoops worker thread: touches only the
## generator and its arguments. Deterministic: same cell -> same trail.

const R = preload("res://features/hoops/hoop_rules.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const SEG_SAMPLE_STEP := 3.0   # m between terrain samples along a segment
const SEG_CLEARANCE := 1.6     # straight line between hoops stays this far above ground
const RING_CLEARANCE := 0.9    # bottom of a hoop stays this far above the ground around it
const CANDIDATE_TRIES := 9

static func hash3(a: int, b: int, c: int) -> int:
	var h = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return h & 0x7fffffff

## Hoop ring bottom / straight path never lower than this over the river.
static func water_need(radius: float) -> float:
	return TQ.WATER_Y + TQ.HOOP_WATER_CLEAR + radius

static func avoided(p: Vector2, spawn_xz: Vector2, cabins: Array) -> bool:
	if p.distance_to(spawn_xz) < R.SPAWN_CLEAR:
		return true
	for a in R.AVOID:
		if p.distance_to(Vector2(a.x, a.y)) < a.z:
			return true
	for c in cabins:
		if p.distance_to(Vector2(c.x, c.z)) < R.CABIN_CLEAR:
			return true
	return false

## Ground height at (x, z) by generator ray, or NAN. hint: a nearby known
## ground height, to cast a short ray instead of one from the sky.
static func ground(gen, to_gen: Transform3D, x: float, z: float, hint := NAN) -> float:
	if not is_nan(hint):
		var top = hint + 45.0
		var from = to_gen * Vector3(x, top, z)
		var to = to_gen * Vector3(x, hint - 45.0, z)
		var d = gen.raycast_sdf_approx(from, to, 0.5)
		if d > 0.05:  # started in air and hit something
			return top - d
	var from2 = to_gen * Vector3(x, R.SKY_Y, z)
	var to2 = to_gen * Vector3(x, R.HOLE_Y - 10.0, z)
	var d2 = gen.raycast_sdf_approx(from2, to2, 1.0)
	if d2 < 0.0:
		return NAN
	var y = R.SKY_Y - d2
	# Refine the coarse hit.
	var from3 = to_gen * Vector3(x, y + 1.5, z)
	var to3 = to_gen * Vector3(x, y - 1.5, z)
	var d3 = gen.raycast_sdf_approx(from3, to3, 0.1)
	if d3 > 0.0:
		y = y + 1.5 - d3
	return y

## Returns {} (no trail in this cell) or
## {"id", "cell", "name", "d", "points": Array[Vector3], "radius", "rays"}.
## buildings: TerrainQuery.building_footprints() (features/indoor + cabins);
## no hoop and no straight line between hoops may pass through one.
static func generate(cell: Vector2i, gen, to_gen: Transform3D, spawn_xz: Vector2, cabins: Array, buildings: Array = []) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	var h = hash3(R.SEED, cell.x, cell.y)
	rng.seed = h
	if rng.randf() > R.KEEP_CHANCE:
		return {}
	var rays = [0]
	var gfn = func(x: float, z: float, hint := NAN) -> float:
		rays[0] += 1
		return ground(gen, to_gen, x, z, hint)
	for attempt in 5:
		var start = Vector2(cell.x * R.CELL + rng.randf_range(R.CELL_MARGIN, R.CELL - R.CELL_MARGIN),
				cell.y * R.CELL + rng.randf_range(R.CELL_MARGIN, R.CELL - R.CELL_MARGIN))
		if avoided(start, spawn_xz, cabins):
			continue
		# The start hoop's light pillar stands on the ground: keep it dry.
		if TQ.near_water(start.x, start.y, TQ.PROP_MARGIN):
			continue
		var g0 = gfn.call(start.x, start.y)
		if is_nan(g0) or g0 < R.HOLE_Y:
			continue
		var d = R.difficulty(start.distance_to(spawn_xz))
		var radius = snappedf(R.hoop_radius(d), 0.05)
		var count = R.hoop_count(d, rng.randf())
		var heading = rng.randf() * TAU
		var y0 = maxf(g0 + rng.randf_range(2.5, 4.5), ring_floor(gfn, start, radius, g0))
		y0 = minf(y0, g0 + R.MAX_AGL)
		if TQ.point_in_building(Vector3(start.x, y0, start.y), buildings, radius + 1.0):
			continue
		var pts = [Vector3(start.x, y0, start.y)]
		var grounds = [g0]
		var weave = 1.0 if rng.randf() < 0.5 else -1.0
		while pts.size() < count:
			var placed = false
			for k in CANDIDATE_TRIES:
				var prev = pts[-1]
				# Weave: alternate turn direction most of the time.
				if rng.randf() < 0.72:
					weave = -weave
				var spread = 1.0 if k < 5 else 1.6  # widen the search when stuck
				var turn = weave * rng.randf_range(0.25, 1.0) * R.max_turn(d) * spread
				if pts.size() == 1:
					turn = 0.0 if k == 0 else rng.randf_range(-PI, PI)
				var hd = heading + turn
				var step = rng.randf_range(R.spacing_min(d), R.spacing_max(d))
				var dir = Vector2(cos(hd), sin(hd))
				var xz = Vector2(prev.x, prev.z) + dir * step
				if avoided(xz, spawn_xz, cabins):
					continue
				var too_close = false
				for j in pts.size() - 1:
					if Vector2(pts[j].x, pts[j].z).distance_to(xz) < step * 0.7:
						too_close = true
						break
				if too_close:
					continue
				var g = gfn.call(xz.x, xz.y, grounds[-1])
				if is_nan(g) or g < R.HOLE_Y:
					continue
				# Style: skim low (dive into the valley), normal, or high.
				var roll = rng.randf()
				var style = 1
				if roll < R.low_chance(d):
					style = 0
				elif roll > 1.0 - R.high_chance(d):
					style = 2
				var agl = R.agl_range(d, style)
				var y = g + rng.randf_range(agl.x, agl.y)
				y = maxf(y, ring_floor(gfn, xz, radius, g))
				# Over the river the whole ring stays HOOP_WATER_CLEAR above the water.
				if TQ.water_clearance(Vector3(xz.x, y, xz.y), radius + 0.5) < INF:
					y = maxf(y, water_need(radius))
				# The straight line from the last hoop must clear the ground
				# (this is what puts hoops over ridges).
				var ok = true
				var n = int(step / SEG_SAMPLE_STEP)
				var gprev = grounds[-1]
				for s in range(1, n):
					var t = float(s) / n
					var sp = Vector2(prev.x, prev.z).lerp(xz, t)
					var gs = gfn.call(sp.x, sp.y, lerpf(gprev, g, t))
					if is_nan(gs) or gs < R.HOLE_Y:
						ok = false
						break
					var need = gs + SEG_CLEARANCE + radius * 0.3
					if TQ.water_distance(sp.x, sp.y) <= 0.0:
						need = maxf(need, water_need(radius))
					if prev.y + (y - prev.y) * t < need:
						y = maxf(y, prev.y + (need - prev.y) / t)
				if not ok:
					continue
				if y - g > R.MAX_AGL:
					continue  # ridge too high to clear sensibly
				var dy = y - prev.y
				if dy > R.max_climb_grade(d) * step:
					continue  # too steep a climb for an underpowered whoop
				if -dy > R.max_dive_grade(d) * step:
					y = prev.y - R.max_dive_grade(d) * step
					if y < g + radius + RING_CLEARANCE:
						continue
				var cand = Vector3(xz.x, y, xz.y)
				# Final checks on the hoop as placed: ring and path over the
				# water, and never through a building.
				if TQ.water_clearance(cand, radius) < TQ.HOOP_WATER_CLEAR - 0.01 \
						or TQ.segment_water_clearance(prev, cand, radius) < TQ.HOOP_WATER_CLEAR:
					continue
				if TQ.point_in_building(cand, buildings, radius + 1.0) \
						or TQ.segment_hits_building(prev, cand, buildings, radius):
					continue
				heading = hd
				pts.append(Vector3(xz.x, y, xz.y))
				grounds.append(g)
				placed = true
				break
			if not placed:
				break
		if pts.size() >= 5:
			return {
				"id": "%d_%d" % [cell.x, cell.y],
				"cell": cell,
				"name": R.trail_name(h >> 3),
				"d": d,
				"points": pts,
				"radius": radius,
				"rays": rays[0],
			}
	return {}

## Lowest centre height that keeps the hoop's ring clear of the ground
## around it (4 points just outside the ring).
static func ring_floor(gfn: Callable, xz: Vector2, radius: float, g: float) -> float:
	var hi = g
	for o in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var p = xz + o * (radius + 0.5)
		var gh = gfn.call(p.x, p.y, g)
		if not is_nan(gh):
			hi = maxf(hi, gh)
	return hi + radius + RING_CLEARANCE
