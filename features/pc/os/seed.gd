# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# seed.gd -- what is on a WhoopOS 95 machine's disk when it is fitted
# (machine.gd install()). Static: fill(m) writes the tree.
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure: the layout (/etc/services.d units, /usr/share/applications
# entries the desktop reads, /usr/share/man, /usr/share/fortunes) follows its
# os/machine/image.c. The contents are new.
#
# Every part of the disk is its own function, so story easter eggs can be
# added next to the part they belong to without touching the rest:
#   _system   /etc, /boot, /proc, /dev, /var, /tmp
#   _units    /etc/services.d (what `svc` reads)
#   _logs     /var/log
#   _share    /usr/share: applications, fortunes, man pages
#   _home     the parts of ~ every machine has
#   _family / _office_shop / _office_sheriff / _office_hobby   what varies
#   _pictures ~/Pictures (ASCII art for the image viewer)
#   _story    empty: the place for story content
#
# m.kind is "home" or "office"; an office's flavour is m.state["flavor"]
# ("shop", "sheriff" or "hobby") when the caller set it, else picked from
# m.seed_no. m.seed_no also picks which recipes, homework and diary entries a
# family machine has.

extends RefCounted

const Man = preload("res://features/pc/os/manpages.gd")
const Net = preload("res://features/pc/os/cmd_net.gd")
const Fun = preload("res://features/pc/os/cmd_fun.gd")

const FLAVORS := ["shop", "sheriff", "hobby"]


static func fill(m) -> void:
	if m.kind == "office" and str(m.state.get("flavor", "")) == "":
		m.state["flavor"] = FLAVORS[m.seed_no % FLAVORS.size()]
	_system(m)
	_units(m)
	_logs(m)
	_share(m)
	_home(m)
	if m.kind == "office":
		match str(m.state.flavor):
			"sheriff":
				_office_sheriff(m)
			"hobby":
				_office_hobby(m)
			_:
				_office_shop(m)
	else:
		_family(m)
	_pictures(m)
	_desktop(m)
	_story(m)


## A deterministic pick from a list, so one seed is one machine.
static func _pick(m, a: Array):
	return a[m.rng().randi() % a.size()]


static func _f(m, path: String, data: String, mode := 420) -> void:
	m.mkfile(path, data, mode, 0)


# --- /etc, /boot, /proc, /dev, /var ---------------------------------------------------

static func _system(m) -> void:
	for d in ["/bin", "/sbin", "/usr/bin", "/usr/sbin", "/usr/games", "/usr/lib", "/etc", "/etc/services.d",
			"/var/log", "/var/lib/pkg", "/var/spool/print", "/var/mail", "/dev", "/proc", "/root", "/boot",
			"/mnt", "/media/cdrom", "/media/floppy", "/srv", "/opt", "/run", "/home"]:
		m.mkdir_p(d, 493, 0)
	m.mkdir_p("/tmp", 1023, 0)
	m.root.c["root"].mode = 448
	for dv in ["null", "zero", "random", "tty0", "hda", "hda1", "hdc", "fd0", "audio", "video0"]:
		_f(m, "/dev/" + dv, "", 438)
	var office = m.kind == "office"
	_f(m, "/etc/hostname", m.host + "\n")
	_f(m, "/etc/os-release", OS_RELEASE)
	_f(m, "/etc/issue", "WhoopOS 95 \\n \\l\n\n")
	_f(m, "/etc/motd", MOTD_OFFICE if office else MOTD_HOME)
	_f(m, "/etc/passwd", PASSWD.replace("guest", m.user))
	_f(m, "/etc/group", GROUP.replace("guest", m.user))
	_f(m, "/etc/shadow", "root:*:9478:0:::::\n%s::9478:0:::::\n" % m.user, 384)
	_f(m, "/etc/sudoers", "# Only root. The guest account is a guest.\nroot ALL=(ALL) ALL\n", 288)
	_f(m, "/etc/shells", "/bin/sh\n")
	_f(m, "/etc/fstab", FSTAB)
	_f(m, "/etc/profile", PROFILE)
	_f(m, "/etc/resolv.conf", "# the router answers names for the whole valley\nnameserver 192.168.7.1\nsearch valley.lan\n")
	_f(m, "/etc/crontab", CRONTAB)
	_f(m, "/etc/whoopd.conf", WHOOPD_CONF)
	_f(m, "/etc/printcap", "lp|hobby-printer:\\\n\t:rm=192.168.7.30:rp=raw:\\\n\t:sd=/var/spool/print:\n")
	var hosts := "# /etc/hosts -- the valley LAN. There is no internet; there is this.\n127.0.0.1\tlocalhost\n"
	for h in Net.LAN:
		hosts += "%s\t%s\n" % [h[0], h[1] + (" " + h[2] if h[2] != "" else "")]
	if Net.my_ip(m) != "192.168.7.10" and Net.my_ip(m) != "192.168.7.20":
		hosts += "%s\t%s\n" % [Net.my_ip(m), m.host]
	_f(m, "/etc/hosts", hosts)
	_f(m, "/boot/vmwhoopz-4.20.95", m.ELF + "vmwhoopz\n" + m._blob("vmwhoopz") + m._blob("kernel"), 420)
	m.mklink("/boot/vmwhoopz", "vmwhoopz-4.20.95", 0)
	_f(m, "/boot/initrd.img", m.ELF + "initrd\n" + m._blob("initrd"), 420)
	_f(m, "/boot/whoopboot.cfg", "# whoopboot -- the bootloader reads this and nothing else\ntimeout 3\ndefault whoopos\n\nentry whoopos\n  kernel /boot/vmwhoopz\n  initrd /boot/initrd.img\n  root /dev/hda1\n")
	_f(m, "/proc/cpuinfo", CPUINFO, 292)
	_f(m, "/proc/meminfo", MEMINFO, 292)
	_f(m, "/proc/version", PROC_VERSION, 292)
	_f(m, "/proc/mounts", "/dev/hda1 / ext2 rw 0 0\nproc /proc proc rw 0 0\ntmpfs /tmp tmpfs rw 0 0\n", 292)
	_f(m, "/proc/loadavg", "0.08 0.03 0.01 1/23 %d\n" % (300 + m.seed_no % 500), 292)
	_f(m, "/var/spool/print/README", "Jobs wait here until the printer is ready.\nThe printer has opinions about when it is ready.\n")
	_f(m, "/var/mail/" + m.user, MAIL_OFFICE if office else MAIL_HOME, 384)
	_f(m, "/root/.profile", "# nothing to see here. really.\n", 384)


const OS_RELEASE := "NAME=\"WhoopOS\"\nVERSION=\"95 (Tiny Whoop)\"\nID=whoopos\nPRETTY_NAME=\"WhoopOS 95\"\nHOME_URL=\"http://library/whoopos/\"\nSUPPORT_URL=\"the hobby shop, Saturdays\"\n"

const MOTD_HOME := "\nWelcome to WhoopOS 95!\n\n  Type `help` for commands, `games` for the good stuff, `man intro` to learn.\n  Kids: homework BEFORE Snake. (Signed, the management.)\n\n"

const MOTD_OFFICE := "\nWhoopOS 95 -- business edition (it is the same, but beige-er)\n\n  This computer belongs to the business. Please do not install games.\n  The games are already installed. Please do not play them either.\n\n"

const PASSWD := "root:x:0:0:root:/root:/bin/sh\ndaemon:x:1:1:daemon:/usr/sbin:/bin/false\nlp:x:7:7:the printer, such as it is:/var/spool/print:/bin/false\nwhoop:x:42:42:FPV receiver:/var/lib/whoop:/bin/false\nnobody:x:65534:65534:nobody:/:/bin/false\nguest:x:1000:1000:Guest:/home/guest:/bin/sh\n"

const GROUP := "root:x:0:\ndaemon:x:1:\nlp:x:7:guest\naudio:x:29:guest\nvideo:x:44:guest\nwhoop:x:42:guest\nusers:x:100:guest\nguest:x:1000:\n"

const FSTAB := "# device     mount         type     options\n/dev/hda1    /             ext2     defaults\nproc         /proc         proc     defaults\ntmpfs        /tmp          tmpfs    defaults\n/dev/hdc     /media/cdrom  iso9660  ro,noauto\n/dev/fd0     /media/floppy auto     noauto\n"

const PROFILE := "# /etc/profile -- read by every login shell\nexport PATH=/bin:/usr/bin:/sbin:/usr/sbin:/usr/games\nexport PS1='\\u@\\h:\\w$ '\nalias ll='ls -l'\n"

const CRONTAB := "# min hour day month weekday  command\n0   3    *   *     *        logrotate /var/log/messages\n*/5 *    *   *     *        timed --sync\n30  6    *   *     1        fortune > /etc/motd.fortune\n"

const WHOOPD_CONF := "# whoopd -- the FPV video receiver\nband        raceband\nchannel     R1\nfrequency   5658\nrecord      no\n# osd shows on the goggles AND on this screen\nosd         battery,timer,rssi\n"

const CPUINFO := "processor\t: 0\nvendor_id\t: WhoopTech\nmodel name\t: WhoopCore 95 @ 133 MHz\ncpu MHz\t\t: 133.000\ncache size\t: 256 KB\nfpu\t\t: yes (it was extra)\nflags\t\t: fpu tsc mmx whoop\nbogomips\t: 265.42\n"

const MEMINFO := "MemTotal:        16384 kB\nMemFree:          5212 kB\nBuffers:          1024 kB\nCached:           3876 kB\nSwapTotal:       32768 kB\nSwapFree:        32768 kB\n"

const PROC_VERSION := "WhoopOS version 4.20.95 (builder@valley-library) (wcc 2.7.2) #1 Tue Dec 5 13:37:00 1995\n"

const MAIL_HOME := "From: router@valley.lan\nSubject: your internet\n\nThere is no internet. This message is automatic.\n\nFrom: library@valley.lan\nSubject: Overdue: \"Tiny Whoops for Beginners\"\n\nThis book is 47 days overdue. Please return it. Other people would also\nlike to learn about tiny whoops.\n"

const MAIL_OFFICE := "From: router@valley.lan\nSubject: Re: Re: Re: printer\n\nThe printer is at 192.168.7.30. It is on. It is plugged in. It has paper.\nIt simply does not want to.\n"


# --- services ------------------------------------------------------------------------

## /etc/services.d/NAME.svc: what `svc` lists. svc starts the enabled units
## at runlevel 3 on boot; `dead` ones fail as they start (cmd_sys.gd).
static func _units(m) -> void:
	var office = m.kind == "office"
	var units := [
		["syslogd", "/usr/sbin/syslogd", "yes", "2345", "always", "keeps /var/log/messages"],
		["crond", "/usr/sbin/crond", "yes", "2345", "on-failure", "runs /etc/crontab"],
		["netd", "/usr/sbin/netd", "yes", "2345", "always", "the network card, and the valley LAN behind it"],
		["timed", "/usr/sbin/timed", "yes", "345", "on-failure", "keeps the clock right, from the library"],
		["printd", "/usr/sbin/printd", "yes", "345", "no", "the print spooler"],
		["whoopd", "/usr/sbin/whoopd", "yes", "345", "always", "FPV video receiver (5.8 GHz)"],
		["screensaverd", "/usr/sbin/screensaverd", "no", "345", "no", "flying toasters (disabled after the Incident)"],
		["updated", "/usr/sbin/updated", "yes", "5", "no", "looks for updates on the internet"],
	]
	for u in units:
		var t := "# %s -- %s\nname: %s\nexec: %s\nenabled: %s\nrunlevel: %s\nrestart: %s\n" % [u[0], u[5], u[0], u[1], u[2], u[3], u[4]]
		_f(m, "/etc/services.d/%s.svc" % u[0], t)
	# What fails at boot, and what it says as it goes.
	m.state["svc_dead"] = {"printd": "PC LOAD LETTER"} if office else {}


# --- /var/log -------------------------------------------------------------------------

## A unix time as the machine's wall clock shows it (local time).
static func local(t: int) -> Dictionary:
	var tz = Time.get_time_zone_from_system()
	return Time.get_datetime_dict_from_unix_time(t + int(tz.get("bias", 0)) * 60)


static func _stamp(t: int) -> String:
	var d = local(t)
	var mon = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][int(d.month) - 1]
	return "%s %2d %02d:%02d:%02d" % [mon, d.day, d.hour, d.minute, d.second]


