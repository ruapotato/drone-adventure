extends RefCounted
## Sutherlin's town plan, as plain deterministic data: the real town's
## streets (OpenStreetMap, features/town/osm: handed to features/roads, which
## plans, meshes and collides them with the rest of the network), the houses
## on their real lots, the shops and offices, the civic buildings, and every
## footprint other features must avoid.
##
## Everything is laid out in Sutherlin Main Street's own frame (the POI site,
## features/poi/sites/main_street.gd): u runs along Main Street (its local
## +x, real Central Avenue toward the east), v runs north (its local -z), the
## street surface is y = 0. The real town is kept 1:1; osm_convert.py turned
## it to fit the game's west-bank valley floor (osm/sutherlin_osm.gd SITE),
## Main Street is Central Ave between State St and Umpqua St, Rochester Road
## comes in from the covered bridge at the north end of N State St, and the
## road to Roseburg leaves from the south end of Umpqua St.
##
## Lots have their own frame (the old town's, rotated onto the real lot): u'
## along the street, v' back from the back of the sidewalk, the house facing
## the street ("s"). house_plan() works in that frame, exactly as before;
## "lx" (Transform3D) takes lot-frame points (u', y, -v') into the town frame.
##
## Static functions only (worker-thread safe).

const TQ = preload("res://features/terrain/terrain_query.gd")
const MainStreet = preload("res://features/poi/sites/main_street.gd")
const OSM = preload("res://features/town/osm/sutherlin_osm.gd")

const VERSION := 4

# --- Streets ------------------------------------------------------------------
const STREET_HW := 3.5          # residential asphalt half width (7 m)
const WALK := 1.7               # curb + sidewalk beyond the asphalt edge
const EDGE := STREET_HW + WALK  # street centre to the back of the sidewalk
const STREETS := OSM.STREETS    # [{"id", "name", "pts": [[u, v]...], "a", "b", "hw", "walk", "class"}]
const STOPS := OSM.STOPS        # [u, v, [approach ids that stop], [corner names]]
const GATES := OSM.GATES
const LOTS := OSM.LOTS
const BOXES := OSM.BOXES
const CIVIC := OSM.CIVIC
const TILE := 80.0

## Mailbox names (some townsfolk the player knows from the quests live here).
const NAMES := ["MILLER", "OKAFOR", "PELL", "HANSEN", "NGUYEN", "BAKER", "RAMIREZ", "COLE", "JOHNSON",
	"PRATT", "LARSEN", "KIM", "DAVIS", "THOMPSON", "REYES", "WALSH", "OLSEN", "BROOKS", "HAYES",
	"PARKER", "WEBB", "FOSTER", "GRAY", "HUNT", "LANE", "MASON"]


# =====================================================================================
# Frames
# =====================================================================================

static func main_site() -> Dictionary:
	var poi = load("res://features/poi/poi.gd")
	for def in poi.SITES:
		if def.id == "main_street":
			return MainStreet.find_site(def.xz, poi)
	return {}


static func xform(ms: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(ms.yaw)), ms.origin)


## World xz of local (u, v).
static func w2(ms: Dictionary, u: float, v: float) -> Vector2:
	var p = xform(ms) * Vector3(u, 0, -v)
	return Vector2(p.x, p.z)


## Local (u, v) of a world xz.
static func l2(ms: Dictionary, xz: Vector2) -> Vector2:
	var p = xform(ms).affine_inverse() * Vector3(xz.x, float(ms.origin.y), xz.y)
	return Vector2(p.x, -p.z)


## World yaw of something rotated `a` (radians) in the town frame.
static func yaw(ms: Dictionary, a: float) -> float:
	return float(ms.yaw) + a


## Rotation `a` that turns an object's +z (front) to face a street on side `facing`.
static func facing_angle(facing: String) -> float:
	match facing:
		"s": return 0.0          # front toward -v (local +z)
		"n": return PI           # toward +v
		"e": return PI * 0.5     # toward +u
		"w": return -PI * 0.5
	return 0.0


## A lot's frame -> town frame (lot-local points are (u', y, -v')).
static func lot_xform(lot: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(lot.a)), Vector3(float(lot.x[0]), 0.0, -float(lot.x[1])))


## Town-frame (u, v) of a lot-frame (u', v').
static func lot_uv(lot: Dictionary, u: float, v: float) -> Vector2:
	var p = lot_xform(lot) * Vector3(u, 0, -v)
	return Vector2(p.x, -p.z)


## The tile (block) a town-frame point falls in: "x_y" in TILE units.
static func tile_id(uv: Vector2) -> String:
	return "%d_%d" % [floori(uv.x / TILE), floori(uv.y / TILE)]


