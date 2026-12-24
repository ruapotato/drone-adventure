extends Node
## The Steam side of online dogfights: lobbies (so friends can be invited and
## can join from the friends list), a public lobby list for a quick match
## against anyone, and the SteamMultiplayerPeer that carries session.gd's
## messages through Valve's relays (no ports to open, no addresses shown).
##
## Like the achievements bridge there is no hard dependency: Steam is only
## ever reached through the "Steam" singleton with call(), so the game runs
## the same without the GodotSteam add-on or without Steam running, and then
## ready() is false and the menu does not offer any of this.
##
## Steam itself is initialised by features/achievements/steam_bridge.gd.

const LOBBY_PRIVATE := 0
const LOBBY_FRIENDS := 1
const LOBBY_PUBLIC := 2
const TAG := "drone-adventure-arena"

signal failed(why: String)

var session = null
var S: Object = null
var lobby_id := 0
var busy := ""                # "", "hosting", "joining", "searching"
var _public := false
var _host_after_search := false
var _busy_t := 0.0

const ANSWER_WAIT := 20.0     # seconds Steam gets to answer before we say so


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if Engine.has_singleton("Steam"):
		S = Engine.get_singleton("Steam")
	if S == null:
		set_process(false)
		return
	for pair in [["lobby_created", _on_created], ["lobby_joined", _on_joined], ["lobby_match_list", _on_list]]:
		if S.has_signal(pair[0]):
			S.connect(pair[0], pair[1])


func ready() -> bool:
	if S == null or not ClassDB.class_exists("SteamMultiplayerPeer"):
		return false
	if S.has_method("isSteamRunning") and not S.call("isSteamRunning"):
		return false
	return bool(S.call("loggedOn")) if S.has_method("loggedOn") else false


func persona() -> String:
	return str(S.call("getPersonaName")) if ready() else "Pilot"


## The lobby menu pauses the game, and with it the achievements bridge that
## normally pumps Steam's callbacks: pump them here while this is in use.
func _process(delta: float) -> void:
	_busy_t = _busy_t + delta if busy != "" else 0.0
	if _busy_t > ANSWER_WAIT:
		print("[net] no answer from Steam while ", busy)
		leave()
		failed.emit("Steam did not answer. Try again.")
		return
	if S != null and (busy != "" or lobby_id != 0) and S.has_method("run_callbacks"):
		S.call("run_callbacks")


func host(public: bool) -> void:
	if not ready():
		failed.emit("Steam is not running.")
		return
	leave()
	_public = public
	busy = "hosting"
	S.call("createLobby", LOBBY_PUBLIC if public else LOBBY_FRIENDS, session.MAX_PLAYERS)


func join(id: int) -> void:
	if not ready():
		failed.emit("Steam is not running.")
		return
	leave()
	busy = "joining"
	S.call("joinLobby", id)


## Any open public game, anywhere; if there is none, host one and wait.
func quick_match() -> void:
	if not ready():
		failed.emit("Steam is not running.")
		return
	leave()
	busy = "searching"
	_host_after_search = true
	S.call("addRequestLobbyListStringFilter", "game", TAG, 0)
	S.call("addRequestLobbyListStringFilter", "proto", str(session.PROTO), 0)
	S.call("addRequestLobbyListStringFilter", "open", "1", 0)
	if S.has_method("addRequestLobbyListFilterSlotsAvailable"):
		S.call("addRequestLobbyListFilterSlotsAvailable", 1)
	S.call("addRequestLobbyListDistanceFilter", 3)      # worldwide
	S.call("requestLobbyList")


func invite() -> void:
	if ready() and lobby_id != 0:
		S.call("activateGameOverlayInviteDialog", lobby_id)


func leave() -> void:
	if S != null and lobby_id != 0:
		S.call("leaveLobby", lobby_id)
	lobby_id = 0
	busy = ""


## The host's lobby changed (players, venue, a match starting): what the
## public list and the friends list show.
func lobby_updated() -> void:
	if S == null or lobby_id == 0 or session == null or not session.is_host:
		return
	S.call("setLobbyData", lobby_id, "game", TAG)
	S.call("setLobbyData", lobby_id, "proto", str(session.PROTO))
	S.call("setLobbyData", lobby_id, "name", str(session.my_name))
	S.call("setLobbyData", lobby_id, "venue", str(session.cfg.get("venue", "gym")))
	var open = _public and not session.in_match and session.players.size() < session.MAX_PLAYERS
	S.call("setLobbyData", lobby_id, "open", "1" if open else "0")
	S.call("setLobbyJoinable", lobby_id, session.players.size() < session.MAX_PLAYERS)


func _on_created(result: int, id: int) -> void:
	if busy != "hosting":
		return
	busy = ""
	if result != 1:
		failed.emit("Steam could not open a lobby.")
		return
	var peer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err = peer.call("host_with_lobby", id)
	if err != OK:
		S.call("leaveLobby", id)
		failed.emit("Steam could not start hosting.")
		return
	lobby_id = id
	session._begin_host("steam", peer, persona())
	session.cfg["public"] = _public
	lobby_updated()


func _on_joined(id: int, _permissions: int, _locked: bool, response: int) -> void:
	if busy != "joining":
		return      # (the host hears this for its own lobby too)
	busy = ""
	print("[net] lobby answer: ", response)
	if response != 1:
		failed.emit("That game is full or has gone.")
		return
	var peer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err = peer.call("connect_to_lobby", id)
	print("[net] connecting to the host: ", err)
	if err != OK:
		S.call("leaveLobby", id)
		failed.emit("Could not reach that game.")
		return
	lobby_id = id
	session._begin_guest("steam", peer, persona())


func _on_list(found: Array) -> void:
	if busy != "searching":
		return
	busy = ""
	if not found.is_empty():
		join(int(found[0]))
	elif _host_after_search:
		host(true)
	else:
		failed.emit("Nobody is waiting for a match right now.")
