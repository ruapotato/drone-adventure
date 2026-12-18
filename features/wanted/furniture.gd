extends RefCounted
## Breakable furniture in the streamed town interiors (features/town/
## room_kit.gd props: sofas, beds, dressers, tables, shelves, lamps, TVs...).
##
## Furniture stays baked into the interior's merged mesh (no extra draw
## calls) and keeps its one coarse collision box. What makes it breakable:
##  - room_kit.prop() wraps each piece in begin() / end(): the builder tags
##    every box of the piece with its id (UV2.y, builder.gd) and notes its
##    bounds and colours; the piece's collision boxes go to the interior's
##    breakable set (features/wanted/breakable.gd, kind "furn") instead of
##    the wall body, on a body that answers airsoft_hit (furn_body.gd).
##  - a hit takes a hit point (a ram at speed: two). Big pieces get battered
##    half way (darker, gouged: indoor_surface.gdshader), then break.
##  - broken, the piece vanishes from the bake (the interior's meshes get a
##    material copy with the piece's slot set: the shader collapses its
##    boxes), its collision goes off, and a heap of debris (planks,
##    cushions, glass) tumbles to the floor, settles, and clears after
##    DEBRIS_LIFE. Debris never collides, so it never blocks a doorway.
##  - anything standing on it (a lamp, plates, a computer monitor) breaks
##    with it.
## Everything else is the breakable convention: the same sounds and shards,
## mischief reported to features/wanted per stage, no crystals (breakables
## pay none), reset with the set (RESET_TIME away, or the interior is
## rebuilt), nothing saved.
##
## Not breakable (not listed in FURN): walls, floors, doors, stairs, the
## kitchen run and other built-ins (counters, bars, ovens, cooler walls,
## lifts, vaults...), things hung flat on walls, iron (engines, weights),
## pieces with animals in them (cat trees, bird cages, kennels, hives),
## everything a one-off secret builds (builder.no_pieces), and any piece a
## stash stands on or in (keep()).

const SELF_PATH := "res://features/wanted/furniture.gd"
const BREAKABLE_PATH := "res://features/wanted/breakable.gd"
const GlowShader = preload("res://features/wanted/furn_glow.gdshader")
const Sfx = preload("res://features/wanted/sfx.gd")

const MAX_PIECES := 255            # shader slots per interior
const BUMP_SPEED := 4.0            # a ram this fast (m/s) is a hit (two, in fact)
const BUMP_DAMAGE := 2
const BUMP_COOLDOWN := 0.6
const BUMP_MARGIN := 0.16          # the drone's own radius, roughly: it stops at the box
const DEBRIS_LIFE := 45.0          # debris lies this long, then shrinks away
const STAGED_HP := 6               # this many hits or more: battered half way first

