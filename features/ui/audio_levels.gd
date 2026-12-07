extends RefCounted
## Bus helpers shared by the audio router (features/ui/audio_router.gd) and
## the settings menu. The player's Music / SFX volumes are saved in
## drone.inventory as linear 0..1 slider values.
##
## Bus layout (res://default_bus_layout.tres, loaded by Godot at startup):
##   Master   (HardLimiter, ceiling -1 dB)
##   Music    -> Master   world.gd music
##   SFX      -> Master   everything positional: drone, guns, boss, crystals
##   Ambience -> SFX      animals (so the SFX slider covers them too)
##   UI       -> Master   HUD chimes, beeps, mission jingles
##   Voice    -> Master   spoken dialogue (features/voice/voice.gd)
##   VoiceRadio -> Voice  the same, band-passed, for radio calls

const LAYOUT := "res://default_bus_layout.tres"
const SAVE_KEYS := {"Music": "volume_music", "SFX": "volume_sfx"}
const DEFAULTS := {"Music": 0.8, "SFX": 0.9}


## If the project setting does not point at our layout (or a test harness
## started without it), load it now. Safe to call often.
static func ensure_buses() -> void:
	if AudioServer.get_bus_index("Music") >= 0:
		return
	var layout = load(LAYOUT)
	if layout is AudioBusLayout:
		AudioServer.set_bus_layout(layout)


## Slider value (0..1) -> dB. Squared, so the slider feels even: 0.5 = -12 dB.
static func slider_to_db(v: float) -> float:
	if v <= 0.001:
		return -80.0
	return linear_to_db(v * v)


static func get_slider(inv, bus: String) -> float:
	if inv is Dictionary and inv.has(SAVE_KEYS.get(bus, "")):
		return clampf(float(inv[SAVE_KEYS[bus]]), 0.0, 1.0)
	return DEFAULTS.get(bus, 1.0)


static func set_slider(inv, bus: String, v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	if inv is Dictionary and SAVE_KEYS.has(bus):
		inv[SAVE_KEYS[bus]] = snappedf(v, 0.01)
	_apply(bus, v)


static func apply_saved(inv) -> void:
	ensure_buses()
	for bus in SAVE_KEYS:
		_apply(bus, get_slider(inv, bus))


static func _apply(bus: String, v: float) -> void:
	var i = AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, slider_to_db(v))
	AudioServer.set_bus_mute(i, v <= 0.001)
