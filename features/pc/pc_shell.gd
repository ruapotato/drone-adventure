extends RefCounted
## The shell behind the house computers' terminal (features/pc): a small
## pretend Unix with an in-memory filesystem. Nothing here touches the real
## disk, the network or the save: the "filesystem" is a Dictionary that lives
## as long as the game session (pc_station.gd keeps one shell for every
## computer in town, so a high score set in one house shows up in the next).
##
## In the spirit of the shell in Tux Rocket Science / NOMINAL by the same
## author, which runs a real emulated machine; this one only has to be fun.
##
##   var sh = PcShell.new("maple-st")
##   var r = sh.run("ls -l")       # {"out": String, "action": ""}
## action: "" | "clear" | "exit" | "launch:<app>" (the desktop opens the app).
## The games keep their best scores through sh_on(0, cmd) (the same call the
## Tux Rocket Science games used to talk to their machine).

const APPS := {"snake": "snake", "2048": "2048", "flappy": "flappy"}
const COMMANDS := ["help", "ls", "cd", "pwd", "cat", "echo", "clear", "whoami", "hostname", "uname", "date", "uptime",
	"fortune", "cowsay", "sl", "neofetch", "mkdir", "touch", "rm", "history", "sudo", "exit", "snake", "2048",
	"flappy", "ping", "tree", "hack", "man", "games"]

const FORTUNES := [
	"A drone in the hand is worth two in the tree.",
	"You will find a crystal where you least expect it. Probably behind a sofa.",
	"Never fly faster than your guardian angel can follow.",
	"The cake is in the fridge. The fridge is in the kitchen. The drone is in the kitchen.",
	"Today is a good day to land gently.",
	"Battery low? So is everyone's.",
	"There is no cloud. It is just someone else's computer. This one, actually.",
	"Error 404: fortune not found. Try again.",
	"Whoever left the window open: thank you, signed, the drone.",
	"Every expert pilot was once a crash on a lawn.",
]

var host := "home-pc"
var user := "guest"
var cwd := "/home/guest"
var fs := {}
var history: PackedStringArray = []
var started_msec := 0


func _init(hostname := "home-pc") -> void:
	host = hostname
	started_msec = Time.get_ticks_msec()
	fs = {"/": {"bin": {}, "etc": {}, "home": {}, "tmp": {}, "usr": {"games": {}}}}
	var root: Dictionary = fs["/"]
	for c in COMMANDS:
		root.bin[c] = "#!/bin/whoop\n# binary file (%s)\n" % c
	root.etc["motd"] = "Welcome to WhoopOS. Be kind to your drone.\n"
	root.etc["hostname"] = host + "\n"
	root.etc["passwd"] = "root:x:0:0:root:/root:/bin/sh\nguest:x:1000:1000:Guest:/home/guest:/bin/sh\n"
	for g in APPS:
		root.usr.games[g] = "#!/bin/whoop\n# a game. type its name to play.\n"
	root.home["guest"] = {
		"readme.txt": "Hi! This is the family computer.\n\nThe games are on the desktop, or type their names here:\n  snake   2048   flappy\n\nType 'help' for everything else.\nPlease do not shoot the monitor. Again.\n",
		"todo.txt": "- buy milk\n- fix the screen door (the drone keeps getting in)\n- find out what that humming noise is\n- beat my flappy score\n",
		"passwords.txt": "hunter2\n\n(just kidding. it's not hunter2.)\n",
		"notes": {
			"drone_sightings.txt": "Mon: a little drone flew past the kitchen window.\nTue: it came IN the kitchen window.\nWed: the cups are all broken.\nThu: I think it likes the cookies.\n",
			"recipes.txt": "Grandma's crystal cookies\n  2 cups flour\n  1 cup sugar\n  a pinch of sparkle (optional, not edible)\n",
		},
		"pictures": {"cat.jpg": "[a blurry photo of a cat asleep on a warm router]\n", "sunset.png": "[the valley at sunset, a drone-shaped smudge in the corner]\n"},
		".hidden": "You found the hidden file. Have a cookie: (o)\n",
	}


# --- Paths ----------------------------------------------------------------------------