static func tile_rect(id: String) -> Rect2:
	var p = id.split("_")
	return Rect2(float(p[0]) * TILE, float(p[1]) * TILE, TILE, TILE)


# =====================================================================================
# Streets for features/roads
# =====================================================================================

## Street specs in world space for road_planner.gd: [{"id", "name", "pts":
## PackedVector2Array (world xz), "a": {...}, "b": {...}, "y_a" (Main Street
## end only)}], in commit order (a street is listed after every street it
## joins).
static func road_specs(ms: Dictionary) -> Array:
	var out = []
	if ms.is_empty():
		return out
	for s in STREETS:
		var pts = PackedVector2Array()
		for p in s.pts:
			pts.append(w2(ms, p[0], p[1]))
		var spec = {"id": s.id, "name": s.name, "pts": pts, "a": s.get("a", {}).duplicate(),
			"b": s.get("b", {}).duplicate(), "hw": float(s.hw), "walk": float(s.walk), "lanes": int(s.get("lanes", 2)),
			"centre": int(s.get("centre", 0))}
		if spec.a.get("main", false):
			spec["y_a"] = float(ms.origin.y)
			var d = w2(ms, s.pts[1][0], s.pts[1][1]) - pts[0]
			spec["dir_a"] = d.normalized()
		out.append(spec)
	return out


## Where the town's streets meet the county roads (road_planner anchors):
## {"north": {"end": world xz, "dir": world xz (outward), "w0"}, "south": ...}.
static func gates(ms: Dictionary) -> Dictionary:
	var out = {}
	if ms.is_empty():
		return out
	for k in GATES:
		var g = GATES[k]
		var hw = STREET_HW
		for s in STREETS:
			if s.id == g.street:
				hw = float(s.hw)
		var p = w2(ms, g.p[0], g.p[1])
		var q = w2(ms, g.p[0] + g.dir[0], g.p[1] + g.dir[1])
		out[k] = {"end": p, "dir": (q - p).normalized(), "w0": hw * 2.0, "street": g.street}
	return out


static func street(id: String) -> Dictionary:
	for s in STREETS:
		if s.id == id:
			return s
	return {}


## Keep-out rectangles (road_planner "rects" format): every building and its
## yard, so no other road is routed through town (the town's own streets are
## fixed).
static func keepouts(ms: Dictionary) -> Array:
	var out = []
	if ms.is_empty():
		return out
	for f in local_footprints():
		out.append({"xz": w2(ms, f[1], f[2]), "half": Vector2(f[3], f[4]), "yaw": float(ms.yaw) + f[6], "id": "town_" + f[0]})
	for lot in LOTS:
		var c = lot_uv(lot, (float(lot.u0) + float(lot.u1)) * 0.5, (float(lot.v0) + float(lot.v1)) * 0.5)
		out.append({"xz": w2(ms, c.x, c.y), "half": Vector2((float(lot.u1) - float(lot.u0)) * 0.5, (float(lot.v1) - float(lot.v0)) * 0.5),
			"yaw": float(ms.yaw) + float(lot.a), "id": "town_yard_" + str(lot.id)})
	return out


# =====================================================================================
# Lots, houses and footprints
# =====================================================================================

## House plan on a lot, in the LOT frame: {"lot", "block" (tile id), "kit",
## "seed", "enter", "u", "v" (house centre), "a" (rotation, 0: facing the
## street), "w", "d" (house body, incl. porch, excl. garage), "garage":
## {"side": -1/+1, "w", "d", "kind", "u", "v"}, "drive", "facing" ("s"),
## "yard": [u0, u1, v0, v1], "lx" (lot -> town Transform3D), "la" (the lot's
## rotation in the town frame)}. Deterministic per seed. Lots from the old
## town (no "w") are planned exactly as before; the rest from their OSM
## footprint.
static func house_plan(lot: Dictionary) -> Dictionary:
	var h: Dictionary
	if lot.has("w"):
		h = _footprint_plan(lot)
	else:
		h = _old_plan([lot.id, "", float(lot.u0), float(lot.u1), float(lot.v0), float(lot.v1), "s", lot.kit, int(lot.seed), str(lot.enter)],
			float(lot.get("walk", WALK)))
	h["lx"] = lot_xform(lot)
	h["la"] = float(lot.a)
	h["block"] = tile_id(lot_uv(lot, h.u, h.v))
	h["street"] = str(lot.get("street", ""))
	return h


