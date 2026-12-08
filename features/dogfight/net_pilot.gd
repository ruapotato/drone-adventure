extends "res://features/dogfight/whoop.gd"
## "The Net": a club whoop whose pilot is a small neural network instead of
## whoop.gd's hand-written brain. It learned to fly and fight by reinforcement
## learning with self-play in a fast copy of this arena (tools/dogfight_rl/:
## the same flight model, gym and gun), and here it flies the same airframe
## (airframe.gd) through the same four stick axes, aim button and trigger as
## every other pilot. Nothing about the craft, gun or hit points is different.
##
## Each decision (20 times a second; the sticks are held in between) the pilot
## builds 72 numbers a human could know from the FPV feed and the HUD (own
## motion and attitude, 26 range rays to the gym, the opponent's position,
## motion and gun direction while it is in sight, otherwise where it was last
## seen and how long ago), sees them 100 ms late, and runs them through a
## 72-128-128-6 tanh network. The layout must match tools/dogfight_rl/env.py
## (OBS_LAYOUT) exactly: tools/dogfight_rl/parity.py checks that it does.
##
## Everything else (the airframe, mesh, hit box, knockouts, relaunches, the
## gun's spread, bloom and recoil) is whoop.gd's, unchanged.
##
## Not wired into the menus yet. To offer it as an exhibition opponent:
##   arena_data.gd, in PILOTS:  "net": {"name": "The Net", "call": "THE NET", "color": Color(0.95, 0.95, 1.0),
##                                       "say": ["", "", ""], "tag": "Nobody taught it. It learned by fighting itself."},
##   arena_data.gd, in TIERS:   ["The Net", ["net", "net", "net"]],
##   arena.gd, with the consts: const NetPilot = preload("res://features/dogfight/net_pilot.gd")
##   arena.gd, _add_whoop():    var w = NetPilot.new() if id == "net" else Whoop.new()
## (setup() ignores the sheet it is given and flies BASE_SHEET's airframe look.)
## Until then: tools/dogfight_rl/godot/duel.gd seats it headless.

const NET_PATH := "res://features/dogfight/nets/the_net.json"
const BASE_SHEET := "noodle"      # whoop.gd wants a pilot sheet for the craft's look; the brain ignores it
const SAY := ["Policy loaded. Good luck, have fun.", "Reward received.", "Unexpected. Updating."]
const N_OBS := 72
const N_DELAYED := 66
const N_RAYS := 26
const RAY_RANGE := 10.0

## One loaded network: {"l": [layer, ...], "act_every", "obs_delay", "sample", "logstd", ...}.
## A layer is {"w": Array[Projection], "b": Array[Vector4], "nib", "nob"}: weights
## in 4x4 blocks, so the forward pass is Projection * Vector4 (16 multiply-adds
## per GDScript operation; about five times faster than a float loop).
static var _nets := {}
static var _ray_dirs := PackedVector3Array()
static var stat_usec := 0         # time spent deciding (observation + network), all net pilots
static var stat_decisions := 0
static var stat_usec_max := 0

var net := {}
var net_path := NET_PATH
var act := PackedFloat32Array([0, 0, 0, 0, 0, 0])      # forward, right, turn, up / gimbal, aim (0/1), fire (0/1)
var obs := PackedFloat32Array()   # the latest (undelayed) observation, for the parity test
var out := PackedFloat32Array()   # the network's raw outputs for the last decision
var cool := 0.0                   # seconds until the gun can fire again
var unseen_t := 0.0
var _hist: Array = []             # the last observations (the pilot sees an old one)
var _tick_n := 0
var _fresh := true
var _hover := 0.75
var _full_hp := 100.0
var _rng := RandomNumberGenerator.new()
var _wedge_t := 0.0
var _pop_t := 0.0
var _pop := Vector2.ZERO
var trace = null                  # tests: an Array to append [clock, obs, out] rows to


