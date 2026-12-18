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
var facing: Label = null      # footer, first line: who you are about to fight
var foot: Label = null        # footer: what the focused item is
var _first: Button = null
var _ex_count := 2
var _ex_names: Label = null
var _focus_keys := {}         # page -> key of the item last focused there (so coming back lands where you were)
var _section := ""            # the page the board reopens on: "" (front page), "challenges" or "arcade"
var _slim := {}               # the theme's button boxes, with less padding (the board's rows)
var _mouse_ms := -100000       # when the mouse last really moved
var _axis := {}               # stick axis -> -1 / 0 / 1 (a push counts once)
var _net = null               # netplay/session.gd, once a multiplayer page has been opened
var _addr: LineEdit = null    # the typed address on the "join" page
var _last_addr := ""

## One line of flavour per venue (its rules are read from arena_data.gd VENUES).
const VENUE_BLURB := {
	"gym": "The club's hall: cardboard forts and the big hoop.",
	"mansion": "A big old house on four floors, with secret ways.",
	"neon": "A laser-tag maze under blacklight. Paint glows.",
}

func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	add_child(root)
	root.add_child(UiTheme.scrim(0.6))
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.panel_box(UiTheme.PANEL_SOLID, 14, 30))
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
	facing = null
	foot = null
	_ex_names = null
	_size(w, h)


func _open() -> void:
	UiTheme.chain_focus(buttons)       # (Tab order; the stick, D-pad and arrows are walked in _move())
	if arena != null and arena.hud != null:
		arena.hud.view.visible = false     # (its own _process is paused with the game)
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_focus_start()
	_focus_start.call_deferred()


## Focus where this page was left, else on its starting item.
func _focus_start() -> void:
	if not visible:
		return
	var cur = get_viewport().gui_get_focus_owner()
	if cur != null and cur in buttons:
		return
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.quiet_focus()
	var key = str(_focus_keys.get(page, ""))
	for b in buttons:
		if key != "" and str(b.get_meta("key", "")) == key:
			b.grab_focus()
			return
	if _first != null and is_instance_valid(_first):
		_first.grab_focus()
	elif not buttons.is_empty():
		buttons[0].grab_focus()


## A focusable row. `arg` may be a Callable (asked when the row is pressed).
func _button(text: String, action: String, arg = null, height := 54.0, key := "") -> Button:
	var b = UiTheme.button(text, 26)
	b.custom_minimum_size.y = height
	if height < 54.0:
		# A shorter row than the theme's: the same boxes with less air above and below the words.
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			if not _slim.has(st):
				var sb: StyleBox = root.theme.get_stylebox(st, "Button").duplicate()
				sb.content_margin_top = 2
				sb.content_margin_bottom = 2
				_slim[st] = sb
			b.add_theme_stylebox_override(st, _slim[st])
	if key == "":
		key = action if arg == null or arg is Callable else "%s:%s" % [action, str(arg)]
	b.set_meta("key", key)
	if action != "":
		b.pressed.connect(func(): _press(action, arg.call() if arg is Callable else arg))
	b.focus_entered.connect(func(): _focus_keys[page] = key)
	b.mouse_entered.connect(func():
		# (Only a mouse that is being moved picks a row: one left resting where a page opens must not steal the pad's place.)
		if Time.get_ticks_msec() - _mouse_ms < 400:
			b.grab_focus())
	buttons.append(b)
	return b


## A row that holds a value: left / right (or select) changes it. fn(step) is called with -1 or 1.
func _selector(text: String, value: String, key: String, fn: Callable, height := 54.0, choice := true) -> Button:
	var b = _button(text, "", null, height, key)
	b.pressed.connect(func(): fn.call(1))
	b.set_meta("cycle", fn)
	var v = _row_label(b, "◀   %s   ▶" % value if choice else value, 24, UiTheme.WHITE, 0.0, true)
	b.set_meta("value", v)
	b.focus_entered.connect(func(): v.add_theme_color_override("font_color", UiTheme.GOLD))
	b.focus_exited.connect(func(): v.add_theme_color_override("font_color", UiTheme.WHITE))
	return b


## A row that can be focused (so its footer says why) but not picked yet.
func _lock(b: Button) -> void:
	b.set_meta("locked", true)
	for c in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color(1, 1, 1, 0.36))


## Text laid over a row: from `left` on, or against its right edge.
func _row_label(b: Button, text: String, size: int, color: Color, left := 0.0, right := false) -> Label:
	var l = UiTheme.label(text, size, color)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.offset_left = left
	l.offset_right = -20
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	return l


## A small gold section heading, with a quieter note after it.
func _caption(text: String, note := "") -> Control:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	h.add_child(UiTheme.label(text, 20, UiTheme.GOLD, true))
	if note != "":
		h.add_child(UiTheme.label(note, 20, UiTheme.FAINT))
	return h


## The footer every page with settings has: who you will face, what the focused item is, the keys.
func _footer(parent: Control, lines: int, hints: Array) -> void:
	var rule = ColorRect.new()
	rule.color = Color(1, 1, 1, 0.1)
	rule.custom_minimum_size.y = 1
	parent.add_child(rule)
	facing = UiTheme.label("", 22, UiTheme.GOLD, true)
	facing.clip_text = true
	parent.add_child(facing)
	foot = UiTheme.label("", 22, UiTheme.WHITE)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.max_lines_visible = lines
	foot.custom_minimum_size.y = 34.0 * lines + 4.0
	foot.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	parent.add_child(foot)
	parent.add_child(UiTheme.hint_bar(hints))


