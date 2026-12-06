extends RefCounted
## Sutherlin's town plan, as plain deterministic data: the residential
## streets (handed to features/roads, which plans, meshes and collides them
## with the rest of the network), the blocks and their lots, the houses and
## their yards, the civic buildings, the parks, and every footprint other
## features must avoid.
##
## Everything is laid out in Sutherlin Main Street's own frame (the POI site,
## features/poi/sites/main_street.gd): u runs along Main Street (its local
## +x), v runs away from the river (its local -z), the street surface is
## y = 0. Main Street's north row of shops backs onto the town; the river
## bends around Main Street's south side and the town's east side, so the
## town grows north-west of Main Street, between Rochester Road (east), the
## road to Roseburg (south-west) and the rising ground toward the Coast Range.
##
## Static functions only (worker-thread safe). Main Street's site comes from
## its own find_site(), which is deterministic, so the layout is the same
## for the road planner, the town and the tests.

const TQ = preload("res://features/terrain/terrain_query.gd")
const MainStreet = preload("res://features/poi/sites/main_street.gd")

const VERSION := 1

# --- Streets ------------------------------------------------------------------
const STREET_HW := 3.5          # residential asphalt half width (7 m)
const WALK := 1.7               # curb + sidewalk beyond the asphalt edge
const EDGE := STREET_HW + WALK  # street centre to the back of the sidewalk
const MAIN_CURB_V := 7.5        # Main Street's sidewalk back edge (north side)
const CALAPOOYA_U := 15.75      # the side street leaving Main Street (between theater and elevator)

## Street centrelines in (u, v). a / b: what each end joins.
##   {"main": true}          the end meets Main Street's north curb (fixed height)
##   {"join": id}            the end lies on another street's centreline (T / + junction)
##   {"join": id, "net": true} the end is projected onto a network road
##                           (county_west = Rochester Road, south_road = the road to Roseburg)
const STREETS := [
	{"id": "t_calapooya", "name": "Calapooya St", "pts": [[CALAPOOYA_U, MAIN_CURB_V], [CALAPOOYA_U, 238.0]], "a": {"main": true}},
	{"id": "t_state", "name": "State St", "pts": [[-78.0, 171.5], [-78.0, 22.0], [-77.0, 6.0]],
		"b": {"join": "south_road", "net": true}},
	{"id": "t_everett_w", "name": "Everett Ave", "pts": [[-78.0, 48.0], [CALAPOOYA_U, 48.0]],
		"a": {"join": "t_state"}, "b": {"join": "t_calapooya"}},
	{"id": "t_everett_e", "name": "Everett Ave", "pts": [[CALAPOOYA_U, 48.0], [56.0, 48.0]],
		"a": {"join": "t_calapooya"}, "b": {"join": "county_west", "net": true}},
	{"id": "t_oak_w", "name": "Oak Ave", "pts": [[-78.0, 108.0], [CALAPOOYA_U, 108.0]],
		"a": {"join": "t_state"}, "b": {"join": "t_calapooya"}},
	{"id": "t_oak_e", "name": "Oak Ave", "pts": [[CALAPOOYA_U, 108.0], [60.0, 108.0]],
		"a": {"join": "t_calapooya"}, "b": {"join": "county_west", "net": true}},
	{"id": "t_hastings", "name": "Hastings Ave", "pts": [[-78.0, 168.0], [CALAPOOYA_U, 168.0]],
		"a": {"join": "t_state"}, "b": {"join": "t_calapooya"}},
	{"id": "t_umpqua_s", "name": "Umpqua St", "pts": [[-31.0, 48.0], [-31.0, 108.0]],
		"a": {"join": "t_everett_w"}, "b": {"join": "t_oak_w"}},
	{"id": "t_umpqua_n", "name": "Umpqua St", "pts": [[-31.0, 108.0], [-31.0, 168.0]],
		"a": {"join": "t_oak_w"}, "b": {"join": "t_hastings"}},
]

## Intersections that get stop signs (u, v, [approach street ids that stop]).
const STOPS := [
	[CALAPOOYA_U, 48.0, ["t_everett_w", "t_everett_e"]],
	[CALAPOOYA_U, 108.0, ["t_oak_w", "t_oak_e"]],
	[CALAPOOYA_U, 168.0, ["t_hastings"]],
	[-31.0, 48.0, ["t_umpqua_s"]],
	[-31.0, 108.0, ["t_umpqua_s", "t_umpqua_n"]],
	[-31.0, 168.0, ["t_umpqua_n"]],
	[-78.0, 48.0, ["t_everett_w"]],
	[-78.0, 108.0, ["t_oak_w"]],
	[-78.0, 168.0, ["t_hastings"]],
]

