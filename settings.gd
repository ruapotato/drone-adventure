extends Control
## Settings: one tabbed screen (Graphics, Audio, Flight, Controls) used by
## both the title menu and the pause menu. Everything is global and lives in
## user://settings.cfg / user://controls.cfg through the Frontend autoload
## (features/frontend/frontend.gd). Built in code so the look stays in one
## place (features/frontend/ui_theme.gd).
##
## Gamepad / keyboard: up/down moves, left/right changes the value, A/Enter
## toggles or rebinds, LB/RB (or Q/E) switch tabs, B/Esc goes back.

const UiTheme = preload("res://features/frontend/ui_theme.gd")
const Controls = preload("res://features/frontend/controls_map.gd")
const Graphics = preload("res://graphics.gd")

signal closed

const TABS := ["Graphics", "Audio", "Flight", "Controls"]

var tabs: TabContainer
var help_label: Label
var _pages := {}
var _rows_by_page := {}
var _refreshers: Array = []     # Callables that re-read their value
var _capture = null              # {"row", "pad", "step", "button", "timeout"}
var _capture_overlay: Control
var _capture_label: Label
var _capture_sub: Label
var _bind_buttons: Array = []    # [row, pad, Button]
var _return_focus: Control = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	visible = false
	if has_node("/root/Frontend"):
		get_node("/root/Frontend").settings_changed.connect(_on_settings_changed)


func _fe():
	return get_node_or_null("/root/Frontend")


# =============================================================================
# Layout
# =============================================================================

func _build() -> void:
	add_child(UiTheme.scrim(0.5))
	var panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 36))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -640
	panel.offset_right = 640
	panel.offset_top = -430
	panel.offset_bottom = 430
	add_child(panel)
	var col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	var head = HBoxContainer.new()
	var title = UiTheme.heading("SETTINGS")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(UiTheme.hint_bar([["LB / RB", "Tabs"], ["◀ ▶", "Change"], ["B / Esc", "Back"]]))
	col.add_child(head)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.tab_focus_mode = Control.FOCUS_NONE
	col.add_child(tabs)
	for t in TABS:
		var scroll = ScrollContainer.new()
		scroll.name = t
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		var page = VBoxContainer.new()
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.add_theme_constant_override("separation", 4)
		scroll.add_child(page)
		tabs.add_child(scroll)
		_pages[t] = page
		_rows_by_page[t] = []
	tabs.tab_changed.connect(_on_tab_changed)
	help_label = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.FAINT)
	help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_label.custom_minimum_size.y = 56
	col.add_child(help_label)
	var foot = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(spacer)
	var back = UiTheme.button("Done", UiTheme.FONT_BUTTON)
	back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	back.custom_minimum_size.x = 220
	back.pressed.connect(close)
	foot.add_child(back)
	col.add_child(foot)
	_build_graphics()
	_build_audio()
	_build_flight()
	_build_controls()
	for t in TABS:
		_rows_by_page[t].append(back)
	_build_capture_overlay()


func _row(page: String, title: String, ctrl: Control, help: String, extra: Control = null) -> Control:
	var box = PanelContainer.new()
	var normal = StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 16
	normal.content_margin_right = 12
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	var lit = normal.duplicate()
	lit.bg_color = UiTheme.ROW_FOCUS
	lit.border_width_left = 4
	lit.border_color = UiTheme.GOLD
	box.add_theme_stylebox_override("panel", normal)
	box.custom_minimum_size.y = 64
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	box.add_child(h)
	var l = UiTheme.label(title, UiTheme.FONT_BODY, UiTheme.DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	if extra:
		h.add_child(extra)
	ctrl.custom_minimum_size.x = maxf(ctrl.custom_minimum_size.x, 440)
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ctrl)
	box.mouse_entered.connect(func():
		if ctrl.focus_mode != Control.FOCUS_NONE and is_visible_in_tree() and _capture == null:
			ctrl.grab_focus())
	ctrl.focus_entered.connect(func():
		box.add_theme_stylebox_override("panel", lit)
		l.add_theme_color_override("font_color", UiTheme.WHITE)
		help_label.text = help)
	ctrl.focus_exited.connect(func():
		box.add_theme_stylebox_override("panel", normal)
		l.add_theme_color_override("font_color", UiTheme.DIM))
	_pages[page].add_child(box)
	_rows_by_page[page].append(ctrl)
	return box