## What the footer says while `b` has the focus (each may be a Callable, asked then).
func _help(b: Button, who, what) -> void:
	b.focus_entered.connect(func():
		if facing != null:
			facing.text = str(who.call() if who is Callable else who)
		if foot != null:
			foot.text = str(what.call() if what is Callable else what))


func _nav(b: Control, dir: Vector2i, to) -> void:
	var n: Dictionary = b.get_meta("nav", {})
	n[dir] = to
	b.set_meta("nav", n)


## A list walked with up / down (wrapping).
func _nav_col(list: Array) -> void:
	for i in list.size():
		_nav(list[i], Vector2i(0, -1), list[(i - 1 + list.size()) % list.size()])
		_nav(list[i], Vector2i(0, 1), list[(i + 1) % list.size()])


## Buttons side by side, walked with left / right.
func _nav_row(list: Array) -> void:
	for i in list.size():
		_nav(list[i], Vector2i(-1, 0), list[maxi(i - 1, 0)])
		_nav(list[i], Vector2i(1, 0), list[mini(i + 1, list.size() - 1)])


## The one of `list` level with `to` on screen.
func _nearest(list: Array, to: Control) -> Control:
	var y = to.global_position.y + to.size.y * 0.5
	var best: Control = null
	for c in list:
		if best == null or absf(c.global_position.y + c.size.y * 0.5 - y) < absf(best.global_position.y + best.size.y * 0.5 - y):
			best = c
	return best


func _press(action: String, arg = null) -> void:
	if not visible:
		return
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx("select")
	match action:
		"multiplayer", "mp_lan", "mp_host_lan", "mp_join", "mp_join_addr", "mp_leave", "mp_start", "mp_host_steam", "mp_quick", "mp_invite", "mp_cfg":
			_mp_press(action, arg)
			return
		"ex_count":
			_ex_step("count", int(arg) if arg is int else 1)
			return
		"ex_lives":
			_ex_step("lives", int(arg) if arg is int else 1)
			return
		"challenges":
			show_challenges()
			return
		"arcade":
			show_arcade()
			return
		"home":
			show_home()
			return
		"arcade_go":
			action = "free" if _ex_count == 0 else "exhibition"
			arg = [_ex_count, -1, _ex_lives()]
	if action == "leave":
		_focus_keys.clear()
	visible = false
	get_tree().paused = false
	picked.emit(action, arg)


func _gap(h: float, parent: Control = null) -> void:
	var g = Control.new()
	g.custom_minimum_size.y = h
	(parent if parent != null else col).add_child(g)


func _spacer(parent: Control = null) -> void:
	var s = Control.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(parent if parent != null else col).add_child(s)


static func stars_text(n: int) -> String:
	return "★".repeat(clampi(n, 0, 3)) + "☆".repeat(3 - clampi(n, 0, 3))


func _who(l: Dictionary) -> String:
	var names = []
	for id in l.who:
		names.append(str(Data.PILOTS[id]["call"]))
	if str(l.format) == "survival":
		return "the junior squad"
	return ", ".join(names)


# --- Who you are about to fight --------------------------------------------------------

## What the intro card says about who you face: how held back they are.
func pilots_text(fmt: String, who: Array = []) -> String:
	if fmt == "free":
		return "Nobody else flies"
	var only_net = not who.is_empty()
	for id in who:
		if str(id) != "net":
			only_net = false
	if only_net:
		return "The Net itself: no handicap"
	if arena.level_i >= 0:
		return "Difficulty: " + _lv(arena.ladder_level(Data.LEVELS[arena.level_i]))
	return "Difficulty: " + _diff_name()


func _diff_name() -> String:
	return str(Data.DIFFICULTY[clampi(int(arena.progress.get("difficulty", 1)), 0, 3)])


static func _lv(i: int) -> String:
	return str(Data.DIFFICULTY[clampi(i, 0, Data.DIFFICULTY.size() - 1)])


## The Arcade's venue (the Place row): the ladder flies each match in its own.
func _arcade_venue() -> String:
	var v = str(arena.progress.get("venue", "gym"))
	return v if Data.VENUES.has(v) else "gym"


## What a ladder match's reward needs, in words: "" when the pick pays.
func _gate_text(l: Dictionary) -> String:
	if arena.pays(l):
		return ""
	return "Flown at %s, below this match's %s, a win still opens the next match but pays no crystals and is not marked as won." % [
		_lv(arena.ladder_level(l)), _lv(Data.level_need(l))]


## A venue's rules at a glance.
func _venue_chips(id: String) -> String:
	var r: Dictionary = Data.rules(id)
	var bits = ["%d a hit" % int(r.pellet_damage), "duels to %d" % int(r.duel_target)]
	if float(r.heat_max) > 0.0:
		bits.append("gun overheats")
	elif float(r.pellet_gravity) > 0.0:
		bits.append("arcing paintballs")
	else:
		bits.append("steady gun")
	if bool(r.all_spots):
		bits.append("many pickups")
	return " · ".join(bits)


# --- The board -----------------------------------------------------------------------
# Three small pages. The front page asks one
# question: CHALLENGES (the set matches and the duel with The Net) or
# ARCADE (you pick the place, how many, how good). Each page keeps to one
# column; the footer says what the focused row is.

