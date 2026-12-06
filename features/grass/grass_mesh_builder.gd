@tool
extends SceneTree
## Builds the procedural grass-clump meshes and saves them next to this script.
##
## Run from the project root (re-run after changing anything here):
##   ./godot.linuxbsd.editor.x86_64 --headless -s res://features/grass/grass_mesh_builder.gd
##
## Output (all ArrayMesh, opaque, double-sided via the shader):
##   grass_clump_lod0.res  ~9 blades x 7 tris  (near)
##   grass_clump_lod1.res  ~5 blades x 3 tris  (mid)
##   grass_clump_lod2.res  ~3 blades x 1 tri   (far, sparse item)
##
## Vertex layout consumed by grass.gdshader:
##   UV.x  = across the blade (0..1), UV.y = root(0) -> tip(1)
##   UV2.x = per-blade random 0..1 (colour variation)
##   UV2.y = height of this vertex above the clump root in mesh units (m)
## Mesh units are metres. Clumps are ~0.30 m tall before instance scaling.

const DIR := "res://features/grass/"
const MATERIAL_PATH := "res://features/grass/grass_material.tres"

const CLUMP_HEIGHT := 0.30   # tallest blade, metres
const CLUMP_RADIUS := 0.09   # blade roots scatter within this radius
const ROOT_SINK := 0.03      # roots start slightly below the surface (terrain is not flat)


func _initialize() -> void:
	var mat: Material = load(MATERIAL_PATH)
	_save(_build(8, 2, 1234, mat, 1.1), "grass_clump_lod0.res")
	_save(_build(5, 1, 1234, mat, 1.5), "grass_clump_lod1.res")
	_save(_build(3, 0, 1234, mat, 2.4), "grass_clump_lod2.res")
	quit()


func _save(mesh: ArrayMesh, file: String) -> void:
	var err := ResourceSaver.save(mesh, DIR + file, ResourceSaver.FLAG_COMPRESS)
	var tris := 0
	for s in mesh.get_surface_count():
		tris += mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX].size() / 3
	print("saved %s  tris=%d  err=%d" % [file, tris, err])


## blades: blade count. segs: quad segments below the tip triangle
## (tris per blade = segs*2 + 1). width_mul widens blades for the
## low-detail meshes so they cover about the same area.
func _build(blades: int, segs: int, seed_: int, mat: Material, width_mul: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var idx := PackedInt32Array()

	for b in blades:
		# Spread blades evenly around the clump with jitter so the crossing
		# planes look full from every direction.
		var ang := TAU * (float(b) + rng.randf_range(-0.3, 0.3)) / float(blades)
		var r := CLUMP_RADIUS * sqrt(rng.randf_range(0.05, 1.0))
		var root := Vector3(cos(ang) * r, -ROOT_SINK, sin(ang) * r)
		var facing := rng.randf() * TAU
		var side := Vector3(cos(facing), 0.0, sin(facing))           # across the blade
		var face_n := Vector3(-side.z, 0.0, side.x)                  # blade plane normal
		# Lean outward from the clump centre (with randomness) so the clump fans open.
		var out := Vector3(root.x, 0.0, root.z)
		out = out.normalized() if out.length() > 0.001 else face_n
		var lean_dir := (out * 0.7 + face_n * rng.randf_range(-0.6, 0.6)).normalized()
		var h := CLUMP_HEIGHT * rng.randf_range(0.55, 1.0)
		var lean := h * rng.randf_range(0.15, 0.55)                  # tip horizontal offset
		var w := rng.randf_range(0.0045, 0.0075) * width_mul         # half width at root
		var twist := rng.randf_range(-0.6, 0.6)
		var brand := rng.randf()

		var rows := segs + 1  # rows of vertex pairs; the tip is a single vertex
		var base := verts.size()
		for i in rows + 1:
			var t := float(i) / float(rows)
			# Spine: quadratic curve, leaning more towards the tip.
			var p := root + Vector3(0.0, h * t, 0.0) + lean_dir * lean * t * t
			# Slight vertical compression as it bends so it does not grow longer.
			p.y -= lean * 0.35 * t * t
			var tangent := (Vector3(0.0, h, 0.0) + lean_dir * lean * 2.0 * t).normalized()
			var s := side.rotated(Vector3.UP, twist * t)
			var n := s.cross(tangent).normalized()
			if n.dot(lean_dir) < 0.0:
				n = -n
			if i == rows:
				verts.append(p)
				norms.append(n)
				uvs.append(Vector2(0.5, 1.0))
				uv2s.append(Vector2(brand, p.y + ROOT_SINK))
			else:
				# Taper: full width near the root, narrowing to a point.
				var hw := w * (1.0 - pow(t, 1.4) * 0.85)
				for k in 2:
					var sign_ := -1.0 if k == 0 else 1.0
					verts.append(p + s * hw * sign_)
					# Fake a rounded cross-section: tilt normals sideways a bit.
					norms.append((n + s * sign_ * 0.35).normalized())
					uvs.append(Vector2(float(k), t))
					uv2s.append(Vector2(brand, p.y + ROOT_SINK))
		for i in segs:
			var a := base + i * 2
			idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
		var last := base + segs * 2
		idx.append_array([last, last + 2, last + 1])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	# Instances sway and bend in the shader: pad the AABB so they are not culled early.
	var aabb := mesh.get_aabb()
	mesh.custom_aabb = aabb.grow(0.15)
	return mesh
