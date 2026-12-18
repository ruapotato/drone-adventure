# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cmd_files.gd -- WhoopOS file commands: ls cp mv rm mkdir rmdir touch ln
# chmod stat du df find basename dirname realpath readlink file tree.
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure: ls, stat, du, df and find print exactly what os/guest/ls.c,
# stat.c, du.c, df.c and find.c print, because the desktop's apps (files,
# duview, imgview, archman, sysmon, search) read those columns back:
#
#   ls      -0644       123  name          (always the long form; type char,
#           d0755      4096  dir            4 octal digits, two spaces, size
#           l0755        11  sh -> /bin/x   right-aligned in 8, two spaces)
#   stat    path  X / kind  file / mode  0644  (not executable) / size  N
#   df      FILESYSTEM       SIZE     USED    AVAIL  USE%
#           /dev/hda1     40960K   600K   40360K   1%
#   find    one path per line; "(nothing matched)" when nothing did

extends RefCounted

## The disk is a 40 MB drive from 1995, and it has never been full.
const DISK_BYTES := 40960 * 1024
const DISK_INODES := 10240
const MAX_WALK := 4000


func register(m) -> void:
	for n in ["ls", "cp", "mv", "rm", "mkdir", "rmdir", "touch", "ln", "chmod", "stat", "df"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/bin/")
	for n in ["du", "find", "basename", "dirname", "realpath", "readlink", "file", "tree"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/usr/bin/")


static func oct4(mode) -> String:
	return "%04o" % (int(mode) & 4095)


# --- ls -----------------------------------------------------------------------------

## One long-form row, exactly as os/guest/ls.c prints it.
func _row(p, path: String, label: String) -> void:
	var m = p.m
	var l = m.lookup(path, false)
	if l == null:
		p.say("l????         ?  " + label)
		return
	if l.k == "l":
		var t = m.lookup(path, true)
		var s = ("l" + oct4(t.mode)) if t != null else "l????"
		s += "  %8d  %s -> %s" % [str(l.to).length(), label, l.to]
		if t == null:
			s += "   (DANGLING)"
		p.say(s)
		return
	p.say("%s%s  %8d  %s" % ["d" if l.k == "d" else "-", oct4(l.mode), m.size_of(l), label])


func c_ls(p) -> int:
	var show_all := false
	var dir_itself := false
	var ops: PackedStringArray = []
	var bad := false
	for a in p.args:
		if not a.begins_with("-") or a.length() < 2:
			ops.append(a)
			continue
		if a == "--all":
			show_all = true
			continue
		for f in a.substr(1):
			if f in ["l", "1", "h", "F"]:
				continue            # it is always the long form
			elif f == "a" or f == "A":
				show_all = true
			elif f == "d":
				dir_itself = true
			else:
				p.warn("ls: -%s: not a flag this ls has" % f)
				bad = true
	if bad:
		p.warn("usage: ls [-l] [-a] [-d] [file|dir ...]")
		return 2
	var dirs: Array = []
	var nfile := 0
	var rc := 0
	if ops.is_empty():
		dirs.append(".")
	for o in ops:
		var path = p.path(o)
		var l = p.m.lookup(path, false)
		if l == null:
			p.warn("ls: %s: not found" % o)
			rc = 1
			continue
		var n = p.m.lookup(path)
		if l.k != "l" and not dir_itself and n != null and n.k == "d":
			dirs.append(o)
		else:
			_row(p, path, o)
			nfile += 1
	var headers = dirs.size() + nfile > 1
	for i in dirs.size():
		if headers:
			if i > 0 or nfile > 0:
				p.say("")
			p.say(dirs[i] + ":")
		var dp = p.path(dirs[i])
		var d = p.m.lookup(dp)
		for nm in p.m.names(d):
			if not show_all and str(nm).begins_with("."):
				continue
			_row(p, (dp if dp != "/" else "") + "/" + nm, nm)
	return rc


# --- copying and moving -------------------------------------------------------------

## Where `src` lands when copied or moved to `dst`: into it when it is a
## directory. Returns [parent node, name] or [null, why].
func _dest(p, src: String, dst: String) -> Array:
	var dp = p.path(dst)
	var dn = p.m.lookup(dp)
	if dn != null and dn.k == "d":
		return [dn, src.trim_suffix("/").get_file()]
	var pr = p.m.parent_of(dp)
	if pr[0] == null:
		return [null, "cannot write"]
	return pr


func c_cp(p) -> int:
	var fl = p.flags()
	var rec = fl[0].find("r") >= 0 or fl[0].find("R") >= 0 or fl[0].find("a") >= 0
	var ops: PackedStringArray = fl[1]
	if ops.size() < 2:
		p.warn("usage: cp [-r] <from> ... <to>")
		return 1
	var dst = ops[ops.size() - 1]
	if ops.size() > 2 and not p.m.is_dir(p.path(dst)):
		p.warn("cp: %s: not a directory" % dst)
		return 1
	var rc := 0
	for i in ops.size() - 1:
		var src = ops[i]
		var sp = p.path(src)
		var n = p.m.lookup(sp)
		if n == null:
			p.warn("cp: %s: not found" % src)
			rc = 1
			continue
		if n.k == "d" and not rec:
			p.warn("cp: %s: is a directory (cp -r copies one)" % src)
			rc = 1
			continue
		var to = _dest(p, sp, dst)
		if to[0] == null:
			p.warn("cp: %s: %s" % [dst, to[1]])
			rc = 1
			continue
		if n.k == "d" and (p.path(dst) + "/").begins_with(sp + "/"):
			p.warn("cp: %s: cannot copy a directory into itself" % src)
			rc = 1
			continue
		var old = to[0].c.get(to[1])
		if old != null and old.k == "d" and n.k != "d":
			p.warn("cp: %s: is a directory" % dst)
			rc = 1
			continue
		if old != null and old == n:
			p.warn("cp: %s and %s are the same file" % [src, dst])
			rc = 1
			continue
		var c = p.m.clone(n)
		c.mt = p.m.now()
		to[0].c[to[1]] = c
		to[0].mt = p.m.now()
	return rc


func c_mv(p) -> int:
	var fl = p.flags()
	var ops: PackedStringArray = fl[1]
	if ops.size() < 2:
		p.warn("usage: mv <from> ... <to>")
		return 1
	var dst = ops[ops.size() - 1]
	if ops.size() > 2 and not p.m.is_dir(p.path(dst)):
		p.warn("mv: %s: not a directory" % dst)
		return 1
	var rc := 0
	for i in ops.size() - 1:
		var sp = p.path(ops[i])
		var n = p.m.lookup(sp, false)
		if n == null:
			p.warn("mv: %s: not found" % ops[i])
			rc = 1
			continue
		if sp == "/":
			p.warn("mv: /: the root stays where it is")
			rc = 1
			continue
		if n.k == "d" and (p.path(dst) + "/").begins_with(sp + "/"):
			p.warn("mv: %s: cannot move a directory into itself" % ops[i])
			rc = 1
			continue
		var to = _dest(p, sp, dst)
		if to[0] == null:
			p.warn("mv: %s: %s" % [dst, to[1]])
			rc = 1
			continue
		var old = to[0].c.get(to[1])
		if old == n:
			continue
		if old != null and old.k == "d":
			p.warn("mv: %s: a directory is in the way" % dst)
			rc = 1
			continue
		var pr = p.m.parent_of(sp)
		pr[0].c.erase(pr[1])
		pr[0].mt = p.m.now()
		to[0].c[to[1]] = n
		to[0].mt = p.m.now()
	return rc


func c_rm(p) -> int:
	var fl = p.flags(["no-preserve-root"])
	var rec = fl[0].find("r") >= 0 or fl[0].find("R") >= 0
	var force = fl[0].find("f") >= 0
	var ops: PackedStringArray = fl[1]
	if ops.is_empty():
		if force:
			return 0
		p.warn("usage: rm [-r] [-f] <file> ...")
		return 1
	var rc := 0
	for o in ops:
		var path = p.path(o)
		if path == "/":
			p.warn("rm: it is dangerous to operate recursively on '/'")
			p.warn("rm: and anyway, where would you keep your drone videos?")
			rc = 1
			continue
		var n = p.m.lookup(path, false)
		if n == null:
			if not force:
				p.warn("rm: %s: not found" % o)
				rc = 1
			continue
		if n.k == "d" and not rec and fl[0].find("d") < 0:
			p.warn("rm: %s: is a directory (rm -r removes one)" % o)
			rc = 1
			continue
		if n.k == "d" and not rec and not n.c.is_empty():
			p.warn("rm: %s: directory not empty" % o)
			rc = 1
			continue
		if (p.m.cwd + "/").begins_with(path + "/"):
			p.warn("rm: %s: you are standing in it" % o)
			rc = 1
			continue
		var why = p.m.unlink(path)
		if why != "":
			p.warn("rm: %s: %s" % [o, why])
			rc = 1
	return rc


func c_mkdir(p) -> int:
	var fl = p.flags()
	var parents = fl[0].find("p") >= 0
	var ops: PackedStringArray = fl[1]
	if ops.is_empty():
		p.warn("usage: mkdir [-p] <dir> ...")
		return 1
	var rc := 0
	for o in ops:
		var path = p.path(o)
		var n = p.m.lookup(path)
		if n != null:
			if n.k == "d" and parents:
				continue
			p.warn("mkdir: %s: already exists" % o)
			rc = 1
			continue
		if parents:
			var cur := ""
			var ok := true
			for c in path.split("/", false):
				cur += "/" + c
				var x = p.m.lookup(cur)
				if x != null and x.k != "d":
					p.warn("mkdir: %s: not a directory" % cur)
					ok = false
					break
			if not ok:
				rc = 1
				continue
			p.m.mkdir_p(path)
			continue
		var pr = p.m.parent_of(path)
		if pr[0] == null:
			p.warn("mkdir: %s: %s (mkdir -p makes it)" % [o, pr[1]])
			rc = 1
			continue
		pr[0].c[pr[1]] = p.m._dir(493)
		pr[0].mt = p.m.now()
	return rc


func c_rmdir(p) -> int:
	var rc := 0
	for o in p.flags()[1]:
		var path = p.path(o)
		var n = p.m.lookup(path, false)
		if n == null:
			p.warn("rmdir: %s: not found" % o)
			rc = 1
		elif n.k != "d":
			p.warn("rmdir: %s: not a directory" % o)
			rc = 1
		elif not n.c.is_empty():
			p.warn("rmdir: %s: directory not empty" % o)
			rc = 1
		else:
			var why = p.m.unlink(path)
			if why != "":
				p.warn("rmdir: %s: %s" % [o, why])
				rc = 1
	return rc


func c_touch(p) -> int:
	var ops: PackedStringArray = p.flags()[1]
	if ops.is_empty():
		p.warn("usage: touch <file> ...")
		return 1
	var rc := 0
	for o in ops:
		var path = p.path(o)
		var n = p.m.lookup(path)
		if n != null:
			n.mt = p.m.now()
			continue
		var why = p.m.write(path, "")
		if why != "":
			p.warn("touch: %s: %s" % [o, why])
			rc = 1
	return rc


func c_ln(p) -> int:
	var fl = p.flags()
	var sym = fl[0].find("s") >= 0
	var force = fl[0].find("f") >= 0
	var ops: PackedStringArray = fl[1]
	if ops.is_empty() or ops.size() > 2:
		p.warn("usage: ln [-s] [-f] <target> [<link>]")
		return 1
	var tgt = ops[0]
	var at = ops[1] if ops.size() > 1 else tgt.trim_suffix("/").get_file()
	var lp = p.path(at)
	if p.m.is_dir(lp):
		lp = lp.trim_suffix("/") + "/" + tgt.trim_suffix("/").get_file()
	var ex = p.m.lookup(lp, false)
	if ex != null:
		if not force:
			p.warn("ln: %s: already exists" % at)
			return 1
		p.m.unlink(lp)
	var pr = p.m.parent_of(lp)
	if pr[0] == null:
		p.warn("ln: %s: %s" % [at, pr[1]])
		return 1
	if sym:
		pr[0].c[pr[1]] = {"k": "l", "to": tgt, "mode": 511, "mt": p.m.now()}
		return 0
	# A hard link is the same node under a second name -- which, on a disk
	# made of Dictionaries, is exactly what it is.
	var n = p.m.lookup(p.path(tgt))
	if n == null:
		p.warn("ln: %s: not found" % tgt)
		return 1
	if n.k == "d":
		p.warn("ln: %s: hard links to directories are not allowed (try ln -s)" % tgt)
		return 1
	pr[0].c[pr[1]] = n
	return 0


## chmod 755 f / chmod +x f / chmod u+x,go-w f / -R.
func c_chmod(p) -> int:
	var ops: PackedStringArray = []
	var rec := false
	for a in p.args:
		if a == "-R":
			rec = true
		else:
			ops.append(a)
	if ops.size() < 2:
		p.warn("usage: chmod [-R] <mode> <file> ...")
		return 1
	var spec: String = ops[0]
	if not _valid_mode(spec):
		p.warn("chmod: %s: not a mode (try 644, 755, +x or u+x)" % spec)
		return 1
	var rc := 0
	for i in range(1, ops.size()):
		var n = p.m.lookup(p.path(ops[i]))
		if n == null:
			p.warn("chmod: %s: not found" % ops[i])
			rc = 1
			continue
		_chmod_node(n, spec, rec, 0)
	return rc


func _chmod_node(n: Dictionary, spec: String, rec: bool, depth: int) -> void:
	n.mode = apply_mode(int(n.mode), spec)
	if rec and n.k == "d" and depth < 16:
		for k in n.c:
			if n.c[k].k != "l":
				_chmod_node(n.c[k], spec, rec, depth + 1)


static func _valid_mode(s: String) -> bool:
	if s.is_valid_int():
		for c in s:
			if "01234567".find(c) < 0:
				return false
		return s.length() <= 4
	var re = RegEx.create_from_string("^([ugoa]*[-+=][rwxst]*)(,[ugoa]*[-+=][rwxst]*)*$")
	return re.search(s) != null


static func apply_mode(mode: int, spec: String) -> int:
	if spec.is_valid_int():
		return _oct(spec)
	for part in spec.split(","):
		var i := 0
		var who := ""
		while i < part.length() and "ugoa".find(part[i]) >= 0:
			who += part[i]
			i += 1
		if who == "" or who.find("a") >= 0:
			who = "ugo"
		var op = part[i]
		var bits := 0
		for c in part.substr(i + 1):
			var b = {"r": 4, "w": 2, "x": 1}.get(c, 0)
			if who.find("u") >= 0:
				bits |= b << 6
			if who.find("g") >= 0:
				bits |= b << 3
			if who.find("o") >= 0:
				bits |= b
		var mask := 0
		if who.find("u") >= 0:
			mask |= 448
		if who.find("g") >= 0:
			mask |= 56
		if who.find("o") >= 0:
			mask |= 7
		match op:
			"+":
				mode |= bits
			"-":
				mode &= ~bits
			"=":
				mode = (mode & ~mask) | bits
	return mode & 4095


static func _oct(s: String) -> int:
	var v := 0
	for c in s:
		v = v * 8 + int(c)
	return v


# --- stat ---------------------------------------------------------------------------

func c_stat(p) -> int:
	var ops: PackedStringArray = p.flags()[1]
	if ops.is_empty():
		p.warn("usage: stat <path>...")
		return 1
	var bad := 0
	for i in ops.size():
		if i > 0:
			p.say("")
		bad |= _stat_one(p, ops[i])
	return bad


static func _kind(n) -> String:
	return {"d": "directory", "l": "symlink"}.get(str(n.k), "file")


static func _x(mode) -> String:
	return "  (executable)" if int(mode) & 73 else "  (not executable)"


func _stat_one(p, o: String) -> int:
	var path = p.path(o)
	var l = p.m.lookup(path, false)
	p.say("path  " + o)
	if l != null and l.k == "l":
		p.say("kind  symlink")
		p.say("->    " + str(l.to))
		var t = p.m.lookup(path)
		if t == null:
			p.say("      THE TARGET IS NOT THERE -- this link is dangling.")
			p.say("      `ls` shows the link and says nothing about that;")
			p.say("      whatever reads this path gets nothing.")
			return 1
		p.say("target it resolves to  " + _kind(t))
		p.say("target mode  " + oct4(t.mode) + _x(t.mode))
		p.say("target size  %d" % p.m.size_of(t))
		return 0
	if l == null:
		p.warn("stat: %s: no such file" % o)
		return 1
	p.say("kind  " + _kind(l))
	p.say("mode  " + oct4(l.mode) + _x(l.mode))
	p.say("size  %d" % p.m.size_of(l))
	return 0


# --- du and df ----------------------------------------------------------------------

## [bytes in files, nodes] under a node; /proc is generated and not counted.
func tree_stats(n: Dictionary, path := "/", depth := 0) -> Array:
	if n.k != "d":
		return [str(n.d).length() if n.k == "f" else 0, 1]
	var b := 0
	var c := 1
	if depth > 24:
		return [0, 1]
	for k in n.c:
		var ch = n.c[k]
		var cp = (path if path != "/" else "") + "/" + k
		if cp == "/proc":
			continue
		if ch.k == "f":
			b += str(ch.d).length()
			c += 1
		elif ch.k == "d":
			var s = tree_stats(ch, cp, depth + 1)
			b += s[0]
			c += s[1]
		else:
			c += 1
	return [b, c]


static func _du_size(bytes: int, human: bool) -> String:
	if not human:
		return "%8d  " % (bytes / 1024)
	if bytes < 1024:
		return "%dB  " % bytes
	if bytes >= 1048576:
		return "%d.%dM  " % [bytes / 1048576, (bytes % 1048576) * 10 / 1048576]
	return "%dK  " % (bytes / 1024)


func c_du(p) -> int:
	var summary := false
	var human := false
	var ops: PackedStringArray = []
	for a in p.args:
		if a.begins_with("-") and a.length() > 1:
			for f in a.substr(1):
				if f == "s":
					summary = true
				elif f == "h":
					human = true
				elif f != "k":
					p.warn("du: -%s: not a flag this du has" % f)
					p.warn("usage: du [-s] [-h] [dir ...]")
					return 2
		else:
			ops.append(a)
	if ops.is_empty():
		ops.append(".")
	var rc := 0
	for o in ops:
		var path = p.path(o)
		var n = p.m.lookup(path)
		if n == null:
			p.warn("du: %s: not found" % o)
			rc = 1
			continue
		if n.k != "d":
			p.say(_du_size(p.m.size_of(n), human) + o)
			continue
		var budget = [MAX_WALK]
		var total = _du_walk(p, n, o.trim_suffix("/") if o != "/" else "", path, summary, human, 0, budget)
		p.say(_du_size(total, human) + o)
	return rc


func _du_walk(p, n: Dictionary, label: String, path: String, summary: bool, human: bool, depth: int, budget: Array) -> int:
	var b := 0
	for k in p.m.names(n):
		var ch = n.c[k]
		var cp = (path if path != "/" else "") + "/" + k
		if cp == "/proc":
			continue
		if ch.k == "f":
			b += str(ch.d).length()
		elif ch.k == "d" and depth < 16 and budget[0] > 0:
			budget[0] -= 1
			var sub = _du_walk(p, ch, label + "/" + k, cp, summary, human, depth + 1, budget)
			if not summary:
				p.say(_du_size(sub, human) + label + "/" + k)
			b += sub
	return b


func c_df(p) -> int:
	var inodes := false
	for a in p.args:
		if a.begins_with("-") and a.find("i") >= 0:
			inodes = true
	var st = tree_stats(p.m.root)
	if inodes:
		var ic := DISK_INODES
		var iu = mini(int(st[1]), ic)
		p.say("FILESYSTEM      INODES     IUSED     IFREE  IUSE%")
		p.say("/dev/hda1     %d      %d      %d      %d%%" % [ic, iu, ic - iu, iu * 100 / ic])
		return 0
	var used: int = st[0]
	var cap := DISK_BYTES
	p.say("FILESYSTEM       SIZE     USED    AVAIL  USE%")
	p.say("/dev/hda1     %dK   %dK   %dK   %d%%" % [cap / 1024, used / 1024, (cap - used) / 1024, used * 100 / cap])
	p.say("")
	p.say("FILESYSTEM        MOUNTED ON")
	p.put(mount_table(p.m))
	return 0


## The mount table `df` and `mount` both print.
static func mount_table(m) -> String:
	var t = "/dev/hda1 on / (ext2)\nproc on /proc\ntmpfs on /tmp\n"
	var extra = m.state.get("mounts", [])
	for x in extra:
		t += str(x) + "\n"
	return t


# --- find ---------------------------------------------------------------------------

func c_find(p) -> int:
	var a: Array = Array(p.args)
	var root := "."
	if not a.is_empty() and not str(a[0]).begins_with("-"):
		root = a.pop_front()
	var q := {"name": "", "iname": false, "type": "", "size": "", "maxdepth": 12, "mindepth": 1,
		"empty": false, "path": "", "not_name": ""}
	var i := 0
	var negate := false
	while i < a.size():
		var f: String = a[i]
		var v = str(a[i + 1]) if i + 1 < a.size() else ""
		match f:
			"!", "-not":
				negate = true
				i += 1
				continue
			"-name", "-iname":
				if negate:
					q.not_name = v
				else:
					q.name = v
				q.iname = f == "-iname"
				i += 2
			"-type":
				q.type = v
				i += 2
			"-size":
				q.size = v
				i += 2
			"-maxdepth":
				q.maxdepth = mini(int(v), 12)
				i += 2
			"-mindepth":
				q.mindepth = int(v)
				i += 2
			"-path", "-wholename":
				q.path = v
				i += 2
			"-empty":
				q.empty = true
				i += 1
			"-print", "-print0", "-xdev", "-follow":
				i += 1
			_:
				p.warn("find: %s: not a test this find knows" % f)
				p.warn("usage: find [dir] [-name PAT] [-iname PAT] [-type f|d|l] [-size [+-]N[ckM]]")
				p.warn("            [-maxdepth N] [-mindepth N] [-empty] [-path PAT] [! -name PAT]")
				return 1
		negate = false
	var rp = p.path(root)
	var n = p.m.lookup(rp)
	if n == null:
		p.warn("find: %s: no such directory" % root)
		return 1
	if n.k != "d":
		p.say(root)
		return 0
	var out: PackedStringArray = []
	var label = root.trim_suffix("/") if root != "/" else "/"
	if int(q.mindepth) <= 0 and _find_ok(p, n, label.get_file(), label, q):
		out.append(label)
	_find_walk(p, n, label, q, 1, out)
	if out.is_empty():
		p.say("(nothing matched)")
	else:
		p.put("\n".join(out) + "\n")
	return 0


func _find_walk(p, n: Dictionary, label: String, q: Dictionary, depth: int, out: PackedStringArray) -> void:
	if depth > int(q.maxdepth) or out.size() >= MAX_WALK:
		return
	for k in p.m.names(n):
		var ch = n.c[k]
		var cl = (label if label != "/" else "") + "/" + k
		if depth >= int(q.mindepth) and _find_ok(p, ch, k, cl, q):
			out.append(cl)
			if out.size() >= MAX_WALK:
				return
		if ch.k == "d":
			_find_walk(p, ch, cl, q, depth + 1, out)


func _find_ok(p, n: Dictionary, nm: String, full: String, q: Dictionary) -> bool:
	if q.type != "":
		var want = {"f": "f", "d": "d", "l": "l"}.get(str(q.type).substr(0, 1), "f")
		if n.k != want:
			return false
	if q.name != "":
		if q.iname:
			if not nm.to_lower().match(str(q.name).to_lower()):
				return false
		elif not nm.match(q.name):
			return false
	if q.not_name != "" and nm.match(q.not_name):
		return false
	if q.path != "" and not full.match(q.path):
		return false
	if q.empty:
		if n.k == "d" and not n.c.is_empty():
			return false
		if n.k == "f" and str(n.d) != "":
			return false
	if q.size != "":
		if n.k != "f":
			return false
		var s: String = q.size
		var cmp := 0
		if s.begins_with("+"):
			cmp = 1
			s = s.substr(1)
		elif s.begins_with("-"):
			cmp = -1
			s = s.substr(1)
		var unit := 512
		if s.ends_with("c"):
			unit = 1
		elif s.ends_with("k"):
			unit = 1024
		elif s.ends_with("M"):
			unit = 1048576
		var want_n = int(s.rstrip("ckMb"))
		var have = ceili(p.m.size_of(n) / float(unit))
		if cmp > 0 and not have > want_n:
			return false
		if cmp < 0 and not have < want_n:
			return false
		if cmp == 0 and have != want_n:
			return false
	return true


# --- names --------------------------------------------------------------------------

func c_basename(p) -> int:
	if p.args.is_empty():
		p.warn("usage: basename <path> [suffix]")
		return 1
	var b = str(p.args[0]).trim_suffix("/").get_file()
	if p.args.size() > 1 and b != p.args[1]:
		b = b.trim_suffix(p.args[1])
	p.say(b if b != "" else "/")
	return 0


func c_dirname(p) -> int:
	if p.args.is_empty():
		p.warn("usage: dirname <path>")
		return 1
	var s = str(p.args[0])
	if s != "/":
		s = s.trim_suffix("/")
	if s.find("/") < 0:
		p.say(".")
		return 0
	var d = s.get_base_dir()
	p.say(d if d != "" else "/")
	return 0


## The path with every link along it resolved.
func resolve(p, path: String) -> String:
	var cur := "/"
	var parts = path.split("/", false)
	var hops := 0
	var i := 0
	while i < parts.size() and hops < 16:
		var nxt = (cur if cur != "/" else "") + "/" + parts[i]
		var l = p.m.lookup(nxt, false)
		if l != null and l.k == "l":
			hops += 1
			var t = p.m.abs_path(str(l.to), cur)
			var rest = parts.slice(i + 1)
			parts = t.split("/", false)
			parts.append_array(rest)
			cur = "/"
			i = 0
			continue
		cur = nxt
		i += 1
	return cur


func c_realpath(p) -> int:
	var rc := 0
	for o in p.flags()[1]:
		var path = p.path(o)
		if p.m.lookup(path) == null:
			p.warn("realpath: %s: not found" % o)
			rc = 1
			continue
		p.say(resolve(p, path))
	return rc


func c_readlink(p) -> int:
	var fl = p.flags()
	var rc := 0
	for o in fl[1]:
		var path = p.path(o)
		if fl[0].find("f") >= 0:
			p.say(resolve(p, path))
			continue
		var l = p.m.lookup(path, false)
		if l == null or l.k != "l":
			rc = 1
			continue
		p.say(str(l.to))
	return rc


func c_file(p) -> int:
	var ops: PackedStringArray = p.flags()[1]
	if ops.is_empty():
		p.warn("usage: file <path> ...")
		return 1
	for o in ops:
		var path = p.path(o)
		var l = p.m.lookup(path, false)
		var what := ""
		if l == null:
			what = "cannot open (No such file or directory)"
		elif l.k == "l":
			what = "symbolic link to " + str(l.to)
		elif l.k == "d":
			what = "directory"
		else:
			var d: String = l.d
			if d.begins_with(p.m.ELF):
				what = "WhoopOS ELF 16/32-bit executable, Turbo Whoop ISA, statically linked, not stripped"
			elif d == "":
				what = "empty"
			elif d.begins_with("#!"):
				what = d.get_slice("\n", 0).substr(2).strip_edges() + " script, ASCII text executable"
			elif o.ends_with(".art"):
				what = "ASCII art, %d lines (open it with: open imgview)" % p.lines_of(d).size()
			elif o.ends_with(".desktop"):
				what = "desktop entry, ASCII text"
			else:
				what = "ASCII text"
		p.say("%s: %s" % [o, what])
	return 0


func c_tree(p) -> int:
	var fl = p.flags()
	var show_all = fl[0].find("a") >= 0
	var root = fl[1][0] if fl[1].size() > 0 else "."
	var n = p.m.lookup(p.path(root))
	if n == null or n.k != "d":
		p.say("%s [error opening dir]" % root)
		return 1
	p.say(root)
	var cnt = [0, 0]
	_tree(p, n, "", show_all, cnt, 0)
	p.say("")
	p.say("%d directories, %d files" % cnt)
	return 0


func _tree(p, n: Dictionary, pre: String, show_all: bool, cnt: Array, depth: int) -> void:
	if depth > 10 or cnt[0] + cnt[1] > 1500:
		return
	var ks: Array = []
	for k in p.m.names(n):
		if show_all or not str(k).begins_with("."):
			ks.append(k)
	for i in ks.size():
		var last = i == ks.size() - 1
		var ch = n.c[ks[i]]
		var s = pre + ("`-- " if last else "|-- ") + ks[i]
		if ch.k == "l":
			s += " -> " + str(ch.to)
		p.say(s)
		if ch.k == "d":
			cnt[0] += 1
			_tree(p, ch, pre + ("    " if last else "|   "), show_all, cnt, depth + 1)
		else:
			cnt[1] += 1
