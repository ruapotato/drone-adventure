# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# de_pad.gd -- WhoopOS 95 on a gamepad (the Steam Deck is a must). The
# desktop (de.gd) and its apps were written for a mouse and a keyboard; this
# layer, drawn over everything, turns pad buttons into what they expect:
#
#   right stick         a mouse pointer; RT (or R3) is the left button, LT
#                       the right one (drag a window by its title bar, paint
#                       in falling sand, flag a mine)
#   D-pad / left stick  arrow keys to the focused window (held = held, so the
#                       games that steer while a key is down work)
#   A                   the app's main key (Enter in most, Space in some)
#   X                   the app's key list: every key the focused app knows,
#                       by name, and the on-screen keyboard for the ones you
#                       type into (the terminal's has a row of commands)
#   Y                   the Applications menu (D-pad, A opens, B / Y closes)
#   LB / RB             the previous / next window
#   B                   close the window; on an empty desktop, leave
#   with no window open the D-pad walks the desktop's icons (~/Desktop,
#   desk.gd), A opens the selected one (or the one under the pointer) and X
#   is the right-click menu; RT twice on an icon is a double click
#   Back / Start        leave the computer (pc_overlay.gd)
#
# Everything is delivered as ordinary InputEvents pushed into the desktop's
# viewport, so an app cannot tell a pad from a keyboard.

extends Control

var de: Control = null
## The pad is what is being used: the pointer and the pad hints show.
var active := false
var cursor := Vector2(512, 320)
var menu_sel := 0
var acts_open := false
var acts: Array = []
var acts_sel := 0
var osk_open := false
var osk_r := 1
var osk_c := 0
var osk_shift := false
var _held := {}          # pad button -> [keycode, repeat timer]
var _lmb := false
var _rmb := false
var _app := ""

const MOVE_SPEED := 720.0
const REPEAT_FIRST := 0.32
const REPEAT_EVERY := 0.075

