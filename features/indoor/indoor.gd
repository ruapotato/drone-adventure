extends Node3D
## Indoor spaces for the Tiny Whoop: a house, a barn with an air duct, and a
## grain silo, all within ~90 m of the spawn pad.
##
## Each structure sits on its own stone/concrete foundation. Its floor height
## comes straight from the terrain generator (VoxelGeneratorGraph raycast),
## so it does not depend on terrain streaming; if the generator can't answer,
## we fall back to physics raycasts once the terrain collision is there.
##
## Crystals spawn when the drone gets close. Collected crystals and found
## secrets are remembered in drone.inventory, so they don't respawn.

const Builder = preload("res://features/indoor/builder.gd")
const SecretScript = preload("res://features/indoor/secret.gd")
const Ground = preload("res://features/indoor/ground.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")

const SITES := [
	# Nominal spots near the spawn pad, on the dry valley floor east of the
	# river (Umpqua surface: the river runs NNE-SSW 45-70 m west of the pad
	# and bends back east ~150 m north and ~190 m south of it). Each building
	# takes the flattest ground within `search` metres of its spot that is
	# at least WATER_MARGIN from the water and clear of the other buildings;
	# if the nominal spot is too wet (a new terrain), the search first moves
	# to the nearest dry ground (TerrainQuery.dry_spot). Heights come from
	# the live terrain. The race courses (features/missions/course_data.gd)
	# are laid out around these spots, so keep `search` small.
	{"id": "house", "script": preload("res://features/indoor/house.gd"), "xz": Vector2(28.0, 62.0), "search": 8.0},
	{"id": "barn", "script": preload("res://features/indoor/barn.gd"), "xz": Vector2(30.0, -12.0), "search": 8.0},
	{"id": "silo", "script": preload("res://features/indoor/silo.gd"), "xz": Vector2(2.0, -24.0), "search": 6.0},
]
## Keep each building's flattened pad (footprint + BLEND_MARGIN) at least
## this far from the river water's edge.
const WATER_MARGIN := TerrainQuery.BUILDING_MARGIN
## Gap between buildings (between their bounding circles).
const BUILDING_GAP := 4.0

const CRYSTAL_SPAWN_RANGE := 120.0
const SPINNER_RANGE := 45.0
const SECRET_REWARD := 100
## Every hidden crystal's value (house.gd / barn.gd / silo.gd tables) is
## scaled by this when it spawns: ~440 crystals in all three buildings, a
## strong but not runaway start right next to the pad (docs/ECONOMY.md).
const CRYSTAL_VALUE_SCALE := 0.6
const TICK := 0.25
## The ground under and around each building is flattened once (VoxelTool)
## when it can be edited; this much flat apron in front of the door, and
## this much slope blending back to the natural ground all round.
const FRONT_APRON := 4.0
const BLEND_MARGIN := 7.0
const GROUND_CHECK_RANGE := 150.0
const CLEAR_EVERY := 2.0
## Foundations / skirts reach this far below the lowest ground sample, so a
## metre of mismatch between generator and mesh never shows a gap.
const SKIRT_BELOW := 3.0

var world: Node
var drone: Node3D
var structures := {}  # id -> state dict
var _pending := []  # site dicts still waiting for ground height
var _claimed := {}  # id -> [xz, radius] of buildings placed (or being built)
var _to_build := []  # [site, transform, foundation_depth, front_drop]
var _tick_timer := 0.0
var _retry_timer := 0.0
var _clear_timer := 0.0


func _ready():
	world = _find_world()
	if world == null:
		push_warning("indoor: no 'world' ancestor, nothing placed")
		set_process(false)
		return
	drone = world.get("drone")
	if drone == null:
		drone = world.find_child("drone", false, false)
	_pending = SITES.duplicate()
	_place_pending()


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


# --- Placement ----------------------------------------------------------------

func _spawn_xz() -> Vector2:
	var spawn = world.get("spawn")
	if spawn is Node3D:
		return Vector2(spawn.global_position.x, spawn.global_position.z)
	return Vector2(-13.5, 43.2)


