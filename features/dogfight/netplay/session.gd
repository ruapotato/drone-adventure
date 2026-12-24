extends Node
## Online dogfights: one node at /root/ArenaNet on every computer in the
## match, carrying the lobby and the match messages between them.
##
## Who decides what:
##   - every player flies their own drone on their own computer (the flight
##     model is untouched and their sticks have no network lag) and reports
##     where it is about thirty times a second;
##   - a player's own shots are judged on their own screen: what they hit
##     there is claimed to the host, which checks it is plausible and applies
##     the damage;
##   - the host owns everything else: hit points, pickups, the clock, the
##     score, relaunches and any club pilots filling empty seats. It sends a
##     snapshot of that twenty times a second and the events in between.
##
## Two ways to be connected, the same messages over both:
##   - "lan":   Godot's ENet peer on PORT. Hosts announce themselves on the
##              local network (UDP broadcast, BEACON_PORT) so joining needs no
##              typing; an address can also be typed for a game further away.
##   - "steam": GodotSteam's SteamMultiplayerPeer through a Steam lobby
##              (netplay/steam_link.gd): invites, friends joining, and public
##              lobbies for a quick match. Only there if Steam is.
##
## The arena's own side of this is the "Online play" section of arena.gd.

const Data = preload("res://features/dogfight/arena_data.gd")

const PROTO := 1              # bumped whenever the messages change: different numbers cannot play together
const PORT := 24870
const BEACON_PORT := 24871
const BEACON_TAG := "drone-adventure-arena"
const MAX_PLAYERS := 4
const SNAP_HZ := 20.0
const STATE_HZ := 30.0
const HELLO_WAIT := 30.0      # seconds a guest waits for the host's first answer
const NODE_NAME := "ArenaNet"
## A colour per seat (none of them the gold a player sees their own whoop in).
const COLORS := [Color(0.35, 0.85, 1.0), Color(1.0, 0.45, 0.8), Color(0.55, 1.0, 0.5), Color(1.0, 0.5, 0.25)]
const TARGETS := [3, 5, 7, 10]

signal lobby_changed          # the players or the settings changed
signal hosts_changed          # the list of games heard on the local network changed
signal closed(reason: String) # the connection is over (reason: words for the player; "" when they left themselves)

var arena = null
var active := false
var is_host := false
var transport := ""           # "lan" or "steam"
var status := ""              # words for the lobby page while connecting
var players := {}             # peer id -> {"name": String, "slot": int}
var cfg := {"venue": "gym", "target": 5, "fill": 0, "difficulty": 1, "public": false}
var in_match := false         # the host has a match running
var playing := false          # this computer is in it
var my_name := "Pilot"
var hosts := {}               # "ip" -> {"name", "n", "max", "venue", "port", "seen" (msec)}
var steam = null              # netplay/steam_link.gd, when Steam is there
var stat_snaps := 0
var stat_states := 0

var _snap_t := 0.0
var _hello_t := 0.0
var _state_t := 0.0
var _beacon: PacketPeerUDP = null
var _beacon_t := 0.0
var _listen: PacketPeerUDP = null
var _roster: Array = []
var _fid_of := {}             # peer id -> fighter id, for the match that is running


static func find(tree: SceneTree):
	return tree.root.get_node_or_null(NODE_NAME)


static func obtain(tree: SceneTree):
	var s = tree.root.get_node_or_null(NODE_NAME)
	if s == null:
		s = load("res://features/dogfight/netplay/session.gd").new()
		s.name = NODE_NAME
		tree.root.add_child(s)
	return s


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	var SteamLink = load("res://features/dogfight/netplay/steam_link.gd")
	if SteamLink != null:
		steam = SteamLink.new()
		steam.name = "steam"
		steam.session = self
		add_child(steam)


func _exit_tree() -> void:
	_drop_peer()
	stop_listening()


static func clean_name(s: String) -> String:
	var out = ""
	for ch in s.strip_edges():
		var c = ch.unicode_at(0)
		if c >= 32 and c != 127 and ch != "[" and ch != "]":
			out += ch
	out = out.substr(0, 16).strip_edges()
	return out if out != "" else "Pilot"


func my_id() -> int:
	return multiplayer.get_unique_id() if active and is_inside_tree() else 0


func steam_ready() -> bool:
	return steam != null and steam.ready()


# =============================================================================
# Hosting and joining
# =============================================================================

