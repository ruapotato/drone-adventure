extends SceneTree
## Headless duels in the real arena: a club pilot's sheet flies the player's
## seat, and The Net (features/dogfight/net_pilot.gd) takes the other pad.
## No world and no drone are loaded; nothing is saved.
##
##   FOES=wobbles,noodle N=20 DIFF=1 OUT=/abs/results.json \
##   godot --headless --script /abs/path/duel.gd
## Env: FOES (pilot sheet ids), N (matches each), DIFF (0 Club .. 3 Unfair), TS (time scale, 8),
## NET (weights file; default the one in the repo), PICKUPS=1 (the duel's four pickup spots; default none),
## TRAJ=k (log the first k matches per foe as tracks), PARITY=/abs/file.json (dump observations for parity.py),
## FIXEDPADS=1 (default: random pads every round), KNOBS=temperature=1,extra_delay=2 (net_pilot.gd's handicap fields),
## FOES=oldnet with OLDNET=/abs/weights.json (another network flies the other side),
## VENUE=mansion (default gym; the venue's rules set the knockouts to win),
## FOES=hider (a test opponent that flies to the far end of the venue and sits there, never firing),
## KNOBS=nav_assist=0 (the net without net_pilot.gd's fallback navigator), OLDNAV=0 (the same for the OLDNET side),
## TARGET (knockouts to win, 2), TIME (match clock, 150), SEED0, NETSEAT=1 (The Net flies the seat instead).
const Arena = preload("res://features/dogfight/arena.gd")
const Data = preload("res://features/dogfight/arena_data.gd")
const NetPilot = preload("res://features/dogfight/net_pilot.gd")

var arena
var queue: Array = []
var cur = null
var results: Array = []
var net = null
var foe = null
var flags := {"nan": 0, "out": 0, "stuck": 0, "errors": 0}
var traj: Array = []
var parity: Array = []
var _started := false
var _mark := Vector3.ZERO
var _mark_t := 0.0
var _far := 0.0
var _stats := {}
var t0_wall := 0


func env(k: String, d: String) -> String:
	return OS.get_environment(k) if OS.get_environment(k) != "" else d


func _process(_d):
	if not _started:
		_started = true
		_begin()
	return false


func _begin():
	var ts = float(env("TS", "8"))
	Engine.time_scale = ts
	Engine.physics_ticks_per_second = int(round(60.0 * ts))      # the physics step stays 1/60 s
	Engine.max_physics_steps_per_frame = 64
	arena = Arena.new()
	root.add_child(arena)
	arena.auto = true
	arena.mute = true
	arena.setup(null, null, null, {})
	arena.match_over.connect(_done)
	for id in env("FOES", "wobbles").split(","):
		for i in int(env("N", "20")):
			queue.append([id, int(env("SEED0", "1")) + i])
	var pr = Node.new()
	pr.set_script(load((get_script() as Script).resource_path.get_base_dir() + "/tick_probe.gd"))
	pr.host = self
	pr.process_physics_priority = -100
	root.add_child(pr)
	t0_wall = Time.get_ticks_msec()
	_next()


