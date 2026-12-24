extends Node
## Front-end services (autoload "Frontend", project.godot [autoload]).
##
##  * Global settings in user://settings.cfg: display, graphics, audio and
##    flight. Applied at startup and whenever the settings screen changes one.
##  * Control bindings in user://controls.cfg (only the rebindable actions,
##    see Controls.REBINDABLE), applied at startup on top of project.godot.
##  * Hooks the game's drone as it spawns: copies the global flight / audio /
##    graphics values into drone.inventory (the gameplay code still reads them
##    from there) and sets FOV, deadzone and rates on the drone.
##  * Play-time tracking, a crash-safe autosave every AUTOSAVE_SECONDS and a
##    save when the window is closed (save_slots.gd write_json_atomic).
##  * Keyboard flying: the drone only reads joypad axes, so held keys
##    (kb_* actions) are turned into joypad-axis events. Axis inversion.
##  * UI sounds on the "UI" bus.

const SaveSlots = preload("res://features/frontend/save_slots.gd")
const Controls = preload("res://features/frontend/controls_map.gd")
const Flight = preload("res://features/flight/flight_model.gd")
const Graphics = preload("res://graphics.gd")
const AudioLevels = preload("res://features/ui/audio_levels.gd")

signal settings_changed(section: String, key: String)

const SETTINGS_PATH := "user://settings.cfg"
const AUTOSAVE_SECONDS := 120.0
const SYNTH_DEVICE := 15        # device id on the keyboard-flight events

const DEFAULTS := {
	"display": {"window_mode": 1, "vsync": false, "fps_limit": 0, "pause_on_focus_loss": true},
	"graphics": {"preset": 2, "render_scale": 0.0, "shadows": -1, "grass": -1,
		"view_distance": -1, "fov": 75.0},
	"view": {"third_person": false},          # features/view/chase_view.gd
	"audio": {"master": 1.0, "music": 0.8, "sfx": 0.9, "ambience": 1.0, "ui": 0.9,
		"voice": 1.0, "voices_on": true, "subtitles": true},   # spoken dialogue: features/voice
	"flight": {"acro": false, "throttle_zero_centered": true, "sensitivity": 0.0,
		"rates": 1, "deadzone": 0.05, "invert_throttle": false, "invert_yaw": false,
		"invert_pitch": false, "invert_roll": false, "mouse_sensitivity": 1.0, "camera_shake": true, "mouse_pull_forward": true},
}
const WINDOW_MODES := ["Windowed", "Fullscreen", "Exclusive fullscreen"]
const FPS_LIMITS := [0, 30, 60, 90, 120, 144, 165, 240]
const RENDER_SCALES := [0.0, 0.5, 0.59, 0.67, 0.77, 1.0]   # 0 = preset
const SHADOW_LEVELS := ["Preset", "Low", "Medium", "High", "Ultra"]
const SHADOW_SETTINGS := [[60.0, 0], [100.0, 1], [140.0, 1], [200.0, 2]] # [distance, mode]
const GRASS_DISTANCES := [-1, 24, 32, 40, 48, 64]
const VIEW_DISTANCES := [-1, 256, 320, 448, 512, 640, 768]
## Betaflight rates presets: [rc, super, expo] for roll/pitch and for yaw.
## "Standard" keeps the drone's own tuning (drone.gd exports).
const RATES := ["Gentle", "Standard", "Freestyle"]
const RATE_VALUES := {
	0: [[0.8, 0.5, 0.45], [0.7, 0.35, 0.5]],
	2: [[1.05, 0.74, 0.3], [1.0, 0.6, 0.3]],
}
const AUDIO_BUSES := {"master": ["Master", 0.0], "music": ["Music", 0.0], "sfx": ["SFX", 0.0],
	"ambience": ["Ambience", -2.0], "ui": ["UI", -1.0], "voice": ["Voice", 0.0]}

