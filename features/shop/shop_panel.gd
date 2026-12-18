extends CanvasLayer
## The shop window: UPGRADES (permanent perks and gear, plus consumables),
## PARTS (buy swappable hardware: props, motors, batteries, frames, shield
## generators) and LOADOUT (fit the parts you own), with a live flight-stats
## panel computed by features/parts/loadout.gd from the same formulas the
## flight model uses.
##
## Opened by a shop front (hobby_shop.gd at home, shop_ui.gd in the Sky City)
## with open(catalog, loadout, title, subtitle). The world keeps running
## while it is up (campaign signal, weather, missions...): only the drone is
## held - frozen in place with its processing off, so it neither falls,
## drains, fires nor reads the sticks - and released exactly as it was
## (velocity, stick axes) on close. The tree is never paused, so this can't
## fight the pause menu; Esc / Start are swallowed while the panel is up.
##
## Controls (keyboard / gamepad / mouse):
##   Up / Down, W / S, D-pad, left stick   select
##   Left / Right, Tab, LB / RB             switch tab
##   Enter / Space / A                      buy or equip
##   Esc / B / Start                        close
##   V / Y                                  the vault (where the shop has one)

signal closed
## The VAULT button (Y / V), only while a shop front enabled it for this visit
## with set_vault_enabled(true): the home hobby shop opens bank_panel.gd.
signal vault_requested

const Parts = preload("res://features/parts/parts_data.gd")

const GOLD := Color(1.0, 0.82, 0.3)
const WHITE := Color(1, 1, 1)
const DIM := Color(0.8, 0.84, 0.88)
const FAINT := Color(0.58, 0.63, 0.68)
const GREEN := Color(0.4, 1.0, 0.55)
const AMBER := Color(1.0, 0.75, 0.25)
const RED := Color(1.0, 0.4, 0.32)
const CYAN := Color(0.45, 0.85, 1.0)
const BG := Color(0.03, 0.05, 0.08, 0.94)
const ROW_BG := Color(1, 1, 1, 0.04)
const ROW_SEL := Color(1.0, 0.82, 0.3, 0.2)

const QuestData = preload("res://features/quests/quest_data.gd")
const TABS := ["UPGRADES", "PARTS", "LOADOUT"]
## One line under the tabs saying what each one is for.
const TAB_HINTS := [
	"Permanent perks and gear: video, antenna, guns. Plus spares and repairs.",
	"Swappable hardware: props, motors, batteries, frames, shield generators. Buy here, fit in LOADOUT.",
	"Fit the parts you own (they show on your whoop), your bearings and other side-story kit, and your LEDs (at the bottom). Faster builds lean further, at the cost of flight time.",
]
## Side-story perks (quest_data.gd PERKS) are listed in LOADOUT after this
## part slot (any other: after the last part, before the LEDs).
const PERK_AFTER := {"bearings": "motors", "cell_lining": "battery", "charger": "battery"}

## [label, stats key, format, higher is better]
const STAT_ROWS := [
	["Thrust / weight", "twr", "ratio", true],
	["Hover throttle", "hover_throttle", "pct", false],
	["Top speed (level)", "top_speed", "speed", true],
	["Max lean (angle mode)", "level_tilt", "deg", true],
	["Climb rate", "climb", "speed", true],
	["Flight time (hover)", "flight_time", "time", true],
	["Power capacity", "capacity", "int", true],
	["Hover power draw", "hover_draw", "draw", false],
	["Motor spool-up", "spool_ms", "ms", false],
	["Weight", "weight_pct", "pct100", false],
	["Thrust / weight, empty pack", "twr_empty", "ratio", true],
	["Crash protection", "crash_protect", "pct", true],
	["Prop wear", "prop_wear", "pct", false],
]