## The arena reopens "the board" after a match or a changed setting: back to the page that was up.
func show_board() -> void:
	if page == "result":
		_focus_keys.erase("challenges")       # a match was just flown: start on the next one to win
	if _net != null and is_instance_valid(_net) and _net.active:
		show_lobby()
		return
	match _section:
		"challenges":
			show_challenges()
		"arcade":
			show_arcade()
		_:
			show_home()


func _place() -> String:
	var here := _arcade_venue()
	return "the gym" if here == "gym" else ("the manor" if here == "mansion" else "the pit")


func _stars_total() -> int:
	var stars = 0
	for l in Data.LEVELS:
		stars += clampi(int(arena._rec(str(l.id)).get("stars", 0)), 0, 3)
	return stars


func _page_head(title: String, right := "") -> void:
	var top = HBoxContainer.new()
	col.add_child(top)
	var head = UiTheme.heading(title)
	head.add_theme_font_size_override("font_size", 44)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head)
	if right != "":
		var r = UiTheme.label(right, 26, UiTheme.GOLD, true)
		r.size_flags_vertical = Control.SIZE_SHRINK_END
		top.add_child(r)


func _venue_row(height := 54.0) -> Button:
	var b = _selector("Place", str(Data.rules(_arcade_venue()).name), "venue", func(d): _press("venue", d), height)
	_help(b, func(): return "%s  ·  %s" % [str(Data.rules(_arcade_venue()).name), _venue_chips(_arcade_venue())],
		str(VENUE_BLURB.get(_arcade_venue(), "")))
	return b


## The Challenges page's difficulty: each match's own level (the default), or one for all of them.
func _ladder_name() -> String:
	var pick: int = arena.ladder_pick()
	return "Each match's own" if pick < 0 else "All at " + _lv(pick)


func _ladder_diff_row(height := 54.0) -> Button:
	var b = _selector("Difficulty", _ladder_name(), "ladder_level", func(d): _press("ladder_level", d), height)
	_help(b, "Difficulty: " + _ladder_name(), "Each match is laid out for a level (Club, Pro, Ace, Unfair) and its reward needs at least that. Pick another to fly them all at it: lower can still be won, but pays nothing and is not marked as won.")
	return b


func _diff_row(height := 54.0) -> Button:
	var b = _selector("Difficulty", _diff_name(), "difficulty", func(d): _press("difficulty", d), height)
	_help(b, "Difficulty: " + _diff_name(), "How sharp the other pilots' hands and eyes are: Club (gentle), Pro (a real fight), Ace, or Unfair (no handicap at all). Same whoops, same gun.")
	return b


func show_home() -> void:
	_section = ""
	_reset("home", 900.0, 730.0, "leave")
	var done: bool = arena.ladder_done()
	_page_head("WHOOP CLUB DOGFIGHTS")
	var promise = UiTheme.label("Airsoft only: nothing in here costs you a prop or a crystal.", 22, UiTheme.DIM)
	col.add_child(promise)
	_gap(10)
	var ch = _button("Challenges", "challenges", null, 84.0)
	_row_label(ch, ("CHAMPION   " if done else "") + "★ %d / %d" % [_stars_total(), Data.LEVELS.size() * 3], 24, UiTheme.GOLD, 0.0, true)
	_help(ch, "%d set matches, and a duel with The Net" % Data.LEVELS.size(), "The club ladder, a tour of the gym, the Glow Pit and the manor that gets harder as it goes. Winning one opens the next. Stars and crystals for winning well.")
	var ar = _button("Arcade", "arcade", null, 84.0)
	var best = int(arena.progress.get("exhibition_best", 0))
	_row_label(ar, "best: %d" % best if best > 0 else "your rules", 24, UiTheme.FAINT, 0.0, true)
	_help(ar, "You pick the place, how many, and how good", "An endless free-for-all set up the way you like, or the place to yourself for a look around.")
	var mp = _button("Multiplayer", "multiplayer", null, 84.0)
	_row_label(mp, "up to 4 players", 24, UiTheme.FAINT, 0.0, true)
	_help(mp, "Dogfights against other people", "A free-for-all with friends on your own network, or through Steam: invite friends or take a quick match against whoever is waiting.")
	var op = _selector("Match log", "Off" if bool(arena.progress.get("telemetry_off", false)) else "On", "telemetry", func(_d): _press("telemetry"))
	_help(op, "", "Each match you fly is logged to a file on this computer (what hit what, where and when) so the pilots can be tuned against real play. Nothing leaves the machine.")
	var leave = _button("Leave", "leave", null, 54.0)
	_row_label(leave, "B / Esc", 20, UiTheme.FAINT, 0.0, true)
	_help(leave, "", "Back outside, exactly as you came in.")
	col.add_child(ch)
	col.add_child(ar)
	col.add_child(mp)
	_gap(10)
	col.add_child(op)
	col.add_child(leave)
	_spacer()
	_footer(col, 2, [["Stick / D-pad / Arrows", "Move"], ["A / Enter", "Select"], ["B / Esc", "Leave"]])
	_nav_col(buttons)
	_first = ch
	_open()


