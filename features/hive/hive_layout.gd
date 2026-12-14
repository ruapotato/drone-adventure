extends RefCounted
## The authored shape of the alien hive. Everything below the crust comes from
## this table: the terrain generator (hive_terrain_builder.gd) carves these
## chambers, tunnels and shafts into solid rock, and the runtime (hive.gd)
## uses the same numbers to place hive nodes, lights, fungus, hoop gates and
## rewards - no terrain sampling needed to know where the caves are.
##
## Coordinates are absolute world metres. The crust is solid from y = -60
## down; the hive lives below y = -100 (HIVE_TOP). Only the entrance shafts
## cross the crust.

const HIVE_TOP := -100.0     # nothing but shafts above this
const CRUST_TOP := -60.0     # solid below this (surface piece above)

## The hive is a layered ALIEN CITY:
##   L1  Entrance Warren   y > -150   outposts, vaults, loops and side caves
##                                    behind the three entrances
##   L2  Hive City         -150..-212 the big glowing city cavern plus its
##                                    districts (market, spires, gardens, museum)
##   L3  Halls & Prisons   -212..-268 breeding halls, holding cells, cow pens
##   L4  Queen's Throne    below -268 the boss
## Each step down passes a signal lock (GATES): an alien membrane that only
## parts for a strong enough video link (better VTX / antenna, or relay
## beacons dropped next to it). See LAYERS.

## Chambers: ellipsoids (radii rx, ry, rz) with a flat floor at floor_y so
## pilots can land and recharge. tier: 0 warren, 1 city, 2 halls/prisons,
## 3 throne (tier + 1 = layer).
const CHAMBERS := {
	# --- L1: Entrance Warren ---------------------------------------------------------
	"mouth":         {"name": "Mouth Hall",         "c": Vector3(-500, -122, 250), "r": Vector3(16, 10, 16), "floor": -129.0, "tier": 0},
	"sinkhole":      {"name": "Sinkhole Hall",      "c": Vector3(75, -122, 20),    "r": Vector3(13, 9, 13),  "floor": -128.0, "tier": 0},
	"rift":          {"name": "West Rift Hall",     "c": Vector3(-300, -121, -80), "r": Vector3(12, 8, 12),  "floor": -127.0, "tier": 0},
	"stash":         {"name": "Forgotten Cell",     "c": Vector3(-7.5, -124, 43),  "r": Vector3(8, 6, 8),    "floor": -128.0, "tier": 0},
	"breakroom":     {"name": "Alien Break Room",   "c": Vector3(-45, -128, 8),    "r": Vector3(7, 5, 7),    "floor": -131.0, "tier": 0},
	"east_outpost":  {"name": "Scout Outpost",      "c": Vector3(25, -138, 105),   "r": Vector3(13, 7, 12),  "floor": -142.0, "tier": 0},
	"crossroads":    {"name": "Warren Crossroads",  "c": Vector3(-110, -142, 50),  "r": Vector3(16, 8, 15),  "floor": -147.0, "tier": 0},
	"west_outpost":  {"name": "Rift Outpost",       "c": Vector3(-235, -138, -15), "r": Vector3(13, 7, 12),  "floor": -142.0, "tier": 0},
	"campsite":      {"name": "Old Campsite",       "c": Vector3(-185, -119, -60), "r": Vector3(7, 5, 7),    "floor": -122.0, "tier": 0},
	"mouth_outpost": {"name": "Fungus Outpost",     "c": Vector3(-425, -140, 175), "r": Vector3(13, 7, 12),  "floor": -144.0, "tier": 0},
	"vault":         {"name": "Crystal Vault",      "c": Vector3(-345, -142, 85),  "r": Vector3(10, 6, 10),  "floor": -145.0, "tier": 0},
	# --- L2: Hive City ------------------------------------------------------------------
	"city":          {"name": "Hive City",          "c": Vector3(-170, -183, 130), "r": Vector3(62, 28, 56), "floor": -200.0, "tier": 1},
	"market":        {"name": "Glowstreet Market",  "c": Vector3(-55, -191, 150),  "r": Vector3(26, 14, 21), "floor": -199.0, "tier": 1},
	"spires":        {"name": "Spire District",     "c": Vector3(-290, -191, 140), "r": Vector3(26, 18, 22), "floor": -200.0, "tier": 1},
	"museum":        {"name": "Museum of Earth",    "c": Vector3(-170, -194, 45),  "r": Vector3(18, 9, 15),  "floor": -199.0, "tier": 1},
	"garden":        {"name": "Spore Gardens",      "c": Vector3(-65, -191, 75),   "r": Vector3(20, 12, 17), "floor": -197.0, "tier": 1},
	"balcony":       {"name": "Royal Balcony",      "c": Vector3(-175, -168, 74),  "r": Vector3(5, 4, 5),    "floor": -171.0, "tier": 1},
	# --- L3: Breeding Halls & Prisons ------------------------------------------------
	"halls":         {"name": "Breeding Halls",     "c": Vector3(-100, -243, 210), "r": Vector3(26, 13, 20), "floor": -249.0, "tier": 2},
	"prison":        {"name": "Holding Cells",      "c": Vector3(-290, -242, 200), "r": Vector3(24, 12, 18), "floor": -248.0, "tier": 2},
	"pens":          {"name": "Cow Pens",           "c": Vector3(-345, -240, 105), "r": Vector3(16, 9, 14),  "floor": -245.0, "tier": 2},
	"antechamber":   {"name": "Royal Antechamber",  "c": Vector3(-200, -261, 235), "r": Vector3(16, 9, 13),  "floor": -266.0, "tier": 2},
	# --- L4: the Queen ------------------------------------------------------------------
	"heart":         {"name": "Queen's Throne Room", "c": Vector3(-200, -296, 165), "r": Vector3(34, 22, 34), "floor": -310.0, "tier": 3},
}