# --- Blocks (between the backs of the sidewalks) ---------------------------------
## [id, u0, u1, v0, v1]
const BLOCKS := [
	["A", -72.8, -36.2, 53.2, 102.8],
	["B", -25.8, 10.55, 53.2, 102.8],
	["C", 20.95, 52.0, 53.2, 102.8],
	["D", -72.8, -36.2, 113.2, 162.8],
	["E", -25.8, 10.55, 113.2, 162.8],
	["F", 20.95, 64.0, 113.2, 166.0],      # Sutherlin Elementary
	["G", -72.8, 10.55, 173.2, 199.0],
	["H", 20.95, 92.0, 171.0, 248.0],      # Central Park + Little League field
	["S1", -72.8, -47.6, 12.0, 42.8],      # south of Everett, west of Main Street
	["S2", -30.0, -11.0, 27.6, 42.8],      # fire station (behind Main Street)
	["S3", 33.0, 52.0, 28.0, 42.8],        # behind the grain elevator
]

# --- Houses ----------------------------------------------------------------------
## Kits: "ranch" (single storey, long, low hip/gable roof, attached garage),
## "farm" (older two-storey farmhouse, steep gable, wraparound porch),
## "bungalow" (craftsman bungalow, low gable to the street, deep porch),
## "cape" (a storey and a half, dormers). Lots: [id, block, u0, u1, v0, v1,
## facing ("s" = street at v0, "n" = at v1), kit, seed, enter ("" or an
## interior id)].
const LOTS := [
	["a1", "A", -72.8, -54.5, 53.2, 78.0, "s", "ranch", 3, ""],
	["a2", "A", -54.5, -36.2, 53.2, 78.0, "s", "bungalow", 7, "doggy"],
	["a3", "A", -72.8, -54.5, 78.0, 102.8, "n", "farm", 11, ""],
	["a4", "A", -54.5, -36.2, 78.0, 102.8, "n", "ranch", 14, ""],
	["b1", "B", -25.8, -7.6, 53.2, 78.0, "s", "ranch", 21, "garage"],
	["b2", "B", -7.6, 10.55, 53.2, 78.0, "s", "cape", 23, ""],
	["b3", "B", -25.8, -7.6, 78.0, 102.8, "n", "bungalow", 25, ""],
	["b4", "B", -7.6, 10.55, 78.0, 102.8, "n", "ranch", 28, ""],
	["c1", "C", 20.95, 36.5, 53.2, 78.0, "s", "bungalow", 31, ""],
	["c2", "C", 36.5, 52.0, 53.2, 78.0, "s", "cape", 34, ""],
	["c3", "C", 20.95, 36.5, 78.0, 102.8, "n", "ranch", 37, "window"],
	["c4", "C", 36.5, 52.0, 78.0, 102.8, "n", "bungalow", 39, ""],
	["d1", "D", -72.8, -54.5, 113.2, 138.0, "s", "cape", 41, ""],
	["d2", "D", -54.5, -36.2, 113.2, 138.0, "s", "farm", 43, "farm"],
	["d3", "D", -72.8, -54.5, 138.0, 162.8, "n", "ranch", 45, ""],
	["d4", "D", -54.5, -36.2, 138.0, 162.8, "n", "bungalow", 47, ""],
	["e1", "E", -25.8, -8.6, 113.2, 138.0, "s", "ranch", 51, ""],
	["e2", "E", -25.8, -8.6, 138.0, 162.8, "n", "cape", 53, ""],
	["e3", "E", -8.6, 10.55, 143.0, 162.8, "n", "bungalow", 55, ""],
	["g1", "G", -72.8, -52.0, 173.2, 199.0, "s", "farm", 61, ""],
	["g2", "G", -52.0, -31.2, 173.2, 199.0, "s", "ranch", 63, ""],
	["g3", "G", -31.2, -10.4, 173.2, 199.0, "s", "bungalow", 65, ""],
	["g4", "G", -10.4, 10.55, 173.2, 199.0, "s", "ranch", 67, ""],
	["s1", "S1", -72.8, -60.2, 12.0, 42.8, "n", "bungalow", 71, ""],
	["s2", "S1", -60.2, -47.6, 12.0, 42.8, "n", "cape", 73, ""],
	["s3", "S3", 33.0, 52.0, 28.0, 42.8, "n", "ranch", 77, ""],
]

## Mailbox names (some townsfolk the player knows from the quests live here).
const NAMES := ["MILLER", "OKAFOR", "PELL", "HANSEN", "NGUYEN", "BAKER", "RAMIREZ", "COLE", "JOHNSON",
	"PRATT", "LARSEN", "KIM", "DAVIS", "THOMPSON", "REYES", "WALSH", "OLSEN", "BROOKS", "HAYES",
	"PARKER", "WEBB", "FOSTER", "GRAY", "HUNT", "LANE", "MASON"]

