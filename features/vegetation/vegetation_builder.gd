@tool
extends SceneTree
## Builds the world-vegetation meshes and saves them next to this script.
##
## Run from the project root (re-run after changing anything here):
##   ./godot.linuxbsd.editor.x86_64 --headless -s res://features/vegetation/vegetation_builder.gd
##
## Douglas fir (procedural, 3 variants, one surface each, one material):
##   fir_<v>_lod0.res  ~1.6-2.2k tris   near (< ~60 m)
##   fir_<v>_lod1.res  ~350-450 tris    mid
##   fir_<v>_lod2.res  ~120-150 tris    far
##   fir_<v>_lod3.res  ~20 tris         horizon (cone + crossed cards)
## Oregon white oak (the round tree.res reshaped: broad and low, grey bark):
##   oak_lod0.res (original detail), oak_lod1.res (meshoptimizer-simplified)
##
## Mesh origin = trunk base on the ground; the trunk continues ROOT_SINK below
## the origin (with a flare) so trees never show a gap on slopes.
##
## Fir vertex layout (consumed by fir.gdshader):
##   UV     = texture atlas (import/tree_1_pine_stylized_Albedo.png: bark in the
##            upper-left, a needle-spray sprite in the lower-right)
##   COLOR.r = 0 at the trunk .. 1 at a branch tip (self-shadowing / AO)
##   COLOR.g = per-branch random 0..1 (colour variation)
##   COLOR.b = height fraction 0 (base) .. 1 (top)
##   COLOR.a = part id: 1 bark, 0.5 crown core (solid), 0 needle card (alpha)

const DIR := "res://features/vegetation/"
const FIR_MATERIAL := "res://features/vegetation/fir_material.tres"
const OAK_SRC := "res://import/tree.res"

const ROOT_SINK := 1.2

# Needle sprite in the atlas: stem at the top centre, needles hang towards +v.
const NEEDLE_U0 := 0.565
const NEEDLE_U1 := 0.99
const NEEDLE_V0 := 0.478
const NEEDLE_V1 := 0.995
const NEEDLE_STEM_U := 0.7725
# A solid (alpha = 1) needle-coloured spot used for the crown core.
const CORE_UV := Vector2(0.775, 0.70)
# Bark region (streaky orange, tinted reddish-brown in the shader).
const BARK_U0 := 0.03
const BARK_U1 := 0.45
const BARK_V0 := 0.03
const BARK_V1 := 0.42

# name, height (m), crown base (fraction of height), crown radius (fraction), seed
const FIRS := [
	["a", 32.0, 0.42, 0.135, 11],
	["b", 26.0, 0.32, 0.15, 23],
	["c", 40.0, 0.50, 0.12, 37],
]


func _initialize() -> void:
	var mat: Material = load(FIR_MATERIAL)
	for f in FIRS:
		for lod in 3:
			var m := _build_fir(f[1], f[2], f[3], f[4], lod, mat)
			_save(m, "fir_%s_lod%d.res" % [f[0], lod])
		_save(_build_fir_far(f[1], f[2], f[3], mat), "fir_%s_lod3.res" % f[0])
	_build_oak()
	quit()


func _save(mesh: ArrayMesh, file: String) -> void:
	var err := ResourceSaver.save(mesh, DIR + file, ResourceSaver.FLAG_COMPRESS)
	var tris := 0
	for s in mesh.get_surface_count():
		tris += mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX].size() / 3
	print("saved %s  tris=%d  aabb=%s  err=%d" % [file, tris, mesh.get_aabb(), err])