## Tunnels: polylines (capsule per segment) of radius r between chambers.
## Every one leads somewhere: a loop, a shortcut, a side cave or a payoff.
const TUNNELS := {
	# L1 east: Sinkhole -> Forgotten Cell -> Break Room -> Crossroads, and
	# Sinkhole -> Scout Outpost -> Crossroads (a loop).
	"t_stash":  {"from": "sinkhole", "to": "stash", "r": 2.0, "pts": [
		Vector3(66, -125, 24), Vector3(35, -127, 36), Vector3(-2, -126, 42)]},
	"t_break":  {"from": "stash", "to": "breakroom", "r": 1.8, "pts": [
		Vector3(-12, -126, 38), Vector3(-30, -128, 22), Vector3(-42, -129, 12)]},
	"t_breakx": {"from": "breakroom", "to": "crossroads", "r": 2.0, "pts": [
		Vector3(-48, -129, 10), Vector3(-75, -134, 28), Vector3(-100, -142, 44)]},
	"t_east":   {"from": "sinkhole", "to": "east_outpost", "r": 2.2, "pts": [
		Vector3(72, -125, 28), Vector3(55, -132, 65), Vector3(32, -138, 98)]},
	"t_eastx":  {"from": "east_outpost", "to": "crossroads", "r": 2.2, "pts": [
		Vector3(17, -139, 103), Vector3(-30, -141, 85), Vector3(-70, -142, 65), Vector3(-98, -143, 55)]},
	# L1 west: Rift -> Rift Outpost -> Crossroads; a squeeze vent to the campsite.
	"t_rift":   {"from": "rift", "to": "west_outpost", "r": 2.2, "pts": [
		Vector3(-298, -124, -72), Vector3(-285, -131, -50), Vector3(-262, -128, -48), Vector3(-250, -134, -32), Vector3(-240, -138, -22)]},
	"t_westx":  {"from": "west_outpost", "to": "crossroads", "r": 2.2, "pts": [
		Vector3(-228, -139, -10), Vector3(-185, -142, 10), Vector3(-150, -143, 30), Vector3(-122, -143, 44)]},
	"t_camp":   {"from": "west_outpost", "to": "campsite", "r": 1.2, "squeeze": true, "pts": [
		Vector3(-231, -137, -21), Vector3(-215, -129, -40), Vector3(-200, -123, -52), Vector3(-190, -120, -58)]},
	# L1 north-west: Mouth -> Fungus Outpost -> Crystal Vault -> Rift Outpost.
	"t_mouth":  {"from": "mouth", "to": "mouth_outpost", "r": 2.4, "pts": [
		Vector3(-488, -127, 245), Vector3(-470, -133, 225), Vector3(-448, -137, 205), Vector3(-432, -140, 183)]},
	"t_vault":  {"from": "mouth_outpost", "to": "vault", "r": 2.2, "pts": [
		Vector3(-422, -141, 168), Vector3(-395, -143, 130), Vector3(-360, -143, 100), Vector3(-350, -142, 92)]},
	"t_vaultw": {"from": "vault", "to": "west_outpost", "r": 2.2, "pts": [
		Vector3(-342, -142, 80), Vector3(-310, -142, 40), Vector3(-270, -140, 10), Vector3(-240, -139, -10)]},
	# L1 -> L2 (signal locks gate_e2 / gate_w2).
	"t_down_e": {"from": "crossroads", "to": "market", "r": 2.4, "pts": [
		Vector3(-104, -144, 58), Vector3(-85, -155, 90), Vector3(-70, -170, 115), Vector3(-60, -185, 135)]},
	"t_down_w": {"from": "vault", "to": "spires", "r": 2.4, "pts": [
		Vector3(-342, -143, 90), Vector3(-325, -155, 110), Vector3(-310, -170, 125), Vector3(-298, -185, 135)]},
	# L2: the city and its districts (a ring: city - market - gardens - museum - city).
	"t_glow":   {"from": "city", "to": "market", "r": 3.5, "street": true, "pts": [
		Vector3(-128, -197, 135), Vector3(-100, -196, 142), Vector3(-72, -195, 148)]},
	"t_spire":  {"from": "city", "to": "spires", "r": 3.5, "street": true, "pts": [
		Vector3(-212, -197, 135), Vector3(-240, -196, 138), Vector3(-272, -195, 140)]},
	"t_museum": {"from": "city", "to": "museum", "r": 3.0, "street": true, "pts": [
		Vector3(-170, -197, 95), Vector3(-170, -196, 70), Vector3(-170, -196, 55)]},
	"t_garden": {"from": "museum", "to": "garden", "r": 2.4, "pts": [
		Vector3(-160, -195, 47), Vector3(-120, -194, 58), Vector3(-78, -193, 72)]},
	"t_garden2": {"from": "garden", "to": "market", "r": 2.4, "pts": [
		Vector3(-62, -193, 86), Vector3(-57, -194, 115), Vector3(-55, -195, 137)]},
	"t_cork":   {"from": "spires", "to": "museum", "r": 1.7, "pts": [
		Vector3(-284, -194, 126), Vector3(-268, -188, 100), Vector3(-250, -197, 85), Vector3(-240, -186, 65),
		Vector3(-225, -195, 50), Vector3(-210, -190, 45), Vector3(-182, -195, 45)]},
	# The secret maintenance vent: Museum ceiling -> the Royal Balcony high on the city wall.
	"t_vent":   {"from": "museum", "to": "balcony", "r": 1.2, "squeeze": true, "pts": [
		Vector3(-172, -187, 50), Vector3(-176, -180, 60), Vector3(-175, -169, 72)]},
	# L2 -> L3 (signal locks gate_e3 / gate_w3).
	"t_halls":  {"from": "market", "to": "halls", "r": 2.4, "pts": [
		Vector3(-62, -197, 162), Vector3(-75, -212, 180), Vector3(-88, -228, 198), Vector3(-98, -240, 207)]},
	"t_prison": {"from": "spires", "to": "prison", "r": 2.4, "pts": [
		Vector3(-292, -197, 155), Vector3(-292, -212, 172), Vector3(-291, -228, 188), Vector3(-290, -238, 198)]},
	# L3: Halls - Antechamber - Prison, and the Cow Pens off the prison.
	"t_pens":   {"from": "prison", "to": "pens", "r": 2.2, "pts": [
		Vector3(-297, -243, 190), Vector3(-318, -243, 155), Vector3(-335, -242, 125), Vector3(-342, -241, 115)]},
	"t_hallsw": {"from": "halls", "to": "antechamber", "r": 2.4, "pts": [
		Vector3(-122, -244, 215), Vector3(-150, -250, 225), Vector3(-190, -258, 233)]},
	"t_prisone": {"from": "prison", "to": "antechamber", "r": 2.4, "pts": [
		Vector3(-272, -243, 204), Vector3(-240, -251, 216), Vector3(-209, -260, 230)]},
	# L3 -> L4 (signal lock gate_4).
	"t_throne": {"from": "antechamber", "to": "heart", "r": 2.8, "pts": [
		Vector3(-200, -262, 227), Vector3(-200, -272, 212), Vector3(-200, -283, 200), Vector3(-200, -292, 192)]},
}

