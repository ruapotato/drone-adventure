extends RefCounted
## Terrain sampling helpers shared by the POI site finders. Everything goes
## through features/terrain/terrain_query.gd (the surface function itself:
## ~10 us a sample, no streaming needed), so sites are deterministic and
## known before the terrain around them exists.

const TQ = preload("res://features/terrain/terrain_query.gd")
const WATER_Y := TQ.WATER_Y


static func h(x: float, z: float) -> float:
	var v = TQ.surface_height(x, z)
	return v if not is_nan(v) else -46.2


static func hv(p: Vector2) -> float:
	return h(p.x, p.y)


static func wet(x: float, z: float) -> bool:
	return h(x, z) < WATER_Y + 0.05


## yaw such that Basis(UP, yaw) maps local +x onto `dir` (x, z).
static func yaw_for_x(dir: Vector2) -> float:
	return atan2(-dir.y, dir.x)


## World xz of a local (x, z) offset from `o` with `yaw`.
static func to_world(o: Vector2, yaw: float, lx: float, lz: float) -> Vector2:
	var v = Basis(Vector3.UP, yaw) * Vector3(lx, 0, lz)
	return o + Vector2(v.x, v.z)


## Heights over a rotated rectangle (n x n): {min, max, median, mean}.
static func rect_stats(o: Vector2, yaw: float, half: Vector2, n := 5) -> Dictionary:
	var hs = []
	for i in n:
		for j in n:
			var p = to_world(o, yaw, (i / float(n - 1) * 2.0 - 1.0) * half.x, (j / float(n - 1) * 2.0 - 1.0) * half.y)
			hs.append(hv(p))
	hs.sort()
	var sum = 0.0
	for v in hs:
		sum += v
	return {"min": hs[0], "max": hs[-1], "median": hs[hs.size() / 2], "mean": sum / hs.size()}


## Nearest point on a river / creek channel to `xz` within `radius`
## (the wettest sample: smallest d_river among wet points). null if none.
static func nearest_channel(xz: Vector2, radius: float, step := 4.0):
	var best = null
	var best_score = INF
	var r = 0.0
	while r <= radius:
		var n = 1 if r == 0.0 else maxi(8, int(TAU * r / step))
		for k in n:
			var p = xz + Vector2.from_angle(k * TAU / n) * r
			if not wet(p.x, p.y):
				continue
			var d = TQ.sample("d_river", p.x, p.y)
			var score = d * 4.0 + r * 0.25
			if score < best_score:
				best_score = score
				best = p
		r += step
	return best


## Direction (unit xz) the channel runs at `c`: the lowest d_river around a
## circle of radius r. The sign is arbitrary.
static func channel_dir(c: Vector2, r := 14.0) -> Vector2:
	var best = Vector2.RIGHT
	var best_d = INF
	for k in 72:
		var a = k * TAU / 72.0
		var p = c + Vector2.from_angle(a) * r
		var d = TQ.sample("d_river", p.x, p.y)
		if d < best_d:
			best_d = d
			best = Vector2.from_angle(a)
	return best


## Distance along `dir` from `c` to the first dry sample (height above the
## water plane + margin).
static func walk_to_dry(c: Vector2, dir: Vector2, max_d := 60.0, above := 0.05, step := 0.5) -> float:
	var t = 0.0
	while t < max_d:
		var p = c + dir * t
		if hv(p) > WATER_Y + above:
			return t
		t += step
	return max_d


static func clear_of(xz: Vector2, r: float, keep_out: Array) -> bool:
	for k in keep_out:
		if xz.distance_to(Vector2(k.x, k.y)) < k.z + r:
			return false
	return true


## A flatten job for poi.gd (features/indoor/ground.gd flatten()).
static func flatten_job(center: Vector3, half: Vector2, yaw: float, margin := 6.0, sink := 0.05, reach := 14) -> Dictionary:
	return {"center": center, "half": half, "yaw": yaw, "margin": margin, "sink": sink, "reach": reach}


## A vegetation-clearing rectangle for poi.gd.
static func clear_rect(center: Vector3, half: Vector2, yaw: float, yard := 2.0) -> Dictionary:
	return {"center": center, "half": half, "yaw": yaw, "yard": yard}
