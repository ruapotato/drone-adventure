extends Node
## Debug snapshot: press Backspace anywhere in the game (flying or on the
## pause menu) to save what is on screen and where it was seen from, for
## reporting things that look wrong ("the trees over there sparkle at night").
##
## Each press writes two files to user://snapshots/ (on Linux:
## ~/.local/share/godot/app_userdata/Drone Adventure/snapshots/):
##   snap_<date>_<time>.png    the frame as shown, HUD included
##   snap_<date>_<time>.json   drone and camera position and angle, time of
##                             day (sun angle), weather, graphics preset,
##                             window size, story step, paused or not
## apply(world, data) puts a running game back into that state (drone held in
## place at that spot and angle, same sun, same weather): the way to look at
## the same thing again.
##
## One node under the root, added by features/frontend/prompts.gd's ensure().

const DIR := "user://snapshots"
const Graphics = preload("res://graphics.gd")

var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## _input, not _unhandled_key_input: keyboard flying (frontend.gd) and the
## menus mark key events handled, and the press never arrived.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_BACKSPACE:
		take()


static func _v3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


static func _quat(b: Basis) -> Array:
	var q = b.orthonormalized().get_rotation_quaternion()
	return [q.x, q.y, q.z, q.w]


static func _world(tree: SceneTree) -> Node:
	# In the game proper the world hangs under the loading screen's node, not
	# under the root (the first version looked only there and never fired).
	var w = tree.root.get_node_or_null("world")
	if w == null:
		w = tree.root.find_child("world", true, false)
	return w if w != null and is_instance_valid(w.get("drone")) else null


## Everything needed to stand in the same place and see the same thing.
static func describe(w: Node) -> Dictionary:
	var d = w.drone
	var vp: Viewport = w.get_viewport()
	var out = {
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"when": Time.get_datetime_string_from_system(),
		"paused": w.get_tree().paused or (d.has_method("is_paused") and d.is_paused()),
		"window": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"graphics": {"preset": Graphics.level_name(Graphics.current), "msaa": int(vp.msaa_3d),
			"screen_aa": int(vp.screen_space_aa), "scale_mode": int(vp.scaling_3d_mode), "scale": vp.scaling_3d_scale},
		"drone": {"pos": _v3(d.global_position), "quat": _quat(d.global_basis),
			"euler_deg": _v3(d.global_basis.get_euler() * 180.0 / PI), "vel": _v3(d.linear_velocity)},
	}
	var cam = vp.get_camera_3d()
	if cam != null:
		out["camera"] = {"pos": _v3(cam.global_position), "quat": _quat(cam.global_basis), "fov": cam.fov,
			"looking": _v3(-cam.global_basis.z)}
	var sun = w.get("sun")
	if sun != null:
		out["sun"] = {"rot": _v3(sun.rotation), "energy": sun.light_energy}
	if w.get("friendly_time") != null:
		var h = float(w.friendly_time)
		out["clock"] = "%d:%02d %s" % [int(h), int(fmod(h, 1.0) * 60.0), "AM" if w.get("friendly_time_am") else "PM"]
	var wx = w.get_tree().get_first_node_in_group("weather")
	if wx != null:
		var plan = wx.get("plan")
		out["weather"] = {"type": str(plan.get("type", "")) if plan is Dictionary else "",
			"cover": wx.cloud_cover, "precip": wx.precip_world, "snow": wx.is_snow,
			"wind": wx.base_wind_speed, "wind_from": wx.base_wind_from}
	var inv = d.get("inventory")
	if inv is Dictionary:
		var st = inv.get("story")
		out["progress"] = {"story": str(st.get("step_id", "")) if st is Dictionary else "",
			"campaign_step": int(inv.get("campaign_step", 0)), "using": str(inv.get("using", "")),
			"vtx_tier": int(inv.get("vtx_tier", 0)), "antenna_tier": int(inv.get("antenna_tier", 0))}
	var camp = w.get_node_or_null("campaign")
	if camp != null and camp.get("signal_value") != null:
		out["signal"] = snappedf(float(camp.signal_value), 0.01)
	return out


func take() -> void:
	var w = _world(get_tree())
	if w == null or _busy:
		return
	_busy = true
	var data = describe(w)
	await RenderingServer.frame_post_draw
	var img = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(DIR)
	var stamp = Time.get_datetime_string_from_system().replace("-", "").replace(":", "").replace("T", "_")
	var base = "%s/snap_%s" % [DIR, stamp]
	var n = 2
	while FileAccess.file_exists(base + ".json"):
		base = "%s/snap_%s_%d" % [DIR, stamp, n]
		n += 1
	var ok = img != null and img.save_png(base + ".png") == OK
	var f = FileAccess.open(base + ".json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
	var saved = ok and f != null
	print("[snapshot] ", ProjectSettings.globalize_path(base), " saved=", saved)
	_flash("SNAPSHOT SAVED   %s" % base.get_file() if saved else "SNAPSHOT COULD NOT BE SAVED", saved)
	_busy = false


## A camera flash and a caption, over everything (the pause menu too), drawn
## after the frame was grabbed so neither is in the picture.
func _flash(text: String, good: bool) -> void:
	var layer = CanvasLayer.new()
	layer.layer = 120
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var white = ColorRect.new()
	white.color = Color(1, 1, 1, 0.55)
	white.set_anchors_preset(Control.PRESET_FULL_RECT)
	white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(white)
	var frame = ReferenceRect.new()
	frame.border_color = Color(1.0, 0.85, 0.3) if good else Color(1.0, 0.3, 0.25)
	frame.border_width = 6.0
	frame.editor_only = false
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(frame)
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", frame.border_color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 8)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.position.y = 90.0
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(label)
	var tw = layer.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(white, "color:a", 0.0, 0.35)
	tw.tween_interval(2.2)
	tw.tween_property(label, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(frame, "modulate:a", 0.0, 0.5)
	tw.tween_callback(layer.queue_free)


## Puts a running game back where a snapshot was taken: the drone is frozen
## at that spot and angle, the sun and the weather are set to match. (The
## sun keeps turning afterwards: set data.sun again, or stop world's
## _process, to hold the hour.)
static func apply(w: Node, data: Dictionary) -> void:
	var d = w.drone
	var dd: Dictionary = data.get("drone", {})
	if dd.has("pos"):
		d.freeze = true
		var q: Array = dd.get("quat", [0, 0, 0, 1])
		d.global_transform = Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3])), Vector3(dd.pos[0], dd.pos[1], dd.pos[2]))
		d.linear_velocity = Vector3.ZERO
		d.angular_velocity = Vector3.ZERO
		d.reset_physics_interpolation()
	var s: Dictionary = data.get("sun", {})
	if s.has("rot") and w.get("sun") != null:
		w.sun.rotation = Vector3(s.rot[0], s.rot[1], s.rot[2])
	var wd: Dictionary = data.get("weather", {})
	var wx = w.get_tree().get_first_node_in_group("weather")
	if wx != null and wd.has("cover"):
		wx.set_override(float(wd.get("wind", 0.0)), float(wd.get("wind_from", 225.0)), float(wd.get("precip", 0.0)), float(wd.get("cover", 0.0)), bool(wd.get("snow", false)))
	var g: Dictionary = data.get("graphics", {})
	var level = Graphics.LEVELS.find(str(g.get("preset", "")))
	if level >= 0:
		Graphics.apply(w, level)
