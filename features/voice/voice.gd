extends Node
## Spoken dialogue (autoload "Voice"). Every line the villagers, the Glonk,
## the coach and the narrator say has a recording in res://voice/, made by
## tools/voice/generate.py; this node finds the one for a line and plays it.
##
##   Voice.say(speaker, text) -> AudioStreamPlayer, or null if there is no
##       recording (or voices are turned off): the caller then keeps its
##       text-only timing. A new line stops the one before it.
##   Voice.say(speaker, text, {"radio": true})   through the radio band-pass
##   Voice.say(speaker, text, {"priority": 1})   0 passing chatter, 1 HUD
##       messages, 2 dialogue (default). A line never cuts off a line of a
##       higher priority that is still playing, and never over another line of
##       the same speaker: that one waits its turn (QUEUE_MAX deep).
##   Voice.say(speaker, text, {"queue": true})   wait for the current line
##   Voice.say(speaker, text, {"cut": true})     start now even over the same
##       speaker (a conversation that times its own lines: features/quests)
##   Voice.say_message(title, sub) -> {"length", "pure"} or {}   for HUD
##       messages: finds 'Name: line', a narrator / coach line by its text, or
##       one quoted inside a longer message. features/ui calls it for every
##       toast and banner, so anything shown that way is voiced for free:
##       find texts ("ODDITY: name\ntext  +30 crystals"), boss barks ("Jinx:
##       Bye-eee!", "Harold: HRAH!   (Swatted!)" - only the bark is said).
##       Priority 1, one at a time (the HUD shows one message at a time and
##       holds it until its voice is done), so a bark never talks over a
##       radio call (priority 2) or over another bark.
##   Voice.line_time(player)   seconds a caller should show the line for
##   Voice.remaining()         seconds of the current line still to play
##   Voice.stop()              (also drops what is queued)
##   Voice.subtitles()         false: hide the text of lines that are voiced
##
## Files: res://voice/<speaker>/<id>.ogg, id from voice_lines.gd line_id()
## (a hash of speaker + text). Speaker ids are the quest / story / candy ids.
##
## Buses (default_bus_layout.tres; built here if a test runs without it):
##   Voice       -> Master   the settings menu's "Voices" slider
##   VoiceRadio  -> Voice    band-pass and a little grit, for radio calls
## The Glonk's alien sound is baked into their files.
##
## The player pauses with the game (this node is pausable), so do callers'
## timers, and the two stay in step.

const VL = preload("res://features/voice/voice_lines.gd")
const Index = preload("res://features/voice/voice_index.gd")

const DIR := "res://voice/"
const GAP := 1.0               # silence after a line before the next one starts (owner: at least a second;
                               # quick messages one on top of the other were a mess)
const BUS := &"Voice"
const BUS_RADIO := &"VoiceRadio"
const MIN_SUBSTRING := 20      # shortest line looked for inside a longer message
const STALL_SLACK := 3.0       # seconds past a line's length before it is given up on
const QUEUE_MAX := 3           # lines waiting their turn; past this the newest is dropped


## The speaker a recording belongs to: res://voice/<speaker>/<id>.ogg
static func speaker_of(path: String) -> String:
	return path.get_base_dir().get_file()

var player: AudioStreamPlayer
var _played := 0.0             # wall-clock seconds the current line has been playing
var _stall_ms := 0
var current_id := ""
var current_priority := -1
var said := 0                  # lines played (tests)
var _queue: Array = []
var _hold: Array = []           # [path, prio, radio]: a line waiting out the silence after the one before
var _paths := {}
var _name_re := RegEx.new()
var _ended_at := -10.0
var _t := 0.0


func _ready() -> void:
	ensure_buses()
	player = AudioStreamPlayer.new()
	player.name = "voice_player"
	player.bus = BUS
	add_child(player)
	_name_re.compile("^([^:\\n]{2,32}):\\s+\"?(.+?)\"?$")


static func ensure_buses() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, &"Master")
	if AudioServer.get_bus_index(BUS_RADIO) < 0:
		AudioServer.add_bus()
		var i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS_RADIO)
		AudioServer.set_bus_send(i, BUS)
		var hp = AudioEffectHighPassFilter.new()
		hp.cutoff_hz = 300.0
		var lp = AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 5200.0   # consonants live at 3-6 kHz: a narrower band made radio calls hard to follow
		var grit = AudioEffectDistortion.new()
		grit.mode = AudioEffectDistortion.MODE_OVERDRIVE
		grit.drive = 0.07
		grit.pre_gain = 1.0
		grit.post_gain = -2.0
		AudioServer.add_bus_effect(i, hp)
		AudioServer.add_bus_effect(i, lp)
		AudioServer.add_bus_effect(i, grit)


# --- Settings -------------------------------------------------------------------

func _setting(key: String, fallback):
	var fe = get_node_or_null("/root/Frontend")
	if fe != null and fe.has_method("get_setting"):
		var v = fe.get_setting("audio", key)
		if v != null:
			return v
	return fallback


