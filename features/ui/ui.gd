extends CanvasLayer
## Unified HUD: one objective card, one compass, one on-screen marker, one
## message queue, one prompt line. Every feature HUD feeds this instead of
## drawing its own (campaign_hud.gd, mission_hud.gd, exploration/hud.gd and
## gui.gd forward to it when it exists, and fall back to their old drawing
## when it doesn't). goals.gd picks what to show.
##
## Layout (1920x1080 canvas, centre and horizon kept clear):
##   top right      objective card: signal, ONE goal, distance, 2 secondary
##   top centre     boss bar / activity timer, then the message queue
##   bottom centre  interaction prompt + warnings, compass tape under it
##   on target      a small diamond with the distance
##   bottom right   stock gui.tscn (chase cam, power, crystals) - untouched
##
## Instance features/ui/ui.tscn once as a child of the "world" node.
## API for other features (find it with get_tree().get_first_node_in_group("ui_hud")):
##   toast(text, seconds = 0)        queued message (0 = by length)
##   banner(title, sub = "")         queued big message with a chime
##   set_activity(source, dict)      / clear_activity(source)
##   set_suggestion(source, dict)    / clear_suggestion(source)
##   set_prompt(source, text, progress = -1)
##   set_warning(key, text)          "" clears it
##   set_campaign_objective(head, title, detail)
##   set_signal(value, link, lost, failsafe)
##   set_wanted(stars, blink, caption = "")  sheriff's stars (features/wanted),
##                                   drawn at the top of the top-centre stack
##
## Status strip at the top of the card (adapters, polled at ~8 Hz):
##   group "drone_damage" -> get_status(): {"props": {"FL": 0..1, "FR", "RL",
##       "RR"} (or an Array in that order, or 0..100), "summary": String,
##       "repair_cost": int (optional)}
##   group "weather" -> get_status(): {"wind_dir": Vector3 (the way the wind
##       blows toward) or float (radians, 0 = north/-Z, clockwise),
##       "wind_speed": m/s, "gust": m/s (optional), "condition": "calm" /
##       "breezy" / "windy" / "rain" / "snow" / "storm", "shield_warning":
##       String ("" = none; a bool "shield_drain" also works)}

const Goals = preload("res://features/ui/goals.gd")
const Journal = preload("res://features/journal/journal.gd")
const AudioRouter = preload("res://features/ui/audio_router.gd")

const GOLD := Color(1.0, 0.82, 0.3)
const WHITE := Color(1, 1, 1)
const DIM := Color(0.8, 0.84, 0.88)
const FAINT := Color(0.62, 0.67, 0.72)
const GREEN := Color(0.35, 1.0, 0.5)
const AMBER := Color(1.0, 0.75, 0.25)
const RED := Color(1.0, 0.35, 0.28)
const PANEL_BG := Color(0.02, 0.04, 0.07, 0.55)
const CARD_W := 430.0
const MIX_RATE := 22050

var world: Node = null
var drone: Node3D = null
var goals: Node = null
## features/journal/journal.gd: which quest the headline follows.
var journal: Node = null
## True while flight training (features/training) or the "getting started"
## steps are still running (other features
## use this to stay quiet, e.g. the job-givers' "!" markers).
var tour_active: bool:
	get:
		return goals != null and (goals.training() != null or goals.tour_index() < goals.TOUR.size())

# Pushed state
var activities := {}
var suggestions := {}
var prompts := {}          # source -> [text, progress, serial]
var warnings := {}
## What the drone carries, per source (set_carrying): "Carrying: <item>".
var carrying := {}
var carry_label: Label
var campaign_obj := {"head": "", "title": "", "detail": ""}
var signal_state = null    # [value, link, lost, failsafe]
var discovery_node = null
var exploration_progress := ""
var _prompt_serial := 0

# Message queue
var queue: Array = []      # {kind, title, sub, secs}
var current = null
var current_left := 0.0

# Nodes
var root: Control
var card: PanelContainer
var sig_row: HBoxContainer
var sig_bars: Array = []
var sig_label: Label
var prop_glyph: Control
var wind_arrow: Control
var wind_label: Label
var weather_icon: Control
var damage_label: Label
var damage_status := {}
var weather_status := {}
var head_label: Label
var title_label: Label
var detail_label: Label
var card_bar: ProgressBar
var dist_row: HBoxContainer
var dist_arrow: Control
var dist_label: Label
var sec_sep: HSeparator
var sec_labels: Array = []
var hint_label: Label
var top_stack: VBoxContainer
var boss_box: VBoxContainer
var boss_label: Label
var boss_bar: ProgressBar
var timer_box: VBoxContainer
var timer_label: Label
var timer_sub: Label
var toast_panel: PanelContainer
var toast_title: Label
var toast_sub: Label
var bottom_stack: VBoxContainer
var warn_label: Label
var prompt_panel: PanelContainer
var prompt_label: Label
var prompt_bar: ProgressBar
var compass: Control
var overlay: Control
var chime: AudioStreamPlayer

var _goal_timer := 0.0
var _t := 0.0
var _toast_tween: Tween


# --- Drawing helpers ------------------------------------------------------------

