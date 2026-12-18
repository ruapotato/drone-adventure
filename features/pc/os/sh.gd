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
# sh.gd -- /bin/sh of the WhoopOS machine (machine.gd), in GDScript.
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure: the shell there was os/guest/sh.c, a C program on an emulated
# RV64 box; this is the same shell language re-implemented here:
#
#   a | b              pipes (stage by stage: every stage runs to the end)
#   a; b   a && b   a || b   ! a
#   > f  >> f  < f  2> f  2>> f  2>&1  >&2  &> f
#   $VAR ${VAR} $? $$ $# $RANDOM  VAR=x  VAR=x cmd  export unset
#   'single' "double $X" \escape  ~  $(cmd) `cmd`  $((1 + 2))
#   * ? [abc] globbing
#   if/then/elif/else/fi  for x in ...; do ...; done  while/until ...; do; done
#   { a; b; }  ( a; b )  name() { ... }  # comments
#   builtins: cd pwd export unset set exit history source . type alias read
#             true false : clear shift return
#
# Every command runs to completion with string I/O: nothing here is a real
# process. A budget of steps and output per line stops `while true` from
# hanging the game.

extends RefCounted

const Proc = preload("res://features/pc/os/proc.gd")

const MAX_STEPS := 20000
const MAX_OUT := 400000
const MAX_DEPTH := 24
const KEYWORDS := ["if", "then", "elif", "else", "fi", "for", "in", "do", "done", "while", "until", "{", "}", "!"]
const BUILTINS := ["cd", "pwd", "export", "unset", "set", "exit", "history", "source", ".", "type", "alias", "unalias",
	"read", "true", "false", ":", "clear", "reset", "shift", "return", "eval", "exec", "let", "break", "continue"]

## machine.gd, held weakly (the machine owns this shell).
var m = null:
	get:
		return _mw.get_ref() if _mw != null else null
var _mw: WeakRef = null
var steps := 0
var depth := 0
var funcs := {}                  # name -> body node
var aliases := {"ll": "ls -l", "la": "ls -a", "l": "ls"}
var params: PackedStringArray = []  # $1.. inside a script or function
var exiting := false
var brk := ""                    # "break" / "continue" on its way out of a loop body


class Io:
	var input := ""
	var piped := false
	var out := ""
	var err := ""
	var merged := false          # stderr goes into out (the terminal)

	func w(s: String) -> void:
		out += s

	func e(s: String) -> void:
		if merged:
			out += s
		else:
			err += s


func _init(machine) -> void:
	_mw = weakref(machine)


## Runs one command line (as typed in a terminal) and returns what it printed.
func run_line(line: String) -> String:
	steps = 0
	depth = 0
	exiting = false
	brk = ""
	var t = line.strip_edges()
	if t != "" and not t.begins_with(" "):
		if m.history.is_empty() or m.history[m.history.size() - 1] != t:
			m.history.append(t)
			if m.history.size() > 500:
				m.history.remove_at(0)
	var io = Io.new()
	io.merged = true
	run_text(line, io)
	return io.out


## Parses and runs `text` (a line or a whole script) into `io`. Returns status.
func run_text(text: String, io) -> int:
	var toks = lex(text)
	if toks is String:
		io.e("sh: " + toks + "\n")
		m.status = 2
		return 2
	var p = {"t": toks, "i": 0, "err": ""}
	var node = _parse_list(p, [])
	if p.err == "" and p.i < p.t.size():
		p.err = "syntax error near '%s'" % _tokstr(p.t[p.i])
	if p.err != "":
		io.e("sh: " + p.err + "\n")
		m.status = 2
		return 2
	var st = exec(node, io)
	m.status = st
	return st


# --- Lexing -------------------------------------------------------------------------
# Tokens: {"w": raw word, quotes and all} | {"op": "|" "||" "&&" ";" "&" "(" ")" "\n"}
# | {"r": ">" ">>" "<" ">&" "<<<", "fd": n}