# --- Civic sites (local centre, rotation, size) --------------------------------------
const CHURCH := {"u": 1.0, "v": 131.0, "a": 0.0}        # nave centre; faces Oak Ave (south), steeple at the front
const SCHOOL := {"u": 42.5, "v": 124.0}                  # classroom wing (block F), faces Oak Ave
const GYM := {"u": 51.5, "v": 149.0}
const PLAYGROUND := {"u": 30.0, "v": 149.5}
const SHELTER := {"u": 46.0, "v": 240.0}
const PARK := {"home": [27.5, 177.5]}                    # home plate; foul lines along +u and +v
const FIRE := {"u": -20.5, "v": 35.0}                    # faces Everett Ave (north)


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
			"b": s.get("b", {}).duplicate(), "hw": STREET_HW, "walk": WALK}
		if spec.a.get("main", false):
			spec["y_a"] = float(ms.origin.y)
			var d = w2(ms, s.pts[1][0], s.pts[1][1]) - pts[0]
			spec["dir_a"] = d.normalized()
		out.append(spec)
	return out


## Keep-out rectangles (road_planner "rects" format) for the town blocks: no
## other road is routed through a block (the town's own streets are fixed).
static func keepouts(ms: Dictionary) -> Array:
	var out = []
	if ms.is_empty():
		return out
	for bl in BLOCKS:
		var c = w2(ms, (bl[1] + bl[2]) * 0.5, (bl[3] + bl[4]) * 0.5)
		out.append({"xz": c, "half": Vector2((bl[2] - bl[1]) * 0.5, (bl[4] - bl[3]) * 0.5), "yaw": float(ms.yaw), "id": "town_" + bl[0]})
	return out


# =====================================================================================
# Lots, houses and footprints
# =====================================================================================

static func block(id: String) -> Array:
	for bl in BLOCKS:
		if bl[0] == id:
			return bl
	return []


## House plan on a lot (local town frame): {"lot", "kit", "seed", "enter",
## "u", "v" (house centre), "a" (rotation), "w", "d" (house body, incl.
## porch, excl. garage), "garage": {"side": -1/+1, "w", "d", "kind"},
## "drive": [[u, v], [u, v]] (driveway centreline, street to garage),
## "facing", "yard": [u0, u1, v0, v1]}. Deterministic per seed.
static func house_plan(lot: Array) -> Dictionary:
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
	var dr_a = [dr_u, front_v - sgn * (WALK + 0.05)]
	var dr_b = [dr_u, garage_v - sgn * gd * 0.5]
	return {"lot": lot[0], "block": lot[1], "kit": kit, "seed": int(lot[8]), "enter": str(lot[9]), "u": body_u, "v": body_v,
		"a": facing_angle(facing), "w": w, "d": d, "facing": facing, "sgn": sgn, "front_v": front_v,
		"garage": {"side": garage_side, "w": gw, "d": gd, "kind": gkind, "u": garage_u, "v": garage_v},
		"drive": [dr_a, dr_b], "yard": [u0, u1, v0, v1], "setback": setback, "frontage": frontage, "depth": depth,
		"rng_seed": rng.randi(), "total": total}


static func houses() -> Array:
	var out = []
	for lot in LOTS:
		out.append(house_plan(lot))
	return out


## The local rectangles every building occupies: [id, cu, cv, hu, hv, height].
static func local_footprints() -> Array:
	var out = []
	for h in houses():
		var tall = 9.5 if h.kit == "farm" else (7.5 if h.kit == "cape" else 6.5)
		out.append(["house_" + h.lot, h.u, h.v, h.w * 0.5 + 0.6, h.d * 0.5 + 1.8, tall])
		var g = h.garage
		out.append(["garage_" + h.lot, g.u, g.v, g.w * 0.5 + 0.3, g.d * 0.5 + 0.3, 4.8])
	out.append(["church", CHURCH.u, CHURCH.v - 3.0, 5.8, 13.0, 24.0])
	out.append(["school", SCHOOL.u, 124.0, 19.6, 6.5, 6.0])
	out.append(["gym", GYM.u, GYM.v, 11.7, 15.2, 10.0])
	out.append(["fire_station", FIRE.u, FIRE.v, 6.6, 5.6, 10.0])
	out.append(["picnic_shelter", SHELTER.u, SHELTER.v, 5.0, 4.0, 4.5])
	return out


## Footprints in TerrainQuery.building_footprints() format (world). `base_y`
## = ground height for "top" (Main Street's street level is close enough).
static func footprints(ms: Dictionary) -> Array:
	var out = []
	if ms.is_empty():
		return out
	var by = float(ms.origin.y)
	for f in local_footprints():
		out.append({"id": "town_" + f[0], "xz": w2(ms, f[1], f[2]), "half": Vector2(f[3], f[4]), "yaw": float(ms.yaw),
			"top": by + 2.0 + f[5]})
	return out


## Every point the town covers (block rectangles), for "is this in town?".
static func in_town_local(uv: Vector2, pad := 0.0) -> bool:
	if uv.x < -84.0 - pad or uv.x > 95.0 + pad or uv.y < 0.0 - pad or uv.y > 250.0 + pad:
		return false
	return true
