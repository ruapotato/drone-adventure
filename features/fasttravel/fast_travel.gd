extends Control
## Fast-travel map, opened from the pause menu (pause_screen.gd adds it under
## its root and calls open()). A top-down map (terrain shading from the
## surface function, roads, the Sutherlin basin, relay towers, the home pad,
## the drone) and a list of destinations: home (the spawn pad) and every
## RESTORED relay tower (features/campaign towers + relays_restored).
## Choosing one "autopilots" there: the pause closes, a quick fade, the drone
## is moved above the spot (frozen until the ground there has collision),
## set down still and level, then a short cooldown. Not while wanted
## (features/wanted stars), during the boss fight, or while carrying a load.
## Gamepad: up/down picks, ui_accept goes, ui_cancel backs out.

signal closed

const UiTheme = preload("res://features/frontend/ui_theme.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const COOLDOWN := 30.0
const MAP_RES := 112              # terrain samples per side
const BASIN_X := [-1330.0, 1300.0]  # features/terrain/build_umpqua_surface.gd (full-floor box)
const BASIN_Z := [250.0, 940.0]
const FADE := 0.35

var world: Node
var drone: Node
var pause_screen: Node
var list: VBoxContainer
var status: Label
var map: Control
var dests: Array = []            # [{"name", "pos": Vector3, "id"}]
var focus_i := 0
var cooldown_left := 0.0
var _tex: ImageTexture
var _tex_rect := Rect2()         # world xz rect the texture covers
var _view := Rect2()             # world xz rect shown
var _fade_layer: CanvasLayer
var _fade: ColorRect
var _travel := {}                # in-progress autopilot


func setup(w: Node, d: Node, ps: Node) -> void:
	world = w
	drone = d
	pause_screen = ps


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)  # size to the screen, not 0x0
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UiTheme.scrim(0.6))
	var panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID))
	# Anchor to the centre FIRST, then offset by half the size (setting the
	# position before the anchors left the map hanging off-screen).
	panel.custom_minimum_size = Vector2(1240, 760)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -620
	panel.offset_right = 620
	panel.offset_top = -380
	panel.offset_bottom = 380
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.offset_left = -620
	panel.offset_right = 620
	panel.offset_top = -380
	panel.offset_bottom = 380
	add_child(panel)
	var col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(UiTheme.heading("Fast travel"))
	var row = HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 18)
	col.add_child(row)
	map = Control.new()
	map.custom_minimum_size = Vector2(620, 600)
	map.clip_contents = true
	map.draw.connect(_draw_map)
	row.add_child(map)
	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	row.add_child(right)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	status = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.GOLD)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(status)
	col.add_child(UiTheme.hint_bar([["A / Enter", "Travel"], ["B / Esc", "Back"]]))
	visible = false
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 60
	_fade_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_layer.add_child(_fade)


# --- Availability ------------------------------------------------------------

## "" if fast travel is allowed now, else the reason.
func blocked_reason(ignore_cooldown := false) -> String:
	if world == null or drone == null or not is_instance_valid(drone):
		return "No drone."
	if drone.get("tutorial_mode"):
		return "Not in flight school."
	if not _travel.is_empty():
		return "Already travelling."
	if cooldown_left > 0.0 and not ignore_cooldown:
		return "Autopilot cooling down: %d s." % ceili(cooldown_left)
	var wanted = get_tree().get_first_node_in_group("wanted")
	if wanted and wanted.has_method("get_status") and int(wanted.get_status().get("stars", 0)) > 0:
		return "Unavailable while you're wanted."
	if world.get("boss_life") != null:
		return "Unavailable during the mothership fight."
	if bool(drone.get("dead")):
		return "Unavailable right now."
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui and ui.has_method("carrying_text") and ui.carrying_text() != "":
		return "Drop what you're carrying first."
	return ""


