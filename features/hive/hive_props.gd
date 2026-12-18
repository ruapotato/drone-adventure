extends Node3D
## Destructible alien stuff: hanging pods, egg sacs, glowing tech panels,
## crystal growths, and the city's street furniture: lamps, tunnel lamp
## posts, cargo crates, market stalls, hanging lanterns, garden mushrooms and
## the glowing pods on the throne-room floor. Every one is solid (simple
## shapes on layer 1). Shoot it (gun or laser), or ram it fast enough
## ("bump", m/s), and it bursts into glow and sometimes a crystal. Placed at
## the "prop spots" the city builder returns and on real wall / floor /
## ceiling hits from the chamber dressing rays. Breaking leaves no debris, so
## nothing can block a tunnel or a shaft.
## Not saved: the hive regrows its furniture between sessions (and pays only
## small change for it, so it is fun, not a farm).
##
## Other features use it too: cage locks and pen generators (hive_captives.gd)
## and the red button are props with an on_break callback. Those have no
## "bump": they only open to a shot, as before.

const Fx = preload("res://features/hive/hive_fx.gd")
const Kit = preload("res://features/hive/hive_kit.gd")
const Layout = preload("res://features/hive/hive_layout.gd")
const BodyScript = preload("res://features/hive/hive_prop_body.gd")

## hp: damage to break (a gun round does 1.2); r: sphere hitbox radius (the
## first six; the rest have shapes in shapes_for()); crystal: chance of a
## crystal drop; bump: drone speed (m/s) that smashes it on contact (-1: never);
## vis: draw distance (default 90 m).
const KINDS := {
	"pod":     {"hp": 2.4, "r": 0.65, "color": Color(1.0, 0.3, 0.8), "crystal": 0.5, "bump": 4.0, "sfx": "res://import/Audio/slime_000.ogg"},
	"egg":     {"hp": 3.6, "r": 0.8,  "color": Color(0.4, 1.0, 0.45), "crystal": 0.35, "bump": 4.0, "sfx": "res://import/Audio/slime_001.ogg"},
	"panel":   {"hp": 2.4, "r": 0.55, "color": Color(0.2, 0.9, 1.0), "crystal": 0.6, "bump": 6.0, "sfx": "res://import/Audio/impactMetal_002.ogg"},
	"crystal": {"hp": 4.8, "r": 0.7,  "color": Color(0.7, 0.45, 1.0), "crystal": 1.0, "bump": 7.0, "sfx": "res://import/Audio/impactMetal_004.ogg"},
	"lock":    {"hp": 3.6, "r": 0.4,  "color": Color(1.0, 0.25, 0.3), "crystal": 0.0, "bump": -1.0, "sfx": "res://import/Audio/impactMetal_001.ogg"},
	"button":  {"hp": 1.0, "r": 0.5,  "color": Color(1.0, 0.1, 0.1), "crystal": 0.0, "bump": -1.0, "sfx": "res://import/Audio/forceField_002.ogg"},
	"lamp":    {"vis": 200.0, "hp": 2.4, "color": Color(0.3, 1.0, 0.85), "crystal": 0.3, "bump": 5.0, "upright": true, "sfx": "res://import/Audio/impactMetal_003.ogg"},
	"post":    {"hp": 1.2, "color": Color(0.3, 1.0, 0.85), "crystal": 0.25, "bump": 4.0, "upright": true, "sfx": "res://import/Audio/impactMetal_003.ogg"},
	"crate":   {"vis": 120.0, "hp": 2.4, "color": Color(0.2, 0.95, 0.75), "crystal": 0.6, "bump": 4.0, "upright": true, "sfx": "res://import/Audio/impactMetal_000.ogg"},
	"stall":   {"vis": 150.0, "hp": 4.8, "color": Color(1.0, 0.5, 0.8), "crystal": 0.6, "bump": 6.0, "upright": true, "sfx": "res://import/Audio/impactMetal_000.ogg"},
	"lantern": {"vis": 150.0, "hp": 1.2, "color": Color(1.0, 0.6, 0.9), "crystal": 0.3, "bump": 3.0, "upright": true, "sfx": "res://import/Audio/forceField_001.ogg"},
	"shroom":  {"vis": 150.0, "hp": 3.6, "color": Color(0.5, 1.0, 0.35), "crystal": 0.4, "bump": 6.0, "upright": true, "sfx": "res://import/Audio/slime_000.ogg"},
	"bulb":    {"vis": 160.0, "hp": 3.6, "color": Color(1.0, 0.3, 0.7), "crystal": 0.5, "bump": 4.0, "upright": true, "sfx": "res://import/Audio/slime_001.ogg"},
}

