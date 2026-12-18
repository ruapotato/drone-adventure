extends Node3D
## Easter eggs and one-off finds (hive_layout.gd FINDS): little scenes built
## from primitives (one batched mesh each, hive_kit.gd) plus a placard or
## two. Fly close to one to "find" it: a banner with its joke, a few
## crystals, and it is ticked off in drone.inventory["hive_finds"].
##
## Built when their chamber first streams in (build_chamber), snapped onto
## the real floor / wall with a ray once the collision is there.

const Layout = preload("res://features/hive/hive_layout.gd")
const Kit = preload("res://features/hive/hive_kit.gd")
const Fx = preload("res://features/hive/hive_fx.gd")

const SAVE_KEY := "hive_finds"

var hive = null
var finds := {}          # id -> {data, node, snapped, tries, found}
var spinners := []       # nodes that turn slowly (disco ball)
var bobbers := []        # Label3D "Zzz"
var gold_mesh: Node3D = null


func _init(owner_hive = null) -> void:
	hive = owner_hive
	name = "hive_finds"


func found_list() -> Array:
	var inv = hive.drone.inventory
	if not (inv.get(SAVE_KEY) is Array):
		inv[SAVE_KEY] = []
	return inv[SAVE_KEY]


func found_count() -> int:
	var n = 0
	for id in Layout.FINDS:
		if id in found_list():
			n += 1
	return n


func build_chamber(chamber: String, root: Node3D) -> void:
	for id in Layout.FINDS:
		var d = Layout.FINDS[id]
		if d.chamber != chamber or finds.has(id):
			continue
		var node = Node3D.new()
		node.name = "find_" + id
		root.add_child(node)
		var ch = Layout.CHAMBERS[chamber]
		if d.get("wall", false):
			var dir: Vector3 = d.dir.normalized()
			var reach = (dir * ch.r).length()
			node.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), ch.c + dir * (reach - 1.0))
		else:
			var p = Layout.floor_point(chamber, d.off)
			var face = atan2(ch.c.x - p.x, ch.c.z - p.z)   # face the chamber centre
			if d.off.length() < 0.5:
				face = 0.0
			node.global_transform = Transform3D(Basis(Vector3.UP, face), p)
		var k = Kit.new()
		call("_build_" + id, k, node)
		if not k.is_empty():
			var mi = k.instance(80.0)
			node.add_child(mi)
		var b = k.body("hive_find_" + id)
		if b:
			node.add_child(b)
		finds[id] = {"data": d, "node": node, "snapped": false, "tries": 0, "found": id in found_list(), "chamber": chamber}
		if id == "vault_gold" and finds[id].found and gold_mesh:
			gold_mesh.visible = false


## Called from hive._tick (4 Hz).
func tick(dp: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array) -> void:
	for id in finds:
		var f = finds[id]
		if not is_instance_valid(f.node):
			continue
		var p = f.node.global_position
		var d = dp.distance_to(p)
		if not f.snapped and d < 60.0 and f.tries < 24:
			f.tries += 1
			_snap(f, space, exclude)
		if not f.found and d < float(f.data.r) + 1.0:
			_discover(id, f)


func _process(delta: float) -> void:
	for s in spinners:
		if is_instance_valid(s) and s.is_visible_in_tree():
			s.rotate_y(delta * 0.8)
	var t = Time.get_ticks_msec() / 1000.0
	for b in bobbers:
		if is_instance_valid(b) and b.is_visible_in_tree():
			b.position.y = b.get_meta("y0") + sin(t * 1.5) * 0.15
			b.modulate.a = 0.6 + 0.4 * sin(t * 1.5)


func _snap(f: Dictionary, space: PhysicsDirectSpaceState3D, exclude: Array) -> void:
	var node: Node3D = f.node
	var q: PhysicsRayQueryParameters3D
	if f.data.get("wall", false):
		var ch = Layout.CHAMBERS[f.chamber]
		var dir: Vector3 = f.data.dir.normalized()
		q = PhysicsRayQueryParameters3D.create(ch.c, ch.c + dir * ((dir * ch.r).length() * 1.8 + 3.0), 1)
	else:
		var p = node.global_position
		q = PhysicsRayQueryParameters3D.create(Vector3(p.x, f.data.off.y + Layout.CHAMBERS[f.chamber].floor + 4.0, p.z), Vector3(p.x, p.y - 6.0, p.z), 1)
	q.exclude = own_bodies(node, exclude.duplicate())
	var hit = space.intersect_ray(q)
	if hit.is_empty() or not String(hit.collider.name).begins_with("VoxelLodTerrain"):
		return
	if f.data.get("wall", false):
		node.global_transform = Transform3D(Basis.looking_at(-hit.normal, Vector3.UP), hit.position + hit.normal * 0.15)
	else:
		node.global_position = Vector3(node.global_position.x, hit.position.y + f.data.off.y, node.global_position.z)
	f.snapped = true


## The RIDs of every body under node (its own shapes must not stop the snap ray).
static func own_bodies(node: Node, out: Array = []) -> Array:
	for c in node.get_children():
		if c is CollisionObject3D:
			out.append(c.get_rid())
		own_bodies(c, out)
	return out


func _discover(id: String, f: Dictionary) -> void:
	f.found = true
	var list = found_list()
	if not (id in list):
		list.append(id)
	var d = f.data
	hive.pay(Layout.FIND_REWARD)
	if d.get("gold", false):
		if gold_mesh:
			gold_mesh.visible = false
		hive.world.add_crystal_to_world(Layout.GOLD_VALUE, f.node.global_position + Vector3(0, 1.0, 0))
	Fx.burst(self, f.node.global_position + Vector3(0, 1.0, 0), Color(1.0, 0.9, 0.4), 30, 3.0, 1.2)
	Fx.sfx(self, "res://import/Audio/forceField_000.ogg", f.node.global_position, -6.0, 1.8, 40.0)
	hive.banner("Curiosity found: %s  (%d/%d)" % [d.name, found_count(), Layout.FINDS.size()], d.text, 6.0)
	var voice = get_node_or_null("/root/Voice")   # the narrator reads the placard (features/voice)
	if voice != null:
		voice.say("narrator", str(d.text), {"priority": 1})
	hive.toast("+%d crystals for finding %s" % [Layout.FIND_REWARD, d.name])


