extends RefCounted
## Road mask for the grass shader (features/grass/grass.gdshader): a small
## top-down distance texture around the camera, baked from the road
## centrelines (features/roads/road_index.gd) on a worker thread. Grass clumps
## whose root lies within a road's half-width + MARGIN are dropped in the
## vertex shader, at every distance (near and far grass items), so no grass
## ever shows on the roads, without touching the instancer.
##
## Encoding (R8, bilinear): byte = clamp(128 + v * SCALE), with v = (half
## width + MARGIN) - distance to the centreline, the max over all roads.
## v > 0 means "on the road". Values saturate at +-128 / SCALE m, so the edge
## stays exact to a fraction of a texel after bilinear filtering.
##
## Driven by features/grass/grass_driver.gd: update(cam_pos) every frame.

const SIZE := 512                 # texels per side
const SPAN := 384.0               # metres per side (0.75 m texels); far grass ends at 120 m
const REBAKE := 48.0              # re-bake when the camera is this far from the bake centre
const MARGIN := 0.3               # grass kept this far off the road edge
const SCALE := 32.0               # byte units per metre (range +-4 m)

var index = null                  # RoadIndex (read-only, thread-safe)
## Building floors: [centre xz, half size, yaw] each. Grass is dropped inside
## them too, or it pokes up through the floor of every enterable building.
## Set (replaced whole, never mutated) by grass_driver.gd on the main thread.
var boxes: Array = []
var texture: ImageTexture = null
var origin := Vector2.ZERO        # world xz of texel (0, 0)'s corner
var centre := Vector2(INF, INF)
var _task := -1
var _job_centre := Vector2.ZERO
var _job_data := PackedByteArray()
## Stats (tests / cost report).
var bakes := 0
var last_bake_usec := 0


## Call every frame. Returns true when a new bake has just been applied (the
## caller then pushes the uniforms).
func update(cam: Vector3) -> bool:
	if index == null:
		return false
	var applied = false
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_apply()
		applied = true
	var c = Vector2(cam.x, cam.z)
	if _task < 0 and c.distance_to(centre) > REBAKE:
		_job_centre = c.snapped(Vector2(SPAN / SIZE, SPAN / SIZE))
		centre = c
		_task = WorkerThreadPool.add_task(_bake, false, "grass road mask")
	return applied


## Blocks until any running bake is done (exit / tests).
func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_apply()


func rect() -> Vector4:
	return Vector4(origin.x, origin.y, SPAN, 1.0 if texture != null else 0.0)


func _apply() -> void:
	var img = Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_R8, _job_data)
	if texture == null or texture.get_width() != SIZE:
		texture = ImageTexture.create_from_image(img)
	else:
		texture.update(img)
	origin = _job_centre - Vector2(SPAN, SPAN) * 0.5
	bakes += 1


## Worker: rasterise every road segment near the window into the distance
## field (only texels within reach of a segment are visited).
func _bake() -> void:
	var t0 = Time.get_ticks_usec()
	var data = PackedByteArray()
	data.resize(SIZE * SIZE)
	data.fill(0)
	var o = _job_centre - Vector2(SPAN, SPAN) * 0.5
	var px = SPAN / SIZE
	var inv = 1.0 / px
	var reach = 128.0 / SCALE
	var win = Rect2(o, Vector2(SPAN, SPAN))
	for r in index.roads:
		var pts: PackedVector2Array = r.pts
		var w: PackedFloat32Array = r.w
		var n = pts.size()
		for i in n - 1:
			var a = pts[i]
			var b = pts[i + 1]
			var hw = maxf(w[i], w[i + 1]) * 0.5 + MARGIN
			var grow = hw + reach
			var lo = Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(grow, grow)
			var hi = Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(grow, grow)
			if not win.intersects(Rect2(lo, hi - lo)):
				continue
			var x0 = clampi(int(floor((lo.x - o.x) * inv)), 0, SIZE - 1)
			var x1 = clampi(int(ceil((hi.x - o.x) * inv)), 0, SIZE - 1)
			var z0 = clampi(int(floor((lo.y - o.y) * inv)), 0, SIZE - 1)
			var z1 = clampi(int(ceil((hi.y - o.y) * inv)), 0, SIZE - 1)
			var ab = b - a
			var l2 = ab.length_squared()
			var wa = w[i] * 0.5 + MARGIN
			var wb = w[i + 1] * 0.5 + MARGIN
			for tz in range(z0, z1 + 1):
				var qz = o.y + (tz + 0.5) * px
				var row = tz * SIZE
				for tx in range(x0, x1 + 1):
					var q = Vector2(o.x + (tx + 0.5) * px, qz)
					var t = 0.0 if l2 < 1e-6 else clampf((q - a).dot(ab) / l2, 0.0, 1.0)
					var v = lerpf(wa, wb, t) - q.distance_to(a + ab * t)
					var byte = clampi(int(128.0 + v * SCALE), 0, 255)
					if byte > data[row + tx]:
						data[row + tx] = byte
	# Building floors: inside the rectangle counts as "on the road".
	var bx: Array = boxes
	for b in bx:
		var c: Vector2 = b[0]
		var half: Vector2 = b[1]
		var rad = half.length() + px
		if not win.intersects(Rect2(c - Vector2(rad, rad), Vector2(rad, rad) * 2.0)):
			continue
		var cs = cos(float(b[2]))
		var sn = sin(float(b[2]))
		var bx0 = clampi(int(floor((c.x - rad - o.x) * inv)), 0, SIZE - 1)
		var bx1 = clampi(int(ceil((c.x + rad - o.x) * inv)), 0, SIZE - 1)
		var bz0 = clampi(int(floor((c.y - rad - o.y) * inv)), 0, SIZE - 1)
		var bz1 = clampi(int(ceil((c.y + rad - o.y) * inv)), 0, SIZE - 1)
		for tz in range(bz0, bz1 + 1):
			var row = tz * SIZE
			var dz = o.y + (tz + 0.5) * px - c.y
			for tx in range(bx0, bx1 + 1):
				var dx = o.x + (tx + 0.5) * px - c.x
				# Into the building's frame (the inverse of a yaw about +Y).
				var lx = dx * cs - dz * sn
				var lz = dx * sn + dz * cs
				var v = minf(half.x - absf(lx), half.y - absf(lz))
				var byte = clampi(int(128.0 + v * SCALE), 0, 255)
				if byte > data[row + tx]:
					data[row + tx] = byte
	_job_data = data
	last_bake_usec = Time.get_ticks_usec() - t0
