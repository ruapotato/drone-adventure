extends Node
## Situational music with crossfades. Created by world.gd as "music_director".
##
## - Picks a situation (boss, combat, shop, high, sky city, hive, night,
##   forest/ridges, meadow) from world / drone state twice a second.
## - A new situation must hold for a short dwell before the music changes
##   (urgent ones like boss / combat quickly, calm ones after 5 s), so flying
##   up and down across a zone edge doesn't restart anything. Coming back to a
##   situation within RESUME_TIME picks its track up where it left off.
## - Each situation has a playlist; tracks are shuffled (a bag, refilled when
##   empty) and the same track never plays twice in a row.
## - Two players, equal-power crossfade of FADE seconds. world.music is the
##   first player and the "master": the boss fight sets world.music.pitch_scale
##   in phase 3, and the second player copies it every frame.
## - Every track is played at about TARGET_RMS (gains from measured RMS, see
##   TRACKS). Both players are on the Music bus.

const TARGET_RMS := -23.0
const FADE := 2.5
const DWELL_URGENT := 0.8
const DWELL_CALM := 5.0
const MIN_PLAY := 8.0          # a calm situation change waits until the music has played this long
const RESUME_TIME := 120.0
const TICK := 0.5
const RIDGE_GROUND_Y := -12.0  # the meadow floor is ~-27..-48: ground above this is hills / ridges
const WILDS_DIST := 650.0      # this far from home (flat) counts as the wild woods
const COMBAT_RANGE := 80.0     # mini UFOs this close mean a fight

## id -> [path, whole-file RMS dBFS measured with ffmpeg]
const TRACKS := {
	# Old soundtrack
	"meadow": ["res://import/CC_by_4_migfus20_asdf_2.mp3", -25.6],
	"city": ["res://import/CC-BY_Spring_Spring_Title_field 2_Master.ogg", -14.3],
	"heighup": ["res://import/CC_by_3.0_Matthew Pablo_Desolate Collection/Desolate.mp3", -18.4],
	"underground": ["res://import/CC0_by_mrpoly_awesomeness.wav", -18.2],
	"shop": ["res://import/CC_BY_3.0_Varon_Kein_The Three Princesses of Lilac Meadow.ogg", -17.7],
	"ufo": ["res://import/CC0_ruskerdax_-_the_creep.mp3", -17.2],
	"dogs": ["res://import/CC0_by_celestialghost8_Inevitable Doom.wav", -17.7],
	# Music by David Hamner (from The Legend of Tux)
	"boss": ["res://audio/music/tux/boss.ogg", -21.6],
	"brookhold": ["res://audio/music/tux/brookhold.ogg", -22.5],
	"burnt_hollow": ["res://audio/music/tux/burnt_hollow.ogg", -21.0],
	"combat": ["res://audio/music/tux/combat.ogg", -19.3],
	"dungeon_first": ["res://audio/music/tux/dungeon_first.ogg", -19.5],
	"hearthold": ["res://audio/music/tux/hearthold.ogg", -21.0],
	"mirelake": ["res://audio/music/tux/mirelake.ogg", -19.9],
	"sigilkeep": ["res://audio/music/tux/sigilkeep.ogg", -20.0],
	"sourceplain": ["res://audio/music/tux/sourceplain.ogg", -21.9],
	"stoneroost": ["res://audio/music/tux/stoneroost.ogg", -20.8],
	"wyrdkin_glade": ["res://audio/music/tux/wyrdkin_glade.ogg", -22.1],
	"wyrdwood": ["res://audio/music/tux/wyrdwood.ogg", -20.8],
}

## Night gets the darker tracks (lowest spectral centroid: mirelake 470 Hz,
## brookhold 490, wyrdkin_glade 590); the day meadow the brighter ones.
const PLAYLISTS := {
	"meadow": ["meadow", "sourceplain", "hearthold", "brookhold", "wyrdkin_glade"],
	"night": ["mirelake", "wyrdkin_glade", "brookhold"],
	"forest": ["wyrdwood", "wyrdkin_glade"],
	"sky_city": ["city", "hearthold"],
	"high": ["heighup"],
	"hive": ["dungeon_first", "burnt_hollow", "sigilkeep", "stoneroost", "underground"],
	"shop": ["shop"],
	"combat": ["combat"],
	"dogs": ["dogs", "combat"],
	"boss": ["boss", "ufo"],
}
const URGENT := ["boss", "combat", "dogs", "shop"]
## Extra dB per situation on top of the loudness match.
const SITUATION_DB := {"shop": -3.0, "night": -1.0}