func _next():
	if queue.is_empty():
		_report()
		quit()
		return
	cur = queue.pop_front()
	var foe_id: String = cur[0]
	arena.progress = {"difficulty": int(env("DIFF", "1")), "venue": env("VENUE", "gym")}
	arena.rng.seed = cur[1] * 7919 + foe_id.hash() % 1000 + 5
	var net_seat = env("NETSEAT", "") != ""
	var old_net = foe_id == "oldnet" or foe_id == "hider"          # the other side is another network (OLDNET = its weights file), or the test hider
	arena.net_random_pads = env("FIXEDPADS", "") == ""
	arena.bot_seat = "human" if (net_seat or old_net) else foe_id
	var level = {"id": "net_duel", "title": "Net duel", "format": "duel", "who": [foe_id if (net_seat and not old_net) else "noodle"], "target": int(env("TARGET", "2")),
		"time": float(env("TIME", "150")), "rule": "", "pickups": ["repair", "rapid", "triple", "shield"], "reward": 0, "stars": []}
	arena.begin_custom(level, -1)
	if env("PICKUPS", "") == "":
		arena.pickups.queue_free()
		arena.pickups = null
	# Swap the stand-in for The Net (the hook in arena.gd does this in the real game).
	var slot = 0 if net_seat else 1
	var old = arena.fighters[slot]
	net = NetPilot.new()
	if env("NET", "") != "":
		net.net_path = env("NET", "")
	arena.add_child(net)
	net.setup(arena, "net", arena.rng)
	net.fid = old.fid
	net.pad = old.pad
	net.team = old.team
	if net_seat:
		net.is_seat = true
		arena.seat = net
	arena.fighters[slot] = net
	old.queue_free()
	for kv in env("KNOBS", "").split(",", false):          # e.g. KNOBS=temperature=1,extra_delay=2
		var b = kv.split("=")
		net.set(b[0], float(b[1]) if not (net.get(b[0]) is int) else int(b[1]))
	if env("HANDICAP", "") != "":
		net.set_handicap(float(env("HANDICAP", "0")), float(env("TEMP", "0.7")), 1.0)
	if old_net:
		var o2 = arena.fighters[1 - slot]
		var other = NetPilot.new()
		other.net_path = env("OLDNET", "res://features/dogfight/nets/the_net.json")
		arena.add_child(other)
		other.setup(arena, "net", arena.rng)
		other.fid = o2.fid
		other.pad = o2.pad
		other.team = o2.team
		other.display = "OLD NET"
		other.test_hider = foe_id == "hider"          # no net: flies to the far end of the venue and sits there
		other.nav_assist = env("OLDNAV", "1") != "0"
		if slot == 1:
			other.is_seat = true
			arena.seat = other
		arena.fighters[1 - slot] = other
		o2.queue_free()
	arena.shuffle_pads()
	for f in arena.fighters:
		arena._send_home(f)
	foe = arena.fighters[1 - slot]
	if env("PARITY", "") != "" and parity.size() < 400:
		net.trace = []
	_mark = net.pos()
	_mark_t = 0.0
	_far = 0.0
	_stats = {"aim_t": 0.0, "fire_t": 0.0, "los_t": 0.0, "alt": 0.0, "speed": 0.0, "t": 0.0, "range": 0.0, "below": 0.0, "bumps": 0, "foe_aim_t": 0.0, "floor": 0.0, "still": 0.0, "idle_los": 0.0, "shots_los": 0, "net_pk": 0, "foe_pk": 0, "hot_t": 0.0}
	_rlog = []
	_rtot = 0
	_live = []
	_shots_seen = 0
	if cur[1] - int(env("SEED0", "1")) < int(env("TRAJ", "0")):
		traj.append({"foe": foe_id, "seed": cur[1], "rows": []})


var _lastv := Vector3.ZERO
var _shots_seen := 0
var _live: Array = []
var stuck_notes: Array = []
var _rlog: Array = []             # [match clock, net rounds, foe rounds] each time a round is decided
var _rtot := 0