static func load_net(path: String) -> Dictionary:
	if _nets.has(path):
		return _nets[path]
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("net_pilot: cannot open " + path)
		return {}
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if not (d is Dictionary) or int(d.get("obs_dim", 0)) != N_OBS:
		push_error("net_pilot: not a network for this observation layout: " + path)
		return {}
	var layers = []
	for L in d.layers:
		var n_in = int(L.n_in)
		var n_out = int(L.n_out)
		var nib = (n_in + 3) / 4
		var nob = (n_out + 3) / 4
		var w: Array[Projection] = []
		var b: Array[Vector4] = []
		w.resize(nib * nob)
		b.resize(nob)
		var W: Array = L.w            # row-major: W[o * n_in + i]
		var Bv: Array = L.b
		for ob in nob:
			var bias = Vector4.ZERO
			for r in 4:
				if ob * 4 + r < n_out:
					bias[r] = float(Bv[ob * 4 + r])
			b[ob] = bias
			for ib in nib:
				var cols = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
				for c in 4:
					var i = ib * 4 + c
					if i >= n_in:
						continue
					var col = Vector4.ZERO
					for r in 4:
						var o = ob * 4 + r
						if o < n_out:
							col[r] = float(W[o * n_in + i])
					cols[c] = col
				w[ob * nib + ib] = Projection(cols[0], cols[1], cols[2], cols[3])
		layers.append({"w": w, "b": b, "nib": nib, "nob": nob})
	var out_net = {"l": layers, "act_every": int(d.get("act_every", 3)), "obs_delay": int(d.get("obs_delay", 2)),
		"sample": bool(d.get("sample", false)), "logstd": d.get("logstd", [-1.0, -1.0, -1.0, -1.0]), "name": str(d.get("name", "THE NET"))}
	_nets[path] = out_net
	return out_net


static func clear_net_cache() -> void:
	_nets.clear()


## The 26 ray directions in the heading frame (x right, y up, -z forward), as env.py's ray_dirs().
static func ray_dirs() -> PackedVector3Array:
	if _ray_dirs.is_empty():
		for i in 12:
			var az = deg_to_rad(30.0 * i)
			_ray_dirs.append(Vector3(sin(az), 0.0, -cos(az)))
		for row in [[40.0, 0.0], [-40.0, 30.0]]:
			var el = deg_to_rad(row[0])
			for i in 6:
				var az = deg_to_rad(60.0 * i + row[1])
				_ray_dirs.append(Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)))
		_ray_dirs.append(Vector3(0, 1, 0))
		_ray_dirs.append(Vector3(0, -1, 0))
	return _ray_dirs


func setup(p_arena, _pilot_id: String, p_rng: RandomNumberGenerator) -> void:
	super.setup(p_arena, BASE_SHEET, p_rng)
	net = load_net(net_path)
	display = str(net.get("name", "THE NET"))
	pilot_name = "The Net"
	tagline = "Nobody taught it. It flew ten thousand lifetimes against itself."
	color = Color(0.95, 0.95, 1.0)
	P["say"] = SAY
	max_hp = _full_hp
	hp = max_hp
	_hover = Flight.hover_throttle(body)
	_rng.seed = p_rng.randi()
	model.get_child(0).mesh = whoop_mesh(color, "blackout")
	obs.resize(N_OBS)
	out.resize(8)


# =============================================================================
# Per tick
# =============================================================================

