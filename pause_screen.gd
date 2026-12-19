extends CanvasLayer
## Pause menu (instanced as "pause_screen" under world.tscn, tutorial_mode.tscn
## and the old test worlds).
##
## Kept contracts:
##  * this node's `visible` IS the paused flag: drone.is_paused(), the hoop /
##    mission HUDs and world.pause() / tutorial pause() all read or toggle it.
##  * pausing is a real pause: get_tree().paused (this node and the music run
##    with PROCESS_MODE_ALWAYS, so the music keeps playing).
##  * a Button named "resume" (the tutorial renames it "Next").

const UiTheme = preload("res://features/frontend/ui_theme.gd")
const SaveSlots = preload("res://features/frontend/save_slots.gd")
const FastTravel = preload("res://features/fasttravel/fast_travel.gd")

var drone
var world
var startup_screen

var root: Control
var panel: PanelContainer
var menu: VBoxContainer
var info_label: Label
var toast_label: Label
var buttons: Array = []
var resume_button: Button
var journal_button: Button
var save_button: Button
var settings_screen
var confirm: Control
var confirm_label: Label
var confirm_yes: Button
var confirm_no: Button
var _confirm_action := ""
var _journal_open := false
var _toast_left := 0.0
var _was_visible := false
var travel_button: Button
var fast_travel: Control


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	world = _find_world()
	drone = world.find_child("drone", false) if world else null
	startup_screen = world.get_parent() if world else null
	_build()
	var ach = load("res://features/achievements/achievements.gd").new()  # the manager (group "achievements")
	ach.name = "achievements"
	add_child(ach)
	var rep = load("res://features/replay/replay.gd").new()  # completion tracker, ghosts, valley events (group "replay")
	rep.name = "replay"
	add_child(rep)
	_was_visible = visible
	visibility_changed.connect(_on_visibility_changed)
	if visible:
		_on_visibility_changed()


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _fe():
	return get_node_or_null("/root/Frontend")


func _tutorial() -> bool:
	return drone != null and bool(drone.get("tutorial_mode"))


# =============================================================================
# Layout
# =============================================================================

func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	add_child(root)
	var scrim = UiTheme.scrim(0.0)
	scrim.color = Color(0, 0, 0, 0)
	root.add_child(scrim)
	# Darken toward the left where the menu sits; the paused world stays visible.
	var grad_rect = TextureRect.new()
	var g = Gradient.new()
	g.set_color(0, Color(0.0, 0.01, 0.02, 0.86))
	g.set_color(1, Color(0.0, 0.01, 0.02, 0.25))
	var gt = GradientTexture2D.new()
	gt.gradient = g
	gt.width = 64
	gt.height = 4
	grad_rect.texture = gt
	grad_rect.stretch_mode = TextureRect.STRETCH_SCALE
	grad_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	grad_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(grad_rect)

	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_BG, 14, 40))
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = 140
	panel.offset_right = 640
	# Taller and higher: the menu grew (beacons, spare props, batteries, fast
	# travel) and its bottom buttons were falling off the screen.
	panel.offset_top = -505
	panel.offset_bottom = 485
	root.add_child(panel)
	var col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	var title = UiTheme.heading("PAUSED")
	title.add_theme_font_size_override("font_size", 56)
	col.add_child(title)
	info_label = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.FAINT)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(info_label)
	var gap = Control.new()
	gap.custom_minimum_size.y = 18
	col.add_child(gap)
	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 4)
	col.add_child(menu)
	# Order: back to flying, the map, then the things you pause to USE (a
	# beacon to drop, a battery, a prop), and only then pages and settings.
	resume_button = _add_button("resume", "Resume", _on_resume)
	travel_button = _add_button("fast_travel", "Fast travel (map)", _open_fast_travel)
	beacon_button = _add_button("beacon", "Drop relay beacon", _on_drop_beacon)
	battery_button = _add_button("emergency_battery", "Use emergency battery", _on_use_battery)
	prop_button = _add_button("spare_prop", "Replace a prop", _on_replace_prop)
	cloak_button = _add_button("ufo_cloak", "Sugar-Coat Cloak", _on_toggle_cloak)
	journal_button = _add_button("journal", "Journal", _open_journal)
	_add_button("achievements_page", "Achievements", _open_achievements)
	_add_button("completion_page", "Valley Completion", _open_completion)
	_add_button("settings", "Settings", func(): _open_settings(0))
	_add_button("controls", "Controls", func(): _open_settings(3))
	save_button = _add_button("save", "Save game", _on_save)
	training_button = _add_button("training", "Replay training", _on_training)
	_add_button("exit", "Quit to title", func(): _ask("title"))
	_add_button("quit", "Quit game", func(): _ask("quit"))
	var spacer = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	toast_label = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.GREEN)
	col.add_child(toast_label)
	col.add_child(UiTheme.hint_bar([["A / Enter", "Select"], ["B / Esc", "Resume"]]))

	_build_confirm()
	fast_travel = FastTravel.new()
	fast_travel.name = "FastTravel"
	fast_travel.setup(world, drone, self)
	# Child of this layer, not of `root`: it has to keep running (fade and
	# autopilot) after the pause closes and root is hidden.
	add_child(fast_travel)
	fast_travel.closed.connect(_close_fast_travel)
	settings_screen = load("res://settings.tscn").instantiate()
	settings_screen.name = "SettingsScreen"
	root.add_child(settings_screen)
	settings_screen.closed.connect(_on_settings_closed)
	# find_child() only walks owned nodes: own the menu path so
	# tutorial_mode.gd's find_child("resume") finds the button.
	for n in [root, panel, panel.get_child(0), menu] + buttons:
		n.owner = self


