extends Node
## Input prompts for the device in use, and the "window lost focus / pad
## unplugged" auto-pause.
##
## Static side (no node needed):
##   Prompts.fmt("Press [interact] to talk")  -> "Press [Space] to talk" on
##       keyboard + mouse, "Press (A) to talk" on a gamepad. Any [action]
##       that is an InputMap action is replaced; "press/hold Interact" in
##       older strings is treated the same way.
##   Prompts.label("fire")      -> "Left mouse" / "RB"
##   Prompts.control_text("Fire", "fire") -> "Fire:  Left mouse"
##   Prompts.using_pad()        -> true if the last input came from a gamepad
##
## Node side: one "InputWatch" node under the root (ensure() adds it; the
## title screen calls it, and fmt() does on first use). It watches the last
## device used, pauses the game when the window loses focus or the gamepad
## in use is unplugged, and lets go of the mouse.
##
## The HUD (features/ui/ui.gd) runs every prompt and goal detail through
## fmt(), so gameplay code only ever writes "[interact]".

const Controls = preload("res://features/frontend/controls_map.gd")

signal device_changed(pad: bool)

const NODE_NAME := "InputWatch"
const Snapshot = preload("res://features/debug/snapshot.gd")
const SYNTH_DEVICE := 15   # frontend.gd's keyboard-flight joypad events
## Keyboard + mouse flying (frontend.gd _mouse_input): what the mouse does.
const MOUSE_LABELS := {"fire": "Left mouse", "aim": "Right mouse", "pitch": "Mouse forward / back", "yaw": "Mouse left / right"}

static var pad := false
static var _node: Node = null
static var _snap: Node = null
static var _rx: RegEx = null
static var _rx_word: RegEx = null


static func using_pad() -> bool:
	ensure()
	return pad


## Adds the watcher node (once). Safe to call from anywhere, any number of times.
static func ensure(tree: SceneTree = null) -> Node:
	if _node != null and is_instance_valid(_node):
		return _node
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	_node = tree.root.get_node_or_null(NODE_NAME)
	if _node == null:
		_node = new()
		_node.name = NODE_NAME
		pad = _real_pads() > 0
		tree.root.add_child.call_deferred(_node)
	# The debug snapshot key (Backspace) lives beside it.
	if _snap == null or not is_instance_valid(_snap):
		_snap = tree.root.get_node_or_null("Snapshot")
		if _snap == null:
			_snap = Snapshot.new()
			_snap.name = "Snapshot"
			tree.root.add_child.call_deferred(_snap)
	return _node


static func _real_pads() -> int:
	return Input.get_connected_joypads().size()


## The binding of `action` on the device in use, as plain text ("Space", "A",
## "W / S", "Left stick Y"). "" if the action has no binding there.
static func label(action: String) -> String:
	ensure()
	if not InputMap.has_action(action):
		return ""
	if not pad and MOUSE_LABELS.has(action):
		return MOUSE_LABELS[action]
	for r in Controls.REBINDABLE:
		if r.action == action and r.get("axis", false):
			return Controls.describe_cell(r, pad)
	var e = Controls.first_event(action, pad)
	if e == null:
		e = Controls.first_event(action, not pad)   # only bound on the other device
	return Controls.describe(e) if e != null else ""


## label() dressed as a key cap: [Space] for a key, (A) for a pad button.
static func cap(action: String) -> String:
	var s = label(action)
	if s == "":
		return action.capitalize()
	return "(%s)" % s if pad else "[%s]" % s


static func control_text(title: String, action: String) -> String:
	return "%s:  %s" % [title, label(action)]


## Replaces [action] placeholders (and "press / hold Interact") with the
## binding on the device in use.
static func fmt(text: String) -> String:
	if text == "" or (text.find("[") < 0 and text.findn("interact") < 0):
		return text
	if _rx == null:
		_rx = RegEx.new()
		_rx.compile("\\[([a-z_]+)\\]")
		_rx_word = RegEx.new()
		_rx_word.compile("(?i)\\b(press|hold) interact\\b( \\(E / Space / A\\))?")
	var out = text
	for m in _rx.search_all(text):
		var a = m.get_string(1)
		if InputMap.has_action(a):
			out = out.replace(m.get_string(0), cap(a))
	for m in _rx_word.search_all(out):
		out = out.replace(m.get_string(0), m.get_string(1) + " " + cap("interact"))
	return out


# --- The watcher node ---------------------------------------------------------

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(_on_joy_connection)


func _set_pad(on: bool) -> void:
	if pad != on:
		pad = on
		device_changed.emit(on)


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton:
		if event.pressed and not event.is_echo():
			_set_pad(false)
	elif event is InputEventJoypadButton:
		if event.pressed and event.device != SYNTH_DEVICE:
			_set_pad(true)
	elif event is InputEventJoypadMotion:
		if event.device != SYNTH_DEVICE and absf(event.axis_value) > 0.5:
			_set_pad(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if DisplayServer.get_name() == "headless":
			return
		# Alt-tab: never keep the pointer locked to a window you left.
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var fe = get_node_or_null("/root/Frontend")
		# Optional switch: [display] pause_on_focus_loss in settings.cfg (default on).
		if fe == null or fe.get_setting("display", "pause_on_focus_loss") != false:
			auto_pause()


func _on_joy_connection(_device: int, connected: bool) -> void:
	if connected:
		return
	if pad:
		auto_pause()
	if _real_pads() == 0:
		_set_pad(false)


## Opens the pause menu if a game is running and nothing else has paused it.
## Returns true if it paused.
func auto_pause() -> bool:
	var fe = get_node_or_null("/root/Frontend")
	if fe == null or not fe.in_game() or get_tree().paused:
		return false
	var ps = fe.world.get_node_or_null("pause_screen") if is_instance_valid(fe.world) else null
	if ps == null or not ps.has_method("set_paused") or ps.visible:
		return false
	if ps.has_method("_loading") and ps._loading():
		return false
	ps.set_paused(true)
	return true