func tick(delta: float) -> void:
	tick_common(delta)
	var b: Basis = body.global_transform.basis
	global_position = body.global_position
	vel = body.linear_velocity
	yaw = atan2(b.z.x, b.z.z)
	lean = b.y.y
	_last_vel = vel
	if not alive:
		_tick_down(delta)
		return
	since_shot += delta
	if since_shot > 0.25:
		bloom = maxf(bloom - body.gun_bloom_recovery_deg * delta, 0.0)
	if stun > 0.0:
		# Scrambled, as everyone is: the gun jams and the gyro twitches.
		body.angular_velocity += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * 14.0 * delta
	_turtle(delta)
	if net.is_empty():
		_show()
		return
	if _tick_n % int(net.act_every) == 0:
		var t0 = Time.get_ticks_usec()
		_decide(delta * float(net.act_every))
		var dt = Time.get_ticks_usec() - t0
		stat_usec += dt
		stat_decisions += 1
		stat_usec_max = maxi(stat_usec_max, dt)
	_tick_n += 1
	_wedged(delta)
	_sticks()
	# The trigger: the gun's own rate of fire, shooting wherever the airframe points it.
	if act[5] > 0.5 and cool <= 0.0 and stun <= 0.0 and arena.fighting():
		cool = 1.0 / maxf(body.gun_rate_of_fire, 0.1)
		_shoot(gun_dir())
	cool = maxf(cool - delta, 0.0)
	_show()


## The real frame can wedge where the simulator's 7 cm ball slips through (a hoop
## bracket, a cage corner): motors working, sticks pushed, going nowhere. As
## whoop.gd does for the club pilots: first back off it and drop for a moment,
## and if that fails within a few seconds a marshal carries it to a pad.
func _wedged(delta: float) -> void:
	if _pop_t > 0.0:
		_pop_t -= delta
		act[0] = _pop.x
		act[1] = _pop.y
		act[3] = -0.7
		act[4] = 0.0
		return
	var pushing = absf(act[0]) + absf(act[1]) > 0.3 or absf(act[3]) > 0.3 or lean < 0.9
	if vel.length() < 0.1 and pushing and arena.fighting():
		_wedge_t += delta
	else:
		_wedge_t = 0.0
	if _wedge_t < 1.5:
		return
	_wedge_t = 0.0
	stat_unstuck += 1
	var here = local()
	if arena.clock - _unstuck_at < 7.0 and here.distance_to(_unstuck_p) < 1.5:
		stat_resets += 1
		_unstuck_at = -99.0
		arena.marshal(self)
		return
	_unstuck_at = arena.clock
	_unstuck_p = here
	# Away from whatever the twelve level rays see closest (forward, right in the heading frame).
	var away = Vector2.ZERO
	for i in 12:
		var near = obs[34 + i]            # 1 at the surface .. 0 at 10 m or more
		if near > 0.85:
			var az = deg_to_rad(30.0 * i)
			away -= Vector2(cos(az), sin(az)) * near
	_pop = away.normalized() * 0.8 if away.length() > 0.01 else Vector2(-0.8, 0.0)
	_pop_t = 0.6


## The six outputs onto the pad, exactly as env.py's action_to_sticks().
func _sticks() -> void:
	var held = act[4] > 0.5
	body.aim_held = held
	if held:
		# Aim mode: left stick strafes, right stick X turns, right stick Y tilts the gun.
		body.axis_throttle = Flight.stick_for(body, -act[0])
		body.axis_yaw = Flight.stick_for(body, act[1])
		body.axis_pitch = Flight.stick_for(body, act[3])
		body.axis_roll = -Flight.stick_for(body, act[2])
	else:
		var thr = _hover + act[3] * (1.0 - _hover) if act[3] > 0.0 else _hover * (1.0 + act[3])
		body.axis_throttle = -Flight.stick_for(body, thr)
		body.axis_yaw = -Flight.stick_for(body, act[2])
		body.axis_pitch = Flight.stick_for(body, -act[0])
		body.axis_roll = Flight.stick_for(body, act[1])


func _pick() -> void:
	# The nearest enemy still flying (in a duel: the other pilot).
	var best = null
	var best_d = INF
	for f in arena.fighters:
		if f == self or not is_instance_valid(f) or not f.alive or not enemy_of(f):
			continue
		var d = f.pos().distance_squared_to(global_position)
		if d < best_d:
			best_d = d
			best = f
	if best != target:
		target = best
		_fresh = true