class Arrow extends Control:
	var angle := 0.0
	var color := Color(1.0, 0.82, 0.3)
	func _draw() -> void:
		var c = size * 0.5
		var pts = PackedVector2Array([Vector2(0, -11), Vector2(8, 8), Vector2(0, 3), Vector2(-8, 8)])
		var xf = Transform2D(angle, c)
		var out = PackedVector2Array()
		for p in pts:
			out.append(xf * p)
		draw_colored_polygon(out, color)
		out.append(out[0])
		draw_polyline(out, Color(0, 0, 0, 0.8), 1.5)


## Four-prop drone seen from above; each rotor coloured by its health.
class PropGlyph extends Control:
	var health := [1.0, 1.0, 1.0, 1.0] # FL, FR, RL, RR
	func _draw() -> void:
		var c = size * 0.5
		var d = size.x * 0.27
		var pos = [c + Vector2(-d, -d), c + Vector2(d, -d), c + Vector2(-d, d), c + Vector2(d, d)]
		draw_line(pos[0], pos[3], Color(0.85, 0.88, 0.92, 0.8), 2.5)
		draw_line(pos[1], pos[2], Color(0.85, 0.88, 0.92, 0.8), 2.5)
		draw_rect(Rect2(c - Vector2(3, 4), Vector2(6, 8)), Color(0.85, 0.88, 0.92, 0.9))
		for i in 4:
			var h = clampf(float(health[i]), 0.0, 1.0)
			var col = Color(0.35, 1.0, 0.5) if h > 0.7 else (Color(1.0, 0.75, 0.25) if h > 0.35 else Color(1.0, 0.3, 0.25))
			if h <= 0.01:
				col = Color(0.4, 0.4, 0.4)
			draw_circle(pos[i], size.x * 0.17, Color(0, 0, 0, 0.6))
			draw_arc(pos[i], size.x * 0.15, 0, TAU, 20, col, 2.5)
			# Missing bite = damage.
			draw_arc(pos[i], size.x * 0.08, -PI * 0.5, -PI * 0.5 + TAU * h, 16, col, 3.0)


## Weather icon: sun, wind lines, cloud with rain / snow / bolt.
class WeatherIcon extends Control:
	var condition := "calm"
	func _cloud(c: Vector2, col: Color) -> void:
		draw_circle(c + Vector2(-6, 2), 6, col)
		draw_circle(c + Vector2(2, -3), 8, col)
		draw_circle(c + Vector2(9, 3), 5, col)
		draw_rect(Rect2(c + Vector2(-6, 2), Vector2(15, 6)), col)
	func _draw() -> void:
		var c = size * 0.5
		var w = Color(0.9, 0.93, 0.97)
		match condition:
			"calm", "":
				draw_circle(c, 6, Color(1.0, 0.85, 0.35))
				for i in 8:
					var a = i * TAU / 8.0
					draw_line(c + Vector2(cos(a), sin(a)) * 9, c + Vector2(cos(a), sin(a)) * 12, Color(1.0, 0.85, 0.35), 2.0)
			"breezy", "windy":
				var n = 2 if condition == "breezy" else 3
				for i in n:
					var y = c.y - 6 + i * 6
					draw_line(Vector2(c.x - 11, y), Vector2(c.x + 6, y), w, 2.0)
					draw_arc(Vector2(c.x + 6, y - 3), 3, -PI * 0.5, PI * 0.5, 6, w, 2.0)
			"rain":
				_cloud(c + Vector2(0, -4), w)
				for i in 3:
					draw_line(c + Vector2(-6 + i * 6, 8), c + Vector2(-8 + i * 6, 13), Color(0.5, 0.75, 1.0), 2.0)
			"snow":
				_cloud(c + Vector2(0, -4), w)
				for i in 3:
					draw_circle(c + Vector2(-6 + i * 6, 11), 1.8, w)
			"storm":
				_cloud(c + Vector2(0, -4), Color(0.7, 0.72, 0.78))
				draw_colored_polygon(PackedVector2Array([c + Vector2(1, 5), c + Vector2(-4, 12), c + Vector2(0, 12), c + Vector2(-2, 17), c + Vector2(5, 9), c + Vector2(1, 9)]), Color(1.0, 0.85, 0.3))
			_:
				_cloud(c, w)