## Drone contact smashing: a look-ahead sphere this much bigger than the
## drone (its frame is ~0.1 m) so a fast hit breaks the prop before the
## drone bounces off it; slower than "bump" it is simply solid.
const BUMP_REACH := 0.28
const BUMP_MIN_SPEED := 3.0

## Market stall colours (the wares are the next three in the list).
const STALL_COLS := [Kit.PINK, Kit.TEAL, Kit.AMBER, Kit.VIOLET, Kit.LIME]

static var _meshes := {}

var hive = null
var props := []      # {kind, node, body, hp, alive, on_break, hurt}
var smashed := 0


static func mesh_for(kind: String, col := Color(0, 0, 0, 0), variant := 0) -> Mesh:
	var key = "%s_%s_%d" % [kind, col.to_html(), variant]
	if _meshes.has(key):
		return _meshes[key]
	var k = Kit.new()
	match kind:
		"pod":
			k.add(Kit.sphere(0.55, 10, 6, 1.3), Kit.at(Vector3.ZERO), Color(1.0, 0.3, 0.8, 0.9))
			k.add(Kit.cyl(0.12, 0.3, 0.3, 8), Kit.at(Vector3(0, 0.62, 0)), Kit.CHITIN)
			k.add(Kit.torus(0.45, 0.58, 12), Kit.at(Vector3(0, 0.1, 0)), Kit.CHITIN_LT)
		"egg":
			for i in 3:
				var a = TAU * i / 3.0
				k.add(Kit.sphere(0.38, 8, 5, 0.9), Kit.at(Vector3(cos(a) * 0.32, 0.4, sin(a) * 0.32)), Color(0.4, 1.0, 0.45, 0.75))
			k.add(Kit.sphere(0.6, 8, 3, 0.4), Kit.at(Vector3(0, 0.05, 0)), Kit.CHITIN)
		"panel":
			k.add(Kit.box(Vector3(1.0, 0.75, 0.12)), Kit.at(Vector3.ZERO), Kit.CHITIN_LT)
			k.add(Kit.box(Vector3(0.8, 0.55, 0.04)), Kit.at(Vector3(0, 0, 0.07)), Color(0.2, 0.9, 1.0, 1.0))
			for i in 3:
				k.add(Kit.box(Vector3(0.12, 0.08, 0.04)), Kit.at(Vector3(-0.25 + i * 0.25, -0.32, 0.08)), [Kit.PINK, Kit.AMBER, Kit.LIME][i])
		"crystal":
			var rng = RandomNumberGenerator.new()
			rng.seed = 99
			for i in 6:
				var a = rng.randf() * TAU
				var tilt = rng.randf_range(0.0, 0.5)
				var dir = Vector3(cos(a) * tilt, 1.0, sin(a) * tilt).normalized()
				var h = rng.randf_range(0.5, 1.3)
				k.add(Kit.cyl(0.0, rng.randf_range(0.1, 0.2), h, 5), Kit.between(Vector3.ZERO, dir * h), Color(0.7, 0.45, 1.0, 0.9))
		"lock":
			k.add(Kit.box(Vector3(0.5, 0.45, 0.25)), Kit.at(Vector3.ZERO), Kit.CHITIN_LT)
			k.add(Kit.sphere(0.17, 8, 4), Kit.at(Vector3(0, 0, 0.14)), Color(1.0, 0.25, 0.3, 1.0))
			k.add(Kit.torus(0.12, 0.2, 10), Kit.at(Vector3(0, 0.3, 0)), Kit.CHITIN)
		"button":
			k.add(Kit.box(Vector3(1.0, 1.1, 1.0)), Kit.at(Vector3(0, 0.55, 0)), Color(0.85, 0.75, 0.2, 0.05))
			k.add(Kit.cyl(0.32, 0.36, 0.2, 14), Kit.at(Vector3(0, 1.2, 0)), Color(1.0, 0.1, 0.1, 0.9))
		"lamp":
			# a street lamp: a curved stalk with a glowing bulb (origin: its foot)
			k.add(Kit.cyl(0.18, 0.3, 1.6, 6), Kit.at(Vector3(0, -0.5, 0)), Kit.CHITIN)
			var top = Vector3(0, 3.2, 0)
			k.strut(Vector3.ZERO, top, 0.08, Kit.CHITIN, 0.05, 5)
			k.strut(top, top + Vector3(0.6, 0.35, 0), 0.05, Kit.CHITIN, 0.04, 4)
			k.add(Kit.sphere(0.24, 8, 4), Kit.at(top + Vector3(0.75, 0.2, 0)), col)
		"post":
			# a tunnel street lamp post
			k.add(Kit.cyl(0.05, 0.08, 1.6, 5), Kit.at(Vector3(0, 0.5, 0)), Kit.CHITIN)
			k.add(Kit.sphere(0.18, 6, 3), Kit.at(Vector3(0, 1.35, 0)), col)
		"crate":
			# a 1 m cargo crate (scaled) with a neon band (origin: its centre)
			k.add(Kit.box(Vector3.ONE), Kit.at(Vector3.ZERO), Kit.CHITIN_LT)
			k.add(Kit.box(Vector3(1.02, 0.08, 1.02)), Kit.at(Vector3(0, 0.2, 0)), Kit.TEAL)
		"stall":
			# a market stall: posts, a striped canopy, a counter and wares
			# (origin on the street, +Z toward the street)
			for px in [-1.1, 1.1]:
				for pz in [-0.8, 0.8]:
					k.strut(Vector3(px, -1.5, pz), Vector3(px, 2.4, pz), 0.07, Kit.CHITIN, -1.0, 5)
			k.add(Kit.prism(Vector3(2.8, 0.7, 2.2)), Kit.at(Vector3(0, 2.75, 0)), Color(col.r, col.g, col.b, 0.55))
			k.add(Kit.box(Vector3(2.3, 2.0, 0.6)), Kit.at(Vector3(0, 0.0, -0.5)), Kit.CHITIN_LT)
			for w in 3:
				k.add(Kit.sphere(0.16, 6, 3), Kit.at(Vector3(-0.7 + w * 0.7, 1.15, -0.5)), STALL_COLS[(variant + 1 + w) % STALL_COLS.size()])
		"lantern":
			k.add(Kit.sphere(0.4, 8, 4), Kit.at(Vector3.ZERO), col)
		"shroom":
			# a garden mushroom 4 m tall (scaled to its height)
			var h = 4.0
			var cr = h * 0.45
			k.add(Kit.cyl(h * 0.06 + 0.1, h * 0.1 + 0.15, h + 2.0, 7), Kit.at(Vector3(0, h * 0.5 - 1.0, 0)), Kit.BONE)
			k.add(Kit.sphere(cr, 12, 5, cr * 0.7), Kit.at(Vector3(0, h, 0)), col)
			k.add(Kit.sphere(cr * 0.96, 12, 3, cr * 0.25), Kit.at(Vector3(0, h - cr * 0.18, 0)), Color(col.r, col.g, col.b, 0.2))
		"bulb":
			# a glowing floor pod in the throne room (radius 1, scaled)
			k.add(Kit.sphere(1.0, 10, 5, 2.6), Kit.at(Vector3.ZERO), Color(1.0, 0.3, 0.7, 1.0))
	_meshes[key] = k.mesh()
	return _meshes[key]