func nearest_unfound(dp: Vector3):
	var best = null
	var bd = INF
	for id in finds:
		var f = finds[id]
		if f.found:
			continue
		var d = dp.distance_to(f.node.global_position)
		if d < bd:
			bd = d
			best = f
	return best


# --- Small helpers -------------------------------------------------------------------

func _label(node: Node3D, text: String, pos: Vector3, size := 32, col := Color(1, 0.95, 0.8), billboard := false, rng := 18.0) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.005
	l.outline_size = 8
	l.modulate = col
	l.position = pos
	l.visibility_range_end = rng
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	node.add_child(l)
	return l


func _plinth(k, p: Vector3, h := 1.0, w := 0.9) -> void:
	k.add(Kit.box(Vector3(w, h + 1.5, w)), Kit.at(p + Vector3(0, (h - 1.5) * 0.5, 0)), Kit.CHITIN_LT)
	k.add(Kit.box(Vector3(w + 0.06, 0.06, w + 0.06)), Kit.at(p + Vector3(0, h, 0)), Kit.GOLD)
	k.box_shape(Vector3(w, h, w), Kit.at(p + Vector3(0, h * 0.5, 0)))


func _cone(k, p: Vector3, s := 1.0) -> void:
	k.add(Kit.cyl(0.02 * s, 0.17 * s, 0.5 * s, 10), Kit.at(p + Vector3(0, 0.27 * s, 0)), Color(1.0, 0.4, 0.05, 0.25))
	k.add(Kit.cyl(0.085 * s, 0.11 * s, 0.08 * s, 10), Kit.at(p + Vector3(0, 0.3 * s, 0)), Color(0.95, 0.95, 0.95, 0.2))
	k.add(Kit.box(Vector3(0.4, 0.03, 0.4) * s), Kit.at(p + Vector3(0, 0.015 * s, 0)), Color(1.0, 0.4, 0.05, 0.2))


# --- The finds (local coordinates: y = 0 is the floor, +Z faces the room) ---------

func _build_lost_whoop(k, node) -> void:
	# A little cairn with the crashed whoop on top.
	for i in 5:
		var a = TAU * i / 5.0
		k.add(Kit.sphere(0.22, 6, 3), Kit.at(Vector3(cos(a) * 0.25, 0.12, sin(a) * 0.25)), Color(0.4, 0.38, 0.36, 0.0))
	k.add(Kit.sphere(0.2, 6, 3), Kit.at(Vector3(0, 0.36, 0)), Color(0.45, 0.42, 0.4, 0.0))
	var top = Vector3(0, 0.56, 0)
	k.add(Kit.box(Vector3(0.07, 0.012, 0.07)), Kit.at(top, Vector3(0, 0, 12)), Color(0.1, 0.1, 0.1, 0.0))
	for cx in [-0.04, 0.04]:
		for cz in [-0.04, 0.04]:
			k.add(Kit.torus(0.026, 0.033, 10), Kit.at(top + Vector3(cx, 0.005 + cx * 0.2, cz), Vector3(0, 0, 12)), Color(0.9, 0.2, 0.6, 0.3))
	k.add(Kit.box(Vector3(0.022, 0.022, 0.02)), Kit.at(top + Vector3(0, 0.02, -0.03)), Color(1.0, 0.3, 0.2, 0.8))
	k.sphere_shape(0.4, Kit.at(Vector3(0, 0.22, 0)))
	_label(node, "Whoop #1\n2024 - 2024\nLost signal. Never forgotten.", Vector3(0, 1.0, 0), 24, Color(0.85, 0.9, 1.0), true, 10.0)


func _build_break_room(k, node) -> void:
	# Table, a tiny coffee machine, mugs, a fridge with a note, a water cooler.
	k.add(Kit.cyl(0.8, 0.8, 0.08, 16), Kit.at(Vector3(0, 0.8, 0)), Kit.CHITIN_LT)
	k.add(Kit.cyl(0.08, 0.15, 2.3, 6), Kit.at(Vector3(0, -0.35, 0)), Kit.CHITIN)
	k.cyl_shape(0.8, 0.9, Kit.at(Vector3(0, 0.4, 0)))
	k.add(Kit.box(Vector3(0.22, 0.3, 0.2)), Kit.at(Vector3(0.3, 0.99, -0.2)), Color(0.15, 0.15, 0.17, 0.0))
	k.box_shape(Vector3(0.22, 0.3, 0.2), Kit.at(Vector3(0.3, 0.99, -0.2)))
	k.add(Kit.box(Vector3(0.12, 0.04, 0.02)), Kit.at(Vector3(0.3, 1.08, -0.095)), Color(0.2, 1.0, 0.4, 1.0))
	k.add(Kit.cyl(0.035, 0.03, 0.06, 8), Kit.at(Vector3(0.3, 0.87, -0.12)), Color(0.95, 0.95, 0.95, 0.0))
	for i in 4:
		var a = TAU * i / 4.0 + 0.4
		k.add(Kit.cyl(0.05, 0.045, 0.1, 8), Kit.at(Vector3(cos(a) * 0.45, 0.89, sin(a) * 0.45)), [Kit.PINK, Kit.TEAL, Kit.AMBER, Color(0.95, 0.95, 0.95, 0.0)][i])
		# stools
		k.add(Kit.cyl(0.25, 0.25, 0.08, 10), Kit.at(Vector3(cos(a) * 1.3, 0.5, sin(a) * 1.3)), Kit.CHITIN_LT)
		k.add(Kit.cyl(0.05, 0.1, 1.5, 5), Kit.at(Vector3(cos(a) * 1.3, -0.2, sin(a) * 1.3)), Kit.CHITIN)
		k.cyl_shape(0.25, 0.56, Kit.at(Vector3(cos(a) * 1.3, 0.27, sin(a) * 1.3)))
	var fr = Vector3(-2.2, 0, -1.5)
	k.add(Kit.box(Vector3(0.8, 2.2, 0.7)), Kit.at(fr + Vector3(0, 0.6, 0)), Color(0.88, 0.9, 0.92, 0.0))
	k.add(Kit.box(Vector3(0.05, 0.4, 0.05)), Kit.at(fr + Vector3(0.3, 1.0, 0.37)), Color(0.6, 0.6, 0.6, 0.0))
	k.box_shape(Vector3(0.8, 1.8, 0.7), Kit.at(fr + Vector3(0, 0.9, 0)))
	_label(node, "DO NOT EAT\nMY SPORES\n- ZORP", fr + Vector3(-0.1, 1.3, 0.37), 20, Color(0.15, 0.15, 0.15), false, 8.0)
	var wc = Vector3(2.2, 0, -1.4)
	k.add(Kit.box(Vector3(0.4, 1.0, 0.4)), Kit.at(wc + Vector3(0, 0.3, 0)), Color(0.85, 0.85, 0.88, 0.0))
	k.add(Kit.sphere(0.25, 10, 5, 0.6), Kit.at(wc + Vector3(0, 1.05, 0)), Color(0.3, 0.6, 1.0, 0.6))
	k.box_shape(Vector3(0.45, 1.35, 0.45), Kit.at(wc + Vector3(0, 0.67, 0)))
	_label(node, "EMPLOYEE OF THE MONTH\nZORP\n(again)", Vector3(0, 2.2, -2.6), 28, Color(1.0, 0.85, 0.4), false, 12.0)


