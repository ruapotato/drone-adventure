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
# eggs.gd -- the secrets of WhoopOS 95, for whoever actually pokes around.
# SPOILERS, obviously. Everything that rewards exploring lives here, apart
# from the ordinary files (seed.gd), so the whole layer can be read at once:
#
#   THE '83 TAPES (a chain over several computers, ending in the town)
#     1. About a third of the HOME computers have Uncle Marv's chain letter
#        (~/Documents/letters/marv_chain_letter.txt). Its P.S. is "in secret
#        code": rot13. `rot13` (or `man rot13`) turns it into the password,
#        alfalfa1983.
#     2. Every SHOP / OFFICE computer has a locked copy of his tapes,
#        ~/archive/HUM_TAPES_83.vault. `unlock HUM_TAPES_83.vault alfalfa1983`
#        opens it (pays once) and remembers it in the save (flag "tapes").
#     3. Inside, Marv's tape logs, and a note: tape 117 is not on any
#        computer -- it is in a biscuit tin on the roof of the picnic shelter
#        by the Little League park. With the flag set, the tin is there (features/town: one-off
#        "marv_tin", a hard find through the normal finds path).
#   SUDO GIVES IN on the fifth try, runs that one command as root, and the
#     first time pays once ("pc_root"). /root has Gus's .plan in it.
#   SECRET COMMANDS, each with a man page, not listed by `help`: hum, xyzzy,
#     glonk, moo, biggs, jinx, harold, gus. `man secrets` hints at them.
#   HIDDEN FILES vary per computer (by its seed): ~/.secret, a ~/.Trash with
#     "deleted" files, a Glonk observation note (~/.glonk_was_here), a kid's
#     diary of drone sightings, Marv's flyer.
#   FORTUNES with hints in them (added to /usr/share/fortunes).
#   MINI GAME TARGETS pay once each (GAME_TARGETS below), watched by de.gd.

extends RefCounted

const PASSWORD := "alfalfa1983"
const FLAG_TAPES := "tapes"

## Mini games: [app, label, crystals, a check on the live game]. Checked by
## de.gd on the open windows, so a high score typed into ~/.snake pays
## nothing: it has to happen in the game.
const GAME_TARGETS := {
	"gsnake": ["Snake: 20 crystals eaten", 20],
	"g2048": ["2048: a score of 3000", 25],
	"gflappy": ["Flappy: 15 pipes", 25],
	"gblocks": ["Blocks: 20 lines", 25],
	"gsetris": ["Sand Tetris: 1500 points", 25],
	"gmines": ["Minesweeper: a cleared field", 20],
	"gsolitaire": ["Solitaire: a won game", 30],
	"gworms": ["Worms: a won match", 25],
	"gliquid": ["Liquid War: a won match", 25],
	"gsand": ["Falling Sand: 4000 grains at once", 10],
}


## Whether the game in window `c` (app `app`) has met its target.
static func game_met(app: String, c: Object) -> bool:
	match app:
		"gsnake":
			return int(c.get("score")) >= 20
		"g2048":
			return int(c.get("score")) >= 3000
		"gflappy":
			return int(c.get("score")) >= 15
		"gblocks":
			return int(c.get("lines")) >= 20
		"gsetris":
			return int(c.get("score")) >= 1500
		"gmines", "gsolitaire":
			return bool(c.get("won"))
		"gliquid":
			return bool(c.get("over")) and int(c.get("winner")) == 0
		"gworms":
			# against the computer, not a friend on the same keyboard
			var ai = c.get("ai_on")
			return int(c.get("winner")) == 0 and ai is Array and bool(ai[1])
		"gsand":
			return int(c.get("alive")) >= 4000
	return false


# --- On the machine ----------------------------------------------------------------