func destinations() -> Array:
	var out = []
	if world and world.get("spawn"):
		out.append({"id": "home", "name": "Home pad", "pos": world.spawn.global_position})
	var camp = world.get_node_or_null("campaign") if world else null
	if camp and camp.get("towers") is Dictionary and drone and drone.get("inventory") is Dictionary:
		var restored: Array = drone.inventory.get("relays_restored", [])
		for id in camp.towers:
			var r = camp.towers[id]
			if not (id in restored):
				continue
			var p: Vector3 = r.node.global_position if is_instance_valid(r.get("node")) else r.get("base", r.pos)
			out.append({"id": id, "name": str(r.get("name", id)), "pos": p})
	return out


# --- Open / close ------------------------------------------------------------

func open() -> void:
	dests = destinations()
	for c in list.get_children():
		c.queue_free()
	var why = blocked_reason()
	var btns = []
	for i in dests.size():
		var d = dests[i]
		var b = UiTheme.button(d.name, UiTheme.FONT_BODY)
		b.custom_minimum_size.y = 52
		b.disabled = why != ""
		b.focus_entered.connect(func():
			focus_i = i
			map.queue_redraw())
		b.pressed.connect(func(): travel_to(i))
		list.add_child(b)
		btns.append(b)
	UiTheme.chain_focus(btns)
	status.text = why if why != "" else "Pick a destination. Restore more relay towers to add stops."
	_fit_view()
	visible = true
	focus_i = 0
	if not btns.is_empty():
		if why == "":
			btns[0].grab_focus.call_deferred()
		else:
			btns[0].focus_mode = Control.FOCUS_ALL
			btns[0].grab_focus.call_deferred()
	map.queue_redraw()


func close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close") or event.is_action_pressed("pause"):
		close()
		get_viewport().set_input_as_handled()


# --- Map -----------------------------------------------------------------------

func _fit_view() -> void:
	var pts = []
	for d in dests:
		pts.append(Vector2(d.pos.x, d.pos.z))
	if drone:
		pts.append(Vector2(drone.global_position.x, drone.global_position.z))
	var r = Rect2(pts[0], Vector2.ZERO) if not pts.is_empty() else Rect2(-400, -400, 800, 800)
	for p in pts:
		r = r.expand(p)
	r = r.grow(260.0)
	var side = maxf(maxf(r.size.x, r.size.y), 900.0)
	var c = r.get_center()
	_view = Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side))
	if _tex == null or not _tex_rect.encloses(_view) or _tex_rect.size.x > _view.size.x * 2.5:
		_bake_terrain(_view.grow(_view.size.x * 0.15))


func _bake_terrain(rect: Rect2) -> void:
	_tex_rect = rect
	var img = Image.create(MAP_RES, MAP_RES, false, Image.FORMAT_RGB8)
	var hs = PackedFloat32Array()
	hs.resize(MAP_RES * MAP_RES)
	var have = TQ.available()
	for k in MAP_RES:
		for i in MAP_RES:
			var x = rect.position.x + (i + 0.5) / MAP_RES * rect.size.x
			var z = rect.position.y + (k + 0.5) / MAP_RES * rect.size.y
			var h = TQ.surface_height(x, z) if have else NAN
			hs[k * MAP_RES + i] = h if not is_nan(h) else -46.0
	var cell = rect.size.x / MAP_RES
	for k in MAP_RES:
		for i in MAP_RES:
			var h = hs[k * MAP_RES + i]
			var hx = hs[k * MAP_RES + mini(i + 1, MAP_RES - 1)] - hs[k * MAP_RES + maxi(i - 1, 0)]
			var hz = hs[mini(k + 1, MAP_RES - 1) * MAP_RES + i] - hs[maxi(k - 1, 0) * MAP_RES + i]
			var shade = clampf(0.75 - (hx + hz) / (cell * 2.0) * 0.9, 0.35, 1.15)
			var c: Color
			if h < TQ.WATER_Y + 0.05:
				c = Color(0.18, 0.36, 0.55)
			else:
				var t = clampf((h + 46.0) / 260.0, 0.0, 1.0)
				c = Color(0.32, 0.46, 0.25).lerp(Color(0.55, 0.5, 0.38), t).lerp(Color(0.85, 0.85, 0.85), clampf((h - 250.0) / 200.0, 0.0, 1.0))
				c = c * shade
			img.set_pixel(i, k, Color(c.r, c.g, c.b))
	_tex = ImageTexture.create_from_image(img)