var catalog = null
var loadout = null
var tab := 0
var sel := 0
var rows := []         # [{kind, id, ...}] selectable rows of the current tab
var is_open := false
var _held_drone: RigidBody3D = null
var _held_state := {}
var _prev_mouse := Input.MOUSE_MODE_VISIBLE
var _repeat := 0.0
var _repeat_dir := 0
var _lock_key := ""
var _lock_until := 0
var _status := ""
var _status_color := DIM
var _opened_frames := 0
var vault_enabled := false
var vault_chip: PanelContainer

var root: Control
var title_label: Label
var subtitle_label: Label
var crystals_label: Label
var tab_labels := []
var tier_label: Label
var list_box: VBoxContainer
var scroll: ScrollContainer
var detail_name: Label
var detail_desc: Label
var detail_trade: Label
var detail_action: Label
var stats_grid: GridContainer
var stats_head: Label
var status_label: Label
var _row_controls := []


func _ready() -> void:
	add_to_group("shop_panel")
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	root.visible = false
	set_process(false)


# --- Open / close -------------------------------------------------------------------

func open(p_catalog, p_loadout, title := "UMPQUA HOBBY & DRONE", subtitle := "") -> void:
	catalog = p_catalog
	loadout = p_loadout
	title_label.text = title
	subtitle_label.text = subtitle
	subtitle_label.visible = subtitle != ""
	if not is_open:
		_prev_mouse = Input.mouse_mode
		_hold_drone(catalog.drone if catalog else null)
	is_open = true
	root.visible = true
	_status = ""
	_opened_frames = 0
	_stick_armed = false
	sel = 0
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
	set_vault_enabled(false)
	Input.mouse_mode = _prev_mouse if _prev_mouse != Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_VISIBLE
	closed.emit()


## Call after open(): shows the VAULT button for this visit (close() clears it).
func set_vault_enabled(on: bool) -> void:
	vault_enabled = on
	if vault_chip:
		vault_chip.visible = on


## Freeze the drone where it is (hovering at a counter or sitting on a mat).
func _hold_drone(d) -> void:
	if d == null or not is_instance_valid(d):
		return
	_held_drone = d
	_held_state = {"v": d.linear_velocity, "w": d.angular_velocity, "freeze": d.freeze, "mode": d.process_mode,
		"axes": [d.axis_throttle, d.axis_yaw, d.axis_pitch, d.axis_roll]}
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
	d.last_velocity = _held_state.v  # no "crash" from the freeze in figure_damage()
	# Joypad axes only send events when they move: keep the last ones.
	d.axis_throttle = _held_state.axes[0]
	d.axis_yaw = _held_state.axes[1]
	d.axis_pitch = _held_state.axes[2]
	d.axis_roll = _held_state.axes[3]


# --- Input ----------------------------------------------------------------------------

## Swallow buttons while open so the pause menu (Esc / Start) and nothing
## else reacts. Navigation itself is polled in _process (joystick axes
## behave there too).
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


func _process(delta: float) -> void:
	if not is_open:
		return
	_opened_frames += 1
	if _opened_frames < 3:
		return  # the press that opened us is not a "buy"
	if _just(["ui_cancel", "menu_close", "pause"]):
		close()
		return
	# Poll every edge detector once per frame (they keep their own state).
	var tab_key = _key_just(KEY_TAB)
	var shift = Input.is_key_pressed(KEY_SHIFT)
	var q_key = _key_just(KEY_Q)
	var lb = _joy_just(JOY_BUTTON_LEFT_SHOULDER)
	var rb = _joy_just(JOY_BUTTON_RIGHT_SHOULDER)
	var vault = _key_just(KEY_V) or _joy_just(JOY_BUTTON_Y)
	if vault and vault_enabled:
		vault_requested.emit()
		return
	if _just(["ui_left", "menu_back"]) or q_key or lb or (tab_key and shift):
		_set_tab(tab - 1)
	elif _just(["ui_right", "menu_next"]) or (tab_key and not shift) or rb:
		_set_tab(tab + 1)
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
	if _just(["ui_accept", "menu_select"]):
		_activate()