func _build_graffiti(k, node) -> void:
	# On the wall (local +Z faces into the room).
	_label(node, "ZORP WAS HERE", Vector3(0, 0.8, 0.1), 140, Color(1.0, 0.35, 0.85), false, 30.0)
	_label(node, "humans are just tall drones", Vector3(0.6, -0.4, 0.1), 60, Color(0.4, 1.0, 0.8), false, 20.0)
	# A doodle of a drone: four rings and an X.
	var c = Vector3(-3.4, 0.3, 0.1)
	for dx in [-0.45, 0.45]:
		for dy in [-0.45, 0.45]:
			k.add(Kit.torus(0.22, 0.28, 12), Kit.at(c + Vector3(dx, dy, 0), Vector3(90, 0, 0)), Kit.PINK)
	k.strut(c + Vector3(-0.45, -0.45, 0), c + Vector3(0.45, 0.45, 0), 0.03, Kit.PINK, -1.0, 4)
	k.strut(c + Vector3(-0.45, 0.45, 0), c + Vector3(0.45, -0.45, 0), 0.03, Kit.PINK, -1.0, 4)


func _build_gnome(k, node) -> void:
	k.add(Kit.cyl(0.13, 0.17, 0.3, 10), Kit.at(Vector3(0, 0.15, 0)), Color(0.15, 0.3, 0.8, 0.0))
	k.add(Kit.sphere(0.11, 10, 5), Kit.at(Vector3(0, 0.38, 0)), Color(0.95, 0.75, 0.6, 0.0))
	k.add(Kit.sphere(0.1, 8, 4, 0.18), Kit.at(Vector3(0, 0.32, 0.06)), Color(0.95, 0.95, 0.95, 0.0))
	k.add(Kit.cyl(0.0, 0.13, 0.32, 10), Kit.at(Vector3(0, 0.6, -0.02), Vector3(-10, 0, 0)), Color(0.85, 0.08, 0.08, 0.0))
	k.add(Kit.sphere(0.03, 6, 3), Kit.at(Vector3(0, 0.39, 0.11)), Color(1.0, 0.6, 0.55, 0.0))
	k.add(Kit.box(Vector3(0.1, 0.05, 0.14)), Kit.at(Vector3(-0.06, 0.02, 0.03)), Color(0.3, 0.2, 0.1, 0.0))
	k.add(Kit.box(Vector3(0.1, 0.05, 0.14)), Kit.at(Vector3(0.06, 0.02, 0.03)), Color(0.3, 0.2, 0.1, 0.0))
	k.cyl_shape(0.17, 0.76, Kit.at(Vector3(0, 0.38, 0)))


func _build_campsite(k, node) -> void:
	# A-frame tent, a dead campfire, a lantern, beans, a folding chair, a sign.
	k.add(Kit.prism(Vector3(2.0, 1.4, 2.4)), Kit.at(Vector3(-1.6, 0.7, -1.2)), Color(0.9, 0.45, 0.1, 0.0))
	k.box_shape(Vector3(1.8, 1.3, 2.3), Kit.at(Vector3(-1.6, 0.65, -1.2)))
	for i in 8:
		var a = TAU * i / 8.0
		k.add(Kit.sphere(0.13, 6, 3), Kit.at(Vector3(1.0 + cos(a) * 0.45, 0.06, 0.6 + sin(a) * 0.45)), Color(0.45, 0.43, 0.4, 0.0))
	k.strut(Vector3(0.75, 0.08, 0.5), Vector3(1.25, 0.12, 0.75), 0.05, Color(0.25, 0.15, 0.08, 0.0), -1.0, 5)
	k.strut(Vector3(0.8, 0.12, 0.8), Vector3(1.2, 0.08, 0.4), 0.05, Color(0.25, 0.15, 0.08, 0.0), -1.0, 5)
	k.add(Kit.sphere(0.12, 6, 3, 0.08), Kit.at(Vector3(1.0, 0.05, 0.6)), Color(1.0, 0.35, 0.1, 0.5))
	# lantern
	k.add(Kit.cyl(0.08, 0.09, 0.22, 8), Kit.at(Vector3(-0.2, 0.11, 1.0)), Color(1.0, 0.8, 0.4, 0.9))
	k.cyl_shape(0.1, 0.32, Kit.at(Vector3(-0.2, 0.16, 1.0)))
	k.add(Kit.torus(0.05, 0.07, 8), Kit.at(Vector3(-0.2, 0.27, 1.0), Vector3(90, 0, 0)), Color(0.2, 0.2, 0.2, 0.0))
	var l = Fx.light(Color(1.0, 0.75, 0.4), 1.4, 7.0, 40.0)
	l.position = Vector3(-0.2, 0.5, 1.0)
	node.add_child(l)
	# beans
	k.add(Kit.cyl(0.04, 0.04, 0.11, 8), Kit.at(Vector3(0.4, 0.055, 1.2)), Color(0.8, 0.2, 0.15, 0.0))
	# folding chair
	k.add(Kit.box(Vector3(0.45, 0.04, 0.4)), Kit.at(Vector3(1.9, 0.42, 1.2)), Color(0.2, 0.5, 0.25, 0.0))
	k.add(Kit.box(Vector3(0.45, 0.45, 0.04)), Kit.at(Vector3(1.9, 0.68, 1.0), Vector3(-12, 0, 0)), Color(0.2, 0.5, 0.25, 0.0))
	k.box_shape(Vector3(0.48, 0.92, 0.48), Kit.at(Vector3(1.9, 0.46, 1.18)))
	k.strut(Vector3(1.7, 0, 1.0), Vector3(2.1, 0.42, 1.4), 0.015, Color(0.7, 0.7, 0.7, 0.0), -1.0, 4)
	k.strut(Vector3(2.1, 0, 1.0), Vector3(1.7, 0.42, 1.4), 0.015, Color(0.7, 0.7, 0.7, 0.0), -1.0, 4)
	_label(node, "GONE FISHIN'\n- Earl, 1974", Vector3(-1.6, 1.0, 0.05), 28, Color(0.95, 0.9, 0.7), false, 10.0)


