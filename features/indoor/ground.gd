extends RefCounted
## Shared ground-height helpers for everything that stands on the terrain
## (indoor buildings, mission NPCs / pines / gates, relay towers).
##
## Two sources, because they disagree by up to ~1 m:
##  - gen_height(): the terrain generator (VoxelGeneratorGraph SDF raycast).
##    Works anywhere, any time, but it is the *ideal* surface: the Transvoxel
##    mesh/collision at LOD > 0 can sit noticeably above or below it, and the
##    voxel data may have been edited since (craters, flattening).
##  - ray_terrain(): a physics ray against the terrain collision only (every
##    other body is skipped). This is the surface you actually see up close,
##    but collision only exists near the drone (LOD 0/1, ~100-150 m).
## So: place from the generator when far, re-snap with ray_terrain when near.

const NEAR_RANGE := 140.0  # terrain collision is reliable inside this
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
## Default keep-out from the river water for anything placed with
## flattest_spot() (relay towers and props). Buildings pass their own.
const WATER_MARGIN := TerrainQuery.PROP_MARGIN


static func terrain_of(world: Node) -> Node3D:
	return world.get_node_or_null("VoxelLodTerrain") if world else null


static func has_generator(world: Node) -> bool:
	var t = terrain_of(world)
	return t != null and t.get("generator") != null and t.generator.has_method("raycast_sdf_approx")


## Generator surface height at (x, z), searching down from `top`. NAN if
## there is none (or only the underground below `bottom`) or no generator.
## `hint`: an expected height; when given only +-hint_span around it is
## searched (much cheaper), falling back to the full column.
static func gen_height(world: Node, x: float, z: float, top := 260.0, bottom := -99.0, hint := NAN, hint_span := 25.0) -> float:
	var t = terrain_of(world)
	if t == null or t.get("generator") == null or not t.generator.has_method("raycast_sdf_approx"):
		return NAN
	var gen = t.generator
	if not is_nan(hint):
		var y = _gen_ray(t, gen, x, z, hint + hint_span, hint - hint_span, 0.5)
		if not is_nan(y) and y < hint + hint_span - 0.6:
			return _refine(t, gen, x, z, y, bottom)
	var coarse = _gen_ray(t, gen, x, z, top, bottom - 1.0, 1.0)
	if is_nan(coarse):
		return NAN
	return _refine(t, gen, x, z, coarse, bottom)


static func _refine(t, gen, x: float, z: float, coarse: float, bottom: float) -> float:
	var fine = _gen_ray(t, gen, x, z, coarse + 1.5, coarse - 1.5, 0.05)
	var y = coarse if is_nan(fine) else fine
	return NAN if y < bottom else y


static func _gen_ray(t: Node3D, gen, x: float, z: float, top: float, bottom: float, stride: float) -> float:
	var xf: Transform3D = t.global_transform if t.is_inside_tree() else t.transform
	var inv = xf.affine_inverse()
	var from = inv * Vector3(x, top, z)
	var to = inv * Vector3(x, bottom, z)
	var d = gen.raycast_sdf_approx(from, to, stride)
	if d < 0.0:
		return NAN
	return (xf * (from + (to - from).normalized() * d)).y


## Physics ray straight down against terrain collision only. NAN if nothing
## (collision not loaded there yet, or a hole down past `bottom`).
static func ray_terrain(space: PhysicsDirectSpaceState3D, x: float, z: float, top: float, bottom: float) -> float:
	var ex: Array[RID] = []
	var from = Vector3(x, top, z)
	var to = Vector3(x, bottom, z)
	for i in 24:
		var q = PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = ex
		q.collide_with_areas = false
		var hit = space.intersect_ray(q)
		if hit.is_empty():
			return NAN
		if hit.collider is VoxelLodTerrain:
			return hit.position.y
		ex.append(hit.rid)
	return NAN


## Best available height: terrain collision if the point is near the drone
## and collision answers, else the generator. NAN if neither knows.
static func height(world: Node, space: PhysicsDirectSpaceState3D, x: float, z: float, near: bool, hint := NAN) -> float:
	if near and space:
		var top = (hint + 60.0) if not is_nan(hint) else 260.0
		var bottom = (hint - 60.0) if not is_nan(hint) else -99.0
		var y = ray_terrain(space, x, z, top, bottom)
		if not is_nan(y):
			return y
	return gen_height(world, x, z, 260.0, -99.0, hint)


