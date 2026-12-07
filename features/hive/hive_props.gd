extends Node3D
## Destructible alien stuff: hanging pods, egg sacs, glowing tech panels and
## crystal growths. Shoot them (gun or laser) and they burst into glow and
## sometimes a crystal. Placed at the "prop spots" the city builder returns
## and on real wall / floor / ceiling hits from the chamber dressing rays.
## Not saved: the hive regrows its furniture between sessions (and pays only
## small change for it, so it is fun, not a farm).
##
## Other features use it too: cage locks and pen generators (hive_captives.gd)
## and the red button are props with an on_break callback.

const Fx = preload("res://features/hive/hive_fx.gd")
const Kit = preload("res://features/hive/hive_kit.gd")
const Layout = preload("res://features/hive/hive_layout.gd")
const BodyScript = preload("res://features/hive/hive_prop_body.gd")

const KINDS := {
	"pod":     {"hp": 2.4, "r": 0.65, "color": Color(1.0, 0.3, 0.8), "crystal": 0.5, "sfx": "res://import/Audio/slime_000.ogg"},
	"egg":     {"hp": 3.6, "r": 0.8,  "color": Color(0.4, 1.0, 0.45), "crystal": 0.35, "sfx": "res://import/Audio/slime_001.ogg"},
	"panel":   {"hp": 2.4, "r": 0.55, "color": Color(0.2, 0.9, 1.0), "crystal": 0.6, "sfx": "res://import/Audio/impactMetal_002.ogg"},
	"crystal": {"hp": 4.8, "r": 0.7,  "color": Color(0.7, 0.45, 1.0), "crystal": 1.0, "sfx": "res://import/Audio/impactMetal_004.ogg"},
	"lock":    {"hp": 3.6, "r": 0.4,  "color": Color(1.0, 0.25, 0.3), "crystal": 0.0, "sfx": "res://import/Audio/impactMetal_001.ogg"},
	"button":  {"hp": 1.0, "r": 0.5,  "color": Color(1.0, 0.1, 0.1), "crystal": 0.0, "sfx": "res://import/Audio/forceField_002.ogg"},
}

static var _meshes := {}

var hive = null
var props := []      # {kind, node, body, hp, alive, on_break, hurt}
var smashed := 0


static func mesh_for(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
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
	_meshes[kind] = k.mesh()
	return _meshes[kind]


func _init(owner_hive = null) -> void:
	hive = owner_hive
	name = "hive_props"


## Adds one prop under parent at pos, its Y axis along n. Returns its index.
func add_prop(parent: Node3D, kind: String, pos: Vector3, n: Vector3, on_break := Callable(), scale_by := 1.0) -> int:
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
	node.global_transform = Transform3D(b.scaled(Vector3.ONE * scale_by), pos)
	var mi = MeshInstance3D.new()
	mi.mesh = mesh_for(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	node.add_child(mi)
	var body = StaticBody3D.new()
	body.set_script(BodyScript)
	body.name = "hive_prop"
	body.target = self
	body.index = props.size()
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = cfg.r
	cs.shape = sh
	cs.position = Vector3(0, 0.6 if kind == "button" else (0.35 if kind in ["egg", "crystal"] else 0.0), 0)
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
	if p.hp > 0.0:
		Fx.burst(self, pos, cfg.color, 8, 2.0, 0.6)
		Fx.sfx(self, cfg.sfx, pos, -10.0, 1.5, 30.0)
		return
	p.alive = false
	smashed += 1
	p.node.visible = false
	p.body.get_child(0).set_deferred("disabled", true)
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


func add_spots(root: Node3D, spots: Array) -> void:
	for s in spots:
		add_prop(root, s.kind, s.pos, s.n if s.kind != "pod" else Vector3.UP, Callable(), 0.6 if s.get("small", false) else 1.0)