var world: Node = null
var players: Array = []    # [world.music, second player]
var cur := 0               # index of the player fading in / playing
var fade_k := 1.0          # 0..1 crossfade progress
var _ramp := 1.0           # 0..1 fade-in when starting from silence
var gains := [-80.0, -80.0]

var situation := ""
var candidate := ""
var candidate_t := 0.0
var track := ""
var track_t := 0.0         # seconds this track has played
var last_track := ""
var bags := {}
var resume := {}           # situation -> [track, position, time left]
var _tick := 0.0
var _ridge_t := 0.0
var _ridge := false
var _streams := {}


func setup(w: Node) -> void:
	world = w
	var a: AudioStreamPlayer = world.music
	var b = AudioStreamPlayer.new()
	b.name = "music_b"
	b.finished.connect(on_finished.bind(b))
	world.add_child.call_deferred(b)
	for p in [a, b]:
		p.bus = &"Music"
		p.volume_db = -80.0
	players = [a, b]


func _stream(id: String) -> AudioStream:
	if not _streams.has(id):
		_streams[id] = load(TRACKS[id][0])
	return _streams[id]


func _gain(id: String) -> float:
	return clampf(TARGET_RMS - float(TRACKS[id][1]), -12.0, 6.0) + float(SITUATION_DB.get(situation, 0.0))


# --- Situation ------------------------------------------------------------------

func _drone() -> Node3D:
	var d = world.get("drone")
	return d if d != null and is_instance_valid(d) else null


func pick_situation() -> String:
	var d = _drone()
	if d == null:
		return "meadow"
	var ufos = world.get("ufos")
	if world.get("boss_max_life") != null or (ufos != null and ufos.get_child_count() > 0):
		return "boss"
	if world.get("dogs_pissed"):
		return "dogs"
	# Mini UFOs on the surface mean a fight. Underground they swarm all the
	# time, and the hive playlist is the soundtrack for that.
	if d.global_position.y > -50.0:
		for m in get_tree().get_nodes_in_group("mini_ufos"):
			if m is Node3D and is_instance_valid(m) and m.is_inside_tree() and m.global_position.distance_to(d.global_position) < COMBAT_RANGE:
				return "combat"
	var gui = world.get("gui")
	if gui != null and gui.get("message_box") != null and gui.message_box.visible:
		return "shop"
	var y = d.global_position.y
	if y > 750.0:
		return "high"
	if y > 430.0:
		return "sky_city"
	if y < -50.0:
		return "hive"
	if _is_night():
		return "night"
	if _ridge:
		return "forest"
	var spawn = world.get("spawn")
	if spawn != null:
		var flat = Vector2(d.global_position.x - spawn.global_position.x, d.global_position.z - spawn.global_position.z).length()
		if flat > WILDS_DIST:
			return "forest"
	return "meadow"


func _is_night() -> bool:
	var h = world.get("friendly_time")
	if h == null:
		return false
	h = float(h)
	if not world.get("friendly_time_am"):
		h += 12.0
	if h >= 24.0:
		h -= 24.0
	return h >= 20.5 or h < 5.5


func _update_ridge() -> void:
	var d = _drone()
	if d == null or not d.is_inside_tree():
		return
	var p = d.global_position
	var q = PhysicsRayQueryParameters3D.create(p, p - Vector3(0, 250, 0), 1)
	q.exclude = [d.get_rid()]
	var hit = d.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		# Hysteresis: 6 m band so a bumpy ridge line doesn't flip it.
		var gy = hit.position.y
		_ridge = gy > RIDGE_GROUND_Y - (6.0 if _ridge else 0.0)


# --- Playback -------------------------------------------------------------------------

