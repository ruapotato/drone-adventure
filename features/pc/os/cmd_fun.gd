# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cmd_fun.gd -- the WhoopOS toys: fortune cowsay sl neofetch games xyzzy, a
# launcher per desktop game (/usr/games/snake opens Snake), and the CD's
# extras (hello cmatrix aquarium factor primes -- `pkg install` them first).
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure: fortune, cowsay and sl were os/guest/fortune.c, cowsay.c and
# sl.c. cowsay measures its balloon the same way (wrap at 40, box as wide as
# the longest line); the drone is new.

extends RefCounted

## The desktop games: [command, desktop key, what it is].
const GAMES := [
	["2048", "g2048", "slide the tiles, make 2048"],
	["flappy", "gflappy", "do not hit the pipes"],
	["worms", "gworms", "two worms, one hill (two players)"],
	["snake", "gsnake", "do not eat yourself"],
	["mines", "gmines", "minesweeper; the first click is always safe"],
	["blocks", "gblocks", "seven shapes, one well"],
	["solitaire", "gsolitaire", "Klondike, draw one or three"],
	["liquidwar", "gliquid", "three hundred fighters follow your cursor"],
	["sand", "gsand", "falling sand: twelve materials, one density table"],
	["sandtris", "gsetris", "pieces dissolve; bridge a colour wall to wall"],
]

const WRAP := 40