var _keys_prev := {}
func _key_just(k: int) -> bool:
	var now = Input.is_key_pressed(k)
	var was = _keys_prev.get(k, false)
	_keys_prev[k] = now
	return now and not was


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
func _joy_just(b: int) -> bool:
	var now = false
	for dev in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(dev, b):
			now = true
	var was = _joy_prev.get(b, false)
	_joy_prev[b] = now
	return now and not was


func _set_tab(t: int) -> void:
	tab = wrapi(t, 0, TABS.size())
	sel = 0
	_status = ""
	_refresh()


func _move(dir: int) -> void:
	if rows.is_empty():
		return
	sel = wrapi(sel + dir, 0, rows.size())
	_refresh(false)


func _activate() -> void:
	if rows.is_empty() or sel >= rows.size():
		return
	var r = rows[sel]
	# A one-time unlock leaves the list when bought and the highlight lands on
	# the next row: a quick second press must not buy that one too.
	if Time.get_ticks_msec() < _lock_until and not (r.kind == "item" and str(r.entry.key) == _lock_key):
		return
	match r.kind:
		"item":
			var e = r.entry
			if not e.can_buy:
				_say(e.reason, RED)
			else:
				var msg = catalog.buy(e.key)
				if msg != "":
					_say(msg, GREEN)
					_play_sell()
					_lock_key = str(e.key)
					_lock_until = Time.get_ticks_msec() + 700
		"led":
			var q = _quests()
			if q and q.set_led(r.id):
				_say("LEDs: %s." % q.led_name(r.id), GREEN)
		"perk":
			var q = _quests()
			if _perk_fitted(r):
				_say("Already fitted.", DIM)
			elif q and q.fit_perk(r.pslot, r.id):
				_say("Fitted %s." % _perk_name(r), GREEN)
		"part":
			var id: String = r.id
			if loadout.owns(id):
				if loadout.equipped(id):
					_say("Already fitted.", DIM)
				else:
					var why = loadout.equip(id)
					if why == "":
						_say("Fitted %s." % Parts.get_part(id).name, GREEN)
					else:
						_say(why, RED)
			else:
				var why = catalog.buy_part(id, loadout)
				if why == "":
					_play_sell()
					# New parts are fitted straight away (if the build can carry them).
					var fit = loadout.equip_problem(id)
					if fit == "" and loadout.equip(id) == "":
						_say("Bought and fitted %s. Swap back any time in LOADOUT." % Parts.get_part(id).name, GREEN)
					else:
						_say("Bought %s (not fitted). %s" % [Parts.get_part(id).name, fit], AMBER)
				else:
					_say(why, RED)
	_refresh(false)


func _say(text: String, color: Color) -> void:
	_status = text
	_status_color = color


func _play_sell() -> void:
	var s = get_node_or_null("sell")
	if s and s.stream:
		s.play()


# --- Content --------------------------------------------------------------------------

func _refresh(rebuild := true) -> void:
	if catalog == null:
		return
	var carried = int(catalog.drone.inventory.get("crystals", 0))
	var bank = int(catalog.drone.inventory.get("bank", 0))
	crystals_label.text = "%d crystals" % (carried + bank)
	if bank > 0:
		crystals_label.text += "   (%d carried + %d banked)" % [carried, bank]
	for i in tab_labels.size():
		var l: Label = tab_labels[i]
		l.label_settings.font_color = GOLD if i == tab else FAINT
		(l.get_parent() as PanelContainer).add_theme_stylebox_override("panel", _box(ROW_SEL if i == tab else Color(0, 0, 0, 0), 6, 14, 6))
	var gv = catalog.garage_value(loadout)
	var next_tier = -1
	for t in range(1, Parts.TIER_GARAGE.size()):
		if gv < Parts.TIER_GARAGE[t]:
			next_tier = t
			break
	tier_label.text = "Garage value %d" % gv
	if next_tier > 0:
		tier_label.text += "   ·   Tier %d parts unlock at %d" % [next_tier, Parts.TIER_GARAGE[next_tier]]
	else:
		tier_label.text += "   ·   All parts unlocked"
	_collect_rows()
	sel = clampi(sel, 0, maxi(rows.size() - 1, 0))
	_build_list()
	_update_detail()
	status_label.text = _status
	status_label.label_settings.font_color = _status_color