## Per app (by script name): the A key, whether it takes typing, and its keys
## by name for the X list. A key is a keycode, or "ctrl+X".
const APPS := {
	"terminal": {"a": KEY_ENTER, "type": true, "keys": [["Tab: complete", KEY_TAB], ["History back (Up)", KEY_UP],
		["History forward (Down)", KEY_DOWN], ["Cancel line (Ctrl+C)", "ctrl+c"], ["Clear screen (Ctrl+L)", "ctrl+l"],
		["Search history (Ctrl+R)", "ctrl+r"], ["Scroll up (PgUp)", KEY_PAGEUP], ["Scroll down (PgDn)", KEY_PAGEDOWN]]},
	"editor": {"a": KEY_ENTER, "type": true, "keys": [["Save (Ctrl+S)", "ctrl+s"], ["Tab", KEY_TAB], ["Home", KEY_HOME],
		["End", KEY_END], ["Backspace", KEY_BACKSPACE]]},
	"notes": {"a": KEY_ENTER, "type": true, "keys": [["Backspace", KEY_BACKSPACE]]},
	"search": {"a": KEY_ENTER, "type": true, "keys": [["Next field (Tab)", KEY_TAB], ["Toggle option (Space)", KEY_SPACE],
		["Search again (F5)", KEY_F5], ["Page up", KEY_PAGEUP], ["Page down", KEY_PAGEDOWN], ["Cancel (Esc)", KEY_ESCAPE]]},
	"calc": {"a": KEY_ENTER, "type": true, "keys": [["= (Enter)", KEY_ENTER], ["Clear (Esc)", KEY_ESCAPE], ["Backspace", KEY_BACKSPACE],
		["Negate (N)", KEY_N], ["History (F9)", KEY_F9]]},
	"charmap": {"a": KEY_ENTER, "type": true, "keys": [["Add to buffer (Enter)", KEY_ENTER], ["Search (/)", KEY_SLASH],
		["Previous block (PgUp)", KEY_PAGEUP], ["Next block (PgDn)", KEY_PAGEDOWN], ["Copy buffer (C)", KEY_C],
		["Backspace", KEY_BACKSPACE], ["Clear buffer (Del)", KEY_DELETE], ["Cancel search (Esc)", KEY_ESCAPE]]},
	"files": {"a": KEY_ENTER, "keys": [["Open (Enter)", KEY_ENTER], ["Up a folder (Backspace)", KEY_BACKSPACE],
		["Icons / list (V)", KEY_V], ["Reload (F5)", KEY_F5], ["First (Home)", KEY_HOME], ["Last (End)", KEY_END]]},
	"logview": {"a": KEY_ENTER, "type": true, "keys": [["Choose a log (S)", KEY_S], ["Filter (/)", KEY_SLASH], ["All lines (A)", KEY_A],
		["Warnings (W)", KEY_W], ["Errors (E)", KEY_E], ["Re-read (R)", KEY_R], ["Page up", KEY_PAGEUP], ["Page down", KEY_PAGEDOWN],
		["Oldest (Home)", KEY_HOME], ["Newest (End)", KEY_END], ["Clear filter (Esc)", KEY_ESCAPE]]},
	"manual": {"a": KEY_RIGHT, "keys": [["Next page (Tab)", KEY_TAB], ["Previous page (Left)", KEY_LEFT], ["Next page (Right)", KEY_RIGHT]]},
	"clock": {"a": KEY_SPACE, "keys": [["Next tab (Tab)", KEY_TAB], ["Start / stop (Space)", KEY_SPACE], ["Reset (R)", KEY_R],
		["Lap (L)", KEY_L], ["Today (T)", KEY_T], ["Previous month (PgUp)", KEY_PAGEUP], ["Next month (PgDn)", KEY_PAGEDOWN]]},
	"imgview": {"a": KEY_F, "keys": [["Fit (F)", KEY_F], ["Actual size (1)", KEY_1], ["Zoom in (+)", KEY_EQUAL], ["Zoom out (-)", KEY_MINUS],
		["Previous picture (Left)", KEY_LEFT], ["Next picture (Right)", KEY_RIGHT], ["Reload (R)", KEY_R]]},
	"duview": {"a": KEY_ENTER, "keys": [["Into (Enter)", KEY_ENTER], ["Up (Backspace)", KEY_BACKSPACE], ["Top (Home)", KEY_HOME],
		["Rescan (R)", KEY_R]]},
	"archman": {"a": KEY_ENTER, "type": true, "keys": [["Switch pane (Tab)", KEY_TAB], ["Extract (X)", KEY_X], ["Test (V)", KEY_V],
		["Destination (D)", KEY_D], ["Reload (R)", KEY_R], ["Expand (Right)", KEY_RIGHT], ["Collapse (Left)", KEY_LEFT],
		["Close report (Esc)", KEY_ESCAPE]]},
	"pkgman": {"a": KEY_ENTER, "keys": [["Next finding (Tab)", KEY_TAB], ["Reload (R)", KEY_R], ["Page up", KEY_PAGEUP],
		["Page down", KEY_PAGEDOWN], ["Cancel (Esc)", KEY_ESCAPE]]},
	"svcman": {"a": KEY_ENTER, "keys": [["Start (S)", KEY_S], ["Stop (T)", KEY_T], ["Restart (X)", KEY_X], ["Enable (E)", KEY_E],
		["Disable (D)", KEY_D], ["Its log (L)", KEY_L], ["Reload (R)", KEY_R], ["Page up", KEY_PAGEUP], ["Page down", KEY_PAGEDOWN]]},
	"sysmon": {"a": KEY_TAB, "keys": [["Next tab (Tab)", KEY_TAB], ["Processes (1)", KEY_1], ["Services (2)", KEY_2],
		["Disks (3)", KEY_3], ["Show all (A)", KEY_A], ["Reload (R)", KEY_R]]},
	"g2048": {"a": KEY_R, "keys": [["New game (R)", KEY_R]]},
	"gsnake": {"a": KEY_P, "keys": [["Pause (P)", KEY_P], ["Restart (R)", KEY_R]]},
	"gflappy": {"a": KEY_SPACE, "keys": [["Flap (Space)", KEY_SPACE], ["Restart (R)", KEY_R]]},
	"gblocks": {"a": KEY_SPACE, "keys": [["Hard drop (Space)", KEY_SPACE], ["Rotate left (Z)", KEY_Z], ["Rotate right (X)", KEY_X],
		["Hold (C)", KEY_C], ["Pause (P)", KEY_P], ["Restart (R)", KEY_R]]},
	"gsetris": {"a": KEY_SPACE, "keys": [["Hard drop (Space)", KEY_SPACE], ["Rotate left (Z)", KEY_Z], ["Rotate right (X)", KEY_X],
		["Pause (P)", KEY_P], ["Restart (R)", KEY_R]]},
	"gworms": {"a": KEY_SPACE, "keys": [["Fire (Space)", KEY_SPACE], ["Computer plays blue (C)", KEY_C], ["Computer skill (K)", KEY_K], ["Restart (R)", KEY_R]]},
	"gliquid": {"a": KEY_R, "keys": [["New match (R)", KEY_R]]},
	"gmines": {"a": KEY_R, "keys": [["New game (R)", KEY_R], ["Beginner (1)", KEY_1], ["Intermediate (2)", KEY_2],
		["Expert (3)", KEY_3], ["Reveal: RT on a cell", ""], ["Flag: LT on a cell", ""]]},
	"gsolitaire": {"a": KEY_A, "keys": [["Auto-move home (A)", KEY_A], ["Draw one (1)", KEY_1], ["Draw three (3)", KEY_3],
		["New deal (R)", KEY_R], ["Drop held card (Esc)", KEY_ESCAPE], ["Pick / place: RT", ""]]},
	"gsand": {"a": KEY_SPACE, "keys": [["Pause (Space)", KEY_SPACE], ["Step (.)", KEY_PERIOD], ["Clear (C)", KEY_C],
		["Smaller brush ([)", KEY_BRACKETLEFT], ["Bigger brush (])", KEY_BRACKETRIGHT], ["Material 1", KEY_1], ["Material 2", KEY_2],
		["Material 3", KEY_3], ["Material 4", KEY_4], ["Material 5", KEY_5], ["Material 6", KEY_6], ["Material 7", KEY_7],
		["Material 8", KEY_8], ["Material 9", KEY_9], ["Material 0", KEY_0], ["E", KEY_E], ["L", KEY_L], ["Paint: RT, erase: LT", ""]]},
}

