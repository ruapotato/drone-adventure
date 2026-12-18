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
# desk.gd -- the icons on the WhoopOS 95 wallpaper: ~/Desktop, drawn.
#
# The owner: "Files that show up on your desktop should actually show up
# graphically as well, not just on the terminal." So THE DESKTOP IS A
# DIRECTORY. Every icon here is a name in ~/Desktop on the machine's disk and
# nothing else; there is no list of icons kept anywhere that could disagree
# with `ls ~/Desktop`. `touch ~/Desktop/x` makes an icon, `rm` takes it away,
# saving from the editor into ~/Desktop puts one there. Dotfiles are hidden,
# as `ls` hides them.
#
# It is a layer of its own between the wallpaper and the windows, so a window
# always covers the icons behind it and a click on a window never reaches
# one. The right-click menu is drawn on the desktop's menu layer, above the
# windows, like the Applications menu.
#
# The listing is LOOKED AT, not trusted: four times a second while the
# desktop is on screen the directory is compared with what is drawn (names,
# kinds, modes and the launchers' text), which is a few dictionary reads.
# Commands, the editor and the file manager all change the disk in their own
# ways; watching the disk is the one way to see all of them.
#
# Every CHANGE goes through the machine's own shell (mkdir, mv, touch), so
# what the desktop does is what `history` and a terminal would have done.

extends Control

const Icons := preload("res://features/pc/os/icons.gd")

var de: Control = null            # de.gd
var machine: Object = null
var mono: Font

var items: Array = []             # {name, path, kind, icon, label, exec}
var order: PackedStringArray = [] # names, in the order they are laid out
var sel := ""                     # the selected name, "" for none
var _sig := ""
var _poll := 0.0

# Double clicks are counted here, not trusted to the event: the pad's pointer
# pushes plain clicks, and a double click is the same icon twice, quickly.
var _last_click_name := ""
var _last_click_at := -10.0
const DOUBLE_S := 0.45

# The right-click menu.
var ctx_open := false
var ctx_at := Vector2.ZERO
var ctx_rows: Array = []          # [label, action]
var ctx_sel := -1
var ctx_target := ""              # the icon it is about, "" for the wallpaper

# Renaming, in place, under the icon.
var renaming := ""
var rename_buf := ""

const CELL_W := 92.0
const CELL_H := 80.0
const ICON := 36.0
const LABEL_FS := 11
const CTX_W := 190.0
const CTX_ROW := 22.0

const ELF := "\u007fWELF "      # machine.gd's binaries start with this
const TRASH := "~/.local/share/Trash/files"

const IMAGE_EXT := ["art", "png", "jpg", "jpeg", "gif", "bmp", "xpm", "ppm", "ico", "svg"]
const ARCHIVE_EXT := ["tar", "gz", "tgz", "zip", "bz2", "xz", "7z", "rar", "deb", "pkg", "cpio", "lzh"]
const TEXT_EXT := ["txt", "md", "log", "conf", "cfg", "ini", "csv", "plan", "nfo", "json", "list",
	"m3u", "rc", "diz", "me", "doc", "readme", "1st", "note", "notes"]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if mono == null:
		mono = preload("res://features/pc/os/uifont.gd").mono()
	refresh(true)


func _process(dt: float) -> void:
	_poll += dt
	if _poll < 0.25:
		return
	_poll = 0.0
	if is_visible_in_tree():
		refresh()


func desk_dir() -> String:
	return str(machine.home) + "/Desktop" if machine != null and "home" in machine else "/home/guest/Desktop"


# --------------------------------------------------------------- the listing