func register(m) -> void:
	m.add_cmd("unlock", c_unlock, "/usr/bin/")
	m.add_cmd("sudo", c_sudo, "/usr/bin/")
	m.add_cmd("hum", c_hum, "/usr/games/")
	m.add_cmd("xyzzy", c_xyzzy, "/usr/games/")
	m.add_cmd("glonk", c_glonk, "/usr/games/")
	m.add_cmd("moo", c_moo, "/usr/games/")
	m.add_cmd("biggs", c_biggs, "/usr/games/")
	m.add_cmd("jinx", c_jinx, "/usr/games/")
	m.add_cmd("harold", c_harold, "/usr/games/")
	m.add_cmd("gus", c_gus, "/usr/games/")
	for s in SECRET_CMDS:
		m.state["secret:" + s] = true


const SECRET_CMDS := ["hum", "xyzzy", "glonk", "moo", "biggs", "jinx", "harold", "gus", "unlock"]


## The secrets on one machine's disk (after seed.gd has filled it).
func fill(m) -> void:
	var sd: int = m.seed_no
	var h: String = m.home
	# Man pages for the secret commands.
	for k in MAN:
		m.mkfile("/usr/share/man/" + k, MAN[k], 420, 0)
	# Fortunes with hints in them.
	var f = m.lookup("/usr/share/fortunes")
	if f != null and f.k == "f":
		for t in FORTUNES:
			f.d = str(f.d).trim_suffix("\n") + "\n%\n" + t + "\n"
	# root's corner (sudo opens it).
	m.mkdir_p("/root", 448, 0)
	m.mkfile("/root/.plan", ROOT_PLAN, 384, 0)
	m.mkfile("/root/install-notes.txt", ROOT_NOTES % m.host, 384, 0)
	if m.kind == "home":
		if sd % 3 == 0:
			m.mkfile(h + "/Documents/letters/marv_chain_letter.txt", MARV_LETTER, 420, 0)
		else:
			m.mkfile(h + "/Documents/flyer_from_marv.txt", MARV_FLYER, 420, 0)
		match sd % 5:
			0:
				m.mkfile(h + "/.secret", SECRET_KID, 384, 0)
			1:
				m.mkfile(h + "/.secret", SECRET_COW, 384, 0)
			2:
				m.mkfile(h + "/.glonk_was_here", GLONK_NOTE % (sd % 97 + 3), 420, 0)
			3:
				m.mkfile(h + "/Documents/sightings_diary.txt", DIARY, 420, 0)
			4:
				m.mkfile(h + "/.secret", SECRET_JINX, 384, 0)
		m.mkfile(h + "/.Trash/poem_for_the_sheriff_DRAFT.txt", TRASH_POEM, 420, 0)
		if sd % 2 == 0:
			m.mkfile(h + "/.Trash/diet_plan.txt", "Monday: salad.\nTuesday: salad.\nWednesday: [deleted by user]\n", 420, 0)
	else:
		m.mkfile(h + "/archive/HUM_TAPES_83.vault", VAULT, 420, 0)
		m.mkfile(h + "/archive/README.txt", VAULT_README, 420, 0)
		m.mkfile(h + "/.Trash/complaint_re_drone.txt", TRASH_COMPLAINT, 420, 0)
		if sd % 2 == 1:
			m.mkfile(h + "/.glonk_was_here", GLONK_NOTE % (sd % 97 + 3), 420, 0)
	# Already opened in this save (another computer, another day)? The tapes
	# open themselves on every office machine.
	if m.kind != "home" and m.flag(FLAG_TAPES):
		_open_tapes(m)


func _open_tapes(m) -> void:
	var d: String = m.home + "/archive/HUM_TAPES_83/"
	for k in TAPES:
		m.mkfile(d + k, TAPES[k], 420, -1)


func c_unlock(p) -> int:
	var a = p.args
	if a.size() < 1:
		return p.fail("usage: unlock FILE.vault PASSWORD")
	var path = p.path(a[0])
	var n = p.m.lookup(path)
	if n == null:
		return p.fail(a[0] + ": No such file or directory")
	if n.k != "f" or not str(n.d).begins_with("WHOOPVAULT"):
		return p.fail(a[0] + ": not a vault (vaults begin with WHOOPVAULT)")
	if a.size() < 2:
		return p.fail("a vault needs a password: unlock %s PASSWORD" % a[0])
	if a[1] != PASSWORD:
		var tries = int(p.m.state.get("vault_tries", 0)) + 1
		p.m.state["vault_tries"] = tries
		p.say("unlock: wrong password.")
		if tries >= 3:
			p.say("unlock: hint stored with the vault: \"same as the chain letter, decoded\"")
		return 1
	_open_tapes(p.m)
	p.say("unlock: %s -> %s/" % [a[0], path.get_basename().get_file()])
	p.say("unlock: 9 files. Start with 000_README.txt.")
	p.m.set_flag(FLAG_TAPES)
	p.m.reward("pc_tapes_vault", 15, "Cracked Marv's tape vault")
	return 0