## Collision shapes of a kind in the prop's local frame, shared by every
## prop of that kind: [[Shape3D, Transform3D], ...].
static func shapes_for(kind: String) -> Array:
	var key = "shape_" + kind
	if _meshes.has(key):
		return _meshes[key]
	var k = Kit.new()
	match kind:
		"lamp":
			k.cyl_shape(0.14, 3.3, Kit.at(Vector3(0, 1.6, 0)))
			k.strut_shape(Vector3(0, 3.2, 0), Vector3(0.6, 3.55, 0), 0.08)
			k.sphere_shape(0.3, Kit.at(Vector3(0.75, 3.4, 0)))
		"post":
			k.cyl_shape(0.1, 1.4, Kit.at(Vector3(0, 0.6, 0)))
			k.sphere_shape(0.22, Kit.at(Vector3(0, 1.35, 0)))
		"crate":
			k.box_shape(Vector3.ONE, Kit.at(Vector3.ZERO))
		"stall":
			k.box_shape(Vector3(2.3, 2.0, 0.6), Kit.at(Vector3(0, 0.0, -0.5)))
			k.box_shape(Vector3(2.8, 0.5, 2.2), Kit.at(Vector3(0, 2.7, 0)))
			for px in [-1.1, 1.1]:
				for pz in [-0.8, 0.8]:
					k.cyl_shape(0.09, 2.4, Kit.at(Vector3(px, 1.2, pz)))
		"lantern":
			k.sphere_shape(0.42, Kit.at(Vector3.ZERO))
		"shroom":
			k.cyl_shape(0.45, 4.0, Kit.at(Vector3(0, 2.0, 0)))
			k.cyl_shape(1.62, 1.1, Kit.at(Vector3(0, 4.05, 0)))
		"bulb":
			var c = CapsuleShape3D.new()
			c.radius = 1.0
			c.height = 2.6
			k.shapes.append([c, Transform3D()])
		_:
			var cfg = KINDS[kind]
			k.sphere_shape(cfg.r, Kit.at(Vector3(0, 0.6 if kind == "button" else (0.35 if kind in ["egg", "crystal"] else 0.0), 0)))
	_meshes[key] = k.shapes
	return k.shapes