func _build_vault_gold(k, node) -> void:
	_plinth(k, Vector3.ZERO, 0.9, 1.1)
	var g = Kit.new()
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	for i in 7:
		var a = rng.randf() * TAU
		var tilt = rng.randf_range(0.0, 0.5)
		var dir = Vector3(cos(a) * tilt, 1.0, sin(a) * tilt).normalized()
		var h = rng.randf_range(0.5, 1.1)
		g.add(Kit.cyl(0.0, rng.randf_range(0.1, 0.18), h, 5), Kit.between(Vector3(0, 0.9, 0), Vector3(0, 0.9, 0) + dir * h), Color(1.0, 0.8, 0.2, 1.0))
	gold_mesh = g.instance(80.0)
	node.add_child(gold_mesh)
	var l = Fx.light(Color(1.0, 0.8, 0.3), 1.2, 6.0, 40.0)
	l.position = Vector3(0, 2.0, 0)
	gold_mesh.add_child(l)


func _build_outpost_sign(k, node) -> void:
	k.add(Kit.box(Vector3(0.12, 3.6, 0.12)), Kit.at(Vector3(0, 0.6, 0)), Kit.CHITIN)
	k.add(Kit.box(Vector3(2.4, 1.0, 0.08)), Kit.at(Vector3(0, 2.1, 0)), Color(0.95, 0.85, 0.2, 0.15))
	k.box_shape(Vector3(0.14, 2.4, 0.14), Kit.at(Vector3(0, 1.2, 0)))
	k.box_shape(Vector3(2.4, 1.0, 0.12), Kit.at(Vector3(0, 2.1, 0)))
	_label(node, "NO HUMANS\nBEYOND THIS POINT", Vector3(0, 2.2, 0.05), 40, Color(0.1, 0.05, 0.05), false, 25.0)
	_label(node, "(drones OK - we love drones)", Vector3(0, 1.72, 0.05), 20, Color(0.1, 0.05, 0.05), false, 12.0)


func _build_fungus_radio(k, node) -> void:
	k.add(Kit.box(Vector3(0.9, 0.9, 0.9)), Kit.at(Vector3(0, 0.0, 0)), Kit.CHITIN_LT)
	k.add(Kit.box(Vector3(0.7, 0.42, 0.3)), Kit.at(Vector3(0, 0.66, 0)), Color(0.45, 0.25, 0.12, 0.0))
	k.box_shape(Vector3(0.9, 0.9, 0.9), Kit.at(Vector3.ZERO))
	k.box_shape(Vector3(0.7, 0.42, 0.3), Kit.at(Vector3(0, 0.66, 0)))
	k.add(Kit.box(Vector3(0.3, 0.3, 0.02)), Kit.at(Vector3(-0.15, 0.66, 0.16)), Color(0.15, 0.1, 0.05, 0.0))
	k.add(Kit.box(Vector3(0.22, 0.08, 0.02)), Kit.at(Vector3(0.18, 0.72, 0.16)), Color(1.0, 0.7, 0.2, 1.0))
	k.strut(Vector3(0.25, 0.86, 0), Vector3(0.6, 1.6, -0.1), 0.012, Color(0.7, 0.7, 0.7, 0.0), -1.0, 4)
	var p = AudioStreamPlayer3D.new()
	p.stream = Fx.looping("res://import/Sci-Fi Drone.wav")
	p.volume_db = -18.0
	p.pitch_scale = 0.7
	p.max_distance = 14.0
	p.unit_size = 3.0
	p.autoplay = true
	p.position = Vector3(0, 0.7, 0)
	node.add_child(p)
	_label(node, "KUMP 101.1  Umpqua Oldies", Vector3(0, 1.2, 0.2), 20, Color(1.0, 0.75, 0.3), true, 10.0)


