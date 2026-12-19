extends Node3D
## Campaign layer: turns the sandbox into a game.
##
##  1. Video signal range. Every physics tick the drone's video link is
##     measured against the best active relay (home base, the Sky City shop
##     uplink, restored towers, dropped beacons). Distance, depth underground,
##     height above a ground antenna (dipoles have a null overhead) and terrain
##     in the way all eat into it. A weak link shows as analog static; a lost
##     link for FAILSAFE_DELAY seconds failsafes the drone: motors cut, it
##     drops, and it is recovered on the GROUND at the last ground relay it
##     had a good link to (home, a surface tower or a beacon), crystals kept.
##     Never in the Sky City or on a floating relay.
##  1b. Sky City access. The city (y ~450) is only reachable through the relay
##     chain: the cabin portals stay dormant (tp_city.gd asks
##     city_portal_open()) and the city shop uplink stays dark until the
##     Cloud Mast (or the Sky City relay itself) is restored. Flying straight
##     up runs out of video the same way: the home antenna has a null
##     overhead (UP_PENALTY) and nothing else covers the climb.
##  2. Relays. Broken towers on the surface and in the sky are restored by
##     hovering in their repair zone holding [interact] (some also cost
##     crystals). Relay beacons (bought at the shop) are dropped from the
##     pause menu ("Drop relay beacon"), anywhere: to light up a cave section
##     or to reach the far ends of Sutherlin.
##  3. Objectives. A main chain with crystal rewards, a tracker (top right)
##     and a journal (J key / right stick click).
##
## Instance features/campaign/campaign.tscn once under the "world" node.
## Saved in drone.inventory: campaign_step, relays_restored,
## relay_beacons_placed, relay_beacon (beacons carried), vtx_tier,
## antenna_tier, campaign_boss_defeated.

const RelayTower = preload("res://features/campaign/relay_tower.gd")
const RelayBeacon = preload("res://features/campaign/relay_beacon.gd")
const CampaignHud = preload("res://features/campaign/campaign_hud.gd")
const Ground = preload("res://features/indoor/ground.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")

## Emitted when the drone enters or leaves an unrestored tower's repair zone
## (tower_name is "" on leaving). For the HUD: repair_tower / repair_hold /
## repair_cost / repair_affordable hold the same info every frame.
signal repair_zone_changed(tower_name: String, cost: int, affordable: bool)
## Emitted when a restore attempt is refused for lack of crystals.
signal repair_refused(tower_name: String, cost: int, have: int)

# =============================================================================
# ADAPTER - other features' inventory keys / signals. Rewire names here only.
# Tallies: an int/float counts as itself, an Array as its size, a Dictionary
# as its entries that are "done" (true, non-null, or a dict whose "best" is
# set). "of" > 0 shows "n/of".
# =============================================================================
const ADAPTER = {
	"tallies": {
		"races":      {"key": "missions_race",       "label": "Races",      "of": 3},  # missions agent (dict per course, "best")
		"deliveries": {"key": "missions_deliveries", "label": "Deliveries", "of": 0},  # missions agent (int)
		"ducks":      {"key": "ducks_rescued",       "label": "Ducks",      "of": 0},  # GUESS: animals agent saves nothing yet
		"landmarks":  {"key": "discovered",          "label": "Landmarks",  "of": 0},  # exploration agent (Array of ids)
		"parts":      {"key": "drone_parts",         "label": "Parts",      "of": 0},  # exploration agent (Array of ids)
		"caches":     {"key": "caches_opened",       "label": "Caches",     "of": 0},  # exploration agent (Array of ids)
		"secrets":    {"key": "indoor_secrets",      "label": "Secrets",    "of": 0},  # indoor agent (Array of ids)
	},
	# Optional signal (no args) on the world node or on a child of world.ufos
	# that the boss emits when it is destroyed.
	"boss_defeated_signal": "boss_defeated",
}

# =============================================================================
# TUNING
# =============================================================================
const SURFACE_Y = -55.0        # below this the drone is "in the ground" (meadow is ~-27..-48)
const UNDERGROUND_Y = -99.0    # the cave layer
const FULL_SIGNAL_FRACTION = 0.55  # full bars out to 55% of a relay's range, fading to 0 at 100%
const UP_PENALTY = 2.2         # ground relays: each metre above the antenna counts 2.2 m
const HUB_VERTICAL_PENALTY = 2.5  # the city shop uplink only covers the city deck
## The city shop uplink is fed by the relay chain: it only carries video once
## one of these is restored (it used to be always on, so a portal jump gave a
## free link up there and failsafes recovered you in the city).
const CITY_LINK_RELAYS = ["cloud_mast", "sky_city"]
const PORTAL_LOCKED_MSG = "No video link up there. Restore the Cloud Mast relay to fly the portal."
const OCCLUDED_RANGE = 0.7     # terrain between drone and relay: range x0.7
const OCCLUSION_INTERVAL = 0.25
const OCCLUSION_MAX_RAY = 400.0
const LOST_THRESHOLD = 0.03    # below this the video is gone
const FAILSAFE_DELAY = 3.5     # seconds of lost video before failsafe
const FAILSAFE_DROP_TIME = 2.5
const RESPAWN_SETTLE = 0.8
const GOOD_LINK = 0.5          # a relay becomes "last relay" while the link through it is this good
const SIGNAL_SMOOTH = 6.0

const VTX_TIERS = [
	{"name": "25 mW", "mult": 1.0},
	{"name": "200 mW", "mult": 1.35},
	{"name": "400 mW", "mult": 1.7},
	{"name": "800 mW", "mult": 2.1},
]
## Underground, range /= 1 + depth / depth (so it halves "depth" metres down).
## "rock": metres of rock (below SURFACE_Y) at which a relay on the surface is
## gone altogether, however near and however strong; the picture starts to
## snow at ROCK_FADE of that. Without it the tall Sutherlin tower (650 m) and
## a ring of restored relays reached the whole hive, the video never snowed
## underground and nobody had a reason to drop a beacon. Now: the stock dipole
## is snowy in the entrance halls and dead in the tunnels, the Pagoda is snowy
## in the Entrance Warren and dead in Hive City, the triple-feed reaches Hive
## City in heavy snow. Past that it is relay beacons (which rock does not
## touch: they are down there with you).
const ROCK_FADE = 0.45
const ANTENNA_TIERS = [
	# "occluded": range multiplier when hills/buildings block the line to the
	# relay. The VTX adds raw distance; the antenna is what punches through.
	{"name": "Stock dipole", "mult": 1.0, "depth": 20.0, "occluded": 0.7, "rock": 80.0},
	{"name": "Pagoda", "mult": 1.3, "depth": 30.0, "occluded": 0.85, "rock": 110.0},
	{"name": "Triple-feed patch", "mult": 1.6, "depth": 42.0, "occluded": 0.95, "rock": 150.0},
]

const HOME_RANGE = 400.0
const HUB_RANGE = 300.0
## The shop in city.tscn: city_loader (0, 450, 0) + city root (-43.8, -13.06, 70.82) + shop_ui (-98.45, 0, -65.59).
## (Kept for features/ui/goals.gd, which points at the shop.)
const HUB_POS = Vector3(-142.25, 437.5, 5.23)
## The city uplink antenna stands over the portal landing (tp_city.gd drops
## you at about (0, 450, -12)). It used to sit at the shop, 145 m away with
## buildings in between: a drone stepping out of the portal had ~2 % video and
## failsafed within seconds - the playtest's "lose signal, respawn in the city".
const UPLINK_POS = Vector3(0, 456, -12)
const BEACON_RANGE = 70.0
const BEACON_MIN_SPACING = 20.0
## Underground the beacons have a second job: two of them beside a hive signal
## lock open it (features/hive/hive_gates.gd). The surface spacing made that
## nearly impossible to satisfy, so in the hive they may sit closer together.
const BEACON_MIN_SPACING_DEEP = 9.0
## A beacon dropped underground falls to the floor of the tunnel, not down the
## next shaft: past this it stays where the drone left it.
const BEACON_DROP_MAX = 30.0
const BEACON_MAX = 16
const BEACON_GIFT = 2

const REPAIR_RADIUS = 6.0       # horizontal, around the pad centre
const REPAIR_HEIGHT = 8.0       # repair zone reaches this far above the pad
const REPAIR_HOLD = 2.0
const REPAIR_DECAY = 0.3        # progress lost per second when [interact] is let go (no hard reset)
const REPAIR_AWAY_DECAY = 0.1   # ... and per second while out of the zone
const PAD_LINK = 0.35           # an unrestored tower's backup link while you are on its pad: static, never failsafe
const PLACE_INTERVAL = 0.5
const SKY_PLACE_TRIES = 30      # sky towers fall back to a floating pad after this many misses
const SNAP_NEAR = 140.0         # ground towers re-snap onto terrain collision inside this