## Looks at ~/Desktop again; rebuilds only when it changed (or when forced).
func refresh(force := false) -> void:
	if machine == null or not machine.has_method("lookup"):
		return
	var d = machine.lookup(desk_dir())
	var names: Array = []
	var sig := ""
	if d != null and d.k == "d":
		names = d.c.keys()
		names.sort()
		for nm in names:
			var n = d.c[nm]
			sig += "%s|%s|%s" % [nm, n.k, str(n.get("mode", 0))]
			if n.k == "l":
				var t = machine.lookup(desk_dir() + "/" + str(nm))
				sig += "|" + str(n.to) + ("|d" if t != null and t.k == "d" else "|f" if t != null else "|x")
			elif n.k == "f" and str(nm).ends_with(".desktop"):
				sig += "|%d" % hash(str(n.d))
			elif n.k == "f":
				sig += "|" + str(n.d).substr(0, 8)
			sig += "\n"
	if sig == _sig and not force:
		return
	_sig = sig
	items = []
	var keep: PackedStringArray = []
	for nm in order:
		if nm in names and not str(nm).begins_with("."):
			keep.append(nm)
	# New names go to the end, so an icon you have found stays where it was.
	# The first listing puts folders first, then by name, like a fresh
	# desktop's "arrange by name".
	var fresh: Array = []
	for nm in names:
		if str(nm).begins_with(".") or str(nm) in keep:
			continue
		fresh.append(str(nm))
	if order.is_empty():
		fresh.sort_custom(func(a, b):
			var da: bool = machine.is_dir(desk_dir() + "/" + a)
			var db: bool = machine.is_dir(desk_dir() + "/" + b)
			if da != db:
				return da
			return a.naturalnocasecmp_to(b) < 0)
	for nm in fresh:
		keep.append(nm)
	order = keep
	for nm in order:
		items.append(_classify(nm))
	if sel != "" and not sel in order:
		sel = ""
	if renaming != "" and not renaming in order:
		renaming = ""
	if ctx_open and ctx_target != "" and not ctx_target in order:
		close_ctx()
	queue_redraw()


func _ext(nm: String) -> String:
	var i := nm.rfind(".")
	return nm.substr(i + 1).to_lower() if i > 0 else ""


## What a name on the desktop is, read off its node (links followed).
func _classify(nm: String) -> Dictionary:
	var p := desk_dir() + "/" + nm
	var e := {"name": nm, "path": p, "kind": "blob", "icon": "blob", "label": nm, "exec": ""}
	var n = machine.lookup(p)
	if n == null:
		return e                     # a dangling link: nothing to open
	if n.k == "d":
		e.kind = "dir"
		e.icon = "folder"
		return e
	var data := str(n.get("d", ""))
	var mode := int(n.get("mode", 420))
	var ext := _ext(nm)
	if ext == "desktop":
		var exec := ""
		var title := ""
		var icon := ""
		for row in data.split("\n"):
			if row.begins_with("Exec="):
				exec = row.substr(5).strip_edges().split(" ")[0]
			elif row.begins_with("Name="):
				title = row.substr(5).strip_edges()
			elif row.begins_with("Icon="):
				icon = row.substr(5).strip_edges()
		if exec != "":
			e.kind = "app"
			e.exec = exec
			e.icon = icon if icon != "" else "app"
			e.label = title if title != "" else nm.get_basename()
			return e
		# A launcher with no Exec line is a damaged text file: it opens in
		# the editor, which is where you fix it.
		e.kind = "text"
		e.icon = "doc"
		return e
	if data.begins_with(ELF) or data.begins_with("#!") or ext == "sh" or (mode & 73) != 0:
		e.kind = "exec"
		e.icon = "script"
		return e
	if ext in IMAGE_EXT:
		e.kind = "image"
		e.icon = "picture"
		return e
	if ext in ARCHIVE_EXT:
		e.kind = "archive"
		e.icon = "archive"
		return e
	if ext == "" or ext in TEXT_EXT:
		e.kind = "text"
		e.icon = "doc"
		return e
	e.kind = "blob"
	e.icon = "blob"
	return e


func index_of(nm: String) -> int:
	for i in items.size():
		if items[i].name == nm:
			return i
	return -1


# -------------------------------------------------------------------- layout

func _top() -> float:
	return de.PANEL_H + 8.0


func rows() -> int:
	var h: float = (size.y if size.y > 100.0 else 800.0) - de.PANEL_H - de.FOOT_H - 12.0
	return maxi(1, int(h / CELL_H))


## The cell of icon i: down the first column, then the next, from top left.
func cell(i: int) -> Rect2:
	var r := rows()
	return Rect2(8.0 + float(i / r) * CELL_W, _top() + float(i % r) * CELL_H, CELL_W, CELL_H)


## The icon under p, or -1. Only the art and the label count, not the gaps.
func hit(p: Vector2) -> int:
	for i in items.size():
		var c := cell(i)
		var art := Rect2(c.position.x + (CELL_W - ICON) * 0.5 - 4.0, c.position.y + 2.0, ICON + 8.0, ICON + 6.0)
		var lab := Rect2(c.position.x + 2.0, c.position.y + ICON + 8.0, CELL_W - 4.0, 30.0)
		if art.has_point(p) or lab.has_point(p):
			return i
	return -1


# ------------------------------------------------------------------- drawing

func _draw() -> void:
	for i in items.size():
		_draw_item(i)


