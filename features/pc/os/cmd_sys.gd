# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cmd_sys.gd -- the WhoopOS system commands: ps kill killall top uname whoami
# id groups dmesg uptime free svc pkg reboot shutdown halt poweroff sudo su
# passwd mount umount lsblk blkid lsusb date cal which env printenv hostname
# sleep man open sh, and the daemons (init syslogd crond netd timed printd
# whoopd screensaverd updated).
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure: ps, svc, pkg, open, man and uname follow os/guest/ps.c, svc.c,
# pkg.c, open.c, man.c and uname.c, and print what those print, because the
# System Monitor, Service Manager, Package Manager and Archive Manager parse
# it:
#
#   ps           "  PID  PPID STATE     EXIT  INSTRUCTIONS  COMMAND"
#                "   30     1 running      0      91233312  /usr/sbin/syslogd"
#   svc          "SERVICE          STATE          EXEC"   (17 and 15 columns)
#                "printd           DEAD           /usr/sbin/printd"
#   svc status   "service   printd" / "exec      ..." / "state     not running"
#   pkg list     "coreutils         9.5  ls, cp, mv, cat and the other basics"
#   pkg verify   "base-files      /etc/motd                         CHANGED"
#   pkg diff     "--- /etc/motd  shipped by base-files (212 bytes)" ...
#
# There are no processes: the process table is the services' state
# (m.state.svc) plus a few that are always there. The package database is
# real files in /var/lib/pkg, built from the disk at install (post_install);
# the "repository" the shipped bytes come back from is m.state.pkg_orig, a
# copy taken at the same moment.

extends RefCounted

const Seed = preload("res://features/pc/os/seed.gd")
const Files = preload("res://features/pc/os/cmd_files.gd")

## Packages: name -> [version, summary, commands, paths]. A path ending in
## "/*" is every file directly in that directory. Commands nobody claims are
## coreutils'.
const PKGS := {
	"base-files": ["95.1", "the base layout and system identity", [],
		["/etc", "/tmp", "/home", "/etc/hostname", "/etc/os-release", "/etc/issue", "/etc/motd", "/etc/passwd",
		"/etc/group", "/etc/shells", "/etc/fstab", "/etc/profile", "/etc/resolv.conf", "/etc/hosts", "/etc/crontab",
		"/etc/sudoers", "/etc/shadow"]],
	"whoopos-kernel": ["4.20.95", "the kernel, its initrd and the bootloader config", [],
		["/boot/vmwhoopz-4.20.95", "/boot/vmwhoopz", "/boot/initrd.img", "/boot/whoopboot.cfg"]],
	"coreutils": ["9.5", "ls, cp, mv, cat and the other basics", [], ["/bin", "/usr/bin"]],
	"textutils": ["2.3", "grep, sed, sort, wc and friends",
		["head", "tail", "wc", "grep", "egrep", "sed", "sort", "uniq", "seq", "rev", "rot13", "tr", "cut", "tee", "yes", "nl", "tac"], []],
	"procps": ["4.0", "ps, top, kill, free and uptime", ["ps", "kill", "killall", "top", "free", "uptime"], []],
	"sysutils": ["1.2", "uname, date, mount and the other questions",
		["uname", "whoami", "id", "groups", "dmesg", "date", "cal", "hostname", "mount", "umount", "lsblk", "blkid", "lsusb",
		"reboot", "shutdown", "halt", "poweroff", "sudo", "su", "passwd", "env", "printenv", "which", "sleep"], ["/etc/printcap"]],
	"sh": ["2.95", "the shell", ["sh"], []],
	"svc": ["2.1", "the service manager, init and its units",
		["svc", "init", "syslogd", "crond", "netd", "timed", "printd", "screensaverd", "updated"], ["/etc/services.d", "/etc/services.d/*"]],
	"whoopd": ["0.95", "the FPV video receiver (5.8 GHz)", ["whoopd"], ["/etc/whoopd.conf"]],
	"pkg": ["1.7", "this package manager", ["pkg"], ["/var/lib/pkg"]],
	"netutils": ["0.9", "ping, ip, links and friends (offline edition)",
		["ping", "traceroute", "nslookup", "host", "dig", "netstat", "ss", "links", "curl", "wget", "ip", "ifconfig", "arp"], []],
	"man-db": ["2.0", "the manual pages", ["man"], ["/usr/share/man", "/usr/share/man/*"]],
	"whoopfun": ["1.4", "the fortune cookie, the cow and the train",
		["fortune", "cowsay", "sl", "neofetch", "xyzzy"], ["/usr/share/fortunes"]],
	"whoopde": ["95.0", "the desktop: windows, apps and the .desktop registry",
		["open", "games", "2048", "flappy", "worms", "snake", "mines", "blocks", "solitaire", "liquidwar", "sand", "sandtris"],
		["/usr/share/applications", "/usr/share/applications/*"]],
}

## On the WhoopOS 95 CD in the drive, not installed: `pkg install NAME`.
const CD := {
	"hello": ["2.10", "the friendliest program ever written", ["hello"]],
	"cmatrix": ["1.2", "falling green letters, for looking busy", ["cmatrix"]],
	"aquarium": ["0.9", "a fish tank for your terminal", ["aquarium"]],
	"bsdgames": ["2.17", "factor and primes, from the classic collection", ["factor", "primes"]],
}

## A machine with these removed cannot remove anything else.
const ESSENTIAL := ["base-files", "coreutils", "sh", "pkg", "whoopos-kernel", "whoopde", "svc"]

## Fixed pids, so the logs and ps agree.
const PIDS := {"syslogd": 30, "crond": 33, "netd": 40, "timed": 44, "whoopd": 52, "printd": 61,
	"screensaverd": 70, "updated": 74}

## Work per second of uptime, for the INSTRUCTIONS column.
const RATES := {"/sbin/init": 2100, "syslogd": 900, "crond": 120, "netd": 640, "timed": 60, "whoopd": 5200,
	"printd": 15, "screensaverd": 3000, "updated": 10}

const DAEMONS := ["init", "syslogd", "crond", "netd", "timed", "printd", "whoopd", "screensaverd", "updated"]

const LAUNCH := {"2048": "g2048", "flappy": "gflappy", "worms": "gworms", "snake": "gsnake", "mines": "gmines",
	"minesweeper": "gmines", "blocks": "gblocks", "tetris": "gblocks", "solitaire": "gsolitaire", "cards": "gsolitaire",
	"liquid": "gliquid", "liquidwar": "gliquid", "sand": "gsand", "sandtris": "gsetris", "setris": "gsetris",
	"term": "terminal", "shell": "terminal", "editor": "notes", "text": "notes", "log": "logview", "logs": "logview",
	"man": "manual", "help": "manual", "calculator": "calc", "monitor": "sysmon", "top": "sysmon",
	"packages": "pkgman", "pkg": "pkgman", "services": "svcman", "svc": "svcman", "time": "clock",
	"images": "imgview", "pictures": "imgview", "archive": "archman", "disk": "duview", "du": "duview",
	"chars": "charmap", "find": "search", "browser": "files", "filemanager": "files"}


