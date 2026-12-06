extends RefCounted
## The road network's design intent, in one place: which places the roads
## serve, the keep-outs the router must respect, and the order roads are
## laid (later roads join the nearest earlier one). road_planner.gd does the
## routing; everything here is plain data built from the live world.
##
## Network (a small Douglas County layout, not a grid):
##   Rochester Road (paved, 2 lanes): Sutherlin (the north end of N State
##     St) -> north along the west bank -> through the Rochester Covered
##     Bridge (the only river crossing) -> the Henderson farm, the hobby shop
##     and the spawn pad -> east toward the vineyard hills.
##   Rochester Road also leaves town at the south end of Umpqua St, south
##     along the west bank toward Roseburg (off the edge of the map).
##   Sutherlin's town streets (features/town/town_layout.gd): the real town's
##     streets from OpenStreetMap (Central Ave, State St, Calapooia St,
##     Umpqua St, 1st and 2nd Ave, Everett Ave), laid as fixed polylines (not
##     routed) right after the three paved routes, which start at the town's
##     two gates; every building and yard is a keep-out, so later roads
##     (Coast Range Road, cabin driveways) join a town street instead of
##     cutting through yards.
##   Gravel: Coast Range Road (west from the west-bank road toward the coast
##     relay chain), the farm drives (barn, silo, farmhouse), the fairground, Aunt
##     Marge's trailer, the vineyard, the lumber mill (logging road, going
##     on north toward the North Umpqua Canyon), switchbacks up to the
##     Illahee Rock lookout, and driveways to cabins near a road.

const TQ = preload("res://features/terrain/terrain_query.gd")
const QuestData = preload("res://features/quests/quest_data.gd")
const CourseData = preload("res://features/missions/course_data.gd")
const HiveLayout = preload("res://features/hive/hive_layout.gd")
const TownLayout = preload("res://features/town/town_layout.gd")

const CABIN_REACH := 320.0        # cabins this close to a road get a driveway

## Exploration landmarks (x, z, keep-out radius).
const LANDMARKS := [
	Vector3(-215, -275, 30), Vector3(375, -125, 40), Vector3(-500, 250, 34),
	Vector3(-750, -375, 40), Vector3(750, -875, 30),
]


static func _local(o: Vector3, yaw: float, lx: float, lz: float) -> Vector2:
	var v = Basis(Vector3.UP, yaw) * Vector3(lx, 0, lz)
	return Vector2(o.x + v.x, o.z + v.z)