class Compass extends Control:
	var ui
	const FOV := PI * 0.5   # half-width of the tape: +-90 degrees
	func _draw() -> void:
		var w = size.x
		var h = size.y
		var font = ThemeDB.fallback_font
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(0.02, 0.04, 0.07, 0.5)
		sb.set_corner_radius_all(8)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var heading = ui.camera_heading()
		# Ticks every 15 degrees, letters every 45.
		var names = {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
		for deg in range(0, 360, 15):
			var rel = wrapf(deg_to_rad(deg) - heading, -PI, PI)
			if abs(rel) > FOV:
				continue
			var x = w * 0.5 + rel / FOV * (w * 0.5 - 14.0)
			var fade = 1.0 - pow(abs(rel) / FOV, 3.0)
			if names.has(deg):
				var col = Color(1, 1, 1, 0.85 * fade) if deg % 90 == 0 else Color(0.8, 0.84, 0.88, 0.6 * fade)
				var fs = 18 if deg % 90 == 0 else 14
				draw_string(font, Vector2(x - 20, h - 9), names[deg], HORIZONTAL_ALIGNMENT_CENTER, 40, fs, col)
			else:
				draw_line(Vector2(x, h - 16), Vector2(x, h - 8), Color(1, 1, 1, 0.35 * fade), 2.0)
		# Centre notch.
		draw_line(Vector2(w * 0.5, 0), Vector2(w * 0.5, 6), Color(1, 1, 1, 0.6), 2.0)
		# Secondary targets: small dots. Primary: gold chevron + distance.
		for s in ui.goals.secondary:
			_mark(s, false)
		if ui.goals.primary != null:
			_mark(ui.goals.primary, true)

	func _mark(g, main: bool) -> void:
		var p = ui.resolve(g.target)
		if p == null or ui.drone == null:
			return
		var w = size.x
		var to = p - ui.drone.global_position
		if Vector2(to.x, to.z).length() < 0.5:
			return
		var rel = wrapf(atan2(to.x, -to.z) - ui.camera_heading(), -PI, PI)
		var clamped = clampf(rel, -FOV, FOV)
		var x = w * 0.5 + clamped / FOV * (w * 0.5 - 14.0)
		var font = ThemeDB.fallback_font
		var col = (Color(1.0, 0.82, 0.3) if not g.urgent else Color(1.0, 0.4, 0.3)) if main else Color(0.85, 0.9, 0.95, 0.75)
		if abs(rel) > FOV:
			if not main:
				return
			# Off the tape: an arrow at the end pointing the way to turn.
			var s = sign(rel)
			var tip = Vector2(x + s * 10.0, 14)
			var tri = PackedVector2Array([tip, tip + Vector2(-s * 12, -8), tip + Vector2(-s * 12, 8)])
			draw_colored_polygon(tri, col)
			var tx = x - 130.0 - s * 40.0
			draw_string_outline(font, Vector2(tx, 20), ui.fmt_dist(to.length()), HORIZONTAL_ALIGNMENT_CENTER, 260, 16, 5, Color(0, 0, 0, 0.9))
			draw_string(font, Vector2(tx, 20), ui.fmt_dist(to.length()), HORIZONTAL_ALIGNMENT_CENTER, 260, 16, col)
			return
		if main:
			var tri = PackedVector2Array([Vector2(x, 15), Vector2(x - 9, 2), Vector2(x + 9, 2)])
			draw_colored_polygon(tri, col)
			draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.8), 1.5)
			# Distance just above the tape, clear of the heading letters.
			draw_string_outline(font, Vector2(x - 130, -5), ui.fmt_dist(to.length()), HORIZONTAL_ALIGNMENT_CENTER, 260, 17, 5, Color(0, 0, 0, 0.9))
			draw_string(font, Vector2(x - 130, -5), ui.fmt_dist(to.length()), HORIZONTAL_ALIGNMENT_CENTER, 260, 17, col)
		else:
			draw_circle(Vector2(x, 8), 4.0, col)


class Overlay extends Control:
	var ui
	func _draw() -> void:
		if ui.goals == null:
			return
		var cam = get_viewport().get_camera_3d()
		if cam == null:
			return
		for s in ui.goals.secondary:
			_mark(cam, s, false)
		if ui.goals.primary != null:
			_mark(cam, ui.goals.primary, true)

	func _mark(cam: Camera3D, g, main: bool) -> void:
		var p = ui.resolve(g.target)
		if p == null or cam.is_position_behind(p):
			return
		var d = cam.global_position.distance_to(p)
		if d < 4.0:
			return
		var sp = cam.unproject_position(p)
		var vs = get_viewport().get_visible_rect().size
		if vs.x > 0.0 and size.x > 0.0:
			sp *= size / vs
		if sp.x < 20 or sp.y < 20 or sp.x > size.x - 20 or sp.y > size.y - 20:
			return
		# Not under the objective card or the stock chase-cam corner.
		if ui.card.visible and ui.card.get_global_rect().grow(24).has_point(sp):
			return
		if sp.x > size.x - 420 and sp.y > size.y - 540:
			return
		var font = ThemeDB.fallback_font
		if not main:
			if d < 400.0:
				draw_circle(sp, 4.5, Color(0, 0, 0, 0.6))
				draw_circle(sp, 3.0, Color(0.85, 0.9, 0.95, 0.75))
			return
		var col = Color(1.0, 0.82, 0.3) if not g.urgent else Color(1.0, 0.4, 0.3)
		var r = 11.0
		var pts = PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r, 0), sp + Vector2(0, r), sp + Vector2(-r, 0), sp + Vector2(0, -r)])
		draw_polyline(pts, Color(0, 0, 0, 0.75), 5.0)
		draw_polyline(pts, col, 2.5)
		var text = ui.fmt_dist(d)
		draw_string_outline(font, sp + Vector2(-100, -18), text, HORIZONTAL_ALIGNMENT_CENTER, 200, 18, 5, Color(0, 0, 0, 0.9))
		draw_string(font, sp + Vector2(-100, -18), text, HORIZONTAL_ALIGNMENT_CENTER, 200, 18, col)


# --- Setup -------------------------------------------------------------------------