func _section(page: String, text: String) -> void:
	var l = UiTheme.label(text.to_upper(), UiTheme.FONT_SMALL, UiTheme.GOLD, true)
	var m = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_top", 14 if _pages[page].get_child_count() > 0 else 0)
	m.add_theme_constant_override("margin_bottom", 2)
	m.add_child(l)
	_pages[page].add_child(m)


## "‹ value ›" selector: left/right (or click) cycles through options.
func _selector(options: Array, getter: Callable, setter: Callable) -> Button:
	var b = UiTheme.button("", UiTheme.FONT_BODY)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var refresh = func():
		var i = clampi(getter.call(), 0, options.size() - 1)
		b.text = "‹   %s   ›" % options[i]
	var step = func(d: int):
		var i = (clampi(getter.call(), 0, options.size() - 1) + d + options.size()) % options.size()
		setter.call(i)
		refresh.call()
		_sfx("toggle")
	b.pressed.connect(func(): step.call(1))
	b.gui_input.connect(func(ev: InputEvent):
		if ev.is_action_pressed("ui_left", true):
			step.call(-1)
			b.accept_event()
		elif ev.is_action_pressed("ui_right", true):
			step.call(1)
			b.accept_event()
		elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			step.call(-1)
			b.accept_event())
	refresh.call()
	_refreshers.append(refresh)
	return b


func _slider(minv: float, maxv: float, stepv: float, getter: Callable, setter: Callable, fmt: Callable) -> Array:
	var s = HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = stepv
	s.custom_minimum_size = Vector2(440, 34)
	s.focus_mode = Control.FOCUS_ALL
	var val = UiTheme.label("", UiTheme.FONT_BODY, UiTheme.WHITE)
	val.custom_minimum_size.x = 110
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var refresh = func():
		s.set_value_no_signal(getter.call())
		val.text = fmt.call(s.value)
	s.value_changed.connect(func(v):
		setter.call(v)
		val.text = fmt.call(v))
	s.drag_ended.connect(func(_c): _sfx("toggle"))
	refresh.call()
	_refreshers.append(refresh)
	return [s, val]


func _check(getter: Callable, setter: Callable) -> CheckButton:
	var c = CheckButton.new()
	c.focus_mode = Control.FOCUS_ALL
	c.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	c.custom_minimum_size.x = 440
	c.add_theme_font_size_override("font_size", UiTheme.FONT_BODY)
	var refresh = func():
		c.set_pressed_no_signal(getter.call())
		c.text = "On" if c.button_pressed else "Off"
	c.toggled.connect(func(on):
		setter.call(on)
		c.text = "On" if on else "Off"
		_sfx("toggle"))
	c.gui_input.connect(func(ev: InputEvent):
		if ev.is_action_pressed("ui_left") or ev.is_action_pressed("ui_right"):
			c.button_pressed = not c.button_pressed
			c.accept_event())
	refresh.call()
	_refreshers.append(refresh)
	return c


func _g(section: String, key: String):
	var fe = _fe()
	return fe.get_setting(section, key) if fe else null


func _s(section: String, key: String, v) -> void:
	var fe = _fe()
	if fe:
		fe.set_setting(section, key, v)


func _idx(list: Array, v) -> int:
	var i = list.find(v)
	return i if i >= 0 else 0


# --- Graphics -----------------------------------------------------------------

