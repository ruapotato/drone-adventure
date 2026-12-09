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
var _ex_tier := 0
var _ex_names: Label = null
var _focus_keys := {}         # page -> key of the item last focused there (so coming back lands where you were)
var _stay := ""               # the sub-panel to come back to when the arena reopens the board after a setting changed
var _ladder_key := ""         # the ladder row last focused (down from the venue cards returns to it)
var _slim := {}               # the theme's button boxes, with less padding (the board's rows)
var _axis := {}               # stick axis -> -1 / 0 / 1 (a push counts once)

## One line of flavour per venue (its rules are read from arena_data.gd VENUES).
const VENUE_BLURB := {
	"gym": "The club's hall: cardboard forts and the big hoop.",
	"mansion": "A big old house on four floors, with secret ways.",
	"neon": "A laser-tag maze under blacklight. Paint glows.",
}
## What is known about a net version, by its label on arena.gd NET_FILES (any other label: no extra words).
const NET_BLURB := {
	"Original": "The first one.",
	"Mk II": "A later one that hunts faster and shoots straighter.",
	"Low and slow": "An odd specialist that creeps along the floor and aims carefully.",
	"General": "One brain trained for any building and any gun, not for this venue. It also hears roughly where you are through walls.",
	"Manor net": "Trained in this house, with its gun.",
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
	b.mouse_entered.connect(func(): b.grab_focus())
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
		"ex_count":
			_ex_step("count", int(arg) if arg is int else 1)
			return
		"ex_tier":
			_ex_step("tier", int(arg) if arg is int else 1)
			return
		"ex_setup":
			_focus_keys.erase("exhibition")       # a sub-panel opens on its first item, not where it was left last time
			show_exhibition()
			return
		"options":
			_focus_keys.erase("options")
			show_options()
			return
		"board_back":         # out of a sub-panel: nothing changed in the arena
			_stay = ""
			show_board()
			return
	# A setting changed on the options panel: the arena reopens the board, and the board hands back to the panel.
	_stay = page if page == "options" and action in ["brains", "net_ver", "telemetry"] else ""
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

## The label of the weights The Net itself flies with in the venue that is up.
func net_label() -> String:
	var path = str(arena.net_path())
	for row in arena.net_files():
		if str(row[1]) == path:
			return str(row[0])
	return "?"


## Who flies the other whoops in a match of this format, here, as things are
## set: the kind of brain and, for a net, which one. (`who` all "net": The Net
## itself, which always flies as a net.)
func pilots_text(fmt: String, who: Array = []) -> String:
	if fmt == "free":
		return "Nobody else flies"
	var only_net = not who.is_empty()
	for id in who:
		if str(id) != "net":
			only_net = false
	if only_net:
		return "Pilots: The Net itself (this venue's: %s)" % net_label()
	if arena.net_brains(fmt):
		return "Pilots: Net (%s)" % str(arena.net_files()[arena.net_ver()][0])
	if str(arena.net_files()[arena.net_ver()][1]) == "":
		return "Pilots: Classic (no net here)"
	if not bool(arena.progress.get("classic", false)):
		return "Pilots: Classic (the hoop and the shuttle always are)"
	return "Pilots: Classic"


## The same for a venue that may not be the one that is up (its own remembered net version).
func _pilots_at(id: String) -> String:
	var rows: Array = arena.NET_FILES.get(id, [])
	if rows.is_empty():
		rows = arena.NET_FILES["gym"]
	var row = rows[clampi(int(arena.progress.get("net_ver" if id == "gym" else "net_ver_" + id, 0)), 0, rows.size() - 1)]
	if str(row[1]) == "":
		return "Pilots: Classic (no net here)"
	if bool(arena.progress.get("classic", false)):
		return "Pilots: Classic"
	return "Pilots: Net (%s)" % str(row[0])


func _diff_name() -> String:
	return str(Data.DIFFICULTY[clampi(int(arena.progress.get("difficulty", 1)), 0, 3)])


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


func _venue_help(id: String) -> String:
	var r: Dictionary = Data.rules(id)
	var gun = "the gun is the usual one"
	if float(r.heat_max) > 0.0:
		gun = "the gun overheats after %d rounds in a row, so the pickups matter" % int(r.heat_max)
	elif float(r.pellet_gravity) > 0.0:
		gun = "the gun fires paintballs that fly slow and drop"
	var s = "%s: a duel is first to %d, a round takes off %d hit points, and %s." % [str(r.name), int(r.duel_target), int(r.pellet_damage), gun]
	if id != "gym":
		s += " The hoop and the shuttle matches stay in the gym."
	if id == str(arena.venue):
		return s + " You are here."
	return s + " Select to fly here."


func _card_box(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(width)
	sb.border_color = border
	return sb


## A place to fly, as a card: its name, a line about it, its rules, who flies there.
func _venue_card(id: String) -> Button:
	var here = id == str(arena.venue)
	var b = _button("", "", null, 164.0, "venue:" + id)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func():
		if id == str(arena.venue):
			_move(Vector2i(0, 1))          # already here: on to what to fly
		else:
			_press("venue", id))
	var edge = UiTheme.GOLD_DIM if here else Color(1, 1, 1, 0.12)
	b.add_theme_stylebox_override("normal", _card_box(Color(1, 1, 1, 0.07 if here else 0.03), edge, 2))
	b.add_theme_stylebox_override("hover", _card_box(Color(1, 1, 1, 0.1), edge, 2))
	b.add_theme_stylebox_override("pressed", _card_box(Color(1.0, 0.82, 0.3, 0.2), UiTheme.GOLD, 3))
	b.add_theme_stylebox_override("focus", _card_box(UiTheme.ROW_FOCUS, UiTheme.GOLD, 3))
	var m = MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", 20)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 10)
	b.add_child(m)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(v)
	var top = HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var nm = UiTheme.label(str(Data.rules(id).name), 30, UiTheme.WHITE if here else UiTheme.DIM, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	if here:
		top.add_child(UiTheme.label("●  YOU ARE HERE", 20, UiTheme.GOLD, true))
	var bl = UiTheme.label(str(VENUE_BLURB.get(id, "")), 22, UiTheme.DIM)
	bl.clip_text = true
	v.add_child(bl)
	var ch = UiTheme.label(_venue_chips(id), 20, UiTheme.GREEN)
	ch.clip_text = true
	v.add_child(ch)
	var pl = UiTheme.label(_pilots_at(id), 20, UiTheme.FAINT)
	pl.clip_text = true
	v.add_child(pl)
	for c in [nm, bl, ch, pl]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help(b, _pilots_at(id), _venue_help(id))
	return b


# --- The board -----------------------------------------------------------------------
# Top to bottom, in the order the questions come: WHERE (a card per venue),
# WHAT (the ladder on the left; the other kinds of match on the right), AGAINST
# WHOM (how sharp the pilots are, and the rarely touched pilot options behind
# their own panel), and the way out. The footer says who you are about to
# face and what the focused item is.

func show_board() -> void:
	if _stay == "options":
		_stay = ""
		show_options()
		return
	if page == "result":
		_focus_keys.erase("board")       # a match was just flown: start on the next one to win
	_reset("board", 1800.0, 1030.0, "leave")
	var done: bool = arena.ladder_done()
	var here := str(arena.venue)
	var place := "the gym" if here == "gym" else ("the manor" if here == "mansion" else "the pit")
	# Title, the promise, the stars.
	var top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 24)
	col.add_child(top)
	var head = UiTheme.heading("WHOOP CLUB DOGFIGHTS")
	head.add_theme_font_size_override("font_size", 44)
	top.add_child(head)
	var promise = UiTheme.label("Airsoft only: nothing in here costs you a prop or a crystal.", 20, UiTheme.FAINT)
	promise.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	promise.size_flags_vertical = Control.SIZE_SHRINK_END
	promise.clip_text = true
	top.add_child(promise)
	var stars = 0
	for l in Data.LEVELS:
		stars += clampi(int(arena._rec(str(l.id)).get("stars", 0)), 0, 3)
	var tally = UiTheme.label(("CLUB CHAMPION   " if done else "") + "★ %d / %d" % [stars, Data.LEVELS.size() * 3], 26, UiTheme.GOLD, true)
	tally.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(tally)
	# 1. Where.
	col.add_child(_caption("1   WHERE", "the club flies in three places; each has its own rules"))
	var cards_row = HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 14)
	col.add_child(cards_row)
	var cards: Array = []
	for id in Data.VENUE_ORDER:
		var c = _venue_card(str(id))
		cards_row.add_child(c)
		cards.append(c)
	_gap(2)
	var body = HBoxContainer.new()
	body.add_theme_constant_override("separation", 30)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	var left = VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(left)
	var right = VBoxContainer.new()
	right.add_theme_constant_override("separation", 4)
	right.custom_minimum_size.x = 540
	body.add_child(right)
	# 2. What: the ladder.
	left.add_child(_caption("2   WHAT: THE LADDER", "ten matches; winning one opens the next"))
	var levels: Array = []
	var first_open: Button = null
	for i in Data.LEVELS.size():
		var l: Dictionary = Data.LEVELS[i]
		var rec: Dictionary = arena._rec(str(l.id))
		var open: bool = arena.unlocked(i)
		var won = int(rec.get("wins", 0)) > 0
		var fmt = str(l.format)
		var away = fmt in Data.GYM_FORMATS and here != "gym"
		var b = _button("%2d   %s" % [i + 1, str(l.title)], "play" if open else "", i, 50.0, "play:%d" % i)
		var mid_text = "Win match %d to unlock" % i
		if open:
			mid_text = "%s  ·  %s" % [FORMAT_NAMES.get(fmt, ""), _who(l)] + ("  ·  in the gym" if away else "")
		_row_label(b, mid_text, 22, UiTheme.DIM if open else UiTheme.FAINT, 410.0)
		var right_text = "locked"
		if won:
			right_text = "%s   %s   %s" % [stars_text(int(rec.get("stars", 0))), Data.fmt_time(float(rec.get("best", 0.0))), str(Data.DIFFICULTY[clampi(int(rec.get("tier", 1)), 0, 3)])]
		elif open:
			right_text = "+%d crystals" % int(l.reward)
		_row_label(b, right_text, 22, UiTheme.GOLD if won else (UiTheme.GREEN if open else UiTheme.FAINT), 0.0, true)
		if not open:
			_lock(b)
			_help(b, "Locked", "Win match %d (%s) to open this one." % [i, str(Data.LEVELS[i - 1].title)])
		else:
			# (A duel's target and words change with the venue; the hoop and the shuttle are always the gym's.)
			var rule = str(l.rule) if fmt in Data.GYM_FORMATS else str(arena._venue_level(l).rule)
			if away:
				rule += " Flown in the gym, by the gym's rules."
			_help(b, "Match %d  ·  %s  ·  %s, on %s" % [i + 1, "The Gym" if away else str(arena.rules.name), pilots_text(fmt, l.who), _diff_name()], rule)
		b.focus_entered.connect(func(): _ladder_key = "play:%d" % i)
		left.add_child(b)
		levels.append(b)
		if open and not won and first_open == null:
			first_open = b
	# The other kinds of match.
	right.add_child(_caption("OR FLY SOMETHING ELSE"))
	var best = int(arena.progress.get("exhibition_best", 0))
	var ex = _button("Exhibition", "ex_setup" if done else "", null, 50.0, "ex_setup")
	_row_label(ex, ("best: %d" % best if best > 0 else "endless") if done else "locked", 22, UiTheme.FAINT, 0.0, true)
	if done:
		_help(ex, "You choose who turns up, on the next card", "Endless free-for-all: pick how many and how good. Three launches; every knockout counts. Best so far: %d." % best)
	else:
		_lock(ex)
		_help(ex, "Locked", "Win all ten ladder matches and the exhibition matches open: an endless free-for-all against whoever you choose.")
	var duel = _button("Duel The Net", "net_duel", null, 50.0)
	_row_label(duel, net_label(), 22, UiTheme.FAINT, 220.0, true)
	_help(duel, pilots_text("duel", ["net"]) + ", no handicap", "One on one with The Net, the learned brain itself. First to two knockouts, random launch pads every round. Which net it is depends on the venue (Pilot options).")
	var free = _button("Free flight", "free", null, 50.0)
	_row_label(free, "no opponents", 22, UiTheme.FAINT, 0.0, true)
	_help(free, "Nobody else: %s to yourself" % place, "Learn the cover, the ways through and where the pickups are. Fly into the green EXIT when you are done.")
	for b in [ex, duel, free]:
		right.add_child(b)
	_gap(8, right)
	# 3. Against whom.
	right.add_child(_caption("3   AGAINST WHOM"))
	var who_now = UiTheme.label(pilots_text("duel"), 22, UiTheme.WHITE)
	who_now.clip_text = true
	var who_box = MarginContainer.new()
	who_box.add_theme_constant_override("margin_left", 26)
	who_box.add_child(who_now)
	right.add_child(who_box)
	var diff = _selector("Difficulty", _diff_name(), "difficulty", func(d): _press("difficulty", d), 50.0)
	_help(diff, pilots_text("duel") + ", on " + _diff_name(), "How sharp the club pilots' hands and eyes are: Club (gentle), Pro (a real fight), Ace, or Unfair (no handicaps at all). Same whoops, same gun. The ladder shows the hardest setting each match was won on.")
	var opts = _button("Pilot options", "options", null, 50.0)
	_row_label(opts, "brains, net version, match log", 20, UiTheme.FAINT, 220.0, true)
	_help(opts, pilots_text("duel"), "Rarely needed: who flies the club whoops (the learned Net or the hand-written Classic pilots), which trained net this venue uses, and the match log.")
	right.add_child(diff)
	right.add_child(opts)
	_spacer(right)
	var leave = _button("Leave " + place, "leave", null, 50.0)
	_row_label(leave, "B / Esc", 20, UiTheme.FAINT, 0.0, true)
	_help(leave, "", "Back outside, exactly as you came in.")
	right.add_child(leave)
	_footer(col, 2, [["Stick / D-pad / Arrows", "Move"], ["◀ ▶", "Change a setting"], ["A / Enter", "Select"], ["B / Esc", "Leave " + place]])
	# The ways around: the cards side by side, the ladder under them, the other column beside it.
	var side: Array = [ex, duel, free, diff, opts, leave]
	_first = first_open if first_open != null else ex
	var to_ladder = func():
		for b in levels:
			if str(b.get_meta("key")) == _ladder_key:
				return b
		return first_open if first_open != null else levels[0]
	_nav_row(cards)
	for i in cards.size():
		_nav(cards[i], Vector2i(0, 1), to_ladder if i < cards.size() - 1 else ex)
	for i in levels.size():
		var b: Button = levels[i]
		_nav(b, Vector2i(0, -1), levels[i - 1] if i > 0 else cards[0])
		_nav(b, Vector2i(0, 1), levels[mini(i + 1, levels.size() - 1)])
		_nav(b, Vector2i(1, 0), func(): return _nearest(side, b))
	for i in side.size():
		var b: Button = side[i]
		_nav(b, Vector2i(0, -1), side[i - 1] if i > 0 else cards[cards.size() - 1])
		_nav(b, Vector2i(0, 1), side[mini(i + 1, side.size() - 1)])
		_nav(b, Vector2i(-1, 0), func(): return _nearest(levels, b))
	_open()


