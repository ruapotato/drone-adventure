extends Node3D
## Signal locks between the hive's layers (hive_layout.gd GATES / LAYERS).
##
## Each lock is a glowing membrane across a tunnel. It reads your video
## link: it parts when your link score (vtx_tier + antenna_tier, bought at
## the shop) reaches the layer's "need", or when BEACONS_TO_OPEN relay
## beacons have been dropped within BEACON_OPEN_RANGE of it (the lock "hears"
## a strong relay). Below a layer's top, relay beacons also reach less far
## unless your link score meets that layer's need: signal_jam(), which
## features/campaign asks through the "hive" group.
##
## The membrane is a plug bigger than the tunnel, so it can't be squeezed
## past; a ring frame stays when it is open.

const Layout = preload("res://features/hive/hive_layout.gd")
const Kit = preload("res://features/hive/hive_kit.gd")
const Fx = preload("res://features/hive/hive_fx.gd")

const LAYER_COLORS := [Color(0.3, 1.0, 0.8), Color(0.3, 1.0, 0.8), Color(0.6, 0.45, 1.0), Color(1.0, 0.3, 0.75), Color(1.0, 0.25, 0.25)]

var hive = null
var gates := {}       # id -> {data, pos, dir, r, open, membrane, mat, body, label, ring}
var _announced := {}


func _init(owner_hive = null) -> void:
	hive = owner_hive
	name = "hive_gates"


func link_score() -> int:
	var inv = hive.drone.inventory
	return int(inv.get("vtx_tier", 0)) + int(inv.get("antenna_tier", 0))


static func need_text(need: int) -> String:
	match need:
		1:
			return "a link score of 1 (any VTX or antenna upgrade)"
		2:
			return "a link score of 2 (e.g. 200 mW VTX + Pagoda antenna)"
		_:
			return "a link score of %d (VTX tier + antenna tier)" % need


func beacons_near(p: Vector3) -> int:
	var n = 0
	var placed = hive.drone.inventory.get("relay_beacons_placed", [])
	if placed is Array:
		for b in placed:
			if b is Array and b.size() == 3 and Vector3(float(b[0]), float(b[1]), float(b[2])).distance_to(p) < Layout.BEACON_OPEN_RANGE:
				n += 1
	return n


## A closed lock armours the rock around it: a lock that can be dug around in
## twenty seconds is not a lock, and its two ways through (the link score and
## the beacons) would mean nothing. Open it and the rock is ordinary again.
const DIG_GUARD := 15.0


func blocks_dig(p: Vector3) -> bool:
	for id in gates:
		var g = gates[id]
		if not g.open and p.distance_to(g.pos) < DIG_GUARD:
			return true
	return false


## What a beacon just dropped at p did for the nearest closed lock, as a line
## for the pilot ("" if there is no lock worth mentioning nearby).
func beacon_lock_report(p: Vector3) -> String:
	var best = null
	var bd = INF
	for id in gates:
		var g = gates[id]
		if g.open:
			continue
		var d = p.distance_to(g.pos)
		if d < bd:
			bd = d
			best = g
	if best == null or bd > Layout.BEACON_OPEN_RANGE:
		return ""
	var n = beacons_near(best.pos)
	var spec = Layout.LAYERS[best.data.layer - 1]
	if n >= Layout.BEACONS_TO_OPEN:
		return "Signal lock %s: open." % spec.name
	return "Signal lock %s: %d of %d beacons in range. Drop the next one further along the tunnel." % [
		spec.name, n, Layout.BEACONS_TO_OPEN]


## The link score a layer's locks ask for. features/story (group "story"):
## the Glonk's thesis key takes one off the Queen's throne lock.
func need_of(layer: int) -> int:
	var need = int(Layout.LAYERS[layer - 1].need)
	var story = hive.get_tree().get_first_node_in_group("story") if hive != null and hive.is_inside_tree() else null
	if story != null and story.has_method("lock_bonus"):
		need = maxi(need - int(story.lock_bonus(layer)), 0)
	return need


func gate_open(id: String) -> bool:
	var g = gates[id]
	var need = need_of(g.data.layer)
	return link_score() >= need or beacons_near(g.pos) >= Layout.BEACONS_TO_OPEN


## Can the pilot get into this layer at all (any of its locks open)?
func layer_open(layer: int) -> bool:
	if layer <= 1:
		return true
	for id in gates:
		if gates[id].data.layer == layer and gates[id].open:
			return true
	return false


## Beacon range multiplier at p (1.0 = no jamming).
func signal_jam(p: Vector3) -> float:
	var l = Layout.layer_of(p)
	if l <= 1:
		return 1.0
	var spec = Layout.LAYERS[l - 1]
	return 1.0 if link_score() >= need_of(l) else float(spec.jam)