# ---------------------------------------------------------------------------
class Builder:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()

	func vert(p: Vector3, nn: Vector3, t: Vector2, col: Color) -> int:
		v.append(p); n.append(nn.normalized()); uv.append(t); c.append(col)
		return v.size() - 1

	func quad(a: int, b: int, cc: int, d: int) -> void:
		# a-b along the bottom, d-c along the top
		idx.append_array([a, b, cc, a, cc, d])

	func tri(a: int, b: int, cc: int) -> void:
		idx.append_array([a, b, cc])

	func mesh(mat: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_COLOR] = c
		arrays[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		m.surface_set_material(0, mat)
		# Sway in the shader moves the top a little.
		m.custom_aabb = m.get_aabb().grow(0.5)
		return m


func _build_fir(h: float, crown_base_f: float, crown_r_f: float, seed_: int, lod: int, mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var b := Builder.new()
	var crown_base := h * crown_base_f
	var r_max := h * crown_r_f
	var trunk_r := h * 0.02  # thick trunk (0.64 m radius on a 32 m tree)

	# --- trunk ----------------------------------------------------------
	var sides: int = [8, 6, 4][lod]
	var rings: Array
	if lod == 0:
		rings = [[-ROOT_SINK, 1.45], [0.0, 1.2], [1.2, 1.0], [h * 0.3, 0.75], [h * 0.62, 0.45], [h * 0.88, 0.18], [h, 0.02]]
	elif lod == 1:
		rings = [[-ROOT_SINK, 1.4], [0.6, 1.05], [h * 0.45, 0.6], [h, 0.02]]
	else:
		rings = [[-ROOT_SINK, 1.3], [h * 0.55, 0.5], [h * 0.97, 0.05]]
	var bark := Color(0.0, 0.5, 0.0, 1.0)
	var prev := []
	for ri in rings.size():
		var y: float = rings[ri][0]
		var r: float = trunk_r * rings[ri][1]
		var row := []
		for s in sides + 1:
			var a := TAU * float(s) / float(sides)
			var dir := Vector3(cos(a), 0.0, sin(a))
			var col := bark
			col.b = clampf(y / h, 0.0, 1.0)
			var t := Vector2(lerpf(BARK_U0, BARK_U1, float(s) / float(sides)),
					lerpf(BARK_V1, BARK_V0, clampf((y + ROOT_SINK) / (h * 0.5), 0.0, 1.0)))
			row.append(b.vert(Vector3(0.0, y, 0.0) + dir * r, dir + Vector3(0, 0.15, 0), t, col))
		if ri > 0:
			for s in sides:
				b.quad(prev[s], prev[s + 1], row[s + 1], row[s])
		prev = row

	# --- crown core: a narrow solid cone so the crown never looks hollow ----
	var core_sides: int = [7, 6, 5][lod]
	var core_rings: Array = [[crown_base + 1.0, 0.42], [lerpf(crown_base, h, 0.55), 0.40], [h - 0.3, 0.0]]
	if lod == 2:
		core_rings = [[crown_base + 0.5, 0.5], [h - 0.2, 0.0]]
	var core_col := Color(0.15, 0.5, 0.0, 0.5)
	prev = []
	for ri in core_rings.size():
		var y: float = core_rings[ri][0]
		var r: float = _crown_radius(y, crown_base, h, r_max) * core_rings[ri][1]
		var row := []
		for s in core_sides + 1:
			var a := TAU * float(s) / float(core_sides) + 0.3
			var dir := Vector3(cos(a), 0.0, sin(a))
			var col := core_col
			col.b = y / h
			row.append(b.vert(Vector3(0.0, y, 0.0) + dir * r, dir + Vector3(0, 0.5, 0), CORE_UV, col))
		if ri > 0:
			for s in core_sides:
				b.quad(prev[s], prev[s + 1], row[s + 1], row[s])
		prev = row

	# --- branch tiers: drooping V-shaped needle cards ---------------------
	var tier_step: float = [0.026, 0.05, 0.065][lod] * h
	var cards_per_tier: int = [6, 7, 6][lod]
	var segs: int = [3, 1, 1][lod]          # segments along a card
	var across: int = [2, 2, 1][lod]        # 2 = V cross-section, 1 = flat
	var width_mul: float = [1.0, 1.25, 1.6][lod]
	var y := crown_base
	var tier := 0
	while y < h - tier_step * 0.6:
		var frac := (y - crown_base) / (h - crown_base)   # 0 bottom .. 1 top of crown
		var tier_r := _crown_radius(y, crown_base, h, r_max)
		var n_cards := cards_per_tier if frac < 0.75 else maxi(3, cards_per_tier - 2)
		var az0 := float(tier) * 2.39996 + rng.randf() * 0.5   # golden-angle twist
		for k in n_cards:
			var az := az0 + TAU * (float(k) + rng.randf_range(-0.2, 0.2)) / float(n_cards)
			var dir := Vector3(cos(az), 0.0, sin(az))
			var side := Vector3(-dir.z, 0.0, dir.x)
			var length := tier_r * rng.randf_range(0.85, 1.15) + 0.4
			var width := length * 0.62 * width_mul
			# Douglas fir: branches leave the trunk level, sag, tips turn up a bit.
			var droop := lerpf(0.30, 0.12, frac) * rng.randf_range(0.8, 1.2)
			var lift := 0.06
			var edge_drop := width * 0.33        # V: edges hang below the spine
			var roll := rng.randf_range(-0.25, 0.25)
			var brand := rng.randf()
			var root := Vector3(0.0, y + rng.randf_range(-0.2, 0.2) * tier_step, 0.0) + dir * trunk_r * 0.3
			var rows := []
			for i in segs + 1:
				var t := float(i) / float(segs)
				var along := dir * length * t
				var yy := (lift * t - droop * t * t + 0.08 * pow(t, 4.0)) * length
				var spine := root + along + Vector3(0.0, yy, 0.0)
				# Cards are narrow at the trunk and widest near the outer third.
				var w := width * (0.35 + 0.65 * sin(PI * clampf(t * 0.8 + 0.12, 0.0, 1.0)))
				var vv := lerpf(NEEDLE_V0, NEEDLE_V1, t)
				var col := Color(t, brand, clampf(spine.y / h, 0.0, 1.0), 0.0)
				var out_n := (dir * 0.7 + Vector3(0.0, 1.0, 0.0)).normalized()
				var row := []
				if across == 2:
					var offs := [-1.0, 0.0, 1.0]
					for o in offs:
						var drop: float = edge_drop * absf(o) * (0.3 + 0.7 * t)
						var p: Vector3 = spine + side * (o * w * 0.5) + Vector3(0.0, -drop + roll * o * w * 0.5, 0.0)
						var uu: float = lerpf(NEEDLE_U0, NEEDLE_U1, (o + 1.0) * 0.5)
						var nn: Vector3 = (out_n + side * o * 0.35).normalized()
						row.append(b.vert(p, nn, Vector2(uu, vv), col))
				else:
					for o in [-1.0, 1.0]:
						var p: Vector3 = spine + side * (o * w * 0.5) + Vector3(0.0, -edge_drop * 0.3 + roll * o * w * 0.5, 0.0)
						var uu: float = lerpf(NEEDLE_U0, NEEDLE_U1, (o + 1.0) * 0.5)
						row.append(b.vert(p, out_n, Vector2(uu, vv), col))
				rows.append(row)
			for i in segs:
				for j in rows[i].size() - 1:
					b.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j])
		y += tier_step * rng.randf_range(0.85, 1.15)
		tier += 1
	# Leader: a small upright card cluster at the very top.
	var top := Vector3(0.0, h, 0.0)
	for k in (3 if lod < 2 else 2):
		var az := TAU * float(k) / 3.0
		var side := Vector3(cos(az), 0.0, sin(az)) * 0.55
		var col := Color(0.5, 0.5, 1.0, 0.0)
		var a := b.vert(top + Vector3(0, -2.2, 0) - side, side.cross(Vector3.UP), Vector2(NEEDLE_U0, NEEDLE_V1), col)
		var bb := b.vert(top + Vector3(0, -2.2, 0) + side, side.cross(Vector3.UP), Vector2(NEEDLE_U1, NEEDLE_V1), col)
		var cc := b.vert(top + Vector3(0, 0.6, 0), side.cross(Vector3.UP), Vector2(NEEDLE_STEM_U, NEEDLE_V0), col)
		b.tri(a, bb, cc)
	return b.mesh(mat)