func _add_button(node_name: String, text: String, cb: Callable) -> Button:
	var b = UiTheme.button(text, 24)
	b.name = node_name
	b.custom_minimum_size.y = 40
	# Compact rows: with every entry showing (cloak, spare prop, training) the
	# 60 px rows pushed "Quit game" and the hint bar off the bottom of 1080.
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var sb = UiTheme.get_theme().get_stylebox(st, "Button").duplicate()
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(func():
		_sfx("select")
		cb.call())
	b.mouse_entered.connect(func():
		if b.is_visible_in_tree() and not b.disabled:
			b.grab_focus())
	menu.add_child(b)
	buttons.append(b)
	return b


func _build_confirm() -> void:
	confirm = Control.new()
	confirm.set_anchors_preset(Control.PRESET_FULL_RECT)
	confirm.add_child(UiTheme.scrim(0.55))
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 40))
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -400
	p.offset_right = 400
	p.offset_top = -140
	p.offset_bottom = 140
	confirm.add_child(p)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	confirm_label = UiTheme.label("", 30, UiTheme.WHITE, true)
	confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(confirm_label)
	var h = HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 24)
	v.add_child(h)
	confirm_yes = UiTheme.button("Yes")
	confirm_no = UiTheme.button("Cancel")
	for b in [confirm_yes, confirm_no]:
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(220, 60)
		h.add_child(b)
		b.mouse_entered.connect(func(): b.grab_focus())
	UiTheme.chain_row([confirm_yes, confirm_no])
	confirm_yes.pressed.connect(func():
		_sfx("select")
		var a = _confirm_action
		_close_confirm()
		_do(a))
	confirm_no.pressed.connect(_close_confirm)
	confirm.visible = false
	root.add_child(confirm)


# =============================================================================
# Behaviour
# =============================================================================

func set_paused(on: bool) -> void:
	visible = on
	Engine.time_scale = 1.0
	get_tree().paused = on


func _loading() -> bool:
	var ls = get_tree().get_first_node_in_group("loading_screen")
	return ls != null and ls.visible


func _on_visibility_changed() -> void:
	if visible == _was_visible:
		return
	_was_visible = visible
	if visible:
		root.visible = true
		confirm.visible = false
		settings_screen.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_refresh()
		_focus.call_deferred(resume_button)
	else:
		if _journal_open and journal_page != null:
			journal_page.close()
		settings_screen.visible = false
		confirm.visible = false
		if fast_travel.visible:
			fast_travel.visible = false
			root.visible = true


func _open_fast_travel() -> void:
	root.visible = false
	fast_travel.open()


func _close_fast_travel() -> void:
	_sfx("back")
	if visible:
		root.visible = true
		_focus.call_deferred(travel_button)


var beacon_button: Button
var prop_button: Button
var battery_button: Button
var cloak_button: Button

## features/candy_city: the anti-UFO cloak is a part in the "cloak" slot;
## this switches it on (fitted) or off anywhere.
func _on_toggle_cloak() -> void:
	var lo = get_tree().get_first_node_in_group("drone_loadout")
	if lo == null or not lo.owns("cloak_sugar"):
		return
	var why = lo.equip("cloak_none" if lo.equipped("cloak_sugar") else "cloak_sugar")
	if why != "":
		_toast(why, false)
	_refresh_field_items()

## Swap in a spare pack: full charge, anywhere.
func _on_use_battery() -> void:
	var inv = drone.inventory
	if int(inv.get("emergency_battery", 0)) <= 0 or drone.dead:
		return
	inv["emergency_battery"] = int(inv["emergency_battery"]) - 1
	drone.power_cell = drone.max_power_cell
	drone.save_game()
	if world and world.has_method("message"):
		world.message("Swapped in an emergency battery: full charge.")
	_toast("Emergency battery swapped in: full charge.")   # the world message is hidden behind this menu
	_refresh_field_items()
	if battery_button.disabled:
		_focus(resume_button)   # do not leave the highlight on a greyed-out row