## The terminal keyboard's first row: whole commands, one press each.
const CHIPS := ["ls ", "ls -l", "cd ", "cd ..", "cat ", "help", "man ", "open ", "cowsay ", "fortune", "ps", "| grep ",
	"| wc -l", "> ", "~/", "clear"]

const ROWS_LO := [
	"1234567890-=",
	"qwertyuiop/\\",
	"asdfghjkl;'~",
	"zxcvbnm,.|>$",
]
const ROWS_HI := [
	"!@#%^&*()_+`",
	"QWERTYUIOP{}",
	"ASDFGHJKL:\"<",
	"ZXCVBNM?[]&*",
]
const SPECIAL := ["Shift", "Space", "Bksp", "Left", "Right", "Enter", "Done"]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# --- From the overlay ---------------------------------------------------------------

## A real mouse or keyboard was used: hide the pad's pointer.
func use_mouse() -> void:
	if active:
		active = false
		queue_redraw()
		if de and de.wall:
			de.wall.queue_redraw()


func button(b: int, pressed: bool) -> void:
	if not active:
		active = true
		if de and de.wall:
			de.wall.queue_redraw()
	queue_redraw()
	if not pressed:
		_release(b)
		return
	var dk = de.desk
	if osk_open:
		_osk_button(b)
		# The keyboard put away is the name typed (a rename on the desktop).
		if not osk_open and dk != null and dk.renaming != "":
			dk.commit_rename()
		return
	if acts_open:
		_acts_button(b)
		return
	if de.menu_open:
		_menu_button(b)
		return
	if dk != null and dk.ctx_open:
		_ctx_button(b)
		return
	var c = _focused()
	var icons: bool = c == null and dk != null and not dk.items.is_empty()
	match b:
		JOY_BUTTON_Y:
			_open_menu()
		JOY_BUTTON_B:
			if c != null:
				de._close_win(_win_of(c))
			elif de.on_escape():
				pass                  # the desktop had the focus; a window gets it back
			else:
				de.quit_requested.emit()
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			_cycle(1 if b == JOY_BUTTON_RIGHT_SHOULDER else -1)
		JOY_BUTTON_X:
			if c != null:
				_open_acts()
			elif dk != null:
				var i: int = dk.index_of(dk.sel)
				if i >= 0:
					dk.open_ctx(dk.cell(i).position + Vector2(dk.CELL_W * 0.6, dk.ICON), dk.sel)
				else:
					dk.open_ctx(cursor if active else Vector2(160, 120), "")
			else:
				_open_menu()
		JOY_BUTTON_RIGHT_STICK:
			_click(MOUSE_BUTTON_LEFT, true)
			_click(MOUSE_BUTTON_LEFT, false)
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			if icons:
				dk.desk_pad_dir(b)
				return
			if c == null:
				_open_menu()
				return
			var k = {JOY_BUTTON_DPAD_UP: KEY_UP, JOY_BUTTON_DPAD_DOWN: KEY_DOWN, JOY_BUTTON_DPAD_LEFT: KEY_LEFT,
				JOY_BUTTON_DPAD_RIGHT: KEY_RIGHT}[b]
			_hold(b, k)
		JOY_BUTTON_A:
			if icons:
				# A on an icon under the pointer is its double click; else
				# the selected icon opens.
				var at: int = dk.hit(cursor)
				if at >= 0:
					dk.open_item(dk.items[at].name)
					return
				if dk.index_of(dk.sel) >= 0:
					dk.open_item(dk.sel)
					return
			if c == null:
				_open_menu()
				return
			var spec = _spec().get("a", KEY_ENTER)
			if spec is int:
				_hold(b, spec)
			else:
				_send(spec)


