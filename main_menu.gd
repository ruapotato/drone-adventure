extends Node
## Title screen: live flyover backdrop (features/frontend/backdrop.gd), the
## main menu, the save-slot browser (Continue / New Game / Load, rename,
## delete), settings, controls and credits. Mouse, keyboard and gamepad all
## drive the same focus-based UI (ui_up/ui_down/ui_accept/ui_cancel).
##
## Starting a game makes a startup_screen.tscn session the current scene;
## it shows the loading screen and owns the world.

const UiTheme = preload("res://features/frontend/ui_theme.gd")
const SaveSlots = preload("res://features/frontend/save_slots.gd")
const Backdrop = preload("res://features/frontend/backdrop.gd")

var backdrop: Node3D
var ui: CanvasLayer
var root: Control
var chrome: Control
var menu: VBoxContainer
var menu_buttons := {}
var continue_sub: Label
var slot_panel: PanelContainer
var slot_title: Label
var slot_list: VBoxContainer
var slot_cards: Array = []
var slot_mode := "load"          # "load" or "new"
var name_dialog: Control
var name_edit: LineEdit
var name_title: Label
var name_start: Button
var name_cancel: Button
var _name_slot := -1
var _name_rename := false
var confirm: Control
var confirm_label: Label
var confirm_yes: Button
var confirm_no: Button
var _confirm_cb: Callable
var _confirm_return: Control
var settings_screen
var credits
var _last_menu_focus: Control
var _starting := false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	Engine.time_scale = 1.0
	load("res://features/audio/title_music.gd").ensure(get_tree())
	load("res://features/frontend/prompts.gd").ensure(get_tree())   # device prompts, pause on focus loss
	backdrop = Backdrop.new()
	backdrop.name = "backdrop"
	add_child(backdrop)
	var fe = _fe()
	if fe:
		fe.graphics_target = backdrop
		fe.apply_graphics(backdrop)
	_build_ui()
	_refresh_menu()
	_intro()


func _exit_tree() -> void:
	var fe = _fe()
	if fe and fe.graphics_target == backdrop:
		fe.graphics_target = null


func _fe():
	return get_node_or_null("/root/Frontend")


func _sfx(kind: String) -> void:
	var fe = _fe()
	if fe:
		fe.sfx(kind)


func _focus(c: Control) -> void:
	var fe = _fe()
	if fe:
		fe.quiet_focus()
	if c and c.is_visible_in_tree():
		c.grab_focus()