func lex(s: String) -> Variant:
	var toks: Array = []
	var cur := ""
	var inw := false
	var i := 0
	var n := s.length()
	while i < n:
		var c := s[i]
		if c == "\\":
			if i + 1 < n and s[i + 1] == "\n":
				i += 2
				continue
			cur += c + (s[i + 1] if i + 1 < n else "")
			i += 2
			inw = true
			continue
		if c == "'":
			var j = s.find("'", i + 1)
			if j < 0:
				return "unterminated quote '"
			cur += s.substr(i, j - i + 1)
			i = j + 1
			inw = true
			continue
		if c == "\"":
			var j = i + 1
			while j < n and s[j] != "\"":
				if s[j] == "\\":
					j += 1
				elif s[j] == "$" and j + 1 < n and s[j + 1] == "(":
					j = _match_paren(s, j + 1)
					if j < 0:
						return "unterminated $("
				j += 1
			if j >= n:
				return "unterminated quote \""
			cur += s.substr(i, j - i + 1)
			i = j + 1
			inw = true
			continue
		if c == "$" and i + 1 < n and s[i + 1] == "(":
			var j = _match_paren(s, i + 1)
			if j < 0:
				return "unterminated $("
			cur += s.substr(i, j - i + 1)
			i = j + 1
			inw = true
			continue
		if c == "$" and i + 1 < n and s[i + 1] == "{":
			var j = s.find("}", i)
			if j < 0:
				return "unterminated ${"
			cur += s.substr(i, j - i + 1)
			i = j + 1
			inw = true
			continue
		if c == "`":
			var j = s.find("`", i + 1)
			if j < 0:
				return "unterminated `"
			cur += s.substr(i, j - i + 1)
			i = j + 1
			inw = true
			continue
		if c == "#" and not inw:
			while i < n and s[i] != "\n":
				i += 1
			continue
		if c == " " or c == "\t" or c == "\r":
			if inw:
				toks.append({"w": cur})
				cur = ""
				inw = false
			i += 1
			continue
		if c in ["<", ">"]:
			var fd = 1 if c == ">" else 0
			if inw and (cur == "1" or cur == "2" or cur == "0"):
				fd = int(cur)
				cur = ""
				inw = false
			if inw:
				toks.append({"w": cur})
				cur = ""
				inw = false
			if c == ">" and i + 1 < n and s[i + 1] == ">":
				toks.append({"r": ">>", "fd": fd})
				i += 2
			elif c == ">" and i + 1 < n and s[i + 1] == "&":
				toks.append({"r": ">&", "fd": fd})
				i += 2
			elif c == "<" and s.substr(i, 3) == "<<<":
				toks.append({"r": "<<<", "fd": 0})
				i += 3
			else:
				toks.append({"r": c, "fd": fd})
				i += 1
			continue
		if c in ["|", "&", ";", "(", ")", "\n"]:
			if inw:
				toks.append({"w": cur})
				cur = ""
				inw = false
			var two = s.substr(i, 2)
			if two in ["||", "&&"]:
				toks.append({"op": two})
				i += 2
			elif two == "&>":
				toks.append({"r": "&>", "fd": 1})
				i += 2
			elif two == ";;":
				return "';;' is only for case, which this shell does not have"
			else:
				toks.append({"op": c})
				i += 1
			continue
		cur += c
		inw = true
		i += 1
	if inw:
		toks.append({"w": cur})
	return toks


## Index of the ")" matching the "(" at `at`, quotes respected; -1 if none.
static func _match_paren(s: String, at: int) -> int:
	var d := 0
	var i := at
	var q := ""
	while i < s.length():
		var c = s[i]
		if q != "":
			if c == q:
				q = ""
			elif c == "\\" and q == "\"":
				i += 1
		elif c == "'" or c == "\"":
			q = c
		elif c == "\\":
			i += 1
		elif c == "(":
			d += 1
		elif c == ")":
			d -= 1
			if d == 0:
				return i
		i += 1
	return -1


static func _tokstr(t: Dictionary) -> String:
	if t.has("w"):
		return t.w
	if t.has("op"):
		return "newline" if t.op == "\n" else t.op
	return t.r


# --- Parsing ------------------------------------------------------------------------

func _peek(p: Dictionary) -> Variant:
	return p.t[p.i] if p.i < p.t.size() else null


func _is_word(t, w := "") -> bool:
	return t != null and t.has("w") and (w == "" or t.w == w)


func _is_op(t, o: String) -> bool:
	return t != null and t.has("op") and t.op == o


func _skip_nl(p: Dictionary) -> void:
	while _is_op(_peek(p), "\n") or _is_op(_peek(p), ";"):
		p.i += 1


## list := and_or ((; | & | \n) and_or)*, up to one of `stops` (keywords).
func _parse_list(p: Dictionary, stops: Array) -> Dictionary:
	var items: Array = []
	while p.err == "":
		while _is_op(_peek(p), "\n") or _is_op(_peek(p), ";"):
			p.i += 1
		var t = _peek(p)
		if t == null:
			break
		if _is_word(t) and t.w in stops:
			break
		if _is_op(t, ")"):
			break
		var a = _parse_andor(p, stops)
		if p.err != "":
			break
		items.append(a)
		t = _peek(p)
		if t == null:
			break
		if _is_op(t, ";") or _is_op(t, "\n") or _is_op(t, "&"):
			p.i += 1
			continue
		if _is_word(t) and t.w in stops:
			break
		if _is_op(t, ")"):
			break
		p.err = "syntax error near '%s'" % _tokstr(t)
	return {"k": "list", "items": items}


func _parse_andor(p: Dictionary, stops: Array) -> Dictionary:
	var first = _parse_pipe(p, stops)
	var rest: Array = []
	while p.err == "":
		var t = _peek(p)
		if _is_op(t, "&&") or _is_op(t, "||"):
			p.i += 1
			while _is_op(_peek(p), "\n"):
				p.i += 1
			rest.append([t.op, _parse_pipe(p, stops)])
		else:
			break
	return {"k": "andor", "first": first, "rest": rest}


func _parse_pipe(p: Dictionary, stops: Array) -> Dictionary:
	var neg := false
	if _is_word(_peek(p), "!"):
		neg = true
		p.i += 1
	var cmds: Array = [_parse_cmd(p, stops)]
	while p.err == "" and _is_op(_peek(p), "|"):
		p.i += 1
		while _is_op(_peek(p), "\n"):
			p.i += 1
		cmds.append(_parse_cmd(p, stops))
	return {"k": "pipe", "neg": neg, "cmds": cmds}


