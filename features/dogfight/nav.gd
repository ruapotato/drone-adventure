extends RefCounted
## A coarse 3D grid over the venue (2 m cells) so the club pilots can find their
## way round the mat forts instead of hovering against them. Built once from
## the obstacle boxes arena_geo.gd reports; A* through AStar3D.
## All positions here are arena-local (origin at the centre of the floor).

const CELL := 2.0
const GROW := 0.45            # obstacles are fattened by a whoop and a bit
## The gym's five layers (up to 10 m: the rafters are above that); the bottom
## one flies at head height, over the noodle arches.
const GYM_YS := [1.8, 3.0, 5.0, 7.0, 9.0]
const GYM_TOPS := [2.0, 4.0, 6.0, 8.0]
const GYM_MIDS := [1.0, 3.0, 5.0, 7.0, 9.0]

var NX := 20                  # set by build() from the venue's size
var NY := 5
var NZ := 12
var ys := PackedFloat32Array(GYM_YS)        # the height each layer of cells is flown at
var tops := PackedFloat32Array(GYM_TOPS)    # where one layer ends and the next begins
var mids := PackedFloat32Array(GYM_MIDS)    # what centre() reports for a layer (the gym: the cell's middle)
var half := Vector3(NX, 0, NZ) * CELL * 0.5
var blocked := PackedByteArray()
var free_cells: PackedInt32Array = PackedInt32Array()
var boxes: Array[AABB] = []
var solids: Array[AABB] = []      # the boxes as built (not fattened)
var astar := AStar3D.new()
var _buckets := {}            # cell index -> PackedInt32Array of box indices
var cover := PackedVector3Array()   # free cell centres with something solid beside them: places to hide


func index(ix: int, iy: int, iz: int) -> int:
	return (iy * NZ + iz) * NX + ix


func cell_of(p: Vector3) -> Vector3i:
	var iy = 0
	while iy < NY - 1 and p.y >= tops[iy]:
		iy += 1
	return Vector3i(clampi(int(floor((p.x + half.x) / CELL)), 0, NX - 1), iy, clampi(int(floor((p.z + half.z) / CELL)), 0, NZ - 1))


func centre(ix: int, iy: int, iz: int) -> Vector3:
	return Vector3((ix + 0.5) * CELL - half.x, mids[iy], (iz + 0.5) * CELL - half.z)


func centre_i(i: int) -> Vector3:
	return centre(i % NX, i / (NX * NZ), (i / NX) % NZ)