func _build_museum(k, node) -> void:
	# Five exhibits in a ring, each on a plinth with a placard.
	var spots = []
	for i in 5:
		var a = TAU * i / 5.0 + PI * 0.5
		spots.append(Vector3(cos(a) * 4.0, 0, sin(a) * 3.2))
	var texts = ["EXHIBIT 1: BICYCLE\nA two-wheeled human. Lazy.", "EXHIBIT 2: LAWN FLAMINGO\nEarth's national bird.",
		"EXHIBIT 3: TRAFFIC CONE\nA hat for giants.", "EXHIBIT 4: TOASTER\nPurpose unknown. Possibly a weapon.",
		"EXHIBIT 5: RUBBER DUCK\nThe only Earthling we trust."]
	for i in 5:
		var p: Vector3 = spots[i]
		_plinth(k, p, 0.8, 1.3)
		_label(node, texts[i], p + Vector3(0, 0.55, 0.0) + (Vector3(-p.x, 0, -p.z).normalized() * 0.68), 20, Color(1.0, 0.9, 0.7), false, 10.0).rotation.y = atan2(-p.x, -p.z)
	var top = Vector3(0, 0.8, 0)
	# bicycle
	var b = spots[0] + top
	for wx in [-0.45, 0.45]:
		k.add(Kit.torus(0.27, 0.31, 16), Kit.at(b + Vector3(wx, 0.31, 0), Vector3(90, 0, 0)), Color(0.1, 0.1, 0.1, 0.0))
	k.strut(b + Vector3(-0.45, 0.31, 0), b + Vector3(0.0, 0.55, 0), 0.02, Color(0.8, 0.1, 0.1, 0.1), -1.0, 4)
	k.strut(b + Vector3(0.45, 0.31, 0), b + Vector3(0.3, 0.75, 0), 0.02, Color(0.8, 0.1, 0.1, 0.1), -1.0, 4)
	k.strut(b + Vector3(0.0, 0.55, 0), b + Vector3(0.3, 0.7, 0), 0.02, Color(0.8, 0.1, 0.1, 0.1), -1.0, 4)
	k.strut(b + Vector3(-0.45, 0.31, 0), b + Vector3(0.0, 0.31, 0), 0.02, Color(0.8, 0.1, 0.1, 0.1), -1.0, 4)
	k.strut(b + Vector3(0.0, 0.31, 0), b + Vector3(0.0, 0.6, 0), 0.02, Color(0.8, 0.1, 0.1, 0.1), -1.0, 4)
	k.add(Kit.box(Vector3(0.18, 0.04, 0.08)), Kit.at(b + Vector3(-0.02, 0.62, 0)), Color(0.1, 0.1, 0.1, 0.0))
	k.box_shape(Vector3(1.2, 0.8, 0.2), Kit.at(b + Vector3(0, 0.4, 0)))
	k.strut(b + Vector3(0.3, 0.77, -0.2), b + Vector3(0.3, 0.77, 0.2), 0.015, Color(0.7, 0.7, 0.7, 0.0), -1.0, 4)
	# flamingo
	var f = spots[1] + top
	var pink = Color(1.0, 0.45, 0.7, 0.25)
	k.strut(f + Vector3(-0.04, 0, 0), f + Vector3(-0.04, 0.55, 0), 0.012, Color(0.2, 0.2, 0.2, 0.0), -1.0, 4)
	k.strut(f + Vector3(0.04, 0, 0), f + Vector3(0.04, 0.55, 0), 0.012, Color(0.2, 0.2, 0.2, 0.0), -1.0, 4)
	k.add(Kit.sphere(0.16, 10, 5, 0.22), Kit.at(f + Vector3(0, 0.65, 0), Vector3(0, 0, 10)), pink)
	k.strut(f + Vector3(0.12, 0.7, 0), f + Vector3(0.16, 1.0, 0), 0.025, pink, -1.0, 5)
	k.strut(f + Vector3(0.16, 1.0, 0), f + Vector3(0.1, 1.12, 0), 0.025, pink, -1.0, 5)
	k.add(Kit.sphere(0.05, 8, 4), Kit.at(f + Vector3(0.1, 1.14, 0)), pink)
	k.add(Kit.cyl(0.0, 0.02, 0.07, 5), Kit.at(f + Vector3(0.16, 1.12, 0), Vector3(0, 0, -90)), Color(0.1, 0.1, 0.1, 0.0))
	k.cyl_shape(0.2, 1.2, Kit.at(f + Vector3(0.05, 0.6, 0)))
	# cone
	_cone(k, spots[2] + top, 1.6)
	k.cyl_shape(0.24, 0.8, Kit.at(spots[2] + top + Vector3(0, 0.4, 0)))
	# toaster
	var t = spots[3] + top
	k.add(Kit.box(Vector3(0.36, 0.24, 0.22)), Kit.at(t + Vector3(0, 0.12, 0)), Color(0.75, 0.75, 0.8, 0.0))
	k.add(Kit.box(Vector3(0.26, 0.02, 0.03)), Kit.at(t + Vector3(0, 0.245, -0.05)), Color(0.05, 0.05, 0.05, 0.0))
	k.add(Kit.box(Vector3(0.26, 0.02, 0.03)), Kit.at(t + Vector3(0, 0.245, 0.05)), Color(0.05, 0.05, 0.05, 0.0))
	k.add(Kit.box(Vector3(0.16, 0.14, 0.01)), Kit.at(t + Vector3(0, 0.3, 0.05)), Color(0.85, 0.6, 0.3, 0.0))
	k.box_shape(Vector3(0.36, 0.34, 0.22), Kit.at(t + Vector3(0, 0.17, 0)))
	# rubber duck
	var d = spots[4] + top
	var yel = Color(1.0, 0.85, 0.1, 0.2)
	k.add(Kit.sphere(0.16, 10, 5, 0.24), Kit.at(d + Vector3(0, 0.12, 0)), yel)
	k.add(Kit.sphere(0.1, 10, 5), Kit.at(d + Vector3(0.08, 0.3, 0)), yel)
	k.add(Kit.sphere(0.05, 8, 4, 0.04), Kit.at(d + Vector3(0.18, 0.28, 0)), Color(1.0, 0.5, 0.1, 0.1))
	k.sphere_shape(0.2, Kit.at(d + Vector3(0.03, 0.18, 0)))


