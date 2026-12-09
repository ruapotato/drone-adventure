extends CanvasLayer
## The cards between flights: the ladder board, the intro card for a match,
## the result card with its stars, and the exhibition set-up. The game is
## paused while one is open (as features/training/training_menu.gd does);
## stick / d-pad moves, A selects, B backs out.

const Data = preload("res://features/dogfight/arena_data.gd")
const UiTheme = preload("res://features/frontend/ui_theme.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

signal picked(action: String, arg)

const FORMAT_NAMES := {"duel": "Duel", "ffa": "Free-for-all", "team": "Two on one", "king": "King of the Hoop",
	"tag": "Shuttle tag", "survival": "Survival", "exhibition": "Exhibition", "free": "Free flight"}

var arena = null
var root: Control
var panel: PanelContainer
var col: VBoxContainer
var page := ""
var buttons: Array = []
var back_action := ""
var foot: Label
var _first: Button = null
var _ex_count := 2
var _ex_tier := 0


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	add_child(root)
	root.add_child(UiTheme.scrim(0.45))
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 36))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	root.add_child(panel)
	col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)


func _size(w: float, h: float) -> void:
	panel.offset_left = -w * 0.5
	panel.offset_right = w * 0.5
	panel.offset_top = -h * 0.5
	panel.offset_bottom = h * 0.5


func _reset(p: String, w: float, h: float, back: String) -> void:
	page = p
	back_action = back
	for c in col.get_children():
		col.remove_child(c)
		c.queue_free()
	buttons.clear()
	_first = null
	_size(w, h)


func _open() -> void:
	UiTheme.chain_focus(buttons)
	if arena != null and arena.hud != null:
		arena.hud.view.visible = false     # (its own _process is paused with the game)
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_focus_first.call_deferred()


func _focus_first() -> void:
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.quiet_focus()
	if visible and _first != null and is_instance_valid(_first) and not _first.disabled:
		_first.grab_focus()
		return
	for b in buttons:
		if visible and not b.disabled:
			b.grab_focus()
			return


func _button(text: String, action: String, arg = null, height := 54.0) -> Button:
	var b = UiTheme.button(text, 26)
	b.custom_minimum_size.y = height
	b.pressed.connect(func(): _press(action, arg))
	b.mouse_entered.connect(func():
		if not b.disabled:
			b.grab_focus())
	buttons.append(b)
	return b


func _press(action: String, arg = null) -> void:
	if not visible:
		return
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx("select")
	if action == "ex_count":
		_ex_count = _ex_count % 3 + 1
		show_exhibition()
		return
	if action == "ex_tier":
		_ex_tier = (_ex_tier + 1) % Data.TIERS.size()
		show_exhibition(1)
		return
	if action == "ex_setup":
		show_exhibition()
		return
	visible = false
	get_tree().paused = false
	picked.emit(action, arg)


func _gap(h: float) -> void:
	var g = Control.new()
	g.custom_minimum_size.y = h
	col.add_child(g)


func _spacer() -> void:
	var s = Control.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(s)


static func stars_text(n: int) -> String:
	return "★".repeat(clampi(n, 0, 3)) + "☆".repeat(3 - clampi(n, 0, 3))


func _who(l: Dictionary) -> String:
	var names = []
	for id in l.who:
		names.append(str(Data.PILOTS[id]["call"]))
	if str(l.format) == "survival":
		return "the junior squad"
	return ", ".join(names)


# --- The ladder ---------------------------------------------------------------------