static func _footprint_plan(lot: Dictionary) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = int(lot.seed) * 7919 + 13
	var g: Dictionary = lot.garage
	var walk = float(lot.get("walk", WALK))
	var gk: String = g.kind
	var gw = float(g.w)
	var gd = float(g.d)
	var gu = float(g.u)
	var gv = float(g.v)
	var drive = [[gu, -(walk + 0.05)], [gu, gv - gd * 0.5]]
	var w = float(lot.w)
	return {"lot": lot.id, "kit": lot.kit, "seed": int(lot.seed), "enter": "", "u": float(lot.bu), "v": float(lot.bv),
		"a": 0.0, "w": w, "d": float(lot.d), "facing": "s", "sgn": 1.0, "front_v": float(lot.v0),
		"garage": {"side": float(g.side), "w": gw, "d": gd, "kind": gk, "u": gu, "v": gv},
		"drive": drive, "yard": [float(lot.u0), float(lot.u1), float(lot.v0), float(lot.v1)], "setback": float(lot.setback),
		"frontage": float(lot.u1) - float(lot.u0), "depth": float(lot.v1) - float(lot.v0),
		"rng_seed": rng.randi(), "total": w + gw, "walk": walk, "wings": lot.get("wings", [])}


## The old town's plan (same numbers as before, so the enterable houses,
## their interiors, gaps and crystals come out identical).
static func _old_plan(lot: Array, walk := WALK) -> Dictionary:
	var rng = RandomNumberGenerator.new()
	rng.seed = int(lot[8]) * 7919 + 13
	var kit: String = lot[7]
	var u0: float = lot[2]
	var u1: float = lot[3]
	var v0: float = lot[4]
	var v1: float = lot[5]
	var facing: String = lot[6]
	var frontage = u1 - u0
	var depth = v1 - v0
	# House body size by kit (w along the street, d deep).
	var w = 0.0
	var d = 0.0
	var gw = 0.0
	var gkind = ""
	match kit:
		"ranch":
			w = clampf(rng.randf_range(12.0, 15.0), 10.0, frontage - 9.0)
			d = rng.randf_range(8.5, 9.6)
			gw = 6.6
			gkind = "garage2" if frontage > 18.0 else "garage1"
		"farm":
			w = clampf(rng.randf_range(9.0, 10.5), 8.0, frontage - 7.0)
			d = rng.randf_range(8.0, 9.0)
			gw = 3.6
			gkind = "carport" if rng.randf() < 0.5 else "garage1"
		"bungalow":
			w = clampf(rng.randf_range(8.0, 9.2), 7.5, frontage - 5.5)
			d = rng.randf_range(10.0, 11.5)
			gw = 3.4
			gkind = "carport"
		"cape":
			w = clampf(rng.randf_range(9.5, 10.5), 8.5, frontage - 6.0)
			d = rng.randf_range(8.0, 8.8)
			gw = 3.8
			gkind = "garage1"
	if frontage < 16.0:
		gkind = "carport"
		gw = minf(gw, 3.3)
	var garage_side = -1.0 if rng.randf() < 0.5 else 1.0
	if str(lot[9]) == "garage":
		gkind = "garage2"
		gw = 6.6
	var gd = 6.8 if gkind != "carport" else 6.0
	var setback = rng.randf_range(6.5, 8.0) if kit != "farm" else rng.randf_range(7.5, 9.0)
	# Body + garage centred on the lot frontage.
	var total = w + gw
	var lot_c = (u0 + u1) * 0.5
	var body_u = lot_c - garage_side * gw * 0.5
	var garage_u = body_u + garage_side * (w * 0.5 + gw * 0.5)
	var sgn = 1.0 if facing == "s" else -1.0     # +v into the lot from the street
	var front_v = v0 if facing == "s" else v1
	var body_v = front_v + sgn * (setback + d * 0.5)
	var garage_v = front_v + sgn * (setback + 0.6 + gd * 0.5)
	if kit == "farm" or kit == "bungalow":
		garage_v = front_v + sgn * (setback + d - gd * 0.5 + 1.0)   # set back beside the house
	var dr_u = garage_u
	var dr_a = [dr_u, front_v - sgn * (walk + 0.05)]
	var dr_b = [dr_u, garage_v - sgn * gd * 0.5]
	return {"lot": lot[0], "block": lot[1], "kit": kit, "seed": int(lot[8]), "enter": str(lot[9]), "u": body_u, "v": body_v,
		"a": facing_angle(facing), "w": w, "d": d, "facing": facing, "sgn": sgn, "front_v": front_v,
		"garage": {"side": garage_side, "w": gw, "d": gd, "kind": gkind, "u": garage_u, "v": garage_v},
		"drive": [dr_a, dr_b], "yard": [u0, u1, v0, v1], "setback": setback, "frontage": frontage, "depth": depth,
		"rng_seed": rng.randi(), "total": total, "walk": walk}


