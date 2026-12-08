extends StaticBody3D
## Candy City breakables: the same idea as features/wanted/breakable.gd (one
## StaticBody3D on the airsoft layer with a box per prop, one MultiMesh per
## prop kind, gun rounds call airsoft_hit, the drone knocks things over by
## flying into them), with candy kinds, per-prop tint and scale, and no
## sheriff: nobody up here minds. One set per island.
##
##   var set = Breakables.make(island_root, city)
##   set.put("lolli", xf, Color.HOT_PINK)                 # -> item index
##   set.put("pane", xf, tint, {"half": Vector3(0.6, 0.5, 0.03), "solid": true})
##   set.put("gumdrop", xf, tint, {"s": 1.5, "prize": 12})
##   set.build()
## Props sit with their origin at the bottom centre ("pane" and "wafer": the
## centre, sized by "half"). opts: "s" uniform scale, "half", "solid" (blocks
## the drone until broken), "prize" (id: drops crystals once per save, see
## candy_city.gd), "tag" (free text for jobs and Easter eggs), "hp", "bump"
## (the drone speed that breaks it, instead of the kind's).
## Broken props come back after RESET_TIME once the drone is away; prizes
## never pay twice.

const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const SELF_PATH := "res://features/candy_city/candy_breakables.gd"

const RESET_TIME := 240.0
const RESET_FAR := 260.0
const RESET_NEAR := 45.0
const DRAW_RANGE := 150.0
const CELL := 4.0
const MARGIN := 0.07
const MAX_LOOSE := 28          # bouncing gumballs alive at once

const RED := Color(0.93, 0.13, 0.2)
const WHITE := Color(1, 1, 1)
const CHOC := Color(0.36, 0.2, 0.12)
const WAFER := Color(0.93, 0.76, 0.48)
const T := Color(1, 1, 1, 0)   # tinted vertex (alpha 0 = multiply by the instance tint)
const RAINBOW := [Color(1, 0.25, 0.35), Color(1, 0.6, 0.15), Color(1, 0.9, 0.2), Color(0.35, 0.85, 0.4), Color(0.3, 0.65, 1), Color(0.75, 0.45, 1), Color(1, 0.5, 0.8)]