func _decide(step: float) -> void:
	_pick()
	_observe(step)
	var n_hist = int(net.obs_delay) + 1
	var cur = obs.slice(0, N_DELAYED)
	if _fresh or _hist.size() != n_hist:
		_hist.clear()
		for i in n_hist:
			_hist.append(cur)
		_fresh = false
	else:
		_hist.pop_back()
		_hist.push_front(cur)
	var seen: PackedFloat32Array = _hist[n_hist - 1]
	# Into blocks of four: the delayed view, then the last action (which the pilot knows exactly).
	var x: Array[Vector4] = []
	x.resize(N_OBS / 4)
	var k := 0
	for i in N_OBS / 4:
		var v = Vector4.ZERO
		for r in 4:
			v[r] = seen[k] if k < N_DELAYED else act[k - N_DELAYED]
			k += 1
		x[i] = v
	var row = null
	if trace != null:
		row = {"t": arena.clock, "obs": Array(obs), "inp": [], "raw": _raw_state()}
		for v in x:
			row.inp.append_array([v.x, v.y, v.z, v.w])
	var layers: Array = net.l
	for li in layers.size():
		var L: Dictionary = layers[li]
		var w: Array[Projection] = L.w
		var bs: Array[Vector4] = L.b
		var nib: int = L.nib
		var nob: int = L.nob
		var y: Array[Vector4] = []
		y.resize(nob)
		var last = li == layers.size() - 1
		var j := 0
		for o in nob:
			var s: Vector4 = bs[o]
			for i in nib:
				s += w[j] * x[i]
				j += 1
			if not last:
				s = Vector4(tanh(s.x), tanh(s.y), tanh(s.z), tanh(s.w))
			y[o] = s
		x = y
	for i in 4:
		out[i] = x[0][i]
		out[4 + i] = x[1][i]
	if bool(net.sample):
		for i in 4:
			act[i] = clampf(out[i] + _rng.randfn() * exp(clampf(float(net.logstd[i]), -3.0, 0.4)), -1.0, 1.0)
		act[4] = 1.0 if _rng.randf() < 1.0 / (1.0 + exp(-out[4])) else 0.0
		act[5] = 1.0 if _rng.randf() < 1.0 / (1.0 + exp(-out[5])) else 0.0
	else:
		for i in 4:
			act[i] = clampf(out[i], -1.0, 1.0)
		act[4] = 1.0 if out[4] > 0.0 else 0.0
		act[5] = 1.0 if out[5] > 0.0 else 0.0
	if row != null:
		row["out"] = Array(out)
		row["act"] = Array(act)
		trace.append(row)


