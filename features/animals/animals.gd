extends Node3D
## Living layer for Drone Adventure: the Umpqua valley's wildlife.
## Spawns animals around the drone (habitat-aware, time-sliced), despawns
## them when far, and caps counts. Everything is code-built (merged primitive
## meshes, MultiMeshes animated in a shared vertex shader, no physics bodies),
## so nothing costs much. Each animal carries a gun-only hitbox
## (reactions.gd -> features/wanted/airsoft_body.gd, collision layer 11): the
## drone flies through, airsoft rounds land and every species answers back
## in its own way (see each script's header; nothing is ever hurt).
##
##   birds   - boid flocks that scatter when buzzed; fly with them for a reward
##   rabbits - graze, notice you, hop away (sneak up slowly to get close)
##   deer    - Columbian black-tailed deer: same, bigger and warier
##   cat     - stalks low-flying drones, wiggles + "!" before pouncing;
##             a hit bats you and knocks some crystals loose (recoverable)
##   ducks   - a mother duck has lost her ducklings; lead them home for a reward
##   eagle   - bald eagle soaring on thermals near the river; ride its wing
##             (raptor.gd)
##   osprey  - soars over deep water, hovers (tell), dives and grabs a fish;
##             be close for a slow-motion catch; ride its wing too (raptor.gd)
##   salmon  - riffles on the deep river where the season's run leaps; skim
##             low past a leaping fish for "Salmon run!" (salmon_riffle.gd)
##   elk     - Roosevelt elk herd at a meadow/forest edge: bull bugles, calves
##             follow cows; don't spook them; hover 10-25 m for a photo
##             (elk_herd.gd)
##   turkey  - strutting, gobbling flock in the oak savanna; runs, and
##             flutter-flies when buzzed (turkey_flock.gd)
##   bear    - black bear at the forest edge; stands up and huffs when you are
##             close (tell), a scripted upward knock if you crowd it; back off
##             for a reward (bear.gd)
##   cow     - a few Hereford cattle in open pasture, Duchess among them.
##             Unimpressed (cow_herd.gd)
##
## Hidden one-offs (field_guide.gd SECRETS): the white stag (a rare deer
## spawn), the fishing bear (a bear spawn on the bank by a salmon riffle),
## the roof cat (kind "roofcat": a cat on a roof watching the flocks), the
## turkey hen that adopts you, Duchess's lick.
##
## Habitat comes from features/terrain/terrain_query.gd (surface-function
## samples, no streaming needed): river species walk down the d_river
## gradient to a channel and check its depth; ground species need a dry spot
## (WATER_MARGIN / per-kind margins) with the right "forest" mask value.
## One candidate is tested every WILD_TICK, so the cost is spread out.
##
## Field guide (field_guide.gd): species seen and interactions completed,
## saved in drone.inventory["wildlife"] = {"species": {id: unix time},
## "done": {interaction id: count}}. Rewards: rewards.gd (all amounts).
## Toasts / banners go to the unified HUD (group "ui_hud"); the photo and
## "on the wing" progress use its set_prompt("wildlife", text, progress).
##
## HUD / journal contract: this node is in group "wildlife" and offers
##   get_status() -> Dictionary
##     "species_found": int, "species_total": int
##     "interactions_done": int (distinct), "interactions_total": int
##     "species": Array of {"id", "name", "found": bool, "note": String}
##     "interactions": Array of {"id", "title", "species", "count": int,
##                     "crystals": int (first-time reward)}
##     "nearby": Array (closest first, max 6) of {"kind", "species", "name",
##               "distance": float, "position": Vector3}
##     "activity": {} or {"id", "title", "progress": 0..1} (photo / wing)
##     "season": String, the salmon run on the river this month
##     "last": String, the last sighting or interaction ("" = none yet)
##   journal_bbcode() -> String     a ready-made field guide page
##   field_guide() -> FieldGuide    (discover(id), complete(id, text), ...)