## Entrance shafts made by the generator: vertical tubes from high above the
## surface down into an entrance hall. The Sinkhole sits on the valley floor
## 90 m east of spawn (easy to find); the West Rift is in a creek-draw bottom
## on the western hill flank (the Umpqua surface's "entrance" mask). (The Glowing Cave Mouth landmark at
## (-500, 250) carves its own shaft into the Mouth Hall, see exploration.)
const SHAFTS := {
	"sinkhole": {"name": "The Sinkhole", "x": 75.0, "z": 20.0, "bottom": -115.0, "r": 3.0, "hall": "sinkhole"},
	"rift":     {"name": "West Rift",    "x": -300.0, "z": -80.0, "bottom": -114.0, "r": 3.0, "hall": "rift"},
}
## The cave mouth landmark's shaft (exploration.tscn) - listed so the runtime
## can light it and the HUD can point at it.
const CAVE_MOUTH := {"name": "Glowing Cave Mouth", "x": -500.0, "z": 250.0, "hall": "mouth"}

## Hive nodes: glowing organs set into a chamber wall. dir points from the
## chamber centre towards the wall (the node is pushed out until it meets
## rock). Each node owns the chambers listed in "region": destroying it stops
## minis spawning there for good. (Ids kept from the old hive for saves.)
const NODES := {
	"node_mouth":    {"chamber": "mouth_outpost", "dir": Vector3(-1.0, 0.2, 0.3),  "region": ["mouth", "mouth_outpost", "vault", "rift", "west_outpost"]},
	"node_vein":     {"chamber": "crossroads",    "dir": Vector3(0.2, 0.25, -1.0), "region": ["crossroads", "sinkhole", "stash", "breakroom", "east_outpost", "campsite"]},
	"node_garden":   {"chamber": "garden",        "dir": Vector3(1.0, 0.3, -0.3),  "region": ["garden", "museum", "market", "balcony"]},
	"node_sentinel": {"chamber": "spires",        "dir": Vector3(-1.0, 0.3, -0.2), "region": ["spires", "city"]},
	"node_brood":    {"chamber": "halls",         "dir": Vector3(1.0, 0.2, 0.3),   "region": ["halls", "antechamber"]},
	"node_nursery":  {"chamber": "prison",        "dir": Vector3(-0.3, 0.25, 1.0), "region": ["prison", "pens"]},
}