## sudo: no, no, no, no... fine.
func c_sudo(p) -> int:
	if p.args.is_empty():
		return p.fail("usage: sudo COMMAND")
	var tries = int(p.m.state.get("sudo_tries", 0)) + 1
	p.m.state["sudo_tries"] = tries
	var lines = [
		"%s is not in the sudoers file. This incident will be reported." % p.m.user,
		"%s is STILL not in the sudoers file. This incident has been reported." % p.m.user,
		"Reported to: Sheriff Biggs. He says to stop it.",
		"The sheriff is on his way. (He is not. He is at the diner.)",
	]
	if tries <= lines.size():
		p.say("[sudo] password for %s: ********" % p.m.user)
		p.say(lines[tries - 1])
		return 1
	if tries == lines.size() + 1:
		p.say("[sudo] password for %s: ********" % p.m.user)
		p.say("...oh, FINE. Just this once. Do not tell Gus.")
	p.m.state["root"] = true
	var st = p.m.run_as(p.args, p)
	p.m.state["root"] = false
	if not p.m.state.get("root_paid", false):
		p.m.state["root_paid"] = true
		p.m.reward("pc_root", 20, "sudo gave in: you are root")
	return st


func c_hum(p) -> int:
	var t = p.m.uptime_s()
	p.say("listening on the line-in...")
	p.say("")
	for row in 7:
		var line := ""
		for x in 60:
			var v = sin((x + t * 7.0) * 0.42) * 2.4 + sin((x + t * 3.0) * 1.13) * 0.9
			line += "~" if int(round(v)) + 3 == row else " "
		p.say("  " + line)
	p.say("")
	p.say("  60 Hz, and... something else under it. Something slow. Like a heartbeat.")
	p.say("  (Marv has 117 tapes of this. Since 1983. `man hum`)")
	return 0


func c_xyzzy(p) -> int:
	var n = int(p.m.state.get("xyzzy", 0)) + 1
	p.m.state["xyzzy"] = n
	p.say(["Nothing happens.", "Nothing happens. Again.", "A hollow voice says \"fool\".",
		"You are in a maze of twisty little directories, all alike. (try: ls -a ~)"][mini(n, 4) - 1])
	return 0


func c_glonk(p) -> int:
	p.say("GLONK RESEARCH STATION SUCROSE -- FIELD TERMINAL (borrowed)")
	p.say("")
	p.say("  zib zib. klo-ponk, sucrose-ka. bleep moo-moo?")
	p.say("")
	p.say("  [translation] Observation %d: the small loud one is reading our notes" % (4400 + p.m.seed_no % 99))
	p.say("  again. It is welcome to. We do not invade. We take notes on those who do.")
	p.say("  The cows are not the local government. Please inform the Queen.")
	p.say("    -- Dr. Blip (and Intern Moop, who typed it)")
	return 0


func c_moo(p) -> int:
	p.say("         (__)")
	p.say("         (oo)   moo.")
	p.say("   /------\\/")
	p.say("  / |    ||")
	p.say(" *  /\\---/\\     This cow has been abducted 0 times.")
	p.say("    ~~   ~~     She would like to keep it that way.")
	return 0


func c_biggs(p) -> int:
	p.say("SUTHERLIN SHERIFF'S OFFICE -- ALL POINTS BULLETIN")
	p.say("")
	p.say("  WANTED for questioning: one (1) small loud drone.")
	p.say("  Last seen: everywhere. Inside houses. Inside THIS computer.")
	p.say("  Known associates: Gus (hobby shop), \"Uncle\" Marv (foil hat).")
	p.say("  Also wanted: whoever took the sheriff's helicopter. (It was a probe.)")
	p.say("")
	p.say("  Reward: the sheriff's gratitude, and possibly a donut.")
	return 0