## Every frame while open: the right stick moves the pointer, the triggers
## are its buttons, held D-pad keys repeat.
func poll(dt: float, rs: Vector2, lt: float, rt: float) -> void:
	if rs.length() > 0.18:
		active = true
		var v = rs * rs.length()
		var to = (cursor + v * MOVE_SPEED * dt).clamp(Vector2.ZERO, size - Vector2.ONE)
		if to != cursor:
			var rel = to - cursor
			cursor = to
			_motion(rel)
			queue_redraw()
	if rt > 0.6 and not _lmb:
		active = true
		_click(MOUSE_BUTTON_LEFT, true)
	elif rt < 0.3 and _lmb:
		_click(MOUSE_BUTTON_LEFT, false)
	if lt > 0.6 and not _rmb:
		active = true
		_click(MOUSE_BUTTON_RIGHT, true)
	elif lt < 0.3 and _rmb:
		_click(MOUSE_BUTTON_RIGHT, false)
	for b in _held:
		var h: Array = _held[b]
		h[1] -= dt
		if h[1] <= 0.0:
			h[1] = REPEAT_EVERY
			_key(h[0], true, 0, false, true)
	var app = _app_name(_focused())
	if app != _app:
		_app = app
		acts_open = false
		osk_open = false
		queue_redraw()


## Lets go of everything (the computer is being shut).
func release_all() -> void:
	for b in _held.keys():
		_release(b)
	if _lmb:
		_click(MOUSE_BUTTON_LEFT, false)
	if _rmb:
		_click(MOUSE_BUTTON_RIGHT, false)
	acts_open = false
	osk_open = false
	queue_redraw()


## The line under the monitor.
func hint() -> String:
	if not active:
		if de.menu_open:
			return "Click an application, or click away to close the menu"
		return "Mouse: Applications top left, double-click an icon, right-click for more, drag windows by their title   Esc closes a window, then leaves"
	if osk_open:
		return "D-pad pick   A type   X backspace   Y shift   LB/RB move the cursor   B done"
	if acts_open:
		return "D-pad pick   A press that key   B back"
	if de.menu_open:
		return "D-pad pick   A open   B / Y close the menu"
	var c = _focused()
	if c == null:
		var dk = de.desk
		if dk != null and dk.renaming != "":
			return "Type the new name   Enter / B: done"
		if dk != null and dk.ctx_open:
			return "D-pad pick   A choose   B close"
		if dk != null and not dk.items.is_empty():
			return "D-pad icons   A open   X icon menu   Y Applications   right stick + RT pointer   B leave"
		return "Y Applications   right stick + RT pointer   B leave"
	var sp = _spec()
	var a = sp.get("a", KEY_ENTER)
	var alabel = OS.get_keycode_string(a) if a is int else str(a)
	return "D-pad arrows   A %s   X %s   RT click   LB/RB windows   B close   Y menu" % [alabel,
		"keys + keyboard" if sp.get("type", false) else "keys"]


