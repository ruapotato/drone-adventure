extends CanvasLayer
## A house computer in use (features/pc): the WhoopOS 95 desktop (os/de.gd,
## ported from Tux Rocket Science) on a monitor filling the screen, over a
## dimmed game. Opened by pc_station.gd.
##
## Like the shop window (features/shop/shop_panel.gd), the tree keeps
## running and only the drone is held: frozen with its processing off, and
## released exactly as it was (velocity, stick axes) on close. Every key, pad
## button and mouse event is taken here while open (the pause menu never
## sees Esc / Start):
##   keyboard  pushed into the desktop's viewport as is (the focused window
##             gets it); Esc closes the menu or the focused window, and on an
##             empty desktop shuts the computer down
##   mouse     pushed into the viewport in desktop coordinates: the desktop's
##             own menus, title bars, grips and apps take it
##   pad       os/de_pad.gd: a pointer on the right stick, keys on the
##             D-pad / A / X, the menu on Y, windows on LB / RB, B closes;
##             Back / Start leave at once
##
## The desktop is drawn in a SubViewport at a fixed virtual size (W x H)
## stretched to the monitor's pixel size, so text stays crisp at any
## resolution. It renders, and processes, only while open: when shut the
## viewport stops updating and the desktop's processing is disabled, so
## nothing on any computer runs.
##
## One desktop per machine (pc_station.gd keeps the machines): come back to
## a computer and its windows are as you left them.

signal closed

const De = preload("res://features/pc/os/de.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

## The desktop's virtual size (16:10, like the Steam Deck).
const W := 1024.0
const H := 640.0
const BEZEL := 22.0
const CHIN := 34.0
const MAX_DESKTOPS := 6

var is_open := false
var de: Control = null
var vp: SubViewport = null
var screen: TextureRect = null
var root: Control = null
var bezel: Panel = null
var hint_label: Label = null
var _desktops := {}            # machine instance id -> de.gd (most recent last)
var _opened_frames := 0
var _prev_mouse := Input.MOUSE_MODE_VISIBLE
var _held_drone = null
var _held_state := {}
var _stick_armed := false
var _stick_dir := Vector2i.ZERO


func _ready() -> void:
	layer = 41
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("modal_ui")   # frontend.gd: mouse flying lets go of the pointer
	_build()
	root.visible = false
	set_process(false)


func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var dim = ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	bezel = Panel.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color("#2b2f35")
	sb.border_color = Color("#4a5059")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 18
	bezel.add_theme_stylebox_override("panel", sb)
	bezel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bezel)
	var brand = Label.new()
	brand.name = "brand"
	brand.text = "WHOOPTRON 95"
	brand.add_theme_color_override("font_color", Color("#8d96a3"))
	brand.add_theme_font_size_override("font_size", 13)
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bezel.add_child(brand)
	var led = ColorRect.new()
	led.name = "led"
	led.color = Color("#5dff7a")
	led.size = Vector2(8, 4)
	led.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bezel.add_child(led)
	vp = SubViewport.new()
	vp.size = Vector2i(int(W), int(H))
	vp.size_2d_override = Vector2i(int(W), int(H))
	vp.size_2d_override_stretch = true
	vp.disable_3d = true
	vp.gui_disable_input = false
	vp.handle_input_locally = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	screen = TextureRect.new()
	screen.texture = vp.get_texture()
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.stretch_mode = TextureRect.STRETCH_SCALE
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(screen)
	hint_label = Label.new()
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.add_theme_font_size_override("font_size", 18)
	hint_label.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	hint_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	hint_label.add_theme_constant_override("outline_size", 4)
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hint_label)


