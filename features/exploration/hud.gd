extends CanvasLayer
## Exploration HUD: a compass strip pointing at the nearest undiscovered
## landmark (bottom centre), an on-screen marker over it, and a fading
## "Discovered: ..." banner. Built in code; 1920x1080 canvas like gui.tscn.
##
## When the unified HUD (features/ui/ui.tscn, group "ui_hud") is in the tree,
## the compass and marker are not drawn (the unified compass already knows the
## nearest landmark through exploration.compass_target) and banners go to its
## message queue.

var _target = null
var _compass: Control
var _arrow: Control
var _name_label: Label
var _dist_label: Label
var _progress_label: Label
var _marker: Control
var _banner: Control
var _banner_title: Label
var _banner_sub: Label
var _banner_tween: Tween


class Arrow extends Control:
	var angle := 0.0
	var color := Color(1.0, 0.85, 0.3)
	func _draw() -> void:
		var c = size * 0.5
		var pts = PackedVector2Array([Vector2(0, -22), Vector2(14, 14), Vector2(0, 6), Vector2(-14, 14)])
		var xf = Transform2D(angle, c)
		var out = PackedVector2Array()
		for p in pts:
			out.append(xf * p)
		draw_colored_polygon(out, color)
		out.append(out[0])
		draw_polyline(out, Color(0, 0, 0, 0.8), 2.0)


class Diamond extends Control:
	var color := Color(1.0, 0.85, 0.3, 0.9)
	func _draw() -> void:
		var c = size * 0.5
		var pts = PackedVector2Array([c + Vector2(0, -10), c + Vector2(10, 0), c + Vector2(0, 10), c + Vector2(-10, 0), c + Vector2(0, -10)])
		draw_polyline(pts, Color(0, 0, 0, 0.7), 5.0)
		draw_polyline(pts, color, 2.5)


func _ready() -> void:
	layer = 5
	_compass = Panel.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.45)
	sb.set_corner_radius_all(10)
	_compass.add_theme_stylebox_override("panel", sb)
	_compass.position = Vector2(960 - 210, 990)
	_compass.size = Vector2(420, 70)
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_compass)

	_arrow = Arrow.new()
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.position = Vector2(8, 5)
	_arrow.size = Vector2(60, 60)
	_compass.add_child(_arrow)

	_name_label = _make_label(24, Color(1, 0.9, 0.6))
	_name_label.position = Vector2(76, 6)
	_name_label.size = Vector2(336, 30)
	_compass.add_child(_name_label)

	_dist_label = _make_label(18, Color(0.9, 0.9, 0.9))
	_dist_label.position = Vector2(76, 36)
	_dist_label.size = Vector2(336, 26)
	_compass.add_child(_dist_label)

	_progress_label = _make_label(16, Color(0.85, 0.85, 0.85))
	_progress_label.position = Vector2(960 - 210, 962)
	_progress_label.size = Vector2(420, 24)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_progress_label)

	_marker = Diamond.new()
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.size = Vector2(24, 24)
	_marker.visible = false
	add_child(_marker)

	_banner = Control.new()
	_banner.position = Vector2(0, 800)
	_banner.size = Vector2(1920, 140)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.modulate.a = 0.0
	add_child(_banner)
	_banner_title = _make_label(46, Color(1.0, 0.88, 0.45))
	_banner_title.size = Vector2(1920, 60)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_child(_banner_title)
	_banner_sub = _make_label(24, Color(1, 1, 1))
	_banner_sub.position = Vector2(260, 62)
	_banner_sub.size = Vector2(1400, 70)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner.add_child(_banner_sub)

	_compass.visible = false
	get_viewport().size_changed.connect(_fit_screen)
	_fit_screen()


## Laid out for 1920x1080: kept bottom centre on any other screen shape.
func _fit_screen() -> void:
	var vs = get_viewport().get_visible_rect().size
	var off = Vector2((vs.x - 1920.0) * 0.5, vs.y - 1080.0)
	_compass.position = Vector2(960 - 210, 990) + off
	_progress_label.position = Vector2(960 - 210, 962) + off
	_banner.position = Vector2(0, 800) + off


func _make_label(font_size: int, color: Color) -> Label:
	var l = Label.new()
	var ls = LabelSettings.new()
	ls.font_size = font_size
	ls.font_color = color
	ls.outline_size = 6
	ls.outline_color = Color(0, 0, 0, 0.9)
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _ui():
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("ui_hud")


func set_target(t) -> void:
	var ui = _ui()
	if ui:
		ui.set_discovery(t)
		_target = null
		_compass.visible = false
		_marker.visible = false
		_progress_label.visible = false
		return
	_target = t
	_compass.visible = t != null
	if t == null:
		_marker.visible = false
	else:
		_name_label.text = t.display_name + "?"


func set_progress(found: int, total: int, parts: int, parts_total: int) -> void:
	var ui = _ui()
	if ui:
		ui.set_exploration_progress("Landmarks %d/%d   ·   Drone parts %d/%d" % [found, total, parts, parts_total])
	if found >= total:
		_progress_label.text = "All landmarks discovered   ·   Drone parts %d/%d" % [parts, parts_total]
	else:
		_progress_label.text = "Landmarks %d/%d   ·   Drone parts %d/%d" % [found, total, parts, parts_total]


func show_banner(title: String, sub := "") -> void:
	var ui = _ui()
	if ui:
		ui.banner(title, sub)
		return
	_banner_title.text = title
	_banner_sub.text = sub
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.35)
	_banner_tween.tween_interval(4.5)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 1.2)


# One camera projection per frame for a single target: cheap.
func _process(_delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var tp: Vector3 = _target.get_marker_position()
	var cp = cam.global_position
	var to = tp - cp
	var flat = Vector3(to.x, 0, to.z)
	var dist = to.length()
	# Bearing relative to where the camera looks, flattened to the horizon.
	var fwd = -cam.global_transform.basis.z
	fwd.y = 0
	if fwd.length() < 0.01:
		fwd = cam.global_transform.basis.y
		fwd.y = 0
	var ang = 0.0
	if flat.length() > 0.01 and fwd.length() > 0.01:
		fwd = fwd.normalized()
		var right = fwd.cross(Vector3.UP)
		var f = flat.normalized()
		ang = atan2(f.dot(right), f.dot(fwd))
	_arrow.angle = ang
	_arrow.queue_redraw()
	var dy = to.y
	var vert = ""
	if dy > 25:
		vert = "   ▲ %d m up" % int(dy)
	elif dy < -25:
		vert = "   ▼ %d m down" % int(-dy)
	_dist_label.text = ("%d m" % int(dist) if dist < 1000 else "%.1f km" % (dist / 1000.0)) + vert

	if not cam.is_position_behind(tp):
		var sp = cam.unproject_position(tp)
		# unproject_position() works in the viewport's visible rect, which is
		# the same 1920x1080 canvas space this layer uses (stretch mode
		# canvas_items in project.godot).
		var vs = get_viewport().get_visible_rect().size
		_marker.visible = sp.x > 0 and sp.x < vs.x and sp.y > 0 and sp.y < vs.y
		_marker.position = sp - _marker.size * 0.5
	else:
		_marker.visible = false
