# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cmd_text.gd -- WhoopOS text tools: head tail wc grep sed sort uniq seq rev
# rot13 tr cut tee yes nl tac.
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure (head, tail, wc, grep, sed, seq, rev and rot13 were C programs in
# its os/guest/; these are GDScript, and somewhat more generous with flags).
# Regular expressions are Godot's RegEx (PCRE2); grep and sed translate the
# basic syntax (\( \) \| \+ \?) into it unless given -E.

extends RefCounted

const YES_MAX := 1000
const SEQ_MAX := 100000
const GREP_FILES := 2000


func register(m) -> void:
	for n in ["head", "tail", "wc", "sort", "uniq", "seq", "rev", "rot13", "tr", "cut", "tee", "yes", "nl", "tac"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/usr/bin/")
	m.add_cmd("grep", c_grep, "/bin/")
	m.add_cmd("egrep", c_egrep, "/bin/")
	m.add_cmd("sed", c_sed, "/bin/")


## -n N / -N / -nN, the way head and tail take a count. Returns [count or
## null, from_start (tail +N), byte count or -1, operands].
static func _count_args(args: PackedStringArray, dflt: int) -> Array:
	var n = dflt
	var plus := false
	var bytes := -1
	var ops: PackedStringArray = []
	var i := 0
	while i < args.size():
		var a: String = args[i]
		if a == "-n" or a == "-c":
			var v = args[i + 1] if i + 1 < args.size() else "10"
			if v.begins_with("+"):
				plus = true
				v = v.substr(1)
			if a == "-c":
				bytes = int(v)
			else:
				n = int(v)
			i += 2
			continue
		if a.begins_with("-n") and a.length() > 2:
			n = int(a.substr(2).trim_prefix("+"))
			plus = a.substr(2).begins_with("+")
		elif a.begins_with("+") and a.substr(1).is_valid_int():
			n = int(a.substr(1))
			plus = true
		elif a.begins_with("-") and a.substr(1).is_valid_int():
			n = int(a.substr(1))
		elif a in ["-f", "-F", "-q", "-v", "--follow"]:
			pass                    # following: nothing else writes while you watch
		else:
			ops.append(a)
		i += 1
	return [n, plus, bytes, ops]


func c_head(p) -> int:
	var c = _count_args(p.args, 10)
	var rc := 0
	var ins = p.inputs(c[3])
	for i in ins.size():
		var r = ins[i]
		if r[1] == null:
			rc = 1
			continue
		if ins.size() > 1:
			p.say(("\n" if i > 0 else "") + "==> %s <==" % r[0])
		if c[2] >= 0:
			p.put(str(r[1]).substr(0, c[2]))
			continue
		var ls = p.lines_of(r[1])
		var n = int(c[0])
		if n < 0:
			n = maxi(0, ls.size() + n)
		for l in ls.slice(0, n):
			p.say(l)
	return rc


func c_tail(p) -> int:
	var c = _count_args(p.args, 10)
	var rc := 0
	var ins = p.inputs(c[3])
	for i in ins.size():
		var r = ins[i]
		if r[1] == null:
			rc = 1
			continue
		if ins.size() > 1:
			p.say(("\n" if i > 0 else "") + "==> %s <==" % r[0])
		var t: String = r[1]
		if c[2] >= 0:
			p.put(t.substr(t.length() - c[2]) if c[2] < t.length() else t)
			continue
		var ls = p.lines_of(t)
		var from = maxi(0, int(c[0]) - 1) if c[1] else maxi(0, ls.size() - int(c[0]))
		for l in ls.slice(from):
			p.say(l)
	return rc


func c_wc(p) -> int:
	var fl = p.flags()
	var want = fl[0].replace("m", "c")
	if want == "":
		want = "lwc"
	var ins = p.inputs(fl[1])
	var tot = [0, 0, 0]
	var rc := 0
	var rows: Array = []
	for r in ins:
		if r[1] == null:
			rc = 1
			continue
		var t: String = r[1]
		var nl = t.count("\n")
		var nw = t.split(" ", false).size() if t.find("\n") < 0 and t.find("\t") < 0 else _words(t)
		var nc = t.to_utf8_buffer().size()
		tot[0] += nl
		tot[1] += nw
		tot[2] += nc
		rows.append([nl, nw, nc, r[0]])
	if rows.size() > 1:
		rows.append([tot[0], tot[1], tot[2], "total"])
	for row in rows:
		var parts: PackedStringArray = []
		var cols := 0
		for k in ["l", "w", "c"]:
			if want.find(k) >= 0:
				cols += 1
		var idx := 0
		for k in ["l", "w", "c"]:
			if want.find(k) >= 0:
				parts.append(("%7d" % row[idx]) if cols > 1 else str(row[idx]))
			idx += 1
		var s = " ".join(parts)
		if row[3] != "-":
			s += " " + row[3]
		p.say(s)
	return rc


static func _words(t: String) -> int:
	var n := 0
	var inw := false
	for i in t.length():
		var c = t.unicode_at(i)
		var sp = c == 32 or c == 10 or c == 9 or c == 13
		if not sp and not inw:
			n += 1
		inw = not sp
	return n


# --- grep ---------------------------------------------------------------------------

## Basic regular expression syntax into PCRE.
static func bre(s: String) -> String:
	var out := ""
	var i := 0
	while i < s.length():
		var c = s[i]
		if c == "\\" and i + 1 < s.length():
			var n = s[i + 1]
			if "(){}|+?".find(n) >= 0:
				out += n
			else:
				out += "\\" + n
			i += 2
			continue
		if "(){}|+?".find(c) >= 0:
			out += "\\" + c
		else:
			out += c
		i += 1
	return out


static func quote_re(s: String) -> String:
	var out := ""
	for c in s:
		if "\\^$.|?*+()[]{}".find(c) >= 0:
			out += "\\"
		out += c
	return out


func c_egrep(p) -> int:
	var a = PackedStringArray(["-E"])
	a.append_array(p.args)
	p.args = a
	return c_grep(p)


func c_grep(p) -> int:
	var f := ""
	var pats: PackedStringArray = []
	var ops: PackedStringArray = []
	var i := 0
	var done := false
	while i < p.args.size():
		var a: String = p.args[i]
		if not done and a == "--":
			done = true
		elif not done and a == "-e" and i + 1 < p.args.size():
			pats.append(p.args[i + 1])
			i += 1
		elif not done and a.begins_with("--"):
			var long = {"--ignore-case": "i", "--invert-match": "v", "--count": "c", "--recursive": "r",
				"--line-number": "n", "--files-with-matches": "l", "--extended-regexp": "E",
				"--fixed-strings": "F", "--word-regexp": "w", "--only-matching": "o", "--quiet": "q"}
			if not long.has(a):
				p.warn("grep: %s: not an option this grep has" % a)
				return 2
			f += long[a]
		elif not done and a.begins_with("-") and a.length() > 1:
			f += a.substr(1)
		else:
			ops.append(a)
		i += 1
	if pats.is_empty():
		if ops.is_empty():
			p.warn("usage: grep [-ivncrlLEFwoqhH] PATTERN [FILE...]")
			return 2
		pats.append(ops[0])
		ops = ops.slice(1)
	for c in f:
		if "ivncrRlLEFwoqhHsxI".find(c) < 0:
			p.warn("grep: -%s: not an option this grep has" % c)
			return 2
	var alts: PackedStringArray = []
	for pt in pats:
		var s: String = pt
		if f.find("F") >= 0:
			s = quote_re(s)
		elif f.find("E") < 0:
			s = bre(s)
		alts.append(s)
	var src = "|".join(alts) if alts.size() > 1 else alts[0]
	if f.find("w") >= 0:
		src = "\\b(?:" + src + ")\\b"
	if f.find("x") >= 0:
		src = "^(?:" + src + ")$"
	if f.find("i") >= 0:
		src = "(?i)" + src
	var re := RegEx.new()
	if re.compile(src) != OK:
		p.warn("grep: %s: not a pattern this grep understands" % pats[0])
		return 2
	var rec = f.find("r") >= 0 or f.find("R") >= 0
	var files: Array = []      # [label, text or null]
	if rec:
		if ops.is_empty():
			ops.append(".")
		for o in ops:
			_grep_collect(p, o, files)
	else:
		files = p.inputs(ops)
	var many = files.size() > 1 or rec
	if f.find("h") >= 0:
		many = false
	if f.find("H") >= 0:
		many = true
	var any := false
	var err := false
	for r in files:
		if r[1] == null:
			err = true
			continue
		var t: String = r[1]
		if t.begins_with(p.m.ELF):
			if re.search(t) != null:
				any = true
				if f.find("q") < 0:
					p.say("Binary file %s matches" % r[0])
			continue
		var cnt := 0
		var ln := 0
		for line in p.lines_of(t):
			ln += 1
			var mt = re.search(line)
			var hit = (mt != null) != (f.find("v") >= 0)
			if not hit:
				continue
			cnt += 1
			any = true
			if f.find("q") >= 0:
				return 0
			if f.find("l") >= 0 or f.find("L") >= 0 or f.find("c") >= 0:
				continue
			var pre = (r[0] + ":" if many else "") + (str(ln) + ":" if f.find("n") >= 0 else "")
			if f.find("o") >= 0 and mt != null:
				for m2 in re.search_all(line):
					if m2.get_string() != "":
						p.say(pre + m2.get_string())
			else:
				p.say(pre + line)
		if f.find("c") >= 0:
			p.say((r[0] + ":" if many else "") + str(cnt))
		if f.find("l") >= 0 and cnt > 0:
			p.say(r[0])
		if f.find("L") >= 0 and cnt == 0:
			p.say(r[0])
	if err and f.find("s") < 0:
		return 2
	return 0 if any else 1


func _grep_collect(p, label: String, out: Array, depth := 0) -> void:
	if out.size() >= GREP_FILES or depth > 12:
		return
	var path = p.path(label)
	if path == "/proc" or path.begins_with("/proc/"):
		return
	var n = p.m.lookup(path, depth == 0)
	if n == null:
		if depth == 0:
			p.warn("grep: %s: No such file or directory" % label)
			out.append([label, null])
		return
	if n.k == "f":
		out.append([label, str(n.d)])
	elif n.k == "d":
		for k in p.m.names(n):
			_grep_collect(p, (label.trim_suffix("/") if label != "/" else "") + "/" + k, out, depth + 1)


# --- sed ----------------------------------------------------------------------------

func c_sed(p) -> int:
	var quiet := false
	var inplace := false
	var ext := false
	var scripts: PackedStringArray = []
	var ops: PackedStringArray = []
	var i := 0
	while i < p.args.size():
		var a: String = p.args[i]
		if a == "-e" and i + 1 < p.args.size():
			scripts.append(p.args[i + 1])
			i += 2
			continue
		if a.begins_with("-") and a.length() > 1 and not a.begins_with("--"):
			for c in a.substr(1):
				match c:
					"n":
						quiet = true
					"i":
						inplace = true
					"E", "r":
						ext = true
					_:
						p.warn("sed: -%s: not an option this sed has" % c)
						return 1
		elif a == "--quiet" or a == "--silent":
			quiet = true
		elif a == "--in-place":
			inplace = true
		else:
			ops.append(a)
		i += 1
	if scripts.is_empty():
		if ops.is_empty():
			p.warn("usage: sed [-n] [-i] [-E] [-e] SCRIPT [FILE...]")
			return 1
		scripts.append(ops[0])
		ops = ops.slice(1)
	var prog = _sed_parse("\n".join(scripts), ext)
	if prog is String:
		p.warn("sed: " + prog)
		return 1
	if inplace:
		if ops.is_empty():
			p.warn("sed: -i needs a file to edit")
			return 1
		var rc := 0
		for o in ops:
			var n = p.m.lookup(p.path(o))
			if n == null or n.k != "f":
				p.warn("sed: %s: No such file" % o)
				rc = 1
				continue
			var res = _sed_run(prog, p.lines_of(str(n.d)), quiet)
			var why = p.m.write(p.path(o), res[0])
			if why != "":
				p.warn("sed: %s: %s" % [o, why])
				rc = 1
		return rc
	var all: PackedStringArray = []
	var rc2 := 0
	for r in p.inputs(ops):
		if r[1] == null:
			rc2 = 2
			continue
		all.append_array(p.lines_of(r[1]))
	var out = _sed_run(prog, all, quiet)
	p.put(out[0])
	return rc2


## Reads a delimited part (s/HERE/...) starting at i. Returns [text, next i]
## or null when the delimiter never comes.
static func _delimited(s: String, i: int, d: String) -> Variant:
	var t := ""
	while i < s.length():
		var c = s[i]
		if c == "\\" and i + 1 < s.length():
			if s[i + 1] == d:
				t += d
			else:
				t += c + s[i + 1]
			i += 2
			continue
		if c == d:
			return [t, i + 1]
		t += c
		i += 1
	return null


func _sed_re(src: String, ext: bool, icase := false) -> Variant:
	var re := RegEx.new()
	var s = src if ext else bre(src)
	if icase:
		s = "(?i)" + s
	if re.compile(s) != OK:
		return null
	return re


## The script, as a list of commands: {a1, a2, neg, op, ...}.
func _sed_parse(s: String, ext: bool) -> Variant:
	var cmds: Array = []
	var i := 0
	var guard := 0
	while i < s.length() and guard < 500:
		guard += 1
		while i < s.length() and " \t\n;".find(s[i]) >= 0:
			i += 1
		if i >= s.length():
			break
		var cmd := {"a1": null, "a2": null, "neg": false, "on": false}
		var r = _sed_addr(s, i, ext)
		if r is String:
			return r
		cmd.a1 = r[0]
		i = r[1]
		if cmd.a1 != null and i < s.length() and s[i] == ",":
			r = _sed_addr(s, i + 1, ext)
			if r is String:
				return r
			cmd.a2 = r[0]
			i = r[1]
		while i < s.length() and s[i] == " ":
			i += 1
		if i < s.length() and s[i] == "!":
			cmd.neg = true
			i += 1
			while i < s.length() and s[i] == " ":
				i += 1
		if i >= s.length():
			return "missing command"
		var op = s[i]
		cmd.op = op
		i += 1
		match op:
			"s", "y":
				if i >= s.length():
					return "unterminated `%s' command" % op
				var d = s[i]
				var a = _delimited(s, i + 1, d)
				if a == null:
					return "unterminated `%s' command" % op
				var b = _delimited(s, a[1], d)
				if b == null:
					return "unterminated `%s' command" % op
				i = b[1]
				if op == "y":
					if a[0].length() != b[0].length():
						return "strings for `y' command are different lengths"
					cmd.from = a[0]
					cmd.to = b[0]
				else:
					cmd.g = false
					cmd.pr = false
					cmd.nth = 1
					var icase := false
					var num := ""
					while i < s.length() and "gpiIw0123456789".find(s[i]) >= 0:
						match s[i]:
							"g":
								cmd.g = true
							"p":
								cmd.pr = true
							"i", "I":
								icase = true
							"w":
								i = s.length()
								break
							_:
								num += s[i]
						i += 1
					if num != "":
						cmd.nth = maxi(1, int(num))
					var re = _sed_re(a[0], ext, icase)
					if re == null:
						return "`%s': not a pattern this sed understands" % a[0]
					cmd.re = re
					cmd.rep = b[0]
			"a", "i", "c":
				while i < s.length() and s[i] == " ":
					i += 1
				if i < s.length() and s[i] == "\\":
					i += 1
					if i < s.length() and s[i] == "\n":
						i += 1
				var e = s.find("\n", i)
				if e < 0:
					e = s.length()
				cmd.text = s.substr(i, e - i).replace("\\n", "\n").replace("\\t", "\t")
				i = e
			"d", "p", "q", "=", "n", "N", "P", "D", "h", "H", "g", "G", "x", "{", "}":
				pass
			"#":
				var e2 = s.find("\n", i)
				i = s.length() if e2 < 0 else e2
				continue
			_:
				return "unknown command: `%s'" % op
		cmds.append(cmd)
	return cmds


## One address at i: [address or null, next i] or an error String.
## An address is an int (line), "$", or a RegEx.
func _sed_addr(s: String, i: int, ext: bool) -> Variant:
	if i >= s.length():
		return [null, i]
	var c = s[i]
	if c.is_valid_int():
		var n := ""
		while i < s.length() and s[i].is_valid_int():
			n += s[i]
			i += 1
		return [int(n), i]
	if c == "$":
		return ["$", i + 1]
	if c == "/" or c == "\\":
		var d = "/"
		if c == "\\":
			i += 1
			d = s[i] if i < s.length() else "/"
		var r = _delimited(s, i + 1, d)
		if r == null:
			return "unterminated address regex"
		var icase = r[1] < s.length() and s[r[1]] == "I"
		var re = _sed_re(r[0], ext, icase)
		if re == null:
			return "`%s': not a pattern this sed understands" % r[0]
		return [re, r[1] + (1 if icase else 0)]
	return [null, i]


static func _addr_hit(a, line: String, ln: int, last: bool) -> bool:
	if a is int:
		return ln == a
	if a is String:
		return last
	return a.search(line) != null


static func _sed_sel(cmd: Dictionary, line: String, ln: int, last: bool) -> bool:
	var hit := false
	if cmd.a1 == null:
		hit = true
	elif cmd.a2 == null:
		hit = _addr_hit(cmd.a1, line, ln, last)
	elif cmd.on:
		hit = true
		if cmd.a2 is int:
			if ln >= cmd.a2:
				cmd.on = false
		elif _addr_hit(cmd.a2, line, ln, last):
			cmd.on = false
	elif _addr_hit(cmd.a1, line, ln, last):
		hit = true
		cmd.on = true
		if cmd.a2 is int and cmd.a2 <= ln:
			cmd.on = false
	return hit != cmd.neg


## The replacement text for one match: & \1..\9 \n \t \\.
static func _sed_rep(rep: String, mt: RegExMatch) -> String:
	var out := ""
	var i := 0
	while i < rep.length():
		var c = rep[i]
		if c == "\\" and i + 1 < rep.length():
			var n = rep[i + 1]
			if n.is_valid_int():
				out += mt.get_string(int(n)) if int(n) < mt.get_group_count() + 1 else ""
			elif n == "n":
				out += "\n"
			elif n == "t":
				out += "\t"
			else:
				out += n
			i += 2
			continue
		if c == "&":
			out += mt.get_string()
		else:
			out += c
		i += 1
	return out


static func _sed_sub(cmd: Dictionary, line: String) -> Array:
	var ms = cmd.re.search_all(line)
	if ms.is_empty():
		return [line, false]
	var out := ""
	var at := 0
	var k := 0
	var did := false
	for mt in ms:
		k += 1
		if k < cmd.nth:
			continue
		out += line.substr(at, mt.get_start() - at) + _sed_rep(cmd.rep, mt)
		at = mt.get_end()
		did = true
		if not cmd.g:
			break
	out += line.substr(at)
	return [out, did]


## Runs a parsed script over lines. Returns [output text].
func _sed_run(prog: Array, lines: PackedStringArray, quiet: bool) -> Array:
	for cmd in prog:
		cmd.on = false
	var out: PackedStringArray = []
	var hold := ""
	var i := 0
	var steps := 0
	while i < lines.size():
		var line: String = lines[i]
		var ln = i + 1
		var deleted := false
		var after: PackedStringArray = []
		var quit := false
		var ci := 0
		while ci < prog.size():
			steps += 1
			if steps > 200000:
				quit = true
				break
			var cmd = prog[ci]
			ci += 1
			if cmd.op == "{" or cmd.op == "}":
				continue
			if not _sed_sel(cmd, line, ln, i == lines.size() - 1):
				continue
			match cmd.op:
				"s":
					var r = _sed_sub(cmd, line)
					line = r[0]
					if r[1] and cmd.pr:
						out.append(line)
				"y":
					var t := ""
					for ch in line:
						var at = cmd.from.find(ch)
						t += cmd.to[at] if at >= 0 else ch
					line = t
				"d":
					deleted = true
					break
				"D":
					deleted = true
					break
				"p":
					out.append(line)
				"P":
					out.append(line.get_slice("\n", 0))
				"=":
					out.append(str(ln))
				"q":
					quit = true
					break
				"a":
					after.append(cmd.text)
				"i":
					out.append(cmd.text)
				"c":
					out.append(cmd.text)
					deleted = true
					break
				"h":
					hold = line
				"H":
					hold += "\n" + line
				"g":
					line = hold
				"G":
					line += "\n" + hold
				"x":
					var tmp = line
					line = hold
					hold = tmp
				"n":
					if not quiet:
						out.append(line)
					if i + 1 < lines.size():
						i += 1
						ln = i + 1
						line = lines[i]
				"N":
					if i + 1 < lines.size():
						i += 1
						ln = i + 1
						line += "\n" + lines[i]
		if not deleted and not quiet:
			out.append(line)
		out.append_array(after)
		if quit:
			break
		i += 1
	return ["\n".join(out) + ("\n" if not out.is_empty() else "")]


# --- sort and friends ---------------------------------------------------------------

func c_sort(p) -> int:
	var f := ""
	var key := 0
	var sep := ""
	var ops: PackedStringArray = []
	var i := 0
	while i < p.args.size():
		var a: String = p.args[i]
		if a == "-k" and i + 1 < p.args.size():
			key = int(p.args[i + 1].get_slice(",", 0).get_slice(".", 0))
			i += 2
			continue
		if a == "-t" and i + 1 < p.args.size():
			sep = p.args[i + 1]
			i += 2
			continue
		if a.begins_with("-k"):
			key = int(a.substr(2).get_slice(",", 0))
		elif a.begins_with("-t") and a.length() > 2:
			sep = a.substr(2)
		elif a.begins_with("-") and a.length() > 1:
			f += a.substr(1)
		else:
			ops.append(a)
		i += 1
	var lines: Array = []
	var rc := 0
	for r in p.inputs(ops):
		if r[1] == null:
			rc = 2
			continue
		lines.append_array(Array(p.lines_of(r[1])))
	var num = f.find("n") >= 0 or f.find("h") >= 0
	var fold = f.find("f") >= 0
	var keyed: Array = []
	for l in lines:
		var k: String = l
		if key > 0:
			var parts = l.split(sep, true) if sep != "" else l.split(" ", false)
			k = parts[key - 1] if key - 1 < parts.size() else ""
		if fold:
			k = k.to_lower()
		keyed.append([_numval(k) if num else 0.0, k, l])
	keyed.sort_custom(func(a, b):
		if num and a[0] != b[0]:
			return a[0] < b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[2] < b[2])
	if f.find("r") >= 0:
		keyed.reverse()
	var last = null
	for x in keyed:
		if f.find("u") >= 0:
			var id = x[0] if num else x[1]
			if last != null and id == last:
				continue
			last = id
		p.say(x[2])
	return rc


static func _numval(s: String) -> float:
	var t = s.strip_edges()
	var n := ""
	for c in t:
		if c.is_valid_int() or (c in [".", "-"]) and n.find(c) < 0:
			n += c
		else:
			break
	var v = float(n) if n.is_valid_float() else 0.0
	if t.length() > n.length() and n != "":
		v *= {"K": 1024.0, "M": 1048576.0, "G": 1073741824.0}.get(t[n.length()], 1.0)
	return v


func c_uniq(p) -> int:
	var fl = p.flags()
	var ins = p.inputs(fl[1].slice(0, 1))
	if ins[0][1] == null:
		return 1
	var ic = fl[0].find("i") >= 0
	var groups: Array = []
	for l in p.lines_of(ins[0][1]):
		var k = l.to_lower() if ic else l
		if not groups.is_empty() and groups[-1][2] == k:
			groups[-1][0] += 1
		else:
			groups.append([1, l, k])
	var out := ""
	for g in groups:
		if fl[0].find("d") >= 0 and g[0] < 2:
			continue
		if fl[0].find("u") >= 0 and g[0] > 1:
			continue
		out += (("%7d " % g[0]) if fl[0].find("c") >= 0 else "") + g[1] + "\n"
	if fl[1].size() > 1:
		var why = p.m.write(p.path(fl[1][1]), out)
		if why != "":
			return p.fail("%s: %s" % [fl[1][1], why])
		return 0
	p.put(out)
	return 0


func c_seq(p) -> int:
	var sep := "\n"
	var width := false
	var nums: Array = []
	var i := 0
	while i < p.args.size():
		var a: String = p.args[i]
		if a == "-s" and i + 1 < p.args.size():
			sep = p.args[i + 1].replace("\\n", "\n").replace("\\t", "\t")
			i += 2
			continue
		if a == "-w":
			width = true
		elif a.is_valid_float():
			nums.append(a)
		else:
			p.warn("seq: %s: not a number" % a)
			return 1
		i += 1
	if nums.is_empty() or nums.size() > 3:
		p.warn("usage: seq [FIRST [STEP]] LAST")
		return 1
	var isint = nums.all(func(x): return str(x).is_valid_int())
	var first = 1.0
	var step = 1.0
	var last = float(nums[-1])
	if nums.size() >= 2:
		first = float(nums[0])
	if nums.size() == 3:
		step = float(nums[1])
	if step == 0.0:
		p.warn("seq: a STEP of zero would never end -- refused")
		return 1
	var count = floori((last - first) / step + 1e-9) + 1
	if count <= 0:
		return 0
	if count > SEQ_MAX:
		p.warn("seq: %d numbers is more than this machine will print (%d)" % [count, SEQ_MAX])
		return 1
	var out: PackedStringArray = []
	var w = str(int(last)).length()
	for k in count:
		var v = first + step * k
		var s = str(int(v)) if isint else str(snappedf(v, 0.000001))
		if width:
			s = s.lpad(w, "0")
		out.append(s)
	p.put(sep.join(out) + "\n")
	return 0


func c_rev(p) -> int:
	var rc := 0
	for r in p.inputs(p.args):
		if r[1] == null:
			rc = 1
			continue
		for l in p.lines_of(r[1]):
			p.say(l.reverse())
	return rc


func c_tac(p) -> int:
	var rc := 0
	for r in p.inputs(p.args):
		if r[1] == null:
			rc = 1
			continue
		var ls = p.lines_of(r[1])
		ls.reverse()
		for l in ls:
			p.say(l)
	return rc


static func rot13(t: String) -> String:
	var b = t.to_utf8_buffer()
	for i in b.size():
		var c = b[i]
		if c >= 65 and c <= 90:
			b[i] = (c - 65 + 13) % 26 + 65
		elif c >= 97 and c <= 122:
			b[i] = (c - 97 + 13) % 26 + 97
	return b.get_string_from_utf8()


func c_rot13(p) -> int:
	var rc := 0
	for r in p.inputs(p.args):
		if r[1] == null:
			rc = 1
			continue
		p.put(rot13(r[1]))
	return rc


func c_nl(p) -> int:
	var rc := 0
	var n := 0
	for r in p.inputs(p.flags()[1]):
		if r[1] == null:
			rc = 1
			continue
		for l in p.lines_of(r[1]):
			if l.strip_edges() == "":
				p.say("")
				continue
			n += 1
			p.say("%6d\t%s" % [n, l])
	return rc


## tr's sets: a-z ranges, [:upper:] classes, \n \t \\ escapes.
static func _tr_set(s: String) -> String:
	var cls = {"[:upper:]": "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "[:lower:]": "abcdefghijklmnopqrstuvwxyz",
		"[:digit:]": "0123456789", "[:space:]": " \t\n\r", "[:blank:]": " \t",
		"[:alpha:]": "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz",
		"[:alnum:]": "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789",
		"[:punct:]": "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"}
	for k in cls:
		s = s.replace(k, cls[k])
	var chars: Array = []
	var i := 0
	while i < s.length():
		var c = s[i]
		if c == "\\" and i + 1 < s.length():
			chars.append({"n": "\n", "t": "\t", "r": "\r"}.get(s[i + 1], s[i + 1]))
			i += 2
			continue
		if i + 2 < s.length() and s[i + 1] == "-":
			var a = c.unicode_at(0)
			var b = s.unicode_at(i + 2)
			for k in range(a, mini(b, a + 255) + 1):
				chars.append(String.chr(k))
			i += 3
			continue
		chars.append(c)
		i += 1
	return "".join(PackedStringArray(chars))


func c_tr(p) -> int:
	var fl = p.flags()
	var del = fl[0].find("d") >= 0
	var sq = fl[0].find("s") >= 0
	var comp = fl[0].find("c") >= 0 or fl[0].find("C") >= 0
	var sets: PackedStringArray = fl[1]
	if sets.is_empty() or (not del and not sq and sets.size() < 2):
		p.warn("usage: tr [-d] [-s] [-c] SET1 [SET2]")
		return 1
	var s1 = _tr_set(sets[0])
	var s2 = _tr_set(sets[1]) if sets.size() > 1 else ""
	var out := ""
	var lastc := ""
	for c in p.input:
		var in1 = (s1.find(c) >= 0) != comp
		if del and in1:
			continue
		var o = c
		if not del and s2 != "" and in1:
			var at = s1.find(c)
			o = s2[mini(at, s2.length() - 1)] if at >= 0 else s2[s2.length() - 1]
		if sq:
			var sqset = s2 if (s2 != "" and not del) else s1
			if o == lastc and (sqset.find(o) >= 0) != (comp and s2 == ""):
				continue
		out += o
		lastc = o
	p.put(out)
	return 0


static func _ranges(spec: String) -> Array:
	var rs: Array = []
	for part in spec.split(","):
		if part.find("-") >= 0:
			var a = part.get_slice("-", 0)
			var b = part.get_slice("-", 1)
			rs.append([int(a) if a != "" else 1, int(b) if b != "" else 100000])
		elif part.is_valid_int():
			rs.append([int(part), int(part)])
	return rs


static func _in_ranges(rs: Array, i: int) -> bool:
	for r in rs:
		if i >= r[0] and i <= r[1]:
			return true
	return false


func c_cut(p) -> int:
	var delim := "\t"
	var fields := ""
	var chars := ""
	var ops: PackedStringArray = []
	var i := 0
	while i < p.args.size():
		var a: String = p.args[i]
		var v = p.args[i + 1] if i + 1 < p.args.size() else ""
		if a == "-d" or a == "-f" or a == "-c":
			match a:
				"-d":
					delim = v
				"-f":
					fields = v
				"-c":
					chars = v
			i += 2
			continue
		if a.begins_with("-d"):
			delim = a.substr(2)
		elif a.begins_with("-f"):
			fields = a.substr(2)
		elif a.begins_with("-c"):
			chars = a.substr(2)
		else:
			ops.append(a)
		i += 1
	if fields == "" and chars == "":
		p.warn("usage: cut -f LIST [-d DELIM] | -c LIST [FILE...]")
		return 1
	var rs = _ranges(fields if fields != "" else chars)
	var rc := 0
	for r in p.inputs(ops):
		if r[1] == null:
			rc = 1
			continue
		for l in p.lines_of(r[1]):
			if chars != "":
				var s := ""
				for k in l.length():
					if _in_ranges(rs, k + 1):
						s += l[k]
				p.say(s)
				continue
			if delim == "" or l.find(delim) < 0:
				p.say(l)
				continue
			var parts = l.split(delim)
			var keep: PackedStringArray = []
			for k in parts.size():
				if _in_ranges(rs, k + 1):
					keep.append(parts[k])
			p.say(delim.join(keep))
	return rc


func c_tee(p) -> int:
	var fl = p.flags()
	var app = fl[0].find("a") >= 0
	var rc := 0
	for o in fl[1]:
		var why = p.m.write(p.path(o), p.input, app)
		if why != "":
			p.warn("tee: %s: %s" % [o, why])
			rc = 1
	p.put(p.input)
	return rc


func c_yes(p) -> int:
	var s = " ".join(p.args) if not p.args.is_empty() else "y"
	var out: PackedStringArray = []
	out.resize(YES_MAX)
	out.fill(s)
	p.put("\n".join(out) + "\n")
	return 0