func show_challenges() -> void:
	_section = "challenges"
	_reset("challenges", 1240.0, 1040.0, "home")
	_page_head("CHALLENGES", ("CLUB CHAMPION   " if arena.ladder_done() else "") + "★ %d / %d" % [_stars_total(), Data.LEVELS.size() * 3])
	var list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 2)
	col.add_child(list)
	list.add_child(_ladder_diff_row(46.0))
	_gap(6, list)
	var first_open: Button = null
	for i in Data.LEVELS.size():
		var l: Dictionary = Data.LEVELS[i]
		var rec: Dictionary = arena._rec(str(l.id))
		var open: bool = arena.unlocked(i)
		var won = int(rec.get("wins", 0)) > 0
		var fmt = str(l.format)
		var place = str(Data.rules(Data.level_venue(l)).name)
		var need = Data.level_need(l)
		var paid: bool = arena.pays(l)
		var b = _button("%2d   %s" % [i + 1, str(l.title)], "play" if open else "", i, 46.0, "play:%d" % i)
		# Every row: the format, the room it is flown in, and the level its reward needs.
		var mid_text = "%s  ·  %s  ·  %s+" % [str(FORMAT_NAMES.get(fmt, "")), place, _lv(need)]
		_row_label(b, mid_text, 22, UiTheme.DIM if open else UiTheme.FAINT, 400.0)
		var right_text = "locked"
		var right_col = UiTheme.FAINT
		if open and not paid:
			right_text = "no reward below %s" % _lv(need)
			right_col = UiTheme.RED
		elif won:
			right_text = "%s   %s" % [stars_text(int(rec.get("stars", 0))), _lv(int(rec.get("tier", 1)))]
			right_col = UiTheme.GOLD
		elif open:
			right_text = "+%d crystals" % int(l.reward)
			right_col = UiTheme.GREEN
		_row_label(b, right_text, 22, right_col, 0.0, true)
		if not open:
			_lock(b)
			_help(b, "Locked  ·  %s" % place, "Win match %d (%s) to open this one." % [i, str(Data.LEVELS[i - 1].title)])
		else:
			# (A duel's target and words change with the venue.)
			var rule = str(arena._venue_level_in(l, Data.level_venue(l)).rule)
			var gate = _gate_text(l)
			var lvl_line = "Reward needs %s+. %s" % [_lv(need), gate] if gate != "" else "Flown at %s; the reward needs %s or higher." % [_lv(arena.ladder_level(l)), _lv(need)]
			var best_t = "  ·  best %s" % Data.fmt_time(float(rec.get("best", 0.0))) if won else ""
			_help(b, "Match %d  ·  %s  ·  against %s%s" % [i + 1, place, _who(l), best_t], rule + " " + lvl_line)
		list.add_child(b)
		if open and not won and first_open == null:
			first_open = b
	var duel = _button("★    Duel The Net", "net_duel", null, 46.0)
	_row_label(duel, "Duel  ·  %s  ·  no handicap" % str(Data.rules(_arcade_venue()).name), 22, UiTheme.DIM, 400.0)
	_help(duel, "One on one with the learned brain itself", "First to two knockouts, random launch pads every round, in the place picked on the Arcade page. It flies at full strength whatever the difficulty says.")
	list.add_child(duel)
	_gap(6, list)
	var back = _button("Back", "home", null, 46.0)
	list.add_child(back)
	_spacer()
	_footer(col, 2, [["Stick / D-pad / Arrows", "Move"], ["◀ ▶", "Change a setting"], ["A / Enter", "Select"], ["B / Esc", "Back"]])
	_nav_col(buttons)
	_first = first_open if first_open != null else duel
	_open()


# --- Intro card ---------------------------------------------------------------------

func show_intro() -> void:
	var l: Dictionary = arena.level
	_reset("intro", 1040.0, 760.0, "board")
	col.add_child(UiTheme.label(str(arena.rules.name).to_upper(), UiTheme.FONT_SMALL, UiTheme.DIM, true))
	var n = "MATCH %d  ·  " % (arena.level_i + 1) if arena.level_i >= 0 else ""
	col.add_child(UiTheme.label(n + str(FORMAT_NAMES.get(str(l.format), "")).to_upper(), UiTheme.FONT_SMALL, UiTheme.GOLD, true))
	var head = UiTheme.heading(str(l.title).to_upper())
	head.add_theme_font_size_override("font_size", 54)
	col.add_child(head)
	var rule = UiTheme.label(str(l.rule), UiTheme.FONT_BODY, UiTheme.WHITE)
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(rule)
	col.add_child(UiTheme.label(pilots_text(str(l.format), l.who), 22, UiTheme.GOLD, true))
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
		var lv: Dictionary = Data.LEVELS[arena.level_i]
		var gate = _gate_text(lv)
		if gate != "":
			var g = UiTheme.label("No reward at %s.  Reward needs %s+.\n%s" % [_lv(arena.ladder_level(lv)), _lv(Data.level_need(lv)), gate], UiTheme.FONT_SMALL, UiTheme.RED, true)
			g.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(g)
		else:
			var first = int(rec.get("wins", 0)) <= 0
			var pay = "First win: +%d crystals" % int(l.reward) if first else "Won before (%s). Flying it again pays +%d." % [stars_text(int(rec.get("stars", 0))), maxi(10, int(round(float(l.reward) * Data.REPEAT_REWARD)))]
			col.add_child(UiTheme.label(pay + "   (reward needs %s+)" % _lv(Data.level_need(lv)), UiTheme.FONT_SMALL, UiTheme.GREEN))
	_spacer()
	var tip = UiTheme.label(Prompts.fmt("[fire] shoots. Fly through a glowing shape to pick it up. You fly your own whoop with club props: nothing breaks."), UiTheme.FONT_SMALL, UiTheme.FAINT)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(tip)
	var row2 = HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	col.add_child(row2)
	for b in [_button("Launch!", "launch"), _button("Back to the board", "board")]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		row2.add_child(b)
	_nav_row(buttons)
	_focus_keys.erase("intro")
	_open()