## half: hitbox half extents; cy: hitbox centre above the origin; hp: hits;
## bump: drone speed (m/s) that breaks it; fx: what breaking looks like.
const KINDS := {
	"fence": {"half": Vector3(0.5, 0.36, 0.07), "cy": 0.36, "hp": 1, "bump": 1.2, "snd": "ceramic", "fx": "shatter", "col": RED},
	"lolli": {"half": Vector3(0.75, 1.5, 0.4), "cy": 1.5, "hp": 1, "bump": 2.0, "snd": "ceramic", "fx": "shatter"},
	"lolli_ball": {"half": Vector3(0.42, 0.85, 0.42), "cy": 0.85, "hp": 1, "bump": 1.6, "snd": "ceramic", "fx": "shatter"},
	"gumdrop": {"half": Vector3(0.22, 0.15, 0.22), "cy": 0.15, "hp": 1, "bump": 1.2, "snd": "pop", "fx": "splat"},
	"gumball": {"half": Vector3(0.14, 0.14, 0.14), "cy": 0.13, "hp": 1, "bump": 0.8, "snd": "pop", "fx": "bounce"},
	"machine": {"half": Vector3(0.3, 0.55, 0.3), "cy": 0.55, "hp": 1, "bump": 2.0, "snd": "glass", "fx": "gumballs", "col": RED},
	"jar": {"half": Vector3(0.18, 0.2, 0.18), "cy": 0.2, "hp": 1, "bump": 1.4, "snd": "glass", "fx": "spill"},
	"pane": {"half": Vector3(0.5, 0.5, 0.05), "cy": 0.0, "hp": 1, "bump": 3.0, "snd": "glass", "fx": "shatter", "sized": true},
	"wafer": {"half": Vector3(0.5, 0.5, 0.05), "cy": 0.0, "hp": 1, "bump": 1.8, "snd": "clatter", "fx": "shatter", "sized": true},
	"dollop": {"half": Vector3(0.3, 0.24, 0.3), "cy": 0.24, "hp": 1, "bump": 1.2, "snd": "pop", "fx": "splat"},
	"cherry": {"half": Vector3(0.3, 0.3, 0.3), "cy": 0.3, "hp": 1, "bump": 1.5, "snd": "pop", "fx": "splat", "col": Color(0.85, 0.05, 0.15)},
	"cloud": {"half": Vector3(1.3, 0.7, 0.9), "cy": 0.7, "hp": 1, "bump": 0.4, "snd": "", "fx": "poof"},
	"cupcake": {"half": Vector3(0.22, 0.26, 0.22), "cy": 0.26, "hp": 1, "bump": 1.2, "snd": "pop", "fx": "splat"},
	"canepost": {"half": Vector3(0.28, 1.4, 0.28), "cy": 1.4, "hp": 1, "bump": 2.2, "snd": "ceramic", "fx": "shatter", "col": RED},
	"tomb": {"half": Vector3(0.32, 0.45, 0.1), "cy": 0.45, "hp": 2, "bump": 2.5, "snd": "clatter", "fx": "shatter", "col": CHOC},
	"bear": {"half": Vector3(0.3, 0.42, 0.26), "cy": 0.42, "hp": 1, "bump": 1.2, "snd": "pop", "fx": "bounce1"},
	"cookie": {"half": Vector3(0.5, 0.06, 0.5), "cy": 0.05, "hp": 1, "bump": 1.5, "snd": "clatter", "fx": "shatter", "col": WAFER},
	"rock": {"half": Vector3(0.2, 0.36, 0.2), "cy": 0.36, "hp": 1, "bump": 1.6, "snd": "glass", "fx": "shatter"},
	# Indoor things (candy_homes.gd).
	"beaker": {"half": Vector3(0.13, 0.19, 0.13), "cy": 0.19, "hp": 1, "bump": 1.2, "snd": "glass", "fx": "shatter"},
	"bottle": {"half": Vector3(0.11, 0.3, 0.11), "cy": 0.3, "hp": 1, "bump": 1.3, "snd": "glass", "fx": "shatter"},
	"teacup": {"half": Vector3(0.11, 0.08, 0.11), "cy": 0.08, "hp": 1, "bump": 0.9, "snd": "ceramic", "fx": "shatter", "col": WHITE},
	"bean": {"half": Vector3(0.11, 0.07, 0.08), "cy": 0.07, "hp": 1, "bump": 0.8, "snd": "pop", "fx": "splat"},
}

static var _meshes := {}
static var _mats := {}
static var _shapes := {}
static var _loose := 0
static var stat_broken := 0

var city = null
var items: Array = []
var built := false
var solid_body: StaticBody3D = null
var _mm := {}                  # kind -> [MultiMeshInstance3D, {item index: instance index}]
var _shape_nodes: Array = []
var _solid_nodes := {}
var _grid := {}                # Vector3i -> PackedInt32Array of item indices
var _aabb := AABB()
var _broken := 0
var _tick := 0.0
var _time := 0.0


static func make(target: Node3D, p_city) -> StaticBody3D:
	var s = StaticBody3D.new()
	s.set_script(load(SELF_PATH))
	s.name = "breakables"
	s.city = p_city
	target.add_child(s)
	return s


func put(kind: String, xf: Transform3D, tint := Color.WHITE, opts := {}) -> int:
	var def: Dictionary = KINDS[kind]
	var s = float(opts.get("s", 1.0))
	var half: Vector3 = opts.get("half", def.half * s)
	items.append({"kind": kind, "xf": xf, "tint": tint, "s": s, "half": half, "cy": float(def.cy) * s,
		"hp": int(opts.get("hp", def.hp)), "hp0": int(opts.get("hp", def.hp)), "solid": bool(opts.get("solid", false)),
		"prize": int(opts.get("prize", -1)), "tag": str(opts.get("tag", "")), "broken": false, "t": 0.0,
		"bump": float(opts.get("bump", def.bump))})
	return items.size() - 1


func build() -> void:
	while build_step(100000):
		pass


var _build_i := 0
var _home: Node = null