static func _logs(m) -> void:
	var boot = int(m.now() - m.uptime_s())
	var h = m.host
	var msgs: PackedStringArray = []
	var t = boot - 86400
	var r = m.rng()
	for line in DAY_BEFORE:
		t += r.randi_range(300, 2400)
		msgs.append("%s %s %s" % [_stamp(t), h, line])
	t = boot
	for line in boot_log_lines(m):
		msgs.append("%s %s kernel: %s" % [_stamp(t), h, line.substr(15)])
	for line in AFTER_BOOT:
		t += r.randi_range(1, 40)
		msgs.append("%s %s %s" % [_stamp(t), h, line])
	if m.kind == "office" and m.state.get("svc_dead", {}).has("printd"):
		msgs.append("%s %s printd[61]: PC LOAD LETTER" % [_stamp(t + 2), h])
		msgs.append("%s %s printd[61]: what does that even mean" % [_stamp(t + 2), h])
		msgs.append("%s %s init: printd exited (status 1); restart: no" % [_stamp(t + 3), h])
	_f(m, "/var/log/messages", "\n".join(msgs) + "\n", 416)
	_f(m, "/var/log/boot.log", "\n".join(boot_log_lines(m)) + "\n", 416)
	var auth: PackedStringArray = []
	t = boot + 30
	auth.append("%s %s login: %s logged in on tty0" % [_stamp(t), h, m.user])
	auth.append("%s %s sudo: %s : user NOT in sudoers ; COMMAND=/usr/games/snake --god-mode" % [_stamp(t - 86000), h, m.user])
	auth.append("%s %s su: FAILED su for root by %s (password: 'password')" % [_stamp(t - 85000), h, m.user])
	auth.append("%s %s su: FAILED su for root by %s (password: 'drone')" % [_stamp(t - 84990), h, m.user])
	auth.append("%s %s su: FAILED su for root by %s (password: 'please')" % [_stamp(t - 84980), h, m.user])
	_f(m, "/var/log/auth.log", "\n".join(auth) + "\n", 416)
	_f(m, "/var/log/audit.log", "%s %s audit: nothing to report. it is a quiet valley.\n" % [_stamp(boot + 5), h], 416)


