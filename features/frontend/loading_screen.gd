extends CanvasLayer
## Loading screen with tips. Shown by startup_screen.gd from the moment a game
## is chosen until the world has loaded AND the terrain around the pad has
## streamed in (see startup_screen.gd wait_for_ground). In group
## "loading_screen": while it is visible the pause menu ignores input, and it
## swallows input so the drone doesn't get stick events.

const UiTheme = preload("res://features/frontend/ui_theme.gd")

const TIPS := [
	["Getting started", "Take off from the home pad, hover for a few seconds and land back on it. Then follow the Getting Started card (top right) to the Big Barn and the Old Silo: crystals are hidden inside."],
	["Rivers are deadly", "A Tiny Whoop doesn't swim. Touch the river and the drone is gone, and the crystals you were carrying stay where you went down."],
	["Video signal", "Your video link has a range. Static on screen means you're near the edge; lose the link for too long and the drone failsafes, cuts its motors and drops."],
	["Relays", "Every relay tower you repair extends your range. Hover over a broken tower's pad and hold Interact to restore it. Some repairs cost crystals."],
	["Underground", "Ground eats video signal. To light up a cave section, pause and select Drop relay beacon. More beacons are sold at the shop."],
	["Hoop trails", "Glowing hoop trails are scattered across the valley. Fly through the first hoop to start a run; every hoop has its own countdown, and seconds saved pay crystals."],
	["Prop damage", "Hard crashes chip your props and the drone pulls toward the damaged corner. Land on the repair bench on the home pad and hold Interact to fix them."],
	["Angle or acro", "Angle mode levels the drone when you let go of the right stick. When you're ready, switch to Acro in Settings > Flight and fly like a real FPV pilot."],
	["Journal", "Press J (or click the right stick) to open the journal: the main story, every side quest, and your logs. Track a side quest there and the HUD arrow leads to it."],
	["Camera view", "Press V or (Y) to switch between the FPV feed and a third-person view from just behind the drone. The crosshair shows where the drone is pointing in both."],
	["Crystals", "Crystals buy upgrades, parts and relay beacons. Shoot crystal veins and break open caches to find more."],
	["Keyboard flying", "No gamepad? Hold W to climb and let go to hover; S sinks, and tapping S twice cuts the motors. A and D strafe. The mouse turns the drone and tilts it forward or back: right click levels it (hold to aim), left click fires. Left hand on the keys, right hand on the mouse. Rebind the keys in Settings > Controls."],
]
const TIP_SECONDS := 7.0

var title_label: Label
var tip_head: Label
var tip_body: Label
var tip_card: Control
var status_label: Label
var bar: ProgressBar
var _tip := 0
var _tip_left := TIP_SECONDS
var _progress := 0.0
var _target := 0.0
var _fade := 1.0
var _closing := false
var _t := 0.0

signal finished


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("loading_screen")
	_tip = randi() % TIPS.size()
	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var bg = TextureRect.new()
	var g = Gradient.new()
	g.set_color(0, Color(0.05, 0.09, 0.13))
	g.set_color(1, Color(0.0, 0.01, 0.02))
	var gt = GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.3, 0.25)
	gt.fill_to = Vector2(1.1, 1.1)
	gt.width = 256
	gt.height = 256
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	var logo = TextureRect.new()
	logo.texture = load("res://logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.modulate = Color(1, 1, 1, 0.07)
	logo.anchor_left = 1.0
	logo.anchor_right = 1.0
	logo.anchor_top = 0.5
	logo.anchor_bottom = 0.5
	logo.offset_left = -900
	logo.offset_right = -60
	logo.offset_top = -420
	logo.offset_bottom = 320
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(logo)

	title_label = UiTheme.label("DRONE ADVENTURE", 30, UiTheme.FAINT)
	title_label.add_theme_font_override("font", UiTheme.title_font())
	title_label.position = Vector2(120, 90)
	root.add_child(title_label)

	tip_card = VBoxContainer.new()
	tip_card.add_theme_constant_override("separation", 14)
	tip_card.anchor_top = 1.0
	tip_card.anchor_bottom = 1.0
	tip_card.offset_left = 120
	tip_card.offset_right = 1100
	tip_card.offset_top = -470
	tip_card.offset_bottom = -200
	tip_card.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(tip_card)
	var tag = UiTheme.label("TIP", UiTheme.FONT_SMALL, UiTheme.GOLD, true)
	tip_card.add_child(tag)
	tip_head = UiTheme.label("", 48, UiTheme.WHITE)
	tip_head.add_theme_font_override("font", UiTheme.title_font())
	tip_card.add_child(tip_head)
	tip_body = UiTheme.label("", 28, UiTheme.DIM)
	tip_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_body.custom_minimum_size.x = 980
	tip_card.add_child(tip_body)

	var bottom = HBoxContainer.new()
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.anchor_right = 1.0
	bottom.offset_left = 120
	bottom.offset_right = -120
	bottom.offset_top = -140
	bottom.offset_bottom = -100
	root.add_child(bottom)
	status_label = UiTheme.label("Loading", UiTheme.FONT_SMALL, UiTheme.FAINT)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(status_label)
	bottom.add_child(UiTheme.hint_bar([["A / Enter", "Next tip"]]))
	bar = ProgressBar.new()
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.anchor_right = 1.0
	bar.offset_left = 120
	bar.offset_right = -120
	bar.offset_top = -92
	bar.offset_bottom = -86
	root.add_child(bar)
	_show_tip()


func set_title(text: String) -> void:
	title_label.text = text


func set_status(text: String, progress: float) -> void:
	status_label.text = text
	_target = maxf(_target, clampf(progress, 0.0, 1.0))


func _show_tip() -> void:
	tip_head.text = TIPS[_tip][0]
	tip_body.text = preload("res://features/frontend/prompts.gd").fmt(TIPS[_tip][1])
	tip_card.modulate.a = 0.0
	_tip_left = TIP_SECONDS


func next_tip() -> void:
	_tip = (_tip + 1) % TIPS.size()
	_show_tip()


## Fade out, then free.
func close() -> void:
	_closing = true
	_target = 1.0


func _process(delta: float) -> void:
	_t += delta
	_progress = move_toward(_progress, _target, delta * 0.8)
	bar.value = _progress
	tip_card.modulate.a = move_toward(tip_card.modulate.a, 1.0, delta * 2.5)
	_tip_left -= delta
	if _tip_left <= 0.0:
		next_tip()
	if _closing and _progress >= 0.999:
		_fade = move_toward(_fade, 0.0, delta * 2.5)
		for c in get_children():
			if c is CanvasItem:
				c.modulate.a = _fade
		if _fade <= 0.0:
			visible = false
			finished.emit()
			queue_free()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("menu_select"):
		next_tip()
	get_viewport().set_input_as_handled()
