extends CanvasLayer
## The bank window: move crystals between your pockets ("On you",
## drone.inventory["crystals"], dropped where you crash) and the vault
## ("In the vault", drone.inventory["bank"], safe). Shops and repairs spend
## carried crystals first, then the vault, so nothing is ever locked away.
##
## Same look and behaviour as the shop window (shop_panel.gd, whose colours
## and label / box helpers it reuses): the world keeps running, only the
## drone is held and released exactly as it was; Esc / Start are swallowed.
##
## Opened by a bank front (bank_ui.gd in the Candy City, the VAULT button of
## the home hobby shop) with open(drone, title, subtitle).
##
## Controls (keyboard / gamepad / mouse):
##   Up / Down, W / S, D-pad, left stick    select a row
##   Left / Right                           change the amount (hold to speed up)
##   Q / E, LB / RB                         amount -/+ 100
##   PageDown / PageUp                      amount -/+ 1000
##   Enter / Space / A                      confirm ("Deposit all" is the default row)
##   Esc / B / Start                        close
##   Mouse: hover selects, click confirms, the -/+ chips change the amount.

signal closed
signal transaction(kind: String, amount: int)

const ShopPanel = preload("res://features/shop/shop_panel.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

const GOLD := ShopPanel.GOLD
const WHITE := ShopPanel.WHITE
const DIM := ShopPanel.DIM
const FAINT := ShopPanel.FAINT
const GREEN := ShopPanel.GREEN
const RED := ShopPanel.RED
const CYAN := ShopPanel.CYAN
const BG := ShopPanel.BG
const ROW_BG := ShopPanel.ROW_BG
const ROW_SEL := ShopPanel.ROW_SEL
const CRYSTAL := Color(0.55, 0.95, 1.0)

const EXPLAIN := "Crystals in the vault are safe if you crash. Crystals on you drop where you go down."
const EXPLAIN_2 := "Shops and repairs spend what you carry first, then the vault, so you never have to withdraw to buy something."
const STEPS := [-1000, -100, -10, 10, 100, 1000]
const LOG_LINES := 6

## [id, text, section header ("" = none)]
const ROWS := [
	["dep_all", "Deposit all", "DEPOSIT   ·   on you  →  vault"],
	["dep_half", "Deposit half", ""],
	["dep_amt", "Deposit", ""],
	["wd_amt", "Withdraw", "WITHDRAW   ·   vault  →  on you"],
	["wd_half", "Withdraw half", ""],
	["wd_all", "Withdraw all", ""],
	["leave", "Leave the bank", " "],
]

var drone = null
var is_open := false
var sel := 0
var dep_amount := 0
var wd_amount := 0
var log_lines := []     # [[text, color]], newest first
var _held_drone: RigidBody3D = null
var _held_state := {}
var _prev_mouse := Input.MOUSE_MODE_VISIBLE
var _repeat := 0.0
var _repeat_dir := 0
var _h_repeat := 0.0
var _h_dir := 0
var _h_count := 0
var _status := ""
var _status_color := DIM
var _opened_frames := 0
var _keys_prev := {}
## Up / down in the list. The D-pad and the arrow keys always count. The left
## stick (which is also the throttle) only counts once it has been back to
## the middle since the menu opened: hovering at a counter holds it up.
var _stick_armed := false
func _nav_dir() -> int:
	var up = Input.is_key_pressed(KEY_UP)
	var down = Input.is_key_pressed(KEY_DOWN)
	var stick := 0.0
	for dev in Input.get_connected_joypads():
		up = up or Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP)
		down = down or Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN)
		var v = Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
		if absf(v) > absf(stick):
			stick = v
	if up != down:
		return -1 if up else 1
	if not _stick_armed:
		if absf(stick) < 0.25 and not _held(["ui_up", "menu_up", "ui_down", "menu_down"]):
			_stick_armed = true
		return 0
	if _held(["ui_up", "menu_up"]):
		return -1
	if _held(["ui_down", "menu_down"]):
		return 1
	return 0


var _joy_prev := {}
var _shown := [-1, -1]   # the balances on screen

var root: Control
var title_label: Label
var subtitle_label: Label
var carried_label: Label
var bank_label: Label
var total_label: Label
var preview_label: Label
var status_label: Label
var hint_label: Label
var log_box: VBoxContainer
var _row_ui := []       # per row: {panel, name, right, amount (or null)}