func _phys():
	if arena != null and arena.seat_rounds + arena.foe_rounds != _rtot:
		_rtot = arena.seat_rounds + arena.foe_rounds
		var ns = env("NETSEAT", "") != ""
		_rlog.append([snappedf(arena.clock, 0.1), arena.seat_rounds if ns else arena.foe_rounds, arena.foe_rounds if ns else arena.seat_rounds])
	if arena == null or net == null or arena.state != "fight" or not is_instance_valid(net):
		return
	if arena.clock > maxf(float(env("TIME", "150")), float(arena.level.get("time", 0.0))) + 30.0:
		arena._finish(false, "cap")
		return
	var p: Vector3 = net.pos() - arena.global_position
	if is_nan(p.x) or is_nan(p.y) or is_nan(p.z):
		flags.nan += 1
		return
	if absf(p.x) > float(arena.geo.hx) + 0.01 or absf(p.z) > float(arena.geo.hz) + 0.01 or p.y < -0.01 or p.y > float(arena.geo.h) + 0.01:
		flags.out += 1
	var dt = 1.0 / 60.0
	if arena.pickups != null and is_instance_valid(arena.pickups):
		# Who took what: a spot that just went dark, and whoever is on it.
		var spots: Array = arena.pickups.spots
		if _live.size() != spots.size():
			_live.resize(spots.size())
			_live.fill(true)
		for i in spots.size():
			if _live[i] and not spots[i].live:
				var at: Vector3 = arena.global_position + spots[i].pos
				if net.pos().distance_to(at) < foe.pos().distance_to(at):
					_stats.net_pk += 1
				else:
					_stats.foe_pk += 1
			_live[i] = spots[i].live
	if net.alive and foe.alive:
		var s = _stats
		s.t += dt
		s.aim_t += dt if net.body.aim_held else 0.0
		s.foe_aim_t += dt if foe.body.aim_held else 0.0
		s.fire_t += dt if net.act[5] > 0.5 else 0.0
		s.los_t += dt if net.los else 0.0
		s.hot_t += dt if net.overheated else 0.0
		s.idle_los += dt if (net.los and net.act[5] < 0.5) else 0.0
		if net.shots > _shots_seen:
			if net.los:
				s.shots_los += net.shots - _shots_seen
			_shots_seen = net.shots
		s.alt += p.y * dt
		s.speed += net.vel.length() * dt
		s.range += net.pos().distance_to(foe.pos()) * dt
		s.below += dt if net.pos().y < foe.pos().y - 0.5 else 0.0
		s.floor += dt if p.y < 0.3 else 0.0
		s.still += dt if net.vel.length() < 0.3 else 0.0
		if (net.vel - _lastv).length() > 2.2:
			s.bumps += 1
		_lastv = net.vel
		# Stuck: has not moved a metre in 8 s while the opponent is out of sight.
		_far = maxf(_far, p.distance_to(_mark))
		_mark_t += dt
		if _mark_t > 8.0:
			if _far < 1.0 and not net.los:
				flags.stuck += 1
				if stuck_notes.size() < 40:
					stuck_notes.append("%s seed %d t=%.0f at (%.1f, %.1f, %.1f) speed %.1f aim %s trigger %s unseen %.0fs foe %.1f m away, foe mode %s; lean %.2f sticks [%.2f %.2f %.2f %.2f] rays down %.2f up %.2f ahead %.2f" % [cur[0], cur[1], arena.clock, p.x, p.y, p.z,
						net.vel.length(), str(net.body.aim_held), str(net.act[5] > 0.5), net.unseen_t, net.pos().distance_to(foe.pos()), str(foe.get("mode")) + "/" + str(foe.get("cps")), net.lean, net.act[0], net.act[1], net.act[2], net.act[3], (1.0 - net.obs[59]) * 10.0, (1.0 - net.obs[58]) * 10.0, (1.0 - net.obs[34]) * 10.0])
			_mark = p
			_mark_t = 0.0
			_far = 0.0
	if not traj.is_empty() and traj[-1].seed == cur[1] and traj[-1].foe == cur[0] and arena.stat_ticks % 6 == 0:
		var q: Vector3 = foe.pos() - arena.global_position
		traj[-1].rows.append([snappedf(arena.clock, 0.01), arena.round_n, snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01), snappedf(net.yaw, 0.01),
			1 if net.body.aim_held else 0, 1 if net.act[5] > 0.5 else 0, 1 if net.los else 0, net.hp, snappedf(q.x, 0.01), snappedf(q.y, 0.01), snappedf(q.z, 0.01),
			foe.hp, 1 if foe.body.aim_held else 0, 1 if net.alive else 0, 1 if foe.alive else 0, snappedf(foe.yaw, 0.01)])


