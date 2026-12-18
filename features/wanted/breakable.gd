extends StaticBody3D
## Breakable props: cups, mugs, plates, flower pots, vases, bottles, lamps,
## framed pictures, computer monitors, window panes and (unbreakable, but they complain) parked
## cars. One shared system for houses, the barn and the Main Street shops.
##
## Placing (from any build code, worker thread or not, before the target node
## enters the tree):
##   const Breakable = preload("res://features/wanted/breakable.gd")
##   Breakable.add(b, "cup", xf, {"ctx": "home"})     # b: indoor builder.gd or town xb.gd
##   Breakable.table_setting(b, top_centre, size, seed, ctx)
##   Breakable.counter(b, from, to, seed, ctx)
##   Breakable.picture(b, wall_point, yaw, seed, ctx)
## xf is in the builder's coordinates (xb.gd's frame is applied). Props sit
## with their origin at the bottom centre (pictures and panes: the centre,
## +Z out of the wall). opts: "ctx" (home / shop / barn / outdoor / window /
## car: what kind of mischief it is), "half" (Vector3, windows and cars),
## "visual" + "solid" (windows that draw their own pane and block the drone
## until broken), "color".
##
## All props on one builder target share ONE node (this script): a
## StaticBody3D on the airsoft layer with one box shape per prop, and one
## MultiMesh per prop kind (a whole kitchen is a handful of draw calls).
## Rounds hit the shapes (bullet.gd calls airsoft_hit); a drone flying into a
## prop fast enough knocks it over (bump_check, called by features/wanted).
## Broken props shatter (CPU particles, a generated sound), leave a broken
## version for some kinds, and report the mischief to group "wanted"
## (report_mischief(category, position, info)). Everything resets after
## RESET_TIME once the drone is away, or as soon as it is far away; nothing
## is saved.

const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const PcStation = preload("res://features/pc/pc_station.gd")
const Furniture = preload("res://features/wanted/furniture.gd")
const FurnBody = preload("res://features/wanted/furn_body.gd")
const SELF_PATH := "res://features/wanted/breakable.gd"

const RESET_TIME := 150.0
const RESET_FAR := 140.0           # reset at once beyond this distance
const RESET_NEAR := 25.0           # ... never while the drone is this close
const DRAW_RANGE := 70.0
const BUMP_MARGIN := 0.06

const CERAMIC := ["#f2efe6", "#3d6fb0", "#c0453a", "#e5b84a", "#5f9a6a", "#e9e1d0", "#2f3a4a"]
const TERRACOTTA := Color("#b8643c")
const PLANT := Color("#4d8a3a")
const PLANT_D := Color("#356b2a")
const SOIL := Color("#4a3424")

## half: hitbox half extents; cy: hitbox centre height above the origin;
## hp: hits to break (-1 never); bump: drone speed (m/s) that knocks it over.
const KINDS := {
	"cup": {"half": Vector3(0.045, 0.05, 0.045), "cy": 0.045, "hp": 1, "bump": 1.6, "snd": "ceramic", "shard": Color(0.95, 0.94, 0.9)},
	"mug": {"half": Vector3(0.065, 0.055, 0.05), "cy": 0.05, "hp": 1, "bump": 1.6, "snd": "ceramic", "shard": Color(0.9, 0.9, 0.88)},
	"plate": {"half": Vector3(0.11, 0.025, 0.11), "cy": 0.012, "hp": 1, "bump": 2.0, "snd": "ceramic", "shard": Color(0.96, 0.96, 0.95)},
	"pot": {"half": Vector3(0.11, 0.17, 0.11), "cy": 0.16, "hp": 1, "bump": 2.4, "snd": "ceramic", "shard": TERRACOTTA},
	"vase": {"half": Vector3(0.075, 0.16, 0.075), "cy": 0.15, "hp": 1, "bump": 1.8, "snd": "ceramic", "shard": Color(0.4, 0.55, 0.8)},
	"bottle": {"half": Vector3(0.045, 0.15, 0.045), "cy": 0.14, "hp": 1, "bump": 1.8, "snd": "glass", "shard": Color(0.35, 0.6, 0.35)},
	"lamp": {"half": Vector3(0.13, 0.21, 0.13), "cy": 0.2, "hp": 1, "bump": 2.2, "snd": "ceramic", "shard": Color(0.95, 0.9, 0.75)},
	"picture": {"half": Vector3(0.27, 0.22, 0.035), "cy": 0.0, "hp": 2, "bump": 3.0, "snd": "glass", "shard": Color(0.85, 0.92, 0.95)},
	"window": {"half": Vector3(0.5, 0.5, 0.06), "cy": 0.0, "hp": 1, "bump": 5.0, "snd": "glass", "shard": Color(0.75, 0.88, 0.95)},
	"car": {"half": Vector3(2.3, 0.8, 0.95), "cy": 0.0, "hp": -1, "bump": 99.0, "snd": "tonk", "shard": Color(1.0, 0.8, 0.3)},
	# A computer monitor (features/pc): origin at the screen's centre, +Z out
	# of the screen, "half" the whole monitor. Shows the idle WhoopOS desktop
	# over the baked screen; shot, it goes black and cracked and can't be used.
	"monitor": {"half": Vector3(0.25, 0.175, 0.03), "cy": 0.0, "hp": 1, "bump": 6.0, "snd": "glass", "shard": Color(0.12, 0.13, 0.15)},
	# A piece of furniture baked into the interior (features/wanted/
	# furniture.gd): origin at its middle, "half" its bounds, hits per item.
	"furn": {"half": Vector3(0.3, 0.3, 0.3), "cy": 0.0, "hp": 4, "bump": 4.0, "snd": "clatter", "shard": Color(0.55, 0.38, 0.22)},
}