# --- Result card --------------------------------------------------------------------

func show_result(res: Dictionary) -> void:
	if str(res.id) == "online":
		_show_online_result(res)
		return
	_reset("result", 980.0, 760.0, "board")
	var l: Dictionary = arena.level
	var ex = str(res.format) == "exhibition"
	col.add_child(UiTheme.label(str(l.title).to_upper(), UiTheme.FONT_SMALL, UiTheme.GOLD, true))
	var title = "YOU WIN!" if res.won else "GROUNDED"
	if ex:
		title = ("LAST ONE FLYING: %d KNOCKOUTS" if str(res.reason) == "last_flying" else "%d KNOCKOUTS") % int(res.kos)
	elif str(res.reason) == "time" and not res.won:
		title = "OUT OF TIME"
	elif str(res.reason) == "survived":
		title = "STILL FLYING!"
	var head = UiTheme.heading(title)
	head.add_theme_font_size_override("font_size", 60)
	col.add_child(head)
	if res.won and bool(res.get("gated", false)):
		var lv: Dictionary = Data.LEVELS[clampi(int(res.level), 0, Data.LEVELS.size() - 1)]
		var nxt = " The next match is open." if int(res.level) < Data.LEVELS.size() - 1 else ""
		var g = UiTheme.label("Won at %s. The reward needs %s+: no crystals, and the match is not marked as won.%s" % [_lv(int(res.difficulty)), _lv(Data.level_need(lv)), nxt], UiTheme.FONT_BODY, UiTheme.RED, true)
		g.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(g)
	elif res.won and not ex:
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
	_nav_row(buttons)
	_focus_keys.erase("result")
	_open()


# --- Arcade ---------------------------------------------------------------------------------

func _count_name() -> String:
	return "None (free flight)" if _ex_count == 0 else str(_ex_count)


## Launches each pilot gets in Arcade (the player and every opponent alike),
## 1 to MAX_LIVES; kept with the club progress.
const MAX_LIVES := 6

func _ex_lives() -> int:
	return clampi(int(arena.progress.get("arcade_launches", Data.EXHIBITION_LIVES)), 1, MAX_LIVES)


func _lives_name() -> String:
	var n = _ex_lives()
	return "1 launch" if n == 1 else "%d launches" % n


func _ex_step(what: String, d: int) -> void:
	if what == "lives":
		arena.progress["arcade_launches"] = posmod(_ex_lives() - 1 + d, MAX_LIVES) + 1
	else:
		_ex_count = posmod(_ex_count + d, 4)
	if page != "arcade":
		return
	for b in buttons:
		if str(b.get_meta("key", "")) == "ex_count":
			b.get_meta("value").text = "◀   %s   ▶" % _count_name()
		if str(b.get_meta("key", "")) == "ex_lives":
			b.get_meta("value").text = "◀   %s   ▶" % _lives_name()
	_ex_refresh()


func _ex_text() -> String:
	if _ex_count == 0:
		return "Nobody else: %s to yourself" % _place()
	return "%s from the club, on %s, %s each" % [["One pilot", "Two pilots", "Three pilots"][_ex_count - 1], _diff_name(), _lives_name()]


func _ex_refresh() -> void:
	if _ex_names != null:
		_ex_names.text = _ex_text()
	var cur = get_viewport().gui_get_focus_owner()
	if facing != null and cur != null and str(cur.get_meta("key", "")) in ["ex_count", "ex_lives", "arcade_go"]:
		facing.text = _ex_text()


func show_arcade() -> void:
	_section = "arcade"
	_reset("arcade", 1000.0, 760.0, "home")
	var best = int(arena.progress.get("exhibition_best", 0))
	_page_head("ARCADE", "best: %d" % best if best > 0 else "")
	var s = UiTheme.label("A free-for-all, your way. Everyone gets the same launches, you and them; every knockout counts and pays %d crystals." % Data.EXHIBITION_PER_KO, 22, UiTheme.DIM)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(s)
	_gap(6)
	var venue = _venue_row()
	var count = _selector("Opponents", _count_name(), "ex_count", func(d): _press("ex_count", d))
	var diff = _diff_row()
	var lives = _selector("Launches each", _lives_name(), "ex_lives", func(d): _press("ex_lives", d))
	for b in [venue, count, diff, lives]:
		col.add_child(b)
	_ex_names = UiTheme.label("", 22, UiTheme.FAINT)
	_ex_names.clip_text = true
	var box = MarginContainer.new()
	box.add_theme_constant_override("margin_left", 26)
	box.add_child(_ex_names)
	col.add_child(box)
	_gap(6)
	var go = _button("Launch!", "arcade_go", null, 64.0)
	var back = _button("Back", "home")
	col.add_child(go)
	col.add_child(back)
	_spacer()
	_footer(col, 2, [["Stick / D-pad / Arrows", "Move"], ["◀ ▶", "Change"], ["A / Enter", "Select"], ["B / Esc", "Back"]])
	_help(count, _ex_text, "How many others are in the air with you: one, two or three. None: the place to yourself, to learn the cover and where the pickups are.")
	_help(lives, _ex_text, "How many launches every pilot gets, you and the club pilots alike. A pilot who has used them all stays down.")
	_help(go, _ex_text, func(): return "Fly into the green EXIT when you are done." if _ex_count == 0 else "Knock out as many as you can. It ends when you are out of launches, or when they all are.")
	_help(back, "", "")
	_nav_col(buttons)
	_first = go
	_open()
	_ex_refresh()