func _drone_near(xz: Vector2) -> bool:
	if not is_instance_valid(drone):
		return false
	return Vector2(drone.global_position.x, drone.global_position.z).distance_to(xz) < Ground.NEAR_RANGE


## Tries to place every pending site: generator heights when far, terrain
## collision when the drone is near (or when there is no generator).
func _place_pending():
	var still = []
	for site in _pending:
		var placement = _compute_placement(site)
		if placement.is_empty():
			still.append(site)
		else:
			_to_build.append([site, placement.xform, placement.depth, placement.front_drop])
	_pending = still


func _yaw_at(xz: Vector2) -> float:
	# Face the front door towards the spawn pad, snapped to 15 degrees.
	var to_spawn = _spawn_xz() - xz
	return snappedf(atan2(to_spawn.x, to_spawn.y), deg_to_rad(15.0))


func _compute_placement(site: Dictionary) -> Dictionary:
	var fp: Vector2 = site.script.FOOTPRINT
	var half = fp * 0.5
	var near = _drone_near(site.xz)
	if not near and not Ground.has_generator(world):
		return {}
	var space = get_world_3d().direct_space_state
	var pad_half = half + Vector2(BLEND_MARGIN, BLEND_MARGIN)
	var centre: Vector2 = site.xz
	if TerrainQuery.rect_water_distance(centre, pad_half, _yaw_at(centre)) < WATER_MARGIN:
		var dry = TerrainQuery.dry_spot(centre, WATER_MARGIN, 300.0, pad_half.length(), 6.0)
		if dry != null:
			centre = dry
	var my_r = half.length()
	var reject = func(c: Vector2) -> bool:
		for id in _claimed:
			if id != site.id and c.distance_to(_claimed[id][0]) < my_r + _claimed[id][1] + BUILDING_GAP:
				return true
		return false
	var spot = Ground.flattest_spot(world, space, centre, pad_half, _yaw_at(centre), site.search, near,
			0.6, 0.03, WATER_MARGIN, reject)
	if spot.is_empty():
		return {}
	var xz: Vector2 = spot.xz
	_claimed[site.id] = [xz, my_r]
	var yaw = _yaw_at(xz)
	# Fine sample at the chosen spot (6 x 6, footprint plus a 1 m lip).
	var f = Ground.footprint_heights(world, space, xz, half + Vector2(1, 1), yaw, 6, near, spot.median)
	if f.is_empty():
		f = spot
	# The ground gets flattened to the floor height, so the median is the
	# least earth to move. If it can't be flattened, the deep skirt still
	# hides the low side (and the floor covers the high side).
	var floor_y = f.median + 0.05
	var depth = floor_y - f.min + SKIRT_BELOW
	return {"xform": Transform3D(Basis(Vector3.UP, yaw), Vector3(xz.x, floor_y, xz.y)), "depth": depth,
		"front_drop": 0.0, "range": f.max - f.min}


## Once per building: flatten the terrain to its floor, then keep checking
## with physics rays while the drone is around (the terrain may stream in at
## a different LOD or get blasted) and re-flatten if it drifted.
func _ground_fit(st: Dictionary):
	var node: Node3D = st.node
	var xform = node.global_transform
	var half: Vector2 = st.half
	var yaw = xform.basis.get_euler().y
	if not st.flattened:
		if Ground.flatten(world, xform.origin, half, yaw, BLEND_MARGIN, FRONT_APRON):
			st.flattened = true
			st.check_in = 1.5
			Ground.clear_instances_rect(world, xform.origin, half, yaw)
		return
	st.check_in -= TICK
	if st.check_in > 0.0 or st.verified >= 3:
		return
	st.check_in = 4.0
	# Ground just outside each corner and edge midpoint should be at the floor.
	var space = get_world_3d().direct_space_state
	var worst = 0.0
	var hits = 0
	for u in [-1.0, 0.0, 1.0]:
		for v in [-1.0, 0.0, 1.0]:
			if u == 0.0 and v == 0.0:
				continue
			var p = xform * Vector3(u * (half.x + 0.6), 0, v * (half.y + 0.6))
			var y = Ground.ray_terrain(space, p.x, p.z, xform.origin.y + 20.0, xform.origin.y - 30.0)
			if is_nan(y):
				continue
			hits += 1
			worst = maxf(worst, absf(y - (xform.origin.y - 0.05)))
	if hits < 4:
		return
	st.last_gap = worst
	if worst > 0.35:
		st.flattened = false  # do it again next tick
	else:
		st.verified += 1