func _expect(p: Dictionary, w: String) -> void:
	_skip_nl(p)
	if p.err != "":
		return
	if _is_word(_peek(p), w):
		p.i += 1
	elif _peek(p) == null:
		p.err = "syntax error: '%s' expected before the end of the line" % w
	else:
		p.err = "syntax error near '%s' ('%s' expected)" % [_tokstr(_peek(p)), w]


func _parse_cmd(p: Dictionary, stops: Array) -> Dictionary:
	var t = _peek(p)
	if t == null:
		p.err = "syntax error: a command is missing at the end"
		return {"k": "list", "items": []}
	var node := {}
	if _is_word(t, "if"):
		p.i += 1
		var clauses: Array = []
		var cond = _parse_list(p, ["then"])
		_expect(p, "then")
		var body = _parse_list(p, ["elif", "else", "fi"])
		clauses.append([cond, body])
		var els = null
		while p.err == "":
			if _is_word(_peek(p), "elif"):
				p.i += 1
				var c2 = _parse_list(p, ["then"])
				_expect(p, "then")
				clauses.append([c2, _parse_list(p, ["elif", "else", "fi"])])
			elif _is_word(_peek(p), "else"):
				p.i += 1
				els = _parse_list(p, ["fi"])
			else:
				break
		_expect(p, "fi")
		node = {"k": "if", "clauses": clauses, "else": els}
	elif _is_word(t, "for"):
		p.i += 1
		var v = _peek(p)
		if not _is_word(v) or not v.w.is_valid_identifier():
			p.err = "syntax error: 'for' needs a variable name"
			return {}
		p.i += 1
		var words = null
		if _is_word(_peek(p), "in"):
			p.i += 1
			words = []
			while _is_word(_peek(p)) and _peek(p).w != "do":
				words.append(_peek(p).w)
				p.i += 1
		_expect(p, "do")
		var body = _parse_list(p, ["done"])
		_expect(p, "done")
		node = {"k": "for", "var": v.w, "words": words, "body": body}
	elif _is_word(t, "while") or _is_word(t, "until"):
		p.i += 1
		var cond = _parse_list(p, ["do"])
		_expect(p, "do")
		var body = _parse_list(p, ["done"])
		_expect(p, "done")
		node = {"k": "while", "until": t.w == "until", "cond": cond, "body": body}
	elif _is_word(t, "{"):
		p.i += 1
		var body = _parse_list(p, ["}"])
		_expect(p, "}")
		node = {"k": "group", "body": body, "sub": false}
	elif _is_op(t, "("):
		p.i += 1
		var body = _parse_list(p, [])
		if _is_op(_peek(p), ")"):
			p.i += 1
		else:
			p.err = "syntax error: ')' expected"
		node = {"k": "group", "body": body, "sub": true}
	elif _is_word(t) and t.w in ["then", "elif", "else", "fi", "do", "done", "}", "in"]:
		p.err = "syntax error near unexpected '%s'" % t.w
		return {}
	else:
		# name() { body }
		var nx = p.t[p.i + 1] if p.i + 1 < p.t.size() else null
		var nx2 = p.t[p.i + 2] if p.i + 2 < p.t.size() else null
		if _is_word(t) and t.w.is_valid_identifier() and _is_op(nx, "(") and _is_op(nx2, ")"):
			p.i += 3
			_skip_nl(p)
			var body = _parse_cmd(p, stops)
			return {"k": "func", "name": t.w, "body": body}
		return _parse_simple(p, stops)
	node["redirs"] = _parse_redirs(p)
	return node


func _parse_redirs(p: Dictionary) -> Array:
	var rs: Array = []
	while p.err == "" and _peek(p) != null and _peek(p).has("r"):
		var r = _peek(p)
		p.i += 1
		var to = _peek(p)
		if not _is_word(to):
			p.err = "syntax error: a file name is missing after '%s'" % r.r
			return rs
		p.i += 1
		rs.append({"op": r.r, "fd": r.fd, "to": to.w})
	return rs


func _parse_simple(p: Dictionary, stops: Array) -> Dictionary:
	var assigns: Array = []
	var words: Array = []
	var redirs: Array = []
	while p.err == "":
		var t = _peek(p)
		if t == null:
			break
		if t.has("r"):
			redirs.append_array(_parse_redirs(p))
			continue
		if not t.has("w"):
			break
		if words.is_empty() and t.w in stops:
			break
		if words.is_empty() and t.w in ["then", "do", "done", "fi", "else", "elif", "}"]:
			break
		if words.is_empty() and _is_assign(t.w):
			assigns.append(t.w)
		else:
			words.append(t.w)
		p.i += 1
	if words.is_empty() and assigns.is_empty() and redirs.is_empty():
		var t = _peek(p)
		p.err = "syntax error near '%s'" % (_tokstr(t) if t != null else "end of line")
	return {"k": "simple", "assigns": assigns, "words": words, "redirs": redirs}


static func _is_assign(w: String) -> bool:
	var e = w.find("=")
	return e > 0 and w.substr(0, e).is_valid_identifier()


