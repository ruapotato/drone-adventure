extends Node3D
## Every airsoft pellet in the arena that is not one of the player's own gun
## rounds: the club pilots' shots, and the player's special ammo (triple,
## bouncy, seekers). Ray-stepped like bullet.gd, drawn as one MultiMesh.

const Data = preload("res://features/dogfight/arena_data.gd")
const Kit = preload("res://features/dogfight/mesh_kit.gd")
const MAX := 160
const MAX_SPLATS := 200       # paint on the walls (venues whose rules say `paint`): one MultiMesh, oldest first out
const SPLAT_LIFE := 26.0      # seconds a splat glows, the last six of them fading

var arena = null
var live: Array = []          # {p, v, owner, dmg, life, bounces, seek, pad, col}
var mm: MultiMesh
var mmi: MultiMeshInstance3D
var stat_fired := 0
var stat_splats := 0
var splat_mm: MultiMesh
var _splat: Array = []        # [colour, seconds old] per slot (age < 0: empty)
var _splat_i := 0
var _splat_t := 0.0
var _rng := RandomNumberGenerator.new()      # looks only (the roll and size of a splat)


func _ready() -> void:
	var s = SphereMesh.new()
	s.radius = 0.07
	s.height = 0.14
	s.radial_segments = 8
	s.rings = 4
	var sh = Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, fog_disabled;\nvoid fragment() {\n\tALBEDO = COLOR.rgb * 3.0;\n}\n"
	var m = ShaderMaterial.new()
	m.shader = sh
	s.material = m
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = s
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.layers = Kit.LAYER
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-45, -5, -45), Vector3(90, 30, 90))
	add_child(mmi)
	# Paint splats: a ragged blot with a few flecks round it, laid flat on whatever the ball hit.
	_rng.seed = 77
	var v = PackedVector3Array()
	var n = 14
	var rim = []
	for i in n:
		var a = i * TAU / n
		var r = 0.55 + 0.45 * _rng.randf()
		rim.append(Vector3(cos(a) * r, sin(a) * r, 0.0))
	for i in n:
		v.append_array([Vector3.ZERO, rim[i], rim[(i + 1) % n]])
	for i in 6:
		var a = _rng.randf() * TAU
		var c = Vector3(cos(a), sin(a), 0.0) * _rng.randf_range(1.1, 1.7)
		var r = _rng.randf_range(0.08, 0.2)
		v.append_array([c + Vector3(-r, -r, 0), c + Vector3(r, -r, 0), c + Vector3(0, r, 0)])
	var arr = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	var blot = ArrayMesh.new()
	blot.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var bm = StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.vertex_color_use_as_albedo = true
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.disable_fog = true
	blot.surface_set_material(0, bm)
	splat_mm = MultiMesh.new()
	splat_mm.transform_format = MultiMesh.TRANSFORM_3D
	splat_mm.use_colors = true
	splat_mm.mesh = blot
	splat_mm.instance_count = MAX_SPLATS
	splat_mm.visible_instance_count = 0
	_splat.resize(MAX_SPLATS)
	for i in MAX_SPLATS:
		_splat[i] = [Color.WHITE, -1.0]
	var smi = MultiMeshInstance3D.new()
	smi.multimesh = splat_mm
	smi.layers = Kit.LAYER
	smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smi.custom_aabb = AABB(Vector3(-45, -5, -45), Vector3(90, 30, 90))
	add_child(smi)


## A blot of paint where a ball landed (world position, the surface's normal).
func splat(at: Vector3, normal: Vector3, col: Color) -> void:
	var n = normal.normalized() if normal.length() > 0.001 else Vector3.UP
	var up = Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var x = up.cross(n).normalized()
	var y = n.cross(x)
	var s = _rng.randf_range(0.2, 0.36)
	var bs = Basis(x, y, n) * Basis(Vector3(0, 0, 1), _rng.randf() * TAU) * Basis.from_scale(Vector3(s, s, s))
	var i = _splat_i
	_splat_i = (_splat_i + 1) % MAX_SPLATS
	splat_mm.visible_instance_count = MAX_SPLATS
	splat_mm.set_instance_transform(i, global_transform.affine_inverse() * Transform3D(bs, at + n * (0.012 + 0.00004 * i)))
	splat_mm.set_instance_color(i, col)
	_splat[i] = [col, 0.0]
	stat_splats += 1


func _fade_splats(delta: float) -> void:
	_splat_t += delta
	if _splat_t < 0.25:
		return
	for i in MAX_SPLATS:
		var s: Array = _splat[i]
		if s[1] < 0.0:
			continue
		s[1] += _splat_t
		var c: Color = s[0]
		if s[1] >= SPLAT_LIFE:
			s[1] = -1.0
			splat_mm.set_instance_color(i, Color(c.r, c.g, c.b, 0.0))
		elif s[1] > SPLAT_LIFE - 6.0:
			splat_mm.set_instance_color(i, Color(c.r, c.g, c.b, (SPLAT_LIFE - s[1]) / 6.0))
	_splat_t = 0.0