## Tunnel hoop runs (indoor whoop time trials). Gates sit on a tunnel's
## centre line every "spacing" metres. difficulty is the crystal multiplier:
## pay = difficulty x seconds saved against par (once: repeats pay a small base, see hive_run.gd).
const RUNS := {
	"run_mouth": {"name": "Mouth Drop", "tunnel": "t_mouth", "difficulty": 2.0, "gate_r": 1.5, "spacing": 12.0, "reverse": false},
	"run_rift":  {"name": "Rift Dive", "tunnel": "t_rift", "difficulty": 3.0, "gate_r": 1.3, "spacing": 11.0, "reverse": false},
	"run_cork":  {"name": "Spire Corkscrew", "tunnel": "t_cork", "difficulty": 4.5, "gate_r": 1.05, "spacing": 12.0, "reverse": false},
}

## Layers and their signal locks. "need" is the link score (vtx_tier +
## antenna_tier) that opens the layer's locks; dropping BEACONS_TO_OPEN relay
## beacons within BEACON_OPEN_RANGE of a lock opens it too. Below a layer's
## top, beacon range is multiplied by "jam" unless your link score meets
## "need" (the city's hum jams cheap video).
const LAYERS := [
	{"name": "Entrance Warren", "top": -100.0, "need": 0, "jam": 1.0},
	{"name": "Hive City", "top": -150.0, "need": 1, "jam": 0.8},
	{"name": "Breeding Halls & Prisons", "top": -212.0, "need": 2, "jam": 0.65},
	{"name": "Queen's Throne", "top": -268.0, "need": 3, "jam": 0.5},
]
const BEACONS_TO_OPEN := 2
## Generous on purpose: the beacons cannot be dropped on top of each other
## (features/campaign BEACON_MIN_SPACING_DEEP), so two of them beside a lock
## are always some way apart, one up the tunnel and one down it.
const BEACON_OPEN_RANGE := 60.0
## Signal locks: a membrane across a tunnel at point index "at".
const GATES := {
	"gate_e2": {"tunnel": "t_down_e", "at": 1, "layer": 2},
	"gate_w2": {"tunnel": "t_down_w", "at": 1, "layer": 2},
	"gate_e3": {"tunnel": "t_halls", "at": 1, "layer": 3},
	"gate_w3": {"tunnel": "t_prison", "at": 1, "layer": 3},
	"gate_4":  {"tunnel": "t_throne", "at": 1, "layer": 4},
}