## What the kernel says while it boots: dmesg and /var/log/boot.log.
static func boot_log_lines(m) -> PackedStringArray:
	var mac = Net.mac_of(m.host)
	var out: PackedStringArray = []
	var lines := [
		"WhoopOS version 4.20.95 (builder@valley-library) #1 Tue Dec 5 1995",
		"Command line: root=/dev/hda1 quiet whoop=on",
		"BIOS-provided physical RAM map: 16384k",
		"CPU: WhoopCore 95 @ 133 MHz (fpu present, it was extra)",
		"Calibrating delay loop... 265.42 BogoMIPS",
		"Memory: 14112k/16384k available (712k kernel code)",
		"PCI: probing hardware... found 4 devices",
		"hda: QUANTUM WHOOPFIRE 40MB, ATA DISK drive",
		"hda: hda1",
		"hdc: WHOOPTECH 4X CD-ROM drive (disc present: WhoopOS 95 install CD)",
		"fd0: 1.44M floppy drive (empty)",
		"eth0: WhoopNet 10 at 0x300, hw address " + mac,
		"eth0: link up, 10 Mbit/s half duplex",
		"usb 1-1: new device: WhoopTech 5.8G FPV receiver",
		"usb 1-2: new device: generic gamepad (2 sticks, 4 buttons, 1 crumb)",
		"sound: WhoopBlaster 16 at 0x220 irq 5 dma 1",
		"video: VGA 640x480, 256 colours, a cool 1 MB",
		"VFS: Mounted root (ext2 filesystem) on hda1",
		"Freeing unused kernel memory: 64k freed",
		"init: version 2.95 booting",
		"init: entering runlevel 3",
	]
	var t := 0.0
	var r = RandomNumberGenerator.new()
	r.seed = m.seed_no + 99
	for l in lines:
		out.append("[%12.6f] %s" % [t, l])
		t += r.randf_range(0.01, 0.4)
	return out