func _build_queen_statue(k, node) -> void:
	# A heroic statue of the Queen with a traffic cone on her head.
	k.add(Kit.cyl(1.6, 2.0, 3.0, 12), Kit.at(Vector3(0, 0.0, 0)), Kit.CHITIN)
	k.add(Kit.torus(1.65, 1.85, 16), Kit.at(Vector3(0, 1.4, 0)), Kit.GOLD + Color(0, 0, 0, 0.4))
	k.cyl_shape(1.9, 3.0, Kit.at(Vector3(0, 0.0, 0)))
	var bone = Color(0.82, 0.78, 0.7, 0.05)
	k.add(Kit.sphere(1.0, 12, 6, 2.4), Kit.at(Vector3(0, 2.6, -0.6), Vector3(-35, 0, 0)), bone)
	k.add(Kit.sphere(0.7, 12, 6, 1.5), Kit.at(Vector3(0, 3.9, 0.2)), bone)
	k.add(Kit.sphere(0.6, 12, 6), Kit.at(Vector3(0, 5.0, 0.45)), bone)
	for sx in [-1.0, 1.0]:
		k.add(Kit.sphere(0.16, 8, 4, 0.28), Kit.at(Vector3(sx * 0.25, 5.1, 0.95)), Kit.AMBER)
		k.strut(Vector3(sx * 0.5, 4.2, 0.3), Vector3(sx * 1.3, 4.9, 0.6), 0.12, bone, 0.08, 5)
		k.strut(Vector3(sx * 1.3, 4.9, 0.6), Vector3(sx * 1.5, 5.8, 0.4), 0.08, bone, 0.06, 5)
		k.strut_shape(Vector3(sx * 0.5, 4.2, 0.3), Vector3(sx * 1.3, 4.9, 0.6), 0.12)
		k.strut_shape(Vector3(sx * 1.3, 4.9, 0.6), Vector3(sx * 1.5, 5.8, 0.4), 0.09)
		k.strut(Vector3(sx * 0.35, 5.4, 0.3), Vector3(sx * 0.7, 6.3, 0.1), 0.04, bone, 0.02, 4)
	k.cyl_shape(0.8, 4.0, Kit.at(Vector3(0, 3.8, 0)))
	k.sphere_shape(0.65, Kit.at(Vector3(0, 5.0, 0.45)))
	for i in 5:
		var a = TAU * i / 5.0
		k.add(Kit.cyl(0.0, 0.1, 0.35, 5), Kit.at(Vector3(cos(a) * 0.38, 5.55, 0.45 + sin(a) * 0.38)), Kit.GOLD + Color(0, 0, 0, 0.4))
	_cone(k, Vector3(0, 5.55, 0.45), 1.0)
	_label(node, "HER MAJESTY\nQueen of the Hive, Devourer of Valleys", Vector3(0, 1.0, 2.05), 30, Color(1.0, 0.85, 0.4), false, 25.0)


func _build_mailbox(k, node) -> void:
	var blue = Color(0.1, 0.25, 0.65, 0.0)
	k.add(Kit.box(Vector3(0.6, 0.9, 0.55)), Kit.at(Vector3(0, 0.75, 0)), blue)
	k.add(Kit.cyl(0.3, 0.3, 0.55, 12), Kit.at(Vector3(0, 1.2, 0), Vector3(90, 0, 0)), blue)
	k.add(Kit.box(Vector3(0.36, 0.03, 0.05)), Kit.at(Vector3(0, 1.05, 0.28)), Color(0.8, 0.8, 0.8, 0.0))
	for lx in [-0.25, 0.25]:
		k.add(Kit.box(Vector3(0.06, 0.4, 0.06)), Kit.at(Vector3(lx, 0.15, 0)), Color(0.1, 0.1, 0.1, 0.0))
	k.box_shape(Vector3(0.6, 1.5, 0.55), Kit.at(Vector3(0, 0.75, 0)))
	var rng = RandomNumberGenerator.new()
	rng.seed = 5
	for i in 9:
		k.add(Kit.box(Vector3(0.22, 0.01, 0.12)), Kit.at(Vector3(rng.randf_range(-0.9, 0.9), 0.02 + i * 0.012, rng.randf_range(0.3, 1.1)), Vector3(0, rng.randf_range(0, 180), 0)), Color(0.95, 0.95, 0.9, 0.05))
	_label(node, "U.S. MAIL\nreturn to sender: EARTH", Vector3(0, 0.8, 0.3), 18, Color(0.9, 0.9, 1.0), false, 8.0)


func _build_disco(k, node) -> void:
	k.add(Kit.cyl(3.0, 3.2, 1.6, 20), Kit.at(Vector3(0, -0.3, 0)), Kit.CHITIN_LT)
	k.cyl_shape(3.1, 1.6, Kit.at(Vector3(0, -0.3, 0)))
	for i in 12:
		var a = TAU * i / 12.0
		k.add(Kit.box(Vector3(1.1, 0.04, 0.6)), Kit.at(Vector3(cos(a) * 1.8, 0.52, sin(a) * 1.8), Vector3(0, -rad_to_deg(a), 0)), [Kit.PINK, Kit.TEAL, Kit.AMBER, Kit.VIOLET][i % 4])
	k.strut(Vector3(0, 0.5, 0.8), Vector3(0, 1.8, 0.8), 0.025, Color(0.2, 0.2, 0.2, 0.0), -1.0, 5)
	k.add(Kit.sphere(0.06, 8, 4), Kit.at(Vector3(0, 1.85, 0.8)), Color(0.3, 0.3, 0.3, 0.0))
	k.cyl_shape(0.06, 1.4, Kit.at(Vector3(0, 1.17, 0.8)))
	k.sphere_shape(0.62, Kit.at(Vector3(0, 6.4, 0)))     # the ball spins; a ball shape does not care
	for sx in [-2.3, 2.3]:
		k.add(Kit.box(Vector3(0.7, 1.2, 0.6)), Kit.at(Vector3(sx, 1.1, -1.4)), Color(0.08, 0.08, 0.08, 0.0))
		k.box_shape(Vector3(0.7, 1.2, 0.6), Kit.at(Vector3(sx, 1.1, -1.4)))
		k.add(Kit.cyl(0.22, 0.22, 0.04, 12), Kit.at(Vector3(sx, 1.2, -1.09), Vector3(90, 0, 0)), Kit.VIOLET)
	k.strut(Vector3(0, 0.5, 0), Vector3(0, 7.0, 0), 0.02, Color(0.3, 0.3, 0.3, 0.0), -1.0, 4)
	var ball = Kit.new()
	ball.add(Kit.sphere(0.6, 14, 8), Kit.at(Vector3.ZERO), Color(0.9, 0.9, 1.0, 0.7))
	for i in 24:
		var a = TAU * i / 12.0
		var y = 0.35 if i < 12 else -0.35
		ball.add(Kit.box(Vector3(0.12, 0.12, 0.04)), Kit.at(Vector3(cos(a) * 0.55, y, sin(a) * 0.55), Vector3(0, -rad_to_deg(a) + 90, 0)), [Kit.PINK, Kit.TEAL, Kit.AMBER, Color(1, 1, 1, 1)][i % 4])
	var bm = ball.instance(80.0)
	bm.position = Vector3(0, 6.4, 0)
	node.add_child(bm)
	spinners.append(bm)
	_label(node, "KARAOKE NIGHT\nevery night", Vector3(0, 3.0, -1.6), 36, Color(1.0, 0.4, 0.85), true, 20.0)