# --- Building -------------------------------------------------------------------

func _build(site: Dictionary, xform: Transform3D, depth: float, front_drop: float):
	# Built off-tree (much cheaper to add ~700 collision shapes), then attached.
	var root = Node3D.new()
	root.name = site.id
	root.transform = global_transform.affine_inverse() * xform
	var body = StaticBody3D.new()
	body.name = "collision"
	root.add_child(body)
	var b = Builder.new(root, body, hash(site.id))
	var spec: Dictionary = site.script.build(b, depth, front_drop)
	b.finish()
	_add_interior_probe(root, spec)
	add_child(root)
	var state = {
		"id": site.id,
		"node": root,
		"spec": spec,
		"spinners": b.spinners,
		"crystals_spawned": false,
		"inside": false,
		"last_message": -1000.0,
		"secret": null,
		"half": (site.script.FOOTPRINT as Vector2) * 0.5,
		"flattened": false,
		"check_in": 0.0,
		"verified": 0,
		"last_gap": -1.0,
		"clear_in": 0.0,
	}
	structures[site.id] = state
	_make_secret(state)
	_update_sign(state)


## The world's ambient light is a saturated blue sky. Indoors that makes
## everything look underwater, so an interior reflection probe replaces the
## ambient light inside each building with a dim warm colour. Updates once.
func _add_interior_probe(root: Node3D, spec: Dictionary):
	var box: AABB = spec.get("probe", spec.interior)
	var probe = ReflectionProbe.new()
	probe.name = "interior_probe"
	probe.size = box.size
	probe.position = box.get_center()
	probe.interior = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = spec.get("ambient", Color(1.0, 0.9, 0.78))
	probe.ambient_color_energy = spec.get("ambient_energy", 0.6)
	probe.blend_distance = 0.1
	probe.intensity = 0.5
	probe.max_distance = box.size.length()
	root.add_child(probe)


func _make_secret(state: Dictionary):
	var id = state.id + "/secret"
	if id in _found_list("indoor_secrets"):
		return
	var s = Area3D.new()
	s.set_script(SecretScript)
	s.name = "secret"
	state.node.add_child(s)
	s.position = state.spec.secret
	s.setup(id, drone)
	s.found.connect(_on_secret_found.bind(state))
	state.secret = s


# --- Runtime ----------------------------------------------------------------------

func _process(delta):
	if not _to_build.is_empty():
		var job = _to_build.pop_front()  # one structure per frame
		_build(job[0], job[1], job[2], job[3])
		return
	if not _pending.is_empty():
		_retry_timer -= delta
		if _retry_timer <= 0.0:
			_retry_timer = 3.0
			_place_pending()
	_tick_timer -= delta
	if _tick_timer > 0.0:
		return
	_tick_timer = TICK
	if not is_instance_valid(drone):
		return
	var dp = drone.global_position
	for id in structures:
		var st = structures[id]
		var node: Node3D = st.node
		var d = node.global_position.distance_to(dp)
		if d < GROUND_CHECK_RANGE:
			_ground_fit(st)
			# Generated grass/trees come back whenever their voxel block
			# reloads, so keep the footprint clear while the drone is around.
			st.clear_in -= TICK
			if st.clear_in <= 0.0:
				st.clear_in = CLEAR_EVERY
				Ground.clear_instances_rect(world, node.global_position, st.half, node.global_transform.basis.get_euler().y)
		if not st.crystals_spawned and d < CRYSTAL_SPAWN_RANGE:
			_spawn_crystals(st)
		var near = d < SPINNER_RANGE
		for sp in st.spinners:
			if sp.active != near:
				sp.active = near
		if st.secret and is_instance_valid(st.secret):
			st.secret.set_spinning(near)
		var inside = (st.spec.interior as AABB).has_point(node.to_local(dp))
		if inside and not st.inside:
			_on_enter(st)
		st.inside = inside


