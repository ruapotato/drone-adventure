extends RefCounted
## Rebindable controls. Bindings are saved to user://controls.cfg as
## [bindings] <action> = [InputEvent, ...] for the actions the player changed
## and applied at startup over the project.godot defaults.
##
## The four flight axes are joypad axes only as far as the drone is concerned
## (drone.gd reads raw InputEventJoypadMotion). Their keyboard keys are the
## kb_* actions, which frontend.gd turns into axis events.

const PATH := "user://controls.cfg"

const AXES := ["throttle", "yaw", "pitch", "roll"]

## Rows of the Controls tab. "kb" for an axis = its [negative-key, positive-key]
## kb_* actions (shown as "W / S").
const REBINDABLE := [
	{"action": "throttle", "label": "Throttle", "axis": true, "kb": ["kb_throttle_up", "kb_throttle_down"]},
	{"action": "yaw", "label": "Yaw (turn)", "axis": true, "kb": ["kb_yaw_left", "kb_yaw_right"]},
	{"action": "pitch", "label": "Pitch (forward / back)", "axis": true, "kb": ["kb_pitch_forward", "kb_pitch_back"]},
	{"action": "roll", "label": "Roll (strafe)", "axis": true, "kb": ["kb_roll_left", "kb_roll_right"]},
	{"action": "fire", "label": "Fire"},
	{"action": "aim", "label": "Aim (hover lock)"},
	{"action": "interact", "label": "Interact / repair"},
	{"action": "weapon_next", "label": "Next weapon"},
	{"action": "weapon_prev", "label": "Previous weapon"},
	{"action": "view_mode", "label": "FPV / third-person view"},
	{"action": "pause", "label": "Pause menu"},
	{"action": "track_quest", "label": "Track the quest just accepted"},
]

const PAD_BUTTONS := ["A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "LB", "RB",
	"D-pad Up", "D-pad Down", "D-pad Left", "D-pad Right", "Misc", "Paddle 1", "Paddle 2",
	"Paddle 3", "Paddle 4", "Touchpad"]
const PAD_AXES := ["Left stick X", "Left stick Y", "Right stick X", "Right stick Y", "LT", "RT"]


static func all_actions() -> Array:
	var out = []
	for r in REBINDABLE:
		out.append(r.action)
		for k in r.get("kb", []):
			out.append(k)
	return out


static func load_bindings() -> void:
	var cfg = ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for action in cfg.get_section_keys("bindings") if cfg.has_section("bindings") else []:
		if not InputMap.has_action(action) or not (action in all_actions()):
			continue
		var evs = cfg.get_value("bindings", action, [])
		if not (evs is Array):
			continue
		InputMap.action_erase_events(action)
		for e in evs:
			if e is InputEvent:
				InputMap.action_add_event(action, e)


static func save_bindings() -> void:
	var cfg = ConfigFile.new()
	for action in all_actions():
		if not InputMap.has_action(action):
			continue
		if _same_events(InputMap.action_get_events(action), default_events(action)):
			continue
		cfg.set_value("bindings", action, InputMap.action_get_events(action))
	cfg.save(PATH)


static func default_events(action: String) -> Array:
	var s = ProjectSettings.get_setting("input/" + action)
	if s is Dictionary and s.has("events"):
		return s["events"]
	return []