func _build_vending(k, node) -> void:
	k.add(Kit.box(Vector3(1.1, 2.0, 0.8)), Kit.at(Vector3(0, 0.9, 0)), Color(0.75, 0.1, 0.25, 0.05))
	k.add(Kit.box(Vector3(0.75, 1.3, 0.04)), Kit.at(Vector3(-0.1, 1.15, 0.41)), Color(0.4, 0.9, 1.0, 0.6))
	for r in 4:
		for c2 in 3:
			k.add(Kit.box(Vector3(0.15, 0.18, 0.05)), Kit.at(Vector3(-0.35 + c2 * 0.25, 0.65 + r * 0.3, 0.44)), [Kit.LIME, Kit.AMBER, Kit.PINK][(r + c2) % 3])
	k.box_shape(Vector3(1.1, 2.0, 0.8), Kit.at(Vector3(0, 1.0, 0)))
	_label(node, "CRUNCHY GRAVEL\nDIET RIVER WATER\nHUMAN SNACKS (SOLD OUT)", Vector3(0, 2.15, 0.42), 16, Color(1.0, 1.0, 0.85), false, 9.0)


func _build_sock_pile(k, node) -> void:
	k.add(Kit.sphere(1.6, 12, 6, 1.8), Kit.at(Vector3(0, 0.0, 0)), Color(0.5, 0.45, 0.5, 0.0))
	k.sphere_shape(1.4, Kit.at(Vector3(0, 0.2, 0)))
	var rng = RandomNumberGenerator.new()
	rng.seed = 11
	var cols = [Color(0.9, 0.9, 0.9, 0.0), Color(0.15, 0.15, 0.15, 0.0), Color(0.8, 0.2, 0.2, 0.0), Color(0.2, 0.4, 0.85, 0.0), Color(0.95, 0.8, 0.2, 0.0), Color(0.3, 0.75, 0.3, 0.0), Color(1.0, 0.5, 0.8, 0.0)]
	for i in 60:
		var a = rng.randf() * TAU
		var e = rng.randf_range(0.05, 1.3)
		var n = Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e))
		var p = Vector3(n.x * 1.6, n.y * 0.9, n.z * 1.6)
		var b = Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, 0))
		var col = cols[i % cols.size()]
		k.add(Kit.box(Vector3(0.12, 0.35, 0.08)), Transform3D(b, p), col)
		k.add(Kit.box(Vector3(0.12, 0.08, 0.2)), Transform3D(b, p + b * Vector3(0, -0.17, 0.06)), col)


func _build_giant_shroom(k, node) -> void:
	k.add(Kit.cyl(0.7, 1.1, 10.0, 10), Kit.at(Vector3(0, 3.5, 0)), Kit.BONE)
	k.add(Kit.sphere(5.0, 18, 8, 3.2), Kit.at(Vector3(0, 8.6, 0)), Color(0.5, 1.0, 0.3, 0.9))
	k.add(Kit.sphere(4.8, 18, 3, 0.9), Kit.at(Vector3(0, 7.6, 0)), Color(0.85, 1.0, 0.6, 0.3))
	for i in 8:
		var a = TAU * i / 8.0
		k.add(Kit.sphere(0.45, 8, 4), Kit.at(Vector3(cos(a) * 3.4, 9.6, sin(a) * 3.4)), Color(1.0, 1.0, 0.9, 0.9))
	k.cyl_shape(0.9, 8.5, Kit.at(Vector3(0, 4.25, 0)))
	k.cyl_shape(4.8, 1.6, Kit.at(Vector3(0, 8.6, 0)))
	k.add(Kit.torus(0.25, 0.42, 14), Kit.at(Vector3(0, 2.0, 1.12), Vector3(90, 0, 0)), Color(0.1, 0.3, 0.9, 0.2))
	k.strut(Vector3(-0.1, 1.85, 1.15), Vector3(-0.25, 1.3, 1.15), 0.06, Color(0.1, 0.3, 0.9, 0.2), -1.0, 4)
	k.strut(Vector3(0.1, 1.85, 1.15), Vector3(0.25, 1.3, 1.15), 0.06, Color(0.1, 0.3, 0.9, 0.2), -1.0, 4)
	_label(node, "1st PRIZE\nSPORE SHOW", Vector3(0, 2.0, 1.2), 18, Color(1.0, 0.95, 0.6), false, 10.0)


func _build_vent_route(k, node) -> void:
	# A throne-sized chair facing the city, binoculars, a reserved sign.
	var gold = Kit.GOLD + Color(0, 0, 0, 0.2)
	k.add(Kit.box(Vector3(1.4, 0.3, 1.2)), Kit.at(Vector3(0, 0.6, 0)), gold)
	k.add(Kit.box(Vector3(1.4, 2.2, 0.25)), Kit.at(Vector3(0, 1.6, -0.55)), gold)
	k.box_shape(Vector3(1.4, 2.2, 0.25), Kit.at(Vector3(0, 1.6, -0.55)))
	k.add(Kit.box(Vector3(1.2, 0.2, 1.0)), Kit.at(Vector3(0, 0.82, 0.05)), Color(0.6, 0.05, 0.2, 0.1))
	k.add(Kit.box(Vector3(1.3, 1.0, 1.1)), Kit.at(Vector3(0, -0.05, 0)), Kit.CHITIN)
	k.box_shape(Vector3(1.4, 1.0, 1.2), Kit.at(Vector3(0, 0.3, 0)))
	for bx in [-0.06, 0.06]:
		k.add(Kit.cyl(0.035, 0.04, 0.14, 8), Kit.at(Vector3(0.4 + bx, 0.85, 0.3), Vector3(90, 0, 0)), Color(0.1, 0.1, 0.1, 0.0))
	_label(node, "RESERVED FOR\nHER MAJESTY", Vector3(0, 2.2, -0.4), 28, Color(1.0, 0.85, 0.4), false, 12.0)