func c_jinx(p) -> int:
	p.say("  _____")
	p.say(" |_   _|  JINX WAS HERE.")
	p.say("   | |    This valley has ONE fast whoop, and it's pink.")
	p.say("  _| |_   (If you are reading this, rookie: nice. Still slower than me.)")
	p.say(" |_____|")
	return 0


func c_harold(p) -> int:
	p.say("HROOOOOOAAAR!")
	p.say("")
	p.say("(Harold does not use computers. He has, however, left a large thumbprint")
	p.say(" on the monitor. Marv says not to shoot him: he bruises like a peach.)")
	return 0


func c_gus(p) -> int:
	p.say("Umpqua Hobby & Drone -- WhoopOS 95 support line")
	p.say("")
	p.say("  Have you tried turning it off and on again?")
	p.say("  Have you tried flying through it?  (Please do not fly through it.)")
	p.say("  I build things that fly. Sometimes on purpose.   -- Gus")
	return 0


# --- The words ---------------------------------------------------------------------

const MAN := {
	"secrets": "SECRETS(7)                 WhoopOS 95                 SECRETS(7)\n\nNAME\n    secrets - there are none\n\nDESCRIPTION\n    WhoopOS 95 has no secret commands. Nobody typed `hum` into a\n    terminal at three in the morning. Nobody knows what `xyzzy` does.\n    The games in /usr/games are all listed by `games`. Probably.\n\n    ls /usr/games\n\nSEE ALSO\n    rot13(1), sudo(8), fortune(6)\n",
	"hum": "HUM(6)                     WhoopOS 95                     HUM(6)\n\nNAME\n    hum - listen to the line-in\n\nSYNOPSIS\n    hum\n\nDESCRIPTION\n    Draws what the computer's sound card hears. In the Umpqua Valley\n    that is a 60 Hz mains hum, and since 1983, something else under it.\n\nHISTORY\n    Recorded on 117 cassettes by a man in a foil hat, who was right.\n",
	"xyzzy": "XYZZY(6)                   WhoopOS 95                   XYZZY(6)\n\nNAME\n    xyzzy - a magic word\n\nDESCRIPTION\n    Nothing happens.\n\nBUGS\n    Something might happen if you keep trying.\n",
	"glonk": "GLONK(6)                   WhoopOS 95                   GLONK(6)\n\nNAME\n    glonk - a note left by visiting researchers\n\nDESCRIPTION\n    Prints the field note the Glonk left on this terminal. They are\n    researchers. They do not invade; they take notes on those who do.\n    Their station is above the valley, and smells of caramel.\n",
	"moo": "MOO(6)                     WhoopOS 95                     MOO(6)\n\nNAME\n    moo - a cow\n\nDESCRIPTION\n    A cow, safely on the ground. Keep it that way.\n",
	"biggs": "BIGGS(6)                   WhoopOS 95                   BIGGS(6)\n\nNAME\n    biggs - the sheriff's bulletin\n\nDESCRIPTION\n    Prints the current all points bulletin from the Sutherlin Sheriff's\n    Office. You may recognise the suspect.\n",
	"jinx": "JINX(6)                    WhoopOS 95                    JINX(6)\n\nNAME\n    jinx - graffiti\n\nDESCRIPTION\n    Somebody with a pink whoop got here first.\n",
	"harold": "HAROLD(6)                  WhoopOS 95                  HAROLD(6)\n\nNAME\n    harold - a large friend\n\nDESCRIPTION\n    HROOOOOOAAAR.\n\nNOTES\n    Do not shoot Harold.\n",
	"gus": "GUS(6)                     WhoopOS 95                     GUS(6)\n\nNAME\n    gus - support\n\nDESCRIPTION\n    WhoopOS 95 was installed on this computer by Umpqua Hobby & Drone.\n    For support, fly to the shop. Do not fly INTO the shop.\n",
	"unlock": "UNLOCK(1)                  WhoopOS 95                  UNLOCK(1)\n\nNAME\n    unlock - open a vault file\n\nSYNOPSIS\n    unlock FILE.vault PASSWORD\n\nDESCRIPTION\n    A vault is a file that begins with WHOOPVAULT. With the right\n    password, unlock writes its contents out into a folder of the same\n    name beside it. With the wrong one, it says so.\n\nSEE ALSO\n    rot13(1), the people who made the vault\n",
}

