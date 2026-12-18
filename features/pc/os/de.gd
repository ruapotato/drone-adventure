# Drone Adventure
# Copyright (C) 2026 Tux Rocket Science contributors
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
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for
# Drone Adventure: scripts/os/de.gd there, part of WhoopOS 95 here
# (features/pc). The machine behind it is machine.gd, in GDScript.
# de.gd -- the WhoopOS 95 desktop on the town's computers.
#
# Modelled on a classic desktop: light panels top and bottom, a blue
# wallpaper, the Applications menu top left, a window list in the top panel
# and a workspace switcher in the bottom one. Bright, not dark. Classic, not
# fashionable. Windows float, cascade, drag, snap to the edges and resize.
#
# In Tux Rocket Science this was the ship's computer; here it is whichever
# house or shop computer the drone is hovering in front of
# (features/pc/pc_station.gd, pc_overlay.gd). The machine is machine.gd, a
# GDScript stand-in for the emulated one: every command still goes through
# its own /bin/sh, the Applications menu is still read from the .desktop
# files in /usr/share/applications, and `open g2048` in a terminal still
# turns into a window by way of de_requests().
#
# The gamepad layer (a pointer on the right stick, the menu and windows on
# the D-pad, an on-screen keyboard and a list of each app's keys) is
# de_pad.gd, a child drawn over everything; this file keeps the desktop.

extends Control

## The B button / Esc on an empty desktop: leave the computer.
signal quit_requested

var machine: Object = null
var mono: Font
var pad: Control = null           # de_pad.gd

# --- palette, from the reference: light panels, blue wall ---
const PANEL_BG   := Color("#d8d8d8")
const PANEL_EDGE := Color("#9aa0a6")
const PANEL_INK  := Color("#1b1b1b")
const WALL_TOP   := Color("#3f6699")
const WALL_BOT   := Color("#1d3050")
const WIN_BG     := Color("#ededed")
const WIN_EDGE   := Color("#8b929b")
const TITLE_ON   := Color("#3c6eb4")
const TITLE_OFF  := Color("#b6bcc4")
const TITLE_INK  := Color("#ffffff")
const TITLE_INK2 := Color("#48505a")
const INK        := Color("#1b1b1b")
const DIM        := Color("#5c6570")
const TERM_BG    := Color("#12161c")
const TERM_FG    := Color("#d7dee6")
const GREEN      := Color("#4fb06a")
const ALERT      := Color("#d64541")

const PANEL_H := 26.0
const FOOT_H  := 24.0

var wall: Control
var desk: Control                 # desk.gd: the icons, ~/Desktop drawn
var panel: Control
var foot: Control
var windows: Array = []
var focused: Control = null

# What the machine is called in window titles.
const CORE_NAME := "this computer"

var seed_no := 4823
var addr := ""

var alerts := 0
var _alert_msg := ""
var _clock := 0.0

# THE DESKTOP DOES NOT KNOW WHAT APPLICATIONS EXIST. It reads the .desktop
# entries in /usr/share/applications, the way every real desktop does. Delete
# one and its icon goes; corrupt one and it goes; and both are findable with
# `ls` and `cat`. This list is only the fallback for a machine whose registry
# is unreadable -- which is itself a thing worth seeing.
var LAUNCHERS: Array = [["Terminal", "term", "term"]]

func _load_apps() -> void:
	var out: String = machine.de_apps()
	var got: Array = []
	for row in out.split("\n"):
		if row.strip_edges() == "":
			continue
		var f: PackedStringArray = row.split("\t")
		if f[0] in NOT_ABOARD:
			continue
		if f.size() >= 3:
			got.append([f[1], f[0], f[2]])
		elif f.size() == 2:
			got.append([f[1], f[0], "app"])
	if got.is_empty():
		got = [["Terminal", "term", "term"]]
	LAUNCHERS = got

# On the disk of the original, not on this one: the browser needs a network
# and the music player its sound files.
const NOT_ABOARD := ["browser", "music"]

const TITLES := {"term": "terminal - your", "files": "files",
	"notes": "notes", "log": "log viewer", "manual": "manual", "g2048": "2048",
	"gflappy": "flappy", "gworms": "worms", "browser": "browser",
	"gsnake": "snake", "gmines": "minesweeper", "gblocks": "blocks",
	"gsolitaire": "solitaire", "gliquid": "liquid war", "music": "music", "gsand": "falling sand", "gsetris": "sand tetris",
	"clock": "clock", "imgview": "image viewer", "archman": "archive manager",
	"duview": "disk usage", "charmap": "character map", "search": "search",
	"calc": "calculator", "sysmon": "system monitor",
	"pkgman": "package manager", "svcman": "service manager"}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mono = preload("res://features/pc/os/uifont.gd").mono()
	# The computer's station hands us the machine (pc_station.gd keeps one
	# per computer, so what you leave on its disk is there when you come back).
	if machine == null:
		machine = preload("res://features/pc/os/machine.gd").new()
	_build_shell()
	_fit_core()
	_load_apps()
	pad = preload("res://features/pc/os/de_pad.gd").new()
	pad.de = self
	add_child(pad)
	wall.queue_redraw()


func _build_shell() -> void:
	wall = Control.new()
	wall.set_anchors_preset(Control.PRESET_FULL_RECT)
	wall.draw.connect(_draw_wall)
	wall.gui_input.connect(_wall_input)
	add_child(wall)

	# THE ICONS ARE ~/Desktop (desk.gd), on a layer of their own between the
	# wallpaper and the windows: a window always covers the icons behind it,
	# and a click on a window never reaches one. The machine is handed over
	# in _fit_core(), once it is installed.
	desk = preload("res://features/pc/os/desk.gd").new()
	desk.de = self
	desk.mono = mono
	add_child(desk)

	panel = Control.new()
	panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	panel.offset_bottom = PANEL_H   # (setting size.y on an anchored control warns)
	panel.draw.connect(_draw_panel)
	panel.gui_input.connect(_panel_input)
	add_child(panel)

	# THE MENU IS ITS OWN LAYER, ABOVE EVERY WINDOW.
	#
	# It was drawn on the wallpaper, which is the bottom of the stack, so it
	# appeared behind whatever was open -- a menu you cannot see is not a
	# menu. It is kept last in the child order along with the panel, and the
	# window raise code puts them back on top.
	menu_layer = Control.new()
	menu_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_layer.draw.connect(_draw_menu_layer)
	add_child(menu_layer)

	# THE BOTTOM PANEL WAS BELOW THE BOTTOM OF THE SCREEN. `size.y = FOOT_H`
	# after a BOTTOM_WIDE preset moves the top edge down instead of the bottom
	# edge up, so the workspace switcher sat at y=800 on an 800px desktop and
	# nobody has ever seen it. Set the offsets, which is what the preset was
	# going to be asked about anyway.
	foot = Control.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -FOOT_H
	foot.offset_bottom = 0.0
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.draw.connect(_draw_foot)
	add_child(foot)