# --- Running ------------------------------------------------------------------------

func _budget(io) -> bool:
	steps += 1
	if steps > MAX_STEPS:
		if steps == MAX_STEPS + 1:
			io.e("sh: stopped: that ran for too long\n")
		return false
	if io.out.length() > MAX_OUT:
		if steps < MAX_STEPS + 1:
			steps = MAX_STEPS + 1
			io.e("\nsh: stopped: too much output\n")
		return false
	return true


func exec(node: Dictionary, io) -> int:
	if node.is_empty():
		return 0
	if exiting:
		return m.status
	match str(node.k):
		"list":
			var st := 0
			for a in node.items:
				if exiting or brk != "":
					break
				st = exec(a, io)
				m.status = st
			return st
		"andor":
			var st = exec(node.first, io)
			for r in node.rest:
				if exiting or brk != "":
					break
				m.status = st
				if (r[0] == "&&" and st == 0) or (r[0] == "||" and st != 0):
					st = exec(r[1], io)
			return st
		"pipe":
			var st := 0
			if node.cmds.size() == 1:
				st = exec(node.cmds[0], io)
			else:
				var data = io.input
				var piped = io.piped
				for i in node.cmds.size():
					var sub = Io.new()
					sub.input = data
					sub.piped = piped or i > 0
					st = exec(node.cmds[i], sub)
					if i == node.cmds.size() - 1:
						io.w(sub.out)
					else:
						data = sub.out
					io.e(sub.err)
			if node.neg:
				st = 0 if st != 0 else 1
			return st
		"func":
			funcs[node.name] = node.body
			return 0
	return _with_redirs(node, io)


## A command with its redirections: they are opened (files truncated) first,
## the command runs into a fresh Io, and its output is routed afterwards.
func _with_redirs(node: Dictionary, io) -> int:
	if not _budget(io):
		return 1
	var rs: Array = node.get("redirs", [])
	if rs.is_empty() and node.k != "simple":
		return _exec_compound(node, io)
	var sub = Io.new()
	sub.input = io.input
	sub.piped = io.piped
	# Where fd 1 and fd 2 go: "o" (our out), "e" (our err) or ["file", path, append].
	var dst := {1: "o", 2: "e"}
	for r in rs:
		var target = _expand_one(str(r.to), io)
		match str(r.op):
			"<":
				var n = m.lookup(m.abs_path(target))
				if n == null or n.k != "f":
					io.e("sh: %s: %s\n" % [target, "Is a directory" if n != null else "No such file or directory"])
					return 1
				sub.input = str(n.d)
				sub.piped = true
			"<<<":
				sub.input = target + "\n"
				sub.piped = true
			">", ">>", "&>":
				var why = m.write(m.abs_path(target), "", true) if r.op == ">>" else m.write(m.abs_path(target), "")
				if why != "":
					io.e("sh: %s: %s\n" % [target, why])
					return 1
				var d = ["file", m.abs_path(target), true]
				if r.op == "&>":
					dst[1] = d
					dst[2] = d
				else:
					dst[int(r.fd)] = d
			">&":
				if target == "1" or target == "2":
					dst[int(r.fd)] = dst[int(target)]
				else:
					io.e("sh: %s: bad file descriptor\n" % target)
					return 1
	var st: int
	if node.k == "simple":
		st = _exec_simple(node, sub)
	else:
		st = _exec_compound(node, sub)
	for fd in [1, 2]:
		var text: String = sub.out if fd == 1 else sub.err
		if text == "":
			continue
		var d = dst[fd]
		if d is Array:
			m.write(d[1], text, true)
		elif d == "o":
			io.w(text)
		else:
			io.e(text)
	return st


func _exec_compound(node: Dictionary, io) -> int:
	match str(node.k):
		"simple":
			return _exec_simple(node, io)
		"group":
			if node.sub:
				var saved_cwd = m.cwd
				var saved_env = m.env.duplicate()
				var st = exec(node.body, io)
				m.cwd = saved_cwd
				m.env = saved_env
				exiting = false
				return st
			return exec(node.body, io)
		"if":
			for c in node.clauses:
				if exec(c[0], io) == 0:
					return exec(c[1], io)
				if exiting:
					return m.status
			if node["else"] != null:
				return exec(node["else"], io)
			return 0
		"for":
			var vals: Array = []
			if node.words == null:
				vals = Array(params)
			else:
				for w in node.words:
					vals.append_array(expand(w, io))
			var st := 0
			for v in vals:
				if exiting or not _budget(io):
					break
				m.env[node.var] = v
				st = exec(node.body, io)
				if brk != "":
					var b = brk
					brk = ""
					if b == "break":
						break
			return st
		"while":
			var st := 0
			while not exiting and _budget(io):
				var c = exec(node.cond, io)
				if (c == 0) == node["until"]:
					break
				st = exec(node.body, io)
				if brk != "":
					var b = brk
					brk = ""
					if b == "break":
						break
			return st
	return 0


