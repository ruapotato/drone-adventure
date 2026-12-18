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
# machine.gd -- the computer inside a WhoopOS 95 box, in GDScript.
#
# A stand-in for Tux Rocket Science's TrsComputer (same author): there the
# desktop talked to an emulated RV64 machine through the trs_core
# GDExtension; here the same narrow API is answered by an in-memory
# filesystem, a shell (sh.gd) and a userland of commands written in
# GDScript (cmd_*.gd). Nothing here touches the real disk, the network, the
# host OS or the game save: the "disk" is a tree of Dictionaries that lives
# as long as the game session.
#
# The API the desktop and its apps use (the same names and meanings as
# TrsComputer's):
#   install(seed)          fit the computer: seed its disk (seed.gd)
#   booted() -> bool       always true: the box is up
#   sh_on(which, line)     run a shell line to the end; stdout and stderr,
#                          in order, as one String. `which` is ignored (one
#                          machine); sh(line) is the same
#   read_file(path)        a file's contents, "" when it is not there
#   write_file(path, data) -> bool
#   list_dir(path)         the names in a directory, one per line
#   de_apps()              the .desktop registry: "key\tName\tIcon" lines
#   de_requests()          windows programs asked for (`open g2048`), drained
#   scripts(), api(line), peer_addr() -> "", on_rescue() -> false

extends RefCounted

const Sh = preload("res://features/pc/os/sh.gd")
const Seed = preload("res://features/pc/os/seed.gd")
const MODULES := [
	"res://features/pc/os/cmd_core.gd",
	"res://features/pc/os/cmd_files.gd",
	"res://features/pc/os/cmd_text.gd",
	"res://features/pc/os/cmd_sys.gd",
	"res://features/pc/os/cmd_net.gd",
	"res://features/pc/os/cmd_fun.gd",
	"res://features/pc/os/eggs.gd",      # last: its sudo replaces the plain one
]

## What a binary on this disk looks like: the marker, then the command's name.
## /bin/ls holds "\u007fWELF ls\n...", and running any file that starts with
## the marker runs the command it names (cp /bin/ls /tmp/x; /tmp/x is ls).
const ELF := "\u007fWELF "

var host := "family-pc"
var user := "guest"
var home := "/home/guest"
var kind := "home"            # "home" or "office": what seed.gd fills in
var ctx := "home"             # where it stands (room_kit ctx: home, shop, sheriff, hobby)
var seed_no := 0
var installed := false

## The disk. A node is a Dictionary:
##   {"k": "d", "c": {name: node}, "mode": 493, "mt": unix time}
##   {"k": "f", "d": String,       "mode": 420, "mt": unix time}
##   {"k": "l", "to": String,      "mode": 511, "mt": unix time}
var root := {}

## The session (one, as on the original: sh_on(0) is one shell process).
var cwd := "/"
var env := {}
var status := 0
var history: PackedStringArray = []
var cmds := {}                # name -> Callable(p: Proc) -> int
var modules: Array = []       # the cmd_*.gd instances, kept alive
var state := {}               # anything the commands keep (procs, services...)
var boot_msec := 0
var _requests: PackedStringArray = []
## The game outside the box (pc_station.gd), or null: rewards and flags kept
## in the save. claim(id, crystals, text) -> bool, has_flag(f), set_flag(f).
var world_hooks: Object = null
var _sh = null
var _rng := RandomNumberGenerator.new()


func _init(hostname := "family-pc", kind_ := "home", user_ := "guest") -> void:
	host = hostname
	kind = kind_
	user = user_
	home = "/home/" + user
	boot_msec = Time.get_ticks_msec()


# --- The TrsComputer API ------------------------------------------------------------

func install(seed_ := 0) -> void:
	if installed:
		return
	installed = true
	seed_no = seed_
	_rng.seed = seed_
	root = _dir(493)
	for path in MODULES:
		if not ResourceLoader.exists(path):
			continue
		var m = load(path).new()
		modules.append(m)
		if m.has_method("register"):
			m.register(self)
	env = {"HOME": home, "USER": user, "LOGNAME": user, "SHELL": "/bin/sh", "TERM": "whoopterm",
		"PATH": "/bin:/usr/bin:/sbin:/usr/sbin:/usr/games", "HOSTNAME": host, "PWD": home, "LANG": "C.UTF-8"}
	Seed.fill(self)
	# Every command is a file on the disk, so `ls /bin` lists them and
	# deleting one deletes it.
	for name in cmds:
		var where = "/usr/bin/" if bin_dir(name) == "" else bin_dir(name)
		if lookup(where + name) == null:
			mkfile(where + name, ELF + name + "\n" + _blob(name), 493, 0)
	# Modules that need the finished disk (the package database hashes the
	# binaries just made) get a second look at it.
	for mod in modules:
		if mod.has_method("post_install"):
			mod.post_install(self)
	cwd = home if is_dir(home) else "/"
	env["PWD"] = cwd
	_sh = Sh.new(self)


func booted() -> bool:
	return installed


func sh(line: String) -> String:
	return sh_on(0, line)


