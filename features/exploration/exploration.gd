extends Node3D
## Exploration rewards: far-visible landmarks, hidden crystal caches and
## "lost drone parts" that give lasting perks, plus discovery feedback and a
## compass to the nearest undiscovered landmark.
##
## Instance once as a child of the "world" node. Saved state lives in
## drone.inventory:
##   "discovered"     Array of landmark ids
##   "caches_opened"  Array of cache ids
##   "drone_parts"    Array of part ids

signal landmark_discovered(landmark_id: String, display_name: String)
signal cache_opened(cache_id: String, crystals: int)
signal part_collected(part_id: String)

## Lasting perks. Each is applied once per drone instance to a public drone
## field, multiplicatively ("mul") or additively ("add"), on top of whatever
## else has changed that field.
const PARTS := {
	"rail_coil": {"name": "Rail Coil", "desc": "+12% bullet speed",
		"field": "shoot_speed", "op": "mul", "value": 1.12, "color": Color(1.0, 0.45, 0.2)},
	# Was "+3 charge per extra power cell level" (+5% capacity); the extra
	# power cell is gone (capacity is batteries now), so it is all capacity.
	"alien_capacitor": {"name": "Alien Capacitor", "desc": "+8% battery capacity",
		"field": "max_power_cell", "op": "mul", "value": 1.08, "color": Color(0.4, 1.0, 0.4)},
	"focusing_lens": {"name": "Focusing Lens", "desc": "-15% gun power cost",
		"field": "fire_cost", "op": "mul", "value": 0.85, "color": Color(1.0, 0.95, 0.5)},
	"solar_film": {"name": "Solar Film", "desc": "+20% recharge when landed",
		"field": "power_gain_at_rest", "op": "mul", "value": 1.2, "color": Color(0.5, 0.8, 1.0)},
	"graphene_cell": {"name": "Graphene Cell", "desc": "+25% in-flight recharge",
		"field": "power_gain", "op": "mul", "value": 1.25, "color": Color(0.75, 0.4, 1.0)},
	"ceramic_bearings": {"name": "Ceramic Bearings", "desc": "-8% motor power draw",
		"field": "power_cost", "op": "mul", "value": 0.92, "color": Color(0.9, 0.9, 1.0)},
}

const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
const TICK := 0.25
## Surface spots are nudged to the nearest ground at least this far (plus
## their clear_radius) from the river water before they are built.
const WATER_MARGIN := TerrainQuery.PROP_MARGIN
const MAX_WATER_SHIFT := 150.0
## Spots whose x/z other features depend on (the hive's CAVE_MOUTH shaft).
const FIXED_XZ := ["cave_mouth"]
const COLUMN_MIN_Y := -420
const COLUMN_HEIGHT := 760   # up to y = +340

@onready var hud = $hud

var world: Node = null
var drone: Node = null
var spots: Array = []        # every landmark.gd node
var landmarks: Array = []    # the ones with is_landmark
var compass_target = null
var _setup_done := false
var _place_index := 0
var _generators: Array = []
var _timer: Timer


func _ready() -> void:
	add_to_group("exploration")
	world = _find_world()
	for c in get_children():
		if c.has_method("place") and "landmark_id" in c:
			c.explorer = self
			c.visible = false
			spots.append(c)
			if c.is_landmark:
				landmarks.append(c)
	_timer = Timer.new()
	_timer.wait_time = TICK
	_timer.timeout.connect(_tick)
	add_child(_timer)


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


# Setup waits for world.gd / drone.gd to finish their own _ready (they run
# after ours, as we are a child), then places one spot per frame.
func _process(_delta: float) -> void:
	if not _setup_done:
		if world == null:
			world = _find_world()
			if world == null:
				return
		if not ("drone" in world) or world.drone == null:
			return
		drone = world.drone
		if not (drone.inventory is Dictionary):
			return
		for key in ["discovered", "caches_opened", "drone_parts"]:
			if not (drone.inventory.get(key) is Array):
				drone.inventory[key] = []
		_generators.clear()
		for tn in ["VoxelLodTerrain", "VoxelLodTerrain2"]:
			var t = world.get_node_or_null(tn)
			if t != null and "generator" in t and t.generator != null and t.generator.has_method("generate_block"):
				_generators.append(t.generator)
		_apply_all_perks()
		_setup_done = true
		return
	if _place_index < spots.size():
		var s = spots[_place_index]
		var col = {}
		if s.placement == "surface" and not (s.landmark_id in FIXED_XZ):
			_keep_dry(s)
		if s.placement in ["surface", "cavern_floor"]:
			col = terrain_column(s.global_position.x, s.global_position.z)
		s.place(col)
		_place_index += 1
		return
	set_process(false)
	_timer.start()
	_tick()


## Moves a surface spot (and everything built under it) to the nearest dry
## ground, if it is in or beside the river.
func _keep_dry(s: Node3D) -> void:
	var xz = Vector2(s.global_position.x, s.global_position.z)
	var need = WATER_MARGIN + float(s.get("clear_radius") if s.get("clear_radius") != null else 0.0)
	if TerrainQuery.water_distance(xz.x, xz.y) >= need:
		return
	var dry = TerrainQuery.dry_spot(xz, need, MAX_WATER_SHIFT)
	if dry != null:
		s.global_position = Vector3(dry.x, s.global_position.y, dry.y)
		print("[exploration] %s moved %.0f m out of the river to (%.0f, %.0f)" % [s.landmark_id, xz.distance_to(dry), dry.x, dry.y])


