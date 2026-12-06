extends RefCounted
## Shared look for every front-end screen (title, save slots, settings,
## pause, loading, credits). Matches the in-game HUD (features/ui/ui.gd):
## dark translucent panels, the engine's clean sans font, gold accents.
##
## Everything is laid out on the 1920x1080 canvas (project stretch mode
## "canvas_items"), so it scales up cleanly to 1440p and 4K.

const GOLD := Color(1.0, 0.82, 0.3)
const GOLD_DIM := Color(1.0, 0.82, 0.3, 0.55)
const WHITE := Color(1, 1, 1)
const DIM := Color(0.8, 0.84, 0.88)
const FAINT := Color(0.62, 0.67, 0.72)
const RED := Color(1.0, 0.42, 0.35)
const GREEN := Color(0.4, 0.95, 0.55)
const PANEL_BG := Color(0.02, 0.04, 0.07, 0.78)
const PANEL_SOLID := Color(0.03, 0.05, 0.08, 0.94)
const ROW_HOVER := Color(1.0, 1.0, 1.0, 0.06)
const ROW_FOCUS := Color(1.0, 0.82, 0.3, 0.14)

const FONT_BODY := 26
const FONT_BUTTON := 30
const FONT_SMALL := 20
const FONT_HEAD := 40

static var _theme: Theme = null
static var _bold: Font = null
static var _title: Font = null


static func bold_font() -> Font:
	if _bold == null:
		var f = FontVariation.new()
		f.base_font = ThemeDB.fallback_font
		f.variation_embolden = 0.45
		_bold = f
	return _bold


## Wide, heavy face for the game title and screen headings.
static func title_font() -> Font:
	if _title == null:
		var f = FontVariation.new()
		f.base_font = ThemeDB.fallback_font
		f.variation_embolden = 0.9
		f.spacing_glyph = 4
		_title = f
	return _title


static func panel_box(bg := PANEL_BG, radius := 12, pad := 28) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	sb.border_color = Color(1, 1, 1, 0.07)
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 18
	return sb