func _build_graphics() -> void:
	var P = "Graphics"
	var fe = _fe()
	_section(P, "Quality")
	_row(P, "Quality preset", _selector(Graphics.LEVELS,
		func(): return int(_g("graphics", "preset")),
		func(i): _s("graphics", "preset", i)),
		"Low suits integrated graphics; High targets 120 fps on a modern GPU; Ultra adds MSAA and volumetric fog. The options below fine-tune the preset.")
	var scales = ["Preset", "50%  (FSR 2 Performance)", "59%  (FSR 2 Balanced)", "67%  (FSR 2 Quality)", "77%  (FSR 2 Ultra Quality)", "100%  (Native)"]
	_row(P, "Resolution scale", _selector(scales,
		func(): return _idx(fe.RENDER_SCALES, float(_g("graphics", "render_scale"))),
		func(i): _s("graphics", "render_scale", fe.RENDER_SCALES[i])),
		"Renders the 3D world at a lower resolution and upscales it with AMD FSR 2. The menus and HUD stay sharp.")
	_row(P, "Shadows", _selector(fe.SHADOW_LEVELS,
		func(): return int(_g("graphics", "shadows")) + 1,
		func(i): _s("graphics", "shadows", i - 1)),
		"How far the sun casts shadows and how many shadow cascades are used.")
	var grass_names = []
	for g in fe.GRASS_DISTANCES:
		grass_names.append("Preset" if g < 0 else "%d m" % g)
	_row(P, "Grass distance", _selector(grass_names,
		func(): return _idx(fe.GRASS_DISTANCES, int(_g("graphics", "grass"))),
		func(i): _s("graphics", "grass", fe.GRASS_DISTANCES[i])),
		"How far away individual grass blades are drawn. The biggest vegetation cost.")
	var vd_names = []
	for v in fe.VIEW_DISTANCES:
		vd_names.append("Preset" if v < 0 else "%d m" % v)
	_row(P, "View distance", _selector(vd_names,
		func(): return _idx(fe.VIEW_DISTANCES, int(_g("graphics", "view_distance"))),
		func(i): _s("graphics", "view_distance", fe.VIEW_DISTANCES[i])),
		"How far the terrain streams in around you. Further costs CPU, memory and GPU time.")
	var fov = _slider(60, 110, 1, func(): return float(_g("graphics", "fov")),
		func(v): _s("graphics", "fov", v), func(v): return "%d°" % int(v))
	_row(P, "FPV camera field of view", fov[0], "Vertical field of view of the drone's FPV camera. Real whoop cameras are very wide; 75° is the default.", fov[1])
	_row(P, "View", _selector(["FPV (default)", "Third person"],
		func(): return 1 if bool(_g("view", "third_person")) else 0,
		func(i): _s("view", "third_person", i == 1)),
		"FPV is the drone's own camera. Third person follows just behind it; the crosshair still shows where the drone is pointing. Switch while flying with V or (Y).")
	_section(P, "Display")
	_row(P, "Window mode", _selector(fe.WINDOW_MODES,
		func(): return int(_g("display", "window_mode")),
		func(i): _s("display", "window_mode", i)),
		"Fullscreen is a borderless window; exclusive fullscreen can lower latency on some systems.")
	_row(P, "VSync", _check(func(): return bool(_g("display", "vsync")),
		func(on): _s("display", "vsync", on)),
		"Off gives the lowest input latency (recommended for FPV). On removes tearing.")
	_row(P, "Pause when unfocused", _check(func(): return bool(_g("display", "pause_on_focus_loss")),
		func(on): _s("display", "pause_on_focus_loss", on)),
		"Pauses the game when you switch to another window.")
	var fps_names = []
	for f in fe.FPS_LIMITS:
		fps_names.append("Unlimited" if f == 0 else "%d fps" % f)
	_row(P, "Frame rate limit", _selector(fps_names,
		func(): return _idx(fe.FPS_LIMITS, int(_g("display", "fps_limit"))),
		func(i): _s("display", "fps_limit", fe.FPS_LIMITS[i])),
		"Caps the frame rate to save power and heat.")