## Captives to free (L3). Shoot the glowing lock on the cage / pen field.
## off: from the chamber centre (x, z), y = height above the floor.
const CAPTIVES := {
	"cap_farmer":  {"chamber": "prison", "kind": "person", "preset": "farmer",    "seed": 7,  "off": Vector3(-16, 0, -6), "name": "Farmer Dale"},
	"cap_courier": {"chamber": "prison", "kind": "person", "preset": "courier",   "seed": 12, "off": Vector3(-8, 0, -12), "name": "Courier Bea"},
	"cap_doctor":  {"chamber": "prison", "kind": "person", "preset": "doctor",    "seed": 3,  "off": Vector3(4, 0, -13), "name": "Doc Pruitt"},
	"cap_coach":   {"chamber": "prison", "kind": "person", "preset": "coach",     "seed": 21, "off": Vector3(14, 0, -7), "name": "Coach Ray's cousin"},
	"cap_kid":     {"chamber": "prison", "kind": "person", "preset": "townsfolk", "seed": 40, "off": Vector3(15, 0, 6), "name": "Little Timmy"},
	"cap_mayor":   {"chamber": "halls",  "kind": "person", "preset": "townsfolk", "seed": 55, "off": Vector3(-14, 0, 10), "name": "Mayor Hobbs"},
	"cow_bessie":  {"chamber": "pens",   "kind": "cow", "off": Vector3(-6, 0, -3), "name": "Bessie the cow"},
	"cow_moolan":  {"chamber": "pens",   "kind": "cow", "off": Vector3(5, 0, 4), "name": "Moolan the cow"},
}