# Horizon LOD: a solid needle-coloured cone, a 3-sided trunk stub and four
# big crossed cards around the crown for a ragged silhouette.
func _build_fir_far(h: float, crown_base_f: float, crown_r_f: float, mat: Material) -> ArrayMesh:
	var b := Builder.new()
	var crown_base := h * crown_base_f
	var r_max := h * crown_r_f
	var trunk_r := h * 0.02
	var bark := Color(0.0, 0.5, 0.2, 1.0)
	for s in 3:
		var a0 := TAU * float(s) / 3.0
		var a1 := TAU * float(s + 1) / 3.0
		var d0 := Vector3(cos(a0), 0, sin(a0)); var d1 := Vector3(cos(a1), 0, sin(a1))
		var i0 := b.vert(Vector3(0, -ROOT_SINK, 0) + d0 * trunk_r * 1.3, d0, Vector2(BARK_U0, BARK_V1), bark)
		var i1 := b.vert(Vector3(0, -ROOT_SINK, 0) + d1 * trunk_r * 1.3, d1, Vector2(BARK_U1, BARK_V1), bark)
		var i2 := b.vert(Vector3(0, crown_base + 1.0, 0) + d1 * trunk_r * 0.6, d1, Vector2(BARK_U1, BARK_V0), bark)
		var i3 := b.vert(Vector3(0, crown_base + 1.0, 0) + d0 * trunk_r * 0.6, d0, Vector2(BARK_U0, BARK_V0), bark)
		b.quad(i0, i1, i2, i3)
	var core := Color(0.3, 0.5, 0.5, 0.5)
	var sides := 6
	var tip := b.vert(Vector3(0, h, 0), Vector3.UP, CORE_UV, core)
	var ring := []
	for s in sides + 1:
		var a := TAU * float(s) / float(sides)
		var d := Vector3(cos(a), 0, sin(a))
		ring.append(b.vert(Vector3(0, crown_base + 0.5, 0) + d * r_max * 0.72, d + Vector3(0, 0.6, 0), CORE_UV, core))
	for s in sides:
		b.tri(ring[s], ring[s + 1], tip)
	# Crossed cards: needle sprite stretched over the crown outline.
	for k in 2:
		var a := PI * 0.5 * float(k) + 0.4
		var side := Vector3(cos(a), 0, sin(a)) * r_max * 1.05
		var col := Color(0.8, 0.5, 0.5, 0.0)
		var nrm := side.cross(Vector3.UP).normalized()
		var lo := Vector3(0, crown_base - 0.5, 0)
		var i0 := b.vert(lo - side, nrm, Vector2(NEEDLE_U0, NEEDLE_V1), col)
		var i1 := b.vert(lo + side, nrm, Vector2(NEEDLE_U1, NEEDLE_V1), col)
		var i2 := b.vert(Vector3(0, h + 0.5, 0), nrm, Vector2(NEEDLE_STEM_U, NEEDLE_V0), col)
		b.tri(i0, i1, i2)
	return b.mesh(mat)


