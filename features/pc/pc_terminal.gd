extends Control
## The terminal app of the house computers (features/pc). Adapted from the
## terminal of Tux Rocket Science (scripts/os/terminal.gd, same author): no
## LineEdit, the transcript and the line being typed are one buffer drawn by
## the same code, with a block cursor where the next character lands.
## History on Up / Down, Tab completes, Ctrl+L clears.
##
## Pad: a command palette along the bottom (Left / Right picks a command,
## A runs it), so the shell is usable without a keyboard.
##
## App contract (pc_os.gd): mono, machine (pc_shell.gd), os_key(e),
## os_mouse(e), os_pad(button) -> bool, hint() -> String, on_action(String).

var mono: Font
var machine = null                 # pc_shell.gd
var on_action: Callable = func(_a: String) -> void: pass

const BG := Color("#0b0e13")
const FG := Color("#cfd8e3")
const ACCENT := Color("#6fdc96")
const DIM := Color("#56606c")
const FS := 12
const LINE_H := 15.0
const PAD := 6.0
const PAL_H := 22.0
const MAX_LINES := 400

## The pad palette: what a pad player can run without typing.
const PALETTE := ["help", "ls", "cat readme.txt", "cat todo.txt", "ls notes", "cat notes/drone_sightings.txt", "fortune",
	"cowsay hello drone", "neofetch", "sl", "tree", "hack", "ls -a", "cat .hidden", "games", "snake", "2048", "flappy", "clear", "exit"]

var lines: PackedStringArray = []
var cur := ""
var caret := 0
var hpos := -1
var blink := 0.0
var pal_i := 0
var pad_mode := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	if mono == null:
		mono = preload("res://features/pc/pc_font.gd").mono()
	if lines.is_empty():
		lines = PackedStringArray(["WhoopOS 95 terminal. Type 'help', or pick a command below."])
		if machine:
			lines.append(str(machine.run("cat /etc/motd", false).out))


func _process(dt: float) -> void:
	blink += dt
	if blink > 0.5:
		blink -= 0.5
		queue_redraw()


func hint(pad := false) -> String:
	return "Left/Right pick a command   A run   B close" if pad or pad_mode else "Type a command, Enter runs   Tab completes   Esc closes"


func os_pad(b: int) -> bool:
	if not pad_mode:
		pad_mode = true
	match b:
		JOY_BUTTON_DPAD_LEFT:
			pal_i = posmod(pal_i - 1, PALETTE.size())
		JOY_BUTTON_DPAD_RIGHT:
			pal_i = posmod(pal_i + 1, PALETTE.size())
		JOY_BUTTON_DPAD_UP:
			pal_i = posmod(pal_i - 4, PALETTE.size())
		JOY_BUTTON_DPAD_DOWN:
			pal_i = posmod(pal_i + 4, PALETTE.size())
		JOY_BUTTON_A:
			cur = PALETTE[pal_i]
			caret = cur.length()
			_submit()
		_:
			return false
	queue_redraw()
	return true


