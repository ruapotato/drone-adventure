extends Node3D
## Living layer for Drone Adventure.
## Spawns small groups of animals around the drone, despawns them when far,
## and caps counts. Everything is code-built (primitive meshes, no physics
## bodies), so bullets pass through and nothing costs much.
##
##   birds   - boid flocks that scatter when buzzed; fly with them for a reward
##   rabbits - graze, notice you, hop away (sneak up slowly to get close)
##   deer    - same, bigger and warier
##   cat     - stalks low-flying drones, wiggles + "!" before pouncing;
##             a hit bats you and knocks some crystals loose (recoverable)
##   ducks   - a mother duck has lost her ducklings; lead them home for a reward

const Flock = preload("res://features/animals/flock.gd")
const Grazer = preload("res://features/animals/grazer.gd")
const Cat = preload("res://features/animals/cat.gd")
const DuckFamily = preload("res://features/animals/duck_family.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")

## Ground animals never spawn in the river or this close to its water's edge
## (ducks may swim, birds fly over it).
const WATER_MARGIN := 6.0   # > the +-3 m group scatter
const WATER_OK := ["flock", "ducks"]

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
}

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


func _ready() -> void:
	for k in rules:
		live[k] = []
		cooldowns[k] = 0.0
	# Cat and ducks show up a little later so the first minute isn't crowded.
	cooldowns["cat"] = 20.0
	cooldowns["ducks"] = 8.0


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


func _physics_process(delta: float) -> void:
	_msg_cooldown -= delta
	for k in cooldowns:
		cooldowns[k] = maxf(cooldowns[k] - delta, 0.0)
	if drone == null or not is_instance_valid(drone):
		_find_world()
		return
	if InputMap.has_action("fire") and Input.is_action_just_pressed("fire"):
		noise(drone.global_position, 25.0)
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	_despawn_far()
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
		if count(kind) >= r["max"] or cooldowns[kind] > 0.0:
			continue
		var hit := _find_spawn_ground(r["min_d"], r["max_d"])
		if hit.is_empty():
			return # terrain not streamed in here yet; retry next tick
		if not (kind in WATER_OK) and _wet(hit["position"]):
			return # in or beside the river; another spot next tick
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
			add_child(f)
			f.global_position = pos + Vector3(0, 10, 0)
			live[kind].append(f)
		"rabbit", "deer":
			var n := randi_range(2, 3)
			n = mini(n, rules[kind]["max"] - count(kind))
			for i in n:
				var g := Grazer.new()
				g.manager = self
				g.species = kind
				add_child(g)
				var off := Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
				g.place(pos + off)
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


func finished(kind: String, cooldown: float) -> void:
	cooldowns[kind] = maxf(cooldowns[kind], cooldown)


# --- shared helpers ---------------------------------------------------------

## Raycast that skips the drone; returns {} on miss or rejected (non-terrain) hit.
func ray(from: Vector3, to: Vector3, terrain_only := true) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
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