static func _flat(bg: Color, radius := 8, left_bar := 0, bar := GOLD, pad_h := 22, pad_v := 10) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	if left_bar > 0:
		sb.border_width_left = left_bar
		sb.border_color = bar
	return sb


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t = Theme.new()
	t.default_font = ThemeDB.fallback_font
	t.default_font_size = FONT_BODY

	# Buttons: quiet text rows that light up gold with a bar on the left.
	var normal = _flat(Color(0, 0, 0, 0), 8, 4, Color(0, 0, 0, 0))
	var hover = _flat(ROW_HOVER, 8, 4, GOLD_DIM)
	var focus_bg = _flat(ROW_FOCUS, 8, 4, GOLD)
	var pressed = _flat(Color(1.0, 0.82, 0.3, 0.24), 8, 4, GOLD)
	var disabled = _flat(Color(0, 0, 0, 0), 8, 4, Color(0, 0, 0, 0))
	for type in ["Button", "OptionButton", "CheckButton", "CheckBox"]:
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("hover", type, hover)
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("hover_pressed", type, pressed)
		t.set_stylebox("disabled", type, disabled)
		# Focus draws on top of the normal box: use the gold bar + tint.
		t.set_stylebox("focus", type, focus_bg)
		t.set_color("font_color", type, DIM)
		t.set_color("font_hover_color", type, WHITE)
		t.set_color("font_focus_color", type, GOLD)
		t.set_color("font_pressed_color", type, GOLD)
		t.set_color("font_hover_pressed_color", type, GOLD)
		t.set_color("font_disabled_color", type, Color(1, 1, 1, 0.28))
		t.set_font_size("font_size", type, FONT_BUTTON)
		t.set_font("font", type, bold_font())
	t.set_constant("h_separation", "Button", 12)

	# Labels
	t.set_color("font_color", "Label", WHITE)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.5))
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("shadow_offset_y", "Label", 2)

	# Panels
	t.set_stylebox("panel", "PanelContainer", panel_box())
	t.set_stylebox("panel", "Panel", panel_box())

	# Sliders: thin track, gold fill, round grabber.
	var track = StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.14)
	track.set_corner_radius_all(4)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill = StyleBoxFlat.new()
	fill.bg_color = GOLD
	fill.set_corner_radius_all(4)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	var fill_dim = fill.duplicate()
	fill_dim.bg_color = Color(0.85, 0.85, 0.88)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill_dim)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _dot(22, Color(0.92, 0.94, 0.96)))
	t.set_icon("grabber_highlight", "HSlider", _dot(26, GOLD))
	t.set_icon("grabber_disabled", "HSlider", _dot(22, Color(0.5, 0.5, 0.5)))
	var slider_focus = StyleBoxFlat.new()
	slider_focus.bg_color = Color(0, 0, 0, 0)
	slider_focus.draw_center = false
	t.set_stylebox("focus", "HSlider", slider_focus)

	# Check buttons: a pill toggle.
	t.set_icon("checked", "CheckButton", _pill(true))
	t.set_icon("unchecked", "CheckButton", _pill(false))
	t.set_icon("checked_disabled", "CheckButton", _pill(true))
	t.set_icon("unchecked_disabled", "CheckButton", _pill(false))

	# Option buttons + their popups
	t.set_icon("arrow", "OptionButton", _chevron())
	var pop = panel_box(PANEL_SOLID, 10, 8)
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("hover", "PopupMenu", _flat(ROW_FOCUS, 6, 4, GOLD, 12, 6))
	t.set_color("font_color", "PopupMenu", DIM)
	t.set_color("font_hover_color", "PopupMenu", GOLD)
	t.set_font_size("font_size", "PopupMenu", FONT_BODY)
	t.set_constant("v_separation", "PopupMenu", 12)
	t.set_icon("radio_checked", "PopupMenu", _dot(14, GOLD))
	t.set_icon("radio_unchecked", "PopupMenu", _dot(14, Color(1, 1, 1, 0.15)))

	# Line edits (save names)
	var le = _flat(Color(1, 1, 1, 0.07), 8, 0, GOLD, 18, 12)
	var le_focus = _flat(Color(1, 1, 1, 0.1), 8, 0, GOLD, 18, 12)
	le_focus.border_color = GOLD
	le_focus.set_border_width_all(2)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le_focus)
	t.set_color("font_color", "LineEdit", WHITE)
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_color("selection_color", "LineEdit", Color(1.0, 0.82, 0.3, 0.35))
	t.set_font_size("font_size", "LineEdit", FONT_BUTTON)

	# Tabs (settings): text tabs with a gold underline.
	var tab_sel = StyleBoxFlat.new()
	tab_sel.bg_color = Color(1, 1, 1, 0.0)
	tab_sel.border_width_bottom = 4
	tab_sel.border_color = GOLD
	tab_sel.content_margin_left = 26
	tab_sel.content_margin_right = 26
	tab_sel.content_margin_top = 10
	tab_sel.content_margin_bottom = 12
	var tab_un = tab_sel.duplicate()
	tab_un.border_color = Color(1, 1, 1, 0.0)
	var tab_hover = tab_sel.duplicate()
	tab_hover.border_color = Color(1, 1, 1, 0.25)
	var tab_focus = tab_sel.duplicate()
	tab_focus.bg_color = ROW_FOCUS
	tab_focus.set_corner_radius_all(6)
	for type in ["TabBar", "TabContainer"]:
		t.set_stylebox("tab_selected", type, tab_sel)
		t.set_stylebox("tab_unselected", type, tab_un)
		t.set_stylebox("tab_hovered", type, tab_hover)
		t.set_stylebox("tab_focus", type, tab_focus)
		t.set_color("font_selected_color", type, GOLD)
		t.set_color("font_unselected_color", type, FAINT)
		t.set_color("font_hovered_color", type, WHITE)
		t.set_font_size("font_size", type, FONT_BUTTON)
		t.set_font("font", type, bold_font())
	var tc_panel = StyleBoxFlat.new()
	tc_panel.bg_color = Color(0, 0, 0, 0)
	tc_panel.border_width_top = 1
	tc_panel.border_color = Color(1, 1, 1, 0.1)
	tc_panel.content_margin_top = 18
	t.set_stylebox("panel", "TabContainer", tc_panel)

	# Scroll bars: slim, out of the way.
	var sb_bg = StyleBoxFlat.new()
	sb_bg.bg_color = Color(1, 1, 1, 0.05)
	sb_bg.set_corner_radius_all(4)
	sb_bg.content_margin_left = 5
	sb_bg.content_margin_right = 5
	var sb_grab = StyleBoxFlat.new()
	sb_grab.bg_color = Color(1, 1, 1, 0.22)
	sb_grab.set_corner_radius_all(4)
	var sb_grab_hl = sb_grab.duplicate()
	sb_grab_hl.bg_color = GOLD_DIM
	t.set_stylebox("scroll", "VScrollBar", sb_bg)
	t.set_stylebox("grabber", "VScrollBar", sb_grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", sb_grab_hl)
	t.set_stylebox("grabber_pressed", "VScrollBar", sb_grab_hl)

	# Rich text (credits, tips)
	t.set_color("default_color", "RichTextLabel", DIM)
	t.set_font_size("normal_font_size", "RichTextLabel", FONT_BODY)
	t.set_font_size("bold_font_size", "RichTextLabel", FONT_BODY)
	t.set_font("bold_font", "RichTextLabel", bold_font())

	# Progress bar (loading)
	var pb_bg = StyleBoxFlat.new()
	pb_bg.bg_color = Color(1, 1, 1, 0.1)
	pb_bg.set_corner_radius_all(3)
	var pb_fill = StyleBoxFlat.new()
	pb_fill.bg_color = GOLD
	pb_fill.set_corner_radius_all(3)
	t.set_stylebox("background", "ProgressBar", pb_bg)
	t.set_stylebox("fill", "ProgressBar", pb_fill)

	t.set_color("font_color", "TooltipLabel", WHITE)
	t.set_stylebox("panel", "TooltipPanel", panel_box(PANEL_SOLID, 8, 10))
	_theme = t
	return t


static func _dot(size: int, col: Color) -> Texture2D:
	var img = Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r = size * 0.5
	for y in size:
		for x in size:
			var d = Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a = clampf(r - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * a))
	return ImageTexture.create_from_image(img)


