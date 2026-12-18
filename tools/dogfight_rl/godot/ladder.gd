extends SceneTree
## The whole ladder, headless, with a test pilot's sheet in the player's seat:
## how hard each match is, and a soak of every format with the net brains.
##   SEAT=expert N=5 [DIFF=1] [LEVELS=0,1,2] [CLASSIC=1] [EXH=1] [NET=/abs/weights.json] OUT=/abs/file.json godot --headless --script /abs/ladder.gd
const Arena = preload("res://features/dogfight/arena.gd")
const Data = preload("res://features/dogfight/arena_data.gd")
const NetPilot = preload("res://features/dogfight/net_pilot.gd")

var arena
var queue: Array = []
var cur = null
var results: Array = []
var flags := {"nan": 0, "out": 0, "stuck": 0}
var track := {}
var max_fighters := 0
var _started := false


func env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d


func _process(_d):
	if not _started:
		_started = true
		var ts = float(env("TS", "8"))
		Engine.time_scale = ts
		Engine.physics_ticks_per_second = int(round(60.0 * ts))
		Engine.max_physics_steps_per_frame = 64
		arena = Arena.new()
		root.add_child(arena)
		arena.auto = true
		arena.mute = true
		arena.bot_seat = env("SEAT", "expert")
		arena.setup(null, null, null, {})
		arena.match_over.connect(_done)
		var lv = []
		if env("LEVELS", "") != "":
			for x in env("LEVELS", "").split(","):
				lv.append(int(x))
		else:
			for i in Data.LEVELS.size():
				lv.append(i)
		for i in lv:
			for k in int(env("N", "5")):
				queue.append([i, k + 1])
		if env("EXH", "") != "":
			for k in int(env("N", "5")):
				queue.append([-1, k + 1])
		var pr = Node.new()
		pr.set_script(load((get_script() as Script).resource_path.get_base_dir() + "/tick_probe.gd"))
		pr.host = self
		pr.process_physics_priority = -100
		root.add_child(pr)
		_next()
	return false


func _next():
	if queue.is_empty():
		_report()
		quit()
		return
	cur = queue.pop_front()
	# (DIFF: every ladder match at that difficulty; unset: each at its own level. VENUE: where exhibitions are flown.)
	arena.progress = {"difficulty": int(env("DIFF", "1")), "ladder_level": int(env("DIFF", "-1")), "classic": env("CLASSIC", "") != "", "venue": env("VENUE", "gym")}
	arena.rng.seed = cur[1] * 7919 + cur[0] * 31 + 5
	track.clear()
	if env("NET", "") != "":
		NetPilot.default_path = env("NET", "")
	if cur[0] >= 0:
		arena.begin_level(cur[0])
	else:
		arena.begin_exhibition(3, 3)


func _phys():
	if arena == null or arena.state != "fight":
		return
	if arena.clock > 400.0:
		arena._finish(false, "cap")
		return
	max_fighters = maxi(max_fighters, arena.fighters.size())
	for f in arena.fighters:
		var p: Vector3 = f.pos() - arena.global_position
		if is_nan(p.x) or is_nan(p.y) or is_nan(p.z):
			flags.nan += 1
			continue
		if absf(p.x) > float(arena.geo.hx) + 0.01 or absf(p.z) > float(arena.geo.hz) + 0.01 or p.y < -0.01 or p.y > float(arena.geo.h) + 0.01:
			flags.out += 1
		if not (f is NetPilot):
			continue
		var id = f.get_instance_id()
		if not f.alive:
			track.erase(id)
			continue
		if not track.has(id):
			track[id] = [p, arena.clock, 0.0]
			continue
		var tr = track[id]
		tr[2] = maxf(tr[2], p.distance_to(tr[0]))
		if arena.clock - tr[1] >= 8.0:
			if tr[2] < 1.0 and not f.los:
				flags.stuck += 1
			track[id] = [p, arena.clock, 0.0]


func _done(res: Dictionary):
	var nets = 0
	for f in arena.fighters:
		if f is NetPilot:
			nets += 1
	results.append({"level": cur[0], "seed": cur[1], "won": res.won, "time": res.time, "reason": res.reason, "kos": res.kos, "falls": res.falls, "acc": res.acc, "nets": nets,
		"format": res.format})
	_next.call_deferred()


func _report():
	var by = {}
	for r in results:
		if not by.has(r.level):
			by[r.level] = {"n": 0, "won": 0, "time": 0.0, "kos": 0, "falls": 0, "nets": r.nets, "format": r.format, "clock": 0}
		var b = by[r.level]
		b.n += 1
		b.won += 1 if r.won else 0
		b.time += r.time
		b.kos += r.kos
		b.falls += r.falls
		b.clock += 1 if r.reason == "time" else 0
	for k in by:
		var b = by[k]
		var title = str(Data.LEVELS[k].title) if k >= 0 else "Exhibition x3"
		print("LEVEL %2d %-22s %-9s net pilots %d  seat (%s) wins %d/%d  avg %3.0fs  seat knockouts %.1f falls %.1f  on the clock %d" % [k + 1, title, b.format, b.nets, env("SEAT", "expert"), b.won, b.n,
			b.time / b.n, float(b.kos) / b.n, float(b.falls) / b.n, b.clock])
	print("FLAGS ", flags, "  most whoops at once ", max_fighters, "  net decisions ", NetPilot.stat_decisions, " avg ", snappedf(float(NetPilot.stat_usec) / maxf(NetPilot.stat_decisions, 1), 0.1),
		" us, max ", NetPilot.stat_usec_max, " us  arena tick avg ", snappedf(float(arena.stat_usec) / maxf(arena.stat_ticks, 1), 0.1), " us max ", arena.stat_usec_max, " us")
	if env("OUT", "") != "":
		var f = FileAccess.open(env("OUT", ""), FileAccess.WRITE)
		f.store_string(JSON.stringify({"results": results, "flags": flags}))
		f.close()