func _ready() -> void:
	layer = 6
	add_to_group("ui_hud")
	world = _find_world()
	var router = AudioRouter.new()
	router.name = "audio_router"
	add_child(router)
	goals = Goals.new()
	goals.name = "goals"
	add_child(goals)
	journal = Journal.new()
	journal.name = "journal"
	journal.ui = self
	add_child(journal)
	_build()
	visible = false


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _label(size: int, color: Color, outline := 6) -> Label:
	var l = Label.new()
	var ls = LabelSettings.new()
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline
	ls.outline_color = Color(0, 0, 0, 0.85)
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel(alpha := PANEL_BG.a) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(PANEL_BG.r, PANEL_BG.g, PANEL_BG.b, alpha)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	return sb


func _bar(color: Color, height: float) -> ProgressBar:
	var b = ProgressBar.new()
	b.show_percentage = false
	b.max_value = 1.0
	b.custom_minimum_size.y = height
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill = StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(4)
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	bg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	return b


func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	overlay = Overlay.new()
	overlay.ui = self
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)

	# --- Objective card, top right.
	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _panel())
	card.anchor_left = 1.0
	card.anchor_right = 1.0
	card.offset_left = -CARD_W - 16
	card.offset_right = -16
	card.offset_top = 14
	card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(card)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)

	sig_row = HBoxContainer.new()
	sig_row.add_theme_constant_override("separation", 8)
	sig_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sig_row)
	var bar_box = HBoxContainer.new()
	bar_box.add_theme_constant_override("separation", 2)
	bar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sig_row.add_child(bar_box)
	for i in 5:
		var holder = Control.new()
		holder.custom_minimum_size = Vector2(5, 18)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_box.add_child(holder)
		var b = ColorRect.new()
		var bh = 4 + i * 3.5
		b.position = Vector2(0, 18 - bh)
		b.size = Vector2(5, bh)
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(b)
		sig_bars.append(b)
	sig_label = _label(15, FAINT, 4)
	sig_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sig_row.add_child(sig_label)
	# Right side of the strip: props, wind, weather.
	prop_glyph = PropGlyph.new()
	prop_glyph.custom_minimum_size = Vector2(40, 40)
	prop_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prop_glyph.visible = false
	sig_row.add_child(prop_glyph)
	wind_arrow = Arrow.new()
	wind_arrow.custom_minimum_size = Vector2(26, 34)
	wind_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wind_arrow.visible = false
	sig_row.add_child(wind_arrow)
	wind_label = _label(15, DIM, 4)
	wind_label.visible = false
	sig_row.add_child(wind_label)
	weather_icon = WeatherIcon.new()
	weather_icon.custom_minimum_size = Vector2(30, 34)
	weather_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weather_icon.visible = false
	sig_row.add_child(weather_icon)
	sig_row.visible = false
	damage_label = _label(16, AMBER, 4)
	damage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	damage_label.custom_minimum_size.x = CARD_W - 32
	damage_label.visible = false
	v.add_child(damage_label)

	head_label = _label(16, GOLD, 4)
	v.add_child(head_label)
	title_label = _label(28, WHITE, 7)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.custom_minimum_size.x = CARD_W - 32
	v.add_child(title_label)
	detail_label = _label(19, DIM, 5)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.custom_minimum_size.x = CARD_W - 32
	v.add_child(detail_label)
	card_bar = _bar(GREEN, 8)
	v.add_child(card_bar)
	dist_row = HBoxContainer.new()
	dist_row.add_theme_constant_override("separation", 8)
	dist_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(dist_row)
	dist_arrow = Arrow.new()
	dist_arrow.custom_minimum_size = Vector2(26, 26)
	dist_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dist_row.add_child(dist_arrow)
	dist_label = _label(22, GOLD, 5)
	dist_row.add_child(dist_label)
	sec_sep = HSeparator.new()
	sec_sep.modulate = Color(1, 1, 1, 0.25)
	v.add_child(sec_sep)
	for i in 2:
		var l = _label(16, FAINT, 4)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = CARD_W - 32
		v.add_child(l)
		sec_labels.append(l)
	hint_label = _label(13, Color(0.55, 0.6, 0.65), 3)
	hint_label.text = "[J] Journal"
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(hint_label)

	# --- Top centre stack: boss bar, activity timer, messages.
	top_stack = VBoxContainer.new()
	top_stack.anchor_left = 0.5
	top_stack.anchor_right = 0.5
	top_stack.offset_left = -560
	top_stack.offset_right = 560
	top_stack.offset_top = 14
	top_stack.add_theme_constant_override("separation", 10)
	top_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_stack)

	boss_box = VBoxContainer.new()
	boss_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	boss_box.add_theme_constant_override("separation", 2)
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_stack.add_child(boss_box)
	boss_label = _label(18, Color(1.0, 0.7, 0.65), 5)
	boss_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_box.add_child(boss_label)
	boss_bar = _bar(Color(0.95, 0.3, 0.25), 16)
	boss_bar.custom_minimum_size.x = 640
	boss_box.add_child(boss_bar)
	boss_box.visible = false

	timer_box = VBoxContainer.new()
	timer_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	timer_box.add_theme_constant_override("separation", -6)
	timer_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_stack.add_child(timer_box)
	timer_label = _label(52, WHITE, 9)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_box.add_child(timer_label)
	timer_sub = _label(20, DIM, 5)
	timer_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_box.add_child(timer_sub)
	timer_box.visible = false

	toast_panel = PanelContainer.new()
	toast_panel.add_theme_stylebox_override("panel", _panel(0.5))
	toast_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_stack.add_child(toast_panel)
	var tv = VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.add_child(tv)
	toast_title = _label(28, WHITE, 7)
	toast_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(toast_title)
	toast_sub = _label(20, DIM, 5)
	toast_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(toast_sub)
	toast_panel.visible = false

	# --- Bottom centre: warnings + prompt, above the compass.
	bottom_stack = VBoxContainer.new()
	bottom_stack.anchor_left = 0.5
	bottom_stack.anchor_right = 0.5
	bottom_stack.anchor_top = 1.0
	bottom_stack.anchor_bottom = 1.0
	bottom_stack.offset_left = -560
	bottom_stack.offset_right = 560
	bottom_stack.offset_top = -260
	bottom_stack.offset_bottom = -100
	bottom_stack.alignment = BoxContainer.ALIGNMENT_END
	bottom_stack.add_theme_constant_override("separation", 6)
	bottom_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom_stack)
	carry_label = _label(20, Color(0.75, 0.95, 1.0), 5)
	carry_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_stack.add_child(carry_label)
	warn_label = _label(22, AMBER, 6)
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_stack.add_child(warn_label)
	prompt_panel = PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", _panel(0.5))
	prompt_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_stack.add_child(prompt_panel)
	var pv = VBoxContainer.new()
	pv.add_theme_constant_override("separation", 4)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_panel.add_child(pv)
	prompt_label = _label(24, Color(0.9, 1.0, 0.92), 6)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # a long dialogue line wraps (it ran off the right edge)
	pv.add_child(prompt_label)
	prompt_bar = _bar(GREEN, 8)
	pv.add_child(prompt_bar)
	prompt_panel.visible = false

	# --- Compass, bottom centre.
	compass = Compass.new()
	compass.ui = self
	compass.anchor_left = 0.5
	compass.anchor_right = 0.5
	compass.anchor_top = 1.0
	compass.anchor_bottom = 1.0
	compass.offset_left = -320
	compass.offset_right = 320
	compass.offset_top = -66
	compass.offset_bottom = -18
	compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(compass)

	chime = AudioStreamPlayer.new()
	chime.stream = _chime_stream()
	# Generated chime measures -21 dBFS over its loudest 400 ms; -3 dB puts it
	# at the UI target of ~-24.
	chime.volume_db = -3.0
	chime.bus = &"UI"
	add_child(chime)