var cfg := ConfigFile.new()
## Resources the title screen shares with the world, held for the whole run
## (see backdrop.gd _keep_shared).
var keep_alive: Array = []
var drone: Node = null          # the game's drone while a game is running
var world: Node = null
var graphics_target: Node = null  # title backdrop (has sun / WorldEnvironment / VoxelLodTerrain)
var _autosave_left := AUTOSAVE_SECONDS
var _meta_flush_left := 10.0
var _drone_defaults := {}
var _quiet_focus_until := 0
var _sfx := {}
var _players: Array = []
# Keyboard flying
var _kb_active := false
var _kb_throttle := 0.0
var _kb_axes := {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}
var _kb_sent := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioLevels.ensure_buses()
	_load_settings()
	Controls.load_bindings()
	apply_display()
	apply_audio()
	_build_sfx()
	get_tree().node_added.connect(_on_node_added)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	add_child(load("res://features/dogfight/netplay/invites.gd").new())   # Steam, and invites to a friend's match


# =============================================================================
# Settings storage
# =============================================================================

func _load_settings() -> void:
	var fresh = cfg.load(SETTINGS_PATH) != OK
	if fresh:
		_migrate_from_save()
		cfg.save(SETTINGS_PATH)


## First run with the new front end: adopt the per-save values of the most
## recently played save so nobody loses their tuning.
func _migrate_from_save() -> void:
	var slot = SaveSlots.latest_slot()
	if slot < 0:
		return
	var d = SaveSlots.read(slot)
	if d == null:
		return
	if d.has("graphics_quality"):
		cfg.set_value("graphics", "preset", int(d["graphics_quality"]))
	if d.has("volume_music"):
		cfg.set_value("audio", "music", float(d["volume_music"]))
	if d.has("volume_sfx"):
		cfg.set_value("audio", "sfx", float(d["volume_sfx"]))
	if d.has("acro_mode"):
		cfg.set_value("flight", "acro", bool(d["acro_mode"]))
	if d.has("throttle_zero_centered"):
		cfg.set_value("flight", "throttle_zero_centered", bool(d["throttle_zero_centered"]))
	if d.has("control_sensitivity"):
		cfg.set_value("flight", "sensitivity", float(d["control_sensitivity"]))
	cfg.set_value("meta", "migrated_from_slot", slot)


func get_setting(section: String, key: String):
	return cfg.get_value(section, key, DEFAULTS.get(section, {}).get(key))


func set_setting(section: String, key: String, value) -> void:
	if get_setting(section, key) == value and cfg.has_section_key(section, key):
		return
	cfg.set_value(section, key, value)
	cfg.save(SETTINGS_PATH)
	match section:
		"display":
			apply_display()
		"audio":
			apply_audio()
		"graphics":
			apply_graphics()
		"flight":
			if drone:
				apply_flight(drone)
	settings_changed.emit(section, key)


func reset_section(section: String) -> void:
	if cfg.has_section(section):
		cfg.erase_section(section)
	cfg.save(SETTINGS_PATH)
	match section:
		"display":
			apply_display()
		"audio":
			apply_audio()
		"graphics":
			apply_graphics()
		"flight":
			if drone:
				apply_flight(drone)
	settings_changed.emit(section, "")


# =============================================================================
# Applying settings
# =============================================================================

func apply_display() -> void:
	var mode = int(get_setting("display", "window_mode"))
	var want = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN,
		DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN][clampi(mode, 0, 2)]
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if get_setting("display", "vsync") else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(get_setting("display", "fps_limit"))


func apply_audio() -> void:
	AudioLevels.ensure_buses()
	for key in AUDIO_BUSES:
		var bus = AUDIO_BUSES[key][0]
		var i = AudioServer.get_bus_index(bus)
		if i < 0:
			continue
		var v = clampf(float(get_setting("audio", key)), 0.0, 1.0)
		AudioServer.set_bus_volume_db(i, AUDIO_BUSES[key][1] + AudioLevels.slider_to_db(v))
		AudioServer.set_bus_mute(i, v <= 0.001)
	# The in-game audio router re-applies drone.inventory's Music / SFX once
	# per game; keep those keys in step so it applies the same values.
	if drone and drone.get("inventory") is Dictionary:
		drone.inventory["volume_music"] = snappedf(float(get_setting("audio", "music")), 0.01)
		drone.inventory["volume_sfx"] = snappedf(float(get_setting("audio", "sfx")), 0.01)