func _layout() -> void:
	var vs = root.get_viewport_rect().size
	var avail = Vector2(vs.x * 0.96 - BEZEL * 2.0, vs.y * 0.92 - BEZEL - CHIN - 30.0)
	var s = minf(avail.x / W, avail.y / H)
	var px = Vector2(W, H) * s
	var at = Vector2((vs.x - px.x) * 0.5, (vs.y - px.y - CHIN - 30.0) * 0.5 + BEZEL * 0.5)
	screen.position = at
	screen.size = px
	# Rendered at the monitor's size in real window pixels (not the 1080p canvas).
	var k = maxf(0.25, root.get_viewport().get_final_transform().get_scale().x)
	var want = Vector2i(maxi(64, int(px.x * k)), maxi(40, int(px.y * k)))
	if vp.size != want:
		vp.size = want
	bezel.position = at - Vector2(BEZEL, BEZEL)
	bezel.size = px + Vector2(BEZEL * 2.0, BEZEL + CHIN)
	var brand: Label = bezel.get_node("brand")
	brand.position = Vector2(0, bezel.size.y - CHIN + 6.0)
	brand.size = Vector2(bezel.size.x, 20)
	var led: ColorRect = bezel.get_node("led")
	led.position = Vector2(bezel.size.x - 40.0, bezel.size.y - CHIN * 0.5 - 2.0)
	hint_label.position = Vector2(0, bezel.position.y + bezel.size.y + 8.0)
	hint_label.size = Vector2(vs.x, 26)


# --- Open / close ---------------------------------------------------------------------