# --- Audio --------------------------------------------------------------------

func _build_audio() -> void:
	var P = "Audio"
	_section(P, "Volume")
	var pct = func(v): return "%d%%" % int(round(v * 100.0))
	for it in [["master", "Master", "Everything."],
			["music", "Music", "The soundtrack, including the title music."],
			["sfx", "Effects", "The drone, weapons, impacts and the world."],
			["ambience", "Ambience", "Animals, wind and other background sounds (also follows Effects)."],
			["ui", "Interface", "Menu sounds, HUD chimes and mission jingles."],
			["voice", "Voices", "Spoken dialogue: the villagers, the radio, the coach and the Glonk. At 0% lines are text only."]]:
		var key = it[0]
		var sl = _slider(0.0, 1.0, 0.05, func(): return float(_g("audio", key)),
			func(v): _s("audio", key, v), pct)
		_row(P, it[1], sl[0], it[2], sl[1])
	_section(P, "Dialogue")
	_row(P, "Spoken voices", _check(func(): return bool(_g("audio", "voices_on")), func(on):
			_s("audio", "voices_on", on)
			var v = get_node_or_null("/root/Voice")
			if not on and v != null:
				v.stop()),
		"Characters speak their lines aloud. Off: nobody talks and every line is shown as text.")
	_row(P, "Subtitles", _check(func(): return bool(_g("audio", "subtitles")), func(on): _s("audio", "subtitles", on)),
		"Show the words of spoken lines. Lines without a recording are always shown, and so is everything while Spoken voices is off.")


# --- Flight -------------------------------------------------------------------

func _build_flight() -> void:
	var P = "Flight"
	var fe = _fe()
	_section(P, "Flight controller")
	_row(P, "Flight mode", _selector(["Angle  (self-levelling)", "Acro  (rate)"],
		func(): return 1 if _g("flight", "acro") else 0,
		func(i): _s("flight", "acro", i == 1)),
		"Angle mode levels the drone when you let go of the right stick. Acro is how real FPV pilots fly: the stick sets the rotation rate and the drone holds its attitude.")
	_row(P, "Throttle", _selector(["Zero at stick centre", "Full range  (centre = hover)"],
		func(): return 0 if _g("flight", "throttle_zero_centered") else 1,
		func(i): _s("flight", "throttle_zero_centered", i == 0)),
		"Zero at centre suits a self-centring gamepad stick. Full range is like a real radio: bottom is motors off and the middle hovers.")
	_row(P, "Rates", _selector(fe.RATES,
		func(): return int(_g("flight", "rates")),
		func(i): _s("flight", "rates", i)),
		"Betaflight-style rate presets. Gentle is calmer near centre; Freestyle spins faster at full stick.")
	var sens = _slider(-4.0, 4.0, 0.5, func(): return float(_g("flight", "sensitivity")),
		func(v): _s("flight", "sensitivity", v), func(v): return ("%+.1f" % v) if absf(v) > 0.01 else "0")
	_row(P, "Stick sensitivity", sens[0], "Scales the rates: far left is half, far right is double.", sens[1])
	var dz = _slider(0.0, 0.3, 0.01, func(): return float(_g("flight", "deadzone")),
		func(v): _s("flight", "deadzone", v), func(v): return "%d%%" % int(round(v * 100.0)))
	_row(P, "Stick deadzone", dz[0], "Ignores small stick movements around centre. Raise it if the drone drifts with the sticks released; 0 for a real radio.", dz[1])
	var ms = _slider(0.2, 3.0, 0.1, func(): return float(_g("flight", "mouse_sensitivity")),
		func(v): _s("flight", "mouse_sensitivity", v), func(v): return "%.1fx" % v)
	_row(P, "Mouse sensitivity", ms[0], "Mouse stick and aim-look speed for keyboard + mouse flying.", ms[1])
	_row(P, "Mouse: view follows mouse", _check(func(): return bool(_g("flight", "mouse_pull_forward")),
		func(on): _s("flight", "mouse_pull_forward", on)),
		"On: mouse up raises the nose, like looking around in a first-person game. Off: the mouse is a stick (push forward to fly forward). Either way, moving it sideways turns the drone.")
	_row(P, "Camera shake", _check(func(): return bool(_g("flight", "camera_shake")),
		func(on): _s("flight", "camera_shake", on)),
		"Shakes the camera on hits and crashes.")
	_section(P, "Invert")
	for a in Controls.AXES:
		var key = "invert_" + a
		_row(P, "Invert " + a, _check(func(): return bool(_g("flight", key)),
			func(on): _s("flight", key, on)),
			"Flips the direction of the %s axis." % a)


