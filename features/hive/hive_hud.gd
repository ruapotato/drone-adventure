extends CanvasLayer
## Minimal self-contained hive HUD: a tunnel-run timer panel, a centre
## banner for big moments, and the Heart's health bar during the fight.
## Set hive.show_hud = false once the unified HUD shows hive.get_status()
## instead; toasts still go through world.message() and sounds still play.

const SOUNDS = {
	"gate": preload("res://import/CC 0 BY wobbleboxx/Coin01.wav"),
	"start": preload("res://import/CC 0 BY wobbleboxx/Rise02.wav"),
	"finish": preload("res://import/CC 0 BY wobbleboxx/Rise04.wav"),
	"fail": preload("res://import/CC 0 BY wobbleboxx/Downer01.wav"),
	"banner": preload("res://import/CC 0 BY wobbleboxx/Rise06.wav"),
}

var hive = null
var root: Control
var run_label: Label
var banner_title: Label
var banner_sub: Label
var heart_bar: ProgressBar
var heart_label: Label
var player: AudioStreamPlayer
var banner_time := 0.0


func _ready() -> void:
	layer = 2
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	run_label = _label(40, Color(1.0, 0.9, 0.5))
	run_label.anchor_left = 0.5
	run_label.anchor_right = 0.5
	run_label.offset_left = -300
	run_label.offset_right = 300
	run_label.offset_top = 110
	root.add_child(run_label)
	banner_title = _label(54, Color(1.0, 0.55, 0.85))
	banner_title.anchor_left = 0.5
	banner_title.anchor_right = 0.5
	banner_title.anchor_top = 0.28
	banner_title.offset_left = -700
	banner_title.offset_right = 700
	root.add_child(banner_title)
	banner_sub = _label(30, Color(0.9, 0.95, 1.0))
	banner_sub.anchor_left = 0.5
	banner_sub.anchor_right = 0.5
	banner_sub.anchor_top = 0.28
	banner_sub.offset_left = -700
	banner_sub.offset_right = 700
	banner_sub.offset_top = 70
	root.add_child(banner_sub)
	heart_label = _label(26, Color(1.0, 0.6, 0.8))
	heart_label.anchor_left = 0.5
	heart_label.anchor_right = 0.5
	heart_label.offset_left = -300
	heart_label.offset_right = 300
	heart_label.offset_top = 20
	root.add_child(heart_label)
	heart_bar = ProgressBar.new()
	heart_bar.anchor_left = 0.5
	heart_bar.anchor_right = 0.5
	heart_bar.offset_left = -260
	heart_bar.offset_right = 260
	heart_bar.offset_top = 56
	heart_bar.offset_bottom = 74
	heart_bar.show_percentage = false
	var fill = StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.25, 0.55)
	heart_bar.add_theme_stylebox_override("fill", fill)
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	heart_bar.add_theme_stylebox_override("background", bg)
	root.add_child(heart_bar)
	player = AudioStreamPlayer.new()
	player.volume_db = -6.0
	add_child(player)
	run_label.visible = false
	banner_title.visible = false
	banner_sub.visible = false
	heart_bar.visible = false
	heart_label.visible = false


func _label(size: int, color: Color) -> Label:
	var l = Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 10)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func play(what: String) -> void:
	if SOUNDS.has(what):
		player.stream = SOUNDS[what]
		player.play()


func banner(title: String, sub := "", time := 5.0) -> void:
	banner_title.text = title
	banner_sub.text = sub
	banner_time = time
	play("banner")


func _process(delta: float) -> void:
	var show = hive == null or hive.show_hud
	if banner_time > 0.0:
		banner_time -= delta
	var a = clamp(banner_time, 0.0, 1.0)
	banner_title.visible = show and banner_time > 0.0
	banner_sub.visible = banner_title.visible and banner_sub.text != ""
	banner_title.modulate.a = a
	banner_sub.modulate.a = a
	if hive == null:
		return
	var run = hive.current_run
	run_label.visible = show and run != null
	if run_label.visible:
		var s = run.status()
		var left = s.par - s.time
		run_label.text = "%s   %s   gate %d/%d\npar %s  (%s%.1f s)" % [s.name, run._fmt(s.time), s.gate, s.gates, run._fmt(s.par), "+" if left >= 0 else "", left]
		run_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6) if left >= 0 else Color(1.0, 0.6, 0.4))
	var h = hive.heart
	var fighting = h != null and is_instance_valid(h) and (h.state == "fight" or h.state == "dying")
	heart_bar.visible = show and fighting
	heart_label.visible = heart_bar.visible
	if fighting:
		heart_bar.max_value = h.CORE_HP
		heart_bar.value = max(h.core_hp, 0.0)
		heart_label.text = "HIVE HEART" + ("  -  SHIELDED (%d guards)" % h._guards_alive() if h.shield_up else "  -  SHIELD DOWN %d s" % int(ceil(h.shield_timer)))
