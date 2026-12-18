# Drone Adventure
# Copyright (C) 2026 Drone Adventure contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# cmd_net.gd -- the WhoopOS network tools: ping ip ifconfig netstat ss
# traceroute arp links curl wget nslookup host dig.
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for Drone
# Adventure (ping, ip, netstat, ss, traceroute, arp and links were C programs
# in its os/guest/ talking to a simulated network). Here NOTHING leaves the
# game: the "valley LAN" (192.168.7.0/24) is the table below, names resolve
# through the machine's own /etc/hosts (so editing it matters), and anything
# off the LAN is honestly unreachable -- the valley has no internet.

extends RefCounted

## The valley LAN: [address, name, aliases, what it is, answers ping].
const LAN := [
	["192.168.7.1", "router", "gateway router.valley.lan", "the valley router (in the library basement)", true],
	["192.168.7.2", "library", "library.valley.lan ntp", "the town library", true],
	["192.168.7.10", "family-pc", "", "a family computer", true],
	["192.168.7.20", "office-pc", "", "an office computer", true],
	["192.168.7.30", "hobby-printer", "printer", "the hobby shop's printer", true],
	["192.168.7.31", "sheriff-fax", "fax", "the sheriff's fax machine", true],
	["192.168.7.40", "weather", "weather-station", "the weather station on the water tower", true],
	["192.168.7.50", "farm-cam", "cowcam", "the farm's cow camera", true],
]

## Pages the intranet serves: "host/path" -> HTML.
const PAGES := {
	"router/": "<html><title>Valley Router</title><body><h1>Valley Router</h1>\n<p>Status: up. Uptime: longer than anyone remembers.</p>\n<p>Internet: <b>not connected</b> (there is no cable to the valley).</p>\n<p>Devices: 8. One of them is the cow camera.</p>\n<p><a href=\"http://library/\">library</a> | <a href=\"http://weather/\">weather</a></p></body></html>\n",
	"library/": "<html><title>Valley Library</title><body><h1>The Valley Library</h1>\n<p>Open Tue-Sat, 9 to 5. Story time Saturdays at 10.</p>\n<h2>New this month</h2>\n<ul><li>Tiny Whoops for Beginners (2nd copy! the 1st is very overdue)</li>\n<li>Knots for Fishing and Other Emergencies</li>\n<li>Lights in the Sky: A Field Guide</li></ul>\n<p><a href=\"http://library/whoopos/\">WhoopOS help</a> | <a href=\"http://library/hours\">hours</a></p></body></html>\n",
	"library/whoopos/": "<html><title>WhoopOS help</title><body><h1>WhoopOS 95 help desk</h1>\n<p>Did you try `man intro`?</p>\n<p>Did you try turning it off and on again? (Don't. Use `man reboot`.)</p>\n<p>Still stuck: ask at the desk. Bring cookies.</p></body></html>\n",
	"library/hours": "<html><body><h1>Hours</h1><p>Tue-Sat 9-5. Closed when it snows, or when the librarian is flying.</p></body></html>\n",
	"hobby-printer/": "<html><title>HP-ish LaserWhoop 4</title><body><h1>LaserWhoop 4</h1>\n<p>Status: <b>PC LOAD LETTER</b></p>\n<p>Toner: 3%. Paper: present (it says). Jobs waiting: 14.</p>\n<p>Owned by the hobby shop. If you can read this, please do not print\n200 copies of your race times again.</p></body></html>\n",
	"weather/": "<html><title>Weather</title><body><h1>Valley weather (on the water tower)</h1>\n<p>Wind: light, gusting to 'you should land'.</p>\n<p>Temperature: nice.</p>\n<p>Forecast: flying weather until about 4, then rain, then flying weather.</p></body></html>\n",
	"farm-cam/": "<html><title>Cow cam</title><body><h1>COW CAM</h1>\n<pre>\n      ^__^\n      (oo)\\_______\n      (__)\\       )\\/\\\n          ||----w |\n          ||     ||\n</pre><p>Live (well, this morning). Cows present: all of them.</p></body></html>\n",
}


