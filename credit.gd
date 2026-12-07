extends Control
## Scrolling credits. Rolls on its own; up/down (stick, D-pad, arrows, mouse
## wheel) scrolls by hand, B / Esc / Back closes. Sources: ref.txt, LICENSE,
## addons/LICENSE + addons/README.md (portal system),
## features/audio/music_director.gd (soundtrack), features/town/osm
## (OpenStreetMap data for Sutherlin, ODbL).

const UiTheme = preload("res://features/frontend/ui_theme.gd")

signal closed

const SPEED := 42.0

var _scroll: ScrollContainer
var _text: RichTextLabel
var _pos := 0.0
var _manual_pause := 0.0
var _return_focus: Control = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	add_child(UiTheme.scrim(0.9))
	_scroll = ScrollContainer.new()
	_scroll.anchor_left = 0.5
	_scroll.anchor_right = 0.5
	_scroll.anchor_bottom = 1.0
	_scroll.offset_left = -560
	_scroll.offset_right = 560
	_scroll.offset_top = 0
	_scroll.offset_bottom = -90
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	add_child(_scroll)
	var col = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(col)
	var top_pad = Control.new()
	top_pad.custom_minimum_size.y = 560
	col.add_child(top_pad)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", 24)
	_text.add_theme_font_size_override("bold_font_size", 24)
	_text.add_theme_constant_override("line_separation", 6)
	_text.text = credits_bbcode()
	_text.meta_clicked.connect(func(m): OS.shell_open(str(m)))
	col.add_child(_text)
	var bottom_pad = Control.new()
	bottom_pad.custom_minimum_size.y = 1000
	col.add_child(bottom_pad)
	# Fades at the top and bottom edges.
	for top in [true, false]:
		var g = TextureRect.new()
		var grad = Gradient.new()
		grad.set_color(0, Color(0.0, 0.01, 0.02, 0.95) if top else Color(0.0, 0.01, 0.02, 0.0))
		grad.set_color(1, Color(0.0, 0.01, 0.02, 0.0) if top else Color(0.0, 0.01, 0.02, 0.95))
		var gt = GradientTexture2D.new()
		gt.gradient = grad
		gt.fill_from = Vector2(0, 0)
		gt.fill_to = Vector2(0, 1)
		gt.width = 4
		gt.height = 64
		g.texture = gt
		g.stretch_mode = TextureRect.STRETCH_SCALE
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.anchor_right = 1.0
		if top:
			g.offset_bottom = 180
		else:
			g.anchor_top = 1.0
			g.anchor_bottom = 1.0
			g.offset_top = -270
			g.offset_bottom = -90
		add_child(g)
	var hints = UiTheme.hint_bar([["▲ ▼", "Scroll"], ["B / Esc", "Back"]])
	hints.anchor_left = 0.5
	hints.anchor_right = 0.5
	hints.anchor_top = 1.0
	hints.anchor_bottom = 1.0
	hints.offset_left = -200
	hints.offset_right = 200
	hints.offset_top = -64
	hints.offset_bottom = -30
	hints.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(hints)
	visible = false


static func _h(text: String) -> String:
	return "\n\n[font_size=22][color=#ffd14d]%s[/color][/font_size]\n" % text.to_upper()


static func _item(role: String, who: String) -> String:
	return "[color=#9ea9b3]%s[/color]\n[font_size=30]%s[/font_size]\n" % [role, who]


static func _src(title: String, who: String, lic: String, url := "") -> String:
	var s = "[font_size=26]%s[/font_size]  [color=#c9d1d9]%s[/color]\n[font_size=19][color=#8f9aa5]%s" % [title, who, lic]
	if url != "":
		s += "  ·  [url=%s]%s[/url]" % [url, url.trim_prefix("https://")]
	return s + "[/color][/font_size]\n"


