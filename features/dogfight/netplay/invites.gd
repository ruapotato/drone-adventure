extends CanvasLayer
## Steam invites, from the moment the game starts until the player is in their
## friend's lobby. A child of the Frontend autoload, so it runs on the title
## screen, behind the loading screen and while the game is paused.
##
## An invite arrives in one of two ways:
##   - the game was running: Steam's "join_requested" signal;
##   - it was not: Steam starts it with "+connect_lobby <id>" on the launch line.
## Then, one step at a time, whatever the player was doing:
##   title screen  -> their latest save is started (a first one is made for
##                    somebody who has never played)
##   in the valley -> into the arena as soon as nothing is in the way
##                    (flight training waits until they come back out)
##   on the board  -> the lobby is joined
## A strip at the top of the screen says what is happening, or what is in the way.

const PATIENCE := 180.0        # seconds in the valley before an invite is let go

static var _steam_on := false

var pending := 0               # the lobby to join, 0 = none
var _t := 0.0
var _note_left := 0.0
var _label: Label
var _strip: PanelContainer
var _said := ""


static func find(tree: SceneTree) -> Node:
	return tree.root.get_node_or_null("Frontend/invites") if tree != null else null


static func steam_object() -> Object:
	return Engine.get_singleton("Steam") if Engine.has_singleton("Steam") else null


## Steam is initialised once for the whole run (features/achievements/steam_bridge.gd
## asks here too). steamInitEx() returns {"status": 0 = OK, "verbal"}.
static func start_steam() -> bool:
	if _steam_on:
		return true
	var s = steam_object()
	if s == null or not s.has_method("steamInitEx"):
		return false
	if s.has_method("isSteamRunning") and not s.call("isSteamRunning"):
		return false
	var r = s.call("steamInitEx")
	_steam_on = (r is Dictionary and int(r.get("status", 1)) == 0) or (r is bool and r)
	if not _steam_on:
		print("[steam] init failed: ", r)
	return _steam_on


func _ready() -> void:
	name = "invites"
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_strip = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.04, 0.07, 0.88)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	_strip.add_theme_stylebox_override("panel", sb)
	_strip.anchor_left = 0.5
	_strip.anchor_right = 0.5
	_strip.offset_top = 18
	_strip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.visible = false
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	_strip.add_child(_label)
	add_child(_strip)
	if start_steam():
		var s = steam_object()
		if s.has_signal("join_requested"):
			s.connect("join_requested", func(lobby, _friend = 0): want(int(lobby)))
		if s.has_method("initRelayNetworkAccess"):
			s.call("initRelayNetworkAccess")      # (takes a few seconds: have it ready before a match wants it)
	want(lobby_in(OS.get_cmdline_args() + OS.get_cmdline_user_args()))


## The lobby on a launch line, or 0.
static func lobby_in(args: PackedStringArray) -> int:
	for i in args.size() - 1:
		if args[i] == "+connect_lobby" and args[i + 1].is_valid_int():
			return int(args[i + 1])
	return 0


func want(id: int) -> void:
	if id == 0:
		return
	print("[invite] wanted")
	pending = id
	_t = 0.0
	_said = ""


func _say(text: String, secs := 0.0) -> void:
	_note_left = secs
	_strip.visible = text != ""
	if text != "" and text != _said:
		print("[invite] ", text)
	_said = text
	_label.text = text
	_strip.reset_size()


func _give_up(why: String) -> void:
	pending = 0
	_say("Your friend's invite was let go: " + why, 8.0)


func _process(delta: float) -> void:
	if _steam_on:
		steam_object().call("run_callbacks")
	if pending != 0:
		_step(delta)
	elif _strip.visible:
		_note_left -= delta
		if _note_left <= 0.0:
			_say("")


func _step(delta: float) -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return
	if scene.has_method("join_invite"):             # main_menu.gd
		_say("Joining your friend's match…")
		scene.join_invite()
		return
	if not scene.has_method("is_ready"):
		return
	if not scene.is_ready():                        # startup_screen.gd, still loading
		_say("Joining your friend's match…")
		return
	if scene.get("tutorial"):
		scene.reset_game()                          # flight school has no arena: by way of the title
		return
	var df = get_tree().get_first_node_in_group("dogfight")
	if df == null or df.drone == null:
		return
	_t += delta
	if df.mode == "inside":
		if df.arena == null or not is_instance_valid(df.arena):
			return
		if df.arena.state == "board":
			var id = pending
			pending = 0
			_say("")
			print("[invite] at the board: joining the lobby")
			df.arena.online_join_steam(id)
			return
		_say("Your friend is waiting: finish or leave this match to join them.")
	elif df.mode == "outside":
		# The pause menu (it opens by itself when the window loses focus to
		# Steam) is only in the way; any other page is the player's own.
		var ps = df.world.get_node_or_null("pause_screen")
		if get_tree().paused and ps != null and ps.visible:
			ps.set_paused(false)
		var why: String = "Close this page first." if get_tree().paused else df.blocked_reason(true)
		if why == "":
			_say("Joining your friend's match…")
			df.try_enter(true, null, true)
		else:
			_say("Your friend is waiting.  " + why)
			if _t > PATIENCE:
				_give_up(why)