## Mischief category reported to features/wanted for each context.
const CATEGORY := {"home": "property_home", "barn": "property_home", "shop": "property_shop", "outdoor": "clutter",
	"window": "window", "car": "parked_car", "hobby": "hobby_shop", "sheriff": "sheriff_office"}

static var _meshes := {}
static var _materials := {}
static var _shapes := {}

## Items as placed: {"kind", "xf" (local to this node's parent target), "ctx",
## "half", "visual", "solid", "color", "variant"}. Runtime adds "hp",
## "broken", "t", "remnant".
var items: Array = []
var built := false
var solid_body: StaticBody3D = null
var _mm := {}                      # mesh key -> [MultiMeshInstance3D, [item indices]]
var _shape_nodes: Array = []       # item index -> CollisionShape3D
var _solid_nodes := {}             # item index -> CollisionShape3D (layer 1)
var furn_body: StaticBody3D = null # furniture collision (layer 1, answers rounds)
var _furn_nodes := {}              # item index -> [CollisionShape3D] in furn_body
var next_piece := 0                # furniture piece ids handed out (build time)
var _local_aabb := AABB()
var _broken_count := 0
var _reset_tick := 0.0
var _alarm_cd := 0.0
var _time := 0.0

# Stats (tests)
static var stat_broken := 0
static var stat_hits := 0
static var stat_bump_usec := 0


# =====================================================================================
# Placement helpers (static)
# =====================================================================================

static func add(b, kind: String, xf: Transform3D, opts := {}) -> void:
	var builder = b
	var base = Transform3D.IDENTITY
	if "base" in b:     # town xb.gd wrapper
		builder = b.b
		base = b.base
	var set = set_for(builder.target)
	var it = {"kind": kind, "xf": base * xf, "ctx": str(opts.get("ctx", "home")), "half": opts.get("half", null),
		"visual": bool(opts.get("visual", false)), "solid": bool(opts.get("solid", false)),
		"color": opts.get("color", null), "variant": int(opts.get("variant", 0))}
	set.items.append(it)


## The breakable set of a build target (made on first use).
static func set_for(target: Node3D) -> Node:
	var set = target.get_node_or_null("breakables")
	if set == null:
		set = StaticBody3D.new()
		set.set_script(load(SELF_PATH))
		set.name = "breakables"
		target.add_child(set)
	return set


## Hits a fresh item takes (furniture: its own count).
static func _hp0(it: Dictionary) -> int:
	if it.has("hp0"):
		return int(it.hp0)
	return int(KINDS.get(it.kind, KINDS.cup).hp)


static func _r(seed_value: int) -> RandomNumberGenerator:
	var r = RandomNumberGenerator.new()
	r.seed = seed_value
	return r


static func _ceramic(r: RandomNumberGenerator) -> Color:
	return Color(CERAMIC[r.randi() % CERAMIC.size()])


## Plates and cups (and maybe a vase) on a table top centred at `top`
## (the top surface), size x/z.
static func table_setting(b, top: Vector3, size: Vector2, seed_value: int, ctx := "home", yaw := 0.0) -> void:
	var r = _r(seed_value)
	var bs = Basis(Vector3.UP, yaw)
	var seats = []
	if size.x >= size.y:
		for k in ([-0.3, 0.3] if size.x < 1.4 else [-0.55, 0.0, 0.55]):
			seats.append(Vector3(k * size.x, 0, size.y * 0.27))
			seats.append(Vector3(k * size.x, 0, -size.y * 0.27))
	else:
		for k in [-0.3, 0.3]:
			seats.append(Vector3(size.x * 0.27, 0, k * size.y))
			seats.append(Vector3(-size.x * 0.27, 0, k * size.y))
	for s in seats:
		if r.randf() < 0.25:
			continue
		var p = top + bs * s
		add(b, "plate", Transform3D(bs, p), {"ctx": ctx})
		var cup_off = bs * Vector3(0.16 * signf(s.x if s.x != 0.0 else 1.0), 0, 0.06 * -signf(s.z if s.z != 0.0 else 1.0))
		if r.randf() < 0.75:
			add(b, "cup" if r.randf() < 0.5 else "mug", Transform3D(Basis(Vector3.UP, r.randf() * TAU), p + cup_off), {"ctx": ctx, "color": _ceramic(r)})
	if r.randf() < 0.7:
		add(b, "vase" if r.randf() < 0.6 else "pot", Transform3D(Basis(Vector3.UP, r.randf() * TAU), top), {"ctx": ctx, "color": _ceramic(r)})


## Mugs, bottles, a pot plant and a stack of plates along a counter top
## (from -> to on the top surface).
static func counter(b, from: Vector3, to: Vector3, seed_value: int, ctx := "home") -> void:
	var r = _r(seed_value)
	var len = from.distance_to(to)
	if len < 0.3:
		return
	var n = clampi(int(len / 0.45), 1, 9)
	var kinds = ["mug", "cup", "bottle", "pot", "mug", "plate", "vase", "cup", "bottle"]
	for i in n:
		var u = (i + 0.5) / n + r.randf_range(-0.15, 0.15) / n
		var p = from.lerp(to, u)
		var k: String = kinds[(i + r.randi() % 3) % kinds.size()]
		add(b, k, Transform3D(Basis(Vector3.UP, r.randf() * TAU), p), {"ctx": ctx, "color": _ceramic(r)})


