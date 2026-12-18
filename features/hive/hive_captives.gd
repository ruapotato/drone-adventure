extends Node3D
## Captives in the breeding halls and prisons (hive_layout.gd CAPTIVES):
## townsfolk in cages and cows in force-field pens. Shoot the glowing lock
## (a hive_props.gd prop) and the cage opens, the captive cheers, and a beam
## takes them home. Saved in drone.inventory["hive_rescued"] (Array of ids).

const Layout = preload("res://features/hive/hive_layout.gd")
const Kit = preload("res://features/hive/hive_kit.gd")
const Fx = preload("res://features/hive/hive_fx.gd")
const VoiceLines = preload("res://features/voice/voice_lines.gd")
const PersonScene = preload("res://features/people/person.tscn")

const SAVE_KEY := "hive_rescued"
const REWARD := 40
const BEAM_DELAY := 2.6

var hive = null
var captives := {}     # id -> {data, node, who, bars, field, lock, snapped, tries, freed, beam_t}


func _init(owner_hive = null) -> void:
	hive = owner_hive
	name = "hive_captives"


func rescued_list() -> Array:
	var inv = hive.drone.inventory
	if not (inv.get(SAVE_KEY) is Array):
		inv[SAVE_KEY] = []
	return inv[SAVE_KEY]


func rescued_count() -> int:
	var n = 0
	for id in Layout.CAPTIVES:
		if id in rescued_list():
			n += 1
	return n


func build_chamber(chamber: String, root: Node3D) -> void:
	for id in Layout.CAPTIVES:
		var d = Layout.CAPTIVES[id]
		if d.chamber != chamber or captives.has(id):
			continue
		var ch = Layout.CHAMBERS[chamber]
		var p = Layout.floor_point(chamber, d.off)
		var node = Node3D.new()
		node.name = "captive_" + id
		root.add_child(node)
		node.global_transform = Transform3D(Basis(Vector3.UP, atan2(ch.c.x - p.x, ch.c.z - p.z)), p)
		var freed = id in rescued_list()
		var c = {"data": d, "node": node, "who": null, "bars": null, "lock": -1, "snapped": false, "tries": 0,
			"freed": freed, "beam_t": -1.0, "beam": null}
		if d.kind == "cow":
			_build_pen(c, freed)
		else:
			_build_cage(c, freed)
		captives[id] = c


func _build_cage(c: Dictionary, freed: bool) -> void:
	var node: Node3D = c.node
	var k = Kit.new()
	k.add(Kit.cyl(1.3, 1.4, 1.6, 14), Kit.at(Vector3(0, -0.6, 0)), Kit.CHITIN_LT)
	k.add(Kit.torus(1.15, 1.35, 16), Kit.at(Vector3(0, 0.22, 0)), Kit.PINK)
	k.add(Kit.cyl(0.3, 1.35, 0.7, 14), Kit.at(Vector3(0, 2.75, 0)), Kit.CHITIN)
	k.add(Kit.sphere(0.2, 8, 4), Kit.at(Vector3(0, 3.15, 0)), Kit.PINK)
	# The base and the roof stay solid after the bars go.
	k.cyl_shape(1.4, 1.6, Kit.at(Vector3(0, -0.6, 0)))
	k.cyl_shape(1.35, 0.75, Kit.at(Vector3(0, 2.75, 0)))
	var base = k.instance(90.0)
	node.add_child(base)
	node.add_child(k.body("hive_cage_frame"))
	var bars = Kit.new()
	for i in 14:
		var a = TAU * i / 14.0
		bars.strut(Vector3(cos(a) * 1.25, 0.2, sin(a) * 1.25), Vector3(cos(a) * 1.25, 2.45, sin(a) * 1.25), 0.05, Color(0.55, 0.3, 0.6, 0.4), -1.0, 5)
	var shapes_body = StaticBody3D.new()
	shapes_body.name = "hive_cage"
	var cs = CollisionShape3D.new()
	var cyl = CylinderShape3D.new()
	cyl.radius = 1.35
	cyl.height = 2.6
	cs.shape = cyl
	cs.position = Vector3(0, 1.3, 0)
	shapes_body.add_child(cs)
	var bm = bars.instance(90.0)
	node.add_child(bm)
	node.add_child(shapes_body)
	c.bars = [bm, shapes_body]
	if freed:
		_open(c, false)
		return
	var who = PersonScene.instantiate()
	who.preset = c.data.preset
	who.seed = int(c.data.seed)
	who.look_range = 14.0
	node.add_child(who)
	who.position = Vector3(0, 0.25, 0)
	c.who = who
	var lbl = Label3D.new()
	lbl.text = "HELP!\n" + c.data.name
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 36
	lbl.pixel_size = 0.006
	lbl.outline_size = 8
	lbl.modulate = Color(1.0, 0.9, 0.5)
	lbl.position = Vector3(0, 3.7, 0)
	lbl.visibility_range_end = 30.0
	node.add_child(lbl)
	c["label"] = lbl
	c.lock = hive.props.add_prop(node, "lock", node.global_transform * Vector3(0, 1.3, 1.38), node.global_basis.z, _free.bind(c))