# --- Delivering events --------------------------------------------------------------

func _vp() -> Viewport:
	return get_viewport()


func _key(kc: int, pressed: bool, uni := 0, ctrl := false, echo := false) -> void:
	var e = InputEventKey.new()
	e.keycode = kc
	e.physical_keycode = kc
	e.pressed = pressed
	e.echo = echo
	e.unicode = uni
	e.ctrl_pressed = ctrl
	_vp().push_input(e, true)


func _tap(kc: int, uni := 0, ctrl := false) -> void:
	_key(kc, true, uni, ctrl)
	_key(kc, false, uni, ctrl)


func _send(spec) -> void:
	if spec is int:
		if spec != KEY_NONE:
			_tap(spec)
	elif str(spec).begins_with("ctrl+"):
		var ch = str(spec).substr(5)
		_tap(KEY_A + (ch.unicode_at(0) - "a".unicode_at(0)), 0, true)


func _hold(b: int, kc: int) -> void:
	_release(b)
	_held[b] = [kc, REPEAT_FIRST]
	_key(kc, true)


func _release(b: int) -> void:
	if _held.has(b):
		_key(_held[b][0], false)
		_held.erase(b)


func _mask() -> int:
	return (MOUSE_BUTTON_MASK_LEFT if _lmb else 0) | (MOUSE_BUTTON_MASK_RIGHT if _rmb else 0)


func _click(btn: int, pressed: bool) -> void:
	if btn == MOUSE_BUTTON_LEFT:
		_lmb = pressed
	else:
		_rmb = pressed
	var e = InputEventMouseButton.new()
	e.button_index = btn
	e.pressed = pressed
	e.position = cursor
	e.global_position = cursor
	e.button_mask = _mask()
	_vp().push_input(e, true)
	queue_redraw()


func _motion(rel: Vector2) -> void:
	var e = InputEventMouseMotion.new()
	e.position = cursor
	e.global_position = cursor
	e.relative = rel
	e.button_mask = _mask()
	_vp().push_input(e, true)


# --- Windows ------------------------------------------------------------------------

func _focused() -> Control:
	var c = de.focused
	if c == null or not is_instance_valid(c):
		return null
	var w = _win_of(c)
	return c if w != null and w.visible else null


func _win_of(c: Control) -> Control:
	for w in de.windows:
		if is_instance_valid(w) and w.get_meta("content") == c:
			return w
	return null


func _app_name(c) -> String:
	if c == null or c.get_script() == null:
		return ""
	return str(c.get_script().resource_path).get_file().get_basename()


func _spec() -> Dictionary:
	return APPS.get(_app_name(_focused()), {})


func _cycle(d: int) -> void:
	var vis: Array = []
	for w in de.windows:
		if is_instance_valid(w):
			vis.append(w)
	if vis.is_empty():
		return
	var cur = _win_of(_focused()) if _focused() != null else null
	var i = vis.find(cur)
	i = posmod(i + d, vis.size()) if i >= 0 else (0 if d > 0 else vis.size() - 1)
	de._raise(vis[i])


# --- The Applications menu ----------------------------------------------------------

func _open_menu() -> void:
	if de.desk != null:
		de.desk.close_ctx()
		de.desk.commit_rename()
	de.menu_open = true
	de.winlist_open = false
	menu_sel = clampi(menu_sel, 0, maxi(0, de.LAUNCHERS.size() - 1))
	de.move_child(de.menu_layer, de.get_child_count() - 1)
	de.move_child(de.panel, de.get_child_count() - 1)
	de.move_child(self, de.get_child_count() - 1)
	de.menu_layer.queue_redraw()