func _abs(p: String) -> String:
	if p == "" or p == "~":
		return "/home/" + user
	if p.begins_with("~/"):
		p = "/home/" + user + p.substr(1)
	var parts: Array = []
	var full = p if p.begins_with("/") else cwd + "/" + p
	for s in full.split("/", false):
		if s == "." or s == "":
			continue
		if s == "..":
			if not parts.is_empty():
				parts.pop_back()
			continue
		parts.append(s)
	return "/" + "/".join(parts)


func _node(path: String):
	var n = fs["/"]
	for s in path.split("/", false):
		if not (n is Dictionary) or not n.has(s):
			return null
		n = n[s]
	return n


func _parent_and_name(path: String) -> Array:
	var i = path.rfind("/")
	var parent = path.substr(0, i) if i > 0 else "/"
	return [_node(parent), path.substr(i + 1)]


func prompt() -> String:
	var shown = cwd
	if shown.begins_with("/home/" + user):
		shown = "~" + shown.substr(("/home/" + user).length())
	return "%s@%s:%s$ " % [user, host, shown]


## The games' high scores: `cat` and `echo "N" > file` are all they use.
func sh_on(_which: int, cmd: String) -> String:
	return run(cmd, false).out


# --- Running a line -------------------------------------------------------------------

func run(line: String, remember := true) -> Dictionary:
	line = line.strip_edges()
	if line == "":
		return {"out": "", "action": ""}
	if remember:
		history.append(line)
	# Redirection: cmd > file  /  cmd >> file
	var redirect := ""
	var append := false
	var gt = line.find(">")
	if gt >= 0:
		append = line.substr(gt, 2) == ">>"
		redirect = line.substr(gt + (2 if append else 1)).strip_edges()
		line = line.substr(0, gt).strip_edges()
	var args := _split(line)
	if args.is_empty():
		return {"out": "", "action": ""}
	var cmd: String = args[0]
	args.remove_at(0)
	var r := _exec(cmd, args)
	if redirect != "":
		var path = _abs(redirect)
		var pn = _parent_and_name(path)
		if not (pn[0] is Dictionary) or pn[1] == "":
			r.out = "sh: %s: No such file or directory" % redirect
		elif pn[0].get(pn[1]) is Dictionary:
			r.out = "sh: %s: Is a directory" % redirect
		else:
			var text: String = r.out + ("\n" if r.out != "" and not r.out.ends_with("\n") else "")
			pn[0][pn[1]] = (str(pn[0].get(pn[1], "")) + text) if append else text
			r.out = ""
	return r