func _init(owner_hive = null) -> void:
	hive = owner_hive
	name = "hive_props"


## Adds one prop under parent at pos, its Y axis along n (or, for "upright"
## kinds, standing up and facing n horizontally). Returns its index.
## opts: "color" (lamps, posts, lanterns, shrooms, stalls), "variant" (stalls:
## which colour the wares start at).
func add_prop(parent: Node3D, kind: String, pos: Vector3, n: Vector3, on_break := Callable(), scale_by := 1.0, opts := {}) -> int:
	var cfg = KINDS[kind]
	var node = Node3D.new()
	node.name = "prop_" + kind
	parent.add_child(node)
	var b = Fx.basis_up(n if n.length() > 0.1 else Vector3.UP)
	if kind == "panel":
		# panels face along n (screen out of the wall), upright
		var fwd = Vector3(n.x, 0, n.z)
		if fwd.length() < 0.1:
			fwd = Vector3.BACK
		b = Basis.looking_at(-fwd.normalized(), Vector3.UP)
	elif cfg.get("upright", false):
		b = Basis(Vector3.UP, atan2(n.x, n.z) if Vector2(n.x, n.z).length() > 0.1 else 0.0)
	node.global_transform = Transform3D(b.scaled(Vector3.ONE * scale_by), pos)
	var mi = MeshInstance3D.new()
	mi.mesh = mesh_for(kind, opts.get("color", Color(0, 0, 0, 0)), int(opts.get("variant", 0)))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = float(cfg.get("vis", 90.0))   # (they used to be part of a district mesh)
	mi.visibility_range_end_margin = 10.0
	node.add_child(mi)
	var body = StaticBody3D.new()
	body.set_script(BodyScript)
	body.name = "hive_prop"
	body.target = self
	body.index = props.size()
	for sh in shapes_for(kind):
		var cs = CollisionShape3D.new()
		cs.shape = sh[0]
		cs.transform = sh[1]
		body.add_child(cs)
	node.add_child(body)
	props.append({"kind": kind, "node": node, "body": body, "hp": cfg.hp, "alive": true, "on_break": on_break, "mesh": mi})
	return props.size() - 1


func on_prop_hit(i: int, amount: float) -> void:
	if i < 0 or i >= props.size():
		return
	var p = props[i]
	if not p.alive or not is_instance_valid(p.node):
		return
	var cfg = KINDS[p.kind]
	p.hp -= amount
	var pos = p.node.global_position
	if is_instance_valid(p.body) and p.body.get_child_count() > 0:
		pos = p.body.get_child(0).global_position   # the middle of a lamp, not its foot
	if p.hp > 0.0:
		Fx.burst(self, pos, cfg.color, 8, 2.0, 0.6)
		Fx.sfx(self, cfg.sfx, pos, -10.0, 1.5, 30.0)
		return
	p.alive = false
	smashed += 1
	p.node.visible = false
	for cs in p.body.get_children():
		if _now:
			cs.disabled = true     # a ram: out of the drone's way this very tick
		else:
			cs.set_deferred("disabled", true)
	Fx.burst(self, pos, cfg.color, 40, 5.0, 1.2)
	Fx.sfx(self, cfg.sfx, pos, -2.0, 0.8, 50.0)
	if randf() < float(cfg.crystal) and hive and hive.world and hive.world.has_method("add_crystal_to_world"):
		var depth = Layout.depth_of(pos)
		var v = roundi(clampf(depth * 0.08, 5.0, 25.0) * (2.0 if p.kind == "crystal" else 1.0))
		hive.world.add_crystal_to_world(v, pos + Vector3(0, 0.6, 0))
	if p.on_break.is_valid():
		p.on_break.call()
	p.node.queue_free()


