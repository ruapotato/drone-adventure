extends Node3D
## Every airsoft pellet in the arena that is not one of the player's own gun
## rounds: the club pilots' shots, and the player's special ammo (triple,
## bouncy, seekers). Ray-stepped like bullet.gd, drawn as one MultiMesh.

const Data = preload("res://features/dogfight/arena_data.gd")
const Kit = preload("res://features/dogfight/mesh_kit.gd")
const MAX := 160

var arena = null
var live: Array = []          # {p, v, owner, dmg, life, bounces, seek, pad, col}
var mm: MultiMesh
var mmi: MultiMeshInstance3D
var stat_fired := 0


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


## opts: bounces (int), seek (bool), speed (m/s), dmg.
func fire(owner_f, from: Vector3, dir: Vector3, opts := {}) -> void:
	if live.size() >= MAX:
		return
	var speed = float(opts.get("speed", Data.SEAT_PELLET_SPEED))
	var seek = bool(opts.get("seek", false))
	if seek:
		speed = minf(speed, 26.0)
	live.append({"p": from, "v": dir.normalized() * speed, "owner": owner_f, "dmg": float(opts.get("dmg", arena.rules.pellet_damage)),
		"life": 2.2 if seek else 1.6, "bounces": int(opts.get("bounces", 0)), "seek": seek,
		"pad": Data.PELLET_HIT_PAD, "col": owner_f.color if not seek else Color(1.0, 0.3, 0.6)})
	stat_fired += 1


func clear() -> void:
	live.clear()
	mm.visible_instance_count = 0


func tick(delta: float) -> void:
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
				live.remove_at(i)
				continue
		if best_f != null:
			var at = from + seg * best_t
			best_f.take_hit(b.dmg, owner_f, at)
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