## Easter eggs and one-off finds. Discovered by flying close (radius r).
## off: from the chamber centre (x, z); y = height above the floor
## ("wall" finds: dir from the centre, placed on the wall).
const FINDS := {
	"lost_whoop":   {"chamber": "stash",        "off": Vector3(3, 0, 2), "r": 4.0, "name": "Whoop #1",
		"text": "A crashed Tiny Whoop, dated 2024. 'Lost signal. Never forgotten.'"},
	"break_room":   {"chamber": "breakroom",    "off": Vector3(0, 0, -3), "r": 5.0, "name": "Alien Break Room",
		"text": "A tiny coffee machine, still warm. The fridge note says: DO NOT EAT MY SPORES - ZORP."},
	"graffiti":     {"chamber": "crossroads",   "dir": Vector3(0.0, 0.25, 1.0), "wall": true, "r": 9.0, "name": "Alien Graffiti",
		"text": "Glowing graffiti: ZORP WAS HERE. And a doodle of a drone. Rude, but accurate."},
	"gnome":        {"chamber": "west_outpost", "off": Vector3(-9, 0, 6), "r": 4.0, "name": "Lost Garden Gnome",
		"text": "A garden gnome, far from any garden. He looks like he has seen things."},
	"campsite":     {"chamber": "campsite",     "off": Vector3(0, 0, 0), "r": 6.0, "name": "Ancient Campsite",
		"text": "A human campsite, untouched since 1974. A note on the tent: GONE FISHIN'."},
	"vault_gold":   {"chamber": "vault",        "off": Vector3(4, 0, -5), "r": 4.0, "name": "Golden Crystal",
		"text": "A rare GOLDEN crystal. The aliens were saving it for something. Too bad.", "gold": true},
	"outpost_sign": {"chamber": "east_outpost", "off": Vector3(-7, 0, 5), "r": 6.0, "name": "Joke Sign",
		"text": "A sign: NO HUMANS BEYOND THIS POINT. (Drones OK. We love drones.)"},
	"fungus_radio": {"chamber": "mouth_outpost", "off": Vector3(6, 0, -6), "r": 5.0, "name": "Alien Radio",
		"text": "An alien radio, tuned to the Umpqua oldies station. It's playing the hum. On repeat."},
	"museum":       {"chamber": "museum",       "off": Vector3(0, 0, 0), "r": 9.0, "name": "Museum of Earth",
		"text": "The Museum of Stolen Earth Junk: a bicycle, a lawn flamingo, a traffic cone, a toaster. Priceless."},
	"queen_statue": {"chamber": "city",         "off": Vector3(0, 0, 0), "r": 10.0, "name": "Statue of the Queen",
		"text": "A statue of the Queen. Someone has put a tiny traffic cone on her head."},
	"mailbox":      {"chamber": "city",         "off": Vector3(26, 0, -18), "r": 5.0, "name": "Earth Mail",
		"text": "A US Mail box, stuffed with letters addressed to 'Earth'. Every one is stamped RETURN TO SENDER."},
	"disco":        {"chamber": "market",       "off": Vector3(8, 0, 6), "r": 7.0, "name": "Alien Karaoke Stage",
		"text": "A karaoke stage with a disco ball. The song list is just the hum, in 40 keys."},
	"vending":      {"chamber": "market",       "off": Vector3(-12, 0, -6), "r": 4.0, "name": "Vending Machine",
		"text": "Alien vending: Crunchy Gravel, Diet River Water, Human Snacks (Discontinued)."},
	"sock_pile":    {"chamber": "spires",       "off": Vector3(10, 0, -9), "r": 6.0, "name": "The Lost Socks",
		"text": "A mountain of single socks. So THIS is where they go."},
	"giant_shroom": {"chamber": "garden",       "off": Vector3(-6, 0, 4), "r": 7.0, "name": "Biggest Mushroom",
		"text": "The biggest mushroom in the hive. It has a ribbon: 1st PRIZE, SPORE SHOW."},
	"vent_route":   {"chamber": "balcony",      "off": Vector3(0, 0, -1), "r": 4.0, "name": "The Royal Balcony",
		"text": "A secret balcony, reached by a vent: a throne-sized chair, binoculars, and a view of the whole city."},
	"laundry":      {"chamber": "halls",        "off": Vector3(10, 0, -10), "r": 6.0, "name": "Alien Laundry",
		"text": "A laundry line of tiny alien onesies. Each one says WORLD'S OKAYEST LARVA."},
	"rubber_chicken": {"chamber": "pens",       "off": Vector3(9, 0, -6), "r": 4.0, "name": "Rubber Chicken",
		"text": "A rubber chicken, labelled SPECIMEN #1: EARTH'S APEX PREDATOR."},
	"sleepy_guard": {"chamber": "antechamber",  "off": Vector3(-8, 0, -3), "r": 5.0, "name": "Sleepy Guard",
		"text": "A guard, fast asleep at his post. Zzz. Best not to wake him."},
	"red_button":   {"chamber": "antechamber",  "off": Vector3(8, 0, 2), "r": 5.0, "name": "Do Not Press",
		"text": "A big red button marked DO NOT PRESS. You know what to do. (Shoot it.)", "button": true},
}
const FIND_REWARD := 15
const GOLD_VALUE := 500

# --- Helpers --------------------------------------------------------------------

## Signed distance to the cavity of chamber ch (negative inside), same formula
## as the generator (minus the wall detail noise).
static func chamber_sdf(ch: Dictionary, p: Vector3) -> float:
	var q = (p - ch.c) / ch.r
	var rmin = min(ch.r.x, min(ch.r.y, ch.r.z))
	return max((q.length() - 1.0) * rmin, ch.floor - p.y)