func _chime_stream() -> AudioStreamWAV:
	var bytes = PackedByteArray()
	var notes = [660.0, 880.0, 1320.0]
	var n = int(0.16 * MIX_RATE)
	bytes.resize(notes.size() * n * 2)
	var k = 0
	for f in notes:
		for i in n:
			var t = float(i) / MIX_RATE
			var env = min(1.0, t * 200.0) * exp(-t * 6.0 / 0.16)
			bytes.encode_s16(k * 2, int(sin(TAU * f * t) * env * 0.45 * 32000.0))
			k += 1
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.data = bytes
	return w


# --- API -----------------------------------------------------------------------------

## Flight training (features/training) is the only voice while it runs: it
## sets this around its own calls, everyone else's messages are dropped.
var training_voice := false


func toast(text: String, seconds := 0.0) -> void:
	text = text.strip_edges()
	if text == "":
		return
	if not training_voice and goals != null and goals.training() != null:
		return
	# Same message already up or waiting: just keep it up longer.
	if current != null and current.title == text:
		current_left = max(current_left, 2.0)
		return
	for q in queue:
		if q.title == text:
			return
	if seconds <= 0.0:
		seconds = clampf(2.2 + text.length() * 0.045, 2.8, 7.0)
	queue.append({"kind": "toast", "title": text, "sub": "", "secs": seconds})
	# Never let a backlog build: drop the oldest plain messages.
	while queue.size() > 5:
		var dropped = false
		for i in queue.size():
			if queue[i].kind == "toast":
				queue.remove_at(i)
				dropped = true
				break
		if not dropped:
			queue.pop_front()


func banner(title: String, sub := "") -> void:
	if not training_voice and goals != null and goals.training() != null:
		return
	for q in queue:
		if q.title == title and q.sub == sub:
			return
	queue.append({"kind": "banner", "title": title, "sub": sub, "secs": 4.2})


func set_activity(source: String, d: Dictionary) -> void:
	var a = activities.get(source, {})
	var c = goals._cand(Goals.TIER_ACTIVITY, "act_" + source, str(d.get("head", "")), str(d.get("title", "")), str(d.get("detail", "")), d.get("target", a.get("target")), str(d.get("label", a.get("label", ""))))
	c.timer = str(d.get("timer", ""))
	c.timer_sub = str(d.get("timer_sub", ""))
	c.urgent = bool(d.get("urgent", false))
	activities[source] = c


func set_activity_target(source: String, target, label := "") -> void:
	if activities.has(source):
		activities[source].target = target
		if label != "":
			activities[source].label = label


func clear_activity(source: String) -> void:
	activities.erase(source)


func has_activity(source: String) -> bool:
	return activities.has(source)


