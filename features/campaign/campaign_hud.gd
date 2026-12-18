extends CanvasLayer
## Campaign HUD: analog-static overlay, RSSI bars, objective tracker,
## prompts, "OBJECTIVE COMPLETE" banner, journal panel and the little
## procedural sounds (warning beep, static hiss, chime). Everything is built
## in code. campaign.gd pushes state in; nothing here reads the game.
##
## When the unified HUD (features/ui/ui.tscn, group "ui_hud") is in the tree,
## the signal bars, objective tracker, prompts and banners are forwarded to it
## and this layer only keeps what is unique to the campaign: the analog static,
## the FAILSAFE / signal-lost warnings, the journal and the warning sounds.

const STATIC_SHADER = preload("res://features/campaign/signal_static.gdshader")
const GOLD = Color(1.0, 0.82, 0.3)
const DIM = Color(0.75, 0.78, 0.8)
const MIX_RATE = 22050

var static_layer: CanvasLayer
var static_rect: ColorRect
var static_mat: ShaderMaterial

var signal_panel: PanelContainer
var bars = []
var rssi_label: Label
var link_label: Label
var tracker_head: Label
var tracker_title: Label
var tracker_detail: Label
var tracker_arrow: Label
var side_label: Label
var hint_label: Label
var warn_label: Label
var osd_label: Label
var prompt_label: Label
var prompt_bar: ProgressBar
var banner_root: Control
var banner_title: Label
var banner_sub: Label
var journal: PanelContainer
var journal_text: RichTextLabel

var beep_player: AudioStreamPlayer
var hiss_player: AudioStreamPlayer
var chime_player: AudioStreamPlayer
var beep_timer = 0.0
var signal_value = 1.0
var lost_time = 0.0
var failsafe = 0
var banner_queue = []
var banner_busy = false
var journal_open = false
var _t = 0.0
var _arrow_angle = null


func _ui():
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("ui_hud")


func _ready():
	layer = 4
	_build_static()
	_build_signal_box()
	_build_center()
	_build_banner()
	_build_journal()
	_build_audio()


# --- Construction --------------------------------------------------------------

func _label(text: String, size: int, color := Color.WHITE, outline := 6) -> Label:
	var l = Label.new()
	l.text = text
	var ls = LabelSettings.new()
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline
	ls.outline_color = Color(0, 0, 0, 0.85)
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel_style(alpha := 0.45) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.08, alpha)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _build_static():
	static_layer = CanvasLayer.new()
	static_layer.layer = 1 # above the 3D view and the stock gui, below feature HUDs
	add_child(static_layer)
	static_rect = ColorRect.new()
	static_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	static_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	static_mat = ShaderMaterial.new()
	static_mat.shader = STATIC_SHADER
	static_rect.material = static_mat
	static_rect.visible = false
	static_layer.add_child(static_rect)


func _build_signal_box():
	signal_panel = PanelContainer.new()
	signal_panel.add_theme_stylebox_override("panel", _panel_style())
	signal_panel.anchor_left = 1.0
	signal_panel.anchor_right = 1.0
	signal_panel.offset_left = -372
	signal_panel.offset_right = -14
	signal_panel.offset_top = 12
	signal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(signal_panel)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	signal_panel.add_child(v)

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var bar_box = HBoxContainer.new()
	bar_box.add_theme_constant_override("separation", 3)
	bar_box.alignment = BoxContainer.ALIGNMENT_END
	bar_box.custom_minimum_size = Vector2(52, 26)
	row.add_child(bar_box)
	for i in 5:
		var holder = Control.new()
		holder.custom_minimum_size = Vector2(7, 26)
		bar_box.add_child(holder)
		var b = ColorRect.new()
		var h = 6 + i * 5
		b.position = Vector2(0, 26 - h)
		b.size = Vector2(7, h)
		holder.add_child(b)
		bars.append(b)
	rssi_label = _label("RSSI 100%", 22)
	row.add_child(rssi_label)
	link_label = _label("", 16, DIM, 4)
	link_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(link_label)

	var sep = HSeparator.new()
	sep.modulate = Color(1, 1, 1, 0.25)
	v.add_child(sep)
	var head_row = HBoxContainer.new()
	v.add_child(head_row)
	tracker_head = _label("OBJECTIVE", 15, GOLD, 4)
	tracker_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(tracker_head)
	tracker_arrow = _label("^", 22, GOLD, 4)
	tracker_arrow.custom_minimum_size = Vector2(24, 24)
	tracker_arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tracker_arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tracker_arrow.pivot_offset = Vector2(12, 12)
	tracker_arrow.visible = false
	head_row.add_child(tracker_arrow)
	tracker_title = _label("", 20)
	tracker_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tracker_title.custom_minimum_size.x = 330
	v.add_child(tracker_title)
	tracker_detail = _label("", 16, DIM, 4)
	tracker_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tracker_detail.custom_minimum_size.x = 330
	v.add_child(tracker_detail)
	side_label = _label("", 13, Color(0.65, 0.7, 0.75), 3)
	side_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_label.custom_minimum_size.x = 330
	v.add_child(side_label)
	hint_label = _label("[J] / R3  Journal", 12, Color(0.55, 0.6, 0.65), 3)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(hint_label)


