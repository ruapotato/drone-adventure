extends AudioStreamPlayer
## Title music (title.ogg, music by David Hamner) for the menus. main_menu.gd
## adds one to the scene root; it plays while the main menu or the save-slot
## screen (startup_screen) is visible and fades out once a game or the
## tutorial takes over. Loudness-matched with the in-game music (-23 dBFS RMS).

const TRACK := "res://audio/music/tux/title.ogg"
const TRACK_RMS := -22.6
const TARGET_RMS := -23.0
const FADE := 2.0
const MENUS := ["main_menu", "startup_screen"]

var _k := 0.0


static func ensure(tree: SceneTree) -> void:
	if tree.get_first_node_in_group("title_music") != null:
		return
	var p = load("res://features/audio/title_music.gd").new()
	p.name = "title_music"
	tree.root.add_child.call_deferred(p)


func _ready() -> void:
	add_to_group("title_music")
	var s = load(TRACK)
	if s is AudioStreamOggVorbis:
		s = s.duplicate()
		s.loop = true
	stream = s
	bus = &"Music" if AudioServer.get_bus_index("Music") >= 0 else &"Master"
	volume_db = -80.0
	process_mode = Node.PROCESS_MODE_ALWAYS


func _menu_visible() -> bool:
	for c in get_tree().root.get_children():
		if String(c.name) in MENUS and c is CanvasItem and c.visible and c.is_inside_tree():
			return true
	return false


func _process(delta: float) -> void:
	var want = _menu_visible()
	_k = move_toward(_k, 1.0 if want else 0.0, delta / FADE)
	if _k > 0.0 and not playing:
		play()
	elif _k <= 0.0 and playing:
		stop()
	volume_db = (TARGET_RMS - TRACK_RMS) + linear_to_db(maxf(_k, 0.0001))