func _exec_simple(node: Dictionary, io) -> int:
	var argv: Array = []
	for w in node.words:
		argv.append_array(expand(w, io))
	if argv.size() > 0 and aliases.has(argv[0]) and depth < MAX_DEPTH:
		var a = aliases[argv[0]]
		argv.remove_at(0)
		var pre: Array = []
		for x in a.split(" ", false):
			pre.append(x)
		pre.append_array(argv)
		argv = pre
	var assigns := {}
	for a in node.assigns:
		var e = a.find("=")
		assigns[a.substr(0, e)] = _expand_one(a.substr(e + 1), io, false)
	if argv.is_empty():
		for k in assigns:
			m.env[k] = assigns[k]
		return 0
	var saved := {}
	for k in assigns:
		saved[k] = m.env.get(k)
		m.env[k] = assigns[k]
	var st = run_argv(PackedStringArray(argv), io)
	for k in saved:
		if saved[k] == null:
			m.env.erase(k)
		else:
			m.env[k] = saved[k]
	return st


## Runs one command, already expanded.
func run_argv(argv: PackedStringArray, io) -> int:
	var name = argv[0]
	var args = argv.slice(1)
	if funcs.has(name) and depth < MAX_DEPTH:
		var saved = params
		params = args
		depth += 1
		var st = exec(funcs[name], io)
		depth -= 1
		params = saved
		if str(m.state.get("sh_return", "")) != "":
			m.state.erase("sh_return")
			exiting = false
		return st
	if name in BUILTINS:
		return _builtin(name, args, io)
	var found = resolve(name)
	if found.is_empty():
		io.e("sh: %s: command not found\n" % name)
		return 127
	if found[0] == "script":
		return run_script(found[1], args, io)
	var p = Proc.new()
	p.m = m
	p.name = name
	p.args = args
	p.input = io.input
	p.piped = io.piped
	var st = 0
	var fn: Callable = m.cmds[found[1]]
	st = fn.call(p)
	io.w(p.out)
	io.e(p.err)
	return int(st) if st != null else 0


## What `name` runs: ["cmd", key] (a binary on the disk), ["script", path],
## or [] (not found).
func resolve(name: String) -> Array:
	var paths: Array = []
	if name.find("/") >= 0:
		paths.append(m.abs_path(name))
	else:
		for d in str(m.env.get("PATH", "/bin:/usr/bin")).split(":", false):
			paths.append(m.abs_path(name, d))
	for pth in paths:
		var n = m.lookup(pth)
		if n == null or n.k != "f":
			continue
		var d: String = n.d
		if d.begins_with(m.ELF):
			var key = d.substr(m.ELF.length(), d.find("\n") - m.ELF.length()).strip_edges()
			if m.cmds.has(key):
				return ["cmd", key]
			return ["cmd", "__corrupt"] if m.cmds.has("__corrupt") else []
		if d.begins_with("#!") or pth.ends_with(".sh"):
			return ["script", pth]
	return []


func run_script(path: String, args: PackedStringArray, io) -> int:
	if depth >= MAX_DEPTH:
		io.e("sh: %s: too deeply nested\n" % path)
		return 1
	var n = m.lookup(path)
	if n == null or n.k != "f":
		io.e("sh: %s: No such file or directory\n" % path)
		return 127
	var saved = params
	params = args
	depth += 1
	var saved0 = m.env.get("0")
	m.env["0"] = path
	var st = run_text(str(n.d), io)
	depth -= 1
	params = saved
	if saved0 == null:
		m.env.erase("0")
	else:
		m.env["0"] = saved0
	exiting = false
	return st


