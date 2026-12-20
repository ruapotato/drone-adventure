extends RefCounted
## Valley Completion: WHAT counts and WHERE it counts. No nodes, no state:
## every function is a static function of the save (drone.inventory), so the
## numbers always match the save flags the other features already keep.
##
## An item is {"area", "kind", "id", "done"}. Areas are AREAS below (the hive
## is one area per layer). Kinds are only used to group the page.
##
## Sources (save key -> what is counted):
##   relays_restored            campaign.gd TOWERS
##   campaign_step, region_objectives   objectives
##   missions_race              race courses: a finish, and the gold medal
##   quests.chains[id].done     side stories (not the repeatable odd job)
##   poi.discovered / .trials   points of interest and their time trials
##   discovered, caches_opened, drone_parts   exploration landmarks
##   indoor_secrets             the golden whoops in the house / barn / silo
##   town.gaps / .secrets / .trial      Sutherlin (totals: see TOWN_DEFAULTS)
##   regions.landmarks / relics / nodes / wardens / runs
##   hoop_trails                procedural trails: HOOP_TARGETS finishes per area
##   hive_finds, hive_rescued, hive_nodes_destroyed, hive_runs, hive_heart_defeated
##   candy_city.eggs / jobs / races
##   wildlife.species / done    field guide entries, interactions and secrets
##   achievements.unlocked      per-save achievements (townlife one-offs are
##                              the MET_* ones) by category
##   story.post                 post-game challenges

const HiveLayout = preload("res://features/hive/hive_layout.gd")
const QuestData = preload("res://features/quests/quest_data.gd")
const CourseData = preload("res://features/missions/course_data.gd")
const RegionData = preload("res://features/regions/region_data.gd")
const CandyData = preload("res://features/candy_city/candy_data.gd")
const TownFinds = preload("res://features/town/town_finds.gd")
const WildsData = preload("res://features/wilds/wilds_data.gd")
const AchData = preload("res://features/achievements/achievements_data.gd")
const StoryData = preload("res://features/story/story_data.gd")
const HoopRules = preload("res://features/hoops/hoop_rules.gd")
const DogfightData = preload("res://features/dogfight/arena_data.gd")

## id, name, one-time reward for 100 %.
const AREAS := [
	{"id": "meadow", "name": "Meadow & Farm", "reward": 300},
	{"id": "town", "name": "Sutherlin", "reward": 300},
	{"id": "river", "name": "River & Covered Bridge", "reward": 300},
	{"id": "wilds", "name": "Coast Range & Canyon", "reward": 400},
	{"id": "hive_1", "name": "Hive: Entrance Warren", "reward": 200},
	{"id": "hive_2", "name": "Hive: Hive City", "reward": 200},
	{"id": "hive_3", "name": "Hive: Breeding Halls & Prisons", "reward": 200},
	{"id": "hive_4", "name": "Hive: Queen's Throne", "reward": 200},
	{"id": "candy", "name": "Candy City", "reward": 300},
	{"id": "valley", "name": "Whole Valley", "reward": 500},
]

const KIND_NAMES := {
	"relay": "Relays", "objective": "Objectives", "race": "Race medals", "quest": "Side stories",
	"poi": "Points of interest", "trial": "Time trials", "landmark": "Landmarks", "cache": "Caches",
	"part": "Lost drone parts", "secret": "Secrets", "gap": "Gaps", "hoops": "Hoop trails",
	"relic": "Relics", "nest": "Alien nests", "find": "Curiosities", "showdown": "Showdowns", "oddity_wild": "Back-country oddities", "oddity": "One-of-a-kind rooms", "rescue": "Rescues",
	"node": "Hive nodes", "run": "Tunnel runs", "boss": "The Queen", "egg": "Easter eggs",
	"job": "Glonk jobs", "rival": "Rivals", "species": "Field guide", "wild": "Wildlife moments",
	"townlife": "Townsfolk met", "achievement": "Achievements", "post": "Post-game",
	"dogfight": "Dogfight ladder",
}

const RELAY_AREA := {"meadow_ridge": "meadow", "east_point": "meadow", "cloud_mast": "meadow",
	"north_fields": "river", "west_hollow": "river", "sky_city": "candy", "sutherlin_tower": "town"}   # others: wilds
const POI_AREA := {"covered_bridge": "river", "trestle": "river", "lumber_mill": "river",
	"main_street": "town", "vineyard": "meadow", "lookout": "wilds"}
