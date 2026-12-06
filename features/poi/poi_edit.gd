extends RefCounted
## Terrain edits for the POIs, split so the expensive part runs on a worker
## thread:
##   prepare(world, e)  main thread: is the area editable? copy the SDF
##                      region into a VoxelBuffer (one VoxelTool copy)
##   compute(job)       any thread: rewrite the buffer
##   apply(world, job)  main thread: paste it back (one VoxelTool paste)
##
## Two kinds of edit (dictionaries made by sites/site_util.gd):
##   flatten  the same rule as features/indoor/ground.gd flatten(): flat at
##            the floor over a rotated rectangle, blending back to the
##            natural surface over `margin` metres
##   cut      a railway cutting from a to b: only ever LOWERS the ground,
##            `half_w` wide at the bottom with `slope` side slopes, and a
##            square end so a tunnel portal can stand at its head

## Returns {} if the area isn't editable yet (try again later).
static func prepare(world: Node, e: Dictionary) -> Dictionary:
	var vt = world.get("dirt_vt")
	var terrain: Node3D = world.get_node_or_null("VoxelLodTerrain")
	if vt == null or terrain == null:
		return {}
	var box = _box(terrain, e)
	var origin: Vector3i = box[0]
	var size: Vector3i = box[1]
	if not vt.is_area_editable(AABB(Vector3(origin), Vector3(size))):
		return {}
	var buf = VoxelBuffer.new()
	buf.create(size.x, size.y, size.z)
	vt.copy(origin, buf, 1 << VoxelBuffer.CHANNEL_SDF)
	return {"e": e, "origin": origin, "size": size, "buf": buf, "xf": terrain.global_transform, "changed": false}


static func apply(world: Node, job: Dictionary) -> void:
	if not job.get("changed", false):
		return
	var vt = world.get("dirt_vt")
	if vt:
		vt.paste(job.origin, job.buf, 1 << VoxelBuffer.CHANNEL_SDF)


static func _box(terrain: Node3D, e: Dictionary) -> Array:
	var lo: Vector3
	var hi: Vector3
	if e.get("type", "flatten") == "cut":
		var a: Vector3 = e.a
		var b: Vector3 = e.b
		var md = float(e.get("max_depth", 14.0))
		var reach = float(e.half_w) + md / maxf(float(e.get("slope", 1.0)), 0.1) + 1.0
		lo = Vector3(minf(a.x, b.x) - reach, minf(a.y, b.y) - 2.0, minf(a.z, b.z) - reach)
		hi = Vector3(maxf(a.x, b.x) + reach, maxf(a.y, b.y) + md + 2.0, maxf(a.z, b.z) + reach)
	else:
		var half: Vector2 = e.half
		var r = half.length() + float(e.get("margin", 6.0)) + 1.0
		var c: Vector3 = e.center
		var reach = int(e.get("reach", 14))
		lo = Vector3(c.x - r, c.y - reach, c.z - r)
		hi = Vector3(c.x + r, c.y + reach, c.z + r)
	var l0 = terrain.to_local(lo)
	var l1 = terrain.to_local(hi)
	var origin = Vector3i(floori(minf(l0.x, l1.x)), floori(minf(l0.y, l1.y)), floori(minf(l0.z, l1.z)))
	var size = Vector3i(ceili(absf(l1.x - l0.x)) + 1, ceili(absf(l1.y - l0.y)) + 1, ceili(absf(l1.z - l0.z)) + 1)
	return [origin, size]


## Original surface height in column (ix, iz) of the buffer (first solid
## voxel from the top), NAN if the column is all air.
static func _column_height(buf: VoxelBuffer, origin: Vector3i, size: Vector3i, ix: int, iz: int) -> float:
	var ch = VoxelBuffer.CHANNEL_SDF
	var prev = buf.get_voxel_f(ix, size.y - 1, iz, ch)
	if prev <= 0.0:
		return float(origin.y + size.y - 1)
	for iy in range(size.y - 2, -1, -1):
		var v = buf.get_voxel_f(ix, iy, iz, ch)
		if v <= 0.0:
			return origin.y + iy + v / (v - prev)
		prev = v
	return NAN


static func _write_column(buf: VoxelBuffer, origin: Vector3i, size: Vector3i, ix: int, iz: int, h0: float, target: float) -> void:
	var lo = minf(target, h0) - 4.0
	var hi = maxf(target, h0) + 4.0
	for iy in size.y:
		var y = float(origin.y + iy)
		if y < lo or y > hi:
			continue
		buf.set_voxel_f(clampf(y - target, -4.0, 4.0), ix, iy, iz, VoxelBuffer.CHANNEL_SDF)


## Worker thread: rewrite the copied buffer.
static func compute(job: Dictionary) -> void:
	var e: Dictionary = job.e
	if e.get("type", "flatten") == "cut":
		_compute_cut(job)
	else:
		_compute_flatten(job)


static func _compute_flatten(job: Dictionary) -> void:
	var e: Dictionary = job.e
	var buf: VoxelBuffer = job.buf
	var origin: Vector3i = job.origin
	var size: Vector3i = job.size
	var xf: Transform3D = job.xf
	var center: Vector3 = e.center
	var half: Vector2 = e.half
	var margin = float(e.get("margin", 6.0))
	var floor_y = center.y - float(e.get("sink", 0.05))
	var inv = Basis(Vector3.UP, float(e.get("yaw", 0.0))).inverse()
	for ix in size.x:
		for iz in size.z:
			var wp = xf * Vector3(origin.x + ix, 0, origin.z + iz)
			var l = inv * Vector3(wp.x - center.x, 0, wp.z - center.z)
			var d_out = Vector2(maxf(absf(l.x) - half.x, 0.0), maxf(absf(l.z) - half.y, 0.0)).length()
			if d_out >= margin:
				continue
			var h0 = _column_height(buf, origin, size, ix, iz)
			if is_nan(h0):
				h0 = float(origin.y)
			var target = floor_y
			if d_out > 0.0:
				target = lerpf(floor_y, h0, smoothstep(0.0, margin, d_out))
			if absf(target - h0) < 0.02:
				continue
			_write_column(buf, origin, size, ix, iz, h0, target)
			job.changed = true


static func _compute_cut(job: Dictionary) -> void:
	var e: Dictionary = job.e
	var buf: VoxelBuffer = job.buf
	var origin: Vector3i = job.origin
	var size: Vector3i = job.size
	var xf: Transform3D = job.xf
	var a: Vector3 = e.a
	var b: Vector3 = e.b
	var half_w = float(e.half_w)
	var slope = float(e.get("slope", 1.0))
	var max_depth = float(e.get("max_depth", 14.0))
	var ab = Vector2(b.x - a.x, b.z - a.z)
	var len = ab.length()
	var dir = ab / maxf(len, 0.001)
	for ix in size.x:
		for iz in size.z:
			var wp = xf * Vector3(origin.x + ix, 0, origin.z + iz)
			var rel = Vector2(wp.x - a.x, wp.z - a.z)
			var t = rel.dot(dir)
			if t < 0.0 or t > len:
				continue
			var lat = absf(rel.x * dir.y - rel.y * dir.x)
			var floor_y = lerpf(a.y, b.y, t / maxf(len, 0.001))
			var target = floor_y + maxf(0.0, lat - half_w) * slope
			if target > floor_y + max_depth:
				continue
			var h0 = _column_height(buf, origin, size, ix, iz)
			if is_nan(h0) or h0 <= target + 0.02:
				continue
			_write_column(buf, origin, size, ix, iz, h0, target)
			job.changed = true