func _builtin(name: String, args: PackedStringArray, io) -> int:
	match name:
		"true", ":":
			return 0
		"false":
			return 1
		"cd":
			var to = m.home if args.is_empty() else args[0]
			if to == "-":
				to = str(m.env.get("OLDPWD", m.cwd))
			var p = m.abs_path(to)
			var n = m.lookup(p)
			if n == null:
				io.e("cd: %s: No such file or directory\n" % to)
				return 1
			if n.k != "d":
				io.e("cd: %s: Not a directory\n" % to)
				return 1
			m.env["OLDPWD"] = m.cwd
			m.cwd = p
			m.env["PWD"] = p
			return 0
		"pwd":
			io.w(m.cwd + "\n")
			return 0
		"export", "set", "let":
			if args.is_empty():
				var ks: Array = m.env.keys()
				ks.sort()
				for k in ks:
					if str(k).is_valid_identifier():
						io.w(("export " if name == "export" else "") + "%s=%s\n" % [k, m.env[k]])
				return 0
			for a in args:
				if name == "set":
					continue
				var e = a.find("=")
				if e > 0:
					var v = a.substr(e + 1)
					m.env[a.substr(0, e)] = str(arith(v)) if name == "let" else v
			return 0
		"unset":
			for a in args:
				m.env.erase(a)
				funcs.erase(a)
			return 0
		"exit", "return":
			exiting = true
			if name == "return":
				m.state["sh_return"] = "1"
			var st = int(args[0]) if args.size() > 0 and args[0].is_valid_int() else m.status
			m.status = st
			return st
		"history":
			var h = m.history
			var from = maxi(0, h.size() - (int(args[0]) if args.size() > 0 and args[0].is_valid_int() else 1000))
			for i in range(from, h.size()):
				io.w("%5d  %s\n" % [i + 1, h[i]])
			return 0
		"source", ".":
			if args.is_empty():
				io.e("%s: a file name is needed\n" % name)
				return 2
			return run_script(m.abs_path(args[0]), args.slice(1), io)
		"eval":
			return run_text(" ".join(args), io)
		"exec":
			if args.is_empty():
				return 0
			return run_argv(args, io)
		"type":
			var st := 0
			for a in args:
				if aliases.has(a):
					io.w("%s is aliased to '%s'\n" % [a, aliases[a]])
				elif funcs.has(a):
					io.w("%s is a function\n" % a)
				elif a in BUILTINS:
					io.w("%s is a shell builtin\n" % a)
				elif a in KEYWORDS:
					io.w("%s is a shell keyword\n" % a)
				else:
					var w = which(a)
					if w != "":
						io.w("%s is %s\n" % [a, w])
					else:
						io.e("type: %s: not found\n" % a)
						st = 1
			return st
		"alias":
			if args.is_empty():
				var ks: Array = aliases.keys()
				ks.sort()
				for k in ks:
					io.w("alias %s='%s'\n" % [k, aliases[k]])
				return 0
			for a in args:
				var e = a.find("=")
				if e > 0:
					aliases[a.substr(0, e)] = a.substr(e + 1)
				elif aliases.has(a):
					io.w("alias %s='%s'\n" % [a, aliases[a]])
			return 0
		"unalias":
			for a in args:
				aliases.erase(a)
			return 0
		"read":
			var names = Array(args).filter(func(x): return not x.begins_with("-"))
			if names.is_empty():
				names = ["REPLY"]
			var line = io.input.split("\n")[0] if io.input != "" else ""
			io.input = io.input.substr(line.length() + 1)
			var parts = line.split(" ", false)
			for i in names.size():
				if i == names.size() - 1:
					m.env[names[i]] = " ".join(parts.slice(i)) if i < parts.size() else ""
				else:
					m.env[names[i]] = parts[i] if i < parts.size() else ""
			return 0 if line != "" else 1
		"clear", "reset":
			io.w("\f")
			return 0
		"break", "continue":
			brk = name
			return 0
		"shift":
			var k = int(args[0]) if args.size() > 0 and args[0].is_valid_int() else 1
			params = params.slice(mini(k, params.size()))
			return 0
	return 0


## Where a command lives on the disk, or "".
func which(name: String) -> String:
	for d in str(m.env.get("PATH", "/bin")).split(":", false):
		var pth = m.abs_path(name, d)
		var n = m.lookup(pth)
		if n != null and n.k == "f":
			return pth
	return ""


# --- Expansion ----------------------------------------------------------------------

## One word, no splitting or globbing (assignments, redirection targets).
func _expand_one(raw: String, io, _glob := false) -> String:
	var r = expand(raw, io, false, false)
	return " ".join(PackedStringArray(r)) if not r.is_empty() else ""


## Expands one raw word into fields: quotes removed, $ and ~ substituted,
## unquoted expansions split on blanks, and globs matched against the disk.
func expand(raw: String, io, split := true, glob := true) -> Array:
	var fields: Array = []
	var buf := ""
	var pat := ""
	var has_glob := false
	var any := false          # this field exists even if empty ("")
	var q := ""
	var i := 0
	var n := raw.length()
	if raw.begins_with("~") and (n == 1 or raw[1] == "/"):
		buf = m.home
		pat = _gesc(m.home)
		i = 1
	while i < n:
		var c := raw[i]
		if q == "'":
			if c == "'":
				q = ""
			else:
				buf += c
				pat += _gesc(c)
			i += 1
			continue
		if c == "'" and q == "":
			q = "'"
			any = true
			i += 1
			continue
		if c == "\"":
			q = "" if q == "\"" else "\""
			any = true
			i += 1
			continue
		if c == "\\" and i + 1 < n:
			var nx = raw[i + 1]
			if q == "\"" and not nx in ["$", "`", "\"", "\\"]:
				buf += c
				pat += _gesc(c)
				i += 1
				continue
			buf += nx
			pat += _gesc(nx)
			i += 2
			continue
		if c == "$" or c == "`":
			var r = _dollar(raw, i, io)
			i = r[1]
			var val: String = r[0]
			if r[2] == false:
				buf += val
				pat += _gesc(val)
				continue
			if q == "\"" or not split:
				buf += val
				pat += _gesc(val)
				any = true
				continue
			# Unquoted: split on blanks.
			var parts = val.split(" ", false) if val.strip_edges() != "" else PackedStringArray()
			var ws = val.replace("\n", " ").replace("\t", " ")
			parts = ws.split(" ", false)
			if parts.is_empty():
				continue
			if ws.begins_with(" ") and (buf != "" or any):
				_end_field(fields, buf, pat, has_glob, glob)
				buf = ""
				pat = ""
				has_glob = false
				any = false
			for k in parts.size():
				if k > 0:
					_end_field(fields, buf, pat, has_glob, glob)
					buf = ""
					pat = ""
					has_glob = false
					any = false
				buf += parts[k]
				pat += _gesc(parts[k])
			if ws.ends_with(" "):
				_end_field(fields, buf, pat, has_glob, glob)
				buf = ""
				pat = ""
				has_glob = false
				any = false
			continue
		if q == "" and c in ["*", "?", "["]:
			has_glob = true
			buf += c
			pat += c
			i += 1
			continue
		buf += c
		pat += _gesc(c)
		i += 1
	if buf != "" or any:
		_end_field(fields, buf, pat, has_glob, glob)
	return fields