## Tower sites are not fixed points: each is resolved at runtime from the
## live terrain, starting at `pos` (x/z) and pulled in towards its `parent`
## relay until a drone on the pad has a comfortable link through the parent
## at the BASE tier (25 mW, stock dipole): full signal with line of sight,
## still >= COMFORT_OCCLUDED with terrain in the way. Then the flattest
## ground within SITE_SEARCH metres is used. So every tower can be reached
## and restored without upgrades, as long as its parent is online.
## Floating towers: pos.y is metres above the spawn node.
const COMFORT_CLEAR = 0.97
const COMFORT_OCCLUDED = 0.4
const SITE_SEARCH = 10.0
const SITE_STEP = 10.0
const TOWERS = [
	{"id": "meadow_ridge", "name": "Meadow Ridge Relay", "pos": Vector3(148, 0, -91), "parent": "home", "range": 450.0, "cost": 20, "kind": "ground"},
	{"id": "north_fields", "name": "North Fields Relay", "pos": Vector3(-8, 0, -266), "parent": "meadow_ridge", "range": 450.0, "cost": 60, "kind": "ground"},
	{"id": "west_hollow", "name": "West Hollow Relay", "pos": Vector3(-226, 0, 98), "parent": "home", "range": 450.0, "cost": 80, "kind": "ground"},
	{"id": "east_point", "name": "East Point Relay", "pos": Vector3(288, 0, 110), "parent": "meadow_ridge", "range": 500.0, "cost": 120, "kind": "ground"},
	# Sutherlin (features/town): the town's radio tower, on the open ground at
	# the north edge of town just west of where N State St comes in (town frame
	# u -110, v 250). The local OSM extract has no communications tower in or
	# beside town, so the site is chosen: open, level, clear of every lot, road
	# and creek, and 236 m from the home pad - inside its full-signal range, so
	# it can be reached and restored on the stock link with no other relay up
	# ("fixed": the site search must not pull it anywhere). "tall": the lattice
	# tower model, antenna 42 m up, which is what the longer range is for: it
	# looks down over the roofs to Central Ave, Main Street and the sheriff's
	# office 270-290 m south. The far east and west ends of town (1.3 km each
	# way) want a better link or a few dropped relay beacons.
	{"id": "sutherlin_tower", "name": "Sutherlin Radio Tower", "pos": Vector3(-79, 0, 270), "parent": "home", "range": 650.0, "cost": 50, "kind": "ground", "fixed": true, "tall": true},
	{"id": "cloud_mast", "name": "Cloud Mast Relay", "pos": Vector3(54, 89, 60), "parent": "home", "range": 420.0, "cost": 160, "kind": "floating"},
	{"id": "sky_city", "name": "Sky City Relay", "pos": Vector3(-160, 450, -100), "parent": "hub", "range": 650.0, "cost": 200, "kind": "sky"},
	# --- Regions (features/regions): relay chains out to the far regions. ---
	# "comfort_mult": the site search assumes this video tier multiplier
	# instead of the base tier, so these hops are long (~600-700 m) and the
	# chain wants a mid-game link (VTX 2, or VTX 1 + Pagoda: x1.7-2.2).
	# "fixed": no pull-in towards the parent: the pad goes on the surface at
	# pos (from the terrain's surface function, so it works above y 260 where
	# the generator-ray search in features/indoor/ground.gd does not look).
	# North Umpqua Canyon, north of North Fields.
	{"id": "little_river", "name": "Little River Relay", "pos": Vector3(40, 0, -880), "parent": "north_fields", "range": 650.0, "cost": 60, "kind": "ground", "region": "canyon", "comfort_mult": 1.7},
	{"id": "canyon_mouth", "name": "Canyon Mouth Relay", "pos": Vector3(40, 0, -1480), "parent": "little_river", "range": 650.0, "cost": 90, "kind": "ground", "region": "canyon", "comfort_mult": 1.7},
	{"id": "rimrock", "name": "Rimrock Relay", "pos": Vector3(-80, 0, -2120), "parent": "canyon_mouth", "range": 650.0, "cost": 120, "kind": "ground", "region": "canyon", "comfort_mult": 1.7},
	{"id": "narrows", "name": "Narrows Relay", "pos": Vector3(-240, 0, -2700), "parent": "rimrock", "range": 650.0, "cost": 150, "kind": "ground", "region": "canyon", "comfort_mult": 1.7},
	# Coast Range ridges, west of West Hollow.
	# (x2.2 = VTX 2 + Pagoda: the coast is the later of the two regions.)
	{"id": "calapooya", "name": "Calapooya Relay", "pos": Vector3(-820, 0, 120), "parent": "west_hollow", "range": 750.0, "cost": 70, "kind": "ground", "region": "coast", "comfort_mult": 2.2},
	{"id": "elkhead", "name": "Elkhead Relay", "pos": Vector3(-1760, 0, 150), "parent": "calapooya", "range": 750.0, "cost": 100, "kind": "ground", "region": "coast", "comfort_mult": 2.2},
	{"id": "coast_fork", "name": "Coast Fork Relay", "pos": Vector3(-2680, 0, 210), "parent": "elkhead", "range": 750.0, "cost": 140, "kind": "ground", "region": "coast", "comfort_mult": 2.2},
	{"id": "windy_summit", "name": "Windy Summit Relay", "pos": Vector3(-3224, 0, 4), "parent": "coast_fork", "range": 900.0, "cost": 180, "kind": "ground", "region": "coast", "fixed": true},
]

const OBJECTIVES = [
	{"id": "learn", "title": "Learn to fly", "reward": 25,
		"desc": "Take off from the home pad, hover for 5 seconds, then land back on the pad."},
	{"id": "meadow_relay", "title": "Restore the Meadow Ridge relay", "reward": 75,
		"desc": "Follow the red beam north-east, hover over the relay pad and hold [interact] for 2 seconds. The repair costs 20 crystals. Watch your signal on the way: the static is your range limit."},
	{"id": "antenna", "title": "Upgrade your video link", "reward": 100,
		"desc": "Visit Umpqua Hobby & Drone by the home pad (or the Sky City uplink) and buy a Video Transmitter or Antenna upgrade. A stronger video link reaches further."},
	{"id": "caves", "title": "Light up the caves", "reward": 200,
		"desc": "Ground eats video signal. Dive down a hive entrance until you are below -99 m and drop 2 relay beacons: pause and select Drop relay beacon. A beacon carries your video about 60 m: more are sold at the shop."},
	{"id": "sky_relay", "title": "Restore the Sky City relay", "reward": 300,
		"desc": "The Sky City floats ~490 m above the valley: no video reaches it until the Cloud Mast relay (floating above the valley) is restored. Then a log-cabin portal takes you up. The Sky City relay stands on Peppermint Point, at the west end of the city - restore it to cover the open sky above the city."},
	{"id": "mothership", "title": "Defeat the Mothership", "reward": 1000,
		"desc": "Climb above 750 m with the sky covered and bring down the UFO mothership."},
]

## Regions track (features/regions): parallel to the main chain, each step
## completes on its own, in any order. Shown in the journal; the regions
## node shows the next step on its own line while you are out in a region
## (next_region_objective / region_objective_detail).
## The regions node (group "regions") reports progress through
## region_progress(id) -> bool; relay steps are checked here.
const REGION_OBJECTIVES = [
	{"id": "canyon_relays", "region": "canyon", "title": "Signal north: the canyon relays", "reward": 150,
		"relays": ["little_river", "canyon_mouth", "rimrock", "narrows"],
		"desc": "Four relays lead north from North Fields to the North Umpqua Canyon, a basalt gorge 1.5 km out. The hops are long: a VTX 2 (or VTX 1 + Pagoda) link makes them comfortable."},
	{"id": "canyon_run", "region": "canyon", "title": "Fly the North Umpqua Canyon Run", "reward": 150,
		"desc": "35 hoops down the gorge: past Toketee Falls, under the Rock Bridge and through the dark Narrows. The river below is deadly."},
	{"id": "canyon_nest", "region": "canyon", "title": "Clear the Narrows Nest", "reward": 250,
		"desc": "Something alien is growing in the roofed slot of the Narrows. Destroy its three nodes, then its warden."},
	{"id": "coast_relays", "region": "coast", "title": "Signal west: up to Windy Summit", "reward": 150,
		"relays": ["calapooya", "elkhead", "coast_fork", "windy_summit"],
		"desc": "Four relays lead west from West Hollow into the Coast Range. The hops are the longest yet (bring a VTX 2 + Pagoda link). The last relay stands on Windy Summit, 3.2 km out and 340 m up, in strong wind."},
	{"id": "coast_run", "region": "coast", "title": "Fly the Ridgeline Run", "reward": 150,
		"desc": "Hoops along the crest of the Coast Range, through the fog saddles and over the summit, then a long dive off the south end. Mind the wind."},
	{"id": "coast_nest", "region": "coast", "title": "Clear the Slash Nest", "reward": 250,
		"desc": "An alien nest has taken root in the slash piles of a clear-cut on the ridge. Destroy its three nodes, then its warden."},
]

const LEARN_HOVER_TIME = 5.0

# =============================================================================

var world = null
var drone = null
var started = false
var disabled = false
var hud