# --- Pilot options (a sub-panel of the board) -------------------------------------------

func show_options() -> void:
	_reset("options", 1100.0, 740.0, "board_back")
	var head = UiTheme.heading("PILOT OPTIONS")
	head.add_theme_font_size_override("font_size", 44)
	col.add_child(head)
	var sub = UiTheme.label("Who flies the other whoops. You are at %s; each venue remembers its own net." % str(arena.rules.name), 22, UiTheme.DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(sub)
	_gap(8)
	var files: Array = arena.net_files()
	var ver: int = arena.net_ver()
	var none_here = str(files[ver][1]) == ""
	var classic = bool(arena.progress.get("classic", false))
	var brains = _selector("Brains", "Classic" if classic else "Net", "brains", func(_d): _press("brains"))
	var brains_help = "Net (the default): every club pilot flies with the learned brain, each held back a little in their own way. Classic: the old hand-written pilots. The hoop and the shuttle matches are always flown the classic way."
	if none_here:
		brains_help = "This venue's net version is set to none, so the classic pilots fly here whatever this says. " + brains_help
	var ver_b = _selector("Net version here", str(files[ver][0]), "net_ver", func(d): _press("net_ver", d), 54.0, files.size() > 1)
	var ver_help = "Which trained brain the net pilots (and The Net itself) fly with at %s: %s. " % [str(arena.rules.name), "%d of %d" % [ver + 1, files.size()] if files.size() > 1 else "the only one here"]
	ver_help += "No net: the hand-written classic pilots fly here." if none_here else str(NET_BLURB.get(str(files[ver][0]), ""))
	var log_b = _selector("Match log", "Off" if bool(arena.progress.get("telemetry_off", false)) else "On", "telemetry", func(_d): _press("telemetry"))
	var back = _button("Back to the board", "board_back")
	var now = func(): return "%s   ·   The Net itself: %s" % [pilots_text("duel"), net_label()]
	_help(brains, now, brains_help)
	_help(ver_b, now, ver_help)
	_help(log_b, now, "Each match you fly is logged to a file on this computer (what hit what, where and when) so the club pilots can be tuned against real play. Nothing leaves the machine.")
	_help(back, now, "")
	for b in [brains, ver_b, log_b]:
		col.add_child(b)
	_gap(8)
	col.add_child(back)
	_spacer()
	_footer(col, 3, [["Stick / D-pad / Arrows", "Move"], ["◀ ▶", "Change"], ["A / Enter", "Select"], ["B / Esc", "Back"]])
	_nav_col(buttons)
	_first = brains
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
	col.add_child(UiTheme.label("%s, on %s" % [pilots_text(str(l.format), l.who), _diff_name()] if str(l.format) != "free" else pilots_text("free"), 22, UiTheme.GOLD, true))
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
	_nav_row(buttons)
	_focus_keys.erase("result")
	_open()


# --- Exhibition set-up (a sub-panel of the board) ----------------------------------------

## A tier's name, with nothing left to guess: "The Net" is whichever net this venue is set to.
func _tier_name(i: int) -> String:
	var name = str(Data.TIERS[i][0])
	for id in Data.TIERS[i][1]:
		if str(id) != "net":
			return name
	return "%s (this venue's: %s)" % [name, net_label()]


func _ex_step(what: String, d: int) -> void:
	if what == "count":
		_ex_count = posmod(_ex_count - 1 + d, 3) + 1
	else:
		_ex_tier = posmod(_ex_tier + d, Data.TIERS.size())
	if page != "exhibition":
		return
	for b in buttons:
		if str(b.get_meta("key", "")) == "ex_count":
			b.get_meta("value").text = "◀   %d   ▶" % _ex_count
		elif str(b.get_meta("key", "")) == "ex_tier":
			b.get_meta("value").text = "◀   %s   ▶" % _tier_name(_ex_tier)
	_ex_refresh()


func _ex_refresh() -> void:
	var names = []
	for id in Data.TIERS[_ex_tier][1]:
		var n = str(Data.PILOTS[id]["call"])
		if not (n in names):
			names.append(n)
	if _ex_names != null:
		_ex_names.text = "%d of:  %s" % [_ex_count, ", ".join(names)]
	if facing != null:
		facing.text = "%s  ·  %s, on %s" % [str(arena.rules.name), pilots_text("exhibition", Data.TIERS[_ex_tier][1]), _diff_name()]


func show_exhibition(focus := 0) -> void:
	_reset("exhibition", 1100.0, 720.0, "board_back")
	_ex_tier = clampi(_ex_tier, 0, Data.TIERS.size() - 1)
	var head = UiTheme.heading("EXHIBITION")
	head.add_theme_font_size_override("font_size", 44)
	col.add_child(head)
	var s = UiTheme.label("Endless free-for-all at %s. Three launches; every knockout counts (and pays %d crystals). Best so far: %d." % [str(arena.rules.name), Data.EXHIBITION_PER_KO, int(arena.progress.get("exhibition_best", 0))], 22, UiTheme.DIM)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(s)
	_gap(8)
	var count = _selector("Opponents", str(_ex_count), "ex_count", func(d): _press("ex_count", d))
	var tier = _selector("Who turns up", _tier_name(_ex_tier), "ex_tier", func(d): _press("ex_tier", d))
	col.add_child(count)
	col.add_child(tier)
	_ex_names = UiTheme.label("", 22, UiTheme.FAINT)
	_ex_names.clip_text = true
	var box = MarginContainer.new()
	box.add_theme_constant_override("margin_left", 26)
	box.add_child(_ex_names)
	col.add_child(box)
	_gap(8)
	var go = _button("Launch!", "exhibition", func(): return [_ex_count, _ex_tier])
	var back = _button("Back to the board", "board_back")
	col.add_child(go)
	col.add_child(back)
	_spacer()
	_footer(col, 2, [["Stick / D-pad / Arrows", "Move"], ["◀ ▶", "Change"], ["A / Enter", "Select"], ["B / Esc", "Back"]])
	for pair in [[count, "How many others are in the air with you: one, two or three."], [tier, "How good they are. The Net is the learned brain itself, with no handicap: whichever net this venue is set to (Pilot options on the board)."],
			[go, "Knock out as many as you can before you are grounded three times."], [back, ""]]:
		_help(pair[0], func(): return facing.text if facing != null else "", pair[1])
	_nav_col(buttons)
	_first = go
	if focus > 0 and focus < buttons.size():
		_focus_keys["exhibition"] = str(buttons[focus].get_meta("key"))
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
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		get_viewport().set_input_as_handled()
		if not event.is_echo() and back_action != "":
			_press(back_action)
		return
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