## Samples heights over a rectangle (half-extents `half`, rotated by `yaw`)
## centred on xz: an n x n grid. Returns {} if any sample has no ground,
## else {"min", "max", "median", "heights"}.
static func footprint_heights(world: Node, space, xz: Vector2, half: Vector2, yaw: float, n: int, near: bool, hint := NAN) -> Dictionary:
	var basis = Basis(Vector3.UP, yaw)
	var hs: Array = []
	for i in n:
		for j in n:
			var l = Vector3((i / float(n - 1) * 2.0 - 1.0) * half.x, 0, (j / float(n - 1) * 2.0 - 1.0) * half.y)
			var p = basis * l
			var y = height(world, space, xz.x + p.x, xz.y + p.z, near, hint)
			if is_nan(y):
				return {}
			hs.append(y)
			if is_nan(hint):
				hint = y
	var sorted = hs.duplicate()
	sorted.sort()
	return {"min": sorted[0], "max": sorted[-1], "median": sorted[sorted.size() / 2], "heights": hs}


## Flattest dry spot for a footprint within `radius` of `xz` (rings of 8).
## Score = height range + distance * dist_weight, plus a heavy penalty for
## every metre the footprint comes closer than `water_margin` to the river
## water (features/terrain/terrain_query.gd), and for any footprint sample
## down in a channel (generator height below TerrainQuery.DRY_MIN_Y, which
## also works if the surface function can't be read). So a dry spot always
## wins; only if there is none at all is the driest one returned. Stops early
## once a dry spot is flatter than `good_enough`. `reject` (optional
## Callable(xz) -> bool) skips candidates, e.g. ones overlapping another
## building. Returns {} if no solid ground anywhere.
static func flattest_spot(world: Node, space, xz: Vector2, half: Vector2, yaw: float, radius: float, near := false,
		good_enough := 0.6, dist_weight := 0.03, water_margin := WATER_MARGIN, reject = null) -> Dictionary:
	var best = {}
	var best_score = INF
	var hint = NAN
	var rings = [0.0]
	var r = radius / 4.0
	while r <= radius + 0.01:
		rings.append(r)
		r += radius / 4.0
	for rr in rings:
		var count = 1 if rr == 0.0 else 8
		for k in count:
			var a = k * TAU / 8.0 + (rr / radius) * 0.4
			var c = xz + Vector2(cos(a), sin(a)) * rr
			if reject is Callable and reject.call(c):
				continue
			var f = footprint_heights(world, space, c, half, yaw, 4, near, hint)
			if f.is_empty():
				continue
			hint = f.median
			var score = (f.max - f.min) + rr * dist_weight + water_penalty(c, half, yaw, f.min, water_margin)
			if score < best_score:
				best_score = score
				best = f
				best["xz"] = c
		if best_score < good_enough:
			break
	return best


## 0 for a footprint at least `margin` from the water, else 10 per metre
## short (plus 100 if any of it is down in a channel).
static func water_penalty(c: Vector2, half: Vector2, yaw: float, ground_min: float, margin: float) -> float:
	var p = 0.0
	if ground_min < TerrainQuery.DRY_MIN_Y:
		p += 100.0
	if margin > 0.0:
		var wd = TerrainQuery.rect_water_distance(c, half, yaw, 3)
		if wd < margin:
			p += (margin - wd) * 10.0
	return p