const FORTUNES := [
	"Secret codes are only secret until someone moves every letter thirteen places.",
	"The computers in the shops keep more than receipts.",
	"sudo is stubborn. You are more stubborn.",
	"There is a biscuit tin in this town that nobody has opened since 1983.",
	"Not every command is in `help`. Try `man secrets`.",
	"The hum is sixty cycles and something else. -- tape 1, side A",
	"Dotfiles are hidden, not secret: ls -a",
	"A drone, a password and a picnic shelter walk into a ballpark.",
]

const MARV_LETTER := """FWD: FWD: FWD: READ THIS BEFORE THEY DELETE IT

From: Uncle Marv (the trailer past the alfalfa)
To:   everybody on the street

Friends, neighbours, sceptics:

Since 1983 I have recorded the hum. Every night. 117 tapes. You all said
"crazy Marv". Fine. But I am not keeping the only copy in a trailer that
things LAND next to.

So I typed up my tape logs and put a copy on the computers down at the
shops, locked, so the Men in Grey cannot read them. If you are reading this
you are not a Man in Grey (if you are: hello, nice suit).

The password is below, in SECRET CODE. Every letter is moved thirteen
places. Your computer can move them back (it is called rot13; the man page
explains it, "man rot13").

    Cnffjbeq: nysnysn1983

Forward this to five neighbours or the cows get it.

-- Marv

P.S. The tape that matters is not on any computer. The vault says where.
"""

const MARV_FLYER := """LOST: ONE (1) TINFOIL HAT
reward: a firm handshake and the truth

Also: if you hear a HUM at night, you are not imagining it.
Sixty cycles and something else. Call Marv. Or don't. They're listening anyway.

(my chain letter went to half the street. if you got it, you know what to do.)
"""

const SECRET_KID := """my secret diary. KEEP OUT. this means you, mom.

day 1: saw a little drone fly past my window. it waved. drones can't wave.
day 2: it came back. i left a cookie on the sill. cookie gone.
day 3: i think it's my friend now.
day 4: told sam. sam said the drone is a spy for the aliens. sam is dumb.
day 5: the cookie is gone again but there are CRYSTALS on the sill?? best trade ever
"""

const SECRET_COW := """Note to self: Do NOT tell the insurance man the cow went UP.
Say she "wandered off". She did wander off. Upwards.
She came back on Tuesday. She seems... calmer. She hums.
"""

const SECRET_JINX := """if found, return to JINX.
this is not my computer. i was just checking the leaderboard.
the leaderboard says I'M first. it always says that. i wrote the leaderboard.
-- J. (pink whoop, fastest in the valley, ask anyone)
"""

const GLONK_NOTE := """GLONK FIELD SURVEY -- SPECIMEN HOUSEHOLD %d

  The occupants keep crystals in jars, as decoration. Fascinating.
  They watch moving pictures of other occupants cooking food. Inexplicable.
  The small loud one has visited this dwelling. It broke a vase.
  We have left this note in the computer. They will never look here.

  Filed by: Intern Moop (unpaid, in crystals)
  Approved: Dr. Blip, Research Station Sucrose
"""

const DIARY := """DRONE SIGHTINGS, by the kid in the back bedroom

  Mon  small drone, red lights, over the fence. fast.
  Tue  same drone IN THE KITCHEN. mum screamed. dog barked. drone said nothing.
  Wed  lights over Marv's alfalfa. SEVEN of them. in a ring.
  Thu  the drone went down the Sinkhole. it came back up. with a COW? no. maybe.
  Fri  Jinx's pink one buzzed the school. it did a flip. show-off.
  Sat  heard the hum through the floor. dad says it's the fridge.
       it is not the fridge.
"""