# =============================================================================
# Layout
# =============================================================================

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.name = "ui"
	ui.layer = 10
	add_child(ui)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	# Left-side shade so the menu reads over any part of the flyover.
	var shade = TextureRect.new()
	var g = Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	g.colors = PackedColorArray([Color(0.0, 0.01, 0.02, 0.82), Color(0.0, 0.01, 0.02, 0.45), Color(0.0, 0.01, 0.02, 0.0)])
	var gt = GradientTexture2D.new()
	gt.gradient = g
	gt.width = 128
	gt.height = 4
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	var bottom_shade = TextureRect.new()
	var g2 = Gradient.new()
	g2.colors = PackedColorArray([Color(0, 0.01, 0.02, 0.0), Color(0, 0.01, 0.02, 0.6)])
	var gt2 = GradientTexture2D.new()
	gt2.gradient = g2
	gt2.fill_from = Vector2(0, 0)
	gt2.fill_to = Vector2(0, 1)
	gt2.width = 4
	gt2.height = 64
	bottom_shade.texture = gt2
	bottom_shade.stretch_mode = TextureRect.STRETCH_SCALE
	bottom_shade.anchor_top = 1.0
	bottom_shade.anchor_bottom = 1.0
	bottom_shade.anchor_right = 1.0
	bottom_shade.offset_top = -200
	bottom_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom_shade)

	# Branding: the drone emblem and the title. Hidden under full-screen overlays.
	chrome = Control.new()
	chrome.set_anchors_preset(Control.PRESET_FULL_RECT)
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(chrome)
	var brand = HBoxContainer.new()
	brand.position = Vector2(132, 96)
	brand.add_theme_constant_override("separation", 26)
	chrome.add_child(brand)
	var logo = TextureRect.new()
	logo.texture = load("res://logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(150, 130)
	logo.modulate = Color(1.0, 0.86, 0.45)
	brand.add_child(logo)
	var titles = VBoxContainer.new()
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	titles.add_theme_constant_override("separation", -6)
	brand.add_child(titles)
	var t1 = UiTheme.label("DRONE", 92, UiTheme.WHITE)
	t1.add_theme_font_override("font", UiTheme.title_font())
	t1.add_theme_constant_override("shadow_offset_y", 4)
	t1.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	var t2 = UiTheme.label("ADVENTURE", 52, UiTheme.GOLD)
	t2.add_theme_font_override("font", UiTheme.title_font())
	t2.add_theme_constant_override("shadow_offset_y", 3)
	t2.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	titles.add_child(t1)
	titles.add_child(t2)
	var tag = UiTheme.label("A TINY WHOOP IN THE UMPQUA VALLEY", UiTheme.FONT_SMALL, UiTheme.DIM, true)
	tag.position = Vector2(142, 300)
	chrome.add_child(tag)

	menu = VBoxContainer.new()
	menu.add_theme_constant_override("separation", 2)
	menu.position = Vector2(120, 380)
	menu.custom_minimum_size.x = 520
	root.add_child(menu)
	_menu_button("continue", "Continue", _on_continue)
	continue_sub = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.FAINT)
	continue_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cm = MarginContainer.new()
	cm.add_theme_constant_override("margin_left", 26)
	cm.add_theme_constant_override("margin_top", -10)
	cm.add_theme_constant_override("margin_bottom", 10)
	cm.add_child(continue_sub)
	cm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(cm)
	_menu_button("new", "New Game", func(): _open_slots("new"))
	_menu_button("load", "Load Game", func(): _open_slots("load"))
	_menu_button("tutorial", "Flight School", _on_tutorial)
	_menu_button("training", "Replay Training", _on_replay_training)
	_menu_button("settings", "Settings", func(): _open_settings(0))
	_menu_button("controls", "Controls", func(): _open_settings(3))
	_menu_button("achievements", "Achievements", _on_achievements)
	_menu_button("credits", "Credits", _on_credits)
	_menu_button("quit", "Quit", _on_quit)

	var version = str(ProjectSettings.get_setting("application/config/version", ""))
	var foot = UiTheme.label("Finn's Studio   ·   Music by David Hamner" + ("   ·   v" + version if version != "" else ""), UiTheme.FONT_SMALL, UiTheme.FAINT)
	foot.name = "footer"
	foot.anchor_top = 1.0
	foot.anchor_bottom = 1.0
	foot.offset_left = 140
	foot.offset_top = -78
	foot.offset_right = 900
	foot.offset_bottom = -44
	chrome.add_child(foot)
	var hints = UiTheme.hint_bar([["A / Enter", "Select"], ["B / Esc", "Back"]])
	hints.anchor_left = 1.0
	hints.anchor_right = 1.0
	hints.anchor_top = 1.0
	hints.anchor_bottom = 1.0
	hints.offset_left = -520
	hints.offset_right = -120
	hints.offset_top = -78
	hints.offset_bottom = -44
	hints.alignment = BoxContainer.ALIGNMENT_END
	chrome.add_child(hints)

	_build_slot_panel()
	_build_name_dialog()
	_build_confirm()
	settings_screen = load("res://settings.tscn").instantiate()
	root.add_child(settings_screen)
	settings_screen.closed.connect(_on_overlay_closed)
	credits = load("res://credit.tscn").instantiate()
	root.add_child(credits)
	credits.closed.connect(_on_overlay_closed)


func _menu_button(id: String, text: String, cb: Callable) -> Button:
	var b = UiTheme.button(text, 30)
	b.name = id
	b.custom_minimum_size = Vector2(480, 56)
	b.pressed.connect(func():
		if _starting:
			return
		_last_menu_focus = b
		_sfx("select")
		cb.call())
	b.mouse_entered.connect(func():
		if b.is_visible_in_tree() and not _modal_open():
			b.grab_focus())
	menu.add_child(b)
	menu_buttons[id] = b
	return b


func _modal_open() -> bool:
	return slot_panel.visible or name_dialog.visible or confirm.visible or settings_screen.visible or credits.visible


