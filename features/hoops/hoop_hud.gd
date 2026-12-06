extends CanvasLayer
## Minimal self-contained HUD for hoop trails (same style as the missions
## HUD): a run panel with the segment countdown, a small "trail ahead" hint,
## a toast line for results, an on-screen marker on the next hoop, and sounds.
## Set hoops.show_hud = false to hide it (e.g. once a unified tracker shows
## hoops.get_status() instead); sounds and toasts still play.

const SOUNDS = {
	"hoop": preload("res://import/CC 0 BY wobbleboxx/Coin01.wav"),
	"start": preload("res://import/CC 0 BY wobbleboxx/Rise02.wav"),
	"finish": preload("res://import/CC 0 BY wobbleboxx/Rise04.wav"),
	"fail": preload("res://import/CC 0 BY wobbleboxx/Downer01.wav"),
	"tick": preload("res://import/CC 0 BY wobbleboxx/FX01.wav"),
}

var hoops = null
var root: Control
var panel: PanelContainer
var title_label: Label
var timer_label: Label
var info_label: Label
var hint_label: Label
var toast_label: Label
var marker: Control
var player: AudioStreamPlayer

var toast_time := 0.0
var marker_pos = null
var marker_text := ""
var timer_color := Color(1, 1, 1)

func _ready():
	layer = 2
	root = Control.new()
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
	panel.name = "run"
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.45)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 6
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -230
	panel.offset_right = 230
	panel.offset_top = 14
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(panel)
	var box = VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	panel.add_child(box)
	title_label = make_label(28, Color(0.45, 1.0, 0.65))
	timer_label = make_label(54, Color(1, 1, 1))
	info_label = make_label(26, Color(0.85, 0.95, 1.0))
	box.add_child(title_label)
	box.add_child(timer_label)
	box.add_child(info_label)
	panel.visible = false

	hint_label = make_label(28, Color(0.6, 1.0, 0.75))
	hint_label.anchor_left = 0.5
	hint_label.anchor_right = 0.5
	hint_label.offset_left = -500
	hint_label.offset_right = 500
	hint_label.offset_top = 130
	hint_label.offset_bottom = 170
	hint_label.visible = false
	root.add_child(hint_label)

	toast_label = make_label(36, Color(1, 1, 1))
	toast_label.anchor_left = 0.5
	toast_label.anchor_right = 0.5
	toast_label.offset_left = -700
	toast_label.offset_right = 700
	toast_label.offset_top = 250
	toast_label.offset_bottom = 420
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.visible = false
	root.add_child(toast_label)

	player = AudioStreamPlayer.new()
	player.volume_db = -6.0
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

func show_run(title: String, timer_text: String, info: String, urgent: bool, top := 14.0):
	panel.visible = true
	if panel.offset_top != top:
		panel.offset_top = top
	if title_label.text != title:
		title_label.text = title
	if timer_label.text != timer_text:
		timer_label.text = timer_text
	var c = Color(1.0, 0.35, 0.25) if urgent else Color(1, 1, 1)
	if c != timer_color:
		timer_color = c
		timer_label.label_settings.font_color = c
	if info_label.text != info:
		info_label.text = info

func hide_run():
	panel.visible = false

func set_hint(text: String):
	if text == "":
		hint_label.visible = false
		return
	if hint_label.text != text:
		hint_label.text = text
	hint_label.visible = true

func toast(text: String, seconds := 5.0):
	toast_label.text = text
	toast_label.visible = true
	toast_time = seconds

func set_marker(pos, text := ""):
	marker_pos = pos
	marker_text = text
	marker.queue_redraw()

func clear_marker():
	if marker_pos != null:
		marker_pos = null
		marker.queue_redraw()

func play(sound_name: String):
	if sound_name in SOUNDS:
		player.stream = SOUNDS[sound_name]
		player.play()

static func format_time(seconds) -> String:
	if seconds == null:
		return "--"
	var minutes = int(seconds / 60.0)
	var rest = seconds - minutes * 60
	if minutes > 0:
		return "%d:%04.1f" % [minutes, rest]
	return "%.1fs" % rest

func _process(delta):
	if toast_time > 0.0:
		toast_time -= delta
		if toast_time <= 0.0:
			toast_label.visible = false
	var hidden = false
	if hoops and hoops.world:
		var pause_screen = hoops.world.get("pause_screen")
		if pause_screen and pause_screen.visible:
			hidden = true
	if root.visible == hidden:
		root.visible = not hidden
	if marker_pos != null:
		marker.queue_redraw()

func _draw_marker():
	if marker_pos == null or (hoops and not hoops.show_hud):
		return
	var cam = marker.get_viewport().get_camera_3d()
	if cam == null:
		return
	var size = marker.size
	if size.x < 1:
		size = Vector2(1920, 1080)
	var centre = size / 2.0
	var color = Color(1.0, 0.85, 0.1)
	var label = marker_text
	if label != "":
		label += "  "
	label += "%d m" % int(cam.global_position.distance_to(marker_pos))
	var font = ThemeDB.fallback_font
	var behind = cam.is_position_behind(marker_pos)
	var screen = Vector2.ZERO
	if not behind:
		screen = cam.unproject_position(marker_pos)
		var vp = marker.get_viewport().get_visible_rect().size
		if vp.x > 0:
			screen *= size / vp
	var margin = 70.0
	var inside = not behind and screen.x > margin and screen.x < size.x - margin and screen.y > margin and screen.y < size.y - margin
	if inside:
		var r = 16.0
		var pts = PackedVector2Array([screen + Vector2(0, -r), screen + Vector2(r, 0), screen + Vector2(0, r), screen + Vector2(-r, 0), screen + Vector2(0, -r)])
		marker.draw_polyline(pts, Color(0, 0, 0, 0.8), 7.0)
		marker.draw_polyline(pts, color, 3.5)
		marker.draw_string_outline(font, screen + Vector2(-150, -28), label, HORIZONTAL_ALIGNMENT_CENTER, 300, 24, 6, Color(0, 0, 0))
		marker.draw_string(font, screen + Vector2(-150, -28), label, HORIZONTAL_ALIGNMENT_CENTER, 300, 24, color)
		return
	var dir: Vector2
	if behind:
		var local = cam.global_transform.affine_inverse() * marker_pos
		dir = Vector2(local.x, -local.y)
		if dir.length() < 0.01:
			dir = Vector2(0, 1)
		dir = dir.normalized()
		if dir.y < 0.3:
			dir.y = 0.3
	else:
		dir = screen - centre
	dir = dir.normalized()
	var radius = Vector2(size.x * 0.30, size.y * 0.33)
	var tip = centre + Vector2(dir.x * radius.x, dir.y * radius.y)
	var side = Vector2(-dir.y, dir.x)
	var arrow = PackedVector2Array([tip + dir * 26.0, tip - dir * 12.0 + side * 20.0, tip - dir * 12.0 - side * 20.0])
	marker.draw_colored_polygon(arrow, color)
	marker.draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[0]]), Color(0, 0, 0, 0.8), 3.0)
	var text_pos = tip - dir * 40.0 + Vector2(-150, 8)
	marker.draw_string_outline(font, text_pos, label, HORIZONTAL_ALIGNMENT_CENTER, 300, 22, 6, Color(0, 0, 0))
	marker.draw_string(font, text_pos, label, HORIZONTAL_ALIGNMENT_CENTER, 300, 22, color)