## opts: bounces (int), seek (bool), speed (m/s), dmg, g (gravity, else the venue's);
## online play adds ghost (drawn only: whoever fired it decides what it hit) and pull (a new trigger pull).
func fire(owner_f, from: Vector3, dir: Vector3, opts := {}) -> void:
	if live.size() >= MAX:
		return
	var speed = float(opts.get("speed", Data.SEAT_PELLET_SPEED))
	var seek = bool(opts.get("seek", false))
	if seek:
		speed = minf(speed, 26.0)
	var r: Dictionary = arena.rules
	live.append({"p": from, "v": dir.normalized() * speed, "owner": owner_f, "dmg": float(opts.get("dmg", r.pellet_damage)),
		"life": 2.2 if seek else float(r.pellet_life), "bounces": int(opts.get("bounces", 0)), "seek": seek,
		"g": 0.0 if seek else float(opts.get("g", r.pellet_gravity)), "paint": bool(r.paint), "ghost": bool(opts.get("ghost", false)),
		"pad": Data.PELLET_HIT_PAD, "col": owner_f.color if not seek else Color(1.0, 0.3, 0.6)})
	stat_fired += 1
	if arena.online != "" and not bool(opts.get("ghost", false)):
		var b: Dictionary = live[live.size() - 1]
		arena.net_shot(owner_f, from, dir.normalized(), speed, int(b.bounces), seek, float(b.g), bool(opts.get("pull", false)))


func clear() -> void:
	live.clear()
	mm.visible_instance_count = 0
	if splat_mm != null:
		splat_mm.visible_instance_count = 0
		for s in _splat:
			s[1] = -1.0


func tick(delta: float) -> void:
	if splat_mm.visible_instance_count > 0:
		_fade_splats(delta)
	if live.is_empty():
		if mm.visible_instance_count != 0:
			mm.visible_instance_count = 0
		return
	var fighters: Array = arena.fighters
	var i = 0
	while i < live.size():
		var b = live[i]
		b.life -= delta
		var owner_f = b.owner
		if b.life <= 0.0 or not is_instance_valid(owner_f):
			live.remove_at(i)
			continue
		if b.seek:
			_steer(b, delta, fighters)
		if b.g != 0.0:
			b.v.y -= b.g * delta          # gravity first, then the straight step (the simulator does the same)
		var from: Vector3 = b.p
		var to: Vector3 = from + b.v * delta
		var seg = to - from
		var seg_len = seg.length()
		# Whoops in the way (closest first).
		var best_t = 2.0
		var best_f = null
		for f in fighters:
			if f == owner_f or not f.alive or f.protect > 0.0 or not owner_f.enemy_of(f):
				continue
			var c: Vector3 = f.pos()
			var r = f.hit_radius() + b.pad
			var along = (c - from).dot(seg) / maxf(seg_len * seg_len, 0.000001)
			along = clampf(along, 0.0, 1.0)
			if (from + seg * along).distance_squared_to(c) <= r * r and along < best_t:
				best_t = along
				best_f = f
		var wall = arena.ray(from, to)
		if not wall.is_empty():
			var wt = from.distance_to(wall.position) / maxf(seg_len, 0.0001)
			if wt < best_t:
				if b.bounces > 0:
					b.bounces -= 1
					b.v = b.v.bounce(wall.normal)
					b.p = wall.position + wall.normal * 0.03
					arena.spark(wall.position, b.col, true)
					i += 1
					continue
				arena.spark(wall.position, b.col, false)
				if b.paint:
					splat(wall.position, wall.normal, b.col)
				live.remove_at(i)
				continue
		if best_f != null:
			var at = from + seg * best_t
			arena.pellet_landed(b, best_f, at)
			live.remove_at(i)
			continue
		b.p = to
		i += 1
	var n = live.size()
	mm.visible_instance_count = n
	var inv = global_transform.affine_inverse()
	for k in n:
		var b = live[k]
		var s = 1.6 if b.seek else (1.3 if b.bounces > 0 else 1.0)
		var dir: Vector3 = b.v.normalized()
		var up = Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		var bs = Basis.looking_at(dir, up) * Basis.from_scale(Vector3(s, s, s * 3.0))
		if b.paint:
			# A paintball: a fat bright ball drawn out into a short trail behind it, so the arc can be read.
			bs = Basis.looking_at(dir, up) * Basis.from_scale(Vector3(1.4, 1.4, 7.0))
			mm.set_instance_transform(k, inv * Transform3D(bs, b.p - dir * 0.2))
			mm.set_instance_color(k, Color(b.col.r * 0.6, b.col.g * 0.6, b.col.b * 0.6))
			continue
		mm.set_instance_transform(k, inv * Transform3D(bs, b.p))
		mm.set_instance_color(k, b.col)


func _steer(b: Dictionary, delta: float, fighters: Array) -> void:
	var best = null
	var best_d = 30.0
	var dir: Vector3 = b.v.normalized()
	for f in fighters:
		if f == b.owner or not f.alive or not b.owner.enemy_of(f):
			continue
		var to: Vector3 = f.pos() - b.p
		var d = to.length()
		if d < best_d and to.normalized().dot(dir) > 0.2:
			best_d = d
			best = f
	if best == null:
		return
	var want = (best.pos() - b.p).normalized()
	var speed = b.v.length()
	var ang = dir.angle_to(want)
	if ang > 0.001:
		var axis = dir.cross(want)
		if axis.length() > 0.0001:
			b.v = dir.rotated(axis.normalized(), minf(ang, deg_to_rad(150.0) * delta)) * speed