## The graphics preset (res://graphics.gd) plus the individual overrides, on
## the running world, or on the title backdrop.
func apply_graphics(target: Node = null) -> void:
	if target == null:
		target = world if is_instance_valid(world) else graphics_target
	if target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return
	if not (target.has_node("WorldEnvironment") and target.has_node("sun") and target.has_node("VoxelLodTerrain")):
		return
	var level = clampi(int(get_setting("graphics", "preset")), 0, Graphics.LEVELS.size() - 1)
	if drone and drone.get("inventory") is Dictionary:
		drone.inventory["graphics_quality"] = level
	Graphics.apply(target, level)
	var vp = target.get_viewport()
	var sun: DirectionalLight3D = target.get_node("sun")
	var terrain = target.get_node("VoxelLodTerrain")
	var rs = float(get_setting("graphics", "render_scale"))
	if rs > 0.0:
		if rs < 0.99:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = rs
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		else:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	var sh = int(get_setting("graphics", "shadows"))
	if sh >= 0 and sh < SHADOW_SETTINGS.size():
		sun.directional_shadow_max_distance = SHADOW_SETTINGS[sh][0]
		sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL,
			DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][SHADOW_SETTINGS[sh][1]]
	var grass = int(get_setting("graphics", "grass"))
	if grass > 0:
		var gm = load("res://features/grass/grass_material.tres")
		if gm:
			gm.set_shader_parameter("fade_start", grass * 0.55)
			gm.set_shader_parameter("fade_end", float(grass))
	var vd = int(get_setting("graphics", "view_distance"))
	if vd > 0:
		terrain.view_distance = vd
	if target.has_method("on_graphics_applied"):
		target.on_graphics_applied()
	if drone:
		_apply_fov(drone)


func _apply_fov(d: Node) -> void:
	var cam = d.get("camera")
	if cam is Camera3D:
		cam.fov = clampf(float(get_setting("graphics", "fov")), 60.0, 120.0)


func apply_flight(d: Node) -> void:
	var inv = d.get("inventory")
	var tutorial = bool(d.get("tutorial_mode"))
	if inv is Dictionary:
		if not tutorial:
			inv["acro_mode"] = bool(get_setting("flight", "acro"))
		inv["throttle_zero_centered"] = bool(get_setting("flight", "throttle_zero_centered"))
		inv["control_sensitivity"] = float(get_setting("flight", "sensitivity"))
	var w = d.get("world")
	if w and "control_sensitivity_effector" in w:
		w.control_sensitivity_effector = float(get_setting("flight", "sensitivity"))
	if "stick_deadzone" in d:
		d.stick_deadzone = clampf(float(get_setting("flight", "deadzone")), 0.0, 0.3)
	if _drone_defaults.is_empty() and "roll_pitch_rc_rate" in d:
		for k in ["roll_pitch_rc_rate", "roll_pitch_super_rate", "roll_pitch_expo", "yaw_rc_rate", "yaw_super_rate", "yaw_expo"]:
			_drone_defaults[k] = d.get(k)
	var r = int(get_setting("flight", "rates"))
	if not _drone_defaults.is_empty():
		var rp = [_drone_defaults.roll_pitch_rc_rate, _drone_defaults.roll_pitch_super_rate, _drone_defaults.roll_pitch_expo]
		var yw = [_drone_defaults.yaw_rc_rate, _drone_defaults.yaw_super_rate, _drone_defaults.yaw_expo]
		if RATE_VALUES.has(r):
			rp = RATE_VALUES[r][0]
			yw = RATE_VALUES[r][1]
		d.roll_pitch_rc_rate = rp[0]
		d.roll_pitch_super_rate = rp[1]
		d.roll_pitch_expo = rp[2]
		d.yaw_rc_rate = yw[0]
		d.yaw_super_rate = yw[1]
		d.yaw_expo = yw[2]


# =============================================================================
# Game hooks
# =============================================================================

func _on_node_added(n: Node) -> void:
	if n.name != &"drone" or not (n is RigidBody3D):
		return
	var p = n.get_parent()
	if p == null or p.name != &"world":
		return
	# drone._ready() loads the save; world._ready() (after it) applies the
	# graphics preset from drone.inventory. Sync in between.
	n.ready.connect(_on_drone_ready.bind(n), CONNECT_ONE_SHOT)
	p.ready.connect(_on_world_ready.bind(p), CONNECT_ONE_SHOT)


func _on_drone_ready(d: Node) -> void:
	drone = d
	world = d.get_parent()
	_drone_defaults.clear()
	_autosave_left = AUTOSAVE_SECONDS
	_kb_active = false
	_kb_throttle = 0.0
	var inv = d.get("inventory")
	if inv is Dictionary:
		inv["graphics_quality"] = clampi(int(get_setting("graphics", "preset")), 0, 3)
	apply_flight(d)
	apply_audio()
	d.tree_exiting.connect(_on_drone_exiting.bind(d), CONNECT_ONE_SHOT)