static func houses() -> Array:
	var out = []
	for lot in LOTS:
		out.append(house_plan(lot))
	return out


## Town-frame (u, v) of a point given in a house plan's lot frame.
static func h_uv(h: Dictionary, u: float, v: float) -> Vector2:
	var p = (h.lx as Transform3D) * Vector3(u, 0, -v)
	return Vector2(p.x, -p.z)


## The rectangles every building occupies (town frame): [id, cu, cv, hu, hv, height, rotation].
static func local_footprints() -> Array:
	var out = []
	for h in houses():
		var tall = 9.5 if h.kit == "farm" else (7.5 if h.kit == "cape" else 6.5)
		# Body + 0.6 m round it, + 1.8 m in front for the porch and stoop (front = -v' in the lot frame).
		var c = h_uv(h, h.u, h.v - 0.6)
		out.append(["house_" + h.lot, c.x, c.y, h.w * 0.5 + 0.6, h.d * 0.5 + 1.2, tall, h.la])
		var g = h.garage
		if g.kind != "none":
			var gc = h_uv(h, g.u, g.v)
			out.append(["garage_" + h.lot, gc.x, gc.y, g.w * 0.5 + 0.3, g.d * 0.5 + 0.3, 4.8, h.la])
		var k = 0
		for wg in h.get("wings", []):
			var wc = h_uv(h, (float(wg[0]) + float(wg[1])) * 0.5, (float(wg[2]) + float(wg[3])) * 0.5)
			out.append(["wing%d_%s" % [k, h.lot], wc.x, wc.y, (float(wg[1]) - float(wg[0])) * 0.5 + 0.3, (float(wg[3]) - float(wg[2])) * 0.5 + 0.3, 5.0, h.la])
			k += 1
	for b in BOXES:
		out.append([b.id, float(b.u), float(b.v), float(b.w) * 0.5, float(b.d) * 0.5, float(b.h) + 0.6, float(b.a)])
	var halves = {"school": [19.6, 6.5, 6.0], "gym": [11.7, 15.2, 10.0], "church": [5.8, 13.0, 24.0], "fire": [6.6, 5.6, 10.0],
		"shelter": [5.0, 4.0, 4.5]}
	for k in halves:
		if CIVIC.has(k):
			var c = CIVIC[k]
			var off = Vector2.ZERO
			if k == "church":
				off = Vector2(0, -3.0)      # the nave runs back from the steeple
			var p = Vector2(float(c.u), float(c.v)) + off.rotated(float(c.a))
			out.append([("fire_station" if k == "fire" else ("picnic_shelter" if k == "shelter" else k)), p.x, p.y,
				halves[k][0], halves[k][1], halves[k][2], float(c.a)])
	return out


## Footprints in TerrainQuery.building_footprints() format (world). `base_y`
## = ground height for "top" (Main Street's street level is close enough).
static func footprints(ms: Dictionary) -> Array:
	var out = []
	if ms.is_empty():
		return out
	var by = float(ms.origin.y)
	for f in local_footprints():
		var c = w2(ms, f[1], f[2])
		var top = by + 2.0 + f[5]
		var h = TQ.surface_height(c.x, c.y) if TQ.available() else NAN
		if not is_nan(h):
			top = maxf(top, h + 1.0 + f[5])
		out.append({"id": "town_" + f[0], "xz": c, "half": Vector2(f[3], f[4]), "yaw": float(ms.yaw) + f[6], "top": top})
	return out


## True if a town-frame point is in town (inside a tile with something in it).
static func in_town_local(uv: Vector2, pad := 0.0) -> bool:
	if pad < 0.0:
		# Inside by at least -pad: the union of tiles, not each tile shrunk.
		for o in [Vector2(pad, pad), Vector2(-pad, pad), Vector2(pad, -pad), Vector2(-pad, -pad)]:
			if not in_town_local(uv + o):
				return false
		return true
	# O(1): the tiles are the 80 m grid cells (TILE) with something in them.
	for i in range(floori((uv.x - pad) / TILE), floori((uv.x + pad) / TILE) + 1):
		for k in range(floori((uv.y - pad) / TILE), floori((uv.y + pad) / TILE) + 1):
			if _tile_set.has(Vector2i(i, k)):
				return true
	return false

static var _tile_set := _make_tile_set()


static func _make_tile_set() -> Dictionary:
	var d = {}
	for t in OSM.TILES:
		d[Vector2i(roundi(t[0] / TILE), roundi(t[2] / TILE))] = true
	return d


## The town's bounding rectangle (town frame).
static func bounds() -> Rect2:
	var b = OSM.SITE.bounds
	return Rect2(b[0], b[2], b[1] - b[0], b[3] - b[2])