## Fills obs[0..65] from the arena as it is now, and obs[66..71] with the last action.
func _observe(step: float) -> void:
	var b: Basis = body.global_transform.basis
	var here: Vector3 = global_position - origin
	var hb := Basis(Vector3.UP, yaw)          # the heading frame: x right, y up, z back
	var w: Vector3 = body.angular_velocity
	obs[0] = vel.dot(hb.x) / 10.0
	obs[1] = vel.y / 10.0
	obs[2] = vel.dot(hb.z) / 10.0
	obs[3] = b.x.y
	obs[4] = b.y.y
	obs[5] = b.z.y
	obs[6] = w.dot(b.x) / 10.0
	obs[7] = w.dot(b.y) / 10.0
	obs[8] = w.dot(b.z) / 10.0
	obs[9] = here.y / 12.0
	obs[10] = hp / max_hp
	obs[12] = body.motor_thrust
	obs[13] = body.cam_pitch_add
	obs[14] = 1.0 if body.aim_held else 0.0
	obs[15] = cool * body.gun_rate_of_fire
	obs[16] = bloom / body.gun_bloom_max_deg
	obs[17] = minf(recent_damage / 50.0, 2.0)
	var t = target
	if t != null and is_instance_valid(t):
		var tp: Vector3 = t.pos()
		los = arena.sight(global_position, tp)
		sight_ok = los
		if los or _fresh:
			last_seen = tp - origin
		unseen_t = 0.0 if (los or _fresh) else unseen_t + step
		var vis = 1.0 if los else 0.0
		var rel: Vector3 = (last_seen + origin) - global_position
		var dist = maxf(rel.length(), 0.000001)
		var dirw = rel / dist
		var gb: Basis = body.gun_basis()
		var og: Vector3 = t.aim_vector()
		var tv: Vector3 = t.vel
		obs[11] = t.hp / t.max_hp
		obs[18] = vis
		obs[19] = dirw.dot(hb.x)
		obs[20] = dirw.y
		obs[21] = dirw.dot(hb.z)
		obs[22] = dist / 20.0
		obs[23] = tv.dot(hb.x) / 10.0 * vis
		obs[24] = tv.y / 10.0 * vis
		obs[25] = tv.dot(hb.z) / 10.0 * vis
		obs[26] = dirw.dot(gb.x)
		obs[27] = dirw.dot(gb.y)
		obs[28] = dirw.dot(gb.z)
		obs[29] = og.dot(hb.x) * vis
		obs[30] = og.y * vis
		obs[31] = og.dot(hb.z) * vis
		obs[32] = -og.dot(dirw) * vis
		obs[33] = minf(unseen_t / 10.0, 1.0)
	else:
		# Nobody to fight (between relaunches in the bigger formats): "last seen straight ahead, long ago".
		los = false
		obs[11] = 1.0
		obs[18] = 0.0
		obs[19] = 0.0
		obs[20] = 0.0
		obs[21] = -1.0
		obs[22] = 0.5
		for i in range(23, 33):
			obs[i] = 0.0
		obs[28] = -1.0
		obs[33] = 1.0
	var dirs = ray_dirs()
	var from: Vector3 = global_position
	for i in N_RAYS:
		var hit: Dictionary = arena.ray(from, from + hb * dirs[i] * RAY_RANGE)
		obs[34 + i] = 0.0 if hit.is_empty() else 1.0 - from.distance_to(hit.position) / RAY_RANGE
	var timed = float(arena.level.get("time", 0.0)) > 0.0
	obs[60] = clampf(arena.time_left / 40.0, 0.0, 1.0) if timed else 1.0
	obs[61] = here.x / 20.0
	obs[62] = here.y / 12.0
	obs[63] = here.z / 12.0
	obs[64] = sin(yaw)
	obs[65] = cos(yaw)
	for i in 6:
		obs[N_DELAYED + i] = act[i]


func _on_relaunch(at: Vector3, p_yaw: float) -> void:
	super._on_relaunch(at, p_yaw)
	for i in 6:
		act[i] = 0.0
	cool = 0.0
	unseen_t = 0.0
	_tick_n = 0
	_fresh = true
	if body != null:
		_sticks()


## Tests (tools/dogfight_rl/parity.py): everything the simulator needs to rebuild this observation itself.
func _raw_state() -> Dictionary:
	var v3 = func(v: Vector3): return [v.x, v.y, v.z]
	var b: Basis = body.global_transform.basis
	var d = {"p": v3.call(global_position - origin), "v": v3.call(vel), "w": v3.call(body.angular_velocity), "bx": v3.call(b.x), "by": v3.call(b.y), "bz": v3.call(b.z),
		"mt": body.motor_thrust, "cam": body.cam_pitch_add, "aim": body.aim_held, "cool": cool, "bloom": bloom, "recent": recent_damage, "hp": hp, "max_hp": max_hp,
		"last_seen": v3.call(last_seen), "unseen_t": unseen_t, "time_left": arena.time_left, "arm": arena.hazard_a, "los": los, "has_target": false}
	var t = target
	if t != null and is_instance_valid(t) and t.get("body") != null:
		var tb: Basis = t.body.global_transform.basis
		d.merge({"has_target": true, "tp": v3.call(t.pos() - origin), "tv": v3.call(t.vel), "tbx": v3.call(tb.x), "tby": v3.call(tb.y), "tbz": v3.call(tb.z),
			"tcam": t.body.cam_pitch_add, "thp": t.hp, "tmax_hp": t.max_hp}, true)
	return d