const Flock = preload("res://features/animals/flock.gd")
const Grazer = preload("res://features/animals/grazer.gd")
const Cat = preload("res://features/animals/cat.gd")
const DuckFamily = preload("res://features/animals/duck_family.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
const Raptor = preload("res://features/animals/raptor.gd")
const SalmonRiffle = preload("res://features/animals/salmon_riffle.gd")
const ElkHerd = preload("res://features/animals/elk_herd.gd")
const TurkeyFlock = preload("res://features/animals/turkey_flock.gd")
const Bear = preload("res://features/animals/bear.gd")
const CowHerd = preload("res://features/animals/cow_herd.gd")
const React = preload("res://features/animals/reactions.gd")
const FieldGuide = preload("res://features/animals/field_guide.gd")
const WildAudio = preload("res://features/animals/wild_audio.gd")
const Rewards = preload("res://features/animals/rewards.gd")

## Ground animals never spawn in the river or this close to its water's edge
## (ducks may swim, birds fly over it).
const WATER_MARGIN := 6.0   # > the +-3 m group scatter
const WATER_OK := ["flock", "ducks"]
## ... nor on a road (the traffic drives straight through them): single
## animals and small groups this far from the travelled way, herds further.
const ROAD_MARGIN := 4.5
const HERD_ROAD_MARGIN := 10.0
const HERD_BUILDING_MARGIN := 10.0
const WILD_TICK := 0.25
const DEEP_Y := -49.3       # river bed below this = a full river, not a creek

const SURFACE_MIN_Y := -99.0
const SURFACE_MAX_Y := 200.0
const TICK := 0.75

## kind -> spawn rules. "max" counts animals (a group of 3 rabbits counts 3).
var rules := {
	"flock":  {"max": 2, "min_d": 45.0, "max_d": 80.0, "despawn": 170.0, "cooldown": 0.0},
	"rabbit": {"max": 6, "min_d": 22.0, "max_d": 55.0, "despawn": 110.0, "cooldown": 0.0},
	"deer":   {"max": 3, "min_d": 40.0, "max_d": 75.0, "despawn": 150.0, "cooldown": 0.0},
	"cat":    {"max": 1, "min_d": 22.0, "max_d": 40.0, "despawn": 90.0, "cooldown": 45.0},
	"ducks":  {"max": 1, "min_d": 30.0, "max_d": 55.0, "despawn": 220.0, "cooldown": 150.0},
	# Umpqua wildlife: "max" counts groups (a herd is one), placed by habitat.
	"eagle":  {"max": 1, "min_d": 60.0, "max_d": 200.0, "despawn": 420.0, "cooldown": 30.0, "habitat": "eagle"},
	"osprey": {"max": 1, "min_d": 50.0, "max_d": 180.0, "despawn": 380.0, "cooldown": 30.0, "habitat": "osprey"},
	"salmon": {"max": 2, "min_d": 25.0, "max_d": 140.0, "despawn": 220.0, "cooldown": 0.0, "habitat": "salmon"},
	"elk":    {"max": 1, "min_d": 70.0, "max_d": 300.0, "despawn": 450.0, "cooldown": 60.0, "habitat": "elk"},
	"turkey": {"max": 1, "min_d": 40.0, "max_d": 120.0, "despawn": 230.0, "cooldown": 30.0, "habitat": "turkey"},
	"bear":   {"max": 1, "min_d": 60.0, "max_d": 280.0, "despawn": 380.0, "cooldown": 150.0, "habitat": "bear"},
	"cow":    {"max": 1, "min_d": 55.0, "max_d": 200.0, "despawn": 300.0, "cooldown": 90.0, "habitat": "cow"},
	"roofcat": {"max": 1, "min_d": 14.0, "max_d": 45.0, "despawn": 130.0, "cooldown": 240.0, "habitat": "roof"},
}

const WHITE_STAG_CHANCE := 0.06     # per deer group
const FISHING_BEAR_CHANCE := 0.5    # per bear spawn attempt while a riffle is live
const ROOF_MIN_HEIGHT := 2.2        # a "roof": this far above the terrain

## Only accept VoxelLodTerrain hits as ground (keeps rabbits off roofs and
## out of other features' rooms). The smoke test turns this off.
var require_terrain := true
var enabled := true

var world: Node = null
var drone: Node3D = null
var live := {}          # kind -> Array[Node3D]
var cooldowns := {}     # kind -> seconds left
var _tick := 0.0
var _msg_cooldown := 0.0
var _intro_done := {}
var guide: FieldGuide
var ui: Node = null
var _wild_tick := 0.0
var _wild_i := 0
var _act := {}               # current HUD activity {id, title, progress, owner}
var _slowmo := false
var _flash: CanvasLayer = null
var _shutter: AudioStreamPlayer = null


func _ready() -> void:
	add_to_group("wildlife")
	guide = FieldGuide.new(self)
	WildAudio.prewarm()
	for k in rules:
		live[k] = []
		cooldowns[k] = 0.0
	# Cat and ducks show up a little later so the first minute isn't crowded.
	cooldowns["cat"] = 20.0
	cooldowns["ducks"] = 8.0
	cooldowns["osprey"] = 4.0
	cooldowns["turkey"] = 2.0
	cooldowns["elk"] = 5.0
	cooldowns["bear"] = 40.0
	cooldowns["cow"] = 6.0
	cooldowns["roofcat"] = 25.0


func _exit_tree() -> void:
	if _slowmo:
		Engine.time_scale = 1.0
		_slowmo = false


func field_guide() -> FieldGuide:
	return guide


func _find_world() -> void:
	var n := get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	world = n
	if world != null:
		var d = world.get("drone")
		if d == null:
			d = world.find_child("drone", false, false)
		drone = d


func drone_ok() -> bool:
	return drone != null and is_instance_valid(drone) and not bool(drone.get("dead"))


func drone_velocity() -> Vector3:
	if drone is RigidBody3D:
		return (drone as RigidBody3D).linear_velocity
	return Vector3.ZERO


## Roads and the town plan themselves in the first seconds of a session;
## spawns that depend on them wait this long at most (seconds), then go ahead.
const WAIT_FOR_MAP := 120.0
var _age := 0.0


func _physics_process(delta: float) -> void:
	_age += delta
	_msg_cooldown -= delta
	for k in cooldowns:
		cooldowns[k] = maxf(cooldowns[k] - delta, 0.0)
	if drone == null or not is_instance_valid(drone):
		_find_world()
		return
	if InputMap.has_action("fire") and Input.is_action_just_pressed("fire"):
		# Gunfire spooks them; the claw, paintballs and the shock pulse (which
		# makes its own noise call) are not gunshots.
		var inv = drone.get("inventory")
		var using := str(inv.get("using", "gun")) if inv is Dictionary else "gun"
		if not (using in ["claw", "paintball", "shock_pulse"]):
			noise(drone.global_position, 25.0)
	guide.tick(delta)
	_wild_tick -= delta
	if _wild_tick <= 0.0:
		_wild_tick = WILD_TICK
		if enabled and drone_ok():
			var wy := drone.global_position.y
			if wy > SURFACE_MIN_Y and wy < SURFACE_MAX_Y:
				_try_wild_spawn()
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	_despawn_far()
	_drop_stale_activity.call_deferred()
	if drone_ok():
		_check_discoveries()
	if enabled and drone_ok():
		var y := drone.global_position.y
		if y > SURFACE_MIN_Y and y < SURFACE_MAX_Y:
			_try_spawn()


# --- spawning ---------------------------------------------------------------

func count(kind: String) -> int:
	return live[kind].size()


func _despawn_far() -> void:
	var dp := drone.global_position
	for kind in live:
		var arr: Array = live[kind]
		for i in range(arr.size() - 1, -1, -1):
			var a = arr[i]
			if not is_instance_valid(a):
				arr.remove_at(i)
				continue
			var keep: bool = a.has_method("keep_alive") and a.keep_alive()
			if not keep and a.global_position.distance_to(dp) > rules[kind]["despawn"]:
				arr.remove_at(i)
				a.queue_free()
				cooldowns[kind] = maxf(cooldowns[kind], rules[kind]["cooldown"])


func _try_spawn() -> void:
	# One spawn attempt per tick keeps the cost spread out.
	var kinds := rules.keys()
	kinds.shuffle()
	for kind in kinds:
		var r: Dictionary = rules[kind]
		if r.has("habitat") or count(kind) >= r["max"] or cooldowns[kind] > 0.0:
			continue
		var hit := _find_spawn_ground(r["min_d"], r["max_d"])
		if hit.is_empty():
			return # terrain not streamed in here yet; retry next tick
		if not (kind in WATER_OK) and _wet(hit["position"]):
			return # in or beside the river; another spot next tick
		if kind != "flock" and _on_road(hit["position"], ROAD_MARGIN):
			return # on the road, in front of the traffic
		if kind != "flock" and _near_building(hit["position"], 1.5):
			return # inside a building's footprint (its walls may not be solid this far out yet)
		_spawn(kind, hit["position"])
		return


func _find_spawn_ground(min_d: float, max_d: float) -> Dictionary:
	var dp := drone.global_position
	var ang := randf() * TAU
	var d := randf_range(min_d, max_d)
	var p := dp + Vector3(cos(ang) * d, 0.0, sin(ang) * d)
	var from := Vector3(p.x, maxf(dp.y + 60.0, -40.0), p.z)
	var to := Vector3(p.x, SURFACE_MIN_Y, p.z)
	var hit := ray(from, to)
	if hit.is_empty() or hit["normal"].y < 0.75:
		return {}
	return hit


## In the river or within WATER_MARGIN of its edge (the ray hits the river
## bed under the water, so the hit height alone also tells).
func _wet(p: Vector3) -> bool:
	return p.y < TerrainQuery.WATER_Y + 0.3 or TerrainQuery.near_water(p.x, p.z, WATER_MARGIN)


func _spawn(kind: String, pos: Vector3) -> void:
	match kind:
		"flock":
			var f := Flock.new()
			f.manager = self
			# Before add_child: the flock reads its home in _ready().
			f.position = to_local(pos + Vector3(0, 10, 0))
			add_child(f)
			live[kind].append(f)
		"rabbit", "deer":
			var n := randi_range(2, 3)
			n = mini(n, rules[kind]["max"] - count(kind))
			for i in n:
				var g := Grazer.new()
				g.manager = self
				g.species = kind
				g.white = kind == "deer" and i == 0 and randf() < WHITE_STAG_CHANCE
				add_child(g)
				var off := Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
				g.place(_member_ground(pos, off))
				live[kind].append(g)
		"cat":
			var c := Cat.new()
			c.manager = self
			add_child(c)
			c.place(pos)
			live[kind].append(c)
		"ducks":
			var fam := DuckFamily.new()
			fam.manager = self
			add_child(fam)
			fam.global_position = pos
			live[kind].append(fam)


## Where one of a group stands: its own bit of ground (the group is
## scattered a few metres round the spawn point, and on a slope that point's
## height puts the others under the turf or in the air), or the spawn point
## itself where the scatter lands on something that is not open dry ground.
func _member_ground(pos: Vector3, off: Vector3) -> Vector3:
	var at := pos + off
	var hit := ray(at + Vector3(0, 5.0, 0), at - Vector3(0, 6.0, 0))
	if hit.is_empty() or hit["normal"].y < 0.6 or _wet(hit["position"]) or _on_road(hit["position"], 1.5):
		return pos
	return hit["position"]


## On (or within `margin` of) a road's travelled way. While the road
## network is still being planned nobody knows where the roads are: "yes".
func _on_road(p: Vector3, margin: float) -> bool:
	if world == null:
		return false
	var roads = world.get_node_or_null("roads")
	if roads != null and roads.has_method("is_ready") and not roads.is_ready():
		return _age < WAIT_FOR_MAP
	return TerrainQuery.near_road(world, p.x, p.z, margin)


func finished(kind: String, cooldown: float) -> void:
	cooldowns[kind] = maxf(cooldowns[kind], cooldown)


# --- shared helpers ---------------------------------------------------------

## Raycast that skips the drone; returns {} on miss or rejected (non-terrain) hit.
func ray(from: Vector3, to: Vector3, terrain_only := true) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 0xFFFFFFFF & ~React.AirsoftBody.LAYER     # never the gun-only hitboxes
	if drone != null and is_instance_valid(drone) and drone is CollisionObject3D:
		q.exclude = [(drone as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return {}
	if terrain_only and require_terrain:
		var c = hit.get("collider")
		if c == null or not (c as Object).is_class("VoxelLodTerrain"):
			return {}
	return hit


## Ground height near pos (short ray around pos.y). Returns NAN on miss.
func ground_y(pos: Vector3, up := 2.0, down := 5.0) -> float:
	var hit := ray(pos + Vector3(0, up, 0), pos - Vector3(0, down, 0), false)
	if hit.is_empty():
		return NAN
	return hit["position"].y


## Something solid in the way between two points (trees, houses, rocks)?
func blocked(from: Vector3, to: Vector3) -> bool:
	return not ray(from, to, false).is_empty()


## A loud event (gunfire) - animals in radius react.
func noise(pos: Vector3, radius: float) -> void:
	for kind in live:
		for a in live[kind]:
			if is_instance_valid(a) and a.has_method("hear_noise") \
					and a.global_position.distance_to(pos) < radius:
				a.hear_noise(pos)


func say(text: String, important := false) -> void:
	if world == null or not world.has_method("message"):
		return
	if not important and _msg_cooldown > 0.0:
		return
	_msg_cooldown = 5.0
	world.message(text)


## One-time hint per kind per session.
func intro(kind: String, text: String) -> void:
	if _intro_done.has(kind):
		return
	_intro_done[kind] = true
	say(text, true)


func reward(power: float, crystals: int, at: Vector3) -> void:
	if drone_ok() and drone.has_method("add_power") and power > 0.0:
		drone.add_power(power)
	if crystals > 0 and world != null and world.has_method("add_crystal_to_world"):
		world.add_crystal_to_world(crystals, at)


# --- Umpqua wildlife: habitat spawning --------------------------------------

## One habitat candidate per WILD_TICK, round-robin over the wildlife kinds.
func _try_wild_spawn() -> void:
	var kinds := []
	for k in rules:
		if rules[k].has("habitat"):
			kinds.append(k)
	for step in kinds.size():
		_wild_i = (_wild_i + 1) % kinds.size()
		var kind: String = kinds[_wild_i]
		var r: Dictionary = rules[kind]
		if count(kind) >= r["max"] or cooldowns[kind] > 0.0:
			continue
		var spot = _habitat(kind, r)
		if spot != null:
			_spawn_wild(kind, spot)
		return


## A spot for `kind` around the drone, or null (try again next tick).
## Returns {"pos": Vector3, "flow": Vector3 (river kinds)}.
func _habitat(kind: String, r: Dictionary):
	var dp := drone.global_position
	var near := Vector2(dp.x, dp.z)
	match kind:
		"eagle":
			var c = raptor_center("eagle", near, r["min_d"], r["max_d"])
			if c == null:
				return null
			var h := TerrainQuery.surface_height(c.x, c.y)
			return {"pos": Vector3(c.x, (h if not is_nan(h) else -46.0) + randf_range(20.0, 28.0), c.y)}
		"osprey":
			var c = raptor_center("osprey", near, r["min_d"], r["max_d"])
			if c == null:
				return null
			var h := TerrainQuery.surface_height(c.x, c.y)
			return {"pos": Vector3(c.x, maxf(h if not is_nan(h) else -48.0, TerrainQuery.WATER_Y) + randf_range(15.0, 20.0), c.y)}
		"salmon":
			var rp := river_point(near, r["min_d"], r["max_d"], true)
			if rp.is_empty():
				return null
			for other in live["salmon"]:
				if is_instance_valid(other) and other.global_position.distance_to(rp["pos"]) < 45.0:
					return null
			return rp
		"elk":
			return _ground_spot(near, r, 0.12, 0.55, 25.0)
		"turkey":
			return _ground_spot(near, r, -1.0, 0.25, 15.0)
		"bear":
			if randf() < FISHING_BEAR_CHANCE:
				var bank = _fishing_spot()
				if bank != null:
					return bank
			return _ground_spot(near, r, 0.3, 0.8, 25.0)
		"cow":
			var s = _ground_spot(near, r, -1.0, 0.1, 22.0)
			if s == null or _near_building(s["pos"], 30.0):
				return null
			return s
		"roof":
			return _roof_spot(r)
	return null


## The bank beside a live salmon riffle (for the fishing bear), or null.
func _fishing_spot():
	var dp := drone.global_position
	for s in live["salmon"]:
		if not is_instance_valid(s) or s.global_position.distance_to(dp) < 45.0:
			continue
		var c: Vector3 = s.global_position
		var side: Vector3 = (s.flow as Vector3).cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0)
		for k in range(2, 40):
			var p := c + side * float(k)
			if TerrainQuery.is_wet(p.x, p.z):
				continue
			p += side * 0.8
			var h := TerrainQuery.surface_height(p.x, p.z)
			if is_nan(h) or h > TerrainQuery.WATER_Y + 1.6:
				return null
			return {"pos": Vector3(p.x, h, p.z), "fish": -side}
	return null


var _footprints = null


const FP_CELL := 48.0
var _fp_grid := {}            # Vector2i cell -> footprints reaching into it (pad up to 30 m)


## Within `pad` (at most 30 m) of a building. Until the town's layout is
## known the answer is "yes": no herd is placed on a spot that turns out to
## be somebody's living room. (The list used to be cached on the first
## call, which could be before Sutherlin's houses were in it.)
func _near_building(p: Vector3, pad: float) -> bool:
	if _footprints == null:
		if world == null:
			return false
		var town = world.get_node_or_null("town")
		if town != null and town.has_method("is_layout_ready") and not town.is_layout_ready() and _age < WAIT_FOR_MAP:
			return true
		_footprints = TerrainQuery.building_footprints(world)
		for f in _footprints:
			var reach: float = (f.half as Vector2).length() + 30.0
			var c0 := Vector2i(floori((f.xz.x - reach) / FP_CELL), floori((f.xz.y - reach) / FP_CELL))
			var c1 := Vector2i(floori((f.xz.x + reach) / FP_CELL), floori((f.xz.y + reach) / FP_CELL))
			for cx in range(c0.x, c1.x + 1):
				for cz in range(c0.y, c1.y + 1):
					var key := Vector2i(cx, cz)
					if not _fp_grid.has(key):
						_fp_grid[key] = []
					_fp_grid[key].append(f)
	var near: Array = _fp_grid.get(Vector2i(floori(p.x / FP_CELL), floori(p.z / FP_CELL)), [])
	return not near.is_empty() and TerrainQuery.point_in_building(p, near, minf(pad, 30.0))


## A perch for the roof cat: one ray per call. Something solid and fairly
## level that is not terrain and sits well above the ground, while a flock is
## about to be watched.
func _roof_spot(r: Dictionary):
	if count("flock") == 0 or count("cat") > 0:
		return null
	var dp := drone.global_position
	var a := randf() * TAU
	var d := randf_range(r["min_d"], r["max_d"])
	var x := dp.x + cos(a) * d
	var z := dp.z + sin(a) * d
	var h := TerrainQuery.surface_height(x, z)
	if is_nan(h):
		return null
	var hit := ray(Vector3(x, h + 30.0, z), Vector3(x, h + ROOF_MIN_HEIGHT, z), false)
	if hit.is_empty() or hit["normal"].y < 0.5:
		return null
	var c = hit.get("collider")
	if not (c is StaticBody3D) or (c as Node).is_in_group("no_roof_cat"):
		return null
	return {"pos": hit["position"]}


## A dry, gentle spot whose forest mask is within [f_min, f_max]. Up to three
## candidates per call (most are rejected by the first sample).
func _ground_spot(near: Vector2, r: Dictionary, f_min: float, f_max: float, water_margin: float):
	for k in 3:
		var s = _ground_candidate(near, r, f_min, f_max, water_margin)
		if s != null:
			return s
	return null


func _ground_candidate(near: Vector2, r: Dictionary, f_min: float, f_max: float, water_margin: float):
	var a := randf() * TAU
	var d := randf_range(r["min_d"], r["max_d"])
	var p := near + Vector2(cos(a), sin(a)) * d
	var f := TerrainQuery.sample("forest", p.x, p.y)
	if is_nan(f) or f < f_min or f > f_max:
		return null
	if TerrainQuery.near_water(p.x, p.y, water_margin):
		return null
	if _on_road(Vector3(p.x, 0.0, p.y), HERD_ROAD_MARGIN):
		return null
	var h := TerrainQuery.surface_height(p.x, p.y)
	if is_nan(h) or h < TerrainQuery.DRY_MIN_Y:
		return null
	var hx := TerrainQuery.surface_height(p.x + 5.0, p.y)
	var hz := TerrainQuery.surface_height(p.x, p.y + 5.0)
	if absf(hx - h) > 2.2 or absf(hz - h) > 2.2:
		return null   # too steep
	if _near_building(Vector3(p.x, h, p.y), HERD_BUILDING_MARGIN):
		return null   # a flock of turkeys used to turn up inside a house in town
	return {"pos": Vector3(p.x, h, p.y)}


## A point on a river channel around `near` (min_d..max_d away): walks down
## the d_river gradient to the centreline. deep = a full river, not a creek.
## Returns {} or {"pos": Vector3 (y = water), "flow": Vector3 along the channel}.
func river_point(near: Vector2, min_d: float, max_d: float, deep: bool) -> Dictionary:
	var a := randf() * TAU
	var p := near + Vector2(cos(a), sin(a)) * randf_range(min_d, max_d)
	var g := Vector2.ZERO
	for it in 2:
		var dr := TerrainQuery.sample("d_river", p.x, p.y)
		if is_nan(dr) or dr > 260.0:
			return {}
		if dr < 2.0:
			break
		var gx := TerrainQuery.sample("d_river", p.x + 3.0, p.y) - dr
		var gz := TerrainQuery.sample("d_river", p.x, p.y + 3.0) - dr
		g = Vector2(gx, gz)
		if g.length() < 0.0001:
			return {}
		g = g.normalized()
		p -= g * dr
	var h := TerrainQuery.surface_height(p.x, p.y)
	if is_nan(h) or h > (DEEP_Y if deep else TerrainQuery.WATER_Y - 0.1):
		return {}
	var dd := p.distance_to(near)
	if dd < min_d * 0.5 or dd > max_d * 1.3:
		return {}
	if g == Vector2.ZERO:
		var gx2 := TerrainQuery.sample("d_river", p.x + 6.0, p.y) - TerrainQuery.sample("d_river", p.x - 6.0, p.y)
		var gz2 := TerrainQuery.sample("d_river", p.x, p.y + 6.0) - TerrainQuery.sample("d_river", p.x, p.y - 6.0)
		g = Vector2(gx2, gz2).normalized()
	var flow: Vector3 = Vector3(-g.y, 0, g.x) * (1.0 if randf() < 0.5 else -1.0)
	return {"pos": Vector3(p.x, TerrainQuery.WATER_Y, p.y), "flow": flow}


## A thermal centre (xz) for a raptor: ospreys over deep water, eagles
## somewhere near the river. null if this sample found nothing.
func raptor_center(species: String, near: Vector2, min_d: float, max_d: float):
	var rp := river_point(near, min_d, max_d, species == "osprey")
	if rp.is_empty():
		return null
	var c := Vector2(rp["pos"].x, rp["pos"].z)
	if species == "eagle":
		c += Vector2.from_angle(randf() * TAU) * randf_range(0.0, 35.0)
	return c


func _spawn_wild(kind: String, spot: Dictionary) -> void:
	var pos: Vector3 = spot["pos"]
	var node: Node3D
	match kind:
		"eagle", "osprey":
			var rb := Raptor.new()
			rb.manager = self
			rb.species = kind
			add_child(rb)
			rb.place(pos)
			node = rb
		"salmon":
			var s := SalmonRiffle.new()
			s.manager = self
			s.place(pos, spot["flow"])
			add_child(s)
			node = s
		"elk":
			var e := ElkHerd.new()
			e.manager = self
			e.place(pos)
			add_child(e)
			node = e
		"turkey":
			var t := TurkeyFlock.new()
			t.manager = self
			t.place(pos)
			add_child(t)
			node = t
		"bear":
			var b := Bear.new()
			b.manager = self
			b.fishing = spot.has("fish")
			add_child(b)
			b.place(pos)
			if b.fishing:
				b.face(spot["fish"])
			node = b
		"cow":
			var cw := CowHerd.new()
			cw.manager = self
			cw.place(pos)
			add_child(cw)
			node = cw
		"roofcat":
			var rc := Cat.new()
			rc.manager = self
			rc.roof = true
			add_child(rc)
			rc.place(pos)
			node = rc
	if node != null:
		live[kind].append(node)


## Ground height under p: a terrain-only ray, else the surface function.
func surface_y(p: Vector3) -> float:
	var hit := ray(p, p - Vector3(0, 12.0, 0))
	if not hit.is_empty():
		return hit["position"].y
	return TerrainQuery.surface_height(p.x, p.z)


func _check_discoveries() -> void:
	var dp := drone.global_position
	for kind in live:
		var sp: String = FieldGuide.KIND_SPECIES.get(kind, "")
		if sp == "" or guide.found(sp):
			continue
		var r: float = FieldGuide.SPECIES[sp][1]
		for a in live[kind]:
			if not is_instance_valid(a):
				continue
			if kind == "salmon" and int(a.get("leaps")) == 0:
				continue
			if a.global_position.distance_to(dp) < r:
				guide.discover(sp)
				break


# --- Rewards and HUD ----------------------------------------------------------

func pay(crystals: int, power: float) -> void:
	if not drone_ok():
		return
	if crystals > 0:
		var inv = drone.get("inventory")
		if inv is Dictionary:
			inv["crystals"] = int(inv.get("crystals", 0)) + crystals
	if power > 0.0 and drone.has_method("add_power"):
		drone.add_power(power)


func _hud():
	if ui == null or not is_instance_valid(ui):
		ui = get_tree().get_first_node_in_group("ui_hud")
	return ui


func toast(text: String, seconds := 0.0) -> void:
	var h = _hud()
	if h:
		h.toast(text, seconds)
	elif world and world.has_method("message"):
		world.message(text)


func banner(title: String, sub := "") -> void:
	var h = _hud()
	if h:
		h.banner(title, sub)
	elif world and world.has_method("message"):
		world.message(title + ("  " + sub if sub != "" else ""))


## Progress prompt for an ongoing interaction (photo, riding a wing).
func activity(id: String, title: String, progress: float, owner: Object = null) -> void:
	_act = {"id": id, "title": title, "progress": clampf(progress, 0.0, 1.0), "owner": owner,
		"has_owner": owner != null}
	var h = _hud()
	if h and h.has_method("set_prompt"):
		h.set_prompt("wildlife", title, clampf(progress, 0.0, 1.0))


func end_activity(id: String, owner: Object = null) -> void:
	_drop_stale_activity()
	if _act.is_empty() or _act["id"] != id or (owner != null and _act["owner"] != owner):
		return
	_act = {}
	var h = _hud()
	if h and h.has_method("set_prompt"):
		h.set_prompt("wildlife", "")


func activity_owner(id: String) -> Object:
	_drop_stale_activity()
	if _act.is_empty() or _act["id"] != id:
		return null
	return _act["owner"]


## The owner of the current prompt was freed (despawned, cleared): drop it.
func _drop_stale_activity() -> void:
	if _act.is_empty():
		return
	# A freed owner compares equal to null, hence the explicit flag.
	if _act.get("has_owner", false) and not is_instance_valid(_act.get("owner")):
		_act = {}
		var h = _hud()
		if h and h.has_method("set_prompt"):
			h.set_prompt("wildlife", "")


## A short slow-motion moment (real seconds). Skipped while paused, while
## something else changed the time scale, or while a timed activity (race,
## time trial) is on the HUD.
func slow_mo(real_seconds: float, scale: float) -> void:
	if _slowmo or get_tree().paused or not is_equal_approx(Engine.time_scale, 1.0):
		return
	var h = _hud()
	if h and "activities" in h and not (h.activities as Dictionary).is_empty():
		return
	_slowmo = true
	Engine.time_scale = scale
	var t := get_tree().create_timer(real_seconds, true, false, true)
	t.timeout.connect(func():
		if _slowmo and is_equal_approx(Engine.time_scale, scale):
			Engine.time_scale = 1.0
		_slowmo = false)


## Camera shutter and a quick white flash (elk photo).
func shutter(_at: Vector3) -> void:
	if _shutter == null:
		_shutter = AudioStreamPlayer.new()
		_shutter.stream = WildAudio.stream("shutter")
		_shutter.volume_db = -6.0 + float(_shutter.stream.get_meta("norm_db", 0.0))
		_shutter.bus = &"SFX"
		add_child(_shutter)
	_shutter.play()
	if _flash == null:
		_flash = CanvasLayer.new()
		_flash.layer = 90
		var r := ColorRect.new()
		r.color = Color(1, 1, 1, 0)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		_flash.add_child(r)
		add_child(_flash)
	var rect: ColorRect = _flash.get_child(0)
	rect.color.a = 0.55
	var tw := create_tween()
	tw.tween_property(rect, "color:a", 0.0, 0.45)


# --- Status for the HUD / journal --------------------------------------------

func get_status() -> Dictionary:
	_drop_stale_activity()
	var out := guide.status_lists()
	out["season"] = str(FieldGuide.run_info()[0]) + " run"
	out["last"] = guide.last
	out["activity"] = {} if _act.is_empty() else {"id": _act["id"], "title": _act["title"], "progress": _act["progress"]}
	var near := []
	if drone != null and is_instance_valid(drone):
		var dp := drone.global_position
		for kind in live:
			var sp: String = FieldGuide.KIND_SPECIES.get(kind, kind)
			for a in live[kind]:
				if is_instance_valid(a):
					var p: Vector3 = a.global_position
					near.append({"kind": kind, "species": sp, "name": guide.species_name(sp),
						"distance": p.distance_to(dp), "position": p})
		near.sort_custom(func(x, y): return x["distance"] < y["distance"])
	out["nearby"] = near.slice(0, 6)
	return out


func journal_bbcode() -> String:
	return guide.journal_bbcode()
