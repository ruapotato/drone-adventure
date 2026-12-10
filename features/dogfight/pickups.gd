extends Node3D
## The floating pickups: one per spot, each a glowing shape in its own colour
## inside a ring (shape and colour say what it is from across the gym).
## Fly through one to take it; the spot refills with something else after
## PICKUP_RESPAWN seconds. Player and club pilots take them alike.

const Data = preload("res://features/dogfight/arena_data.gd")
const Kit = preload("res://features/dogfight/mesh_kit.gd")
const GRAB := 1.05

var arena = null
var kinds: Array = []
var spots: Array = []         # {pos (arena-local), kind, live, t, node, mesh}
var rng: RandomNumberGenerator
var stat_taken := 0
var stat_respawned := 0
var _spin := 0.0

static var _meshes := {}


static func mesh_for(kind: String) -> ArrayMesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var k = Kit.new()
	var c: Color = Data.POWERUPS[kind].color
	var pale = c.lerp(Color(1, 1, 1), 0.6)
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	# The ring every pickup sits in.
	k.torus("glow_dim", Vector3.ZERO, flat, 0.62, 0.03, c, 20, 4)
	match kind:
		"rapid":        # three chevron darts in a row
			for i in 3:
				var x = (i - 1) * 0.26
				k.cyl("glow", Vector3(x, -0.22, 0), Vector3(x, 0.26, 0), 0.11, c, 6, true, 0.0, pale)
		"triple":       # three balls in a fan
			for i in 3:
				var a = (i - 1) * 0.7
				k.sphere("glow", Vector3(sin(a) * 0.3, cos(a) * 0.3 - 0.12, 0), 0.13, c, 8, 4)
			k.sphere("glow", Vector3(0, -0.28, 0), 0.07, pale, 6, 3)
		"shield":       # a bubble with a core
			k.sphere("clear", Vector3.ZERO, 0.4, Color(c.r, c.g, c.b, 0.35), 12, 6)
			k.sphere("glow", Vector3.ZERO, 0.14, pale, 8, 4)
		"turbo":        # an arrow pointing up
			k.cyl("glow", Vector3(0, 0.02, 0), Vector3(0, 0.42, 0), 0.26, c, 8, true, 0.0, pale)
			k.cyl("glow", Vector3(0, -0.36, 0), Vector3(0, 0.02, 0), 0.1, c, 6)
		"repair":       # a cross
			k.box("glow", Vector3.ZERO, Vector3(0.66, 0.22, 0.2), c, Basis.IDENTITY, 1.0)
			k.box("glow", Vector3.ZERO, Vector3(0.22, 0.66, 0.2), c, Basis.IDENTITY, 1.0)
		"seeker":       # a diamond with an eye
			k.sphere("glow", Vector3.ZERO, 0.36, c, 4, 2, Vector3(0.7, 1.0, 0.7))
			k.sphere("glow", Vector3(0, 0, 0.2), 0.08, Color(1, 1, 1), 6, 3)
			k.sphere("glow", Vector3(0, 0, -0.2), 0.08, Color(1, 1, 1), 6, 3)
		"bouncy":       # a beach ball
			k.sphere("glow", Vector3.ZERO, 0.34, c, 12, 6, Vector3.ONE, false, Color(1, 1, 1))
		"emp":          # a ring inside the ring, and a spark
			k.torus("glow", Vector3.ZERO, Basis.IDENTITY, 0.32, 0.07, c, 16, 5)
			k.sphere("glow", Vector3.ZERO, 0.1, Color(0.5, 0.8, 1.0), 6, 3)
		"mini":         # a tiny whoop
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					k.torus("glow", Vector3(sx * 0.15, 0, sz * 0.15), flat, 0.1, 0.03, c, 10, 4)
			k.sphere("glow", Vector3(0, 0.04, 0), 0.09, pale, 6, 3)
	var m = k.build()
	_meshes[kind] = m
	return m


static func clear_cache() -> void:
	_meshes.clear()