## pois: {id: site} (find_site() results); footprints: TQ.building_footprints()
## format; cabins: [{"pos": Vector3, "yaw"}]; towers: [[Vector2, placed]].
static func context(pois: Dictionary, footprints: Array, cabins: Array, towers: Array, spawn: Vector2) -> Dictionary:
	var hard = []
	var soft = []
	var rects = []
	var ellipses = []
	var spurs = []
	# --- Spawn pad, job givers, course gates and trees -------------------------------
	hard.append([spawn, 8.0])
	for g in CourseData.GIVERS:
		hard.append([spawn + Vector2(g[2], g[3]), 2.5])
	for c in CourseData.COURSES:
		for gate in c.gates:
			soft.append([spawn + Vector2(gate[0], gate[1]), float(gate[3]) + 3.0, 6.0])
		for t in c.get("trees", []):
			hard.append([spawn + Vector2(t[0], t[1]), 2.0])
	# --- Hive shafts, exploration landmarks ---------------------------------------------
	for k in HiveLayout.SHAFTS:
		var sh = HiveLayout.SHAFTS[k]
		hard.append([Vector2(sh.x, sh.z), 9.0])
	for l in LANDMARKS:
		hard.append([Vector2(l.x, l.y), l.z])
	# --- Quest characters and set pieces (moved off the water like quests.gd does) ---
	for id in QuestData.CHARACTERS:
		var ch = QuestData.CHARACTERS[id]
		if ch.has("at") and not ch.get("shop", false):
			hard.append([_dry(Vector2(ch.at[0], ch.at[1])), 2.5])
	var prop_r = {"oak": 6.5, "trailer": 6.5, "crop_circle": 16.0, "hay_gap": 4.0, "target_bale": 2.0, "tripod": 2.0}
	var prop_xz = {}
	for id in QuestData.PROPS:
		var p = QuestData.PROPS[id]
		var xz = _dry(Vector2(p.at[0], p.at[1]))
		prop_xz[id] = xz
		if p.kind == "fairground":
			ellipses.append([xz + Vector2(0, -1.0), Vector2(31.0, 28.0)])
		else:
			hard.append([xz, prop_r.get(p.kind, 4.0)])
	# --- Relay towers ----------------------------------------------------------------------
	for t in towers:
		if t[1]:
			hard.append([t[0], 6.0])
		else:
			# Not placed yet: its pad goes near the nominal spot.
			hard.append([t[0], 6.0])
			soft.append([t[0], 16.0, 3.0])
	# --- POIs: keep-out rectangles and the anchors / spur ends they offer ---------------
	if pois.has("covered_bridge"):
		var b = pois.covered_bridge
		rects.append({"xz": Vector2(b.origin.x, b.origin.z), "half": Vector2(float(b.length) * 0.5 + 2.0, 6.0), "yaw": b.yaw})
	var town_streets = []
	var town_gates = {}
	if pois.has("main_street"):
		var m = pois.main_street
		rects.append({"xz": Vector2(m.origin.x, m.origin.z), "half": Vector2(47.0, 27.0), "yaw": m.yaw})
		# Sutherlin: buildings and yards are keep-outs, the town streets are
		# laid as given, the county roads start at the town's gates.
		for r in TownLayout.keepouts(m):
			rects.append(r)
		town_streets = TownLayout.road_specs(m)
		town_gates = TownLayout.gates(m)
	if pois.has("trestle"):
		var t = pois.trestle
		var a = float(t.get("portal_a", 60.0)) + 6.0
		var bb = float(t.get("portal_b", 60.0)) + 6.0
		var c = _local(t.origin, t.yaw, (a - bb) * 0.5, 0.0)
		rects.append({"xz": c, "half": Vector2((a + bb) * 0.5, 9.0), "yaw": t.yaw})
	if pois.has("lumber_mill"):
		var m = pois.lumber_mill
		rects.append({"xz": Vector2(m.origin.x, m.origin.z), "half": Vector2(52.0, 21.0), "yaw": m.yaw})
		spurs.append({"id": "mill", "name": "Mill Road", "kind": "gravel", "dest": "Umpqua Lumber Co. Mill",
			"end": _local(m.origin, m.yaw, -34.0, 19.0), "approach": _local(m.origin, m.yaw, -34.0, 42.0),
			"y": m.origin.y, "anchor_kind": "yard", "w0": 6.0, "order": 70, "logging": true})
		# The logging road goes on north, toward the North Umpqua Canyon.
		spurs.append({"id": "canyon_road", "name": "North Umpqua Road", "kind": "gravel", "dest": "North Umpqua Canyon",
			"end": Vector2(56, -1080), "order": 71, "max_nodes": 200000})
	if pois.has("vineyard"):
		var v = pois.vineyard
		rects.append({"xz": _local(v.origin, v.yaw, 0.0, 7.0), "half": Vector2(19.0, 31.0), "yaw": v.yaw})
		spurs.append({"id": "vineyard", "name": "Vineyard Lane", "kind": "gravel", "dest": "Calapooya Hills Vineyard",
			"end": _local(v.origin, v.yaw, 0.0, 41.0), "approach": _local(v.origin, v.yaw, 0.0, 52.0), "order": 60,
			"parking": true})
	if pois.has("lookout"):
		var l = pois.lookout
		hard.append([Vector2(l.origin.x, l.origin.z), 6.0])
		spurs.append({"id": "lookout", "name": "Lookout Road", "kind": "gravel", "dest": "Illahee Rock Lookout",
			"end": _local(l.origin, l.yaw, 0.0, -10.0), "y": l.origin.y, "anchor_kind": "summit", "w0": 5.0,
			"order": 80, "max_nodes": 400000,
			# Since the Sutherlin basin, the ridge falls to the floor too
			# steeply for 12% gravel on every side: 16% switchbacks.
			"grade": 0.16})
	# Toward the Coast Range: west from the west-bank road past the West Hollow
	# relay (the first hop of the coast relay chain) to the foot of the hills.
	spurs.append({"id": "coast_road", "name": "Coast Range Road", "kind": "gravel", "dest": "Coast Range",
		"end": Vector2(-420, 128), "order": 50, "max_nodes": 150000})
	# --- Farm, shop, fair, trailer ---------------------------------------------------------
	var fp_by_id = {}
	for f in footprints:
		fp_by_id[f.id] = f
	if fp_by_id.has("hobby_shop"):
		var f = fp_by_id.hobby_shop
		var o = Vector3(f.xz.x, 0, f.xz.y)
		spurs.append({"id": "shop", "name": "Hobby Shop Lane", "kind": "paved", "dest": "Umpqua Hobby & Drone",
			"end": _local(o, f.yaw, f.half.x + 4.5, 1.0), "approach": _local(o, f.yaw, f.half.x + 14.0, 1.0),
			"order": 10, "parking": true})
	for id in ["barn", "silo", "house"]:
		if not fp_by_id.has(id):
			continue
		var f = fp_by_id[id]
		var o = Vector3(f.xz.x, 0, f.xz.y)
		var front = f.half.y + (7.0 if id == "barn" else 5.0)
		spurs.append({"id": id, "name": "Henderson Farm", "kind": "gravel", "dest": "Henderson Farm" if id != "silo" else "",
			"end": _local(o, f.yaw, 0.0, front), "approach": _local(o, f.yaw, 0.0, front + 8.0),
			"order": {"barn": 20, "silo": 21, "house": 22}[id], "mailbox": id == "house"})
		# features/indoor flattens the yard in front of the building to its
		# floor (minus 5 cm): end the drive at that height, or it ran up to a
		# metre under the levelled apron.
		if f.has("floor") and is_finite(float(f.floor)):
			spurs[spurs.size() - 1]["y"] = float(f.floor) - 0.05
			spurs[spurs.size() - 1]["anchor_kind"] = "pad"
			spurs[spurs.size() - 1]["w0"] = 4.2
	if prop_xz.has("fair"):
		var c: Vector2 = prop_xz.fair
		spurs.append({"id": "fair", "name": "Fairground Road", "kind": "gravel", "dest": "Douglas County Fair",
			"end": c + Vector2(4, -36), "order": 30})
	if prop_xz.has("trailer"):
		var c: Vector2 = prop_xz.trailer
		spurs.append({"id": "trailer", "name": "", "kind": "gravel", "dest": "", "end": c + Vector2(-3, 11), "order": 40,
			"mailbox": true, "pickup": true})
	# --- Cabins: driveways (only those near a road get one; roads.gd filters) -------------
	var k = 0
	for c in cabins:
		var pos: Vector3 = c.pos
		var o = Vector3(pos.x, 0, pos.z)
		hard.append([Vector2(pos.x, pos.z), 7.6 + 3.5])
		spurs.append({"id": "cabin_%d" % k, "name": "", "kind": "gravel", "dest": "", "cabin": true,
			"end": _local(o, c.yaw, 0.0, -(7.6 + 6.5)), "order": 90 + k, "max_nodes": 30000, "mailbox": true,
			"pickup": k % 3 == 0})
		k += 1
	spurs.sort_custom(func(a, b): return a.order < b.order)
	return {
		"spawn": spawn, "pois": pois, "footprints": footprints, "hard": hard, "soft": soft, "rects": rects,
		"ellipses": ellipses, "spurs": spurs, "cabin_reach": CABIN_REACH, "town_streets": town_streets,
		"town_gates": town_gates,
		"east_end": Vector2(420, 226), "east_via": [], "south_end": Vector2(-80, 1160), "south_via": [],
	}


static func _dry(xz: Vector2) -> Vector2:
	var d = TQ.dry_spot(xz, TQ.PROP_MARGIN + 4.0, 60.0)
	return d if d != null else xz