## False when "Spoken voices" is switched off in the audio settings, or the
## Voices slider is at zero: nothing is said, and every line is shown as text
## with its text-only timing.
func enabled() -> bool:
	if not bool(_setting("voices_on", true)):
		return false
	var i = AudioServer.get_bus_index(BUS)
	return i >= 0 and not AudioServer.is_bus_mute(i)


## Whether the text of a voiced line is shown. Always, with the voices off:
## there would be nothing left of the line otherwise.
func subtitles() -> bool:
	return bool(_setting("subtitles", true)) or not bool(_setting("voices_on", true))


# --- Looking up -----------------------------------------------------------------

## The recording for a line: its res:// path, or "".
func find(speaker: String, text: String) -> String:
	speaker = VL.canon(speaker)
	var id = VL.line_id(speaker, text)
	if not _paths.has(id):
		var p = DIR + speaker + "/" + id + ".ogg"
		_paths[id] = p if ResourceLoader.exists(p) else ""
	return _paths[id]


func has_line(speaker: String, text: String) -> bool:
	return find(speaker, text) != ""


## Length of a line's recording in seconds, 0 if it has none.
func length_of(speaker: String, text: String) -> float:
	var p = find(speaker, text)
	if p == "":
		return 0.0
	var s = load(p)
	return s.get_length() if s is AudioStream else 0.0


## How long to keep a voiced line up: its audio, then a short pause.
func line_time(p: AudioStreamPlayer) -> float:
	if p == null or p.stream == null:
		return 0.0
	return p.stream.get_length() + GAP + _hold_left()


## Seconds until a held line starts (0 when nothing is waiting).
func _hold_left() -> float:
	return maxf(0.0, GAP - (_t - _ended_at)) if not _hold.is_empty() else 0.0


## Seconds of the current line still to play.
func remaining() -> float:
	if player == null or player.stream == null or not is_speaking():
		return 0.0
	if not _hold.is_empty():
		return _hold_left() + player.stream.get_length()
	return maxf(0.0, player.stream.get_length() - player.get_playback_position())


func is_speaking() -> bool:
	return player != null and (player.playing or player.stream_paused or not _hold.is_empty())


# --- Speaking -------------------------------------------------------------------

func say(speaker: String, text: String, opts := {}) -> AudioStreamPlayer:
	if not enabled():
		return null
	var path = find(speaker, text)
	if path == "" and opts.has("alt"):
		path = find(speaker, str(opts.alt))
	if path == "":
		return null
	var prio = int(opts.get("priority", 2))
	var radio = bool(opts.get("radio", false)) or VL.canon(speaker) in VL.ALWAYS_RADIO
	if is_speaking():
		if current_id == path:
			return player           # the same line, asked for twice
		if bool(opts.get("queue", false)):
			_queue.append([path, prio, radio])
			return player
		if prio >= 2 and prio == current_priority and not bool(opts.get("cut", false)) and speaker_of(path) == speaker_of(current_id):
			# Nobody talks over themselves. The coach's lessons and praise, and
			# radio calls that arrive in a run, used to chop each other off
			# mid-word (the tutorial's first lessons are short enough that a
			# quick pilot finishes the step while he is still talking).
			if _queue.size() >= QUEUE_MAX:
				return null
			_queue.append([path, prio, radio])
			return player
		if prio < current_priority:
			return null
		if prio <= 1 and prio == current_priority:
			# Two barks or HUD lines at once: the second waits its turn
			# instead of cutting the first off (a third is dropped: by the
			# time it could play it would be about something long gone).
			if _queue.size() >= 1:
				return null
			_queue.append([path, prio, radio])
			return player
	elif prio <= 1 and current_id == path and _t - _ended_at < 1.0:
		return null                 # ...or a HUD message repeating it just after it ended
	_queue.clear()
	return _start(path, prio, radio)


## Starts a line - after the silence the last one is owed. A line that cuts
## another off, or follows it closely, is held until GAP has passed; callers
## see it as already speaking (is_speaking, remaining and line_time all count
## the wait), so their own timing stays in step.
func _start(path: String, prio: int, radio: bool) -> AudioStreamPlayer:
	var stream = load(path)
	if not (stream is AudioStream):
		return null
	if player.playing or player.stream_paused:
		player.stop()
		_ended_at = _t
	elif current_priority >= 0 and _hold.is_empty():
		_ended_at = _t          # it ended this very frame, before _process saw it
	player.stream = stream
	_played = 0.0
	player.bus = BUS_RADIO if radio else BUS
	current_id = path
	current_priority = prio
	said += 1
	if _t - _ended_at < GAP:
		_hold = [path, prio, radio]
	else:
		_hold = []
		player.play()
	return player


func stop() -> void:
	_queue.clear()
	_hold = []
	if player != null and (player.playing or player.stream_paused):
		player.stop()
		_ended_at = _t
	current_priority = -1


## Stop only if what is playing is this priority or lower (a skipped line).
func stop_priority(prio: int) -> void:
	if current_priority <= prio:
		stop()