const TRASH_POEM := """To Sheriff Biggs (DRAFT 3 -- too much?)

  Your helicopter flew away,
  without you, on a Tuesday.
  A probe was at the stick, they say.
  I hope you get it back someday.

(do not send)
"""

const TRASH_COMPLAINT := """Formal complaint (draft, never sent):

A small drone flew through the shop at speed, knocked over the display,
and then politely hovered by the till as if waiting to be served.
I served it. I don't know why. It paid in crystals.
"""

const VAULT_README := """This folder is Marv's. He brought a floppy disk in and asked nicely.
He says there's a vault in here and only the street knows the password.
I said "Marv, it's a shop computer". He said "exactly, nobody looks here".
"""

const VAULT := """WHOOPVAULT v1
owner: marv
files: 9
---- locked. open with:  unlock HUM_TAPES_83.vault PASSWORD ----
xQ9#pL2!vR7@mK4$zT1&wN8*bH3%cJ6^yF5(gD0)sA2+eU7=qI4~oP9|lM1<kB6>
nC3?jV8/hX5;fZ0:dY2,tW7.rE4'uO9"iQ1[aS6]pG3{lK8}mH5\\zJ0_bN2-vC7
"""

const TAPES := {
	"000_README.txt": """THE HUM TAPES, 1983 -
logs typed up by Marv, from the cassettes in the boxes by the wall.

117 tapes. These are the ones worth reading. The one that MATTERS is 117,
and it is not on this computer. See 117_WHERE.txt.

If you are reading this, I was right. Tell people I was right.
""",
	"001_1983-06-11.txt": "Tape 1, side A. 03:12. A hum. 60 cycles, like the fridge. The fridge is unplugged.\nTape 1, side B. 03:40. Under the 60: something slow. One beat every four seconds.\n",
	"014_1983-09-02.txt": "Tape 14. Lights over the alfalfa. Seven. They hovered in a ring and the hum got LOUDER.\nNext morning: rings in the field. Cows unbothered. Cows know something.\n",
	"031_1984-02-17.txt": "Tape 31. Held the recorder to the ground by the Sinkhole. The hum is louder DOWN.\nWhatever it is, it is under us.\n",
	"052_1986-05-30.txt": "Tape 52. Slowed the tape down to a crawl. It is a heartbeat. Something down there is ALIVE.\n",
	"077_1988-11-04.txt": "Tape 77. The crystals hum at the same pitch. Same stuff. I think somebody PLANTED them.\nWhich makes the Umpqua a farm. And us? We're the weeds.\n",
	"098_1990-08-21.txt": "Tape 98. Gus's dad came by, listened to tape 52, went pale, bought me a sandwich.\nFirst person who ever bought me a sandwich about this.\n",
	"116_1991-12-31.txt": "Tape 116. New Year's Eve. The hum skipped a beat at midnight. Then carried on.\nI made a new hat.\n",
	"117_WHERE.txt": """Tape 117 is the one where you can hear it ANSWER.

I am not putting that on a computer. It is in a biscuit tin, taped shut,
lid says "TAPE 117 - M.", up on the ROOF of the PICNIC SHELTER by the
Little League park, right on the ridge, where nobody but a bird -- or
something small that flies -- can reach.

Go and get it. Whoever you are. You've earned it.

-- Marv
""",
}

const ROOT_PLAN := """/root/.plan -- Gus, Umpqua Hobby & Drone

If you are reading this, you got root on a WhoopOS box with nothing but a
keyboard and stubbornness. That is the whole job, honestly.

Things I know that the town does not:
  - Every computer in Sutherlin runs WhoopOS 95. I installed them all.
    Including the sheriff's. Especially the sheriff's.
  - Marv asked me to keep a copy of his tapes on the shop computers.
    I did. I didn't read them. (I read them. He's right.)
  - The hum filter only fits one drone. You know which one.

Run `gus` for support. Run `hum` if you can't sleep.
"""

const ROOT_NOTES := """install notes -- %s

  WhoopOS 95, fresh install. Games in /usr/games, desktop files in
  /usr/share/applications. Guest account for the family.
  Left the secret commands in. Nobody reads man pages anyway.
  (`man secrets`, if you do.)
"""