func _build_center():
	warn_label = _label("", 34, Color(1.0, 0.35, 0.25), 8)
	warn_label.anchor_left = 0.5
	warn_label.anchor_right = 0.5
	warn_label.offset_left = -500
	warn_label.offset_right = 500
	warn_label.offset_top = 300
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(warn_label)
	# Betaflight-style OSD text, drawn on top of the snow.
	osd_label = _label("", 64, Color(1, 1, 1), 10)
	osd_label.anchor_left = 0.5
	osd_label.anchor_right = 0.5
	osd_label.anchor_top = 0.5
	osd_label.anchor_bottom = 0.5
	osd_label.offset_left = -600
	osd_label.offset_right = 600
	osd_label.offset_top = -90
	osd_label.offset_bottom = 90
	osd_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	osd_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(osd_label)

	prompt_label = _label("", 24, Color(0.85, 1.0, 0.9), 6)
	prompt_label.anchor_left = 0.5
	prompt_label.anchor_right = 0.5
	prompt_label.anchor_top = 1.0
	prompt_label.anchor_bottom = 1.0
	prompt_label.offset_left = -600
	prompt_label.offset_right = 600
	prompt_label.offset_top = -280
	prompt_label.offset_bottom = -244
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(prompt_label)
	prompt_bar = ProgressBar.new()
	prompt_bar.anchor_left = 0.5
	prompt_bar.anchor_right = 0.5
	prompt_bar.anchor_top = 1.0
	prompt_bar.anchor_bottom = 1.0
	prompt_bar.offset_left = -160
	prompt_bar.offset_right = 160
	prompt_bar.offset_top = -240
	prompt_bar.offset_bottom = -228
	prompt_bar.show_percentage = false
	prompt_bar.max_value = 1.0
	var fill = StyleBoxFlat.new()
	fill.bg_color = Color(0.3, 1.0, 0.45)
	fill.set_corner_radius_all(4)
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	bg.set_corner_radius_all(4)
	prompt_bar.add_theme_stylebox_override("fill", fill)
	prompt_bar.add_theme_stylebox_override("background", bg)
	prompt_bar.visible = false
	prompt_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(prompt_bar)


func _build_banner():
	banner_root = Control.new()
	banner_root.anchor_left = 0.5
	banner_root.anchor_right = 0.5
	banner_root.offset_left = -700
	banner_root.offset_right = 700
	banner_root.offset_top = 120
	banner_root.offset_bottom = 260
	banner_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_root.pivot_offset = Vector2(700, 60)
	banner_root.visible = false
	add_child(banner_root)
	var strip = ColorRect.new()
	strip.color = Color(0, 0, 0, 0.45)
	strip.position = Vector2(250, 4)
	strip.size = Vector2(900, 124)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_root.add_child(strip)
	banner_title = _label("OBJECTIVE COMPLETE", 56, GOLD, 12)
	banner_title.position = Vector2(0, 6)
	banner_title.size = Vector2(1400, 70)
	banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_root.add_child(banner_title)
	banner_sub = _label("", 24, Color.WHITE, 6)
	banner_sub.position = Vector2(0, 78)
	banner_sub.size = Vector2(1400, 40)
	banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_root.add_child(banner_sub)