func setup(p_arena, positions: Array, p_kinds: Array, p_rng: RandomNumberGenerator) -> void:
	arena = p_arena
	rng = p_rng
	kinds = p_kinds.duplicate()
	var deal = kinds.duplicate()
	_shuffle(deal)
	for i in positions.size():
		var node = Node3D.new()
		node.position = positions[i]
		add_child(node)
		var mi = MeshInstance3D.new()
		mi.layers = Kit.LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
		var s = {"pos": positions[i], "kind": "", "live": false, "t": 0.0, "node": node, "mesh": mi}
		spots.append(s)
		_fill(s, deal[i % deal.size()])
	# Enough repair kits out that a hurt pilot always has one to go for.
	var order = range(spots.size())
	_shuffle(order)
	for i in order:
		if _repairs_live() >= _repairs_wanted():
			break
		if spots[i].kind != "repair":
			_fill(spots[i], "repair")


## How many repair kits should be out at once: about one spot in four, at least two (where the match has them at all).
func _repairs_wanted() -> int:
	if not ("repair" in kinds):
		return 0
	return mini(maxi(2, int(round(spots.size() / 4.0))), spots.size())


func _repairs_live() -> int:
	var n = 0
	for s in spots:
		if s.live and s.kind == "repair":
			n += 1
	return n


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j = rng.randi() % (i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


func _fill(s: Dictionary, kind: String) -> void:
	s.kind = kind
	s.live = true
	s.mesh.mesh = mesh_for(kind)
	s.node.visible = true
	s.node.scale = Vector3.ONE * 0.05


func _next_kind(prev: String) -> String:
	if _repairs_live() < _repairs_wanted():
		return "repair"
	# Not what was just here, and not something already out twice.
	var counts = {}
	for s in spots:
		if s.live:
			counts[s.kind] = int(counts.get(s.kind, 0)) + 1
	var options = []
	for k in kinds:
		if k != prev and int(counts.get(k, 0)) < 1:
			options.append(k)
	if options.is_empty():
		options = kinds
	return options[rng.randi() % options.size()]


func nearest(here: Vector3, kind := ""):
	var best = null
	var best_d = INF
	for s in spots:
		if not s.live or (kind != "" and s.kind != kind):
			continue
		var d = here.distance_to(s.pos)
		if d < best_d:
			best_d = d
			best = s
	return best


func tick(delta: float) -> void:
	_spin += delta
	var origin: Vector3 = arena.global_position
	for s in spots:
		if not s.live:
			s.t -= delta
			if s.t <= 0.0:
				_fill(s, _next_kind(s.kind))
				stat_respawned += 1
			continue
		var n: Node3D = s.node
		if n.scale.x < 1.0:
			n.scale = Vector3.ONE * minf(1.0, n.scale.x + delta * 3.0)
		n.rotation.y = _spin * 1.6
		n.position.y = s.pos.y + sin(_spin * 2.0 + s.pos.x) * 0.12
		var at: Vector3 = s.pos + origin
		for f in arena.fighters:
			if not f.alive or f.stun > 0.0:
				continue
			if f.pos().distance_squared_to(at) < GRAB * GRAB:
				s.live = false
				s.t = float(arena.rules.respawn)
				n.visible = false
				stat_taken += 1
				var kind: String = s.kind
				f.give(kind)
				arena.on_pickup(f, kind, at)
				break


# --- Online play: a guest's pickups only show what the host says is out ----------------------

## One byte per spot for the host's snapshot: 0 (taken) or 1 + the kind's place in `kinds`.
func net_pack() -> PackedByteArray:
	var out = PackedByteArray()
	for s in spots:
		out.append(kinds.find(s.kind) + 1 if s.live else 0)
	return out


func net_apply(data: PackedByteArray) -> void:
	for i in mini(data.size(), spots.size()):
		var s: Dictionary = spots[i]
		var v = int(data[i])
		if v == 0 or v > kinds.size():
			if s.live:
				s.live = false
				s.node.visible = false
		elif not s.live or s.kind != str(kinds[v - 1]):
			_fill(s, str(kinds[v - 1]))


## The spin and bob only (nobody is handed anything here).
func tick_show(delta: float) -> void:
	_spin += delta
	for s in spots:
		if not s.live:
			continue
		var n: Node3D = s.node
		if n.scale.x < 1.0:
			n.scale = Vector3.ONE * minf(1.0, n.scale.x + delta * 3.0)
		n.rotation.y = _spin * 1.6
		n.position.y = s.pos.y + sin(_spin * 2.0 + s.pos.x) * 0.12