func _split(line: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var cur := ""
	var q := ""
	for ch in line:
		if q != "":
			if ch == q:
				q = ""
			else:
				cur += ch
		elif ch == "\"" or ch == "'":
			q = ch
		elif ch == " " or ch == "\t":
			if cur != "":
				out.append(cur)
				cur = ""
		else:
			cur += ch
	if cur != "":
		out.append(cur)
	return out


func _ok(s: String) -> Dictionary:
	return {"out": s, "action": ""}


func _exec(cmd: String, a: PackedStringArray) -> Dictionary:
	match cmd:
		"help":
			return _ok("WhoopOS shell. Commands:\n" +
				"  ls cd pwd cat echo tree mkdir touch rm clear history\n" +
				"  whoami hostname uname date uptime neofetch man\n" +
				"  fortune cowsay sl ping hack sudo games exit\n" +
				"  snake 2048 flappy      (play a game)\n" +
				"Try: cat readme.txt   cowsay hello   ls -a")
		"ls":
			return _ls(a)
		"cd":
			var p = _abs(a[0] if a.size() > 0 else "~")
			if not (_node(p) is Dictionary):
				return _ok("cd: %s: No such directory" % (a[0] if a.size() > 0 else "~"))
			cwd = p
			return _ok("")
		"pwd":
			return _ok(cwd)
		"cat":
			if a.is_empty():
				return _ok("cat: what should I read? try: cat readme.txt")
			var outs: PackedStringArray = []
			for f in a:
				var n = _node(_abs(f))
				if n == null:
					outs.append("cat: %s: No such file" % f)
				elif n is Dictionary:
					outs.append("cat: %s: Is a directory" % f)
				else:
					outs.append(str(n).trim_suffix("\n"))
			return _ok("\n".join(outs))
		"echo":
			return _ok(" ".join(a))
		"clear":
			return {"out": "", "action": "clear"}
		"whoami":
			return _ok(user)
		"hostname":
			return _ok(host)
		"uname":
			return _ok("WhoopOS %s 2.6.95-whoop #1 SMP x86_64 (65mm)" % host if a.has("-a") else "WhoopOS")
		"date":
			return _ok(Time.get_datetime_string_from_system(false, true))
		"uptime":
			var s = (Time.get_ticks_msec() - started_msec) / 1000
			return _ok("up %d min %d s, 1 user, load average: 0.01 (the cat is asleep on the router)" % [s / 60, s % 60])
		"fortune":
			return _ok(FORTUNES[randi() % FORTUNES.size()])
		"cowsay":
			return _ok(_cowsay(" ".join(a) if a.size() > 0 else "moo"))
		"sl":
			return _ok(_train())
		"neofetch":
			return _ok(_neofetch())
		"mkdir", "touch":
			if a.is_empty():
				return _ok("%s: missing operand" % cmd)
			for f in a:
				var pn = _parent_and_name(_abs(f))
				if not (pn[0] is Dictionary) or pn[1] == "":
					return _ok("%s: cannot create %s" % [cmd, f])
				if not pn[0].has(pn[1]):
					pn[0][pn[1]] = {} if cmd == "mkdir" else ""
			return _ok("")
		"rm":
			return _rm(a)
		"history":
			var lines: PackedStringArray = []
			for i in history.size():
				lines.append("%4d  %s" % [i + 1, history[i]])
			return _ok("\n".join(lines))
		"sudo":
			if a.is_empty():
				return _ok("usage: sudo <command>")
			if a[0] == "make" and a.has("sandwich"):
				return _ok("Okay.")
			return _ok("guest is not in the sudoers file. This incident will be reported.\n(to the cat.)")
		"exit", "logout", "shutdown", "poweroff":
			return {"out": "logout", "action": "exit"}
		"snake", "2048", "flappy":
			return {"out": "starting %s..." % cmd, "action": "launch:" + cmd}
		"games":
			return _ok("snake    eat the dots, don't eat yourself\n2048     slide the tiles, make 2048\nflappy   fly a whoop through the pipes")
		"ping":
			var h = a[a.size() - 1] if a.size() > 0 else "localhost"
			var lines: PackedStringArray = ["PING %s: 56 data bytes" % h]
			for i in 4:
				lines.append("64 bytes from %s: icmp_seq=%d time=%.1f ms" % [h, i, randf_range(8.0, 40.0)])
			lines.append("--- %s ping statistics: 4 sent, 4 received, 0%% packet loss ---" % h)
			return _ok("\n".join(lines))
		"tree":
			var p = _abs(a[0] if a.size() > 0 else ".")
			var n = _node(p)
			if not (n is Dictionary):
				return _ok("tree: %s: not a directory" % p)
			var lines: PackedStringArray = [p]
			_tree(n, "", lines)
			return _ok("\n".join(lines))
		"hack":
			return _ok("ACCESSING MAINFRAME...\n[##########] 100%\nACCESS GRANTED.\nYou are now in control of: one (1) family computer.\nIt was already yours.")
		"man":
			if a.is_empty():
				return _ok("What manual page do you want?")
			return _ok("%s(1)    WhoopOS Manual\n\n    %s does what it says. Usually.\n    See also: help" % [a[0].to_upper(), a[0]])
	return _ok("%s: command not found (try 'help')" % cmd)


func _ls(a: PackedStringArray) -> Dictionary:
	var show_all = false
	var long = false
	var target = "."
	for x in a:
		if x.begins_with("-"):
			show_all = show_all or x.contains("a")
			long = long or x.contains("l")
		else:
			target = x
	var n = _node(_abs(target))
	if n == null:
		return _ok("ls: %s: No such file or directory" % target)
	if not (n is Dictionary):
		return _ok(target)
	var names: Array = n.keys()
	names.sort()
	var out: PackedStringArray = []
	for k in names:
		if str(k).begins_with(".") and not show_all:
			continue
		var is_dir = n[k] is Dictionary
		if long:
			out.append("%s  guest  %6d  %s" % ["drwxr-xr-x" if is_dir else "-rw-r--r--", 4096 if is_dir else str(n[k]).length(), str(k) + ("/" if is_dir else "")])
		else:
			out.append(str(k) + ("/" if is_dir else ""))
	return _ok("\n".join(out) if long else "  ".join(out))


func _rm(a: PackedStringArray) -> Dictionary:
	var recursive = false
	var files: Array = []
	for x in a:
		if x.begins_with("-"):
			recursive = recursive or x.contains("r")
		else:
			files.append(x)
	if files.is_empty():
		return _ok("rm: missing operand")
	for f in files:
		var p = _abs(f)
		if p == "/":
			return _ok("rm: it is dangerous to operate recursively on '/'\nrm: (also, the drone needs this computer for snake.)")
		var pn = _parent_and_name(p)
		if not (pn[0] is Dictionary) or not pn[0].has(pn[1]):
			return _ok("rm: %s: No such file" % f)
		if pn[0][pn[1]] is Dictionary and not recursive:
			return _ok("rm: %s: is a directory (use rm -r)" % f)
		pn[0].erase(pn[1])
	return _ok("")


func _tree(n: Dictionary, pre: String, lines: PackedStringArray) -> void:
	var names: Array = n.keys()
	names.sort()
	names = names.filter(func(k): return not str(k).begins_with("."))
	for i in names.size():
		var last = i == names.size() - 1
		lines.append(pre + ("`-- " if last else "|-- ") + str(names[i]))
		if n[names[i]] is Dictionary:
			_tree(n[names[i]], pre + ("    " if last else "|   "), lines)


func _cowsay(msg: String) -> String:
	msg = msg.substr(0, 40)
	var bar = "-".repeat(msg.length() + 2)
	return " %s\n< %s >\n %s\n        \\   ^__^\n         \\  (oo)\\_______\n            (__)\\       )\\/\\\n                ||----w |\n                ||     ||" % [bar, msg, bar]


func _train() -> String:
	return "      ====        ________                ___________\n  _D _|  |_______/        \\__I_I_____===__|_________|\n   |(_)---  |   H\\________/ |   |        =|___ ___|  \n   /     |  |   H  |  |     |   |         ||_| |_||  \n  |      |  |   H  |__--------------------| [___] |  \n  | ________|___H__/__|_____/[][]~\\_______|       |  \n  |/ |   |-----------I_____I [][] []  D   |=======|__\n(choo choo. you meant 'ls'.)"


func _neofetch() -> String:
	var s = (Time.get_ticks_msec() - started_msec) / 60000
	return ("    __  __      guest@%s\n   (  \\/  )     ------------\n  __\\    /__    OS: WhoopOS 95\n (__  ()  __)   Host: family computer\n    /    \\      Kernel: 2.6.95-whoop\n   (__/\\__)     Uptime: %d min\n                Shell: whoop-sh\n                CPU: 1 hamster @ 3 Hz\n                Memory: 640K (enough)") % [host, s]


## Tab completion: command names for the first word, paths after that.
func complete(line: String) -> String:
	var parts = line.split(" ")
	var word: String = parts[parts.size() - 1]
	var cands: Array = []
	if parts.size() == 1:
		for c in COMMANDS:
			if c.begins_with(word):
				cands.append(c)
	else:
		var slash = word.rfind("/")
		var dir_part = word.substr(0, slash + 1)
		var base = word.substr(slash + 1)
		var n = _node(_abs(dir_part if dir_part != "" else "."))
		if n is Dictionary:
			for k in n.keys():
				if str(k).begins_with(base) and (base.begins_with(".") or not str(k).begins_with(".")):
					cands.append(dir_part + str(k) + ("/" if n[k] is Dictionary else ""))
	if cands.size() != 1:
		return line
	parts[parts.size() - 1] = cands[0]
	var out = " ".join(parts)
	return out if out.ends_with("/") else out + " "
