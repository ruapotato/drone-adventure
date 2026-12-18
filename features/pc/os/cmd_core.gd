# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cmd_core.gd -- the WhoopOS commands everything else leans on: echo, cat,
# printf, test / [, help.
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure: cat's refusal to print a binary ("cat: /bin/ls: binary file, N
# bytes") is the one from os/guest/cat.c, because the image viewer shows it
# verbatim.

extends RefCounted


func register(m) -> void:
	m.add_cmd("echo", c_echo)
	m.add_cmd("cat", c_cat)
	m.add_cmd("printf", c_printf, "/usr/bin/")
	m.add_cmd("test", c_test, "/usr/bin/")
	m.add_cmd("[", c_bracket, "/usr/bin/")
	m.add_cmd("help", c_help, "/usr/bin/")


func c_echo(p) -> int:
	var a = p.args
	var nl := true
	var esc := false
	while a.size() > 0 and a[0] in ["-n", "-e", "-ne", "-en"]:
		if a[0].find("n") >= 0:
			nl = false
		if a[0].find("e") >= 0:
			esc = true
		a = a.slice(1)
	var s = " ".join(a)
	if esc:
		s = s.replace("\\n", "\n").replace("\\t", "\t").replace("\\\\", "\\")
	p.put(s + ("\n" if nl else ""))
	return 0


func c_cat(p) -> int:
	var st := 0
	var fl = p.flags()
	var number = fl[0].find("n") >= 0
	var n := 0
	for r in p.inputs(fl[1]):
		if r[1] == null:
			st = 1
			continue
		var t: String = r[1]
		if t.begins_with(p.m.ELF):
			p.say("cat: %s: binary file, %d bytes" % [r[0], t.to_utf8_buffer().size()])
			st = 1
			continue
		if number:
			for l in p.lines_of(t):
				n += 1
				p.say("%6d\t%s" % [n, l])
		else:
			p.put(t)
	return st


## printf FORMAT [ARG...]: %s %d %i %x %o %c %f %%, \n \t \\; the format is
## reused while arguments are left, as the real one does.
func c_printf(p) -> int:
	if p.args.is_empty():
		return p.fail("usage: printf FORMAT [ARGUMENT...]")
	var fmt: String = p.args[0]
	var args: Array = Array(p.args.slice(1))
	var out := ""
	var rounds := 0
	while rounds < 200:
		rounds += 1
		var used := 0
		var i := 0
		while i < fmt.length():
			var c = fmt[i]
			if c == "\\" and i + 1 < fmt.length():
				var e = fmt[i + 1]
				out += {"n": "\n", "t": "\t", "\\": "\\", "a": "", "r": ""}.get(e, "\\" + e)
				i += 2
				continue
			if c == "%" and i + 1 < fmt.length():
				var j = i + 1
				var spec := "%"
				while j < fmt.length() and "-0123456789.".find(fmt[j]) >= 0:
					spec += fmt[j]
					j += 1
				if j >= fmt.length():
					out += spec
					break
				var conv = fmt[j]
				i = j + 1
				if conv == "%":
					out += "%"
					continue
				var arg = str(args[used]) if used < args.size() else ""
				used += 1
				match conv:
					"d", "i":
						out += (spec + "d") % int(arg)
					"x", "X", "o":
						out += (spec + conv) % int(arg)
					"f", "e", "g":
						out += (spec + "f") % float(arg)
					"c":
						out += arg.substr(0, 1)
					_:
						out += (spec + "s") % arg
				continue
			out += c
			i += 1
		args = args.slice(used)
		if used == 0 or args.is_empty():
			break
	p.put(out)
	return 0


func c_bracket(p) -> int:
	if p.args.is_empty() or p.args[p.args.size() - 1] != "]":
		return p.fail("missing ']'", 2)
	return _test(p, Array(p.args.slice(0, p.args.size() - 1)))


func c_test(p) -> int:
	return _test(p, Array(p.args))


func _test(p, a: Array) -> int:
	if a.is_empty():
		return 1
	# -o binds loosest, then -a, then !.
	var at = a.rfind("-o")
	if at > 0 and at < a.size() - 1:
		return 0 if (_test(p, a.slice(0, at)) == 0 or _test(p, a.slice(at + 1)) == 0) else 1
	at = a.rfind("-a")
	if at > 0 and at < a.size() - 1:
		return 0 if (_test(p, a.slice(0, at)) == 0 and _test(p, a.slice(at + 1)) == 0) else 1
	if a[0] == "!" and a.size() > 1:
		return 1 - mini(1, _test(p, a.slice(1)))
	if a.size() == 3 and a[0] == "(" and a[2] == ")":
		return _test(p, [a[1]])
	if a.size() == 1:
		return 0 if str(a[0]) != "" else 1
	if a.size() == 2:
		var op: String = a[0]
		var f: String = a[1]
		match op:
			"-z":
				return 0 if f == "" else 1
			"-n":
				return 0 if f != "" else 1
		var path = p.path(f)
		var n = p.m.lookup(path)
		var l = p.m.lookup(path, false)
		match op:
			"-e":
				return 0 if n != null else 1
			"-f":
				return 0 if n != null and n.k == "f" else 1
			"-d":
				return 0 if n != null and n.k == "d" else 1
			"-s":
				return 0 if n != null and p.m.size_of(n) > 0 and n.k == "f" else 1
			"-L", "-h":
				return 0 if l != null and l.k == "l" else 1
			"-r", "-w":
				return 0 if n != null else 1
			"-x":
				return 0 if n != null and (int(n.mode) & 73) != 0 else 1
		p.fail("%s: unknown operator" % op, 2)
		return 2
	if a.size() == 3:
		var x: String = a[0]
		var op2: String = a[1]
		var y: String = a[2]
		match op2:
			"=", "==":
				return 0 if x == y else 1
			"!=":
				return 0 if x != y else 1
			"-eq", "-ne", "-lt", "-le", "-gt", "-ge":
				if not x.strip_edges().is_valid_int() or not y.strip_edges().is_valid_int():
					p.fail("integer expression expected", 2)
					return 2
				var i = int(x)
				var j = int(y)
				var r: bool = {"-eq": i == j, "-ne": i != j, "-lt": i < j, "-le": i <= j,
					"-gt": i > j, "-ge": i >= j}[op2]
				return 0 if r else 1
	p.fail("too many arguments", 2)
	return 2


func c_help(p) -> int:
	var names: Array = []
	for k in p.m.cmds:
		var nm := str(k)
		# m.state["secret:NAME"] keeps a command out of the list (eggs.gd).
		if nm.begins_with("_") or p.m.state.has("secret:" + nm):
			continue
		var w = p.m.bin_dir(nm)
		if p.m.lookup((w if w != "" else "/usr/bin/") + nm) != null:
			names.append(nm)
	names.sort()
	p.say("WhoopOS 95 -- the commands on this machine (`man <name>` for any of them):")
	p.say("")
	var wid := 0
	for nm in names:
		wid = maxi(wid, str(nm).length() + 2)
	var cols := maxi(1, 76 / wid)
	var rows := ceili(names.size() / float(cols))
	for r in rows:
		var line := ""
		for c in cols:
			var i = c * rows + r
			if i < names.size():
				line += str(names[i]).rpad(wid)
		p.say("  " + line.strip_edges(false, true))
	p.say("")
	p.say("shell builtins: cd pwd export unset set alias history read source exit clear type")
	p.say("start here:     man intro    games    fortune | cowsay    open files")
	return 0