func os_mouse(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_LEFT:
			var r = _palette_rects()
			for i in r.size():
				if (r[i] as Rect2).has_point(e.position):
					pal_i = i
					cur = PALETTE[i]
					caret = cur.length()
					_submit()
					return


func os_key(e: InputEventKey) -> void:
	pad_mode = false
	blink = 0.0
	if e.ctrl_pressed and e.keycode == KEY_L:
		lines.clear()
	elif e.ctrl_pressed and e.keycode == KEY_C:
		lines.append(machine.prompt() + cur + "^C" if machine else cur)
		cur = ""
		caret = 0
	else:
		match e.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				_submit()
			KEY_BACKSPACE:
				if caret > 0:
					cur = cur.substr(0, caret - 1) + cur.substr(caret)
					caret -= 1
			KEY_DELETE:
				cur = cur.substr(0, caret) + cur.substr(caret + 1)
			KEY_LEFT:
				caret = maxi(0, caret - 1)
			KEY_RIGHT:
				caret = mini(cur.length(), caret + 1)
			KEY_HOME:
				caret = 0
			KEY_END:
				caret = cur.length()
			KEY_UP, KEY_DOWN:
				_history(-1 if e.keycode == KEY_UP else 1)
			KEY_TAB:
				if machine:
					cur = machine.complete(cur)
					caret = cur.length()
			_:
				if e.unicode >= 32 and cur.length() < 120:
					var ch = char(e.unicode)
					cur = cur.substr(0, caret) + ch + cur.substr(caret)
					caret += 1
	queue_redraw()


func _history(d: int) -> void:
	if machine == null or machine.history.is_empty():
		return
	var n: int = machine.history.size()
	if hpos < 0:
		hpos = n
	hpos = clampi(hpos + d, 0, n)
	cur = machine.history[hpos] if hpos < n else ""
	caret = cur.length()


func _submit() -> void:
	var p = machine.prompt() if machine else "$ "
	lines.append(p + cur)
	var line = cur
	cur = ""
	caret = 0
	hpos = -1
	if machine == null:
		return
	var r: Dictionary = machine.run(line)
	if str(r.out) != "":
		for l in str(r.out).split("\n"):
			lines.append(l)
	var action: String = r.action
	if action == "clear":
		lines.clear()
	while lines.size() > MAX_LINES:
		lines.remove_at(0)
	queue_redraw()
	if action != "" and action != "clear":
		on_action.call(action)


# --- Drawing --------------------------------------------------------------------------

func _char_w() -> float:
	return maxf(4.0, mono.get_string_size("M", HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x)


func _palette_rects() -> Array:
	var out: Array = []
	var y = size.y - PAL_H + 3.0
	var x = PAD
	# Scroll the strip so the chosen chip is in view.
	var widths: Array = []
	for c in PALETTE:
		widths.append(mono.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12.0)
	var start = 0.0
	for i in pal_i:
		start += widths[i] + 4.0
	var shift = maxf(0.0, start + widths[pal_i] - (size.x - PAD * 2.0) + 40.0)
	x -= shift
	for i in PALETTE.size():
		out.append(Rect2(x, y, widths[i], PAL_H - 6.0))
		x += widths[i] + 4.0
	return out


func _wrap(s: String, cols: int) -> PackedStringArray:
	var out: PackedStringArray = []
	if s == "":
		out.append("")
		return out
	while s.length() > cols:
		out.append(s.substr(0, cols))
		s = s.substr(cols)
	out.append(s)
	return out


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	var cw = _char_w()
	var cols = maxi(10, int((size.x - PAD * 2.0) / cw))
	var text_h = size.y - PAL_H - PAD
	var rows = maxi(1, int(text_h / LINE_H))
	var p = machine.prompt() if machine else "$ "
	var visual: PackedStringArray = []
	for l in lines:
		visual.append_array(_wrap(l, cols))
	var input_rows = _wrap(p + cur, cols)
	var start = visual.size() + input_rows.size() - rows
	var y = PAD + 11.0
	var all: PackedStringArray = visual.duplicate()
	all.append_array(input_rows)
	for i in range(maxi(0, start), all.size()):
		var col = FG
		if i >= visual.size():
			col = ACCENT
		draw_string(mono, Vector2(PAD, y), all[i], HORIZONTAL_ALIGNMENT_LEFT, -1, FS, col)
		y += LINE_H
	# Cursor: a block where the next character lands.
	if blink < 0.3:
		var pos = p.length() + caret
		var row = visual.size() + pos / cols - maxi(0, start)
		var cx = PAD + (pos % cols) * cw
		var cy = PAD + row * LINE_H
		draw_rect(Rect2(cx, cy, cw, LINE_H - 2.0), Color(ACCENT, 0.75))
	# Palette strip.
	draw_rect(Rect2(0, size.y - PAL_H, size.x, PAL_H), Color("#161b23"))
	var rects = _palette_rects()
	for i in PALETTE.size():
		var r: Rect2 = rects[i]
		if r.end.x < 0 or r.position.x > size.x:
			continue
		var on = i == pal_i and pad_mode
		draw_rect(r, Color("#2f6f4a") if on else Color("#232a35"))
		draw_string(mono, Vector2(r.position.x + 6.0, r.position.y + 12.0), PALETTE[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE if on else DIM.lightened(0.3))
