extends Control
## The Journal page of the pause menu (also opened with [J] / R3 while
## flying): a full-screen overlay like features/replay/completion_page.gd
## (add it under the menu's themed root, call open(), wait for `closed`).
##
## Left: one list, walked with the d-pad / stick / arrow keys:
##   MAIN STORY   the current step (its past steps are in the text)
##   SIDE QUESTS  every side story / odd job / research job on offer or
##                under way, with its current step
##   LOGS         the side stories so far, finds & rumours, the pilot's log
## Right: the focused row's text (right stick / Page Up / Down scrolls it).
## A / Enter on a quest tracks it (the HUD headline and arrow follow it; see
## journal.gd); on the tracked one, or on Main story, it goes back to the
## main story. B / Esc / Start (and J / R3) close the page.

signal closed

const UiTheme = preload("res://features/frontend/ui_theme.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

const LIST_W := 600
const SCROLL_SPEED := 900.0   # px / s at full stick

var list: VBoxContainer
var list_scroll: ScrollContainer
var text: RichTextLabel
var track_label: Label
var toast_label: Label
var rows: Array = []          # Buttons, in list order (row.get_meta("row") = the row's dict)
var _return_focus: Control = null
var _scroll_axis := 0.0
var _toast_left := 0.0


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	var title = UiTheme.heading("JOURNAL")
	title.add_theme_font_size_override("font_size", 52)
	head.add_child(title)
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	track_label = UiTheme.label("", UiTheme.FONT_SMALL + 2, UiTheme.GOLD, true)
	track_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(track_label)

	var body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 28)
	col.add_child(body)
	list_scroll = ScrollContainer.new()
	list_scroll.custom_minimum_size.x = LIST_W
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.follow_focus = true
	body.add_child(list_scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	list_scroll.add_child(list)
	text = RichTextLabel.new()
	text.bbcode_enabled = true
	text.scroll_active = true
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.focus_mode = Control.FOCUS_NONE
	text.add_theme_font_size_override("normal_font_size", 21)
	text.add_theme_font_size_override("bold_font_size", 25)
	body.add_child(text)

	toast_label = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.GREEN)
	col.add_child(toast_label)
	col.add_child(UiTheme.hint_bar([["A / Enter", "Track"], ["B / Esc", "Back"], ["Right stick / PgUp PgDn", "Scroll the text"]]))


func _journal() -> Node:
	return get_tree().get_first_node_in_group("journal")


func _node(group: String) -> Node:
	return get_tree().get_first_node_in_group(group)


# --- Rows ------------------------------------------------------------------------------

func _section(title: String) -> void:
	var l = UiTheme.label(title, UiTheme.FONT_SMALL, UiTheme.FAINT, true)
	if list.get_child_count() > 0:
		var gap = Control.new()
		gap.custom_minimum_size.y = 10
		list.add_child(gap)
	list.add_child(l)


func _row(r: Dictionary, label: String) -> Button:
	var b = UiTheme.button(label, 22)
	b.custom_minimum_size.x = LIST_W - 24
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.clip_text = true
	b.set_meta("row", r)
	b.focus_entered.connect(func(): _show(b))
	b.pressed.connect(func(): _activate(b))
	b.mouse_entered.connect(func():
		if b.is_visible_in_tree():
			b.grab_focus())
	list.add_child(b)
	rows.append(b)
	return b


func _row_text(r: Dictionary, tracked: String) -> String:
	match str(r.kind):
		"main":
			return ("★  " if tracked == "" else "     ") + "Main story\n     " + str(r.get("step", ""))
		"quest":
			var mark = "★  " if r.key == tracked else ("!   " if r.state == "available" else "     ")
			return mark + str(r.title) + "\n     " + str(r.get("step", ""))
	return "     " + str(r.title)


func rebuild() -> void:
	var keep = ""
	var fo = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if fo != null and fo.has_meta("row"):
		keep = str(fo.get_meta("row").get("key", ""))
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	rows.clear()
	var j = _journal()
	var tracked = j.tracked() if j != null else ""
	_section("MAIN STORY")
	_row({"kind": "main", "key": "", "step": j.main_title() if j != null else ""}, "")
	_section("SIDE QUESTS")
	var any = false
	if j != null:
		for e in j.entries():
			var r = e.duplicate()
			r["kind"] = "quest"
			_row(r, "")
			any = true
	if not any:
		list.add_child(UiTheme.label("     Nothing on offer right now.", UiTheme.FONT_SMALL, UiTheme.FAINT))
	_section("LOGS")
	if _node("quests") != null:
		_row({"kind": "log", "key": "log_quests", "title": "Side stories so far"}, "")
	_row({"kind": "log", "key": "log_finds", "title": "Finds & rumours"}, "")
	if _campaign() != null:
		_row({"kind": "log", "key": "log_pilot", "title": "Pilot's log: relays, video link, everything"}, "")
	for b in rows:
		b.text = _row_text(b.get_meta("row"), tracked)
		b.custom_minimum_size.y = 64 if str(b.get_meta("row").kind) != "log" else 40
	UiTheme.chain_focus(rows, false)
	track_label.text = "Tracking: " + (j.title_of(tracked) if tracked != "" else "the main story") if j != null else ""
	var target = rows[0] if not rows.is_empty() else null
	for b in rows:
		if str(b.get_meta("row").get("key", "")) == (keep if keep != "" else tracked):
			target = b
	if target != null:
		target.grab_focus()
		_show(target)