## name: [hits, material]. Materials pick the debris, sound and shards:
## wood, fabric (cushions, a mattress), screen (TVs, consoles), glass
## (cabinets with glass), metal, plastic, paper (boxes, sacks), plant,
## ceramic, lamp.
const FURN := {
	# Living room
	"sofa": [8, "fabric"], "loveseat": [6, "fabric"], "armchair": [4, "fabric"], "recliner": [6, "fabric"],
	"read_chair": [4, "fabric"], "zen_chair": [3, "fabric"], "beanbag": [2, "fabric"], "game_chair": [3, "fabric"],
	"futon": [5, "fabric"], "coffee": [3, "wood"], "tv": [3, "screen"], "console_tv": [4, "screen"], "big_tv": [4, "screen"],
	"floor_lamp": [1, "lamp"], "plant": [1, "plant"], "fern": [1, "plant"], "bonsai": [1, "plant"],
	"clock": [4, "wood"], "jigsaw": [3, "wood"], "snack_table": [3, "wood"],
	# Storage
	"bookcase": [5, "wood"], "shelf": [5, "wood"], "dresser": [5, "wood"], "nightstand": [2, "wood"],
	"wardrobe": [8, "wood"], "china": [5, "glass"], "toy_chest": [3, "plastic"], "plant_shelf": [4, "wood"],
	"fabric_shelf": [4, "wood"], "wine_rack": [4, "wood"], "can_shelf": [5, "metal"], "rock_shelf": [4, "wood"],
	"gnome_shelf": [4, "wood"], "charge_shelf": [3, "wood"], "honey_shelf": [4, "wood"], "pie_rack": [4, "wood"],
	"gun_cabinet": [5, "glass"], "trophy_case": [5, "glass"], "shoe_wall": [4, "wood"], "file_cabinets": [6, "metal"],
	"box_stack": [2, "paper"], "paper_stack": [2, "paper"], "pizza_stack": [1, "paper"], "book_pile": [1, "paper"],
	"crates": [3, "wood"], "presents": [1, "paper"], "seed_sacks": [2, "paper"], "sack_pile": [3, "paper"], "flour": [2, "paper"],
	# Bedroom
	"bed": [8, "fabric"], "single_bed": [6, "fabric"], "bunk": [8, "wood"], "crib": [4, "wood"], "cot": [3, "fabric"],
	"playpen": [3, "plastic"], "high_chair": [2, "plastic"], "stroller": [2, "fabric"], "slide": [3, "plastic"],
	"toys": [1, "plastic"], "laundry": [1, "fabric"], "skateboard": [1, "wood"], "packs": [2, "fabric"], "tent": [3, "fabric"],
	# Tables, desks, chairs
	"dining": [5, "wood"], "chair": [2, "wood"], "desk": [4, "wood"], "paint_table": [3, "wood"], "battlestation": [5, "wood"],
	"radio_desk": [5, "wood"], "chainsaw_table": [4, "wood"], "sewing": [4, "wood"], "workbench": [8, "wood"],
	"drone_bench": [8, "wood"], "office_desk": [5, "wood"], "cafe_table": [2, "wood"], "school_desks": [3, "wood"],
	"wait_bench": [3, "wood"], "pews": [6, "wood"], "booth": [6, "fabric"], "barber_chair": [5, "fabric"], "exam_chair": [5, "fabric"],
	# Kitchen and appliances
	"fridge": [10, "metal"], "minifridge": [3, "metal"], "cooler": [2, "plastic"], "water_barrels": [4, "plastic"],
	"carboys": [2, "glass"], "barrels": [6, "wood"], "hotdog": [3, "metal"],
	# Hobbies
	"piano": [10, "wood"], "piano_grand": [10, "wood"], "drums": [4, "metal"], "amp": [3, "plastic"], "guitar_rack": [3, "wood"],
	"easel": [2, "wood"], "canvases": [2, "paper"], "sculpture": [3, "ceramic"], "grow_tray": [3, "plant"],
	"telescope": [2, "metal"], "globe": [1, "plastic"], "tumbler": [3, "metal"], "tool_chest": [6, "metal"],
	"treadmill": [8, "metal"], "bench_press": [6, "metal"], "dress_form": [2, "fabric"], "tackle": [1, "plastic"],
	"wood_pile": [3, "wood"], "ladder": [2, "wood"], "chest": [3, "wood"], "xmas_tree": [4, "plant"], "snowman": [2, "fabric"], "gate_set": [1, "plastic"],
	# Shops
	"gondola": [6, "metal"], "display_case": [4, "glass"], "arcade": [5, "screen"], "jukebox": [5, "screen"],
	"clothes_rack": [2, "fabric"], "paint_cans": [2, "metal"], "wheelbarrow": [3, "metal"], "hay": [2, "plant"],
	"flower_buckets": [2, "plant"], "coffin": [6, "wood"], "urns": [3, "ceramic"], "pool_table": [10, "wood"],
	"cart": [2, "metal"], "spinner_rack": [2, "metal"], "vacuums": [2, "plastic"], "tire_stack": [3, "plastic"],
	"groom_table": [3, "metal"], "dummy": [3, "fabric"], "sorting": [4, "wood"],
}
## Pieces that also get a bullet hitbox round their whole shape although
## they collide (their collision box only covers the stand).
const HITBOX_TOO := ["tv", "big_tv", "floor_lamp"]
const SHARD := {"wood": Color(0.55, 0.38, 0.22), "fabric": Color(0.92, 0.9, 0.84), "screen": Color(0.12, 0.13, 0.15),
	"glass": Color(0.8, 0.9, 0.95), "metal": Color(0.7, 0.72, 0.74), "plastic": Color(0.9, 0.85, 0.8),
	"paper": Color(0.78, 0.66, 0.46), "plant": Color(0.32, 0.55, 0.25), "ceramic": Color(0.95, 0.94, 0.9), "lamp": Color(0.97, 0.92, 0.78)}