static func _pill(on: bool) -> Texture2D:
	var w = 64
	var h = 34
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track = GOLD if on else Color(1, 1, 1, 0.18)
	var knob_x = w - h * 0.5 if on else h * 0.5
	for y in h:
		for x in w:
			var px = Vector2(x + 0.5, y + 0.5)
			var cx = clampf(px.x, h * 0.5, w - h * 0.5)
			var d = (px - Vector2(cx, h * 0.5)).length()
			var c = Color(0, 0, 0, 0)
			var a = clampf(h * 0.5 - d, 0.0, 1.0)
			if a > 0.0:
				c = Color(track.r, track.g, track.b, track.a * a)
			var dk = (px - Vector2(knob_x, h * 0.5)).length()
			var ak = clampf(h * 0.5 - 4.0 - dk, 0.0, 1.0)
			if ak > 0.0:
				var knob = Color(0.08, 0.09, 0.11) if on else Color(0.9, 0.92, 0.94)
				c = c.lerp(Color(knob.r, knob.g, knob.b, 1.0), ak)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static func _chevron() -> Texture2D:
	var s = 20
	var img = Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var dx = absf(x + 0.5 - s * 0.5)
			var yy = y + 0.5 - s * 0.32
			var d = absf(yy - (s * 0.36 - dx))
			var a = clampf(1.8 - d, 0.0, 1.0) if dx < s * 0.4 else 0.0
			img.set_pixel(x, y, Color(DIM.r, DIM.g, DIM.b, a))
	return ImageTexture.create_from_image(img)


# --- Small builders shared by the screens -------------------------------------

static func label(text: String, size := FONT_BODY, color := WHITE, bold := false) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", bold_font())
	return l


static func heading(text: String) -> Label:
	var l = label(text, FONT_HEAD, WHITE)
	l.add_theme_font_override("font", title_font())
	return l


static func button(text: String, size := FONT_BUTTON) -> Button:
	var b = Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


## A full-screen dimmer behind a centred panel.
static func scrim(alpha := 0.55) -> ColorRect:
	var r = ColorRect.new()
	r.color = Color(0.0, 0.01, 0.02, alpha)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## Hint row at the bottom of a screen, e.g. [["A", "Select"], ["B", "Back"]].
static func hint_bar(items: Array) -> HBoxContainer:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 28)
	for it in items:
		var key = label(it[0], FONT_SMALL, GOLD, true)
		var txt = label(it[1], FONT_SMALL, FAINT)
		var pair = HBoxContainer.new()
		pair.add_theme_constant_override("separation", 8)
		pair.add_child(key)
		pair.add_child(txt)
		h.add_child(pair)
	return h


## Chains focus neighbours top-to-bottom (wrapping) for a list of controls.
static func chain_focus(controls: Array, wrap := true, lock_sides := true) -> void:
	var n = controls.size()
	for i in n:
		var c: Control = controls[i]
		var prev: Control = controls[(i - 1 + n) % n] if (wrap or i > 0) else c
		var next: Control = controls[(i + 1) % n] if (wrap or i < n - 1) else c
		c.focus_neighbor_top = c.get_path_to(prev)
		c.focus_neighbor_bottom = c.get_path_to(next)
		c.focus_previous = c.get_path_to(prev)
		c.focus_next = c.get_path_to(next)
		if lock_sides:
			# A vertical list: d-pad / stick left-right must not wander off
			# to whatever happens to sit beside it (e.g. the title menu
			# behind the save-slot panel). Controls that use left / right
			# themselves (selectors, sliders) accept the event first.
			c.focus_neighbor_left = c.get_path_to(c)
			c.focus_neighbor_right = c.get_path_to(c)


## A row of dialog buttons: left / right moves (wrapping), up / down stays put
## so focus can't escape to the screen behind the dialog.
static func chain_row(controls: Array) -> void:
	var n = controls.size()
	for i in n:
		var c: Control = controls[i]
		var prev: Control = controls[(i - 1 + n) % n]
		var next: Control = controls[(i + 1) % n]
		c.focus_neighbor_left = c.get_path_to(prev)
		c.focus_neighbor_right = c.get_path_to(next)
		c.focus_previous = c.get_path_to(prev)
		c.focus_next = c.get_path_to(next)
		c.focus_neighbor_top = c.get_path_to(c)
		c.focus_neighbor_bottom = c.get_path_to(c)


## True for the gamepad / keyboard presses that navigate or confirm a menu.
static func is_nav_event(event: InputEvent) -> bool:
	for a in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept"]:
		if event.is_action_pressed(a):
			return true
	return false
