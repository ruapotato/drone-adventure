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

## Chambers: ellipsoids (radii rx, ry, rz) with a flat floor at floor_y so
## pilots can land and recharge. tier: 0 entrance, 1 gallery, 2 deep, 3 heart.
const CHAMBERS := {
	"mouth":    {"name": "Mouth Hall",       "c": Vector3(-500, -122, 250), "r": Vector3(16, 10, 16), "floor": -129.0, "tier": 0},
	"sinkhole": {"name": "Sinkhole Hall",    "c": Vector3(75, -122, 20),    "r": Vector3(13, 9, 13),  "floor": -128.0, "tier": 0},
	"rift":     {"name": "West Rift Hall",   "c": Vector3(-300, -121, -80), "r": Vector3(12, 8, 12),  "floor": -127.0, "tier": 0},
	"stash":    {"name": "Forgotten Cell",   "c": Vector3(-7.5, -124, 43),  "r": Vector3(8, 6, 8),    "floor": -128.0, "tier": 0},
	"brood":    {"name": "Brood Gallery",    "c": Vector3(-390, -165, 220), "r": Vector3(20, 12, 18), "floor": -173.0, "tier": 1},
	"garden":   {"name": "Spore Garden",     "c": Vector3(-220, -170, 60),  "r": Vector3(26, 17, 24), "floor": -183.0, "tier": 1},
	"veinhall": {"name": "Vein Hall",        "c": Vector3(-30, -165, 110),  "r": Vector3(18, 11, 18), "floor": -173.0, "tier": 1},
	"nursery":  {"name": "Nursery",          "c": Vector3(-330, -225, 130), "r": Vector3(18, 11, 18), "floor": -233.0, "tier": 2},
	"sentinel": {"name": "Sentinel Chamber", "c": Vector3(-100, -228, 180), "r": Vector3(17, 11, 17), "floor": -236.0, "tier": 2},
	"heart":    {"name": "Hive Heart",       "c": Vector3(-215, -285, 170), "r": Vector3(32, 21, 32), "floor": -300.0, "tier": 3},
}

## Tunnels: polylines (capsule per segment) of radius r between chambers.
const TUNNELS := {
	"t_stash":  {"from": "sinkhole", "to": "stash", "r": 2.0, "pts": [
		Vector3(66, -125, 24), Vector3(35, -127, 36), Vector3(5, -126, 42)]},
	"t_mouth":  {"from": "mouth", "to": "brood", "r": 2.4, "pts": [
		Vector3(-488, -127, 247), Vector3(-458, -136, 262), Vector3(-425, -150, 248), Vector3(-403, -162, 230)]},
	"t_sink":   {"from": "sinkhole", "to": "veinhall", "r": 2.2, "pts": [
		Vector3(68, -127, 30), Vector3(50, -138, 58), Vector3(20, -150, 78), Vector3(-10, -160, 98)]},
	"t_rift":   {"from": "rift", "to": "garden", "r": 2.2, "pts": [
		Vector3(-298, -126, -68), Vector3(-285, -140, -35), Vector3(-262, -152, -5), Vector3(-240, -163, 22), Vector3(-226, -168, 40)]},
	"t_brood":  {"from": "brood", "to": "garden", "r": 2.0, "pts": [
		Vector3(-372, -168, 210), Vector3(-335, -172, 165), Vector3(-300, -169, 115), Vector3(-255, -171, 78)]},
	"t_vein":   {"from": "garden", "to": "veinhall", "r": 1.9, "pts": [
		Vector3(-198, -172, 70), Vector3(-150, -162, 95), Vector3(-100, -155, 100), Vector3(-50, -162, 108)]},
	"t_nurse":  {"from": "brood", "to": "nursery", "r": 2.0, "pts": [
		Vector3(-385, -174, 205), Vector3(-362, -196, 172), Vector3(-342, -215, 142)]},
	"t_cork":   {"from": "garden", "to": "sentinel", "r": 1.7, "pts": [
		Vector3(-205, -182, 72), Vector3(-185, -189, 95), Vector3(-180, -197, 125), Vector3(-158, -204, 140),
		Vector3(-135, -210, 134), Vector3(-120, -217, 152), Vector3(-108, -224, 168)]},
	"t_sent":   {"from": "veinhall", "to": "sentinel", "r": 2.0, "pts": [
		Vector3(-35, -172, 125), Vector3(-55, -195, 145), Vector3(-75, -215, 165), Vector3(-88, -225, 174)]},
	"t_heartw": {"from": "nursery", "to": "heart", "r": 2.6, "pts": [
		Vector3(-318, -230, 138), Vector3(-285, -250, 150), Vector3(-252, -268, 160), Vector3(-238, -280, 165)]},
	"t_hearte": {"from": "sentinel", "to": "heart", "r": 2.6, "pts": [
		Vector3(-112, -232, 178), Vector3(-145, -252, 176), Vector3(-178, -270, 173), Vector3(-192, -282, 171)]},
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
## minis spawning there for good.
const NODES := {
	"node_mouth":    {"chamber": "mouth",    "dir": Vector3(0.2, 0.15, -1.0), "region": ["mouth"]},
	"node_brood":    {"chamber": "brood",    "dir": Vector3(-1.0, 0.2, 0.3),  "region": ["brood"]},
	"node_garden":   {"chamber": "garden",   "dir": Vector3(0.3, 0.35, -1.0), "region": ["garden", "rift"]},
	"node_vein":     {"chamber": "veinhall", "dir": Vector3(1.0, 0.2, 0.4),   "region": ["veinhall", "sinkhole", "stash"]},
	"node_nursery":  {"chamber": "nursery",  "dir": Vector3(-0.6, 0.2, 1.0),  "region": ["nursery"]},
	"node_sentinel": {"chamber": "sentinel", "dir": Vector3(0.5, 0.25, 1.0),  "region": ["sentinel"]},
}

## Tunnel hoop runs (indoor whoop time trials). Gates sit on a tunnel's
## centre line every "spacing" metres. difficulty is the crystal multiplier:
## pay = difficulty x seconds saved against par (once: repeats pay a small base, see hive_run.gd).
const RUNS := {
	"run_mouth": {"name": "Mouth Drop", "tunnel": "t_mouth", "difficulty": 2.0, "gate_r": 1.5, "spacing": 16.0, "reverse": false},
	"run_rift":  {"name": "Rift Dive", "tunnel": "t_rift", "difficulty": 3.0, "gate_r": 1.3, "spacing": 15.0, "reverse": false},
	"run_cork":  {"name": "Sentinel Corkscrew", "tunnel": "t_cork", "difficulty": 4.5, "gate_r": 1.05, "spacing": 12.0, "reverse": false},
}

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
