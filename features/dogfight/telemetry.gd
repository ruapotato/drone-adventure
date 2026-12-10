extends RefCounted
## What actually happened in a match, written to the player's own machine so
## the club pilots can be tuned against real play (nothing is sent anywhere):
##   user://dogfight_telemetry.jsonl   one JSON line per match (capped at
##                                     MAX_BYTES: the oldest lines go first)
##   user://dogfight_traces/*.json     a 10 Hz trace of each match (the
##                                     newest KEEP_TRACES are kept)
## Switched off with the "Match log" button on the arena board
## (drone.inventory["dogfight"]["telemetry_off"]). Only matches the player
## flies are logged (not the headless test pilots, unless `force`).
##
## The summary line: {v, when, level, title, format, difficulty, won, reason,
## length, player: {...}, pilots: [{...}], hits_on_player: [...]}. Player and
## pilot blocks share: rounds, hits, hit_rate, damage_dealt, damage_taken,
## knockouts, falls, ttk (seconds from first damage to each knockout scored),
## sight_time (seconds with a clear line between this fighter and an enemy),
## aim_time, avg_speed, avg_range (at the moment of firing), pickups. A pilot
## block adds: name, peeks, peeks_fired, peeks_cut, first_round (seconds from
## sighting to first round, mean), deaths: [{t, range, aim_mode, phase,
## speed, looking_at_player, shot_off_nose_deg, rounds_this_life, ttk}].
## hits_on_player: [{t, by, range, player_speed, hovering, player_aim}].
##
## The trace: {v, level, difficulty, hz, fields, pilots: [names], rows}. A row
## is [t, x, y, z, vx, vy, vz, yaw, pitch, roll, throttle, yaw_stick,
## pitch_stick, roll_stick, aim, fire, gimbal, hp, then x, y, z, hp for each
## pilot]. Positions are arena-local metres, angles degrees, sticks -1..1.

const LINES := "user://dogfight_telemetry.jsonl"
const TRACE_DIR := "user://dogfight_traces"
const MAX_BYTES := 3000000
const KEEP_TRACES := 40
const HZ := 10.0

var arena = null
var on := false
var force := false
var rows: Array = []
var S := {}                   # fighter instance id -> running sums
var hits_on_player: Array = []
var _t := 0.0
var _order: Array = []        # pilots in the order they joined


func start(p_arena) -> void:
	arena = p_arena
	on = (force or arena.real_seat()) and not bool(arena.progress.get("telemetry_off", false)) and str(arena.format) != "free" and str(arena.online) == ""
	rows = []
	S = {}
	hits_on_player = []
	_order = []
	_t = 0.0


func _s(f) -> Dictionary:
	var id = f.get_instance_id()
	if not S.has(id):
		S[id] = {"name": str(f.display), "seat": f == arena.seat, "dealt": 0.0, "sight": 0.0, "aim": 0.0, "speed": 0.0, "time": 0.0,
			"range": 0.0, "range_n": 0, "pickups": [], "ttk": [], "deaths": [], "first_dmg": {}, "life_shots0": 0, "shots_seen": 0, "f": f}
		if f != arena.seat:
			_order.append(id)
	return S[id]


func tick(delta: float) -> void:
	if not on or arena.seat == null:
		return
	var seat = arena.seat
	var sp: Vector3 = seat.pos()
	var seen := false
	for f in arena.fighters:
		var s = _s(f)
		if not f.alive:
			continue
		s.time += delta
		s.speed += f.vel.length() * delta
		if f.shots > s.shots_seen:       # fired since the last tick: note the range
			var tg = seat if f != seat else _nearest_enemy(seat)
			if tg != null:
				s.range += f.pos().distance_to(tg.pos()) * (f.shots - s.shots_seen)
				s.range_n += f.shots - s.shots_seen
			s.shots_seen = f.shots
		if f != seat:
			if f.get("body") != null and f.body.aim_held:
				s.aim += delta
			if seat.alive and f.get("sight_ok") == true and f.get("target") == seat:
				s.sight += delta
				seen = true
	var ps = _s(seat)
	if seen:
		ps.sight += delta
	if arena.drone != null and Input.is_action_pressed("aim"):
		ps.aim += delta
	elif seat.get("body") != null and seat.body.aim_held:
		ps.aim += delta
	_t -= delta
	if _t <= 0.0:
		_t = 1.0 / HZ
		_row(seat)