func _on_world_ready(w: Node) -> void:
	if w == world:
		apply_graphics(w)
		if drone:
			_apply_fov(drone)


func _on_drone_exiting(d: Node) -> void:
	if d == drone:
		save_now()
		drone = null
		world = null


func in_game() -> bool:
	return drone != null and is_instance_valid(drone) and drone.is_inside_tree()


func current_slot() -> int:
	if not in_game():
		return -1
	var f = drone.get("save_file")
	return SaveSlots.slot_from_path(f) if f is String else -1


## Crash-safe save of the running game (also stores play time).
func save_now() -> bool:
	if not in_game() or bool(drone.get("tutorial_mode")):
		return false
	var ok = SaveSlots.save_drone(drone)
	SaveSlots.flush_meta()
	return ok


func quit_game() -> void:
	save_now()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_now()


func _process(delta: float) -> void:
	if not in_game():
		return
	var tutorial = bool(drone.get("tutorial_mode"))
	# Play time is time spent flying: not the pause screen, not training.
	if get_tree().paused or tutorial or (drone.has_method("is_paused") and drone.is_paused()):
		return
	var slot = current_slot()
	if slot >= 0:
		SaveSlots.add_play_time(slot, delta)
	_meta_flush_left -= delta
	if _meta_flush_left <= 0.0:
		_meta_flush_left = 10.0
		SaveSlots.flush_meta()
	_autosave_left -= delta
	if _autosave_left <= 0.0 and not bool(drone.get("dead")):
		_autosave_left = AUTOSAVE_SECONDS
		save_now()


# =============================================================================
# Input: inversion and keyboard flying
# =============================================================================

func _flying() -> bool:
	return in_game() and not get_tree().paused and not bool(drone.get("dead")) and not modal_open()


## True while a full-screen UI that wants the pointer is up (the town
## computers: features/pc/pc_overlay.gd). Mouse flying lets go of the mouse.
func modal_open() -> bool:
	for n in get_tree().get_nodes_in_group("modal_ui"):
		if bool(n.get("is_open")):
			return true
	return false


## Keyboard + mouse flying. Nothing here touches the flight model: the keys
## and the mouse only move the same four virtual sticks a gamepad does.
##
##   Throttle is spring-loaded, like a hand resting on the stick:
##     nothing held   holds height (hover thrust, a little more when tilted)
##     W              full throttle
##     S              sinks at a steady few metres a second, motors never off
##     S, S (held)    motors cut, for dropping fast (a double tap)
##     on the ground  motors off until W is pressed
##   A / D            roll (strafe)
##   (Left hand on the keyboard, right hand on the mouse: pitch and yaw have no
##   keys of their own unless the player binds some in Settings > Controls.)
##   Mouse            left / right turns, as far as the mouse moves (yaw);
##                    forward / back sets a tilt that stays where it is left
##                    (pitch), drawn on the gauge. Right click levels it
##                    (hold: aim mode); left click fires.
const MOUSE_STICK_PX := 260.0      # mouse travel for full stick deflection
const MOUSE_YAW_DEG_PER_PX := 0.12
const KB_SINK_SPEED := 3.5         # S held: sinks at about this many m/s
const KB_SINK_THRUST := 0.55       # ...on never less than this share of the thrust that hovers
const KB_STEADY := 0.1             # hands off: thrust eased by this share per m/s of climb or sink (at most 30%)
const MOUSE_YAW_TAU := 0.09        # seconds: how eagerly the turn the mouse asked for is caught up
const KB_DOUBLE_TAP := 0.32        # seconds between two presses of S that count as a double tap
var _mouse_stick := Vector2.ZERO   # y: pitch (-1..1). (x is no longer used: the mouse turns instead of rolling.)
var _mouse_yaw_px := 0.0           # sideways mouse travel since the last tick
var _mouse_yaw_left := 0.0         # degrees of turn the mouse has asked for and the drone has not made yet
var _mouse_yaw_head := 0.0         # the drone's heading at the last tick (degrees)
var _kb_s_was := false
var _kb_s_at := -10.0              # when S was last pressed
var _kb_cut := false               # S double-tapped and still held
var _kb_hover := 0.75              # the throttle that holds height right now (for the gauge)
var _mouse_fly := false
var _mouse_look := Vector2.ZERO    # mouse travel (px) since the last tick, in aim mode
const MOUSE_LOOK_DEG_PER_PX := 0.12
var _stick_hud: Control = null