func host_lan(p_name: String) -> String:
	close()
	var peer = ENetMultiplayerPeer.new()
	var err = peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		return "Could not open port %d (is another game already hosting on this computer?)" % PORT
	_begin_host("lan", peer, p_name)
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon.set_dest_address("255.255.255.255", BEACON_PORT)
	_beacon_t = 0.0
	return ""


func join_lan(address: String, p_name: String, port := PORT) -> String:
	close()
	var peer = ENetMultiplayerPeer.new()
	var err = peer.create_client(address.strip_edges(), port)
	if err != OK:
		return "That address did not work."
	_begin_guest("lan", peer, p_name)
	return ""


## (steam_link.gd calls these two once its lobby exists / is joined.)
func _begin_host(kind: String, peer: MultiplayerPeer, p_name: String) -> void:
	transport = kind
	my_name = clean_name(p_name)
	multiplayer.multiplayer_peer = peer
	active = true
	is_host = true
	in_match = false
	playing = false
	players = {1: {"name": my_name, "slot": 0}}
	status = ""
	if arena != null and is_instance_valid(arena):
		cfg["venue"] = arena.venue
	lobby_changed.emit()


func _begin_guest(kind: String, peer: MultiplayerPeer, p_name: String) -> void:
	transport = kind
	my_name = clean_name(p_name)
	multiplayer.multiplayer_peer = peer
	active = true
	is_host = false
	in_match = false
	playing = false
	players = {}
	status = "Connecting…"
	lobby_changed.emit()


func _drop_peer() -> void:
	if _beacon != null:
		_beacon.close()
		_beacon = null
	var mp = get_multiplayer() if is_inside_tree() else null      # (none any more while the game is quitting)
	if mp != null and mp.multiplayer_peer != null and not (mp.multiplayer_peer is OfflineMultiplayerPeer):
		mp.multiplayer_peer.close()
		mp.multiplayer_peer = OfflineMultiplayerPeer.new()


## Ends the connection from this side (leaving the lobby or the arena).
func close(reason := "") -> void:
	var was = active
	if steam != null:
		steam.leave()
	_drop_peer()
	active = false
	is_host = false
	in_match = false
	playing = false
	players = {}
	_roster = []
	_fid_of = {}
	status = ""
	transport = ""
	if was:
		if arena != null and is_instance_valid(arena):
			arena.online_closed(reason)
		closed.emit(reason)


func _on_connected() -> void:
	status = "Joining…"
	print("[net] connected, saying hello")
	c_hello.rpc_id(1, PROTO, my_name)
	lobby_changed.emit()


func _on_failed() -> void:
	close("Could not reach that game.")


func _on_server_gone() -> void:
	close("The host has left.")


func _on_peer_connected(_id: int) -> void:
	pass      # (a guest counts once it has said hello)


func _on_peer_disconnected(id: int) -> void:
	if not is_host or not players.has(id):
		return
	players.erase(id)
	if _fid_of.has(id):
		var fid = int(_fid_of[id])
		_fid_of.erase(id)
		if in_match and arena != null and is_instance_valid(arena):
			arena.online_drop(fid)
	_send_lobby()


func _free_slot() -> int:
	for s in MAX_PLAYERS:
		var used = false
		for id in players:
			if int(players[id].slot) == s:
				used = true
		if not used:
			return s
	return -1