## Opens the computer whose disk is `machine` (machine.gd).
func open(drone, machine) -> void:
	if is_open:
		return
	is_open = true
	_prev_mouse = Input.mouse_mode
	_hold_drone(drone)
	_show_desktop(machine)
	de.process_mode = Node.PROCESS_MODE_INHERIT
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.visible = true
	_opened_frames = 0
	_stick_armed = false
	_stick_dir = Vector2i.ZERO
	de.pad.active = Prompts.pad
	de.wall.queue_redraw()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_layout()
	# A small power-on: the screen grows out of its centre.
	screen.pivot_offset = screen.size * 0.5
	screen.scale = Vector2(1.0, 0.02)
	screen.create_tween().tween_property(screen, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	Sfx.play2d(self, "beep", -10.0, 1.4)
	set_process(true)


## Puts this machine's desktop in the viewport, building it the first time
## (lazily: nothing of the OS exists until a computer is first used).
func _show_desktop(machine) -> void:
	var id = machine.get_instance_id()
	var want = _desktops.get(id)
	if de != null and de == want:
		return
	if de != null:
		vp.remove_child(de)
	if want == null or not is_instance_valid(want):
		want = De.new()
		want.machine = machine
		want.quit_requested.connect(close)
	_desktops.erase(id)
	_desktops[id] = want
	# Too many kept: the oldest desktop (and its windows) goes.
	while _desktops.size() > MAX_DESKTOPS:
		var old_id = _desktops.keys()[0]
		var old = _desktops[old_id]
		_desktops.erase(old_id)
		if is_instance_valid(old) and old != want:
			old.queue_free()
	de = want
	vp.add_child(de)
	# Full-rect anchors do not size a Control that sits directly in a
	# SubViewport (it came out 0 x 0, so nothing could be clicked): pin it to
	# the desktop's virtual size instead.
	de.set_anchors_preset(Control.PRESET_TOP_LEFT)
	de.position = Vector2.ZERO
	de.size = Vector2(W, H)


func close() -> void:
	if not is_open:
		return
	is_open = false
	if de != null:
		de.pad.release_all()
		de.menu_open = false
		de.process_mode = Node.PROCESS_MODE_DISABLED
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.visible = false
	set_process(false)
	_release_drone()
	Input.mouse_mode = _prev_mouse
	closed.emit()


func _hold_drone(d) -> void:
	if d == null or not is_instance_valid(d):
		return
	_held_drone = d
	_held_state = {"v": d.linear_velocity, "w": d.angular_velocity, "freeze": d.freeze, "mode": d.process_mode,
		"fm": d.freeze_mode, "axes": [d.get("axis_throttle"), d.get("axis_yaw"), d.get("axis_pitch"), d.get("axis_roll")]}
	d.process_mode = Node.PROCESS_MODE_DISABLED
	d.set_meta("ui_hold", true)   # the video-link failsafe waits (features/campaign)
	d.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	d.freeze = true


func _release_drone() -> void:
	var d = _held_drone
	_held_drone = null
	if d == null or not is_instance_valid(d):
		return
	d.remove_meta("ui_hold")
	d.freeze = _held_state.freeze
	d.freeze_mode = _held_state.fm
	d.process_mode = _held_state.mode
	d.linear_velocity = _held_state.v
	d.angular_velocity = _held_state.w
	if "last_velocity" in d:
		d.last_velocity = _held_state.v   # no "crash" from the freeze
	var names = ["axis_throttle", "axis_yaw", "axis_pitch", "axis_roll"]
	for k in 4:
		if _held_state.axes[k] != null:
			d.set(names[k], _held_state.axes[k])


# --- Input ----------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not is_open:
		return
	get_viewport().set_input_as_handled()
	var settling = _opened_frames < 3   # the press that opened it is not an "open icon"
	if event is InputEventKey:
		if settling and event.pressed:
			return
		de.pad.use_mouse()
		if event.pressed and event.keycode == KEY_ESCAPE and not event.shift_pressed:
			_escape()
			return
		vp.push_input(event, true)
	elif event is InputEventMouse:
		if event is InputEventMouseMotion and event.relative.length() > 0.5:
			de.pad.use_mouse()
		elif event is InputEventMouseButton:
			de.pad.use_mouse()
		var local = event.duplicate()
		local.position = (event.position - screen.position) / screen.size * Vector2(W, H)
		local.global_position = local.position
		if event is InputEventMouseMotion:
			local.relative = event.relative / screen.size * Vector2(W, H)
		vp.push_input(local, true)
	elif event is InputEventJoypadButton:
		if event.button_index in [JOY_BUTTON_BACK, JOY_BUTTON_START]:
			if event.pressed:
				close()
			return
		if settling and event.pressed:
			return
		de.pad.button(event.button_index, event.pressed)


## Esc: the topmost thing goes -- the menu, the pad's key list or keyboard,
## the focused window -- and on an empty desktop the computer shuts down.
func _escape() -> void:
	if de.menu_open or de.winlist_open:
		de.menu_open = false
		de.winlist_open = false
		de.menu_layer.queue_redraw()
		return
	if de.pad.osk_open or de.pad.acts_open:
		de.pad.osk_open = false
		de.pad.acts_open = false
		de.pad.queue_redraw()
		return
	if de.has_method("on_escape") and de.on_escape():
		return   # a desktop icon menu, a rename, or a window to give focus back to
	var c = de.pad._focused()
	if c != null:
		de._close_win(de.pad._win_of(c))
		return
	close()


func _process(delta: float) -> void:
	if not is_open:
		return
	_opened_frames += 1
	_layout()
	_poll_pad(delta)
	var h = de.pad.hint()
	h += "      Back: leave the computer" if de.pad.active else ""
	if hint_label.text != h:
		hint_label.text = h


## The sticks and triggers. The left stick is a D-pad (press and release,
## de_pad.gd repeats it); it only counts once it has been back to the middle
## since opening (it is also the throttle). The right stick and the triggers
## are the pointer.
func _poll_pad(delta: float) -> void:
	var ls := Vector2.ZERO
	var rs := Vector2.ZERO
	var lt := 0.0
	var rt := 0.0
	for dev in Input.get_connected_joypads():
		var a = Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
		if a.length() > ls.length():
			ls = a
		var b = Vector2(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X), Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y))
		if b.length() > rs.length():
			rs = b
		lt = maxf(lt, Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT))
		rt = maxf(rt, Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT))
	de.pad.poll(delta, rs, lt, rt)
	if not _stick_armed:
		_stick_armed = ls.length() < 0.3
		return
	var d := Vector2i.ZERO
	if ls.length() > 0.6:
		d = Vector2i(signi(int(round(ls.x))), 0) if absf(ls.x) > absf(ls.y) else Vector2i(0, signi(int(round(ls.y))))
	if d == _stick_dir:
		return
	var map = {Vector2i(0, -1): JOY_BUTTON_DPAD_UP, Vector2i(0, 1): JOY_BUTTON_DPAD_DOWN,
		Vector2i(-1, 0): JOY_BUTTON_DPAD_LEFT, Vector2i(1, 0): JOY_BUTTON_DPAD_RIGHT}
	if _stick_dir != Vector2i.ZERO:
		de.pad.button(map[_stick_dir], false)
	_stick_dir = d
	if d != Vector2i.ZERO:
		de.pad.button(map[d], true)