func _build_journal():
	journal = PanelContainer.new()
	journal.add_theme_stylebox_override("panel", _panel_style(0.86))
	journal.anchor_left = 0.5
	journal.anchor_right = 0.5
	journal.anchor_top = 0.5
	journal.anchor_bottom = 0.5
	journal.offset_left = -480
	journal.offset_right = 480
	journal.offset_top = -380
	journal.offset_bottom = 380
	journal.visible = false
	add_child(journal)
	journal_text = RichTextLabel.new()
	journal_text.bbcode_enabled = true
	journal_text.scroll_active = true
	journal_text.add_theme_font_size_override("normal_font_size", 18)
	journal_text.add_theme_font_size_override("bold_font_size", 20)
	journal.add_child(journal_text)


# --- Sounds (generated once, tiny) --------------------------------------------

func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clamp(samples[i], -1.0, 1.0) * 32000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = samples.size()
	return w


func _tone(freqs: Array, note_len: float, vol: float) -> PackedFloat32Array:
	var out = PackedFloat32Array()
	var n = int(note_len * MIX_RATE)
	for f in freqs:
		for i in n:
			var t = float(i) / MIX_RATE
			var env = min(1.0, t * 200.0) * exp(-t * 6.0 / note_len)
			out.append(sin(TAU * f * t) * env * vol)
	return out


func _build_audio():
	beep_player = AudioStreamPlayer.new()
	beep_player.stream = _wav(_tone([1800.0], 0.07, 0.5))
	# Levels measured on the generated streams (loudest 400 ms RMS): beep
	# -22 dBFS, hiss -15, chime -21. The UI target is ~-24 short-term.
	beep_player.volume_db = -12.0
	beep_player.bus = &"UI"
	add_child(beep_player)
	var noise = PackedFloat32Array()
	var last = 0.0
	for i in int(MIX_RATE * 0.6):
		last = lerp(last, randf_range(-1.0, 1.0), 0.6)
		noise.append(last * 0.5)
	hiss_player = AudioStreamPlayer.new()
	hiss_player.stream = _wav(noise, true)
	hiss_player.volume_db = -80.0
	hiss_player.bus = &"UI"
	add_child(hiss_player)
	chime_player = AudioStreamPlayer.new()
	chime_player.stream = _wav(_tone([660.0, 880.0, 1320.0], 0.16, 0.45))
	chime_player.volume_db = -3.0
	chime_player.bus = &"UI"
	add_child(chime_player)


# --- Inputs from campaign.gd -----------------------------------------------------

## value 0..1 (smoothed), link name, seconds at zero signal, failsafe state
## (0 flying, 1 dropping, 2 respawning).
func set_signal(value: float, link: String, lost: float, fs: int, fs_target: String):
	signal_value = value
	lost_time = lost
	failsafe = fs
	# Shown RSSI jitters a little near the edge, like a real receiver.
	var shown = value
	if value < 0.9 and value > 0.0:
		shown = clamp(value + randf_range(-0.04, 0.04), 0.0, 1.0)
	var lit = int(ceil(shown * 5.0 - 0.15))
	var col = Color(0.3, 1.0, 0.4) if shown > 0.6 else (Color(1.0, 0.85, 0.2) if shown > 0.3 else Color(1.0, 0.3, 0.2))
	for i in bars.size():
		bars[i].color = col if i < lit else Color(1, 1, 1, 0.15)
	rssi_label.text = "RSSI %3d%%" % int(round(shown * 100.0))
	link_label.text = link
	var ui = _ui()
	if ui:
		ui.set_signal(shown, link, lost, fs)
	signal_panel.visible = ui == null
	if fs == 1:
		osd_label.text = "FAILSAFE"
		warn_label.text = "Video lost - motors cut"
	elif fs == 2:
		osd_label.text = "FAILSAFE"
		warn_label.text = "Recovered at " + fs_target
	else:
		osd_label.text = ""
		warn_label.modulate.a = 1.0
		if lost > 0.05:
			warn_label.text = "SIGNAL LOST - TURN BACK!"
			warn_label.modulate.a = 1.0 if fmod(_t, 0.6) < 0.4 else 0.35
		elif value < 0.3:
			warn_label.text = "Weak video signal"
		else:
			warn_label.text = ""
	# Mild warnings go to the unified HUD's warning line (bottom centre);
	# SIGNAL LOST and FAILSAFE stay big and central.
	if ui:
		var mild = warn_label.text == "Weak video signal"
		ui.set_warning("signal", "Weak video signal - head back toward a relay" if mild else "")
		if mild:
			warn_label.text = ""