@rpc("any_peer", "call_remote", "reliable")
func c_hello(proto: int, p_name: String) -> void:
	if not is_host:
		return
	var id = multiplayer.get_remote_sender_id()
	var why = ""
	if proto != PROTO:
		why = "That game is a different version of Drone Adventure."
	elif players.size() >= MAX_PLAYERS or _free_slot() < 0:
		why = "That game is full."
	if why != "":
		s_refuse.rpc_id(id, why)
		get_tree().create_timer(0.5, true, false, true).timeout.connect(func():
			if active and is_host and multiplayer.multiplayer_peer != null and id in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	players[id] = {"name": clean_name(p_name), "slot": _free_slot()}
	print("[net] a guest joined, ", players.size(), " in the lobby")
	_send_lobby()


@rpc("authority", "call_remote", "reliable")
func s_refuse(why: String) -> void:
	close(why)


# =============================================================================
# The lobby
# =============================================================================

func _send_lobby() -> void:
	if not is_host:
		return
	for id in players:
		if id != 1:
			s_lobby.rpc_id(id, players, cfg, in_match)
	if steam != null:
		steam.lobby_updated()
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func s_lobby(p_players: Dictionary, p_cfg: Dictionary, p_in_match: bool) -> void:
	players = p_players
	cfg = p_cfg
	in_match = p_in_match
	status = ""
	if arena != null and is_instance_valid(arena) and not playing:
		arena.online_lobby_venue(str(cfg.get("venue", "gym")))
	lobby_changed.emit()


## The host changes a setting (venue, target, fill, difficulty, public).
func set_cfg(key: String, value) -> void:
	if not is_host:
		return
	cfg[key] = value
	if key == "venue" and arena != null and is_instance_valid(arena) and not playing:
		arena.online_lobby_venue(str(value))
	_send_lobby()


func player_list() -> Array:
	var ids = players.keys()
	ids.sort_custom(func(a, b): return int(players[a].slot) < int(players[b].slot))
	var out = []
	for id in ids:
		out.append({"id": id, "name": str(players[id].name), "slot": int(players[id].slot), "me": id == my_id(), "host": id == 1})
	return out


# =============================================================================
# The match
# =============================================================================

static func call_sign(p_name: String) -> String:
	return clean_name(p_name).to_upper().substr(0, 10)


## The host starts a match for everyone in the lobby.
func start_match() -> void:
	if not is_host or arena == null or not is_instance_valid(arena):
		return
	var roster = []
	_fid_of = {}
	var fid = 0
	for p in player_list():
		roster.append({"fid": fid, "peer": int(p.id), "human": true, "name": str(p.name), "call": call_sign(str(p.name)),
			"color": COLORS[int(p.slot) % COLORS.size()], "pilot": ""})
		_fid_of[int(p.id)] = fid
		fid += 1
	var pool = Data.ARCADE_POOL.duplicate()
	for i in clampi(int(cfg.get("fill", 0)), 0, MAX_PLAYERS - roster.size()):
		var pid = str(pool[randi() % pool.size()])
		pool.erase(pid)
		var sheet: Dictionary = Data.PILOTS[pid]
		roster.append({"fid": fid, "peer": 0, "human": false, "name": str(sheet.name), "call": str(sheet["call"]), "color": sheet.color, "pilot": pid})
		fid += 1
	var mc = {"venue": str(cfg.get("venue", "gym")), "target": int(cfg.get("target", 5)), "time": 600.0,
		"difficulty": int(cfg.get("difficulty", 1)), "roster": roster}
	_roster = roster
	in_match = true
	playing = true
	for id in players:
		if id != 1:
			s_start.rpc_id(id, mc)
	_send_lobby()
	_snap_t = 0.0
	arena.begin_online(mc, true, 1)


@rpc("authority", "call_remote", "reliable")
func s_start(mc: Dictionary) -> void:
	if arena == null or not is_instance_valid(arena):
		return
	_roster = mc.roster
	in_match = true
	playing = true
	_state_t = 0.0
	arena.begin_online(mc, false, my_id())


## The host's match is over and everyone is back in the lobby.
func match_done() -> void:
	playing = false
	if is_host:
		in_match = false
		_fid_of = {}
		_send_lobby()


func _peers_in_match() -> Array:
	var out = []
	for id in _fid_of:
		if id != 1 and players.has(id):
			out.append(id)
	return out


## Host: something happened that every screen shows (see arena.online_event).
func send_event(kind: String, args: Array, skip_peer := 0) -> void:
	if not is_host or not in_match:
		return
	for id in _peers_in_match():
		if id != skip_peer:
			s_event.rpc_id(id, kind, args)


@rpc("authority", "call_remote", "reliable")
func s_event(kind: String, args: Array) -> void:
	if playing and arena != null and is_instance_valid(arena):
		arena.online_event(kind, args)


@rpc("authority", "call_remote", "unreliable_ordered")
func s_snap(snap: Array) -> void:
	stat_snaps += 1
	if playing and arena != null and is_instance_valid(arena):
		arena.online_apply(snap)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func c_state(data: Array) -> void:
	if not is_host or not in_match:
		return
	var id = multiplayer.get_remote_sender_id()
	stat_states += 1
	if _fid_of.has(id) and arena != null and is_instance_valid(arena):
		arena.online_remote_state(int(_fid_of[id]), data)


## Guest: one of my rounds left the gun (so the others can see it fly).
func send_shot(args: Array) -> void:
	if active and not is_host and playing:
		c_shot.rpc_id(1, args)


@rpc("any_peer", "call_remote", "reliable")
func c_shot(args: Array) -> void:
	if not is_host or not in_match:
		return
	var id = multiplayer.get_remote_sender_id()
	if _fid_of.has(id) and arena != null and is_instance_valid(arena):
		arena.online_shot_in(int(_fid_of[id]), args)


## Guest: one of my rounds landed on somebody, on my screen.
func send_claim(victim_fid: int, point: Vector3) -> void:
	if active and not is_host and playing:
		c_hit.rpc_id(1, victim_fid, point)


@rpc("any_peer", "call_remote", "reliable")
func c_hit(victim_fid: int, point: Vector3) -> void:
	if not is_host or not in_match:
		return
	var id = multiplayer.get_remote_sender_id()
	if _fid_of.has(id) and arena != null and is_instance_valid(arena):
		arena.online_claim(int(_fid_of[id]), victim_fid, point)


func _physics_process(delta: float) -> void:
	if not active or not playing or arena == null or not is_instance_valid(arena):
		return
	if is_host:
		_snap_t -= delta
		if _snap_t <= 0.0:
			_snap_t += 1.0 / SNAP_HZ
			if _snap_t < 0.0:
				_snap_t = 0.0
			var peers = _peers_in_match()
			if not peers.is_empty() and arena.online == "host":
				var snap = arena.online_snapshot()
				for id in peers:
					s_snap.rpc_id(id, snap)
	else:
		_state_t -= delta
		if _state_t <= 0.0:
			_state_t += 1.0 / STATE_HZ
			if _state_t < 0.0:
				_state_t = 0.0
			if arena.online == "guest":
				var st = arena.online_my_state()
				if not st.is_empty():
					c_state.rpc_id(1, st)


# =============================================================================
# Finding games on the local network
# =============================================================================

func start_listening() -> void:
	if _listen != null:
		return
	_listen = PacketPeerUDP.new()
	if _listen.bind(BEACON_PORT) != OK:
		_listen = null        # (another copy of the game on this computer has it: type the address instead)
	hosts = {}


func stop_listening() -> void:
	if _listen != null:
		_listen.close()
		_listen = null


func _process(delta: float) -> void:
	# A guest the host never answered (no route to it, or it went away).
	_hello_t = _hello_t + delta if active and not is_host and players.is_empty() else 0.0
	if _hello_t > HELLO_WAIT:
		print("[net] no answer from the host (", status, ")")
		close("Could not reach that game.")
	# A match with other people in it cannot stop for one of them: the pause screen opens, the game goes on.
	if playing and arena != null and is_instance_valid(arena) and arena.online != "" and get_tree().paused and not arena.menu.visible:
		get_tree().paused = false
	if _beacon != null and active and is_host:
		_beacon_t -= delta
		if _beacon_t <= 0.0:
			_beacon_t = 1.0
			var msg = {"g": BEACON_TAG, "p": PROTO, "name": my_name, "n": players.size(), "max": MAX_PLAYERS,
				"venue": str(cfg.get("venue", "gym")), "port": PORT, "busy": in_match}
			_beacon.put_packet(JSON.stringify(msg).to_utf8_buffer())
	if _listen != null:
		var changed = false
		while _listen.get_available_packet_count() > 0:
			var raw = _listen.get_packet()
			var ip = _listen.get_packet_ip()
			if raw.size() > 600:
				continue
			var d = JSON.parse_string(raw.get_string_from_utf8())
			if not (d is Dictionary) or str(d.get("g", "")) != BEACON_TAG or int(d.get("p", -1)) != PROTO:
				continue
			var row = {"name": clean_name(str(d.get("name", ""))), "n": int(d.get("n", 1)), "max": int(d.get("max", MAX_PLAYERS)),
				"venue": str(d.get("venue", "gym")), "port": int(d.get("port", PORT)), "busy": bool(d.get("busy", false)), "seen": Time.get_ticks_msec()}
			if not hosts.has(ip) or str(hosts[ip].name) != row.name or int(hosts[ip].n) != row.n or str(hosts[ip].venue) != row.venue or bool(hosts[ip].busy) != row.busy:
				changed = true
			hosts[ip] = row
		var now = Time.get_ticks_msec()
		for ip in hosts.keys():
			if now - int(hosts[ip].seen) > 3500:
				hosts.erase(ip)
				changed = true
		if changed:
			hosts_changed.emit()