func _refresh_menu() -> void:
	var latest = SaveSlots.latest_slot()
	var cont: Button = menu_buttons["continue"]
	cont.visible = latest >= 0
	continue_sub.get_parent().visible = latest >= 0
	if latest >= 0:
		var s = SaveSlots.summary(latest)
		var bits = [str(s.get("name", "Tiny Drone"))]
		if s.has("crystals"):
			bits.append("%d crystals" % s.crystals)
		if s.get("play_time", 0.0) > 0.0:
			bits.append(SaveSlots.fmt_play_time(s.play_time))
		bits.append(SaveSlots.fmt_date(s.get("last_played", 0)))
		continue_sub.text = "   ·   ".join(bits)
	menu_buttons["load"].disabled = latest < 0
	menu_buttons["training"].visible = latest >= 0
	# Nine rows with a save: start a little higher so "Quit" clears the footer.
	menu.position.y = 330 if latest >= 0 else 380
	var vis = []
	for id in menu_buttons:
		var b = menu_buttons[id]
		if b.visible and not b.disabled:
			vis.append(b)
	UiTheme.chain_focus(vis)


func _intro() -> void:
	root.modulate.a = 0.0
	var tw = create_tween()
	tw.tween_interval(0.3)
	tw.tween_property(root, "modulate:a", 1.0, 0.9)
	var first = menu_buttons["continue"] if menu_buttons["continue"].visible else menu_buttons["new"]
	_focus(first)
	_last_menu_focus = first


# --- Save slots ----------------------------------------------------------------

func _build_slot_panel() -> void:
	slot_panel = PanelContainer.new()
	slot_panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_BG, 14, 34))
	slot_panel.anchor_left = 1.0
	slot_panel.anchor_right = 1.0
	slot_panel.anchor_top = 0.5
	slot_panel.anchor_bottom = 0.5
	slot_panel.offset_left = -1100
	slot_panel.offset_right = -120
	slot_panel.offset_top = -430
	slot_panel.offset_bottom = 430
	root.add_child(slot_panel)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	slot_panel.add_child(v)
	var head = HBoxContainer.new()
	slot_title = UiTheme.heading("LOAD GAME")
	slot_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(slot_title)
	head.add_child(UiTheme.hint_bar([["X / Del", "Delete"], ["Y / R", "Rename"], ["B / Esc", "Back"]]))
	v.add_child(head)
	slot_list = VBoxContainer.new()
	slot_list.add_theme_constant_override("separation", 10)
	slot_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(slot_list)
	for i in SaveSlots.slots:
		var card = _slot_card(i)
		slot_list.add_child(card)
		slot_cards.append(card)
	slot_panel.visible = false


func _slot_card(slot: int) -> Button:
	var b = Button.new()
	b.name = "slot_%d" % slot
	b.custom_minimum_size = Vector2(0, 136)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var normal = UiTheme._flat(Color(1, 1, 1, 0.04), 10, 4, Color(0, 0, 0, 0))
	b.add_theme_stylebox_override("normal", normal)
	b.set_meta("slot", slot)
	var m = MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 30)
	m.add_theme_constant_override("margin_right", 26)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(m)
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(h)
	var num = UiTheme.label(str(slot_cards.size() + 1), 52, UiTheme.FAINT)
	num.add_theme_font_override("font", UiTheme.title_font())
	num.custom_minimum_size.x = 56
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.name = "num"
	h.add_child(num)
	var col = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(col)
	var name_l = UiTheme.label("", 32, UiTheme.WHITE, true)
	name_l.name = "name"
	col.add_child(name_l)
	var step_l = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.GOLD)
	step_l.name = "step"
	col.add_child(step_l)
	var stats_l = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.FAINT)
	stats_l.name = "stats"
	col.add_child(stats_l)
	var right = VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(right)
	var when_l = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.DIM)
	when_l.name = "when"
	when_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(when_l)
	var time_l = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.FAINT)
	time_l.name = "time"
	time_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(time_l)
	for l in [num, name_l, step_l, stats_l, when_l, time_l]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.pressed.connect(func(): _on_slot_pressed(slot))
	b.mouse_entered.connect(func():
		if b.is_visible_in_tree() and not (name_dialog.visible or confirm.visible):
			b.grab_focus())
	b.focus_entered.connect(func(): num.add_theme_color_override("font_color", UiTheme.GOLD))
	b.focus_exited.connect(func(): num.add_theme_color_override("font_color", UiTheme.FAINT))
	b.gui_input.connect(func(ev): _slot_card_input(slot, b, ev))
	return b