func _mouse_input(event: InputEvent) -> bool:
	if not _kb_active or not _flying():
		return false
	if event is InputEventMouseMotion and _mouse_fly:
		if Input.is_action_pressed("aim"):
			_mouse_look += event.screen_relative  # aim mode: look around FPS-style
			return true
		var sens = clampf(float(get_setting("flight", "mouse_sensitivity")), 0.2, 3.0)
		_mouse_yaw_px += event.screen_relative.x * sens
		_mouse_stick.x = 0.0
		_mouse_stick.y = clampf(_mouse_stick.y + event.screen_relative.y / MOUSE_STICK_PX * sens, -1.0, 1.0)
		return true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			# Hold = aim mode (hover and look with the mouse). Either way the
			# stick is centred, so a short click is just "recentre".
			_mouse_stick = Vector2.ZERO
			_mouse_look = Vector2.ZERO
			_mouse_yaw_px = 0.0
			_mouse_yaw_left = 0.0
			var av = InputEventAction.new()
			av.action = "aim"
			av.pressed = event.pressed
			Input.parse_input_event(av)
			return true
		if event.button_index == MOUSE_BUTTON_LEFT:
			var ev = InputEventAction.new()
			ev.action = "fire"
			ev.pressed = event.pressed
			Input.parse_input_event(ev)
			return true
	return false


func _update_mouse_fly() -> void:
	var want = _kb_active and _flying()
	if want != _mouse_fly:
		_mouse_fly = want
		_mouse_stick = Vector2.ZERO
		if want:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif want and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _stick_hud == null:
		var layer = CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		_stick_hud = Control.new()
		_stick_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_stick_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stick_hud.draw.connect(_draw_stick_hud)
		layer.add_child(_stick_hud)
	_stick_hud.visible = _mouse_fly
	if _mouse_fly:
		_stick_hud.queue_redraw()


## A small stick gauge at the bottom centre: ring = full deflection, dot =
## where the virtual stick is.
func _draw_stick_hud() -> void:
	var c = Vector2(_stick_hud.size.x * 0.5, _stick_hud.size.y - 90.0)
	var r = 46.0
	_stick_hud.draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.35), 2.0, true)
	_stick_hud.draw_line(c - Vector2(6, 0), c + Vector2(6, 0), Color(1, 1, 1, 0.3), 1.0)
	_stick_hud.draw_line(c - Vector2(0, 6), c + Vector2(0, 6), Color(1, 1, 1, 0.3), 1.0)
	var my = -_mouse_stick.y if bool(get_setting("flight", "mouse_pull_forward")) else _mouse_stick.y
	_stick_hud.draw_circle(c + Vector2(_kb_axes["roll"], clampf(_kb_axes["pitch"] + my, -1.0, 1.0)) * r, 6.0, Color(0.4, 1.0, 0.6, 0.9))
	# Keyboard throttle: a bar left of the stick ring, with the hover point marked.
	var h = 96.0
	var x = c.x - r - 34.0
	var top = c.y - h * 0.5
	_stick_hud.draw_rect(Rect2(x, top, 14.0, h), Color(0, 0, 0, 0.35))
	_stick_hud.draw_rect(Rect2(x, top, 14.0, h), Color(1, 1, 1, 0.35), false, 2.0)
	var t = clampf(_kb_throttle, 0.0, 1.0)
	_stick_hud.draw_rect(Rect2(x + 2.0, top + h - 2.0 - (h - 4.0) * t, 10.0, (h - 4.0) * t), Color(0.4, 1.0, 0.6, 0.9))
	var hover_y = top + h - 2.0 - (h - 4.0) * clampf(_kb_hover, 0.0, 1.0)
	_stick_hud.draw_line(Vector2(x - 4.0, hover_y), Vector2(x + 18.0, hover_y), Color(1.0, 0.85, 0.3, 0.9), 2.0)
	var font = ThemeDB.fallback_font
	_stick_hud.draw_string(font, Vector2(x - 12.0, top - 8.0), "THR %d%%" % int(round(t * 100.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.8))
	_stick_hud.draw_string(font, Vector2(x - 44.0, hover_y + 5.0), "hover", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.3, 0.9))