func _build_laundry(k, node) -> void:
	for px in [-3.0, 3.0]:
		k.add(Kit.cyl(0.06, 0.08, 3.6, 6), Kit.at(Vector3(px, 1.2, 0)), Kit.CHITIN)
		k.cyl_shape(0.09, 3.6, Kit.at(Vector3(px, 1.2, 0)))
	k.strut(Vector3(-3.0, 2.8, 0), Vector3(3.0, 2.8, 0), 0.015, Color(0.8, 0.8, 0.8, 0.0), -1.0, 4)
	var pastel = [Color(0.7, 1.0, 0.75, 0.15), Color(0.8, 0.75, 1.0, 0.15), Color(1.0, 0.8, 0.9, 0.15), Color(1.0, 1.0, 0.7, 0.15)]
	for i in 8:
		var x = -2.6 + i * 0.75
		var c = pastel[i % pastel.size()]
		k.add(Kit.box(Vector3(0.35, 0.45, 0.04)), Kit.at(Vector3(x, 2.5, 0)), c)
		k.add(Kit.box(Vector3(0.6, 0.12, 0.04)), Kit.at(Vector3(x, 2.68, 0)), c)
		k.add(Kit.sphere(0.04, 6, 3), Kit.at(Vector3(x - 0.12, 2.8, 0.02)), Color(0.9, 0.9, 0.9, 0.0))
	_label(node, "WORLD'S OKAYEST LARVA", Vector3(-0.35, 2.45, 0.05), 10, Color(0.15, 0.15, 0.2), false, 6.0)


func _build_rubber_chicken(k, node) -> void:
	_plinth(k, Vector3.ZERO, 0.9, 0.9)
	var y = Color(1.0, 0.9, 0.2, 0.15)
	var top = Vector3(0, 0.9, 0)
	k.add(Kit.sphere(0.18, 10, 5, 0.5), Kit.at(top + Vector3(0, 0.08, 0), Vector3(0, 0, 80)), y)
	k.box_shape(Vector3(0.7, 0.55, 0.36), Kit.at(top + Vector3(0.1, 0.27, 0)))
	k.strut(top + Vector3(0.2, 0.1, 0), top + Vector3(0.32, 0.38, 0), 0.04, y, -1.0, 5)
	k.add(Kit.sphere(0.07, 8, 4), Kit.at(top + Vector3(0.33, 0.42, 0)), y)
	k.add(Kit.box(Vector3(0.02, 0.07, 0.06)), Kit.at(top + Vector3(0.33, 0.5, 0)), Color(0.9, 0.1, 0.1, 0.1))
	k.add(Kit.cyl(0.0, 0.025, 0.07, 5), Kit.at(top + Vector3(0.41, 0.42, 0), Vector3(0, 0, -90)), Color(1.0, 0.5, 0.1, 0.1))
	_label(node, "SPECIMEN #1\nEARTH'S APEX PREDATOR", Vector3(0, 0.6, 0.47), 18, Color(1.0, 0.9, 0.7), false, 8.0)


func _build_sleepy_guard(k, node) -> void:
	var green = Color(0.35, 0.7, 0.4, 0.05)
	k.add(Kit.cyl(0.3, 0.35, 0.5, 8), Kit.at(Vector3(0, 0.25, 0)), Kit.CHITIN_LT)
	k.add(Kit.sphere(0.4, 10, 5, 0.9), Kit.at(Vector3(0, 0.85, 0)), green)
	k.add(Kit.sphere(0.42, 12, 6), Kit.at(Vector3(0, 1.45, 0.12), Vector3(25, 0, 0)), green)
	for sx in [-0.16, 0.16]:
		k.add(Kit.box(Vector3(0.14, 0.025, 0.02)), Kit.at(Vector3(sx, 1.45, 0.52)), Color(0.05, 0.05, 0.05, 0.0))
		k.strut(Vector3(sx, 1.8, 0.1), Vector3(sx * 2.0, 2.2, 0.0), 0.02, green, -1.0, 4)
		k.add(Kit.sphere(0.05, 6, 3), Kit.at(Vector3(sx * 2.0, 2.22, 0.0)), Kit.LIME)
	k.strut(Vector3(0.5, 0.0, 0.3), Vector3(0.35, 2.4, 0.1), 0.03, Kit.CHITIN, -1.0, 4)
	k.strut_shape(Vector3(0.5, 0.0, 0.3), Vector3(0.35, 2.6, 0.1), 0.06)
	k.add(Kit.cyl(0.0, 0.08, 0.3, 5), Kit.at(Vector3(0.34, 2.55, 0.09)), Kit.TEAL)
	k.cyl_shape(0.45, 1.8, Kit.at(Vector3(0, 0.9, 0)))
	var z = _label(node, "Zzz", Vector3(0.3, 2.3, 0.3), 48, Color(0.8, 0.9, 1.0), true, 15.0)
	z.set_meta("y0", z.position.y)
	bobbers.append(z)


func _build_red_button(k, node) -> void:
	_label(node, "DO NOT PRESS", Vector3(0, 1.75, 0), 36, Color(1.0, 0.3, 0.3), true, 15.0)
	var props = hive.props
	if props:
		var first = not ("red_button_pressed" in found_list())
		props.add_prop(node, "button", node.global_position, Vector3.UP, _on_red_button.bind(node, first))


func _on_red_button(node: Node3D, first: bool) -> void:
	var p = node.global_position + Vector3(0, 1.4, 0)
	for c in [Color(1, 0.2, 0.2), Color(0.2, 1, 0.4), Color(0.3, 0.5, 1), Color(1, 0.9, 0.2)]:
		Fx.burst(self, p, c, 30, 6.0, 1.6)
	Fx.sfx(self, "res://import/Audio/explosionCrunch_000.ogg", p, -2.0, 1.6, 40.0)
	if first:
		found_list().append("red_button_pressed")
		for i in 3:
			hive.world.add_crystal_to_world(40, p + Vector3(cos(i * 2.1), 0.3, sin(i * 2.1)))
		hive.banner("You pressed it.", "Confetti! And... it was a crystal dispenser. The aliens are very disappointed in you.")
	else:
		hive.toast("Confetti. Just confetti, this time.")