func _to_map(p: Vector2) -> Vector2:
	var s = map.size
	return (p - _view.position) / _view.size * s


func _draw_map() -> void:
	if _tex == null:
		return
	var s = map.size
	var a = _to_map(_tex_rect.position)
	var b = _to_map(_tex_rect.end)
	map.draw_texture_rect(_tex, Rect2(a, b - a), false)
	# The town.
	var ta = _to_map(Vector2(BASIN_X[0], BASIN_Z[0]))
	var tb = _to_map(Vector2(BASIN_X[1], BASIN_Z[1]))
	map.draw_rect(Rect2(ta, tb - ta), Color(0.9, 0.8, 0.6, 0.18))
	map.draw_rect(Rect2(ta, tb - ta), Color(0.9, 0.8, 0.6, 0.5), false, 2.0)
	var font = ThemeDB.fallback_font
	map.draw_string(font, (ta + tb) * 0.5 - Vector2(40, 0), "Sutherlin", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 0.95, 0.85))
	# Roads.
	var roads = world.get_node_or_null("roads") if world else null
	if roads and roads.get("plan") is Dictionary:
		for r in roads.plan.get("roads", []):
			var pts: PackedVector2Array = r.pts
			var line = PackedVector2Array()
			for j in range(0, pts.size(), 4):
				line.append(_to_map(pts[j]))
			line.append(_to_map(pts[pts.size() - 1]))
			if line.size() >= 2:
				map.draw_polyline(line, Color(0.95, 0.95, 0.9, 0.85) if r.kind == "paved" else Color(0.9, 0.65, 0.35, 0.8), 2.0 if r.kind == "paved" else 1.4)
	# Relay towers (all known; restored ones bright).
	var camp = world.get_node_or_null("campaign") if world else null
	if camp and camp.get("towers") is Dictionary:
		var restored: Array = drone.inventory.get("relays_restored", []) if drone and drone.get("inventory") is Dictionary else []
		for id in camp.towers:
			var r = camp.towers[id]
			var p: Vector3 = r.node.global_position if is_instance_valid(r.get("node")) else r.get("base", r.pos)
			var q = _to_map(Vector2(p.x, p.z))
			var on = id in restored
			map.draw_circle(q, 6.0, Color(0.35, 1.0, 0.5) if on else Color(0.55, 0.55, 0.6))
			map.draw_circle(q, 6.0, Color(0, 0, 0, 0.7), false, 1.5)
	# Destinations: the focused one ringed and labelled.
	for i in dests.size():
		var d = dests[i]
		var q = _to_map(Vector2(d.pos.x, d.pos.z))
		if d.id == "home":
			map.draw_rect(Rect2(q - Vector2(7, 7), Vector2(14, 14)), Color(1.0, 0.82, 0.3))
		if i == focus_i:
			map.draw_arc(q, 14.0, 0, TAU, 28, Color(1.0, 0.82, 0.3), 3.0)
			map.draw_string(font, q + Vector2(16, -10), d.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1))
	# The drone.
	if drone:
		var dp = _to_map(Vector2(drone.global_position.x, drone.global_position.z))
		var fwd = -drone.global_transform.basis.z
		var dir = Vector2(fwd.x, fwd.z).normalized() if Vector2(fwd.x, fwd.z).length() > 0.01 else Vector2.UP
		var side = Vector2(-dir.y, dir.x)
		map.draw_colored_polygon(PackedVector2Array([dp + dir * 11.0, dp - dir * 7.0 + side * 7.0, dp - dir * 7.0 - side * 7.0]), Color(0.3, 0.85, 1.0))
	map.draw_rect(Rect2(Vector2.ZERO, s), Color(1, 1, 1, 0.25), false, 2.0)


# --- Autopilot -------------------------------------------------------------------

func travel_to(i: int) -> void:
	var why = blocked_reason()
	if why != "" or i < 0 or i >= dests.size():
		status.text = why
		return
	var d = dests[i]
	visible = false
	if pause_screen and pause_screen.has_method("set_paused"):
		pause_screen.set_paused(false)
	# Travelling out of the dogfight arena ends the arena: back to the ordinary drone, gun and HUD.
	var df = get_tree().get_first_node_in_group("dogfight")
	if df != null and df.has_method("abandon"):
		df.abandon()
	_travel = {"phase": "out", "t": 0.0, "dest": d, "target": d.pos, "wait": 0.0}