func _card_for(slot: int) -> Button:
	for b in slot_cards:
		if b.get_meta("slot") == slot:
			return b
	return slot_cards[0]


func _fill_card(b: Button, s: Dictionary) -> void:
	var name_l: Label = b.find_child("name", true, false)
	var step_l: Label = b.find_child("step", true, false)
	var stats_l: Label = b.find_child("stats", true, false)
	var when_l: Label = b.find_child("when", true, false)
	var time_l: Label = b.find_child("time", true, false)
	if not s.exists:
		name_l.text = "Empty slot"
		name_l.add_theme_color_override("font_color", UiTheme.FAINT)
		step_l.text = "Start a new game here" if slot_mode == "new" else ""
		step_l.add_theme_color_override("font_color", UiTheme.DIM)
		stats_l.text = ""
		when_l.text = ""
		time_l.text = ""
		return
	name_l.add_theme_color_override("font_color", UiTheme.WHITE)
	name_l.text = str(s.get("name", ""))
	if s.get("corrupt", false):
		step_l.text = "This save file can't be read"
		step_l.add_theme_color_override("font_color", UiTheme.RED)
		stats_l.text = ""
		when_l.text = ""
		time_l.text = ""
		return
	step_l.add_theme_color_override("font_color", UiTheme.GOLD)
	var st = str(s.get("step_title", ""))
	if s.get("step_total", 0) > 0 and st != "Campaign complete":
		step_l.text = "Objective %d/%d   ·   %s" % [mini(s.step + 1, s.step_total), s.step_total, st]
	else:
		step_l.text = st
	var bits = ["%d crystals" % s.get("crystals", 0), "%d landmarks" % s.get("landmarks", 0)]
	if s.get("relays", 0) > 0:
		bits.append("%d relays" % s.relays)
	stats_l.text = "   ·   ".join(bits)
	when_l.text = SaveSlots.fmt_date(s.get("last_played", 0))
	time_l.text = SaveSlots.fmt_play_time(s.get("play_time", 0.0)) + " played" if s.get("play_time", 0.0) > 0.0 else ""


func _tidy_card(b: Button) -> void:
	for n in ["step", "stats", "when", "time"]:
		var l: Label = b.find_child(n, true, false)
		l.visible = l.text != ""


func _refresh_slots() -> void:
	slot_title.text = "NEW GAME" if slot_mode == "new" else "LOAD GAME"
	for b in slot_cards:
		_fill_card(b, SaveSlots.summary(b.get_meta("slot")))
		_tidy_card(b)
	UiTheme.chain_focus(slot_cards)


func _open_slots(mode: String) -> void:
	slot_mode = mode
	_refresh_slots()
	slot_panel.visible = true
	slot_panel.modulate.a = 0.0
	create_tween().tween_property(slot_panel, "modulate:a", 1.0, 0.18)
	var target = slot_cards[0]
	if mode == "new":
		var e = SaveSlots.first_empty_slot()
		if e > 0:
			target = _card_for(e)
	else:
		var l = SaveSlots.latest_slot()
		if l > 0:
			target = _card_for(l)
	_focus(target)


func _close_slots() -> void:
	slot_panel.visible = false
	_refresh_menu()
	_focus(_last_menu_focus if _last_menu_focus and _last_menu_focus.visible else menu_buttons["new"])


func _on_slot_pressed(slot: int) -> void:
	if _starting:
		return
	var s = SaveSlots.summary(slot)
	_sfx("select")
	if s.exists and slot_mode == "load":
		if s.get("corrupt", false):
			_sfx("error")
			return
		start_game(slot)
	elif s.exists:
		_ask("Overwrite \"%s\"?\nThat save will be deleted." % s.name, func():
			_open_name_dialog(slot, false), _card_for(slot))
	else:
		_open_name_dialog(slot, false)