## A framed picture on a wall: `p` on the wall surface, `yaw` turns +Z (out of
## the picture) away from the wall.
static func picture(b, p: Vector3, yaw: float, seed_value: int, ctx := "home") -> void:
	var bs = Basis(Vector3.UP, yaw)
	add(b, "picture", Transform3D(bs, p + bs * Vector3(0, 0, 0.03)), {"ctx": ctx, "variant": absi(seed_value) % 3})


# =====================================================================================
# Runtime
# =====================================================================================

func _ready() -> void:
	if built:
		return
	built = true
	collision_layer = AirsoftBody.LAYER
	collision_mask = 0
	add_to_group("breakable_sets")
	var by_mesh := {}
	for i in items.size():
		var it: Dictionary = items[i]
		var def: Dictionary = KINDS.get(it.kind, KINDS.cup)
		it["hp"] = _hp0(it)
		it["broken"] = false
		it["remnant"] = null
		it["t"] = 0.0
		var half: Vector3 = it.half if it.half != null else def.half
		it["half"] = half
		if it.kind == "furn":
			_ready_furn(i, it)
			continue
		var cs = CollisionShape3D.new()
		cs.shape = _box_shape(half)
		cs.transform = it.xf * Transform3D(Basis(), Vector3(0, def.cy, 0))
		cs.set_meta("item", i)
		add_child(cs)
		_shape_nodes.append(cs)
		var c = it.xf * Vector3(0, def.cy, 0)
		_local_aabb = AABB(c, Vector3.ZERO) if i == 0 else _local_aabb.expand(c)
		if it.solid:
			if solid_body == null:
				solid_body = StaticBody3D.new()
				solid_body.name = "solid"
				add_child(solid_body)
			var ss = CollisionShape3D.new()
			ss.shape = _box_shape(Vector3(half.x, half.y, 0.03))
			ss.transform = cs.transform
			solid_body.add_child(ss)
			_solid_nodes[i] = ss
		var key = _mesh_key(it)
		if key != "":
			if not by_mesh.has(key):
				by_mesh[key] = []
			by_mesh[key].append(i)
	_local_aabb = _local_aabb.grow(1.0)
	for key in by_mesh:
		var idx: Array = by_mesh[key]
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _mesh(key)
		mm.instance_count = idx.size()
		for j in idx.size():
			var it: Dictionary = items[idx[j]]
			mm.set_instance_transform(j, _visual_xf(it))
			var col = Color.WHITE
			if it.color is Color and key in ["cup", "mug", "vase", "lamp", "pane"]:
				col = it.color
			mm.set_instance_color(j, col)
		var mmi = MultiMeshInstance3D.new()
		mmi.name = "mm_" + key.replace(":", "_")
		mmi.multimesh = mm
		mmi.material_override = _material("glass" if key == "pane" else ("screen" if key == "screen" else "solid"))
		mmi.visibility_range_end = DRAW_RANGE if key != "pane" else 400.0
		mmi.visibility_range_end_margin = 8.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if key in ["plate", "cup", "pane", "screen"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mmi)
		_mm[key] = [mmi, idx]
	set_process(false)
	if _mm.has("screen"):
		# Computers here: features/pc finds them through this group.
		add_to_group("pc_monitor_sets")
		PcStation.ensure(self)


## A furniture item: its collision boxes on furn_body, a bullet hitbox if
## it has one ("hb"), its bounds in _local_aabb (for bumps).
func _ready_furn(i: int, it: Dictionary) -> void:
	var cs: CollisionShape3D = null
	if it.has("hb") and not it.get("exempt", false):
		cs = CollisionShape3D.new()
		cs.shape = _box_shape(it.hb[1])
		cs.transform = it.hb[0]
		cs.set_meta("item", i)
		add_child(cs)
	_shape_nodes.append(cs)
	var list: Array = []
	for sd in it.get("solids", []):
		if furn_body == null:
			furn_body = StaticBody3D.new()
			furn_body.set_script(FurnBody)
			furn_body.name = "furniture"
			furn_body.collision_mask = 0
			add_child(furn_body)
		var ss = CollisionShape3D.new()
		var bs = BoxShape3D.new()
		bs.size = sd[1]
		ss.shape = bs
		ss.transform = sd[0]
		ss.set_meta("item", i)
		furn_body.add_child(ss)
		list.append(ss)
	_furn_nodes[i] = list
	var c: Vector3 = (it.xf as Transform3D).origin
	var h: Vector3 = it.half
	for p in [c - h, c + h]:
		_local_aabb = AABB(p, Vector3.ZERO) if i == 0 and p == c - h else _local_aabb.expand(p)


## A round on furn_body (furn_body.gd).
func furn_hit(body: StaticBody3D, point: Vector3, from_pos: Vector3, shape_index: int) -> void:
	var owner_id = body.shape_find_owner(shape_index)
	var node = body.shape_owner_get_owner(owner_id) if owner_id >= 0 else null
	if node == null or not node.has_meta("item"):
		return
	stat_hits += 1
	hit_item(int(node.get_meta("item")), point, (point - from_pos).normalized(), false)


func _mesh_key(it: Dictionary) -> String:
	match it.kind:
		"window":
			return "pane" if it.visual else ""
		"car", "furn":
			return ""
		"picture":
			return "picture:%d" % it.variant
		"monitor":
			return "screen"
	return it.kind


func _visual_xf(it: Dictionary) -> Transform3D:
	if it.kind == "window":
		var h: Vector3 = it.half
		return it.xf * Transform3D(Basis.from_scale(Vector3(h.x * 2.0, h.y * 2.0, 1.0)), Vector3.ZERO)
	if it.kind == "monitor":
		return it.xf * Transform3D(Basis.from_scale(screen_size(it)), Vector3(0, 0, 0.002))
	return it.xf