func _nearest_enemy(f):
	var best = null
	var bd = INF
	for o in arena.fighters:
		if o != f and o.alive:
			var d = o.pos().distance_to(f.pos())
			if d < bd:
				bd = d
				best = o
	return best


func _row(seat) -> void:
	var O: Vector3 = arena.global_position
	var p: Vector3 = seat.pos() - O
	var v: Vector3 = seat.vel
	var r = [snappedf(arena.clock, 0.01), snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01), snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]
	var body = arena.drone if arena.real_seat() else seat.get("body")
	if body != null:
		var e: Vector3 = body.global_transform.basis.get_euler()
		r.append_array([snappedf(rad_to_deg(e.y), 0.1), snappedf(rad_to_deg(e.x), 0.1), snappedf(rad_to_deg(e.z), 0.1),
			snappedf(body.axis_throttle, 0.01), snappedf(body.axis_yaw, 0.01), snappedf(body.axis_pitch, 0.01), snappedf(body.axis_roll, 0.01)])
		var aim = Input.is_action_pressed("aim") if arena.real_seat() else bool(body.aim_held)
		var fire = Input.is_action_pressed("fire") if arena.real_seat() else seat.burst_left > 0
		r.append_array([1 if aim else 0, 1 if fire else 0, snappedf(rad_to_deg(body.cam_pitch_add), 0.1)])
	else:
		r.append_array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	r.append(snappedf(seat.hp, 0.1))
	for id in _order:
		var f = S[id].f
		if is_instance_valid(f):
			var q: Vector3 = f.pos() - O
			r.append_array([snappedf(q.x, 0.01), snappedf(q.y, 0.01), snappedf(q.z, 0.01), snappedf(f.hp if f.alive else 0.0, 0.1)])
		else:
			r.append_array([0, 0, 0, 0])
	rows.append(r)


func hit(victim, from, amount: float) -> void:
	if not on or from == null or not is_instance_valid(from):
		return
	var a = _s(from)
	a.dealt += amount
	var vid = victim.get_instance_id()
	if not a.first_dmg.has(vid):
		a.first_dmg[vid] = arena.clock
	if victim == arena.seat:
		var sp = victim.vel.length()
		var aim = Input.is_action_pressed("aim") if arena.real_seat() else (victim.get("body") != null and victim.body.aim_held)
		hits_on_player.append({"t": snappedf(arena.clock, 0.01), "by": str(from.display), "range": snappedf(from.pos().distance_to(victim.pos()), 0.1),
			"player_speed": snappedf(sp, 0.1), "hovering": sp < 1.5, "player_aim": aim})


func pickup(f, kind: String) -> void:
	if on:
		_s(f).pickups.append(kind)


func knockout(victim, by) -> void:
	if not on:
		return
	var v = _s(victim)
	var ttk = -1.0
	if by != null and is_instance_valid(by):
		var a = _s(by)
		var vid = victim.get_instance_id()
		if a.first_dmg.has(vid):
			ttk = arena.clock - float(a.first_dmg[vid])
			a.ttk.append(snappedf(ttk, 0.01))
			a.first_dmg.erase(vid)
	if victim != arena.seat and by != null and is_instance_valid(by) and victim.get("body") != null:
		var to: Vector3 = by.pos() - victim.pos()
		var fwd = Vector3(-sin(victim.yaw), 0.0, -cos(victim.yaw))
		var off = rad_to_deg(fwd.angle_to(Vector3(to.x, 0.0, to.z).normalized())) if to.length() > 0.01 else 0.0
		v.deaths.append({"t": snappedf(arena.clock, 0.01), "range": snappedf(to.length(), 0.1), "aim_mode": bool(victim.body.aim_held),
			"phase": str(victim.mode) + "/" + str(victim.pattern) + "/" + str(victim.cps), "speed": snappedf(victim.vel.length(), 0.1),
			"looking_at_player": off < 30.0, "shot_off_nose_deg": snappedf(off, 1.0), "rounds_this_life": victim.shots - int(v.life_shots0), "ttk": snappedf(ttk, 0.01)})
	v.life_shots0 = victim.shots