static func _same_events(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if describe(a[i]) != describe(b[i]):
			return false
	return true


static func reset_all() -> void:
	for action in all_actions():
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			for e in default_events(action):
				InputMap.action_add_event(action, e)
	save_bindings()


static func is_pad_event(e: InputEvent) -> bool:
	return e is InputEventJoypadButton or e is InputEventJoypadMotion


static func first_event(action: String, pad: bool) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for e in InputMap.action_get_events(action):
		if pad == is_pad_event(e) and (pad or e is InputEventKey or e is InputEventMouseButton):
			return e
	return null


static func joy_axis_of(action: String) -> int:
	if not InputMap.has_action(action):
		return -1
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion:
			return e.axis
	return -1


static func describe(e: InputEvent) -> String:
	if e == null:
		return "—"
	if e is InputEventKey:
		var code = e.physical_keycode if e.physical_keycode != 0 else e.keycode
		if e.physical_keycode != 0 and DisplayServer.get_name() != "headless":
			code = DisplayServer.keyboard_get_keycode_from_physical(e.physical_keycode)
		var s = OS.get_keycode_string(code)
		return s if s != "" else "Key %d" % code
	if e is InputEventMouseButton:
		return ["", "Left mouse", "Right mouse", "Middle mouse", "Wheel up", "Wheel down"][e.button_index] if e.button_index <= 5 else "Mouse %d" % e.button_index
	if e is InputEventJoypadButton:
		return PAD_BUTTONS[e.button_index] if e.button_index < PAD_BUTTONS.size() else "Button %d" % e.button_index
	if e is InputEventJoypadMotion:
		return PAD_AXES[e.axis] if e.axis < PAD_AXES.size() else "Axis %d" % e.axis
	return e.as_text()


## Text for one cell of the Controls tab.
static func describe_cell(row: Dictionary, pad: bool) -> String:
	if row.get("axis", false):
		if pad:
			var ax = joy_axis_of(row.action)
			return PAD_AXES[ax] if ax >= 0 and ax < PAD_AXES.size() else ("Axis %d" % ax if ax >= 0 else "—")
		var kb = row.kb
		var e0 = first_event(kb[0], false)
		var e1 = first_event(kb[1], false)
		if e0 == null and e1 == null:
			# No keys: the mouse flies these two (frontend.gd), left hand stays on W / S / A / D.
			return str({"pitch": "Mouse forward / back", "yaw": "Mouse left / right"}.get(str(row.action), "—"))
		return "%s / %s" % [describe(e0), describe(e1)]
	var e = first_event(row.action, pad)
	var s = describe(e)
	var extra = 0
	for ev in InputMap.action_get_events(row.action):
		if ev != e and is_pad_event(ev) == pad:
			extra += 1
	if extra > 0:
		s += "  +%d" % extra
	return s


## Replace an action's keyboard (pad = false) or gamepad bindings with one
## event. Removes the same input from the other rebindable actions so one
## key never does two things. Returns the labels of actions it was taken from.
static func bind(action: String, pad: bool, ev: InputEvent) -> Array:
	var taken = []
	var clean = _clean(ev)
	for a in all_actions():
		if a == action or not InputMap.has_action(a):
			continue
		for old in InputMap.action_get_events(a):
			if _matches(old, clean):
				InputMap.action_erase_event(a, old)
				taken.append(label_of(a))
	for old in InputMap.action_get_events(action):
		if is_pad_event(old) == pad:
			InputMap.action_erase_event(action, old)
	if action in AXES and clean is InputEventJoypadMotion:
		# Both directions of the axis, like project.godot.
		for v in [-1.0, 1.0]:
			var m = InputEventJoypadMotion.new()
			m.axis = clean.axis
			m.axis_value = v
			m.device = -1
			InputMap.action_add_event(action, m)
	else:
		InputMap.action_add_event(action, clean)
	save_bindings()
	return taken


static func clear(action: String, pad: bool) -> void:
	for old in InputMap.action_get_events(action):
		if is_pad_event(old) == pad:
			InputMap.action_erase_event(action, old)
	save_bindings()


static func label_of(action: String) -> String:
	for r in REBINDABLE:
		if r.action == action:
			return r.label
		if action in r.get("kb", []):
			return r.label
	return action


static func _clean(ev: InputEvent) -> InputEvent:
	if ev is InputEventKey:
		var k = InputEventKey.new()
		k.device = -1
		k.physical_keycode = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		return k
	if ev is InputEventJoypadButton:
		var b = InputEventJoypadButton.new()
		b.button_index = ev.button_index
		b.device = -1
		return b
	if ev is InputEventJoypadMotion:
		var m = InputEventJoypadMotion.new()
		m.axis = ev.axis
		m.axis_value = 1.0 if ev.axis_value >= 0.0 else -1.0
		m.device = -1
		return m
	if ev is InputEventMouseButton:
		var mb = InputEventMouseButton.new()
		mb.device = -1
		mb.button_index = ev.button_index
		return mb
	return ev


static func _matches(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		var ca = a.physical_keycode if a.physical_keycode != 0 else a.keycode
		var cb = b.physical_keycode if b.physical_keycode != 0 else b.keycode
		return ca == cb
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return a.button_index == b.button_index
	if a is InputEventJoypadMotion and b is InputEventJoypadMotion:
		# Trigger axes match on the axis alone; sticks by axis (flight axes
		# use both directions).
		return a.axis == b.axis
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return a.button_index == b.button_index
	return false