# --- Getting around ---------------------------------------------------------------------
# Stick, D-pad and arrows are walked here (not by the engine's focus
# neighbours), so every page gets the same rules: up / down along a list,
# left / right between things side by side, and left / right on a row that
# holds a value changes the value.

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion and event.relative.length_squared() > 0.0:
		_mouse_ms = Time.get_ticks_msec()
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		get_viewport().set_input_as_handled()
		if not event.is_echo() and back_action != "":
			_press(back_action)
		return
	if event is InputEventKey and get_viewport().gui_get_focus_owner() is LineEdit:
		return                # typing an address: the keys are the text box's
	var step = _dir_step(event)
	if step != Vector2i.ZERO:
		get_viewport().set_input_as_handled()
		_move(step)
		return
	if _is_dir_event(event):
		get_viewport().set_input_as_handled()      # (a stick at rest, a held arrow: never the engine's own focus walk)
		return
	if event.is_action_pressed("ui_accept"):
		var fo = get_viewport().gui_get_focus_owner()
		if fo == null or not (fo in buttons):
			_focus_start()
			get_viewport().set_input_as_handled()


func _move(step: Vector2i) -> void:
	var cur = get_viewport().gui_get_focus_owner()
	if cur == null or not (cur in buttons):
		_focus_start()
		return
	if step.x != 0 and cur.has_meta("cycle"):
		cur.get_meta("cycle").call(step.x)
		return
	var to = cur.get_meta("nav", {}).get(step)
	if to is Callable:
		to = to.call()
	if to is Control and is_instance_valid(to) and to != cur:
		to.grab_focus()


func _is_dir_event(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		return event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]
	if event is InputEventJoypadButton:
		return event.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
	if event is InputEventKey and event.pressed:
		for a in ["ui_up", "ui_down", "ui_left", "ui_right"]:
			if event.is_action_pressed(a, true):
				return true
	return false


## The direction this event freshly asks for (zero: none). A held arrow key
## repeats up / down; a stick push counts once until it comes back.
func _dir_step(event: InputEvent) -> Vector2i:
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_DPAD_UP:
				return Vector2i(0, -1)
			JOY_BUTTON_DPAD_DOWN:
				return Vector2i(0, 1)
			JOY_BUTTON_DPAD_LEFT:
				return Vector2i(-1, 0)
			JOY_BUTTON_DPAD_RIGHT:
				return Vector2i(1, 0)
	if event is InputEventKey and event.pressed:
		for a in [["ui_up", Vector2i(0, -1)], ["ui_down", Vector2i(0, 1)], ["ui_left", Vector2i(-1, 0)], ["ui_right", Vector2i(1, 0)]]:
			if event.is_action_pressed(a[0], true):
				return a[1] if (not event.echo or a[1].y != 0) else Vector2i.ZERO
	if event is InputEventJoypadMotion and _is_dir_event(event):
		var was = int(_axis.get(event.axis, 0))
		var now = was
		if absf(event.axis_value) < 0.3:
			now = 0
		elif absf(event.axis_value) >= 0.6:
			now = 1 if event.axis_value > 0.0 else -1
		_axis[event.axis] = now
		if now != 0 and now != was:
			return Vector2i(now, 0) if event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X] else Vector2i(0, now)
	return Vector2i.ZERO


# --- Multiplayer (netplay/session.gd) --------------------------------------------------------

func close() -> void:
	visible = false
	get_tree().paused = false


func _session():
	if _net == null or not is_instance_valid(_net):
		_net = arena.online_session()
		_net.lobby_changed.connect(func():
			if visible and page == "lobby":
				show_lobby())
		_net.hosts_changed.connect(func():
			if visible and page == "lan":
				show_lan())
		if _net.steam != null:
			_net.steam.failed.connect(func(why):
				if visible and page in ["lobby", "multiplayer", "lan"]:
					show_multiplayer(why))
	return _net


## The name the others see: the save's own name if it was ever given one.
func _my_name() -> String:
	var n = ""
	if arena.drone != null and arena.drone.inventory is Dictionary:
		n = str(arena.drone.inventory.get("name", ""))
	if n == "" or n == "Tiny Drone":
		n = "Pilot %d" % (10 + randi() % 90)
	return n


func _mp_press(action: String, arg = null) -> void:
	var net = _session()
	match action:
		"multiplayer":
			show_multiplayer()
		"mp_lan":
			show_lan()
		"mp_host_lan":
			var err = net.host_lan(_my_name())
			if err != "":
				show_multiplayer(err)
			else:
				show_lobby()
		"mp_join":
			var err = net.join_lan(str(arg[0]), _my_name(), int(arg[1]))
			if err != "":
				show_multiplayer(err)
			else:
				show_lobby()
		"mp_join_addr":
			var text = _addr.text.strip_edges() if _addr != null and is_instance_valid(_addr) else ""
			if text == "":
				return
			_last_addr = text
			var port = net.PORT
			if text.count(":") == 1:
				port = int(text.get_slice(":", 1))
				text = text.get_slice(":", 0)
			var err = net.join_lan(text, _my_name(), port)
			if err != "":
				show_multiplayer(err)
			else:
				show_lobby()
		"mp_host_steam":
			net.close()
			net.status = "Opening a Steam lobby…"
			net.steam.host(false)
			show_lobby()
		"mp_quick":
			net.close()
			net.status = "Looking for a match…"
			net.steam.quick_match()
			show_lobby()
		"mp_invite":
			net.steam.invite()
		"mp_leave":
			net.close()
			show_multiplayer()
		"mp_cfg":
			_mp_cfg(str(arg[0]), int(arg[1]))
		"mp_start":
			if net.is_host and net.active:
				close()
				net.start_match()