const DAY_BEFORE := [
	"crond[33]: (guest) CMD (timed --sync)",
	"timed[44]: clock nudged +0.4s by library",
	"whoopd[52]: signal acquired on R1 (5658 MHz)",
	"whoopd[52]: osd: battery 3.71V per cell",
	"whoopd[52]: osd: battery 3.42V per cell -- LAND SOON",
	"whoopd[52]: osd: battery 3.30V per cell -- LAND NOW",
	"whoopd[52]: signal lost (did it land or did it crash? whoopd cannot say)",
	"netd[40]: dhcp: lease renewed from 192.168.7.1",
	"crond[33]: (guest) CMD (timed --sync)",
	"printd[61]: job 12 'homework.txt' waiting for printer",
	"printd[61]: job 12 'homework.txt' printed (eventually)",
	"init: switching to runlevel 0",
	"syslogd[30]: exiting on signal 15",
]

const AFTER_BOOT := [
	"syslogd[30]: started",
	"crond[33]: started, reading /etc/crontab",
	"netd[40]: eth0 up, dhcp offered 192.168.7.x by 192.168.7.1",
	"timed[44]: asked library (192.168.7.2) for the time; it said 'about now'",
	"whoopd[52]: listening on R1 (5658 MHz)",
	"whoopd[52]: no signal yet. go fly something.",
	"init: screensaverd disabled, not starting (the toasters are resting)",
	"init: updated belongs to runlevel 5, not starting",
]


# --- /usr/share ---------------------------------------------------------------------

## The applications the desktop knows: key -> [Name, Icon, Comment]. The keys
## are what `open` takes and the Icon names are the ones icons.gd draws.
const APPS := {
	"terminal": ["Terminal", "term", "A shell on this machine"],
	"files": ["Files", "files", "Browse this machine"],
	"notes": ["Notes", "notes", "~/notes.txt, in a window"],
	"logview": ["Log Viewer", "log", "What the machine said while booting"],
	"manual": ["Manual", "manual", "How this machine works"],
	"g2048": ["2048", "tiles", "Slide the tiles"],
	"gflappy": ["Flappy", "flappy", "Do not hit the pipes"],
	"gworms": ["Worms", "worms", "Two worms, one hill"],
	"gsnake": ["Snake", "snake", "Do not eat yourself"],
	"gmines": ["Minesweeper", "mines", "The first click is always safe"],
	"gblocks": ["Blocks", "blocks", "Seven shapes, one well"],
	"gsolitaire": ["Solitaire", "cards", "Klondike, draw one or three"],
	"gliquid": ["Liquid War", "liquid", "Three hundred fighters follow your cursor"],
	"calc": ["Calculator", "calc", "Arithmetic, with precedence"],
	"sysmon": ["System Monitor", "sysmon", "Processes, services and storage"],
	"pkgman": ["Package Manager", "pkg", "What is installed, and what has changed"],
	"svcman": ["Service Manager", "svc", "Start, stop and read what died"],
	"gsand": ["Falling Sand", "sand", "Twelve materials and one density table"],
	"gsetris": ["Sand Tetris", "sandtris", "Pieces dissolve; bridge a colour wall to wall"],
	"clock": ["Clock", "clock", "Time, calendar, timer and stopwatch"],
	"imgview": ["Image Viewer", "imgview", "Look at what is picture-shaped"],
	"archman": ["Archive Manager", "archman", "Browse a package as a tree of files"],
	"duview": ["Disk Usage", "duview", "Where the disk went"],
	"charmap": ["Character Map", "charmap", "Every character the font can draw"],
	"search": ["Search", "search", "A front end to find"],
}


static func _share(m) -> void:
	for k in APPS:
		var a = APPS[k]
		_f(m, "/usr/share/applications/%s.desktop" % k,
			"[Desktop Entry]\nName=%s\nExec=%s\nIcon=%s\nComment=%s\n" % [a[0], k, a[1], a[2]])
	_f(m, "/usr/share/fortunes", FORTUNES)
	for name in Man.PAGES:
		var pg: String = Man.PAGES[name]
		var sec = pg.get_slice("\n", 0)
		var body = pg.substr(sec.length() + 1)
		var cut = body.find("\n\n")
		var usage = body.substr(0, cut) if cut >= 0 else body
		var prose = body.substr(cut + 2) if cut >= 0 else ""
		_f(m, "/usr/share/man/" + name, "%s(%s)\n\n  %s\n\n%s\n" % [name, sec, usage.replace("\n", "\n  "), prose])
	for g in Fun.GAMES:
		_f(m, "/usr/share/man/" + g[0], "%s(6)\n\n  %s\n\nOpens %s on the desktop: %s. The same as `open %s`.\n`games` lists the others.\n" % [g[0], g[0], APPS[g[1]][0], g[2], g[1]])
	_f(m, "/usr/share/man/[", "[(1)\n\n  [ EXPR ]\n\nThe same as test(1): `man test`. The ] at the end is required, and\nforgetting it is a rite of passage.\n")
	_f(m, "/usr/share/doc/whoopos/README", "WhoopOS 95. Made in the valley. `man whoopos`.\n")
	_f(m, "/usr/share/doc/whoopos/CHANGES", "95.1  -- the screensaver is disabled. we do not talk about the toasters.\n95.0  -- first release. it boots.\n")