## A monitor's visible screen (x, y; z = 1) inside its bezel ("half").
static func screen_size(it: Dictionary) -> Vector3:
	var h: Vector3 = it.half
	return Vector3(h.x * 2.0 * 0.88, h.y * 2.0 * 0.84, 1.0)


func _process(delta: float) -> void:
	_time += delta
	_alarm_cd = maxf(0.0, _alarm_cd - delta)
	_reset_tick -= delta
	if _reset_tick > 0.0:
		return
	_reset_tick = 1.0
	if _broken_count <= 0 and _alarm_cd <= 0.0:
		set_process(false)
		return
	if not _furn_nodes.is_empty():
		Furniture.sync(get_parent())
	var cam = get_viewport().get_camera_3d()
	var d = INF
	if cam:
		d = (global_transform * _local_aabb.get_center()).distance_to(cam.global_position)
	for i in items.size():
		var it: Dictionary = items[i]
		if not it.broken and not it.get("damaged", false):
			continue
		if d > RESET_FAR or (d > RESET_NEAR and _time - float(it.t) > RESET_TIME):
			_restore(i)


## Restores every broken prop at once (tests, a new day...).
func reset_all() -> void:
	for i in items.size():
		if items[i].broken or items[i].get("damaged", false) or int(items[i].hp) != _hp0(items[i]):
			_restore(i)


func broken_count() -> int:
	return _broken_count


## Called by bullet.gd for a round that hit one of our shapes.
func airsoft_hit(point: Vector3, from_pos: Vector3, shape_index := 0) -> void:
	var i = _item_for_shape(shape_index)
	if i < 0:
		return
	stat_hits += 1
	hit_item(i, point, (point - from_pos).normalized(), false)


func _item_for_shape(shape_index: int) -> int:
	var owner_id = shape_find_owner(shape_index)
	var node = shape_owner_get_owner(owner_id) if owner_id >= 0 else null
	if node == null or not node.has_meta("item"):
		return -1
	return int(node.get_meta("item"))


## One hit (a round or a bump) on item i.
func hit_item(i: int, point: Vector3, dir: Vector3, bump: bool) -> void:
	var it: Dictionary = items[i]
	if it.broken:
		return
	if it.kind == "furn":
		Furniture.hit(self, i, point, dir, bump)
		return
	var def: Dictionary = KINDS.get(it.kind, KINDS.cup)
	var wpos: Vector3 = global_transform * (it.xf * Vector3(0, def.cy, 0))
	if int(it.hp) < 0:
		# A parked car: a dent, sparks and (now and then) the alarm.
		Sfx.play3d(self, "tonk", point, -2.0, randf_range(0.9, 1.1), 50.0)
		_burst(point, -dir, def.shard, 8, 0.03, 2.5)
		if _alarm_cd <= 0.0:
			_alarm_cd = 6.0
			Sfx.play3d(self, "honk", wpos, 0.0, 1.0, 80.0)
			set_process(true)
		_report(it, wpos, bump)
		return
	it.hp = int(it.hp) - 1
	if it.kind == "picture" and int(it.hp) > 0:
		# First hit: the glass cracks and it swings crooked on its nail.
		Sfx.play3d(self, "glass", wpos, -6.0, 1.3, 30.0)
		var tilt = (0.35 if randf() < 0.5 else -0.35)
		var crooked = it.xf * Transform3D(Basis(), Vector3(0, 0.2, 0)) * Transform3D(Basis(Vector3.BACK, tilt), Vector3(0, -0.2, 0))
		_set_instance(i, crooked, Color(0.8, 0.82, 0.85))
		var crack = _overlay(i, "crack", crooked * Transform3D(Basis.from_scale(Vector3(0.4, 0.32, 1.0)), Vector3(0, 0, 0.02)))
		it["remnant"] = crack
		it["t"] = _time
		_broken_count += 1     # counts as damaged: reset brings it back straight
		it["damaged"] = true
		set_process(true)
		_burst(wpos, global_transform.basis * (it.xf.basis * Vector3.BACK), def.shard, 5, 0.02, 1.2)
		_report(it, wpos, bump)
		return
	_break(i, wpos, dir)
	if it.kind == "window":
		_break_twins(wpos)
	_report(it, wpos, bump)


## A pane in the same spot in another set (a site that got built twice:
## features/poi/poi.gd can queue a POI again while its first build is still
## on the worker, leaving two identical Main Streets) breaks with this one,
## quietly; otherwise its solid glass keeps the "broken" window shut.
func _break_twins(wpos: Vector3) -> void:
	if not is_inside_tree():
		return
	for s in get_tree().get_nodes_in_group("breakable_sets"):
		if s == self or not s.is_inside_tree():
			continue
		var inv: Transform3D = s.global_transform.affine_inverse()
		var lp = inv * wpos
		if not s._local_aabb.has_point(lp):
			continue
		for j in s.items.size():
			var o: Dictionary = s.items[j]
			if o.kind != "window" or o.broken:
				continue
			if (o.xf * Vector3.ZERO).distance_to(lp) < 0.05:
				s._break(j, wpos, Vector3.ZERO, true)


func _report(it: Dictionary, wpos: Vector3, bump: bool) -> void:
	if not is_inside_tree():
		return
	var cat: String = CATEGORY.get(it.ctx, "clutter")
	get_tree().call_group("wanted", "report_mischief", cat, wpos, {"kind": it.kind, "bump": bump, "ctx": it.ctx})
	get_tree().call_group("achievements", "on_mischief", cat)