func _input(event: InputEvent) -> void:
	if _mouse_input(event):
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventJoypadMotion) or not _flying():
		return
	if event.device != SYNTH_DEVICE and _kb_active:
		for a in Controls.AXES:
			if event.is_action(a) and absf(event.axis_value) > 0.3:
				_kb_active = false # a real stick took over
				_centre_synth()
				break
	for a in Controls.AXES:
		if get_setting("flight", "invert_" + a) and event.is_action(a):
			event.axis_value = -event.axis_value
			break


func _physics_process(delta: float) -> void:
	_update_mouse_fly()
	if in_game() and not bool(get_setting("flight", "camera_shake")):
		drone.shake = 0.0
	if not _flying():
		if in_game() and bool(drone.get("dead")):
			_kb_throttle = 0.0
		return
	var any = false
	for a in ["kb_throttle_up", "kb_throttle_down", "kb_yaw_left", "kb_yaw_right",
			"kb_pitch_forward", "kb_pitch_back", "kb_roll_left", "kb_roll_right"]:
		if InputMap.has_action(a) and Input.is_action_pressed(a):
			any = true
			break
	if any and not _kb_active:
		_kb_active = true
		_kb_sent.clear()
	if not _kb_active:
		return
	var zero_centre = bool(get_setting("flight", "throttle_zero_centered"))
	if not Input.is_action_pressed("aim"):
		_kb_throttle = move_toward(_kb_throttle, _kb_throttle_target(), delta * 6.0)
	var targets = {
		"yaw": (_pressed("kb_yaw_right") - _pressed("kb_yaw_left")) * 0.85,
		"pitch": (_pressed("kb_pitch_back") - _pressed("kb_pitch_forward")) * 0.8,
		"roll": (_pressed("kb_roll_right") - _pressed("kb_roll_left")) * 0.8,
	}
	for k in targets:
		_kb_axes[k] = move_toward(_kb_axes[k], targets[k], delta * 5.0)
	# The mouse stick adds to the arrow keys (pitch: mouse forward = nose down).
	# "mouse_pull_forward" (default): the view follows the mouse like an FPS -
	# mouse up raises the nose, mouse down dips it and flies forward. Off: the
	# mouse is a stick (push forward to fly forward).
	var my = -_mouse_stick.y if bool(get_setting("flight", "mouse_pull_forward")) else _mouse_stick.y
	var pitch_out = clampf(_kb_axes["pitch"] + my, -1.0, 1.0)
	var roll_out = _kb_axes["roll"]
	if Input.is_action_pressed("aim"):
		_mouse_yaw_px = 0.0
		_mouse_yaw_left = 0.0
		# Aim mode: the drone hovers; W/S/A/D strafe, and this tick's mouse
		# travel becomes a turn rate (roll axis) and a camera pitch rate.
		_mouse_stick = Vector2.ZERO
		var sens2 = clampf(float(get_setting("flight", "mouse_sensitivity")), 0.2, 3.0)
		var deg = _mouse_look * MOUSE_LOOK_DEG_PER_PX * sens2
		var yaw_full = maxf(float(drone.get("aim_yaw_rate_deg")) if drone.get("aim_yaw_rate_deg") != null else 170.0, 1.0)
		var want = Vector2(deg.x / (yaw_full * delta), -deg_to_rad(deg.y) / (2.5 * delta))
		var got = Vector2(clampf(want.x, -1.0, 1.0), clampf(want.y, -1.0, 1.0))
		# A flick faster than the top turn rate is carried over, not lost.
		_mouse_look = Vector2(
			_mouse_look.x * (1.0 - got.x / want.x) if absf(want.x) > 1.0 else 0.0,
			_mouse_look.y * (1.0 - got.y / want.y) if absf(want.y) > 1.0 else 0.0)
		var dz = clampf(float(drone.get("stick_deadzone")) if drone.get("stick_deadzone") != null else 0.05, 0.0, 0.3)
		roll_out = clampf(_kb_axes["roll"] + _past_deadzone(got.x, dz), -1.0, 1.0)
		pitch_out = clampf(_kb_axes["pitch"] + _past_deadzone(got.y, dz), -1.0, 1.0)
		_send_axis("throttle", -(_pressed("kb_throttle_up") - _pressed("kb_throttle_down")))
		# (Aim mode strafes with the left stick: W / S, and A / D or the yaw keys.)
		_send_axis("yaw", clampf(_kb_axes["yaw"] + _kb_axes["roll"], -1.0, 1.0))
		_send_axis("pitch", pitch_out)
		_send_axis("roll", clampf(_past_deadzone(got.x, dz), -1.0, 1.0))
		return
	_send_axis("throttle", _throttle_axis(_kb_throttle, zero_centre))
	_send_axis("yaw", clampf(_kb_axes["yaw"] + _mouse_yaw_stick(delta), -1.0, 1.0))
	_send_axis("pitch", pitch_out)
	_send_axis("roll", roll_out)