## heard: how loud the hiss is (0..1; -1 = the same as intensity). The
## story's hum snow is drawn but not heard.
func set_static(intensity: float, heard := -1.0):
	var on = intensity > 0.01
	if static_rect.visible != on:
		static_rect.visible = on
	if on:
		static_mat.set_shader_parameter("intensity", intensity)
	if heard < 0.0:
		heard = intensity
	var loud = heard > 0.01
	var db = -80.0 if not loud else lerp(-34.0, -14.0, heard)
	hiss_player.volume_db = db
	if loud and not hiss_player.playing:
		hiss_player.play()
	elif not loud and hiss_player.playing:
		hiss_player.stop()


func set_objective(head: String, title: String, detail: String):
	var ui = _ui()
	if ui:
		ui.set_campaign_objective(head, title, detail)
	tracker_head.text = head
	tracker_title.text = title
	tracker_detail.text = detail
	tracker_detail.visible = detail != ""


## Angle (radians, 0 = straight ahead, + = to the right) to the objective, or null.
func set_arrow(angle):
	_arrow_angle = angle
	tracker_arrow.visible = angle != null
	if angle != null:
		tracker_arrow.rotation = angle


func set_side(text: String):
	side_label.text = text
	side_label.visible = text != ""


func set_prompt(text: String, progress := -1.0):
	var ui = _ui()
	if ui:
		ui.set_prompt("campaign", text, progress)
		prompt_label.text = ""
		prompt_bar.visible = false
		return
	prompt_label.text = text
	prompt_bar.visible = progress >= 0.0 and text != ""
	if progress >= 0.0:
		prompt_bar.value = progress


func banner(title: String, sub: String):
	var ui = _ui()
	if ui:
		ui.banner(title, sub)
		return
	banner_queue.append([title, sub])
	if not banner_busy:
		_next_banner()


func _next_banner():
	if banner_queue.is_empty():
		banner_busy = false
		banner_root.visible = false
		return
	banner_busy = true
	var b = banner_queue.pop_front()
	banner_title.text = b[0]
	banner_sub.text = b[1]
	banner_root.visible = true
	banner_root.modulate = Color(1, 1, 1, 0)
	banner_root.scale = Vector2(1.3, 1.3)
	chime_player.play()
	var tw = create_tween()
	tw.set_parallel(true)
	tw.tween_property(banner_root, "modulate:a", 1.0, 0.25)
	tw.tween_property(banner_root, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.set_parallel(false)
	tw.tween_interval(3.6)
	tw.tween_property(banner_root, "modulate:a", 0.0, 0.6)
	tw.tween_callback(_next_banner)


func set_journal_open(open: bool):
	journal_open = open
	journal.visible = open


func set_journal_text(bbcode: String):
	if journal_text.text != bbcode:
		journal_text.text = bbcode


func _process(delta):
	_t += delta
	# Warning beep: faster as the link fades, steady fast chirp at zero.
	var interval = 0.0
	if failsafe == 0:
		if lost_time > 0.05:
			interval = 0.3
		elif signal_value < 0.15:
			interval = 0.6
		elif signal_value < 0.35:
			interval = 1.3
	if interval > 0.0:
		beep_timer -= delta
		if beep_timer <= 0.0:
			beep_timer = interval
			beep_player.play()
	else:
		beep_timer = 0.0