func _next_track(sit: String) -> String:
	var list: Array = PLAYLISTS[sit]
	if list.size() == 1:
		return list[0]
	var bag: Array = bags.get(sit, [])
	if bag.is_empty():
		bag = list.duplicate()
		bag.shuffle()
	# Never the same track twice in a row.
	if bag[0] == last_track and bag.size() > 1:
		bag.push_back(bag.pop_front())
	elif bag[0] == last_track:
		bag = list.duplicate()
		bag.erase(last_track)
		bag.shuffle()
	var t = bag.pop_front()
	bags[sit] = bag
	return t


func _play(id: String, from := 0.0) -> void:
	var old = cur
	cur = 1 - cur
	var p: AudioStreamPlayer = players[cur]
	p.stream = _stream(id)
	p.pitch_scale = players[0].pitch_scale
	gains[cur] = _gain(id)
	p.volume_db = -80.0
	p.play(from)
	if not players[old].playing:
		fade_k = 1.0 # nothing to fade from: start straight away (with a short ramp below)
		_ramp = 0.0
	else:
		fade_k = 0.0
	if track != "":
		last_track = track
	track = id
	track_t = 0.0


func _switch(sit: String) -> void:
	# Remember where the old situation was.
	if situation != "" and track != "":
		var p: AudioStreamPlayer = players[cur]
		var length = p.stream.get_length() if p.stream else 0.0
		resume[situation] = [track, p.get_playback_position(), Time.get_ticks_msec() / 1000.0]
		if length <= 0.0:
			resume.erase(situation)
	situation = sit
	var r = resume.get(sit)
	var now = Time.get_ticks_msec() / 1000.0
	if r != null and now - float(r[2]) < RESUME_TIME and r[0] in PLAYLISTS[sit]:
		var t = r[0]
		var length = _stream(t).get_length()
		if float(r[1]) < length - FADE * 2.0:
			if t == track:
				return # already playing it
			_play(t, float(r[1]))
			return
	if track in PLAYLISTS[sit] and players[cur].playing:
		return # the current track belongs here too: keep it
	_play(_next_track(sit))


func on_finished(p: AudioStreamPlayer) -> void:
	# A track ran out without the fade-out catching it: move on.
	if p == players[cur] and situation != "":
		_play(_next_track(situation))


func update(delta: float) -> void:
	if world == null or players.size() < 2:
		return
	_tick -= delta
	_ridge_t -= delta
	if _ridge_t <= 0.0:
		_ridge_t = 1.0
		_update_ridge()
	if _tick <= 0.0:
		_tick = TICK
		var want = pick_situation()
		if situation == "":
			_switch(want)
		elif want == situation:
			candidate = ""
		else:
			if want != candidate:
				candidate = want
				candidate_t = 0.0
			# Into a fight/shop: fast. Between calm zones: after a dwell, and
			# not before the current music has had a moment.
			var dwell = DWELL_URGENT if want in URGENT else DWELL_CALM
			var may = want in URGENT or situation in URGENT or track_t >= MIN_PLAY
			if candidate_t >= dwell and may:
				candidate = ""
				_switch(want)
		candidate_t += TICK
	track_t += delta
	# End of track: crossfade into the next one from the same playlist.
	var p: AudioStreamPlayer = players[cur]
	if p.playing and p.stream and fade_k >= 1.0:
		var length = p.stream.get_length()
		if length > FADE * 3.0 and p.get_playback_position() > length - FADE:
			_play(_next_track(situation))
	_mix(delta)


func _mix(delta: float) -> void:
	# The boss sets world.music.pitch_scale; the other player follows it.
	players[1].pitch_scale = players[0].pitch_scale
	if fade_k < 1.0:
		fade_k = minf(1.0, fade_k + delta / FADE)
	_ramp = minf(1.0, _ramp + delta / 1.0)
	var k_in = sin(fade_k * PI * 0.5) * _ramp
	var k_out = cos(fade_k * PI * 0.5)
	var pin: AudioStreamPlayer = players[cur]
	var pout: AudioStreamPlayer = players[1 - cur]
	pin.volume_db = gains[cur] + linear_to_db(maxf(k_in, 0.0001))
	pout.volume_db = gains[1 - cur] + linear_to_db(maxf(k_out, 0.0001))
	if fade_k >= 1.0 and pout.playing:
		pout.stop()