func sh_on(_which: int, line: String) -> String:
	if not installed:
		install(seed_no)
	return _sh.run_line(line)


func read_file(path: String) -> String:
	var n = lookup(abs_path(path))
	return str(n.d) if n != null and n.k == "f" else ""


func write_file(path: String, data: String) -> bool:
	return write(abs_path(path), data) == ""


func list_dir(path: String) -> String:
	var n = lookup(abs_path(path))
	if n == null or n.k != "d":
		return ""
	var names: Array = n.c.keys()
	names.sort()
	return "\n".join(PackedStringArray(names)) + ("\n" if not names.is_empty() else "")


func de_apps() -> String:
	var d = lookup("/usr/share/applications")
	if d == null or d.k != "d":
		return ""
	var names: Array = d.c.keys()
	names.sort()
	var out := ""
	for nm in names:
		var f = d.c[nm]
		if f.k != "f" or not str(nm).ends_with(".desktop") or str(nm).length() < 9:
			continue
		var key = str(nm).substr(0, str(nm).length() - 8)
		var title := ""
		var icon := ""
		for row in str(f.d).split("\n"):
			if row.begins_with("Name="):
				title = row.substr(5)
			elif row.begins_with("Icon="):
				icon = row.substr(5)
		out += "%s\t%s\t%s\n" % [key, title if title != "" else key, icon]
	return out


func de_requests() -> String:
	if _requests.is_empty():
		return ""
	var s = "\n".join(_requests) + "\n"
	_requests = PackedStringArray()
	return s


## A program asking the desktop for a window (`open`).
func request_app(key: String) -> void:
	_requests.append(key)


# --- The world outside (eggs.gd) ----------------------------------------------------

## Pays a reward once per save (through the station); false if it was paid
## before, or if there is no game around this machine (a test).
func reward(id: String, crystals: int, text: String) -> bool:
	if world_hooks != null and world_hooks.has_method("claim"):
		return bool(world_hooks.claim(id, crystals, text))
	return false


## A flag kept in the save (the '83 tapes opened, say).
func flag(f: String) -> bool:
	if world_hooks != null and world_hooks.has_method("has_flag"):
		return bool(world_hooks.has_flag(f))
	return bool(state.get("flag:" + f, false))


func set_flag(f: String) -> void:
	state["flag:" + f] = true
	if world_hooks != null and world_hooks.has_method("set_flag"):
		world_hooks.set_flag(f)


## Runs a command (already split into words) for another one (sudo), with
## that one's input, and adds what it printed to that one's output.
func run_as(argv: PackedStringArray, p) -> int:
	var io = Sh.Io.new()
	io.input = p.input
	io.piped = p.piped
	var st = _sh.run_argv(argv, io)
	p.out += io.out
	p.err += io.err
	return st


func scripts() -> String:
	return ""


func api(_line: String) -> String:
	return ""


func peer_addr() -> String:
	return ""


func on_rescue() -> bool:
	return false


# --- Commands -----------------------------------------------------------------------

## A command module calls this from its register(m).
## where: "/bin/", "/usr/bin/", "/sbin/", "/usr/sbin/" or "/usr/games/".
func add_cmd(name: String, fn: Callable, where := "/bin/") -> void:
	cmds[name] = fn
	state["bin_dir:" + name] = where


func bin_dir(name: String) -> String:
	return str(state.get("bin_dir:" + name, ""))


## Some bytes for a binary to look like a binary (and have a believable
## size): a slice of one shared block of noise, made once.
static var _noise := ""

func _blob(name: String) -> String:
	if _noise == "":
		var r = RandomNumberGenerator.new()
		r.seed = 95
		var glyphs = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-@"
		var parts := PackedStringArray()
		for k in 256:
			var w := ""
			for _c in 16:
				w += glyphs[r.randi_range(0, glyphs.length() - 1)]
			parts.append(w)
		_noise = "".join(parts)
	var h = absi(hash(name))
	var n = 400 + h % 2400
	var at = h % (_noise.length() - n)
	return _noise.substr(at, n)


func uptime_s() -> float:
	return (Time.get_ticks_msec() - boot_msec) / 1000.0 + 3600.0 * 3.0 + float(seed_no % 5000)


func rng() -> RandomNumberGenerator:
	return _rng


# --- The filesystem -----------------------------------------------------------------

static func now() -> int:
	return int(Time.get_unix_time_from_system())


func _dir(mode := 493, mt := -1) -> Dictionary:
	return {"k": "d", "c": {}, "mode": mode, "mt": now() if mt < 0 else mt}


## `p` made absolute against the working directory, with . and .. resolved
## (lexically, as a path string: symlinks are followed by lookup()).
func abs_path(p: String, base := "") -> String:
	if base == "":
		base = cwd
	if p == "~" or p.begins_with("~/"):
		p = home + p.substr(1)
	var full = p if p.begins_with("/") else base.trim_suffix("/") + "/" + p
	var parts: Array = []
	for c in full.split("/", false):
		if c == "." or c == "":
			continue
		if c == "..":
			if not parts.is_empty():
				parts.pop_back()
			continue
		parts.append(c)
	return "/" + "/".join(PackedStringArray(parts))


