extends CanvasLayer
## Self-contained HUD for missions: objective panel with a timer, a toast
## line for events, an interaction prompt and an on-screen marker that
## points at the current objective (next gate, drop-off, package...).
## Laid out for the game's 1920x1080 canvas_items stretch.
##
## When the unified HUD (features/ui/ui.tscn, group "ui_hud") is in the tree,
## everything is forwarded to it instead: the objective becomes the "missions"
## activity, toasts go to its queue, the prompt to its prompt line, and the
## marker to its compass / on-screen marker. The API below is unchanged.

const SOUNDS = {
	"gate": preload("res://import/CC 0 BY wobbleboxx/Coin01.wav"),
	"start": preload("res://import/CC 0 BY wobbleboxx/Rise02.wav"),
	"finish": preload("res://import/CC 0 BY wobbleboxx/Rise04.wav"),
	"fail": preload("res://import/CC 0 BY wobbleboxx/Downer01.wav"),
	"talk": preload("res://import/CC 0 BY wobbleboxx/FX01.wav"),
}
## Per-sound volume (dB). The wobbleboxx files range from -18 to -30 dBFS
## (loudest 400 ms RMS); these bring each to ~-24 so a gate blip is as loud
## as a "fail" downer.
const SOUND_DB = {"gate": 4.0, "start": -7.0, "finish": 4.0, "fail": -6.0, "talk": -3.0}

var missions = null
var panel: PanelContainer
var title_label: Label
var timer_label: Label
var info_label: Label
var toast_label: Label
var prompt_label: Label
var marker: Control
var player: AudioStreamPlayer

var toast_time = 0.0
var marker_pos = null      # Vector3 or null
var marker_text = ""
var marker_color = Color(1.0, 0.85, 0.1)

func _ready():
	layer = 2
	var root = Control.new()
	root.name = "root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	marker = Control.new()
	marker.name = "marker"
	marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.draw.connect(_draw_marker)
	root.add_child(marker)

	panel = PanelContainer.new()
	panel.name = "objective"
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.45)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 8
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -260
	panel.offset_right = 260
	panel.offset_top = 14
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	var box = VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	panel.add_child(box)
	title_label = make_label(30, Color(1.0, 0.85, 0.2))
	timer_label = make_label(56, Color(1, 1, 1))
	info_label = make_label(28, Color(0.85, 0.95, 1.0))
	box.add_child(title_label)
	box.add_child(timer_label)
	box.add_child(info_label)
	panel.visible = false

	toast_label = make_label(38, Color(1, 1, 1))
	toast_label.anchor_left = 0.5
	toast_label.anchor_right = 0.5
	toast_label.offset_left = -700
	toast_label.offset_right = 700
	toast_label.offset_top = 250
	toast_label.offset_bottom = 400
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.visible = false
	root.add_child(toast_label)

	prompt_label = make_label(34, Color(1.0, 0.95, 0.6))
	prompt_label.anchor_left = 0.5
	prompt_label.anchor_right = 0.5
	prompt_label.anchor_top = 1.0
	prompt_label.anchor_bottom = 1.0
	prompt_label.offset_left = -600
	prompt_label.offset_right = 600
	prompt_label.offset_top = -190
	prompt_label.offset_bottom = -140
	prompt_label.visible = false
	root.add_child(prompt_label)

	player = AudioStreamPlayer.new()
	player.volume_db = -6.0
	player.bus = &"UI"
	add_child(player)

func make_label(size, color) -> Label:
	var label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var settings = LabelSettings.new()
	settings.font_size = size
	settings.font_color = color
	settings.outline_size = 8
	settings.outline_color = Color(0, 0, 0)
	label.label_settings = settings
	return label

# --- API used by the mission scripts ----------------------------------------

func _ui():
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("ui_hud")

func _activity_head() -> String:
	if missions and missions.activity != null and missions.activity == missions.delivery:
		return "DELIVERY"
	return "RACE"

func show_objective(title, timer_text, info):
	var ui = _ui()
	if ui:
		panel.visible = false
		ui.set_activity("missions", {"head": _activity_head(), "title": title, "timer": timer_text, "detail": info})
		return
	panel.visible = true
	if title_label.text != title:
		title_label.text = title
	if timer_label.text != timer_text:
		timer_label.text = timer_text
	timer_label.visible = timer_text != ""
	if info_label.text != info:
		info_label.text = info

func hide_objective():
	panel.visible = false
	var ui = _ui()
	if ui:
		ui.clear_activity("missions")

func toast(text, seconds = 5.0):
	var ui = _ui()
	if ui:
		ui.toast(text, seconds)
		return
	toast_label.text = text
	toast_label.visible = true
	toast_time = seconds

func set_prompt(text):
	var ui = _ui()
	if ui:
		prompt_label.visible = false
		ui.set_prompt("missions", text)
		return
	if text == "":
		prompt_label.visible = false
		return
	prompt_label.text = text
	prompt_label.visible = true

