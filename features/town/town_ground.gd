extends RefCounted
## Ground heights for the town, from the terrain's own surface function
## (features/terrain/terrain_query.gd graphs, sampled in 64 x 64
## generate_block() tiles on a 1 m grid: about 0.25 us a sample), so a worker
## thread can drape paint, plant trees and sit foundations without any
## terrain streamed in. The generator's surface in the valley is this same
## function; town.gd re-snaps each block to the terrain collision (a
## features/indoor/ground.gd ray) once the drone is near.

const TQ = preload("res://features/terrain/terrain_query.gd")

var x0 := 0
var z0 := 0
var nx := 0
var nz := 0
var h := PackedFloat32Array()


## Samples the world rectangle (x, z) covering `r` (1 m grid).
func build(r: Rect2) -> void:
	TQ.warm()
	x0 = floori(r.position.x / 64.0) * 64
	z0 = floori(r.position.y / 64.0) * 64
	nx = int(ceil((r.end.x - x0) / 64.0)) * 64 + 1
	nz = int(ceil((r.end.y - z0) / 64.0)) * 64 + 1
	h.resize(nx * nz)
	var g = TQ._gen("height")
	var b = VoxelBuffer.new()
	b.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	b.create(64, 1, 64)
	for tz in range(0, nz, 64):
		for tx in range(0, nx, 64):
			g.generate_block(b, Vector3i(x0 + tx, 0, z0 + tz), 0)
			var a = b.get_channel_as_byte_array(VoxelBuffer.CHANNEL_SDF).to_float32_array()
			for k in 64:
				if tz + k >= nz:
					break
				for i in 64:
					if tx + i < nx:
						h[(tz + k) * nx + tx + i] = a[k * 64 + i]


## World ground height at (x, z).
func at(x: float, z: float) -> float:
	var fx = x - x0
	var fz = z - z0
	if fx < 0.0 or fz < 0.0 or fx >= nx - 1 or fz >= nz - 1:
		var v = TQ.surface_height(x, z)
		return v if not is_nan(v) else -46.2
	var i = int(fx)
	var k = int(fz)
	var tx = fx - i
	var tz = fz - k
	var o = k * nx + i
	return lerpf(lerpf(h[o], h[o + 1], tx), lerpf(h[o + nx], h[o + nx + 1], tx), tz)