func _collect_rows() -> void:
	rows = []
	match tab:
		0:
			for e in catalog.entries():
				rows.append({"kind": "item", "entry": e})
		1:
			for slot in Parts.SLOTS:
				for id in Parts.parts_in_slot(slot):
					if Parts.is_stock(id):
						continue
					var only = str(Parts.get_part(id).get("only", ""))
					if only != "" and not (only in catalog.shop_tags) and not loadout.owns(id):
						continue
					rows.append({"kind": "part", "id": id, "slot": slot})
		2:
			var q = _quests()
			var perk_slots: Array = q.perk_slots() if q and q.has_method("perk_slots") else []
			var placed := {}
			for slot in Parts.SLOTS:
				for id in Parts.parts_in_slot(slot):
					if loadout.owns(id):
						rows.append({"kind": "part", "id": id, "slot": slot})
				for ps in perk_slots:
					if str(PERK_AFTER.get(ps.slot, "")) == slot:
						_perk_rows(ps)
						placed[ps.slot] = true
			for ps in perk_slots:
				if not placed.has(ps.slot):
					_perk_rows(ps)
			if q:
				for id in q.led_options():
					rows.append({"kind": "led", "id": id, "slot": "leds"})


## One perk slot: the stock row, then each perk earned for it.
func _perk_rows(ps: Dictionary) -> void:
	rows.append({"kind": "perk", "id": "", "slot": "perk_" + str(ps.slot), "pslot": str(ps.slot), "ps": ps})
	for id in ps.perks:
		rows.append({"kind": "perk", "id": str(id), "slot": "perk_" + str(ps.slot), "pslot": str(ps.slot), "ps": ps})


func _perk_fitted(r: Dictionary) -> bool:
	var q = _quests()
	if q == null:
		return false
	if r.id != "":
		return q.perk_fitted(r.id)
	for id in r.ps.perks:
		if q.perk_fitted(str(id)):
			return false
	return true


func _perk_name(r: Dictionary) -> String:
	return str(r.ps.stock) if r.id == "" else str(QuestData.PERKS[r.id].name)


## features/quests owns the LED kits (state, saving, the light itself).
func _quests():
	var q = get_tree().get_first_node_in_group("quests") if is_inside_tree() else null
	return q if q and q.get("started") and q.has_method("set_led") else null