# Stats (tests)
static var stat_pieces := 0
static var stat_broken := 0


static func _B():
	return load(BREAKABLE_PATH)


# =====================================================================================
# Build time (worker thread, no scene tree)
# =====================================================================================

## Start drawing prop `name` through px (an XB): returns its piece id (0:
## it does not break, draw as usual). Must be paired with end(). Pieces
## nest (the chairs round a table): ctx "" takes the outer piece's.
static func begin(px, name: String, ctx: String) -> int:
	var b = px.b
	if not FURN.has(name) or not ("piece" in b) or b.no_pieces or b.body == null:
		return 0
	var set = _B().set_for(b.target)
	if set.next_piece >= MAX_PIECES:
		return 0
	if ctx == "":
		ctx = str(b.piece_info.get(b.piece, {}).get("item", {}).get("ctx", "home"))
	set.next_piece += 1
	var id: int = set.next_piece
	var it = {"kind": "furn", "xf": Transform3D.IDENTITY, "ctx": ctx, "half": Vector3(0.1, 0.1, 0.1), "visual": false, "solid": false,
		"color": null, "variant": 0, "name": name, "piece": id, "solids": [], "hp0": int(FURN[name][0]), "mat": str(FURN[name][1]),
		"first_item": set.items.size() + 1}
	set.items.append(it)
	b.piece_info[id] = {"aabb": null, "vol": {}, "item": it, "prev": b.piece}
	b.piece = id
	return id


## Done drawing piece `id`: its bounds, hitbox and debris colours.
static func end(px, id: int) -> void:
	if id <= 0:
		return
	var b = px.b
	var inf: Dictionary = b.piece_info.get(id, {})
	b.piece = int(inf.get("prev", 0))
	var it: Dictionary = inf.get("item", {})
	if it.is_empty():
		return
	if inf.aabb == null:
		it["exempt"] = true      # (drew nothing)
		return
	var bb: AABB = inf.aabb
	it.xf = Transform3D(Basis(), bb.get_center())
	it.half = (bb.size * 0.5).max(Vector3(0.04, 0.04, 0.04))
	# Colours by how much of the piece they cover.
	var cols: Array = []
	for c in inf.vol:
		cols.append([float(inf.vol[c]), c])
	cols.sort_custom(func(a, c2): return a[0] > c2[0])
	var out: Array = []
	for k in mini(cols.size(), 3):
		out.append(cols[k][1])
	it["cols"] = out
	# A bullet hitbox when the collision does not stand for the piece. Its top
	# stays below whatever breakable stands on the piece (a vase in a
	# bucket), so that rounds still find those.
	if (it.solids as Array).is_empty() or str(it.name) in HITBOX_TOO:
		var top = bb.end.y
		var set = b.target.get_node_or_null("breakables")
		if set != null:
			for j in range(int(it.first_item), set.items.size()):
				var o: Dictionary = set.items[j]
				if o.kind != "furn":
					top = minf(top, (o.xf as Transform3D).origin.y)
		if top > bb.position.y + 0.08:
			var hb = AABB(bb.position, Vector3(bb.size.x, top - bb.position.y, bb.size.z))
			it["hb"] = [Transform3D(Basis(), hb.get_center()), (hb.size * 0.5).max(Vector3(0.04, 0.04, 0.04))]
	it.erase("first_item")
	stat_pieces += 1