# THE WALLPAPER IS A WALLPAPER. A gradient, and the WhoopOS logo faint in
# the middle of it (in the original, the plan of the ship's deck moved off
# the wallpaper into a window of its own; there is no ship here).
var wall_paints := 0


func _draw_wall() -> void:
	var h := wall.size.y
	for i in range(72):
		var t := float(i) / 71.0
		wall.draw_rect(Rect2(0, h * t, wall.size.x, h / 71.0 + 1),
			WALL_TOP.lerp(WALL_BOT, t))
	var c := Vector2(wall.size.x * 0.5, h * 0.47)
	draw_logo(wall, c, 64.0, Color(1, 1, 1, 0.10))
	wall.draw_string(mono, Vector2(c.x - 200, c.y + 104), "WhoopOS 95",
		HORIZONTAL_ALIGNMENT_CENTER, 400, 26, Color(1, 1, 1, 0.20))
	wall.draw_string(mono, Vector2(c.x - 300, c.y + 126), "Applications: top left" if pad == null or not pad.active
		else "Y: Applications   D-pad: icons   right stick: pointer", HORIZONTAL_ALIGNMENT_CENTER, 600, 12, Color(1, 1, 1, 0.28))
	wall_paints += 1


## The WhoopOS logo: a whoop seen from above (four ducts round a body).
static func draw_logo(c: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	for k in 4:
		var a = PI * 0.25 + k * PI * 0.5
		var p = at + Vector2(cos(a), sin(a)) * r * 0.75
		c.draw_line(at, p, col, maxf(1.0, r * 0.16))
		c.draw_arc(p, r * 0.42, 0.0, TAU, 24, col, maxf(1.0, r * 0.12))
	c.draw_circle(at, r * 0.3, col)


# THE ICONS ARE A SET, AND THEY LIVE SOMEWHERE ELSE.
#
# This used to be two `match` statements: eight hand-drawn shapes at 34px,
# eight flat coloured squares at 16px, and a grey box with an asterisk for
# everything else -- which, once there were twenty apps, was most of them.
# `icons.gd` draws all twenty-one from one palette in normalised coordinates,
# so the launcher, the Applications menu and the window list ask for the same
# icon at three sizes and get three sizes of the same drawing.
const Icons := preload("res://features/pc/os/icons.gd")

# THE APPLICATION ICON FIELD IS GONE, and with it _desk_slots(), _draw_icon()
# and the two label-fitting helpers that existed only to stop "Minesweeper"
# reading as "Minesw" in a 78px cell. The applications are in the Applications
# menu, which is where they were always reachable from. What the wallpaper
# shows now is ~/Desktop (desk.gd): files, folders, and the launchers somebody
# chose to put there, which is what a desktop's icons always were.
#
# A 16px version of the launcher icon, for the menu.
func _draw_icon_small(c: Control, at: Vector2, kind: String) -> void:
	Icons.draw_icon(c, at, 16.0, kind)


func _draw_panel() -> void:
	panel.draw_rect(Rect2(0, 0, panel.size.x, PANEL_H), PANEL_BG)
	panel.draw_rect(Rect2(0, PANEL_H - 1, panel.size.x, 1), PANEL_EDGE)
	panel.draw_string(mono, Vector2(10, 18), "Applications",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, PANEL_INK)
	panel.draw_line(Vector2(96, 4), Vector2(96, PANEL_H - 4), PANEL_EDGE)

	# The window list stops where the clock starts. It used to run straight
	# under it, so the sixth window's title and the time were drawn on top of
	# each other: `console - 10.0.2.84 (Fiona)node-4824 Mon 09:00`.
	var lay := _tab_layout()
	for w in windows:
		if is_instance_valid(w):
			w.remove_meta("tab")
	for t2 in lay["tabs"]:
		var w: Control = t2["w"]
		var r: Rect2 = t2["r"]
		var on: bool = focused == w.get_meta("content")
		panel.draw_rect(r, Color("#c2c8ce") if on else Color("#cfd4d9"))
		panel.draw_rect(r, PANEL_EDGE, false, 1.0)
		var lbl := _tab_label(w, r.size.x - 10.0)
		panel.draw_string(mono, Vector2(r.position.x + 6, 18), str(lbl[0]),
			HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 10, int(lbl[1]), PANEL_INK)
		w.set_meta("tab", r)
	var hidden: Array = lay["hidden"]
	if not hidden.is_empty():
		var mr: Rect2 = lay["more"]
		panel.draw_rect(mr, Color("#c2c8ce") if winlist_open else Color("#cfd4d9"))
		panel.draw_rect(mr, PANEL_EDGE, false, 1.0)
		panel.draw_string(mono, Vector2(mr.position.x + 5, 18),
			"+%d" % hidden.size(), HORIZONTAL_ALIGNMENT_LEFT, mr.size.x - 8, 11,
			PANEL_INK)

	var rx := panel.size.x - _status_w() - 26.0
	if alerts > 0:
		panel.draw_rect(Rect2(rx, 6, 14, 14), ALERT)
		panel.draw_string(mono, Vector2(rx + 4, 18), str(alerts),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#ffffff"))
	panel.draw_string(mono, Vector2(panel.size.x - _status_w() - 8.0, 18),
		_status_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, PANEL_INK)


# THE HOSTNAME IS READ OFF THE MACHINE, through its own shell, never
# invented here: `cat /etc/hostname` and the panel always agree.
var host := "whoop"

func _read_host() -> String:
	if machine == null:
		return "whoop"
	var h: String = str(machine.sh_on(0, "cat /etc/hostname")).strip_edges()
	if h == "" or h.find("cannot") >= 0 or h.find("not found") >= 0:
		return "whoop"
	return h.split("\n")[0].strip_edges()


func _status_text() -> String:
	return "%s@%s   %s" % [str(machine.user) if machine != null and "user" in machine else "guest", host, _wallclock()]


# Where the window list has to stop. It was a hardcoded 200px, which was a
# guess about a string that has since changed twice.
func _status_w() -> float:
	return mono.get_string_size(_status_text(), HORIZONTAL_ALIGNMENT_LEFT,
		-1, 12).x


# THE `+1` BUTTON DID NOTHING AT ALL.
#
# With nine windows open the ninth button was replaced by `+1`, and clicking it
# was ignored -- the window was reachable only by launching the app again from
# the Applications menu and hoping it raised the instance you already had. A
# playtester hit this on an ordinary ticket. A control that does nothing is
# worse than no control, because you spend the click and then doubt the rest of
# the panel.
#
# Two things happen now. The buttons SQUEEZE first, down to a floor where a
# name is still a name, so the common case of nine or ten windows simply fits.
# Past that floor the overflow is a real button that drops the rest of the list
# down out of the panel, and clicking a row raises that window.
#
# One function owns the geometry, used by the drawing and by the click test,
# for the same reason _desk_slots() does: two copies of this arithmetic is how
# you get a button that raises its neighbour.
const TAB_MAX := 210.0
const TAB_MIN := 84.0
const MORE_W  := 34.0
var winlist_open := false

# A SQUEEZED BUTTON KEEPS ITS NAME. `log viewer - Rosa` cut to `log viewe` is
# the desktop-icon bug again -- a cut-off word looks like the name of the
# program. The customer's name is the part a narrow button can afford to lose,
# because it is the same customer on every button; and if the application's own
# name still will not fit, the label steps down a size rather than losing its
# ending, exactly as the launcher labels do.
func _tab_label(w: Control, avail: float) -> Array:
	var t := str(w.get_meta("title"))
	if mono.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x <= avail:
		return [t, 11]
	var k := str(w.get_meta("key"))
	var fs := 11
	while fs > 8 and mono.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT,
			-1, fs).x > avail:
		fs -= 1
	return [k, fs]

func _tab_layout() -> Dictionary:
	var out := {"tabs": [], "hidden": [], "more": Rect2()}
	var vis: Array = []
	for w in windows:
		if is_instance_valid(w) and w.visible:
			vis.append(w)
	if vis.is_empty():
		return out
	var x0 := 106.0
	var end: float = max(x0 + MORE_W, panel.size.x - _status_w() - 34.0)
	var room: float = end - x0

	var wide: Array = []
	var total := 0.0
	for w in vis:
		var wd: float = min(TAB_MAX, mono.get_string_size(str(w.get_meta("title")),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 18)
		wide.append(wd)
		total += wd + 4.0
	if total > room:
		var each: float = max(TAB_MIN, room / float(vis.size()) - 4.0)
		for i in range(wide.size()):
			wide[i] = min(wide[i], each)

	var x := x0
	var n := 0
	while n < vis.size():
		# The last one does not have to leave room for a `+N` that will not
		# be drawn.
		var limit: float = end if n == vis.size() - 1 else end - MORE_W - 4.0
		if x + wide[n] > limit:
			break
		out["tabs"].append({"w": vis[n], "r": Rect2(x, 3, wide[n], PANEL_H - 7)})
		x += wide[n] + 4.0
		n += 1
	for j in range(n, vis.size()):
		out["hidden"].append(vis[j])
	if not out["hidden"].is_empty():
		out["more"] = Rect2(x, 3, MORE_W, PANEL_H - 7)
	return out


const WL_ROW := 22.0

func _winlist_rect() -> Rect2:
	var lay := _tab_layout()
	var hidden: Array = lay["hidden"]
	if hidden.is_empty():
		return Rect2()
	var w := 230.0
	for h in hidden:
		w = max(w, mono.get_string_size(str(h.get_meta("title")),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 24.0)
	var mr: Rect2 = lay["more"]
	var x: float = clampf(mr.position.x, 4.0, max(4.0, size.x - w - 4.0))
	return Rect2(x, PANEL_H, w, WL_ROW * float(hidden.size()) + 8.0)


func _winlist_hit(p: Vector2) -> Control:
	var r := _winlist_rect()
	if r.size.x <= 0.0 or not r.has_point(p):
		return null
	var hidden: Array = _tab_layout()["hidden"]
	var i := int((p.y - r.position.y - 4.0) / WL_ROW)
	return hidden[i] if i >= 0 and i < hidden.size() else null


func _draw_winlist() -> void:
	if not winlist_open:
		return
	var r := _winlist_rect()
	if r.size.x <= 0.0:
		return
	menu_layer.draw_rect(Rect2(r.position + Vector2(3, 3), r.size), Color(0, 0, 0, 0.18))
	menu_layer.draw_rect(r, Color("#f6f6f6"))
	menu_layer.draw_rect(r, Color("#8b929b"), false, 1.0)
	var y := r.position.y + 4.0
	for h in _tab_layout()["hidden"]:
		menu_layer.draw_string(mono, Vector2(r.position.x + 8, y + 15),
			str(h.get_meta("title")), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16,
			12, Color("#1b1b1b"))
		y += WL_ROW


# The panel clock: the wall clock of the machine you are playing on, like
# any desktop's.
const DAYS := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

func _wallclock() -> String:
	var t := Time.get_datetime_dict_from_system()
	return "%s %02d:%02d" % [DAYS[(int(t.weekday) + 6) % 7], int(t.hour), int(t.minute)]


func _draw_foot() -> void:
	foot.draw_rect(Rect2(0, 0, foot.size.x, FOOT_H), PANEL_BG)
	foot.draw_rect(Rect2(0, 0, foot.size.x, 1), PANEL_EDGE)
	for i in range(4):
		var x := foot.size.x - 96 + i * 22
		foot.draw_rect(Rect2(x, 4, 18, FOOT_H - 8),
			Color("#3c6eb4") if i == 0 else Color("#e8e8e8"))
		foot.draw_rect(Rect2(x, 4, 18, FOOT_H - 8), PANEL_EDGE, false, 1.0)
		foot.draw_string(mono, Vector2(x + 6, FOOT_H - 8), str(i + 1),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color("#ffffff") if i == 0 else PANEL_INK)
	if _alert_msg != "":
		var r := _toast_rect()
		foot.draw_rect(r, Color("#fbfbfb"))
		foot.draw_rect(r, Color("#3c6eb4"), false, 2.0)
		foot.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 20), Color("#3c6eb4"))
		foot.draw_string(mono, r.position + Vector2(8, 15), "WhoopOS",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#ffffff"))
		# The message is what the toast is FOR, and it was drawn on one line and
		# clipped: "my computer comes on, and something on it is not wor". The
		# complaint is the first thing said about the machine and half of it
		# was landing on the floor.
		var ty := 38.0
		for l in _wrap_toast(_alert_msg, r.size.x - 18.0):
			foot.draw_string(mono, r.position + Vector2(8, ty), l,
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16, 12, INK)
			ty += 15.0
		foot.draw_string(mono, r.position + Vector2(8, r.size.y - 6),
			"click to dismiss", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, DIM)


const TOAST_LINES := 3

func _wrap_toast(s: String, w: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in s.split(" ", false):
		var t := word if line == "" else line + " " + word
		if line != "" and mono.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT,
				-1, 12).x > w:
			out.append(line)
			line = word
			if out.size() == TOAST_LINES:
				break
		else:
			line = t
	if line != "" and out.size() < TOAST_LINES:
		out.append(line)
	return out


# THE NOTIFICATION THAT WOULD NOT LEAVE. It was cleared in exactly one place --
# opening the chat window -- so a playtester who read the message and got on
# with the job had it sitting over the bottom-right corner of the screen for
# ninety minutes, covering whatever window was under it, ignoring clicks. A
# toast is an interruption, and an interruption that does not end is furniture.
#
# It now expires on its own, and clicking it does the thing it is asking you to
# do. The panel's red badge is NOT on a timer and does not move: the toast is
# the interruption, the badge is the unread count, and the count is only
# cleared by reading the message.
#
# The timer is armed by NOTICING the message change rather than by every place
# that sets one, so a notification raised from anywhere -- a new ticket, a
# closed one, a customer speaking up -- expires without having to remember to
# arm it.
const TOAST_LIFE := 12.0
var _alert_at := 0.0
var _alert_shown := ""

func _toast_tick() -> void:
	if _alert_msg != _alert_shown:
		_alert_shown = _alert_msg
		_alert_at = _clock
		return
	if _alert_msg != "" and _clock - _alert_at > TOAST_LIFE:
		_alert_msg = ""
		_alert_shown = ""
		if foot:
			foot.queue_redraw()

func _toast_rect() -> Rect2:
	return Rect2(foot.size.x - 408.0, -84, 400.0, 78)


## A notification in the corner (a game's best score, a secret found...).
func notify(msg: String) -> void:
	_alert_msg = msg
	if foot:
		move_child(foot, get_child_count() - 1)
		if menu_layer:
			move_child(menu_layer, get_child_count() - 1)
		if panel:
			move_child(panel, get_child_count() - 1)
		if pad:
			move_child(pad, get_child_count() - 1)
		foot.queue_redraw()


# The same rectangle in screen coordinates, for the hit test.
func _toast_screen() -> Rect2:
	var r := _toast_rect()
	return Rect2(r.position + foot.position, r.size)




func _wall_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		if menu_open:
			var idx := _menu_hit(e.position)
			if idx >= 0:
				_launch(LAUNCHERS[idx][1])
			menu_open = false
			if menu_layer:
				menu_layer.queue_redraw()
			return
		# and nothing else: the icons on it are desk.gd's, a layer above.


func _panel_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		if desk:
			desk.close_ctx()
		if e.position.x < 96:
			menu_open = not menu_open
			if menu_layer:
				move_child(menu_layer, get_child_count() - 1)
				move_child(panel, get_child_count() - 1)
				menu_layer.queue_redraw()
			return
		if e.position.x > panel.size.x - _status_w() - 34.0 and alerts > 0:
			_launch("log")
			return
		var lay := _tab_layout()
		if not lay["hidden"].is_empty() \
				and (lay["more"] as Rect2).has_point(e.position):
			winlist_open = not winlist_open
			if menu_layer:
				menu_open = false
				move_child(menu_layer, get_child_count() - 1)
				move_child(panel, get_child_count() - 1)
				menu_layer.queue_redraw()
			panel.queue_redraw()
			return
		winlist_open = false
		for w in windows:
			if is_instance_valid(w) and w.has_meta("tab") \
			   and (w.get_meta("tab") as Rect2).has_point(e.position):
				if w.visible and focused == w.get_meta("content"):
					_close_win(w)
				else:
					_raise(w)
				panel.queue_redraw()
				return


# WINDOWS REMEMBER THE SIZE YOU GAVE THEM, per application, for the session.
#
# Chat opens too small to read its own first line, so you resize it; close it,
# open it again, and it is small again. Anything you have to do twice in a
# session you will do ten times in a shift. The key is the application, not the
# window: `console - 10.4.2.1 (Annika)` and `log viewer - Annika` are keyed on
# `console` and `log viewer`, so the next ticket's console opens the size you
# made the last one. Position is NOT remembered -- that is the cascade's job,
# and a remembered position is how two windows end up on top of each other.
var _geom := {}

func _app_key(title: String) -> String:
	var i := title.find(" - ")
	return title.substr(0, i) if i > 0 else title


func _win(title: String, rect: Rect2, content: Control) -> Control:
	var key := _app_key(title)
	if _geom.has(key):
		rect.size = _geom[key]
		# It was sized against a desktop that may since have changed shape.
		rect.size.x = minf(rect.size.x, size.x - 20.0) if size.x > 40.0 else rect.size.x
		rect.size.y = minf(rect.size.y, size.y - PANEL_H - FOOT_H - 16.0) \
			if size.y > 100.0 else rect.size.y
		if size.x > 40.0:
			rect.position.x = clampf(rect.position.x, 0.0, size.x - rect.size.x)
		if size.y > 100.0:
			rect.position.y = clampf(rect.position.y, PANEL_H,
				size.y - FOOT_H - rect.size.y)
	var w := Control.new()
	w.position = rect.position
	w.size = rect.size
	w.set_meta("title", title)
	w.set_meta("key", key)
	w.draw.connect(func(): _draw_win(w))
	add_child(w)

	var bar := Control.new()
	bar.size = Vector2(rect.size.x, 20)
	bar.gui_input.connect(func(e): _bar_input(w, e))
	w.add_child(bar)
	w.set_meta("bar", bar)

	var grip := Control.new()
	grip.size = Vector2(18, 18)
	grip.position = Vector2(rect.size.x - 18, rect.size.y - 18)
	grip.gui_input.connect(func(e): _grip_input(w, e))
	w.add_child(grip)
	w.set_meta("grip", grip)

	# CLIP. Without this a control paints wherever it likes, and an app that
	# draws past its own rect scribbles on the desktop -- which is how Flappy
	# came to have pipes visibly falling off the back of its window and across
	# the wallpaper. A window is a window because it has edges.
	content.clip_contents = true
	content.position = Vector2(3, 22)
	content.size = Vector2(rect.size.x - 6, rect.size.y - 25)
	w.add_child(content)
	w.set_meta("content", content)
	windows.append(w)
	_raise(w)
	return w


func _draw_win(w: Control) -> void:
	var on: bool = focused == w.get_meta("content")
	w.draw_rect(Rect2(0, 0, w.size.x, w.size.y), WIN_BG)
	w.draw_rect(Rect2(0, 0, w.size.x, w.size.y), WIN_EDGE, false, 1.0)
	w.draw_rect(Rect2(1, 1, w.size.x - 2, 19), TITLE_ON if on else TITLE_OFF)
	w.draw_string(mono, Vector2(8, 15), str(w.get_meta("title")),
		HORIZONTAL_ALIGNMENT_LEFT, w.size.x - 60, 12,
		TITLE_INK if on else TITLE_INK2)
	w.draw_string(mono, Vector2(w.size.x - 18, 15), "x",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TITLE_INK if on else TITLE_INK2)
	for i in range(3):
		var d := 4.0 + i * 4.0
		w.draw_line(Vector2(w.size.x - d, w.size.y - 2),
			Vector2(w.size.x - 2, w.size.y - d), WIN_EDGE, 1.0)


func _relayout(w: Control) -> void:
	if w.has_meta("key"):
		_geom[w.get_meta("key")] = w.size
	(w.get_meta("bar") as Control).size = Vector2(w.size.x, 20)
	(w.get_meta("grip") as Control).position = Vector2(w.size.x - 18, w.size.y - 18)
	(w.get_meta("content") as Control).size = Vector2(w.size.x - 6, w.size.y - 25)
	w.queue_redraw()


func _raise(w: Control) -> void:
	w.visible = true
	move_child(w, get_child_count() - 1)
	move_child(foot, get_child_count() - 1)
	if menu_layer:
		move_child(menu_layer, get_child_count() - 1)
	if panel:
		move_child(panel, get_child_count() - 1)
	if pad:
		move_child(pad, get_child_count() - 1)
	focused = w.get_meta("content")
	for x in windows:
		if is_instance_valid(x):
			x.queue_redraw()
	if focused and focused.has_method("take_focus"):
		focused.call("take_focus")
	panel.queue_redraw()


# WINDOWS OPEN FREE-FLOATING AND CASCADED, the way MATE does it: a sensible
# fixed size, each one down and right of the last, wrapping when it runs out
# of room. Sizing them as fractions of the screen made them LOOK tiled even
# though nothing was tiling them, which the author spotted immediately. Tiling only
# ever happens because you dragged a window to an edge.
#
# THE CASCADE STOPPED CASCADING AFTER THREE WINDOWS. The step was fixed at
# seven positions and each one was then CLAMPED to fit the screen, so as soon
# as a window was tall enough that step four hung off the bottom -- which at
# 1280x800 is anything over about 540px, ie. most of them -- every subsequent
# window was clamped to the SAME y. A playtester had five windows in one pile.
# Two things were wrong: the run has to end where the room ends rather than at
# a hardcoded seven, and when it ends the next window starts a new run instead
# of landing on top of the last one. Windows bigger than the desktop are cut
# down to it first, because a window you cannot reach the bottom of is worse
# than a small one.
var _cascade := 0

func _cascade_at(w: float, h: float) -> Rect2:
	# Before the first layout pass `size` is still zero -- which is when
	# `--open=` runs -- and every window came out at the same clamped corner.
	var W: float = size.x if size.x > 1.0 else 1280.0
	var H: float = size.y if size.y > 1.0 else 800.0
	var top := PANEL_H + 10.0
	w = minf(w, W - 40.0)
	h = minf(h, H - FOOT_H - top - 10.0)
	var step := 28.0
	var maxx := W - w - 20.0
	var maxy := H - FOOT_H - h - 10.0
	var steps: int = clampi(int(minf(maxx - 120.0, maxy - top) / step), 1, 8)
	var n: int = _cascade % steps
	var run: int = int(_cascade / steps) % 3
	_cascade += 1
	var x := clampf(120.0 + n * step + run * 13.0, 0.0, maxf(0.0, maxx))
	var y := clampf(top + n * step + run * 13.0, top, maxf(top, maxy))
	return Rect2(x, y, w, h)


# THE APPLICATIONS MENU. The word sat in the panel doing nothing, which is
# worse than not having it -- a menu that does not open reads as a broken
# desktop rather than an unfinished one.
var menu_open := false
var menu_layer: Control


func _draw_menu_layer() -> void:
	_draw_winlist()
	if desk:
		desk.draw_ctx(menu_layer)
	if not menu_open:
		return
	var r := _menu_rect()
	menu_layer.draw_rect(Rect2(r.position + Vector2(3, 3), r.size), Color(0, 0, 0, 0.18))
	menu_layer.draw_rect(r, Color("#f6f6f6"))
	menu_layer.draw_rect(r, Color("#8b929b"), false, 1.0)
	var rows := _menu_rows()
	for i in range(LAUNCHERS.size()):
		var spec: Array = LAUNCHERS[i]
		var mx: float = r.position.x + float(i / rows) * MENU_W
		var my: float = r.position.y + 6 + float(i % rows) * MENU_ROW
		if i >= rows:
			menu_layer.draw_line(Vector2(mx, r.position.y + 2),
				Vector2(mx, r.position.y + r.size.y - 2), Color("#dfe1e5"))
		menu_layer.draw_string(mono, Vector2(mx + 30, my + 17), spec[0],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#1b1b1b"))
		_draw_icon_small(menu_layer, Vector2(mx + 6, my + 4),
			spec[2] if spec.size() > 2 else spec[1])
const MENU_W := 190.0
const MENU_ROW := 26.0

# The menu has the same problem the desktop had: twenty-eight rows is taller
# than the screen. It grows sideways instead, and _menu_rows() is the single
# answer to "how many fit in a column", used by the drawing and by the hit
# test so the two cannot drift apart.
func _menu_rows() -> int:
	var usable: float = max(MENU_ROW, size.y - PANEL_H - FOOT_H - 12.0)
	return max(1, int(usable / MENU_ROW))


func _menu_rect() -> Rect2:
	var rows := _menu_rows()
	var cols := int(ceil(float(LAUNCHERS.size()) / float(rows)))
	var used: int = min(LAUNCHERS.size(), rows)
	return Rect2(4, PANEL_H, MENU_W * float(max(1, cols)),
		MENU_ROW * float(used) + 8)


# Which entry is under the pointer, or -1. Column-major, matching the draw.
func _menu_hit(p: Vector2) -> int:
	var r := _menu_rect()
	if not r.has_point(p):
		return -1
	var rows := _menu_rows()
	var col := int((p.x - r.position.x) / MENU_W)
	var row := int((p.y - r.position.y - 6) / MENU_ROW)
	if row < 0 or row >= rows:
		return -1
	var idx := col * rows + row
	return idx if idx >= 0 and idx < LAUNCHERS.size() else -1


func _draw_menu() -> void:
	if not menu_open:
		return
	var r := _menu_rect()
	panel.draw_rect(Rect2(r.position.x, r.position.y - PANEL_H + PANEL_H, r.size.x, r.size.y),
		Color("#f4f4f4"))


var _drag: Control = null
var _dragfrom := Vector2.ZERO
var _sizing: Control = null

func _bar_input(w: Control, e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			if e.position.x > w.size.x - 22:
				_close_win(w)
				return
			_drag = w
			_dragfrom = e.position
			_raise(w)
		else:
			if _drag == w:
				_snap(w, w.position + e.position)
			_drag = null
	elif e is InputEventMouseMotion and _drag == w:
		w.position += e.position - _dragfrom
		# A WINDOW DRAGGED OFF THE LEFT EDGE NEVER CAME BACK. The top was
		# clamped and the sides were not, so a window walked out past x=0 with
		# its title bar -- the only handle it has -- off the screen with it, and
		# the only way to get it back was to close it from the panel. Enough of
		# the bar stays reachable to grab it again, which is the rule every
		# window manager has: you may put a window almost anywhere, but not
		# somewhere you cannot pick it up from.
		var keep := 90.0
		w.position.x = clampf(w.position.x, keep - w.size.x, size.x - keep)
		w.position.y = clampf(w.position.y, PANEL_H, max(PANEL_H, size.y - FOOT_H - 20.0))


# SNAPPING. Drag a window against an edge and it takes half the screen; into a
# corner and it takes a quarter; against the top it fills the desktop. It is
# the one window-manager feature people use without being taught, and on a job
# where you are comparing your machine with somebody else's it is not a luxury.
func _snap(w: Control, m: Vector2) -> void:
	var W := size.x
	var H := size.y - PANEL_H - FOOT_H
	var l := m.x < 14
	var r := m.x > W - 14
	var t := m.y < PANEL_H + 14
	var b := m.y > size.y - FOOT_H - 14
	var hw := W / 2.0
	var hh := H / 2.0
	if l and t:      _place(w, Rect2(0, PANEL_H, hw, hh))
	elif l and b:    _place(w, Rect2(0, PANEL_H + hh, hw, hh))
	elif r and t:    _place(w, Rect2(hw, PANEL_H, hw, hh))
	elif r and b:    _place(w, Rect2(hw, PANEL_H + hh, hw, hh))
	elif l:          _place(w, Rect2(0, PANEL_H, hw, H))
	elif r:          _place(w, Rect2(hw, PANEL_H, hw, H))
	elif t:          _place(w, Rect2(0, PANEL_H, W, H))


func _place(w: Control, r: Rect2) -> void:
	w.position = r.position
	w.size = r.size
	_relayout(w)


func _grip_input(w: Control, e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_sizing = w if e.pressed else null
		if e.pressed:
			_raise(w)
	elif e is InputEventMouseMotion and _sizing == w:
		w.size.x = max(260.0, w.size.x + e.relative.x)
		w.size.y = max(130.0, w.size.y + e.relative.y)
		_relayout(w)


func _find(prefix: String) -> Control:
	for w in windows:
		if is_instance_valid(w) and str(w.get_meta("title")).begins_with(prefix):
			return w
	return null


# .desktop Exec names to the windows this desktop can build.
const EXEC_MAP := {
	"terminal": "term", "term": "term", "files": "files",
	"notes": "notes", "logview": "log", "log": "log", "manual": "manual",
	"browser": "browser", "g2048": "g2048", "gflappy": "gflappy",
	"gworms": "gworms", "gsnake": "gsnake", "snake": "gsnake",
	"gmines": "gmines", "minesweeper": "gmines",
	"gblocks": "gblocks", "blocks": "gblocks",
	"gsolitaire": "gsolitaire", "solitaire": "gsolitaire",
	"gliquid": "gliquid", "liquid": "gliquid", "music": "music",
	"gsand": "gsand", "sand": "gsand", "gsetris": "gsetris", "setris": "gsetris",
	"clock": "clock", "imgview": "imgview", "archman": "archman",
	"duview": "duview", "charmap": "charmap", "search": "search",
	"calc": "calc", "calculator": "calc",
	"sysmon": "sysmon", "pkgman": "pkgman", "svcman": "svcman",
	"2048": "g2048", "flappy": "gflappy", "worms": "gworms", "mines": "gmines",
	"tetris": "gsetris", "editor": "editor", "edit": "editor",
}

func _launch(kind0: String) -> void:
	var kind: String = EXEC_MAP.get(kind0, kind0)
	var existing := _find(str(TITLES.get(kind, "?")))
	if existing:
		_raise(existing)
		if false:
			alerts = 0
			_alert_msg = ""
			foot.queue_redraw()
		return

	match kind:
		"term":
			_open_terminal(0, "terminal - %s" % host,
				_cascade_at(700, 420))
		"files":
			var f := preload("res://features/pc/os/files.gd").new()
			f.mono = mono
			f.machine = machine
			f.on_open_text = func(p2: String) -> void: _open_editor(p2)
			_win("files - %s" % host, _cascade_at(470, 400), f)
		"notes":
			var n := preload("res://features/pc/os/notes.gd").new()
			n.mono = mono
			n.machine = machine
			_win("notes", _cascade_at(500, 340), n)
		"log":
			var l := preload("res://features/pc/os/logview.gd").new()
			l.mono = mono
			l.machine = machine
			l.cust = host
			_win("log viewer - %s" % host, _cascade_at(760, 440), l)
		"manual":
			var d := preload("res://features/pc/os/manual.gd").new()
			d.mono = mono
			_win("manual", _cascade_at(820, 560), d)
		"g2048":
			var g := preload("res://features/pc/os/g2048.gd").new()
			g.mono = mono
			g.machine = machine
			_win("2048", _cascade_at(360, 460), g)
		"gflappy":
			var g2 := preload("res://features/pc/os/gflappy.gd").new()
			g2.mono = mono
			g2.machine = machine
			_win("flappy", _cascade_at(520, 400), g2)
		"gworms":
			var g3 := preload("res://features/pc/os/gworms.gd").new()
			g3.mono = mono
			g3.machine = machine
			_win("worms", _cascade_at(720, 480), g3)
		"gsnake":
			var g4 := preload("res://features/pc/os/gsnake.gd").new()
			g4.mono = mono
			g4.machine = machine
			_win("snake", _cascade_at(560, 420), g4)
		"gmines":
			var g5 := preload("res://features/pc/os/gmines.gd").new()
			g5.mono = mono
			g5.machine = machine
			_win("minesweeper", _cascade_at(560, 440), g5)
		"gblocks":
			var g6 := preload("res://features/pc/os/gblocks.gd").new()
			g6.mono = mono
			g6.machine = machine
			_win("blocks", _cascade_at(520, 560), g6)
		"gsolitaire":
			var g7 := preload("res://features/pc/os/gsolitaire.gd").new()
			g7.mono = mono
			g7.machine = machine
			_win("solitaire", _cascade_at(760, 520), g7)
		"gliquid":
			var g8 := preload("res://features/pc/os/gliquid.gd").new()
			g8.mono = mono
			g8.machine = machine
			_win("liquid war", _cascade_at(760, 520), g8)
		"clock":
			var cl := preload("res://features/pc/os/clock.gd").new()
			cl.mono = mono
			cl.machine = machine
			_win("clock", _cascade_at(480, 420), cl)
		"imgview":
			var iv := preload("res://features/pc/os/imgview.gd").new()
			iv.mono = mono
			iv.machine = machine
			_win("image viewer", _cascade_at(640, 480), iv)
		"archman":
			var am := preload("res://features/pc/os/archman.gd").new()
			am.mono = mono
			am.machine = machine
			_win("archive manager", _cascade_at(720, 480), am)
		"duview":
			var dv := preload("res://features/pc/os/duview.gd").new()
			dv.mono = mono
			dv.machine = machine
			_win("disk usage", _cascade_at(720, 500), dv)
		"charmap":
			var cm := preload("res://features/pc/os/charmap.gd").new()
			cm.mono = mono
			cm.machine = machine
			_win("character map", _cascade_at(620, 460), cm)
		"search":
			var se := preload("res://features/pc/os/search.gd").new()
			se.mono = mono
			se.machine = machine
			# search.gd says of its hook: "the desktop wires this up;
			# double-clicking a hit calls it with the path." THE DESKTOP DID NOT.
			# It defaults to a no-op lambda, so double-clicking a result was not
			# an error and was not an action either -- you found the file and
			# then had to go and type its path somewhere else. The file manager
			# has had exactly this wire since it was written; search was the one
			# app that found things and could not open them.
			se.on_open = func(p2: String) -> void: _open_hit(p2)
			_win("search", _cascade_at(640, 440), se)
		"gsand":
			var sa := preload("res://features/pc/os/gsand.gd").new()
			sa.mono = mono
			sa.machine = machine
			_win("falling sand", _cascade_at(720, 560), sa)
		"gsetris":
			var st := preload("res://features/pc/os/gsetris.gd").new()
			st.mono = mono
			st.machine = machine
			_win("sand tetris", _cascade_at(560, 620), st)
		"calc":
			var ca := preload("res://features/pc/os/calc.gd").new()
			ca.mono = mono
			ca.machine = machine
			_win("calculator", _cascade_at(420, 420), ca)
		"sysmon":
			_win_tool("system monitor", "res://features/pc/os/sysmon.gd",
				_cascade_at(720, 460))
		"pkgman":
			_win_tool("package manager", "res://features/pc/os/pkgman.gd",
				_cascade_at(760, 480))
		"svcman":
			_win_tool("service manager", "res://features/pc/os/svcman.gd",
				_cascade_at(740, 460))
		"editor":
			_open_editor("~/notes.txt")


# A WINDOW THAT FILLS THE DESKTOP. The same rectangle _snap() gives a window
# dragged to the top edge, so "maximised" means one thing here.
func _maximise(w: Control) -> void:
	if w == null or not is_instance_valid(w):
		return
	_place(w, Rect2(0, PANEL_H, size.x if size.x > 40.0 else 1280.0,
		(size.y if size.y > 100.0 else 800.0) - PANEL_H - FOOT_H))


# The three apps that INSPECT A MACHINE (system monitor, package manager,
# service manager) get a `sh` hook that runs a command on it. In the
# original it followed whichever machine was interesting; here there is one.
func _win_tool(title: String, script: String, rect: Rect2) -> Control:
	var a: Control = load(script).new()
	a.mono = mono
	a.machine = machine
	a.sh = func(cmd: String) -> String:
		return str(machine.sh_on(0, cmd))
	_win("%s - %s" % [title, host], rect, a)
	return a


# A text file, in a window, editable. Clicking a .txt in the file manager
# lands here -- and it writes through the machine's own shell, so what you
# save is what `cat` shows.
# OPENING A SEARCH HIT. `find` returns directories as readily as files -- the
# form has a "directories (-type d)" mode -- and a directory dropped into the
# text editor is an empty window with a lie in the title bar.
#
# THE MACHINE DECIDES WHICH IT IS, not the string. files.gd learned this the
# hard way and its comment is still the right one: ls reports the type of the
# NAME, so for a symlink that is the link and not what it points at. stat
# follows it. A link into a directory therefore opens the directory, and a
# dangling one opens nothing rather than an editor full of nothing.
func _open_hit(path2: String) -> void:
	var st: String = machine.sh_on(0, "stat " + path2)
	if st.find("kind  dir") >= 0:
		var f := preload("res://features/pc/os/files.gd").new()
		f.mono = mono
		f.machine = machine
		f.path = path2
		f.on_open_text = func(p3: String) -> void: _open_editor(p3)
		_win("files - " + path2, _cascade_at(470, 400), f)
		return
	if st.find("kind ") < 0:
		return                        # nothing on the other end: say nothing
	_open_editor(path2)


func _open_editor(path2: String) -> void:
	# The same file twice is the same window, raised.
	var have := _find_exact("edit - " + path2)
	if have:
		_raise(have)
		return
	var ed := preload("res://features/pc/os/editor.gd").new()
	ed.mono = mono
	ed.machine = machine
	ed.path = path2
	_win("edit - " + path2, _cascade_at(560, 400), ed)


# A terminal on the machine (`which` is kept from the original's API).
func _open_terminal(_which: int, title: String, rect: Rect2) -> Control:
	var t := preload("res://features/pc/os/terminal.gd").new()
	t.mono = mono
	t.bg = TERM_BG
	t.fg = TERM_FG
	t.accent = GREEN
	t.machine = machine
	t.banner = PackedStringArray(["WhoopOS 95 on %s. `help` lists the commands, `man <name>` explains one," % host,
		"`open <app>` opens an application, `exit` closes this window.", ""])
	t.prompt_fn = func() -> String:
		var d: String = str(machine.cwd) if machine != null and "cwd" in machine else "~"
		var hm: String = str(machine.home) if machine != null and "home" in machine else ""
		if hm != "" and (d == hm or d.begins_with(hm + "/")):
			d = "~" + d.substr(hm.length())
		return "%s@%s:%s$ " % [str(machine.user) if machine != null and "user" in machine else "guest", host, d]
	t.on_command = func(line: String) -> String:
		return _run(0, line, t)
	_win(title, rect, t)
	return t


# Every command goes to the machine's own /bin/sh. The only things the
# desktop adds: `exit` closes the terminal's window, and every open window
# that shows the machine (files, sysmon...) is told to look again.
func _run(_which: int, line: String, term: Control = null) -> String:
	var s := line.strip_edges()
	if s == "":
		return ""
	var out: String = machine.sh_on(0, s)
	if s == "exit" or s.begins_with("exit "):
		if term != null:
			for w in windows:
				if is_instance_valid(w) and w.get_meta("content") == term:
					_close_win(w)
	for w in windows:
		if not is_instance_valid(w):
			continue
		var c: Variant = w.get_meta("content")
		if c and c != term and c.has_method("refresh"):
			c.call("refresh")
	if desk:
		desk.refresh()
	return out


## A window's X: it is hidden, not destroyed (the original's behaviour: an
## app opened again comes back as you left it), and the next one is focused.
func _close_win(w: Control) -> void:
	w.visible = false
	if focused == w.get_meta("content"):
		focused = null
		for i in range(windows.size() - 1, -1, -1):
			var o: Control = windows[i]
			if is_instance_valid(o) and o.visible and o != w:
				_raise(o)
				break
	panel.queue_redraw()


# --- The desktop's icons (desk.gd) ---------------------------------------------------

func _find_exact(title: String) -> Control:
	for w in windows:
		if is_instance_valid(w) and str(w.get_meta("title")) == title:
			return w
	return null


## A click on the wallpaper: the desktop has the focus now, not a window, so
## the arrow keys walk the icons. The windows stay where they are.
func desk_focus() -> void:
	menu_open = false
	winlist_open = false
	menu_layer.queue_redraw()
	if focused != null:
		focused = null
		get_viewport().gui_release_focus()
		for x in windows:
			if is_instance_valid(x):
				x.queue_redraw()
		panel.queue_redraw()


## Esc, asked politely: the topmost desktop thing goes (a rename, the
## right-click menu), and a desktop that took the focus off open windows
## gives it back. True when something used it -- false means "nothing here,
## carry on" (leave the computer). For pc_overlay.gd's _escape().
func on_escape() -> bool:
	if desk != null and desk.renaming != "":
		desk.cancel_rename()
		if pad != null and pad.osk_open:
			pad.osk_open = false
			pad.queue_redraw()
		return true
	if desk != null and desk.ctx_open:
		desk.close_ctx()
		return true
	if focused == null:
		for i in range(windows.size() - 1, -1, -1):
			var o: Control = windows[i]
			if is_instance_valid(o) and o.visible:
				_raise(o)
				return true
	return false


## Opening a desktop icon (desk.gd's entry): the right window for the kind.
func desk_open(e: Dictionary) -> void:
	var p := str(e.path)
	match str(e.kind):
		"dir":
			_open_folder(p)
		"app":
			var k: String = EXEC_MAP.get(str(e.exec), str(e.exec))
			if k in NOT_ABOARD:
				notify("%s is not installed on this computer." % str(e.label))
			elif not TITLES.has(k) and k != "editor":
				notify("%s: there is no application called %s." % [str(e.name), str(e.exec)])
			else:
				_launch(k)
		"image":
			_open_image(p)
		"archive":
			_launch("archman")
		"exec":
			desk_terminal(desk.q(p))
		_:
			_open_editor(p)


## A folder in the file manager; the same folder twice is the same window.
func _open_folder(p: String) -> void:
	var have := _find_exact("files - " + p)
	if have:
		_raise(have)
		return
	var f := preload("res://features/pc/os/files.gd").new()
	f.mono = mono
	f.machine = machine
	f.path = p
	f.on_open_text = func(p3: String) -> void: _open_editor(p3)
	_win("files - " + p, _cascade_at(470, 400), f)


## A picture in the image viewer (one viewer: it turns to the new picture).
func _open_image(p: String) -> void:
	var have := _find(str(TITLES["imgview"]))
	if have:
		_raise(have)
		var c: Control = have.get_meta("content")
		if c.has_method("open_path"):
			c.call("open_path", p)
		return
	var iv := preload("res://features/pc/os/imgview.gd").new()
	iv.mono = mono
	iv.machine = machine
	iv.dir = p.get_base_dir()
	iv.path = p
	_win("image viewer", _cascade_at(640, 480), iv)


## A line typed into the terminal (opening one if there is none), so a
## script run from the desktop runs where you can see what it said.
func desk_terminal(line: String) -> void:
	_launch("term")
	var t := focused
	if t != null and t.has_method("feed"):
		t.call("feed", line + "\n")


# FIT THE COMPUTER AND BRING IT UP. The station normally hands over a machine
# already installed; install() is a no-op then.
func _fit_core() -> void:
	machine.install(seed_no)
	addr = machine.peer_addr()
	host = _read_host()
	desk.machine = machine
	desk.refresh(true)
	panel.queue_redraw()
	foot.queue_redraw()


# The menu overlays windows, so it must see the click first. _input runs
# before any control's _gui_input, which is exactly the priority a popup needs.
func _input(e: InputEvent) -> void:
	# KEYS FOR THE DESKTOP ITSELF, when no window has them: arrows walk the
	# icons, Enter opens, Delete trashes, F2 renames, and the right-click menu
	# and a rename in progress take their keys first.
	if e is InputEventKey and e.pressed and desk != null:
		if desk.renaming != "" or desk.ctx_open or (not menu_open and not winlist_open
				and (pad == null or pad._focused() == null)):
			if desk.key(e as InputEventKey):
				get_viewport().set_input_as_handled()
		return
	if desk != null and desk.ctx_open:
		if e is InputEventMouseMotion:
			var hv: int = desk.ctx_hit((e as InputEventMouseMotion).position)
			if hv != desk.ctx_sel:
				desk.ctx_sel = hv
				menu_layer.queue_redraw()
		elif e is InputEventMouseButton and e.pressed:
			var mb := e as InputEventMouseButton
			var ci: int = desk.ctx_hit(mb.position)
			if ci >= 0:
				get_viewport().set_input_as_handled()
				if mb.button_index == MOUSE_BUTTON_LEFT:
					desk.ctx_run(ci)
				return
			desk.close_ctx()
	# THE TOAST IS A BUTTON. It says "click to open Chat" and it used to say
	# "open Chat to answer" and swallow nothing, because the footer panel it
	# is drawn on ignores the mouse. It is tested here, ahead of the windows,
	# for the same reason the menu is: it is drawn on top of them.
	if not (e is InputEventMouseButton and e.pressed
			and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
		return
	# WHERE THE CLICK WAS, NOT WHERE THE POINTER IS NOW.
	#
	# These three hit tests asked the OS for the mouse position instead of
	# reading it off the event that is being handled, which is a second source
	# of truth about a fact the event already carries -- and it is why "click to
	# open Chat" opened nothing: the toast was dismissed by the click and the
	# rect was tested against a pointer somewhere else entirely.
	var at: Vector2 = (e as InputEventMouseButton).position
	if _alert_msg != "" and _toast_screen().has_point(at):
		_alert_msg = ""
		_alert_shown = ""
		foot.queue_redraw()
		get_viewport().set_input_as_handled()
		return
	# A click IN the panel belongs to the panel: closing the popup here and
	# letting the panel toggle it straight back on is a button that never
	# closes.
	if at.y < PANEL_H:
		return
	if winlist_open:
		var hit := _winlist_hit(at)
		winlist_open = false
		menu_layer.queue_redraw()
		panel.queue_redraw()
		if hit != null:
			get_viewport().set_input_as_handled()
			_raise(hit)
			return
	if not menu_open:
		return
	var r := _menu_rect()
	if r.has_point(at):
		# _menu_hit() is column-major and this was row-only, so the second
		# column of the Applications menu launched the first column's app.
		var idx := _menu_hit(at)
		menu_open = false
		menu_layer.queue_redraw()
		get_viewport().set_input_as_handled()
		if idx >= 0:
			_launch(LAUNCHERS[idx][1])
	else:
		menu_open = false
		menu_layer.queue_redraw()


func _process(dt: float) -> void:
	# `open g2048` in a terminal asks the desktop for a window by way of the
	# machine (machine.request_app), and this turns it into one.
	if machine:
		var req: String = machine.de_requests()
		if req.strip_edges() != "":
			for r in req.split("\n"):
				if r.strip_edges() != "":
					_launch(r.strip_edges())
	_clock += dt
	_toast_tick()
	_watch_games(dt)
	if int(_clock * 2.0) != int((_clock - dt) * 2.0):
		if panel:
			panel.queue_redraw()
		if foot:
			foot.queue_redraw()


# THE MINI GAMES' TARGETS (eggs.gd GAME_TARGETS): reaching one in an open
# game window pays once per save, through the machine's world hooks. Read
# off the live game, twice a second, so a score typed into ~/.snake pays
# nothing.
const Eggs := preload("res://features/pc/os/eggs.gd")
var _games_t := 0.0

func _watch_games(dt: float) -> void:
	_games_t += dt
	if _games_t < 0.5 or machine == null or not machine.has_method("reward"):
		return
	_games_t = 0.0
	for w in windows:
		if not is_instance_valid(w) or not w.visible:
			continue
		var c: Control = w.get_meta("content")
		if c == null or c.get_script() == null:
			continue
		var app := str(c.get_script().resource_path).get_file().get_basename()
		if not Eggs.GAME_TARGETS.has(app) or not Eggs.game_met(app, c):
			continue
		var t: Array = Eggs.GAME_TARGETS[app]
		machine.reward("pc_game_" + app, int(t[1]), str(t[0]))
