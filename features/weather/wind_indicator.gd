extends Control
## Self-contained wind / weather indicator. Embed anywhere:
##   var wi = preload("res://features/weather/wind_indicator.gd").new()
##   wi.custom_minimum_size = Vector2(176, 96)
##   some_container.add_child(wi)
## It finds the weather node (group "weather") itself, or set `weather`.
## Draws a dial with an arrow the way the wind blows relative to the view
## (up = straight ahead), the speed in m/s and where it comes from, and a
## rain/snow line (red while the shield is draining).

var weather: Node = null
## Hide when calm and dry (wind under this, no precipitation).
var hide_below := 0.7
## false hides it (weather.gd turns it off while the unified HUD draws wind).
var enabled := true

const BG := Color(0.02, 0.04, 0.07, 0.55)
const WHITE := Color(1, 1, 1)
const DIM := Color(0.8, 0.84, 0.88)
const GOLD := Color(1.0, 0.82, 0.3)
const AMBER := Color(1.0, 0.75, 0.25)
const RED := Color(1.0, 0.35, 0.28)
const RAIN := Color(0.55, 0.75, 1.0)

var _s := {}
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(176, 96)


func _process(delta: float) -> void:
	_t += delta
	if weather == null or not is_instance_valid(weather):
		weather = get_tree().get_first_node_in_group("weather")
	if weather == null:
		visible = false
		return
	_s = weather.get_status()
	visible = enabled and (float(_s.get("wind_speed", 0.0)) >= hide_below or str(_s.get("precip", "none")) != "none")
	if visible:
		queue_redraw()


func _draw() -> void:
	if _s.is_empty():
		return
	var font = get_theme_default_font()
	var sz = size if size.x > 1.0 else custom_minimum_size
	draw_style_box(_panel(), Rect2(Vector2.ZERO, sz))
	var c = Vector2(44, sz.y * 0.5)
	var r = minf(34.0, sz.y * 0.5 - 8.0)
	draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.35), 2.0, true)
	# Tick at the top: straight ahead.
	draw_line(c + Vector2(0, -r - 3), c + Vector2(0, -r + 5), GOLD, 2.0)
	var speed = float(_s.wind_speed)
	var col = WHITE if speed < 5.0 else (AMBER if speed < 8.0 else RED)
	if speed >= 0.3:
		var ang = float(_s.wind_rel_angle)
		var len = r * clampf(0.45 + speed / 10.0, 0.45, 0.95)
		var dir = Vector2(sin(ang), -cos(ang))
		var tip = c + dir * len
		var tail = c - dir * len
		var side = Vector2(-dir.y, dir.x)
		draw_line(tail, tip - dir * 8.0, col, 3.0, true)
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 12.0 + side * 7.0, tip - dir * 12.0 - side * 7.0]), col)
		# Gust flicker: a short second line while gusting hard.
		if float(_s.get("gust_factor", 0.0)) > 0.4:
			draw_line(tail + side * 6.0, tail + side * 6.0 + dir * len * 0.6, Color(col, 0.5), 2.0, true)
	var x = 90.0
	draw_string(font, Vector2(x, 30), "%.1f m/s" % speed, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, col)
	draw_string(font, Vector2(x, 52), ("from " + str(_s.wind_from)) if speed >= 0.3 else "calm", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, DIM)
	var precip = str(_s.precip)
	if precip != "none":
		var word = precip.capitalize()
		var pc = RAIN
		if bool(_s.draining):
			word += " -%.1f/s" % float(_s.drain_rate)
			pc = RED if fmod(_t, 0.8) < 0.5 or str(_s.warning) == "" else Color(1, 1, 1)
		elif bool(_s.covered):
			word += " (cover)"
		draw_string(font, Vector2(x, 76), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, pc)


func _panel() -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = BG
	sb.set_corner_radius_all(6)
	return sb