func build() -> void:
	for id in Layout.GATES:
		var d = Layout.GATES[id]
		var fr = Layout.gate_frame(id)
		var pos: Vector3 = fr[0]
		var dir: Vector3 = fr[1]
		var r: float = fr[2]
		var root = Node3D.new()
		root.name = "lock_" + id
		add_child(root)
		var b = Fx.basis_up(dir)
		root.global_transform = Transform3D(b, pos)
		var col: Color = LAYER_COLORS[d.layer]
		# Ring frame (always) - chitin with neon teeth.
		var k = Kit.new()
		var rr = r + 0.9
		k.add(Kit.torus(rr - 0.5, rr + 0.5, 28), Kit.at(Vector3.ZERO), Kit.CHITIN)
		k.add(Kit.torus(rr - 0.62, rr - 0.42, 28), Kit.at(Vector3(0, 0.1, 0)), Color(col.r, col.g, col.b, 1.0))
		for i in 8:
			var a = TAU * i / 8.0
			k.add(Kit.cyl(0.0, 0.25, 0.9, 5), Kit.at(Vector3(cos(a) * (rr - 0.6), 0, sin(a) * (rr - 0.6)), Vector3(0, -rad_to_deg(a), 90)), Color(col.r, col.g, col.b, 0.6))
		var ring = k.instance(120.0)
		root.add_child(ring)
		# Membrane: a flat disc plug, wider than the tunnel.
		var mem = MeshInstance3D.new()
		var cm = CylinderMesh.new()
		cm.top_radius = r + 3.5
		cm.bottom_radius = r + 3.5
		cm.height = 0.3
		cm.radial_segments = 32
		cm.rings = 1
		mem.mesh = cm
		var mat = Fx.add_mat(Color(col.r, col.g, col.b, 0.35), 1.0).duplicate()
		mem.material_override = mat
		mem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mem.visibility_range_end = 120.0
		root.add_child(mem)
		var body = StaticBody3D.new()
		body.name = "hive_lock_" + id
		var cs = CollisionShape3D.new()
		var sh = CylinderShape3D.new()
		sh.radius = r + 3.5
		sh.height = 0.6
		cs.shape = sh
		body.add_child(cs)
		root.add_child(body)
		var lbl = Label3D.new()
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 40
		lbl.pixel_size = 0.006
		lbl.outline_size = 10
		lbl.modulate = col.lightened(0.3)
		lbl.visibility_range_end = 26.0
		root.add_child(lbl)
		# Up the tunnel (the side you arrive from), above the centre line.
		lbl.global_position = pos - dir * 3.0 + Vector3(0, r * 0.6, 0)
		var light = Fx.light(col, 1.4, 9.0, 60.0)
		root.add_child(light)
		light.global_position = pos - dir * 1.5
		gates[id] = {"data": d, "pos": pos, "dir": dir, "r": r, "open": false, "membrane": mem, "mat": mat,
			"body": body, "label": lbl, "root": root}
		_apply(id, gate_open(id), false)


func _apply(id: String, open: bool, fx: bool) -> void:
	var g = gates[id]
	g.open = open
	g.membrane.visible = not open
	g.body.get_child(0).set_deferred("disabled", open)
	var spec = Layout.LAYERS[g.data.layer - 1]
	if open:
		g.label.text = "SIGNAL LOCK OPEN\nLayer %d: %s" % [g.data.layer, spec.name]
	else:
		g.label.text = "SIGNAL LOCK - Layer %d: %s\nNeeds %s\nor %d relay beacons dropped in this tunnel, spread out" % [g.data.layer, spec.name, need_text(need_of(g.data.layer)), Layout.BEACONS_TO_OPEN]
	if fx:
		Fx.burst(self, g.pos, LAYER_COLORS[g.data.layer], 70, 6.0, 1.6)
		Fx.sfx(self, "res://import/Audio/forceField_004.ogg", g.pos, 0.0, 0.8, 60.0)


## 1 Hz from hive.gd.
func refresh(dp: Vector3) -> void:
	var t = Time.get_ticks_msec() / 1000.0
	for id in gates:
		var g = gates[id]
		var o = gate_open(id)
		if o != g.open:
			var near = dp.distance_to(g.pos) < 60.0
			_apply(id, o, near)
			if o and not _announced.has(g.data.layer):
				_announced[g.data.layer] = true
				if near:
					hive.banner("Signal lock open", "Layer %d: %s lies below." % [g.data.layer, Layout.LAYERS[g.data.layer - 1].name])
		if not g.open:
			g.mat.albedo_color.a = 0.28 + 0.12 * sin(t * 2.0 + g.pos.x)
			if int(g.get("need", -1)) != need_of(g.data.layer):
				g["need"] = need_of(g.data.layer)   # features/story's thesis key changed it
				_apply(id, false, false)


## The lock nearest to p of a layer: {id, position, open, distance} or null.
func nearest_lock(p: Vector3, layer: int):
	var best = null
	var bd = INF
	for id in gates:
		var g = gates[id]
		if g.data.layer != layer:
			continue
		var d = p.distance_to(g.pos)
		if d < bd:
			bd = d
			best = {"id": id, "position": g.pos, "open": g.open, "distance": d, "layer": layer}
	return best
