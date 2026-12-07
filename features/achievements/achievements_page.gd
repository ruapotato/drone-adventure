extends Control
## The Achievements page: a full-screen overlay used by the pause menu and
## the title menu (add it as a child of their themed root, call open(), wait
## for `closed`).
##
## A three-column grid of cards, walked with the d-pad / stick / arrow keys
## (the scroll follows the focus); B / Esc closes. Unlocked cards are bright
## with a gold bar; locked ones are dim; stat achievements show a progress
## bar when a save is loaded (the manager, group "achievements", has the
## numbers); hidden ones read "???" until earned. The unlocked state is the
## account-wide one (user://achievements.cfg), so the title menu can show it
## with no save loaded.

signal closed

const Data = preload("res://features/achievements/achievements_data.gd")
const Global = preload("res://features/achievements/achievements_global.gd")
const UiTheme = preload("res://features/frontend/ui_theme.gd")

const COLUMNS := 3
const CARD := Vector2(540, 118)

var cards: Array = []             # Buttons, in LIST order
var count_label: Label
var detail: Label
var scroll: ScrollContainer
var grid: GridContainer
var _return_focus: Control = null


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _fe():
	return get_node_or_null("/root/Frontend")


func _build() -> void:
	add_child(UiTheme.scrim(0.72))
	var panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 32))
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 70
	panel.offset_right = -70
	panel.offset_top = 50
	panel.offset_bottom = -50
	add_child(panel)
	var col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)
	var head = HBoxContainer.new()
	col.add_child(head)
	var title = UiTheme.heading("ACHIEVEMENTS")
	title.add_theme_font_size_override("font_size", 52)
	head.add_child(title)
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	count_label = UiTheme.label("", UiTheme.FONT_HEAD, UiTheme.GOLD, true)
	count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(count_label)

	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	col.add_child(scroll)
	var pad = MarginContainer.new()
	pad.add_theme_constant_override("margin_right", 18)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 4)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pad)
	grid = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	pad.add_child(grid)
	for a in Data.LIST:
		var c = _card(a)
		grid.add_child(c)
		cards.append(c)
	_chain()

	detail = UiTheme.label("", UiTheme.FONT_BODY, UiTheme.DIM)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size.y = 40
	col.add_child(detail)
	col.add_child(UiTheme.hint_bar([["D-pad / Arrows", "Browse"], ["B / Esc", "Back"]]))


func _card(a: Dictionary) -> Button:
	var b = Button.new()
	b.name = a.id
	b.custom_minimum_size = CARD
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_ALL
	b.clip_contents = true
	var row = HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 16
	row.offset_right = -14
	row.offset_top = 10
	row.offset_bottom = -10
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var badge = PanelContainer.new()
	badge.name = "badge"
	badge.custom_minimum_size = Vector2(68, 68)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bl = UiTheme.label("", 26, Color(0.05, 0.07, 0.1), true)
	bl.name = "letters"
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(bl)
	row.add_child(badge)
	var v = VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var t = UiTheme.label("", 24, UiTheme.WHITE, true)
	t.name = "title"
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.clip_text = true
	v.add_child(t)
	var d = UiTheme.label("", 17, UiTheme.FAINT)
	d.name = "desc"
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.max_lines_visible = 2
	d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(d)
	var pr = HBoxContainer.new()
	pr.name = "progress"
	pr.add_theme_constant_override("separation", 10)
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(pr)
	var bar = ProgressBar.new()
	bar.name = "bar"
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	bg.set_corner_radius_all(4)
	var fg = StyleBoxFlat.new()
	fg.bg_color = UiTheme.GOLD
	fg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	pr.add_child(bar)
	var pl = UiTheme.label("", 16, UiTheme.DIM)
	pl.name = "num"
	pr.add_child(pl)
	b.focus_entered.connect(func(): _on_focus(a.id))
	b.mouse_entered.connect(func():
		if b.is_visible_in_tree():
			b.grab_focus())
	return b