## hx, hz: half the hall's floor (whole cells). layer_ys: the heights the
## layers of cells are flown at, bottom up (a venue with storeys puts two in
## each and one in every floor slab, which only the stair wells and shafts
## leave free); the layers meet half way between unless layer_tops says where.
func build(obstacles: Array, hx := 20.0, hz := 12.0, layer_ys: Array = GYM_YS, layer_tops: Array = GYM_TOPS, layer_mids: Array = GYM_MIDS) -> void:
	NX = int(round(hx * 2.0 / CELL))
	NZ = int(round(hz * 2.0 / CELL))
	NY = layer_ys.size()
	half = Vector3(NX, 0, NZ) * CELL * 0.5
	ys = PackedFloat32Array(layer_ys)
	tops = PackedFloat32Array(layer_tops)
	mids = PackedFloat32Array(layer_mids if layer_mids.size() == NY else layer_ys)
	if tops.size() != NY - 1:
		tops.resize(NY - 1)
		for i in NY - 1:
			tops[i] = (ys[i] + ys[i + 1]) * 0.5
	boxes.clear()
	solids.clear()
	_buckets.clear()
	for o in obstacles:
		boxes.append((o as AABB).grow(GROW))
		var sz: Vector3 = (o as AABB).size
		if minf(sz.x, minf(sz.y, sz.z)) > 0.5:      # thin things (rings, posts, planks) cannot be "inside"
			solids.append((o as AABB).grow(-0.05))
	for bi in boxes.size():
		var b = boxes[bi]
		var c0 = cell_of(b.position)
		var c1 = cell_of(b.end)
		for iy in range(c0.y, c1.y + 1):
			for iz in range(c0.z, c1.z + 1):
				for ix in range(c0.x, c1.x + 1):
					var i = index(ix, iy, iz)
					if not _buckets.has(i):
						_buckets[i] = PackedInt32Array()
					_buckets[i].append(bi)
	blocked.resize(NX * NY * NZ)
	blocked.fill(0)
	astar.clear()
	astar.reserve_space(NX * NY * NZ)
	free_cells = PackedInt32Array()
	for iy in NY:
		for iz in NZ:
			for ix in NX:
				var i = index(ix, iy, iz)
				var c = centre(ix, iy, iz)
				c.y = ys[iy]
				var hit = false
				for bi in _buckets.get(i, PackedInt32Array()):
					if boxes[bi].has_point(c):
						hit = true
						break
				if hit:
					blocked[i] = 1
				else:
					astar.add_point(i, c)
					free_cells.append(i)
	# Links: the 6 faces and the 12 edge diagonals, where the straight line
	# between the two centres is clear.
	var steps = [Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1), Vector3i(1, 1, 0), Vector3i(1, -1, 0),
		Vector3i(1, 0, 1), Vector3i(1, 0, -1), Vector3i(0, 1, 1), Vector3i(0, 1, -1)]
	for i in free_cells:
		var ix = i % NX
		var iz = (i / NX) % NZ
		var iy = i / (NX * NZ)
		var a = astar.get_point_position(i)
		for s in steps:
			var jx = ix + s.x
			var jy = iy + s.y
			var jz = iz + s.z
			if jx < 0 or jx >= NX or jy < 0 or jy >= NY or jz < 0 or jz >= NZ:
				continue
			var j = index(jx, jy, jz)
			if blocked[j] == 1:
				continue
			var b = astar.get_point_position(j)
			var ok = true
			for bi in _buckets.get(i, PackedInt32Array()):
				if boxes[bi].intersects_segment(a, b) != null:
					ok = false
					break
			if ok:
				for bi in _buckets.get(j, PackedInt32Array()):
					if boxes[bi].intersects_segment(a, b) != null:
						ok = false
						break
			if ok:
				astar.connect_points(i, j)
	# Drop pockets nobody can reach (inside a hollow fort) from the free list.
	var main = _largest_island()
	var keep = PackedInt32Array()
	for i in free_cells:
		if main.has(i):
			keep.append(i)
		else:
			blocked[i] = 1
			astar.remove_point(i)
	free_cells = keep
	cover = PackedVector3Array()
	for i in free_cells:
		var ix = i % NX
		var iz = (i / NX) % NZ
		var iy = i / (NX * NZ)
		for s in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var jx = ix + s.x
			var jz = iz + s.z
			if jx < 0 or jx >= NX or jz < 0 or jz >= NZ:
				continue
			if blocked[index(jx, iy, jz)] == 1:
				cover.append(astar.get_point_position(i))
				break


func _largest_island() -> Dictionary:
	var seen := {}
	var best := {}
	for start in free_cells:
		if seen.has(start):
			continue
		var isl := {}
		var stack = [start]
		seen[start] = true
		while not stack.is_empty():
			var i = stack.pop_back()
			isl[i] = true
			for j in astar.get_point_connections(i):
				if not seen.has(j):
					seen[j] = true
					stack.append(j)
		if isl.size() > best.size():
			best = isl
	return best


## The free cell at (or nearest to) a point.
func nearest(p: Vector3) -> int:
	var c = cell_of(p)
	var i = index(c.x, c.y, c.z)
	if blocked[i] == 0:
		return i
	return astar.get_closest_point(p)


func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if free_cells.is_empty():
		return PackedVector3Array()
	return astar.get_point_path(nearest(from), nearest(to))


func random_free(rng: RandomNumberGenerator) -> Vector3:
	if free_cells.is_empty():
		return Vector3(0, 3, 0)
	return astar.get_point_position(free_cells[rng.randi() % free_cells.size()])


## True if the straight line a-b misses every (fattened) obstacle box. Only
## the boxes in the cells the line passes through are tested.
func clear(a: Vector3, b: Vector3) -> bool:
	var d = b - a
	var n = maxi(1, int(ceil(d.length() / 0.7)))
	var last = -1
	for k in n + 1:
		var c = cell_of(a + d * (float(k) / n))
		var i = index(c.x, c.y, c.z)
		if i == last:
			continue
		last = i
		if _buckets.has(i):
			for bi in _buckets[i]:
				if boxes[bi].intersects_segment(a, b) != null:
					return false
	return true


func inside_solid(p: Vector3) -> bool:
	for bx in solids:
		if bx.has_point(p):
			return true
	return false