## Builds up to `n` props' hitboxes per call, then the MultiMeshes; true
## while there is more to do. (candy_build.gd spreads this over frames.)
func build_step(n: int) -> bool:
	if built:
		return false
	if _build_i == 0 and _home == null:
		collision_layer = AirsoftBody.LAYER
		collision_mask = 0
		add_to_group("candy_breakables")
		set_process(false)
		# Shapes are added off the tree: every shape added to a body that is
		# in the physics world rebuilds it (this was the city's worst hitch).
		_home = get_parent()
		if _home != null:
			_home.remove_child(self)
	var stop = mini(items.size(), _build_i + n)
	for i in range(_build_i, stop):
		var it: Dictionary = items[i]
		var centre_xf: Transform3D = it.xf * Transform3D(Basis(), Vector3(0, it.cy, 0))
		it["inv"] = centre_xf.affine_inverse()
		var cs = CollisionShape3D.new()
		cs.shape = _box_shape(it.half)
		cs.transform = centre_xf
		cs.set_meta("item", i)
		add_child(cs)
		_shape_nodes.append(cs)
		if it.solid:
			if solid_body == null:
				solid_body = StaticBody3D.new()
				solid_body.name = "solid"
				add_child(solid_body)
			var ss = CollisionShape3D.new()
			ss.shape = cs.shape
			ss.transform = centre_xf
			solid_body.add_child(ss)
			_solid_nodes[i] = ss
		var c: Vector3 = centre_xf.origin
		var rad = (it.half as Vector3).length() + MARGIN
		_aabb = AABB(c, Vector3.ZERO).grow(rad) if i == 0 else _aabb.merge(AABB(c, Vector3.ZERO).grow(rad))
		var lo = Vector3i(((c - Vector3.ONE * rad) / CELL).floor())
		var hi = Vector3i(((c + Vector3.ONE * rad) / CELL).floor())
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var key = Vector3i(x, y, z)
					if not _grid.has(key):
						_grid[key] = PackedInt32Array()
					_grid[key].append(i)
	_build_i = stop
	if _build_i < items.size():
		return true
	if _home != null and not is_inside_tree():
		_home.add_child(self)
		if n < 100000:
			return true
	# The MultiMeshes: one kind a call.
	if _kinds_left == null:
		_by_kind = {}
		for i in items.size():
			var kind: String = items[i].kind
			if not _by_kind.has(kind):
				_by_kind[kind] = []
			_by_kind[kind].append(i)
		_kinds_left = _by_kind.keys()
	var done = 0
	while not _kinds_left.is_empty() and (done == 0 or done < n):
		var kind: String = _kinds_left.pop_back()
		var idx: Array = _by_kind[kind]
		done += idx.size()
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _mesh(kind)
		mm.instance_count = idx.size()
		var where := {}
		for j in idx.size():
			var it: Dictionary = items[idx[j]]
			mm.set_instance_transform(j, _visual_xf(it))
			mm.set_instance_custom_data(j, it.tint)
			where[idx[j]] = j
		var mmi = MultiMeshInstance3D.new()
		mmi.name = "mm_" + kind
		mmi.multimesh = mm
		mmi.visibility_range_end = DRAW_RANGE * preload("res://graphics.gd").detail() * (2.0 if kind in ["cloud", "lolli", "canepost"] else 1.0)
		mmi.visibility_range_end_margin = 10.0
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_mm[kind] = [mmi, where]
	if not _kinds_left.is_empty():
		return true
	_by_kind = {}
	built = true
	return false


var _kinds_left = null
var _by_kind := {}


func _visual_xf(it: Dictionary) -> Transform3D:
	if KINDS[it.kind].get("sized", false):
		return (it.xf as Transform3D).scaled_local((it.half as Vector3) * 2.0)
	return (it.xf as Transform3D).scaled_local(Vector3.ONE * float(it.s))


func _process(delta: float) -> void:
	_time += delta
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	if _broken <= 0:
		set_process(false)
		return
	var cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp = global_transform.affine_inverse() * cam.global_position
	for i in items.size():
		var it: Dictionary = items[i]
		if not it.broken:
			continue
		var d = cp.distance_to((it.xf as Transform3D).origin)
		if d > RESET_FAR or (d > RESET_NEAR and _time - float(it.t) > RESET_TIME):
			_restore(i)


func reset_all() -> void:
	for i in items.size():
		if items[i].broken or int(items[i].hp) != int(items[i].hp0):
			_restore(i)


func broken_count() -> int:
	return _broken


## Called by bullet.gd for a round that hit one of our shapes.
func airsoft_hit(point: Vector3, from_pos: Vector3, shape_index := 0) -> void:
	var owner_id = shape_find_owner(shape_index)
	var node = shape_owner_get_owner(owner_id) if owner_id >= 0 else null
	if node == null or not node.has_meta("item"):
		return
	hit_item(int(node.get_meta("item")), point, (point - from_pos).normalized(), false)


