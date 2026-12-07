extends Node3D
## "Umpqua Hobby & Drone": the upgrade shop at the spawn pad.
##
## A small clapboard hobby shop (built with features/indoor/builder.gd and
## its shared surface shader) with a service counter, an open door you can
## fly through, an awning, a roof sign with a spinning mascot whoop, and a
## landing mat in front. Hover at the counter or land on the mat and the
## shop window (shop_panel.gd) opens; after closing it, press Interact to
## reopen while you're still there.
##
## Placement: a spot near the pad (CANDIDATES, offsets from world.spawn) on
## flat, dry ground: no water within WATER_MARGIN (features/terrain), clear of
## the pad, the job givers, the repair bench, race gates and the indoor
## buildings. Ground height from features/indoor/ground.gd (generator when
## far, terrain collision when near), then the terrain under the lot is
## flattened once it is editable.
##
## Also owns the drone's parts loadout (features/parts/loadout.gd) and the
## shared shop window, so instancing this scene under "world" is all that
## is needed. Items: the child nodes of $items, named "key for price".

const Builder = preload("res://features/indoor/builder.gd")
const Ground = preload("res://features/indoor/ground.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
const CourseData = preload("res://features/missions/course_data.gd")
const Catalog = preload("res://features/shop/catalog.gd")
const ShopPanel = preload("res://features/shop/shop_panel.gd")
const BankPanel = preload("res://features/shop/bank_panel.gd")
const Loadout = preload("res://features/parts/loadout.gd")

## Lot centre candidates, offsets (x, z) from the spawn node, best first.
## North-east of the pad, beside the job givers but out of their way.
const CANDIDATES := [Vector2(19.0, -9.0), Vector2(21.0, 0.0), Vector2(16.0, -19.0), Vector2(-20.0, 14.0), Vector2(26.0, -14.0)]
const SEARCH := 6.0
## The lot (building, porch and mat), centred LOT_OFFSET in front of the
## building's origin (local +z is the front).
const LOT_HALF := Vector2(3.8, 5.5)
const LOT_OFFSET := 2.5
const BUILDING_HALF := Vector2(3.6, 3.0)
const FRONT_APRON := 5.0
const BLEND_MARGIN := 6.0
const WATER_MARGIN := 12.0
## Clearances from the lot's edge (m).
const CLEAR_PAD := 7.0
const CLEAR_PEOPLE := 5.0
const CLEAR_GATES := 6.0
const CLEAR_BUILDINGS := 6.0
const SKIRT_BELOW := 3.0
const INDOOR_WAIT := 25.0

## Local shop geometry (see _build_shop).
const COUNTER_ZONE := AABB(Vector3(-2.5, 0.6, 1.4), Vector3(3.8, 2.4, 3.3))
const MAT_CENTER := Vector3(0.0, 0.0, 6.4)
const MAT_HALF := 1.2
const OPEN_DWELL := 0.35

const WALL := Color("#d9a441")
const TRIM := Color("#2f5d50")
const CREAM := Color("#efe8d8")
const ROOF := Color("#5b6770")
const CONCRETE := Color("#9a9a94")
const WOOD := Color("#9a6a43")
const WOOD_D := Color("#5b3a29")
const COUNTER := Color("#7a4b2a")
const SHELF := Color("#8d6a45")
const CARDBOARD := Color("#b88b56")
const METAL := Color("#7d8790")
const SIGN_BG := Color("#1f3b33")
const MAT := Color("#1d6fa8")
const MAT_EDGE := Color("#f2c230")
const AWNING_A := Color("#c8452f")
const AWNING_B := Color("#f3eee2")
const RED_BOX := Color("#c0392b")
const BLUE_BOX := Color("#2e6fb5")
const YELLOW_BOX := Color("#e5c13a")
const BLACK := Color("#24272a")
const LAMP := Color("#fff1c9")
const NEON := Color("#ff4f6a")
const LED := Color("#6fe3ff")

var world: Node = null
var drone: Node = null
var loadout: Node = null
var panel: CanvasLayer = null
var bank_panel: CanvasLayer = null   # the shop safe (VAULT button of the shop window)
var _in_vault := false
var catalog = null
var building: Node3D = null
var placed := false
var flattened := false
var _verified := 0
var _check_in := 0.0
var _clear_in := 0.0
var _wait := 0.0
var _retry := 0.0
var _spinners := []
var _dwell := 0.0
var _latched := false
var _ready_done := false
var _prompt := ""
var _lot_center := Vector3.ZERO
var _yaw := 0.0


func _ready() -> void:
	add_to_group("hobby_shop")
	world = _find_world()
	if world == null:
		push_warning("hobby_shop: no 'world' ancestor")
		set_process(false)
		return
	loadout = Loadout.new()
	loadout.name = "loadout"
	add_child(loadout)
	panel = get_tree().get_first_node_in_group("shop_panel")
	if panel == null:
		panel = ShopPanel.new()
		panel.name = "shop_panel"
		add_child(panel)
		var sell = get_node_or_null("sell")
		if sell:
			var s = AudioStreamPlayer.new()
			s.name = "sell"
			s.stream = sell.stream
			s.process_mode = Node.PROCESS_MODE_ALWAYS
			panel.add_child(s)
	panel.closed.connect(_on_panel_closed)
	panel.vault_requested.connect(_on_vault_requested)


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func item_names() -> Array:
	var out = []
	var items = get_node_or_null("items")
	if items:
		for c in items.get_children():
			out.append(String(c.name))
	return out


# --- Runtime ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if drone == null:
		drone = world.get("drone")
		if drone == null or not (drone.get("inventory") is Dictionary):
			drone = null
			return
		if drone.get("tutorial_mode"):
			set_process(false)
			return
		catalog = Catalog.new(drone, item_names())
	if not placed:
		_wait += delta
		_retry -= delta
		if _retry <= 0.0 and (_indoor_done() or _wait > INDOOR_WAIT):
			_retry = 1.0
			_try_place()
		return
	_ground_upkeep(delta)
	_interact(delta)


func _indoor_done() -> bool:
	var indoor = world.get_node_or_null("indoor")
	if indoor == null:
		return true
	var p = indoor.get("_pending")
	var b = indoor.get("_to_build")
	return (p == null or p.is_empty()) and (b == null or b.is_empty())


func _interact(delta: float) -> void:
	if building == null or drone == null:
		return
	var near = drone.global_position.distance_to(_lot_center) < 45.0
	for sp in _spinners:
		if sp.active != near:
			sp.active = near
	if panel.is_open or (bank_panel and bank_panel.is_open):
		return
	var lp = building.to_local(drone.global_position)
	var at_counter = COUNTER_ZONE.has_point(lp) and drone.linear_velocity.length() < 2.0
	var on_mat = absf(lp.x - MAT_CENTER.x) < MAT_HALF + 0.2 and absf(lp.z - MAT_CENTER.z) < MAT_HALF + 0.2 \
		and lp.y > -0.5 and lp.y < 1.0 and drone.get("landed")
	var here = (at_counter or on_mat) and not drone.dead and not drone.is_paused()
	var text = ""
	if not here:
		_dwell = 0.0
		if not COUNTER_ZONE.grow(1.0).has_point(lp) and not (absf(lp.z - MAT_CENTER.z) < MAT_HALF + 1.0 and absf(lp.x) < MAT_HALF + 1.0):
			_latched = false
	elif _latched:
		text = "Press Interact to open Umpqua Hobby & Drone"
		if Input.is_action_just_pressed("interact"):
			open_shop()
			text = ""
	else:
		_dwell += delta
		if on_mat or _dwell >= OPEN_DWELL:
			open_shop()
	_set_prompt(text)


func _set_prompt(text: String) -> void:
	if text == _prompt:
		return
	_prompt = text
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui:
		ui.set_prompt("hobby_shop", text)
	elif text != "" and world.has_method("message"):
		world.message(text)


func open_shop() -> void:
	if panel == null or catalog == null:
		return
	_set_prompt("")
	_latched = true
	panel.open(catalog, loadout, "UMPQUA HOBBY & DRONE", "Parts, upgrades and repairs  ·  est. at the home pad")
	panel.set_vault_enabled(true)


## The shop safe: the same bank window as the Candy City bank
## (features/shop/bank_panel.gd). Closing it returns to the shop window.
func _on_vault_requested() -> void:
	if drone == null or not panel.is_open or not panel.vault_enabled or panel.catalog != catalog:
		return
	var sell = panel.get_node_or_null("sell")
	bank_panel = BankPanel.ensure(self, sell.stream if sell else null)
	if not bank_panel.closed.is_connected(_on_vault_closed):
		bank_panel.closed.connect(_on_vault_closed)
	_in_vault = true
	panel.close()
	bank_panel.open(drone, "THE SHOP SAFE", "Umpqua Hobby & Drone  ·  we keep your crystals behind the counter")


func _on_vault_closed() -> void:
	if _in_vault:
		_in_vault = false
		open_shop()


func _on_panel_closed() -> void:
	_latched = true
	_dwell = 0.0


## Where to point objective markers: just in front of the counter
## (Vector3.ZERO until the shop is built).
func counter_position() -> Vector3:
	if building == null:
		return Vector3.ZERO
	return building.global_transform * Vector3(-0.6, 1.6, 3.6)


## Footprint of the whole lot, in the format of
## TerrainQuery.building_footprints(), for other placers to avoid.
func footprint() -> Dictionary:
	if not placed:
		return {}
	return {"id": "hobby_shop", "xz": Vector2(_lot_center.x, _lot_center.z), "half": LOT_HALF, "yaw": _yaw,
		"top": _lot_center.y + 6.5,
		# The pad _process levels with Ground.flatten (features/roads re-creates it).
		"flat": {"center": building.global_position, "half": BUILDING_HALF, "yaw": _yaw, "margin": BLEND_MARGIN, "front": FRONT_APRON}}


# --- Placement ---------------------------------------------------------------------------

func _spawn_pos() -> Vector3:
	var s = world.get("spawn")
	if s is Node3D:
		return s.global_position
	return Vector3(-13.47, -44.2, 43.17)


func _yaw_at(lot_xz: Vector2) -> float:
	var sp = _spawn_pos()
	var to_spawn = Vector2(sp.x, sp.z) - lot_xz
	return snappedf(atan2(to_spawn.x, to_spawn.y), deg_to_rad(15.0))


## Points the lot must keep away from: [xz, radius, clearance].
func _keep_clear() -> Array:
	var sp = _spawn_pos()
	var s2 = Vector2(sp.x, sp.z)
	var out = [[s2, 2.5, CLEAR_PAD], [s2 + Vector2(0, 4), 1.7, CLEAR_PEOPLE]]  # pad, repair bench
	for g in CourseData.GIVERS:
		out.append([s2 + Vector2(g[2], g[3]), 1.0, CLEAR_PEOPLE])
	for c in CourseData.COURSES:
		for gate in c.gates:
			out.append([s2 + Vector2(gate[0], gate[1]), float(gate[3]), CLEAR_GATES])
		for t in c.get("trees", []):
			out.append([s2 + Vector2(t[0], t[1]), 1.5, 2.0])
	return out


func _lot_blocked(c: Vector2, yaw: float) -> bool:
	var basis = Basis(Vector3.UP, yaw)
	var inv = basis.inverse()
	for k in _keep_clear():
		var l = inv * Vector3(k[0].x - c.x, 0, k[0].y - c.y)
		var dx = maxf(absf(l.x) - LOT_HALF.x, 0.0)
		var dz = maxf(absf(l.z) - LOT_HALF.y, 0.0)
		if Vector2(dx, dz).length() < k[1] + k[2]:
			return true
	var fps = TerrainQuery.building_footprints(world)
	for i in 5:
		for j in 5:
			var p = basis * Vector3((i / 4.0 * 2.0 - 1.0) * LOT_HALF.x, 0, (j / 4.0 * 2.0 - 1.0) * LOT_HALF.y)
			if TerrainQuery.point_in_building(Vector3(c.x + p.x, -1.0e6, c.y + p.z), fps, CLEAR_BUILDINGS):
				return true
	return false


func _try_place() -> void:
	var sp = _spawn_pos()
	var space = get_world_3d().direct_space_state
	var near = drone.global_position.distance_to(sp) < Ground.NEAR_RANGE
	if not near and not Ground.has_generator(world):
		return
	var fallback = {}
	for cand in CANDIDATES:
		var xz = Vector2(sp.x, sp.z) + cand
		var yaw = _yaw_at(xz)
		var reject = func(c: Vector2) -> bool: return _lot_blocked(c, yaw)
		var spot = Ground.flattest_spot(world, space, xz, LOT_HALF, yaw, SEARCH, near, 0.5, 0.04, WATER_MARGIN, reject)
		if spot.is_empty():
			continue
		var wet = TerrainQuery.available() and TerrainQuery.rect_water_distance(spot.xz, LOT_HALF, yaw, 4) < WATER_MARGIN
		if wet or spot.min < TerrainQuery.DRY_MIN_Y or spot.max - spot.min > 2.5:
			if fallback.is_empty() and not wet and spot.min >= TerrainQuery.DRY_MIN_Y:
				fallback = spot
				fallback["yaw"] = yaw
			continue
		spot["yaw"] = yaw
		_place_at(spot, space, near)
		return
	if not fallback.is_empty():
		_place_at(fallback, space, near)
	elif _wait > INDOOR_WAIT + 30.0:
		push_warning("hobby_shop: no dry, flat spot near the pad; not built")
		set_process(false)


func _place_at(spot: Dictionary, space, near: bool) -> void:
	var yaw: float = spot.yaw
	var xz: Vector2 = spot.xz
	var f = Ground.footprint_heights(world, space, xz, LOT_HALF + Vector2(0.5, 0.5), yaw, 6, near, spot.median)
	if f.is_empty():
		f = spot
	var floor_y = f.median + 0.05
	var depth = floor_y - f.min + SKIRT_BELOW
	_yaw = yaw
	_lot_center = Vector3(xz.x, floor_y, xz.y)
	var origin = _lot_center - Basis(Vector3.UP, yaw) * Vector3(0, 0, LOT_OFFSET)
	building = Node3D.new()
	building.name = "building"
	var body = StaticBody3D.new()
	body.name = "collision"
	building.add_child(body)
	var b = Builder.new(building, body, hash("hobby_shop"))
	b.visibility_end = 400.0
	_build_shop(b, depth)
	b.finish()
	_spinners = b.spinners
	_add_probe()
	add_child(building)
	building.global_transform = Transform3D(Basis(Vector3.UP, yaw), origin)
	placed = true
	print("hobby_shop: built at %s yaw %d (ground range %.2f m)" % [origin, int(round(rad_to_deg(yaw))), f.max - f.min])


func _ground_upkeep(delta: float) -> void:
	if building == null or drone == null:
		return
	if drone.global_position.distance_to(_lot_center) > 150.0:
		return
	var origin = building.global_position
	if not flattened:
		_check_in -= delta
		if _check_in > 0.0:
			return
		_check_in = 1.0
		if Ground.flatten(world, origin, BUILDING_HALF, _yaw, BLEND_MARGIN, FRONT_APRON):
			flattened = true
			_check_in = 1.5
			Ground.clear_instances_rect(world, _lot_center, LOT_HALF, _yaw)
		return
	_clear_in -= delta
	if _clear_in <= 0.0:
		_clear_in = 2.0
		Ground.clear_instances_rect(world, _lot_center, LOT_HALF, _yaw)
	if _verified >= 3:
		return
	_check_in -= delta
	if _check_in > 0.0:
		return
	_check_in = 4.0
	var space = get_world_3d().direct_space_state
	var worst = 0.0
	var hits = 0
	for u in [-1.0, 0.0, 1.0]:
		for v in [-1.0, 1.0]:
			var p = building.global_transform * Vector3(u * (BUILDING_HALF.x + 0.6), 0, v * (BUILDING_HALF.y + 0.6) + (FRONT_APRON * 0.5 if v > 0 else 0.0))
			var y = Ground.ray_terrain(space, p.x, p.z, origin.y + 20.0, origin.y - 30.0)
			if is_nan(y):
				continue
			hits += 1
			worst = maxf(worst, absf(y - (origin.y - 0.05)))
	if hits < 3:
		return
	if worst > 0.35:
		flattened = false
	else:
		_verified += 1


func _add_probe() -> void:
	var probe = ReflectionProbe.new()
	probe.name = "interior_probe"
	probe.size = Vector3(6.0, 3.0, 5.0)
	probe.position = Vector3(0, 1.7, 0)
	probe.interior = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(1.0, 0.9, 0.75)
	probe.ambient_color_energy = 0.7
	probe.blend_distance = 0.1
	probe.intensity = 0.5
	probe.max_distance = 8.0
	building.add_child(probe)


# --- Geometry -----------------------------------------------------------------------------

## Local frame: y = 0 at the ground, +z the front (towards the pad).
## Shop body x -3..3, z -2.5..2.5, floor at 0.3; porch to z 4.5; mat at z 6.4.
func _build_shop(b, depth: float) -> void:
	b.kinds = {
		WALL: b.K_CLAPBOARD, TRIM: b.K_PAINTED_WOOD, CREAM: b.K_PAINTED_WOOD, ROOF: b.K_CORRUGATED,
		CONCRETE: b.K_CONCRETE, WOOD: b.K_PLANKS, WOOD_D: b.K_WOOD, COUNTER: b.K_WOOD, SHELF: b.K_PLANKS,
		CARDBOARD: b.K_CARDBOARD, METAL: b.K_METAL, SIGN_BG: b.K_PAINTED_WOOD, MAT: b.K_FABRIC,
		MAT_EDGE: b.K_FABRIC, AWNING_A: b.K_FABRIC, AWNING_B: b.K_FABRIC, RED_BOX: b.K_PAINTED_METAL,
		BLUE_BOX: b.K_PAINTED_METAL, YELLOW_BOX: b.K_PAINTED_METAL, BLACK: b.K_PAINTED_METAL,
	}
	# Plinth, floor, porch
	b.cube(-3.4, 3.4, -depth, 0.25, -2.9, 2.9, CONCRETE)
	b.cube(-3.05, 3.05, 0.25, 0.3, -2.55, 2.55, WOOD)
	b.cube(-3.4, 3.4, -depth, 0.18, 2.9, 4.6, CONCRETE)
	b.cube(-3.3, 3.3, 0.18, 0.24, 2.9, 4.5, WOOD_D)
	# Walls: big service window and an open door at the front, a side window.
	var top = 3.0
	b.wall_x(-2.5, -3.075, 3.075, 0.3, top, 0.15, [[-1.2, 0.6, 1.3, 2.2]], WALL)
	b.wall_z(-3.0, -2.425, 2.425, 0.3, top, 0.15, [[-1.0, 0.8, 1.2, 2.2]], WALL)
	b.wall_z(3.0, -2.425, 2.425, 0.3, top, 0.15, [], WALL)
	b.wall_x(2.5, -3.075, 3.075, 0.3, top, 0.15, [[-2.3, 0.9, 1.25, 2.45], [1.5, 2.5, 0.3, 2.35]], WALL)
	b.gable_wall(-3.0, 2.575, top, 4.1, 0.15, [], WALL)
	b.gable_wall(3.0, 2.575, top, 4.1, 0.15, [[-0.3, 0.3, 3.3, 3.75]], WALL)
	b.gable_roof(-3.0, 3.0, 2.5, top, 4.1, 0.35, 0.5, 0.1, [], ROOF)
	# Corner boards and trim
	for x in [-3.1, 3.1]:
		for z in [-2.6, 2.6]:
			b.cube(x - 0.08, x + 0.08, 0.25, top, z - 0.08, z + 0.08, CREAM)
	b.cube(-2.4, 1.0, 2.45, 2.55, 2.5, 2.66, CREAM, false)   # window head
	b.cube(-2.4, -2.3, 1.25, 2.45, 2.5, 2.66, CREAM, false)
	b.cube(0.9, 1.0, 1.25, 2.45, 2.5, 2.66, CREAM, false)
	b.cube(1.4, 2.6, 2.35, 2.45, 2.5, 2.66, TRIM, false)     # door frame
	b.cube(1.4, 1.5, 0.3, 2.35, 2.5, 2.66, TRIM, false)
	b.cube(2.5, 2.6, 0.3, 2.35, 2.5, 2.66, TRIM, false)
	b.cube(-3.15, 3.15, 2.85, 3.0, 2.52, 2.68, TRIM, false)    # fascia
	# Counter in the window, sticking out over the porch
	b.cube(-2.3, 0.9, 0.3, 1.15, 2.05, 2.42, COUNTER)
	b.cube(-2.45, 1.05, 1.15, 1.25, 1.95, 3.05, WOOD_D)
	b.cube(0.45, 0.8, 1.25, 1.45, 2.15, 2.45, METAL)          # till
	b.cube(0.5, 0.75, 1.45, 1.55, 2.2, 2.35, BLACK)
	_mini_whoop(b, Vector3(-1.5, 1.25, 2.6), 0.5)              # demo whoop on the counter
	b.cube(-0.6, -0.1, 1.25, 1.4, 2.3, 2.7, CARDBOARD)        # parts box
	# Awning over the window
	var stripes = 6
	var w = 3.6 / stripes
	for k in stripes:
		var x = -2.5 + w * (k + 0.5)
		b.box(Vector3(w, 0.04, 1.2), Vector3(x, 2.66, 3.13), AWNING_A if k % 2 == 0 else AWNING_B, Vector3(17.0, 0, 0))
	b.cube(-2.5, 1.1, 2.4, 2.48, 3.68, 3.72, AWNING_A, false)
	# Porch posts and a lamp
	for x in [-3.2, 3.2]:
		b.cube(x - 0.07, x + 0.07, 0.24, 2.9, 4.35, 4.49, TRIM)
	b.glow(-0.4, 0.4, 2.5, 2.55, 2.75, 2.95, LAMP)
	var lamp = b.light(Vector3(-0.7, 2.3, 3.2), Color(1.0, 0.85, 0.6), 6.0, 0.8)
	lamp.distance_fade_begin = 80.0
	# Inside: shelves of parts along the back wall, a workbench, a lamp
	for y in [0.9, 1.55, 2.2]:
		b.cube(-2.85, 2.85, y, y + 0.04, -2.42, -1.95, SHELF)
	for x in [-2.85, 0.0, 2.85]:
		b.cube(x - 0.03, x + 0.03, 0.3, 2.5, -2.42, -1.95, WOOD_D)
	var palette = [CARDBOARD, RED_BOX, BLUE_BOX, YELLOW_BOX, CARDBOARD, BLACK]
	var rng = RandomNumberGenerator.new()
	rng.seed = 979
	for y in [0.94, 1.59, 2.24]:
		var x = -2.75
		while x < 2.6:
			var bw = rng.randf_range(0.18, 0.42)
			var bh = rng.randf_range(0.14, 0.42)
			if absf(x) > 0.08 and absf(x + bw) > 0.08 and rng.randf() < 0.85:
				b.cube(x, x + bw, y, y + bh, -2.38, -2.38 + rng.randf_range(0.25, 0.4), palette[rng.randi() % palette.size()], false)
			x += bw + rng.randf_range(0.04, 0.12)
	b.glow(-2.8, 2.8, 2.78, 2.82, -2.3, -2.25, LED)
	b.cube(2.1, 2.9, 0.3, 1.0, -1.6, 0.9, WOOD_D)              # workbench
	b.cube(2.05, 2.95, 1.0, 1.06, -1.65, 0.95, SHELF)
	_mini_whoop(b, Vector3(2.5, 1.06, -0.3), 0.6)
	b.cube(2.3, 2.6, 1.06, 1.2, 0.3, 0.6, RED_BOX)
	var inside = b.light(Vector3(0, 2.6, -0.5), Color(1.0, 0.88, 0.7), 6.5, 1.0)
	inside.distance_fade_begin = 60.0
	b.glow(-0.5, 0.5, 2.88, 2.92, -0.7, -0.3, LAMP)
	# Neon OPEN sign in the side of the window
	b.glow(-2.2, -1.5, 2.15, 2.18, 2.3, 2.33, NEON)
	b.glow(-2.2, -1.5, 1.88, 1.91, 2.3, 2.33, NEON)
	var open = b.label("OPEN", Vector3(-1.85, 2.03, 2.36), 0.0, 0.0035, NEON.lightened(0.3))
	open.outline_modulate = Color(0.5, 0.05, 0.1)
	# Crates by the side wall
	b.cube(-3.95, -3.35, 0.0, 0.6, -1.8, -1.2, CARDBOARD)
	b.cube(-3.9, -3.4, 0.6, 1.05, -1.75, -1.3, CARDBOARD)
	b.cube(-3.95, -3.35, 0.0, 0.5, -1.0, -0.4, WOOD)
	# Roof sign on two posts, with a mascot whoop on top
	for x in [-2.2, 2.2]:
		b.cube(x - 0.06, x + 0.06, 3.6, 4.6, 0.15, 0.27, METAL)
	b.cube(-2.9, 2.9, 4.45, 5.45, 0.27, 0.39, SIGN_BG)
	b.cube(-2.95, 2.95, 4.4, 4.45, 0.25, 0.41, CREAM, false)
	b.cube(-2.95, 2.95, 5.45, 5.5, 0.25, 0.41, CREAM, false)
	var sign_front = b.label("UMPQUA HOBBY & DRONE", Vector3(0, 5.05, 0.41), 0.0, 0.0072, Color(1.0, 0.86, 0.4))
	sign_front.visibility_range_end = 220.0
	var sub = b.label("PARTS · UPGRADES · REPAIRS", Vector3(0, 4.66, 0.41), 0.0, 0.0036, CREAM)
	sub.visibility_range_end = 120.0
	var sign_back = b.label("UMPQUA HOBBY & DRONE", Vector3(0, 5.05, 0.25), 180.0, 0.0072, Color(1.0, 0.86, 0.4))
	sign_back.visibility_range_end = 220.0
	_mascot(b, Vector3(0, 5.5, 0.33))
	# Window sign over the counter
	var counter_sign = b.label("Hover here or land on the mat", Vector3(-0.7, 2.98, 3.75), 0.0, 0.0028, CREAM)
	counter_sign.visibility_range_end = 30.0
	# Landing mat
	var mz = MAT_CENTER.z
	var h = MAT_HALF
	b.cube(-h, h, -0.06, 0.035, mz - h, mz + h, MAT)
	b.cube(-h - 0.08, h + 0.08, -0.06, 0.04, mz - h - 0.08, mz - h, MAT_EDGE)
	b.cube(-h - 0.08, h + 0.08, -0.06, 0.04, mz + h, mz + h + 0.08, MAT_EDGE)
	b.cube(-h - 0.08, -h, -0.06, 0.04, mz - h, mz + h, MAT_EDGE)
	b.cube(h, h + 0.08, -0.06, 0.04, mz - h, mz + h, MAT_EDGE)
	var mat_label = b.label("SHOP", Vector3(0, 0.045, mz + 0.35), 0.0, 0.009, MAT_EDGE)
	mat_label.rotation_degrees = Vector3(-90, 0, 0)
	mat_label.visibility_range_end = 40.0
	var mat_label2 = b.label("land here", Vector3(0, 0.045, mz - 0.45), 0.0, 0.004, CREAM)
	mat_label2.rotation_degrees = Vector3(-90, 0, 0)
	mat_label2.visibility_range_end = 25.0


## A little static whoop (body, four ducts) for the counter and bench.
func _mini_whoop(b, at: Vector3, s: float) -> void:
	b.cube(at.x - 0.06 * s, at.x + 0.06 * s, at.y, at.y + 0.05 * s, at.z - 0.09 * s, at.z + 0.09 * s, BLACK, false)
	for dx in [-1.0, 1.0]:
		for dz in [-1.0, 1.0]:
			var c = at + Vector3(dx * 0.11 * s, 0.0, dz * 0.11 * s)
			b.cube(c.x - 0.07 * s, c.x + 0.07 * s, c.y, c.y + 0.04 * s, c.z - 0.07 * s, c.z + 0.07 * s, RED_BOX, false)


## Big mascot whoop on the roof sign: frame, four ducts, spinning props.
func _mascot(b, at: Vector3) -> void:
	var s = 1.0
	b.cube(at.x - 0.08, at.x + 0.08, at.y, at.y + 0.35, at.z - 0.05, at.z + 0.05, METAL)  # mast
	var c0 = at + Vector3(0, 0.35, 0)
	b.cube(c0.x - 0.18, c0.x + 0.18, c0.y, c0.y + 0.12, c0.z - 0.28, c0.z + 0.28, BLACK)
	b.cube(c0.x - 0.12, c0.x + 0.12, c0.y + 0.12, c0.y + 0.2, c0.z - 0.1, c0.z + 0.22, RED_BOX)  # canopy
	for dx in [-1.0, 1.0]:
		for dz in [-1.0, 1.0]:
			var c = c0 + Vector3(dx * 0.42 * s, 0.02, dz * 0.42 * s)
			# Duct: a ring of 10 boxes
			for k in 10:
				var a = k * TAU / 10.0
				var p = c + Vector3(cos(a) * 0.3, 0.06, sin(a) * 0.3)
				b.box(Vector3(0.2, 0.12, 0.04), p, AWNING_A, Vector3(0, rad_to_deg(PI * 0.5 - a), 0), false)
			b.beam(c0 + Vector3(0, 0.05, 0), c + Vector3(0, 0.03, 0), 0.06, BLACK, false)
			var sp = b.spinner(c + Vector3(0, 0.08, 0), Vector3.UP, 18.0 * dx * dz)
			sp.box(Vector3(0.52, 0.015, 0.07), Vector3.ZERO, CREAM, Vector3.ZERO, false)
			sp.box(Vector3(0.07, 0.015, 0.52), Vector3.ZERO, CREAM, Vector3.ZERO, false)