var relays = []                # Dictionaries, see _make_relay()
var towers = {}                # id -> relay dict
var home_relay
var signal_raw = 1.0
var signal_value = 1.0
## Extra analog static drawn on the FPV feed (0..1), e.g. the sheriff's
## signal-jammer truck (features/wanted). Visual only: it never touches
## signal_raw / signal_value, so it can never cause a failsafe. Clamped to
## EXTRA_STATIC_MAX so the picture always stays readable.
var extra_static := 0.0
const EXTRA_STATIC_MAX = 0.85
## The story's light "hum snow" (features/story): from the end of training
## until the Meadow Ridge relay's booster is back on its pad, the picture
## carries a faint snow, scanlines and the odd slip. Visual only, like
## extra_static, and silent (no hiss): never strong enough to hurt flying.
var hum_snow := 0.0
const HUM_SNOW_MAX = 0.3
var best_relay = null
var last_relay = null
var last_ground_relay = null   # failsafe recovery point: always on the ground
var hub_relay = null
var occl_relay = null
var occl_factor = 1.0
var occl_target = 1.0
var occl_timer = 0.0
var place_timer = 0.0
var check_timer = 0.0
var ui_timer = 0.0

var lost_time = 0.0
var fs_state = 0               # 0 flying, 1 dropping, 2 settling after respawn
var fs_timer = 0.0
var fs_target_name = ""
var fs_target = null           # relay dict the failsafe recovers at (a ground one)

var repair_tower = null
var repair_hold = 0.0           # seconds of progress on repair_tower (also kept per tower)
var repair_cost = 0
var repair_affordable = true
var repair_lock := ""           # why repair_tower may not be repaired yet (relay_lock_reason), or ""
var _sites_todo = []            # tower relay dicts whose site is not resolved yet
var repair_note = ""
var repair_note_time = 0.0

var learn_hover = 0.0
var boss_seen_alive = false
var last_boss_life = null
var connected_signals = {}


func _ready():
	hud = CampaignHud.new()
	hud.name = "campaign_hud"
	add_child(hud)
	hud.visible = false


func find_world():
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func try_start():
	if world == null:
		world = find_world()
		if world == null:
			return
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary):
		return
	if world.get("spawn") == null:
		return
	drone = d
	if drone.get("tutorial_mode"):
		disabled = true
		return
	started = true
	_init_inventory()
	home_relay = _make_relay("home", "Home Base", "home", world.spawn.global_position, HOME_RANGE)
	home_relay.respawn = world.spawn.global_position
	home_relay.up_k = UP_PENALTY
	var hub = _make_relay("hub", "Sky City Uplink", "hub", UPLINK_POS, HUB_RANGE)
	hub.up_k = HUB_VERTICAL_PENALTY
	hub.down_k = HUB_VERTICAL_PENALTY
	hub.respawn = UPLINK_POS     # never used: failsafes recover on the ground
	hub_relay = hub
	for t in TOWERS:
		_make_tower(t)
	_update_city_link()
	for p in drone.inventory["relay_beacons_placed"]:
		if p is Array and p.size() == 3:
			_spawn_beacon(Vector3(p[0], p[1], p[2]))
	last_relay = home_relay
	last_ground_relay = home_relay
	_connect_boss_signal(world)
	hud.visible = true
	_refresh_ui()


func _init_inventory():
	var inv = drone.inventory
	for k in ["campaign_step", "relay_beacon", "vtx_tier", "antenna_tier"]:
		inv[k] = int(inv.get(k, 0))
	for k in ["relays_restored", "relay_beacons_placed", "region_objectives"]:
		if not (inv.get(k) is Array):
			inv[k] = []
	if not inv.has("campaign_boss_defeated"):
		inv["campaign_boss_defeated"] = false


func _make_relay(id, display, kind, pos, rng) -> Dictionary:
	var r = {"id": id, "name": display, "kind": kind, "pos": pos, "range": rng,
		"up_k": 1.0, "down_k": 1.0, "depth": kind != "beacon", "active": true,
		"respawn": pos, "node": null, "placed": true, "cost": 0, "tries": 0}
	relays.append(r)
	return r


func _make_tower(t: Dictionary):
	var r = _make_relay(t.id, t.name, "tower", t.pos, t.range)
	r.cost = t.cost
	r.tower_kind = t.kind
	r.parent = t.get("parent", "home")
	r.comfort_mult = float(t.get("comfort_mult", 1.0))
	r.fixed = bool(t.get("fixed", false))
	r.region = t.get("region", "")
	r.base = t.pos
	r.active = t.id in drone.inventory["relays_restored"]
	r.repair_progress = 0.0
	r.snapped = false
	r.snap_tries = 0
	var spawn_pos = world.spawn.global_position
	if t.kind == "ground":
		r.up_k = UP_PENALTY
		# Until the site is resolved from the terrain: a guess at spawn height.
		r.base = Vector3(t.pos.x, spawn_pos.y, t.pos.z)
		_sites_todo.append(r)
	elif t.kind == "floating":
		r.base = Vector3(t.pos.x, spawn_pos.y + t.pos.y, t.pos.z)
		_sites_todo.append(r)
	var node = RelayTower.new()
	node.name = "relay_" + t.id
	node.relay_name = t.name
	node.floating = t.kind == "floating"
	node.tall = bool(t.get("tall", false))
	node.restored = r.active
	add_child(node)
	node.global_position = r.base
	node.visible = false if t.kind == "sky" else t.kind == "floating"
	r.node = node
	r.placed = false
	_update_tower_point(r)
	towers[t.id] = r


func _update_tower_point(r):
	var n = r.node
	r.respawn = n.pad_top() + Vector3(0, 0.6, 0)
	r.pos = n.antenna_point()
	if r.cost > 0 and not r.active:
		n.set_label_extra("OFFLINE - repair: %d crystals" % r.cost)


## Link quality at the base tier from relay-like {pos, range, up_k} to p.
func _base_quality(parent: Dictionary, p: Vector3, occluded: bool, mult := 1.0) -> float:
	var d = p - parent.pos
	var k = parent.up_k if d.y > 0.0 else parent.down_k
	var dist = sqrt(d.x * d.x + d.z * d.z + d.y * d.y * k * k)
	var rng = parent.range * mult * (occluded_range() if occluded else 1.0)
	return 1.0 - smoothstep(rng * FULL_SIGNAL_FRACTION, rng, dist)


func _parent_relay(r) -> Dictionary:
	match r.parent:
		"home":
			return home_relay
		"hub":
			return relays[1]
	return towers.get(r.parent, home_relay)


## Resolves one tower's site from the live terrain (see TOWERS). Returns
## false if it has to wait (no generator and the drone is far away).
func _resolve_site(r) -> bool:
	var parent = _parent_relay(r)
	if parent.get("tower_kind", "") != "" and not parent.placed:
		return false  # parent first
	var ppos: Vector3 = parent.pos
	var start = Vector2(r.base.x, r.base.z)
	var to_parent = Vector2(ppos.x, ppos.z) - start
	var space = get_world_3d().direct_space_state
	if r.tower_kind == "floating":
		var y = r.base.y
		var p = Vector3(start.x, y, start.y)
		while y > ppos.y + 20.0 and _base_quality(parent, p + Vector3(0, RelayTower.PAD_SIZE.y + 1.0, 0), false) < COMFORT_CLEAR:
			y -= 5.0
			p.y = y
		_set_tower_at(r, p, 0.0)
		return true
	if r.fixed and TerrainQuery.available():
		# Highest of the centre and corners, footing down past the lowest.
		var hs = []
		for o in [Vector2.ZERO, Vector2(1.9, 1.9), Vector2(-1.9, 1.9), Vector2(1.9, -1.9), Vector2(-1.9, -1.9)]:
			hs.append(TerrainQuery.surface_height(start.x + o.x, start.y + o.y))
		if not is_nan(hs.max()):
			_set_tower_at(r, Vector3(start.x, hs.max() + 0.03, start.y), hs.max() - hs.min())
			return true
	var near = Vector2(start.x - drone.global_position.x, start.y - drone.global_position.z).length() < SNAP_NEAR
	if not Ground.has_generator(world) and not near:
		return false
	var steps = int(to_parent.length() / SITE_STEP) - 2
	if r.fixed:
		steps = 1
	var cm = r.comfort_mult
	var chosen = {}
	for i in range(0, maxi(steps, 1)):
		var c = start + to_parent.normalized() * SITE_STEP * i
		var spot = Ground.flattest_spot(world, space, c, Vector2(2.2, 2.2), 0.0, SITE_SEARCH, near, 0.4, 0.02)
		if spot.is_empty():
			continue
		chosen = spot
		var pad = Vector3(spot.xz.x, spot.max + RelayTower.PAD_SIZE.y + 1.0, spot.xz.y)
		if _base_quality(parent, pad, false, cm) >= COMFORT_CLEAR and _base_quality(parent, pad, true, cm) >= COMFORT_OCCLUDED:
			break
	if chosen.is_empty():
		return false
	_set_tower_at(r, Vector3(chosen.xz.x, chosen.max + 0.03, chosen.xz.y), chosen.max - chosen.min)
	return true