## A collision box of the piece being drawn (room_kit.solid): xf in the
## builder's frame. False: no piece is being drawn (collide as usual).
static func add_solid(b, xf: Transform3D, size: Vector3) -> bool:
	if not ("piece" in b) or b.piece <= 0:
		return false
	var inf: Dictionary = b.piece_info.get(b.piece, {})
	if inf.is_empty():
		return false
	(inf.item.solids as Array).append([xf, size])
	return true


## Pieces a find stands on or in never break (a stash jar on a shelf, a tin
## under the bed): call after furnishing with the finds' positions in the
## builder's frame.
static func keep(b, points: Array) -> void:
	var set = b.target.get_node_or_null("breakables")
	if set == null:
		return
	for it in set.items:
		if it.kind != "furn" or it.get("exempt", false):
			continue
		var box = AABB((it.xf as Transform3D).origin - it.half, it.half * 2.0).grow(0.3)
		for p in points:
			if p is Vector3 and box.has_point(p):
				it["exempt"] = true
				break


# =====================================================================================
# Runtime (main thread): called by breakable.gd for items of kind "furn"
# =====================================================================================

## A round or a ram on furniture item i of set s.
static func hit(s, i: int, point: Vector3, dir: Vector3, bump: bool) -> void:
	var it: Dictionary = s.items[i]
	var wpos: Vector3 = s.global_transform * (it.xf as Transform3D).origin
	var col = _shard(it)
	if it.get("exempt", false):
		Sfx.play3d(s, "thud", point, -10.0, randf_range(0.9, 1.1), 25.0)
		return
	var hp0 = int(it.hp0)
	it.hp = int(it.hp) - (BUMP_DAMAGE if bump else 1)
	if int(it.hp) <= 0:
		s._break(i, wpos, dir)
		s._report(it, wpos, bump)
		return
	if not it.get("damaged", false):
		# Counts as damaged from the first hit: the reset brings it back whole.
		it["damaged"] = true
		s._broken_count += 1
		s.set_process(true)
	it["t"] = s._time
	var staged = hp0 >= STAGED_HP
	if staged and int(it.hp) <= hp0 / 2 and not it.get("battered", false):
		# Half way: battered. Splinters / stuffing everywhere, a crunch.
		it["battered"] = true
		set_state(s.get_parent(), int(it.piece), 0.5)
		Sfx.play3d(s, "crunch", wpos, -6.0, randf_range(1.15, 1.3), 40.0)
		s._burst(point, Vector3.UP - dir * 0.5, col, 14, 0.04, 2.2)
		if str(it.mat) == "fabric":
			s._burst(point, Vector3.UP, Color(0.97, 0.96, 0.93), 10, 0.05, 1.4)
		s._report(it, wpos, bump)
		return
	Sfx.play3d(s, "tonk" if str(it.mat) == "metal" else "thud", point, -6.0 if str(it.mat) == "metal" else -3.0, randf_range(0.85, 1.15), 30.0)
	s._burst(point, -dir + Vector3.UP * 0.4, col, 5, 0.03, 1.6)


static func _shard(it: Dictionary) -> Color:
	var cols: Array = it.get("cols", [])
	if not cols.is_empty() and str(it.mat) in ["wood", "fabric", "plastic", "paper", "metal"]:
		return cols[0]
	return SHARD.get(str(it.mat), SHARD.wood)


