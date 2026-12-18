extends CanvasLayer
## A house computer in use (features/pc): the WhoopOS desktop (pc_os.gd) on
## a monitor filling the screen, over a dimmed game. Opened by pc_station.gd.
##
## Like the shop window (features/shop/shop_panel.gd), the tree keeps
## running and only the drone is held: frozen with its processing off, and
## released exactly as it was (velocity, stick axes) on close. Every key, pad
## button and mouse event is taken here while open (the pause menu never
## sees Esc / Start) and handed to the OS:
##   keyboard  typed into the terminal / arrows and Enter elsewhere; Esc
##             closes a window, then shuts the computer down
##   mouse     click icons, the window's X, play (flappy)
##   pad       D-pad or left stick move, A open / act, B close a window, then
##             shut down; X restart a game, Back / Start leave at once
##
## The OS is drawn in a SubViewport at its virtual size (pc_os.gd W x H)
## stretched to the monitor's pixel size, so text stays crisp at any
## resolution. It renders only while open.

signal closed

const PcOs = preload("res://features/pc/pc_os.gd")
const PcFont = preload("res://features/pc/pc_font.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

const BEZEL := 22.0
const CHIN := 34.0

var is_open := false
var os: Control = null
var vp: SubViewport = null
var screen: TextureRect = null
var root: Control = null
var bezel: Panel = null
var hint_label: Label = null
var _pad := false
var _opened_t := 0.0
var _opened_frames := 0
var _prev_mouse := Input.MOUSE_MODE_VISIBLE
var _held_drone = null
var _held_state := {}
var _stick_armed := false
var _stick_dir := Vector2i.ZERO
var _stick_repeat := 0.0


func _ready() -> void:
	layer = 41
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	vp.size_2d_override = Vector2i(int(PcOs.W), int(PcOs.H))
	vp.size_2d_override_stretch = true
	vp.disable_3d = true
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	os = PcOs.new()
	os.quit_requested.connect(close)
	vp.add_child(os)
	os.set_process(false)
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
	var avail = Vector2(vs.x * 0.94 - BEZEL * 2.0, vs.y * 0.9 - BEZEL - CHIN - 30.0)
	var s = minf(avail.x / PcOs.W, avail.y / PcOs.H)
	var px = Vector2(PcOs.W, PcOs.H) * s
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

func open(drone, shell) -> void:
	if is_open:
		return
	is_open = true
	_prev_mouse = Input.mouse_mode
	_hold_drone(drone)
	os.shell = shell
	os.sel = 0
	os.close_app()
	os.set_process(true)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.visible = true
	_opened_t = 0.0
	_opened_frames = 0
	_stick_armed = false
	_stick_dir = Vector2i.ZERO
	_pad = Prompts.pad
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_layout()
	# A small power-on: the screen grows out of its centre.
	screen.pivot_offset = screen.size * 0.5
	screen.scale = Vector2(1.0, 0.02)
	screen.create_tween().tween_property(screen, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	Sfx.play2d(self, "beep", -10.0, 1.4)
	set_process(true)


func close() -> void:
	if not is_open:
		return
	is_open = false
	os.close_app()
	os.set_process(false)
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
		if not event.pressed or (settling and event.echo):
			return
		_pad = false
		os.os_key(event)
	elif event is InputEventMouse:
		if event is InputEventMouseMotion and event.relative.length() > 0.5:
			_pad = false
		if event is InputEventMouseButton and not event.pressed:
			return
		var local = event.duplicate()
		local.position = (event.position - screen.position) / screen.size * Vector2(PcOs.W, PcOs.H)
		os.os_mouse(local)
	elif event is InputEventJoypadButton:
		if not event.pressed:
			return
		_pad = true
		if event.button_index in [JOY_BUTTON_BACK, JOY_BUTTON_START]:
			close()
			return
		if settling:
			return
		os.os_pad(event.button_index)


func _process(delta: float) -> void:
	if not is_open:
		return
	_opened_t += delta
	_opened_frames += 1
	_layout()
	_poll_stick(delta)
	var h = os.hint(_pad)
	if _pad:
		h += "      Back: leave the computer"
	else:
		h += "      Esc on the desktop: leave"
	if hint_label.text != h:
		hint_label.text = h


## The left stick as a D-pad: edge, then repeat. It only counts once it has
## been back to the middle since opening (it is also the throttle).
func _poll_stick(delta: float) -> void:
	var v := Vector2.ZERO
	for dev in Input.get_connected_joypads():
		var s = Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
		if s.length() > v.length():
			v = s
	if not _stick_armed:
		_stick_armed = v.length() < 0.3
		return
	var d := Vector2i.ZERO
	if v.length() > 0.6:
		d = Vector2i(signi(int(round(v.x))), 0) if absf(v.x) > absf(v.y) else Vector2i(0, signi(int(round(v.y))))
	if d == Vector2i.ZERO:
		_stick_dir = d
		return
	if d != _stick_dir:
		_stick_dir = d
		_stick_repeat = 0.35
	else:
		_stick_repeat -= delta
		if _stick_repeat > 0.0:
			return
		_stick_repeat = 0.12
	_pad = true
	var b = {Vector2i(0, -1): JOY_BUTTON_DPAD_UP, Vector2i(0, 1): JOY_BUTTON_DPAD_DOWN, Vector2i(-1, 0): JOY_BUTTON_DPAD_LEFT,
		Vector2i(1, 0): JOY_BUTTON_DPAD_RIGHT}[d]
	os.os_pad(b)