func _build_pen(c: Dictionary, freed: bool) -> void:
	var node: Node3D = c.node
	var k = Kit.new()
	for x in [-2.2, 2.2]:
		for z in [-1.6, 1.6]:
			k.add(Kit.cyl(0.12, 0.16, 3.5, 6), Kit.at(Vector3(x, 0.5, z)), Kit.CHITIN)
			k.add(Kit.sphere(0.18, 6, 3), Kit.at(Vector3(x, 2.3, z)), Kit.TEAL)
	var gen = Vector3(0, 0.0, 1.9)
	k.add(Kit.box(Vector3(0.8, 1.6, 0.5)), Kit.at(gen + Vector3(0, 0.4, 0)), Kit.CHITIN_LT)
	# Corner posts and the generator stay solid after the field drops.
	for x in [-2.2, 2.2]:
		for z in [-1.6, 1.6]:
			k.cyl_shape(0.17, 3.5, Kit.at(Vector3(x, 0.5, z)))
	k.box_shape(Vector3(0.8, 1.6, 0.5), Kit.at(gen + Vector3(0, 0.4, 0)))
	node.add_child(k.instance(90.0))
	node.add_child(k.body("hive_pen_frame"))
	# The force field (hides when freed) and the cow.
	var field = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = Vector3(4.4, 2.3, 3.2)
	field.mesh = bm
	field.position = Vector3(0, 1.15, 0)
	field.material_override = Fx.add_mat(Color(0.3, 1.0, 0.8, 0.12), 1.0)
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.visibility_range_end = 90.0
	node.add_child(field)
	var body = StaticBody3D.new()
	body.name = "hive_pen"
	var cs = CollisionShape3D.new()
	var bx = BoxShape3D.new()
	bx.size = bm.size
	cs.shape = bx
	cs.position = field.position
	body.add_child(cs)
	node.add_child(body)
	c.bars = [field, body]
	if freed:
		_open(c, false)
		return
	var cow = _cow()
	node.add_child(cow)
	c.who = cow
	var lbl = Label3D.new()
	lbl.text = "MOO?\n" + c.data.name
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 36
	lbl.pixel_size = 0.006
	lbl.outline_size = 8
	lbl.modulate = Color(1.0, 0.95, 0.8)
	lbl.position = Vector3(0, 3.0, 0)
	lbl.visibility_range_end = 30.0
	node.add_child(lbl)
	c["label"] = lbl
	c.lock = hive.props.add_prop(node, "lock", node.global_transform * (gen + Vector3(0, 1.1, 0.3)), node.global_basis.z, _free.bind(c))


## A cartoon Holstein, one batched mesh.
func _cow() -> Node3D:
	var k = Kit.new()
	var white = Color(0.95, 0.95, 0.93, 0.0)
	var black = Color(0.08, 0.08, 0.08, 0.0)
	var pink = Color(1.0, 0.65, 0.7, 0.0)
	k.add(Kit.box(Vector3(0.9, 0.8, 1.7)), Kit.at(Vector3(0, 1.05, 0)), white)
	k.add(Kit.box(Vector3(0.92, 0.5, 0.5)), Kit.at(Vector3(0.0, 1.2, 0.3)), black)
	k.add(Kit.box(Vector3(0.6, 0.4, 0.45)), Kit.at(Vector3(0.18, 0.95, -0.45)), black)
	k.add(Kit.box(Vector3(0.5, 0.5, 0.6)), Kit.at(Vector3(0, 1.35, 1.05)), white)
	k.add(Kit.box(Vector3(0.42, 0.25, 0.2)), Kit.at(Vector3(0, 1.2, 1.4)), pink)
	for sx in [-0.3, 0.3]:
		k.add(Kit.box(Vector3(0.2, 0.08, 0.1)), Kit.at(Vector3(sx * 1.2, 1.55, 0.95)), black)
		k.add(Kit.cyl(0.02, 0.04, 0.16, 5), Kit.at(Vector3(sx * 0.6, 1.68, 1.0)), Color(0.9, 0.85, 0.7, 0.0))
		for z in [-0.6, 0.6]:
			k.add(Kit.box(Vector3(0.18, 0.7, 0.18)), Kit.at(Vector3(sx * 1.1, 0.35, z)), white)
			k.add(Kit.box(Vector3(0.19, 0.12, 0.19)), Kit.at(Vector3(sx * 1.1, 0.06, z)), black)
	k.add(Kit.sphere(0.13, 8, 4), Kit.at(Vector3(0, 0.6, -0.4)), pink)
	k.strut(Vector3(0, 1.3, -0.85), Vector3(0, 0.7, -0.95), 0.03, white, -1.0, 4)
	var mi = k.instance(90.0)
	mi.name = "cow"
	return mi