const FORTUNES := "Never fly over anything you are not willing to walk to.\n%\nThe battery is always at 3.5 volts when you are furthest from home.\n%\nThere are two kinds of drone pilots: those who have crashed, and those\nwho are about to.\n%\nProps are cheaper than pride. Carry spares of both.\n%\nIf it can't be fixed with a zip tie, you are not using enough zip ties.\n%\nA tree is just a very slow, very patient drone catcher.\n%\nThe wind was calm when you took off. The wind is always calm when you\ntake off.\n%\n\"Just one more pack\" -- famous last words, every evening, everywhere.\n%\nThe goggles fog up exactly when the gap is narrowest.\n%\nLand before the battery decides to land for you.\n%\nYour lost drone is in the last place you look, because then you stop\nlooking. It is also in a tree.\n%\nBackups are a theory. Restores are a fact.\n%\nThe machine is always right. The machine is describing what you did.\n%\nThere is no cloud. There is only somebody else's hard drive.\n%\nIt is not a bug. It is an undocumented flight mode.\n%\nTo err is human. To blame the previous pilot is tradition.\n%\nRead the manual before the forum. The manual was here first.\n%\nDocumentation is a love letter you write to yourself at four in the\nmorning.\n%\nThe last person who touched it is not the person who broke it, but they\nare the person you can still telephone.\n%\nA reboot is a diagnostic, not a repair.\n%\nDo not rm in anger. rm does not care and cannot be argued with.\n%\nThe sheriff would like to remind everyone that the water tower is not a\nlanding pad.\n%\nThe library has three computers, eleven books about drones, and one\nlibrarian who has read all eleven.\n%\nYou typed sl again, didn't you.\n%\nAngle mode is not cheating. Angle mode is wisdom.\n%\nA hover is just a very short flight that went exactly as planned.\n%\nIf the lights in the sky are blinking in a pattern, write the pattern\ndown. Somebody in the valley is keeping a diary.\n%\nRoot is not a skill level.\n%\nThe printer is always out of paper, except when you are looking at it.\n%\nThe fastest way to find a file is to need it urgently and look\nsomewhere else.\n"


# --- ~ --------------------------------------------------------------------------------

static func _home(m) -> void:
	var hm: String = m.home
	m.mkdir_p(hm, 493, 0)
	for d in ["Desktop", "Documents", "Pictures", "Music", "Downloads"]:
		m.mkdir_p(hm + "/" + d, 493, 0)
	_f(m, hm + "/.profile", "# ~/.profile -- read when you log in\nexport EDITOR=notes\nexport PAGER=cat\nalias ll='ls -l'\nalias please=sudo\n")
	_f(m, hm + "/.shrc", "# ~/.shrc\n# put your aliases here\nalias l='ls'\nalias cls=clear\n")
	_f(m, hm + "/.plan", "Learn to fly backwards.\nLearn to fly forwards, then backwards.\n")
	_f(m, hm + "/readme.txt", README)
	_f(m, hm + "/Desktop/START_HERE.txt", "Double-click things. Or open the Terminal and type `help`.\nThe games are under `games`.\n")
	_f(m, hm + "/Music/playlist.m3u", "#EXTM3U\n# the sound card works. the speakers are in the attic.\nvalley_hoedown.mid\nprops_in_the_rain.mid\nlipo_lullaby.mid\n")
	_f(m, hm + "/Downloads/.keep", "")


const README := "Welcome to WhoopOS 95.\n\nThis is your home directory: everything in here is yours. Some things to try\nin the Terminal:\n\n  ls                   what is here\n  cat notes.txt        the notes (the Notes app writes to this file)\n  cd Documents; ls     the documents\n  fortune | cowsay     wisdom, from a cow\n  games                the games, and how to open them\n  man intro            the manual, from the start\n\nYou cannot break anything that matters. You CAN break this computer.\nThat is allowed.\n"


