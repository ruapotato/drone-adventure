extends Node3D
## The hum. Everybody in the valley talks about it - Marv has been recording
## it since 1983, the hive's own lore says the city's hum jams cheap video -
## and until now nothing in the game actually made a sound. This node is the
## hum itself, in three voices, all on the Ambience bus:
##
##   deep     the hive, under the valley. Silent at the surface, fades in
##            below FADE_TOP, full by the Queen's throne. The pitch sags with
##            depth. When the Queen falls it stops for good ("It's quiet. No
##            hum. First time since 1983.").
##   crystal  the nearest uncollected crystal, positional, so a cluster in the
##            dark can be heard before it is seen. Two octaves above the deep
##            hum: Marv is right that it is the same note.
##   part     the nearest lost drone part, positional and further-carrying,
##            a thin metallic ring over the hum: a part can be found by ear.
##
## All three streams are synthesised once (no assets) and loop seamlessly.
## The world builds this node; it needs nothing but the drone.

const RATE := 22050
const BASE_HZ := 65.41          # C2: the note of the hum
const FADE_TOP := -60.0         # above this the deep hum cannot be heard
const HIVE_TOP := -100.0        # features/hive/hive_layout.gd
const DEEP_Y := -268.0          # the Queen's throne: the hum at its loudest
const RETARGET := 0.25          # seconds between searches for what to track
const CRYSTAL_RANGE := 16.0
const PART_RANGE := 30.0
const EASE := 2.5               # volume easing per second

static var _cache := {}

var world: Node = null
var drone: Node3D = null

var _deep: AudioStreamPlayer
var _crystal: AudioStreamPlayer3D
var _part: AudioStreamPlayer3D
var _want := {"deep": 0.0, "crystal": 0.0, "part": 0.0}
var _have := {"deep": 0.0, "crystal": 0.0, "part": 0.0}
var _t := 0.0
var _quiet := false             # the Queen is down: the deep hum has stopped


# --- The sounds ---------------------------------------------------------------------

## A seamless loop built from partials of BASE_HZ. parts: [[harmonic, gain]],
## beat: a slow amplitude wobble in Hz, secs: loop length (a whole number of
## cycles of every partial and of the beat, or it clicks).
static func stream(kind: String) -> AudioStreamWAV:
	if not _cache.has(kind):
		_cache[kind] = _make(kind)
	return _cache[kind]


static func _make(kind: String) -> AudioStreamWAV:
	match kind:
		"deep":
			# The hive: the fundamental, its fifth and a touch of the octave,
			# breathing twice a second. Felt more than heard.
			return _tone([[1.0, 0.55], [1.5, 0.22], [2.0, 0.12], [2.98, 0.05]], 0.5, 2.0, 0.3)
		"crystal":
			# Two octaves up, with a sliver of detuning so a cluster shimmers.
			return _tone([[4.0, 0.42], [6.0, 0.16], [8.03, 0.1], [12.0, 0.05]], 1.5, 2.0, 0.22)
		"part":
			# Metal: a high ring over the same note, flickering.
			return _tone([[4.0, 0.2], [9.0, 0.22], [13.02, 0.14], [18.0, 0.07]], 3.0, 2.0, 0.45)
	return _tone([[1.0, 0.5]], 1.0, 1.0, 0.2)


static func _tone(parts: Array, beat: float, secs: float, depth: float) -> AudioStreamWAV:
	var n = int(RATE * secs)
	var data = PackedByteArray()
	data.resize(n * 2)
	var peak = 0.0
	for p in parts:
		peak += float(p[1])
	peak = maxf(peak, 0.001)
	# Every partial (and the wobble) is nudged to a whole number of cycles in
	# the loop: C2 is 65.41 Hz, which leaves 0.82 of a cycle hanging off the
	# end of two seconds, and that is a tick every time it comes round.
	var secs_real = float(n) / RATE
	var hz = []
	for p in parts:
		hz.append(maxf(roundf(BASE_HZ * float(p[0]) * secs_real), 1.0) / secs_real)
	var wob = maxf(roundf(beat * secs_real), 1.0) / secs_real
	for i in n:
		var t = float(i) / RATE
		var s = 0.0
		for k in parts.size():
			s += float(parts[k][1]) * sin(TAU * hz[k] * t)
		s = s / peak * (1.0 - depth + depth * sin(TAU * wob * t))
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 20000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