func show_board() -> void:
	_reset("board", 1240.0, 960.0, "leave")
	var head = UiTheme.heading("WHOOP CLUB DOGFIGHTS")
	head.add_theme_font_size_override("font_size", 50)
	col.add_child(head)
	var done = arena.ladder_done()
	var sub = "Sutherlin Whoop Club ladder. Airsoft only, arena hit points only: nothing in here costs you a prop or a crystal."
	var vr: Dictionary = Data.rules(arena.venue_for(""))
	if arena.venue_for("") != "gym":
		var twist = "the gun overheats after %d" % int(vr.heat_max) if float(vr.heat_max) > 0.0 else ("the gun fires paintballs that fly slow and drop" if float(vr.pellet_gravity) > 0.0 else "the gun is the usual one")
		sub = "Tonight at %s: a duel is first to %d, a round takes off %d hit points, and %s. The hoop and the shuttle stay in the gym." % [str(vr.name), int(vr.duel_target), int(vr.pellet_damage), twist]
	if done:
		sub = "Club champion! The ladder is yours. Fly any match again for stars, or try an exhibition."
	var sl = UiTheme.label(sub, UiTheme.FONT_SMALL, UiTheme.DIM)
	sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(sl)
	_gap(6)
	var first_open: Button = null
	for i in Data.LEVELS.size():
		var l = Data.LEVELS[i]
		var rec: Dictionary = arena._rec(str(l.id))
		var open = arena.unlocked(i)
		var b = _button("%2d   %s" % [i + 1, str(l.title)], "play", i, 50.0)
		b.disabled = not open
		var mid = UiTheme.label("%s  ·  %s" % [FORMAT_NAMES.get(str(l.format), ""), _who(l)] if open else "Win match %d to unlock" % i, UiTheme.FONT_SMALL, UiTheme.FAINT)
		mid.set_anchors_preset(Control.PRESET_FULL_RECT)
		mid.offset_left = 400
		mid.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(mid)
		var right_text = ""
		if int(rec.get("wins", 0)) > 0:
			right_text = "%s   %s   %s" % [stars_text(int(rec.get("stars", 0))), Data.fmt_time(float(rec.get("best", 0.0))), str(Data.DIFFICULTY[clampi(int(rec.get("tier", 1)), 0, 3)])]
		elif open:
			right_text = "+%d crystals" % int(l.reward)
		var right = UiTheme.label(right_text, UiTheme.FONT_SMALL, UiTheme.GOLD if int(rec.get("wins", 0)) > 0 else UiTheme.GREEN)
		right.set_anchors_preset(Control.PRESET_FULL_RECT)
		right.offset_right = -22
		right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		right.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(right)
		var rule: String = str(l.rule)
		b.focus_entered.connect(func(): foot.text = rule)
		col.add_child(b)
		if open and int(rec.get("wins", 0)) <= 0 and first_open == null:
			first_open = b
	_gap(6)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var ex = _button("Exhibition" if done else "Exhibition (locked)", "ex_setup", null, 54.0)
	ex.disabled = not done
	ex.focus_entered.connect(func(): foot.text = "Endless free-for-all: pick how many and how good. Best so far: %d knockouts." % int(arena.progress.get("exhibition_best", 0)))
	var diff = _button("Pilots: %s" % str(Data.DIFFICULTY[clampi(int(arena.progress.get("difficulty", 1)), 0, 3)]), "difficulty", null, 54.0)
	diff.focus_entered.connect(func(): foot.text = "How sharp the club pilots are: Club (the gentle one, for an easy evening), Pro (the default: a real fight from the first match), Ace, or Unfair (the hardest: no handicaps on their aim, reactions or hands). Same whoops, same gun; only their hands and eyes change. The board shows the hardest setting each match was won on.")
	var free = _button("Free flight", "free", null, 54.0)
	free.focus_entered.connect(func(): foot.text = "The place to yourself: learn the cover, the ways through and where the pickups are.")
	var leave = _button("Leave the gym" if arena.venue == "gym" else ("Leave the manor" if arena.venue == "mansion" else "Leave the pit"), "leave", null, 54.0)
	leave.focus_entered.connect(func(): foot.text = "Back outside, exactly as you came in.")
	var log_b = _button("Match log: %s" % ("off" if bool(arena.progress.get("telemetry_off", false)) else "on"), "telemetry", null, 54.0)
	log_b.focus_entered.connect(func(): foot.text = "Each match you fly is logged to a file on this computer (what hit what, where and when) so the club pilots can be tuned against real play. Nothing leaves the machine. Switch it off here.")
	var brains = _button("Brains: %s" % ("Classic" if bool(arena.progress.get("classic", false)) else "Net"), "brains", null, 54.0)
	brains.focus_entered.connect(func(): foot.text = "Who flies the club whoops. Net (the default): every pilot flies with the learned brain, each held back a little in their own way. Classic: the old hand-written pilots. (The hoop and the shuttle matches are always flown the classic way.)")
	var duel = _button("Duel The Net", "net_duel", null, 54.0)
	duel.focus_entered.connect(func(): foot.text = "One on one with The Net itself, no handicap at all. First to two knockouts, random launch pads every round.")
	var ver = _button("Net version: %s" % str(arena.net_files()[arena.net_ver()][0]), "net_ver", null, 54.0)
	ver.focus_entered.connect(func(): foot.text = "Which trained brain the net pilots use. Original: the first one. Mk II: a later one that hunts faster and shoots straighter. Low and slow: an odd specialist that creeps along the floor and aims carefully. General: one brain trained for any building and any gun, not for this venue (it also hears roughly where you are through walls). Each venue remembers its own pick.")
	var row2 = HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	col.add_child(row2)
	var ven = _button("Venue: %s" % str(vr.name), "venue", null, 54.0)
	ven.focus_entered.connect(func(): foot.text = "Where the club flies. The Gym: the original hall and rules (15 a hit, duels to two). Creaky Manor: a big old house on four floors with secret ways through, tougher whoops (6 a hit, duels to three), a gun that overheats, and pickups in every room. The Glow Pit: a laser-tag maze under blacklight, with paintballs (10 a hit, slow, and they drop) that leave everything glowing.")
	for b in [ven, brains, ver, duel]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		row2.add_child(b)
	for b in [diff, log_b, ex, free, leave]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(b)
	_spacer()
	foot = UiTheme.label("", UiTheme.FONT_SMALL, UiTheme.WHITE)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.custom_minimum_size.y = 30
	col.add_child(foot)
	col.add_child(UiTheme.hint_bar([["Stick / Arrows", "Choose"], ["A / Enter", "Select"], ["B / Esc", "Leave"]]))
	_first = first_open       # start on the next match to win
	_open()