func _build_list() -> void:
	for c in list_box.get_children():
		list_box.remove_child(c)
		c.queue_free()
	_row_controls.clear()
	var hint = _label(18, FAINT)
	hint.text = TAB_HINTS[tab]
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list_box.add_child(hint)
	if rows.is_empty():
		var l = _label(22, FAINT)
		l.text = "Nothing on the shelf right now." if tab == 0 else "No parts yet."
		list_box.add_child(l)
		return
	var last_slot = ""
	for i in rows.size():
		var r = rows[i]
		if r.kind == "led" and r.slot != last_slot:
			last_slot = r.slot
			var hl = _label(20, CYAN)
			hl.text = "LEDS   ·   fitted: " + _quests().led_name(_quests().current_led())
			list_box.add_child(hl)
		if r.kind == "perk" and r.slot != last_slot:
			last_slot = r.slot
			var hp = _label(20, CYAN)
			var fitted_name = str(r.ps.stock)
			for pid in r.ps.perks:
				if _quests().perk_fitted(str(pid)):
					fitted_name = str(QuestData.PERKS[pid].name)
			hp.text = str(r.ps.name).to_upper() + "   ·   fitted: " + fitted_name
			list_box.add_child(hp)
		if r.kind == "part" and r.slot != last_slot:
			last_slot = r.slot
			var h = _label(20, CYAN)
			h.text = Parts.SLOT_NAMES[r.slot].to_upper()
			if tab == 2:
				h.text += "   ·   fitted: " + Parts.get_part(loadout.get_loadout()[r.slot]).name
			list_box.add_child(h)
		var row = PanelContainer.new()
		row.add_theme_stylebox_override("panel", _box(ROW_SEL if i == sel else ROW_BG, 6, 14, 8))
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.gui_input.connect(_on_row_input.bind(i))
		var h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		row.add_child(h)
		var name_l = _label(24, WHITE if i == sel else DIM)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var right = _label(22, GOLD)
		right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if r.kind == "item":
			var e = r.entry
			name_l.text = e.name + (("   " + e.level_text) if e.level_text != "" else "")
			right.text = "%d" % e.price
			right.label_settings.font_color = GOLD if e.can_buy else RED
		elif r.kind == "perk":
			name_l.text = _perk_name(r)
			var on = _perk_fitted(r)
			right.text = "FITTED" if on else ("STOCK" if r.id == "" else "OWNED")
			right.label_settings.font_color = GREEN if on else CYAN
		elif r.kind == "led":
			var q = _quests()
			name_l.text = "LEDs: " + q.led_name(r.id)
			var fitted = q.current_led() == r.id
			right.text = "FITTED" if fitted else ("FREE" if not QuestData.COSMETICS.has(r.id) or QuestData.COSMETICS[r.id].get("free", false) else "KIT")
			right.label_settings.font_color = GREEN if fitted else CYAN
		else:
			var p = Parts.get_part(r.id)
			name_l.text = p.name
			if loadout.equipped(r.id):
				right.text = "FITTED"
				right.label_settings.font_color = GREEN
			elif loadout.owns(r.id):
				right.text = "OWNED" if loadout.equip_problem(r.id) == "" else "TOO HEAVY"
				right.label_settings.font_color = CYAN if right.text == "OWNED" else AMBER
			elif not catalog.tier_unlocked(int(p.tier), loadout):
				right.text = "TIER %d  ·  %d" % [p.tier, p.price]
				right.label_settings.font_color = FAINT
			else:
				right.text = "%d" % p.price
				right.label_settings.font_color = GOLD if catalog.has_crystals(int(p.price)) else RED
		h.add_child(name_l)
		h.add_child(right)
		list_box.add_child(row)
		_row_controls.append(row)
	if sel < _row_controls.size():
		_scroll_to_selection(_row_controls[sel])


## The rows were just rebuilt and have no size yet, so scrolling right away
## did nothing and the highlight could sit off-screen. Wait for layout first.
func _scroll_to_selection(row: Control) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(row) and is_instance_valid(scroll) and row.is_inside_tree():
		scroll.ensure_control_visible(row)