## Explicit neighbours: a grid that stops at its edges (no wandering off to
## the menu behind the overlay).
func _chain() -> void:
	var n = cards.size()
	for i in n:
		var c: Control = cards[i]
		var left = i - 1 if i % COLUMNS > 0 else i
		var right = i + 1 if i % COLUMNS < COLUMNS - 1 and i + 1 < n else i
		var up = i - COLUMNS if i - COLUMNS >= 0 else i
		var down = i + COLUMNS if i + COLUMNS < n else (n - 1 if i / COLUMNS < (n - 1) / COLUMNS else i)
		c.focus_neighbor_left = c.get_path_to(cards[left])
		c.focus_neighbor_right = c.get_path_to(cards[right])
		c.focus_neighbor_top = c.get_path_to(cards[up])
		c.focus_neighbor_bottom = c.get_path_to(cards[down])
		c.focus_previous = c.get_path_to(cards[maxi(i - 1, 0)])
		c.focus_next = c.get_path_to(cards[mini(i + 1, n - 1)])


func _manager() -> Node:
	var m = get_tree().get_first_node_in_group("achievements")
	return m if m != null and m.get("started") == true else null


static func _fmt(v: float) -> String:
	return str(int(v))


func refresh() -> void:
	var mgr = _manager()
	var got = 0
	for i in cards.size():
		var a: Dictionary = Data.LIST[i]
		var b: Button = cards[i]
		var on = Global.is_unlocked(a.id)
		var secret = bool(a.get("hidden", false)) and not on
		if on:
			got += 1
		var cat: Array = Data.CATEGORIES[a.cat]
		var badge: PanelContainer = b.find_child("badge", true, false)
		var sb = StyleBoxFlat.new()
		sb.bg_color = (cat[2] as Color) if on else Color(1, 1, 1, 0.1)
		sb.set_corner_radius_all(34)
		badge.add_theme_stylebox_override("panel", sb)
		var letters: Label = b.find_child("letters", true, false)
		letters.text = "?" if secret else str(cat[1])
		letters.add_theme_color_override("font_color", Color(0.05, 0.07, 0.1) if on else UiTheme.FAINT)
		var t: Label = b.find_child("title", true, false)
		t.text = "???" if secret else str(a.title)
		t.add_theme_color_override("font_color", UiTheme.GOLD if on else (UiTheme.FAINT if secret else UiTheme.DIM))
		var d: Label = b.find_child("desc", true, false)
		d.text = "A hidden achievement. Keep flying." if secret else str(a.desc)
		d.add_theme_color_override("font_color", UiTheme.DIM if on else UiTheme.FAINT)
		var pr: Control = b.find_child("progress", true, false)
		var show_bar = a.has("stat") and not on and not secret and mgr != null
		pr.visible = show_bar
		if show_bar:
			var p: Dictionary = mgr.progress(a.id)
			var bar: ProgressBar = pr.get_node("bar")
			bar.max_value = p.goal
			bar.value = p.value
			(pr.get_node("num") as Label).text = "%s / %s" % [_fmt(p.value), _fmt(p.goal)]
		b.set_meta("unlocked", on)
		b.set_meta("secret", secret)
	count_label.text = "%d / %d" % [got, cards.size()]


func _on_focus(id: String) -> void:
	var a = Data.get_ach(id)
	var on = Global.is_unlocked(id)
	if bool(a.get("hidden", false)) and not on:
		detail.text = "???   ·   Hidden until you stumble into it."
		return
	var cat = str(Data.CATEGORIES[a.cat][0])
	var tail = ""
	if on:
		var when = Global.unlocked_at(id)
		tail = "   ·   Unlocked " + Time.get_date_string_from_unix_time(when) if when > 0 else "   ·   Unlocked"
	detail.text = "%s   ·   %s%s" % [cat, a.desc, tail]


func open(return_focus: Control = null) -> void:
	_return_focus = return_focus
	refresh()
	visible = true
	scroll.scroll_vertical = 0
	var fe = _fe()
	if fe:
		fe.quiet_focus()
	cards[0].grab_focus()
	_on_focus(Data.LIST[0].id)


func close() -> void:
	if not visible:
		return
	visible = false
	var fe = _fe()
	if fe:
		fe.sfx("back")
	closed.emit()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		if fe:
			fe.quiet_focus()
		_return_focus.grab_focus()


## _input, not _unhandled_input: the menus underneath close themselves on the
## same buttons, so this takes them first.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()