func register(m) -> void:
	for n in ["ping", "traceroute", "nslookup", "host", "dig", "netstat", "ss", "links", "curl", "wget"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/usr/bin/")
	for n in ["ip", "ifconfig", "arp"]:
		m.add_cmd(n, Callable(self, "c_" + n), "/sbin/")


static func mac_of(name: String) -> String:
	var h = absi(hash(name + "eth0"))
	return "00:95:%02x:%02x:%02x:%02x" % [(h >> 24) & 255, (h >> 16) & 255, (h >> 8) & 255, h & 255]


static func my_ip(m) -> String:
	for h in LAN:
		if h[1] == m.host:
			return h[0]
	return "192.168.7.%d" % (100 + m.seed_no % 100)


## name -> address, through this machine's /etc/hosts (so it can be edited
## and broken like a real one). "" when nothing knows the name.
static func resolve(m, name: String) -> String:
	if name == "localhost" or name.begins_with("127."):
		return "127.0.0.1"
	if name == m.host:
		return my_ip(m)
	if _is_ip(name):
		return name
	var n = m.lookup("/etc/hosts")
	if n == null or n.k != "f":
		return ""
	for line in str(n.d).split("\n"):
		var t = line.get_slice("#", 0).strip_edges()
		if t == "":
			continue
		var f = t.replace("\t", " ").split(" ", false)
		if f.size() >= 2 and name in Array(f.slice(1)):
			return f[0]
	return ""


static func _is_ip(s: String) -> bool:
	var p = s.split(".")
	if p.size() != 4:
		return false
	for x in p:
		if not x.is_valid_int() or int(x) < 0 or int(x) > 255:
			return false
	return true


static func _host_at(ip: String) -> Array:
	for h in LAN:
		if h[0] == ip:
			return h
	return []


## Whether an address is somewhere this machine can reach at all.
static func _on_lan(ip: String) -> bool:
	return ip.begins_with("192.168.7.") or ip.begins_with("127.")


func _rtt(p, ip: String) -> int:
	if ip.begins_with("127.") or ip == my_ip(p.m):
		return 0
	return 1 + absi(hash(ip)) % 4 + p.m.rng().randi_range(0, 2)


func c_ping(p) -> int:
	var count := 3
	var host := ""
	var i := 0
	while i < p.args.size():
		var a: String = p.args[i]
		if a == "-c" and i + 1 < p.args.size():
			count = clampi(int(p.args[i + 1]), 1, 20)
			i += 2
			continue
		if a.begins_with("-"):
			p.warn("ping: no such option: " + a)
			p.warn("usage: ping [-c count] <address or name>")
			return 2
		host = a
		i += 1
	if host == "":
		p.warn("usage: ping [-c count] <address or name>")
		return 2
	var ip = resolve(p.m, host)
	if ip == "":
		p.say("ping: cannot resolve %s: no answer from the resolver" % host)
		p.say("  the router only knows the valley; `cat /etc/hosts` for what it knows.")
		return 2
	p.say("PING %s%s: 16 data bytes" % [host, "" if host == ip else " (%s)" % ip])
	if not _on_lan(ip):
		p.say("ping: network is unreachable -- this machine has no route to " + ip)
		p.say("  the valley has no internet. `ip route` shows the only way out: nowhere.")
		return 1
	var h = _host_at(ip)
	var alive = ip.begins_with("127.") or ip == my_ip(p.m) or (not h.is_empty() and h[4])
	var got := 0
	for k in count:
		if alive:
			p.say("  seq=%d reply from %s time=%d ms" % [k + 1, ip, _rtt(p, ip)])
			got += 1
		else:
			p.say("  seq=%d no answer -- it went out and nothing came back" % (k + 1))
	p.say("--- %s ping statistics ---" % host)
	p.say("%d sent, %d received, %d%% loss" % [count, got, (count - got) * 100 / count])
	return 0 if got > 0 else 1


func c_traceroute(p) -> int:
	if p.args.is_empty():
		p.warn("usage: traceroute <address or name>")
		return 2
	var host: String = p.args[p.args.size() - 1]
	var ip = resolve(p.m, host)
	if ip == "":
		p.say("traceroute: unknown host " + host)
		return 2
	p.say("traceroute to %s (%s), 8 hops max" % [host, ip])
	if not _on_lan(ip):
		p.say(" 1  router (192.168.7.1)  %d ms" % _rtt(p, "192.168.7.1"))
		p.say(" 2  * * *   (the router has nowhere to send it: the valley has no internet)")
		return 1
	var h = _host_at(ip)
	p.say(" 1  %s (%s)  %d ms" % [h[1] if not h.is_empty() else host, ip, _rtt(p, ip)])
	return 0


func c_nslookup(p) -> int:
	if p.args.is_empty():
		p.warn("usage: nslookup <name>")
		return 1
	var name: String = p.args[0]
	var ip = resolve(p.m, name)
	p.say("Server:    192.168.7.1")
	p.say("Address:   192.168.7.1#53")
	p.say("")
	if ip == "":
		p.say("** server can't find %s: NXDOMAIN" % name)
		p.say("   (the router knows the valley and nothing past the hills)")
		return 1
	p.say("Name:    " + name)
	p.say("Address: " + ip)
	return 0


func c_host(p) -> int:
	if p.args.is_empty():
		p.warn("usage: host <name>")
		return 1
	var ip = resolve(p.m, p.args[0])
	if ip == "":
		p.say("Host %s not found: 3(NXDOMAIN)" % p.args[0])
		return 1
	p.say("%s has address %s" % [p.args[0], ip])
	return 0


func c_dig(p) -> int:
	var name = p.args[0] if not p.args.is_empty() else "."
	var ip = resolve(p.m, name)
	p.say("; <<>> WhoopDiG 9.5 <<>> " + name)
	p.say(";; QUESTION SECTION:")
	p.say(";%s.\t\tIN\tA" % name)
	p.say("")
	if ip != "":
		p.say(";; ANSWER SECTION:")
		p.say("%s.\t3600\tIN\tA\t%s" % [name, ip])
	else:
		p.say(";; status: NXDOMAIN (the router has never heard of it)")
	p.say("")
	p.say(";; SERVER: 192.168.7.1#53(router)")
	return 0 if ip != "" else 1


func c_ip(p) -> int:
	var what = p.args[0] if not p.args.is_empty() else ""
	var me = my_ip(p.m)
	match what:
		"a", "addr", "address":
			p.say("1: lo: <LOOPBACK,UP> mtu 16436")
			p.say("    inet 127.0.0.1/8 scope host lo")
			p.say("2: eth0: <BROADCAST,UP,LOWER_UP> mtu 1500")
			p.say("    link/ether " + mac_of(p.m.host))
			p.say("    inet %s/24 brd 192.168.7.255 scope global eth0" % me)
		"r", "route":
			p.say("default via 192.168.7.1 dev eth0")
			p.say("192.168.7.0/24 dev eth0 proto kernel scope link src " + me)
			p.say("# (the router's own default route goes nowhere: the valley has no internet)")
		"l", "link":
			p.say("1: lo: <LOOPBACK,UP> mtu 16436 state UNKNOWN")
			p.say("2: eth0: <BROADCAST,UP,LOWER_UP> mtu 1500 state UP")
			p.say("    link/ether " + mac_of(p.m.host))
		"n", "neigh", "neighbor", "neighbour":
			for h in _neighbours(p.m):
				p.say("%s dev eth0 lladdr %s REACHABLE" % [h[0], mac_of(h[1])])
		_:
			p.warn("usage: ip addr | ip route | ip link | ip neigh")
			return 1
	return 0


static func _neighbours(m) -> Array:
	var out: Array = []
	for h in LAN:
		if h[1] != m.host and h[1] in ["router", "library", "hobby-printer", "weather"]:
			out.append(h)
	return out


func c_ifconfig(p) -> int:
	p.say("eth0      Link encap:Ethernet  HWaddr " + mac_of(p.m.host))
	p.say("          inet addr:%s  Bcast:192.168.7.255  Mask:255.255.255.0" % my_ip(p.m))
	p.say("          UP BROADCAST RUNNING  MTU:1500")
	var up = int(p.m.uptime_s())
	p.say("          RX packets:%d  TX packets:%d" % [up * 3 + 1200, up * 2 + 800])
	p.say("")
	p.say("lo        Link encap:Local Loopback")
	p.say("          inet addr:127.0.0.1  Mask:255.0.0.0")
	p.say("          UP LOOPBACK RUNNING  MTU:16436")
	return 0


func c_arp(p) -> int:
	p.say("Address          HWtype  HWaddress           Iface")
	for h in _neighbours(p.m):
		p.say("%-16s ether   %s   eth0" % [h[0], mac_of(h[1])])
	return 0


func c_netstat(p) -> int:
	var fl = p.flags()[0]
	if fl.find("r") >= 0:
		p.say("Kernel IP routing table")
		p.say("Destination     Gateway         Genmask         Iface")
		p.say("0.0.0.0         192.168.7.1     0.0.0.0         eth0")
		p.say("192.168.7.0     0.0.0.0         255.255.255.0   eth0")
		return 0
	if fl.find("i") >= 0:
		var up = int(p.m.uptime_s())
		p.say("Iface   MTU    RX-OK  TX-OK  Flg")
		p.say("eth0    1500   %5d  %5d  BRU" % [up * 3 % 99999, up * 2 % 99999])
		p.say("lo      16436     12     12  LRU")
		return 0
	_sockets(p, "netstat")
	return 0


func c_ss(p) -> int:
	_sockets(p, "ss")
	return 0


func _sockets(p, style: String) -> void:
	var me = my_ip(p.m)
	var rows := [["tcp", "0.0.0.0:631", "0.0.0.0:*", "LISTEN", "printd"],
		["udp", "0.0.0.0:5658", "0.0.0.0:*", "", "whoopd"],
		["udp", me + ":123", "192.168.7.2:123", "ESTABLISHED", "timed"],
		["udp", "0.0.0.0:514", "0.0.0.0:*", "", "syslogd"]]
	if style == "ss":
		p.say("Netid State       Local Address:Port      Peer Address:Port   Process")
		for r in rows:
			p.say("%-5s %-11s %-23s %-19s %s" % [r[0], r[3] if r[3] != "" else "UNCONN", r[1], r[2], r[4]])
		return
	p.say("Active Internet connections (servers and established)")
	p.say("Proto Local Address          Foreign Address        State        Program")
	for r in rows:
		p.say("%-5s %-22s %-22s %-12s %s" % [r[0], r[1], r[2], r[3], r[4]])


# --- the intranet -------------------------------------------------------------------

## "http://host/path" -> [host, path] (path always starts with "/").
static func _url(u: String) -> Array:
	var s = u
	for pre in ["http://", "https://"]:
		if s.begins_with(pre):
			s = s.substr(pre.length())
	var cut = s.find("/")
	var host = s if cut < 0 else s.substr(0, cut)
	var path = "/" if cut < 0 else s.substr(cut)
	return [host.get_slice(":", 0), path]


## The page at a URL: [status, body, why]. status 200, 404 or 0 (unreachable).
func _fetch(p, u: String) -> Array:
	var hp = _url(u)
	var ip = resolve(p.m, hp[0])
	if ip == "":
		return [0, "", "Could not resolve host: %s (the valley has no internet)" % hp[0]]
	if not _on_lan(ip):
		return [0, "", "Failed to connect to %s: Network is unreachable (no internet in the valley)" % hp[0]]
	var h = _host_at(ip)
	if h.is_empty():
		if ip == my_ip(p.m) or ip.begins_with("127."):
			return [0, "", "Failed to connect to %s port 80: Connection refused (no web server here)" % hp[0]]
		return [0, "", "Failed to connect to %s: No route to host" % hp[0]]
	var key = str(h[1]) + str(hp[1])
	if PAGES.has(key):
		return [200, PAGES[key], ""]
	if PAGES.has(str(h[1]) + "/"):
		return [404, "<html><body><h1>404 Not Found</h1><p>Nothing at %s. Try /</p></body></html>\n" % hp[1], ""]
	return [0, "", "Failed to connect to %s port 80: Connection refused (%s has no web server)" % [hp[0], h[3]]]


func c_curl(p) -> int:
	var urls = p.flags()[1]
	if urls.is_empty():
		p.warn("curl: try 'curl http://library/'")
		return 2
	var r = _fetch(p, urls[0])
	if r[0] == 0:
		p.warn("curl: " + r[2])
		return 7
	p.put(r[1])
	return 0 if r[0] == 200 else 22


func c_wget(p) -> int:
	var urls = p.flags()[1]
	if urls.is_empty():
		p.warn("wget: missing URL")
		return 1
	var u: String = urls[0]
	p.say("--  " + u)
	var r = _fetch(p, u)
	if r[0] == 0:
		p.say("wget: " + r[2])
		return 4
	if r[0] != 200:
		p.say("HTTP request sent, awaiting response... 404 Not Found")
		return 8
	var name = _url(u)[1].get_file()
	if name == "":
		name = "index.html"
	var why = p.m.write(p.path(name), r[1])
	if why != "":
		p.say("wget: %s: %s" % [name, why])
		return 3
	p.say("HTTP request sent, awaiting response... 200 OK")
	p.say("Saving to: '%s'   %d bytes   (at 10 Mbit/s, instantly)" % [name, str(r[1]).length()])
	return 0


func c_links(p) -> int:
	var urls = p.flags()[1]
	var u = urls[0] if not urls.is_empty() else "http://library/"
	var r = _fetch(p, u)
	if r[0] == 0:
		p.say("links: " + r[2])
		return 1
	p.put(render(r[1]))
	return 0


## A very small HTML-to-text: headings in capitals, links numbered.
static func render(html: String) -> String:
	var links: PackedStringArray = []
	var re_a = RegEx.create_from_string("<a href=\"([^\"]*)\">(.*?)</a>")
	var out = html
	var guard := 0
	var mt = re_a.search(out)
	while mt != null and guard < 50:
		guard += 1
		links.append(mt.get_string(1))
		out = out.substr(0, mt.get_start()) + "[%d]%s" % [links.size(), mt.get_string(2)] + out.substr(mt.get_end())
		mt = re_a.search(out)
	var re_h = RegEx.create_from_string("<h[12]>(.*?)</h[12]>")
	mt = re_h.search(out)
	guard = 0
	while mt != null and guard < 20:
		guard += 1
		out = out.substr(0, mt.get_start()) + "\n" + mt.get_string(1).to_upper() + "\n" + out.substr(mt.get_end())
		mt = re_h.search(out)
	out = out.replace("<li>", "\n  * ").replace("</p>", "\n").replace("<title>", "== ").replace("</title>", " ==\n")
	out = RegEx.create_from_string("<[^>]*>").sub(out, "", true)
	var lines: PackedStringArray = []
	for l in out.split("\n"):
		if l.strip_edges() != "" or (lines.size() > 0 and lines[lines.size() - 1] != ""):
			lines.append(l.strip_edges(false, true))
	var s = "\n".join(lines).strip_edges() + "\n"
	if not links.is_empty():
		s += "\nLinks:\n"
		for i in links.size():
			s += "  [%d] %s\n" % [i + 1, links[i]]
	return s