func set_suggestion(source: String, d: Dictionary) -> void:
	var c = goals._cand(Goals.TIER_SUGGEST, "sug_" + source, str(d.get("head", "SUGGESTED")), str(d.get("title", "")), str(d.get("detail", "")), d.get("target"), str(d.get("label", "")))
	suggestions[source] = c


func clear_suggestion(source: String) -> void:
	suggestions.erase(source)


func set_prompt(source: String, text: String, progress := -1.0) -> void:
	if text == "":
		prompts.erase(source)
		return
	if not prompts.has(source) or prompts[source][0] != text:
		_prompt_serial += 1
		prompts[source] = [text, progress, _prompt_serial]
	else:
		prompts[source][1] = progress


## Shows "Carrying: <item>" while `source` carries something; "" clears it.
## (features/missions delivery packages, features/quests deliver items.)
func set_carrying(source: String, item: String) -> void:
	if item == "":
		carrying.erase(source)
	else:
		carrying[source] = item


func carrying_text() -> String:
	var items = []
	for k in carrying:
		items.append(carrying[k])
	return "" if items.is_empty() else "Carrying: " + ", ".join(items)


func set_warning(key: String, text: String) -> void:
	if text == "":
		warnings.erase(key)
	else:
		warnings[key] = text


var wanted_widget: Control = null

## Wanted stars (features/wanted/stars_widget.gd) above the boss bar and the
## message queue; 0 stars hides them.
func set_wanted(stars: int, blink: bool, caption := "") -> void:
	if wanted_widget == null:
		if stars <= 0 or top_stack == null:
			return
		wanted_widget = preload("res://features/wanted/stars_widget.gd").new()
		top_stack.add_child(wanted_widget)
		top_stack.move_child(wanted_widget, 0)
	wanted_widget.set_state(stars, blink, caption)


func set_campaign_objective(head: String, title: String, detail: String) -> void:
	campaign_obj = {"head": head, "title": title, "detail": detail}


func set_signal(value: float, link: String, lost: float, failsafe: int) -> void:
	signal_state = [value, link, lost, failsafe]


func set_discovery(node) -> void:
	discovery_node = node


func set_exploration_progress(text: String) -> void:
	exploration_progress = text


# --- Helpers used by the drawing classes -----------------------------------------------

## Goal targets are a Vector3, a Node3D, or null.
func resolve(t):
	if t is Vector3:
		return t
	if t is Node3D and is_instance_valid(t):
		return t.global_position
	return null


## Heading of the view in radians, 0 = north (-Z), clockwise.
func camera_heading() -> float:
	var cam = get_viewport().get_camera_3d()
	var basis = cam.global_transform.basis if cam else (drone.global_transform.basis if drone else Basis())
	var fwd = -basis.z
	if Vector2(fwd.x, fwd.z).length() < 0.05:
		fwd = basis.y if fwd.y < 0.0 else -basis.y # looking straight down/up: use the top of the screen
	return atan2(fwd.x, -fwd.z)


func fmt_dist(d: float) -> String:
	if d >= 1000.0:
		return "%.1f km" % (d / 1000.0)
	return "%d m" % int(d)


# --- Per frame ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	if drone == null or not is_instance_valid(drone):
		if world == null:
			world = _find_world()
		var d = world.get("drone") if world else null
		if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary) or d.get("tutorial_mode"):
			return
		drone = d
		goals.setup(self)
		visible = true
	var paused = drone.has_method("is_paused") and drone.is_paused()
	if visible == paused:
		visible = not paused
	if paused:
		return
	var gui = world.get("gui")
	var dialog = gui != null and gui.get("message_box") != null and gui.message_box.visible

	_goal_timer -= delta
	if _goal_timer <= 0.0:
		_goal_timer = 0.12
		goals.update()
		_poll_status()
		_update_card()
		_update_top()
	var hn = goals._hoops_node()
	if hn:
		goals._capture_hoop_toast(hn)
	_update_distance()
	if wind_arrow.visible:
		var wb = _wind_bearing()
		wind_arrow.visible = wb != null
		if wb != null:
			# Up = blowing the way you're looking (a tailwind).
			wind_arrow.angle = wrapf(wb - camera_heading(), -PI, PI)
			wind_arrow.queue_redraw()
	_update_queue(delta)
	_update_bottom(dialog)
	compass.visible = not dialog and _has_any_target()
	if compass.visible:
		compass.queue_redraw()
	overlay.queue_redraw()


# --- Damage / weather adapters ------------------------------------------------------

func _group_status(group: String) -> Dictionary:
	var n = get_tree().get_first_node_in_group(group)
	if n == null or not n.has_method("get_status"):
		return {}
	var s = n.get_status()
	return s if s is Dictionary else {}


static func _health(v) -> float:
	if v == null:
		return 1.0
	var f = float(v)
	return f / 100.0 if f > 1.0 else f