func _draw_item(i: int) -> void:
	var e: Dictionary = items[i]
	var c := cell(i)
	var on: bool = e.name == sel
	var at := Vector2(c.position.x + (CELL_W - ICON) * 0.5, c.position.y + 4.0)
	if on:
		draw_rect(Rect2(at - Vector2(4, 3), Vector2(ICON + 8, ICON + 6)), Color(0.24, 0.43, 0.71, 0.45))
	Icons.draw_icon(self, at, ICON, str(e.icon))
	if e.kind == "app":
		Icons.draw_shortcut_badge(self, at + Vector2(-2, 2), ICON * 0.62)
	var y := c.position.y + ICON + 10.0
	if renaming == e.name:
		_draw_rename(c, y)
		return
	var lines := label_lines(str(e.label), CELL_W - 6.0)
	for li in lines.size():
		var t: String = lines[li]
		var tw: float = mono.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS).x
		var x := c.position.x + (CELL_W - tw) * 0.5
		var ly := y + 12.0 + li * 13.0
		if on:
			draw_rect(Rect2(x - 3, ly - 11, tw + 6, 14), de.TITLE_ON)
		else:
			draw_string(mono, Vector2(x + 1, ly + 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS, Color(0, 0, 0, 0.55))
		draw_string(mono, Vector2(x, ly), t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS, Color.WHITE)


func _draw_rename(c: Rect2, y: float) -> void:
	var w := CELL_W + 40.0
	var r := Rect2(c.position.x + (CELL_W - w) * 0.5, y, w, 16)
	r.position.x = maxf(2.0, r.position.x)
	draw_rect(r, Color.WHITE)
	draw_rect(r, de.TITLE_ON, false, 1.0)
	var t := rename_buf
	# Show the end of a long name: that is where the caret is.
	while t.length() > 1 and mono.get_string_size(t + "_", HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS).x > w - 8:
		t = t.substr(1)
	draw_string(mono, r.position + Vector2(4, 12), t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS, de.INK)
	var cx := r.position.x + 4 + mono.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS).x
	draw_rect(Rect2(cx, r.position.y + 3, 1, 11), de.INK)
	draw_string(mono, Vector2(r.position.x, r.position.y + 28), "Enter: rename", HORIZONTAL_ALIGNMENT_CENTER, w,
		9, Color(1, 1, 1, 0.8))


## A label in at most two lines; the second ends in "..." when the name is
## longer than that. Breaks after a space, _, - or . when it can, so
## "shopping_list.txt" reads as "shopping_" / "list.txt".
func label_lines(t: String, w: float) -> PackedStringArray:
	if _w(t) <= w:
		return PackedStringArray([t])
	var cut := t.length() - 1
	while cut > 1 and _w(t.substr(0, cut)) > w:
		cut -= 1
	var brk := cut
	for k in range(cut, maxi(1, cut - 8), -1):
		if " _-.".find(t[k - 1]) >= 0:
			brk = k
			break
	var first := t.substr(0, brk).strip_edges()
	var rest := t.substr(brk).strip_edges()
	if _w(rest) > w:
		while rest.length() > 1 and _w(rest + "...") > w:
			rest = rest.substr(0, rest.length() - 1)
		rest += "..."
	return PackedStringArray([first, rest])


func _w(t: String) -> float:
	return mono.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_FS).x


# ------------------------------------------------------------- the ctx menu

func ctx_rect() -> Rect2:
	var h := CTX_ROW * ctx_rows.size() + 8.0
	var W: float = size.x if size.x > 100.0 else 1280.0
	var H: float = size.y if size.y > 100.0 else 800.0
	return Rect2(clampf(ctx_at.x, 2.0, W - CTX_W - 4.0), clampf(ctx_at.y, de.PANEL_H, H - de.FOOT_H - h - 2.0), CTX_W, h)


func ctx_hit(p: Vector2) -> int:
	var r := ctx_rect()
	if not r.has_point(p):
		return -1
	var i := int((p.y - r.position.y - 4.0) / CTX_ROW)
	return i if i >= 0 and i < ctx_rows.size() else -1