## Puts a tower's pad base at `at`, with a concrete footing reaching
## `ground_range` + 2 m below it so a sloping or mismatched ground never
## shows a gap under the pad.
func _set_tower_at(r, at: Vector3, ground_range: float):
	r.node.global_position = at
	r.node.set_footing(ground_range + 2.0 if r.tower_kind == "ground" else 0.0)
	r.node.visible = true
	r.placed = true
	r.base = at
	_update_tower_point(r)
	if r.node.tall:
		# Keep trees and grass tufts out of the lattice (the roads' lazy queue).
		var roads = get_tree().get_first_node_in_group("roads")
		if roads != null and roads.has_method("add_clear"):
			var c: Vector3 = at + RelayTower.TALL_OFFSET * 0.5
			roads.add_clear([Vector4(c.x, c.y, c.z, 11.0)])
	print("[campaign] placed ", r.name, " at ", at, " (%.0f m from parent)" % Vector2(at.x - _parent_relay(r).pos.x, at.z - _parent_relay(r).pos.z).length())


## Ground towers: once the drone is near, sit the pad on the real terrain
## collision (highest of centre + corners, footing down past the lowest).
func _snap_tower(r) -> bool:
	var space = get_world_3d().direct_space_state
	var c: Vector3 = r.node.global_position
	var hs = []
	for o in [Vector2.ZERO, Vector2(1.9, 1.9), Vector2(-1.9, 1.9), Vector2(1.9, -1.9), Vector2(-1.9, -1.9)]:
		var y = Ground.ray_terrain(space, c.x + o.x, c.z + o.y, c.y + 40.0, c.y - 40.0)
		if is_nan(y):
			return false
		hs.append(y)
	var top = hs.max()
	if absf(top + 0.03 - c.y) > 0.02 or r.node.footing_depth < top - hs.min() + 1.5:
		r.node.global_position = Vector3(c.x, top + 0.03, c.z)
		r.node.set_footing(top - hs.min() + 2.0)
		r.base = r.node.global_position
		_update_tower_point(r)
	return true


func _spawn_beacon(pos: Vector3) -> Dictionary:
	var node = RelayBeacon.new()
	node.name = "relay_beacon"
	add_child(node)
	node.global_position = pos
	var r = _make_relay("beacon", "Beacon", "beacon", node.antenna_point(), BEACON_RANGE)
	r.respawn = pos + Vector3(0, 0.7, 0)
	r.node = node
	return r


# --- Signal model ------------------------------------------------------------------

func tier_mult() -> float:
	var v = VTX_TIERS[clampi(int(drone.inventory.get("vtx_tier", 0)), 0, VTX_TIERS.size() - 1)]
	var a = ANTENNA_TIERS[clampi(int(drone.inventory.get("antenna_tier", 0)), 0, ANTENNA_TIERS.size() - 1)]
	return v.mult * a.mult


## Range multiplier through hills/buildings; better antennas lose less.
func occluded_range() -> float:
	var a = ANTENNA_TIERS[clampi(int(drone.inventory.get("antenna_tier", 0)), 0, ANTENNA_TIERS.size() - 1)]
	return float(a.get("occluded", OCCLUDED_RANGE))

func depth_scale() -> float:
	return ANTENNA_TIERS[clampi(int(drone.inventory.get("antenna_tier", 0)), 0, ANTENNA_TIERS.size() - 1)].depth


## Effective range (m) of a relay for a drone at p, before terrain occlusion.
func relay_range(r, p: Vector3, mult: float, dscale: float) -> float:
	var rng = r.range * mult
	if r.depth:
		var depth = max(0.0, SURFACE_Y - p.y)
		rng /= 1.0 + depth / dscale
	elif r.kind == "beacon" and p.y < UNDERGROUND_Y:
		# features/hive: the alien city's deeper layers jam cheap video links.
		rng *= _hive_jam(p)
	return rng


var _hive_node = null
func _hive_jam(p: Vector3) -> float:
	if _hive_node == null or not is_instance_valid(_hive_node):
		_hive_node = get_tree().get_first_node_in_group("hive")
		if _hive_node == null:
			return 1.0
	return _hive_node.signal_jam(p) if _hive_node.has_method("signal_jam") else 1.0


## Dropping a beacon beside a closed hive signal lock says how it is going:
## two in range open it, and without this the pilot has no way to tell whether
## the one just dropped counted.
func _lock_progress(at: Vector3) -> void:
	if at.y > UNDERGROUND_Y:
		return
	if _hive_node == null or not is_instance_valid(_hive_node):
		_hive_node = get_tree().get_first_node_in_group("hive")
	if _hive_node == null or not _hive_node.has_method("beacon_lock_report"):
		return
	var msg = str(_hive_node.beacon_lock_report(at))
	if msg != "":
		world.message(msg)


func link_quality(r, p: Vector3, mult: float, dscale: float) -> float:
	var d = p - r.pos
	var k = r.up_k if d.y > 0.0 else r.down_k
	var dist = sqrt(d.x * d.x + d.z * d.z + d.y * d.y * k * k)
	var rng = relay_range(r, p, mult, dscale)
	if r == occl_relay:
		rng *= occl_factor
	var q = 1.0 - smoothstep(rng * FULL_SIGNAL_FRACTION, rng, dist)
	if r.depth and p.y < SURFACE_Y:
		q *= rock_factor(SURFACE_Y - p.y)
	return q


## How much of a surface relay's signal is left under `depth` metres of rock.
func rock_factor(depth: float) -> float:
	var rock = float(ANTENNA_TIERS[clampi(int(drone.inventory.get("antenna_tier", 0)), 0, ANTENNA_TIERS.size() - 1)].rock)
	return 1.0 - smoothstep(rock * ROCK_FADE, rock, depth)


## Gus's relay buoy at the Sinkhole (story step "shock_gate"): until it is
## jolted back to life, nothing carries video into the hive. Old saves that
## are past that step (or past the Queen) count as live.
const HiveLayoutC = preload("res://features/hive/hive_layout.gd")
const BUOY_DEAD_DEPTH := [6.0, 30.0]   # m below the crust: picture fades to snow over this
var _buoy_live_cache := false
var _buoy_t := 0.0
var _buoy_warned := false

## Why a beacon cannot go down here right now, or "" (pause_screen.gd shows
## it on the button too).
func beacon_blocked_reason() -> String:
	if drone == null or not is_instance_valid(drone):
		return ""
	var p = drone.global_position
	if p.y < HiveLayoutC.CRUST_TOP and HiveLayoutC.cavity_sdf(p) < 4.0 and not buoy_live():
		return "No beacon down here yet: it would relay to nothing until Gus's buoy at the Sinkhole rim is jolted with the Shock Pulse."
	return ""


func buoy_live() -> bool:
	if _buoy_live_cache:
		return true
	var now = Time.get_ticks_msec() / 1000.0
	if now < _buoy_t:
		return false
	_buoy_t = now + 1.0
	var bosses = get_tree().get_first_node_in_group("bosses")
	var story = get_tree().get_first_node_in_group("story")
	var live = false
	if bosses != null and bosses.has_method("gate_done") and bosses.gate_done("shock_gate"):
		live = true
	elif story != null and story.get("started") and (story.step_passed("shock_gate") or story.heart_down()):
		live = true
	_buoy_live_cache = live
	return live


## Once per dive below the crust with the buoy dead: say why the picture is
## going and what fixes it.
func _buoy_warning() -> void:
	var p = drone.global_position
	if p.y > HiveLayoutC.CRUST_TOP + 5.0:
		_buoy_warned = false
		return
	if _buoy_warned or p.y > HiveLayoutC.CRUST_TOP or buoy_live() or HiveLayoutC.cavity_sdf(p) > 4.0:
		return
	_buoy_warned = true
	var owns_shock = bool(drone.inventory.get("shock_pulse", false))
	if owns_shock:
		world.message("No video gets through this rock yet. Gus's relay buoy at the Sinkhole rim is dead: select the Shock Pulse and jolt it.")
	else:
		world.message("No video gets through this rock yet. Gus's relay buoy at the Sinkhole rim is dead, and it needs a jolt you don't have yet: deal with Sky Hog One over Main Street first.")


## How far into the hive's rock p is (0 at or above the crust, or outside
## the hive's tunnels and shafts).
func _under_depth(p: Vector3) -> float:
	if p.y >= HiveLayoutC.CRUST_TOP:
		return 0.0
	return HiveLayoutC.CRUST_TOP - p.y


func compute_signal() -> float:
	var p = drone.global_position
	var mult = tier_mult()
	var dscale = depth_scale()
	var best = 0.0
	best_relay = null
	# (Only inside the hive's shafts, tunnels and halls: low ground elsewhere
	# in the valley is not "underground".)
	var dead_buoy = p.y < HiveLayoutC.CRUST_TOP and not buoy_live() and HiveLayoutC.cavity_sdf(p) < 4.0
	for r in relays:
		if not r.active:
			continue
		if dead_buoy and r.kind == "beacon" and r.pos.y < HiveLayoutC.CRUST_TOP:
			continue   # beacons underground relay through the buoy
		var q = link_quality(r, p, mult, dscale)
		if dead_buoy:
			q *= 1.0 - smoothstep(BUOY_DEAD_DEPTH[0], BUOY_DEAD_DEPTH[1], _under_depth(p))
		if q > best:
			best = q
			best_relay = r
	# On an unrestored tower's pad its backup link keeps a weak picture, so a
	# signal dip can never failsafe you off the tower mid-repair.
	if best < PAD_LINK:
		for id in towers:
			if _in_repair_zone(towers[id], p):
				best = PAD_LINK
				best_relay = towers[id]
				break
	return best