## Ground layers at (x, z), straight from the voxel generators (both terrains
## are unioned): top = ground surface, gap = cavern ceiling below it,
## floor = cavern floor. Keys are missing when not found.
func terrain_column(x: float, z: float) -> Dictionary:
	if _generators.is_empty():
		return {}
	var bufs = []
	for g in _generators:
		var b = VoxelBuffer.new()
		b.create(1, COLUMN_HEIGHT, 1)
		g.generate_block(b, Vector3i(roundi(x), COLUMN_MIN_Y, roundi(z)), 0)
		bufs.append(b)
	var out = {}
	var prev_sdf = 1.0
	var prev_solid = false
	for i in range(COLUMN_HEIGHT - 1, -1, -1):
		var sdf = 1e9
		for b in bufs:
			sdf = min(sdf, b.get_voxel_f(0, i, 0, VoxelBuffer.CHANNEL_SDF))
		var solid = sdf < 0.0
		if i < COLUMN_HEIGHT - 1 and solid != prev_solid:
			# Linear crossing between voxel i+1 (prev) and i.
			var t = prev_sdf / (prev_sdf - sdf) if prev_sdf != sdf else 0.0
			var y = float(COLUMN_MIN_Y + i + 1) - t
			if solid:
				if not out.has("top"):
					out["top"] = y
				elif not out.has("floor"):
					out["floor"] = y
					break
			elif out.has("top") and not out.has("gap"):
				out["gap"] = y
		prev_sdf = sdf
		prev_solid = solid
	return out


func _tick() -> void:
	if drone == null or not is_instance_valid(drone):
		return
	var dp: Vector3 = drone.global_position
	var space = get_world_3d().direct_space_state
	for s in spots:
		if not s.placed:
			continue
		var d = s.global_position.distance_to(dp)
		if d < s.active_range:
			s.near_tick(dp, space)
		for p in s.parts:
			if is_instance_valid(p):
				p.set_process(not p.collected and d < 120.0)
		if s.is_landmark and not is_discovered(s.landmark_id):
			if s.get_marker_position().distance_to(dp) < s.discover_radius or d < s.discover_radius:
				discover(s)
	_update_compass(dp)


func _update_compass(dp: Vector3) -> void:
	var best = null
	var best_d = INF
	for s in landmarks:
		if not s.placed or is_discovered(s.landmark_id):
			continue
		var d = s.global_position.distance_to(dp)
		if d < best_d:
			best_d = d
			best = s
	compass_target = best
	if hud:
		var found = 0
		for s in landmarks:
			if is_discovered(s.landmark_id):
				found += 1
		hud.set_target(best)
		hud.set_progress(found, landmarks.size(), drone.inventory["drone_parts"].size(), PARTS.size())


# --- State -------------------------------------------------------------------

func is_discovered(id: String) -> bool:
	return drone != null and drone.inventory is Dictionary and id in drone.inventory.get("discovered", [])


func is_cache_opened(id: String) -> bool:
	return drone != null and drone.inventory is Dictionary and id in drone.inventory.get("caches_opened", [])


func has_part(id: String) -> bool:
	return drone != null and drone.inventory is Dictionary and id in drone.inventory.get("drone_parts", [])


func get_discovered_names() -> Array:
	var out = []
	for s in landmarks:
		if is_discovered(s.landmark_id):
			out.append(s.display_name)
	return out


func discover(s) -> void:
	if is_discovered(s.landmark_id):
		return
	drone.inventory["discovered"].append(s.landmark_id)
	_save()
	if hud:
		hud.show_banner("Discovered: " + s.display_name, s.hint)
	landmark_discovered.emit(s.landmark_id, s.display_name)


func on_cache_opened(id: String, label: String, crystals: int) -> void:
	if not is_cache_opened(id):
		drone.inventory["caches_opened"].append(id)
		_save()
	var title = (label if label != "" else "Hidden cache") + " opened!"
	if hud:
		hud.show_banner(title, "%d crystals spilled out. Grab them!" % crystals)
	cache_opened.emit(id, crystals)


func on_part_collected(id: String) -> void:
	if not has_part(id):
		drone.inventory["drone_parts"].append(id)
		_save()
	_apply_perk(id)
	var info = PARTS.get(id, {})
	var n = drone.inventory["drone_parts"].size()
	if hud:
		hud.show_banner("Lost drone part: " + info.get("name", id), "%s   (%d/%d parts)" % [info.get("desc", ""), n, PARTS.size()])
	if world and world.has_method("message"):
		world.message("Installed " + info.get("name", id) + ": " + info.get("desc", ""))
	part_collected.emit(id)


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


# --- Perks ---------------------------------------------------------------------

func _apply_all_perks() -> void:
	for id in drone.inventory.get("drone_parts", []):
		_apply_perk(id)


## Applies a part's perk to the drone once per drone instance (tracked in drone
## metadata, so re-instancing this scene never stacks it twice).
func _apply_perk(id: String) -> void:
	if not PARTS.has(id) or drone == null:
		return
	var applied: Array = drone.get_meta("exploration_perks", [])
	if id in applied:
		return
	var info = PARTS[id]
	_apply_field(info)
	if info.has("also"):
		_apply_field(info.also)
	applied.append(id)
	drone.set_meta("exploration_perks", applied)


func _apply_field(info: Dictionary) -> void:
	var f = info.field
	if not (f in drone):
		return   # e.g. max_power_cell until drone.gd gets that hook
	var v = drone.get(f)
	if info.op == "mul":
		drone.set(f, v * info.value)
	else:
		drone.set(f, v + info.value)