func _break(i: int, wpos: Vector3, dir: Vector3, quiet := false) -> void:
	var it: Dictionary = items[i]
	var def: Dictionary = KINDS.get(it.kind, KINDS.cup)
	if it.get("damaged", false):
		_broken_count -= 1
		it["damaged"] = false
	it.broken = true
	it.t = _time
	_broken_count += 1
	stat_broken += 1
	set_process(true)
	if is_instance_valid(it.remnant):
		it.remnant.queue_free()
	it.remnant = null
	_enable_shapes(i, false)
	var out = global_transform.basis * (it.xf.basis * Vector3.BACK)
	match it.kind:
		"furn":
			it.remnant = Furniture.on_break(self, i, wpos, dir)
		"window":
			var h: Vector3 = it.half
			_set_instance(i, Transform3D(Basis.from_scale(Vector3.ZERO), it.xf.origin), Color.WHITE)
			# A window you can fly through (solid: it was the only thing in
			# the hole) keeps just the glass teeth round the frame, in the
			# pane's plane, drawn from both sides. One over a solid wall gets
			# the dark jagged hole too.
			var open = bool(it.solid)
			it.remnant = _overlay(i, "broken_frame" if open else "broken_pane",
				it.xf * Transform3D(Basis.from_scale(Vector3(h.x * 2.0, h.y * 2.0, 1.0)), Vector3(0, 0, 0.0 if open else 0.035)))
			if not quiet:
				Sfx.play3d(self, "glass", wpos, 0.0, randf_range(0.9, 1.1), 60.0)
				_burst(wpos, -dir if dir.dot(out) < 0.0 else out, def.shard, 26, 0.05, 2.5, Vector3(h.x, h.y, 0.02))
		"picture":
			_set_instance(i, Transform3D(Basis.from_scale(Vector3.ZERO), it.xf.origin), Color.WHITE)
			it.remnant = _fallen_picture(i)
			Sfx.play3d(self, "clatter", wpos, -2.0, randf_range(0.9, 1.1), 35.0)
			Sfx.play3d(self, "glass", wpos, -8.0, 1.2, 30.0)
			_burst(wpos, out, def.shard, 10, 0.025, 1.5)
		"monitor":
			# The desktop goes out: a black, cracked screen, sparks and glass.
			_set_instance(i, Transform3D(Basis.from_scale(Vector3.ZERO), it.xf.origin), Color.WHITE)
			it.remnant = _overlay(i, "screen_broken", it.xf * Transform3D(Basis.from_scale(screen_size(it)), Vector3(0, 0, 0.003)))
			Sfx.play3d(self, "glass", wpos, -2.0, randf_range(1.1, 1.3), 40.0)
			Sfx.play3d(self, "spark", wpos, 0.0, randf_range(0.9, 1.1), 40.0)
			_burst(wpos, out, Color(1.0, 0.82, 0.35), 16, 0.012, 3.0)
			_burst(wpos, out + Vector3.UP * 0.3, def.shard, 10, 0.02, 1.6)
		_:
			_set_instance(i, Transform3D(Basis.from_scale(Vector3.ZERO), it.xf.origin), Color.WHITE)
			if it.kind == "pot":
				it.remnant = _overlay(i, "pot_broken", it.xf)
			var col: Color = def.shard
			if it.color is Color and it.kind in ["cup", "mug", "vase"]:
				col = it.color
			Sfx.play3d(self, def.snd, wpos, -3.0, randf_range(0.9, 1.15), 35.0)
			_burst(wpos, Vector3.UP + dir * 0.5, col, 12, 0.02, 1.8)
			if it.kind == "pot":
				_burst(wpos, Vector3.UP, SOIL, 8, 0.03, 1.2)


func _restore(i: int) -> void:
	var it: Dictionary = items[i]
	if it.broken or it.get("damaged", false):
		_broken_count -= 1
	it.broken = false
	it["damaged"] = false
	it.hp = _hp0(it)
	if is_instance_valid(it.remnant):
		it.remnant.queue_free()
	it.remnant = null
	_enable_shapes(i, true)
	if it.kind == "furn":
		Furniture.on_restore(self, it)
		return
	var col = Color.WHITE
	if it.color is Color and (it.kind in ["cup", "mug", "vase", "lamp"] or (it.kind == "window" and it.visual)):
		col = it.color
	_set_instance(i, _visual_xf(it), col)


func _enable_shapes(i: int, on: bool) -> void:
	if _shape_nodes[i] != null:
		_shape_nodes[i].set_deferred("disabled", not on)
	if _solid_nodes.has(i):
		_solid_nodes[i].set_deferred("disabled", not on)
	for cs in _furn_nodes.get(i, []):
		cs.set_deferred("disabled", not on)


func _set_instance(i: int, xf: Transform3D, col: Color) -> void:
	var key = _mesh_key(items[i])
	if not _mm.has(key):
		return
	var e = _mm[key]
	var j = (e[1] as Array).find(i)
	if j < 0:
		return
	var mm: MultiMesh = e[0].multimesh
	mm.set_instance_transform(j, xf)
	mm.set_instance_color(j, col)


func _overlay(_i: int, key: String, xf: Transform3D) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = _mesh(key)
	mi.material_override = _material("shard" if key in ["broken_pane", "broken_frame", "crack", "screen_broken"] else "solid")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = DRAW_RANGE * 2.0
	mi.transform = xf
	add_child(mi)
	return mi