func update_occlusion(delta):
	occl_factor = move_toward(occl_factor, occl_target, delta * 1.5)
	occl_timer -= delta
	if occl_timer > 0.0:
		return
	occl_timer = OCCLUSION_INTERVAL
	var r = best_relay
	if r == null:
		return
	var p = drone.global_position
	# Underground the depth term already covers the rock to a surface relay.
	if r.depth and p.y < SURFACE_Y:
		_set_occl(r, 1.0)
		return
	var to = r.pos
	var dir = to - p
	if dir.length() > OCCLUSION_MAX_RAY:
		to = p + dir.normalized() * OCCLUSION_MAX_RAY
	var q = PhysicsRayQueryParameters3D.create(p, to, 1)
	q.exclude = [drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	_set_occl(r, 1.0 if hit.is_empty() else occluded_range())


func _set_occl(r, target):
	if r != occl_relay:
		occl_relay = r
		occl_factor = 1.0
	occl_target = target


# --- Failsafe ------------------------------------------------------------------------

func update_failsafe(delta):
	if drone.dead:
		if fs_state != 0:
			_end_failsafe()
		lost_time = 0.0
		return
	match fs_state:
		0:
			if drone.is_paused() or drone.has_meta("ui_hold"):   # (features/pc: at a computer)
				return
			if signal_raw < LOST_THRESHOLD:
				lost_time += delta
			else:
				lost_time = max(0.0, lost_time - delta * 2.0)
			if lost_time >= FAILSAFE_DELAY:
				_start_failsafe()
		1:
			fs_timer -= delta
			if fs_timer <= 0.0:
				_respawn()
		2:
			fs_timer -= delta
			if fs_timer <= 0.0:
				_end_failsafe()


func _start_failsafe():
	print("[campaign] FAILSAFE at ", drone.global_position)
	fs_state = 1
	fs_timer = FAILSAFE_DROP_TIME
	fs_target = recovery_relay()
	fs_target_name = fs_target.name
	# Motors cut: the drone's own physics (motors, drag, damage) is paused
	# and the body just falls under gravity.
	drone.motor_thrust = 0.0
	drone.set_physics_process(false)
	drone.angular_velocity += Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4))
	world.message("FAILSAFE - video lost. Recovering at " + fs_target_name)


## True for relays on the ground: home, surface towers, dropped beacons.
## The city uplink, the floating Cloud Mast and the Sky City relay are not.
static func is_ground_relay(r) -> bool:
	if r == null:
		return false
	match r.kind:
		"home", "beacon":
			return true
		"tower":
			return r.get("tower_kind", "") == "ground"
	return false


## Where a failsafe recovers the drone: the last ground relay it had a good
## link through, else the nearest restored surface tower, else home. Always on
## the ground, so a lost link in (or on the way to) the Sky City never drops
## you back up there.
func recovery_relay() -> Dictionary:
	if last_ground_relay != null and last_ground_relay.active and is_ground_relay(last_ground_relay):
		return last_ground_relay
	var p = drone.global_position
	var best = home_relay
	var best_d = Vector2(p.x - home_relay.respawn.x, p.z - home_relay.respawn.z).length()
	for r in relays:
		if r.active and r.kind == "tower" and is_ground_relay(r) and r.placed:
			var d = Vector2(p.x - r.respawn.x, p.z - r.respawn.z).length()
			if d < best_d:
				best = r
				best_d = d
	return best


## The city link: true once the relay chain reaches the Sky City.
func city_linked() -> bool:
	for id in CITY_LINK_RELAYS:
		if towers.has(id) and towers[id].active:
			return true
	return false


## For tp_city.gd: may a cabin portal send the drone up to the Sky City?
## Outside the campaign (tutorial, other scenes) portals always work.
func city_portal_open() -> bool:
	if disabled:
		return true
	if not started:
		return false
	return city_linked() and mast_painted()


## The story asks for the Cloud Mast's markers to be painted before the cabin
## portals wake (the Glonk's call says the fireplaces are doors "now"; owner:
## wait till the markers are painted). No story running: no extra gate.
func mast_painted() -> bool:
	var bosses = get_tree().get_first_node_in_group("bosses")
	if bosses != null and bosses.has_method("gate_done") and bosses.gate_done("paint_mast"):
		return true
	var story = get_tree().get_first_node_in_group("story")
	if story == null or not story.get("started"):
		return true
	return story.step_passed("paint_mast") or story.heart_down()


func city_portal_locked_message() -> String:
	if city_linked() and not mast_painted():
		return "The portal is cold. Whoever is watching from above cannot see the Cloud Mast yet: paint its three marker panels first."
	return PORTAL_LOCKED_MSG


func _update_city_link():
	if hub_relay != null:
		hub_relay.active = city_linked()


func _respawn():
	if fs_target == null or not fs_target.active:
		fs_target = recovery_relay()
	var at = fs_target.respawn
	print("[campaign] respawn at ", fs_target.name, " ", at)
	drone.global_position = at
	drone.rotation = Vector3(0.0, drone.rotation.y, 0.0)
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.motor_thrust = 0.0
	drone.last_velocity = Vector3.ZERO
	drone.reset_physics_interpolation()
	# Hold it still a moment so the city / terrain under it can stream in.
	drone.freeze = true
	fs_state = 2
	fs_timer = RESPAWN_SETTLE
	lost_time = 0.0
	signal_raw = 1.0
	signal_value = 1.0


func _end_failsafe():
	if fs_state == 2:
		_snap_to_floor()
	drone.freeze = false
	drone.last_velocity = drone.linear_velocity
	drone.set_physics_process(true)
	fs_state = 0
	fs_timer = 0.0