## Flight training (features/training): skip it while it runs, replay it after.
var training_button: Button

func _training() -> Node:
	var tr = get_tree().get_first_node_in_group("training")
	return tr if tr != null and tr.has_method("is_active") else null

func _on_training() -> void:
	var tr = _training()
	set_paused(false)
	if tr == null:
		return
	if tr.is_active():
		tr.skip()
		return
	# The course is laid out by the home pad: fly the drone there first.
	if drone and world and world.get("spawn") and fast_travel \
			and drone.global_position.distance_to(world.spawn.global_position) > 12.0:
		var why = fast_travel.travel_home(tr.replay)
		if why == "":
			return
		var ui = get_tree().get_first_node_in_group("ui_hud")
		if ui and ui.has_method("toast"):
			ui.toast("Training is at the home pad. %s" % why, 4.0)
		return
	tr.replay()

func _refresh_field_items() -> void:
	var inv = drone.inventory if drone and drone.get("inventory") is Dictionary else {}
	var beacons = int(inv.get("relay_beacon", 0))
	beacon_button.text = "Drop relay beacon (%d)" % beacons
	beacon_button.disabled = beacons <= 0
	var camp = get_node_or_null("../campaign")
	var why = str(camp.beacon_blocked_reason()) if camp and camp.has_method("beacon_blocked_reason") else ""
	beacon_button.tooltip_text = why
	if why != "" and beacons > 0:
		beacon_button.text = "Drop relay beacon (%d): buoy dead" % beacons
	var spares = int(inv.get("spare_prop", 0))
	var dmg = world.get_node_or_null("damage/prop_damage") if world else null
	if dmg == null:
		dmg = get_tree().get_first_node_in_group("prop_damage")
	var damaged = dmg != null and dmg.has_method("is_damaged") and dmg.is_damaged()
	prop_button.text = "Replace a prop (%d spare%s)" % [spares, "" if spares == 1 else "s"]
	prop_button.disabled = spares <= 0 or not damaged
	var packs = int(inv.get("emergency_battery", 0))
	battery_button.text = "Use emergency battery (%d)" % packs
	battery_button.disabled = packs <= 0 or (drone != null and drone.power_cell >= drone.max_power_cell - 0.5)
	var lo = get_tree().get_first_node_in_group("drone_loadout")
	cloak_button.visible = lo != null and lo.owns("cloak_sugar")
	if cloak_button.visible:
		cloak_button.text = "Sugar-Coat Cloak: " + ("ON  (switch off)" if lo.equipped("cloak_sugar") else "OFF  (switch on)")
	var tut = _tutorial()
	var tr = _training()
	training_button.visible = tr != null and not tut
	if tr != null:
		training_button.text = "Skip training" if tr.is_active() else "Replay training"
	battery_button.visible = not tut
	beacon_button.visible = not tut
	prop_button.visible = not tut and dmg != null


## Swap the most damaged prop for a spare from the pack.
func _on_replace_prop() -> void:
	var dmg = get_tree().get_first_node_in_group("prop_damage")
	var inv = drone.inventory
	if dmg == null or int(inv.get("spare_prop", 0)) <= 0 or not dmg.has_method("replace_worst_prop"):
		return
	if dmg.replace_worst_prop():
		inv["spare_prop"] = int(inv["spare_prop"]) - 1
		drone.save_game()
	_refresh_field_items()


func _refresh() -> void:
	_refresh_field_items()
	var tut = _tutorial()
	journal_button.visible = get_tree().get_first_node_in_group("journal") != null and not tut
	travel_button.visible = not tut and drone != null and drone.get("inventory") is Dictionary
	save_button.visible = not tut and drone != null and drone.get("save_file") != null
	var lines = []
	if tut:
		lines.append("Flight school")
	elif drone and drone.get("inventory") is Dictionary:
		var inv = drone.inventory
		lines.append(str(inv.get("name", "Tiny Drone")))
		var slot = SaveSlots.slot_from_path(str(drone.get("save_file")))
		var bits = ["%d crystals" % int(float(inv.get("crystals", 0)))]
		if slot >= 0:
			bits.append(SaveSlots.fmt_play_time(SaveSlots.play_time(slot)) + " played")
		lines.append("   ·   ".join(bits))
	info_label.text = "\n".join(lines)
	var vis = []
	for b in buttons:
		if b.visible:
			vis.append(b)
	UiTheme.chain_focus(vis)


func _focus(c: Control) -> void:
	var fe = _fe()
	if fe:
		fe.quiet_focus()
	if c and c.is_visible_in_tree():
		c.grab_focus()


func _on_resume() -> void:
	set_paused(false)