const POI_TRIALS := ["covered_bridge", "lumber_mill", "vineyard", "lookout"]
## landmark id -> [area, is a landmark (discoverable), cache id, lost part id]
const SPOTS := {
	"crashed_ship": ["meadow", true, "crashed_ship_dome", "alien_capacitor"],
	"sky_shrine": ["meadow", true, "sky_shrine_altar", "ceramic_bearings"],
	"radio_tower": ["river", true, "radio_tower_platform", "rail_coil"],
	"cave_mouth": ["river", true, "cave_mouth_deep", "graphene_cell"],
	"elder_tree": ["wilds", true, "elder_tree_crown", "solar_film"],
	"lighthouse": ["wilds", true, "lighthouse_gallery", "focusing_lens"],
	"stash_under_spawn": ["hive_1", false, "stash_under_spawn", ""],
	"city_roof_cache": ["candy", false, "city_roof_cache", ""],
}
const INDOOR := ["house", "barn", "silo"]
## Sutherlin's totals come from the built town (group "town" get_status());
## completion.gd caches them in the save. Until then: what town.gd documents.
const TOWN_DEFAULTS := {"gaps": 14, "secrets": 4}
## Procedural hoop trails are endless: an area asks for this many finished.
const HOOP_TARGETS := {"meadow": 4, "river": 2, "wilds": 3}
const TOWN_CENTRE := Vector2(31, 520)
const TOWN_RADIUS := 420.0
const WILDS_DIST := 900.0
const SPECIES_AREA := {"cattle": "meadow", "barn_cat": "meadow", "brush_rabbit": "meadow", "blackbird": "meadow",
	"wild_turkey": "meadow", "bald_eagle": "river", "osprey": "river", "salmon": "river", "mallard": "river",
	"roosevelt_elk": "wilds", "black_tailed_deer": "wilds", "black_bear": "wilds"}
const WILD_AREA := {"turkey_flight": "meadow", "flock_lead": "meadow", "eagle_wing": "river", "osprey_wing": "river",
	"osprey_catch": "river", "salmon_run": "river", "duck_family": "river", "elk_photo": "wilds",
	"elk_bugle": "wilds", "bear_respect": "wilds",
	# secrets
	"turkey_friend": "meadow", "duchess_lick": "meadow", "roof_cat": "town", "bear_fishing": "river", "white_stag": "wilds"}
const WILD_IDS := ["eagle_wing", "osprey_wing", "osprey_catch", "salmon_run", "elk_photo", "elk_bugle",
	"turkey_flight", "bear_respect", "flock_lead", "duck_family",
	"turkey_friend", "bear_fishing", "roof_cat", "white_stag", "duchess_lick"]
const SPECIES_IDS := ["bald_eagle", "osprey", "salmon", "roosevelt_elk", "black_tailed_deer", "wild_turkey",
	"black_bear", "brush_rabbit", "blackbird", "barn_cat", "mallard", "cattle"]
const TOWNLIFE := ["MET_SALUTE_KID", "MET_SLEEPWALKER", "MET_HAT_MAN"]
const ACH_CAT_AREA := {"candy": "candy", "town": "town"}   # other categories: valley
const ACH_AREA := {"COVERED_BRIDGE": "river", "HOUSE_FLYTHROUGH": "town", "RESCUE_1": "hive_3", "RESCUE_ALL": "hive_3",
	"HIVE_FINDS_ALL": "hive_2", "SIGNAL_LOCK_1": "hive_2", "SIGNAL_LOCKS_ALL": "hive_4", "QUEEN_DOWN": "hive_4",
	"TURKEY_MOB": "meadow", "DUCHESS_LICK": "meadow", "TURKEY_FRIEND": "meadow", "BEAR_SWAT": "wilds", "WHITE_STAG": "wilds"}
const RELAYS := ["meadow_ridge", "north_fields", "west_hollow", "east_point", "sutherlin_tower", "cloud_mast", "sky_city",
	"little_river", "canyon_mouth", "rimrock", "narrows", "calapooya", "elkhead", "coast_fork", "windy_summit"]
const OBJECTIVES := 6     # campaign.gd OBJECTIVES
const REGION_OBJECTIVES := ["canyon_relays", "canyon_run", "canyon_nest", "coast_relays", "coast_run", "coast_nest"]


