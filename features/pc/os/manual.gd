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
# Drone Adventure: scripts/os/manual.gd there, part of WhoopOS 95 here
# (features/pc). The machine behind it is machine.gd, in GDScript.
# manual.gd -- the documentation app.
#
# In Tux Rocket Science this went through the boot process and the
# utilities of the ship's computer. The rule it was written under stays:
# every word here is true of the machine actually being simulated. Where it
# names a file, that file exists; where it names a command, it runs.

extends Control

var mono: Font
var scroll := 0
var section := 0

const PAGES := [
"WELCOME TO WHOOPOS 95

This is the computer in front of you: a small Unix-like system with a
desktop on top. Everything you see is real in the sense that matters --
the files are on this machine's disk, the commands read and write them,
and the windows show what the commands say. Nothing here can reach the
outside world, and nothing you do can break anything that matters.

Every computer in the valley is its own machine. The family computer in
one house does not have the same files as the till in the shop, and what
you leave on a disk is still there when you come back.

WHERE TO START

  Applications   the menu in the top left corner of the screen
  Terminal       the command line: try `help`, `ls`, `fortune | cowsay`
  Files          the file manager: your home folder is /home/guest
  This manual    left and right (or Tab) turn the pages",

"THE DESKTOP

  Applications   top left. Every entry comes from a .desktop file in
                 /usr/share/applications -- `ls` it in a terminal. Delete
                 one and its menu entry goes; that is the point.
  window list    the top panel, one button per window. Click to raise,
                 click the raised one to hide it.
  title bar      drag to move. Drag against the left or right edge to take
                 half the screen, a corner for a quarter, the top to fill it.
  x              hides the window. Open the app again and it comes back as
                 you left it.
  grip           bottom right of every window: drag to resize. Each app
                 remembers its size until the computer is switched off.
  clock          top right, with the user and the machine's name.

Esc closes the menu or the focused window; on an empty desktop it shuts
the computer down. `open <app>` in a terminal opens any application.",

"WITH A GAMEPAD

  right stick    the mouse pointer
  RT / R3        left click (hold RT to drag a window or to paint)
  LT             right click (flag a mine, erase sand)
  D-pad          the arrow keys, to the window in front
  left stick     the same as the D-pad
  A              the app's main key (Enter, or Space in the games)
  X              the app's KEY LIST: every key it knows by name, and in the
                 apps you type into, an on-screen keyboard. The terminal's
                 keyboard has a top row of whole commands.
  Y              the Applications menu
  LB / RB        the previous / next window
  B              close the window; on an empty desktop, leave
  Back / Start   leave the computer at once

ON THE KEYBOARD (on screen)

  A types the key, X is backspace, Y is shift, LB and RB move the cursor,
  B puts the keyboard away.",

"THE SHELL

The terminal runs /bin/sh. It reads one line, runs it to the end, and
prints what it said.

  a | b          the output of a is the input of b
  a > f          into the file f (>> adds to the end)
  a < f          f as the input of a
  a 2> f         errors into f;  2>&1 errors with the output
  a && b         b only if a worked;  a || b  only if it failed
  a ; b          one after the other
  X=5            a variable: echo $X, ${X}, \"$X\" ('$X' is just $X)
  $(cmd)         the output of cmd, in place
  $((1 + 2))     arithmetic
  * ? [abc]      file names that match
  ~              your home folder

  if test -f notes.txt; then cat notes.txt; else echo none; fi
  for f in *.txt; do wc -l $f; done
  while read line; do echo \"> $line\"; done < notes.txt
  greet() { echo hello $1; }; greet drone

Up and Down walk the history, Tab completes names, Ctrl+R searches what you
typed before, Ctrl+L clears, Ctrl+C abandons the line.",

"FILES

  ls             what is here (ls -a shows the hidden ones: names with a dot)
  cd DIR         go there;  cd .. up;  cd on its own goes home
  cat FILE       print it          head / tail    the start / the end
  cp A B         copy (-r for a folder)        mv A B     move or rename
  rm FILE        remove (-r for a folder)      mkdir DIR  make a folder
  touch FILE     make an empty file            stat FILE  what it is
  find / -name '*.txt'      every text file on the disk
  grep word FILE            the lines with `word` in them (-i, -n, -r)
  du -s ~ / df              how much space is used

The Files app shows the same disk: double-click (or Enter) opens a folder,
or a text file in the editor. Save in the editor with Ctrl+S, and `cat`
shows what you saved. The Notes app writes to ~/notes.txt.

The high scores of the games are files too: `cat ~/.snake`.",

"THE SYSTEM

  ps             the programs running;  kill PID  ends one
  svc            the services (svc status NAME, svc start/stop/restart NAME)
  pkg list       the installed packages (pkg info NAME, pkg verify NAME)
  dmesg          what the machine said while it booted
  uname -a       which system this is;  uptime  how long it has been on
  man NAME       the manual page of any command;  help  lists them all

The System Monitor, Service Manager, Package Manager, Disk Usage and
Archive Manager windows are the same commands with buttons on: each one
prints the command it runs, so you can always type it yourself.",

"GAMES

  2048           slide the tiles, make 2048. Arrows.
  Snake          eat, grow, do not bite yourself. Arrows, P pauses.
  Flappy         Space flaps. Do not touch the pipes.
  Blocks         falling blocks. Arrows, Z/X rotate, Space drops, C holds.
  Sand Tetris    the blocks are sand: join one colour wall to wall.
  Falling Sand   paint with sand, water, fire and more. 1-9 pick.
  Minesweeper    left click opens, right click flags. 1/2/3 difficulty.
  Solitaire      klondike: click to pick, click to place. A auto-moves.
  Worms          aim, set the power, fire. Two players or the computer.
  Liquid War     move your cursor; your army flows towards it.

Every game keeps its best in a dotfile in your home folder (`ls -a ~`).",

"TIPS

  fortune | cowsay          wisdom, delivered
  ls -a ~                   the hidden files are hidden, not secret
  man intro                 the manual's own manual
  history                   what you have typed
  open snake                any app, from the command line
  find / -name '*.txt' | wc -l
  cat /etc/os-release

Every computer in the valley is a little different. People leave notes on
their computers. Some of them are worth reading.",
]