## The desktop's right-click menu, on the D-pad.
func _ctx_button(b: int) -> void:
	var dk = de.desk
	var n: int = dk.ctx_rows.size()
	match b:
		JOY_BUTTON_DPAD_UP:
			dk.ctx_sel = posmod(dk.ctx_sel - 1, n)
		JOY_BUTTON_DPAD_DOWN:
			dk.ctx_sel = posmod(dk.ctx_sel + 1, n)
		JOY_BUTTON_A:
			dk.ctx_run(dk.ctx_sel)
		JOY_BUTTON_B, JOY_BUTTON_X:
			dk.close_ctx()
		JOY_BUTTON_Y:
			dk.close_ctx()
			_open_menu()
	de.menu_layer.queue_redraw()
	queue_redraw()


func _close_menu() -> void:
	de.menu_open = false
	de.menu_layer.queue_redraw()


func _menu_button(b: int) -> void:
	var n: int = de.LAUNCHERS.size()
	var rows: int = de._menu_rows()
	match b:
		JOY_BUTTON_DPAD_UP:
			menu_sel = posmod(menu_sel - 1, n)
		JOY_BUTTON_DPAD_DOWN:
			menu_sel = posmod(menu_sel + 1, n)
		JOY_BUTTON_DPAD_LEFT:
			menu_sel = menu_sel - rows if menu_sel - rows >= 0 else menu_sel
		JOY_BUTTON_DPAD_RIGHT:
			menu_sel = mini(n - 1, menu_sel + rows) if menu_sel + rows < n + (rows - 1 - menu_sel % rows) else menu_sel
		JOY_BUTTON_A:
			_close_menu()
			de._launch(de.LAUNCHERS[menu_sel][1])
		JOY_BUTTON_B, JOY_BUTTON_Y, JOY_BUTTON_X:
			_close_menu()
	queue_redraw()


func _menu_item_rect(i: int) -> Rect2:
	var r: Rect2 = de._menu_rect()
	var rows: int = de._menu_rows()
	return Rect2(r.position.x + float(i / rows) * de.MENU_W, r.position.y + 6 + float(i % rows) * de.MENU_ROW,
		de.MENU_W, de.MENU_ROW)


# --- The key list -------------------------------------------------------------------

func _open_acts() -> void:
	var sp = _spec()
	acts = []
	if sp.get("type", false):
		acts.append(["On-screen keyboard", "osk"])
	for k in sp.get("keys", []):
		acts.append(k)
	acts.append(["Maximise / restore window", "max"])
	acts.append(["Close window", "close"])
	acts_sel = 0
	acts_open = true
	queue_redraw()


func _acts_button(b: int) -> void:
	match b:
		JOY_BUTTON_DPAD_UP:
			acts_sel = posmod(acts_sel - 1, acts.size())
		JOY_BUTTON_DPAD_DOWN:
			acts_sel = posmod(acts_sel + 1, acts.size())
		JOY_BUTTON_A:
			var spec = acts[acts_sel][1]
			if spec is String and spec == "osk":
				acts_open = false
				osk_open = true
				osk_r = 0
				osk_c = 0
			elif spec is String and spec == "max":
				acts_open = false
				_toggle_max()
			elif spec is String and spec == "close":
				acts_open = false
				var c = _focused()
				if c != null:
					de._close_win(_win_of(c))
			elif spec is String and spec == "":
				pass
			else:
				_send(spec)
		JOY_BUTTON_B, JOY_BUTTON_X:
			acts_open = false
		JOY_BUTTON_Y:
			acts_open = false
			_open_menu()
	queue_redraw()


func _toggle_max() -> void:
	var c = _focused()
	if c == null:
		return
	var w = _win_of(c)
	if w.has_meta("restore"):
		de._place(w, w.get_meta("restore"))
		w.remove_meta("restore")
	else:
		w.set_meta("restore", Rect2(w.position, w.size))
		de._maximise(w)


# --- The on-screen keyboard ---------------------------------------------------------