func _mp_cfg(key: String, d: int) -> void:
	var net = _session()
	if not net.is_host:
		return
	match key:
		"venue":
			var order: Array = Data.VENUE_ORDER
			net.set_cfg("venue", order[posmod(maxi(order.find(str(net.cfg.venue)), 0) + d, order.size())])
		"target":
			var t: Array = net.TARGETS
			net.set_cfg("target", t[posmod(maxi(t.find(int(net.cfg.target)), 0) + d, t.size())])
		"fill":
			var room = net.MAX_PLAYERS - net.players.size()
			net.set_cfg("fill", posmod(mini(int(net.cfg.fill), room) + d, room + 1))
		"difficulty":
			net.set_cfg("difficulty", posmod(int(net.cfg.difficulty) + d, 4))


## The session ended from the other side (arena.online_closed decides which page follows).
func online_closed(_reason: String) -> void:
	pass


func show_multiplayer(msg := "") -> void:
	var net = _session()
	net.stop_listening()
	_reset("multiplayer", 900.0, 640.0, "home")
	_page_head("MULTIPLAYER")
	var say = UiTheme.label(msg if msg != "" else "A free-for-all for up to four players. Club pilots can fill the empty seats.", 22, UiTheme.GOLD if msg != "" else UiTheme.DIM)
	say.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(say)
	_gap(10)
	var host = _button("Host a game", "mp_host_lan", null, 70.0)
	_row_label(host, "this network", 22, UiTheme.FAINT, 0.0, true)
	_help(host, "You run the match on this computer", "Anyone on the same network sees your game under Join a game. Further away, they type this computer's address (port %d must be reachable)." % net.PORT)
	var join = _button("Join a game", "mp_lan", null, 70.0)
	_row_label(join, "this network, or an address", 22, UiTheme.FAINT, 0.0, true)
	_help(join, "", "Lists the games being hosted on your network. You can also type an address.")
	col.add_child(host)
	col.add_child(join)
	if net.steam_ready():
		var inv = _button("Play with friends", "mp_host_steam", null, 70.0)
		_row_label(inv, "Steam", 22, UiTheme.FAINT, 0.0, true)
		_help(inv, "A lobby your Steam friends can join", "Opens a lobby and lets you invite friends from the Steam overlay. Friends can also join from your name in their friends list.")
		var quick = _button("Quick match", "mp_quick", null, 70.0)
		_row_label(quick, "Steam", 22, UiTheme.FAINT, 0.0, true)
		_help(quick, "Against anyone who is waiting", "Joins an open game if there is one. If not, opens one for others to find: add club pilots and fly while you wait.")
		col.add_child(inv)
		col.add_child(quick)
	else:
		_gap(6)
		col.add_child(UiTheme.label("Steam is not running here: inviting friends and quick matches need it.", 20, UiTheme.FAINT))
	_gap(10)
	var back = _button("Back", "home", null, 54.0)
	col.add_child(back)
	_spacer()
	_footer(col, 2, [["A / Enter", "Select"], ["B / Esc", "Back"]])
	_nav_col(buttons)
	_first = host
	_open()


func show_lan() -> void:
	var net = _session()
	net.start_listening()
	_reset("lan", 900.0, 640.0, "multiplayer")
	_page_head("JOIN A GAME")
	var list: Array = net.hosts.keys()
	list.sort()
	if list.is_empty():
		col.add_child(UiTheme.label("Looking for games on this network…", 22, UiTheme.DIM))
	for ip in list:
		var h: Dictionary = net.hosts[ip]
		var b = _button("%s's game" % str(h.name), "mp_join", [str(ip), int(h.port)], 64.0, "host:" + str(ip))
		_row_label(b, "%s   %d / %d%s" % [str(Data.VENUES.get(str(h.venue), {}).get("name", "")), int(h.n), int(h.max), "   in a match" if bool(h.busy) else ""], 22, UiTheme.FAINT, 0.0, true)
		_help(b, str(ip), "Join this game. If a match is being flown you wait in the lobby for the next one.")
		col.add_child(b)
	_gap(10)
	col.add_child(UiTheme.label("Or type an address (keyboard):", 20, UiTheme.FAINT))
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	_addr = LineEdit.new()
	_addr.placeholder_text = "192.168.1.20"
	_addr.text = _last_addr
	_addr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_addr.custom_minimum_size.y = 50.0
	_addr.add_theme_font_size_override("font_size", 24)
	_addr.text_submitted.connect(func(_t): _press("mp_join_addr"))
	row.add_child(_addr)
	var go = _button("Join", "mp_join_addr", null, 50.0)
	go.custom_minimum_size.x = 160.0
	_help(go, "", "Join the game at the address typed on the left.")
	row.add_child(go)
	var back = _button("Back", "multiplayer", null, 54.0)
	col.add_child(back)
	_spacer()
	_footer(col, 2, [["A / Enter", "Select"], ["B / Esc", "Back"]])
	_nav_col(buttons)
	_first = buttons[0]
	_open()