static func credits_bbcode() -> String:
	var s = "[center]"
	s += "[font_size=84][b]DRONE ADVENTURE[/b][/font_size]\n"
	s += "[color=#9ea9b3]A Tiny Whoop adventure in the Umpqua Valley, Oregon[/color]\n"
	s += _h("Created by")
	s += _item("Original game, design, code and art", "David Hamner")
	s += _item("Studio", "Finn's Studio  ·  FINNS WONDERLAND LLC")
	s += _h("Music")
	s += _item("Title theme and soundtrack", "Music by David Hamner")
	s += "[color=#8f9aa5][font_size=19]Tracks from The Legend of Tux: Title, Brookhold, Burnt Hollow, Combat, Dungeon, Hearthold, Mirelake, Sigilkeep, Sourceplain, Stoneroost, Wyrdkin Glade, Wyrdwood, Boss[/font_size][/color]\n\n"
	s += "[color=#9ea9b3]Additional music[/color]\n"
	s += _src("Field Orchestra", "migfus20", "CC BY 4.0", "https://opengameart.org/content/field-orchestra")
	s += _src("Field 2", "Spring Spring", "CC BY", "https://opengameart.org/content/field-2")
	s += _src("Desolate", "Matthew Pablo", "CC BY 3.0", "https://opengameart.org/content/desolate")
	s += _src("The Three Princesses of Lilac Meadow", "Varon Kein", "CC BY 3.0", "https://opengameart.org/content/mml-the-three-princesses-of-lilac-meadow")
	s += _src("Menu Music", "mrpoly", "CC0", "https://opengameart.org/content/menu-music")
	s += _src("The Creep", "ruskerdax", "CC0", "https://opengameart.org/content/the-creep")
	s += _src("Inevitable Doom", "celestialghost8", "CC0", "https://opengameart.org/content/inevitable-doom")
	s += _h("Voices")
	s += _item("Narrator and flight coach", "David Hamner")
	s += "[color=#8f9aa5][font_size=19]Every other character speaks with an invented synthetic voice: no real person's voice was cloned.[/font_size][/color]\n"
	s += _src("Zonos v0.1 text-to-speech", "Zyphra", "Apache License 2.0", "https://github.com/Zyphra/Zonos")
	s += _h("Sound effects")
	s += _src("Sci-fi drone loop", "jdagenet", "CC BY 3.0", "https://opengameart.org/content/sci-fi-drone-loop")
	s += _src("Whistle", "KLY", "CC BY 3.0", "https://opengameart.org/content/whistle")
	s += _src("Breaking bottle", "spookymodem", "CC BY 3.0", "https://opengameart.org/content/breaking-bottle")
	s += _src("Sci-fi sounds", "Kenney", "CC0", "https://opengameart.org/content/sci-fi-sounds")
	s += _src("Muffled distant explosion", "NenadSimic", "CC0", "https://opengameart.org/content/muffled-distant-explosion")
	s += _src("Vehicles", "RayB2", "CC0", "https://opengameart.org/content/vehicles-0")
	s += _src("Level up, power up, coin get", "wobbleboxx", "CC0", "https://opengameart.org/content/level-up-power-up-coin-get-13-sounds")
	s += _h("Models and textures")
	s += _src("Wooden logs asset pack", "Sketchfab", "CC Attribution", "https://sketchfab.com/3d-models/wooden-logs-asset-pack-441fb13a0bf24f9aa8c4a219e5ab9be3")
	s += _src("Stylized pine tree pack", "Sketchfab", "CC Attribution", "https://sketchfab.com/3d-models/stylized-pine-tree-pack-46ac3c1a4c3645b1984a97568db54c5d")
	s += _src("Realistic grass 03", "Sketchfab", "CC Attribution", "https://sketchfab.com/3d-models/realistics-grass-03-2589c4f89dac4bbfab7f66be615f262e")
	s += _src("Grass low poly", "Sketchfab", "CC Attribution", "https://sketchfab.com/3d-models/grass-low-poly-08c126cdc4a54334b8d67d258bc38f53")
	s += _src("Blend 22331", "munro98", "CC BY", "https://www.blendswap.com/blend/22331")
	s += _src("Blend 7340", "Nodelete", "CC0", "https://blendswap.com/blend/7340")
	s += _src("Blue", "Karmabub", "CC0", "https://opengameart.org/content/blue")
	s += _src("Mars Ingenuity Helicopter 3D model", "NASA", "NASA media", "https://mars.nasa.gov/resources/25043/mars-ingenuity-helicopter-3d-model/")
	s += "\n[color=#9ea9b3]May also appear in the game files[/color]\n"
	s += _src("Blend 29727", "Gorgious", "CC0", "https://www.blendswap.com/blend/29727")
	s += _src("Family house collection", "drummyfish", "CC0", "https://opengameart.org/content/family-house-collection")
	s += _src("City building set 1", "Sketchfab", "CC Attribution", "https://sketchfab.com/3d-models/ccity-building-set-1-a2d5c7bfcc2148fb8994864c43dfcc97")
	s += _src("Comic drone", "Sketchfab", "CC Attribution", "https://sketchfab.com/3d-models/comic-drone-f2489a3e66ee4aeb86b8d02568ffe750")
	s += _src("Low polygon pine tree", "OpenGameArt", "CC0", "https://opengameart.org/content/low-polygon-pine-tree")
	s += _src("UFO", "OpenGameArt", "CC0", "https://opengameart.org/content/ufo-2")
	s += _h("Map data")
	s += _item("Sutherlin's streets and buildings", "Map data © OpenStreetMap contributors")
	s += "[font_size=19][color=#8f9aa5]Available under the Open Database License (ODbL)  ·  [url=https://www.openstreetmap.org/copyright]openstreetmap.org/copyright[/url][/color][/font_size]\n"
	s += _h("Built with")
	s += _src("Godot Engine", "Juan Linietsky, Ariel Manzur and contributors", "MIT License", "https://godotengine.org")
	s += _src("Voxel Tools for Godot", "Marc Gilleron (Zylann) and contributors", "MIT License", "https://github.com/Zylann/godot_voxel")
	s += _src("Jolt Physics", "Jorrit Rouwe and contributors", "MIT License", "https://github.com/jrouwe/JoltPhysics")
	s += _src("Godot Simple Portal System", "Donitzo", "CC0 1.0 Universal", "https://github.com/Donitzo/godot-simple-portal-system")
	s += _h("License")
	s += "Drone Adventure is free software under the GNU General Public License v3.\n"
	s += "[color=#9ea9b3]Copyright © 2024 FINNS WONDERLAND LLC. Assets made for the game are GPL v3; the third-party assets above keep their own licences (see ref.txt).[/color]\n"
	s += "[font_size=19][color=#8f9aa5]Source: [url=https://bitbucket.org/hackersgame/drone-adventure/]bitbucket.org/hackersgame/drone-adventure[/url]  ·  [url=https://github.com/ruapotato/drone-adventure-assets]github.com/ruapotato/drone-adventure-assets[/url][/color][/font_size]\n"
	s += "[font_size=19][color=#8f9aa5]The engine includes third-party components under their own licences (FreeType, zlib, zstd, mbed TLS and others).[/color][/font_size]\n"
	var version = str(ProjectSettings.get_setting("application/config/version", ""))
	if version != "":
		s += "\n[color=#9ea9b3]Version %s[/color]\n" % version
	s += "\n\n\n[font_size=44][color=#ffd14d]Thanks for flying.[/color][/font_size]\n"
	s += "[/center]"
	return s


func open(return_focus: Control = null) -> void:
	_return_focus = return_focus
	visible = true
	_pos = 0.0
	_manual_pause = 0.0
	_scroll.scroll_vertical = 0


func close() -> void:
	if not visible:
		return
	visible = false
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx("back")
		fe.quiet_focus()
	closed.emit()
	if _return_focus and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()


func _process(delta: float) -> void:
	if not visible:
		return
	var manual = Input.get_axis("ui_up", "ui_down")
	if absf(manual) > 0.2:
		_pos += manual * 900.0 * delta
		_manual_pause = 2.0
	elif _manual_pause > 0.0:
		_manual_pause -= delta
	else:
		_pos += SPEED * delta
	var maxv = maxf(0.0, _scroll.get_v_scroll_bar().max_value - _scroll.size.y)
	_pos = clampf(_pos, 0.0, maxv)
	_scroll.scroll_vertical = int(_pos)
	if _pos >= maxv and maxv > 0.0 and _manual_pause <= 0.0:
		_pos = 0.0 # loop


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_pos += 80.0
			_manual_pause = 2.0
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_pos -= 80.0
			_manual_pause = 2.0
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_close"):
		close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