func _done(res: Dictionary):
	var net_seat = env("NETSEAT", "") != ""
	var net_rounds = arena.seat_rounds if net_seat else arena.foe_rounds
	var foe_rounds = arena.foe_rounds if net_seat else arena.seat_rounds
	var net_won = bool(res.won) if net_seat else not bool(res.won)
	var s = _stats
	var T = maxf(s.t, 0.001)
	var row = {"foe": cur[0], "seed": cur[1], "net_won": net_won, "net_rounds": net_rounds, "foe_rounds": foe_rounds, "time": res.time, "reason": res.reason,
		"net_shots": net.shots, "net_hits": net.hits, "foe_shots": foe.shots, "foe_hits": foe.hits, "net_damage_taken": net.stat_damage, "foe_damage_taken": foe.stat_damage,
		"foe_max_hp": foe.max_hp, "aim_frac": s.aim_t / T, "foe_aim_frac": s.foe_aim_t / T, "fire_frac": s.fire_t / T, "los_frac": s.los_t / T, "alt": s.alt / T, "speed": s.speed / T,
		"range": s.range / T, "below_frac": s.below / T, "floor_frac": s.floor / T, "still_frac": s.still / T, "los_s": s.los_t, "idle_los_s": s.idle_los, "shots_los": s.shots_los, "fight_s": s.t, "bumps": s.bumps, "net_pickups": s.net_pk, "foe_pickups": s.foe_pk, "net_unstuck": net.stat_unstuck, "net_marshalled": net.stat_resets, "foe_marshalled": foe.stat_resets, "foe_bumps": foe.stat_bumps, "foe_tumbles": foe.stat_tumbles, "hot_frac": s.hot_t / T, "nav_n": net.nav_n, "nav_s": net.nav_s, "rounds_log": _rlog.duplicate()}
	results.append(row)
	print("MATCH %-9s seed %d  net %d : %d foe  %s  %.0fs  (%s)  net acc %d/%d  foe acc %d/%d  dmg dealt %.0f taken %.0f  aim %.2f los %.2f floor %.2f still %.2f alt %.1f spd %.1f bumps %d" % [cur[0], cur[1], net_rounds, foe_rounds,
		"NET WINS" if net_won else "net loses", res.time, res.reason, net.hits, net.shots, foe.hits, foe.shots, foe.stat_damage, net.stat_damage, row.aim_frac, row.los_frac, row.floor_frac, row.still_frac, row.alt, row.speed, s.bumps])
	if net.trace != null:
		parity.append_array(net.trace)
		net.trace = null
	_next.call_deferred()


func _report():
	var by = {}
	for r in results:
		if not by.has(r.foe):
			by[r.foe] = {"n": 0, "wins": 0, "nr": 0, "fr": 0, "time": 0.0, "dealt": 0.0, "taken": 0.0, "nh": 0, "ns": 0, "fh": 0, "fs": 0}
		var b = by[r.foe]
		b.n += 1
		b.wins += 1 if r.net_won else 0
		b.nr += r.net_rounds
		b.fr += r.foe_rounds
		b.time += r.time
		b.dealt += r.foe_damage_taken
		b.taken += r.net_damage_taken
		b.nh += r.net_hits
		b.ns += r.net_shots
		b.fh += r.foe_hits
		b.fs += r.foe_shots
	for k in by:
		var b = by[k]
		print("FOE %-9s matches %d  net wins %d (%.0f%%)  rounds %d : %d  avg %.0fs  dmg dealt %.0f taken %.0f  net acc %.0f%%  foe acc %.0f%%" % [k, b.n, b.wins, 100.0 * b.wins / b.n, b.nr, b.fr,
			b.time / b.n, b.dealt / b.n, b.taken / b.n, 100.0 * b.nh / maxf(b.ns, 1), 100.0 * b.fh / maxf(b.fs, 1)])
	var usec = float(NetPilot.stat_usec) / maxf(NetPilot.stat_decisions, 1)
	print("FLAGS ", flags, "  decisions ", NetPilot.stat_decisions, "  avg ", snappedf(usec, 0.1), " us per decision (", snappedf(usec / 3.0, 0.1), " us per tick), max ", NetPilot.stat_usec_max, " us, over 3 ms: ", NetPilot.stat_slow,
		"  arena tick avg ", snappedf(float(arena.stat_usec) / maxf(arena.stat_ticks, 1), 0.1), " us  wall ", (Time.get_ticks_msec() - t0_wall) / 1000.0, " s")
	if env("OUT", "") != "":
		var f = FileAccess.open(env("OUT", ""), FileAccess.WRITE)
		f.store_string(JSON.stringify({"results": results, "flags": flags, "usec_per_decision": usec, "usec_max": NetPilot.stat_usec_max, "decisions": NetPilot.stat_decisions, "slow_decisions": NetPilot.stat_slow, "traj": traj, "stuck_notes": stuck_notes}))
		f.close()
	if env("PARITY", "") != "":
		var f = FileAccess.open(env("PARITY", ""), FileAccess.WRITE)
		f.store_string(JSON.stringify({"rows": parity}))
		f.close()
		print("PARITY rows ", parity.size())