func show_lobby() -> void:
	var net = _session()
	net.stop_listening()
	_reset("lobby", 900.0, 760.0, "mp_leave")
	_page_head("LOBBY", "Steam" if net.transport == "steam" else ("This network" if net.active else ""))
	var plist: Array = net.player_list()
	var host_name = ""
	for p in plist:
		if p.host:
			host_name = str(p.name)
	if not net.active or plist.is_empty():
		col.add_child(UiTheme.label(str(net.status) if str(net.status) != "" else "Connecting…", 26, UiTheme.DIM))
	for i in net.MAX_PLAYERS:
		if i < plist.size():
			var p: Dictionary = plist[i]
			var tags = []
			if p.host:
				tags.append("host")
			if p.me:
				tags.append("you")
			var l = UiTheme.label("●  %s%s" % [str(p.name), "   (" + ", ".join(tags) + ")" if not tags.is_empty() else ""], 28, net.COLORS[int(p.slot) % net.COLORS.size()], true)
			col.add_child(l)
		elif net.active and not plist.is_empty():
			var fill = i < plist.size() + int(net.cfg.get("fill", 0))
			col.add_child(UiTheme.label("○  a club pilot" if fill else "○  open seat", 26, UiTheme.FAINT))
	_gap(8)
	var place_name = str(Data.VENUES.get(str(net.cfg.get("venue", "gym")), {}).get("name", ""))
	var diff_name = str(Data.DIFFICULTY[clampi(int(net.cfg.get("difficulty", 1)), 0, 3)])
	if net.active and net.is_host:
		var pl = _selector("Place", place_name, "venue", func(d): _press("mp_cfg", ["venue", d]), 50.0)
		_help(pl, "", str(VENUE_BLURB.get(str(net.cfg.venue), "")))
		var tg = _selector("Knockouts to win", str(int(net.cfg.target)), "target", func(d): _press("mp_cfg", ["target", d]), 50.0)
		_help(tg, "", "The first pilot to knock out this many wins. Ten minutes at most.")
		var fl = _selector("Club pilots", str(mini(int(net.cfg.fill), net.MAX_PLAYERS - plist.size())), "fill", func(d): _press("mp_cfg", ["fill", d]), 50.0)
		_help(fl, "", "Club pilots to fill the empty seats, flown by this computer.")
		var df = _selector("Their difficulty", diff_name, "difficulty", func(d): _press("mp_cfg", ["difficulty", d]), 50.0)
		_help(df, "", "How sharp the club pilots are: Club (gentle), Pro, Ace, or Unfair (no handicap).")
		for b in [pl, tg, fl, df]:
			col.add_child(b)
		_gap(6)
		var alone = plist.size() + int(net.cfg.fill) < 2
		var start = _button("Start the match", "" if alone else "mp_start", null, 70.0, "start")
		if alone:
			_lock(start)
			_help(start, "", "Nobody to fly against yet: wait for someone to join, or add a club pilot.")
		else:
			_help(start, "", "Launches everyone in the lobby.")
		col.add_child(start)
		_first = start
		if net.transport == "steam":
			var inv = _button("Invite friends", "mp_invite", null, 54.0)
			_help(inv, "", "Opens the Steam overlay's invite list.")
			col.add_child(inv)
	elif net.active and not plist.is_empty():
		var line = "%s   ·   first to %d   ·   %d club pilot%s" % [place_name, int(net.cfg.target), int(net.cfg.fill), "" if int(net.cfg.fill) == 1 else "s"]
		col.add_child(UiTheme.label(line, 24, UiTheme.WHITE))
		var wait = "A match is being flown. You are in the next one." if net.in_match else "Waiting for %s to start the match…" % host_name
		col.add_child(UiTheme.label(wait, 24, UiTheme.GOLD))
	_spacer()
	var leave = _button("Leave the lobby", "mp_leave", null, 54.0)
	col.add_child(leave)
	_footer(col, 2, [["Stick / D-pad", "Move"], ["◀ ▶", "Change"], ["A / Enter", "Select"], ["B / Esc", "Leave"]])
	_nav_col(buttons)
	if _first == null:
		_first = leave
	_open()


func _show_online_result(res: Dictionary) -> void:
	_reset("result", 900.0, 640.0, "lobby")
	col.add_child(UiTheme.label("FREE-FOR-ALL", UiTheme.FONT_SMALL, UiTheme.GOLD, true))
	var title = "YOU WIN!" if res.won else ("%s WINS" % str(res.winner) if str(res.winner) != "" else "NO WINNER")
	if str(res.reason) == "left":
		title = "EVERYONE ELSE LEFT"
	var head = UiTheme.heading(title)
	head.add_theme_font_size_override("font_size", 56)
	col.add_child(head)
	_gap(6)
	var list: Array = arena.fighters.duplicate()
	list.sort_custom(func(a, b): return a.kos > b.kos)
	for f in list:
		if not is_instance_valid(f):
			continue
		col.add_child(UiTheme.label("%-12s   %d knockouts   knocked out %d" % [str(f.display), int(f.kos), int(f.falls)], 26, f.color, f == arena.seat))
	_gap(6)
	col.add_child(UiTheme.label("Time %s      On target %d %%" % [Data.fmt_time(float(res.time)), int(round(float(res.acc)))], UiTheme.FONT_SMALL, UiTheme.WHITE))
	_spacer()
	var b = _button("Back to the lobby", "lobby", null, 60.0)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(b)
	_nav_col(buttons)
	_first = b
	_focus_keys.erase("result")
	_open()