func hit_item(i: int, point: Vector3, dir: Vector3, bump: bool) -> void:
	var it: Dictionary = items[i]
	if it.broken:
		return
	var def: Dictionary = KINDS[it.kind]
	var wpos: Vector3 = global_transform * ((it.xf as Transform3D) * Vector3(0, it.cy, 0))
	it.hp = int(it.hp) - 1
	if int(it.hp) > 0:
		if def.snd != "":
			Sfx.play3d(self, def.snd, wpos, -8.0, 1.4, 30.0)
		_burst(point, -dir, _fx_color(it, def), 5, 0.04, 1.5)
		return
	_break(i, wpos, dir, bump)


func _fx_color(it: Dictionary, def: Dictionary) -> Color:
	return def.col if def.has("col") else it.tint


func _break(i: int, wpos: Vector3, dir: Vector3, bump: bool) -> void:
	var it: Dictionary = items[i]
	var def: Dictionary = KINDS[it.kind]
	it.broken = true
	it.t = _time
	_broken += 1
	stat_broken += 1
	set_process(true)
	_shape_nodes[i].set_deferred("disabled", true)
	if _solid_nodes.has(i):
		_solid_nodes[i].set_deferred("disabled", true)
	_set_instance(i, Transform3D(Basis.from_scale(Vector3.ZERO), (it.xf as Transform3D).origin))
	var col = _fx_color(it, def)
	var h: Vector3 = it.half
	var size = clampf(h.length() * 0.12, 0.03, 0.14)
	if def.snd != "":
		Sfx.play3d(self, def.snd, wpos, -2.0, randf_range(0.85, 1.2), 55.0)
	match def.fx:
		"splat":
			# Frosting and gummy things squash flat and fly outwards.
			_burst(wpos, Vector3.UP + dir * 0.6, col, 16, size * 1.3, 2.4, h * 0.5, false, true)
		"poof":
			_burst(wpos, Vector3.UP, col.lerp(Color.WHITE, 0.3), 22, 0.28, 1.6, h * 0.7, false, true)
		"spill":
			_burst(wpos, Vector3.UP + dir, Color(0.85, 0.95, 1.0), 10, 0.04, 2.2, h * 0.5)
			_burst(wpos, Vector3.UP * 0.6 + dir, Color.WHITE, 46, 0.05, 2.6, h * 0.4, true, true)
		"bounce", "bounce1":
			_loose_ball(wpos, dir, col, float(h.x), bump)
		"gumballs":
			_burst(wpos, Vector3.UP + dir, Color(0.85, 0.95, 1.0), 14, 0.05, 2.5, h * 0.5)
			for k in 8:
				_loose_ball(wpos + Vector3(randf_range(-0.15, 0.15), 0.25 + randf() * 0.2, randf_range(-0.15, 0.15)), dir, RAINBOW[randi() % RAINBOW.size()], 0.07, bump)
		_:
			_burst(wpos, Vector3.UP * 0.5 + dir, col, 20 if h.length() > 0.6 else 12, size, 2.6, h * 0.6)
			if it.kind in ["lolli", "lolli_ball", "canepost", "fence"]:
				_burst(wpos, Vector3.UP * 0.5 + dir, Color.WHITE, 8, size, 2.2, h * 0.6)
	if city != null and is_instance_valid(city):
		city.on_candy_break(self, i, it, wpos, bump)


## A gumball (or a gummy bear) knocked loose: a real body that bounces off
## across the deck and over the edge, then tidies itself away.
func _loose_ball(wpos: Vector3, dir: Vector3, col: Color, r: float, bump: bool) -> void:
	if _loose >= MAX_LOOSE or not is_inside_tree():
		_burst(wpos, Vector3.UP + dir, col, 6, r * 0.5, 2.0)
		return
	_loose += 1
	var b = RigidBody3D.new()
	b.name = "loose_candy"
	b.mass = 0.05
	b.collision_layer = 0
	b.collision_mask = 1
	var pm = PhysicsMaterial.new()
	pm.bounce = 0.75
	pm.friction = 0.3
	b.physics_material_override = pm
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = r
	cs.shape = sh
	b.add_child(cs)
	var mi = MeshInstance3D.new()
	mi.mesh = Kit.mesh("sph")
	mi.scale = Vector3.ONE * r * 2.0
	var m = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.2
	mi.material_override = m
	b.add_child(mi)
	get_parent().add_child(b)
	b.global_position = wpos
	var v = dir * (5.0 if bump else 7.0) + Vector3(randf_range(-1.5, 1.5), randf_range(2.0, 4.0), randf_range(-1.5, 1.5))
	b.linear_velocity = v
	b.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
	var tw = b.create_tween()
	tw.tween_interval(7.0)
	tw.tween_property(mi, "scale", Vector3.ZERO, 0.4)
	tw.tween_callback(func():
		_loose -= 1
		b.queue_free())