const TITLES := ["welcome", "desktop", "gamepad", "the shell", "files",
	"the system", "games", "tips"]


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	if mono == null:
		mono = preload("res://features/pc/os/uifont.gd").mono()


func take_focus() -> void:
	grab_focus()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		grab_focus()
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll = max(0, scroll - 3); queue_redraw()
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			scroll += 3; queue_redraw()
		elif e.button_index == MOUSE_BUTTON_LEFT and e.position.y < 26:
			var i := int(e.position.x / 92)
			if i >= 0 and i < TITLES.size():
				section = i; scroll = 0; queue_redraw()
		return
	if e is InputEventKey and e.pressed:
		accept_event()
		if e.keycode == KEY_RIGHT or e.keycode == KEY_TAB:
			section = (section + 1) % PAGES.size(); scroll = 0
		elif e.keycode == KEY_LEFT:
			section = (section + PAGES.size() - 1) % PAGES.size(); scroll = 0
		elif e.keycode == KEY_DOWN:
			scroll += 2
		elif e.keycode == KEY_UP:
			scroll = max(0, scroll - 2)
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#12161e"))

	# tabs
	for i in range(TITLES.size()):
		var x := i * 92.0
		if i == section:
			draw_rect(Rect2(x, 0, 92, 24), Color("#2f6fb5"))
		draw_string(mono, Vector2(x + 8, 16), TITLES[i],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color("#e6eefb") if i == section else Color("#8b97aa"))
	draw_line(Vector2(0, 25), Vector2(size.x, 25), Color("#2b3444"))

	var body: PackedStringArray = PAGES[section].split("\n")
	var rows := int((size.y - 34) / 14)
	var first: int = clampi(scroll, 0, max(0, body.size() - rows))
	var y := 42.0
	for i in range(first, min(body.size(), first + rows)):
		var line := body[i]
		var col := Color("#c3cddb")
		if i == 0 or (line != "" and line == line.to_upper() and line.length() > 4):
			col = Color("#d3b06a")
		elif line.begins_with("  "):
			col = Color("#8fd6a4")
		draw_string(mono, Vector2(10, y), line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		y += 14

	if body.size() > rows:
		draw_string(mono, Vector2(size.x - 150, size.y - 6),
			"%d/%d  scroll, arrows" % [first, body.size()],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#5d6878"))