## The one bank window of the scene tree (made under `host` if there is none
## yet). `sell_stream` is the "ka-ching" the shops use.
static func ensure(host: Node, sell_stream: AudioStream = null) -> CanvasLayer:
	var p = host.get_tree().get_first_node_in_group("bank_panel")
	if p == null:
		p = load("res://features/shop/bank_panel.gd").new()
		p.name = "bank_panel"
		host.add_child(p)
	if sell_stream != null and p.get_node_or_null("sell") == null:
		var s = AudioStreamPlayer.new()
		s.name = "sell"
		s.stream = sell_stream
		s.process_mode = Node.PROCESS_MODE_ALWAYS
		p.add_child(s)
	return p


func _ready() -> void:
	add_to_group("bank_panel")
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	var deny = AudioStreamPlayer.new()
	deny.name = "deny"
	deny.stream = _tone([196.0, 147.0], 0.07)
	deny.volume_db = -8.0
	add_child(deny)
	root.visible = false
	set_process(false)


# --- Balances and transfers -----------------------------------------------------------

func carried() -> int:
	return maxi(int(drone.inventory.get("crystals", 0)), 0) if drone else 0


func banked() -> int:
	return maxi(int(drone.inventory.get("bank", 0)), 0) if drone else 0


## Moves up to `amount` carried crystals into the vault and saves. Returns
## how many actually moved (never more than you carry, never negative).
func deposit(amount: int) -> int:
	if drone == null:
		return 0
	var c = carried()
	var n = clampi(amount, 0, c)
	if n <= 0:
		_say("You are not carrying any crystals." if c <= 0 else "Pick an amount first (Left / Right).", RED)
		_play("deny")
		return 0
	drone.inventory["crystals"] = c - n
	drone.inventory["bank"] = banked() + n
	_done("deposit", n, "Deposited %s. Safe in the vault." % _n(n), "+ %s  into the vault" % _n(n), GREEN)
	return n


## Moves up to `amount` crystals from the vault to your pockets and saves.
func withdraw(amount: int) -> int:
	if drone == null:
		return 0
	var b = banked()
	var n = clampi(amount, 0, b)
	if n <= 0:
		_say("The vault is empty." if b <= 0 else "Pick an amount first (Left / Right).", RED)
		_play("deny")
		return 0
	drone.inventory["bank"] = b - n
	drone.inventory["crystals"] = carried() + n
	_done("withdraw", n, "Withdrew %s. Careful out there: they drop if you crash." % _n(n), "- %s  out of the vault" % _n(n), GOLD)
	return n


func _done(kind: String, n: int, say: String, line: String, color: Color) -> void:
	if drone.has_method("save_game"):
		drone.save_game()
	log_lines.push_front(["%s     (on you %s  ·  vault %s)" % [line, _n(carried()), _n(banked())], color])
	if log_lines.size() > LOG_LINES:
		log_lines.resize(LOG_LINES)
	_say(say, GREEN)
	_play("sell")
	transaction.emit(kind, n)


func _play(which: String) -> void:
	var s = get_node_or_null(which)
	if s and s.stream:
		s.play()


func _say(text: String, color: Color) -> void:
	_status = text
	_status_color = color


static func _n(v: int) -> String:
	var s = str(absi(v))
	var out = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out


# --- Open / close ---------------------------------------------------------------------

func open(p_drone, title := "CRYSTAL BANK", subtitle := "") -> void:
	drone = p_drone
	if drone == null or not (drone.get("inventory") is Dictionary):
		return
	title_label.text = title
	subtitle_label.text = subtitle
	subtitle_label.visible = subtitle != ""
	if not is_open:
		_prev_mouse = Input.mouse_mode
		_hold_drone(drone)
	is_open = true
	root.visible = true
	_status = ""
	_opened_frames = 0
	_stick_armed = false
	_repeat_dir = 0
	_h_dir = 0
	sel = 0   # "Deposit all": one press does the common thing
	dep_amount = mini(100, carried())
	wd_amount = mini(100, banked())
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_process(true)
	_refresh()


func close() -> void:
	if not is_open:
		return
	is_open = false
	root.visible = false
	set_process(false)
	_release_drone()
	Input.mouse_mode = _prev_mouse if _prev_mouse != Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_VISIBLE
	closed.emit()