static func _gesc(s: String) -> String:
	var o := ""
	for c in s:
		if c in ["*", "?", "[", "]", "\\"]:
			o += "\\"
		o += c
	return o


func _end_field(fields: Array, buf: String, pat: String, has_glob: bool, glob: bool) -> void:
	if has_glob and glob:
		var hits = glob_paths(pat)
		if not hits.is_empty():
			fields.append_array(hits)
			return
	fields.append(buf)


## A $ (or `) expansion at raw[i]: [value, index after it, whether it was one].
func _dollar(raw: String, i: int, io) -> Array:
	var n = raw.length()
	if raw[i] == "`":
		var j = raw.find("`", i + 1)
		if j < 0:
			return ["`", i + 1, false]
		return [_subst(raw.substr(i + 1, j - i - 1), io), j + 1, true]
	if i + 1 >= n:
		return ["$", i + 1, false]
	var c = raw[i + 1]
	if raw.substr(i + 1, 2) == "((":
		var j = raw.find("))", i + 3)
		if j < 0:
			return ["$", i + 1, false]
		return [str(arith(raw.substr(i + 3, j - i - 3))), j + 2, true]
	if c == "(":
		var j = _match_paren(raw, i + 1)
		if j < 0:
			return ["$", i + 1, false]
		return [_subst(raw.substr(i + 2, j - i - 2), io), j + 1, true]
	if c == "{":
		var j = raw.find("}", i)
		if j < 0:
			return ["$", i + 1, false]
		var inner = raw.substr(i + 2, j - i - 2)
		if inner.begins_with("#"):
			return [str(_var(inner.substr(1)).length()), j + 1, true]
		var dash = inner.find(":-")
		if dash > 0:
			var v = _var(inner.substr(0, dash))
			return [v if v != "" else inner.substr(dash + 2), j + 1, true]
		return [_var(inner), j + 1, true]
	if c in ["?", "$", "#", "@", "*", "!"] or c.is_valid_int():
		return [_var(c), i + 2, true]
	var j = i + 1
	while j < n and (raw[j] == "_" or raw[j].is_valid_identifier() or raw[j].is_valid_int()):
		j += 1
	if j == i + 1:
		return ["$", i + 1, false]
	return [_var(raw.substr(i + 1, j - i - 1)), j, true]


func _var(nm: String) -> String:
	match nm:
		"?":
			return str(m.status)
		"$":
			return str(4000 + m.seed_no % 900)
		"#":
			return str(params.size())
		"@", "*":
			return " ".join(params)
		"!":
			return ""
		"RANDOM":
			return str(m.rng().randi_range(0, 32767))
		"SECONDS":
			return str(int(m.uptime_s()))
		"PWD":
			return m.cwd
	if nm.is_valid_int():
		var k = int(nm)
		if k == 0:
			return str(m.env.get("0", "sh"))
		return params[k - 1] if k - 1 < params.size() else ""
	return str(m.env.get(nm, ""))


## $(cmd): run it here (a subshell: cd and variables do not leak out) and
## take its output, trailing newlines removed.
func _subst(text: String, io) -> String:
	if depth >= MAX_DEPTH:
		return ""
	var sub = Io.new()
	var saved_cwd = m.cwd
	var saved_env = m.env.duplicate()
	var saved_status = m.status
	depth += 1
	run_text(text, sub)
	depth -= 1
	var st = m.status
	m.cwd = saved_cwd
	m.env = saved_env
	m.status = st if st != 0 else saved_status
	exiting = false
	io.e(sub.err)
	var s: String = sub.out
	while s.ends_with("\n"):
		s = s.substr(0, s.length() - 1)
	return s


# --- Globbing -----------------------------------------------------------------------

## Paths matching a pattern (with \-escapes for literal characters), sorted.
func glob_paths(pat: String) -> Array:
	var absolute = pat.begins_with("/")
	var comps: Array = []
	for c in pat.split("/", false):
		comps.append(c)
	var cur: Array = ["/" if absolute else ""]
	for ci in comps.size():
		var comp: String = comps[ci]
		var nxt: Array = []
		var literal = not _has_magic(comp)
		for base in cur:
			var dir_path = m.abs_path(base if base != "" else ".")
			var d = m.lookup(dir_path)
			if d == null or d.k != "d":
				continue
			if literal:
				var nm = _unesc(comp)
				if d.c.has(nm) or nm == "." or nm == "..":
					nxt.append(_join(base, nm))
				continue
			for nm in m.names(d):
				if nm.begins_with(".") and not comp.begins_with("."):
					continue
				if fnmatch(comp, nm):
					nxt.append(_join(base, nm))
		cur = nxt
		if cur.is_empty():
			return []
	cur.sort()
	return cur


static func _join(base: String, nm: String) -> String:
	if base == "":
		return nm
	if base.ends_with("/"):
		return base + nm
	return base + "/" + nm