func _on_row_input(event: InputEvent, i: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if i == sel:
			_activate()
		else:
			sel = i
			_refresh(false)


func _on_vault_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and vault_enabled:
		vault_requested.emit()


func _on_tab_input(event: InputEvent, i: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_set_tab(i)


func _update_detail() -> void:
	var current = loadout.current_stats() if loadout and loadout.started else {}
	var preview = {}
	detail_trade.text = ""
	detail_action.text = ""
	if rows.is_empty():
		detail_name.text = TABS[tab].capitalize()
		detail_desc.text = ""
	else:
		var r = rows[sel]
		if r.kind == "item":
			var e = r.entry
			detail_name.text = e.name
			detail_desc.text = e.desc
			detail_trade.text = e.level_text
			detail_action.text = ("Press A / Enter to buy for %d" % e.price) if e.can_buy else e.reason
			detail_action.label_settings.font_color = GREEN if e.can_buy else RED
		elif r.kind == "perk":
			var on = _perk_fitted(r)
			detail_name.text = _perk_name(r)
			if r.id == "":
				detail_desc.text = "The %s your whoop came with." % str(r.ps.name).to_lower()
				detail_trade.text = ""
			else:
				var info = QuestData.PERKS[r.id]
				detail_desc.text = "%s: %s. Earned in a side story; take it off or put it back any time." % [str(info.name), str(info.desc)]
				detail_trade.text = str(info.desc)
			detail_action.text = "Fitted" if on else "Press A / Enter to fit"
			detail_action.label_settings.font_color = GREEN
		elif r.kind == "led":
			var q = _quests()
			var fitted = q.current_led() == r.id
			detail_name.text = "LEDs: " + q.led_name(r.id)
			detail_desc.text = "No under-glow: dark and stealthy." if r.id == "" else \
				"An LED strip under the frame that lights the ground around you. Purely for looks."
			detail_trade.text = "Basic colour, free for every pilot" if r.id != "" and QuestData.COSMETICS[r.id].get("free", false) else ("Side-story reward" if r.id != "" else "")
			detail_action.text = "Fitted" if fitted else "Press A / Enter to fit"
			detail_action.label_settings.font_color = GREEN
		else:
			var p = Parts.get_part(r.id)
			detail_name.text = p.name
			detail_desc.text = p.blurb
			detail_trade.text = Parts.tradeoff_text(r.id)
			if loadout.started:
				preview = loadout.stats_for(loadout.with_part(r.id))
			if loadout.equipped(r.id):
				detail_action.text = "Fitted"
				detail_action.label_settings.font_color = GREEN
			elif loadout.owns(r.id):
				var why = loadout.equip_problem(r.id)
				detail_action.text = "Press A / Enter to fit" if why == "" else why
				detail_action.label_settings.font_color = GREEN if why == "" else AMBER
			elif not catalog.tier_unlocked(int(p.tier), loadout):
				detail_action.text = "Tier %d: unlocks at a garage value of %d" % [p.tier, Parts.TIER_GARAGE[p.tier]]
				detail_action.label_settings.font_color = FAINT
			elif catalog.has_crystals(int(p.price)):
				detail_action.text = "Press A / Enter to buy for %d" % p.price
				detail_action.label_settings.font_color = GREEN
			else:
				detail_action.text = "Need %d more crystals" % (int(p.price) - catalog.crystals_total())
				detail_action.label_settings.font_color = RED
	_fill_stats(current, preview)


func _fill_stats(current: Dictionary, preview: Dictionary) -> void:
	for c in stats_grid.get_children():
		stats_grid.remove_child(c)
		c.queue_free()
	var compare = not preview.is_empty()
	stats_head.text = "FLIGHT STATS   now  →  with this part" if compare else "FLIGHT STATS"
	stats_grid.columns = 3 if compare else 2
	if current.is_empty():
		return
	for s in STAT_ROWS:
		var name_l = _label(18, DIM)
		name_l.text = s[0]
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stats_grid.add_child(name_l)
		var now_l = _label(18, WHITE)
		now_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		now_l.custom_minimum_size.x = 120
		now_l.text = _fmt(current, s[1], s[2])
		stats_grid.add_child(now_l)
		if compare:
			var new_l = _label(18, WHITE)
			new_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			new_l.custom_minimum_size.x = 130
			new_l.text = _fmt(preview, s[1], s[2])
			var a = float(current.get(s[1], 0.0))
			var b = float(preview.get(s[1], 0.0))
			if absf(a - b) > maxf(absf(a), 0.01) * 0.005:
				new_l.label_settings.font_color = GREEN if ((b > a) == s[3]) else RED
				new_l.text = ("▲ " if b > a else "▼ ") + new_l.text
			else:
				new_l.label_settings.font_color = FAINT
			stats_grid.add_child(new_l)


func _fmt(st: Dictionary, key: String, kind: String) -> String:
	var v = float(st.get(key, 0.0))
	match kind:
		"ratio":
			return "%.2f" % v
		"pct":
			if key == "hover_throttle" and not st.get("can_hover", true):
				return "can't"
			return "%d%%" % int(round(v * 100.0))
		"pct100":
			return "%d%%" % int(round(v))
		"speed":
			return "%.1f m/s" % v
		"time":
			if st.get("endless", false):
				return "endless"
			return "%d:%02d" % [int(v) / 60, int(v) % 60]
		"int":
			return "%d" % int(round(v))
		"draw":
			return "%.2f /s" % v
		"ms":
			return "%d ms" % int(round(v))
		"deg":
			return "%d°" % int(round(v))
	return str(v)


# --- Building the UI -------------------------------------------------------------------

static func _label(size: int, color: Color, outline := 4) -> Label:
	var l = Label.new()
	var ls = LabelSettings.new()
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline
	ls.outline_color = Color(0, 0, 0, 0.8)
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func _box(color: Color, radius := 10, mx := 16, my := 12) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = mx
	sb.content_margin_right = mx
	sb.content_margin_top = my
	sb.content_margin_bottom = my
	return sb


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
	var sb = _box(BG, 14, 28, 22)
	sb.border_color = Color(1.0, 0.82, 0.3, 0.55)
	sb.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", sb)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -780
	panel.offset_right = 780
	panel.offset_top = -450
	panel.offset_bottom = 450
	root.add_child(panel)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	# Header
	var head = HBoxContainer.new()
	v.add_child(head)
	var tbox = VBoxContainer.new()
	tbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tbox.add_theme_constant_override("separation", 0)
	head.add_child(tbox)
	title_label = _label(40, GOLD, 6)
	tbox.add_child(title_label)
	subtitle_label = _label(20, FAINT)
	tbox.add_child(subtitle_label)
	var cbox = VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 2)
	head.add_child(cbox)
	crystals_label = _label(28, Color(0.55, 0.95, 1.0), 5)
	crystals_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cbox.add_child(crystals_label)
	tier_label = _label(18, FAINT)
	tier_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cbox.add_child(tier_label)

	# Tabs
	var tabs = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	for i in TABS.size():
		var pc = PanelContainer.new()
		pc.mouse_filter = Control.MOUSE_FILTER_STOP
		pc.gui_input.connect(_on_tab_input.bind(i))
		var l = _label(26, FAINT)
		l.text = TABS[i]
		pc.add_child(l)
		tabs.add_child(pc)
		tab_labels.append(l)
	var tab_hint = _label(18, FAINT)
	tab_hint.text = "     ◀ ▶  /  LB RB  /  Tab   switch"
	tab_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tabs.add_child(tab_hint)
	var tab_gap = Control.new()
	tab_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(tab_gap)
	vault_chip = PanelContainer.new()
	vault_chip.add_theme_stylebox_override("panel", _box(Color(1.0, 0.82, 0.3, 0.14), 6, 14, 6))
	vault_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	vault_chip.gui_input.connect(_on_vault_input)
	var vl = _label(22, GOLD)
	vl.text = "VAULT   ·   Y / V   bank your crystals"
	vault_chip.add_child(vl)
	vault_chip.visible = false
	tabs.add_child(vault_chip)

	var sep = HSeparator.new()
	v.add_child(sep)

	# Body
	var body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	v.add_child(body)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size.x = 820
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 6)
	scroll.add_child(list_box)

	var detail = PanelContainer.new()
	detail.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.05), 10, 20, 16))
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(detail)
	var dv = VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	detail.add_child(dv)
	detail_name = _label(28, WHITE, 5)
	detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(detail_name)
	detail_desc = _label(20, DIM)
	detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(detail_desc)
	detail_trade = _label(20, AMBER)
	detail_trade.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(detail_trade)
	detail_action = _label(21, GREEN)
	detail_action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(detail_action)
	dv.add_child(HSeparator.new())
	stats_head = _label(18, CYAN)
	dv.add_child(stats_head)
	stats_grid = GridContainer.new()
	stats_grid.columns = 3
	stats_grid.add_theme_constant_override("h_separation", 14)
	stats_grid.add_theme_constant_override("v_separation", 4)
	dv.add_child(stats_grid)

	# Footer
	v.add_child(HSeparator.new())
	var foot = HBoxContainer.new()
	v.add_child(foot)
	status_label = _label(22, DIM)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(status_label)
	var hint = _label(18, FAINT)
	hint.text = "▲▼ select    A / Enter  buy · fit    B / Esc  close"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	foot.add_child(hint)