## Freeze the drone where it is, exactly as the shop window does.
func _hold_drone(d) -> void:
	if d == null or not is_instance_valid(d) or not (d is RigidBody3D):
		return
	_held_drone = d
	_held_state = {"v": d.linear_velocity, "w": d.angular_velocity, "freeze": d.freeze, "mode": d.process_mode,
		"axes": [d.get("axis_throttle"), d.get("axis_yaw"), d.get("axis_pitch"), d.get("axis_roll")]}
	d.process_mode = Node.PROCESS_MODE_DISABLED
	d.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	d.freeze = true


func _release_drone() -> void:
	var d = _held_drone
	_held_drone = null
	if d == null or not is_instance_valid(d):
		return
	d.freeze = _held_state.freeze
	d.process_mode = _held_state.mode
	d.linear_velocity = _held_state.v
	d.angular_velocity = _held_state.w
	if d.get("last_velocity") != null:
		d.last_velocity = _held_state.v  # no "crash" from the freeze in figure_damage()
	# Joypad axes only send events when they move: keep the last ones.
	var names = ["axis_throttle", "axis_yaw", "axis_pitch", "axis_roll"]
	for i in names.size():
		if _held_state.axes[i] != null:
			d.set(names[i], _held_state.axes[i])


# --- Input ----------------------------------------------------------------------------

## Swallow buttons while open so the pause menu (Esc / Start) and nothing
## else reacts. Navigation itself is polled in _process.
func _input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _just(actions: Array) -> bool:
	for a in actions:
		if InputMap.has_action(a) and Input.is_action_just_pressed(a):
			return true
	return false


func _held(actions: Array) -> bool:
	for a in actions:
		if InputMap.has_action(a) and Input.is_action_pressed(a):
			return true
	return false


func _key_just(k: int) -> bool:
	var now = Input.is_key_pressed(k)
	var was = _keys_prev.get(k, false)
	_keys_prev[k] = now
	return now and not was


func _joy_just(b: int) -> bool:
	var now = false
	for dev in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(dev, b):
			now = true
	var was = _joy_prev.get(b, false)
	_joy_prev[b] = now
	return now and not was


func _process(delta: float) -> void:
	if not is_open:
		return
	if drone == null or not is_instance_valid(drone):
		close()
		return
	_opened_frames += 1
	# The world keeps running: a reward can land while the window is up.
	if carried() != _shown[0] or banked() != _shown[1]:
		_refresh()
	# Poll every edge detector once per frame (they keep their own state).
	var less = _key_just(KEY_Q) or _joy_just(JOY_BUTTON_LEFT_SHOULDER)
	var more = _key_just(KEY_E) or _joy_just(JOY_BUTTON_RIGHT_SHOULDER)
	var pg_dn = _key_just(KEY_PAGEDOWN)
	var pg_up = _key_just(KEY_PAGEUP)
	if _opened_frames < 3:
		return  # the press that opened us is not a "deposit"
	if _just(["ui_cancel", "menu_close", "pause"]):
		close()
		return
	var dir = _nav_dir()
	if dir != 0:
		if dir != _repeat_dir:
			_repeat_dir = dir
			_repeat = 0.38
			_move(dir)
		else:
			_repeat -= delta
			if _repeat <= 0.0:
				_repeat = 0.09
				_move(dir)
	else:
		_repeat_dir = 0
	# Left / right: the amount of the selected row. Holding speeds up
	# (10s, then 100s, then 1000s).
	var h = 0
	if _held(["ui_left", "menu_back"]):
		h = -1
	elif _held(["ui_right", "menu_next"]):
		h = 1
	if h != 0:
		if h != _h_dir:
			_h_dir = h
			_h_count = 0
			_h_repeat = 0.38
			_adjust(h * 10)
		else:
			_h_repeat -= delta
			if _h_repeat <= 0.0:
				_h_repeat = 0.07
				_h_count += 1
				_adjust(h * (10 if _h_count < 10 else (100 if _h_count < 28 else 1000)))
	else:
		_h_dir = 0
	if less:
		_adjust(-100)
	if more:
		_adjust(100)
	if pg_dn:
		_adjust(-1000)
	if pg_up:
		_adjust(1000)
	if _just(["ui_accept", "menu_select"]):
		_activate()