# --- Controls -----------------------------------------------------------------

func _build_controls() -> void:
	var P = "Controls"
	var head = HBoxContainer.new()
	var m = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 12)
	m.add_child(head)
	var a = UiTheme.label("ACTION", UiTheme.FONT_SMALL, UiTheme.GOLD, true)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(a)
	for t in ["KEYBOARD", "GAMEPAD"]:
		var l = UiTheme.label(t, UiTheme.FONT_SMALL, UiTheme.GOLD, true)
		l.custom_minimum_size.x = 300
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(l)
	head.add_theme_constant_override("separation", 18)
	_pages[P].add_child(m)
	for r in Controls.REBINDABLE:
		var kb = _bind_button(r, false)
		var pad = _bind_button(r, true)
		var help = "Press A / Enter to rebind. Backspace clears a binding."
		if r.get("axis", false):
			help = "Gamepad: move the stick you want for %s. Keyboard: press the two keys in turn (keys ramp the axis smoothly; throttle keys raise and lower a held throttle)." % r.label.to_lower()
		var box = _row(P, r.label, pad, help, kb)
		pad.custom_minimum_size.x = 300
		kb.custom_minimum_size.x = 300
		# Both buttons in the row light it up.
		var lit_src = pad
		kb.focus_entered.connect(func(): lit_src.focus_entered.emit())
		kb.focus_exited.connect(func(): lit_src.focus_exited.emit())
		_rows_by_page[P].insert(_rows_by_page[P].size() - 1, kb) # kb before pad in the row list
	var fixed = UiTheme.label("Journal: J / R3      Menus: arrows, WASD, D-pad, left stick      Back: Esc / B\nKeyboard + mouse flying: let go of W and S to hover; W climbs, S sinks, S twice cuts the motors      Mouse: turn and tilt      Left click: fire      Right click: level out, hold to aim and look", UiTheme.FONT_SMALL, UiTheme.FAINT)
	var fm = MarginContainer.new()
	fm.add_theme_constant_override("margin_left", 16)
	fm.add_theme_constant_override("margin_top", 10)
	fm.add_child(fixed)
	_pages[P].add_child(fm)
	var reset = UiTheme.button("Reset all controls to defaults", UiTheme.FONT_BODY)
	reset.pressed.connect(func():
		Controls.reset_all()
		_refresh_bindings()
		_sfx("back"))
	var rm = MarginContainer.new()
	rm.add_theme_constant_override("margin_left", 4)
	rm.add_child(reset)
	_pages[P].add_child(rm)
	_rows_by_page[P].append(reset)


func _bind_button(r: Dictionary, pad: bool) -> Button:
	var b = UiTheme.button(Controls.describe_cell(r, pad), UiTheme.FONT_BODY)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.clip_text = true
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.06)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	b.add_theme_stylebox_override("normal", sb)
	b.pressed.connect(_start_capture.bind(r, pad, b))
	b.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventKey and ev.pressed and (ev.keycode == KEY_BACKSPACE or ev.keycode == KEY_DELETE):
			if r.get("axis", false) and not pad:
				for k in r.kb:
					Controls.clear(k, false)
			elif not r.get("axis", false):
				Controls.clear(r.action, pad)
			_refresh_bindings()
			_sfx("back")
			b.accept_event())
	b.mouse_entered.connect(func():
		if is_visible_in_tree() and _capture == null:
			b.grab_focus())
	_bind_buttons.append([r, pad, b])
	return b


