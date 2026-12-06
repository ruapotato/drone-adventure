extends Control
## Five little sheriff's stars for the HUD (features/ui/ui.gd set_wanted, or
## wanted.gd's own small CanvasLayer when the unified HUD is missing).
## Lit stars are gold; while the deputies have lost sight of you
## ("searching") the lit stars blink, like GTA.

var stars := 0
var max_stars := 5
var blink := false
var caption := ""
var _t := 0.0
var _font: Font


func _init() -> void:
	custom_minimum_size = Vector2(250, 58)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func set_state(s: int, blinking: bool, text := "") -> void:
	if s != stars or blinking != blink or text != caption:
		stars = s
		blink = blinking
		caption = text
		queue_redraw()
	visible = s > 0


func _process(delta: float) -> void:
	if visible and blink:
		_t += delta
		queue_redraw()


func _star(c: Vector2, r: float) -> PackedVector2Array:
	var pts = PackedVector2Array()
	for k in 10:
		var a = -PI * 0.5 + k * PI / 5.0
		var rr = r if k % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	return pts


func _draw() -> void:
	if _font == null:
		_font = get_theme_default_font()
	var w = size.x
	var r = 16.0
	var gap = 42.0
	var x0 = w * 0.5 - gap * (max_stars - 1) * 0.5
	var on = not blink or fmod(_t, 0.6) < 0.38
	draw_rect(Rect2(Vector2(x0 - 30, 2), Vector2(gap * (max_stars - 1) + 60, 40)), Color(0.02, 0.04, 0.07, 0.5))
	for i in max_stars:
		var c = Vector2(x0 + i * gap, 22)
		var pts = _star(c, r)
		var lit = i < stars
		var outline = pts.duplicate()
		outline.append(pts[0])
		if lit and on:
			draw_colored_polygon(_star(c + Vector2(1.5, 2), r), Color(0, 0, 0, 0.45))
			draw_colored_polygon(pts, Color(1.0, 0.82, 0.25))
			draw_polyline(outline, Color(0.45, 0.28, 0.05), 2.0, true)
		else:
			draw_polyline(outline, Color(1, 1, 1, 0.55 if lit else 0.3), 2.0, true)
	if caption != "":
		var fs = 15
		var tw = _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(_font, Vector2(w * 0.5 - tw * 0.5, 56), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, 0.8))
		draw_string(_font, Vector2(w * 0.5 - tw * 0.5, 56), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.9, 0.7))