# --- Intro card ---------------------------------------------------------------------

func show_intro() -> void:
	var l: Dictionary = arena.level
	_reset("intro", 1040.0, 760.0, "board")
	if arena.venue != "gym":
		col.add_child(UiTheme.label(str(arena.rules.name).to_upper(), UiTheme.FONT_SMALL, UiTheme.DIM, true))
	var n = "MATCH %d  ·  " % (arena.level_i + 1) if arena.level_i >= 0 else ""
	col.add_child(UiTheme.label(n + str(FORMAT_NAMES.get(str(l.format), "")).to_upper(), UiTheme.FONT_SMALL, UiTheme.GOLD, true))
	var head = UiTheme.heading(str(l.title).to_upper())
	head.add_theme_font_size_override("font_size", 54)
	col.add_child(head)
	var rule = UiTheme.label(str(l.rule), UiTheme.FONT_BODY, UiTheme.WHITE)
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(rule)
	_gap(8)
	var shown = {}
	for id in l.who:
		if shown.has(id):
			continue
		shown[id] = true
		var p = Data.PILOTS[id]
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var sw = ColorRect.new()
		sw.color = p.color
		sw.custom_minimum_size = Vector2(14, 58)
		row.add_child(sw)
		var v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nm = UiTheme.label("%s   %s" % [str(p["call"]), str(p.name)], 28, p.color, true)
		v.add_child(nm)
		var tg = UiTheme.label(str(p.tag), UiTheme.FONT_SMALL, UiTheme.DIM)
		tg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(tg)
		row.add_child(v)
		col.add_child(row)
	_gap(8)
	if not l.get("stars", []).is_empty():
		var lines = ["★  Win the match"]
		for c in l.stars:
			lines.append("★  " + Data.star_text(c))
		col.add_child(UiTheme.label("\n".join(lines), UiTheme.FONT_SMALL, UiTheme.GOLD))
	var rec: Dictionary = arena._rec(str(l.id))
	if arena.level_i >= 0:
		var first = int(rec.get("wins", 0)) <= 0
		col.add_child(UiTheme.label("First win: +%d crystals" % int(l.reward) if first else "Won before (%s). Flying it again pays +%d." % [stars_text(int(rec.get("stars", 0))), maxi(10, int(round(float(l.reward) * Data.REPEAT_REWARD)))], UiTheme.FONT_SMALL, UiTheme.GREEN))
	_spacer()
	col.add_child(UiTheme.label(Prompts.fmt("[fire] shoots. Fly through a glowing shape to pick it up. You fly your own whoop with club props: nothing breaks."), UiTheme.FONT_SMALL, UiTheme.FAINT))
	var row2 = HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	col.add_child(row2)
	for b in [_button("Launch!", "launch"), _button("Back to the board", "board")]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		row2.add_child(b)
	_open()