func _refresh_bindings() -> void:
	for it in _bind_buttons:
		it[2].text = Controls.describe_cell(it[0], it[1])


func _build_capture_overlay() -> void:
	_capture_overlay = Control.new()
	_capture_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_capture_overlay.add_child(UiTheme.scrim(0.6))
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 40))
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -420
	p.offset_right = 420
	p.offset_top = -110
	p.offset_bottom = 110
	var v = VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	_capture_label = UiTheme.label("", 34, UiTheme.GOLD, true)
	_capture_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_capture_sub = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.FAINT)
	_capture_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_capture_label)
	v.add_child(_capture_sub)
	p.add_child(v)
	_capture_overlay.add_child(p)
	_capture_overlay.visible = false
	add_child(_capture_overlay)


func _start_capture(r: Dictionary, pad: bool, b: Button) -> void:
	_capture = {"row": r, "pad": pad, "step": 0, "button": b, "timeout": 8.0, "armed_at": Time.get_ticks_msec() + 250}
	_update_capture_text()
	_capture_overlay.visible = true
	_sfx("select")


func _update_capture_text() -> void:
	var r = _capture.row
	var what = r.label
	if r.get("axis", false) and not _capture.pad:
		var dirs = {"throttle": ["throttle UP", "throttle DOWN"], "yaw": ["yaw LEFT", "yaw RIGHT"],
			"pitch": ["pitch FORWARD", "pitch BACK"], "roll": ["roll LEFT", "roll RIGHT"]}
		what = dirs[r.action][_capture.step]
	if _capture.pad:
		_capture_label.text = ("Move a stick for %s" if r.get("axis", false) else "Press a button for %s") % what
		_capture_sub.text = "Gamepad   ·   Esc or wait to cancel"
	else:
		_capture_label.text = "Press a key for %s" % what
		_capture_sub.text = "Keyboard   ·   Esc to cancel"


func _end_capture() -> void:
	var b = _capture.button if _capture else null
	_capture = null
	_capture_overlay.visible = false
	_refresh_bindings()
	if b and is_instance_valid(b):
		_quiet()
		b.grab_focus()


func _capture_input(ev: InputEvent) -> void:
	var r = _capture.row
	var pad = _capture.pad
	# Ignore the press / release that opened the capture (A / Enter).
	if Time.get_ticks_msec() < _capture.armed_at:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_ESCAPE:
		_sfx("back")
		_end_capture()
		return
	var got: InputEvent = null
	if pad:
		if r.get("axis", false):
			if ev is InputEventJoypadMotion and absf(ev.axis_value) > 0.6 and ev.axis < 4:
				got = ev
		else:
			if ev is InputEventJoypadButton and ev.pressed:
				got = ev
			elif ev is InputEventJoypadMotion and ev.axis >= 4 and ev.axis_value > 0.6:
				got = ev
	else:
		if ev is InputEventKey and ev.pressed and not ev.echo:
			got = ev
		elif ev is InputEventMouseButton and ev.pressed and not r.get("axis", false) and ev.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
			got = ev
	if got == null:
		return
	var taken = []
	if r.get("axis", false) and not pad:
		taken = Controls.bind(r.kb[_capture.step], false, got)
		if _capture.step == 0:
			_capture.step = 1
			_capture.armed_at = Time.get_ticks_msec() + 150
			_capture.timeout = 8.0
			_update_capture_text()
			_sfx("toggle")
			return
	else:
		taken = Controls.bind(r.action, pad, got)
	if taken.size() > 0:
		help_label.text = "%s was also bound to: %s. It has been removed there." % [Controls.describe(got), ", ".join(taken)]
	_sfx("select")
	_end_capture()