# The frame drops to the floor (or the sill) and lies there, face down.
func _fallen_picture(i: int) -> MeshInstance3D:
	var it: Dictionary = items[i]
	var mi = _overlay(i, "picture:%d" % it.variant, it.xf)
	if not is_inside_tree():
		return mi
	var wp: Vector3 = global_transform * it.xf.origin
	var out = (global_transform.basis * (it.xf.basis * Vector3.BACK)).normalized()
	var space = get_world_3d().direct_space_state
	var from = wp + out * 0.25
	var hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - Vector3(0, 4.0, 0), 1))
	var floor_y = hit.position.y if not hit.is_empty() else wp.y - 1.4
	var end_g = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5).rotated(Vector3.UP, atan2(out.x, out.z)) , Vector3(from.x, floor_y + 0.02, from.z))
	var end_l = global_transform.affine_inverse() * end_g
	var tw = mi.create_tween()
	tw.tween_property(mi, "transform", end_l, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	return mi


func _burst(pos: Vector3, dir: Vector3, col: Color, amount: int, size: float, speed: float, extent := Vector3.ZERO) -> void:
	if not is_inside_tree():
		return
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 1.0
	p.local_coords = false
	var m = BoxMesh.new()
	m.size = Vector3(size, size * 0.4, size * 0.8)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.3
	m.material = mat
	p.mesh = m
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.spread = 65.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.8, 0)
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.particle_flag_rotate_y = true
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	if extent != Vector3.ZERO:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = extent
	get_parent().add_child(p)
	p.global_position = pos
	if extent != Vector3.ZERO:
		p.global_basis = global_basis * Basis(Vector3.UP, 0.0)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Drone bumps: called by features/wanted each physics tick with the drone's
## position and velocity. Knocks over (breaks) props it flies into.
static func bump_check(tree: SceneTree, pos: Vector3, vel: Vector3) -> int:
	var speed = vel.length()
	if speed < 1.5:
		return 0
	var t0 = Time.get_ticks_usec()
	var n = 0
	for s in tree.get_nodes_in_group("breakable_sets"):
		n += s._bump(pos, vel, speed)
	stat_bump_usec = Time.get_ticks_usec() - t0
	return n


func _bump(pos: Vector3, vel: Vector3, speed: float) -> int:
	if not is_inside_tree():
		return 0
	var inv = global_transform.affine_inverse()
	var lp = inv * pos
	if not _local_aabb.has_point(lp):
		return 0
	var n = 0
	for i in items.size():
		var it: Dictionary = items[i]
		if it.broken:
			continue
		if it.kind == "furn":
			# Rammed: a hit (two) when flying into it fast, once per pass.
			if speed < Furniture.BUMP_SPEED or it.get("exempt", false) or _time - float(it.get("bt", -9.0)) < Furniture.BUMP_COOLDOWN:
				continue
			var c: Vector3 = (it.xf as Transform3D).origin
			var fh: Vector3 = it.half
			var m = Furniture.BUMP_MARGIN
			if absf(lp.x - c.x) < fh.x + m and absf(lp.y - c.y) < fh.y + m and absf(lp.z - c.z) < fh.z + m:
				var lv = inv.basis * vel
				if lv.dot(c - lp) > 0.0:
					it["bt"] = _time
					hit_item(i, pos, vel.normalized(), true)
					n += 1
			continue
		var def: Dictionary = KINDS.get(it.kind, KINDS.cup)
		if speed < float(def.bump):
			continue
		var q = (it.xf * Transform3D(Basis(), Vector3(0, def.cy, 0))).affine_inverse() * lp
		var h: Vector3 = it.half
		if absf(q.x) < h.x + BUMP_MARGIN and absf(q.y) < h.y + BUMP_MARGIN and absf(q.z) < h.z + BUMP_MARGIN + 0.04:
			# Knock it over: break, unless it is a picture's first hit.
			hit_item(i, pos, vel.normalized(), true)
			if it.kind == "picture" and not it.broken:
				hit_item(i, pos, vel.normalized(), true)
			n += 1
	return n


# =====================================================================================
# Meshes (built once, shared)
# =====================================================================================

static func _box_shape(half: Vector3) -> BoxShape3D:
	var key = "%.3f,%.3f,%.3f" % [half.x, half.y, half.z]
	if not _shapes.has(key):
		var s = BoxShape3D.new()
		s.size = half * 2.0
		_shapes[key] = s
	return _shapes[key]


static func _material(key: String) -> Material:
	if not _materials.has(key):
		var m = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		if key == "glass":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.05
			m.metallic = 0.4
			m.albedo_color = Color(1, 1, 1, 0.55)
			m.cull_mode = BaseMaterial3D.CULL_DISABLED    # seen from inside too
		elif key == "screen":
			# The idle desktop (features/pc): one shared static texture, lit
			# from inside like the baked screen glow under it.
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_texture = PcStation.idle_texture()
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		elif key == "shard":
			# Broken glass / cracks: thin one-sided bits, seen from both sides.
			m.roughness = 0.2
			m.metallic = 0.3
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		else:
			m.roughness = 0.55
		_materials[key] = m
	return _materials[key]


static func _mesh(key: String) -> Mesh:
	if not _meshes.has(key):
		_meshes[key] = _build_mesh(key)
	return _meshes[key]


static func _prim(st: SurfaceTool, prim: PrimitiveMesh, xf: Transform3D, col: Color) -> void:
	var arr = prim.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var nb = xf.basis.inverse().transposed()
	for k in idx:
		st.set_color(col)
		st.set_normal((nb * nn[k]).normalized())
		st.add_vertex(xf * v[k])