# --- Result card --------------------------------------------------------------------

func show_result(res: Dictionary) -> void:
	_reset("result", 980.0, 760.0, "board")
	var l: Dictionary = arena.level
	var ex = str(res.format) == "exhibition"
	col.add_child(UiTheme.label(str(l.title).to_upper(), UiTheme.FONT_SMALL, UiTheme.GOLD, true))
	var title = "YOU WIN!" if res.won else "GROUNDED"
	if ex:
		title = "%d KNOCKOUTS" % int(res.kos)
	elif str(res.reason) == "time" and not res.won:
		title = "OUT OF TIME"
	elif str(res.reason) == "survived":
		title = "STILL FLYING!"
	var head = UiTheme.heading(title)
	head.add_theme_font_size_override("font_size", 60)
	col.add_child(head)
	if res.won and not ex:
		var st = UiTheme.label(stars_text(int(res.stars)), 64, UiTheme.GOLD)
		col.add_child(st)
		var lines = ["✔  Win the match"]
		for c in res.checks:
			lines.append(("✔  " if c[1] else "·   ") + str(c[0]))
		col.add_child(UiTheme.label("\n".join(lines), UiTheme.FONT_SMALL, UiTheme.DIM))
	elif not ex:
		var why = "Knocked out once too often. Nothing lost: launch again."
		if str(res.reason) == "time":
			why = "The clock ran out with %s ahead." % (str(res.winner) if str(res.winner) != "" and str(res.winner) != "YOU" else "nobody")
		elif str(res.winner) != "" and str(res.winner) != "YOU":
			why = "%s takes it this time. Nothing lost: launch again." % str(res.winner)
		var wl = UiTheme.label(why, UiTheme.FONT_BODY, UiTheme.DIM)
		wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(wl)
	_gap(6)
	var stats = "Time %s      Knockouts %d      Knocked out %d      On target %d %%" % [Data.fmt_time(float(res.time)), int(res.kos), int(res.falls), int(round(float(res.acc)))]
	col.add_child(UiTheme.label(stats, UiTheme.FONT_SMALL, UiTheme.WHITE))
	if int(res.reward) > 0:
		var why2 = "first win" if res.first else ("exhibition" if ex else "again")
		if res.star_bonus:
			why2 += ", three stars"
		col.add_child(UiTheme.label("+%d crystals  (%s)" % [int(res.reward), why2], 30, UiTheme.GREEN, true))
	if ex and res.best:
		col.add_child(UiTheme.label("A new exhibition best!", UiTheme.FONT_BODY, UiTheme.GOLD))
	if res.champion:
		var ch = UiTheme.label("CLUB CHAMPION! Your name goes on the trophy by the gym door, and exhibition matches are open.", UiTheme.FONT_BODY, UiTheme.GOLD, true)
		ch.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(ch)
	_spacer()
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	var bs = []
	if res.won and arena.level_i >= 0 and arena.level_i < Data.LEVELS.size() - 1:
		bs.append(_button("Next match", "next"))
	bs.append(_button("Fly it again", "again"))
	bs.append(_button("Back to the board", "board"))
	for b in bs:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(b)
	_open()