func open_ctx(at: Vector2, target: String) -> void:
	commit_rename()
	ctx_at = at
	ctx_target = target
	ctx_rows = []
	if target == "":
		ctx_rows = [["New Folder", "mkdir"], ["New Text File", "touch"], ["Open Terminal Here", "term"]]
	else:
		var e: Dictionary = items[index_of(target)]
		ctx_rows.append(["Open", "open"])
		if e.kind != "dir":
			ctx_rows.append(["Open with Editor", "edit"])
		ctx_rows.append(["Rename", "rename"])
		ctx_rows.append(["Move to Trash", "trash"])
	ctx_sel = 0 if de.pad != null and de.pad.active else -1
	ctx_open = true
	de.menu_open = false
	de.move_child(de.menu_layer, de.get_child_count() - 1)
	de.move_child(de.panel, de.get_child_count() - 1)
	if de.pad:
		de.move_child(de.pad, de.get_child_count() - 1)
	de.menu_layer.queue_redraw()


func close_ctx() -> void:
	if ctx_open:
		ctx_open = false
		de.menu_layer.queue_redraw()


func ctx_run(i: int) -> void:
	if i < 0 or i >= ctx_rows.size():
		return
	var act: String = ctx_rows[i][1]
	var target := ctx_target
	close_ctx()
	match act:
		"open":
			open_item(target)
		"edit":
			de._open_editor(desk_dir() + "/" + target)
		"rename":
			start_rename(target)
		"trash":
			trash(target)
		"mkdir":
			_new_thing("new_folder", "", "mkdir")
		"touch":
			_new_thing("new_file", ".txt", "touch")
		"term":
			de.desk_terminal("cd " + q(desk_dir()))


func draw_ctx(c: CanvasItem) -> void:
	if not ctx_open:
		return
	var r := ctx_rect()
	c.draw_rect(Rect2(r.position + Vector2(3, 3), r.size), Color(0, 0, 0, 0.18))
	c.draw_rect(r, Color("#f6f6f6"))
	c.draw_rect(r, Color("#8b929b"), false, 1.0)
	for i in ctx_rows.size():
		var y := r.position.y + 4.0 + i * CTX_ROW
		var on := i == ctx_sel
		if on:
			c.draw_rect(Rect2(r.position.x + 2, y, r.size.x - 4, CTX_ROW), de.TITLE_ON)
		c.draw_string(mono, Vector2(r.position.x + 12, y + 15), str(ctx_rows[i][0]), HORIZONTAL_ALIGNMENT_LEFT,
			r.size.x - 20, 12, Color.WHITE if on else Color("#1b1b1b"))


# ------------------------------------------------------------------- actions

## A path in single quotes for the shell: names with spaces stay one word.
static func q(p: String) -> String:
	return "'" + p.replace("'", "'\\''") + "'"


func _sh(cmd: String) -> String:
	return str(machine.sh_on(0, cmd))


func open_item(nm: String) -> void:
	var i := index_of(nm)
	if i < 0:
		return
	sel = nm
	queue_redraw()
	de.desk_open(items[i])


func trash(nm: String) -> void:
	var was := index_of(nm)
	if was < 0:
		return
	var dst: String = machine.abs_path(TRASH)
	_sh("mkdir -p " + q(dst))
	var to := nm
	var k := 2
	while machine.exists(dst + "/" + to):
		to = "%s.%d" % [nm, k]
		k += 1
	var out := _sh("mv %s %s" % [q(desk_dir() + "/" + nm), q(dst + "/" + to)])
	if out.strip_edges() != "":
		de.notify(out.strip_edges())
	var had := sel == nm
	refresh()
	# The selection moves to the neighbour, so Delete, Delete clears a row.
	if had and index_of(nm) < 0:
		sel = items[clampi(was, 0, items.size() - 1)].name if not items.is_empty() else ""
		queue_redraw()


func _new_thing(base: String, ext: String, cmd: String) -> void:
	var nm := base + ext
	var k := 2
	while machine.exists(desk_dir() + "/" + nm):
		nm = "%s_%d%s" % [base, k, ext]
		k += 1
	var out := _sh("%s %s" % [cmd, q(desk_dir() + "/" + nm)])
	if out.strip_edges() != "":
		de.notify(out.strip_edges())
	refresh()
	if index_of(nm) >= 0:
		sel = nm
		start_rename(nm)


func start_rename(nm: String) -> void:
	if index_of(nm) < 0:
		return
	renaming = nm
	rename_buf = nm
	sel = nm
	# On the pad there is no keyboard: bring up the on-screen one.
	if de.pad != null and de.pad.active:
		de.pad.osk_open = true
		de.pad.osk_r = 0
		de.pad.osk_c = 0
		de.pad.queue_redraw()
	queue_redraw()


func cancel_rename() -> void:
	if renaming != "":
		renaming = ""
		queue_redraw()