func _restore(i: int) -> void:
	var it: Dictionary = items[i]
	if it.broken:
		_broken -= 1
	it.broken = false
	it.hp = it.hp0
	_shape_nodes[i].set_deferred("disabled", false)
	if _solid_nodes.has(i):
		_solid_nodes[i].set_deferred("disabled", false)
	_set_instance(i, _visual_xf(it))


func _set_instance(i: int, xf: Transform3D) -> void:
	var e = _mm.get(items[i].kind)
	if e != null and e[1].has(i):
		e[0].multimesh.set_instance_transform(e[1][i], xf)


func _burst(pos: Vector3, dir: Vector3, col: Color, amount: int, size: float, speed: float, extent := Vector3.ZERO, rainbow := false, round := false) -> void:
	if not is_inside_tree():
		return
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 1.3
	p.local_coords = false
	p.mesh = _bit_mesh(round)
	p.color = col
	if rainbow:
		p.color_initial_ramp = _rainbow_ramp()
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -6.0 if round else -9.8, 0)
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.4
	if extent != Vector3.ZERO:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = extent
	get_parent().add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)


static func _bit_mesh(round: bool) -> Mesh:
	var key = "bit_round" if round else "bit"
	if not _meshes.has(key):
		var m: PrimitiveMesh
		if round:
			var s = SphereMesh.new()
			s.radius = 0.5
			s.height = 0.7
			s.radial_segments = 6
			s.rings = 3
			m = s
		else:
			var b = BoxMesh.new()
			b.size = Vector3(1.0, 0.4, 0.8)
			m = b
		var mat = StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.3
		m.material = mat
		_meshes[key] = m
	return _meshes[key]


static func _rainbow_ramp() -> Gradient:
	if not _mats.has("ramp"):
		var g = Gradient.new()
		g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
		var offs = PackedFloat32Array()
		var cols = PackedColorArray()
		for i in RAINBOW.size():
			offs.append(float(i) / RAINBOW.size())
			cols.append(RAINBOW[i])
		g.offsets = offs
		g.colors = cols
		_mats["ramp"] = g
	return _mats["ramp"]


## Drone bumps: candy_city.gd calls this each physics tick for the set the
## drone is inside. Returns how many props it knocked over.
func bump(pos: Vector3, vel: Vector3, speed: float) -> int:
	var lp = global_transform.affine_inverse() * pos
	if not _aabb.has_point(lp):
		return 0
	var cell = _grid.get(Vector3i((lp / CELL).floor()))
	if cell == null:
		return 0
	var n = 0
	for i in cell:
		var it: Dictionary = items[i]
		if it.broken or speed < float(it.bump):
			continue
		var q: Vector3 = (it.inv as Transform3D) * lp
		var h: Vector3 = it.half
		if absf(q.x) < h.x + MARGIN and absf(q.y) < h.y + MARGIN and absf(q.z) < h.z + MARGIN + 0.05:
			it.hp = 1
			hit_item(i, pos, vel / speed, true)
			n += 1
	return n


## Index of the nearest unbroken prop with this tag ("" = any), or -1.
func find_tag(tag: String) -> int:
	for i in items.size():
		if items[i].tag == tag:
			return i
	return -1


func item_pos(i: int) -> Vector3:
	return global_transform * ((items[i].xf as Transform3D) * Vector3(0, items[i].cy, 0))


# =====================================================================================
# Meshes
# =====================================================================================

static func _box_shape(half: Vector3) -> BoxShape3D:
	var key = "%.2f,%.2f,%.2f" % [half.x, half.y, half.z]
	if not _shapes.has(key):
		var s = BoxShape3D.new()
		s.size = half * 2.0
		_shapes[key] = s
	return _shapes[key]