static func _has_magic(s: String) -> bool:
	var i := 0
	while i < s.length():
		if s[i] == "\\":
			i += 2
			continue
		if s[i] in ["*", "?", "["]:
			return true
		i += 1
	return false


static func _unesc(s: String) -> String:
	var o := ""
	var i := 0
	while i < s.length():
		if s[i] == "\\" and i + 1 < s.length():
			o += s[i + 1]
			i += 2
			continue
		o += s[i]
		i += 1
	return o


## Shell pattern matching: * ? [abc] [a-z] [!x], \ escapes.
static func fnmatch(pat: String, s: String) -> bool:
	return _fm(pat, 0, s, 0)


static func _fm(p: String, pi: int, s: String, si: int) -> bool:
	while pi < p.length():
		var c = p[pi]
		if c == "*":
			while pi < p.length() and p[pi] == "*":
				pi += 1
			if pi == p.length():
				return true
			for k in range(si, s.length() + 1):
				if _fm(p, pi, s, k):
					return true
			return false
		if si >= s.length():
			return false
		if c == "?":
			pi += 1
			si += 1
			continue
		if c == "[":
			var j = pi + 1
			var neg = j < p.length() and (p[j] == "!" or p[j] == "^")
			if neg:
				j += 1
			var ok := false
			var first := true
			while j < p.length() and (p[j] != "]" or first):
				first = false
				var a = p[j]
				if j + 2 < p.length() and p[j + 1] == "-" and p[j + 2] != "]":
					if s[si] >= a and s[si] <= p[j + 2]:
						ok = true
					j += 3
				else:
					if s[si] == a:
						ok = true
					j += 1
			if j >= p.length():
				# no closing ]: a literal [
				if s[si] != "[":
					return false
				pi += 1
				si += 1
				continue
			if ok == neg:
				return false
			pi = j + 1
			si += 1
			continue
		if c == "\\" and pi + 1 < p.length():
			pi += 1
			c = p[pi]
		if s[si] != c:
			return false
		pi += 1
		si += 1
	return si == s.length()


# --- Arithmetic ---------------------------------------------------------------------
# $((...)): integers, + - * / % ( ), comparisons, variables by name or $name.

func arith(e: String) -> int:
	var toks: Array = []
	var i := 0
	while i < e.length():
		var c = e[i]
		if c == " " or c == "\t":
			i += 1
		elif c.is_valid_int():
			var j = i
			while j < e.length() and e[j].is_valid_int():
				j += 1
			toks.append(int(e.substr(i, j - i)))
			i = j
		elif c == "$" or c == "_" or c.is_valid_identifier():
			var j = i + (1 if c == "$" else 0)
			var k = j
			while k < e.length() and (e[k] == "_" or e[k].is_valid_identifier() or e[k].is_valid_int()):
				k += 1
			var v = _var(e.substr(j, k - j))
			toks.append(int(v) if v.is_valid_int() else 0)
			i = maxi(k, i + 1)
		else:
			var two = e.substr(i, 2)
			if two in ["==", "!=", "<=", ">=", "&&", "||", "**"]:
				toks.append(two)
				i += 2
			else:
				toks.append(c)
				i += 1
	var st = {"t": toks, "i": 0}
	return _a_or(st)


func _a_peek(st):
	return st.t[st.i] if st.i < st.t.size() else null


func _a_or(st) -> int:
	var v = _a_cmp(st)
	while _a_peek(st) in ["&&", "||"]:
		var op = st.t[st.i]
		st.i += 1
		var r = _a_cmp(st)
		v = int((v != 0 and r != 0) if op == "&&" else (v != 0 or r != 0))
	return v


func _a_cmp(st) -> int:
	var v = _a_sum(st)
	while _a_peek(st) in ["==", "!=", "<", ">", "<=", ">="]:
		var op = st.t[st.i]
		st.i += 1
		var r = _a_sum(st)
		match op:
			"==": v = int(v == r)
			"!=": v = int(v != r)
			"<": v = int(v < r)
			">": v = int(v > r)
			"<=": v = int(v <= r)
			">=": v = int(v >= r)
	return v


func _a_sum(st) -> int:
	var v = _a_mul(st)
	while _a_peek(st) in ["+", "-"]:
		var op = st.t[st.i]
		st.i += 1
		var r = _a_mul(st)
		v = v + r if op == "+" else v - r
	return v


func _a_mul(st) -> int:
	var v = _a_un(st)
	while _a_peek(st) in ["*", "/", "%", "**"]:
		var op = st.t[st.i]
		st.i += 1
		var r = _a_un(st)
		match op:
			"*": v *= r
			"/": v = 0 if r == 0 else v / r
			"%": v = 0 if r == 0 else v % r
			"**": v = int(pow(v, clampi(r, 0, 62)))
	return v


func _a_un(st) -> int:
	var t = _a_peek(st)
	if t == null:
		return 0
	if t is String and t == "-":
		st.i += 1
		return -_a_un(st)
	if t is String and t == "!":
		st.i += 1
		return int(_a_un(st) == 0)
	if t is String and t == "(":
		st.i += 1
		var v = _a_or(st)
		if _a_peek(st) is String and _a_peek(st) == ")":
			st.i += 1
		return v
	st.i += 1
	return int(t) if t is int else 0