static func capsule_sdf(p: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	var pa = p - a
	var ba = b - a
	var h = clamp(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length() - r

## Cavity SDF of the whole hive (no noise). Negative = open air.
static func cavity_sdf(p: Vector3) -> float:
	var d = 1e9
	for k in CHAMBERS:
		d = min(d, chamber_sdf(CHAMBERS[k], p))
	for k in TUNNELS:
		var t = TUNNELS[k]
		for i in t.pts.size() - 1:
			d = min(d, capsule_sdf(p, t.pts[i], t.pts[i + 1], t.r))
	for k in SHAFTS:
		var s = SHAFTS[k]
		if p.y > s.bottom:
			d = min(d, Vector2(p.x - s.x, p.z - s.z).length() - s.r)
	return d

## Which chamber's region a point belongs to (nearest chamber centre, scaled
## by size), for spawn gating.
static func nearest_chamber(p: Vector3) -> String:
	var best = ""
	var best_d = INF
	for k in CHAMBERS:
		var ch = CHAMBERS[k]
		var d = p.distance_to(ch.c) - ch.r.x
		if d < best_d:
			best_d = d
			best = k
	return best

static func depth_of(p: Vector3) -> float:
	return max(0.0, -p.y)


## Layer number (1..4) of a point below the hive top, 0 above it.
static func layer_of(p: Vector3) -> int:
	if p.y > HIVE_TOP:
		return 0
	var l = 1
	for i in LAYERS.size():
		if p.y < LAYERS[i].top:
			l = i + 1
	return l


## Centre of a signal lock and the tunnel direction through it (downhill).
static func gate_frame(id: String) -> Array:
	var g = GATES[id]
	var t = TUNNELS[g.tunnel]
	var i: int = g.at
	var p: Vector3 = t.pts[i]
	var dir: Vector3 = (t.pts[i + 1] - t.pts[i - 1]).normalized()
	return [p, dir, float(t.r)]


## Point on a chamber's floor at offset off (x, z from the centre, y above the floor).
static func floor_point(chamber: String, off: Vector3) -> Vector3:
	var ch = CHAMBERS[chamber]
	return Vector3(ch.c.x + off.x, ch.floor + off.y, ch.c.z + off.z)


## --- Finding the way ------------------------------------------------------------
## The halls a shaft from the surface comes down into.
const EXITS := ["mouth", "sinkhole", "rift"]
static var _routes := {}

## How far every chamber is (metres of tunnel) from the nearest of `goals`,
## going only by the open tunnels: the secret squeeze vents do not count.
## Signposts and the floor arrows are drawn from this, so they always agree.
static func route_dist(goals: Array) -> Dictionary:
	var key = ",".join(goals)
	if _routes.has(key):
		return _routes[key]
	var dist := {}
	for id in CHAMBERS:
		dist[id] = INF
	for g in goals:
		dist[g] = 0.0
	var changed = true
	while changed:
		changed = false
		for tk in TUNNELS:
			var t = TUNNELS[tk]
			if t.get("squeeze", false):
				continue
			var length = 0.0
			for i in t.pts.size() - 1:
				length += (t.pts[i + 1] - t.pts[i]).length()
			if dist[t.from] + length < dist[t.to] - 0.01:
				dist[t.to] = dist[t.from] + length
				changed = true
			if dist[t.to] + length < dist[t.from] - 0.01:
				dist[t.from] = dist[t.to] + length
				changed = true
	_routes[key] = dist
	return dist


static func tunnel_length(t: Dictionary) -> float:
	var length = 0.0
	for i in t.pts.size() - 1:
		length += (t.pts[i + 1] - t.pts[i]).length()
	return length


## Does tunnel `tk`, taken out of chamber `id`, start the shortest way to `goals`?
static func is_way(id: String, tk: String, goals: Array) -> bool:
	var t = TUNNELS[tk]
	if t.get("squeeze", false) or (t.from != id and t.to != id):
		return false
	var dist = route_dist(goals)
	var other = t.to if t.from == id else t.from
	return dist[id] > 0.0 and absf(dist[other] + tunnel_length(t) - dist[id]) < 0.5