## A family computer: shopping, homework, recipes, the drone-sighting diary.
static func _family(m) -> void:
	var hm: String = m.home
	var doc = hm + "/Documents"
	_f(m, hm + "/notes.txt", _pick(m, [
		"call the vet about the cat (again)\nbuy AA batteries (the remote, the clock, the smoke alarm)\n",
		"remember: library books back on Friday\nfix the gutter before the rain\n",
		"Ollie's drone is in the oak tree. Ladder is in the shed.\nDO NOT let Ollie climb the ladder.\n",
	]))
	_f(m, doc + "/shopping_list.txt", _pick(m, [
		"milk\neggs\nbread\nbananas (green ones, they go fast)\nAA batteries x8\nzip ties\nsticky tape (the good kind)\n",
		"flour\nsugar\nbutter\ncocoa (for the cake, NOT for the kids)\ndog food\nspare props for Ollie (the shop has 2-blade and 3-blade, ask)\n",
		"apples\ncheese\ncoffee!!!\ncoffee (again, in case)\nlight bulbs\nsomething for dinner that isn't chili\n",
	]))
	_f(m, doc + "/chores.txt", "WHO DOES WHAT (no trading without a parent present)\n\nMon  dishes: Jamie   bins: Ollie\nTue  dishes: Ollie   bins: Jamie\nWed  dishes: Jamie   feed the cat: Ollie\nThu  dishes: Ollie   feed the cat: Jamie\nFri  pizza night. nobody does dishes. this is the law.\nSat  yard, everyone, then flying\nSun  rest\n")
	_f(m, doc + "/budget.txt", "MONTH         IN      OUT\ngroceries             312\npower                  64\nphone                  29\nprops & batteries      41   (who keeps buying these?)\ncake                   12   (worth it)\n")
	var recipes := {
		"pancakes.txt": "PANCAKES (serves 4, or 2 hungry kids)\n\n1 cup flour\n1 egg\n1 cup milk\n1 spoon sugar\npinch of salt\n\nMix. Rest 5 min. Hot pan, a little butter. Flip when bubbles pop.\nThe first one is always bad. Feed it to the dog.\n",
		"chili.txt": "CHILI (Dad's, \"famous\")\n\n1 lb beans\n1 lb whatever is in the fridge\n2 onions\nchili powder until somebody coughs\n\nSimmer all afternoon. Better the next day. Worse the day after.\n",
		"cake.txt": "CHOCOLATE CAKE (birthday, and occasionally Tuesday)\n\n2 cups flour, 2 cups sugar, 3/4 cup cocoa, 2 eggs, 1 cup milk,\n1/2 cup oil, 1 cup hot coffee (trust it).\n\n350F, 35 minutes. Toothpick comes out clean, you're done.\n",
		"trail_mix.txt": "TRAIL MIX for flying days\n\npeanuts, raisins, those little chocolate drops, pretzels.\nKeep it AWAY from the goggles. Learned that one the hard way.\n",
	}
	var keys = recipes.keys()
	var skip = m.seed_no % keys.size()
	for i in keys.size():
		if i != skip:
			_f(m, doc + "/recipes/" + keys[i], recipes[keys[i]])
	var hw = doc + "/homework"
	_f(m, hw + "/math.txt", _pick(m, [
		"Jamie -- Math, page 42\n\n1. 7 x 8 = 56\n2. 144 / 12 = 12\n3. A drone flies 30 feet up and 12 down. How high? 18 feet\n4. If a battery lasts 4 minutes, how many for an hour? 15 (ask Mom for money)\n",
		"Ollie -- fractions\n\n1/2 + 1/4 = 3/4\n2/3 of 9 props = 6 props\nIf I break 3 props a day, how many days until 12 are gone? 4. (I will be careful.)\n",
	]))
	_f(m, hw + "/essay.txt", _pick(m, [
		"WHAT I DID THIS SUMMER\nby Jamie\n\nThis summer I learned to fly a tiny whoop. At first I crashed into the couch\nevery time. Then I crashed into the couch only sometimes. Now I can fly\naround the kitchen and back without hitting anything except the cat, once,\nand she was fine. My goal is to fly through the barn without touching the\nwalls. Mom says my goal should be to finish this essay.\n",
		"MY HOMETOWN\nby Ollie\n\nMy town is in a valley. There is a river, a falls, a hobby shop, a library\nand a sheriff. The sheriff has a hat. At night there are lights over the\nhills that my sister says are drones and my dad says are planes and my\nmom says are bedtime. I think they are drones. Big ones.\n",
	]))
	var diary := [
		"lights over the ridge again, three of them, in a triangle. not planes.\nplanes don't stop.",
		"something buzzed the barn at 2am. Too big for a whoop. Dog went nuts.",
		"saw a drone carry a whole pumpkin over the river. who does that.",
		"the lights blinked: long short short, long short short. wrote it down.",
		"followed one with the whoop until the battery went. It went east, toward\nthe falls. Lost the signal at the trees.",
		"the sheriff says 'probably the weather balloon'. it was not a balloon.\nballoons do not do loops.",
		"heard humming under the old bridge. Did not go look. Will go look\ntomorrow. In daylight. With the dog.",
	]
	var dtxt := "DRONE SIGHTINGS -- the family diary. Write it ALL down.\n(Ollie: spelling counts.)\n\n"
	var day: int = 3 + m.seed_no % 7
	for i in diary.size():
		if (m.seed_no + i) % 5 == 4:
			continue
		dtxt += "Day %d:\n%s\n\n" % [day, diary[i]]
		day += 1 + (m.seed_no + i * 3) % 4
	_f(m, doc + "/drone_sightings.txt", dtxt)
	_family_story(m)


## Story content for family machines (empty for now).
static func _family_story(_m) -> void:
	pass


static func _office_common(m, who: String) -> void:
	var doc = m.home + "/Documents"
	_f(m, doc + "/memos/coffee.txt", "MEMO\nTo: everyone\nFrom: %s\nRe: the coffee machine\n\nThe coffee machine is not broken. It is descaling. It has been descaling\nsince Tuesday. Please stop hitting it.\n" % who)
	_f(m, doc + "/memos/computer.txt", "MEMO\nRe: this computer\n\nPlease do not install games on the work computer.\nPlease do not play the games that came with the work computer.\nWhoever holds the Snake high score: we know it's you. Well done.\n")


static func _office_shop(m) -> void:
	var doc = m.home + "/Documents"
	_f(m, m.home + "/notes.txt", "order more bread (the drone delivery guy ate the last one)\ncall about the freezer noise\n")
	_office_common(m, "the store")
	var items = [["milk (gallon)", 24, 3.49], ["bread", 18, 2.99], ["eggs (dozen)", 30, 2.79], ["AA batteries (8)", 12, 6.99],
		["zip ties (100)", 40, 4.49], ["bait (worms)", 50, 1.99], ["duct tape", 22, 5.49], ["chili beans", 36, 0.99],
		["propellers (4)", 9, 3.99], ["LiPo bags", 4, 12.99], ["candy bars", 120, 0.89], ["coffee", 15, 7.99]]
	var inv := "item,stock,price\n"
	var r = m.rng()
	for it in items:
		inv += "%s,%d,%.2f\n" % [it[0], int(it[1]) + r.randi_range(-5, 5), it[2]]
	_f(m, doc + "/inventory.csv", inv)
	var who = ["the Hendersons", "the farm up the ridge", "the library", "the sheriff's office", "the hobby shop", "the campground"]
	for i in 4:
		var n = 1040 + m.seed_no % 50 + i
		var cust = _pick(m, who)
		var lines := ""
		var tot := 0.0
		for k in 3:
			var it = _pick(m, items)
			var q = r.randi_range(1, 6)
			lines += "  %-20s x%d  %7.2f\n" % [it[0], q, q * float(it[2])]
			tot += q * float(it[2])
		_f(m, doc + "/invoices/INV-%04d.txt" % n, "VALLEY GENERAL STORE -- INVOICE %d\nBill to: %s\n\n%s\n  TOTAL                    %7.2f\n\nPay when you can. We know where you live (it's a small valley).\n" % [n, cust, lines, tot])
	_office_story(m)