## Removes generated vegetation (grass, trees...) from a rotated rectangle
## by covering it with spheres. VoxelInstancer only offers spheres.
static func clear_instances_rect(world: Node, center: Vector3, half: Vector2, yaw: float, sphere_r := 3.0, yard := 3.5):
	# The instancer can only remove everything in a sphere (trees AND grass),
	# so clear a small yard around the footprint too: far enough out that a
	# broad oak crown can't grow through the roof, and it reads as trodden
	# farmyard ground.
	half += Vector2(yard, yard)
	var insts = []
	for path in ["VoxelLodTerrain/VoxelInstancer", "VoxelLodTerrain2/VoxelInstancer"]:
		var inst = world.get_node_or_null(path)
		if inst != null and inst.has_method("remove_instances_in_sphere"):
			insts.append(inst)
	if insts.is_empty():
		return
	var basis = Basis(Vector3.UP, yaw)
	# Spheres on a grid; spacing so the squares inscribed in them tile the rect.
	var step = sphere_r * 1.38
	var nx = maxi(1, int(ceil(half.x * 2.0 / step)))
	var nz = maxi(1, int(ceil(half.y * 2.0 / step)))
	for i in nx:
		for j in nz:
			var l = Vector3(-half.x + (i + 0.5) * half.x * 2.0 / nx, 0, -half.y + (j + 0.5) * half.y * 2.0 / nz)
			var p = center + basis * l
			for inst in insts:
				inst.remove_instances_in_sphere(p, sphere_r)


## Rewrites the terrain SDF around a building so the ground is flat at
## `floor_y - sink` over the rectangle (local x in +-half.x, local z from
## -half.y to half.y + front_extra), blending smoothly back to the original
## surface over `margin` metres outside it. One copy + one paste, so it
## costs a few tens of milliseconds. Returns false if the area is not
## loaded/editable yet (try again later).
static func flatten(world: Node, center: Vector3, half: Vector2, yaw: float, margin: float,
		front_extra := 0.0, sink := 0.05, reach := 14) -> bool:
	var vt = world.get("dirt_vt")
	var terrain = terrain_of(world)
	if vt == null or terrain == null:
		return false
	var basis = Basis(Vector3.UP, yaw)
	var inv = basis.inverse()
	var floor_y = center.y - sink
	var ext = Vector2(half.x, half.y + front_extra * 0.5) + Vector2(margin, margin)
	var mid = center + basis * Vector3(0, 0, front_extra * 0.5)
	var r = ext.length() + 1.0
	var lc = terrain.to_local(mid)
	var origin = Vector3i(floori(lc.x - r), floori(lc.y) - reach, floori(lc.z - r))
	var size = Vector3i(ceili(r * 2.0) + 1, reach * 2 + 1, ceili(r * 2.0) + 1)
	var box = AABB(Vector3(origin), Vector3(size))
	if not vt.is_area_editable(box):
		return false
	var buf = VoxelBuffer.new()
	buf.create(size.x, size.y, size.z)
	var ch = VoxelBuffer.CHANNEL_SDF
	vt.copy(origin, buf, 1 << ch)
	var z_lo = -half.y
	var z_hi = half.y + front_extra
	for ix in size.x:
		for iz in size.z:
			var wp = terrain.to_global(Vector3(origin.x + ix, 0, origin.z + iz))
			var l = inv * Vector3(wp.x - center.x, 0, wp.z - center.z)
			var dx = maxf(absf(l.x) - half.x, 0.0)
			var dz = maxf(l.z - z_hi, z_lo - l.z)
			dz = maxf(dz, 0.0)
			var d_out = Vector2(dx, dz).length()
			if d_out >= margin:
				continue
			# Original surface in this column: first solid voxel from the top.
			var h0 = NAN
			var prev = buf.get_voxel_f(ix, size.y - 1, iz, ch)
			if prev <= 0.0:
				h0 = float(origin.y + size.y - 1)  # solid all the way up: clamp
			else:
				for iy in range(size.y - 2, -1, -1):
					var v = buf.get_voxel_f(ix, iy, iz, ch)
					if v <= 0.0:
						h0 = origin.y + iy + v / (v - prev)  # zero crossing
						break
					prev = v
			if is_nan(h0):
				h0 = float(origin.y)  # air all the way down (a hole): leave a floor
			var target = floor_y
			if d_out > 0.0:
				target = lerpf(floor_y, h0, smoothstep(0.0, margin, d_out))
			var lo = minf(target, h0) - 4.0
			var hi = maxf(target, h0) + 4.0
			for iy in size.y:
				var y = float(origin.y + iy)
				if y < lo or y > hi:
					continue
				buf.set_voxel_f(clampf(y - target, -4.0, 4.0), ix, iy, iz, ch)
	vt.paste(origin, buf, 1 << ch)
	return true