func _slot_card_input(slot: int, b: Button, ev: InputEvent) -> void:
	var del = false
	var ren = false
	if ev is InputEventKey and ev.pressed and not ev.echo:
		del = ev.keycode == KEY_DELETE or ev.physical_keycode == KEY_X
		ren = ev.physical_keycode == KEY_R or ev.keycode == KEY_F2
	elif ev is InputEventJoypadButton and ev.pressed:
		del = ev.button_index == JOY_BUTTON_X
		ren = ev.button_index == JOY_BUTTON_Y
	if not (del or ren):
		return
	b.accept_event()
	var s = SaveSlots.summary(slot)
	if not s.exists:
		_sfx("error")
		return
	if del:
		_sfx("select")
		_ask("Delete \"%s\"?\nThis can't be undone." % s.name, func():
			SaveSlots.delete(slot)
			_refresh_slots()
			_sfx("back"), b, "Delete")
	elif not s.get("corrupt", false):
		_sfx("select")
		_open_name_dialog(slot, true)


# --- Name entry -----------------------------------------------------------------

func _dialog_shell(w: float, h: float) -> Array:
	var holder = Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(UiTheme.scrim(0.55))
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 40))
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -w * 0.5
	p.offset_right = w * 0.5
	p.offset_top = -h * 0.5
	p.offset_bottom = h * 0.5
	holder.add_child(p)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	holder.visible = false
	root.add_child(holder)
	return [holder, v]


func _dialog_buttons(v: VBoxContainer, a: String, b: String) -> Array:
	var h = HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 24)
	v.add_child(h)
	var ba = UiTheme.button(a)
	var bb = UiTheme.button(b)
	for x in [ba, bb]:
		x.alignment = HORIZONTAL_ALIGNMENT_CENTER
		x.custom_minimum_size = Vector2(240, 62)
		h.add_child(x)
		x.mouse_entered.connect(func(): x.grab_focus())
	UiTheme.chain_row([ba, bb])
	return [ba, bb]


func _build_name_dialog() -> void:
	var r = _dialog_shell(760, 360)
	name_dialog = r[0]
	var v: VBoxContainer = r[1]
	name_title = UiTheme.heading("NAME YOUR PILOT")
	name_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(name_title)
	name_edit = LineEdit.new()
	name_edit.max_length = 24
	name_edit.placeholder_text = "Tiny Drone"
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.custom_minimum_size = Vector2(560, 64)
	name_edit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(name_edit)
	var bs = _dialog_buttons(v, "Start", "Cancel")
	name_start = bs[0]
	name_cancel = bs[1]
	name_edit.focus_neighbor_bottom = name_edit.get_path_to(name_start)
	name_start.focus_neighbor_top = name_start.get_path_to(name_edit)
	name_cancel.focus_neighbor_top = name_cancel.get_path_to(name_edit)
	name_edit.text_submitted.connect(func(_t): _on_name_confirm())
	name_start.pressed.connect(_on_name_confirm)
	name_cancel.pressed.connect(_close_name_dialog)


func _open_name_dialog(slot: int, rename: bool) -> void:
	_name_slot = slot
	_name_rename = rename
	var s = SaveSlots.summary(slot)
	name_title.text = "RENAME SAVE" if rename else "NAME YOUR PILOT"
	name_start.text = "Rename" if rename else "Start"
	name_edit.text = str(s.get("name", "Tiny Drone")) if rename else "Tiny Drone"
	name_dialog.visible = true
	_focus(name_start)


func _close_name_dialog() -> void:
	name_dialog.visible = false
	_sfx("back")
	if _name_slot > 0 and slot_panel.visible:
		_focus(_card_for(_name_slot))


func _on_name_confirm() -> void:
	if not name_dialog.visible:
		return
	var n = name_edit.text.strip_edges()
	if n == "":
		n = "Tiny Drone"
	name_dialog.visible = false
	if _name_rename:
		SaveSlots.rename(_name_slot, n)
		_sfx("select")
		_refresh_slots()
		_focus(_card_for(_name_slot))
		return
	SaveSlots.delete(_name_slot)
	SaveSlots.create(_name_slot, n)
	start_game(_name_slot)


# --- Confirm -------------------------------------------------------------------