func _move(dir: int) -> void:
	sel = wrapi(sel + dir, 0, ROWS.size())
	_status = ""
	_refresh()


## Changes the amount of the selected row (only the two amount rows have one).
func _adjust(delta: int) -> void:
	match ROWS[sel][0]:
		"dep_amt":
			dep_amount = clampi(dep_amount + delta, 0, carried())
		"wd_amt":
			wd_amount = clampi(wd_amount + delta, 0, banked())
		_:
			return
	_status = ""
	_refresh()


func _activate() -> void:
	match ROWS[sel][0]:
		"dep_all":
			deposit(carried())
		"dep_half":
			deposit((carried() + 1) / 2)
		"dep_amt":
			deposit(dep_amount)
		"wd_amt":
			withdraw(wd_amount)
		"wd_half":
			withdraw((banked() + 1) / 2)
		"wd_all":
			withdraw(banked())
		"leave":
			close()
			return
	_refresh()


## What activating row `i` would move: positive into the vault, negative out.
func _row_delta(i: int) -> int:
	match ROWS[i][0]:
		"dep_all":
			return carried()
		"dep_half":
			return (carried() + 1) / 2
		"dep_amt":
			return mini(dep_amount, carried())
		"wd_amt":
			return -mini(wd_amount, banked())
		"wd_half":
			return -((banked() + 1) / 2)
		"wd_all":
			return -banked()
	return 0