## Item i of set s has just broken (s._break did the bookkeeping): hide it,
## drop the debris, break what stood on it. Returns the debris node.
static func on_break(s, i: int, wpos: Vector3, dir: Vector3) -> Node3D:
	var it: Dictionary = s.items[i]
	var target: Node3D = s.get_parent()
	stat_broken += 1
	it["battered"] = false
	set_state(target, int(it.piece), 1.0)
	var mat = str(it.mat)
	var box = AABB((it.xf as Transform3D).origin - it.half, it.half * 2.0)
	match mat:
		"screen":
			Sfx.play3d(s, "glass", wpos, -1.0, randf_range(0.85, 1.0), 45.0)
			Sfx.play3d(s, "spark", wpos, 0.0, randf_range(0.9, 1.1), 40.0)
			s._burst(wpos, Vector3.UP - dir * 0.3, Color(1.0, 0.82, 0.35), 18, 0.012, 3.0)
		"glass", "lamp", "ceramic":
			Sfx.play3d(s, "glass" if mat != "ceramic" else "ceramic", wpos, -1.0, randf_range(0.9, 1.1), 45.0)
		"metal":
			Sfx.play3d(s, "tonk", wpos, 0.0, randf_range(0.7, 0.85), 50.0)
		"plant":
			Sfx.play3d(s, "ceramic", wpos, -3.0, randf_range(0.8, 0.95), 35.0)
	if mat != "plant" and mat != "lamp" and mat != "glass" or box.size.length() > 1.2:
		Sfx.play3d(s, "crunch", wpos, -2.0 + minf(box.size.length() * 1.5, 3.0), randf_range(0.85, 1.05) / clampf(box.size.length() * 0.5, 0.8, 1.3), 55.0)
	s._burst(wpos, Vector3.UP - dir * 0.4, _shard(it), 18, 0.05, 2.4, box.size * 0.4)
	s._burst(wpos, Vector3.UP, Color(0.72, 0.68, 0.6), 12, 0.07, 0.9, box.size * 0.4)      # dust
	_topple(s, target, box)
	var deb = Debris.new()
	deb.name = "debris_%d" % int(it.piece)
	deb.setup(it, box, target.global_transform.basis.inverse() * dir)
	target.add_child(deb)
	return deb


## Restored (the set's reset): whole again.
static func on_restore(s, it: Dictionary) -> void:
	it["battered"] = false
	set_state(s.get_parent(), int(it.piece), 0.0)


## Breakables standing on (or in) the broken box fall with it: lamps,
## plates, the monitors on a desk.
static func _topple(s, target: Node3D, box: AABB) -> void:
	var near = AABB(box.position - Vector3(0.03, 0.0, 0.03), box.size + Vector3(0.06, 0.18, 0.06))
	for c in target.get_children():
		if not c.is_in_group("breakable_sets"):
			continue
		for j in c.items.size():
			var o: Dictionary = c.items[j]
			if o.broken or o.kind in ["furn", "picture", "window", "car"]:
				continue
			if near.has_point((o.xf as Transform3D).origin):
				var wp: Vector3 = c.global_transform * (o.xf as Transform3D).origin
				c._break(j, wp, Vector3.DOWN)


