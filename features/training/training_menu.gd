extends CanvasLayer
## The training choice dialogs (features/training/training.gd owns this):
##   "welcome"  a new save: Training (recommended) / Test out / Skip training
##   "failed"   the test-out timer ran out: Training / Retry / Skip
## The game is paused while one is open; you must pick an option (pause / back
## do nothing). Fully usable with a gamepad: stick / d-pad moves, A selects.

const UiTheme = preload("res://features/frontend/ui_theme.gd")

signal chosen(what: String)

const OPTIONS := {
	"welcome": [
		["course", "Training (recommended)", "About 4 minutes: fly, land, hoops, aim, shoot."],
		["exam", "Test out", "Already fly FPV? 3 hoops and 3 targets against a generous clock."],
		["skip", "Skip training", "Straight into the valley. Replay it any time from the pause menu."],
	],
	"failed": [
		["course", "Training (recommended)", "Take the lessons step by step. No clock, no pressure."],
		["exam", "Retry the test", "Same test again: 3 hoops and 3 targets."],
		["skip", "Skip training", "Straight into the valley."],
	],
}

var kind := ""
var root: Control
var title_label: Label
var body_label: Label
var list: VBoxContainer
var buttons: Array = []


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	add_child(root)
	root.add_child(UiTheme.scrim(0.5))
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 40))
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.offset_left = -470
	p.offset_right = 470
	p.offset_top = -330
	p.offset_bottom = 330
	root.add_child(p)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	title_label = UiTheme.heading("")
	title_label.add_theme_font_size_override("font_size", 52)
	v.add_child(title_label)
	body_label = UiTheme.label("", UiTheme.FONT_BODY, UiTheme.DIM)
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body_label)
	var gap = Control.new()
	gap.custom_minimum_size.y = 12
	v.add_child(gap)
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	v.add_child(list)
	var spacer = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	v.add_child(UiTheme.hint_bar([["Stick / Arrows", "Choose"], ["A / Enter", "Select"]]))


func open(p_kind: String, pilot := "") -> void:
	kind = p_kind
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	buttons.clear()
	if kind == "failed":
		title_label.text = "OUT OF TIME"
		body_label.text = "No harm done - nothing is lost. Want the lessons, or another go at the test?"
	else:
		title_label.text = "WELCOME, PILOT"
		body_label.text = "%s is a 9 cm Tiny Whoop: light, twitchy and a lot of fun. A short training flight covers flying, landing, hoops and shooting." % (pilot if pilot != "" else "Your drone")
	for o in OPTIONS.get(kind, OPTIONS["welcome"]):
		var b = UiTheme.button(o[1])
		b.name = o[0]
		b.custom_minimum_size.y = 58
		var what: String = o[0]
		b.pressed.connect(func(): _press(what))
		b.mouse_entered.connect(func(): b.grab_focus())
		list.add_child(b)
		buttons.append(b)
		var sub = UiTheme.label(o[2], UiTheme.FONT_SMALL, UiTheme.FAINT)
		var m = MarginContainer.new()
		m.add_theme_constant_override("margin_left", 24)
		m.add_theme_constant_override("margin_bottom", 10)
		m.add_child(sub)
		list.add_child(m)
	UiTheme.chain_focus(buttons)
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_focus_first.call_deferred()


func _focus_first() -> void:
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.quiet_focus()
	if visible and not buttons.is_empty():
		buttons[0].grab_focus()


func is_open() -> bool:
	return visible


func _press(what: String) -> void:
	if not visible:
		return
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx("select")
	visible = false
	get_tree().paused = false
	chosen.emit(what)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	# A choice is required: pause / back must not open the pause menu behind us.
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		get_viewport().set_input_as_handled()
		return
	if UiTheme.is_nav_event(event):
		var fo = get_viewport().gui_get_focus_owner()
		if fo == null or not (fo in buttons):
			_focus_first()
			get_viewport().set_input_as_handled()
