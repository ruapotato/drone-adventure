extends SceneTree
## Placement + data validation for the Wilds. Run headless from the project root:
##   godot --headless --path . --script features/wilds/tools/validate_wilds.gd
## Checks every unit (mini-location or stand-alone find) and every carry
## destination against the real surface function, the baked road plan and a
## snapshot of the other features' sites (tools/keepouts.csv: relays, POIs,
## landmarks, cabins, hoop lines, quest props ... as resolved in a real world
## load), then builds every unit off-tree and checks that each find has what
## its trigger needs. Prints "WILDS VALIDATION PASS" or the failures.

const Data = preload("res://features/wilds/wilds_data.gd")
const Kit = preload("res://features/wilds/wilds_kit.gd")
const Props = preload("res://features/wilds/wilds_props.gd")
const Sites = preload("res://features/wilds/wilds_sites.gd")
const Wilds = preload("res://features/wilds/wilds.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const RD = preload("res://features/regions/region_data.gd")
const RoadIndex = preload("res://features/roads/road_index.gd")

const RAD := {"relay": 28.0, "poi": 80.0, "landmark": 70.0, "cabin": 34.0, "hoop": 8.0, "rhoop": 8.0, "rlandmark": 40.0, "relic": 5.0,
	"outpost": 55.0, "quest": 40.0, "home": 170.0, "hive": 30.0, "mission": 30.0, "boss": 125.0, "waterfall": 30.0}
const TOWN := Rect2(-1590, 120, 3150, 1080)

var fails := []
var warns := []
var keep := []
var idx: RoadIndex


func fail(id: String, why: String) -> void:
	fails.append("%s: %s" % [id, why])


func _initialize() -> void:
	TQ.warm()
	var f = FileAccess.open("res://features/wilds/tools/keepouts.csv", FileAccess.READ)
	while not f.eof_reached():
		var a = f.get_line().split(",")
		if a.size() >= 5:
			keep.append([a[0], a[1], Vector2(float(a[2]), float(a[4]))])
	keep.append(["rock", "arch", Vector2(RD.ARCH_C.x, RD.ARCH_C.z)])
	keep.append(["rock", "roof", Vector2(RD.ROOF_C.x, RD.ROOF_C.z)])
	keep.append(["rock", "grotto", Vector2(RD.GROTTO_C.x, RD.GROTTO_C.z)])
	idx = RoadIndex.new()
	idx.build(load("res://features/roads/road_plan.res").get_meta("plan").roads)
	var props = Props.new()
	var sites = Sites.new()
	var site_ids := {}
	var units := []
	for s in Data.SITES:
		if site_ids.has(s.id):
			fail(s.id, "duplicate site id")
		site_ids[s.id] = {"def": s, "members": []}
		units.append({"id": s.id, "def": s, "site": true, "members": site_ids[s.id].members})
	var ids := {}
	var counts := {"total": 0, "hard": 0, "interactive": 0}
	var by_region := {}
	var by_how := {}
	var by_tool := {}
	for d in Data.FINDS:
		if ids.has(d.id):
			fail(d.id, "duplicate find id")
		ids[d.id] = d
		counts.total += 1
		by_region[d.r] = int(by_region.get(d.r, 0)) + 1
		var how = str(d.get("how", "near"))
		by_how[how] = int(by_how.get(how, 0)) + 1
		if how != "near" or d.has("when") or d.has("after"):
			counts.interactive += 1
		if d.has("tool"):
			by_tool[d.tool] = int(by_tool.get(d.tool, 0)) + 1
		for key in ["name", "text"]:
			if str(d.get(key, "")).length() < 3:
				fail(d.id, "missing " + key)
		var pay = int(d.get("pay", 0))
		var hard = bool(d.get("hard", false))
		if hard:
			counts.hard += 1
			if str(d.get("hint", "")).length() < 10:
				fail(d.id, "hard find without a hint")
		if pay < 8 or pay > (40 if hard else 25):
			fail(d.id, "pay %d out of range" % pay)
		if how in ["paint", "shock"]:
			if not hard:
				fail(d.id, "paint / shock finds must be hard")
			var word = "paintball" if how == "paint" else "shock pulse"
			if str(d.get("hint", "")).to_lower().find(word) < 0:
				fail(d.id, "hint does not name the tool (%s)" % word)
		if d.has("set") and not Data.SETS.has(d.set):
			fail(d.id, "unknown set")
		if d.has("after") and not ids.has(d.after) and not _later(d.after):
			fail(d.id, "after: unknown find " + str(d.after))
		if d.has("site"):
			if not site_ids.has(d.site):
				fail(d.id, "unknown site " + str(d.site))
			else:
				site_ids[d.site].members.append(d)
				if site_ids[d.site].def.r != d.r:
					fail(d.id, "region differs from its site")
		else:
			units.append({"id": d.id, "def": d, "site": false, "members": [d]})
	# --- placement ---
	var placed := []
	for u in units:
		var d: Dictionary = u.def
		var xz = Vector2(d.at[0], d.at[1])
		var fp = float(d.get("fp", 3.0))
		_check_spot(u.id, d, xz, fp, u.site, false)
		for o in placed:
			if o[1].distance_to(xz) < 25.0:
				fail(u.id, "only %.0f m from %s" % [o[1].distance_to(xz), o[0]])
		placed.append([u.id, xz])
		if d.has("to"):
			var t = Vector2(d.to[0], d.to[1])
			_check_spot(u.id + " (to)", d, t, 3.0, false, true)
			if t.distance_to(xz) > 220.0:
				fail(u.id, "carry destination %.0f m away" % t.distance_to(xz))
		var region = "canyon" if (xz.y < -600.0 and xz.x > -1100.0) else ("coast" if xz.x < -650.0 else "valley")
		if region != d.r:
			fail(u.id, "is in %s but says %s" % [region, d.r])
	# --- builders ---
	var t_max = 0
	for u in units:
		var d: Dictionary = u.def
		var xz = Vector2(d.at[0], d.at[1])
		var who = sites if u.site else props
		var fn = ("s_" if u.site else "b_") + str(d.k)
		if not who.has_method(fn):
			fail(u.id, "no builder " + fn)
			continue
		if u.site and u.members.size() < 2:
			fail(u.id, "mini-location with %d finds" % u.members.size())
		var k = Kit.new()
		var yaw = Wilds.face_yaw(str(d.face), xz) if d.has("face") else deg_to_rad(float(d.get("yaw", float(hash(u.id) % 360))))
		k.setup(Wilds.ground_point(d, xz), yaw, hash(u.id))
		var t0 = Time.get_ticks_usec()
		who.call(fn, k, d)
		k.finish()
		t_max = maxi(t_max, Time.get_ticks_usec() - t0)
		if k.root.get_node("mesh").mesh.get_surface_count() == 0:
			fail(u.id, "builds nothing")
		for m in u.members:
			var key = str(m.get("part", m.id)) if u.site else ""
			if not k.parts.has(key):
				fail(m.id, "builder %s has no part '%s'" % [fn, key])
				continue
			var part: Dictionary = k.parts[key]
			var how = str(m.get("how", "near"))
			var mv = []
			for x in k.movers:
				if x.key == key:
					mv.append(x.kind)
			match how:
				"through":
					if part.gates.is_empty():
						fail(m.id, "through: no gates")
				"shoot", "paint", "shock":
					if part.targets.is_empty():
						fail(m.id, how + ": no targets")
				"push":
					if not ("rigid" in mv):
						fail(m.id, "push: no rigid mover")
				"carry":
					if not ("item" in mv):
						fail(m.id, "carry: no item")
					var has_dest = d.has("to")
					for x in k.movers:
						if x.key == key and x.has("dest"):
							has_dest = true
					if not has_dest:
						fail(m.id, "carry: no destination")
				"follow":
					if not ("node" in mv) or part.path.size() < 2:
						fail(m.id, "follow: no mover / path")
				"seq":
					if part.seq.size() < 2:
						fail(m.id, "seq: no points")
			# Focus point above the ground and not far underground / in the sky.
			var wp: Vector3 = k.world(part.pt)
			var g = TQ.surface_height(wp.x, wp.z)
			if int(d.get("wet", 0)) == 0 and (wp.y < g - 0.3 or wp.y > g + 20.0):
				fail(m.id, "focus point %.1f m above ground" % (wp.y - g))
		if d.has("to_k"):
			if not props.has_method("b_" + str(d.to_k)):
				fail(u.id, "no builder b_" + str(d.to_k))
		k.root.free()
		for x in k.movers:
			pass
	var hard_tools = 0
	print("finds %d  (valley %d, canyon %d, coast %d)  mini-locations %d  units %d" % [counts.total, by_region.get("valley", 0), by_region.get("canyon", 0), by_region.get("coast", 0), Data.SITES.size(), units.size()])
	print("hard %d  interactive (not plain fly-near) %d  by how %s  by tool %s" % [counts.hard, counts.interactive, by_how, by_tool])
	var sets := {}
	for d in Data.FINDS:
		if d.has("set"):
			sets[d.set] = int(sets.get(d.set, 0)) + 1
	print("sets ", sets, "  slowest build %.1f ms" % (t_max / 1000.0))
	for w in warns:
		print("WARN ", w)
	for x in fails:
		print("FAIL ", x)
	print("WILDS VALIDATION %s (%d failures, %d warnings)" % ["PASS" if fails.is_empty() else "FAILED", fails.size(), warns.size()])
	quit(0 if fails.is_empty() else 1)


func _later(id: String) -> bool:
	for d in Data.FINDS:
		if d.id == id:
			return true
	return false


func _check_spot(id: String, d: Dictionary, xz: Vector2, fp: float, is_site: bool, is_dest: bool) -> void:
	var h = TQ.surface_height(xz.x, xz.y)
	if is_nan(h):
		fail(id, "no ground")
		return
	if TOWN.has_point(xz):
		fail(id, "inside the town basin")
	var wet = 0 if is_dest else int(d.get("wet", 0))
	var wd = TQ.water_distance(xz.x, xz.y)
	if wet == 0:
		if wd < 4.0:
			fail(id, "%.1f m from the water (not marked wet)" % wd)
		elif is_site and wd < fp:
			fail(id, "site footprint reaches the water (wd %.1f, fp %.1f)" % [wd, fp])
	elif wd > 16.0:
		fail(id, "marked wet but %.0f m from water" % wd)
	# Ground spread under the footprint.
	if fp > 0.0 and wet == 0:
		var lo = h
		var hi = h
		for r in [fp * 0.5, fp]:
			for k in 8:
				var o = Vector2.from_angle(k * TAU / 8.0) * r
				var hh = TQ.surface_height(xz.x + o.x, xz.y + o.y)
				lo = minf(lo, hh)
				hi = maxf(hi, hh)
		var limit = (3.2 if is_site else (4.2 if d.has("face") else 3.0))
		if hi - lo > limit:
			fail(id, "ground spread %.1f m over r %.0f (limit %.1f)" % [hi - lo, fp, limit])
	var rd = idx.distance(xz, 64.0)
	if d.get("road", false) and not is_dest:
		if rd < 3.0 or rd > 20.0:
			fail(id, "roadside find %.1f m from the road edge" % rd)
		if is_site and rd < fp:
			warns.append("%s: roadside site footprint %.0f m, road edge %.1f m" % [id, fp, rd])
	elif rd < maxf(fp, 3.0) + 3.0:
		fail(id, "%.1f m from a road" % rd)
	for kp in keep:
		var r = float(RAD.get(kp[0], 60.0 if kp[0] == "rock" else 30.0))
		var dd = xz.distance_to(kp[2])
		if dd < r + minf(fp, 6.0) * 0.5:
			fail(id, "%.0f m from %s %s (keep-out %.0f)" % [dd, kp[0], kp[1], r])