func _build_confirm() -> void:
	var r = _dialog_shell(760, 300)
	confirm = r[0]
	var v: VBoxContainer = r[1]
	confirm_label = UiTheme.label("", 30, UiTheme.WHITE, true)
	confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(confirm_label)
	var bs = _dialog_buttons(v, "Yes", "Cancel")
	confirm_yes = bs[0]
	confirm_no = bs[1]
	confirm_yes.pressed.connect(func():
		confirm.visible = false
		var cb = _confirm_cb
		_focus(_confirm_return)
		cb.call())
	confirm_no.pressed.connect(_close_confirm)


func _ask(text: String, cb: Callable, return_to: Control, yes := "Yes") -> void:
	confirm_label.text = text
	confirm_yes.text = yes
	_confirm_cb = cb
	_confirm_return = return_to
	confirm.visible = true
	_focus(confirm_no)


func _close_confirm() -> void:
	confirm.visible = false
	_sfx("back")
	_focus(_confirm_return)


# --- Other menu actions ------------------------------------------------------------

func _on_continue() -> void:
	var s = SaveSlots.latest_slot()
	if s > 0:
		start_game(s)


## Features/training: load the latest save and run its training course again.
var _training_request := ""

func _on_replay_training() -> void:
	var s = SaveSlots.latest_slot()
	if s > 0:
		_training_request = "replay"
		start_game(s)


func _on_tutorial() -> void:
	_start_session(-1)


func _open_settings(tab: int) -> void:
	settings_screen.open(tab, _last_menu_focus)
	menu.visible = false
	chrome.visible = false


var achievements_page: Control

func _on_achievements() -> void:
	if achievements_page == null:
		achievements_page = load("res://features/achievements/achievements_page.gd").new()
		root.add_child(achievements_page)
		achievements_page.closed.connect(_on_overlay_closed)
	achievements_page.open(_last_menu_focus)
	menu.visible = false
	chrome.visible = false


func _on_credits() -> void:
	credits.open(_last_menu_focus)
	menu.visible = false
	chrome.visible = false


func _on_overlay_closed() -> void:
	menu.visible = true
	chrome.visible = true
	_focus(_last_menu_focus)


func _on_quit() -> void:
	var fe = _fe()
	if fe:
		fe.quit_game()
	else:
		get_tree().quit()


func start_game(slot: int) -> void:
	_start_session(slot)


## A friend's invite (features/dogfight/netplay/invites.gd): straight into the
## latest save, or a first one for somebody new.
func join_invite() -> void:
	if _starting:
		return
	var s = SaveSlots.latest_slot()
	if s <= 0 or SaveSlots.summary(s).get("corrupt", false):
		s = SaveSlots.first_empty_slot()
		if s <= 0:
			return
		SaveSlots.create(s, "Tiny Drone")
	_training_request = ""
	start_game(s)


func _start_session(slot: int) -> void:
	if _starting:
		return
	_starting = true
	_sfx("start")
	var session = load("res://startup_screen.tscn").instantiate()
	if slot > 0:
		session.begin_game(slot)
		session.training_request = _training_request
	else:
		session.begin_tutorial()
	var tw = create_tween()
	tw.tween_property(root, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func(): get_tree().change_scene_to_node(session))


## Where gamepad focus belongs right now (the top-most open layer).
func _default_focus() -> Control:
	if confirm.visible:
		return confirm_no
	if name_dialog.visible:
		return name_start
	if slot_panel.visible:
		return slot_cards[0]
	if _last_menu_focus and _last_menu_focus.is_visible_in_tree() and not _last_menu_focus.disabled:
		return _last_menu_focus
	return menu_buttons["continue"] if menu_buttons["continue"].visible else menu_buttons["new"]


func _unhandled_input(event: InputEvent) -> void:
	if _starting or settings_screen.visible or credits.visible:
		return
	# A navigation press that reached here means nothing has focus (a mouse
	# click on empty space, a closed dialog): put focus back where it belongs
	# so the gamepad is never stranded.
	if UiTheme.is_nav_event(event):
		var fo = get_viewport().gui_get_focus_owner()
		if fo == null or not fo.is_visible_in_tree():
			_focus(_default_focus())
			get_viewport().set_input_as_handled()
		return
	if not (event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close")):
		return
	get_viewport().set_input_as_handled()
	if confirm.visible:
		_close_confirm()
	elif name_dialog.visible:
		_close_name_dialog()
	elif slot_panel.visible:
		_sfx("back")
		_close_slots()