# --- Setup --------------------------------------------------------------------------

func _ready() -> void:
	_deep = AudioStreamPlayer.new()
	_deep.stream = stream("deep")
	_deep.bus = &"Ambience"
	_deep.volume_db = -80.0
	add_child(_deep)
	_crystal = _spatial("crystal", CRYSTAL_RANGE, 3.0)
	_part = _spatial("part", PART_RANGE, 5.0)


func _spatial(kind: String, max_d: float, unit: float) -> AudioStreamPlayer3D:
	var p = AudioStreamPlayer3D.new()
	p.stream = stream(kind)
	p.bus = &"Ambience"
	p.volume_db = -80.0
	p.unit_size = unit
	p.max_distance = max_d
	p.attenuation_filter_cutoff_hz = 9000.0
	p.top_level = true
	add_child(p)
	return p


# --- Per frame ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if drone == null or not is_instance_valid(drone):
		drone = world.get("drone") if world != null else null
		if drone == null:
			return
	_t -= delta
	if _t <= 0.0:
		_t = RETARGET
		_retarget()
	for key in _want:
		_have[key] = move_toward(_have[key], _want[key], EASE * delta)
	_voice(_deep, _have["deep"])
	_voice(_crystal, _have["crystal"])
	_voice(_part, _have["part"])


func _voice(p, gain: float) -> void:
	if gain <= 0.001:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(clampf(gain, 0.0, 1.0))
	if not p.playing:
		p.play()


## What each voice should be doing now (4 Hz).
func _retarget() -> void:
	var dp = drone.global_position
	if not _quiet and _heart_down():
		_quiet = true
	# The hive, below the valley floor.
	var deep = 0.0
	if not _quiet and dp.y < FADE_TOP:
		if dp.y > HIVE_TOP:
			deep = 0.3 * (FADE_TOP - dp.y) / (FADE_TOP - HIVE_TOP)
		else:
			deep = 0.3 + 0.7 * clampf((HIVE_TOP - dp.y) / (HIVE_TOP - DEEP_Y), 0.0, 1.0)
	_want["deep"] = deep * 0.5
	_deep.pitch_scale = 1.0 - 0.15 * clampf((FADE_TOP - dp.y) / (FADE_TOP - DEEP_Y), 0.0, 1.0)
	# The nearest crystal and the nearest lost part.
	# (Marv's probe shards are the same stuff and ring the same note.)
	_want["crystal"] = _track(_crystal, ["crystals", "hum_shards"], CRYSTAL_RANGE, dp, 0.55)
	_want["part"] = _track(_part, "drone_parts", PART_RANGE, dp, 0.5)


## Moves a positional voice onto the nearest live thing in `group` and returns
## the gain it should have (0 if there is nothing in range).
func _track(p: AudioStreamPlayer3D, groups, range_m: float, dp: Vector3, loud: float) -> float:
	var best: Node3D = null
	var bd = range_m * range_m
	var nodes: Array = []
	for g in (groups if groups is Array else [groups]):
		nodes.append_array(get_tree().get_nodes_in_group(g))
	for n in nodes:
		if not (n is Node3D) or not is_instance_valid(n) or not n.visible:
			continue
		if n.get("collected") == true:
			continue
		var d = (n.global_position - dp).length_squared()
		if d < bd:
			bd = d
			best = n
	if best == null:
		return 0.0
	p.global_position = best.global_position
	# Quieter once the Queen is gone: the stuff still rings, but faintly.
	return loud * (0.45 if _quiet else 1.0)


func _heart_down() -> bool:
	var story = get_tree().get_first_node_in_group("story")
	if story != null and story.has_method("heart_down"):
		return bool(story.heart_down())
	return false