static func _cyl(top: float, bottom: float, h: float, seg := 10) -> CylinderMesh:
	var m = CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = seg
	m.rings = 0
	return m


static func _bx(size: Vector3) -> BoxMesh:
	var m = BoxMesh.new()
	m.size = size
	return m


static func _sph(r: float) -> SphereMesh:
	var m = SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 8
	m.rings = 4
	return m


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n = (b - a).cross(c - a).normalized()
	for p in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


static func _build_mesh(key: String) -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var T = func(x, y, z): return Transform3D(Basis(), Vector3(x, y, z))
	var W = Color(1, 1, 1)
	match key:
		"cup":
			_prim(st, _cyl(0.04, 0.032, 0.085), T.call(0, 0.0425, 0), W)
			_prim(st, _cyl(0.034, 0.034, 0.004), T.call(0, 0.084, 0), Color(0.35, 0.22, 0.14))   # coffee
		"mug":
			_prim(st, _cyl(0.042, 0.042, 0.1), T.call(0, 0.05, 0), W)
			var tor = TorusMesh.new()
			tor.inner_radius = 0.018
			tor.outer_radius = 0.03
			tor.rings = 8
			tor.ring_segments = 4
			_prim(st, tor, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.047, 0.05, 0)), W)
			_prim(st, _cyl(0.037, 0.037, 0.004), T.call(0, 0.096, 0), Color(0.3, 0.18, 0.1))
		"plate":
			_prim(st, _cyl(0.11, 0.075, 0.018, 14), T.call(0, 0.009, 0), Color(0.97, 0.97, 0.95))
			_prim(st, _cyl(0.111, 0.111, 0.004, 14), T.call(0, 0.017, 0), Color(0.35, 0.5, 0.8))
			_prim(st, _cyl(0.085, 0.085, 0.003, 14), T.call(0, 0.0185, 0), Color(0.97, 0.97, 0.95))
		"pot":
			_prim(st, _cyl(0.1, 0.075, 0.16), T.call(0, 0.08, 0), TERRACOTTA)
			_prim(st, _cyl(0.108, 0.108, 0.03), T.call(0, 0.155, 0), TERRACOTTA.darkened(0.1))
			_prim(st, _cyl(0.092, 0.092, 0.01), T.call(0, 0.16, 0), SOIL)
			for k in 5:
				var a = k * TAU / 5.0
				_prim(st, _sph(0.06), Transform3D(Basis.from_scale(Vector3(0.7, 1.5, 0.7)).rotated(Vector3(cos(a), 0, sin(a)), 0.35), Vector3(cos(a) * 0.04, 0.24, sin(a) * 0.04)), PLANT if k % 2 == 0 else PLANT_D)
			_prim(st, _sph(0.05), T.call(0, 0.3, 0), PLANT)
		"pot_broken":
			_prim(st, _cyl(0.08, 0.075, 0.05), T.call(0, 0.025, 0), TERRACOTTA)
			for k in 4:
				var a = k * TAU / 4.0 + 0.4
				_prim(st, _bx(Vector3(0.06, 0.012, 0.05)), Transform3D(Basis(Vector3.UP, a), Vector3(cos(a) * 0.14, 0.006, sin(a) * 0.14)), TERRACOTTA)
			_prim(st, _sph(0.09), Transform3D(Basis.from_scale(Vector3(1.4, 0.4, 1.2)), Vector3(0.05, 0.02, 0.02)), SOIL)
			_prim(st, _sph(0.06), Transform3D(Basis.from_scale(Vector3(1.6, 0.6, 0.8)), Vector3(0.12, 0.04, -0.03)), PLANT)
		"vase":
			_prim(st, _cyl(0.035, 0.06, 0.12), T.call(0, 0.06, 0), W)
			_prim(st, _sph(0.07), T.call(0, 0.15, 0), W)
			_prim(st, _cyl(0.03, 0.04, 0.09), T.call(0, 0.24, 0), W)
			_prim(st, _sph(0.035), T.call(0.02, 0.31, 0), Color(0.95, 0.85, 0.3))
			_prim(st, _sph(0.03), T.call(-0.025, 0.3, 0.015), Color(0.9, 0.4, 0.5))
		"bottle":
			_prim(st, _cyl(0.035, 0.035, 0.18), T.call(0, 0.09, 0), Color(0.28, 0.5, 0.3))
			_prim(st, _cyl(0.014, 0.035, 0.06), T.call(0, 0.21, 0), Color(0.28, 0.5, 0.3))
			_prim(st, _cyl(0.013, 0.013, 0.04), T.call(0, 0.26, 0), Color(0.28, 0.5, 0.3))
			_prim(st, _bx(Vector3(0.05, 0.06, 0.072)), T.call(0, 0.09, 0), Color(0.92, 0.88, 0.75))
		"lamp":
			_prim(st, _cyl(0.04, 0.07, 0.18), T.call(0, 0.09, 0), W)
			_prim(st, _cyl(0.008, 0.008, 0.08), T.call(0, 0.22, 0), Color(0.6, 0.6, 0.6))
			_prim(st, _cyl(0.07, 0.12, 0.14), T.call(0, 0.32, 0), Color(0.97, 0.92, 0.78))
		"screen":
			# Unit quad facing +Z (scaled per monitor), UVs for the desktop.
			# (clockwise seen from +Z: Godot's front face)
			var q = [[Vector3(-0.5, -0.5, 0), Vector2(0, 1)], [Vector3(0.5, 0.5, 0), Vector2(1, 0)], [Vector3(0.5, -0.5, 0), Vector2(1, 1)],
				[Vector3(-0.5, -0.5, 0), Vector2(0, 1)], [Vector3(-0.5, 0.5, 0), Vector2(0, 0)], [Vector3(0.5, 0.5, 0), Vector2(1, 0)]]
			for v in q:
				st.set_color(W)
				st.set_normal(Vector3.BACK)
				st.set_uv(v[1])
				st.add_vertex(v[0])
		"screen_broken":
			# Unit dead screen: black glass, a star of cracks off-centre, a
			# couple of stuck-pixel lines.
			var dark = Color(0.025, 0.03, 0.035)
			_tri(st, Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0.5, 0.5, 0), dark)
			_tri(st, Vector3(-0.5, -0.5, 0), Vector3(0.5, 0.5, 0), Vector3(-0.5, 0.5, 0), dark)
			var r = RandomNumberGenerator.new()
			r.seed = 23
			var c0 = Vector3(0.12, 0.08, 0.001)
			for k in 9:
				var a = k * TAU / 9.0 + r.randf_range(-0.25, 0.25)
				var d = Vector3(cos(a), sin(a), 0)
				var sd = Vector3(-d.y, d.x, 0) * 0.008
				var l = r.randf_range(0.3, 0.75)
				var tip = c0 + d * l
				tip.x = clampf(tip.x, -0.5, 0.5)
				tip.y = clampf(tip.y, -0.5, 0.5)
				_tri(st, c0 - sd, c0 + sd, tip, Color(0.55, 0.6, 0.65))
			for k in 3:
				var y = r.randf_range(-0.4, 0.4)
				var x0 = r.randf_range(-0.5, 0.0)
				var col = [Color(0.2, 0.9, 0.3), Color(0.9, 0.2, 0.8), Color(0.3, 0.6, 1.0)][k]
				_tri(st, Vector3(x0, y, 0.001), Vector3(x0 + 0.5, y, 0.001), Vector3(x0 + 0.5, y + 0.012, 0.001), col)
				_tri(st, Vector3(x0, y, 0.001), Vector3(x0 + 0.5, y + 0.012, 0.001), Vector3(x0, y + 0.012, 0.001), col)
		"pane":
			# Unit pane (scaled per window): a thin sheet.
			_prim(st, _bx(Vector3(1.0, 1.0, 0.02)), T.call(0, 0, 0), Color(0.45, 0.6, 0.7))
		"broken_pane", "broken_frame", "crack":
			# Unit (1 x 1) jagged hole: dark interior, glass teeth round the frame.
			var hole = Color(0.05, 0.06, 0.08)
			var glass = Color(0.7, 0.85, 0.92)
			var r = RandomNumberGenerator.new()
			r.seed = 5 if key == "crack" else 11
			if key != "crack":
				if key == "broken_pane":
					_prim(st, _bx(Vector3(0.96, 0.96, 0.004)), T.call(0, 0, -0.01), hole)
				var edges = [[Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0, 1, 0)], [Vector3(0.5, -0.5, 0), Vector3(0.5, 0.5, 0), Vector3(-1, 0, 0)],
					[Vector3(0.5, 0.5, 0), Vector3(-0.5, 0.5, 0), Vector3(0, -1, 0)], [Vector3(-0.5, 0.5, 0), Vector3(-0.5, -0.5, 0), Vector3(1, 0, 0)]]
				for e in edges:
					var n = 5
					for k in n:
						var a: Vector3 = e[0].lerp(e[1], float(k) / n)
						var b: Vector3 = e[0].lerp(e[1], float(k + 1) / n)
						var tip = a.lerp(b, r.randf_range(0.2, 0.8)) + (e[2] as Vector3) * r.randf_range(0.08, 0.32)
						_tri(st, a, b, tip, glass)
						_tri(st, b, a, tip, glass.darkened(0.2))
			else:
				# A star of white crack lines.
				for k in 7:
					var a = k * TAU / 7.0 + r.randf_range(-0.2, 0.2)
					var d = Vector3(cos(a), sin(a), 0)
					var sd = Vector3(-d.y, d.x, 0) * 0.012
					var l = r.randf_range(0.3, 0.5)
					_tri(st, -sd, sd, d * l, Color(0.95, 0.97, 1.0))
					_tri(st, sd, -sd, d * l, Color(0.95, 0.97, 1.0))
		_:
			if key.begins_with("picture"):
				var v = int(key.get_slice(":", 1))
				var frame = [Color("#6b4a2e"), Color("#c9a24a"), Color("#2b2b2b")][v % 3]
				_prim(st, _bx(Vector3(0.54, 0.44, 0.03)), T.call(0, 0, 0), frame)
				var art = [[Color("#8fb8dc"), Color("#5f9a4a"), Color("#f2d16b")], [Color("#e9d8b0"), Color("#b0563a"), Color("#3d5f8c")],
					[Color("#f0c8a0"), Color("#7a5a8a"), Color("#f7f2e6")]][v % 3]
				_prim(st, _bx(Vector3(0.44, 0.17, 0.004)), T.call(0, 0.085, 0.016), art[0])
				_prim(st, _bx(Vector3(0.44, 0.17, 0.004)), T.call(0, -0.085, 0.016), art[1])
				_prim(st, _sph(0.045), Transform3D(Basis.from_scale(Vector3(1, 1, 0.1)), Vector3(0.12 - v * 0.08, 0.09, 0.019)), art[2])
			else:
				_prim(st, _bx(Vector3(0.1, 0.1, 0.1)), T.call(0, 0.05, 0), W)
	return st.commit()