## Unpause, then drop a relay beacon where the drone is (campaign checks
## stock, spacing and the network limit and says why if it can't).
func _on_drop_beacon() -> void:
	set_paused(false)
	var c = get_node_or_null("../campaign")  # pause_screen and campaign are both children of world
	if c and c.has_method("try_drop_beacon"):
		c.call_deferred("try_drop_beacon", true)


func _open_settings(tab: int) -> void:
	settings_screen.open(tab, buttons[2] if tab == 3 else buttons[1])
	panel.visible = false


func _on_settings_closed() -> void:
	panel.visible = true
	_refresh()


var achievements_page: Control

var completion_page: Control

func _open_completion() -> void:
	if completion_page == null:
		completion_page = load("res://features/replay/completion_page.gd").new()
		root.add_child(completion_page)
		completion_page.closed.connect(func(): panel.visible = true)
	panel.visible = false
	completion_page.open(menu.get_node("completion_page"))


func _open_achievements() -> void:
	if achievements_page == null:
		achievements_page = load("res://features/achievements/achievements_page.gd").new()
		root.add_child(achievements_page)
		achievements_page.closed.connect(func(): panel.visible = true)
	panel.visible = false
	achievements_page.open(menu.get_node("achievements_page"))


## The Journal page (features/journal/journal_page.gd): the main story, the
## side quests (A tracks one: the HUD headline and arrow follow it) and the
## logs. Also opened by [J] / R3 while flying (open_journal(true)): then
## closing it resumes the game instead of showing this menu.
var journal_page: Control
var _journal_from_shortcut := false

func _open_journal() -> void:
	open_journal(false)


func open_journal(from_shortcut: bool) -> void:
	if journal_page == null:
		journal_page = load("res://features/journal/journal_page.gd").new()
		journal_page.name = "JournalPage"
		root.add_child(journal_page)
		journal_page.closed.connect(_close_journal)
	if from_shortcut:
		if visible or _loading() or _tutorial():
			return
		set_paused(true)
	_journal_from_shortcut = from_shortcut
	_journal_open = true
	root.visible = true
	panel.visible = false
	journal_page.open(null if from_shortcut else journal_button)


func _close_journal() -> void:
	_journal_open = false
	panel.visible = true
	if _journal_from_shortcut:
		_journal_from_shortcut = false
		set_paused(false)
	elif visible:
		_focus(journal_button)


func _on_save() -> void:
	var fe = _fe()
	var ok = fe.save_now() if fe else false
	_toast("Game saved" if ok else "Couldn't save", ok)


func _toast(text: String, ok := true) -> void:
	toast_label.text = text
	toast_label.add_theme_color_override("font_color", UiTheme.GREEN if ok else UiTheme.RED)
	_toast_left = 2.5


func _ask(action: String) -> void:
	if _tutorial() or action == "":
		_do(action)
		return
	_confirm_action = action
	confirm_label.text = "Return to the title screen?" if action == "title" else "Quit Drone Adventure?"
	confirm_label.text += "\nYour progress will be saved."
	confirm.visible = true
	_focus(confirm_no)


func _close_confirm() -> void:
	var was = _confirm_action
	confirm.visible = false
	_confirm_action = ""
	_focus(buttons[5] if was == "title" else buttons[6])


func _do(action: String) -> void:
	var fe = _fe()
	match action:
		"title":
			if fe:
				fe.save_now()
			if startup_screen and startup_screen.has_method("reset_game"):
				startup_screen.reset_game()
			else:
				set_paused(false)
				get_tree().change_scene_to_file("res://main_menu.tscn")
		"quit":
			if fe:
				fe.quit_game()
			else:
				get_tree().quit()


func _process(delta: float) -> void:
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0:
			toast_label.text = ""


func _unhandled_input(event: InputEvent) -> void:
	if _loading():
		return
	if not visible:
		if event.is_action_pressed("pause") and not event.is_echo():
			set_paused(true)
			get_viewport().set_input_as_handled()
		return
	# Paused
	if _journal_open:
		return  # (the page handles its own buttons)
	if settings_screen.visible or fast_travel.visible:
		return  # (the map handles its own ui_cancel)
	# Nothing focused (mouse click on empty space): a gamepad press puts
	# focus back instead of doing nothing.
	if UiTheme.is_nav_event(event):
		var fo = get_viewport().gui_get_focus_owner()
		if fo == null or not fo.is_visible_in_tree():
			_focus(confirm_no if confirm.visible else resume_button)
			get_viewport().set_input_as_handled()
		return
	if confirm.visible:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
			_sfx("back")
			_close_confirm()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		_sfx("back")
		set_paused(false)
		get_viewport().set_input_as_handled()


func _sfx(kind: String) -> void:
	var fe = _fe()
	if fe:
		fe.sfx(kind)