## The node at an absolute path, or null. Links along the way are followed;
## the last one only when `follow`.
func lookup(path: String, follow := true, depth := 0) -> Variant:
	if depth > 8:
		return null
	if path == "/" or path == "":
		return root
	# /root is root's: only sudo (eggs.gd) gets in.
	if path.begins_with("/root") and (path.length() == 5 or path[5] == "/") and not state.get("root", false) and installed and _sh != null:
		return null
	var parts = path.split("/", false)
	var n = root
	var walked := ""
	for i in parts.size():
		if n.k != "d":
			return null
		var c = parts[i]
		if c == "..":
			walked = walked.get_base_dir() if walked.count("/") > 1 else ""
			n = lookup(walked if walked != "" else "/", true, depth + 1)
			if n == null:
				return null
			continue
		if c == ".":
			continue
		if not n.c.has(c):
			return null
		var nx = n.c[c]
		var last = i == parts.size() - 1
		if nx.k == "l" and (follow or not last):
			var tgt: String = nx.to
			var at = abs_path(tgt, walked if walked != "" else "/")
			nx = lookup(at, true, depth + 1)
			if nx == null:
				return null
			walked = at
		else:
			walked += "/" + c
		n = nx
	return n


func exists(path: String) -> bool:
	return lookup(path) != null


func is_dir(path: String) -> bool:
	var n = lookup(path)
	return n != null and n.k == "d"


func is_file(path: String) -> bool:
	var n = lookup(path)
	return n != null and n.k == "f"


## [parent node, leaf name] for creating `path`, or [null, why].
func parent_of(path: String) -> Array:
	var p = abs_path(path)
	if p == "/":
		return [null, "is the root"]
	var dir = p.get_base_dir()
	var d = lookup(dir)
	if d == null:
		return [null, "no such directory: " + dir]
	if d.k != "d":
		return [null, "not a directory: " + dir]
	return [d, p.get_file()]


## Writes a file (creating it). "" on success, else why not.
func write(path: String, data: String, append := false) -> String:
	var p = abs_path(path)
	if p == "/dev/null":
		return ""
	if p.begins_with("/proc/"):
		return "read-only file system"
	var n = lookup(p)
	if n != null:
		if n.k == "d":
			return "is a directory"
		if n.k != "f":
			return "cannot write"
		n.d = (str(n.d) + data) if append else data
		n.mt = now()
		return ""
	var pr = parent_of(p)
	if pr[0] == null:
		return str(pr[1])
	pr[0].c[pr[1]] = {"k": "f", "d": data, "mode": 420, "mt": now()}
	pr[0].mt = now()
	return ""


## Seeding helpers: make parents as needed. mt: -1 now, 0 "install time".
func mkdir_p(path: String, mode := 493, mt := -1) -> Dictionary:
	var n = root
	for c in abs_path(path).split("/", false):
		if not n.c.has(c) or n.c[c].k != "d":
			n.c[c] = _dir(mode, _mt(mt))
		n = n.c[c]
	return n


func mkfile(path: String, data: String, mode := 420, mt := -1) -> Dictionary:
	var p = abs_path(path)
	var d = mkdir_p(p.get_base_dir(), 493, mt)
	var f = {"k": "f", "d": data, "mode": mode, "mt": _mt(mt)}
	d.c[p.get_file()] = f
	return f


func mklink(path: String, to: String, mt := -1) -> void:
	var p = abs_path(path)
	var d = mkdir_p(p.get_base_dir(), 493, mt)
	d.c[p.get_file()] = {"k": "l", "to": to, "mode": 511, "mt": _mt(mt)}


func _mt(mt: int) -> int:
	if mt == 0:   # "when the system was installed": some months back, stable per box
		return now() - 86400 * (90 + (seed_no % 200)) - (seed_no % 86400)
	return now() if mt < 0 else mt


## The size a node reports: a file's length in bytes, a link's target
## length, a directory a block.
static func size_of(n: Dictionary) -> int:
	match str(n.k):
		"f":
			return str(n.d).to_utf8_buffer().size()
		"l":
			return str(n.to).length()
	return 4096


## Removes a node. "" or why not.
func unlink(path: String) -> String:
	var p = abs_path(path)
	if p == "/":
		return "refusing to remove /"
	var pr = parent_of(p)
	if pr[0] == null:
		return str(pr[1])
	if not pr[0].c.has(pr[1]):
		return "no such file or directory"
	pr[0].c.erase(pr[1])
	pr[0].mt = now()
	return ""


## A deep copy of a node (for cp -r).
static func clone(n: Dictionary) -> Dictionary:
	var c = n.duplicate()
	if n.k == "d":
		c.c = {}
		for k in n.c:
			c.c[k] = clone(n.c[k])
	return c


## The names in a directory node, sorted (dotfiles too).
static func names(d: Dictionary) -> Array:
	var a: Array = d.c.keys()
	a.sort()
	return a