## While someone is talking, the music, world sounds and ambience are turned
## down (and come back up smoothly) so the line is easy to hear. The voice
## itself gets a little extra gain. Done with an Amplify effect on each bus,
## so the player's own volume sliders are left alone.
const DUCK_DB := {&"Music": -14.0, &"SFX": -7.0, &"Ambience": -9.0}
const VOICE_GAIN_DB := 4.0
var _duck_fx := {}
var _duck := 0.0

func _amp_on(bus: StringName) -> AudioEffectAmplify:
	var i = AudioServer.get_bus_index(bus)
	if i < 0:
		return null
	for e in AudioServer.get_bus_effect_count(i):
		var fx = AudioServer.get_bus_effect(i, e)
		if fx is AudioEffectAmplify and fx.resource_name == "voice_duck":
			return fx
	var amp = AudioEffectAmplify.new()
	amp.resource_name = "voice_duck"
	AudioServer.add_bus_effect(i, amp)
	return amp

func _update_duck(delta: float) -> void:
	if _duck_fx.is_empty():
		for b in DUCK_DB:
			var fx = _amp_on(b)
			if fx:
				_duck_fx[b] = fx
		var v = _amp_on(BUS)
		if v:
			v.volume_db = VOICE_GAIN_DB
	var want = 1.0 if (player != null and is_speaking() and current_priority >= 1) else 0.0
	_duck = move_toward(_duck, want, delta * (5.0 if want > _duck else 1.6))
	for b in _duck_fx:
		_duck_fx[b].volume_db = DUCK_DB[b] * _duck


func _process(delta: float) -> void:
	_t += delta
	_update_duck(delta)
	if player == null:
		return
	if not _hold.is_empty():
		if _t - _ended_at >= GAP:
			_hold = []
			player.play()
		return
	if is_speaking():
		# A stalled sound device (headset dropped, output suspended) leaves the
		# player "playing" at position zero for ever, and everything that
		# waits for a line to end - conversations, the story's radio calls, a
		# boss waiting for its briefing - waits with it. Wall-clock time, so
		# slow motion and a paused game do not count.
		var now = Time.get_ticks_msec()
		var step = clampf((now - _stall_ms) / 1000.0, 0.0, 0.25)
		_stall_ms = now
		if player.playing and not player.stream_paused and player.stream != null:
			_played += step
			if _played > player.stream.get_length() / maxf(player.pitch_scale, 0.1) + STALL_SLACK:
				push_warning("[voice] a line never finished playing; moving on")
				player.stop()
		return
	_played = 0.0
	if current_priority >= 0:
		current_priority = -1
		_ended_at = _t
	if not _queue.is_empty() and _t - _ended_at >= GAP:
		var q = _queue.pop_front()
		_start(q[0], q[1], q[2])


# --- HUD messages ---------------------------------------------------------------

## Finds the speaker and the spoken line in a HUD message: [speaker, line,
## pure]. pure = the message is nothing but that line. [] if there is none.
func parse_message(title: String, sub := "") -> Array:
	var m = _name_re.search(title)
	if m != null and Index.NAMES.has(m.get_string(1).strip_edges()):
		var who = str(Index.NAMES[m.get_string(1).strip_edges()])
		if find(who, m.get_string(2)) != "":
			return [who, m.get_string(2), sub == ""]
		# A bark with an aside, or a quote with a remark after it:
		#   Harold: HRAH!   (Swatted! Stay out of reach.)  /  Shh: "...Acceptable." She stamps your card.
		var said = VL.bark_text(title.substr(title.find(":") + 1))
		if said != "" and find(who, said) != "":
			return [who, said, false]
	for t in [title, sub]:
		if Index.LOOSE.has(t):
			return [str(Index.LOOSE[t]), t, false]
	# A known line inside a longer message ("Easter egg 3/18: ... +20 crystals").
	var best = ""
	for t in [title, sub]:
		if t.length() < MIN_SUBSTRING:
			continue
		for k in Index.LOOSE:
			if k.length() >= MIN_SUBSTRING and k.length() > best.length() and t.contains(k):
				best = k
	if best != "":
		return [str(Index.LOOSE[best]), best, false]
	return []


func _call_pending() -> bool:
	var st = get_tree().get_first_node_in_group("story")
	return st != null and st.has_method("calls_pending") and st.calls_pending()


## Speaks a HUD message if it holds a known line. {} if nothing was said.
func say_message(title: String, sub := "") -> Dictionary:
	if not enabled():
		return {}
	var hit = parse_message(title, sub)
	if hit.is_empty():
		return {}
	# A character's bark is not started when a radio call is waiting to play
	# or a (possibly text-only) dialogue line is up: it would be cut off or
	# talk across the subtitle. The message is still shown.
	if hit[0] != VL.NARRATOR and hit[0] != VL.COACH and _call_pending():
		return {}
	# Boss barks from someone flying (Jinx, Skids in Sky Hog One) come over the radio.
	var p = say(hit[0], hit[1], {"priority": 1, "radio": Index.RADIO.has(VL.line_id(hit[0], hit[1]))})
	if p == null:
		return {}
	return {"length": line_time(p), "pure": hit[2]}