func _spawn_crystals(st: Dictionary):
	st.crystals_spawned = true
	if not world.has_method("add_crystal_to_world"):
		return
	var found = _found_list("indoor_crystals")
	var node: Node3D = st.node
	for c in st.spec.crystals:
		var cid = st.id + "/" + c[0]
		if cid in found:
			continue
		world.add_crystal_to_world(maxi(1, roundi(c[2] * CRYSTAL_VALUE_SCALE)), node.to_global(c[1]))
		var crystal = world.get_child(world.get_child_count() - 1)
		if crystal is Area3D and "value" in crystal:
			crystal.scale = Vector3.ONE * c[3]
			# A crystal given a value plays its "shatter" sound on spawn; not wanted here.
			var shatter = crystal.get_node_or_null("shatter_sound")
			if shatter:
				shatter.stop()
			crystal.body_entered.connect(_on_crystal_body.bind(st, cid, crystal))


func _on_crystal_body(body, st: Dictionary, cid: String, crystal: Node):
	if body != drone:
		return
	var found = _found_list("indoor_crystals")
	if cid in found:
		return
	found.append(cid)
	drone.inventory["indoor_crystals"] = found
	if drone.has_method("save_game"):
		drone.save_game()
	_update_sign(st)
	var left = _crystals_left(st)
	if left == 0:
		_message("%s: every crystal found!" % st.spec.title)
	# The stock crystal stays alive (invisible) after pickup; free it so it can't pay twice.
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(crystal):
			crystal.queue_free())


func _on_secret_found(_secret_id: String, st: Dictionary):
	var s = st.secret
	st.secret = null
	if s and is_instance_valid(s):
		s.queue_free()
	var found = _found_list("indoor_secrets")
	var id = st.id + "/secret"
	if id in found:
		return
	found.append(id)
	drone.inventory["indoor_secrets"] = found
	if "crystals" in drone.inventory:
		drone.inventory["crystals"] += SECRET_REWARD
	if drone.has_method("add_power"):
		drone.add_power(100)
	if drone.has_method("save_game"):
		drone.save_game()
	_update_sign(st)
	var total = 0
	for site in SITES:
		if site.id + "/secret" in found:
			total += 1
	_message("SECRET FOUND: golden whoop! +%d crystals, battery full. (%d/%d secrets)" % [SECRET_REWARD, total, SITES.size()])


func _on_enter(st: Dictionary):
	var now = Time.get_ticks_msec() / 1000.0
	if now - st.last_message < 45.0:
		return
	st.last_message = now
	var left = _crystals_left(st)
	var text = st.spec.title + ": "
	if left > 0:
		text += "%d crystal%s hidden inside." % [left, "" if left == 1 else "s"]
	else:
		text += "all crystals found."
	if st.secret:
		text += " " + st.spec.secret_hint
	_message(text)


func _crystals_left(st: Dictionary) -> int:
	var found = _found_list("indoor_crystals")
	var left = 0
	for c in st.spec.crystals:
		if not (st.id + "/" + c[0]) in found:
			left += 1
	return left


func _update_sign(st: Dictionary):
	var sign_label = st.spec.get("sign")
	if not (sign_label is Label3D):
		return
	var total = st.spec.crystals.size()
	var got = total - _crystals_left(st)
	var secret = "found" if (st.id + "/secret") in _found_list("indoor_secrets") else "?"
	sign_label.text = "%s\nCrystals %d/%d   Secret %s" % [st.spec.title.to_upper(), got, total, secret]


func _found_list(key: String) -> Array:
	if not is_instance_valid(drone) or not ("inventory" in drone) or typeof(drone.inventory) != TYPE_DICTIONARY:
		return []
	var v = drone.inventory.get(key, [])
	if typeof(v) != TYPE_ARRAY:
		v = []
	drone.inventory[key] = v
	return v


func _message(text: String):
	if world.has_method("message"):
		world.message(text)