func register(m) -> void:
	for n in ["fortune", "cowsay", "sl", "games", "xyzzy", "cmatrix", "aquarium", "factor", "primes"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/usr/games/")
	m.add_cmd("neofetch", c_neofetch, "/usr/bin/")
	m.add_cmd("hello", c_hello, "/usr/bin/")
	for g in GAMES:
		m.add_cmd(g[0], c_launch, "/usr/games/")


func c_launch(p) -> int:
	var nm = str(p.name).get_file()
	for g in GAMES:
		if g[0] == nm:
			if p.m.lookup("/usr/share/applications/%s.desktop" % g[1]) == null:
				p.say("%s: the desktop does not know %s any more (`pkg reinstall whoopde`)" % [nm, g[1]])
				return 1
			p.m.request_app(g[1])
			p.say("%s: opening on the desktop (same as `open %s`)" % [nm, g[1]])
			return 0
	return 1


func c_games(p) -> int:
	p.say("GAMES on this machine -- type the name, or `open` the key:")
	p.say("")
	for g in GAMES:
		var have = p.m.lookup("/usr/share/applications/%s.desktop" % g[1]) != null
		p.say("  %s%s%s" % [g[0].rpad(11), ("open " + g[1]).rpad(18), g[2] if have else "(missing from the desktop)"])
	p.say("")
	p.say("in the terminal:  fortune   cowsay   sl   neofetch")
	p.say("on the CD:        pkg avail   (hello, cmatrix, aquarium, bsdgames)")
	p.say("high scores live in your home directory as dotfiles: ls -a ~")
	return 0


# --- fortune ------------------------------------------------------------------------

static func fortunes(text: String) -> PackedStringArray:
	var out: PackedStringArray = []
	if text.find("\n%\n") >= 0 or text.begins_with("%\n"):
		for e in text.split("\n%"):
			var t = e.strip_edges()
			if t != "" and t != "%":
				out.append(t.trim_prefix("%").strip_edges())
		return out
	var cur := ""
	for line in text.split("\n"):
		if line.begins_with("#") or line.strip_edges() == "":
			continue
		if line.begins_with(" ") and cur != "":
			cur += "\n" + line
			continue
		if cur != "":
			out.append(cur)
		cur = line
	if cur != "":
		out.append(cur)
	return out


func c_fortune(p) -> int:
	var path = p.path(p.args[0]) if not p.args.is_empty() else "/usr/share/fortunes"
	var n = p.m.lookup(path)
	if n == null or n.k != "f":
		p.say("fortune: %s: no fortunes there (it is a file of sayings separated by % lines)" % path)
		return 1
	var all = fortunes(str(n.d))
	if all.is_empty():
		p.say("fortune: %s has no fortunes in it. That is a fortune of a kind." % path)
		return 1
	p.say(all[p.m.rng().randi() % all.size()])
	return 0


# --- cowsay -------------------------------------------------------------------------

const COWS := {
	"cow": "        \\   ^__^\n         \\  (oo)\\_______\n            (__)\\       )\\/\\\n                ||----w |\n                ||     ||\n",
	"tux": "   \\\n    \\   .--.\n       |o_o |\n       |:_/ |\n      //   \\ \\\n     (|     | )\n    /'\\_   _/`\\\n    \\___)=(___/\n",
	"drone": "     \\\n      \\    .-.           .-.\n          ( X )---------( X )\n           '-'\\  _____  /'-'\n               |[o___o]|\n           .-./ '-----' \\.-.\n          ( X )---------( X )\n           '-'           '-'\n",
	"dragon": "      \\                 / \\  //\\\n       \\    |\\___/|    /   \\//  \\\\\n            /0  0  \\__/    //  | \\ \\\n           /     /  \\/_/  //   |  \\  \\\n           @_^_@'/   \\/_ //    |   \\   \\\n           //_^_/     \\/_//    |    \\   |\n        ( //) |         \\//    |     \\  |\n      (/ /) _|_ /   )   //     |      \\  \\\n    (// /) '/,_ _ _/  ( ; -.   |     _ _\\.-~\n",
	"daemon": "   \\         ,        ,\n    \\       /(        )`\n            \\ \\___   / |\n            /- _  `-/  '\n           (/\\/ \\ \\   /\\\n           / /   | `    \\\n           O O   ) /    |\n           `-^--'`<     '\n          (_.)  _  )   /\n           `.___/`    /\n",
}


static func balloon(text: String) -> String:
	var t = text.replace("\n", " ").replace("\t", " ").replace("\r", " ").strip_edges()
	if t == "":
		t = "moo"
	var lines: PackedStringArray = []
	var cur := ""
	for w in t.split(" ", false):
		while w.length() > WRAP:
			if cur != "":
				lines.append(cur)
				cur = ""
			lines.append(w.substr(0, WRAP))
			w = w.substr(WRAP)
		if cur != "" and cur.length() + 1 + w.length() > WRAP:
			lines.append(cur)
			cur = ""
		cur = w if cur == "" else cur + " " + w
		if lines.size() > 24:
			break
	if cur != "":
		lines.append(cur)
	var width := 0
	for l in lines:
		width = maxi(width, l.length())
	var s = " " + "_".repeat(width + 2) + "\n"
	if lines.size() == 1:
		s += "< " + lines[0].rpad(width) + " >\n"
	else:
		for i in lines.size():
			var l = "/" if i == 0 else ("\\" if i == lines.size() - 1 else "|")
			var r = "\\" if i == 0 else ("/" if i == lines.size() - 1 else "|")
			s += l + " " + lines[i].rpad(width) + " " + r + "\n"
	s += " " + "-".repeat(width + 2) + "\n"
	return s


func c_cowsay(p) -> int:
	var face := "cow"
	var words: PackedStringArray = []
	var i := 0
	while i < p.args.size():
		var a: String = p.args[i]
		if a == "-l":
			p.say("cows: " + " ".join(PackedStringArray(COWS.keys())))
			return 0
		if a == "-f" and i + 1 < p.args.size():
			face = p.args[i + 1]
			i += 2
			continue
		if a.begins_with("-f") and a.length() > 2:
			face = a.substr(2)
		elif a.begins_with("-") and words.is_empty() and a.length() > 1:
			pass
		else:
			words.append(a)
		i += 1
	var text = " ".join(words) if not words.is_empty() else p.input
	p.put(balloon(text))
	p.put(COWS.get(face, COWS.cow))
	return 0


# --- the rest -----------------------------------------------------------------------

const TRAIN := "                          (  ) (@@) ( )  (@)  ()    @@    O     @     O     @      O\n                      (@@@)\n                  (    )\n               (@@@@)\n             (   )\n      ====        ________                ___________\n  _D _|  |_______/        \\__I_I_____===__|_________|\n   |(_)---  |   H\\________/ |   |        =|___ ___|      _________________\n   /     |  |   H  |  |     |   |         ||_| |_||     _|                \\_____A\n  |      |  |   H  |__--------------------| [___] |   =|                        |\n  | ________|___H__/__|_____/[][]~\\_______|       |   -|                        |\n  |/ |   |-----------I_____I [][] []  D   |=======|____|________________________|_\n__/ =| o |=-~~\\  /~~\\  /~~\\  /~~\\ ____Y___________|__|__________________________|_\n |/-=|___|=    ||    ||    ||    |_____/~\\___/          |_D__D__D_|  |_D__D__D_|\n  \\_/      \\__/  \\__/  \\__/  \\__/      \\_/               \\_/   \\_/    \\_/   \\_/\n\n     you typed sl. ls is one key to the left, and it is in a hurry too.\n"


func c_sl(p) -> int:
	p.put(TRAIN)
	return 0


const LOGO := [
	"      .-.         .-.     ",
	"     ( W )-------( W )    ",
	"      '-'\\       /'-'     ",
	"          |[===]|         ",
	"      .-./       \\.-.     ",
	"     ( O )-------( S )    ",
	"      '-'         '-'     ",
	"        W H O O P O S     ",
	"            9 5           ",
]


func c_neofetch(p) -> int:
	var m = p.m
	var up = m.uptime_s()
	var mins = int(up / 60.0)
	var pk = m.lookup("/var/lib/pkg")
	var info := [
		"%s@%s" % [m.user, m.host],
		"-".repeat(m.user.length() + m.host.length() + 1),
		"OS: WhoopOS 95 (Tiny Whoop)",
		"Kernel: 4.20.95",
		"Uptime: %d hours, %d mins" % [mins / 60, mins % 60],
		"Packages: %d (pkg)" % (pk.c.size() if pk != null and pk.k == "d" else 0),
		"Shell: sh 2.95",
		"DE: WhoopDE 95",
		"CPU: WhoopCore 95 @ 133 MHz",
		"Memory: 6272K / 16384K",
		"Drone: tiny whoop, 65mm, 1S",
	]
	for i in maxi(LOGO.size(), info.size()):
		var l = LOGO[i] if i < LOGO.size() else " ".repeat(LOGO[0].length())
		var r = info[i] if i < info.size() else ""
		p.say((l + " " + r).strip_edges(false, true))
	return 0


func c_xyzzy(p) -> int:
	p.say("Nothing happens.")
	return 0


func c_hello(p) -> int:
	p.say("Hello, world!")
	return 0


func c_cmatrix(p) -> int:
	var r = RandomNumberGenerator.new()
	r.seed = p.m.seed_no + 7
	var glyphs = "0123456789+*=<>:;|#$%&WHOOPwhoop"
	for y in 14:
		var line := ""
		for x in 60:
			line += glyphs[r.randi() % glyphs.length()] if r.randf() < 0.35 else " "
		p.say(line.strip_edges(false, true))
	p.say("")
	p.say("(the matrix has paused to let you read it)")
	return 0


func c_aquarium(p) -> int:
	p.put("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~\n     o\n    o      ><(((('>\n   .                         <'))><\n          ><>\n                     ><((('>      o\n  _                                 .\n ( )    }{        ,                }{\n_|_|____}{_______(_)______________}{_______\n\n(the fish are holding very still)\n")
	return 0


static func _factors(n: int) -> PackedStringArray:
	var out: PackedStringArray = []
	var d := 2
	var guard := 0
	while d * d <= n and guard < 200000:
		guard += 1
		while n % d == 0:
			out.append(str(d))
			n /= d
		d += 1 if d == 2 else 2
	if n > 1:
		out.append(str(n))
	return out


func c_factor(p) -> int:
	var nums = p.args if not p.args.is_empty() else p.input.split("\n", false)
	var rc := 0
	for a in nums:
		var s = str(a).strip_edges()
		if not s.is_valid_int() or int(s) < 1 or int(s) > 4000000000000:
			p.warn("factor: '%s' is not a number this machine will factor" % s)
			rc = 1
			continue
		p.say("%s: %s" % [s, " ".join(_factors(int(s)))])
	return rc


func c_primes(p) -> int:
	var a = int(p.args[0]) if p.args.size() >= 2 else 2
	var b = int(p.args[p.args.size() - 1]) if not p.args.is_empty() else 100
	b = mini(b, a + 20000)
	var out: PackedStringArray = []
	for n in range(maxi(2, a), b + 1):
		if _factors(n).size() == 1:
			out.append(str(n))
	if not out.is_empty():
		p.put("\n".join(out) + "\n")
	return 0