## How many rows of whole commands the keyboard has (two of eight in the
## terminal, none elsewhere).
func _chip_rows() -> int:
	return 2 if _app_name(_focused()) == "terminal" else 0


func _osk_rows() -> Array:
	var rows: Array = []
	if _chip_rows() > 0:
		rows.append(CHIPS.slice(0, 8))
		rows.append(CHIPS.slice(8))
	var src = ROWS_HI if osk_shift else ROWS_LO
	for r in src:
		var a: Array = []
		for ch in r:
			a.append(ch)
		rows.append(a)
	rows.append(SPECIAL)
	return rows


func _osk_button(b: int) -> void:
	var rows = _osk_rows()
	match b:
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN:
			var d = -1 if b == JOY_BUTTON_DPAD_UP else 1
			var r = osk_r
			for _i in rows.size():
				r = posmod(r + d, rows.size())
				if not rows[r].is_empty():
					break
			var frac = float(osk_c) / maxf(1.0, rows[osk_r].size() - 1)
			osk_r = r
			osk_c = clampi(int(round(frac * (rows[r].size() - 1))), 0, rows[r].size() - 1)
		JOY_BUTTON_DPAD_LEFT:
			osk_c = posmod(osk_c - 1, rows[osk_r].size())
		JOY_BUTTON_DPAD_RIGHT:
			osk_c = posmod(osk_c + 1, rows[osk_r].size())
		JOY_BUTTON_A:
			_osk_press(str(rows[osk_r][osk_c]), osk_r < _chip_rows())
		JOY_BUTTON_X:
			_tap(KEY_BACKSPACE)
		JOY_BUTTON_Y:
			osk_shift = not osk_shift
		JOY_BUTTON_LEFT_SHOULDER:
			_tap(KEY_LEFT)
		JOY_BUTTON_RIGHT_SHOULDER:
			_tap(KEY_RIGHT)
		JOY_BUTTON_B:
			osk_open = false
	queue_redraw()


func _osk_press(k: String, chip: bool) -> void:
	if chip:
		if k == "clear":
			_tap(KEY_L, 0, true)
			return
		for ch in k:
			_type(ch)
		if not k.ends_with(" ") and k != "| grep " and not k.ends_with("/"):
			_tap(KEY_ENTER)
		return
	match k:
		"Shift":
			osk_shift = not osk_shift
		"Space":
			_type(" ")
		"Bksp":
			_tap(KEY_BACKSPACE)
		"Left":
			_tap(KEY_LEFT)
		"Right":
			_tap(KEY_RIGHT)
		"Enter":
			_tap(KEY_ENTER)
		"Done":
			osk_open = false
		_:
			_type(k)


## One typed character, with the keycode an app matching on keys expects.
func _type(ch: String) -> void:
	var u = ch.unicode_at(0)
	var kc := KEY_NONE
	if ch >= "a" and ch <= "z":
		kc = KEY_A + (u - "a".unicode_at(0))
	elif ch >= "A" and ch <= "Z":
		kc = KEY_A + (u - "A".unicode_at(0))
	elif ch >= "0" and ch <= "9":
		kc = KEY_0 + (u - "0".unicode_at(0))
	else:
		kc = {" ": KEY_SPACE, "/": KEY_SLASH, ".": KEY_PERIOD, "-": KEY_MINUS, "=": KEY_EQUAL, "+": KEY_PLUS,
			"*": KEY_ASTERISK, "(": KEY_PARENLEFT, ")": KEY_PARENRIGHT, "%": KEY_PERCENT, ",": KEY_COMMA,
			";": KEY_SEMICOLON, "'": KEY_APOSTROPHE, "\\": KEY_BACKSLASH, "[": KEY_BRACKETLEFT, "]": KEY_BRACKETRIGHT,
			"~": KEY_ASCIITILDE, "|": KEY_BAR, ">": KEY_GREATER, "<": KEY_LESS, "$": KEY_DOLLAR, "!": KEY_EXCLAM,
			"@": KEY_AT, "#": KEY_NUMBERSIGN, "^": KEY_ASCIICIRCUM, "&": KEY_AMPERSAND, "_": KEY_UNDERSCORE,
			"`": KEY_QUOTELEFT, "{": KEY_BRACELEFT, "}": KEY_BRACERIGHT, ":": KEY_COLON, "\"": KEY_QUOTEDBL,
			"?": KEY_QUESTION}.get(ch, KEY_NONE)
	_tap(kc, u)


