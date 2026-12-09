extends SceneTree
## Dumps what the fast simulator needs from the real game: the stock whoop's
## flight / gun constants (read off drone.tscn through airframe.gd), the
## arena rules, and every collision box of the gym. Run headless:
##   OUT=/abs/path/arena.json godot --headless --script /abs/path/export_arena.gd
const Arena = preload("res://features/dogfight/arena.gd")
const Data = preload("res://features/dogfight/arena_data.gd")
const Airframe = preload("res://features/dogfight/airframe.gd")
const Geo = preload("res://features/dogfight/arena_geo.gd")

var _started := false

func _process(_d):
	if not _started:
		_started = true
		_run()
	return false


func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _boxes(body: Node, arena: Node3D) -> Array:
	var out = []
	for cs in body.get_children():
		if not (cs is CollisionShape3D) or not (cs.shape is BoxShape3D):
			continue
		var xf: Transform3D = arena.global_transform.affine_inverse() * cs.global_transform
		var b: Basis = xf.basis
		out.append({"c": _v(xf.origin), "size": _v(cs.shape.size), "bx": _v(b.x), "by": _v(b.y), "bz": _v(b.z)})
	return out


func _run():
	var arena = Arena.new()
	root.add_child(arena)
	arena.auto = true
	arena.mute = true
	arena.bot_seat = "human"
	arena.setup(null, null, null, {})
	var venue = OS.get_environment("VENUE") if OS.get_environment("VENUE") != "" else "gym"
	if venue != "gym":
		arena.progress["venue"] = venue
		arena.set_venue(venue)
	var s = Airframe.stock()
	var out = {"fields": {}, "rules": {}, "geo": {}}
	for f in s.fields:
		out.fields[f] = s.fields[f]
	out.fields["mass"] = s.mass
	out.fields["com"] = _v(s.com) if int(s.com_mode) == 1 else [0, 0, 0]
	out.fields["gravity"] = float(ProjectSettings.get_setting("physics/3d/default_gravity")) * float(s.gravity_scale)
	out.fields["cam_init_pitch"] = s.cam_pitch
	var shape = s.shape
	if shape is ConvexPolygonShape3D:
		var pts = []
		for p in shape.points:
			pts.append(_v(s.shape_xf * p))
		out.fields["shape_points"] = pts
	elif shape is BoxShape3D:
		out.fields["shape_box"] = _v(shape.size)
	out.rules = {"pellet_damage": Data.PELLET_DAMAGE, "whoop_radius": Data.WHOOP_RADIUS, "seat_radius": Data.SEAT_RADIUS,
		"pellet_hit_pad": Data.PELLET_HIT_PAD, "seat_hp": Data.SEAT_HP, "protect_time": Data.PROTECT_TIME, "pellet_life": 1.6}
	var g = arena.geo
	out.geo["half"] = [float(g.hx), float(g.h), float(g.hz)] if g.get("hx") != null else [Geo.HX, Geo.H, Geo.HZ]
	out["venue"] = venue
	var row: Dictionary = Data.rules(venue)
	out["venue_rules"] = row
	var sp_pts = []
	for q in load("res://features/dogfight/net_pilot.gd").search_points(arena):
		sp_pts.append(_v(q))
	out.geo["search_points"] = sp_pts
	out.geo["solid"] = _boxes(g.body, arena)
	out.geo["thin"] = _boxes(g.thin_body, arena)
	out.geo["hazard_boxes"] = []
	if g.get("hazard") != null and g.hazard != null:
		out.geo["hazard_hub"] = _v(g.hazard_hub)
		for cs in g.hazard.get_children():
			if cs is CollisionShape3D:
				out.geo.hazard_boxes.append({"c": _v(cs.position), "size": _v(cs.shape.size)})
	out.geo["hazard_rate"] = 0.62
	var spots = []
	for sp in g.pickup_spots:
		spots.append(_v(sp))
	out.geo["pickup_spots"] = spots
	out.rules["pickup_grab"] = 1.05
	out.rules["pickup_respawn"] = Data.PICKUP_RESPAWN
	out.rules["repair_hp"] = Data.REPAIR_HP
	out.rules["shield_hits"] = Data.SHIELD_HITS
	out.rules["turbo_thrust"] = Data.TURBO_THRUST
	out.rules["turbo_drag"] = Data.TURBO_DRAG
	out.rules["fx_time"] = {"rapid": Data.POWERUPS.rapid.time, "triple": Data.POWERUPS.triple.time, "shield": Data.POWERUPS.shield.time, "turbo": Data.POWERUPS.turbo.time, "mini": Data.POWERUPS.mini.time}
	var pads = []
	for pd in g.pads:
		pads.append({"p": _v(pd[0]), "yaw": pd[1]})
	out.geo["pads"] = pads
	var cov = []
	for c in arena.nav.cover:
		cov.append(_v(c))
	out.geo["cover"] = cov
	var free = []
	for i in arena.nav.free_cells:
		free.append(_v(arena.nav.centre_i(i)))
	out.geo["free"] = free
	# The game's own route graph (nav.gd's AStar3D), so the simulator's shortest routes are the game's.
	var nav = arena.nav
	var slot = {}
	var k = 0
	for i in nav.free_cells:
		slot[i] = k
		k += 1
	var npos = []
	var links = []
	for i in nav.free_cells:
		npos.append(_v(nav.astar.get_point_position(i)))
		var conn = []
		for j in nav.astar.get_point_connections(i):
			conn.append(slot[j])
		links.append(conn)
	out.geo["nav"] = {"pos": npos, "links": links, "tops": Array(nav.tops), "cell": nav.CELL, "nx": nav.NX, "ny": nav.NY, "nz": nav.NZ,
		"index": Array(nav.free_cells)}
	var f = FileAccess.open(OS.get_environment("OUT"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("EXPORT solid=", out.geo.solid.size(), " thin=", out.geo.thin.size(), " cover=", cov.size(), " free=", free.size())
	quit()
