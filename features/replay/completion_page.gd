extends Control
## The Valley Completion page of the pause menu: a full-screen overlay (add
## it under the menu's themed root, call open(), wait for `closed`), like
## features/achievements/achievements_page.gd. Shows the overall per cent,
## every area with its counts per kind, and the ghost toggle.

signal closed

const UiTheme = preload("res://features/frontend/ui_theme.gd")

var text: RichTextLabel
var count_label: Label
var ghost_button: Button
var _return_focus: Control = null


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
	var title = UiTheme.heading("VALLEY COMPLETION")
	title.add_theme_font_size_override("font_size", 52)
	head.add_child(title)
	var sp = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	count_label = UiTheme.label("", UiTheme.FONT_HEAD, UiTheme.GOLD, true)
	count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(count_label)
	text = RichTextLabel.new()
	text.bbcode_enabled = true
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.focus_mode = Control.FOCUS_ALL
	text.add_theme_font_size_override("normal_font_size", 21)
	text.add_theme_font_size_override("bold_font_size", 25)
	col.add_child(text)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	ghost_button = UiTheme.button("", 24)
	ghost_button.pressed.connect(_toggle_ghosts)
	row.add_child(ghost_button)
	var back = UiTheme.button("Back", 24)
	back.pressed.connect(close)
	row.add_child(back)
	row.add_child(UiTheme.label("Ghosts replay your best hoop trail, race and Candy City runs.", UiTheme.FONT_SMALL, UiTheme.FAINT))


func _replay() -> Node:
	return get_tree().get_first_node_in_group("replay")


func refresh() -> void:
	var r = _replay()
	if r == null or not r.started:
		count_label.text = ""
		text.text = "Nothing to count here."
		ghost_button.visible = false
		return
	text.text = r.completion.page_bbcode()
	var s: Dictionary = r.completion.summary
	count_label.text = "%d%%   %d / %d" % [int(s.pct), int(s.done), int(s.total)]
	ghost_button.visible = true
	ghost_button.text = "Ghost of my best run: %s" % ("ON" if bool(r.state().ghosts) else "OFF")


func _toggle_ghosts() -> void:
	var r = _replay()
	if r == null or not r.started:
		return
	r.state()["ghosts"] = not bool(r.state().ghosts)
	r.save()
	refresh()


func open(return_focus: Control = null) -> void:
	_return_focus = return_focus
	refresh()
	visible = true
	(ghost_button if ghost_button.visible else text).grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()


## _input, not _unhandled_input: the pause menu underneath closes on the same buttons.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()