# --- Drawing ------------------------------------------------------------------------

func _draw() -> void:
	var mono: Font = de.mono
	if active and de.menu_open and menu_sel < de.LAUNCHERS.size():
		var r = _menu_item_rect(menu_sel)
		draw_rect(r.grow(-1), Color(0.24, 0.43, 0.71, 0.28))
		draw_rect(r.grow(-1), Color("#3c6eb4"), false, 2.0)
	if acts_open:
		_draw_acts(mono)
	if osk_open:
		_draw_osk(mono)
	if active:
		_draw_pointer()


func _panel(r: Rect2) -> void:
	draw_rect(Rect2(r.position + Vector2(3, 3), r.size), Color(0, 0, 0, 0.25))
	draw_rect(r, Color("#f6f6f6"))
	draw_rect(r, Color("#8b929b"), false, 1.0)


func _draw_acts(mono: Font) -> void:
	var rowh := 22.0
	var w := 300.0
	var h = 30.0 + rowh * acts.size()
	var r = Rect2((size.x - w) * 0.5, maxf(30.0, (size.y - h) * 0.5), w, h)
	_panel(r)
	draw_rect(Rect2(r.position, Vector2(w, 22)), Color("#3c6eb4"))
	draw_string(mono, r.position + Vector2(8, 16), "Keys: " + _app_name(_focused()), HORIZONTAL_ALIGNMENT_LEFT, w - 16, 12,
		Color.WHITE)
	for i in acts.size():
		var y = r.position.y + 26.0 + i * rowh
		if i == acts_sel:
			draw_rect(Rect2(r.position.x + 3, y, w - 6, rowh - 2), Color(0.24, 0.43, 0.71, 0.25))
		var dim = acts[i][1] is String and acts[i][1] == ""
		draw_string(mono, Vector2(r.position.x + 10, y + 15), str(acts[i][0]), HORIZONTAL_ALIGNMENT_LEFT, w - 20, 12,
			Color("#6b737c") if dim else Color("#1b1b1b"))


func _draw_osk(mono: Font) -> void:
	var rows = _osk_rows()
	var kw := 40.0
	var kh := 30.0
	var w = kw * 12 + 16.0
	var chips = _chip_rows()
	var h = 16.0 + kh * rows.size() + 6.0
	var r = Rect2((size.x - w) * 0.5, size.y - h - 30.0, w, h)
	_panel(r)
	var y = r.position.y + 8.0
	for ri in rows.size():
		var row: Array = rows[ri]
		if row.is_empty():
			continue
		var x = r.position.x + 8.0
		var each = (w - 16.0) / row.size() if ri < chips or ri == rows.size() - 1 else kw
		for ci in row.size():
			var kr = Rect2(x + 1, y + 1, each - 2, kh - 2)
			var on = ri == osk_r and ci == osk_c
			draw_rect(kr, Color("#3c6eb4") if on else (Color("#dfe6ee") if ri < chips else Color("#ffffff")))
			draw_rect(kr, Color("#9aa0a6"), false, 1.0)
			var label = str(row[ci]).strip_edges()
			if label == "Shift" and osk_shift:
				label = "SHIFT"
			draw_string(mono, Vector2(kr.position.x, kr.position.y + 19), label, HORIZONTAL_ALIGNMENT_CENTER, kr.size.x,
				12 if ri < chips else 13, Color.WHITE if on else Color("#1b1b1b"))
			x += each
		y += kh


func _draw_pointer() -> void:
	var p = cursor
	var pts = PackedVector2Array([p, p + Vector2(0, 17), p + Vector2(4.5, 13), p + Vector2(8, 20), p + Vector2(10.5, 19),
		p + Vector2(7, 12), p + Vector2(12, 12)])
	draw_colored_polygon(pts, Color("#ffffff") if not _lmb else Color("#ffd27a"))
	pts.append(p)
	draw_polyline(pts, Color("#1b1b1b"), 1.2)