## Where the keyboard's throttle hand is heading (0..1 of the throttle's travel).
func _kb_throttle_target() -> float:
	var w = _pressed("kb_throttle_up") > 0.5
	var s_down = _pressed("kb_throttle_down") > 0.5
	var now = Time.get_ticks_msec() / 1000.0
	if s_down and not _kb_s_was:
		_kb_cut = now - _kb_s_at < KB_DOUBLE_TAP
		_kb_s_at = now
	elif not s_down:
		_kb_cut = false
	_kb_s_was = s_down
	var need = 1.0 / maxf(float(drone.thrust_to_weight), 1.0)      # the share of full thrust that hovers
	# Tilted, less of the thrust points up: a pilot feeds in a little more to hold height.
	var up_y = clampf(drone.global_transform.basis.y.normalized().y, 0.5, 1.0)
	# ...and eases off or on against a climb or a sink, so letting go of the keys stops it
	# (up to everything the motors have, to catch a fall).
	var vy = float(drone.linear_velocity.y)
	_kb_hover = Flight.throttle_for(drone, need / up_y * (1.0 - clampf(vy * KB_STEADY, -1.0, 0.3)))
	if w:
		return 1.0
	if _kb_cut:
		return 0.0
	if s_down:
		# Down at a steady KB_SINK_SPEED: the same easing, about a sink instead of a hover. Never off.
		return Flight.throttle_for(drone, need / up_y * (1.0 - clampf((vy + KB_SINK_SPEED) * KB_STEADY, -0.5, 1.0 - KB_SINK_THRUST)))
	if bool(drone.get("landed")):
		return 0.0                # sitting on the ground: stay there until W
	return _kb_hover


## The throttle axis that reads as this command, whichever way the throttle is set up.
func _throttle_axis(cmd: float, zero_centre: bool) -> float:
	cmd = clampf(cmd, 0.0, 1.0)
	if zero_centre:
		return -Flight.stick_for(drone, cmd)
	if bool(drone.get("full_range_centre_is_hover")):
		var hover = float(Flight.hover_throttle(drone))
		var up = (cmd - hover) / maxf(1.0 - hover, 0.001) if cmd >= hover else cmd / maxf(hover, 0.001) - 1.0
		return -Flight.stick_for(drone, up)
	return 1.0 - 2.0 * cmd


## The mouse turns the drone exactly as far as it moved: sideways travel adds
## to a turn still owed, the turn the drone really made each tick is taken off
## it, and the yaw stick asks for whatever is left (as fast as the drone's own
## yaw rate allows; the rest is carried over, not lost).
func _mouse_yaw_stick(delta: float) -> float:
	var b: Basis = drone.global_transform.basis
	var head = rad_to_deg(atan2(b.z.x, b.z.z))
	var made = wrapf(head - _mouse_yaw_head, -180.0, 180.0)
	_mouse_yaw_head = head
	if bool(drone.is_acro()):
		_mouse_yaw_px = 0.0
		_mouse_yaw_left = 0.0
		return 0.0
	# (Stick right = heading falling, by this measure.)
	if absf(_mouse_yaw_left) > 0.001:
		_mouse_yaw_left += made
	_mouse_yaw_left = clampf(_mouse_yaw_left + _mouse_yaw_px * MOUSE_YAW_DEG_PER_PX, -360.0, 360.0)
	_mouse_yaw_px = 0.0
	if absf(_mouse_yaw_left) < 0.15 or bool(drone.get("landed")):
		_mouse_yaw_left = 0.0
		return 0.0
	var k = maxf(float(drone.sensitivity_scale()), 0.01)       # (the player's stick sensitivity scales every rate)
	var rc = float(drone.yaw_rc_rate)
	var sr = float(drone.yaw_super_rate)
	var ex = float(drone.yaw_expo)
	var top = float(Flight.bf_rate(1.0, rc, sr, ex))
	var rate = clampf(deg_to_rad(absf(_mouse_yaw_left)) / maxf(MOUSE_YAW_TAU, delta) / k, 0.0, top)
	var lo = 0.0
	var hi = 1.0
	for i in 14:
		var mid = (lo + hi) * 0.5
		if float(Flight.bf_rate(mid, rc, sr, ex)) < rate:
			lo = mid
		else:
			hi = mid
	return Flight.stick_for(drone, signf(_mouse_yaw_left) * (lo + hi) * 0.5)