## After a respawn: if the recovery point turned out to float above the real
## floor (city deck height guessed, terrain edited), set the drone down on it.
func _snap_to_floor():
	var p = drone.global_position
	var q = PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p + Vector3(0, -40, 0), 1)
	q.exclude = [drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and p.y - hit.position.y > 0.8:
		drone.global_position = hit.position + Vector3(0, 0.3, 0)
		drone.reset_physics_interpolation()


# --- Relays: placement, repair, beacons -------------------------------------------

func place_towers():
	var p = drone.global_position
	var space = get_world_3d().direct_space_state
	# Resolve one site per call (generator rays are not free).
	if not _sites_todo.is_empty():
		for r in _sites_todo:
			if _resolve_site(r):
				_sites_todo.erase(r)
				break
	_update_tower_top()
	for id in towers:
		var r = towers[id]
		if r.tower_kind == "ground":
			if r.placed and not r.snapped and Vector2(r.base.x - p.x, r.base.z - p.z).length() < SNAP_NEAR:
				r.snapped = _snap_tower(r)
			continue
		if r.placed or r.tower_kind != "sky":
			continue
		var base = r.base
		# Sky: the city deck only exists while the city is loaded.
		if p.distance_to(base) > 320.0:
			continue
		var q = PhysicsRayQueryParameters3D.create(base + Vector3(0, 80, 0), base + Vector3(0, -15, 0), 1)
		q.exclude = [drone.get_rid(), _pad_rid(r)]
		var hit = space.intersect_ray(q)
		var at = null
		if not hit.is_empty():
			at = hit.position
		else:
			r.tries += 1
			if r.tries >= SKY_PLACE_TRIES:
				at = base # floating pad fallback
		if at != null:
			_set_tower_at(r, at, 0.0)


## One-off: a crystal on the deck at the very top of Sutherlin's radio tower
## (drone.inventory[TOWER_TOP_KEY] once taken). Spawned when the drone is near.
const TOWER_TOP_KEY = "sutherlin_tower_top"
const TOWER_TOP_REWARD = 75
var _top_spawned = false

func _update_tower_top():
	if _top_spawned or not towers.has(TOWN_RELAY):
		return
	var r = towers[TOWN_RELAY]
	if not r.placed or not r.snapped or bool(drone.inventory.get(TOWER_TOP_KEY, false)):
		return
	var deck: Vector3 = r.node.deck_point()
	if drone.global_position.distance_to(deck) > 90.0 or not world.has_method("add_crystal_to_world"):
		return
	_top_spawned = true
	world.add_crystal_to_world(TOWER_TOP_REWARD, deck + Vector3(0.75, 0.4, 0.0))
	var crystal = world.get_child(world.get_child_count() - 1)
	if crystal is Area3D and "value" in crystal:
		crystal.scale = Vector3.ONE * 0.45
		var shatter = crystal.get_node_or_null("shatter_sound")
		if shatter:
			shatter.stop()
		crystal.body_entered.connect(_on_top_crystal)


func _on_top_crystal(body):
	if body != drone or bool(drone.inventory.get(TOWER_TOP_KEY, false)):
		return
	drone.inventory[TOWER_TOP_KEY] = true
	drone.save_game()
	world.message("Top of the Sutherlin Radio Tower: best view in town.")


func _pad_rid(r) -> RID:
	var pad = r.node.get_node_or_null("relay_pad")
	return pad.get_rid() if pad else RID()


func crystals_have() -> int:
	return int(drone.inventory.get("crystals", 0)) + int(drone.inventory.get("bank", 0))


func _in_repair_zone(r, p: Vector3) -> bool:
	if r.active or not r.placed:
		return false
	var pad = r.node.pad_top()
	var dy = p.y - pad.y
	return dy > -1.0 and dy < REPAIR_HEIGHT and Vector2(p.x - pad.x, p.z - pad.z).length() < REPAIR_RADIUS


## Hold [interact] in the zone to fill the bar. Progress is kept per tower and
## only drains slowly when you let go, leave the zone, or the video drops -
## nothing resets it outright. The cost is shown on the tower and in the
## prompt before you start, and it is only charged when the bar is full.
func update_repair(delta):
	var p = drone.global_position
	var prev = repair_tower
	repair_tower = null
	for id in towers:
		var r = towers[id]
		if _in_repair_zone(r, p):
			repair_tower = r
			break
	for id in towers:
		var r = towers[id]
		if r != repair_tower and r.repair_progress > 0.0:
			r.repair_progress = max(0.0, r.repair_progress - delta * REPAIR_AWAY_DECAY)
	if repair_note_time > 0.0:
		repair_note_time -= delta
	if repair_tower != prev:
		if repair_tower != null:
			repair_cost = repair_tower.cost
			repair_affordable = repair_cost <= 0 or has_crystals(repair_cost)
			repair_zone_changed.emit(repair_tower.name, repair_cost, repair_affordable)
		else:
			repair_zone_changed.emit("", 0, true)
	if repair_tower == null:
		repair_hold = 0.0
		repair_lock = ""
		return
	var r = repair_tower
	repair_cost = r.cost
	repair_affordable = r.cost <= 0 or has_crystals(r.cost)
	repair_lock = relay_lock_reason(r.id)
	var holding = Input.is_action_pressed("interact") and fs_state == 0 and not drone.dead and repair_lock == ""
	if holding and not repair_affordable:
		if repair_note_time <= 0.0:
			repair_note = "Sorry - %s needs %d crystals to repair and you have %d. Collect more and come back!" % [r.name, r.cost, crystals_have()]
			repair_note_time = 3.0
			repair_refused.emit(r.name, r.cost, crystals_have())
		holding = false
	if holding:
		r.repair_progress += delta
	else:
		r.repair_progress = max(0.0, r.repair_progress - delta * REPAIR_DECAY)
	repair_hold = r.repair_progress
	if r.repair_progress >= REPAIR_HOLD:
		r.repair_progress = 0.0
		repair_hold = 0.0
		if r.cost > 0:
			charge_crystals(r.cost)
		restore_relay(r)
		repair_tower = null
		repair_zone_changed.emit("", 0, true)


## Anything in group "relay_locks" may refuse a repair for now: its
## relay_lock_reason(relay_id) returns the text to show on the pad instead of
## the repair prompt ("" = go ahead). Only asked while the pilot is on the pad
## of a relay that is still down, so a relay that is already up is never
## affected.
func relay_lock_reason(id: String) -> String:
	for n in get_tree().get_nodes_in_group("relay_locks"):
		if n.has_method("relay_lock_reason"):
			var why = str(n.relay_lock_reason(id))
			if why != "":
				return why
	return ""


func restore_relay(r):
	r.active = true
	if r.cost > 0:
		world.message("%s restored for %d crystals." % [r.name, r.cost])
	r.node.set_restored(true)
	_update_city_link()
	if not (r.id in drone.inventory["relays_restored"]):
		drone.inventory["relays_restored"].append(r.id)
	drone.add_power(100)
	drone.save_game()
	print("[campaign] restored ", r.name)
	if r.cost <= 0:
		world.message(r.name + " restored! Video coverage extended.")
	hud.banner("RELAY ONLINE", r.name + " - coverage extended")
	check_objectives()


func has_crystals(n) -> bool:
	return int(drone.inventory.get("crystals", 0)) + int(drone.inventory.get("bank", 0)) >= n


## Same order as the shop: carried crystals first, then the bank.
func charge_crystals(n):
	var carried = int(drone.inventory.get("crystals", 0))
	if n <= carried:
		drone.inventory["crystals"] = carried - n
		return
	drone.inventory["crystals"] = 0
	drone.inventory["bank"] = int(drone.inventory.get("bank", 0)) - (n - carried)


## Dropped from the pause menu ("Drop relay beacon"), the same everywhere:
## on the surface, in town and underground. (No key: [interact] belongs to
## NPCs, ducks and relay repairs.) `_from_menu` is kept for the caller.
func try_drop_beacon(_from_menu := true):
	var p = drone.global_position
	if drone.dead or drone.is_paused():
		return
	if fs_state != 0:
		world.message("Too late for a beacon: the failsafe already has the drone. Drop one while the picture is still breaking up.")
		return
	if repair_tower != null:
		world.message("Finish the relay repair first, then drop a beacon.")
		return
	if beacon_blocked_reason() != "":
		world.message(beacon_blocked_reason())
		return
	var inv = drone.inventory
	if int(inv["relay_beacon"]) <= 0:
		world.message("No relay beacons left. Gus sells them at Umpqua Hobby & Drone, by the home pad.")
		return
	if inv["relay_beacons_placed"].size() >= BEACON_MAX:
		world.message("Beacon network full (%d)." % BEACON_MAX)
		return
	var deep = p.y < UNDERGROUND_Y
	var spacing = BEACON_MIN_SPACING_DEEP if deep else BEACON_MIN_SPACING
	for r in relays:
		if r.kind == "beacon" and r.node.global_position.distance_to(p) < spacing:
			world.message("Too close to another beacon - spread them out.")
			return
	var at = p
	# It falls to whatever is below: a beacon never hangs in the air. Deep in
	# the hive the drop is capped so it cannot vanish down the next shaft.
	var reach = BEACON_DROP_MAX if deep else 600.0
	var q = PhysicsRayQueryParameters3D.create(p, p + Vector3(0, -reach, 0), 1)
	q.exclude = [drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() and deep:
		# A tall hall: let it fall the whole way, so long as it stays on the
		# hive layer it was dropped in (anything further is the next shaft).
		var HL = load("res://features/hive/hive_layout.gd")
		q = PhysicsRayQueryParameters3D.create(p, p + Vector3(0, -600, 0), 1)
		q.exclude = [drone.get_rid()]
		hit = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and HL.layer_of(hit.position) != HL.layer_of(p):
			hit = {}
	if not hit.is_empty():
		at = hit.position
	place_beacon(at)
	_lock_progress(at)
	if last_relay != null and is_instance_valid(last_relay.node) and last_relay.node.has_method("drop_from"):
		last_relay.node.drop_from(p)


func place_beacon(at: Vector3):
	var inv = drone.inventory
	inv["relay_beacon"] = int(inv["relay_beacon"]) - 1
	inv["relay_beacons_placed"].append([snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)])
	var r = _spawn_beacon(at)
	last_relay = r
	last_ground_relay = r
	drone.save_game()
	print("[campaign] beacon placed at ", at)
	if int(inv["relay_beacon"]) <= 0:
		world.message("Relay beacon placed. That was your last one: Gus sells more at Umpqua Hobby & Drone, by the home pad.")
	else:
		world.message("Relay beacon placed (%d left)." % int(inv["relay_beacon"]))
	check_objectives()


func underground_beacons() -> int:
	var n = 0
	for p in drone.inventory["relay_beacons_placed"]:
		if p is Array and p.size() == 3 and float(p[1]) < UNDERGROUND_Y:
			n += 1
	return n


# --- Objectives -------------------------------------------------------------------

func step() -> int:
	return int(drone.inventory.get("campaign_step", 0))


func objective_done(id) -> bool:
	var inv = drone.inventory
	match id:
		"learn":
			return false # driven by update_learn()
		"meadow_relay":
			return "meadow_ridge" in inv["relays_restored"]
		"antenna":
			return int(inv.get("vtx_tier", 0)) > 0 or int(inv.get("antenna_tier", 0)) > 0
		"caves":
			return underground_beacons() >= 2
		"sky_relay":
			return "sky_city" in inv["relays_restored"]
		"mothership":
			return bool(inv.get("campaign_boss_defeated", false))
	return false


func check_objectives():
	while step() < OBJECTIVES.size() and objective_done(OBJECTIVES[step()].id):
		complete_objective()
	check_region_objectives()


# --- Regions track (parallel, any order) -------------------------------------------

func regions_node():
	return get_tree().get_first_node_in_group("regions")


func region_objective_done(o: Dictionary) -> bool:
	if o.has("relays"):
		for id in o.relays:
			if not (id in drone.inventory["relays_restored"]):
				return false
		return true
	var rn = regions_node()
	return rn != null and rn.has_method("region_progress") and rn.region_progress(o.id)


func check_region_objectives():
	var inv = drone.inventory
	if not (inv.get("region_objectives") is Array):
		inv["region_objectives"] = []
	for o in REGION_OBJECTIVES:
		if o.id in inv["region_objectives"] or not region_objective_done(o):
			continue
		inv["region_objectives"].append(o.id)
		inv["crystals"] = int(inv.get("crystals", 0)) + o.reward
		drone.save_game()
		print("[campaign] REGION OBJECTIVE COMPLETE: ", o.id)
		hud.banner("REGION OBJECTIVE COMPLETE", "%s   +%d crystals" % [o.title, o.reward])


## The next unfinished Regions-track step (preferring `region`), or null.
func next_region_objective(region := ""):
	var done = drone.inventory.get("region_objectives", [])
	var first = null
	for o in REGION_OBJECTIVES:
		if o.id in done:
			continue
		if region == "" or o.region == region:
			return o
		if first == null:
			first = o
	return first


## Tracker line for a Regions-track step: [title, detail, target or null].
func region_objective_detail(o: Dictionary) -> Array:
	var target = null
	var detail = ""
	if o.has("relays"):
		for id in o.relays:
			if not (id in drone.inventory["relays_restored"]):
				var r = towers[id]
				target = r.node.global_position
				detail = "%s: %s - hold [interact] on its pad (%d crystals)" % [r.name, _dist_text(target), r.cost]
				break
	else:
		var rn = regions_node()
		if rn != null and rn.has_method("objective_hint"):
			var h = rn.objective_hint(o.id)
			detail = h.get("text", "")
			target = h.get("target")
			if target != null:
				detail += "  (%s)" % _dist_text(target)
	return [o.title, detail, target]


func complete_objective():
	var o = OBJECTIVES[step()]
	var inv = drone.inventory
	inv["crystals"] = int(inv.get("crystals", 0)) + o.reward
	var sub = "%s   +%d crystals" % [o.title, o.reward]
	if o.id == "antenna":
		inv["relay_beacon"] = int(inv["relay_beacon"]) + BEACON_GIFT
		sub += "   +%d relay beacons" % BEACON_GIFT
	inv["campaign_step"] = step() + 1
	drone.save_game()
	print("[campaign] OBJECTIVE COMPLETE: ", o.id, " -> step ", step())
	hud.banner("OBJECTIVE COMPLETE", sub)
	if step() < OBJECTIVES.size():
		world.message("New objective: " + OBJECTIVES[step()].title)
	else:
		hud.banner("CAMPAIGN COMPLETE", "The skies are yours. Keep flying!")


func update_learn(delta):
	if step() != 0 or fs_state != 0:
		return
	var pad = world.spawn.global_position
	var p = drone.global_position
	var flat = Vector2(p.x - pad.x, p.z - pad.z).length()
	var grounded = drone.touching_ground()
	if learn_hover < LEARN_HOVER_TIME:
		var height = p.y - pad.y
		if not grounded and flat < 30.0 and height > 0.3 and height < 20.0 and drone.linear_velocity.length() < 3.0:
			learn_hover += delta
			if learn_hover >= LEARN_HOVER_TIME:
				print("[campaign] hover done")
	elif grounded and flat < 3.0 and abs(p.y - pad.y) < 2.0 and drone.linear_velocity.length() < 0.8:
		complete_objective()


func update_boss():
	var inv = drone.inventory
	var b = world.get("boss_life")
	if b != null:
		if b > 0:
			boss_seen_alive = true
		elif boss_seen_alive:
			_boss_killed()
	elif last_boss_life != null and last_boss_life <= 0 and boss_seen_alive:
		_boss_killed()
	last_boss_life = b
	var ufos = world.get("ufos")
	if ufos:
		for u in ufos.get_children():
			_connect_boss_signal(u)
			if boss_seen_alive and u.get("dead") == true:
				_boss_killed()


func _connect_boss_signal(n):
	var sig = ADAPTER.boss_defeated_signal
	if n == null or connected_signals.has(n.get_instance_id()) or not n.has_signal(sig):
		return
	connected_signals[n.get_instance_id()] = true
	n.connect(sig, _on_boss_defeated_signal)


func _on_boss_defeated_signal(_a = null, _b = null):
	boss_seen_alive = true
	_boss_killed()


func _boss_killed():
	boss_seen_alive = false
	if bool(drone.inventory.get("campaign_boss_defeated", false)):
		return
	print("[campaign] Mothership defeated")
	drone.inventory["campaign_boss_defeated"] = true
	drone.save_game()
	check_objectives()


# --- Side tallies ---------------------------------------------------------------

static func tally(v) -> int:
	if v == null:
		return 0
	if v is bool:
		return 1 if v else 0
	if v is int or v is float:
		return int(v)
	if v is Array:
		return v.size()
	if v is Dictionary:
		var n = 0
		for k in v:
			var e = v[k]
			if e is Dictionary:
				if e.get("best") != null or (not e.has("best") and not e.is_empty()):
					n += 1
			elif e != null and e != false:
				n += 1
		return n
	return 0


func side_tallies() -> Array:
	var out = []
	for id in ADAPTER.tallies:
		var a = ADAPTER.tallies[id]
		var n = tally(drone.inventory.get(a.key))
		out.append([a.label, n, a.of])
	return out


# --- Main loops ----------------------------------------------------------------------

func _physics_process(delta):
	if disabled:
		return
	if not started:
		try_start()
		return
	if not is_instance_valid(drone):
		return
	signal_raw = compute_signal()
	_buoy_warning()
	update_occlusion(delta)
	if signal_raw >= GOOD_LINK and best_relay != null and fs_state == 0:
		last_relay = best_relay
		if is_ground_relay(best_relay):
			last_ground_relay = best_relay
	if fs_state == 0:
		signal_value = lerp(signal_value, signal_raw, 1.0 - exp(-delta * SIGNAL_SMOOTH))
	else:
		signal_value = 0.0 if fs_state == 1 else signal_raw
	update_failsafe(delta)
	update_repair(delta)
	update_learn(delta)
	place_timer -= delta
	if place_timer <= 0.0:
		place_timer = PLACE_INTERVAL
		place_towers()
	check_timer -= delta
	if check_timer <= 0.0:
		check_timer = 0.25
		update_boss()
		check_objectives()


func _unhandled_input(event):
	if not started:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_J:
		toggle_journal()
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_RIGHT_STICK:
		toggle_journal()


## [J] / R3: the pause menu's Journal page (features/journal), where a side
## quest can be tracked. The old in-flight panel is the fallback for worlds
## without the pause menu's page.
func toggle_journal():
	var ps = get_parent().get_node_or_null("pause_screen") if get_parent() else null
	if ps != null and ps.has_method("open_journal") and not hud.journal_open:
		ps.open_journal(true)
		return
	hud.set_journal_open(not hud.journal_open)
	if hud.journal_open:
		hud.set_journal_text(journal_bbcode())


func _process(delta):
	if not started or not is_instance_valid(drone):
		return
	# Static every frame (cheap: one uniform); text at 10 Hz.
	var lossy = 1.0 - signal_value
	var intensity = clamp(pow(lossy, 1.4) * 1.05, 0.0, 1.0)
	if drone.is_paused():
		intensity = 0.0 # the pause menu sits under the static layer
	elif fs_state == 1:
		intensity = 1.0
	elif fs_state == 2:
		intensity = fs_timer / RESPAWN_SETTLE
	if fs_state == 0 and not drone.is_paused():
		intensity = maxf(intensity, clampf(extra_static, 0.0, EXTRA_STATIC_MAX))
	var heard = intensity
	if fs_state == 0 and not drone.is_paused():
		intensity = maxf(intensity, clampf(hum_snow, 0.0, HUM_SNOW_MAX))
	hud.set_static(intensity, heard)
	ui_timer -= delta
	if ui_timer > 0.0:
		return
	ui_timer = 0.1
	_refresh_ui()


func _refresh_ui():
	var link = best_relay.name if best_relay != null and signal_raw > 0.0 and fs_state != 1 else "NO LINK"
	link += "  " + VTX_TIERS[clampi(int(drone.inventory["vtx_tier"]), 0, 3)].name
	hud.set_signal(signal_value, link, lost_time, fs_state, fs_target_name)

	# Objective tracker
	var s = step()
	var target = null
	if s >= OBJECTIVES.size():
		hud.set_objective("ALL OBJECTIVES COMPLETE", "Free flight", "Restore every relay and find every secret.")
	else:
		var o = OBJECTIVES[s]
		var detail = ""
		match o.id:
			"learn":
				if learn_hover < LEARN_HOVER_TIME:
					detail = "Hover near the pad: %.1f / %.0f s" % [learn_hover, LEARN_HOVER_TIME]
				else:
					detail = "Now land back on the home pad"
					target = world.spawn.global_position
			"meadow_relay":
				target = towers["meadow_ridge"].node.global_position
				detail = "%s - hold [interact] on its pad" % _dist_text(target)
			"antenna":
				detail = "Umpqua Hobby & Drone by the pad - buy a Video Transmitter or Antenna upgrade"
				var shop = get_tree().get_first_node_in_group("hobby_shop")
				if shop and shop.has_method("counter_position") and shop.counter_position() != Vector3.ZERO and drone.global_position.y < 300.0:
					target = shop.counter_position()
			"caves":
				detail = "Beacons underground: %d / 2   (carrying %d)" % [underground_beacons(), int(drone.inventory["relay_beacon"])]
			"sky_relay":
				target = towers["sky_city"].node.global_position
				detail = _dist_text(target) + " - west end of the city"
				if drone.global_position.y < 300.0:
					if city_linked():
						detail = "Take a log-cabin portal up to the Sky City"
						target = null
					else:
						target = towers["cloud_mast"].node.global_position
						detail = "Restore the Cloud Mast first: %s" % _dist_text(target)
			"mothership":
				detail = "Climb above 750 m and destroy it"
				if world.get("boss_max_life") != null and world.get("boss_life") != null:
					detail = "Mothership hull: %d%%" % int(100.0 * world.boss_life / max(1.0, world.boss_max_life))
		hud.set_objective("OBJECTIVE %d/%d" % [s + 1, OBJECTIVES.size()], o.title, detail)
	hud.set_arrow(_arrow_to(target))

	var parts = []
	for t in side_tallies():
		if t[1] > 0 or t[2] > 0:
			parts.append("%s %d%s" % [t[0], t[1], ("/%d" % t[2]) if t[2] > 0 else ""])
	hud.set_side("  ·  ".join(parts))

	# Prompts
	if repair_note_time > 0.0:
		hud.set_prompt(repair_note)
	elif repair_tower != null:
		if repair_lock != "":
			hud.set_prompt(repair_lock)
		elif repair_tower.cost <= 0:
			hud.set_prompt("Hold [interact] to restore %s" % repair_tower.name, repair_hold / REPAIR_HOLD)
		elif repair_affordable:
			hud.set_prompt("Hold [interact] to restore %s - costs %d crystals (you have %d)" % [repair_tower.name, repair_tower.cost, crystals_have()], repair_hold / REPAIR_HOLD)
		else:
			hud.set_prompt("%s: repair costs %d crystals - you have %d. Come back with more!" % [repair_tower.name, repair_tower.cost, crystals_have()])
	else:
		hud.set_prompt(_weak_hint(0.1))
	if hud.journal_open:
		hud.set_journal_text(journal_bbcode())


# --- Weak-signal hint: how to extend the video where no tower reaches ---------------
const WEAK_HINT_SIGNAL = 0.4    # the picture is visibly snowy below this
const WEAK_HINT_SHOW = 7.0      # seconds on screen
const WEAK_HINT_AGAIN = 90.0    # ... and not again for this long
const TOWN_RELAY = "sutherlin_tower"
var _weak_t = 0.0               # seconds the current hint stays up
var _weak_cool = 0.0
var _weak_text = ""
var _weak_once = {}             # zone -> the "you carry none" hint was shown this session
var _town_node = null


## True if the drone is inside Sutherlin's town limits (features/town).
func in_town() -> bool:
	if _town_node == null or not is_instance_valid(_town_node):
		_town_node = get_tree().get_first_node_in_group("town")
		if _town_node == null:
			return false
	if not _town_node.has_method("in_town"):
		return false
	var p = drone.global_position
	return p.y > SURFACE_Y and _town_node.in_town(Vector2(p.x, p.z))


## The prompt line when the video turns to snow underground or in Sutherlin:
## how to drop a relay beacon (pause menu), where to buy one, or, in town
## with its radio tower still dark, that the tower is what is missing.
## Shown for a few seconds, then not again for a while; the "you carry none"
## variant once a session per place. "" when there is nothing to say.
func _weak_hint(dt: float) -> String:
	_weak_cool = maxf(_weak_cool - dt, 0.0)
	if _weak_t > 0.0:
		_weak_t -= dt
		# Gone once the picture is back or the pilot is down.
		if signal_value > 0.75 or fs_state != 0:
			_weak_t = 0.0
		return _weak_text if _weak_t > 0.0 else ""
	if _weak_cool > 0.0 or fs_state != 0 or drone.dead or signal_value >= WEAK_HINT_SIGNAL:
		return ""
	var under = drone.global_position.y < SURFACE_Y
	var town = not under and in_town()
	if not under and not town:
		return ""
	var n = int(drone.inventory["relay_beacon"])
	var text = ""
	if town and towers.has(TOWN_RELAY) and not towers[TOWN_RELAY].active:
		if _weak_once.has("tower"):
			return ""
		_weak_once["tower"] = true
		text = "Weak video: Sutherlin's radio tower is off the air. Restore it at the north edge of town (%d crystals)." % towers[TOWN_RELAY].cost
	elif n > 0:
		text = "Weak video: pause and select Drop relay beacon (you carry %d)." % n
	else:
		var zone = "under" if under else "town"
		if _weak_once.has(zone):
			return ""
		_weak_once[zone] = true
		text = "Weak video, and no relay beacons left: Gus sells them at Umpqua Hobby & Drone, by the home pad. To drop one, pause and select Drop relay beacon."
	_weak_text = text
	_weak_t = WEAK_HINT_SHOW
	_weak_cool = WEAK_HINT_SHOW + WEAK_HINT_AGAIN
	return text


func _dist_text(target: Vector3) -> String:
	return "%d m" % int(drone.global_position.distance_to(target))


func _arrow_to(target):
	if target == null:
		return null
	var cam = get_viewport().get_camera_3d()
	var basis = cam.global_transform.basis if cam else drone.global_transform.basis
	var fwd = -basis.z
	var to = target - drone.global_position
	var a = atan2(fwd.x, fwd.z)
	var b = atan2(to.x, to.z)
	return wrapf(a - b, -PI, PI)


func journal_bbcode() -> String:
	var inv = drone.inventory
	var lines = ["[center][b][color=#ffd24d]PILOT'S JOURNAL[/color][/b][/center]", ""]
	lines.append("[b]Objectives[/b]")
	for i in OBJECTIVES.size():
		var o = OBJECTIVES[i]
		if i < step():
			lines.append("[color=#66ff88]  [x] %s[/color]  [color=#889999](+%d)[/color]" % [o.title, o.reward])
		elif i == step():
			lines.append("[color=#ffd24d]  >  %s[/color]  [color=#889999](+%d)[/color]" % [o.title, o.reward])
			lines.append("[color=#c8d0d8]      %s[/color]" % o.desc)
		else:
			lines.append("[color=#667077]  -  ???[/color]")
	lines.append("")
	lines.append("[b]Regions[/b]  [color=#889999](any order)[/color]")
	var rdone = inv.get("region_objectives", [])
	var shown_next = false
	for o in REGION_OBJECTIVES:
		if o.id in rdone:
			lines.append("[color=#66ff88]  [x] %s[/color]  [color=#889999](+%d)[/color]" % [o.title, o.reward])
		else:
			lines.append("[color=#ffd24d]  >  %s[/color]  [color=#889999](+%d)[/color]" % [o.title, o.reward])
			if not shown_next:
				lines.append("[color=#c8d0d8]      %s[/color]" % o.desc)
				shown_next = true
	var rn = regions_node()
	if rn != null and rn.has_method("journal_lines"):
		lines.append_array(rn.journal_lines())
	lines.append("")
	var mult = tier_mult()
	var vt = clampi(int(inv["vtx_tier"]), 0, 3)
	var at = clampi(int(inv["antenna_tier"]), 0, 2)
	lines.append("[b]Video link[/b]")
	lines.append("  VTX: %s (tier %d/3)    Antenna: %s (tier %d/2)" % [VTX_TIERS[vt].name, vt, ANTENNA_TIERS[at].name, at])
	lines.append("  Home base range: %d m   (halved %d m below the surface)" % [int(HOME_RANGE * mult), int(depth_scale())])
	lines.append("  Upgrades: Video Transmitter and Antenna, at the shop.")
	lines.append("  Sky City link: %s" % ("[color=#66ff88]ONLINE[/color]" if city_linked() else "[color=#ff6655]OFFLINE[/color] - restore the Cloud Mast relay"))
	lines.append("")
	lines.append("[b]Relays[/b]")
	for t in TOWERS:
		var r = towers[t.id]
		var state = "[color=#66ff88]ONLINE[/color]" if r.active else ("[color=#ff6655]OFFLINE[/color]" + ((" - repair %d crystals" % r.cost) if r.cost > 0 else ""))
		lines.append("  %s: %s   [color=#889999]%d m away[/color]" % [t.name, state, int(drone.global_position.distance_to(r.node.global_position))])
	lines.append("  Beacons placed: %d (%d underground)   Carrying: %d" % [inv["relay_beacons_placed"].size(), underground_beacons(), int(inv["relay_beacon"])])
	lines.append("")
	lines.append("[b]Side activities[/b]")
	var parts = []
	for tl in side_tallies():
		parts.append("%s: %d%s" % [tl[0], tl[1], ("/%d" % tl[2]) if tl[2] > 0 else ""])
	lines.append("  " + "    ".join(parts))
	lines.append("")
	# Hook: extra journal sections (features/quests "Side stories"). Any node in
	# group "journal_section" with journal_bbcode() -> String adds a block here.
	for sec in get_tree().get_nodes_in_group("journal_section"):
		if sec != self and sec.has_method("journal_bbcode"):
			var block = str(sec.journal_bbcode())
			if block != "":
				lines.append(block)
				lines.append("")
	lines.append("[color=#889999][font_size=16]Lose video for %.1f s and the drone failsafes: it drops and is recovered on the ground at the last ground relay you had a good link to. You keep your crystals.  [J] / R3 closes.[/font_size][/color]" % FAILSAFE_DELAY)
	return "\n".join(lines)
