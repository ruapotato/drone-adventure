# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# proc.gd -- one running command on the WhoopOS machine (machine.gd): its
# arguments, its standard input and what it printed. A command is a
# Callable(p: Proc) -> int (its exit status); it reads p.args / p.input and
# writes with p.say() / p.put() / p.fail().

extends RefCounted

var m = null                    # machine.gd
var name := ""                  # argv[0], as typed
var args: PackedStringArray = []  # argv[1..]
var input := ""                 # standard input (a pipe or < file), else ""
var piped := false              # whether standard input is connected to anything
var out := ""
var err := ""


## A line to standard output.
func say(s := "") -> void:
	out += s + "\n"


## Text to standard output, as is.
func put(s: String) -> void:
	out += s


## A whole line to standard error, as is ("ls: x: not found").
func warn(s: String) -> void:
	err += s + "\n"


## An error message ("name: msg") to standard error; returns `code`.
func fail(msg: String, code := 1) -> int:
	err += name.get_file() + ": " + msg + "\n"
	return code


## Splits leading -flags off args: returns [flags (String of letters), operands].
## "--" ends the flags; a lone "-" is an operand. Long options (--x) go into
## `longs`.
func flags(longs: Array = []) -> Array:
	var f := ""
	var ops: PackedStringArray = []
	var done := false
	for a in args:
		if done or not a.begins_with("-") or a == "-":
			ops.append(a)
		elif a == "--":
			done = true
		elif a.begins_with("--"):
			longs.append(a.substr(2))
		else:
			f += a.substr(1)
	return [f, ops]


## The text of each operand file, or standard input when there are none (or
## the operand is "-"). Returns [[label, text or null when unreadable], ...];
## unreadable ones are already reported on stderr.
func inputs(ops: PackedStringArray) -> Array:
	var res: Array = []
	if ops.is_empty():
		res.append(["-", input])
		return res
	for o in ops:
		if o == "-":
			res.append(["-", input])
			continue
		var n = m.lookup(m.abs_path(o))
		if n == null:
			fail(o + ": No such file or directory")
			res.append([o, null])
		elif n.k == "d":
			fail(o + ": Is a directory")
			res.append([o, null])
		else:
			res.append([o, str(n.d)])
	return res


func path(p: String) -> String:
	return m.abs_path(p)


## Lines of a text, without the empty one after a final newline.
static func lines_of(t: String) -> PackedStringArray:
	var a = t.split("\n")
	if a.size() > 0 and a[a.size() - 1] == "":
		a.remove_at(a.size() - 1)
	return a