static func _office_sheriff(m) -> void:
	var doc = m.home + "/Documents"
	_f(m, m.home + "/notes.txt", "- new batteries for the radar gun\n- talk to the hobby shop about the drone thing\n- donuts (Friday)\n")
	_office_common(m, "the Sheriff")
	var reports := [
		"Noise complaint. Buzzing over the corn field, 11pm. Responded. Found one\n(1) tiny drone stuck in the scarecrow. Returned to owner (age 9). Warning\nissued (to the scarecrow).",
		"Report of 'lights in formation' over the ridge. Responded. Observed lights.\nLights observed me back. Filed under: weather.",
		"A drone delivered a pie to the station. No note. Pie was excellent.\nInvestigation ongoing. Seeking more pie.",
		"Water tower: someone landed a drone on top and left it there. Third time\nthis month. Climbed up. Did not enjoy it.",
		"Mailbox on Ridge Road knocked over. Suspect: low-flying drone. Witness:\na goat. Goat declined to comment.",
		"Strange humming near the old bridge after dark. Checked with flashlight.\nNothing. Humming stopped when I arrived and resumed when I left.",
	]
	var n = 200 + m.seed_no % 80
	for i in reports.size():
		if (m.seed_no + i) % 4 == 3:
			continue
		_f(m, doc + "/reports/incident_%03d.txt" % n, "VALLEY SHERIFF'S OFFICE -- INCIDENT %d\n\n%s\n" % [n, reports[i]])
		n += 1
	_f(m, doc + "/drone_rules.txt", "VALLEY DRONE RULES (posted at the library)\n\n1. Not over the school during recess.\n2. Not over the cows. The cows have been through enough.\n3. The water tower is NOT a landing pad.\n4. Below the tree line after dark, and lights on.\n5. If it is bigger than a breadbox and has no owner, call the Sheriff.\n")
	_f(m, doc + "/most_wanted.txt", "MOST WANTED (drones, not people)\n\n1. The black quad with the red light. Seen nightly. Fast. Rude.\n2. Whatever stole the Hendersons' laundry.\n3. The pie drone (wanted for questioning, and more pie).\n")
	_office_story(m)


static func _office_hobby(m) -> void:
	var doc = m.home + "/Documents"
	_f(m, m.home + "/notes.txt", "reorder 65mm props (everyone breaks them)\ncheck the printer AGAIN\nsign for the race on Saturday: chalk the gates\n")
	_office_common(m, "the shop")
	var parts = [["props 65mm (4)", 80, 2.99], ["props 40mm (4)", 45, 2.49], ["1S 300mAh LiPo", 60, 5.99],
		["1S 450mAh LiPo", 32, 7.99], ["0802 motor", 24, 9.99], ["tiny whoop frame", 15, 6.49],
		["FPV camera 600TVL", 8, 19.99], ["5.8G VTX 25mW", 11, 14.99], ["goggles (box)", 3, 89.99],
		["LiPo charger 6-port", 6, 24.99], ["zip ties (100)", 40, 4.49], ["canopy, neon", 18, 3.49]]
	var inv := "part,stock,price\n"
	var r = m.rng()
	for it in parts:
		inv += "%s,%d,%.2f\n" % [it[0], maxi(0, int(it[1]) + r.randi_range(-6, 6)), it[2]]
	_f(m, doc + "/inventory.csv", inv)
	var tickets := [
		"Whoop won't arm. Customer says 'it just beeps at me'. Throttle was not\nat zero. Fixed. Charged nothing. Customer embarrassed.",
		"Motor 3 whines. Hair wrapped round the shaft. Cat hair. Again.",
		"Quad flew away, came back on its own the next morning with a leaf in it.\nCustomer wants to know where it went. So do I.",
		"Goggles show only snow. Channel was wrong. Set to R1. Customer cried\nhappy tears.",
		"Frame cracked in three places. Customer: 'I only hit one tree.'\nIt was the same tree three times.",
	]
	var n = 500 + m.seed_no % 100
	for i in tickets.size():
		_f(m, doc + "/repairs/ticket_%d.txt" % (n + i), "REPAIR TICKET %d\n\n%s\n" % [n + i, tickets[i]])
	_f(m, doc + "/lipo_safety.txt", "LIPO SAFETY (read it, sign it, mean it)\n\n- Never charge unattended.\n- Never charge a puffy one. Puffy = done.\n- Storage charge (3.8V) if you won't fly for a week.\n- Fire bag. Every time. Yes, every time.\n- 3.3V under load: LAND.\n")
	_office_story(m)


## Story content for office machines (empty for now).
static func _office_story(_m) -> void:
	pass


## The place for story easter eggs that belong on every machine.
static func _story(m) -> void:
	# The secrets and the story's files (eggs.gd), written while the disk is
	# still being made, so the package database counts them as shipped.
	for mod in m.modules:
		if mod.has_method("fill"):
			mod.fill(m)


# --- ~/Desktop ------------------------------------------------------------------------
# What the desktop shows is this folder (desk.gd draws it), so every machine
# gets the things a real one collects there: the welcome note, a note to
# self, a folder somebody meant to tidy, a picture, a little script, and two
# or three launchers dragged out of the menu. Picked off seed_no, never off
# m.rng(): the generator's draws belong to the files after this, and a new
# folder here must not reshuffle the story's.

static func _sel(m, a: Array, salt := 0):
	return a[absi(m.seed_no * 7 + salt * 13) % a.size()]