func _free(c: Dictionary) -> void:
	if c.freed:
		return
	c.freed = true
	var id = ""
	for k in captives:
		if captives[k] == c:
			id = k
	if not (id in rescued_list()):
		rescued_list().append(id)
	_open(c, true)
	if c.who and c.who.has_method("cheer"):
		c.who.cheer()
	if c.has("label") and is_instance_valid(c.label):
		c.label.text = "THANK YOU!" if c.data.kind != "cow" else "MOOOO!"
	var voice = get_node_or_null("/root/Voice")
	if voice != null and c.data.kind != "cow":
		voice.say(id, VoiceLines.CAPTIVE_THANKS, {"priority": 1})
	c.beam_t = BEAM_DELAY
	hive.pay(REWARD)
	var left = Layout.CAPTIVES.size() - rescued_count()
	hive.banner("Freed %s!  (%d/%d)" % [c.data.name, rescued_count(), Layout.CAPTIVES.size()],
		("A beam takes them home. +%d crystals." % REWARD) + ("" if left > 0 else " Everyone is free!"))
	hive._save()
	set_process(true)


func _open(c: Dictionary, fx: bool) -> void:
	for n in c.bars:
		if n is StaticBody3D:
			n.get_child(0).set_deferred("disabled", true)
		n.visible = false
	if fx:
		Fx.burst(self, c.node.global_position + Vector3(0, 1.2, 0), Color(1.0, 0.4, 0.8), 50, 5.0)
		Fx.sfx(self, "res://import/Audio/doorOpen_001.ogg", c.node.global_position, 0.0, 1.0, 50.0)


func _process(delta: float) -> void:
	var busy = false
	for id in captives:
		var c = captives[id]
		if c.beam_t < 0.0:
			continue
		busy = true
		c.beam_t -= delta
		if c.beam == null and c.beam_t < 1.2:
			var beam = MeshInstance3D.new()
			var cm = CylinderMesh.new()
			cm.top_radius = 0.9
			cm.bottom_radius = 0.9
			cm.height = 14.0
			cm.cap_top = false
			cm.cap_bottom = false
			beam.mesh = cm
			beam.material_override = Fx.add_mat(Color(0.6, 1.0, 0.9, 0.35), 1.0)
			beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			beam.position = Vector3(0, 7.0, 0)
			c.node.add_child(beam)
			c.beam = beam
			Fx.sfx(self, "res://import/Audio/forceField_003.ogg", c.node.global_position, 0.0, 1.2, 50.0)
		if c.who and is_instance_valid(c.who) and c.beam_t < 1.0:
			c.who.position.y += delta * 3.0
		if c.beam_t <= 0.0:
			c.beam_t = -1.0
			if c.who and is_instance_valid(c.who):
				Fx.burst(self, c.who.global_position + Vector3(0, 1.0, 0), Color(0.6, 1.0, 0.9), 40, 4.0)
				c.who.queue_free()
				c.who = null
			if c.beam:
				c.beam.queue_free()
				c.beam = null
			if c.has("label") and is_instance_valid(c.label):
				c.label.queue_free()
	if not busy:
		set_process(false)


## Called from hive._tick: snap cages onto the real floor once collision is in.
func tick(dp: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array) -> void:
	for id in captives:
		var c = captives[id]
		# The first time the drone comes close, a caged person calls out.
		if not c.freed and not c.get("called", false) and c.data.kind != "cow" and is_instance_valid(c.node) \
				and dp.distance_to(c.node.global_position) < 14.0:
			c["called"] = true
			var voice = get_node_or_null("/root/Voice")
			if voice != null:
				voice.say(id, VoiceLines.CAPTIVE_HELP, {"priority": 0})
		if c.snapped or c.tries > 24 or not is_instance_valid(c.node):
			continue
		var p = c.node.global_position
		if dp.distance_to(p) > 60.0:
			continue
		c.tries += 1
		var fy = Layout.CHAMBERS[c.data.chamber].floor
		var q = PhysicsRayQueryParameters3D.create(Vector3(p.x, fy + 4.0, p.z), Vector3(p.x, fy - 3.0, p.z), 1)
		q.exclude = own_bodies(c.node, exclude.duplicate())
		var hit = space.intersect_ray(q)
		if hit.is_empty() or not String(hit.collider.name).begins_with("VoxelLodTerrain"):
			continue
		c.node.global_position = Vector3(p.x, hit.position.y, p.z)
		c.snapped = true


## The RIDs of every body under node (its own shapes must not stop the snap ray).
static func own_bodies(node: Node, out: Array = []) -> Array:
	for c in node.get_children():
		if c is CollisionObject3D:
			out.append(c.get_rid())
		own_bodies(c, out)
	return out


func nearest_captive(dp: Vector3):
	var best = null
	var bd = INF
	for id in Layout.CAPTIVES:
		if id in rescued_list():
			continue
		var d = Layout.CAPTIVES[id]
		var p = Layout.floor_point(d.chamber, d.off)
		if captives.has(id) and is_instance_valid(captives[id].node):
			p = captives[id].node.global_position
		var dist = dp.distance_to(p)
		if dist < bd:
			bd = dist
			best = {"id": id, "name": d.name, "position": p + Vector3(0, 1.5, 0), "distance": dist}
	return best