func _poll_status() -> void:
	damage_status = _group_status("drone_damage")
	weather_status = _group_status("weather")
	# Props.
	prop_glyph.visible = not damage_status.is_empty()
	var worst = 1.0
	if prop_glyph.visible:
		var props = damage_status.get("props", damage_status.get("health", {}))
		var h = [1.0, 1.0, 1.0, 1.0]
		if props is Dictionary:
			var keys = ["FL", "FR", "RL", "RR"]
			for i in 4:
				h[i] = _health(props.get(keys[i], props.get(keys[i].to_lower())))
		elif props is Array:
			for i in mini(4, props.size()):
				h[i] = _health(props[i])
		prop_glyph.health = h
		prop_glyph.queue_redraw()
		worst = h.min()
	var summary = str(damage_status.get("summary", ""))
	if worst < 0.7 and summary != "":
		if damage_status.get("repair_cost") != null and int(damage_status.repair_cost) > 0 and not ("crystal" in summary):
			summary += "  (repair: %d crystals)" % int(damage_status.repair_cost)
		_set_text(damage_label, summary)
	else:
		damage_label.visible = false
	# Weather.
	var cond = str(weather_status.get("condition", ""))
	var speed = float(weather_status.get("wind_speed", 0.0))
	var gust = float(weather_status.get("gust", 0.0))
	var show_w = not weather_status.is_empty() and (speed >= 0.5 or (cond != "" and cond != "calm"))
	weather_icon.visible = not weather_status.is_empty()
	weather_icon.condition = cond
	weather_icon.queue_redraw()
	wind_arrow.visible = show_w and speed >= 0.5
	wind_label.visible = show_w and speed >= 0.5
	if wind_label.visible:
		var t = "%.0f m/s" % speed if speed >= 9.5 else "%.1f m/s" % speed
		if gust > speed + 1.0:
			t += "  g%.0f" % gust
		wind_label.text = t
		var col = DIM if speed < 4.0 else (AMBER if speed < 8.0 else RED)
		wind_label.label_settings.font_color = col
		wind_arrow.color = col
	var warn = weather_status.get("shield_warning", "")
	if warn is bool:
		warn = "Weather is draining your shield" if warn else ""
	if str(warn) == "" and weather_status.get("shield_drain") == true:
		warn = "Weather is draining your shield"
	set_warning("weather", str(warn))


## Bearing (radians, 0 = north/-Z, clockwise) the wind blows toward, or null.
func _wind_bearing():
	var wd = weather_status.get("wind_dir", weather_status.get("wind_direction"))
	if wd is Vector3:
		if Vector2(wd.x, wd.z).length() < 0.001:
			return null
		return atan2(wd.x, -wd.z)
	if wd is Vector2:
		return atan2(wd.x, -wd.y)
	if wd is float or wd is int:
		return float(wd)
	return null


func _has_any_target() -> bool:
	if goals.primary != null and resolve(goals.primary.target) != null:
		return true
	for s in goals.secondary:
		if resolve(s.target) != null:
			return true
	return false


func _set_text(l: Label, t: String) -> void:
	if l.text != t:
		l.text = t
	l.visible = t != ""


func _update_card() -> void:
	var g = goals.primary
	card.visible = g != null or signal_state != null or not damage_status.is_empty() or not weather_status.is_empty()
	sig_row.visible = signal_state != null or prop_glyph.visible or weather_icon.visible
	sig_bars[0].get_parent().get_parent().visible = signal_state != null
	sig_label.visible = signal_state != null
	# Signal: compact row, louder colours only when it matters.
	if signal_state != null:
		var val = float(signal_state[0])
		var lit = int(ceil(val * 5.0 - 0.15))
		var col = GREEN if val > 0.6 else (AMBER if val > 0.3 else RED)
		for i in sig_bars.size():
			sig_bars[i].color = col if i < lit else Color(1, 1, 1, 0.15)
		var txt = "Video %d%%" % int(round(val * 100.0))
		if val < 0.6:
			txt += "   " + str(signal_state[1])
		sig_label.text = txt
		sig_label.label_settings.font_color = FAINT if val > 0.6 else col
	if g == null:
		for l in [head_label, title_label, detail_label]:
			l.visible = false
		card_bar.visible = false
		dist_row.visible = false
		sec_sep.visible = false
		for l in sec_labels:
			l.visible = false
		return
	_set_text(head_label, g.head)
	_set_text(title_label, g.title)
	_set_text(detail_label, preload("res://features/frontend/prompts.gd").fmt(g.detail))   # [interact] -> the key / button in use
	head_label.label_settings.font_color = RED if g.tier >= Goals.TIER_BOSS else GOLD
	card_bar.visible = g.progress >= 0.0
	if g.progress >= 0.0:
		card_bar.value = g.progress
	var n = 0
	for i in sec_labels.size():
		var l = sec_labels[i]
		if i < goals.secondary.size():
			var s = goals.secondary[i]
			var t = "·  " + s.label
			var p = resolve(s.target)
			if p != null:
				t += "   " + fmt_dist(drone.global_position.distance_to(p))
			if s.tier == Goals.TIER_MAIN:
				t = "·  Main: " + s.title + (("   " + fmt_dist(drone.global_position.distance_to(p))) if p != null else "")
			elif s.get("pinned", false):
				t = "·  Tracked: " + s.title + (("   " + fmt_dist(drone.global_position.distance_to(p))) if p != null else "")
			_set_text(l, t)
			n += 1
		else:
			l.visible = false
	sec_sep.visible = n > 0
	hint_label.visible = not g.calm


