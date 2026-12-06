extends RefCounted
## Spatial index over the road centrelines (32 m cells): distance from any
## point to the nearest road, its edge, or a footprint list. Read-only once
## built, so it is safe to query from worker threads.

const CELL := 32.0

var roads: Array = []           # [{"pts": PackedVector2Array, "w": PackedFloat32Array, "y": ..., "id", "kind"}]
var cells := {}                 # Vector2i -> PackedInt32Array of (road << 16 | segment)


func build(plan_roads: Array) -> void:
	roads = plan_roads
	cells.clear()
	for ri in roads.size():
		var pts: PackedVector2Array = roads[ri].pts
		for i in pts.size() - 1:
			var a = pts[i]
			var b = pts[i + 1]
			var lo = Vector2i(floori(minf(a.x, b.x) / CELL), floori(minf(a.y, b.y) / CELL))
			var hi = Vector2i(floori(maxf(a.x, b.x) / CELL), floori(maxf(a.y, b.y) / CELL))
			for kz in range(lo.y, hi.y + 1):
				for kx in range(lo.x, hi.x + 1):
					var key = Vector2i(kx, kz)
					if not cells.has(key):
						cells[key] = PackedInt32Array()
					cells[key].append((ri << 16) | i)


## Nearest centreline: {"d": distance to the centre, "edge": distance to the
## travelled way's edge (0 on the road), "road": index, "i": segment, "t",
## "p": closest point, "y": road surface height there}. d = INF if no road
## within `radius`.
func nearest(q: Vector2, radius := 64.0, exclude := -1) -> Dictionary:
	var best = {"d": INF, "edge": INF, "road": -1, "i": -1, "t": 0.0, "p": q, "y": NAN}
	var r = int(ceil(radius / CELL))
	var c = Vector2i(floori(q.x / CELL), floori(q.y / CELL))
	var bd2 = radius * radius
	for kz in range(c.y - r, c.y + r + 1):
		for kx in range(c.x - r, c.x + r + 1):
			var list = cells.get(Vector2i(kx, kz))
			if list == null:
				continue
			for e in list:
				var ri = e >> 16
				if ri == exclude:
					continue
				var i = e & 0xffff
				var pts: PackedVector2Array = roads[ri].pts
				var a = pts[i]
				var ab = pts[i + 1] - a
				var l2 = ab.length_squared()
				var t = 0.0 if l2 < 1e-6 else clampf((q - a).dot(ab) / l2, 0.0, 1.0)
				var p = a + ab * t
				var d2 = q.distance_squared_to(p)
				if d2 < bd2:
					bd2 = d2
					best.road = ri
					best.i = i
					best.t = t
					best.p = p
	if best.road >= 0:
		var rd = roads[best.road]
		best.d = sqrt(bd2)
		var hw = lerpf(rd.w[best.i], rd.w[best.i + 1], best.t) * 0.5
		best.edge = maxf(best.d - hw, 0.0)
		best.y = lerpf(rd.y[best.i], rd.y[best.i + 1], best.t)
	return best


func distance(q: Vector2, radius := 64.0) -> float:
	return nearest(q, radius).edge


func distance_excluding(q: Vector2, exclude: int, radius := 32.0) -> float:
	return nearest(q, radius, exclude).edge


## Rectangles along the roads in TerrainQuery.building_footprints() format
## (one per ~seg_len of road), for placers that already test footprints.
func footprints(seg_len := 16.0, clearance := 0.5) -> Array:
	var out = []
	for ri in roads.size():
		var r = roads[ri]
		var pts: PackedVector2Array = r.pts
		var n = pts.size()
		var step = maxi(1, int(seg_len / 2.0))
		var i = 0
		while i < n - 1:
			var j = mini(i + step, n - 1)
			var a = pts[i]
			var b = pts[j]
			var d = b - a
			var len = d.length()
			if len > 0.01:
				var hw = maxf(r.w[i], r.w[j]) * 0.5 + 0.7 + clearance
				out.append({"id": "road_%s_%d" % [r.id, i], "xz": (a + b) * 0.5, "half": Vector2(len * 0.5, hw),
					"yaw": atan2(-d.y, d.x), "top": maxf(r.y[i], r.y[j]) + 0.5})
			i = j
	return out