static func _launcher(m, path: String, key: String) -> void:
	var a = APPS.get(key, [key, "app", ""])
	_f(m, path, "[Desktop Entry]\nName=%s\nExec=%s\nIcon=%s\nComment=%s\n" % [a[0], key, a[1], a[2]])


static func _desktop(m) -> void:
	var dk: String = m.home + "/Desktop"
	m.mkdir_p(dk, 493, 0)
	_launcher(m, dk + "/Terminal.desktop", "terminal")
	_launcher(m, dk + "/Files.desktop", "files")
	if m.kind == "office":
		var fl := str(m.state.get("flavor", "shop"))
		_launcher(m, dk + "/Calculator.desktop", "calc")
		_f(m, dk + "/todo.txt", {
			"sheriff": "- file the weekend report\n- the water tower is NOT a landing pad (sign?)\n- ask the hobby shop who sells the big ones\n",
			"hobby": "- count the 65mm props (again)\n- race gates: chalk, flags, the good tape\n- the printer. the PRINTER.\n",
		}.get(fl, "- price stickers\n- mop by the freezer\n- tell the drone delivery guy: back door\n"))
		_f(m, dk + "/" + str(_sel(m, ["invoices", "old_stuff", "to_file"], 1)) + "/README",
			"Things to file. Filed: none of them.\n")
		_f(m, dk + "/logo.art", {"sheriff": ART_BADGE, "hobby": ART_PROP}.get(fl, ART_SHOP))
		_f(m, dk + "/open_up.sh", "#!/bin/sh\n# the morning routine\necho \"Good morning. The coffee machine is descaling.\"\nfortune\n", 493)
	else:
		var game: String = _sel(m, ["gsnake", "g2048", "gmines", "gblocks"], 2)
		_launcher(m, dk + "/%s.desktop" % str(APPS.get(game, [game])[0]).replace(" ", "_"), game)
		_f(m, dk + "/" + str(_sel(m, ["todo.txt", "reminders.txt", "note_to_self.txt"], 3)), _sel(m, [
			"- feed the cat\n- props for Ollie (65mm, the shop knows)\n- library books back FRIDAY\n",
			"- charge the whoop batteries BEFORE dinner\n- don't fly in the kitchen\n- fix the gutter\n",
			"- dentist Tuesday\n- the lights over the ridge: ask the sheriff?\n- milk\n",
		], 4))
		var folder: String = _sel(m, ["school", "old_stuff", "photos_to_sort"], 5)
		_f(m, dk + "/" + folder + "/README", "Sort this out one day. (Today is not the day.)\n")
		var pic: int = absi(m.seed_no) % 2
		_f(m, dk + "/" + ["drone.art", "valley.art"][pic], [ART_DRONE, ART_VALLEY][pic])
		_f(m, dk + "/hello.sh", "#!/bin/sh\n# Ollie's first program\necho \"Hello from the family computer!\"\nfortune | cowsay\n", 493)


# --- ~/Pictures -----------------------------------------------------------------------

static func _pictures(m) -> void:
	var pd = m.home + "/Pictures"
	_f(m, pd + "/drone.art", ART_DRONE)
	_f(m, pd + "/valley.art", ART_VALLEY)
	if m.kind == "office":
		var logo = {"sheriff": ART_BADGE, "hobby": ART_PROP, "shop": ART_SHOP}.get(str(m.state.flavor), ART_SHOP)
		_f(m, pd + "/logo.art", logo)
	else:
		_f(m, pd + "/cat.art", ART_CAT)
		_f(m, pd + "/family.art", ART_FAMILY)
	_f(m, pd + "/README", "Pictures on this machine are made of letters.\nThe Image Viewer (open imgview) shows them; `cat` does too.\n")


const ART_DRONE := "        .-.             .-.\n       ( X )-----------( X )\n        '-'\\    ___    /'-'\n            \\  /o o\\  /\n             |=| ^ |=|\n            /  \\___/  \\\n        .-./           \\.-.\n       ( X )-----------( X )\n        '-'             '-'\n\n        my first tiny whoop\n"

const ART_VALLEY := "                 /\\\n        /\\      /  \\        /\\\n       /  \\    /    \\  /\\  /  \\\n      /    \\  /      \\/  \\/    \\\n     /      \\/  ^^    ^^        \\\n  __/   _||_  ~~~~~~~~~~~   ||   \\__\n /     |    |  ~ river ~   _||_      \\\n/______|_[]_|_____~~~______|__|_______\\\n\n            home, the valley\n"

const ART_CAT := "   /\\_/\\\n  ( o.o )\n   > ^ <\n  /     \\\n (       )\n  \\_|_|_/\n\n  the cat (not impressed by drones)\n"

const ART_FAMILY := "   o     o      o    o\n  /|\\   /|\\    /|\\  /|\\\n  / \\   / \\    / \\  / \\\n  Mom   Dad   Jamie Ollie\n\n  (and the cat, who would not stand still)\n"

const ART_BADGE := "      _______\n     /   *   \\\n    | SHERIFF |\n    |  VALLEY |\n     \\_______/\n        | |\n\n   to protect and to serve\n   (and to fetch drones off the water tower)\n"

const ART_PROP := "        __\n       /  \\\n  ____/    \\____\n  ----  ()  ----\n      \\    /\n       \\__/\n\n   THE HOBBY SHOP -- props, motors, advice\n"

const ART_SHOP := "   _______________________\n  |  VALLEY GENERAL STORE |\n  |_______________________|\n  | [] [] |  OPEN  | [] []|\n  |_______|___||___|______|\n\n   milk, bait, batteries, gossip\n"