func register(m) -> void:
	for n in ["ps", "kill", "uname", "dmesg", "date", "hostname", "mount", "umount", "sleep", "su", "sh"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/bin/")
	for n in ["killall", "top", "whoami", "id", "groups", "uptime", "free", "cal", "which", "env", "printenv",
			"passwd", "lsusb", "svc", "pkg", "man", "open", "sudo"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/usr/bin/")
	for n in ["reboot", "shutdown", "halt", "poweroff", "lsblk", "blkid"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/sbin/")
	m.add_cmd("init", c_daemon, "/sbin/")
	for d in DAEMONS:
		if d != "init":
			m.add_cmd(d, c_daemon, "/usr/sbin/")


func post_install(m) -> void:
	_boot_services(m)
	_build_pkgdb(m)


# --- services and processes ---------------------------------------------------------

## A unit file's "key: value" fields.
static func unit_fields(text: String) -> Dictionary:
	var d := {}
	for line in text.split("\n"):
		var t = line.strip_edges()
		if t == "" or t.begins_with("#"):
			continue
		var c = t.find(":")
		var e = t.find("=")
		if c < 0 or (e >= 0 and e < c):
			c = e
		if c > 0 and not d.has(t.substr(0, c).strip_edges()):
			d[t.substr(0, c).strip_edges()] = t.substr(c + 1).strip_edges()
	return d


## [[file name, fields], ...] for every unit in /etc/services.d, in order.
static func units(m) -> Array:
	var out: Array = []
	var d = m.lookup("/etc/services.d")
	if d == null or d.k != "d":
		return out
	for nm in m.names(d):
		var n = d.c[nm]
		if not str(nm).ends_with(".svc") or n.k != "f":
			continue
		var f = unit_fields(str(n.d))
		if not f.has("name"):
			f["name"] = nm
		out.append([nm, f])
	return out


static func _find_unit(m, want: String) -> Array:
	for u in units(m):
		if u[1].name == want or u[0] == want or u[0] == want + ".svc":
			return u
	return []


static func _here(f: Dictionary) -> bool:
	return str(f.get("runlevel", "3")).find("3") >= 0


## What init did at boot: start every enabled unit for runlevel 3.
func _boot_services(m) -> void:
	var dead: Dictionary = m.state.get("svc_dead", {})
	var svc := {}
	var next := 80
	for u in units(m):
		var f = u[1]
		var nm = str(f.name)
		var pid = PIDS.get(nm, next)
		if not PIDS.has(nm):
			next += 3
		var rec = {"pid": pid, "up": false, "restarts": 0, "died": "", "exit": 0, "exec": str(f.get("exec", "")),
			"started": false, "by_hand": false}
		if f.get("enabled", "yes") == "yes" and _here(f) and rec.exec != "":
			rec.started = true
			if dead.has(nm):
				rec.died = str(dead[nm])
				rec.exit = 1
			else:
				rec.up = true
		svc[nm] = rec
	m.state["svc"] = svc
	m.state["next_pid"] = 300


static func _svc(m) -> Dictionary:
	if not m.state.has("svc"):
		m.state["svc"] = {}
	return m.state.svc


static func _is_running(m, exec: String) -> bool:
	for k in _svc(m):
		var r = _svc(m)[k]
		if r.up and r.exec == exec:
			return true
	return false


## The process table: [pid, ppid, state, exit, instructions, command].
static func procs(m, self_name := "") -> Array:
	var up = m.uptime_s()
	var rows: Array = [
		[1, 0, "running", 0, int(up * RATES["/sbin/init"]), "/sbin/init"],
		[2, 0, "running", 0, int(up * 310), "[kthreadd]"],
		[3, 2, "running", 0, int(up * 95), "[ksoftirqd]"],
		[4, 2, "running", 0, int(up * 40), "[kswapd]"],
	]
	var svc = _svc(m)
	var ks: Array = svc.keys()
	ks.sort_custom(func(a, b): return svc[a].pid < svc[b].pid)
	for k in ks:
		var r = svc[k]
		if r.up:
			rows.append([r.pid, 1, "running", 0, int(up * RATES.get(k, 50)) + r.restarts * 1000, r.exec])
		elif r.started:
			rows.append([r.pid, 1, "exited", r.exit, 18000 + r.restarts * 400, r.exec])
	rows.append([120, 1, "running", 0, int(up * 30), "/sbin/getty"])
	rows.append([150, 1, "running", 0, int(up * 8800), "/usr/bin/whoopde"])
	rows.append([200, 150, "running", 0, int(up * 400), "/bin/sh"])
	if self_name != "":
		var pid = int(m.state.get("next_pid", 300))
		m.state["next_pid"] = pid + 1
		rows.append([pid, 200, "running", 0, 1800 + pid % 900, self_name])
	return rows


func c_ps(p) -> int:
	p.say("  PID  PPID STATE     EXIT  INSTRUCTIONS  COMMAND")
	for r in procs(p.m, "/bin/ps"):
		p.say("%5d %5d %s%4d %13d  %s" % [r[0], r[1], str(r[2]).rpad(10), r[3], r[4], r[5]])
	return 0


func c_top(p) -> int:
	var rows = procs(p.m, "/usr/bin/top")
	var up = p.m.uptime_s()
	p.say("top - %s up %s,  1 user,  load average: 0.08, 0.03, 0.01" % [_clock(), _updur(up)])
	var run = rows.filter(func(r): return r[2] == "running").size()
	p.say("Tasks: %d total, %d running, %d exited" % [rows.size(), run, rows.size() - run])
	p.say("Mem:  16384k total, 11172k used,  5212k free,  1024k buffers")
	p.say("")
	p.say("  PID USER      %CPU  COMMAND")
	var tot := 0.0
	for r in rows:
		tot += float(r[4]) / maxf(up, 1.0)
	rows.sort_custom(func(a, b): return a[4] > b[4])
	for r in rows.slice(0, 12):
		if r[2] != "running":
			continue
		var cpu = 100.0 * (float(r[4]) / maxf(up, 1.0)) / maxf(tot, 1.0) * 0.12
		var who = "guest" if str(r[5]) in ["/bin/sh", "/usr/bin/top"] else "root"
		p.say("%5d %-8s %5.1f  %s" % [r[0], who, cpu, r[5]])
	p.say("")
	p.say("(one snapshot: run top again, or open sysmon, for another)")
	return 0


func _kill_pid(p, pid: int, sig: int) -> int:
	if pid == 1:
		p.warn("kill: (1): init ignores you, as is its right")
		return 1
	if pid >= 2 and pid <= 4:
		p.warn("kill: (%d): kernel threads do not take orders" % pid)
		return 1
	if pid == 200:
		p.warn("kill: (200): that is the shell you are typing into. Let's not.")
		return 1
	if pid == 150:
		p.warn("kill: (150): the desktop would rather not (and you would lose this window)")
		return 1
	if pid == 120:
		p.warn("kill: (120): getty is guarding the login prompt. It stays.")
		return 1
	var svc = _svc(p.m)
	for k in svc:
		var r = svc[k]
		if r.pid != pid or not r.up:
			continue
		r.up = false
		r.died = "killed by signal %d" % sig
		r.exit = 128 + sig
		r.by_hand = false
		var u = _find_unit(p.m, k)
		var pol = str(u[1].get("restart", "no")) if not u.is_empty() else "no"
		if pol == "always" or (pol == "on-failure" and sig == 9):
			r.up = true
			r.restarts += 1
			r.pid = int(p.m.state.get("next_pid", 300))
			p.m.state["next_pid"] = r.pid + 1
		_log(p.m, "init: %s (pid %d) %s%s" % [k, pid, r.died, "; restarted" if r.up else ""])
		return 0
	p.warn("kill: (%d): no such process" % pid)
	return 1


func c_kill(p) -> int:
	var sig := 15
	var pids: Array = []
	for a in p.args:
		if a == "-l":
			p.say(" 1) HUP   2) INT   3) QUIT   9) KILL  15) TERM  19) STOP")
			return 0
		if a.begins_with("-"):
			var s = a.substr(1).trim_prefix("SIG")
			sig = {"KILL": 9, "TERM": 15, "HUP": 1, "INT": 2, "QUIT": 3, "STOP": 19}.get(s, int(s) if s.is_valid_int() else 15)
			continue
		if not a.is_valid_int():
			p.warn("kill: %s: arguments must be process ids (ps lists them)" % a)
			return 1
		pids.append(int(a))
	if pids.is_empty():
		p.warn("usage: kill [-9] PID ...")
		return 1
	var rc := 0
	for pid in pids:
		rc |= _kill_pid(p, pid, sig)
	return rc


func c_killall(p) -> int:
	var names = p.flags()[1]
	if names.is_empty():
		p.warn("usage: killall NAME")
		return 1
	var rc := 0
	for nm in names:
		var hit := false
		for r in procs(p.m):
			if str(r[5]).get_file() == nm and r[2] == "running":
				hit = true
				rc |= _kill_pid(p, r[0], 15)
		if not hit:
			p.warn("%s: no process found" % nm)
			rc = 1
	return rc


static func _log(m, msg: String) -> void:
	m.write("/var/log/messages", "%s %s %s\n" % [Seed._stamp(m.now()), m.host, msg], true)


func _unit_line(nm: String, state: String, exec: String) -> String:
	return nm.rpad(17) + state.rpad(15) + exec


func c_svc(p) -> int:
	var a = p.args
	var m = p.m
	if a.is_empty():
		var any_dead := false
		var any_odd := false
		p.say("SERVICE          STATE          EXEC")
		for u in units(m):
			var f = u[1]
			var nm = str(f.name)
			var exec = str(f.get("exec", "(none)"))
			var up = _is_running(m, exec)
			var st := ""
			if f.get("enabled", "yes") != "yes":
				st = "disabled, up" if up else "disabled"
				any_odd = any_odd or up
			elif not _here(f):
				st = "not at rl3, up" if up else "not at rl3"
				any_odd = any_odd or up
			elif up:
				st = "running"
			else:
				st = "DEAD"
				any_dead = true
			p.say(_unit_line(nm, st, exec))
		if any_dead or any_odd:
			p.say("")
			if any_dead:
				p.say("DEAD means the unit is enabled and nothing is running it.")
			if any_odd:
				p.say("`, up` means the unit would not start at the next boot and the process is")
				p.say("running anyway. `svc stop <name>` is what stops it now.")
		return 0
	var verb: String = a[0]
	var nm = a[1] if a.size() > 1 else ""
	if verb in ["status", "start", "stop", "restart", "reload", "enable", "disable"] and nm == "":
		p.say("usage: svc %s <name>" % verb)
		return 1
	match verb:
		"status":
			return _svc_status(p, nm)
		"start":
			return _svc_start(p, nm, false)
		"restart":
			var u = _find_unit(m, nm)
			var cname = str(u[1].name) if not u.is_empty() else nm
			var r = _svc(m).get(cname)
			if r == null or not r.started:
				p.say("svc: %s was not started on this boot; starting it." % nm)
			elif r.up:
				r.up = false
			return _svc_start(p, nm, true)
		"stop":
			var u = _find_unit(m, nm)
			var cname = str(u[1].name) if not u.is_empty() else nm
			var en = str(u[1].get("enabled", "yes")) if not u.is_empty() else "yes"
			var r = _svc(m).get(cname)
			if r == null or not r.started:
				p.say("svc: %s: nothing by that name has been started on this boot." % nm)
				return 1
			if not r.up:
				p.say("svc: %s is not running already." % nm)
				return 1
			r.up = false
			r.by_hand = true
			r.died = "stopped by hand"
			r.exit = 0
			_log(m, "svc: %s stopped by %s" % [cname, m.user])
			p.say("svc: %s stopped." % nm)
			if en == "yes":
				p.say("  the unit is untouched, so it starts again at the next")
				p.say("  boot -- `svc disable` is what stops that.")
			else:
				p.say("  the unit is `enabled: no`, so nothing brings it back at")
				p.say("  the next boot either -- `svc enable` is what changes that.")
			return 0
		"reload":
			var u = _find_unit(m, nm)
			var cname = str(u[1].name) if not u.is_empty() else nm
			var r = _svc(m).get(cname)
			if r == null or not r.started:
				p.say("svc: %s: nothing by that name has been started on this boot." % nm)
				return 1
			if not r.up:
				p.say("svc: %s is not running, so there is nothing to reload." % nm)
				p.say("  `svc start %s` starts it." % nm)
				return 1
			p.say("svc: %s reloaded -- it has re-read its configuration." % nm)
			return 0
		"enable", "disable":
			var off = verb == "disable"
			var u = _find_unit(m, nm)
			if u.is_empty():
				p.say("svc: %s: no such unit in /etc/services.d" % nm)
				return 1
			var path = "/etc/services.d/" + u[0]
			var n = m.lookup(path)
			var lines = str(n.d).split("\n")
			var hit := false
			for i in lines.size():
				if lines[i].begins_with("enabled:"):
					lines[i] = "enabled: " + ("no" if off else "yes")
					hit = true
			if not hit:
				lines.insert(maxi(0, lines.size() - 1), "enabled: " + ("no" if off else "yes"))
			m.write(path, "\n".join(lines))
			p.say("svc: %s%s" % [nm, " disabled -- it will not start at the next boot" if off else " enabled -- it will start at the next boot"])
			p.say("(the unit file is a package file: `pkg verify` will now")
			p.say(" report it as CHANGED, which is correct -- you changed it)")
			p.say(("  it is still running now -- `svc stop %s` does that." if off else "  nothing has started yet -- `svc start %s` does that.") % nm)
			return 0
	p.say("svc: unknown command: " + verb)
	p.say("usage: svc                      every unit and its state")
	p.say("       svc status <name>        why THIS one is unhappy")
	p.say("       svc start|stop|restart|reload <name>   now")
	p.say("       svc enable|disable <name>              at the next boot")
	return 1


func _svc_status(p, nm: String) -> int:
	var u = _find_unit(p.m, nm)
	var cname = str(u[1].name) if not u.is_empty() else nm
	var r = _svc(p.m).get(cname)
	if r == null or not r.started:
		p.say("svc: %s: nothing by that name has been started on this boot." % nm)
		p.say("  `svc` lists the units; a unit that is disabled or in")
		p.say("  another runlevel was never started, so there is")
		p.say("  nothing to report about it.")
		return 1
	p.say("service   " + cname)
	p.say("exec      " + str(r.exec))
	p.say("state     " + ("running" if r.up else "not running"))
	p.say("restarts  %d" % r.restarts)
	if r.up:
		p.say("pid       %d" % r.pid)
	else:
		p.say("exit      %d" % r.exit)
	if r.died != "":
		p.say("last said " + str(r.died))
	if not r.up and r.by_hand:
		p.say("")
		p.say("nothing failed: it was stopped from a shell.")
		p.say("  svc start " + cname)
	elif not r.up:
		p.say("")
		p.say("what it said on the way down is in the log:")
		p.say("  grep %s /var/log/messages" % cname)
	return 0


func _svc_start(p, want: String, restarted: bool) -> int:
	var m = p.m
	var u = _find_unit(m, want)
	if u.is_empty():
		p.say("svc: %s: no such unit in /etc/services.d" % want)
		return 1
	var f = u[1]
	var nm = str(f.name)
	var exec = str(f.get("exec", ""))
	if exec == "":
		p.say("svc: %s: the unit has no exec line, so there is nothing to start. That is an invalid unit, not a disabled one." % nm)
		return 1
	var svc = _svc(m)
	var r = svc.get(nm)
	if r == null:
		r = {"pid": 0, "up": false, "restarts": 0, "died": "", "exit": 0, "exec": exec, "started": false, "by_hand": false}
		svc[nm] = r
	if r.up and not restarted:
		p.say("svc: %s is already running -- nothing to do." % nm)
		p.say("  `svc status %s` says since when." % nm)
		return 0
	var bin = m.lookup(exec)
	if bin == null:
		p.say("svc: %s: %s: not found" % [nm, exec])
		r.up = false
		return 1
	if bin.k != "f" or (int(bin.mode) & 73) == 0:
		p.say("svc: %s: %s: present, and not executable" % [nm, exec])
		r.up = false
		return 1
	if not str(bin.d).begins_with(m.ELF):
		p.say("svc: %s: %s: will not load -- it is not a program any more" % [nm, exec])
		r.up = false
		return 1
	r.exec = exec
	r.up = true
	r.started = true
	r.by_hand = false
	r.died = ""
	r.exit = 0
	r.pid = int(m.state.get("next_pid", 300))
	m.state["next_pid"] = r.pid + 1
	if restarted:
		r.restarts += 1
	_log(m, "svc: %s %s (pid %d)" % [nm, "restarted" if restarted else "started", r.pid])
	if restarted:
		p.say("svc: %s restarted -- it has re-read its unit and its config from disk." % nm)
	else:
		p.say("svc: %s started -- %s" % [nm, exec])
	if f.get("enabled", "yes") != "yes":
		p.say("  the unit is still `enabled: no`, so it will not start at the next boot -- `svc enable %s`." % nm)
	elif not _here(f):
		p.say("  the unit's runlevel is %s, so it will not start at the next boot either." % f.get("runlevel", "3"))
	return 0


func c_daemon(p) -> int:
	var nm = str(p.name).get_file()
	if nm == "init":
		p.say("init: already running as pid 1, thank you.")
		p.say("  `svc` is how you talk to it.")
		return 1
	var r = _svc(p.m).get(nm)
	if r != null and r.up:
		p.say("%s: already running (pid %d). `svc status %s` for more." % [nm, r.pid, nm])
		return 1
	p.say("%s: refusing to run in the foreground; `svc start %s` starts it properly." % [nm, nm])
	return 1


# --- packages -----------------------------------------------------------------------

## A file's fingerprint in a manifest. Not a security check: a corruption
## check, like the FNV-1a hash the original used -- and fast, because install()
## fingerprints every packaged file.
static func _hash(s: String) -> String:
	return "%08x%04x" % [s.hash() & 0xffffffff, s.length() & 0xffff]


## One manifest line for a node, or "".
static func _line_of(n, path: String) -> String:
	if n == null:
		return ""
	match str(n.k):
		"d":
			return "dir %s %s" % [Files.oct4(n.mode), path]
		"l":
			return "link %s %s" % [_hash(str(n.to)), path]
	return "%s %s %s" % [Files.oct4(n.mode), _hash(str(n.d)), path]


## The paths a package ships, from its definition and the disk as it is now.
static func _pkg_paths(m, name: String, cmds: Array, specs: Array) -> PackedStringArray:
	var out: PackedStringArray = []
	for s in specs:
		var sp: String = s
		if sp.ends_with("/*"):
			var d = m.lookup(sp.trim_suffix("/*"))
			if d != null and d.k == "d":
				for k in m.names(d):
					if d.c[k].k != "d":
						out.append(sp.trim_suffix("*") + k)
		elif m.lookup(sp, false) != null:
			out.append(sp)
	for c in cmds:
		var w = m.bin_dir(c)
		var bp = (w if w != "" else "/usr/bin/") + c
		if m.lookup(bp, false) != null:
			out.append(bp)
	return out


## Installs a package's database entry and remembers what shipped.
static func _register_pkg(m, name: String, version: String, summary: String, paths: PackedStringArray) -> void:
	var lines: PackedStringArray = []
	var orig: Dictionary = m.state.pkg_orig
	for pth in paths:
		var n = m.lookup(pth, false)
		var l = _line_of(n, pth)
		if l == "":
			continue
		lines.append(l)
		var o = {"k": n.k, "mode": n.mode, "owner": name}
		if n.k == "f":
			o["d"] = n.d
		elif n.k == "l":
			o["to"] = n.to
		orig[pth] = o
	var man = "\n".join(lines) + "\n"
	m.state.pkg_man[name] = man
	m.mkfile("/var/lib/pkg/%s/version" % name, "%s  %s\n" % [version, summary], 420, 0)
	m.mkfile("/var/lib/pkg/%s/files" % name, man, 420, 0)


func _build_pkgdb(m) -> void:
	m.state["pkg_orig"] = {}
	m.state["pkg_man"] = {}
	var claimed := {}
	for pk in PKGS:
		for c in PKGS[pk][2]:
			claimed[c] = pk
	for pk in CD:
		for c in CD[pk][2]:
			claimed[c] = pk
	# The CD's programs exist as commands but are not on the disk until
	# somebody installs them.
	for pk in CD:
		for c in CD[pk][2]:
			var w = m.bin_dir(c)
			m.unlink((w if w != "" else "/usr/bin/") + c)
	var core: Array = []
	for c in m.cmds:
		if not claimed.has(c) and not str(c).begins_with("_"):
			core.append(c)
	for pk in PKGS:
		var d = PKGS[pk]
		var cmds: Array = core if pk == "coreutils" else d[2]
		_register_pkg(m, pk, d[0], d[1], _pkg_paths(m, pk, cmds, d[3]))


static func _installed(m) -> Array:
	var d = m.lookup("/var/lib/pkg")
	if d == null or d.k != "d":
		return []
	return m.names(d)


## The manifest as it is on the disk now: [[mode, hash, path], ...] or null.
static func _manifest(m, name: String) -> Variant:
	var n = m.lookup("/var/lib/pkg/%s/files" % name)
	if n == null or n.k != "f":
		return null
	var out: Array = []
	for line in str(n.d).split("\n"):
		var f = line.strip_edges().split(" ", false)
		if f.size() >= 3 and not f[0].begins_with("#"):
			out.append([f[0], f[1], f[2]])
	return out


static func _finding(p, pkg: String, path: String, what: String) -> void:
	p.say(pkg.rpad(16) + (path.rpad(34) if path.length() < 34 else path + " ") + what)


## Verifies one package. Returns [findings, edited_etc, damaged, cut] or null.
func _verify_one(p, pkg: String) -> Variant:
	var man = _manifest(p.m, pkg)
	if man == null:
		p.say("pkg: %s: no such package (or its manifest is unreadable)" % pkg)
		return null
	var c = [0, 0, 0, 0]
	var orig: Dictionary = p.m.state.get("pkg_orig", {})
	for e in man:
		var mode: String = e[0]
		var fp: String = e[2]
		var l = p.m.lookup(fp, false)
		if mode == "link":
			if l == null or l.k != "l":
				_finding(p, pkg, fp, "MISSING (symlink)")
				c[0] += 1
				c[2] += 1
			elif _hash(str(l.to)) != e[1]:
				_finding(p, pkg, fp, "REPOINTED")
				c[0] += 1
				c[2] += 1
			continue
		var n = p.m.lookup(fp)
		if n == null:
			_finding(p, pkg, fp, "MISSING")
			c[0] += 1
			c[2] += 1
			continue
		if mode == "dir":
			if n.k != "d":
				_finding(p, pkg, fp, "NOT A DIRECTORY")
				c[0] += 1
				c[2] += 1
			elif Files.oct4(n.mode) != e[1]:
				_finding(p, pkg, fp, "MODE")
				p.say("                 mode is %s, package shipped %s" % [Files.oct4(n.mode), e[1]])
				c[0] += 1
				c[2] += 1
			continue
		if n.k != "f":
			_finding(p, pkg, fp, "UNREADABLE")
			c[0] += 1
			c[2] += 1
			continue
		var have: String = n.d
		if _hash(have) != e[1]:
			var o = orig.get(fp)
			var want: String = str(o.d) if o != null and o.k == "f" else ""
			if want.length() > have.length() and want.begins_with(have):
				_finding(p, pkg, fp, "TRUNCATED")
				p.say("                 %d byte(s) of %d are gone from the END; the rest is the shipped file" % [want.length() - have.length(), want.length()])
				c[0] += 1
				c[3] += 1
			else:
				_finding(p, pkg, fp, "CHANGED")
				c[0] += 1
				if fp.begins_with("/etc/"):
					c[1] += 1
				else:
					c[2] += 1
		elif Files.oct4(n.mode) != mode:
			_finding(p, pkg, fp, "MODE")
			p.say("                 mode is %s, package shipped %s" % [Files.oct4(n.mode), mode])
			c[0] += 1
			c[2] += 1
	return c


static func _show_byte(s: String, k: int) -> String:
	if k >= s.length():
		return "end of file"
	var u = s.unicode_at(k)
	if u == 10:
		return "a newline"
	if u == 9:
		return "a tab"
	if u == 32:
		return "a space"
	if u < 32 or u > 126:
		return "byte %03o" % u
	return "'%s'" % s[k]


func _diff_path(p, owner: String, path: String) -> void:
	var o = p.m.state.get("pkg_orig", {}).get(path)
	var n = p.m.lookup(path, false)
	if n != null and n.k == "l":
		p.say("--- %s  is a symlink -> %s" % [path, n.to])
		if p.m.lookup(path) == null:
			p.say("    and the target does not exist: this link is DANGLING")
		if o != null and o.k == "l":
			p.say("+++ shipped as a symlink -> " + str(o.to))
		return
	if o == null or o.k != "f":
		p.say("pkg: %s: cannot fetch the shipped copy" % path)
		return
	n = p.m.lookup(path)
	if n == null or n.k != "f":
		p.say("pkg: %s: cannot read what is installed" % path)
		return
	var want: String = o.d
	var have: String = n.d
	if want.begins_with(p.m.ELF) or have.begins_with(p.m.ELF):
		p.say("--- %s  shipped by %s (%d bytes, binary)" % [path, owner, want.length()])
		p.say("+++ %s  installed now (%d bytes, binary)" % [path, have.length()])
		if want == have:
			p.say("    (identical -- nothing to fix here)")
		elif want.length() == have.length():
			p.say("    same size, contents differ")
		elif have.length() < want.length():
			p.say("    SHORTER than it shipped -- truncated?")
		else:
			p.say("    LONGER than it shipped")
		return
	p.say("--- %s  shipped by %s (%d bytes)" % [path, owner, want.length()])
	p.put(want + ("\n" if want != "" and not want.ends_with("\n") else ""))
	p.say("+++ %s  installed now (%d bytes)" % [path, have.length()])
	p.put(have + ("\n" if have != "" and not have.ends_with("\n") else ""))
	if want == have:
		p.say("    (identical -- nothing to fix here)")
		return
	var lim = mini(want.length(), have.length())
	var k := 0
	while k < lim and want.unicode_at(k) == have.unicode_at(k):
		k += 1
	if k == lim:
		p.say("    the two are identical for the first %d bytes and then one of them stops." % lim)
		if have.length() < want.length():
			p.say("    the installed copy is %d byte(s) SHORT -- it was truncated, not edited." % (want.length() - have.length()))
			if want.length() - have.length() == 1 and want.ends_with("\n"):
				p.say("    what is missing is the trailing newline.")
		else:
			p.say("    the installed copy has %d byte(s) MORE on the end." % (have.length() - want.length()))
		return
	p.say("    first difference at byte %d:" % k)
	p.say("    (line %d)" % (want.substr(0, k).count("\n") + 1))
	p.say("      shipped   has " + _show_byte(want, k))
	p.say("      installed has " + _show_byte(have, k))


static func _owner(m, path: String) -> String:
	for pk in _installed(m):
		var man = _manifest(m, pk)
		if man == null:
			continue
		for e in man:
			if e[2] == path:
				return pk
	return ""


func c_pkg(p) -> int:
	var a = Array(p.args)
	var m = p.m
	if a.is_empty():
		p.say("usage: pkg list|info|verify|diff|reinstall|install|remove|owns|avail")
		p.say("  `man pkg` says what each one does")
		return 1
	var verb: String = a.pop_front()
	match verb:
		"list", "ls":
			for pk in _installed(m):
				var v = m.lookup("/var/lib/pkg/%s/version" % pk)
				p.say(str(pk).rpad(18) + (str(v.d).strip_edges() if v != null and v.k == "f" else ""))
			return 0
		"avail", "search":
			p.say("on the WhoopOS 95 CD (in the drive):")
			for pk in CD:
				var have = m.lookup("/var/lib/pkg/" + pk) != null
				p.say("  %s%s  %s%s" % [pk.rpad(12), CD[pk][0].rpad(6), CD[pk][1], "   [installed]" if have else ""])
			p.say("`pkg install NAME` to install one.")
			return 0
		"info", "show":
			if a.is_empty():
				p.say("usage: pkg info <name>")
				return 1
			var pk = str(a[0])
			var man = _manifest(m, pk)
			if man == null:
				if CD.has(pk):
					p.say("%s %s -- %s" % [pk, CD[pk][0], CD[pk][1]])
					p.say("not installed; it is on the CD: `pkg install %s`" % pk)
					return 0
				p.say("pkg: %s: no such package" % pk)
				return 1
			var v = m.lookup("/var/lib/pkg/%s/version" % pk)
			var vt = str(v.d).strip_edges() if v != null else ""
			p.say("name      " + pk)
			p.say("version   " + vt.get_slice(" ", 0))
			p.say("summary   " + vt.substr(vt.find(" ")).strip_edges() if vt.find(" ") > 0 else "summary   ")
			p.say("files     %d" % man.size())
			for e in man:
				p.say("  " + e[2])
			return 0
		"verify", "check":
			var names = a if not a.is_empty() else _installed(m)
			var tot = [0, 0, 0, 0]
			for pk in names:
				var r = _verify_one(p, str(pk))
				if r == null:
					if a.size() > 0:
						return 1
					continue
				for i in 4:
					tot[i] += r[i]
			if tot[0] == 0:
				p.say("all files match their packages")
				return 0
			p.say("")
			p.say("%d file(s) differ." % tot[0])
			if tot[2] > 0:
				p.say("  %d missing, unreadable, repointed or the wrong mode: that is" % tot[2])
				p.say("  damage rather than somebody's decision, and")
				p.say("  `pkg reinstall <package>` puts those back.")
			if tot[3] > 0:
				p.say("  %d cut short: the shipped file byte for byte, and then it stops." % tot[3])
				p.say("  `pkg reinstall --force <package>` puts the whole file back.")
			if tot[1] > 0:
				p.say("  %d under /etc with CHANGED contents: a reinstall does NOT put" % tot[1])
				p.say("  those back. It keeps a local edit, because the edit may be a")
				p.say("  decision somebody made on purpose. `pkg diff <path>` shows what")
				p.say("  changed; `pkg reinstall --force <package>` overwrites it and")
				p.say("  leaves the old copy beside it as <path>.pkgsave.")
			return 1
		"diff":
			if a.is_empty():
				p.say("usage: pkg diff <path>|<package>")
				return 1
			var what = str(a[0])
			if what.find("/") < 0:
				var man = _manifest(m, what)
				if man == null:
					p.say("pkg: %s: no such package, and not a path either" % what)
					return 1
				var any := false
				for e in man:
					if e[0] == "dir" or e[0] == "link":
						continue
					var n = m.lookup(e[2])
					if n != null and n.k == "f" and _hash(str(n.d)) == e[1]:
						continue
					any = true
					_diff_path(p, what, e[2])
				if not any:
					p.say("pkg: every file in %s matches what was shipped -- nothing to diff" % what)
				return 0
			var path = p.path(what)
			var owner = _owner(m, path)
			if owner == "":
				p.say("pkg: no package owns that path")
				return 1
			_diff_path(p, owner, path)
			return 0
		"owns", "owner", "which":
			if a.is_empty():
				p.say("usage: pkg owns <path>")
				return 1
			var path = p.path(str(a[0]))
			var owner = _owner(m, path)
			if owner != "":
				p.say(owner)
				return 0
			p.say("no package owns that path")
			p.say("")
			p.say("nothing installed this file: somebody made it by hand. That is")
			p.say("what home directories are for.")
			return 1
		"reinstall":
			var force := false
			for x in ["--force", "-f"]:
				if x in a:
					force = true
					a.erase(x)
			if a.is_empty():
				p.say("usage: pkg reinstall [--force] <name>")
				return 1
			return _reinstall(p, str(a[0]), force)
		"install", "add":
			if a.is_empty():
				p.say("usage: pkg install <name>   (`pkg avail` lists the CD)")
				return 1
			return _install(p, str(a[0]))
		"remove", "uninstall", "rm", "del":
			if a.is_empty():
				p.say("usage: pkg remove <name>")
				return 1
			return _remove(p, str(a[0]))
		"update", "upgrade":
			p.say("pkg: the mirror is on the internet, and the valley is not.")
			p.say("  everything here is as new as it is going to get (1995).")
			return 1
	p.say("pkg: unknown command: " + verb)
	return 1


func _reinstall(p, pk: String, force: bool) -> int:
	var m = p.m
	var man_text = m.state.get("pkg_man", {}).get(pk)
	if man_text == null:
		if CD.has(pk) and m.lookup("/var/lib/pkg/" + pk) != null:
			man_text = ""
		else:
			p.say("pkg: %s: no such package" % pk)
			return 1
	var orig: Dictionary = m.state.get("pkg_orig", {})
	var done := 0
	var kept := 0
	var saved := 0
	var failed := 0
	for line in str(man_text).split("\n"):
		var f = line.split(" ", false)
		if f.size() < 3:
			continue
		var fp: String = f[2]
		var o = orig.get(fp)
		if o == null:
			p.say("  cannot fetch " + fp)
			failed += 1
			continue
		var cur = m.lookup(fp, false)
		if o.k == "f" and fp.begins_with("/etc/") and cur != null and cur.k == "f" and str(cur.d) != str(o.d):
			if not force:
				p.say("  keeping locally modified " + fp)
				kept += 1
				continue
			m.write(fp + ".pkgsave", str(cur.d))
			p.say("  saved your %s as %s.pkgsave" % [fp, fp])
			saved += 1
		match str(o.k):
			"d":
				var d = m.mkdir_p(fp)
				d.mode = o.mode
			"l":
				if cur != null:
					m.unlink(fp)
				m.mklink(fp, str(o.to))
			_:
				if cur != null and cur.k != "f":
					m.unlink(fp)
				m.mkdir_p(fp.get_base_dir())
				var why = m.write(fp, str(o.d))
				if why != "":
					p.say("  cannot write " + fp)
					failed += 1
					continue
				m.lookup(fp).mode = o.mode
		done += 1
	m.mkfile("/var/lib/pkg/%s/files" % pk, str(man_text))
	var s = "%s: %d files restored" % [pk, done]
	if kept > 0:
		s += ", %d kept" % kept
	if failed > 0:
		s += ", %d failed" % failed
	p.say(s)
	if saved > 0:
		p.say("  the edited copies are beside the originals as .pkgsave --")
		p.say("  `cat <file>.pkgsave` to see what was there.")
	if kept > 0:
		p.say("  those files were edited on this machine and have been")
		p.say("  left alone. If one of them is the fault, look at it with")
		p.say("  `pkg diff` first, then `pkg reinstall --force %s`." % pk)
	return 0 if failed == 0 else 1


func _install(p, pk: String) -> int:
	var m = p.m
	if m.lookup("/var/lib/pkg/" + pk) != null:
		p.say("pkg: %s is already installed (`pkg reinstall %s` puts it back as shipped)" % [pk, pk])
		return 0
	if not CD.has(pk):
		p.say("pkg: %s: not on the WhoopOS 95 CD, and the valley has no internet to fetch it from." % pk)
		p.say("  `pkg avail` lists what the CD has.")
		return 1
	var d = CD[pk]
	p.say("reading the WhoopOS 95 CD... (whirr, click, whirr)")
	var paths: PackedStringArray = []
	for c in d[2]:
		var w = m.bin_dir(c)
		var bp = (w if w != "" else "/usr/bin/") + c
		m.mkfile(bp, m.ELF + c + "\n" + m._blob(c), 493)
		paths.append(bp)
	_register_pkg(m, pk, d[0], d[1], paths)
	m.lookup("/var/lib/pkg/%s/version" % pk).mt = m.now()
	_log(m, "pkg: installed %s %s" % [pk, d[0]])
	p.say("%s %s: %d files installed" % [pk, d[0], paths.size()])
	p.say("  try: " + " ".join(PackedStringArray(d[2])))
	return 0


func _remove(p, pk: String) -> int:
	var m = p.m
	var man = _manifest(m, pk)
	if man == null:
		p.say("pkg: %s: no such package" % pk)
		return 1
	if pk in ESSENTIAL:
		p.say("pkg: refusing to remove %s: this machine needs it to do anything else" % pk)
		p.say("  (including putting it back)")
		return 1
	var n := 0
	for e in man:
		if e[0] == "dir":
			continue
		if m.lookup(e[2], false) != null and m.unlink(e[2]) == "":
			n += 1
	m.unlink("/var/lib/pkg/" + pk)
	_log(m, "pkg: removed %s" % pk)
	p.say("%s: %d files removed" % [pk, n])
	if not CD.has(pk):
		p.say("  `pkg reinstall %s` brings it back (the shipped copy is kept)" % pk)
	return 0


# --- who and what -------------------------------------------------------------------

func _hostname(m) -> String:
	var n = m.lookup("/etc/hostname")
	if n != null and n.k == "f" and str(n.d).strip_edges() != "":
		return str(n.d).strip_edges()
	return m.host


func c_uname(p) -> int:
	var f = p.flags()[0]
	if f == "":
		f = "s"
	if f.find("a") >= 0:
		f = "snrvmo"
	var parts: PackedStringArray = []
	for c in "snrvmo":
		if f.find(c) < 0:
			continue
		match c:
			"s":
				parts.append("WhoopOS")
			"n":
				parts.append(_hostname(p.m))
			"r":
				parts.append("4.20.95")
			"v":
				parts.append("#1 Tue Dec 5 1995")
			"m":
				parts.append("whoop86")
			"o":
				parts.append("WhoopOS/95")
	p.say(" ".join(parts))
	return 0


func c_hostname(p) -> int:
	if not p.args.is_empty() and not str(p.args[0]).begins_with("-"):
		p.warn("hostname: only root can rename the machine (it is in /etc/hostname)")
		return 1
	p.say(_hostname(p.m))
	return 0


func c_whoami(p) -> int:
	p.say(p.m.user)
	return 0


func c_id(p) -> int:
	var u = p.m.user
	p.say("uid=1000(%s) gid=1000(%s) groups=1000(%s),7(lp),29(audio),42(whoop),44(video),100(users)" % [u, u, u])
	return 0


func c_groups(p) -> int:
	p.say("%s lp audio whoop video users" % p.m.user)
	return 0


func c_dmesg(p) -> int:
	for l in Seed.boot_log_lines(p.m):
		p.say(l)
	var up = p.m.uptime_s()
	p.say("[%12.6f] whoopd: listening on R1 (5658 MHz)" % 9.8)
	p.say("[%12.6f] usb 1-1: whoopd: no signal (is the drone on?)" % minf(up, 61.2))
	return 0


static func _updur(up: float) -> String:
	var mins = int(up / 60.0)
	var h = mins / 60
	if h >= 24:
		return "%d days, %d:%02d" % [h / 24, h % 24, mins % 60]
	return "%d:%02d" % [h, mins % 60]


static func _clock() -> String:
	var d = Time.get_datetime_dict_from_system()
	return "%02d:%02d:%02d" % [d.hour, d.minute, d.second]


func c_uptime(p) -> int:
	p.say(" %s up %s,  1 user,  load average: 0.08, 0.03, 0.01" % [_clock(), _updur(p.m.uptime_s())])
	return 0


func c_free(p) -> int:
	var h = p.flags()[0].find("h") >= 0
	var f = func(k: int) -> String: return ("%dM" % (k / 1024) if k >= 1024 else "%dK" % k) if h else str(k)
	p.say("              total        used        free      shared  buff/cache")
	p.say("Mem:   %12s%12s%12s%12s%12s" % [f.call(16384), f.call(6272), f.call(5212), f.call(512), f.call(4900)])
	p.say("Swap:  %12s%12s%12s" % [f.call(32768), f.call(0), f.call(32768)])
	return 0


# --- power and privilege ------------------------------------------------------------

func c_reboot(p) -> int:
	p.say("reboot: the system is going down for a reboot NOW!")
	p.say("...")
	p.say("...on second thought, no. Everything in /tmp would go, and so would")
	p.say("your place in the game. The power button is on the screen if you mean it.")
	return 1


func c_shutdown(p) -> int:
	p.say("shutdown: to switch the computer off, use the power button on the screen")
	p.say("  (it says goodbye properly; this command would only pull the plug)")
	return 1


func c_halt(p) -> int:
	return c_shutdown(p)


func c_poweroff(p) -> int:
	return c_shutdown(p)


## sudo. Refuses, politely, and writes it down. (A separate function so an
## easter egg can be hung on it.)
func c_sudo(p) -> int:
	var u = p.m.user
	if p.args.is_empty():
		p.warn("usage: sudo COMMAND")
		return 1
	p.say("[sudo] password for %s: " % u)
	p.say("%s is not in the sudoers file.  This incident will be reported." % u)
	var al = p.m.lookup("/var/log/auth.log")
	if al != null and al.k == "f":
		p.m.write("/var/log/auth.log", "%s %s sudo: %s : user NOT in sudoers ; COMMAND=%s\n" % [
			Seed._stamp(p.m.now()), p.m.host, u, " ".join(p.args)], true)
	return 1


func c_su(p) -> int:
	var who = p.args[0] if not p.args.is_empty() and not str(p.args[0]).begins_with("-") else "root"
	if who == p.m.user:
		p.say("su: you are already %s" % who)
		return 0
	p.say("Password: ")
	p.say("su: Authentication failure")
	p.m.write("/var/log/auth.log", "%s %s su: FAILED su for %s by %s\n" % [Seed._stamp(p.m.now()), p.m.host, who, p.m.user], true)
	return 1


func c_passwd(p) -> int:
	p.say("Changing password for %s." % p.m.user)
	p.say("passwd: the %s account has no password, and the owner of this" % p.m.user)
	p.say("computer would like to keep it that way. (Nothing was changed.)")
	return 1


# --- disks and devices --------------------------------------------------------------

func c_mount(p) -> int:
	if not p.args.is_empty():
		p.warn("mount: only root can mount things (and the floppy drive is empty anyway)")
		return 1
	p.say("/dev/hda1 on / type ext2 (rw)")
	p.say("proc on /proc type proc (rw)")
	p.say("tmpfs on /tmp type tmpfs (rw)")
	return 0


func c_umount(p) -> int:
	if p.args.is_empty():
		p.warn("usage: umount DIR")
		return 1
	var at = p.path(p.args[0])
	if at == "/":
		p.warn("umount: /: target is busy (you are standing on it)")
	elif at == "/proc" or at == "/tmp":
		p.warn("umount: %s: target is busy (and only root may)" % at)
	else:
		p.warn("umount: %s: not mounted" % p.args[0])
	return 1


func c_lsblk(p) -> int:
	p.say("NAME   MAJ:MIN   SIZE  TYPE  MOUNTPOINT")
	p.say("hda      3:0      40M  disk")
	p.say("`-hda1   3:1      40M  part  /")
	p.say("hdc     22:0     650M  rom   (WhoopOS 95 install CD -- not mounted)")
	p.say("fd0      2:0     1.4M  disk  (empty)")
	return 0


func c_blkid(p) -> int:
	var u = absi(hash(p.m.host + str(p.m.seed_no)))
	p.say("/dev/hda1: LABEL=\"whoopos\" UUID=\"%08x-0095-4b1d-a7e5-%012x\" TYPE=\"ext2\"" % [u & 0xffffffff, u])
	p.say("/dev/hdc: LABEL=\"WHOOPOS95\" TYPE=\"iso9660\"")
	return 0


func c_lsusb(p) -> int:
	p.say("Bus 001 Device 001: ID 1d6b:0001 root hub")
	p.say("Bus 001 Device 002: ID 5858:0095 WhoopTech 5.8G FPV receiver")
	p.say("Bus 001 Device 003: ID 0e8f:0003 generic gamepad (2 sticks, 4 buttons, 1 crumb)")
	return 0


# --- time ---------------------------------------------------------------------------

const DAYS := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September",
	"October", "November", "December"]


func c_date(p) -> int:
	var t = Time.get_unix_time_from_system()
	var d = Seed.local(int(t))
	var fmt = "%a %b %e %H:%M:%S VLT %Y"
	for a in p.args:
		if a.begins_with("+"):
			fmt = a.substr(1)
	var yday = int((t - Time.get_unix_time_from_datetime_dict({"year": d.year, "month": 1, "day": 1})) / 86400) + 1
	var map = {"Y": "%04d" % d.year, "y": "%02d" % (d.year % 100), "m": "%02d" % d.month, "d": "%02d" % d.day,
		"e": "%2d" % d.day, "H": "%02d" % d.hour, "M": "%02d" % d.minute, "S": "%02d" % d.second,
		"A": DAYS[d.weekday], "a": DAYS[d.weekday].substr(0, 3), "B": MONTHS[d.month - 1],
		"b": MONTHS[d.month - 1].substr(0, 3), "j": "%03d" % yday, "Z": "VLT", "s": str(int(t)),
		"n": "\n", "t": "\t", "%": "%", "F": "%04d-%02d-%02d" % [d.year, d.month, d.day],
		"T": "%02d:%02d:%02d" % [d.hour, d.minute, d.second], "p": "AM" if d.hour < 12 else "PM",
		"I": "%02d" % (12 if d.hour % 12 == 0 else d.hour % 12), "u": str(7 if d.weekday == 0 else d.weekday)}
	var out := ""
	var i := 0
	while i < fmt.length():
		if fmt[i] == "%" and i + 1 < fmt.length():
			out += map.get(fmt[i + 1], "%" + fmt[i + 1])
			i += 2
		else:
			out += fmt[i]
			i += 1
	p.say(out)
	return 0


func c_cal(p) -> int:
	var d = Time.get_datetime_dict_from_system()
	var mon = int(d.month)
	var yr = int(d.year)
	var nums = Array(p.args).filter(func(x): return str(x).is_valid_int())
	if nums.size() >= 2:
		mon = clampi(int(nums[0]), 1, 12)
		yr = clampi(int(nums[1]), 1970, 2999)
	elif nums.size() == 1 and int(nums[0]) <= 12:
		mon = int(nums[0])
	var first = Time.get_datetime_dict_from_unix_time(Time.get_unix_time_from_datetime_dict({"year": yr, "month": mon, "day": 1}))
	var days = [31, 29 if (yr % 4 == 0 and (yr % 100 != 0 or yr % 400 == 0)) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mon - 1]
	var title = "%s %d" % [MONTHS[mon - 1], yr]
	p.say(" ".repeat(maxi(0, (20 - title.length()) / 2)) + title)
	p.say("Su Mo Tu We Th Fr Sa")
	var line = "   ".repeat(int(first.weekday))
	var col = int(first.weekday)
	for day in range(1, days + 1):
		line += "%2d" % day
		col += 1
		if col == 7:
			p.say(line)
			line = ""
			col = 0
		else:
			line += " "
	if line.strip_edges() != "":
		p.say(line.strip_edges(false, true))
	return 0


func c_sleep(p) -> int:
	if p.args.is_empty() or not str(p.args[0]).trim_suffix("s").is_valid_float():
		p.warn("usage: sleep SECONDS")
		return 1
	return 0


# --- the environment ----------------------------------------------------------------

func c_which(p) -> int:
	var rc := 0
	var all = "-a" in p.args
	for nm in p.args:
		if nm.begins_with("-"):
			continue
		var found := false
		for d in str(p.m.env.get("PATH", "/bin:/usr/bin")).split(":", false):
			var pth = p.m.abs_path(nm, d)
			var n = p.m.lookup(pth)
			if n != null and n.k == "f":
				p.say(pth)
				found = true
				if not all:
					break
		if not found:
			rc = 1
	return rc


func c_env(p) -> int:
	var ks: Array = p.m.env.keys()
	ks.sort()
	for k in ks:
		if str(k).is_valid_identifier():
			p.say("%s=%s" % [k, p.m.env[k]])
	return 0


func c_printenv(p) -> int:
	if p.args.is_empty():
		return c_env(p)
	var rc := 0
	for k in p.args:
		if p.m.env.has(k):
			p.say(str(p.m.env[k]))
		else:
			rc = 1
	return rc


## sh -c "line" / sh script.sh: a shell inside the shell.
func c_sh(p) -> int:
	var shell = p.m._sh
	if shell == null:
		return 1
	var Io = shell.Io
	var io = Io.new()
	io.input = p.input
	io.piped = p.piped
	var st := 0
	if p.args.size() >= 2 and p.args[0] == "-c":
		st = shell.run_text(p.args[1], io)
	elif p.args.size() >= 1 and not str(p.args[0]).begins_with("-"):
		st = shell.run_script(p.path(p.args[0]), p.args.slice(1), io)
	elif p.piped:
		st = shell.run_text(p.input, io)
	else:
		p.say("sh: you are already in it. (`sh -c 'cmd'` or `sh script.sh`)")
		return 0
	p.put(io.out)
	p.err += io.err
	return st


# --- man and open -------------------------------------------------------------------

func c_man(p) -> int:
	var a = Array(p.args).filter(func(x): return not str(x).is_valid_int())
	if a.is_empty():
		p.say("What manual page do you want?")
		p.say("Try: man intro")
		return 1
	if a[0] == "-k" or a[0] == "apropos":
		if a.size() < 2:
			p.warn("usage: man -k WORD")
			return 1
		var w = str(a[1]).to_lower()
		var d = p.m.lookup("/usr/share/man")
		var hits := 0
		if d != null and d.k == "d":
			for nm in p.m.names(d):
				var f = d.c[nm]
				if f.k != "f":
					continue
				var t = str(f.d)
				if str(nm).to_lower().find(w) >= 0 or t.to_lower().find(w) >= 0:
					var body = t.split("\n")
					var usage = body[2].strip_edges() if body.size() > 2 else ""
					p.say("%s - %s" % [str(nm).rpad(12), usage])
					hits += 1
		if hits == 0:
			p.say("%s: nothing appropriate." % a[1])
			return 1
		return 0
	var rc := 0
	for nm in a:
		var n = p.m.lookup("/usr/share/man/" + str(nm))
		if n == null or n.k != "f":
			p.say("No manual entry for %s" % nm)
			if p.m.cmds.has(nm) or nm in ["cd", "pwd", "export", "alias", "history", "exit", "source", "read", "set", "unset", "clear", "type"]:
				p.say("  (%s is part of the shell: `man sh`)" % nm if not p.m.cmds.has(nm) else "  (the page is missing: `pkg reinstall man-db` puts it back)")
			rc = 1
			continue
		p.put(str(n.d))
	return rc


func c_open(p) -> int:
	var m = p.m
	if p.args.is_empty():
		p.say("usage: open <application>")
		p.say("")
		p.say("installed applications:")
		for row in m.de_apps().split("\n", false):
			var f = row.split("\t")
			p.say("  %s%s" % [f[0].rpad(12), f[1] if f.size() > 1 else ""])
		return 1
	var want: String = p.args[0]
	var key = want.to_lower().trim_suffix(".desktop")
	var reg = "/usr/share/applications/"
	if m.lookup(reg + key + ".desktop") == null:
		if LAUNCH.has(key):
			key = LAUNCH[key]
		elif m.lookup(reg + "g" + key + ".desktop") != null:
			key = "g" + key
		else:
			# `open somefile`: text goes to Notes' editor, pictures to the viewer.
			var n = m.lookup(p.path(want))
			if n != null and n.k == "d":
				key = "files"
			elif n != null and n.k == "f":
				key = "imgview" if want.ends_with(".art") else "notes"
	var path = reg + key + ".desktop"
	var e = m.lookup(path)
	if e == null or e.k != "f":
		p.say("open: no application called " + want)
		p.say("  `open` with no argument lists what is installed.")
		return 1
	if str(e.d).find("\nExec=") < 0:
		p.say("open: %s has no Exec line -- the entry is damaged." % path)
		p.say("  `pkg verify whoopde` will say whether it was shipped that way.")
		return 1
	m.request_app(key)
	p.say("open: asked the desktop for " + key)
	return 0