func alive(i: int) -> bool:
	return i >= 0 and i < props.size() and props[i].alive


## Real hits from a chamber's dressing rays: panels and crystals on the
## walls, egg sacs on the floors of the deep layers, pods from ceilings.
func dress_from_hits(c: Dictionary) -> void:
	var ch = c.data
	var rng = RandomNumberGenerator.new()
	rng.seed = hash("props_" + c.id)
	var budget = {"pod": 3, "egg": 4 if ch.tier >= 2 else 1, "panel": 3 if ch.tier <= 1 else 1, "crystal": 2}
	if c.id in ["campsite", "breakroom", "balcony"]:
		return
	for h in c.hits:
		var p: Vector3 = h[0]
		var n: Vector3 = h[1]
		if rng.randf() > 0.4:
			continue
		var kind = ""
		if n.y < -0.6:
			kind = "pod"
		elif n.y > 0.75:
			kind = "egg" if ch.tier >= 2 else "crystal"
		elif absf(n.y) < 0.35:
			kind = "panel" if rng.randf() < 0.6 else "crystal"
		if kind == "" or budget.get(kind, 0) <= 0:
			continue
		budget[kind] -= 1
		var off = 0.6 if kind == "pod" else (0.05 if kind == "panel" else 0.0)
		add_prop(c.root, kind, p + n * off, n if kind != "pod" else Vector3.UP)


## Spots from hive_city.gd: {kind, pos, n} plus optional "scale", "small",
## "color", "variant", and "children" (spots that go down with this one: the
## tech panel on a market stall's counter).
func add_spots(root: Node3D, spots: Array) -> void:
	for s in spots:
		var sc = float(s.get("scale", 0.6 if s.get("small", false) else 1.0))
		var i = add_prop(root, s.kind, s.pos, s.n if s.kind != "pod" else Vector3.UP, Callable(), sc, s)
		var kids = []
		for c in s.get("children", []):
			kids.append(add_prop(root, c.kind, c.pos, c.n, Callable(), float(c.get("scale", 1.0)), c))
		if not kids.is_empty():
			props[i].on_break = _break_all.bind(kids)


func _break_all(list: Array) -> void:
	for j in list:
		if alive(j):
			on_prop_hit(j, props[j].hp + 1.0)


## Drone contact: anything breakable within reach of where the drone will be
## next tick goes if the drone is faster than its "bump" speed.
var _bump_q: PhysicsShapeQueryParameters3D = null
var _bump_s: SphereShape3D = null
var _now := false     # breaking from _physics_process: shapes can go off at once


func _physics_process(delta: float) -> void:
	if hive == null or props.is_empty():
		return
	var d = hive.get("drone")
	if d == null or not is_instance_valid(d) or not (d is RigidBody3D):
		return
	var dp: Vector3 = d.global_position
	if dp.y > Layout.CRUST_TOP:
		return
	var v: Vector3 = d.linear_velocity
	var speed = v.length()
	if speed < BUMP_MIN_SPEED:
		return
	if _bump_q == null:
		_bump_q = PhysicsShapeQueryParameters3D.new()
		_bump_s = SphereShape3D.new()
		_bump_q.shape = _bump_s
		_bump_q.collision_mask = 1
	_bump_s.radius = BUMP_REACH + speed * delta
	_bump_q.transform = Transform3D(Basis(), dp + v * delta * 0.5)
	_bump_q.exclude = [d.get_rid()]
	for h in get_world_3d().direct_space_state.intersect_shape(_bump_q, 8):
		var c = h.get("collider")
		if c == null or c.get_script() != BodyScript or c.target != self:
			continue
		var i: int = c.index
		if not alive(i):
			continue
		var bump = float(KINDS[props[i].kind].get("bump", -1.0))
		if bump > 0.0 and speed >= bump:
			# Out of the way at once (not deferred, and the panel on a stall
			# too): with several physics steps in one frame the drone would
			# still bounce off it.
			_now = true
			on_prop_hit(i, props[i].hp + 1.0)
			_now = false


## How many breakable props are standing (tests, debugging).
func count_alive() -> int:
	var n = 0
	for p in props:
		if p.alive:
			n += 1
	return n