func commit_rename() -> void:
	if renaming == "":
		return
	var old := renaming
	var nm := rename_buf.strip_edges()
	renaming = ""
	if de.pad != null and de.pad.osk_open:
		de.pad.osk_open = false
		de.pad.queue_redraw()
	if nm == "" or nm == old or nm.find("/") >= 0 or nm == "." or nm == "..":
		queue_redraw()
		return
	if machine.exists(desk_dir() + "/" + nm):
		de.notify("There is already something called %s on the desktop." % nm)
		queue_redraw()
		return
	var out := _sh("mv %s %s" % [q(desk_dir() + "/" + old), q(desk_dir() + "/" + nm)])
	if out.strip_edges() != "":
		de.notify(out.strip_edges())
	# The icon keeps its place under its new name.
	var at := order.find(old)
	if at >= 0:
		order[at] = nm
	sel = nm
	refresh(true)


## Keys while the desktop itself has the focus. True when the key was used.
func key(k: InputEventKey) -> bool:
	if renaming != "":
		match k.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				commit_rename()
			KEY_BACKSPACE:
				rename_buf = rename_buf.substr(0, maxi(0, rename_buf.length() - 1))
			_:
				if k.unicode >= 32 and not k.ctrl_pressed and char(k.unicode) != "/":
					rename_buf += char(k.unicode)
		queue_redraw()
		return true
	if ctx_open:
		match k.keycode:
			KEY_UP:
				ctx_sel = posmod(ctx_sel - 1, ctx_rows.size())
			KEY_DOWN:
				ctx_sel = posmod(ctx_sel + 1, ctx_rows.size())
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				ctx_run(ctx_sel)
				return true
			_:
				return false
		de.menu_layer.queue_redraw()
		return true
	if items.is_empty():
		return false
	var i := index_of(sel)
	var r := rows()
	match k.keycode:
		KEY_UP:
			move(-1)
		KEY_DOWN:
			move(1)
		KEY_LEFT:
			move(-r)
		KEY_RIGHT:
			move(r)
		KEY_HOME:
			sel = items[0].name
		KEY_END:
			sel = items[items.size() - 1].name
		KEY_ENTER, KEY_KP_ENTER:
			if i >= 0:
				open_item(sel)
		KEY_DELETE:
			if i >= 0:
				trash(sel)
		KEY_F2:
			if i >= 0:
				start_rename(sel)
		KEY_MENU:
			if i >= 0:
				open_ctx(cell(i).position + Vector2(CELL_W * 0.6, ICON), sel)
			else:
				open_ctx(Vector2(120, 120), "")
		_:
			return false
	queue_redraw()
	return true


## Moves the selection by d icons (down the column is +1, across is +rows).
func move(d: int) -> void:
	if items.is_empty():
		return
	var i := index_of(sel)
	if i < 0:
		sel = items[0].name
	else:
		var j := i + d
		if j >= 0 and j < items.size():
			sel = items[j].name
		elif absi(d) > 1 and d > 0:
			sel = items[items.size() - 1].name
	queue_redraw()


# --------------------------------------------------------------------- mouse

func _gui_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed):
		return
	var mb := e as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
		return
	accept_event()
	de.desk_focus()
	var i := hit(mb.position)
	if renaming != "" and (i < 0 or items[i].name != renaming):
		commit_rename()
		i = hit(mb.position)
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if i >= 0:
			sel = items[i].name
			queue_redraw()
			open_ctx(mb.position, sel)
		else:
			sel = ""
			queue_redraw()
			open_ctx(mb.position, "")
		return
	close_ctx()
	if i < 0:
		sel = ""
		_last_click_name = ""
		queue_redraw()
		return
	var nm: String = items[i].name
	var now := Time.get_ticks_msec() / 1000.0
	var dbl := mb.double_click or (nm == _last_click_name and now - _last_click_at < DOUBLE_S)
	sel = nm
	queue_redraw()
	if dbl:
		_last_click_name = ""
		_last_click_at = -10.0
		open_item(nm)
	else:
		_last_click_name = nm
		_last_click_at = now


## The D-pad on the desktop (de_pad.gd): the same walk as the arrow keys.
func desk_pad_dir(b: int) -> void:
	match b:
		JOY_BUTTON_DPAD_UP:
			move(-1)
		JOY_BUTTON_DPAD_DOWN:
			move(1)
		JOY_BUTTON_DPAD_LEFT:
			move(-rows())
		JOY_BUTTON_DPAD_RIGHT:
			move(rows())