static func _material(glass: bool) -> ShaderMaterial:
	var key = "glass" if glass else "solid"
	if not _mats.has(key):
		var sh = Shader.new()
		sh.code = ("""shader_type spatial;
render_mode %s;
varying vec3 tint;
void vertex() { tint = INSTANCE_CUSTOM.rgb; }
void fragment() {
	vec3 c = COLOR.rgb;
	if (COLOR.a < 0.5) { c *= tint; }
	ALBEDO = c;
	ROUGHNESS = %s;
	SPECULAR = 0.65;
	RIM = 0.3;
	%s
}""") % (["cull_disabled, depth_draw_opaque", "0.08", "ALPHA = 0.5;"] if glass else ["cull_back", "0.3", ""])
		var m = ShaderMaterial.new()
		m.shader = sh
		_mats[key] = m
	return _mats[key]


static func _mesh(kind: String) -> Mesh:
	if not _meshes.has(kind):
		var b = MeshBits.new()
		b.build(kind)
		var am: ArrayMesh = b.commit()
		var si = 0
		if b.n_solid > 0:
			am.surface_set_material(si, _material(false))
			si += 1
		if b.n_glass > 0:
			am.surface_set_material(si, _material(true))
		_meshes[kind] = am
	return _meshes[kind]


class MeshBits:
	var solid := SurfaceTool.new()
	var glass := SurfaceTool.new()
	var n_solid := 0
	var n_glass := 0

	func _init() -> void:
		solid.begin(Mesh.PRIMITIVE_TRIANGLES)
		glass.begin(Mesh.PRIMITIVE_TRIANGLES)

	func p(prim: String, xf: Transform3D, col: Color, is_glass := false) -> void:
		var st = glass if is_glass else solid
		if is_glass:
			n_glass += 1
		else:
			n_solid += 1
		var arr = Kit.mesh(prim).get_mesh_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var nb = xf.basis.inverse().transposed()
		for k in idx:
			st.set_color(col)
			st.set_normal((nb * nn[k]).normalized())
			st.add_vertex(xf * v[k])

	func sph(c: Vector3, size: Vector3, col: Color, is_glass := false) -> void:
		p("sph", Transform3D(Basis.from_scale(size), c), col, is_glass)

	func cyl(base: Vector3, r: float, h: float, col: Color, prim := "cyl", is_glass := false, bs := Basis()) -> void:
		p(prim, Transform3D(bs.scaled_local(Vector3(r * 2.0, h, r * 2.0)), base + bs.y * (h * 0.5)), col, is_glass)

	func tube(p0: Vector3, p1: Vector3, r: float, col: Color) -> void:
		var d = p1 - p0
		cyl(p0, r, d.length(), col, "cyl", false, Kit.up_basis(d.normalized()))

	func cane(p0: Vector3, p1: Vector3, r: float, n: int) -> void:
		for i in n:
			tube(p0.lerp(p1, float(i) / n), p0.lerp(p1, float(i + 1) / n), r, RED if i % 2 == 0 else WHITE)

	func box(c: Vector3, size: Vector3, col: Color, is_glass := false) -> void:
		p("box", Transform3D(Basis.from_scale(size), c), col, is_glass)

	func commit() -> ArrayMesh:
		var am = ArrayMesh.new()
		if n_solid > 0:
			solid.commit(am)
		if n_glass > 0:
			glass.commit(am)
		return am

	func build(kind: String) -> void:
		match kind:
			"fence":
				cane(Vector3(-0.5, 0, 0), Vector3(-0.5, 0.7, 0), 0.045, 4)
				sph(Vector3(-0.5, 0.74, 0), Vector3.ONE * 0.13, T)
				cane(Vector3(-0.5, 0.28, 0), Vector3(0.5, 0.28, 0), 0.028, 5)
				cane(Vector3(-0.5, 0.55, 0), Vector3(0.5, 0.55, 0), 0.028, 5)
			"lolli":
				cyl(Vector3.ZERO, 0.06, 2.3, WHITE)
				sph(Vector3(0, 2.25, 0), Vector3(1.5, 1.5, 0.3), T)
				for r in [0.52, 0.3]:
					p("torus", Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled_local(Vector3(r * 2, 0.5, r * 2)), Vector3(0, 2.25, 0)), WHITE)
				sph(Vector3(0, 2.25, 0), Vector3(0.22, 0.22, 0.36), WHITE)
			"lolli_ball":
				cyl(Vector3.ZERO, 0.04, 1.3, WHITE)
				sph(Vector3(0, 1.3, 0), Vector3.ONE * 0.8, T)
				p("torus", Transform3D(Basis(Vector3(1, 0, 0.3).normalized(), 0.5).scaled_local(Vector3(0.84, 0.6, 0.84)), Vector3(0, 1.3, 0)), WHITE)
			"gumdrop":
				p("dome", Transform3D(Basis.from_scale(Vector3(0.44, 0.6, 0.44)), Vector3.ZERO), T)
				sph(Vector3(0, 0.26, 0), Vector3(0.2, 0.08, 0.2), Color(1.3, 1.3, 1.3, 0))
			"gumball":
				sph(Vector3(0, 0.13, 0), Vector3.ONE * 0.26, T)
			"machine":
				cyl(Vector3.ZERO, 0.22, 0.5, RED, "taper")
				cyl(Vector3(0, 0.5, 0), 0.16, 0.06, Color(0.8, 0.8, 0.85))
				sph(Vector3(0, 0.8, 0), Vector3.ONE * 0.56, Color(0.85, 0.95, 1.0), true)
				for i in 9:
					var a = i * 2.4
					sph(Vector3(cos(a) * 0.13, 0.64 + 0.045 * (i % 4), sin(a) * 0.13), Vector3.ONE * 0.13, RAINBOW[i % RAINBOW.size()])
				cyl(Vector3(0, 1.05, 0), 0.1, 0.07, RED)
			"jar":
				cyl(Vector3.ZERO, 0.17, 0.36, Color(0.85, 0.95, 1.0), "cyl", true)
				cyl(Vector3(0, 0.01, 0), 0.145, 0.22, T)
				for i in 7:
					var a = i * 0.9
					sph(Vector3(cos(a) * 0.08, 0.23, sin(a) * 0.08), Vector3(0.09, 0.06, 0.06), RAINBOW[i % RAINBOW.size()])
				cyl(Vector3(0, 0.36, 0), 0.18, 0.05, Color(0.9, 0.3, 0.5))
			"pane":
				box(Vector3.ZERO, Vector3(1, 1, 0.5), T, true)
			"wafer":
				box(Vector3.ZERO, Vector3.ONE, T)
			"dollop":
				sph(Vector3(0, 0.1, 0), Vector3(0.6, 0.24, 0.6), T)
				sph(Vector3(0, 0.24, 0), Vector3(0.42, 0.2, 0.42), T)
				sph(Vector3(0, 0.36, 0), Vector3(0.24, 0.16, 0.24), T)
				cyl(Vector3(0, 0.38, 0), 0.06, 0.12, T, "cone")
			"cherry":
				sph(Vector3(0, 0.28, 0), Vector3.ONE * 0.56, Color(0.85, 0.05, 0.15))
				tube(Vector3(0, 0.5, 0), Vector3(0.12, 0.85, 0.05), 0.02, Color(0.3, 0.5, 0.15))
				sph(Vector3(-0.1, 0.4, 0.14), Vector3.ONE * 0.12, Color(1, 0.8, 0.85))
			"cloud":
				for q in [[0, 0.6, 0, 1.3], [0.75, 0.5, 0.1, 1.0], [-0.75, 0.5, -0.1, 1.05], [0.25, 0.95, 0.2, 0.9], [-0.3, 0.9, -0.25, 0.85], [0.1, 0.45, 0.5, 0.8]]:
					sph(Vector3(q[0], q[1], q[2]), Vector3.ONE * q[3], T)
			"cupcake":
				cyl(Vector3(0, 0.26, 0), 0.2, 0.26, Color(0.95, 0.85, 0.4), "taper", false, Basis(Vector3.RIGHT, PI))
				p("dome", Transform3D(Basis.from_scale(Vector3(0.46, 0.4, 0.46)), Vector3(0, 0.25, 0)), T)
				sph(Vector3(0, 0.47, 0), Vector3.ONE * 0.11, Color(0.85, 0.05, 0.15))
			"canepost":
				cane(Vector3.ZERO, Vector3(0, 2.4, 0), 0.07, 8)
				var prev = Vector3(0, 2.4, 0)
				for i in range(1, 6):
					var a = i * PI / 5.0
					var q = Vector3(0.22 - cos(a) * 0.22, 2.4 + sin(a) * 0.22, 0)
					tube(prev, q, 0.07, RED if i % 2 == 0 else WHITE)
					prev = q
				sph(Vector3(0.44, 2.2, 0), Vector3.ONE * 0.24, Color(1.6, 1.6, 1.6, 0))
			"tomb":
				box(Vector3(0, 0.3, 0), Vector3(0.6, 0.6, 0.16), CHOC)
				cyl(Vector3(0, 0.6, -0.08), 0.3, 0.16, CHOC, "cyl", false, Basis(Vector3.RIGHT, PI * 0.5))
				for x in [-0.15, 0.15]:
					for y in [0.18, 0.42]:
						box(Vector3(x, y, 0.085), Vector3(0.24, 0.2, 0.03), CHOC.lightened(0.12))
				box(Vector3(0, 0.02, 0), Vector3(0.75, 0.05, 0.3), T)
			"bear":
				sph(Vector3(0, 0.3, 0), Vector3(0.5, 0.56, 0.42), T)
				sph(Vector3(0, 0.66, 0), Vector3.ONE * 0.36, T)
				for s in [-1, 1]:
					sph(Vector3(0.14 * s, 0.84, 0), Vector3.ONE * 0.13, T)
					sph(Vector3(0.26 * s, 0.38, 0.08), Vector3(0.16, 0.24, 0.16), T)
					sph(Vector3(0.15 * s, 0.07, 0.1), Vector3(0.2, 0.16, 0.26), T)
					sph(Vector3(0.07 * s, 0.7, 0.16), Vector3.ONE * 0.045, Color(0.1, 0.08, 0.08))
				sph(Vector3(0, 0.63, 0.17), Vector3(0.12, 0.09, 0.08), Color(1.4, 1.4, 1.4, 0))
			"cookie":
				cyl(Vector3.ZERO, 0.5, 0.09, WAFER)
				for i in 7:
					var a = i * 2.3
					var r = 0.12 + 0.045 * i
					sph(Vector3(cos(a) * r, 0.09, sin(a) * r), Vector3(0.11, 0.06, 0.11), CHOC)
			"beaker":
				cyl(Vector3.ZERO, 0.12, 0.2, Color(0.85, 0.95, 1.0), "taper", true)
				cyl(Vector3(0, 0.2, 0), 0.05, 0.16, Color(0.85, 0.95, 1.0), "cyl", true)
				cyl(Vector3(0, 0.01, 0), 0.1, 0.11, T, "taper")
				sph(Vector3(0.03, 0.14, 0.02), Vector3.ONE * 0.05, T)
			"bottle":
				cyl(Vector3.ZERO, 0.1, 0.36, T, "cyl", true)
				cyl(Vector3(0, 0.36, 0), 0.1, 0.12, T, "taper", true)
				cyl(Vector3(0, 0.48, 0), 0.045, 0.1, T, "cyl", true)
				cyl(Vector3(0, 0.02, 0), 0.085, 0.24, Color(0.45, 0.24, 0.1))
				cyl(Vector3(0, 0.57, 0), 0.055, 0.03, RED)
			"teacup":
				cyl(Vector3(0, 0.15, 0), 0.11, 0.13, WHITE, "taper", false, Basis(Vector3.RIGHT, PI))
				cyl(Vector3(0, 0.125, 0), 0.09, 0.02, T)
				cyl(Vector3.ZERO, 0.13, 0.015, WHITE)
			"bean":
				sph(Vector3(0, 0.07, 0), Vector3(0.22, 0.14, 0.15), T)
				sph(Vector3(0.03, 0.11, 0.02), Vector3(0.07, 0.03, 0.05), Color(1.4, 1.4, 1.4, 0))
			"rock":
				cyl(Vector3.ZERO, 0.17, 0.72, T, "cone", true)
				cyl(Vector3(0.1, 0, 0.05), 0.11, 0.45, T, "cone", true, Basis(Vector3.FORWARD, 0.35))
				cyl(Vector3(-0.09, 0, -0.06), 0.1, 0.38, T, "cone", true, Basis(Vector3.FORWARD, -0.4))