func _campaign() -> Node:
	var w = _journal().ui.world if _journal() != null and _journal().ui != null else null
	return w.get_node_or_null("campaign") if w != null else null


# --- The text on the right ------------------------------------------------------------

func _show(b: Button) -> void:
	var r: Dictionary = b.get_meta("row")
	var j = _journal()
	var tracked = j.tracked() if j != null else ""
	var bb = ""
	match str(r.kind):
		"main":
			var s = _node("story")
			bb = str(s.journal_bbcode()) if s != null and s.has_method("journal_bbcode") else ""
			if bb == "":
				bb = "[b]Main story[/b]\n[color=#ffd24d]  >  %s[/color]" % str(r.get("step", ""))
			var foot = "[color=#66ff88]The HUD follows the main story.[/color]" if tracked == "" \
				else "[color=#ffd24d][ui_accept]  Track the main story again[/color] [color=#889999](now tracking %s)[/color]" % j.title_of(tracked)
			bb = foot + "\n\n" + bb
		"quest":
			bb = str(r.get("detail", ""))
			var foot = ""
			if r.key == tracked:
				foot = "[color=#66ff88]★ Tracked: the HUD headline and arrow lead here.[/color]  [color=#889999][ui_accept] to go back to the main story.[/color]"
			else:
				foot = "[color=#ffd24d][ui_accept]  Track this quest[/color]  [color=#889999]The HUD headline and arrow lead here; the main story stays as the second line. Once it is done, tracking goes back to the main story.[/color]"
			bb = foot + "\n\n" + bb
		"log":
			bb = _log(str(r.key))
	text.text = _fmt_bb(bb)
	text.scroll_to_line(0)


var _rx: RegEx = null

## Prompts.fmt for BBCode: [interact] -> the key / button in use, with the
## key cap's own brackets escaped so they are not read as tags.
func _fmt_bb(bb: String) -> String:
	if _rx == null:
		_rx = RegEx.new()
		_rx.compile("\\[([a-z_]+)\\]")
	var out = bb
	for m in _rx.search_all(bb):
		var a = m.get_string(1)
		if InputMap.has_action(a):
			out = out.replace(m.get_string(0), Prompts.cap(a).replace("[", "[lb]"))
	return out


func _log(key: String) -> String:
	match key:
		"log_quests":
			var q = _node("quests")
			return str(q.journal_bbcode()) if q != null else ""
		"log_pilot":
			var c = _campaign()
			return str(c.journal_bbcode()) if c != null and c.has_method("journal_bbcode") else ""
		"log_finds":
			var L = []
			for sec in get_tree().get_nodes_in_group("journal_section"):
				if sec.is_in_group("quests") or sec.is_in_group("story") or not sec.has_method("journal_bbcode"):
					continue
				var block = str(sec.journal_bbcode())
				if block != "":
					L.append(block)
			for n in get_tree().get_nodes_in_group("wildlife"):
				if n.has_method("journal_bbcode"):
					var b = str(n.journal_bbcode())
					if b != "":
						L.append(b)
					break
			return "\n\n".join(L) if not L.is_empty() else "[color=#889999]Nothing found yet. Fly around and look closely: finds glint and chime when you are near.[/color]"
	return ""


# --- Track ---------------------------------------------------------------------------

func _activate(b: Button) -> void:
	var r: Dictionary = b.get_meta("row")
	var j = _journal()
	if j == null:
		return
	match str(r.kind):
		"main":
			if j.tracked() != "":
				j.untrack()
				_toast("Tracking the main story.")
				_sfx("select")
		"quest":
			if r.key == j.tracked():
				j.untrack()
				_toast("Back to the main story: %s" % j.main_title())
			else:
				j.track(str(r.key))
				_toast("Tracking %s. Its arrow is on the HUD." % str(r.title))
			_sfx("select")
		_:
			return
	rebuild()


func _toast(t: String) -> void:
	toast_label.text = t
	_toast_left = 3.0


func _sfx(kind: String) -> void:
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx(kind)


# --- Open / close --------------------------------------------------------------------

func open(return_focus: Control = null) -> void:
	_return_focus = return_focus
	toast_label.text = ""
	visible = true
	rebuild()


func close() -> void:
	if not visible:
		return
	visible = false
	_scroll_axis = 0.0
	closed.emit()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()


func _process(delta: float) -> void:
	if not visible:
		return
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0:
			toast_label.text = ""
	if absf(_scroll_axis) > 0.25:
		var sb = text.get_v_scroll_bar()
		sb.value += _scroll_axis * SCROLL_SPEED * delta


## _input, not _unhandled_input: the pause menu underneath closes on the same buttons.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventJoypadMotion and event.axis == JOY_AXIS_RIGHT_Y:
		_scroll_axis = event.axis_value
		return
	if event is InputEventKey and event.pressed and (event.keycode == KEY_PAGEDOWN or event.keycode == KEY_PAGEUP):
		var sb = text.get_v_scroll_bar()
		sb.value += (1.0 if event.keycode == KEY_PAGEDOWN else -1.0) * text.size.y * 0.8
		get_viewport().set_input_as_handled()
		return
	var shortcut = (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_J) \
		or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_RIGHT_STICK)
	if shortcut or event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_sfx("back")
		close()