func _crown_radius(y: float, crown_base: float, h: float, r_max: float) -> float:
	var f := clampf((h - y) / (h - crown_base), 0.0, 1.0)
	# Narrow cone, slightly fuller in the lower half, rounded off at the bottom.
	var r := r_max * pow(f, 0.85)
	r *= lerpf(0.75, 1.0, smoothstep(0.0, 0.25, 1.0 - f))
	return r


# ---------------------------------------------------------------------------
# Oak: the existing round stylised tree, made broad and low with a grey trunk.
func _build_oak() -> void:
	var src: ArrayMesh = load(OAK_SRC)
	var stretch := Vector3(1.75, 0.85, 1.75)
	var bark_mat := StandardMaterial3D.new()
	bark_mat.albedo_color = Color(0.40, 0.38, 0.34)
	bark_mat.roughness = 0.95
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.27, 0.42, 0.14)
	leaf_mat.roughness = 0.85
	leaf_mat.backlight_enabled = true
	leaf_mat.backlight = Color(0.15, 0.2, 0.05)
	ResourceSaver.save(bark_mat, DIR + "oak_bark_material.tres")
	ResourceSaver.save(leaf_mat, DIR + "oak_leaf_material.tres")
	bark_mat = load(DIR + "oak_bark_material.tres")
	leaf_mat = load(DIR + "oak_leaf_material.tres")
	var mats := [bark_mat, leaf_mat]
	var im := ImporterMesh.new()
	for s in src.get_surface_count():
		var a := src.surface_get_arrays(s)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in verts.size():
			var p := verts[i] * stretch
			# Sink the base: the trunk goes 0.5 m into the ground.
			if verts[i].y < 0.05:
				p.y -= 0.5
			verts[i] = p
			norms[i] = (norms[i] / stretch).normalized()
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = norms
		a[Mesh.ARRAY_TANGENT] = null
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, mats[s % 2])
	im.generate_lods(25.0, 60.0, [])
	var lod0 := ArrayMesh.new()
	var lod1 := ArrayMesh.new()
	for s in im.get_surface_count():
		var a := im.get_surface_arrays(s)
		lod0.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		lod0.surface_set_material(s, mats[s % 2])
		var base_tris: int = a[Mesh.ARRAY_INDEX].size() / 3
		var best := a[Mesh.ARRAY_INDEX] as PackedInt32Array
		for l in im.get_surface_lod_count(s):
			var li := im.get_surface_lod_indices(s, l)
			if li.size() / 3 >= base_tris * 0.2:
				best = li
		var a1 := a.duplicate()
		a1[Mesh.ARRAY_INDEX] = best
		lod1.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a1)
		lod1.surface_set_material(s, mats[s % 2])
	_save(lod0, "oak_lod0.res")
	_save(lod1, "oak_lod1.res")