## Pre-compensates the drone's stick deadzone so slow mouse movement still turns.
func _past_deadzone(v: float, dz: float) -> float:
	return 0.0 if is_zero_approx(v) else signf(v) * (dz + absf(v) * (1.0 - dz))


func _pressed(a: String) -> float:
	return 1.0 if InputMap.has_action(a) and Input.is_action_pressed(a) else 0.0


func _send_axis(action: String, value: float) -> void:
	if _kb_sent.has(action) and absf(_kb_sent[action] - value) < 0.002:
		return
	var axis = Controls.joy_axis_of(action)
	if axis < 0:
		return
	_kb_sent[action] = value
	var ev = InputEventJoypadMotion.new()
	ev.device = SYNTH_DEVICE
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)


## Leaves the keyboard's pretend joypad centred, so a throttle it was holding
## does not keep reading as "stick up" in menus.
func _centre_synth() -> void:
	for action in _kb_sent.keys():
		var axis = Controls.joy_axis_of(action)
		if axis < 0:
			continue
		var ev = InputEventJoypadMotion.new()
		ev.device = SYNTH_DEVICE
		ev.axis = axis
		ev.axis_value = 0.0
		Input.parse_input_event(ev)
	_kb_sent.clear()


## Keyboard throttle level 0..1 (for the HUD / tests).
func keyboard_throttle() -> float:
	return _kb_throttle if _kb_active else -1.0


# =============================================================================
# UI sounds (UI bus)
# =============================================================================

func _build_sfx() -> void:
	_sfx["move"] = _tone([[1320.0, 0.022]], 0.16)
	_sfx["select"] = _tone([[880.0, 0.045], [1320.0, 0.07]], 0.22)
	_sfx["back"] = _tone([[990.0, 0.04], [660.0, 0.06]], 0.2)
	_sfx["toggle"] = _tone([[1100.0, 0.03]], 0.2)
	_sfx["error"] = _tone([[220.0, 0.09], [196.0, 0.12]], 0.25)
	_sfx["start"] = _tone([[660.0, 0.06], [880.0, 0.06], [1320.0, 0.16]], 0.24)
	for i in 4:
		var p = AudioStreamPlayer.new()
		p.bus = &"UI" if AudioServer.get_bus_index("UI") >= 0 else &"Master"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players.append(p)


func _tone(notes: Array, vol: float) -> AudioStreamWAV:
	const RATE := 22050
	var data = PackedByteArray()
	for n in notes:
		var count = int(n[1] * RATE)
		for i in count:
			var t = float(i) / RATE
			var env = minf(1.0, i / 60.0) * pow(1.0 - float(i) / count, 2.2)
			var s = (sin(TAU * n[0] * t) + 0.25 * sin(TAU * n[0] * 2.0 * t)) * env * vol
			var v = int(clampf(s, -1.0, 1.0) * 32767.0)
			data.append(v & 0xff)
			data.append((v >> 8) & 0xff)
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w


func sfx(kind: String) -> void:
	if not _sfx.has(kind):
		return
	for p in _players:
		if not p.playing:
			p.stream = _sfx[kind]
			p.play()
			return
	_players[0].stream = _sfx[kind]
	_players[0].play()


## Call before grabbing focus from code so it doesn't click.
func quiet_focus() -> void:
	_quiet_focus_until = Time.get_ticks_msec() + 80


func _on_focus_changed(_c: Control) -> void:
	if Time.get_ticks_msec() > _quiet_focus_until:
		sfx("move")