func set_marker(pos, text = "", color = Color(1.0, 0.85, 0.1)):
	var ui = _ui()
	if ui:
		marker_pos = null
		marker.queue_redraw()
		if missions and missions.activity != null:
			ui.clear_suggestion("missions")
			if not ui.has_activity("missions"):
				ui.set_activity("missions", {"head": _activity_head(), "title": text})
			ui.set_activity_target("missions", pos, text)
		else:
			ui.set_suggestion("missions", {"head": "SUGGESTED RACE", "title": text,
				"detail": "Fly through the start gate to begin.", "target": pos, "label": text})
		return
	marker_pos = pos
	marker_text = text
	marker_color = color
	marker.queue_redraw()

func clear_marker():
	var ui = _ui()
	if ui:
		ui.clear_suggestion("missions")
		if ui.has_activity("missions"):
			ui.set_activity_target("missions", null)
	if marker_pos != null:
		marker_pos = null
		marker.queue_redraw()

func play(sound_name):
	if sound_name in SOUNDS:
		player.stream = SOUNDS[sound_name]
		player.volume_db = SOUND_DB.get(sound_name, -6.0)
		player.play()

static func format_time(seconds) -> String:
	if seconds == null:
		return "--"
	var minutes = int(seconds / 60.0)
	var rest = seconds - minutes * 60
	if minutes > 0:
		return "%d:%04.1f" % [minutes, rest]
	return "%.1fs" % rest

# --- Per frame -----------------------------------------------------------------

func _process(delta):
	if toast_time > 0.0:
		toast_time -= delta
		if toast_time <= 0.0:
			toast_label.visible = false
	# Stay out of the way of the pause menu and the shop dialogue.
	var hidden = false
	if missions and missions.world:
		var pause_screen = missions.world.get("pause_screen")
		if pause_screen and pause_screen.visible:
			hidden = true
	if visible == hidden:
		visible = not hidden
	if marker_pos != null:
		marker.queue_redraw()

func _draw_marker():
	if marker_pos == null:
		return
	var cam = marker.get_viewport().get_camera_3d()
	if cam == null:
		return
	var size = marker.size
	if size.x < 1:
		size = Vector2(1920, 1080)
	var centre = size / 2.0
	var dist = cam.global_position.distance_to(marker_pos)
	var label = marker_text
	if label != "":
		label += "  "
	label += "%d m" % int(dist)
	var font = ThemeDB.fallback_font
	var behind = cam.is_position_behind(marker_pos)
	var screen = Vector2.ZERO
	if not behind:
		screen = cam.unproject_position(marker_pos)
		# The camera may render to a differently sized viewport than the canvas.
		var vp = marker.get_viewport().get_visible_rect().size
		if vp.x > 0:
			screen *= size / vp
	var margin = 70.0
	var inside = not behind and screen.x > margin and screen.x < size.x - margin and screen.y > margin and screen.y < size.y - margin
	if inside:
		# Diamond on the target.
		var r = 18.0
		var pts = PackedVector2Array([screen + Vector2(0, -r), screen + Vector2(r, 0), screen + Vector2(0, r), screen + Vector2(-r, 0), screen + Vector2(0, -r)])
		marker.draw_polyline(pts, Color(0, 0, 0, 0.8), 7.0)
		marker.draw_polyline(pts, marker_color, 3.5)
		marker.draw_string_outline(font, screen + Vector2(-150, -30), label, HORIZONTAL_ALIGNMENT_CENTER, 300, 26, 6, Color(0, 0, 0))
		marker.draw_string(font, screen + Vector2(-150, -30), label, HORIZONTAL_ALIGNMENT_CENTER, 300, 26, marker_color)
		return
	# Off screen: an arrow on an ellipse around the centre pointing at it.
	var dir: Vector2
	if behind:
		var local = cam.global_transform.affine_inverse() * marker_pos
		dir = Vector2(local.x, -local.y)
		if dir.length() < 0.01:
			dir = Vector2(0, 1)
		# Behind you: push it to the bottom half so it reads as "turn around".
		dir = dir.normalized()
		if dir.y < 0.3:
			dir.y = 0.3
	else:
		dir = screen - centre
	dir = dir.normalized()
	# Kept clear of the game GUI in the bottom-right corner.
	var radius = Vector2(size.x * 0.30, size.y * 0.33)
	var tip = centre + Vector2(dir.x * radius.x, dir.y * radius.y)
	var side = Vector2(-dir.y, dir.x)
	var arrow = PackedVector2Array([tip + dir * 26.0, tip - dir * 12.0 + side * 20.0, tip - dir * 12.0 - side * 20.0])
	marker.draw_colored_polygon(arrow, marker_color)
	marker.draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[0]]), Color(0, 0, 0, 0.8), 3.0)
	var text_pos = tip - dir * 40.0 + Vector2(-150, 8)
	marker.draw_string_outline(font, text_pos, label, HORIZONTAL_ALIGNMENT_CENTER, 300, 24, 6, Color(0, 0, 0))
	marker.draw_string(font, text_pos, label, HORIZONTAL_ALIGNMENT_CENTER, 300, 24, marker_color)