func _block(f, s: Dictionary) -> Dictionary:
	var out = {"rounds": f.shots, "hits": f.hits, "hit_rate": snappedf(100.0 * f.hits / maxf(f.shots, 1.0), 0.1), "damage_dealt": snappedf(s.dealt, 0.1),
		"damage_taken": snappedf(f.stat_damage, 0.1), "knockouts": f.kos, "falls": f.falls, "ttk": s.ttk, "sight_time": snappedf(s.sight, 0.1),
		"aim_time": snappedf(s.aim, 0.1), "avg_speed": snappedf(s.speed / maxf(s.time, 0.01), 0.01), "avg_range": snappedf(s.range / maxf(s.range_n, 1), 0.1), "pickups": s.pickups}
	if f != arena.seat:
		out["name"] = s.name
		out["peeks"] = int(f.get("stat_peeks")) if f.get("stat_peeks") != null else 0
		out["peeks_fired"] = int(f.get("stat_peeks_fired")) if f.get("stat_peeks_fired") != null else 0
		out["peeks_cut"] = int(f.get("stat_peeks_cut")) if f.get("stat_peeks_cut") != null else 0
		var fr = f.get("stat_first")
		out["first_round"] = snappedf(float(fr[0]) / maxf(float(fr[1]), 1.0), 0.01) if fr != null else 0.0
		out["deaths"] = s.deaths
	return out


## The match is over: one line in the log, one trace file.
func finish(res: Dictionary) -> void:
	if not on or arena.seat == null:
		return
	on = false
	var pilots = []
	for id in _order:
		if is_instance_valid(S[id].f):
			pilots.append(_block(S[id].f, S[id]))
	var line = {"v": 1, "when": Time.get_datetime_string_from_system(), "level": str(arena.level.get("id", "")), "title": str(arena.level.get("title", "")),
		"format": str(arena.format), "difficulty": int(arena.progress.get("difficulty", 1)),
		"venue": str(arena.venue), "brains": ("net" if arena.net_brains() else "classic"), "net": str(arena.net_path()).get_file(), "won": bool(res.get("won", false)), "reason": str(res.get("reason", "")),
		"length": snappedf(arena.clock, 0.1), "player": _block(arena.seat, _s(arena.seat)), "pilots": pilots, "hits_on_player": hits_on_player}
	_append_line(JSON.stringify(line))
	var names = []
	for id in _order:
		names.append(S[id].name)
	DirAccess.make_dir_recursive_absolute(TRACE_DIR)
	var path = "%s/%d_%s.json" % [TRACE_DIR, int(Time.get_unix_time_from_system()), str(arena.level.get("id", "match"))]
	var f = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"v": 1, "level": line.level, "difficulty": line.difficulty, "hz": HZ, "pilots": names,
			"fields": ["t", "x", "y", "z", "vx", "vy", "vz", "yaw", "pitch", "roll", "throttle", "yaw_stick", "pitch_stick", "roll_stick", "aim", "fire", "gimbal", "hp", "then x,y,z,hp per pilot"],
			"rows": rows}))
		f.close()
	_prune_traces()
	rows = []
	S = {}


func _append_line(text: String) -> void:
	var old = ""
	if FileAccess.file_exists(LINES):
		old = FileAccess.get_file_as_string(LINES)
	if old.length() + text.length() > MAX_BYTES:
		# Drop the oldest half.
		var lines = old.split("\n", false)
		old = "\n".join(lines.slice(lines.size() / 2)) + "\n"
	var f = FileAccess.open(LINES, FileAccess.WRITE)
	if f != null:
		f.store_string(old + text + "\n")
		f.close()


func _prune_traces() -> void:
	var d = DirAccess.open(TRACE_DIR)
	if d == null:
		return
	var files = Array(d.get_files())
	files.sort()
	while files.size() > KEEP_TRACES:
		d.remove(files.pop_front())