func _update_distance() -> void:
	var g = goals.primary
	var p = resolve(g.target) if g != null else null
	if p == null:
		dist_row.visible = false
		return
	dist_row.visible = true
	var to = p - drone.global_position
	var flat = Vector2(to.x, to.z).length()
	var txt = fmt_dist(to.length())
	if to.y > 8.0 and to.y > flat * 0.3:
		txt += "    ▲ %d m up" % int(to.y)
	elif to.y < -8.0 and -to.y > flat * 0.3:
		txt += "    ▼ %d m down" % int(-to.y)
	if dist_label.text != txt:
		dist_label.text = txt
	var rel = wrapf(atan2(to.x, -to.z) - camera_heading(), -PI, PI)
	dist_arrow.angle = rel
	dist_arrow.color = RED if g.urgent else GOLD
	dist_arrow.queue_redraw()


func _update_top() -> void:
	# Boss bar.
	var bl = world.get("boss_life")
	var bm = world.get("boss_max_life")
	if bm != null and bl != null and float(bm) > 0.0:
		boss_box.visible = true
		boss_bar.value = clampf(float(bl) / float(bm), 0.0, 1.0)
		var u = goals.boss_node()
		var ph = int(u.get("phase")) if u else 1
		boss_label.text = "MOTHERSHIP  -  PHASE %d/3" % ph
	else:
		boss_box.visible = false
	# Activity timer (race clock, hoop countdown) or boss attack call-out.
	var g = goals.primary
	if g != null and (g.timer != "" or (g.tier >= Goals.TIER_BOSS and g.timer_sub != "")):
		timer_box.visible = true
		_set_text(timer_label, g.timer)
		_set_text(timer_sub, g.timer_sub)
		timer_label.label_settings.font_color = RED if g.urgent else WHITE
		timer_sub.label_settings.font_color = AMBER if g.tier >= Goals.TIER_BOSS else DIM
	else:
		timer_box.visible = false


func _update_queue(delta: float) -> void:
	if current != null:
		current_left -= delta
		# A backlog shortens what's up now.
		if queue.size() >= 2 and current_left > 1.6 and not current.get("voiced", false):
			current_left = 1.6
		if current_left <= 0.0:
			current = null
			if _toast_tween:
				_toast_tween.kill()
			_toast_tween = create_tween()
			_toast_tween.tween_property(toast_panel, "modulate:a", 0.0, 0.2)
			_toast_tween.tween_callback(_hide_toast_if_idle)
		return
	if queue.is_empty():
		return
	current = queue.pop_front()
	current_left = current.secs
	# Spoken (features/voice): a message that is, or holds, a recorded line is
	# read out and stays up until the voice is done. With subtitles off, a
	# message that is nothing but that line is only heard.
	var voice = get_node_or_null("/root/Voice")
	if voice != null:
		var said: Dictionary = voice.say_message(current.title, current.sub)
		if not said.is_empty():
			current["voiced"] = true
			current_left = maxf(current_left, float(said.length))
			if bool(said.pure) and not voice.subtitles():
				return
	var big = current.kind == "banner"
	toast_title.label_settings.font_size = 44 if big else 26
	toast_title.label_settings.font_color = GOLD if big else WHITE
	toast_title.label_settings.outline_size = 10 if big else 7
	toast_title.text = current.title
	_set_text(toast_sub, current.sub)
	toast_title.custom_minimum_size.x = 0
	# Wrap long messages at ~900 px.
	var font = ThemeDB.fallback_font
	var w = font.get_string_size(current.title, HORIZONTAL_ALIGNMENT_LEFT, -1, toast_title.label_settings.font_size).x
	toast_title.custom_minimum_size.x = min(w + 4, 900.0)
	toast_sub.custom_minimum_size.x = min(font.get_string_size(current.sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 4, 900.0)
	toast_panel.size = Vector2.ZERO
	toast_panel.visible = true
	if _toast_tween:
		_toast_tween.kill()
	toast_panel.modulate.a = 0.0
	_toast_tween = create_tween()
	_toast_tween.tween_property(toast_panel, "modulate:a", 1.0, 0.18)
	if big:
		chime.play()


func _hide_toast_if_idle() -> void:
	if current == null:
		toast_panel.visible = false


func _update_bottom(dialog: bool) -> void:
	var wt = ""
	for k in warnings:
		wt = warnings[k] if wt == "" else wt + "    " + warnings[k]
	_set_text(warn_label, "" if dialog else wt)
	_set_text(carry_label, "" if dialog else carrying_text())
	if wt != "":
		warn_label.modulate.a = 1.0 if fmod(_t, 1.2) < 0.9 else 0.55
	var best = null
	for k in prompts:
		if best == null or prompts[k][2] > best[2]:
			best = prompts[k]
	if best == null or dialog:
		prompt_panel.visible = false
		return
	prompt_panel.visible = true
	var prompt_text = preload("res://features/frontend/prompts.gd").fmt(best[0])   # [interact] -> the key / button in use
	if prompt_label.text != prompt_text:
		prompt_label.text = prompt_text
		var text_w = prompt_label.get_theme_font("font").get_string_size(prompt_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 16.0
		prompt_label.custom_minimum_size.x = minf(text_w, 1060.0)
		prompt_panel.size = Vector2.ZERO
	prompt_bar.visible = best[1] >= 0.0
	if best[1] >= 0.0:
		prompt_bar.value = best[1]