# =============================================================================
# Open / close / input
# =============================================================================

func open(tab := 0, return_focus: Control = null) -> void:
	_return_focus = return_focus
	for f in _refreshers:
		f.call()
	_refresh_bindings()
	visible = true
	tabs.current_tab = clampi(tab, 0, TABS.size() - 1)
	_focus_first()


func close() -> void:
	if not visible:
		return
	visible = false
	_sfx("back")
	closed.emit()
	if _return_focus and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_quiet()
		_return_focus.grab_focus()


func _focus_first() -> void:
	await get_tree().process_frame
	var rows = _rows_by_page[TABS[tabs.current_tab]]
	_chain(rows)
	if rows.size() > 0 and is_visible_in_tree():
		_quiet()
		rows[0].grab_focus()


func _chain(rows: Array) -> void:
	var n = rows.size()
	if n == 0:
		return
	# Controls tab rows hold two buttons side by side (kb, pad): vertical
	# moves go to the same column in the next row.
	var page = TABS[tabs.current_tab]
	if page == "Controls":
		var kbs = []
		var pads = []
		for it in _bind_buttons:
			(pads if it[1] else kbs).append(it[2])
		var tail = rows.slice(rows.find(pads[-1]) + 1) # reset + Done
		for col in [kbs, pads]:
			var seq = col + tail
			for i in seq.size():
				var c = seq[i]
				if i < col.size():
					c.focus_neighbor_top = c.get_path_to(seq[(i - 1 + seq.size()) % seq.size()])
					c.focus_neighbor_bottom = c.get_path_to(seq[i + 1])
		for i in kbs.size():
			kbs[i].focus_neighbor_right = kbs[i].get_path_to(pads[i])
			pads[i].focus_neighbor_left = pads[i].get_path_to(kbs[i])
			kbs[i].focus_neighbor_left = kbs[i].get_path_to(kbs[i])
			pads[i].focus_neighbor_right = pads[i].get_path_to(pads[i])
		for i in tail.size():
			var c = tail[i]
			c.focus_neighbor_top = c.get_path_to(tail[i - 1] if i > 0 else kbs[-1])
			c.focus_neighbor_bottom = c.get_path_to(tail[i + 1] if i < tail.size() - 1 else kbs[0])
		return
	UiTheme.chain_focus(rows)


func _on_tab_changed(_t: int) -> void:
	if visible:
		_sfx("toggle")
		_focus_first()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _capture != null:
		_capture_input(event)
		get_viewport().set_input_as_handled()
		return
	var tab_dir = 0
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			tab_dir = -1
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			tab_dir = 1
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_Q or event.keycode == KEY_PAGEUP:
			tab_dir = -1
		elif event.physical_keycode == KEY_E or event.keycode == KEY_PAGEDOWN:
			tab_dir = 1
	if tab_dir != 0:
		tabs.current_tab = (tabs.current_tab + tab_dir + TABS.size()) % TABS.size()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		close()
		get_viewport().set_input_as_handled()
		return
	# Gamepad never stranded: a navigation press with nothing of ours focused
	# (mouse clicked empty space) focuses the first row of the tab.
	if UiTheme.is_nav_event(event):
		var fo = get_viewport().gui_get_focus_owner()
		if fo == null or not is_ancestor_of(fo) or not fo.is_visible_in_tree():
			var rows = _rows_by_page[TABS[tabs.current_tab]]
			if rows.size() > 0:
				_quiet()
				rows[0].grab_focus()
				get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _capture != null:
		_capture.timeout -= delta
		if _capture.timeout <= 0.0:
			_end_capture()


func _on_settings_changed(_section: String, _key: String) -> void:
	pass


func _sfx(kind: String) -> void:
	var fe = _fe()
	if fe:
		fe.sfx(kind)


func _quiet() -> void:
	var fe = _fe()
	if fe:
		fe.quiet_focus()