static func area_name(id: String) -> String:
	for a in AREAS:
		if a.id == id:
			return a.name
	return id


static func area_reward(id: String) -> int:
	for a in AREAS:
		if a.id == id:
			return int(a.reward)
	return 0


## Surface area of a world x/z (no terrain needed). The river band is only
## known to the caller (completion.gd asks the terrain), so here: town,
## wilds, or the meadow.
static func surface_area(x: float, z: float) -> String:
	if Vector2(x, z).distance_to(TOWN_CENTRE) < TOWN_RADIUS:
		return "town"
	if Vector2(x, z).length() > WILDS_DIST:
		return "wilds"
	return "meadow"


static func _arr(v) -> Array:
	return v if v is Array else []


static func _dict(v) -> Dictionary:
	return v if v is Dictionary else {}


static func _item(area: String, kind: String, id: String, done: bool) -> Dictionary:
	return {"area": area, "kind": kind, "id": id, "done": done}


static func _hive_area(chamber: String) -> String:
	return "hive_%d" % (int(HiveLayout.CHAMBERS[chamber].tier) + 1)


## Every countable thing in the save. `totals`: {"gaps": n, "secrets": n}
## for Sutherlin (see TOWN_DEFAULTS).
static func items(inv: Dictionary, totals: Dictionary = {}) -> Array:
	var out: Array = []
	# --- Campaign: relays and objectives.
	var relays = _arr(inv.get("relays_restored"))
	for id in RELAYS:
		out.append(_item(str(RELAY_AREA.get(id, "wilds")), "relay", id, id in relays))
	var step = int(float(inv.get("campaign_step", 0)))
	for i in OBJECTIVES:
		out.append(_item("valley", "objective", "objective_%d" % i, step > i or bool(inv.get("campaign_boss_defeated", false))))
	var rdone = _arr(inv.get("region_objectives"))
	for id in REGION_OBJECTIVES:
		out.append(_item("wilds", "objective", id, id in rdone))
	# --- Missions: race courses (a finish = bronze, and the gold medal).
	var races = _dict(inv.get("missions_race"))
	for c in CourseData.COURSES:
		var r = _dict(races.get(c.id))
		out.append(_item("meadow", "race", str(c.id), r.get("best") != null))
		out.append(_item("meadow", "race", str(c.id) + "/gold", int(float(r.get("medal", 0))) >= 3))
	# --- Side stories.
	var chains = _dict(_dict(inv.get("quests")).get("chains"))
	# A catch-up chapter ("covers": Marv's after the Queen) is not an item of
	# its own: only one of it and the chapters it stands in for can be
	# played, and finishing it counts those as done.
	var covered = []
	for ch in QuestData.CHAINS:
		if ch.has("covers") and bool(_dict(chains.get(ch.id)).get("done", false)):
			covered.append_array(ch.covers)
	for ch in QuestData.CHAINS:
		if ch.has("repeat") or ch.has("covers"):
			continue
		out.append(_item("meadow", "quest", str(ch.id), bool(_dict(chains.get(ch.id)).get("done", false)) or ch.id in covered))
	# --- Points of interest.
	var poi = _dict(inv.get("poi"))
	var pdisc = _arr(poi.get("discovered"))
	var ptrials = _dict(poi.get("trials"))
	for id in POI_AREA:
		out.append(_item(POI_AREA[id], "poi", id, id in pdisc))
	for id in POI_TRIALS:
		out.append(_item(POI_AREA[id], "trial", id, ptrials.has(id)))
	# --- Exploration.
	var disc = _arr(inv.get("discovered"))
	var caches = _arr(inv.get("caches_opened"))
	var parts = _arr(inv.get("drone_parts"))
	for id in SPOTS:
		var s: Array = SPOTS[id]
		if s[1]:
			out.append(_item(s[0], "landmark", id, id in disc))
		out.append(_item(s[0], "cache", s[2], s[2] in caches))
		if s[3] != "":
			out.append(_item(s[0], "part", s[3], s[3] in parts))
	var isec = _arr(inv.get("indoor_secrets"))
	for id in INDOOR:
		out.append(_item("meadow", "secret", id + "/secret", (id + "/secret") in isec))
	# --- Sutherlin.
	var town = _dict(inv.get("town"))
	var gaps_total = int(totals.get("gaps", TOWN_DEFAULTS.gaps))
	var gaps_done = mini(_dict(town.get("gaps")).size(), gaps_total)
	for i in gaps_total:
		out.append(_item("town", "gap", "town_gap_%d" % i, i < gaps_done))
	var sec_total = int(totals.get("secrets", TOWN_DEFAULTS.secrets))
	var sec_done = mini(_arr(town.get("secrets")).size(), sec_total)
	for i in sec_total:
		out.append(_item("town", "secret", "town_secret_%d" % i, i < sec_done))
	out.append(_item("town", "trial", "sutherlin_loop", _dict(town.get("trial")).has("time")))
	# One-of-a-kind things inside Sutherlin's houses and shops (the 468 small
	# stashes are loot, not completion).
	var one_done = _arr(_dict(inv.get("town_finds")).get("one"))
	for o in TownFinds.ONEOFFS:
		out.append(_item("town", "oddity", "town_one_" + str(o.id), str(o.id) in one_done))
	# --- Regions.
	var reg = _dict(inv.get("regions"))
	var rl = _arr(reg.get("landmarks"))
	for l in RegionData.LANDMARKS:
		out.append(_item("wilds", "landmark", str(l.id), l.id in rl))
	var rr = _arr(reg.get("relics"))
	for rid in RegionData.RELICS:
		for i in RegionData.RELICS[rid].list.size():
			var id = "%s_relic_%d" % [rid, i]
			out.append(_item("wilds", "relic", id, id in rr))
	var rn = _arr(reg.get("nodes"))
	var rw = _arr(reg.get("wardens"))
	for oid in RegionData.OUTPOSTS:
		for i in RegionData.OUTPOSTS[oid].nodes.size():
			var id = "%s_%d" % [oid, i]
			out.append(_item("wilds", "nest", id, id in rn))
		out.append(_item("wilds", "nest", oid, oid in rw))
	var rruns = _dict(reg.get("runs"))
	for id in RegionData.RUNS:
		out.append(_item("wilds", "trial", id, rruns.has(id)))
	# --- Hoop trails (procedural): a target number of finishes per area.
	var per := {}
	var trails = _dict(inv.get("hoop_trails"))
	for tid in trails:
		var t = _dict(trails[tid])
		if t.get("best") == null:
			continue
		var bits = str(tid).split("_")
		if bits.size() != 2 or not bits[0].is_valid_int() or not bits[1].is_valid_int():
			continue
		var a = surface_area((int(bits[0]) + 0.5) * HoopRules.CELL, (int(bits[1]) + 0.5) * HoopRules.CELL)
		if a == "town":
			a = "meadow"
		per[a] = int(per.get(a, 0)) + 1
	# Overflow from the meadow counts by the river: the same valley floor.
	var spill = maxi(int(per.get("meadow", 0)) - int(HOOP_TARGETS.meadow), 0)
	per["river"] = int(per.get("river", 0)) + spill
	for a in HOOP_TARGETS:
		for i in int(HOOP_TARGETS[a]):
			out.append(_item(a, "hoops", "hoop_trail_%d" % (i + 1), i < int(per.get(a, 0))))
	# --- The hive, per layer.
	var hf = _arr(inv.get("hive_finds"))
	for id in HiveLayout.FINDS:
		out.append(_item(_hive_area(HiveLayout.FINDS[id].chamber), "find", id, id in hf))
	var hr = _arr(inv.get("hive_rescued"))
	for id in HiveLayout.CAPTIVES:
		out.append(_item(_hive_area(HiveLayout.CAPTIVES[id].chamber), "rescue", id, id in hr))
	var hn = _arr(inv.get("hive_nodes_destroyed"))
	for id in HiveLayout.NODES:
		out.append(_item(_hive_area(HiveLayout.NODES[id].chamber), "node", id, id in hn))
	var hruns = _dict(inv.get("hive_runs"))
	for id in HiveLayout.RUNS:
		var pts: Array = HiveLayout.TUNNELS[HiveLayout.RUNS[id].tunnel].pts
		var mid: Vector3 = pts[pts.size() / 2]
		var layer = clampi(HiveLayout.layer_of(mid), 1, 4)
		out.append(_item("hive_%d" % layer, "run", id, _dict(hruns.get(id)).get("best") != null))
	out.append(_item("hive_4", "boss", "hive_heart", bool(inv.get("hive_heart_defeated", false))))
	# --- Back-country oddities (features/wilds).
	var wild_found = _arr(_dict(inv.get("wilds")).get("found"))
	var site_region := {}
	for st in WildsData.SITES:
		site_region[str(st.id)] = str(st.get("r", "coast"))
	for f in WildsData.FINDS:
		var wreg = str(f.get("r", site_region.get(str(f.get("site", "")), "coast")))
		out.append(_item("meadow" if wreg == "valley" else "wilds", "oddity_wild", "wild_" + str(f.id), str(f.id) in wild_found))
	# --- Story showdowns (features/bosses).
	var rival = _dict(inv.get("boss_rival"))
	for b in [["meadow", "rival_race", _dict(rival.get("race"))], ["town", "chopper", _dict(inv.get("boss_chopper"))],
			["candy", "rival_duel", _dict(rival.get("duel"))], ["candy", "confection", _dict(inv.get("boss_confection"))],
			["wilds", "bigfoot", _dict(inv.get("boss_bigfoot"))], ["meadow", "rival_final", _dict(rival.get("final"))]]:
		out.append(_item(b[0], "showdown", "boss_" + b[1], bool(b[2].get("beaten", false))))
	# --- Friday Night Dogfights (features/dogfight): the ladder matches.
	var dog = _dict(_dict(inv.get("dogfight")).get("levels"))
	for l in DogfightData.LEVELS:
		out.append(_item("town", "dogfight", "dogfight_" + str(l.id), int(float(_dict(dog.get(l.id)).get("wins", 0))) > 0))
	# --- The Candy City.
	var candy = _dict(inv.get("candy_city"))
	var eggs = _dict(candy.get("eggs"))
	for id in CandyData.EGGS:
		out.append(_item("candy", "egg", id, eggs.has(id)))
	var jobs = _dict(candy.get("jobs"))
	for id in CandyData.JOBS:
		out.append(_item("candy", "job", id, jobs.has(id)))
	var craces = _dict(candy.get("races"))
	for r in CandyData.RIVALS:
		out.append(_item("candy", "rival", str(r.id), float(craces.get(r.id, 0.0)) > 0.0))
	# --- Wildlife field guide.
	var wild = _dict(inv.get("wildlife"))
	var sp = _dict(wild.get("species"))
	for id in SPECIES_IDS:
		out.append(_item(SPECIES_AREA[id], "species", id, sp.has(id)))
	var wd = _dict(wild.get("done"))
	for id in WILD_IDS:
		out.append(_item(WILD_AREA[id], "wild", id, int(float(wd.get(id, 0))) > 0))
	# --- Achievements (this save's), townlife one-offs, post-game.
	var un = _dict(_dict(inv.get("achievements")).get("unlocked"))
	for a in AchData.LIST:
		var id = str(a.id)
		if id in TOWNLIFE:
			out.append(_item("town", "townlife", id, un.has(id)))
		else:
			out.append(_item(str(ACH_AREA.get(id, ACH_CAT_AREA.get(a.cat, "valley"))), "achievement", id, un.has(id)))
	var post = _arr(_dict(inv.get("story")).get("post"))
	for p in StoryData.POST:
		out.append(_item("valley", "post", str(p.id), p.id in post))
	return out


## {"areas": {id: {"done", "total", "pct", "kinds": {kind: [done, total]}}},
##  "done", "total", "pct"}
static func summarize(inv: Dictionary, totals: Dictionary = {}) -> Dictionary:
	var areas := {}
	for a in AREAS:
		areas[a.id] = {"done": 0, "total": 0, "pct": 0, "kinds": {}}
	var done = 0
	var all = items(inv, totals)
	for it in all:
		var a: Dictionary = areas[it.area]
		a.total += 1
		if not a.kinds.has(it.kind):
			a.kinds[it.kind] = [0, 0]
		a.kinds[it.kind][1] += 1
		if it.done:
			a.done += 1
			a.kinds[it.kind][0] += 1
			done += 1
	for id in areas:
		areas[id].pct = pct(areas[id].done, areas[id].total)
	return {"areas": areas, "done": done, "total": all.size(), "pct": pct(done, all.size())}


## Whole per cent, and 100 only when everything is done.
static func pct(done: int, total: int) -> int:
	if total <= 0:
		return 0
	if done >= total:
		return 100
	return mini(int(floor(100.0 * done / total)), 99)