# --- Exhibition set-up ----------------------------------------------------------------

func show_exhibition(focus := 0) -> void:
	_reset("exhibition", 860.0, 600.0, "board")
	var head = UiTheme.heading("EXHIBITION")
	head.add_theme_font_size_override("font_size", 54)
	col.add_child(head)
	var s = UiTheme.label("Endless free-for-all. Three launches; every knockout counts (and pays %d crystals). Best so far: %d." % [Data.EXHIBITION_PER_KO, int(arena.progress.get("exhibition_best", 0))], UiTheme.FONT_SMALL, UiTheme.DIM)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(s)
	_gap(10)
	col.add_child(_button("Opponents:  %d" % _ex_count, "ex_count"))
	var names = []
	for id in Data.TIERS[_ex_tier][1]:
		names.append(str(Data.PILOTS[id]["call"]))
	col.add_child(_button("Who turns up:  %s" % str(Data.TIERS[_ex_tier][0]), "ex_tier"))
	col.add_child(UiTheme.label("      " + ", ".join(names), UiTheme.FONT_SMALL, UiTheme.FAINT))
	_gap(10)
	col.add_child(_button("Launch!", "exhibition", [_ex_count, _ex_tier]))
	col.add_child(_button("Back to the board", "board"))
	_spacer()
	_open()
	if focus > 0 and focus < buttons.size():
		buttons[focus].grab_focus.call_deferred()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		get_viewport().set_input_as_handled()
		if not event.is_echo() and back_action != "":
			_press(back_action)
		return
	# Buttons that sit side by side are stepped through with left / right
	# (D-pad, stick or arrows), whatever the pad's ui_left / ui_right map to.
	var side = _side_step(event)
	if side != 0:
		var cur = get_viewport().gui_get_focus_owner()
		if cur != null and cur.get_parent() is HBoxContainer:
			var sibs = []
			for c in cur.get_parent().get_children():
				if c is Button and c.visible and not c.disabled:
					sibs.append(c)
			var i = sibs.find(cur)
			if i >= 0 and sibs.size() > 1:
				sibs[clampi(i + side, 0, sibs.size() - 1)].grab_focus()
				get_viewport().set_input_as_handled()
				return
	if UiTheme.is_nav_event(event):
		var fo = get_viewport().gui_get_focus_owner()
		if fo == null or not (fo in buttons):
			_focus_first()
			get_viewport().set_input_as_handled()


## -1 / +1 when this event is a fresh "left" / "right" press, else 0.
var _stick_x := 0
func _side_step(event: InputEvent) -> int:
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_DPAD_LEFT:
			return -1
		if event.button_index == JOY_BUTTON_DPAD_RIGHT:
			return 1
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_LEFT:
			return -1
		if event.keycode == KEY_RIGHT:
			return 1
	if event is InputEventJoypadMotion and (event.axis == JOY_AXIS_LEFT_X or event.axis == JOY_AXIS_RIGHT_X):
		var now = 0 if absf(event.axis_value) < 0.6 else (1 if event.axis_value > 0.0 else -1)
		if absf(event.axis_value) < 0.3:
			_stick_x = 0
		elif now != 0 and now != _stick_x:
			_stick_x = now
			return now
	return 0