func _on_row_input(event: InputEvent, i: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		sel = i
		_activate()


func _on_row_hover(i: int) -> void:
	if is_open and sel != i:
		sel = i
		_status = ""
		_refresh()


func _on_chip_input(event: InputEvent, i: int, delta: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		sel = i
		_adjust(delta)
		root.get_viewport().set_input_as_handled()


# --- Content --------------------------------------------------------------------------

func _refresh() -> void:
	if drone == null:
		return
	var c = carried()
	var b = banked()
	_shown = [c, b]
	dep_amount = clampi(dep_amount, 0, c)
	wd_amount = clampi(wd_amount, 0, b)
	carried_label.text = _n(c)
	bank_label.text = _n(b)
	total_label.text = "%s crystals to spend in total" % _n(c + b)
	for i in ROWS.size():
		var ui = _row_ui[i]
		var on = i == sel
		var d = _row_delta(i)
		var id: String = ROWS[i][0]
		ui.panel.add_theme_stylebox_override("panel", ShopPanel._box(ROW_SEL if on else ROW_BG, 6, 14, 8))
		var live = d != 0 or id == "leave"
		ui.name.label_settings.font_color = (WHITE if on else DIM) if live else FAINT
		if ui.amount != null:
			var amt = dep_amount if id == "dep_amt" else wd_amount
			var cap = c if id == "dep_amt" else b
			ui.amount.text = _n(amt)
			ui.amount.label_settings.font_color = GOLD if amt > 0 else FAINT
			ui.right.text = "all of it" if (amt == cap and cap > 0) else ("of %s" % _n(cap))
			ui.right.label_settings.font_color = FAINT
		elif id == "leave":
			ui.right.text = ""
		else:
			ui.right.text = ("+ %s" % _n(d)) if d > 0 else (("- %s" % _n(-d)) if d < 0 else "nothing to move")
			ui.right.label_settings.font_color = (CRYSTAL if d > 0 else GOLD) if d != 0 else FAINT
	var d_sel = _row_delta(sel)
	if d_sel != 0:
		preview_label.text = "After this:   on you %s   ·   in the vault %s" % [_n(c - d_sel), _n(b + d_sel)]
	elif ROWS[sel][0] == "leave":
		preview_label.text = "Back to flying."
	else:
		preview_label.text = "Nothing to move with this one."
	for ch in log_box.get_children():
		log_box.remove_child(ch)
		ch.queue_free()
	if log_lines.is_empty():
		var l = ShopPanel._label(18, FAINT)
		l.text = "No transactions yet this visit."
		log_box.add_child(l)
	for i in log_lines.size():
		var l = ShopPanel._label(18, log_lines[i][1] if i == 0 else FAINT)
		l.text = log_lines[i][0]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		log_box.add_child(l)
	status_label.text = _status
	status_label.label_settings.font_color = _status_color
	if Prompts.using_pad():
		hint_label.text = "D-pad  select    ◀ ▶  LB RB  amount    (A)  confirm    (B)  back"
	else:
		hint_label.text = "▲▼  select    ◀ ▶  Q E  amount    Enter  confirm    Esc  back"


# --- Building the UI ------------------------------------------------------------------

func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	var panel = PanelContainer.new()
	var sb = ShopPanel._box(BG, 14, 28, 22)
	sb.border_color = Color(1.0, 0.82, 0.3, 0.55)
	sb.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", sb)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -700
	panel.offset_right = 700
	panel.offset_top = -430
	panel.offset_bottom = 430
	root.add_child(panel)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	# Header: title on the left, spendable total on the right.
	var head = HBoxContainer.new()
	v.add_child(head)
	var tbox = VBoxContainer.new()
	tbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tbox.add_theme_constant_override("separation", 0)
	head.add_child(tbox)
	title_label = ShopPanel._label(40, GOLD, 6)
	tbox.add_child(title_label)
	subtitle_label = ShopPanel._label(20, FAINT)
	tbox.add_child(subtitle_label)
	total_label = ShopPanel._label(22, FAINT)
	total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	total_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(total_label)

	# The two balances.
	var cards = HBoxContainer.new()
	cards.add_theme_constant_override("separation", 16)
	v.add_child(cards)
	carried_label = _card(cards, "ON YOU", "dropped where you crash", CRYSTAL, _draw_crystal)
	var arrow = ShopPanel._label(40, FAINT)
	arrow.text = "⇄"
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cards.add_child(arrow)
	bank_label = _card(cards, "IN THE VAULT", "safe, and still spendable in every shop", GOLD, _draw_vault)
	var explain = ShopPanel._label(20, DIM)
	explain.text = EXPLAIN
	explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(explain)
	v.add_child(HSeparator.new())

	# Body: the rows on the left, what-it-does and the log on the right.
	var body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	v.add_child(body)
	var list = VBoxContainer.new()
	list.custom_minimum_size.x = 800
	list.add_theme_constant_override("separation", 6)
	body.add_child(list)
	for i in ROWS.size():
		var head_text: String = ROWS[i][2]
		if head_text.strip_edges() != "":
			var hl = ShopPanel._label(20, CYAN)
			hl.text = head_text
			list.add_child(hl)
		elif head_text != "":
			var gap = Control.new()
			gap.custom_minimum_size.y = 8
			list.add_child(gap)
		list.add_child(_row(i))

	var side = PanelContainer.new()
	side.add_theme_stylebox_override("panel", ShopPanel._box(Color(1, 1, 1, 0.05), 10, 20, 16))
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(side)
	var sv = VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	side.add_child(sv)
	preview_label = ShopPanel._label(21, GREEN)
	preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_label.custom_minimum_size.y = 58
	sv.add_child(preview_label)
	var ex2 = ShopPanel._label(18, DIM)
	ex2.text = EXPLAIN_2
	ex2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(ex2)
	sv.add_child(HSeparator.new())
	var lh = ShopPanel._label(18, CYAN)
	lh.text = "RECENT TRANSACTIONS"
	sv.add_child(lh)
	log_box = VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 4)
	sv.add_child(log_box)

	# Footer
	v.add_child(HSeparator.new())
	var foot = HBoxContainer.new()
	v.add_child(foot)
	status_label = ShopPanel._label(22, DIM)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(status_label)
	hint_label = ShopPanel._label(18, FAINT)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	foot.add_child(hint_label)


## One balance card (icon, caption, big number, small note). Returns the number label.
func _card(parent: Control, caption: String, note: String, color: Color, painter: Callable) -> Label:
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", ShopPanel._box(Color(1, 1, 1, 0.05), 10, 20, 12))
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(pc)
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	pc.add_child(h)
	var icon = Control.new()
	icon.custom_minimum_size = Vector2(64, 64)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(painter.bind(icon))
	h.add_child(icon)
	var tv = VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(tv)
	var cap = ShopPanel._label(20, color)
	cap.text = caption
	tv.add_child(cap)
	var num = ShopPanel._label(46, color, 6)
	num.text = "0"
	tv.add_child(num)
	var nl = ShopPanel._label(17, FAINT)
	nl.text = note
	tv.add_child(nl)
	return num


func _row(i: int) -> PanelContainer:
	var id: String = ROWS[i][0]
	var row = PanelContainer.new()
	row.add_theme_stylebox_override("panel", ShopPanel._box(ROW_BG, 6, 14, 8))
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.gui_input.connect(_on_row_input.bind(i))
	row.mouse_entered.connect(_on_row_hover.bind(i))
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	var name_l = ShopPanel._label(24, DIM)
	name_l.text = ROWS[i][1]
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(name_l)
	var amount_l: Label = null
	if id == "dep_amt" or id == "wd_amt":
		for s in STEPS:
			if s > 0 and amount_l == null:
				amount_l = ShopPanel._label(26, GOLD, 5)
				amount_l.custom_minimum_size.x = 110
				amount_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				h.add_child(amount_l)
			var chip = PanelContainer.new()
			chip.add_theme_stylebox_override("panel", ShopPanel._box(Color(1, 1, 1, 0.09), 5, 8, 2))
			chip.mouse_filter = Control.MOUSE_FILTER_STOP
			chip.gui_input.connect(_on_chip_input.bind(i, s))
			chip.mouse_entered.connect(_on_row_hover.bind(i))
			var cl = ShopPanel._label(18, DIM)
			cl.text = ("+%d" % s) if s > 0 else ("−%d" % -s)
			chip.add_child(cl)
			h.add_child(chip)
	var right = ShopPanel._label(22, GOLD)
	right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.custom_minimum_size.x = 130 if amount_l != null else 0
	h.add_child(right)
	_row_ui.append({"panel": row, "name": name_l, "right": right, "amount": amount_l})
	return row


func _draw_crystal(c: Control) -> void:
	var s = c.size
	var m = s * 0.5
	var top = Vector2(m.x, 2)
	var bot = Vector2(m.x, s.y - 2)
	var l = Vector2(s.x * 0.16, s.y * 0.38)
	var r = Vector2(s.x * 0.84, s.y * 0.38)
	c.draw_colored_polygon(PackedVector2Array([top, r, bot, l]), Color(0.25, 0.7, 0.9))
	c.draw_colored_polygon(PackedVector2Array([top, r, Vector2(m.x, s.y * 0.38)]), Color(0.75, 0.98, 1.0))
	c.draw_colored_polygon(PackedVector2Array([top, Vector2(m.x, s.y * 0.38), l]), Color(0.5, 0.9, 1.0))
	c.draw_colored_polygon(PackedVector2Array([Vector2(m.x, s.y * 0.38), r, bot]), Color(0.35, 0.8, 0.95))
	c.draw_polyline(PackedVector2Array([top, r, bot, l, top]), Color(0.9, 1.0, 1.0, 0.9), 2.0, true)


func _draw_vault(c: Control) -> void:
	var s = c.size
	var m = s * 0.5
	var door = StyleBoxFlat.new()
	door.bg_color = Color(0.45, 0.34, 0.1)
	door.border_color = GOLD
	door.set_border_width_all(3)
	door.set_corner_radius_all(9)
	c.draw_style_box(door, Rect2(Vector2(3, 3), s - Vector2(6, 6)))
	c.draw_circle(m, s.x * 0.27, Color(0.2, 0.15, 0.05))
	c.draw_arc(m, s.x * 0.27, 0.0, TAU, 32, GOLD, 3.0, true)
	for k in 3:
		var a = k * PI / 3.0
		var d = Vector2(cos(a), sin(a)) * s.x * 0.2
		c.draw_line(m - d, m + d, GOLD, 3.0, true)
	c.draw_circle(m, s.x * 0.07, Color(1.0, 0.93, 0.6))
	for y in [0.3, 0.7]:
		c.draw_rect(Rect2(Vector2(s.x - 7, s.y * y - 4), Vector2(5, 8)), GOLD)


## A short two-note blip (the "can't do that" sound).
func _tone(notes: Array, note_len: float) -> AudioStreamWAV:
	var rate = 22050
	var data = PackedByteArray()
	for f in notes:
		var n = int(rate * note_len)
		for i in n:
			var t = float(i) / rate
			var env = minf(1.0, minf(i, n - i) / (rate * 0.008))
			var sample = (sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.0 * t)) * 0.4 * env
			var s16 = int(clampf(sample, -1.0, 1.0) * 32767.0)
			data.append(s16 & 0xFF)
			data.append((s16 >> 8) & 0xFF)
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w