## Autopilot to the home pad, then call `then` (Replay training starts the
## course there). Ignores the cooldown; "" if under way, else why not.
func travel_home(then := Callable()) -> String:
	var why = blocked_reason(true)
	if why != "":
		return why
	for d in destinations():
		if d.id == "home":
			_travel = {"phase": "out", "t": 0.0, "dest": d, "target": d.pos, "wait": 0.0, "then": then, "quiet": true}
			return ""
	return "No home pad."


func _process(delta: float) -> void:
	if cooldown_left > 0.0 and not get_tree().paused:
		cooldown_left = maxf(0.0, cooldown_left - delta)
	if _travel.is_empty():
		return
	if not is_instance_valid(drone):
		_travel = {}
		_fade.color.a = 0.0
		return
	_travel.t += delta
	match str(_travel.phase):
		"out":
			_fade.color.a = clampf(_travel.t / FADE, 0.0, 1.0)
			if _travel.t >= FADE:
				_travel.phase = "move"
				_travel.t = 0.0
				# Park the drone high above the spot, frozen, until the
				# ground there streams in.
				drone.freeze = true
				_place(_travel.target + Vector3(0, 30.0, 0))
		"move":
			_fade.color.a = 1.0
			var spot = _landing_spot(_travel.target)
			if spot != null or _travel.t > 6.0:
				var p = spot if spot != null else _travel.target + Vector3(0, 1.0, 0)
				_place(p + Vector3(0, 0.25, 0))
				drone.freeze = false
				_travel.phase = "in"
				_travel.t = 0.0
		"in":
			_fade.color.a = 1.0 - clampf(_travel.t / FADE, 0.0, 1.0)
			if _travel.t >= FADE:
				_fade.color.a = 0.0
				cooldown_left = COOLDOWN
				var ui = get_tree().get_first_node_in_group("ui_hud")
				if ui and ui.has_method("toast") and not _travel.get("quiet", false):
					ui.toast("Autopilot: arrived at %s." % _travel.dest.name, 3.0)
				var then: Callable = _travel.get("then", Callable())
				_travel = {}
				if then.is_valid():
					then.call()


## Still, level and with motors idle at p (as features/wanted's capture does).
func _place(p: Vector3) -> void:
	drone.global_position = p
	drone.rotation = Vector3(0.0, drone.rotation.y, 0.0)
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	if "last_velocity" in drone:
		drone.last_velocity = Vector3.ZERO
	if "motor_thrust" in drone:
		drone.motor_thrust = 0.0
	if "spawn_grace" in drone:
		drone.spawn_grace = 2.0
	drone.reset_physics_interpolation()


## A clear, fairly flat surface a few metres beside the destination (not on
## the tower itself), found with physics rays; null until collision is in.
func _landing_spot(target: Vector3):
	var space = drone.get_world_3d().direct_space_state
	var home = _travel.dest.id == "home"
	var offs = [Vector2.ZERO] if home else []
	for k in 8:
		var a = k * TAU / 8.0
		offs.append(Vector2(cos(a), sin(a)) * 6.0)
	for o in offs:
		var from = Vector3(target.x + o.x, target.y + 40.0, target.z + o.y)
		var q = PhysicsRayQueryParameters3D.create(from, from - Vector3(0, 80.0, 0))
		q.exclude = [drone.get_rid()]
		q.collide_with_areas = false
		var hit = space.intersect_ray(q)
		if hit.is_empty() or hit.normal.y < 0.8:
			continue
		if absf(hit.position.y - target.y) > 25.0:
			continue
		# Head room: nothing just above the spot.
		var up = PhysicsRayQueryParameters3D.create(hit.position + Vector3(0, 0.1, 0), hit.position + Vector3(0, 3.0, 0))
		up.exclude = [drone.get_rid()]
		if not space.intersect_ray(up).is_empty():
			continue
		return hit.position
	return null