## Piece `piece` of interior `target` drawn whole (0), battered (0.5) or not
## at all (1). Meshes draw with their shared material until something is
## broken, then with a copy of it that knows the state.
static func set_state(target: Node3D, piece: int, v: float) -> void:
	if target == null or piece <= 0 or piece > MAX_PIECES:
		return
	var st: PackedFloat32Array = target.get_meta("furn_state", PackedFloat32Array())
	if st.size() != MAX_PIECES + 1:
		st.resize(MAX_PIECES + 1)
		st.fill(0.0)
	st[piece] = v
	target.set_meta("furn_state", st)
	var any = false
	for x in st:
		if x > 0.0:
			any = true
			break
	for c in target.get_children():
		if not (c is MeshInstance3D) or not String(c.name).begins_with("mesh_") or c.mesh == null:
			continue
		var mi: MeshInstance3D = c
		if not any:
			if mi.has_meta("furn_mat"):
				mi.material_override = null
				mi.remove_meta("furn_mat")
			continue
		var m: ShaderMaterial = mi.get_meta("furn_mat", null)
		if m == null:
			if mi.material_override != null:
				continue        # (somebody else's)
			var base = mi.mesh.surface_get_material(0)
			if base is ShaderMaterial and _knows_pieces((base as ShaderMaterial).shader):
				m = base.duplicate()
				m.set_shader_parameter("furn_on", true)
			elif base is BaseMaterial3D and (base as BaseMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED \
					and (base as BaseMaterial3D).vertex_color_use_as_albedo:
				m = ShaderMaterial.new()      # (builder.gd's "glow")
				m.shader = GlowShader
			else:
				continue                      # (draws no furniture)
			mi.set_meta("furn_mat", m)
			mi.set_meta("furn_base", base)
			mi.material_override = m
		m.set_shader_parameter("furn_state", st)
	sync(target)


static var _shader_ok := {}


## True for the shaders that can hide pieces (indoor_surface, town_night).
static func _knows_pieces(sh: Shader) -> bool:
	if sh == null:
		return false
	if not _shader_ok.has(sh):
		var ok = false
		for u in sh.get_shader_uniform_list():
			if str(u.get("name", "")) == "furn_state":
				ok = true
		_shader_ok[sh] = ok
	return _shader_ok[sh]


## Keeps the copies' other parameters in step with the shared materials
## (the town's lamps glow at night). Called while anything is broken.
static func sync(target: Node3D) -> void:
	for c in target.get_children():
		if c is MeshInstance3D and c.has_meta("furn_mat"):
			var base = c.get_meta("furn_base", null)
			if base is ShaderMaterial and (base as ShaderMaterial).shader != null:
				var m: ShaderMaterial = c.get_meta("furn_mat")
				for u in ["night"]:
					var v = base.get_shader_parameter(u)
					if v != null:
						m.set_shader_parameter(u, v)


# =====================================================================================
# Debris: chunks that tumble to the floor, lie there, then shrink away
# =====================================================================================

class Debris extends MultiMeshInstance3D:
	const GRAV := 9.8
	var chunks: Array = []      # {"p", "v", "basis", "w" (angular), "size", "rest", "flat"}
	var floor_y := 0.0
	var age := 0.0
	var settled := false
	static var _mesh: Mesh = null
	static var _mat: Material = null
	static var live := 0          # (tests)

	func setup(it: Dictionary, box: AABB, dir: Vector3) -> void:
		var r = RandomNumberGenerator.new()
		r.seed = hash(str(it.piece) + str(Time.get_ticks_usec()))
		floor_y = box.position.y
		var cols: Array = it.get("cols", [])
		if cols.is_empty():
			cols = [SHARD.get(str(it.mat), SHARD.wood)]
		var mat = str(it.mat)
		var sz = box.size
		var vol = sz.x * sz.y * sz.z
		var n = clampi(int(4 + vol * 6.0), 4, 14)
		var long_side = maxf(sz.x, sz.z)
		var push = dir
		push.y = 0.0
		push = push.normalized() * 0.6 if push.length() > 0.01 else Vector3.ZERO
		for k in n:
			var s: Vector3
			var col: Color = cols[0] if k % 3 != 2 or cols.size() < 2 else cols[1 + k % (cols.size() - 1)]
			match mat:
				"wood", "bunk":
					s = Vector3(r.randf_range(0.35, 0.85) * long_side, r.randf_range(0.025, 0.045), r.randf_range(0.07, 0.18))
				"fabric":
					if k == 0 and sz.y < 1.2:
						s = Vector3(sz.x * 0.8, minf(sz.y * 0.3, 0.2), sz.z * 0.8)       # the seat / mattress
					elif k % 2 == 0:
						s = Vector3(r.randf_range(0.3, 0.5), r.randf_range(0.08, 0.14), r.randf_range(0.25, 0.42))
					else:
						s = Vector3(r.randf_range(0.3, 0.7) * long_side, 0.04, r.randf_range(0.06, 0.1))
						col = cols[cols.size() - 1]
				"screen":
					s = Vector3(r.randf_range(0.12, 0.4), 0.02, r.randf_range(0.08, 0.3))
					col = Color(0.1, 0.11, 0.12) if k % 2 == 0 else cols[0]
				"glass", "lamp", "ceramic":
					s = Vector3(r.randf_range(0.05, 0.16), 0.012, r.randf_range(0.04, 0.12))
					if k % 2 == 0:
						col = SHARD[mat]
				"metal":
					s = Vector3(r.randf_range(0.2, 0.6) * long_side, 0.02, r.randf_range(0.1, 0.35))
				"plant":
					s = Vector3(r.randf_range(0.08, 0.2), r.randf_range(0.04, 0.1), r.randf_range(0.08, 0.2))
					col = [Color(0.29, 0.2, 0.14), Color("#4f8a3a"), Color("#356b2a"), Color("#b8643c")][k % 4]
				"paper":
					s = Vector3(r.randf_range(0.2, 0.45), r.randf_range(0.02, 0.12), r.randf_range(0.18, 0.4))
				_:
					s = Vector3(r.randf_range(0.1, 0.3), r.randf_range(0.04, 0.1), r.randf_range(0.08, 0.25))
			s = s.min(Vector3(maxf(long_side, 0.2), maxf(sz.y, 0.1), maxf(long_side, 0.2)))
			var p = box.position + Vector3(r.randf() * sz.x, r.randf_range(0.2, 1.0) * sz.y, r.randf() * sz.z)
			var v = Vector3(r.randf_range(-1.0, 1.0), r.randf_range(0.5, 2.0), r.randf_range(-1.0, 1.0)) + push
			var bs = Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(-0.6, 0.6))
			var flat = Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(-0.12, 0.12))
			chunks.append({"p": p, "v": v, "basis": bs, "w": Vector3(r.randf_range(-6, 6), r.randf_range(-3, 3), r.randf_range(-6, 6)),
				"size": s, "rest": false, "flat": flat, "col": col,
				"box": AABB(box.position - Vector3(0.45, 0, 0.45), box.size + Vector3(0.9, 0, 0.9))})
		if _mesh == null:
			var bm = BoxMesh.new()
			bm.size = Vector3.ONE
			_mesh = bm
			var m = StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.roughness = 0.85
			_mat = m
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _mesh
		mm.instance_count = chunks.size()
		for k in chunks.size():
			mm.set_instance_color(k, chunks[k].col)
		multimesh = mm
		material_override = _mat
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visibility_range_end = 60.0
		_apply(1.0)

	func _ready() -> void:
		live += 1

	func _exit_tree() -> void:
		live -= 1

	func _apply(scale: float) -> void:
		for k in chunks.size():
			var c: Dictionary = chunks[k]
			multimesh.set_instance_transform(k, Transform3D((c.basis as Basis).scaled_local(c.size * scale), c.p))

	func _shrink() -> void:
		age = DEBRIS_LIFE
		set_process(true)

	func _process(delta: float) -> void:
		age += delta
		if settled:
			var u = clampf((age - DEBRIS_LIFE) / 1.5, 0.0, 1.0)
			_apply(1.0 - u)
			if u >= 1.0:
				queue_free()
			return
		var dt = minf(delta, 1.0 / 30.0)
		var all_rest = true
		for k in chunks.size():
			var c: Dictionary = chunks[k]
			if c.rest:
				continue
			all_rest = false
			c.v.y -= GRAV * dt
			c.p += c.v * dt
			var bx: AABB = c.box
			c.p.x = clampf(c.p.x, bx.position.x, bx.end.x)
			c.p.z = clampf(c.p.z, bx.position.z, bx.end.z)
			var w: Vector3 = c.w
			if w.length() > 0.01:
				c.basis = (c.basis as Basis).rotated(w.normalized(), w.length() * dt).orthonormalized()
			var lie = floor_y + (c.size as Vector3).y * 0.5 + 0.004 + k * 0.003
			if c.p.y <= lie:
				c.p.y = lie
				if absf(c.v.y) > 1.2:
					c.v = Vector3(c.v.x * 0.4, -c.v.y * 0.3, c.v.z * 0.4)
					c.w = c.w * 0.4
				else:
					c.rest = true
					c.basis = c.flat
		_apply(1.0)
		if all_rest or age > 4.0:
			for k in chunks.size():
				var c: Dictionary = chunks[k]
				if not c.rest:
					c.rest = true
					c.basis = c.flat
					c.p.y = floor_y + (c.size as Vector3).y * 0.5 + 0.004 + k * 0.003
			_apply(1.0)
			settled = true
			# Lie there; wake up to shrink away.
			set_process(false)
			get_tree().create_timer(maxf(DEBRIS_LIFE - age, 0.1), false).timeout.connect(_shrink)
